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

/// One chat message sent to the upstream model.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ChatMessage {
    pub role: String,
    pub content: String,
}

/// Incremental output from a chat turn.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum ChatDelta {
    Text(String),
    Thinking(String),
}

impl CursorClient {
    /// Streams a chat completion using Cursor's Connect-Protobuf chat RPC.
    ///
    /// The callback receives deltas as they arrive. Returns the complete
    /// assistant text or a stable Core error.
    pub fn stream_chat(
        &self,
        access_token: &str,
        model_id: &str,
        conversation_id: &str,
        messages: &[ChatMessage],
        on_delta: &mut dyn FnMut(ChatDelta),
    ) -> Result<String, CoreError> {
        let payload = encode_chat_request(model_id, conversation_id, messages);
        let mut frame = Vec::with_capacity(payload.len() + 5);
        frame.push(0);
        frame.extend_from_slice(&(payload.len() as u32).to_be_bytes());
        frame.extend_from_slice(&payload);

        let url = format!(
            "{}/aiserver.v1.ChatService/StreamUnifiedChatWithTools",
            self.api_base
        );
        let request_id = generate_uuid();
        let checksum = cursor_checksum(access_token);
        let response = self
            .http
            .post(url)
            .timeout(Duration::from_secs(180))
            .bearer_auth(access_token)
            .header("connect-accept-encoding", "gzip")
            .header("connect-protocol-version", "1")
            .header("content-type", "application/connect+proto")
            .header("user-agent", "connect-es/1.6.1")
            .header("x-amzn-trace-id", format!("Root={request_id}"))
            .header("x-client-key", hex_sha256(access_token))
            .header("x-cursor-checksum", checksum)
            .header("x-cursor-client-version", CURSOR_CLIENT_VERSION)
            .header("x-cursor-client-type", "cli")
            .header("x-cursor-config-version", generate_uuid())
            .header("x-cursor-timezone", &self.timezone)
            .header("x-ghost-mode", "true")
            .header("x-request-id", request_id)
            .header("x-session-id", generate_uuid())
            .body(frame)
            .send()
            .map_err(map_transport_error)?;

        match response.status() {
            StatusCode::OK => {}
            StatusCode::UNAUTHORIZED => {
                return Err(CoreError::from_code(codes::AUTH_REAUTH_REQUIRED))
            }
            StatusCode::FORBIDDEN => {
                return Err(CoreError::from_code(codes::PERMISSION_UPSTREAM_DENIED))
            }
            StatusCode::TOO_MANY_REQUESTS => {
                return Err(CoreError::from_code(codes::QUOTA_EXCEEDED))
            }
            StatusCode::BAD_REQUEST => return Err(protocol_error()),
            status if status.is_server_error() => {
                return Err(CoreError::from_code(codes::UPSTREAM_UNAVAILABLE))
            }
            _ => return Err(protocol_error()),
        }

        let mut reader = response;
        let mut buffer: Vec<u8> = Vec::new();
        let mut read_buf = [0u8; 8192];
        let mut full_text = String::new();
        loop {
            let read = std::io::Read::read(&mut reader, &mut read_buf).map_err(map_io_error)?;
            if read == 0 {
                break;
            }
            buffer.extend_from_slice(&read_buf[..read]);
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
                for delta in decode_chat_payload(&body)? {
                    match &delta {
                        ChatDelta::Text(text) => full_text.push_str(text),
                        ChatDelta::Thinking(_) => {}
                    }
                    on_delta(delta);
                }
            }
        }
        if full_text.is_empty() {
            return Err(protocol_error());
        }
        Ok(full_text)
    }
}

fn map_io_error(error: std::io::Error) -> CoreError {
    if error.kind() == std::io::ErrorKind::TimedOut {
        CoreError::from_code(codes::TIMEOUT_DEADLINE_EXCEEDED)
    } else {
        CoreError::from_code(codes::NETWORK_UNREACHABLE)
    }
}

fn check_trailer_error(payload: &[u8]) -> Result<(), CoreError> {
    let text = String::from_utf8_lossy(payload);
    if text.trim().is_empty() {
        return Ok(());
    }
    let lower = text.to_ascii_lowercase();
    if lower.contains("unauthenticated") || lower.contains("unauthorized") {
        return Err(CoreError::from_code(codes::AUTH_REAUTH_REQUIRED));
    }
    if lower.contains("resource_exhausted") || lower.contains("rate limit") {
        return Err(CoreError::from_code(codes::QUOTA_EXCEEDED));
    }
    if lower.contains("permission") || lower.contains("region") {
        return Err(CoreError::from_code(codes::PERMISSION_UPSTREAM_DENIED));
    }
    Err(protocol_error())
}

fn encode_chat_request(model_id: &str, conversation_id: &str, messages: &[ChatMessage]) -> Vec<u8> {
    let mut request = Vec::new();
    let mut ids = Vec::new();
    for message in messages {
        let message_id = generate_uuid();
        let role: u64 = if message.role == "assistant" { 2 } else { 1 };
        let mut encoded = Vec::new();
        pb_string(&mut encoded, 1, &message.content);
        pb_varint(&mut encoded, 2, role);
        pb_string(&mut encoded, 13, &message_id);
        pb_message(&mut request, 1, &encoded);
        let mut id_entry = Vec::new();
        pb_string(&mut id_entry, 1, &message_id);
        pb_varint(&mut id_entry, 3, role);
        ids.push(id_entry);
    }
    pb_varint(&mut request, 2, 1);
    let mut instruction = Vec::new();
    pb_string(&mut instruction, 1, "");
    pb_message(&mut request, 3, &instruction);
    pb_varint(&mut request, 4, 1);
    let mut model = Vec::new();
    pb_string(&mut model, 1, model_id);
    pb_bytes(&mut model, 4, &[]);
    pb_message(&mut request, 5, &model);
    pb_string(&mut request, 8, "");
    pb_varint(&mut request, 13, 1);
    let mut setting = Vec::new();
    pb_string(&mut setting, 1, "cursor\\aisettings");
    pb_string(&mut setting, 3, "");
    let mut unknown6 = Vec::new();
    pb_bytes(&mut unknown6, 1, &[]);
    pb_bytes(&mut unknown6, 2, &[]);
    pb_message(&mut setting, 6, &unknown6);
    pb_varint(&mut setting, 8, 1);
    pb_varint(&mut setting, 9, 1);
    pb_message(&mut request, 15, &setting);
    pb_varint(&mut request, 19, 1);
    pb_string(&mut request, 23, conversation_id);
    let mut metadata = Vec::new();
    pb_string(&mut metadata, 1, std::env::consts::OS);
    pb_string(&mut metadata, 2, std::env::consts::ARCH);
    pb_string(&mut metadata, 3, "polyroute");
    pb_string(&mut metadata, 4, "polyroute");
    pb_string(&mut metadata, 5, &now_iso8601());
    pb_message(&mut request, 26, &metadata);
    pb_varint(&mut request, 27, 0);
    for id_entry in ids {
        pb_message(&mut request, 30, &id_entry);
    }
    pb_varint(&mut request, 35, 0);
    pb_varint(&mut request, 38, 0);
    pb_varint(&mut request, 46, 1);
    pb_string(&mut request, 47, "");
    pb_varint(&mut request, 48, 0);
    pb_varint(&mut request, 49, 0);
    pb_varint(&mut request, 51, 0);
    pb_varint(&mut request, 53, 1);
    pb_string(&mut request, 54, "Ask");
    let mut wrapper = Vec::new();
    pb_message(&mut wrapper, 1, &request);
    wrapper
}

fn now_iso8601() -> String {
    let seconds = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|value| value.as_secs())
        .unwrap_or(0);
    format!("{seconds}")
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

fn decode_chat_payload(payload: &[u8]) -> Result<Vec<ChatDelta>, CoreError> {
    let mut deltas = Vec::new();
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
                if field == 2 {
                    if let Some(text) = decode_nested_string(sub, 1)? {
                        if !text.is_empty() {
                            deltas.push(ChatDelta::Text(text));
                        }
                    }
                } else if field == 25 {
                    if let Some(text) = decode_nested_string(sub, 1)? {
                        if !text.is_empty() {
                            deltas.push(ChatDelta::Thinking(text));
                        }
                    }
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
    Ok(deltas)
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

fn hex_sha256(value: &str) -> String {
    Sha256::digest(value.as_bytes())
        .iter()
        .map(|byte| format!("{byte:02x}"))
        .collect()
}

fn cursor_checksum(token: &str) -> String {
    let machine_id = hex_sha256(&format!("{token}machineId"));
    let timestamp = std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|value| value.as_millis() as u64 / 1_000_000)
        .unwrap_or(0);
    let mut bytes = [0u8; 6];
    for (index, slot) in bytes.iter_mut().enumerate() {
        *slot = ((timestamp >> (40 - index * 8)) & 0xff) as u8;
    }
    let mut previous = 165u8;
    for (index, byte) in bytes.iter_mut().enumerate() {
        *byte = (*byte ^ previous).wrapping_add(index as u8);
        previous = *byte;
    }
    let encoded = base64::engine::general_purpose::URL_SAFE_NO_PAD.encode(bytes);
    format!("{encoded}{machine_id}")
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
    fn stream_chat_parses_connect_protobuf_frames() {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let address = listener.local_addr().unwrap();
        thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut buffer = [0u8; 8192];
                let _ = stream.read(&mut buffer);
                let mut frames = Vec::new();
                for part in ["Hel", "lo"] {
                    let mut inner = Vec::new();
                    pb_string(&mut inner, 1, part);
                    let mut outer = Vec::new();
                    pb_message(&mut outer, 2, &inner);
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
        let text = client
            .stream_chat(
                "fake-token",
                "gpt-5",
                "conversation-1",
                &[ChatMessage {
                    role: "user".to_string(),
                    content: "hi".to_string(),
                }],
                &mut |delta| deltas.push(delta),
            )
            .unwrap();
        assert_eq!(text, "Hello");
        assert_eq!(deltas.len(), 2);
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
