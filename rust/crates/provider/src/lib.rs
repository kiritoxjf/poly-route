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
/// Publicly observed CLI client version sent with model catalog requests.
pub const CURSOR_CLIENT_VERSION: &str = "cli-2026.06.04-5fd875e";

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
        "{base}/loginDeepControl?challenge={challenge}&uuid={uuid}&mode=login&redirectTarget=sand&supportsSelectedTeamLogin=true"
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

/// Blocking HTTP client for Cursor's public API surface.
#[derive(Debug, Clone)]
pub struct CursorClient {
    api_base: String,
    login_base: String,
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
            http,
        }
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

    /// Fetches the subscription's model catalog.
    pub fn fetch_models(&self, access_token: &str) -> Result<Vec<CursorModel>, CoreError> {
        let url = format!("{}/aiserver.v1.AiService/AvailableModels", self.api_base);
        let response = self
            .http
            .post(url)
            .bearer_auth(access_token)
            .header("content-type", "application/json")
            .header("connect-protocol-version", "1")
            .header("x-cursor-client-version", CURSOR_CLIENT_VERSION)
            .header("x-cursor-client-type", "cli")
            .body(r#"{"useModelParameters":true}"#)
            .send()
            .map_err(map_transport_error)?;

        match response.status() {
            StatusCode::OK => {
                let content_type = response
                    .headers()
                    .get("content-type")
                    .and_then(|value| value.to_str().ok())
                    .unwrap_or("");
                if content_type.contains("protobuf") {
                    return Err(protocol_error());
                }
                let body: Value = response.json().map_err(|_| protocol_error())?;
                parse_models_response(&body)
            }
            StatusCode::UNAUTHORIZED => Err(CoreError::from_code(codes::AUTH_REAUTH_REQUIRED)),
            StatusCode::FORBIDDEN => Err(CoreError::from_code(codes::PERMISSION_UPSTREAM_DENIED)),
            StatusCode::TOO_MANY_REQUESTS => {
                let mut error = CoreError::from_code(codes::QUOTA_EXCEEDED);
                if let Some(retry_after) = response
                    .headers()
                    .get("retry-after")
                    .and_then(|value| value.to_str().ok())
                    .and_then(|value| value.parse::<u64>().ok())
                {
                    error.retry_after_ms = Some(retry_after.saturating_mul(1000));
                }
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

/// Tolerantly extracts models from Connect JSON or proto3 JSON responses.
pub fn parse_models_response(body: &Value) -> Result<Vec<CursorModel>, CoreError> {
    let mut models = Vec::new();
    if let Some(array) = body.get("models").and_then(Value::as_array) {
        for item in array {
            match item {
                Value::String(name) => push_model(&mut models, name, None, false, false),
                Value::Object(map) => {
                    let name = map
                        .get("name")
                        .or_else(|| map.get("modelName"))
                        .or_else(|| map.get("model_name"))
                        .or_else(|| map.get("id"))
                        .and_then(Value::as_str);
                    let display = map
                        .get("displayName")
                        .or_else(|| map.get("display_name"))
                        .and_then(Value::as_str);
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
                    if let Some(name) = name {
                        push_model(
                            &mut models,
                            name,
                            display,
                            supports_thinking,
                            supports_images,
                        );
                    }
                }
                _ => {}
            }
        }
    }
    if let Some(names) = body.get("modelNames").or_else(|| body.get("model_names")) {
        if let Some(array) = names.as_array() {
            for item in array {
                if let Some(name) = item.as_str() {
                    push_model(&mut models, name, None, false, false);
                } else if let Some(name) = item.get("name").and_then(Value::as_str) {
                    push_model(&mut models, name, None, false, false);
                }
            }
        }
    }
    if models.is_empty() {
        return Err(protocol_error());
    }
    Ok(models)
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
    }

    #[test]
    fn parses_connect_json_models() {
        let body = serde_json::json!({
            "models": [
                {"name": "claude-4-sonnet", "displayName": "Claude 4 Sonnet", "supportsThinking": true, "supportsImages": true},
                {"name": "gpt-5"}
            ]
        });
        let models = parse_models_response(&body).unwrap();
        assert_eq!(models.len(), 2);
        assert_eq!(models[0].id, "claude-4-sonnet");
        assert_eq!(models[0].display_name, "Claude 4 Sonnet");
        assert!(models[0].supports_thinking);
        assert!(models[0].supports_images);
        assert_eq!(models[1].display_name, "gpt-5");
    }

    #[test]
    fn parses_model_names_and_deduplicates() {
        let body = serde_json::json!({"modelNames": ["auto", "auto", "gpt-5"]});
        let models = parse_models_response(&body).unwrap();
        assert_eq!(
            models.iter().map(|m| m.id.as_str()).collect::<Vec<_>>(),
            vec!["auto", "gpt-5"]
        );
    }

    #[test]
    fn empty_catalog_is_protocol_error() {
        let error = parse_models_response(&serde_json::json!({"models": []})).unwrap_err();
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
    fn fetch_models_success_over_mock_http() {
        let base = spawn_once(
            "200 OK",
            r#"{"models":[{"name":"auto","supportsThinking":true}]}"#,
        );
        let client = CursorClient::new(&base, &base);
        let models = client.fetch_models("fake-token").unwrap();
        assert_eq!(models.len(), 1);
        assert_eq!(models[0].id, "auto");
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
