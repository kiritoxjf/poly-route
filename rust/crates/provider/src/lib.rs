//! Provider adapters and credential flows.
//!
//! This milestone ships an experimental, independently implemented Cursor
//! subscription adapter based on publicly observable CLI behavior. It is not
//! affiliated with or endorsed by Cursor. Protocol differences are documented
//! in `docs/compat/cursor.md`.

#![forbid(unsafe_code)]
#![allow(clippy::result_large_err)]

mod custom;
mod models_dev;
pub use custom::CustomClient;
pub use models_dev::{ModelMeta, ModelsDevCatalog, ModelsDevClient};

use std::time::Duration;

use base64::Engine;
use futures_util::StreamExt;
use polyroute_core::{codes, CoreError};
use rand::RngCore;
use reqwest::blocking::Client;
use reqwest::StatusCode;
use serde_json::Value;
use sha2::{Digest, Sha256};
use zeroize::Zeroizing;

/// Default Cursor API host.
pub const DEFAULT_API_BASE: &str = "https://api2.cursor.sh";
/// Default Cursor web login host.
pub const DEFAULT_LOGIN_BASE: &str = "https://cursor.com";
/// Publicly observed CLI client version sent with Cursor requests.
pub const CURSOR_CLIENT_VERSION: &str = "cli-2026.12.15-99da7c2";
/// Models hidden from the CLI model picker by name.
const PICKER_SKIP: &[&str] = &[
    "claude-4.5-haiku",
    "claude-4.5-haiku-thinking",
    "gemini-2.5-pro",
    "gemini-2.5-flash",
    "claude-haiku-4-5",
];

/// PKCE verifier/challenge pair (RFC 7636 S256).
#[derive(Debug, Clone)]
pub struct PkcePair {
    pub verifier: String,
    pub challenge: String,
}

/// Generates a URL-safe PKCE verifier (64 random bytes) and S256 challenge.
pub fn generate_pkce() -> PkcePair {
    let mut bytes = [0u8; 64];
    rand::thread_rng().fill_bytes(&mut bytes);
    let verifier = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(bytes);
    let challenge = pkce_challenge(&verifier);
    PkcePair {
        verifier,
        challenge,
    }
}

/// Computes the S256 PKCE challenge for a verifier.
pub fn pkce_challenge(verifier: &str) -> String {
    let digest = Sha256::digest(verifier.as_bytes());
    base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(digest)
}

/// Generates a random login correlation UUID.
pub fn generate_uuid() -> String {
    let mut bytes = [0u8; 16];
    rand::thread_rng().fill_bytes(&mut bytes);
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    let hex = |slice: &[u8]| -> String { slice.iter().map(|b| format!("{b:02x}")).collect() };
    format!(
        "{}-{}-{}-{}-{}",
        hex(&bytes[0..4]),
        hex(&bytes[4..6]),
        hex(&bytes[6..8]),
        hex(&bytes[8..10]),
        hex(&bytes[10..16])
    )
}

/// Builds the Cursor browser sign-in URL for the PKCE login flow.
pub fn login_url(login_base: &str, challenge: &str, uuid: &str) -> String {
    let base = login_base.trim_end_matches('/');
    format!(
        "{base}/loginDeepControl?challenge={challenge}&uuid={uuid}&mode=login&redirectTarget=cli"
    )
}

/// OAuth-style token pair returned by Cursor sign-in.
pub struct TokenPair {
    pub access_token: Zeroizing<String>,
    pub refresh_token: Zeroizing<String>,
}

/// Result of one browser sign-in poll.
pub enum PollOutcome {
    Pending,
    Authenticated(TokenPair),
}

/// One model exposed by the Cursor subscription.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CursorModel {
    pub id: String,
    pub display_name: String,
    pub supports_thinking: bool,
    pub supports_images: bool,
    /// Context window in tokens. Absent when the catalog omits it.
    pub context_token_limit: Option<u32>,
    /// Max-mode context window in tokens, when it differs from the base window.
    pub context_token_limit_max: Option<u32>,
    /// Account-relative price multiplier in thousandths. `1000` means `1x`.
    pub price_milli: Option<u32>,
}

struct UsableModel {
    model_id: String,
    display_model_id: Option<String>,
    display_name: String,
}
impl std::fmt::Debug for UsableModel {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        f.debug_struct("UsableModel")
            .field("model_id", &self.model_id)
            .field("display_model_id", &self.display_model_id)
            .field("display_name", &self.display_name)
            .finish()
    }
}

#[derive(Debug)]
struct PickerModel {
    name: String,
    display_name: String,
    supports_thinking: bool,
    supports_images: bool,
    context_token_limit: Option<u32>,
    context_token_limit_max: Option<u32>,
    price_milli: Option<u32>,
    legacy_slugs: Vec<String>,
    variants: Vec<PickerVariant>,
}

#[derive(Debug, Clone)]
struct PickerVariant {
    legacy_slug: Option<String>,
    context_tokens: Option<u32>,
    is_max_mode: bool,
}

fn context_tokens_from_str(value: &str) -> Option<u32> {
    let text = value.trim().to_ascii_lowercase();
    if text.is_empty() {
        return None;
    }
    let (number, scale) = if let Some(number) = text.strip_suffix('k') {
        (number, 1_000.0)
    } else if let Some(number) = text.strip_suffix('m') {
        (number, 1_000_000.0)
    } else {
        (text.as_str(), 1.0)
    };
    let parsed: f64 = number.trim().parse().ok()?;
    if !parsed.is_finite() || parsed <= 0.0 {
        return None;
    }
    let tokens = (parsed * scale).round();
    if tokens <= 0.0 || tokens > f64::from(u32::MAX) {
        return None;
    }
    Some(tokens as u32)
}

/// Blocking HTTP client for Cursor's public API surface.
#[derive(Debug, Clone)]
pub struct CursorClient {
    api_base: String,
    login_base: String,
    timezone: String,
    http: Client,
}

impl Default for CursorClient {
    fn default() -> Self {
        Self::new(DEFAULT_API_BASE, DEFAULT_LOGIN_BASE)
    }
}

impl CursorClient {
    /// Creates a client with explicit hosts (used by tests with mock servers).
    pub fn new(api_base: &str, login_base: &str) -> Self {
        let http = Client::builder()
            .timeout(Duration::from_secs(20))
            .connect_timeout(Duration::from_secs(10))
            .build()
            .unwrap_or_else(|_| Client::new());
        Self {
            api_base: api_base.trim_end_matches('/').to_string(),
            login_base: login_base.trim_end_matches('/').to_string(),
            timezone: iana_time_zone::get_timezone().unwrap_or_else(|_| "UTC".to_string()),
            http,
        }
    }

    fn apply_cursor_headers(
        &self,
        request: reqwest::blocking::RequestBuilder,
        token: &str,
    ) -> reqwest::blocking::RequestBuilder {
        request
            .bearer_auth(token)
            .header("connect-protocol-version", "1")
            .header("user-agent", "connect-es/1.6.1")
            .header("x-cursor-client-version", CURSOR_CLIENT_VERSION)
            .header("x-cursor-client-type", "cli")
            .header("x-cursor-timezone", &self.timezone)
            .header("x-ghost-mode", "true")
    }

    /// Creates a login URL for the given PKCE challenge and correlation id.
    pub fn login_url(&self, challenge: &str, uuid: &str) -> String {
        login_url(&self.login_base, challenge, uuid)
    }

    /// Polls browser authorization once. Pending still returns `Ok(PollOutcome::Pending)`.
    pub fn poll_login(&self, uuid: &str, verifier: &str) -> Result<PollOutcome, CoreError> {
        let url = format!(
            "{}/auth/poll?uuid={}&verifier={}",
            self.api_base, uuid, verifier
        );
        let response = self
            .http
            .get(url)
            .header("x-cursor-client-version", CURSOR_CLIENT_VERSION)
            .header("x-cursor-client-type", "cli")
            .send()
            .map_err(map_transport_error)?;

        match response.status() {
            StatusCode::OK => {
                let body: Value = response.json().map_err(|_| protocol_error())?;
                parse_token_pair(&body).map(PollOutcome::Authenticated)
            }
            StatusCode::NOT_FOUND | StatusCode::NO_CONTENT | StatusCode::ACCEPTED => {
                Ok(PollOutcome::Pending)
            }
            StatusCode::UNAUTHORIZED | StatusCode::FORBIDDEN => {
                Err(CoreError::from_code(codes::AUTH_FAILED))
            }
            StatusCode::TOO_MANY_REQUESTS => Err(CoreError::from_code(codes::QUOTA_EXCEEDED)),
            status if status.is_server_error() => {
                Err(CoreError::from_code(codes::UPSTREAM_UNAVAILABLE))
            }
            _ => Err(CoreError::from_code(codes::UPSTREAM_PROTOCOL_ERROR)),
        }
    }

    /// Fetches the models offered by the CLI picker and usable by the account.
    pub fn fetch_models(&self, access_token: &str) -> Result<Vec<CursorModel>, CoreError> {
        let usable = self.fetch_usable_models(access_token)?;
        let picker = self.fetch_available_models(access_token)?;
        let usable_ids: std::collections::HashSet<&str> = usable
            .iter()
            .flat_map(|model| {
                std::iter::once(model.model_id.as_str()).chain(model.display_model_id.as_deref())
            })
            .filter(|value| !value.is_empty())
            .collect();
        let models = select_models(picker, &usable_ids);
        if models.is_empty() {
            return Err(protocol_error());
        }
        Ok(models)
    }

    /// Calls `AgentService/GetUsableModels` (Connect JSON) for the account's usable variants.
    fn fetch_usable_models(&self, access_token: &str) -> Result<Vec<UsableModel>, CoreError> {
        let url = format!("{}/agent.v1.AgentService/GetUsableModels", self.api_base);
        let response = self
            .apply_cursor_headers(self.http.post(url), access_token)
            .header("content-type", "application/json")
            .body("{}")
            .send()
            .map_err(map_transport_error)?;
        let status = response.status();
        let retry_after = retry_after_ms(&response);
        let text = response.text().map_err(map_transport_error)?;
        match status {
            StatusCode::OK => {
                let body: Value = serde_json::from_str(&text).map_err(|_| protocol_error())?;
                parse_usable_models_json(&body)
            }
            StatusCode::UNAUTHORIZED => Err(CoreError::from_code(codes::AUTH_REAUTH_REQUIRED)),
            StatusCode::FORBIDDEN => Err(CoreError::from_code(codes::PERMISSION_UPSTREAM_DENIED)),
            StatusCode::TOO_MANY_REQUESTS => {
                let mut error = CoreError::from_code(codes::QUOTA_EXCEEDED);
                error.retry_after_ms = retry_after;
                Err(error)
            }
            status if status.is_server_error() => {
                Err(CoreError::from_code(codes::UPSTREAM_UNAVAILABLE))
            }
            _ => Err(protocol_error()),
        }
    }

    /// Calls `AiService/AvailableModels` as the CLI model picker.
    fn fetch_available_models(&self, access_token: &str) -> Result<Vec<PickerModel>, CoreError> {
        let url = format!("{}/aiserver.v1.AiService/AvailableModels", self.api_base);
        let response = self
            .apply_cursor_headers(self.http.post(url), access_token)
            .header("content-type", "application/json")
            .body(r#"{"useModelParameters":true,"doNotUseMarkdown":true}"#)
            .send()
            .map_err(map_transport_error)?;
        let status = response.status();
        let retry_after = retry_after_ms(&response);
        let content_type = response
            .headers()
            .get("content-type")
            .and_then(|value| value.to_str().ok())
            .unwrap_or("")
            .to_string();
        let text = response.text().map_err(map_transport_error)?;
        match status {
            StatusCode::OK => {
                if content_type.contains("protobuf") || content_type.contains("connect+proto") {
                    return Err(protocol_error());
                }
                let body: Value = serde_json::from_str(&text).map_err(|_| protocol_error())?;
                parse_picker_models(&body)
            }
            StatusCode::UNAUTHORIZED => Err(CoreError::from_code(codes::AUTH_REAUTH_REQUIRED)),
            StatusCode::FORBIDDEN => Err(CoreError::from_code(codes::PERMISSION_UPSTREAM_DENIED)),
            StatusCode::TOO_MANY_REQUESTS => {
                let mut error = CoreError::from_code(codes::QUOTA_EXCEEDED);
                error.retry_after_ms = retry_after;
                Err(error)
            }
            StatusCode::BAD_REQUEST => Err(CoreError::from_code(codes::UPSTREAM_PROTOCOL_ERROR)),
            status if status.is_server_error() => {
                Err(CoreError::from_code(codes::UPSTREAM_UNAVAILABLE))
            }
            _ => Err(CoreError::from_code(codes::UPSTREAM_PROTOCOL_ERROR)),
        }
    }

    /// Reads the subscription plan label. Failures return `None` and never
    /// include the token or the upstream body.
    pub fn fetch_plan_name(&self, access_token: &str) -> Option<String> {
        if let Some(name) = self.fetch_dashboard_plan(access_token) {
            return Some(name);
        }
        self.fetch_membership_plan(access_token)
    }

    fn fetch_dashboard_plan(&self, access_token: &str) -> Option<String> {
        let url = format!("{}/aiserver.v1.DashboardService/GetPlanInfo", self.api_base);
        let response = self
            .apply_cursor_headers(self.http.post(url), access_token)
            .header("content-type", "application/json")
            .body("{}")
            .send()
            .ok()?;
        if !response.status().is_success() {
            return None;
        }
        let body: Value = response.json().ok()?;
        plan_name_from_dashboard(&body)
    }

    /// Reads the signed-in email, or a username when no email is returned.
    /// Failures return `None` and never include the token or the upstream body.
    pub fn fetch_account_identity(&self, access_token: &str) -> Option<String> {
        let url = format!("{}/aiserver.v1.AuthService/GetEmail", self.api_base);
        let response = self
            .apply_cursor_headers(self.http.post(url), access_token)
            .header("content-type", "application/json")
            .body("{}")
            .send()
            .ok()?;
        if !response.status().is_success() {
            return None;
        }
        let body: Value = response.json().ok()?;
        account_identity_from_profile(&body)
    }

    /// Reads the current billing-period plan usage. Failures return `None`
    /// and never include the token or the upstream body.
    pub fn fetch_plan_usage(&self, access_token: &str) -> Option<PlanUsage> {
        let url = format!(
            "{}/aiserver.v1.DashboardService/GetCurrentPeriodUsage",
            self.api_base
        );
        let response = self
            .apply_cursor_headers(self.http.post(url), access_token)
            .header("content-type", "application/json")
            .body("{}")
            .send()
            .ok()?;
        if !response.status().is_success() {
            return None;
        }
        let body: Value = response.json().ok()?;
        plan_usage_from_dashboard(&body)
    }

    fn fetch_membership_plan(&self, access_token: &str) -> Option<String> {
        let url = format!("{}/auth/full_stripe_profile", self.api_base);
        let response = self
            .http
            .get(url)
            .bearer_auth(access_token)
            .header("x-cursor-client-version", CURSOR_CLIENT_VERSION)
            .header("x-cursor-client-type", "cli")
            .send()
            .ok()?;
        if !response.status().is_success() {
            return None;
        }
        let body: Value = response.json().ok()?;
        plan_name_from_membership(&body)
    }
}

fn account_identity_from_profile(body: &Value) -> Option<String> {
    for key in ["email", "name", "username"] {
        let Some(value) = body.get(key).and_then(Value::as_str).map(str::trim) else {
            continue;
        };
        if value.is_empty() || value.chars().count() > 120 {
            continue;
        }
        if key == "email" && !value.contains('@') {
            continue;
        }
        return Some(value.to_string());
    }
    None
}

/// Current billing-period usage. Spend and limit are USD cents.
/// Missing upstream fields stay `None` instead of being filled with zero.
#[derive(Debug, Clone, PartialEq)]
pub struct PlanUsage {
    pub spend_cents: Option<i64>,
    pub limit_cents: Option<i64>,
    pub remaining_cents: Option<i64>,
    pub total_percent: Option<f64>,
    pub auto_percent: Option<f64>,
    pub api_percent: Option<f64>,
    pub cycle_end_ms: Option<i64>,
}

fn plan_usage_from_dashboard(body: &Value) -> Option<PlanUsage> {
    let usage = body.get("planUsage")?;
    let spend_cents =
        json_cents(usage.get("includedSpend")).or_else(|| json_cents(usage.get("totalSpend")));
    let limit_cents = json_cents(usage.get("limit")).filter(|limit| *limit > 0);
    let remaining_cents = match (limit_cents, spend_cents) {
        (Some(limit), Some(spend)) => Some(limit.saturating_sub(spend).max(0)),
        _ => None,
    };
    let total_percent =
        json_percent(usage.get("totalPercentUsed")).or_else(|| match (spend_cents, limit_cents) {
            (Some(spend), Some(limit)) if limit > 0 => {
                Some(((spend as f64) / (limit as f64) * 100.0).clamp(0.0, 100.0))
            }
            _ => None,
        });
    let parsed = PlanUsage {
        spend_cents,
        limit_cents,
        remaining_cents,
        total_percent,
        auto_percent: json_percent(usage.get("autoPercentUsed")),
        api_percent: json_percent(usage.get("apiPercentUsed")),
        cycle_end_ms: body.get("billingCycleEnd").and_then(parse_cycle_ms),
    };
    if parsed.spend_cents.is_none()
        && parsed.limit_cents.is_none()
        && parsed.total_percent.is_none()
        && parsed.auto_percent.is_none()
        && parsed.api_percent.is_none()
    {
        return None;
    }
    Some(parsed)
}

fn json_cents(value: Option<&Value>) -> Option<i64> {
    let number = json_number(value?)?;
    if !number.is_finite() || number < 0.0 || number > i64::MAX as f64 {
        return None;
    }
    Some(number.round() as i64)
}

fn json_percent(value: Option<&Value>) -> Option<f64> {
    let number = json_number(value?)?;
    if !number.is_finite() || number < 0.0 {
        return None;
    }
    Some(number)
}

fn json_number(value: &Value) -> Option<f64> {
    value
        .as_f64()
        .or_else(|| value.as_str().and_then(|text| text.trim().parse().ok()))
}

fn parse_cycle_ms(value: &Value) -> Option<i64> {
    if let Some(number) = value.as_i64() {
        return (number > 0).then_some(number);
    }
    let text = value.as_str()?.trim();
    if text.is_empty() {
        return None;
    }
    if let Ok(number) = text.parse::<i64>() {
        return (number > 0).then_some(number);
    }
    parse_rfc3339_ms(text)
}

fn parse_rfc3339_ms(text: &str) -> Option<i64> {
    let bytes = text.as_bytes();
    if bytes.len() < 20 || bytes.get(4) != Some(&b'-') || bytes.get(7) != Some(&b'-') {
        return None;
    }
    let year: i32 = text.get(0..4)?.parse().ok()?;
    let month: u32 = text.get(5..7)?.parse().ok()?;
    let day: u32 = text.get(8..10)?.parse().ok()?;
    let hour: u32 = text.get(11..13)?.parse().ok()?;
    let minute: u32 = text.get(14..16)?.parse().ok()?;
    let second: u32 = text.get(17..19)?.parse().ok()?;
    if !(1..=12).contains(&month) || day == 0 || day > 31 || hour > 23 || minute > 59 || second > 60
    {
        return None;
    }
    let days = days_from_civil(year, month, day)?;
    let seconds = days
        .checked_mul(86_400)?
        .checked_add(i64::from(hour) * 3600 + i64::from(minute) * 60 + i64::from(second))?;
    seconds.checked_mul(1000)
}

fn days_from_civil(year: i32, month: u32, day: u32) -> Option<i64> {
    let year = if month <= 2 { year - 1 } else { year };
    let era = if year >= 0 { year } else { year - 399 } / 400;
    let yoe = (year - era * 400) as u32;
    let mp = if month > 2 { month - 3 } else { month + 9 };
    let doy = (153 * mp + 2) / 5 + day - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    Some(i64::from(era) * 146_097 + i64::from(doe) - 719_468)
}

fn plan_name_from_dashboard(body: &Value) -> Option<String> {
    let name = body
        .get("planInfo")
        .and_then(|info| info.get("planName"))
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|name| !name.is_empty() && name.chars().count() <= 80)?;
    Some(name.to_string())
}

fn plan_name_from_membership(body: &Value) -> Option<String> {
    let raw = body
        .get("membershipType")
        .and_then(Value::as_str)
        .map(str::trim)
        .filter(|value| !value.is_empty())?;
    let label = match raw {
        "free" => "Free",
        "free_trial" => "Free Trial",
        "pro" => "Pro",
        "pro_plus" => "Pro+",
        "ultra" => "Ultra",
        "enterprise" => "Enterprise",
        other if other.chars().count() <= 40 && !other.chars().any(char::is_whitespace) => other,
        _ => return None,
    };
    Some(label.to_string())
}

fn retry_after_ms(response: &reqwest::blocking::Response) -> Option<u64> {
    response
        .headers()
        .get("retry-after")
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.parse::<u64>().ok())
        .map(|seconds| seconds.saturating_mul(1000))
}

fn parse_usable_models_json(body: &Value) -> Result<Vec<UsableModel>, CoreError> {
    let array = body
        .get("models")
        .and_then(Value::as_array)
        .ok_or_else(protocol_error)?;
    let mut models = Vec::new();
    for item in array {
        let Some(map) = item.as_object() else {
            continue;
        };
        let Some(model_id) = map
            .get("modelId")
            .or_else(|| map.get("model_id"))
            .or_else(|| map.get("id"))
            .or_else(|| map.get("name"))
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|value| !value.is_empty())
        else {
            continue;
        };
        if models
            .iter()
            .any(|model: &UsableModel| model.model_id == model_id)
        {
            continue;
        }
        let display_model_id = map
            .get("displayModelId")
            .or_else(|| map.get("display_model_id"))
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|value| !value.is_empty() && *value != model_id)
            .map(str::to_string);
        let display_name = map
            .get("displayName")
            .or_else(|| map.get("display_name"))
            .or_else(|| map.get("displayNameShort"))
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|value| !value.is_empty())
            .unwrap_or(model_id)
            .to_string();
        models.push(UsableModel {
            model_id: model_id.to_string(),
            display_model_id,
            display_name,
        });
    }
    if models.is_empty() {
        return Err(protocol_error());
    }
    Ok(models)
}

fn parse_picker_models(body: &Value) -> Result<Vec<PickerModel>, CoreError> {
    let array = body
        .get("models")
        .and_then(Value::as_array)
        .ok_or_else(protocol_error)?;
    let mut models = Vec::new();
    for item in array {
        let Some(map) = item.as_object() else {
            continue;
        };
        let Some(name) = map
            .get("name")
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|value| !value.is_empty())
        else {
            continue;
        };
        if PICKER_SKIP.contains(&name)
            || flag_is_true(map, &["isHidden", "is_hidden"])
            || flag_is_true(map, &["isChatOnly", "is_chat_only"])
            || flag_is_true(map, &["onlySupportsCmdK", "only_supports_cmd_k"])
            || flag_is_false(map, &["supportsAgent", "supports_agent"])
        {
            continue;
        }
        let display_name = map
            .get("clientDisplayName")
            .or_else(|| map.get("client_display_name"))
            .or_else(|| map.get("displayName"))
            .or_else(|| map.get("display_name"))
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|value| !value.is_empty())
            .unwrap_or(name)
            .to_string();
        let supports_thinking = map
            .get("supportsThinking")
            .or_else(|| map.get("supports_thinking"))
            .and_then(Value::as_bool)
            .unwrap_or(false);
        let supports_images = map
            .get("supportsImages")
            .or_else(|| map.get("supports_images"))
            .and_then(Value::as_bool)
            .unwrap_or(false);
        let context_token_limit = json_u32(map.get("contextTokenLimit"))
            .or_else(|| json_u32(map.get("context_token_limit")));
        let context_token_limit_max = json_u32(map.get("contextTokenLimitForMaxMode"))
            .or_else(|| json_u32(map.get("context_token_limit_for_max_mode")));
        let price_milli = json_price_milli(
            map.get("price")
                .or_else(|| map.get("multiplier"))
                .or_else(|| map.get("costMultiplier"))
                .or_else(|| map.get("cost_multiplier"))
                .or_else(|| map.get("usageMultiplier"))
                .or_else(|| map.get("usage_multiplier"))
                .or_else(|| {
                    map.get("details").and_then(|details| {
                        details.get("price").or_else(|| details.get("multiplier"))
                    })
                }),
        );
        let legacy_slugs = string_array(map, &["legacySlugs", "legacy_slugs"]);
        let variants = map
            .get("variants")
            .and_then(Value::as_array)
            .map(|items| {
                items
                    .iter()
                    .map(|variant| {
                        let legacy_slug = variant
                            .get("legacySlug")
                            .or_else(|| variant.get("legacy_slug"))
                            .and_then(Value::as_str)
                            .map(str::trim)
                            .filter(|value| !value.is_empty())
                            .map(str::to_string);
                        let context_tokens = variant
                            .get("parameterValues")
                            .or_else(|| variant.get("parameter_values"))
                            .and_then(Value::as_array)
                            .and_then(|parameters| {
                                parameters.iter().find(|parameter| {
                                    parameter
                                        .get("id")
                                        .and_then(Value::as_str)
                                        .map(|id| id.eq_ignore_ascii_case("context"))
                                        .unwrap_or(false)
                                })
                            })
                            .and_then(|parameter| parameter.get("value"))
                            .and_then(Value::as_str)
                            .and_then(context_tokens_from_str);
                        let is_max_mode = variant
                            .get("isMaxMode")
                            .or_else(|| variant.get("is_max_mode"))
                            .and_then(Value::as_bool)
                            .unwrap_or(false);
                        PickerVariant {
                            legacy_slug,
                            context_tokens,
                            is_max_mode,
                        }
                    })
                    .collect()
            })
            .unwrap_or_default();
        models.push(PickerModel {
            name: name.to_string(),
            display_name,
            supports_thinking,
            supports_images,
            context_token_limit,
            context_token_limit_max,
            price_milli,
            legacy_slugs,
            variants,
        });
    }
    if models.is_empty() {
        return Err(protocol_error());
    }
    Ok(models)
}

fn flag_is_true(map: &serde_json::Map<String, Value>, keys: &[&str]) -> bool {
    keys.iter()
        .any(|key| map.get(*key).and_then(Value::as_bool) == Some(true))
}

fn flag_is_false(map: &serde_json::Map<String, Value>, keys: &[&str]) -> bool {
    keys.iter()
        .any(|key| map.get(*key).and_then(Value::as_bool) == Some(false))
}

fn string_array(map: &serde_json::Map<String, Value>, keys: &[&str]) -> Vec<String> {
    keys.iter()
        .find_map(|key| map.get(*key).and_then(Value::as_array))
        .map(|items| {
            items
                .iter()
                .filter_map(Value::as_str)
                .map(str::trim)
                .filter(|value| !value.is_empty())
                .map(str::to_string)
                .collect()
        })
        .unwrap_or_default()
}

fn protocol_error() -> CoreError {
    CoreError::from_code(codes::UPSTREAM_PROTOCOL_ERROR)
}

fn map_transport_error(error: reqwest::Error) -> CoreError {
    if error.is_timeout() {
        CoreError::from_code(codes::TIMEOUT_DEADLINE_EXCEEDED)
    } else {
        CoreError::from_code(codes::NETWORK_UNREACHABLE)
    }
}

fn parse_token_pair(body: &Value) -> Result<TokenPair, CoreError> {
    let access = body
        .get("accessToken")
        .and_then(Value::as_str)
        .filter(|value| !value.is_empty());
    let refresh = body
        .get("refreshToken")
        .and_then(Value::as_str)
        .filter(|value| !value.is_empty());
    match (access, refresh) {
        (Some(access), Some(refresh)) => Ok(TokenPair {
            access_token: Zeroizing::new(access.to_string()),
            refresh_token: Zeroizing::new(refresh.to_string()),
        }),
        (Some(access), None) => Ok(TokenPair {
            access_token: Zeroizing::new(access.to_string()),
            refresh_token: Zeroizing::new(String::new()),
        }),
        _ => Err(protocol_error()),
    }
}

fn json_u32(value: Option<&Value>) -> Option<u32> {
    let number = json_number(value?)?;
    if !number.is_finite() || number <= 0.0 || number > f64::from(u32::MAX) {
        return None;
    }
    Some(number.round() as u32)
}

fn json_price_milli(value: Option<&Value>) -> Option<u32> {
    let value = value?;
    let number = match value {
        Value::String(text) => {
            let trimmed = text.trim().trim_end_matches(['x', 'X']).trim();
            trimmed.parse::<f64>().ok()?
        }
        other => json_number(other)?,
    };
    if !number.is_finite() || number <= 0.0 || number > 1000.0 {
        return None;
    }
    let milli = (number * 1000.0).round();
    if milli <= 0.0 || milli > f64::from(u32::MAX) {
        return None;
    }
    Some(milli as u32)
}

fn select_models(
    picker: Vec<PickerModel>,
    usable_ids: &std::collections::HashSet<&str>,
) -> Vec<CursorModel> {
    let mut models = Vec::new();
    for model in picker {
        let mut candidates: Vec<PickerVariant> = model
            .variants
            .iter()
            .filter(|variant| variant.legacy_slug.is_some())
            .cloned()
            .collect();
        if candidates.is_empty() {
            let mut slugs = model.legacy_slugs.clone();
            if slugs.is_empty() {
                slugs.push(model.name.clone());
            }
            candidates = slugs
                .into_iter()
                .map(|slug| PickerVariant {
                    legacy_slug: Some(slug),
                    context_tokens: None,
                    is_max_mode: false,
                })
                .collect();
        }
        let matched: Vec<PickerVariant> = candidates
            .iter()
            .filter(|variant| {
                variant
                    .legacy_slug
                    .as_deref()
                    .map(|id| usable_ids.contains(id))
                    .unwrap_or(false)
            })
            .cloned()
            .collect();
        let selected = if matched.is_empty() {
            candidates
        } else {
            matched
        };
        for variant in selected {
            let Some(slug) = variant.legacy_slug.as_deref().map(str::trim) else {
                continue;
            };
            if slug.is_empty() {
                continue;
            }
            let base_context = variant.context_tokens.or(model.context_token_limit);
            if variant.is_max_mode {
                let context = variant
                    .context_tokens
                    .or(model.context_token_limit_max)
                    .or(base_context);
                push_model(&mut models, &format!("{slug}@max"), &model, context);
            } else {
                push_model(&mut models, slug, &model, base_context);
                if let Some(max_context) = model.context_token_limit_max {
                    if base_context.map(|base| max_context > base).unwrap_or(true) {
                        push_model(
                            &mut models,
                            &format!("{slug}@max"),
                            &model,
                            Some(max_context),
                        );
                    }
                }
            }
        }
    }
    models
}

fn push_model(
    models: &mut Vec<CursorModel>,
    name: &str,
    source: &PickerModel,
    context_token_limit: Option<u32>,
) {
    let name = name.trim();
    if name.is_empty() || models.iter().any(|model| model.id == name) {
        return;
    }
    let display_name = source.display_name.trim();
    let display_name = if display_name.is_empty() {
        name
    } else {
        display_name
    };
    models.push(CursorModel {
        id: name.to_string(),
        display_name: display_name.to_string(),
        supports_thinking: source.supports_thinking,
        supports_images: source.supports_images,
        context_token_limit: context_token_limit.or(source.context_token_limit),
        context_token_limit_max: source.context_token_limit_max,
        price_milli: source.price_milli,
    });
}

fn split_max_mode_model_id(model_id: &str) -> (&str, bool) {
    match model_id.strip_suffix("@max") {
        Some(base) if !base.is_empty() => (base, true),
        _ => (model_id, false),
    }
}

/// One chat message sent to the upstream model.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ChatMessage {
    pub role: String,
    pub content: String,
}

/// Cursor checkpoint and KV blobs carried from one turn to the next.
///
/// Blob bytes are conversation state. Do not log them.
#[derive(Clone, Default, PartialEq, Eq)]
pub struct CursorTurnState {
    pub checkpoint: Vec<u8>,
    pub blobs: Vec<(Vec<u8>, Vec<u8>)>,
}

/// Cooperative cancel flag for an in-flight chat stream.
#[derive(Clone, Default)]
pub struct ChatCancel {
    flag: std::sync::Arc<std::sync::atomic::AtomicBool>,
}

impl ChatCancel {
    /// Creates a flag that is not cancelled.
    pub fn new() -> Self {
        Self::default()
    }

    /// Requests cancellation. The stream stops at the next check.
    pub fn cancel(&self) {
        self.flag.store(true, std::sync::atomic::Ordering::Relaxed);
    }

    /// Returns whether cancellation was requested.
    pub fn is_cancelled(&self) -> bool {
        self.flag.load(std::sync::atomic::Ordering::Relaxed)
    }
}

/// Stable error returned when the user stops a chat stream.
pub fn chat_cancelled() -> CoreError {
    CoreError::from_code(codes::CHAT_CANCELLED)
}

const MAX_CURSOR_CHECKPOINT_BYTES: usize = 8 * 1024 * 1024;
const MAX_CURSOR_BLOB_BYTES: usize = 8 * 1024 * 1024;
const MAX_CURSOR_BLOB_ID_BYTES: usize = 1024;
const MAX_CURSOR_BLOBS: usize = 256;
const MAX_CURSOR_BLOB_TOTAL_BYTES: usize = 32 * 1024 * 1024;

/// Incremental output from a chat turn.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ChatDelta {
    Text(String),
    Thinking(String),
    /// Authoritative turn usage reported when the server ends the turn.
    TurnUsage {
        input_tokens: Option<u64>,
        output_tokens: Option<u64>,
        cache_read_tokens: Option<u64>,
    },
}

impl CursorClient {
    /// Streams a chat completion using Cursor's Connect-Protobuf chat RPC.
    ///
    /// The callback receives deltas as they arrive. Returns the complete
    /// assistant text or a stable Core error.
    #[allow(clippy::too_many_arguments)]
    pub fn stream_chat(
        &self,
        access_token: &str,
        model_id: &str,
        conversation_id: &str,
        messages: &[ChatMessage],
        state: &mut CursorTurnState,
        cancel: &ChatCancel,
        on_delta: &mut dyn FnMut(ChatDelta),
    ) -> Result<String, CoreError> {
        if cancel.is_cancelled() {
            return Err(chat_cancelled());
        }
        validate_cursor_state(state)?;
        let frame = encode_chat_request(model_id, conversation_id, messages, state);
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .map_err(|_| protocol_error())?;
        let full_text = runtime.block_on(async {
            let (body_sender, body_receiver) = tokio::sync::mpsc::channel::<Vec<u8>>(8);
            body_sender
                .send(frame)
                .await
                .map_err(|_| protocol_error())?;
            let body_stream =
                futures_util::stream::unfold(body_receiver, |mut receiver| async move {
                    receiver
                        .recv()
                        .await
                        .map(|chunk| (Ok::<Vec<u8>, std::io::Error>(chunk), receiver))
                });
            let client = reqwest::Client::builder()
                .timeout(Duration::from_secs(180))
                .connect_timeout(Duration::from_secs(10))
                .build()
                .map_err(map_transport_error)?;

            let heartbeat_sender = body_sender.clone();
            let heartbeat = tokio::spawn(async move {
                let mut interval = tokio::time::interval(Duration::from_secs(5));
                loop {
                    interval.tick().await;
                    if heartbeat_sender
                        .send(vec![0, 0, 0, 0, 2, 0x3a, 0x00])
                        .await
                        .is_err()
                    {
                        break;
                    }
                }
            });

            let url = format!("{}/agent.v1.AgentService/Run", self.api_base);
            let request_id = generate_uuid();
            let response = client
                .post(url)
                .bearer_auth(access_token)
                .header("connect-accept-encoding", "gzip")
                .header("connect-protocol-version", "1")
                .header("content-type", "application/connect+proto")
                .header("user-agent", "connect-es/1.6.1")
                .header("x-cursor-client-version", CURSOR_CLIENT_VERSION)
                .header("x-cursor-client-type", "cli")
                .header("x-ghost-mode", "true")
                .header("x-request-id", request_id)
                .body(reqwest::Body::wrap_stream(body_stream))
                .send()
                .await
                .map_err(map_transport_error)?;

            match response.status() {
                StatusCode::OK => {}
                StatusCode::UNAUTHORIZED => {
                    heartbeat.abort();
                    return Err(CoreError::from_code(codes::AUTH_REAUTH_REQUIRED));
                }
                StatusCode::FORBIDDEN => {
                    heartbeat.abort();
                    return Err(CoreError::from_code(codes::PERMISSION_UPSTREAM_DENIED));
                }
                StatusCode::TOO_MANY_REQUESTS => {
                    heartbeat.abort();
                    return Err(CoreError::from_code(codes::QUOTA_EXCEEDED));
                }
                StatusCode::BAD_REQUEST => {
                    heartbeat.abort();
                    return Err(protocol_error());
                }
                status if status.is_server_error() => {
                    heartbeat.abort();
                    return Err(CoreError::from_code(codes::UPSTREAM_UNAVAILABLE));
                }
                _ => {
                    heartbeat.abort();
                    return Err(protocol_error());
                }
            }

            let mut stream = response.bytes_stream();
            let mut buffer: Vec<u8> = Vec::new();
            let mut full_text = String::new();
            let mut kv_blobs: std::collections::HashMap<Vec<u8>, Vec<u8>> =
                state.blobs.iter().cloned().collect();
            'stream: loop {
                if cancel.is_cancelled() {
                    heartbeat.abort();
                    return Err(chat_cancelled());
                }
                let chunk = tokio::select! {
                    chunk = stream.next() => chunk,
                    _ = tokio::time::sleep(Duration::from_millis(50)) => continue,
                };
                let Some(chunk) = chunk else {
                    break;
                };
                let bytes = chunk.map_err(map_transport_error)?;
                buffer.extend_from_slice(&bytes);
                while buffer.len() >= 5 {
                    let flags = buffer[0];
                    let length =
                        u32::from_be_bytes([buffer[1], buffer[2], buffer[3], buffer[4]]) as usize;
                    if buffer.len() < 5 + length {
                        break;
                    }
                    let mut body = buffer[5..5 + length].to_vec();
                    buffer.drain(..5 + length);
                    if flags & 0x02 != 0 {
                        check_trailer_error(&body)?;
                        continue;
                    }
                    if flags & 0x01 != 0 {
                        let mut decoder = flate2::read::GzDecoder::new(body.as_slice());
                        let mut decompressed = Vec::new();
                        std::io::Read::read_to_end(&mut decoder, &mut decompressed)
                            .map_err(|_| protocol_error())?;
                        body = decompressed;
                    }
                    let decoded = decode_chat_payload(&body)?;
                    if let Some(checkpoint) = decoded.checkpoint {
                        if checkpoint.len() > MAX_CURSOR_CHECKPOINT_BYTES {
                            return Err(protocol_error());
                        }
                        if !checkpoint.is_empty() {
                            state.checkpoint = checkpoint;
                        }
                    }
                    if decoded.respond_request_context {
                        body_sender
                            .send(request_context_response_frame())
                            .await
                            .map_err(|_| protocol_error())?;
                    }
                    for request in &decoded.tool_requests {
                        for response_frame in exec_response_frames(request)? {
                            body_sender
                                .send(response_frame)
                                .await
                                .map_err(|_| protocol_error())?;
                        }
                    }
                    for query in &decoded.interaction_queries {
                        body_sender
                            .send(interaction_response_frame(query))
                            .await
                            .map_err(|_| protocol_error())?;
                    }
                    for request in &decoded.kv_requests {
                        if let KvRequest::Set {
                            blob_id, blob_data, ..
                        } = request
                        {
                            remember_cursor_blob(
                                &mut kv_blobs,
                                blob_id.clone(),
                                blob_data.clone(),
                            )?;
                            state.blobs = kv_blobs
                                .iter()
                                .map(|(id, data)| (id.clone(), data.clone()))
                                .collect();
                        }
                        let response_frame = kv_response_frame(request, &kv_blobs);
                        body_sender
                            .send(response_frame)
                            .await
                            .map_err(|_| protocol_error())?;
                    }
                    for delta in decoded.deltas {
                        match &delta {
                            ChatDelta::Text(text) => full_text.push_str(text),
                            ChatDelta::Thinking(_) | ChatDelta::TurnUsage { .. } => {}
                        }
                        on_delta(delta);
                    }
                    if decoded.turn_ended {
                        break 'stream;
                    }
                }
            }
            heartbeat.abort();
            if cancel.is_cancelled() {
                return Err(chat_cancelled());
            }
            if full_text.is_empty() {
                return Err(protocol_error());
            }
            Ok(full_text)
        })?;
        Ok(full_text)
    }
}

fn check_trailer_error(payload: &[u8]) -> Result<(), CoreError> {
    let Ok(trailer) = serde_json::from_slice::<Value>(payload) else {
        return Err(protocol_error());
    };
    let Some(error) = trailer.get("error") else {
        return Err(protocol_error());
    };
    let code = error
        .get("code")
        .and_then(Value::as_str)
        .unwrap_or_default()
        .to_ascii_lowercase();
    let message = error
        .get("message")
        .and_then(Value::as_str)
        .unwrap_or_default();
    let debug = error
        .get("details")
        .and_then(Value::as_array)
        .and_then(|details| details.iter().find_map(|detail| detail.get("debug")));
    let debug_error = debug
        .and_then(|value| value.get("error"))
        .and_then(Value::as_str)
        .unwrap_or_default();
    let debug_details = debug.and_then(|value| value.get("details"));
    let title = debug_details
        .and_then(|details| details.get("title"))
        .and_then(Value::as_str)
        .unwrap_or_default();
    let detail = debug_details
        .and_then(|details| details.get("detail"))
        .and_then(Value::as_str)
        .unwrap_or_default();
    let context = format!("{message}\n{debug_error}\n{title}\n{detail}").to_ascii_lowercase();
    if context.contains("update required")
        || context.contains("no longer supported")
        || context.contains("update to the latest version")
    {
        return Err(CoreError::from_code(codes::UPSTREAM_CLIENT_OUTDATED));
    }
    if code == "unauthenticated" {
        return Err(CoreError::from_code(codes::AUTH_REAUTH_REQUIRED));
    }
    if code == "resource_exhausted" || code == "rate_limited" {
        return Err(CoreError::from_code(codes::QUOTA_EXCEEDED));
    }
    if code == "permission_denied" {
        return Err(CoreError::from_code(codes::PERMISSION_UPSTREAM_DENIED));
    }
    Err(protocol_error())
}

fn validate_cursor_state(state: &CursorTurnState) -> Result<(), CoreError> {
    if state.checkpoint.len() > MAX_CURSOR_CHECKPOINT_BYTES {
        return Err(protocol_error());
    }
    let mut blobs = std::collections::HashMap::new();
    for (blob_id, blob_data) in &state.blobs {
        remember_cursor_blob(&mut blobs, blob_id.clone(), blob_data.clone())?;
    }
    Ok(())
}

fn remember_cursor_blob(
    blobs: &mut std::collections::HashMap<Vec<u8>, Vec<u8>>,
    blob_id: Vec<u8>,
    blob_data: Vec<u8>,
) -> Result<(), CoreError> {
    if blob_id.len() > MAX_CURSOR_BLOB_ID_BYTES || blob_data.len() > MAX_CURSOR_BLOB_BYTES {
        return Err(protocol_error());
    }
    let previous = blobs.get(&blob_id).map(Vec::len).unwrap_or(0);
    let total = blobs
        .values()
        .map(Vec::len)
        .sum::<usize>()
        .saturating_sub(previous)
        .saturating_add(blob_data.len());
    let count = blobs.len() + usize::from(!blobs.contains_key(&blob_id));
    if count > MAX_CURSOR_BLOBS || total > MAX_CURSOR_BLOB_TOTAL_BYTES {
        return Err(protocol_error());
    }
    blobs.insert(blob_id, blob_data);
    Ok(())
}

fn encode_chat_request(
    model_id: &str,
    conversation_id: &str,
    messages: &[ChatMessage],
    state: &CursorTurnState,
) -> Vec<u8> {
    let latest = messages
        .iter()
        .rev()
        .find(|message| message.role == "user")
        .map(|message| message.content.as_str())
        .unwrap_or("");
    let message_id = generate_uuid();

    let mut user_message = Vec::new();
    pb_string(&mut user_message, 1, latest);
    pb_string(&mut user_message, 2, &message_id);
    pb_bytes(&mut user_message, 3, &[]);
    // AgentMode::ASK keeps plain chat responses free of workspace tools.
    pb_varint(&mut user_message, 4, 2);

    let mut user_action = Vec::new();
    pb_message(&mut user_action, 1, &user_message);

    let mut action = Vec::new();
    pb_message(&mut action, 1, &user_action);

    let (route_model_id, max_mode) = split_max_mode_model_id(model_id);
    let max_mode_flag = u64::from(max_mode);
    let mut requested_model = Vec::new();
    pb_string(&mut requested_model, 1, route_model_id);
    if max_mode {
        pb_varint(&mut requested_model, 2, max_mode_flag);
    }

    let mut model_details = Vec::new();
    pb_string(&mut model_details, 1, route_model_id);
    pb_varint(&mut model_details, 7, max_mode_flag);

    let mut run_request = Vec::new();
    let cursor_conversation_id = cursor_uuid(conversation_id);
    pb_bytes(&mut run_request, 1, &state.checkpoint);
    pb_message(&mut run_request, 2, &action);
    pb_bytes(&mut run_request, 4, &[]);
    pb_string(&mut run_request, 5, &cursor_conversation_id);
    pb_message(&mut run_request, 9, &requested_model);
    pb_varint(&mut run_request, 12, 0);
    pb_message(&mut run_request, 15, &model_details);
    pb_string(&mut run_request, 16, &cursor_conversation_id);
    pb_string(&mut run_request, 25, &generate_uuid());
    pb_varint(&mut run_request, 34, 0);
    for (blob_id, blob_data) in &state.blobs {
        let mut entry = Vec::new();
        pb_bytes(&mut entry, 1, blob_id);
        pb_bytes(&mut entry, 2, blob_data);
        pb_message(&mut run_request, 17, &entry);
    }

    let mut client_message = Vec::new();
    pb_message(&mut client_message, 1, &run_request);

    let mut frame = Vec::with_capacity(client_message.len() + 5);
    frame.push(0);
    frame.extend_from_slice(&(client_message.len() as u32).to_be_bytes());
    frame.extend_from_slice(&client_message);
    frame
}

fn cursor_uuid(value: &str) -> String {
    if value.len() == 32 && value.bytes().all(|byte| byte.is_ascii_hexdigit()) {
        format!(
            "{}-{}-{}-{}-{}",
            &value[0..8],
            &value[8..12],
            &value[12..16],
            &value[16..20],
            &value[20..32]
        )
    } else {
        value.to_string()
    }
}

fn pb_key(out: &mut Vec<u8>, field: u32, wire: u8) {
    encode_varint_into(out, (u64::from(field) << 3) | u64::from(wire));
}

fn pb_varint(out: &mut Vec<u8>, field: u32, value: u64) {
    pb_key(out, field, 0);
    encode_varint_into(out, value);
}

fn pb_bytes(out: &mut Vec<u8>, field: u32, value: &[u8]) {
    pb_key(out, field, 2);
    encode_varint_into(out, value.len() as u64);
    out.extend_from_slice(value);
}

fn pb_string(out: &mut Vec<u8>, field: u32, value: &str) {
    pb_bytes(out, field, value.as_bytes());
}

fn pb_message(out: &mut Vec<u8>, field: u32, value: &[u8]) {
    pb_bytes(out, field, value);
}

fn encode_varint_into(out: &mut Vec<u8>, mut value: u64) {
    while value >= 0x80 {
        out.push((value as u8 & 0x7f) | 0x80);
        value >>= 7;
    }
    out.push(value as u8);
}

fn decode_varint(data: &[u8], pos: &mut usize) -> Option<u64> {
    let mut result = 0u64;
    let mut shift = 0u32;
    while *pos < data.len() && shift < 64 {
        let byte = data[*pos];
        *pos += 1;
        result |= u64::from(byte & 0x7f) << shift;
        if byte & 0x80 == 0 {
            return Some(result);
        }
        shift += 7;
    }
    None
}

#[derive(Default)]
struct DecodedAgentPayload {
    deltas: Vec<ChatDelta>,
    respond_request_context: bool,
    tool_requests: Vec<ToolRequest>,
    interaction_queries: Vec<InteractionQuery>,
    kv_requests: Vec<KvRequest>,
    checkpoint: Option<Vec<u8>>,
    turn_ended: bool,
}

struct ToolRequest {
    id: u64,
    exec_id: String,
    field: u32,
    args: Vec<u8>,
}

struct InteractionQuery {
    id: u64,
    field: u32,
}

enum KvRequest {
    Get {
        id: u64,
        blob_id: Vec<u8>,
    },
    Set {
        id: u64,
        blob_id: Vec<u8>,
        blob_data: Vec<u8>,
    },
}

fn connect_frame(mut client_message: Vec<u8>) -> Vec<u8> {
    let mut frame = Vec::with_capacity(client_message.len() + 5);
    frame.push(0);
    frame.extend_from_slice(&(client_message.len() as u32).to_be_bytes());
    frame.append(&mut client_message);
    frame
}

fn request_context_response_frame() -> Vec<u8> {
    let mut success = Vec::new();
    pb_bytes(&mut success, 1, &[]);
    let mut result = Vec::new();
    pb_message(&mut result, 1, &success);
    let mut exec_client_message = Vec::new();
    pb_message(&mut exec_client_message, 10, &result);
    let mut client_message = Vec::new();
    pb_message(&mut client_message, 2, &exec_client_message);
    connect_frame(client_message)
}

const TOOL_UNAVAILABLE: &str = "This tool is not available in the mobile client.";
const INTERACTION_UNAVAILABLE: &str = "This interaction is not available in the mobile client.";

fn exec_response_frames(request: &ToolRequest) -> Result<Vec<Vec<u8>>, CoreError> {
    let args = request.args.as_slice();
    let (result_field, result) = match request.field {
        2 | 52 => (shell_result_field(request.field), shell_rejected(args)?),
        3 => (3, path_error(args, 5)?),
        4 => (4, path_error(args, 7)?),
        5 | 11 | 17 | 36 | 38 | 53 | 54 => (request.field, message_error(2, TOOL_UNAVAILABLE)),
        7 | 8 | 20 | 29 => (request.field, path_error(args, 2)?),
        9 => (9, path_rejected(args)?),
        14 => (14, shell_stream_rejected(args)?),
        16 => (16, background_shell_error(args)?),
        18 => (18, read_mcp_resource_rejected(args)?),
        21..=23 => (
            request.field,
            message_error(error_field(request.field), TOOL_UNAVAILABLE),
        ),
        28 => (28, nested_error(2, 2, TOOL_UNAVAILABLE)),
        37 => (37, nested_error(4, 2, TOOL_UNAVAILABLE)),
        27 => (27, Vec::new()),
        30 | 31 => (request.field, status_not_found()),
        40 => (40, path_error(args, 2)?),
        41..=43 => (request.field, Vec::new()),
        44 => (44, Vec::new()),
        45 => (46, message_error(2, TOOL_UNAVAILABLE)),
        46 => (47, message_error(2, TOOL_UNAVAILABLE)),
        47 => (48, message_error(2, TOOL_UNAVAILABLE)),
        48 => (49, message_error(3, TOOL_UNAVAILABLE)),
        49 => (50, message_error(2, TOOL_UNAVAILABLE)),
        50 => (51, message_error(2, TOOL_UNAVAILABLE)),
        51 => (52, message_error(2, TOOL_UNAVAILABLE)),
        _ => return Ok(vec![exec_throw_frame(request.id, TOOL_UNAVAILABLE)]),
    };
    let mut frames = vec![exec_client_frame(request, result_field, &result)];
    if request.field == 14 {
        frames.push(exec_stream_close_frame(request.id));
    }
    Ok(frames)
}

fn shell_result_field(request_field: u32) -> u32 {
    if request_field == 52 {
        55
    } else {
        request_field
    }
}

fn error_field(request_field: u32) -> u32 {
    match request_field {
        21 | 37 => 4,
        _ => 2,
    }
}

fn shell_rejected(args: &[u8]) -> Result<Vec<u8>, CoreError> {
    let command = bytes_as_string(parse_bytes_field(args, 1)?.as_deref());
    let working_directory = bytes_as_string(parse_bytes_field(args, 2)?.as_deref());
    let mut rejected = Vec::new();
    pb_string(&mut rejected, 1, &command);
    pb_string(&mut rejected, 2, &working_directory);
    pb_string(&mut rejected, 3, TOOL_UNAVAILABLE);
    let mut result = Vec::new();
    pb_message(&mut result, 4, &rejected);
    Ok(result)
}

fn shell_stream_rejected(args: &[u8]) -> Result<Vec<u8>, CoreError> {
    let command = bytes_as_string(parse_bytes_field(args, 1)?.as_deref());
    let working_directory = bytes_as_string(parse_bytes_field(args, 2)?.as_deref());
    let mut rejected = Vec::new();
    pb_string(&mut rejected, 1, &command);
    pb_string(&mut rejected, 2, &working_directory);
    pb_string(&mut rejected, 3, TOOL_UNAVAILABLE);
    pb_varint(&mut rejected, 4, 1);
    let mut stream = Vec::new();
    pb_message(&mut stream, 5, &rejected);
    Ok(stream)
}

fn path_error(args: &[u8], error_field: u32) -> Result<Vec<u8>, CoreError> {
    let location = bytes_as_string(parse_bytes_field(args, 1)?.as_deref());
    let mut error = Vec::new();
    pb_string(&mut error, 1, &location);
    pb_string(&mut error, 2, TOOL_UNAVAILABLE);
    let mut result = Vec::new();
    pb_message(&mut result, error_field, &error);
    Ok(result)
}

fn path_rejected(args: &[u8]) -> Result<Vec<u8>, CoreError> {
    let path = bytes_as_string(parse_bytes_field(args, 1)?.as_deref());
    let mut rejected = Vec::new();
    pb_string(&mut rejected, 1, &path);
    pb_string(&mut rejected, 2, TOOL_UNAVAILABLE);
    let mut result = Vec::new();
    pb_message(&mut result, 3, &rejected);
    Ok(result)
}

fn background_shell_error(args: &[u8]) -> Result<Vec<u8>, CoreError> {
    let command = bytes_as_string(parse_bytes_field(args, 1)?.as_deref());
    let working_directory = bytes_as_string(parse_bytes_field(args, 2)?.as_deref());
    let mut error = Vec::new();
    pb_string(&mut error, 1, &command);
    pb_string(&mut error, 2, &working_directory);
    pb_string(&mut error, 3, TOOL_UNAVAILABLE);
    let mut result = Vec::new();
    pb_message(&mut result, 2, &error);
    Ok(result)
}

fn read_mcp_resource_rejected(args: &[u8]) -> Result<Vec<u8>, CoreError> {
    let uri = bytes_as_string(parse_bytes_field(args, 2)?.as_deref());
    let mut rejected = Vec::new();
    pb_string(&mut rejected, 1, &uri);
    pb_string(&mut rejected, 2, TOOL_UNAVAILABLE);
    let mut result = Vec::new();
    pb_message(&mut result, 3, &rejected);
    Ok(result)
}

fn message_error(error_field: u32, message: &str) -> Vec<u8> {
    nested_error(error_field, 1, message)
}

fn nested_error(result_field: u32, message_field: u32, message: &str) -> Vec<u8> {
    let mut error = Vec::new();
    pb_string(&mut error, message_field, message);
    let mut result = Vec::new();
    pb_message(&mut result, result_field, &error);
    result
}

fn status_not_found() -> Vec<u8> {
    let mut result = Vec::new();
    pb_varint(&mut result, 1, 2);
    result
}

fn exec_client_frame(request: &ToolRequest, result_field: u32, result: &[u8]) -> Vec<u8> {
    let mut exec_client_message = Vec::new();
    pb_varint(&mut exec_client_message, 1, request.id);
    if !request.exec_id.is_empty() {
        pb_string(&mut exec_client_message, 15, &request.exec_id);
    }
    pb_message(&mut exec_client_message, result_field, result);
    let mut client_message = Vec::new();
    pb_message(&mut client_message, 2, &exec_client_message);
    connect_frame(client_message)
}

fn exec_stream_close_frame(id: u64) -> Vec<u8> {
    let mut close = Vec::new();
    pb_varint(&mut close, 1, id);
    let mut control = Vec::new();
    pb_message(&mut control, 1, &close);
    let mut client_message = Vec::new();
    pb_message(&mut client_message, 5, &control);
    connect_frame(client_message)
}

fn exec_throw_frame(id: u64, message: &str) -> Vec<u8> {
    let mut thrown = Vec::new();
    pb_varint(&mut thrown, 1, id);
    pb_string(&mut thrown, 2, message);
    let mut control = Vec::new();
    pb_message(&mut control, 2, &thrown);
    let mut client_message = Vec::new();
    pb_message(&mut client_message, 5, &control);
    connect_frame(client_message)
}

fn interaction_response_frame(query: &InteractionQuery) -> Vec<u8> {
    let response = match query.field {
        2 | 4 | 9 | 11 | 12 | 14 => rejected_interaction(2, INTERACTION_UNAVAILABLE),
        10 => rejected_interaction(3, INTERACTION_UNAVAILABLE),
        3 => ask_question_rejected(INTERACTION_UNAVAILABLE),
        7 => create_plan_error(INTERACTION_UNAVAILABLE),
        8 => {
            let mut success = Vec::new();
            pb_message(&mut success, 1, &[]);
            success
        }
        13 => replace_env_failure(INTERACTION_UNAVAILABLE),
        _ => rejected_interaction(2, INTERACTION_UNAVAILABLE),
    };
    let mut interaction_response = Vec::new();
    pb_varint(&mut interaction_response, 1, query.id);
    pb_message(&mut interaction_response, query.field, &response);
    let mut client_message = Vec::new();
    pb_message(&mut client_message, 6, &interaction_response);
    connect_frame(client_message)
}

fn rejected_interaction(rejected_field: u32, reason: &str) -> Vec<u8> {
    let mut rejected = Vec::new();
    pb_string(&mut rejected, 1, reason);
    let mut response = Vec::new();
    pb_message(&mut response, rejected_field, &rejected);
    response
}

fn ask_question_rejected(reason: &str) -> Vec<u8> {
    let mut rejected = Vec::new();
    pb_string(&mut rejected, 1, reason);
    let mut result = Vec::new();
    pb_message(&mut result, 3, &rejected);
    let mut response = Vec::new();
    pb_message(&mut response, 1, &result);
    response
}

fn create_plan_error(message: &str) -> Vec<u8> {
    let mut error = Vec::new();
    pb_string(&mut error, 1, message);
    let mut result = Vec::new();
    pb_message(&mut result, 2, &error);
    let mut response = Vec::new();
    pb_message(&mut response, 1, &result);
    response
}

fn replace_env_failure(message: &str) -> Vec<u8> {
    let mut failure = Vec::new();
    pb_string(&mut failure, 1, message);
    let mut response = Vec::new();
    pb_message(&mut response, 2, &failure);
    response
}

fn bytes_as_string(value: Option<&[u8]>) -> String {
    value
        .map(|bytes| String::from_utf8_lossy(bytes).into_owned())
        .unwrap_or_default()
}

fn kv_response_frame(
    request: &KvRequest,
    blobs: &std::collections::HashMap<Vec<u8>, Vec<u8>>,
) -> Vec<u8> {
    let (id, blob_id, set_data) = match request {
        KvRequest::Get { id, blob_id } => (*id, blob_id, None),
        KvRequest::Set {
            id,
            blob_id,
            blob_data,
        } => (*id, blob_id, Some(blob_data)),
    };
    let mut kv_client_message = Vec::new();
    pb_varint(&mut kv_client_message, 1, id);
    if set_data.is_some() {
        pb_message(&mut kv_client_message, 3, &[]);
    } else if let Some(blob_data) = blobs.get(blob_id) {
        let mut result = Vec::new();
        pb_bytes(&mut result, 1, blob_data);
        pb_message(&mut kv_client_message, 2, &result);
    } else {
        let mut error = Vec::new();
        pb_string(&mut error, 1, "blob not available");
        let mut result = Vec::new();
        pb_message(&mut result, 2, &error);
        pb_message(&mut kv_client_message, 2, &result);
    }
    let mut client_message = Vec::new();
    pb_message(&mut client_message, 3, &kv_client_message);
    connect_frame(client_message)
}

fn decode_chat_payload(payload: &[u8]) -> Result<DecodedAgentPayload, CoreError> {
    let mut decoded = DecodedAgentPayload::default();
    decode_agent_message(payload, &mut decoded)?;
    Ok(decoded)
}

fn decode_agent_message(
    payload: &[u8],
    decoded: &mut DecodedAgentPayload,
) -> Result<(), CoreError> {
    let mut pos = 0usize;
    while pos < payload.len() {
        let key = decode_varint(payload, &mut pos).ok_or_else(protocol_error)?;
        let field = (key >> 3) as u32;
        let wire = (key & 7) as u8;
        match wire {
            0 => {
                decode_varint(payload, &mut pos).ok_or_else(protocol_error)?;
            }
            1 => {
                pos = pos.checked_add(8).ok_or_else(protocol_error)?;
                if pos > payload.len() {
                    return Err(protocol_error());
                }
            }
            2 => {
                let len = decode_varint(payload, &mut pos).ok_or_else(protocol_error)? as usize;
                let end = pos.checked_add(len).ok_or_else(protocol_error)?;
                if end > payload.len() {
                    return Err(protocol_error());
                }
                let sub = &payload[pos..end];
                pos = end;
                if field == 1 {
                    decode_interaction_update(sub, decoded)?;
                } else if field == 2 {
                    decode_exec_server_message(sub, decoded)?;
                } else if field == 3 {
                    decoded.checkpoint = Some(sub.to_vec());
                } else if field == 4 {
                    decode_kv_server_message(sub, decoded)?;
                } else if field == 7 {
                    decode_interaction_query(sub, decoded)?;
                }
            }
            5 => {
                pos = pos.checked_add(4).ok_or_else(protocol_error)?;
                if pos > payload.len() {
                    return Err(protocol_error());
                }
            }
            _ => return Err(protocol_error()),
        }
    }
    Ok(())
}

fn decode_exec_server_message(
    payload: &[u8],
    decoded: &mut DecodedAgentPayload,
) -> Result<(), CoreError> {
    let mut id = 0u64;
    let mut exec_id = String::new();
    let mut tool_requests: Vec<(u32, Vec<u8>)> = Vec::new();
    let mut pos = 0usize;
    while pos < payload.len() {
        let key = decode_varint(payload, &mut pos).ok_or_else(protocol_error)?;
        let field = (key >> 3) as u32;
        let wire = (key & 7) as u8;
        match wire {
            0 => {
                let value = decode_varint(payload, &mut pos).ok_or_else(protocol_error)?;
                if field == 1 {
                    id = value;
                }
            }
            1 => {
                pos = pos.checked_add(8).ok_or_else(protocol_error)?;
                if pos > payload.len() {
                    return Err(protocol_error());
                }
            }
            2 => {
                let len = decode_varint(payload, &mut pos).ok_or_else(protocol_error)? as usize;
                let end = pos.checked_add(len).ok_or_else(protocol_error)?;
                if end > payload.len() {
                    return Err(protocol_error());
                }
                let sub = &payload[pos..end];
                pos = end;
                if field == 15 {
                    exec_id = String::from_utf8_lossy(sub).into_owned();
                } else if field == 10 {
                    decoded.respond_request_context = true;
                } else if field != 19 && field != 57 {
                    // Span context and machine id are metadata. Every other
                    // length-delimited field is a tool request the server waits on.
                    tool_requests.push((field, sub.to_vec()));
                }
            }
            5 => {
                pos = pos.checked_add(4).ok_or_else(protocol_error)?;
                if pos > payload.len() {
                    return Err(protocol_error());
                }
            }
            _ => return Err(protocol_error()),
        }
    }
    for (field, args) in tool_requests {
        decoded.tool_requests.push(ToolRequest {
            id,
            exec_id: exec_id.clone(),
            field,
            args,
        });
    }
    Ok(())
}

fn decode_interaction_query(
    payload: &[u8],
    decoded: &mut DecodedAgentPayload,
) -> Result<(), CoreError> {
    let mut id = 0u64;
    let mut query_field = None;
    let mut pos = 0usize;
    while pos < payload.len() {
        let key = decode_varint(payload, &mut pos).ok_or_else(protocol_error)?;
        let field = (key >> 3) as u32;
        let wire = (key & 7) as u8;
        match wire {
            0 => {
                let value = decode_varint(payload, &mut pos).ok_or_else(protocol_error)?;
                if field == 1 {
                    id = value;
                }
            }
            1 => {
                pos = pos.checked_add(8).ok_or_else(protocol_error)?;
                if pos > payload.len() {
                    return Err(protocol_error());
                }
            }
            2 => {
                let len = decode_varint(payload, &mut pos).ok_or_else(protocol_error)? as usize;
                let end = pos.checked_add(len).ok_or_else(protocol_error)?;
                if end > payload.len() {
                    return Err(protocol_error());
                }
                pos = end;
                if field != 1 {
                    query_field = Some(field);
                }
            }
            5 => {
                pos = pos.checked_add(4).ok_or_else(protocol_error)?;
                if pos > payload.len() {
                    return Err(protocol_error());
                }
            }
            _ => return Err(protocol_error()),
        }
    }
    if let Some(field) = query_field {
        decoded
            .interaction_queries
            .push(InteractionQuery { id, field });
    }
    Ok(())
}

fn parse_bytes_field(payload: &[u8], wanted: u32) -> Result<Option<Vec<u8>>, CoreError> {
    let mut pos = 0usize;
    while pos < payload.len() {
        let key = decode_varint(payload, &mut pos).ok_or_else(protocol_error)?;
        let field = (key >> 3) as u32;
        let wire = (key & 7) as u8;
        match wire {
            0 => {
                decode_varint(payload, &mut pos).ok_or_else(protocol_error)?;
            }
            1 => {
                pos = pos.checked_add(8).ok_or_else(protocol_error)?;
                if pos > payload.len() {
                    return Err(protocol_error());
                }
            }
            2 => {
                let len = decode_varint(payload, &mut pos).ok_or_else(protocol_error)? as usize;
                let end = pos.checked_add(len).ok_or_else(protocol_error)?;
                if end > payload.len() {
                    return Err(protocol_error());
                }
                let sub = &payload[pos..end];
                pos = end;
                if field == wanted {
                    return Ok(Some(sub.to_vec()));
                }
            }
            5 => {
                pos = pos.checked_add(4).ok_or_else(protocol_error)?;
                if pos > payload.len() {
                    return Err(protocol_error());
                }
            }
            _ => return Err(protocol_error()),
        }
    }
    Ok(None)
}

fn decode_kv_server_message(
    payload: &[u8],
    decoded: &mut DecodedAgentPayload,
) -> Result<(), CoreError> {
    let mut pos = 0usize;
    let mut id = 0u64;
    let mut get_blob_id: Option<Vec<u8>> = None;
    let mut set_blob: Option<(Vec<u8>, Vec<u8>)> = None;
    while pos < payload.len() {
        let key = decode_varint(payload, &mut pos).ok_or_else(protocol_error)?;
        let field = (key >> 3) as u32;
        let wire = (key & 7) as u8;
        match wire {
            0 => {
                let value = decode_varint(payload, &mut pos).ok_or_else(protocol_error)?;
                if field == 1 {
                    id = value;
                }
            }
            1 => {
                pos = pos.checked_add(8).ok_or_else(protocol_error)?;
                if pos > payload.len() {
                    return Err(protocol_error());
                }
            }
            2 => {
                let len = decode_varint(payload, &mut pos).ok_or_else(protocol_error)? as usize;
                let end = pos.checked_add(len).ok_or_else(protocol_error)?;
                if end > payload.len() {
                    return Err(protocol_error());
                }
                let sub = &payload[pos..end];
                pos = end;
                if field == 2 {
                    get_blob_id = parse_bytes_field(sub, 1)?;
                } else if field == 3 {
                    set_blob = Some((
                        parse_bytes_field(sub, 1)?.unwrap_or_default(),
                        parse_bytes_field(sub, 2)?.unwrap_or_default(),
                    ));
                }
            }
            5 => {
                pos = pos.checked_add(4).ok_or_else(protocol_error)?;
                if pos > payload.len() {
                    return Err(protocol_error());
                }
            }
            _ => return Err(protocol_error()),
        }
    }
    if let Some(blob_id) = get_blob_id {
        decoded.kv_requests.push(KvRequest::Get { id, blob_id });
    } else if let Some((blob_id, blob_data)) = set_blob {
        decoded.kv_requests.push(KvRequest::Set {
            id,
            blob_id,
            blob_data,
        });
    }
    Ok(())
}

fn decode_interaction_update(
    payload: &[u8],
    decoded: &mut DecodedAgentPayload,
) -> Result<(), CoreError> {
    let mut pos = 0usize;
    while pos < payload.len() {
        let key = decode_varint(payload, &mut pos).ok_or_else(protocol_error)?;
        let field = (key >> 3) as u32;
        let wire = (key & 7) as u8;
        match wire {
            0 => {
                decode_varint(payload, &mut pos).ok_or_else(protocol_error)?;
            }
            1 => {
                pos = pos.checked_add(8).ok_or_else(protocol_error)?;
                if pos > payload.len() {
                    return Err(protocol_error());
                }
            }
            2 => {
                let len = decode_varint(payload, &mut pos).ok_or_else(protocol_error)? as usize;
                let end = pos.checked_add(len).ok_or_else(protocol_error)?;
                if end > payload.len() {
                    return Err(protocol_error());
                }
                let sub = &payload[pos..end];
                pos = end;
                if field == 1 {
                    if let Some(text) = decode_nested_string(sub, 1)? {
                        if !text.is_empty() {
                            decoded.deltas.push(ChatDelta::Text(text));
                        }
                    }
                } else if field == 4 {
                    if let Some(text) = decode_nested_string(sub, 1)? {
                        if !text.is_empty() {
                            decoded.deltas.push(ChatDelta::Thinking(text));
                        }
                    }
                } else if field == 14 {
                    let (input_tokens, output_tokens) = decode_turn_usage(sub)?;
                    decoded.turn_ended = true;
                    decoded.deltas.push(ChatDelta::TurnUsage {
                        input_tokens,
                        output_tokens,
                        cache_read_tokens: None,
                    });
                }
            }
            5 => {
                pos = pos.checked_add(4).ok_or_else(protocol_error)?;
                if pos > payload.len() {
                    return Err(protocol_error());
                }
            }
            _ => return Err(protocol_error()),
        }
    }
    Ok(())
}

fn decode_turn_usage(data: &[u8]) -> Result<(Option<u64>, Option<u64>), CoreError> {
    let mut pos = 0usize;
    let mut input_tokens = None;
    let mut output_tokens = None;
    while pos < data.len() {
        let key = decode_varint(data, &mut pos).ok_or_else(protocol_error)?;
        let field = (key >> 3) as u32;
        let wire = (key & 7) as u8;
        match wire {
            0 => {
                let value = decode_varint(data, &mut pos).ok_or_else(protocol_error)?;
                if field == 1 {
                    input_tokens = Some(value);
                } else if field == 2 {
                    output_tokens = Some(value);
                }
            }
            1 => {
                pos = pos.checked_add(8).ok_or_else(protocol_error)?;
                if pos > data.len() {
                    return Err(protocol_error());
                }
            }
            2 => {
                let len = decode_varint(data, &mut pos).ok_or_else(protocol_error)? as usize;
                let end = pos.checked_add(len).ok_or_else(protocol_error)?;
                if end > data.len() {
                    return Err(protocol_error());
                }
                pos = end;
            }
            5 => {
                pos = pos.checked_add(4).ok_or_else(protocol_error)?;
                if pos > data.len() {
                    return Err(protocol_error());
                }
            }
            _ => return Err(protocol_error()),
        }
    }
    Ok((input_tokens, output_tokens))
}

fn decode_nested_string(data: &[u8], wanted: u32) -> Result<Option<String>, CoreError> {
    let mut pos = 0usize;
    while pos < data.len() {
        let key = decode_varint(data, &mut pos).ok_or_else(protocol_error)?;
        let field = (key >> 3) as u32;
        let wire = (key & 7) as u8;
        match wire {
            0 => {
                decode_varint(data, &mut pos).ok_or_else(protocol_error)?;
            }
            1 => {
                pos = pos.checked_add(8).ok_or_else(protocol_error)?;
                if pos > data.len() {
                    return Err(protocol_error());
                }
            }
            2 => {
                let len = decode_varint(data, &mut pos).ok_or_else(protocol_error)? as usize;
                let end = pos.checked_add(len).ok_or_else(protocol_error)?;
                if end > data.len() {
                    return Err(protocol_error());
                }
                let sub = &data[pos..end];
                pos = end;
                if field == wanted {
                    return String::from_utf8(sub.to_vec())
                        .map(Some)
                        .map_err(|_| protocol_error());
                }
            }
            5 => {
                pos = pos.checked_add(4).ok_or_else(protocol_error)?;
                if pos > data.len() {
                    return Err(protocol_error());
                }
            }
            _ => return Err(protocol_error()),
        }
    }
    Ok(None)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::{Read, Write};
    use std::net::TcpListener;
    use std::thread;

    fn spawn_once(status: &str, body: &'static str) -> String {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let address = listener.local_addr().unwrap();
        let status = status.to_string();
        thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut buffer = [0u8; 4096];
                let _ = stream.read(&mut buffer);
                let response = format!(
                    "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                    body.len()
                );
                let _ = stream.write_all(response.as_bytes());
            }
        });
        format!("http://{address}")
    }

    #[test]
    fn pkce_matches_rfc7636_vector() {
        // RFC 7636 Appendix B test vector.
        assert_eq!(
            pkce_challenge("dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"),
            "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM"
        );
    }

    #[test]
    fn login_url_contains_pkce_and_correlation() {
        let url = login_url("https://cursor.com/", "chal", "uuid-1");
        assert!(url.starts_with("https://cursor.com/loginDeepControl?"));
        assert!(url.contains("challenge=chal"));
        assert!(url.contains("uuid=uuid-1"));
        assert!(url.contains("mode=login"));
        assert!(url.contains("redirectTarget=cli"));
    }

    #[test]
    fn parses_picker_models_and_filters_non_picker_entries() {
        let body = serde_json::json!({
            "models": [
                {
                    "name": "claude-4-sonnet",
                    "clientDisplayName": "Claude Sonnet 4",
                    "supportsThinking": true,
                    "supportsImages": true,
                    "variants": [
                        {"legacySlug": "claude-4-sonnet"},
                        {"legacySlug": "claude-4-sonnet-high"}
                    ]
                },
                {"name": "hidden-model", "isHidden": true},
                {"name": "chat-only", "isChatOnly": true},
                {"name": "cmd-k-only", "onlySupportsCmdK": true},
                {"name": "no-agent", "supportsAgent": false},
                {"name": "claude-haiku-4-5", "variants": [{"legacySlug": "claude-haiku-4-5"}]}
            ]
        });
        let models = parse_picker_models(&body).unwrap();
        assert_eq!(models.len(), 1);
        assert_eq!(models[0].name, "claude-4-sonnet");
        assert_eq!(models[0].display_name, "Claude Sonnet 4");
        assert!(models[0].supports_thinking);
        assert!(models[0].supports_images);
        assert_eq!(models[0].variants.len(), 2);
        assert_eq!(models[0].context_token_limit, None);
        assert_eq!(models[0].price_milli, None);
    }

    #[test]
    fn parses_picker_context_limit_and_price() {
        let body = serde_json::json!({
            "models": [{
                "name": "claude-4-sonnet",
                "contextTokenLimit": 200000,
                "contextTokenLimitForMaxMode": 1000000,
                "price": 2.5,
                "variants": [{"legacySlug": "claude-4-sonnet"}]
            }]
        });
        let models = parse_picker_models(&body).unwrap();
        assert_eq!(models[0].context_token_limit, Some(200_000));
        assert_eq!(models[0].context_token_limit_max, Some(1_000_000));
        assert_eq!(models[0].price_milli, Some(2500));

        let text = serde_json::json!({
            "models": [{"name": "fast-model", "multiplier": "0.5x"}]
        });
        let models = parse_picker_models(&text).unwrap();
        assert_eq!(models[0].price_milli, Some(500));
    }

    #[test]
    fn splits_context_variants_and_synthesizes_max_mode() {
        let body = serde_json::json!({
            "models": [
                {
                    "name": "aws-bedrock-ergo-1-0-medium",
                    "clientDisplayName": "Amazon Ergo",
                    "contextTokenLimit": 300000,
                    "contextTokenLimitForMaxMode": 1000000,
                    "variants": [
                        {
                            "legacySlug": "aws-bedrock-ergo-1-0-medium",
                            "parameterValues": [{"id": "context", "value": "300k"}]
                        },
                        {
                            "legacySlug": "aws-bedrock-ergo-1-0-medium",
                            "isMaxMode": true,
                            "parameterValues": [{"id": "context", "value": "1m"}]
                        }
                    ]
                },
                {
                    "name": "grok-4.7-low",
                    "clientDisplayName": "Grok 4.7",
                    "contextTokenLimit": 256000,
                    "contextTokenLimitForMaxMode": 500000,
                    "variants": [{
                        "legacySlug": "grok-4.7-low",
                        "parameterValues": [
                            {"id": "context", "value": "256k"},
                            {"id": "reasoning_effort", "value": "low"}
                        ]
                    }]
                }
            ]
        });
        let picker = parse_picker_models(&body).unwrap();
        let usable: std::collections::HashSet<&str> =
            ["aws-bedrock-ergo-1-0-medium", "grok-4.7-low"]
                .into_iter()
                .collect();
        let models = select_models(picker, &usable);
        let ids: Vec<&str> = models.iter().map(|model| model.id.as_str()).collect();
        assert_eq!(
            ids,
            vec![
                "aws-bedrock-ergo-1-0-medium",
                "aws-bedrock-ergo-1-0-medium@max",
                "grok-4.7-low",
                "grok-4.7-low@max"
            ]
        );
        let limits: Vec<Option<u32>> = models
            .iter()
            .map(|model| model.context_token_limit)
            .collect();
        assert_eq!(
            limits,
            vec![Some(300_000), Some(1_000_000), Some(256_000), Some(500_000)]
        );
        assert_eq!(context_tokens_from_str("1m"), Some(1_000_000));
        assert_eq!(context_tokens_from_str("256k"), Some(256_000));
        assert_eq!(context_tokens_from_str(""), None);
        assert_eq!(
            split_max_mode_model_id("grok-4.7-low@max"),
            ("grok-4.7-low", true)
        );
        assert_eq!(
            split_max_mode_model_id("grok-4.7-low"),
            ("grok-4.7-low", false)
        );
    }

    #[test]
    fn chat_request_sets_max_mode_for_max_models() {
        let messages = [ChatMessage {
            role: "user".to_string(),
            content: "hello".to_string(),
        }];
        let state = CursorTurnState::default();
        let base = encode_chat_request("grok-4.7-low", "conv", &messages, &state);
        let max = encode_chat_request("grok-4.7-low@max", "conv", &messages, &state);
        let base_payload = &base[5..];
        let max_payload = &max[5..];
        assert!(max_payload
            .windows(12)
            .any(|window| window == b"grok-4.7-low"));
        assert!(!max_payload
            .windows(16)
            .any(|window| window == b"grok-4.7-low@max"));
        assert!(max_payload.windows(2).any(|window| window == [0x38, 0x01]));
        assert!(!base_payload.windows(2).any(|window| window == [0x38, 0x01]));
    }

    #[test]
    fn parses_usable_models_json_and_deduplicates() {
        let body = serde_json::json!({
            "models": [
                {"modelId": "auto", "displayModelId": "default", "displayName": "Auto"},
                {"modelId": "auto", "displayModelId": "default", "displayName": "Auto"},
                {"modelId": "gpt-5"}
            ]
        });
        let models = parse_usable_models_json(&body).unwrap();
        assert_eq!(models.len(), 2);
        assert_eq!(models[0].model_id, "auto");
        assert_eq!(models[0].display_model_id.as_deref(), Some("default"));
        assert_eq!(models[0].display_name, "Auto");
        assert_eq!(models[1].display_name, "gpt-5");
    }

    #[test]
    fn plan_name_prefers_dashboard_label_and_maps_membership() {
        assert_eq!(
            plan_name_from_dashboard(&serde_json::json!({"planInfo": {"planName": " Ultra "}}))
                .as_deref(),
            Some("Ultra")
        );
        assert_eq!(
            plan_name_from_membership(&serde_json::json!({"membershipType": "pro_plus"}))
                .as_deref(),
            Some("Pro+")
        );
        assert!(plan_name_from_dashboard(&serde_json::json!({"planInfo": {}})).is_none());
    }

    #[test]
    fn account_identity_prefers_email_then_username() {
        assert_eq!(
            account_identity_from_profile(&serde_json::json!({
                "email": " dev@example.com ",
                "name": "dev"
            }))
            .as_deref(),
            Some("dev@example.com")
        );
        assert_eq!(
            account_identity_from_profile(&serde_json::json!({"name": "dev"})).as_deref(),
            Some("dev")
        );
        assert!(
            account_identity_from_profile(&serde_json::json!({"email": "not-an-email"})).is_none()
        );
    }

    #[test]
    fn plan_usage_reads_cents_percents_and_cycle_end() {
        let usage = plan_usage_from_dashboard(&serde_json::json!({
            "billingCycleEnd": "1771077734000",
            "planUsage": {
                "totalSpend": 23222,
                "includedSpend": 23222,
                "limit": 40000,
                "autoPercentUsed": 12.5,
                "apiPercentUsed": 46.444,
                "totalPercentUsed": 58.055
            }
        }))
        .expect("usage");
        assert_eq!(usage.spend_cents, Some(23222));
        assert_eq!(usage.limit_cents, Some(40000));
        assert_eq!(usage.remaining_cents, Some(16778));
        assert_eq!(usage.total_percent, Some(58.055));
        assert_eq!(usage.auto_percent, Some(12.5));
        assert_eq!(usage.api_percent, Some(46.444));
        assert_eq!(usage.cycle_end_ms, Some(1_771_077_734_000));
    }

    #[test]
    fn plan_usage_derives_percent_and_accepts_rfc3339_cycle_end() {
        let usage = plan_usage_from_dashboard(&serde_json::json!({
            "billingCycleEnd": "2026-02-14T12:00:00Z",
            "planUsage": { "includedSpend": "1000", "limit": "4000" }
        }))
        .expect("usage");
        assert_eq!(usage.remaining_cents, Some(3000));
        assert_eq!(usage.total_percent, Some(25.0));
        assert_eq!(usage.cycle_end_ms, Some(1_771_070_400_000));
    }

    #[test]
    fn plan_usage_rejects_empty_or_negative_payloads() {
        assert!(plan_usage_from_dashboard(&serde_json::json!({})).is_none());
        assert!(plan_usage_from_dashboard(&serde_json::json!({"planUsage": {}})).is_none());
        assert!(plan_usage_from_dashboard(&serde_json::json!({
            "planUsage": { "includedSpend": -1, "limit": 0 }
        }))
        .is_none());
    }

    #[test]
    fn fetch_plan_usage_reads_dashboard_without_exposing_token() {
        let base = spawn_once(
            "200 OK",
            r#"{"planUsage":{"includedSpend":100,"limit":400,"totalPercentUsed":25}}"#,
        );
        let client = CursorClient::new(&base, &base);
        let usage = client.fetch_plan_usage("fake-token").expect("usage");
        assert_eq!(usage.remaining_cents, Some(300));
        assert!(!format!("{usage:?}").contains("fake-token"));
    }

    #[test]
    fn fetch_plan_name_reads_dashboard_without_exposing_token() {
        let base = spawn_once("200 OK", r#"{"planInfo":{"planName":"Ultra"}}"#);
        let client = CursorClient::new(&base, &base);
        assert_eq!(
            client.fetch_plan_name("fake-token").as_deref(),
            Some("Ultra")
        );
    }

    #[test]
    fn empty_catalog_is_protocol_error() {
        let error = parse_picker_models(&serde_json::json!({"models": []})).unwrap_err();
        assert_eq!(error.code, codes::UPSTREAM_PROTOCOL_ERROR);
        let error = parse_usable_models_json(&serde_json::json!({"models": []})).unwrap_err();
        assert_eq!(error.code, codes::UPSTREAM_PROTOCOL_ERROR);
    }

    #[test]
    fn fetch_models_maps_unauthorized() {
        let base = spawn_once("401 Unauthorized", "{}");
        let client = CursorClient::new(&base, &base);
        let error = client.fetch_models("fake-token").unwrap_err();
        assert_eq!(error.code, codes::AUTH_REAUTH_REQUIRED);
        assert!(!format!("{error:?}").contains("fake-token"));
    }

    #[test]
    fn fetch_models_intersects_picker_with_usable_models() {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let address = listener.local_addr().unwrap();
        let (tx, rx) = std::sync::mpsc::channel();
        thread::spawn(move || {
            for _ in 0..2 {
                let Ok((mut stream, _)) = listener.accept() else {
                    return;
                };
                let mut buffer = [0u8; 8192];
                let read = stream.read(&mut buffer).unwrap_or(0);
                let request = String::from_utf8_lossy(&buffer[..read]).to_string();
                let _ = tx.send(request.clone());
                let body: Vec<u8> = if request.contains("GetUsableModels") {
                    br#"{"models":[{"modelId":"claude-4-sonnet","displayName":"Claude Sonnet 4"},{"modelId":"claude-4-sonnet-high","displayName":"Claude Sonnet 4 High"},{"modelId":"hidden-model","displayName":"Hidden"},{"modelId":"claude-haiku-4-5","displayName":"Old Haiku"}]}"#.to_vec()
                } else {
                    br#"{"models":[{"name":"claude-4-sonnet","clientDisplayName":"Claude Sonnet 4","supportsThinking":true,"supportsImages":true,"variants":[{"legacySlug":"claude-4-sonnet"},{"legacySlug":"claude-4-sonnet-high"},{"legacySlug":"claude-4-sonnet-low"}]},{"name":"hidden-model","clientDisplayName":"Hidden","isHidden":true,"variants":[{"legacySlug":"hidden-model"}]},{"name":"claude-haiku-4-5","clientDisplayName":"Old Haiku","variants":[{"legacySlug":"claude-haiku-4-5"}]}]}"#.to_vec()
                };
                let header = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                    body.len()
                );
                let _ = stream.write_all(header.as_bytes());
                let _ = stream.write_all(&body);
            }
        });
        let client = CursorClient::new(&format!("http://{address}"), "http://cursor.test");
        let models = client.fetch_models("fake-token").unwrap();
        let ids: Vec<&str> = models.iter().map(|m| m.id.as_str()).collect();
        assert_eq!(ids, vec!["claude-4-sonnet", "claude-4-sonnet-high"]);
        assert_eq!(models[0].display_name, "Claude Sonnet 4");
        assert!(models[0].supports_thinking);
        assert!(models[0].supports_images);

        let first = rx.recv().unwrap().to_ascii_lowercase();
        let second = rx.recv().unwrap().to_ascii_lowercase();
        let usable_request = if first.contains("getusablemodels") {
            first.clone()
        } else {
            second.clone()
        };
        let picker_request = if first.contains("availablemodels") {
            first
        } else {
            second
        };
        assert!(usable_request.contains("content-type: application/json"));
        assert!(usable_request.contains("x-ghost-mode: true"));
        assert!(usable_request.contains("x-cursor-client-version: cli-2026.12.15-99da7c2"));
        assert!(usable_request.contains("x-cursor-timezone:"));
        assert!(usable_request.contains("\r\n\r\n{}"));
        assert!(picker_request.contains("content-type: application/json"));
        assert!(picker_request.contains("donotusemarkdown"));
        assert!(picker_request.contains("usemodelparameters"));
    }

    #[test]
    fn stream_chat_parses_connect_protobuf_frames() {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let address = listener.local_addr().unwrap();
        thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut buffer = [0u8; 8192];
                let _ = stream.read(&mut buffer);
                let mut frames = Vec::new();
                for part in ["Hel", "lo"] {
                    let mut delta = Vec::new();
                    pb_string(&mut delta, 1, part);
                    let mut interaction = Vec::new();
                    pb_message(&mut interaction, 1, &delta);
                    let mut outer = Vec::new();
                    pb_message(&mut outer, 1, &interaction);
                    frames.push(0u8);
                    frames.extend_from_slice(&(outer.len() as u32).to_be_bytes());
                    frames.extend_from_slice(&outer);
                }
                let header = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: application/connect+proto\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                    frames.len()
                );
                let _ = stream.write_all(header.as_bytes());
                let _ = stream.write_all(&frames);
            }
        });
        let base = format!("http://{address}");
        let client = CursorClient::new(&base, &base);
        let mut deltas = Vec::new();
        let mut state = CursorTurnState::default();
        let text = client
            .stream_chat(
                "fake-token",
                "gpt-5",
                "conversation-1",
                &[ChatMessage {
                    role: "user".to_string(),
                    content: "hi".to_string(),
                }],
                &mut state,
                &ChatCancel::new(),
                &mut |delta| deltas.push(delta),
            )
            .unwrap();
        assert_eq!(text, "Hello");
        assert_eq!(deltas.len(), 2);
    }

    #[test]
    fn stream_chat_stops_when_cancelled() {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let address = listener.local_addr().unwrap();
        thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut buffer = [0u8; 8192];
                let _ = stream.read(&mut buffer);
                let header = "HTTP/1.1 200 OK\r\nContent-Type: application/connect+proto\r\nConnection: close\r\n\r\n";
                let _ = stream.write_all(header.as_bytes());
                thread::sleep(Duration::from_secs(2));
            }
        });
        let base = format!("http://{address}");
        let client = CursorClient::new(&base, &base);
        let cancel = ChatCancel::new();
        let worker_cancel = cancel.clone();
        let worker = thread::spawn(move || {
            let mut state = CursorTurnState::default();
            client.stream_chat(
                "fake-token",
                "gpt-5",
                "conversation-1",
                &[ChatMessage {
                    role: "user".to_string(),
                    content: "hi".to_string(),
                }],
                &mut state,
                &worker_cancel,
                &mut |_| {},
            )
        });
        thread::sleep(Duration::from_millis(200));
        cancel.cancel();
        let error = worker.join().expect("join").unwrap_err();
        assert_eq!(error.code, codes::CHAT_CANCELLED);
    }

    fn test_frame(payload: &[u8]) -> Vec<u8> {
        let mut frame = vec![0u8];
        frame.extend_from_slice(&(payload.len() as u32).to_be_bytes());
        frame.extend_from_slice(payload);
        frame
    }

    fn first_length_field(payload: &[u8], wanted: u32) -> Option<Vec<u8>> {
        let mut pos = 0usize;
        while pos < payload.len() {
            let key = decode_varint(payload, &mut pos)?;
            let field = (key >> 3) as u32;
            let wire = (key & 7) as u8;
            match wire {
                0 => {
                    decode_varint(payload, &mut pos)?;
                }
                2 => {
                    let len = decode_varint(payload, &mut pos)? as usize;
                    let end = pos.checked_add(len)?;
                    if end > payload.len() {
                        return None;
                    }
                    if field == wanted {
                        return Some(payload[pos..end].to_vec());
                    }
                    pos = end;
                }
                _ => return None,
            }
        }
        None
    }

    fn run_request_from_frame(frame: &[u8]) -> Vec<u8> {
        let client = &frame[5..];
        first_length_field(client, 1).expect("run request")
    }

    #[test]
    fn chat_request_echoes_checkpoint_and_prefetch_blobs() {
        let state = CursorTurnState {
            checkpoint: b"prior-state".to_vec(),
            blobs: vec![(b"blob".to_vec(), b"state".to_vec())],
        };
        let frame = encode_chat_request(
            "gpt-5",
            "conversation-1",
            &[ChatMessage {
                role: "user".to_string(),
                content: "next".to_string(),
            }],
            &state,
        );
        let run = run_request_from_frame(&frame);
        assert_eq!(
            first_length_field(&run, 1).as_deref(),
            Some(&b"prior-state"[..])
        );
        let blob = first_length_field(&run, 17).expect("prefetch blob");
        assert_eq!(first_length_field(&blob, 1).as_deref(), Some(&b"blob"[..]));
        assert_eq!(first_length_field(&blob, 2).as_deref(), Some(&b"state"[..]));
    }

    #[test]
    fn checkpoint_update_is_decoded() {
        let mut outer = Vec::new();
        pb_bytes(&mut outer, 3, b"server-state");
        let decoded = decode_chat_payload(&outer).expect("checkpoint");
        assert_eq!(decoded.checkpoint.as_deref(), Some(&b"server-state"[..]));
    }

    #[test]
    fn oversized_cursor_blob_is_rejected() {
        let mut state = CursorTurnState {
            checkpoint: Vec::new(),
            blobs: vec![(b"blob".to_vec(), vec![0u8; MAX_CURSOR_BLOB_BYTES + 1])],
        };
        let error = validate_cursor_state(&state).unwrap_err();
        assert_eq!(error.code, codes::UPSTREAM_PROTOCOL_ERROR);
        state.blobs.clear();
        state.checkpoint = vec![0u8; MAX_CURSOR_CHECKPOINT_BYTES + 1];
        let error = validate_cursor_state(&state).unwrap_err();
        assert_eq!(error.code, codes::UPSTREAM_PROTOCOL_ERROR);
    }

    #[test]
    fn second_turn_sends_saved_checkpoint_and_blob() {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let address = listener.local_addr().unwrap();
        let (tx, rx) = std::sync::mpsc::channel();
        thread::spawn(move || {
            for turn in 0..2 {
                let Ok((mut stream, _)) = listener.accept() else {
                    return;
                };
                let _ = stream.set_read_timeout(Some(std::time::Duration::from_secs(2)));
                let mut buffer = Vec::new();
                let mut chunk = [0u8; 8192];
                let marker = if turn == 0 {
                    b"hi".as_slice()
                } else {
                    b"prior-state".as_slice()
                };
                loop {
                    match stream.read(&mut chunk) {
                        Ok(0) | Err(_) => break,
                        Ok(read) => buffer.extend_from_slice(&chunk[..read]),
                    }
                    if buffer.windows(marker.len()).any(|window| window == marker) {
                        break;
                    }
                }
                let _ = tx.send(buffer);
                let mut frames = Vec::new();
                if turn == 0 {
                    let mut set_args = Vec::new();
                    pb_bytes(&mut set_args, 1, b"blob");
                    pb_bytes(&mut set_args, 2, b"state");
                    let mut kv_server = Vec::new();
                    pb_varint(&mut kv_server, 1, 4);
                    pb_message(&mut kv_server, 3, &set_args);
                    let mut kv_outer = Vec::new();
                    pb_message(&mut kv_outer, 4, &kv_server);
                    frames.extend_from_slice(&test_frame(&kv_outer));

                    let mut checkpoint = Vec::new();
                    pb_bytes(&mut checkpoint, 3, b"prior-state");
                    frames.extend_from_slice(&test_frame(&checkpoint));
                }
                let mut delta = Vec::new();
                pb_string(&mut delta, 1, if turn == 0 { "Hello" } else { "Again" });
                let mut interaction = Vec::new();
                pb_message(&mut interaction, 1, &delta);
                let mut outer = Vec::new();
                pb_message(&mut outer, 1, &interaction);
                frames.extend_from_slice(&test_frame(&outer));
                let mut ended = Vec::new();
                pb_message(&mut ended, 14, &[]);
                let mut interaction = Vec::new();
                pb_message(&mut interaction, 1, &ended);
                let mut outer = Vec::new();
                pb_message(&mut outer, 1, &interaction);
                frames.extend_from_slice(&test_frame(&outer));
                let header = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: application/connect+proto\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                    frames.len()
                );
                let _ = stream.write_all(header.as_bytes());
                let _ = stream.write_all(&frames);
                loop {
                    match stream.read(&mut chunk) {
                        Ok(0) | Err(_) => break,
                        Ok(_) => {}
                    }
                }
            }
        });
        let base = format!("http://{address}");
        let client = CursorClient::new(&base, &base);
        let mut state = CursorTurnState::default();
        let first = client
            .stream_chat(
                "fake-token",
                "gpt-5",
                "conversation-1",
                &[ChatMessage {
                    role: "user".to_string(),
                    content: "hi".to_string(),
                }],
                &mut state,
                &ChatCancel::new(),
                &mut |_| {},
            )
            .unwrap();
        assert_eq!(first, "Hello");
        assert_eq!(state.checkpoint, b"prior-state");
        assert_eq!(state.blobs, vec![(b"blob".to_vec(), b"state".to_vec())]);
        let second = client
            .stream_chat(
                "fake-token",
                "gpt-5",
                "conversation-1",
                &[ChatMessage {
                    role: "user".to_string(),
                    content: "next".to_string(),
                }],
                &mut state,
                &ChatCancel::new(),
                &mut |_| {},
            )
            .unwrap();
        assert_eq!(second, "Again");
        let _first_request = rx.recv().unwrap();
        let second_request = rx.recv().unwrap();
        assert!(second_request
            .windows(b"prior-state".len())
            .any(|window| window == b"prior-state"));
        assert!(second_request
            .windows(b"blob".len())
            .any(|window| window == b"blob"));
    }

    #[test]
    fn chat_request_uses_ask_mode_and_hyphenates_conversation_id() {
        let conversation_id = "0123456789abcdef0123456789abcdef";
        let frame = encode_chat_request(
            "grok-4.7-medium",
            conversation_id,
            &[ChatMessage {
                role: "user".to_string(),
                content: "hello".to_string(),
            }],
            &CursorTurnState::default(),
        );
        assert_eq!(frame[0], 0);
        let payload = &frame[5..];
        assert!(payload.windows(9).any(|window| window == b"01234567-"));
        assert!(!payload
            .windows(conversation_id.len())
            .any(|window| window == conversation_id.as_bytes()));
        assert_eq!(
            cursor_uuid(conversation_id),
            "01234567-89ab-cdef-0123-456789abcdef"
        );
    }

    #[test]
    fn agent_messages_drive_context_kv_and_turn_termination() {
        let mut request_context = Vec::new();
        pb_message(&mut request_context, 10, &[]);
        let mut exec_server = Vec::new();
        pb_message(&mut exec_server, 2, &request_context);
        let decoded = decode_chat_payload(&exec_server).expect("context request");
        assert!(decoded.respond_request_context);
        assert_eq!(
            request_context_response_frame(),
            vec![0, 0, 0, 0, 8, 0x12, 0x06, 0x52, 0x04, 0x0a, 0x02, 0x0a, 0x00]
        );

        let mut set_args = Vec::new();
        pb_bytes(&mut set_args, 1, b"blob");
        pb_bytes(&mut set_args, 2, b"state");
        let mut kv_server = Vec::new();
        pb_varint(&mut kv_server, 1, 4);
        pb_message(&mut kv_server, 3, &set_args);
        let mut outer = Vec::new();
        pb_message(&mut outer, 4, &kv_server);
        let mut decoded = decode_chat_payload(&outer).expect("kv set");
        assert_eq!(decoded.kv_requests.len(), 1);
        let mut blobs = std::collections::HashMap::new();
        if let Some(KvRequest::Set {
            blob_id, blob_data, ..
        }) = decoded.kv_requests.pop()
        {
            blobs.insert(blob_id, blob_data);
        }
        let mut get_args = Vec::new();
        pb_bytes(&mut get_args, 1, b"blob");
        let mut kv_server = Vec::new();
        pb_varint(&mut kv_server, 1, 5);
        pb_message(&mut kv_server, 2, &get_args);
        let mut outer = Vec::new();
        pb_message(&mut outer, 4, &kv_server);
        let decoded = decode_chat_payload(&outer).expect("kv get");
        let response = kv_response_frame(&decoded.kv_requests[0], &blobs);
        assert!(response.windows(5).any(|window| window == b"state"));

        let mut interaction = Vec::new();
        pb_message(&mut interaction, 14, &[]);
        let mut outer = Vec::new();
        pb_message(&mut outer, 1, &interaction);
        let decoded = decode_chat_payload(&outer).expect("turn end");
        assert!(decoded.turn_ended);
        assert_eq!(
            decoded.deltas,
            vec![ChatDelta::TurnUsage {
                input_tokens: None,
                output_tokens: None,
                cache_read_tokens: None,
            }]
        );

        let mut usage = Vec::new();
        pb_varint(&mut usage, 1, 12);
        pb_varint(&mut usage, 2, 34);
        let mut interaction = Vec::new();
        pb_message(&mut interaction, 14, &usage);
        let mut outer = Vec::new();
        pb_message(&mut outer, 1, &interaction);
        let decoded = decode_chat_payload(&outer).expect("turn usage");
        assert!(decoded.turn_ended);
        assert_eq!(
            decoded.deltas,
            vec![ChatDelta::TurnUsage {
                input_tokens: Some(12),
                output_tokens: Some(34),
                cache_read_tokens: None,
            }]
        );
    }

    #[test]
    fn unsupported_tool_and_web_search_queries_are_answered() {
        let mut grep_args = Vec::new();
        pb_string(&mut grep_args, 1, "PayGo");
        let mut exec_server = Vec::new();
        pb_varint(&mut exec_server, 1, 1);
        pb_message(&mut exec_server, 5, &grep_args);
        pb_string(&mut exec_server, 15, "exec-1");
        let mut outer = Vec::new();
        pb_message(&mut outer, 2, &exec_server);
        let decoded = decode_chat_payload(&outer).expect("grep request");
        assert_eq!(decoded.tool_requests.len(), 1);
        let response =
            exec_response_frames(&decoded.tool_requests[0]).expect("build grep response");
        assert_eq!(response.len(), 1);
        assert_eq!(response[0][0], 0);
        assert!(response[0]
            .windows(b"exec-1".len())
            .any(|window| window == b"exec-1"));
        assert!(response[0]
            .windows(b"This tool is not available".len())
            .any(|window| window == b"This tool is not available"));

        let mut web_search = Vec::new();
        pb_message(&mut web_search, 1, &[]);
        let mut query = Vec::new();
        pb_varint(&mut query, 1, 7);
        pb_message(&mut query, 2, &web_search);
        let mut outer = Vec::new();
        pb_message(&mut outer, 7, &query);
        let decoded = decode_chat_payload(&outer).expect("web search query");
        assert_eq!(decoded.interaction_queries.len(), 1);
        assert_eq!(decoded.interaction_queries[0].id, 7);
        assert_eq!(decoded.interaction_queries[0].field, 2);

        let mut rejected = Vec::new();
        pb_string(
            &mut rejected,
            1,
            "This interaction is not available in the mobile client.",
        );
        let mut search_response = Vec::new();
        pb_message(&mut search_response, 2, &rejected);
        let mut interaction_response = Vec::new();
        pb_varint(&mut interaction_response, 1, 7);
        pb_message(&mut interaction_response, 2, &search_response);
        let mut client_message = Vec::new();
        pb_message(&mut client_message, 6, &interaction_response);
        assert_eq!(
            interaction_response_frame(&decoded.interaction_queries[0]),
            connect_frame(client_message)
        );

        let mut shell_args = Vec::new();
        pb_string(&mut shell_args, 1, "echo hi");
        pb_string(&mut shell_args, 2, "D:/project");
        let mut exec_server = Vec::new();
        pb_varint(&mut exec_server, 1, 3);
        pb_message(&mut exec_server, 14, &shell_args);
        pb_string(&mut exec_server, 15, "exec-shell");
        let mut outer = Vec::new();
        pb_message(&mut outer, 2, &exec_server);
        let decoded = decode_chat_payload(&outer).expect("shell stream request");
        assert_eq!(decoded.tool_requests[0].field, 14);
        let response =
            exec_response_frames(&decoded.tool_requests[0]).expect("build shell response");
        assert_eq!(response.len(), 2);
        assert!(response[0]
            .windows(b"exec-shell".len())
            .any(|w| w == b"exec-shell"));
        assert!(response[0]
            .windows(b"This tool is not available".len())
            .any(|w| w == b"This tool is not available"));

        let mut diagnostics_args = Vec::new();
        pb_string(&mut diagnostics_args, 1, "main.dart");
        let mut exec_server = Vec::new();
        pb_varint(&mut exec_server, 1, 4);
        pb_message(&mut exec_server, 9, &diagnostics_args);
        pb_string(&mut exec_server, 15, "exec-diagnostics");
        let mut outer = Vec::new();
        pb_message(&mut outer, 2, &exec_server);
        let decoded = decode_chat_payload(&outer).expect("diagnostics request");
        assert_eq!(decoded.tool_requests[0].field, 9);
        assert!(!exec_response_frames(&decoded.tool_requests[0])
            .expect("build diagnostics response")
            .is_empty());
    }

    #[test]
    fn conversation_search_and_ask_question_are_answered() {
        let mut search_args = Vec::new();
        pb_string(&mut search_args, 1, "WorkBuddy");
        let mut exec_server = Vec::new();
        pb_varint(&mut exec_server, 1, 8);
        pb_message(&mut exec_server, 53, &search_args);
        pb_string(&mut exec_server, 15, "exec-search");
        let mut span = Vec::new();
        pb_string(&mut span, 1, "trace");
        pb_message(&mut exec_server, 19, &span);
        let mut outer = Vec::new();
        pb_message(&mut outer, 2, &exec_server);
        let decoded = decode_chat_payload(&outer).expect("conversation search");
        assert_eq!(decoded.tool_requests.len(), 1);
        assert_eq!(decoded.tool_requests[0].field, 53);
        let response = exec_response_frames(&decoded.tool_requests[0]).expect("search response");
        assert_eq!(response.len(), 1);
        assert!(response[0]
            .windows(b"exec-search".len())
            .any(|window| window == b"exec-search"));
        assert!(response[0]
            .windows(b"This tool is not available".len())
            .any(|window| window == b"This tool is not available"));

        let mut ask = Vec::new();
        pb_message(&mut ask, 1, &[]);
        let mut query = Vec::new();
        pb_varint(&mut query, 1, 9);
        pb_message(&mut query, 3, &ask);
        let mut outer = Vec::new();
        pb_message(&mut outer, 7, &query);
        let decoded = decode_chat_payload(&outer).expect("ask question");
        assert_eq!(decoded.interaction_queries[0].field, 3);

        let mut rejected = Vec::new();
        pb_string(
            &mut rejected,
            1,
            "This interaction is not available in the mobile client.",
        );
        let mut result = Vec::new();
        pb_message(&mut result, 3, &rejected);
        let mut ask_response = Vec::new();
        pb_message(&mut ask_response, 1, &result);
        let mut interaction_response = Vec::new();
        pb_varint(&mut interaction_response, 1, 9);
        pb_message(&mut interaction_response, 3, &ask_response);
        let mut client_message = Vec::new();
        pb_message(&mut client_message, 6, &interaction_response);
        assert_eq!(
            interaction_response_frame(&decoded.interaction_queries[0]),
            connect_frame(client_message)
        );

        let mut pr = Vec::new();
        pb_message(&mut pr, 1, &[]);
        let mut query = Vec::new();
        pb_varint(&mut query, 1, 4);
        pb_message(&mut query, 10, &pr);
        let mut outer = Vec::new();
        pb_message(&mut outer, 7, &query);
        let decoded = decode_chat_payload(&outer).expect("pr management");
        let mut rejected = Vec::new();
        pb_string(
            &mut rejected,
            1,
            "This interaction is not available in the mobile client.",
        );
        let mut pr_response = Vec::new();
        pb_message(&mut pr_response, 3, &rejected);
        let mut interaction_response = Vec::new();
        pb_varint(&mut interaction_response, 1, 4);
        pb_message(&mut interaction_response, 10, &pr_response);
        let mut client_message = Vec::new();
        pb_message(&mut client_message, 6, &interaction_response);
        assert_eq!(
            interaction_response_frame(&decoded.interaction_queries[0]),
            connect_frame(client_message)
        );
    }

    #[test]
    fn outdated_trailer_is_not_misclassified_as_quota() {
        let payload = br#"{"error":{"code":"resource_exhausted","message":"Error","details":[{"type":"aiserver.v1.ErrorDetails","debug":{"error":"ERROR_GPT_4_VISION_PREVIEW_RATE_LIMIT","details":{"title":"Update Required","detail":"Your version of Cursor is no longer supported. Please update to the latest version to continue.","analyticsMetadata":{"actionRequired":"payment"}},"isExpected":true}}]}}"#;
        let error = check_trailer_error(payload).expect_err("outdated trailer");
        assert_eq!(error.code, codes::UPSTREAM_CLIENT_OUTDATED);
        assert!(!error.message.contains("Update Required"));
        assert!(!error.message.contains("cursor.com"));
    }

    #[test]
    fn structured_trailer_codes_map_to_stable_errors() {
        let quota = br#"{"error":{"code":"resource_exhausted","message":"quota","details":[]}}"#;
        assert_eq!(
            check_trailer_error(quota).unwrap_err().code,
            codes::QUOTA_EXCEEDED
        );
        let auth = br#"{"error":{"code":"unauthenticated","message":"expired","details":[]}}"#;
        assert_eq!(
            check_trailer_error(auth).unwrap_err().code,
            codes::AUTH_REAUTH_REQUIRED
        );
        let permission =
            br#"{"error":{"code":"permission_denied","message":"region","details":[]}}"#;
        assert_eq!(
            check_trailer_error(permission).unwrap_err().code,
            codes::PERMISSION_UPSTREAM_DENIED
        );
        let unknown = br#"{"error":{"code":"internal","message":"rate limit","details":[]}}"#;
        assert_eq!(
            check_trailer_error(unknown).unwrap_err().code,
            codes::UPSTREAM_PROTOCOL_ERROR
        );
        assert_eq!(
            check_trailer_error(b"not json").unwrap_err().code,
            codes::UPSTREAM_PROTOCOL_ERROR
        );
    }

    #[test]
    fn poll_login_pending_and_token_parsing() {
        let pending_base = spawn_once("404 Not Found", "{}");
        let pending_client = CursorClient::new(&pending_base, &pending_base);
        assert!(matches!(
            pending_client.poll_login("u", "v").unwrap(),
            PollOutcome::Pending
        ));

        let ok_base = spawn_once(
            "200 OK",
            r#"{"accessToken":"fake-access","refreshToken":"fake-refresh"}"#,
        );
        let ok_client = CursorClient::new(&ok_base, &ok_base);
        match ok_client.poll_login("u", "v").unwrap() {
            PollOutcome::Authenticated(tokens) => {
                assert_eq!(tokens.access_token.as_str(), "fake-access");
                assert_eq!(tokens.refresh_token.as_str(), "fake-refresh");
            }
            PollOutcome::Pending => panic!("expected token"),
        }
    }
}
