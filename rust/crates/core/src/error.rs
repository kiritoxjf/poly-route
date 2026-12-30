//! M1 error model skeleton.
//!
//! Lives in `polyroute-core` so business rules never scatter raw error strings.
//! The FFI layer maps [`CoreError`] into `CoreErrorDto` and enforces sanitizing.

use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{SystemTime, UNIX_EPOCH};

/// Stable error codes implemented in M1.
pub mod codes {
    pub const VALIDATION_INVALID_ARGUMENT: &str = "validation.invalid_argument";
    pub const CORE_CONTRACT_INCOMPATIBLE: &str = "core.contract_incompatible";
    pub const CORE_NOT_INITIALIZED: &str = "core.not_initialized";
    pub const CORE_ALREADY_INITIALIZED: &str = "core.already_initialized";
    pub const AUTH_PENDING: &str = "auth.pending";
    pub const AUTH_FAILED: &str = "auth.failed";
    pub const AUTH_REAUTH_REQUIRED: &str = "auth.reauth_required";
    pub const AUTH_SESSION_NOT_FOUND: &str = "auth.session_not_found";
    pub const QUOTA_EXCEEDED: &str = "quota.exceeded";
    pub const PERMISSION_UPSTREAM_DENIED: &str = "permission.upstream_denied";
    pub const NETWORK_UNREACHABLE: &str = "network.unreachable";
    pub const TIMEOUT_DEADLINE_EXCEEDED: &str = "timeout.deadline_exceeded";
    pub const UPSTREAM_UNAVAILABLE: &str = "upstream.unavailable";
    pub const UPSTREAM_CLIENT_OUTDATED: &str = "upstream.client_outdated";
    pub const UPSTREAM_PROTOCOL_ERROR: &str = "upstream.protocol_error";
    pub const PROVIDER_NOT_FOUND: &str = "provider.not_found";
    pub const PROVIDER_AUTH_INVALID: &str = "provider.auth_invalid";
    pub const PROVIDER_RATE_LIMITED: &str = "provider.rate_limited";
    pub const ACCOUNT_NOT_FOUND: &str = "account.not_found";
    pub const STORAGE_FAILED: &str = "storage.failed";
    pub const STORAGE_MIGRATION_FAILED: &str = "core.storage_migration_failed";
    pub const CRYPTO_VAULT_UNAVAILABLE: &str = "crypto.vault_unavailable";
    pub const INTERNAL_UNEXPECTED: &str = "internal.unexpected";
    pub const CHAT_CANCELLED: &str = "chat.cancelled";
}

/// Coarse category used for statistics, logging and UI tone.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ErrorCategory {
    Validation,
    Auth,
    Permission,
    NotFound,
    Conflict,
    RateLimit,
    Quota,
    Network,
    Timeout,
    Cancelled,
    Upstream,
    Routing,
    Agent,
    Tool,
    Mcp,
    Stream,
    Storage,
    Crypto,
    Backup,
    Sync,
    Core,
    Internal,
}

impl ErrorCategory {
    /// Stable snake_case wire value.
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Validation => "validation",
            Self::Auth => "auth",
            Self::Permission => "permission",
            Self::NotFound => "not_found",
            Self::Conflict => "conflict",
            Self::RateLimit => "rate_limit",
            Self::Quota => "quota",
            Self::Network => "network",
            Self::Timeout => "timeout",
            Self::Cancelled => "cancelled",
            Self::Upstream => "upstream",
            Self::Routing => "routing",
            Self::Agent => "agent",
            Self::Tool => "tool",
            Self::Mcp => "mcp",
            Self::Stream => "stream",
            Self::Storage => "storage",
            Self::Crypto => "crypto",
            Self::Backup => "backup",
            Self::Sync => "sync",
            Self::Core => "core",
            Self::Internal => "internal",
        }
    }
}

/// Structured action kind returned to Flutter; labels are localized there.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ErrorActionKind {
    Retry,
    Reauth,
    OpenSettings,
    EditProvider,
    EditRouting,
    SwitchModel,
    Wait,
    UpdateApp,
    CompactContext,
}

impl ErrorActionKind {
    /// Stable snake_case wire value.
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Retry => "retry",
            Self::Reauth => "reauth",
            Self::OpenSettings => "open_settings",
            Self::EditProvider => "edit_provider",
            Self::EditRouting => "edit_routing",
            Self::SwitchModel => "switch_model",
            Self::Wait => "wait",
            Self::UpdateApp => "update_app",
            Self::CompactContext => "compact_context",
        }
    }
}

/// Settings sections used by `open_settings` targets.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SettingsSection {
    Network,
    Providers,
    Mcp,
    Usage,
    Privacy,
    Appearance,
    Backup,
    About,
}

impl SettingsSection {
    /// Stable snake_case wire value.
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Network => "network",
            Self::Providers => "providers",
            Self::Mcp => "mcp",
            Self::Usage => "usage",
            Self::Privacy => "privacy",
            Self::Appearance => "appearance",
            Self::Backup => "backup",
            Self::About => "about",
        }
    }
}

/// Optional safe target for a suggested action.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct ActionTarget {
    pub settings_section: Option<SettingsSection>,
}

/// Structured follow-up action.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SuggestedAction {
    pub kind: ErrorActionKind,
    pub target: Option<ActionTarget>,
}

/// Whitelisted detail keys from error-model.md §5.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DetailKey {
    ContractExpected,
    ContractActual,
    SchemaVersion,
    ResetAtMs,
    Limit,
    Actual,
}

impl DetailKey {
    /// Stable snake_case wire value.
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::ContractExpected => "contract_expected",
            Self::ContractActual => "contract_actual",
            Self::SchemaVersion => "schema_version",
            Self::ResetAtMs => "reset_at_ms",
            Self::Limit => "limit",
            Self::Actual => "actual",
        }
    }
}

/// One sanitized context entry.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DetailEntry {
    pub key: DetailKey,
    pub value: String,
}

/// Field-level validation error.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FieldError {
    pub field: String,
    pub code: String,
    pub message: String,
}

/// Whitelisted error details implemented in M1.
#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct ErrorDetails {
    pub field_errors: Vec<FieldError>,
    pub context: Vec<DetailEntry>,
}

const MAX_DETAIL_VALUE_CHARS: usize = 128;
const MAX_FIELD_ERRORS: usize = 32;
const MAX_CONTEXT_ENTRIES: usize = 16;

/// Removes control characters/newlines and truncates to the spec limit.
pub fn sanitize_detail_value(raw: &str) -> String {
    raw.chars()
        .filter(|ch| !ch.is_control())
        .take(MAX_DETAIL_VALUE_CHARS)
        .collect()
}

fn sanitize_field_name(raw: &str) -> String {
    let valid = !raw.is_empty()
        && raw.len() <= 128
        && raw
            .chars()
            .all(|ch| ch.is_ascii_alphanumeric() || matches!(ch, '_' | '.' | '[' | ']' | '-'));
    if valid {
        raw.to_string()
    } else {
        "_form".to_string()
    }
}

/// Canonical domain error mapped 1:1 to `CoreErrorDto`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CoreError {
    pub code: String,
    pub category: ErrorCategory,
    pub message: String,
    pub retryable: bool,
    pub retry_after_ms: Option<u64>,
    pub suggested_actions: Vec<SuggestedAction>,
    pub details: ErrorDetails,
    pub diagnostic_id: String,
}

impl CoreError {
    fn from_descriptor(descriptor: &ErrorCodeDescriptor) -> Self {
        Self {
            code: descriptor.code.to_string(),
            category: descriptor.category,
            message: descriptor.default_message.to_string(),
            retryable: descriptor.retryable,
            retry_after_ms: None,
            suggested_actions: descriptor.default_action.map_or_else(Vec::new, |kind| {
                vec![SuggestedAction { kind, target: None }]
            }),
            details: ErrorDetails::default(),
            diagnostic_id: next_diagnostic_id(),
        }
    }

    /// `core.contract_incompatible` with safe contract version details.
    pub fn contract_incompatible(expected: &str, actual: &str) -> Self {
        let mut error = Self::from_descriptor(descriptor_for(codes::CORE_CONTRACT_INCOMPATIBLE));
        error.details.context = vec![
            DetailEntry {
                key: DetailKey::ContractExpected,
                value: sanitize_detail_value(expected),
            },
            DetailEntry {
                key: DetailKey::ContractActual,
                value: sanitize_detail_value(actual),
            },
        ];
        error
    }

    /// `core.not_initialized`.
    pub fn not_initialized() -> Self {
        Self::from_descriptor(descriptor_for(codes::CORE_NOT_INITIALIZED))
    }

    /// `core.already_initialized`.
    pub fn already_initialized() -> Self {
        Self::from_descriptor(descriptor_for(codes::CORE_ALREADY_INITIALIZED))
    }

    /// Builds an error from a registered stable code. Unknown codes fall back
    /// to `internal.unexpected` so callers can never invent wire errors.
    pub fn from_code(code: &str) -> Self {
        match ERROR_CODE_REGISTRY
            .iter()
            .find(|descriptor| descriptor.code == code)
        {
            Some(descriptor) => Self::from_descriptor(descriptor),
            None => Self::from_descriptor(descriptor_for(codes::INTERNAL_UNEXPECTED)),
        }
    }

    /// `validation.invalid_argument` with a sanitized field error.
    pub fn invalid_argument(field: &str, message: &str) -> Self {
        let mut error = Self::from_descriptor(descriptor_for(codes::VALIDATION_INVALID_ARGUMENT));
        error.details.field_errors = vec![FieldError {
            field: sanitize_field_name(field),
            code: codes::VALIDATION_INVALID_ARGUMENT.to_string(),
            message: sanitize_detail_value(message),
        }];
        error
    }

    /// `internal.unexpected`; never carries panic payloads or backtraces.
    pub fn unexpected() -> Self {
        Self::from_descriptor(descriptor_for(codes::INTERNAL_UNEXPECTED))
    }

    /// Enforces detail size caps before the error crosses the FFI boundary.
    pub fn sanitized(mut self) -> Self {
        self.details.field_errors.truncate(MAX_FIELD_ERRORS);
        for field_error in &mut self.details.field_errors {
            field_error.field = sanitize_field_name(&field_error.field);
            field_error.message = sanitize_detail_value(&field_error.message);
        }
        self.details.context.truncate(MAX_CONTEXT_ENTRIES);
        for entry in &mut self.details.context {
            entry.value = sanitize_detail_value(&entry.value);
        }
        self.suggested_actions.truncate(3);
        self
    }
}

/// Registry entry describing one stable error code.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct ErrorCodeDescriptor {
    pub code: &'static str,
    pub category: ErrorCategory,
    pub retryable: bool,
    pub default_action: Option<ErrorActionKind>,
    pub default_message: &'static str,
    /// ARB key holding the localized user-facing message.
    pub arb_key: &'static str,
}

/// M1 registry; new codes must be appended here and in `error-model.md`.
pub const ERROR_CODE_REGISTRY: &[ErrorCodeDescriptor] = &[
    ErrorCodeDescriptor {
        code: codes::VALIDATION_INVALID_ARGUMENT,
        category: ErrorCategory::Validation,
        retryable: false,
        default_action: None,
        default_message: "Some input is invalid.",
        arb_key: "errorValidationInvalidArgument",
    },
    ErrorCodeDescriptor {
        code: codes::CORE_CONTRACT_INCOMPATIBLE,
        category: ErrorCategory::Core,
        retryable: false,
        default_action: Some(ErrorActionKind::UpdateApp),
        default_message: "The app and core contract versions are incompatible.",
        arb_key: "errorCoreContractIncompatible",
    },
    ErrorCodeDescriptor {
        code: codes::CORE_NOT_INITIALIZED,
        category: ErrorCategory::Core,
        retryable: false,
        default_action: None,
        default_message: "Core has not been initialized.",
        arb_key: "errorCoreNotInitialized",
    },
    ErrorCodeDescriptor {
        code: codes::CORE_ALREADY_INITIALIZED,
        category: ErrorCategory::Core,
        retryable: false,
        default_action: None,
        default_message: "Core is already initialized with different settings.",
        arb_key: "errorCoreAlreadyInitialized",
    },
    ErrorCodeDescriptor {
        code: codes::AUTH_PENDING,
        category: ErrorCategory::Auth,
        retryable: true,
        default_action: Some(ErrorActionKind::Wait),
        default_message: "Waiting for browser authorization.",
        arb_key: "errorAuthPending",
    },
    ErrorCodeDescriptor {
        code: codes::AUTH_FAILED,
        category: ErrorCategory::Auth,
        retryable: false,
        default_action: Some(ErrorActionKind::Reauth),
        default_message: "Authorization failed. Start sign-in again.",
        arb_key: "errorAuthFailed",
    },
    ErrorCodeDescriptor {
        code: codes::AUTH_REAUTH_REQUIRED,
        category: ErrorCategory::Auth,
        retryable: false,
        default_action: Some(ErrorActionKind::Reauth),
        default_message: "The subscription sign-in expired. Sign in again.",
        arb_key: "errorAuthReauthRequired",
    },
    ErrorCodeDescriptor {
        code: codes::AUTH_SESSION_NOT_FOUND,
        category: ErrorCategory::Auth,
        retryable: false,
        default_action: Some(ErrorActionKind::Reauth),
        default_message: "The authorization session is no longer available.",
        arb_key: "errorAuthSessionNotFound",
    },
    ErrorCodeDescriptor {
        code: codes::QUOTA_EXCEEDED,
        category: ErrorCategory::Quota,
        retryable: true,
        default_action: Some(ErrorActionKind::Wait),
        default_message: "The subscription usage limit was reached.",
        arb_key: "errorQuotaExceeded",
    },
    ErrorCodeDescriptor {
        code: codes::PERMISSION_UPSTREAM_DENIED,
        category: ErrorCategory::Permission,
        retryable: false,
        default_action: None,
        default_message: "The upstream service denied this request.",
        arb_key: "errorPermissionUpstreamDenied",
    },
    ErrorCodeDescriptor {
        code: codes::NETWORK_UNREACHABLE,
        category: ErrorCategory::Network,
        retryable: true,
        default_action: Some(ErrorActionKind::Retry),
        default_message: "Could not reach the service.",
        arb_key: "errorNetworkUnreachable",
    },
    ErrorCodeDescriptor {
        code: codes::TIMEOUT_DEADLINE_EXCEEDED,
        category: ErrorCategory::Timeout,
        retryable: true,
        default_action: Some(ErrorActionKind::Retry),
        default_message: "The request timed out.",
        arb_key: "errorTimeoutDeadlineExceeded",
    },
    ErrorCodeDescriptor {
        code: codes::UPSTREAM_UNAVAILABLE,
        category: ErrorCategory::Upstream,
        retryable: true,
        default_action: Some(ErrorActionKind::Retry),
        default_message: "The upstream service is temporarily unavailable.",
        arb_key: "errorUpstreamUnavailable",
    },
    ErrorCodeDescriptor {
        code: codes::UPSTREAM_CLIENT_OUTDATED,
        category: ErrorCategory::Upstream,
        retryable: false,
        default_action: Some(ErrorActionKind::UpdateApp),
        default_message:
            "The upstream provider requires a newer client version. Update the app and try again.",
        arb_key: "errorUpstreamClientOutdated",
    },
    ErrorCodeDescriptor {
        code: codes::UPSTREAM_PROTOCOL_ERROR,
        category: ErrorCategory::Upstream,
        retryable: false,
        default_action: Some(ErrorActionKind::Retry),
        default_message: "The upstream response could not be understood.",
        arb_key: "errorUpstreamProtocolError",
    },
    ErrorCodeDescriptor {
        code: codes::PROVIDER_NOT_FOUND,
        category: ErrorCategory::NotFound,
        retryable: false,
        default_action: None,
        default_message: "The provider was not found.",
        arb_key: "errorProviderNotFound",
    },
    ErrorCodeDescriptor {
        code: codes::PROVIDER_AUTH_INVALID,
        category: ErrorCategory::Auth,
        retryable: false,
        default_action: Some(ErrorActionKind::EditProvider),
        default_message: "The API key was rejected. Check the key and try again.",
        arb_key: "errorProviderAuthInvalid",
    },
    ErrorCodeDescriptor {
        code: codes::PROVIDER_RATE_LIMITED,
        category: ErrorCategory::RateLimit,
        retryable: true,
        default_action: Some(ErrorActionKind::Retry),
        default_message: "The provider rate-limited this request. Wait and try again.",
        arb_key: "errorProviderRateLimited",
    },
    ErrorCodeDescriptor {
        code: codes::ACCOUNT_NOT_FOUND,
        category: ErrorCategory::NotFound,
        retryable: false,
        default_action: None,
        default_message: "The account was not found.",
        arb_key: "errorAccountNotFound",
    },
    ErrorCodeDescriptor {
        code: codes::STORAGE_FAILED,
        category: ErrorCategory::Storage,
        retryable: false,
        default_action: None,
        default_message: "Local storage failed.",
        arb_key: "errorStorageFailed",
    },
    ErrorCodeDescriptor {
        code: codes::STORAGE_MIGRATION_FAILED,
        category: ErrorCategory::Core,
        retryable: false,
        default_action: None,
        default_message: "The local database could not be migrated.",
        arb_key: "errorCoreStorageMigrationFailed",
    },
    ErrorCodeDescriptor {
        code: codes::CRYPTO_VAULT_UNAVAILABLE,
        category: ErrorCategory::Crypto,
        retryable: false,
        default_action: None,
        default_message: "The credential vault is unavailable.",
        arb_key: "errorCryptoVaultUnavailable",
    },
    ErrorCodeDescriptor {
        code: codes::INTERNAL_UNEXPECTED,
        category: ErrorCategory::Internal,
        retryable: false,
        default_action: None,
        default_message: "An unexpected internal error occurred.",
        arb_key: "errorInternalUnexpected",
    },
    ErrorCodeDescriptor {
        code: codes::CHAT_CANCELLED,
        category: ErrorCategory::Cancelled,
        retryable: false,
        default_action: None,
        default_message: "Generation was stopped.",
        arb_key: "errorChatCancelled",
    },
];

fn descriptor_for(code: &str) -> &'static ErrorCodeDescriptor {
    ERROR_CODE_REGISTRY
        .iter()
        .find(|descriptor| descriptor.code == code)
        .expect("registered M1 error code")
}

static DIAGNOSTIC_COUNTER: AtomicU64 = AtomicU64::new(0);

fn next_diagnostic_id() -> String {
    let counter = DIAGNOSTIC_COUNTER.fetch_add(1, Ordering::Relaxed);
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_nanos())
        .unwrap_or(0);
    format!("diag-{nanos:x}-{counter:x}")
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::BTreeSet;

    const EN_ARB: &str = include_str!("../../../../app/lib/l10n/arb/app_en.arb");
    const ZH_ARB: &str = include_str!("../../../../app/lib/l10n/arb/app_zh.arb");

    #[test]
    fn registry_snapshot_matches_contract() {
        let snapshot: Vec<(&str, &str, bool, Option<&str>)> = ERROR_CODE_REGISTRY
            .iter()
            .map(|descriptor| {
                (
                    descriptor.code,
                    descriptor.category.as_str(),
                    descriptor.retryable,
                    descriptor.default_action.map(ErrorActionKind::as_str),
                )
            })
            .collect();

        assert_eq!(
            snapshot,
            vec![
                ("validation.invalid_argument", "validation", false, None),
                (
                    "core.contract_incompatible",
                    "core",
                    false,
                    Some("update_app")
                ),
                ("core.not_initialized", "core", false, None),
                ("core.already_initialized", "core", false, None),
                ("auth.pending", "auth", true, Some("wait")),
                ("auth.failed", "auth", false, Some("reauth")),
                ("auth.reauth_required", "auth", false, Some("reauth")),
                ("auth.session_not_found", "auth", false, Some("reauth")),
                ("quota.exceeded", "quota", true, Some("wait")),
                ("permission.upstream_denied", "permission", false, None),
                ("network.unreachable", "network", true, Some("retry")),
                ("timeout.deadline_exceeded", "timeout", true, Some("retry")),
                ("upstream.unavailable", "upstream", true, Some("retry")),
                (
                    "upstream.client_outdated",
                    "upstream",
                    false,
                    Some("update_app")
                ),
                ("upstream.protocol_error", "upstream", false, Some("retry")),
                ("provider.not_found", "not_found", false, None),
                (
                    "provider.auth_invalid",
                    "auth",
                    false,
                    Some("edit_provider")
                ),
                ("provider.rate_limited", "rate_limit", true, Some("retry")),
                ("account.not_found", "not_found", false, None),
                ("storage.failed", "storage", false, None),
                ("core.storage_migration_failed", "core", false, None),
                ("crypto.vault_unavailable", "crypto", false, None),
                ("internal.unexpected", "internal", false, None),
                ("chat.cancelled", "cancelled", false, None),
            ]
        );

        let mut unique = BTreeSet::new();
        for descriptor in ERROR_CODE_REGISTRY {
            assert!(unique.insert(descriptor.code), "duplicate error code");
            assert!(!descriptor.default_message.is_empty());
            assert!(descriptor.code.split('.').count() == 2);
        }
    }

    #[test]
    fn every_registered_code_has_en_and_zh_arb_mapping() {
        for descriptor in ERROR_CODE_REGISTRY {
            let quoted_key = format!("\"{}\"", descriptor.arb_key);
            assert!(
                EN_ARB.contains(&quoted_key),
                "missing {} in app_en.arb",
                descriptor.arb_key
            );
            assert!(
                ZH_ARB.contains(&quoted_key),
                "missing {} in app_zh.arb",
                descriptor.arb_key
            );
        }
    }

    #[test]
    fn contract_incompatible_carries_sanitized_context() {
        let error = CoreError::contract_incompatible("1.0.0\n", "2.0.0");
        assert_eq!(error.code, codes::CORE_CONTRACT_INCOMPATIBLE);
        assert_eq!(error.category, ErrorCategory::Core);
        assert!(!error.retryable);
        assert_eq!(error.suggested_actions.len(), 1);
        assert_eq!(error.suggested_actions[0].kind, ErrorActionKind::UpdateApp);
        assert_eq!(error.details.context.len(), 2);
        assert_eq!(error.details.context[0].key, DetailKey::ContractExpected);
        assert_eq!(error.details.context[0].value, "1.0.0");
        assert_eq!(error.details.context[1].value, "2.0.0");
    }

    #[test]
    fn invalid_argument_sanitizes_field_and_message() {
        let error = CoreError::invalid_argument("bad field!\n", "line1\nline2\u{0007}");
        let field_error = &error.details.field_errors[0];
        assert_eq!(field_error.field, "_form");
        assert_eq!(field_error.message, "line1line2");
    }

    #[test]
    fn sanitized_enforces_size_limits() {
        let long_value = "x".repeat(300);
        let mut error = CoreError::unexpected();
        error.details.field_errors = (0..40)
            .map(|_| FieldError {
                field: "f".to_string(),
                code: "validation.invalid_argument".to_string(),
                message: long_value.clone(),
            })
            .collect();
        error.details.context = (0..20)
            .map(|_| DetailEntry {
                key: DetailKey::Actual,
                value: long_value.clone(),
            })
            .collect();

        let error = error.sanitized();
        assert_eq!(error.details.field_errors.len(), MAX_FIELD_ERRORS);
        assert_eq!(error.details.context.len(), MAX_CONTEXT_ENTRIES);
        assert_eq!(
            error.details.context[0].value.chars().count(),
            MAX_DETAIL_VALUE_CHARS
        );
        assert_eq!(
            error.details.field_errors[0].message.chars().count(),
            MAX_DETAIL_VALUE_CHARS
        );
    }

    #[test]
    fn diagnostic_ids_are_unique_and_not_content_derived() {
        let first = CoreError::unexpected();
        let second = CoreError::unexpected();
        assert_ne!(first.diagnostic_id, second.diagnostic_id);
        assert!(first.diagnostic_id.starts_with("diag-"));
    }
}
