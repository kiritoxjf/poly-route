//! Provider adapters and credential flows.
//!
//! This milestone ships an experimental, independently implemented Cursor
//! subscription adapter based on publicly observable CLI behavior. It is not
//! affiliated with or endorsed by Cursor. Protocol differences are documented
//! in `docs/compat/cursor.md`.

#![forbid(unsafe_code)]
#![allow(clippy::result_large_err)]

use std::time::Duration;

use base64::Engine;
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
pub const CURSOR_CLIENT_VERSION: &str = "cli-2026.10.14-941492e";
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
    legacy_slugs: Vec<String>,
    variants: Vec<PickerVariant>,
}

#[derive(Debug)]
struct PickerVariant {
    legacy_slug: Option<String>,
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
        let mut models = Vec::new();
        for model in picker {
            let mut variant_ids: Vec<String> = model
                .variants
                .iter()
                .filter_map(|variant| variant.legacy_slug.clone())
                .collect();
            if variant_ids.is_empty() {
                variant_ids = model.legacy_slugs.clone();
            }
            if variant_ids.is_empty() {
                variant_ids.push(model.name.clone());
            }
            let matched: Vec<String> = variant_ids
                .iter()
                .filter(|id| usable_ids.contains(id.as_str()))
                .cloned()
                .collect();
            let selected = if matched.is_empty() {
                variant_ids
            } else {
                matched
            };
            for id in selected {
                push_model(
                    &mut models,
                    &id,
                    Some(&model.display_name),
                    model.supports_thinking,
                    model.supports_images,
                );
            }
        }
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
                        PickerVariant { legacy_slug }
                    })
                    .collect()
            })
            .unwrap_or_default();
        models.push(PickerModel {
            name: name.to_string(),
            display_name,
            supports_thinking,
            supports_images,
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

fn push_model(
    models: &mut Vec<CursorModel>,
    name: &str,
    display: Option<&str>,
    supports_thinking: bool,
    supports_images: bool,
) {
    let name = name.trim();
    if name.is_empty() || models.iter().any(|model| model.id == name) {
        return;
    }
    let display_name = display
        .map(str::trim)
        .filter(|value| !value.is_empty())
        .unwrap_or(name);
    models.push(CursorModel {
        id: name.to_string(),
        display_name: display_name.to_string(),
        supports_thinking,
        supports_images,
    });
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
        assert!(usable_request.contains("x-cursor-client-version: cli-2026.10.14-941492e"));
        assert!(usable_request.contains("x-cursor-timezone:"));
        assert!(usable_request.contains("\r\n\r\n{}"));
        assert!(picker_request.contains("content-type: application/json"));
        assert!(picker_request.contains("donotusemarkdown"));
        assert!(picker_request.contains("usemodelparameters"));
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
