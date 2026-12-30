//! HTTP client for user-configured API-key providers.

use std::net::ToSocketAddrs;
use std::time::Duration;

use futures_util::StreamExt;
use polyroute_core::{codes, CoreError};
use polyroute_protocol::{
    address_blocked, chat_body, chat_url, check_base_url, decode_stream_data, models_url,
    parse_models, probe_body, probe_url, CatalogModel, ProtocolKind, ProtocolMessage, SseDecoder,
};
use reqwest::blocking::Client;
use reqwest::header::{HeaderMap, HeaderValue, AUTHORIZATION, CONTENT_TYPE};
use reqwest::StatusCode;
use serde_json::Value;
use url::Url;
use zeroize::Zeroizing;

use crate::ChatDelta;

const MAX_BODY_BYTES: usize = 2 * 1024 * 1024;

/// Blocking client for custom OpenAI, Anthropic, and Gemini endpoints.
#[derive(Debug, Clone)]
pub struct CustomClient {
    http: Client,
}

impl Default for CustomClient {
    fn default() -> Self {
        Self::new()
    }
}

impl CustomClient {
    /// Creates a client that does not follow redirects.
    pub fn new() -> Self {
        let http = Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .timeout(Duration::from_secs(180))
            .connect_timeout(Duration::from_secs(10))
            .build()
            .unwrap_or_else(|_| Client::new());
        Self { http }
    }

    /// Fetches the upstream model catalog.
    pub fn fetch_models(
        &self,
        protocol: ProtocolKind,
        base_url: &str,
        api_key: &str,
        allow_insecure_http: bool,
    ) -> Result<Vec<CatalogModel>, CoreError> {
        let endpoint = prepare(base_url, allow_insecure_http)?;
        let url = models_url(protocol, &endpoint);
        let response = self
            .http
            .get(url)
            .headers(auth_headers(protocol, api_key)?)
            .timeout(Duration::from_secs(30))
            .send()
            .map_err(map_transport)?;
        let body = read_json(response)?;
        parse_models(protocol, &body)
    }

    /// Sends one short non-streaming request for the selected model.
    pub fn probe_model(
        &self,
        protocol: ProtocolKind,
        base_url: &str,
        api_key: &str,
        model_id: &str,
        allow_insecure_http: bool,
    ) -> Result<(), CoreError> {
        let endpoint = prepare(base_url, allow_insecure_http)?;
        let url = probe_url(protocol, &endpoint, model_id);
        let response = self
            .http
            .post(url)
            .headers(auth_headers(protocol, api_key)?)
            .json(&probe_body(protocol, model_id))
            .timeout(Duration::from_secs(30))
            .send()
            .map_err(map_transport)?;
        let _ = read_json(response)?;
        Ok(())
    }

    /// Streams one chat turn and reports text, reasoning, and usage deltas.
    #[allow(clippy::too_many_arguments)]
    pub fn stream_chat(
        &self,
        protocol: ProtocolKind,
        base_url: &str,
        api_key: &str,
        model_id: &str,
        allow_insecure_http: bool,
        messages: &[ProtocolMessage],
        include_thoughts: bool,
        cancel: &crate::ChatCancel,
        on_delta: &mut dyn FnMut(ChatDelta),
    ) -> Result<String, CoreError> {
        if cancel.is_cancelled() {
            return Err(crate::chat_cancelled());
        }
        let endpoint = prepare(base_url, allow_insecure_http)?;
        let url = chat_url(protocol, &endpoint, model_id);
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .map_err(|_| CoreError::from_code(codes::NETWORK_UNREACHABLE))?;
        runtime.block_on(async {
            let http = reqwest::Client::builder()
                .redirect(reqwest::redirect::Policy::none())
                .timeout(Duration::from_secs(180))
                .connect_timeout(Duration::from_secs(10))
                .build()
                .map_err(|_| CoreError::from_code(codes::NETWORK_UNREACHABLE))?;
            let send = http
                .post(url)
                .headers(auth_headers(protocol, api_key)?)
                .json(&chat_body(
                    protocol,
                    model_id,
                    messages,
                    4096,
                    include_thoughts,
                ))
                .send();
            tokio::pin!(send);
            let response = loop {
                if cancel.is_cancelled() {
                    return Err(crate::chat_cancelled());
                }
                tokio::select! {
                    response = &mut send => break response.map_err(map_transport)?,
                    _ = tokio::time::sleep(Duration::from_millis(50)) => {}
                }
            };
            if !response.status().is_success() {
                return Err(status_error(response.status()));
            }
            let mut stream = response.bytes_stream();
            let mut decoder = SseDecoder::default();
            let mut assistant = String::new();
            loop {
                if cancel.is_cancelled() {
                    return Err(crate::chat_cancelled());
                }
                let chunk = tokio::select! {
                    chunk = stream.next() => chunk,
                    _ = tokio::time::sleep(Duration::from_millis(50)) => continue,
                };
                let Some(chunk) = chunk else {
                    break;
                };
                let bytes = chunk.map_err(map_transport)?;
                for payload in decoder.push(&bytes)? {
                    apply_payload(protocol, &payload, &mut assistant, on_delta)?;
                }
            }
            if let Some(payload) = decoder.finish()? {
                apply_payload(protocol, &payload, &mut assistant, on_delta)?;
            }
            if cancel.is_cancelled() {
                return Err(crate::chat_cancelled());
            }
            Ok(assistant)
        })
    }
}

fn apply_payload(
    protocol: ProtocolKind,
    payload: &str,
    assistant: &mut String,
    on_delta: &mut dyn FnMut(ChatDelta),
) -> Result<(), CoreError> {
    let piece = decode_stream_data(protocol, payload)?;
    if !piece.thinking.is_empty() {
        on_delta(ChatDelta::Thinking(piece.thinking));
    }
    if !piece.text.is_empty() {
        assistant.push_str(&piece.text);
        on_delta(ChatDelta::Text(piece.text));
    }
    if piece.input_tokens.is_some()
        || piece.output_tokens.is_some()
        || piece.cache_read_tokens.is_some()
    {
        on_delta(ChatDelta::TurnUsage {
            input_tokens: piece.input_tokens,
            output_tokens: piece.output_tokens,
            cache_read_tokens: piece.cache_read_tokens,
        });
    }
    Ok(())
}

fn prepare(base_url: &str, allow_insecure_http: bool) -> Result<String, CoreError> {
    let checked = check_base_url(base_url, allow_insecure_http)?;
    let parsed = Url::parse(&checked.base_url)
        .map_err(|_| CoreError::invalid_argument("base_url", "base URL is not allowed"))?;
    let host = parsed
        .host_str()
        .ok_or_else(|| CoreError::invalid_argument("base_url", "base URL is not allowed"))?;
    let port = parsed.port_or_known_default().unwrap_or(443);
    let addresses = (host, port)
        .to_socket_addrs()
        .map_err(|_| CoreError::from_code(codes::NETWORK_UNREACHABLE))?;
    let mut saw_address = false;
    for address in addresses {
        saw_address = true;
        if address_blocked(address.ip(), checked.insecure_http) {
            return Err(CoreError::invalid_argument(
                "base_url",
                "base URL is not allowed",
            ));
        }
    }
    if !saw_address {
        return Err(CoreError::from_code(codes::NETWORK_UNREACHABLE));
    }
    Ok(checked.base_url)
}

fn auth_headers(protocol: ProtocolKind, api_key: &str) -> Result<HeaderMap, CoreError> {
    let mut headers = HeaderMap::new();
    headers.insert(CONTENT_TYPE, HeaderValue::from_static("application/json"));
    let key = Zeroizing::new(api_key.trim().to_string());
    if key.is_empty() {
        return Ok(headers);
    }
    match protocol {
        ProtocolKind::AnthropicMessages => {
            headers.insert(
                "x-api-key",
                HeaderValue::from_str(&key).map_err(|_| invalid_key())?,
            );
            headers.insert("anthropic-version", HeaderValue::from_static("2023-06-01"));
        }
        ProtocolKind::Gemini => {
            headers.insert(
                "x-goog-api-key",
                HeaderValue::from_str(&key).map_err(|_| invalid_key())?,
            );
        }
        ProtocolKind::OpenAiChat | ProtocolKind::OpenAiResponses => {
            let value = format!("Bearer {}", key.as_str());
            headers.insert(
                AUTHORIZATION,
                HeaderValue::from_str(&value).map_err(|_| invalid_key())?,
            );
        }
    }
    Ok(headers)
}

fn read_json(response: reqwest::blocking::Response) -> Result<Value, CoreError> {
    let status = response.status();
    if !status.is_success() {
        return Err(status_error(status));
    }
    let bytes = response
        .bytes()
        .map_err(|_| CoreError::from_code(codes::NETWORK_UNREACHABLE))?;
    if bytes.len() > MAX_BODY_BYTES {
        return Err(CoreError::from_code(codes::UPSTREAM_PROTOCOL_ERROR));
    }
    serde_json::from_slice(&bytes).map_err(|_| CoreError::from_code(codes::UPSTREAM_PROTOCOL_ERROR))
}

fn status_error(status: StatusCode) -> CoreError {
    match status.as_u16() {
        401 => CoreError::from_code(codes::PROVIDER_AUTH_INVALID),
        403 => CoreError::from_code(codes::PERMISSION_UPSTREAM_DENIED),
        429 => CoreError::from_code(codes::PROVIDER_RATE_LIMITED),
        500..=599 => CoreError::from_code(codes::UPSTREAM_UNAVAILABLE),
        _ => CoreError::from_code(codes::UPSTREAM_PROTOCOL_ERROR),
    }
}

fn map_transport(error: reqwest::Error) -> CoreError {
    if error.is_timeout() {
        CoreError::from_code(codes::TIMEOUT_DEADLINE_EXCEEDED)
    } else {
        CoreError::from_code(codes::NETWORK_UNREACHABLE)
    }
}

fn invalid_key() -> CoreError {
    CoreError::invalid_argument("api_key", "API key is not valid header text")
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
                let mut buffer = [0u8; 8192];
                let _ = stream.read(&mut buffer);
                let response = format!(
                    "HTTP/1.1 {status}\r\nContent-Type: application/json\r\nContent-Length: {}\r\nConnection: close\r\n\r\n{body}",
                    body.len()
                );
                let _ = stream.write_all(response.as_bytes());
            }
        });
        format!("http://{address}/v1")
    }

    #[test]
    fn fetches_openai_models_from_local_server() {
        let base = spawn_once("200 OK", r#"{"data":[{"id":"local-model"}]}"#);
        let models = CustomClient::new()
            .fetch_models(ProtocolKind::OpenAiChat, &base, "test-key", true)
            .unwrap();
        assert_eq!(models[0].id, "local-model");
    }

    #[test]
    fn streams_openai_sse_and_usage() {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let address = listener.local_addr().unwrap();
        thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut buffer = [0u8; 8192];
                let _ = stream.read(&mut buffer);
                let body = concat!(
                    "data: {\"choices\":[{\"delta\":{\"content\":\"Hi \"}}]}\n\n",
                    "data: {\"choices\":[{\"delta\":{\"content\":\"there\"}}],",
                    "\"usage\":{\"prompt_tokens\":2,\"completion_tokens\":1}}\n\n",
                    "data: [DONE]\n\n"
                );
                let head = format!(
                    "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                    body.len()
                );
                let _ = stream.write_all(head.as_bytes());
                let _ = stream.write_all(body.as_bytes());
            }
        });
        let base = format!("http://{address}/v1");
        let mut text = String::new();
        let mut usage = None;
        let full = CustomClient::new()
            .stream_chat(
                ProtocolKind::OpenAiChat,
                &base,
                "test-key",
                "local-model",
                true,
                &[ProtocolMessage {
                    role: "user".into(),
                    content: "hello".into(),
                }],
                false,
                &crate::ChatCancel::new(),
                &mut |delta| match delta {
                    ChatDelta::Text(chunk) => text.push_str(&chunk),
                    ChatDelta::TurnUsage {
                        input_tokens,
                        output_tokens,
                        cache_read_tokens: _,
                    } => usage = Some((input_tokens, output_tokens)),
                    ChatDelta::Thinking(_) => {}
                },
            )
            .unwrap();
        assert_eq!(full, "Hi there");
        assert_eq!(text, "Hi there");
        assert_eq!(usage, Some((Some(2), Some(1))));
    }

    #[test]
    fn maps_unauthorized_without_echoing_body() {
        let base = spawn_once("401 Unauthorized", r#"{"error":"secret-should-not-leak"}"#);
        let error = CustomClient::new()
            .fetch_models(ProtocolKind::OpenAiChat, &base, "bad-key", true)
            .unwrap_err();
        assert_eq!(error.code, codes::PROVIDER_AUTH_INVALID);
        assert!(!error.message.contains("secret-should-not-leak"));
    }

    #[test]
    fn stream_chat_stops_when_cancelled() {
        let listener = TcpListener::bind("127.0.0.1:0").expect("bind");
        let address = listener.local_addr().unwrap();
        thread::spawn(move || {
            if let Ok((mut stream, _)) = listener.accept() {
                let mut buffer = [0u8; 8192];
                let _ = stream.read(&mut buffer);
                let head = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nConnection: close\r\n\r\n";
                let _ = stream.write_all(head.as_bytes());
                thread::sleep(Duration::from_secs(2));
            }
        });
        let base = format!("http://{address}/v1");
        let cancel = crate::ChatCancel::new();
        let worker_cancel = cancel.clone();
        let worker = thread::spawn(move || {
            CustomClient::new().stream_chat(
                ProtocolKind::OpenAiChat,
                &base,
                "test-key",
                "local-model",
                true,
                &[ProtocolMessage {
                    role: "user".into(),
                    content: "hello".into(),
                }],
                false,
                &worker_cancel,
                &mut |_| {},
            )
        });
        thread::sleep(Duration::from_millis(200));
        cancel.cancel();
        let error = worker.join().expect("join").unwrap_err();
        assert_eq!(error.code, codes::CHAT_CANCELLED);
    }
}
