//! M1 FFI API surface.
//!
//! The M1 skeleton exposes contract initialization/handshake, lifecycle
//! forwarding, a structured error DTO and a development echo stream so the
//! Flutter shell can verify the full Rust -> FRB -> Dart path. Storage, vault
//! and the full M0 contract in `docs/spec/ffi-contract.md` replace these
//! development endpoints milestone by milestone.

use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::{Mutex, OnceLock};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use crate::frb_generated::StreamSink;
use flutter_rust_bridge::frb;
use polyroute_core::{
    handshake_info, is_client_contract_compatible, ActionTarget, CoreError, DetailEntry, DetailKey,
    ErrorActionKind, ErrorCategory, FieldError, SettingsSection, SuggestedAction, CONTRACT_VERSION,
};

// ---------------------------------------------------------------------------
// Handshake, initialization and lifecycle DTOs
// ---------------------------------------------------------------------------

/// Initialization payload for the M1 skeleton.
///
/// M1 has no SQLite or vault yet, so `data_dir` / `master_key` from the M0
/// contract are intentionally not part of this DTO. They arrive together with
/// the storage and vault work in M2; see docs/spec/ffi-contract.md §3.1.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CoreInitDto {
    pub client_contract_version: String,
    pub app_version: String,
    pub platform: String,
    pub locale: String,
}

/// Handshake payload matching the M0 contract subset available in M1.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct HandshakeDto {
    pub contract_version: String,
    pub core_version: String,
    pub schema_version: u32,
    pub capabilities: Vec<String>,
    pub initialized_at_ms: i64,
}

/// Foreground/background lifecycle signal forwarded by Flutter.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum CoreLifecycleStateDto {
    Foreground,
    Background,
    BackgroundExpiring,
}

/// Acknowledgement for `core_set_lifecycle`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LifecycleAckDto {
    pub state: CoreLifecycleStateDto,
    pub accepted: bool,
}

// ---------------------------------------------------------------------------
// Error DTOs (1:1 mapping from polyroute-core::error)
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ErrorCategoryDto {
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

impl From<ErrorCategory> for ErrorCategoryDto {
    fn from(category: ErrorCategory) -> Self {
        match category {
            ErrorCategory::Validation => Self::Validation,
            ErrorCategory::Auth => Self::Auth,
            ErrorCategory::Permission => Self::Permission,
            ErrorCategory::NotFound => Self::NotFound,
            ErrorCategory::Conflict => Self::Conflict,
            ErrorCategory::RateLimit => Self::RateLimit,
            ErrorCategory::Quota => Self::Quota,
            ErrorCategory::Network => Self::Network,
            ErrorCategory::Timeout => Self::Timeout,
            ErrorCategory::Cancelled => Self::Cancelled,
            ErrorCategory::Upstream => Self::Upstream,
            ErrorCategory::Routing => Self::Routing,
            ErrorCategory::Agent => Self::Agent,
            ErrorCategory::Tool => Self::Tool,
            ErrorCategory::Mcp => Self::Mcp,
            ErrorCategory::Stream => Self::Stream,
            ErrorCategory::Storage => Self::Storage,
            ErrorCategory::Crypto => Self::Crypto,
            ErrorCategory::Backup => Self::Backup,
            ErrorCategory::Sync => Self::Sync,
            ErrorCategory::Core => Self::Core,
            ErrorCategory::Internal => Self::Internal,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ErrorActionKindDto {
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

impl From<ErrorActionKind> for ErrorActionKindDto {
    fn from(kind: ErrorActionKind) -> Self {
        match kind {
            ErrorActionKind::Retry => Self::Retry,
            ErrorActionKind::Reauth => Self::Reauth,
            ErrorActionKind::OpenSettings => Self::OpenSettings,
            ErrorActionKind::EditProvider => Self::EditProvider,
            ErrorActionKind::EditRouting => Self::EditRouting,
            ErrorActionKind::SwitchModel => Self::SwitchModel,
            ErrorActionKind::Wait => Self::Wait,
            ErrorActionKind::UpdateApp => Self::UpdateApp,
            ErrorActionKind::CompactContext => Self::CompactContext,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SettingsSectionDto {
    Network,
    Providers,
    Mcp,
    Usage,
    Privacy,
    Appearance,
    Backup,
    About,
}

impl From<SettingsSection> for SettingsSectionDto {
    fn from(section: SettingsSection) -> Self {
        match section {
            SettingsSection::Network => Self::Network,
            SettingsSection::Providers => Self::Providers,
            SettingsSection::Mcp => Self::Mcp,
            SettingsSection::Usage => Self::Usage,
            SettingsSection::Privacy => Self::Privacy,
            SettingsSection::Appearance => Self::Appearance,
            SettingsSection::Backup => Self::Backup,
            SettingsSection::About => Self::About,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum DetailKeyDto {
    ContractExpected,
    ContractActual,
    SchemaVersion,
    ResetAtMs,
    Limit,
    Actual,
}

impl From<DetailKey> for DetailKeyDto {
    fn from(key: DetailKey) -> Self {
        match key {
            DetailKey::ContractExpected => Self::ContractExpected,
            DetailKey::ContractActual => Self::ContractActual,
            DetailKey::SchemaVersion => Self::SchemaVersion,
            DetailKey::ResetAtMs => Self::ResetAtMs,
            DetailKey::Limit => Self::Limit,
            DetailKey::Actual => Self::Actual,
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ActionTargetDto {
    pub settings_section: Option<SettingsSectionDto>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SuggestedActionDto {
    pub kind: ErrorActionKindDto,
    pub target: Option<ActionTargetDto>,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct DetailEntryDto {
    pub key: DetailKeyDto,
    pub value: String,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct FieldErrorDto {
    pub field: String,
    pub code: String,
    pub message: String,
}

#[derive(Debug, Clone, PartialEq, Eq, Default)]
pub struct ErrorDetailsDto {
    pub field_errors: Vec<FieldErrorDto>,
    pub context: Vec<DetailEntryDto>,
}

/// Canonical error DTO crossing the FFI boundary (error-model.md §2).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CoreErrorDto {
    pub code: String,
    pub category: ErrorCategoryDto,
    pub message: String,
    pub retryable: bool,
    pub retry_after_ms: Option<u64>,
    pub suggested_actions: Vec<SuggestedActionDto>,
    pub details: ErrorDetailsDto,
    pub diagnostic_id: String,
}

impl std::fmt::Display for CoreErrorDto {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(formatter, "{}: {}", self.code, self.message)
    }
}

impl std::error::Error for CoreErrorDto {}

fn map_action(action: SuggestedAction) -> SuggestedActionDto {
    SuggestedActionDto {
        kind: action.kind.into(),
        target: action.target.map(|target: ActionTarget| ActionTargetDto {
            settings_section: target.settings_section.map(Into::into),
        }),
    }
}

fn map_detail(entry: DetailEntry) -> DetailEntryDto {
    DetailEntryDto {
        key: entry.key.into(),
        value: entry.value,
    }
}

fn map_field_error(field_error: FieldError) -> FieldErrorDto {
    FieldErrorDto {
        field: field_error.field,
        code: field_error.code,
        message: field_error.message,
    }
}

impl From<CoreError> for CoreErrorDto {
    fn from(error: CoreError) -> Self {
        let error = error.sanitized();
        Self {
            code: error.code,
            category: error.category.into(),
            message: error.message,
            retryable: error.retryable,
            retry_after_ms: error.retry_after_ms,
            suggested_actions: error
                .suggested_actions
                .into_iter()
                .map(map_action)
                .collect(),
            details: ErrorDetailsDto {
                field_errors: error
                    .details
                    .field_errors
                    .into_iter()
                    .map(map_field_error)
                    .collect(),
                context: error.details.context.into_iter().map(map_detail).collect(),
            },
            diagnostic_id: error.diagnostic_id,
        }
    }
}

// ---------------------------------------------------------------------------
// Core runtime state and commands
// ---------------------------------------------------------------------------

#[frb(ignore)]
#[derive(Debug, Clone)]
struct InitializedCore {
    init: CoreInitDto,
    handshake: HandshakeDto,
    lifecycle: CoreLifecycleStateDto,
}

#[frb(ignore)]
#[derive(Debug, Default)]
struct CoreRuntime {
    state: Option<InitializedCore>,
}

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| i64::try_from(duration.as_millis()).unwrap_or(i64::MAX))
        .unwrap_or(0)
}

impl CoreRuntime {
    fn initialize(&mut self, init: CoreInitDto) -> Result<HandshakeDto, CoreError> {
        for (field, value) in [
            ("client_contract_version", &init.client_contract_version),
            ("app_version", &init.app_version),
            ("platform", &init.platform),
            ("locale", &init.locale),
        ] {
            if value.trim().is_empty() {
                return Err(CoreError::invalid_argument(field, "must not be empty"));
            }
        }

        if !is_client_contract_compatible(&init.client_contract_version, CONTRACT_VERSION) {
            return Err(CoreError::contract_incompatible(
                CONTRACT_VERSION,
                &init.client_contract_version,
            ));
        }

        if let Some(existing) = &self.state {
            if existing.init == init {
                return Ok(existing.handshake.clone());
            }
            return Err(CoreError::already_initialized());
        }

        let info = handshake_info();
        let handshake = HandshakeDto {
            contract_version: info.contract_version,
            core_version: info.core_version,
            schema_version: info.schema_version,
            capabilities: info.capabilities,
            initialized_at_ms: now_ms(),
        };
        self.state = Some(InitializedCore {
            init,
            handshake: handshake.clone(),
            lifecycle: CoreLifecycleStateDto::Foreground,
        });
        Ok(handshake)
    }

    fn handshake(&self) -> Result<HandshakeDto, CoreError> {
        self.state
            .as_ref()
            .map(|state| state.handshake.clone())
            .ok_or_else(CoreError::not_initialized)
    }

    fn set_lifecycle(
        &mut self,
        lifecycle: CoreLifecycleStateDto,
    ) -> Result<LifecycleAckDto, CoreError> {
        let Some(state) = self.state.as_mut() else {
            return Err(CoreError::not_initialized());
        };
        state.lifecycle = lifecycle;
        Ok(LifecycleAckDto {
            state: lifecycle,
            accepted: true,
        })
    }
}

static RUNTIME: OnceLock<Mutex<CoreRuntime>> = OnceLock::new();

fn runtime() -> &'static Mutex<CoreRuntime> {
    RUNTIME.get_or_init(|| Mutex::new(CoreRuntime::default()))
}

/// Runs a Core closure behind a panic boundary and maps errors to DTOs.
fn run_guarded<T, F>(operation: F) -> Result<T, CoreErrorDto>
where
    F: FnOnce() -> Result<T, CoreError>,
{
    match catch_unwind(AssertUnwindSafe(operation)) {
        Ok(Ok(value)) => Ok(value),
        Ok(Err(error)) => Err(error.into()),
        Err(_) => Err(CoreError::unexpected().into()),
    }
}

fn with_runtime<T, F>(operation: F) -> Result<T, CoreErrorDto>
where
    F: FnOnce(&mut CoreRuntime) -> Result<T, CoreError>,
{
    run_guarded(|| {
        let mut guard = runtime()
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());
        operation(&mut guard)
    })
}

/// Initializes the M1 Core runtime. Must be the first successful command.
pub fn core_initialize(init: CoreInitDto) -> Result<HandshakeDto, CoreErrorDto> {
    with_runtime(|runtime| runtime.initialize(init))
}

/// Returns the stored handshake; fails with `core.not_initialized` before init.
#[frb(sync)]
pub fn core_handshake() -> Result<HandshakeDto, CoreErrorDto> {
    with_runtime(|runtime| runtime.handshake())
}

/// Updates the foreground/background lifecycle state.
#[frb(sync)]
pub fn core_set_lifecycle(state: CoreLifecycleStateDto) -> Result<LifecycleAckDto, CoreErrorDto> {
    with_runtime(|runtime| runtime.set_lifecycle(state))
}

// ---------------------------------------------------------------------------
// M1 development echo stream
// ---------------------------------------------------------------------------

/// Request for the M1 development echo stream.
#[derive(Debug, Clone)]
pub struct EchoRequestDto {
    pub text: String,
    pub chunk_size: u32,
    pub delay_ms: u32,
}

/// One event from the development echo stream.
#[derive(Debug, Clone)]
pub struct EchoEventDto {
    pub seq: u32,
    pub delta: String,
    pub done: bool,
}

/// Streams `request.text` back in UTF-8 safe chunks, followed by a final
/// `done = true` event with an empty delta.
///
/// This is a development harness for M1 only; it performs no network or
/// storage access and is replaced by the real run stream in M2/M3.
pub fn echo_stream(request: EchoRequestDto, sink: StreamSink<EchoEventDto>) {
    let chunks = polyroute_core::echo_chunks(&request.text, request.chunk_size as usize);
    let delay = Duration::from_millis(u64::from(request.delay_ms));

    thread::spawn(move || {
        let mut seq = 1u32;

        for chunk in chunks {
            if !delay.is_zero() {
                thread::sleep(delay);
            }
            let _ = sink.add(EchoEventDto {
                seq,
                delta: chunk,
                done: false,
            });
            seq = seq.saturating_add(1);
        }

        let _ = sink.add(EchoEventDto {
            seq,
            delta: String::new(),
            done: true,
        });
    });
}

#[cfg(test)]
mod tests {
    use super::*;
    use polyroute_core::ERROR_CODE_REGISTRY;

    fn init(version: &str) -> CoreInitDto {
        CoreInitDto {
            client_contract_version: version.to_string(),
            app_version: "0.1.0".to_string(),
            platform: "windows".to_string(),
            locale: "zh-CN".to_string(),
        }
    }

    #[test]
    fn initialize_is_idempotent_and_handshake_requires_init() {
        let mut runtime = CoreRuntime::default();

        let before = runtime.handshake().unwrap_err();
        assert_eq!(before.code, "core.not_initialized");
        let lifecycle_before = runtime
            .set_lifecycle(CoreLifecycleStateDto::Background)
            .unwrap_err();
        assert_eq!(lifecycle_before.code, "core.not_initialized");

        let first = runtime.initialize(init("1.0.0")).unwrap();
        let second = runtime.initialize(init("1.0.0")).unwrap();
        assert_eq!(first, second);
        assert_eq!(first.contract_version, CONTRACT_VERSION);
        assert_eq!(runtime.handshake().unwrap(), first);

        let conflicting = runtime.initialize(init("1.0.0")).unwrap();
        assert_eq!(conflicting, first);
        let mut different = init("1.0.0");
        different.locale = "en-US".to_string();
        let error = runtime.initialize(different).unwrap_err();
        assert_eq!(error.code, "core.already_initialized");
    }

    #[test]
    fn initialize_rejects_incompatible_contract_with_details() {
        let mut runtime = CoreRuntime::default();

        let error = runtime.initialize(init("2.0.0")).unwrap_err();
        assert_eq!(error.code, "core.contract_incompatible");
        assert_eq!(error.category, ErrorCategory::Core);
        assert!(!error.retryable);
        assert_eq!(error.suggested_actions.len(), 1);
        assert_eq!(error.suggested_actions[0].kind, ErrorActionKind::UpdateApp);
        assert_eq!(
            error.details.context,
            vec![
                DetailEntry {
                    key: DetailKey::ContractExpected,
                    value: CONTRACT_VERSION.to_string()
                },
                DetailEntry {
                    key: DetailKey::ContractActual,
                    value: "2.0.0".to_string()
                }
            ]
        );

        let newer_client = runtime.initialize(init("1.5.0")).unwrap_err();
        assert_eq!(newer_client.code, "core.contract_incompatible");
        assert!(runtime.handshake().is_err());
    }

    #[test]
    fn initialize_validates_required_fields() {
        let mut runtime = CoreRuntime::default();
        let mut invalid = init("1.0.0");
        invalid.platform = "  ".to_string();

        let error = runtime.initialize(invalid).unwrap_err();
        assert_eq!(error.code, "validation.invalid_argument");
        assert_eq!(error.details.field_errors[0].field, "platform");
        assert!(runtime.state.is_none());
    }

    #[test]
    fn lifecycle_updates_state_after_init() {
        let mut runtime = CoreRuntime::default();
        runtime.initialize(init("1.0.0")).unwrap();

        let ack = runtime
            .set_lifecycle(CoreLifecycleStateDto::BackgroundExpiring)
            .unwrap();
        assert_eq!(ack.state, CoreLifecycleStateDto::BackgroundExpiring);
        assert!(ack.accepted);
        assert_eq!(
            runtime.state.as_ref().unwrap().lifecycle,
            CoreLifecycleStateDto::BackgroundExpiring
        );
    }

    #[test]
    fn panic_boundary_maps_to_internal_unexpected_without_payload() {
        let result = run_guarded::<(), _>(|| panic!("SECRET_TOKEN_12345"));
        let error = result.unwrap_err();

        assert_eq!(error.code, "internal.unexpected");
        assert_eq!(error.category, ErrorCategoryDto::Internal);
        assert!(!error.message.contains("SECRET_TOKEN_12345"));
        assert!(!format!("{error:?}").contains("SECRET_TOKEN_12345"));
        assert!(!format!("{error:?}").contains("panicked"));
    }

    #[test]
    fn dto_mapping_preserves_sanitized_details_and_actions() {
        let mut core_error = CoreError::invalid_argument("bad field!\n", "line1\nline2\u{0007}");
        core_error.suggested_actions = vec![SuggestedAction {
            kind: ErrorActionKind::OpenSettings,
            target: Some(ActionTarget {
                settings_section: Some(SettingsSection::Network),
            }),
        }];
        let dto: CoreErrorDto = core_error.into();

        assert_eq!(dto.code, "validation.invalid_argument");
        assert_eq!(dto.category, ErrorCategoryDto::Validation);
        assert_eq!(dto.details.field_errors[0].field, "_form");
        assert_eq!(dto.details.field_errors[0].message, "line1line2");
        assert_eq!(
            dto.suggested_actions[0].kind,
            ErrorActionKindDto::OpenSettings
        );
        assert_eq!(
            dto.suggested_actions[0]
                .target
                .as_ref()
                .unwrap()
                .settings_section,
            Some(SettingsSectionDto::Network)
        );
    }

    #[test]
    fn registered_error_codes_are_non_empty_and_have_arb_keys() {
        for descriptor in ERROR_CODE_REGISTRY {
            assert!(!descriptor.code.is_empty());
            assert!(!descriptor.arb_key.is_empty());
        }
    }
}
