//! Canonical request and stream decoding for API-key provider protocols.
//!
//! This crate does not open sockets or choose accounts. Callers supply the
//! base URL, model id, and conversation, then interpret the returned bytes.

#![forbid(unsafe_code)]
#![allow(clippy::result_large_err)]

use std::net::{IpAddr, Ipv4Addr, Ipv6Addr};

use polyroute_core::CoreError;
use serde_json::{json, Value};
use url::Url;

/// Wire protocol selected for a custom provider.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ProtocolKind {
    /// OpenAI Chat Completions.
    OpenAiChat,
    /// OpenAI Responses.
    OpenAiResponses,
    /// Anthropic Messages.
    AnthropicMessages,
    /// Google Gemini generateContent.
    Gemini,
}

impl ProtocolKind {
    /// Parses the stable protocol id used by storage and FFI.
    pub fn parse(value: &str) -> Option<Self> {
        match value {
            "openai_chat" => Some(Self::OpenAiChat),
            "openai_responses" => Some(Self::OpenAiResponses),
            "anthropic_messages" => Some(Self::AnthropicMessages),
            "gemini" => Some(Self::Gemini),
            _ => None,
        }
    }

    /// Stable protocol id.
    pub fn as_str(self) -> &'static str {
        match self {
            Self::OpenAiChat => "openai_chat",
            Self::OpenAiResponses => "openai_responses",
            Self::AnthropicMessages => "anthropic_messages",
            Self::Gemini => "gemini",
        }
    }
}

/// One conversation turn sent to an upstream model.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProtocolMessage {
    /// `user` or `assistant`.
    pub role: String,
    /// Plain text content.
    pub content: String,
}

/// Model entry returned by a catalog request.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CatalogModel {
    /// Upstream model id.
    pub id: String,
    /// Display name when the upstream provides one.
    pub display_name: String,
}

/// Incremental event decoded from one SSE payload.
#[derive(Debug, Clone, Default, PartialEq, Eq)]
pub struct StreamPiece {
    /// Visible assistant text.
    pub text: String,
    /// Reasoning text, when the protocol reports it separately.
    pub thinking: String,
    /// Input tokens reported by the upstream, if present.
    pub input_tokens: Option<u64>,
    /// Output tokens reported by the upstream, if present.
    pub output_tokens: Option<u64>,
    /// Cache-read tokens reported by the upstream, if present.
    pub cache_read_tokens: Option<u64>,
    /// True when the upstream signaled the end of the stream.
    pub done: bool,
}

/// Checked provider endpoint.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CheckedEndpoint {
    /// URL without a trailing slash, query, or fragment.
    pub base_url: String,
    /// True when the URL uses cleartext HTTP.
    pub insecure_http: bool,
}

/// Validates a user-supplied base URL.
///
/// HTTPS is accepted for public hosts. Cleartext HTTP is accepted only for
/// loopback, private, link-local, or `.local` hosts, and only when the caller
/// has already recorded the user's confirmation. Cloud metadata hosts are
/// always rejected.
pub fn check_base_url(raw: &str, allow_insecure_http: bool) -> Result<CheckedEndpoint, CoreError> {
    let trimmed = raw.trim();
    let parsed = Url::parse(trimmed).map_err(|_| invalid_url())?;
    if parsed.username() != "" || parsed.password().is_some() {
        return Err(invalid_url());
    }
    if parsed.query().is_some() || parsed.fragment().is_some() {
        return Err(invalid_url());
    }
    let host = parsed.host_str().ok_or_else(invalid_url)?;
    if is_metadata_host(host) {
        return Err(invalid_url());
    }
    let insecure = match parsed.scheme() {
        "https" => false,
        "http" => {
            if !allow_insecure_http || !host_allows_cleartext(host) {
                return Err(invalid_url());
            }
            true
        }
        _ => return Err(invalid_url()),
    };
    let mut normalized = parsed;
    normalized.set_query(None);
    normalized.set_fragment(None);
    let mut base_url = normalized.to_string();
    while base_url.ends_with('/') {
        base_url.pop();
    }
    if base_url.is_empty() {
        return Err(invalid_url());
    }
    Ok(CheckedEndpoint {
        base_url,
        insecure_http: insecure,
    })
}

/// Returns true when a resolved address must not be contacted.
pub fn address_blocked(ip: IpAddr, insecure_http: bool) -> bool {
    if is_metadata_ip(ip) {
        return true;
    }
    if insecure_http {
        return !is_local_ip(ip);
    }
    false
}

/// Builds the model-catalog URL for a checked base URL.
pub fn models_url(protocol: ProtocolKind, base_url: &str) -> String {
    match protocol {
        ProtocolKind::OpenAiChat | ProtocolKind::OpenAiResponses => join(base_url, "/models"),
        ProtocolKind::AnthropicMessages => join(base_url, "/v1/models"),
        ProtocolKind::Gemini => join(base_url, "/v1beta/models"),
    }
}

/// Builds the streaming chat URL.
pub fn chat_url(protocol: ProtocolKind, base_url: &str, model_id: &str) -> String {
    match protocol {
        ProtocolKind::OpenAiChat => join(base_url, "/chat/completions"),
        ProtocolKind::OpenAiResponses => join(base_url, "/responses"),
        ProtocolKind::AnthropicMessages => join(base_url, "/v1/messages"),
        ProtocolKind::Gemini => {
            let model = gemini_model_id(model_id);
            join(
                base_url,
                &format!("/v1beta/models/{model}:streamGenerateContent?alt=sse"),
            )
        }
    }
}

/// JSON body for a streaming chat request.
pub fn chat_body(
    protocol: ProtocolKind,
    model_id: &str,
    messages: &[ProtocolMessage],
    max_tokens: u32,
    include_thoughts: bool,
) -> Value {
    match protocol {
        ProtocolKind::OpenAiChat => json!({
            "model": model_id,
            "stream": true,
            "stream_options": { "include_usage": true },
            "messages": messages.iter().map(openai_message).collect::<Vec<_>>(),
        }),
        ProtocolKind::OpenAiResponses => json!({
            "model": model_id,
            "stream": true,
            "input": messages.iter().map(openai_message).collect::<Vec<_>>(),
        }),
        ProtocolKind::AnthropicMessages => json!({
            "model": model_id,
            "max_tokens": max_tokens,
            "stream": true,
            "messages": messages.iter().map(openai_message).collect::<Vec<_>>(),
        }),
        ProtocolKind::Gemini => {
            let mut body = json!({
                "contents": messages.iter().map(gemini_content).collect::<Vec<_>>(),
            });
            if include_thoughts {
                body["generationConfig"] = json!({
                    "thinkingConfig": { "includeThoughts": true }
                });
            }
            body
        }
    }
}

/// JSON body for a short connectivity probe.
pub fn probe_body(protocol: ProtocolKind, model_id: &str) -> Value {
    let messages = [ProtocolMessage {
        role: "user".to_string(),
        content: "ping".to_string(),
    }];
    match protocol {
        ProtocolKind::Gemini => chat_body(protocol, model_id, &messages, 16, false),
        _ => {
            let mut body = chat_body(protocol, model_id, &messages, 16, false);
            if let Some(object) = body.as_object_mut() {
                object.insert("stream".to_string(), json!(false));
                object.remove("stream_options");
            }
            body
        }
    }
}

/// Non-streaming probe URL. Gemini uses generateContent instead of the stream path.
pub fn probe_url(protocol: ProtocolKind, base_url: &str, model_id: &str) -> String {
    match protocol {
        ProtocolKind::Gemini => {
            let model = gemini_model_id(model_id);
            join(base_url, &format!("/v1beta/models/{model}:generateContent"))
        }
        _ => chat_url(protocol, base_url, model_id),
    }
}

/// Parses a model catalog response.
pub fn parse_models(protocol: ProtocolKind, body: &Value) -> Result<Vec<CatalogModel>, CoreError> {
    let items = match protocol {
        ProtocolKind::Gemini => body.get("models").and_then(Value::as_array),
        _ => body.get("data").and_then(Value::as_array),
    }
    .ok_or_else(protocol_error)?;
    let mut models = Vec::new();
    for item in items {
        let id = match protocol {
            ProtocolKind::Gemini => item
                .get("name")
                .and_then(Value::as_str)
                .map(gemini_model_id)
                .unwrap_or_default(),
            _ => item
                .get("id")
                .and_then(Value::as_str)
                .unwrap_or("")
                .trim()
                .to_string(),
        };
        if id.is_empty() {
            continue;
        }
        let display_name = item
            .get("display_name")
            .or_else(|| item.get("displayName"))
            .and_then(Value::as_str)
            .map(str::trim)
            .filter(|value| !value.is_empty())
            .unwrap_or(id.as_str())
            .to_string();
        models.push(CatalogModel { id, display_name });
    }
    Ok(models)
}

/// Decodes one SSE `data` payload for the selected protocol.
pub fn decode_stream_data(protocol: ProtocolKind, data: &str) -> Result<StreamPiece, CoreError> {
    let trimmed = data.trim();
    if trimmed.is_empty() {
        return Ok(StreamPiece::default());
    }
    if trimmed == "[DONE]" {
        return Ok(StreamPiece {
            done: true,
            ..StreamPiece::default()
        });
    }
    let value: Value = serde_json::from_str(trimmed).map_err(|_| protocol_error())?;
    match protocol {
        ProtocolKind::OpenAiChat => decode_openai_chat(&value),
        ProtocolKind::OpenAiResponses => decode_openai_responses(&value),
        ProtocolKind::AnthropicMessages => decode_anthropic(&value),
        ProtocolKind::Gemini => decode_gemini(&value),
    }
}

/// Incremental SSE decoder. Byte chunks may split UTF-8 sequences.
#[derive(Debug, Default)]
pub struct SseDecoder {
    buffer: Vec<u8>,
    data_lines: Vec<String>,
}

impl SseDecoder {
    /// Feeds raw bytes and returns completed `data` payloads.
    pub fn push(&mut self, chunk: &[u8]) -> Result<Vec<String>, CoreError> {
        self.buffer.extend_from_slice(chunk);
        let mut payloads = Vec::new();
        while let Some(newline) = self.buffer.iter().position(|byte| *byte == b'\n') {
            let mut line = self.buffer.drain(..=newline).collect::<Vec<_>>();
            if line.last() == Some(&b'\n') {
                line.pop();
            }
            if line.last() == Some(&b'\r') {
                line.pop();
            }
            let text = String::from_utf8(line).map_err(|_| protocol_error())?;
            if text.is_empty() {
                if !self.data_lines.is_empty() {
                    payloads.push(self.data_lines.join("\n"));
                    self.data_lines.clear();
                }
                continue;
            }
            if text.starts_with(':') {
                continue;
            }
            if let Some(data) = text.strip_prefix("data:") {
                self.data_lines
                    .push(data.strip_prefix(' ').unwrap_or(data).to_string());
            }
        }
        Ok(payloads)
    }

    /// Flushes a trailing event that was not followed by a blank line.
    pub fn finish(&mut self) -> Result<Option<String>, CoreError> {
        if !self.buffer.is_empty() {
            let rest = std::mem::take(&mut self.buffer);
            let text = String::from_utf8(rest).map_err(|_| protocol_error())?;
            if let Some(data) = text.strip_prefix("data:") {
                self.data_lines
                    .push(data.strip_prefix(' ').unwrap_or(data).trim().to_string());
            }
        }
        if self.data_lines.is_empty() {
            Ok(None)
        } else {
            let payload = self.data_lines.join("\n");
            self.data_lines.clear();
            Ok(Some(payload))
        }
    }
}

fn decode_openai_chat(value: &Value) -> Result<StreamPiece, CoreError> {
    let mut piece = StreamPiece::default();
    if let Some(choice) = value
        .get("choices")
        .and_then(Value::as_array)
        .and_then(|items| items.first())
    {
        if let Some(delta) = choice.get("delta") {
            piece.text = delta
                .get("content")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_string();
            piece.thinking = delta
                .get("reasoning_content")
                .or_else(|| delta.get("reasoning"))
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_string();
        }
    }
    read_usage(value.get("usage"), &mut piece);
    Ok(piece)
}

fn decode_openai_responses(value: &Value) -> Result<StreamPiece, CoreError> {
    let mut piece = StreamPiece::default();
    let kind = value.get("type").and_then(Value::as_str).unwrap_or("");
    match kind {
        "response.output_text.delta" => {
            piece.text = value
                .get("delta")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_string();
        }
        "response.reasoning_text.delta" | "response.reasoning_summary_text.delta" => {
            piece.thinking = value
                .get("delta")
                .and_then(Value::as_str)
                .unwrap_or("")
                .to_string();
        }
        "response.completed" => {
            piece.done = true;
            read_usage(
                value.get("response").and_then(|item| item.get("usage")),
                &mut piece,
            );
        }
        "response.failed" | "error" => return Err(protocol_error()),
        _ => {}
    }
    Ok(piece)
}

fn decode_anthropic(value: &Value) -> Result<StreamPiece, CoreError> {
    let mut piece = StreamPiece::default();
    let kind = value.get("type").and_then(Value::as_str).unwrap_or("");
    match kind {
        "content_block_delta" => {
            if let Some(delta) = value.get("delta") {
                let delta_type = delta.get("type").and_then(Value::as_str).unwrap_or("");
                if delta_type == "text_delta" {
                    piece.text = delta
                        .get("text")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string();
                } else if delta_type == "thinking_delta" {
                    piece.thinking = delta
                        .get("thinking")
                        .and_then(Value::as_str)
                        .unwrap_or("")
                        .to_string();
                }
            }
        }
        "message_delta" => read_usage(value.get("usage"), &mut piece),
        "message_stop" => piece.done = true,
        "error" => return Err(protocol_error()),
        _ => {}
    }
    if piece.input_tokens.is_none() {
        read_usage(
            value.get("message").and_then(|item| item.get("usage")),
            &mut piece,
        );
    }
    Ok(piece)
}

fn decode_gemini(value: &Value) -> Result<StreamPiece, CoreError> {
    let mut piece = StreamPiece::default();
    if let Some(parts) = value
        .get("candidates")
        .and_then(Value::as_array)
        .and_then(|items| items.first())
        .and_then(|item| item.get("content"))
        .and_then(|item| item.get("parts"))
        .and_then(Value::as_array)
    {
        for part in parts {
            if let Some(text) = part.get("text").and_then(Value::as_str) {
                if part.get("thought").and_then(Value::as_bool) == Some(true) {
                    piece.thinking.push_str(text);
                } else {
                    piece.text.push_str(text);
                }
            }
        }
    }
    read_usage(value.get("usageMetadata"), &mut piece);
    Ok(piece)
}

fn read_usage(usage: Option<&Value>, piece: &mut StreamPiece) {
    let Some(usage) = usage else {
        return;
    };
    piece.input_tokens = usage
        .get("prompt_tokens")
        .or_else(|| usage.get("input_tokens"))
        .or_else(|| usage.get("promptTokenCount"))
        .and_then(Value::as_u64)
        .or(piece.input_tokens);
    piece.output_tokens = usage
        .get("completion_tokens")
        .or_else(|| usage.get("output_tokens"))
        .or_else(|| usage.get("candidatesTokenCount"))
        .and_then(Value::as_u64)
        .or(piece.output_tokens);
    piece.cache_read_tokens = usage
        .get("cache_read_input_tokens")
        .or_else(|| usage.get("cachedContentTokenCount"))
        .or_else(|| {
            usage
                .get("prompt_tokens_details")
                .and_then(|details| details.get("cached_tokens"))
        })
        .or_else(|| {
            usage
                .get("input_tokens_details")
                .and_then(|details| details.get("cached_tokens"))
        })
        .and_then(Value::as_u64)
        .or(piece.cache_read_tokens);
}

fn openai_message(message: &ProtocolMessage) -> Value {
    json!({ "role": message.role, "content": message.content })
}

fn gemini_content(message: &ProtocolMessage) -> Value {
    let role = if message.role == "assistant" {
        "model"
    } else {
        "user"
    };
    json!({ "role": role, "parts": [{ "text": message.content }] })
}

fn gemini_model_id(model_id: &str) -> String {
    model_id
        .trim()
        .strip_prefix("models/")
        .unwrap_or(model_id.trim())
        .to_string()
}

fn join(base_url: &str, path: &str) -> String {
    format!("{}{path}", base_url.trim_end_matches('/'))
}

fn invalid_url() -> CoreError {
    CoreError::invalid_argument("base_url", "base URL is not allowed")
}

fn protocol_error() -> CoreError {
    CoreError::from_code(polyroute_core::codes::UPSTREAM_PROTOCOL_ERROR)
}

fn is_metadata_host(host: &str) -> bool {
    let host = host.trim_end_matches('.').to_ascii_lowercase();
    host == "metadata.google.internal" || host == "metadata" || host == "169.254.169.254"
}

fn host_allows_cleartext(host: &str) -> bool {
    let host = host.trim_end_matches('.').to_ascii_lowercase();
    if host == "localhost" || host.ends_with(".local") || host.ends_with(".localhost") {
        return true;
    }
    host.parse::<IpAddr>().is_ok_and(is_local_ip)
}

fn is_local_ip(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(ip) => {
            ip.is_loopback() || ip.is_private() || ip.is_link_local() || ip.is_unspecified()
        }
        IpAddr::V6(ip) => ip.is_loopback() || ip.is_unique_local() || ip.is_unicast_link_local(),
    }
}

fn is_metadata_ip(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(ip) => ip == Ipv4Addr::new(169, 254, 169, 254),
        IpAddr::V6(ip) => ip == Ipv6Addr::new(0xfd00, 0, 0, 0, 0, 0, 0, 0xfd),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_public_http_and_metadata() {
        assert!(check_base_url("http://example.com/v1", true).is_err());
        assert!(check_base_url("https://169.254.169.254/", false).is_err());
        assert!(check_base_url("http://127.0.0.1:11434/v1", false).is_err());
        let local = check_base_url("http://127.0.0.1:11434/v1/", true).unwrap();
        assert_eq!(local.base_url, "http://127.0.0.1:11434/v1");
        assert!(local.insecure_http);
        let remote = check_base_url("https://api.example.com/v1", false).unwrap();
        assert!(!remote.insecure_http);
    }

    #[test]
    fn sse_decoder_keeps_split_utf8_and_multiline_data() {
        let mut decoder = SseDecoder::default();
        let payload = "data: 你好\n\n";
        let bytes = payload.as_bytes();
        let split = "data: ".len() + 1;
        assert!(decoder.push(&bytes[..split]).unwrap().is_empty());
        let events = decoder.push(&bytes[split..]).unwrap();
        assert_eq!(events, vec!["你好".to_string()]);

        let mut decoder = SseDecoder::default();
        let payload = "data: {\"a\":1}\ndata: {\"b\":2}\n\n";
        let events = decoder.push(payload.as_bytes()).unwrap();
        assert_eq!(events, vec!["{\"a\":1}\n{\"b\":2}".to_string()]);
    }

    #[test]
    fn decodes_each_protocol_stream() {
        let chat = decode_stream_data(
            ProtocolKind::OpenAiChat,
            r#"{"choices":[{"delta":{"content":"Hi"}}],"usage":{"prompt_tokens":3,"completion_tokens":1}}"#,
        )
        .unwrap();
        assert_eq!(chat.text, "Hi");
        assert_eq!(chat.input_tokens, Some(3));

        let responses = decode_stream_data(
            ProtocolKind::OpenAiResponses,
            r#"{"type":"response.output_text.delta","delta":"Yo"}"#,
        )
        .unwrap();
        assert_eq!(responses.text, "Yo");

        let anthropic = decode_stream_data(
            ProtocolKind::AnthropicMessages,
            r#"{"type":"content_block_delta","delta":{"type":"text_delta","text":"Hey"}}"#,
        )
        .unwrap();
        assert_eq!(anthropic.text, "Hey");

        let gemini = decode_stream_data(
            ProtocolKind::Gemini,
            r#"{"candidates":[{"content":{"parts":[{"text":"Hi"}]}}],"usageMetadata":{"promptTokenCount":2,"candidatesTokenCount":1}}"#,
        )
        .unwrap();
        assert_eq!(gemini.text, "Hi");
        assert_eq!(gemini.output_tokens, Some(1));
        assert!(
            decode_stream_data(ProtocolKind::OpenAiChat, "[DONE]")
                .unwrap()
                .done
        );
    }

    #[test]
    fn parses_catalogs_and_builds_urls() {
        let openai = parse_models(
            ProtocolKind::OpenAiChat,
            &json!({"data":[{"id":"gpt-test"}]}),
        )
        .unwrap();
        assert_eq!(openai[0].id, "gpt-test");
        let gemini = parse_models(
            ProtocolKind::Gemini,
            &json!({"models":[{"name":"models/gemini-test","displayName":"Gemini Test"}]}),
        )
        .unwrap();
        assert_eq!(gemini[0].id, "gemini-test");
        assert_eq!(
            chat_url(
                ProtocolKind::Gemini,
                "https://generativelanguage.googleapis.com",
                "gemini-test"
            ),
            "https://generativelanguage.googleapis.com/v1beta/models/gemini-test:streamGenerateContent?alt=sse"
        );
        assert_eq!(
            models_url(ProtocolKind::AnthropicMessages, "https://api.anthropic.com"),
            "https://api.anthropic.com/v1/models"
        );
    }

    #[test]
    fn decodes_reasoning_separately_from_visible_text() {
        let chat = decode_stream_data(
            ProtocolKind::OpenAiChat,
            r#"{"choices":[{"delta":{"reasoning_content":"Plan"}}]}"#,
        )
        .unwrap();
        assert_eq!(chat.thinking, "Plan");
        assert!(chat.text.is_empty());

        let responses = decode_stream_data(
            ProtocolKind::OpenAiResponses,
            r#"{"type":"response.reasoning_summary_text.delta","delta":"Think"}"#,
        )
        .unwrap();
        assert_eq!(responses.thinking, "Think");

        let anthropic = decode_stream_data(
            ProtocolKind::AnthropicMessages,
            r#"{"type":"content_block_delta","delta":{"type":"thinking_delta","thinking":"Step"}}"#,
        )
        .unwrap();
        assert_eq!(anthropic.thinking, "Step");

        let gemini = decode_stream_data(
            ProtocolKind::Gemini,
            r#"{"candidates":[{"content":{"parts":[{"text":"Why","thought":true},{"text":"Hi"}]}}]}"#, 
        )
        .unwrap();
        assert_eq!(gemini.thinking, "Why");
        assert_eq!(gemini.text, "Hi");

        let messages = [ProtocolMessage {
            role: "user".to_string(),
            content: "Hi".to_string(),
        }];
        let body = chat_body(ProtocolKind::Gemini, "gemini-test", &messages, 16, true);
        assert_eq!(
            body["generationConfig"]["thinkingConfig"]["includeThoughts"],
            true
        );
        let quiet = chat_body(ProtocolKind::Gemini, "gemini-test", &messages, 16, false);
        assert!(quiet.get("generationConfig").is_none());
    }

    #[test]
    fn decodes_reported_cache_reads() {
        let chat = decode_stream_data(
            ProtocolKind::OpenAiChat,
            r#"{"usage":{"prompt_tokens":9,"prompt_tokens_details":{"cached_tokens":4}}}"#,
        )
        .unwrap();
        assert_eq!(chat.cache_read_tokens, Some(4));

        let responses = decode_stream_data(
            ProtocolKind::OpenAiResponses,
            r#"{"type":"response.completed","response":{"usage":{"input_tokens":8,"input_tokens_details":{"cached_tokens":3}}}}"#,
        )
        .unwrap();
        assert_eq!(responses.cache_read_tokens, Some(3));

        let anthropic = decode_stream_data(
            ProtocolKind::AnthropicMessages,
            r#"{"type":"message_delta","usage":{"output_tokens":2,"cache_read_input_tokens":5}}"#,
        )
        .unwrap();
        assert_eq!(anthropic.cache_read_tokens, Some(5));

        let gemini = decode_stream_data(
            ProtocolKind::Gemini,
            r#"{"usageMetadata":{"promptTokenCount":6,"cachedContentTokenCount":2}}"#,
        )
        .unwrap();
        assert_eq!(gemini.cache_read_tokens, Some(2));

        let missing = decode_stream_data(
            ProtocolKind::OpenAiChat,
            r#"{"usage":{"prompt_tokens":9,"completion_tokens":1}}"#,
        )
        .unwrap();
        assert_eq!(missing.cache_read_tokens, None);
    }
}
