//! Core domain types and pure business rules for PolyRoute.
//!
//! M1 keeps this crate intentionally small: contract compatibility, the
//! centralized error model, a handshake description and a deterministic echo
//! chunker used to prove the Flutter -> Rust streaming path. Provider, routing,
//! agent, and storage services land in later milestones.

#![forbid(unsafe_code)]

pub mod contract;
pub mod error;

pub use contract::{is_client_contract_compatible, ContractVersion, CONTRACT_VERSION};
pub use error::{
    codes, sanitize_detail_value, ActionTarget, CoreError, DetailEntry, DetailKey, ErrorActionKind,
    ErrorCategory, ErrorCodeDescriptor, ErrorDetails, FieldError, SettingsSection, SuggestedAction,
    ERROR_CODE_REGISTRY,
};

/// Core package version.
pub const CORE_VERSION: &str = env!("CARGO_PKG_VERSION");

/// SQLite schema version owned by the storage crate.
pub const SCHEMA_VERSION: u32 = 12;

/// Handshake information returned to the Flutter shell.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HandshakeInfo {
    pub contract_version: String,
    pub core_version: String,
    pub schema_version: u32,
    pub capabilities: Vec<String>,
}

/// Returns the M1 handshake payload.
pub fn handshake_info() -> HandshakeInfo {
    HandshakeInfo {
        contract_version: CONTRACT_VERSION.to_string(),
        core_version: CORE_VERSION.to_string(),
        schema_version: SCHEMA_VERSION,
        capabilities: vec![
            "dev.echo".to_string(),
            "provider.subscription.cursor".to_string(),
            "chat.cursor".to_string(),
            "provider.custom".to_string(),
            "provider.preset.chatgpt".to_string(),
            "provider.presets".to_string(),
            "chat.api_key".to_string(),
            "catalog.models_dev".to_string(),
            "chat.cancel".to_string(),
            "chat.reasoning".to_string(),
            "usage.ledger".to_string(),
        ],
    }
}

/// Splits `text` into UTF-8 safe chunks of at most `chunk_size` characters.
///
/// A `chunk_size` of zero is treated as one character so callers can never
/// create an infinite loop. An empty input yields an empty vector.
pub fn echo_chunks(text: &str, chunk_size: usize) -> Vec<String> {
    if text.is_empty() {
        return Vec::new();
    }

    let chunk_size = chunk_size.max(1);
    let mut chunks = Vec::new();
    let mut current = String::new();
    let mut current_chars = 0usize;

    for ch in text.chars() {
        if current_chars == chunk_size {
            chunks.push(std::mem::take(&mut current));
            current_chars = 0;
        }
        current.push(ch);
        current_chars += 1;
    }

    if !current.is_empty() {
        chunks.push(current);
    }

    chunks
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn handshake_describes_m1_contract() {
        let info = handshake_info();

        assert_eq!(info.contract_version, CONTRACT_VERSION);
        assert_eq!(info.core_version, env!("CARGO_PKG_VERSION"));
        assert_eq!(info.schema_version, 12);
        assert_eq!(
            info.capabilities,
            vec![
                "dev.echo".to_string(),
                "provider.subscription.cursor".to_string(),
                "chat.cursor".to_string(),
                "provider.custom".to_string(),
                "provider.preset.chatgpt".to_string(),
                "provider.presets".to_string(),
                "chat.api_key".to_string(),
                "catalog.models_dev".to_string(),
                "chat.cancel".to_string(),
                "chat.reasoning".to_string(),
                "usage.ledger".to_string()
            ]
        );
    }

    #[test]
    fn echo_chunks_handles_empty_input() {
        assert!(echo_chunks("", 4).is_empty());
    }

    #[test]
    fn echo_chunks_is_utf8_safe_and_reassembles() {
        let chunks = echo_chunks("你好，PolyRoute 👋", 3);

        assert_eq!(chunks, vec!["你好，", "Pol", "yRo", "ute", " 👋"]);
        assert_eq!(chunks.concat(), "你好，PolyRoute 👋");
    }

    #[test]
    fn echo_chunks_treats_zero_as_one() {
        assert_eq!(echo_chunks("abc", 0), vec!["a", "b", "c"]);
    }

    #[test]
    fn echo_chunks_preserves_trailing_partial_chunk() {
        assert_eq!(echo_chunks("hello", 2), vec!["he", "ll", "o"]);
    }
}
