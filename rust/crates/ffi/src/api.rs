//! M1 FFI API surface.
//!
//! The M1 skeleton exposes contract initialization/handshake, lifecycle
//! forwarding, a structured error DTO and a development echo stream so the
//! Flutter shell can verify the full Rust -> FRB -> Dart path. Storage, vault
//! and the full M0 contract in `docs/spec/ffi-contract.md` replace these
//! development endpoints milestone by milestone.

use std::collections::HashMap;
use std::fmt;
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::path::PathBuf;
use std::sync::{Mutex, OnceLock};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use crate::frb_generated::StreamSink;
use flutter_rust_bridge::frb;
use polyroute_core::{
    codes, handshake_info, is_client_contract_compatible, ActionTarget, CoreError, DetailEntry,
    DetailKey, ErrorActionKind, ErrorCategory, FieldError, SettingsSection, SuggestedAction,
    CONTRACT_VERSION,
};
use polyroute_protocol::{check_base_url, ProtocolKind, ProtocolMessage};
use polyroute_provider::{
    generate_pkce, generate_uuid, ChatCancel, ChatDelta, ChatMessage, CursorClient,
    CursorTurnState, CustomClient, ModelMeta, ModelsDevClient, PlanUsage, PollOutcome,
};
use polyroute_storage::{
    is_api_key_provider_kind, AssistantTurnMeta, ChatMessageRecord, ConversationRecord,
    ModelRecord, NewUsageRecord, Storage, UsageRecord, UsageSummary, API_KEY_PROVIDER_KINDS,
};
use sha2::{Digest, Sha256};
use zeroize::{Zeroize, Zeroizing};

// ---------------------------------------------------------------------------
// Handshake, initialization and lifecycle DTOs
// ---------------------------------------------------------------------------

/// Initialization payload matching `docs/spec/ffi-contract.md` §3.2.
///
/// `master_key` is write-only and redacted from `Debug`; it is zeroized after
/// the encrypted vault is keyed.
pub struct CoreInitDto {
    pub client_contract_version: String,
    pub app_version: String,
    pub platform: String,
    pub locale: String,
    pub data_dir: String,
    pub master_key: Vec<u8>,
}

impl Clone for CoreInitDto {
    fn clone(&self) -> Self {
        Self {
            client_contract_version: self.client_contract_version.clone(),
            app_version: self.app_version.clone(),
            platform: self.platform.clone(),
            locale: self.locale.clone(),
            data_dir: self.data_dir.clone(),
            master_key: Vec::new(),
        }
    }
}

impl fmt::Debug for CoreInitDto {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter
            .debug_struct("CoreInitDto")
            .field("client_contract_version", &self.client_contract_version)
            .field("app_version", &self.app_version)
            .field("platform", &self.platform)
            .field("locale", &self.locale)
            .field("data_dir", &self.data_dir)
            .field("master_key", &"<redacted>")
            .finish()
    }
}

impl PartialEq for CoreInitDto {
    fn eq(&self, other: &Self) -> bool {
        self.client_contract_version == other.client_contract_version
            && self.app_version == other.app_version
            && self.platform == other.platform
            && self.locale == other.locale
            && self.data_dir == other.data_dir
            && self.master_key == other.master_key
    }
}

impl Eq for CoreInitDto {}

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
#[derive(Debug)]
struct PendingAuth {
    uuid: String,
    verifier: Zeroizing<String>,
    provider_id: String,
    expires_at_ms: i64,
}

#[frb(ignore)]
struct CoreEngine {
    storage: Storage,
    client: CursorClient,
    custom: CustomClient,
    models_dev: ModelsDevClient,
    pending_auth: HashMap<String, PendingAuth>,
}

#[frb(ignore)]
struct InitializedCore {
    init: CoreInitDto,
    key_digest: [u8; 32],
    handshake: HandshakeDto,
    lifecycle: CoreLifecycleStateDto,
    engine: CoreEngine,
}

#[frb(ignore)]
#[derive(Default)]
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
            ("data_dir", &init.data_dir),
        ] {
            if value.trim().is_empty() {
                return Err(CoreError::invalid_argument(field, "must not be empty"));
            }
        }
        if init.master_key.len() < 32 {
            return Err(CoreError::invalid_argument(
                "master_key",
                "must provide at least 32 bytes",
            ));
        }

        if !is_client_contract_compatible(&init.client_contract_version, CONTRACT_VERSION) {
            return Err(CoreError::contract_incompatible(
                CONTRACT_VERSION,
                &init.client_contract_version,
            ));
        }

        let key_digest: [u8; 32] = Sha256::digest(&init.master_key).into();
        if let Some(existing) = &self.state {
            let same_input = existing.init.client_contract_version == init.client_contract_version
                && existing.init.app_version == init.app_version
                && existing.init.platform == init.platform
                && existing.init.locale == init.locale
                && existing.init.data_dir == init.data_dir
                && existing.key_digest == key_digest;
            if same_input {
                return Ok(existing.handshake.clone());
            }
            return Err(CoreError::already_initialized());
        }

        let mut init = init;
        let storage = Storage::open(&PathBuf::from(&init.data_dir), &init.master_key)
            .map_err(CoreError::from)?;
        init.master_key.zeroize();
        let api_base = std::env::var("POLYROUTE_CURSOR_API_BASE_URL")
            .unwrap_or_else(|_| polyroute_provider::DEFAULT_API_BASE.to_string());
        let login_base = std::env::var("POLYROUTE_CURSOR_LOGIN_BASE_URL")
            .unwrap_or_else(|_| polyroute_provider::DEFAULT_LOGIN_BASE.to_string());
        let mut engine = CoreEngine {
            storage,
            client: CursorClient::new(&api_base, &login_base),
            custom: CustomClient::new(),
            models_dev: ModelsDevClient::new(PathBuf::from(&init.data_dir).as_path()),
            pending_auth: HashMap::new(),
        };
        let _ = &mut engine;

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
            key_digest,
            handshake: handshake.clone(),
            lifecycle: CoreLifecycleStateDto::Foreground,
            engine,
        });
        Ok(handshake)
    }

    fn engine_mut(&mut self) -> Result<&mut CoreEngine, CoreError> {
        self.state
            .as_mut()
            .map(|state| &mut state.engine)
            .ok_or_else(CoreError::not_initialized)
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
// M2 provider / subscription / model DTOs and commands
// ---------------------------------------------------------------------------

const AUTH_SESSION_TTL_MS: i64 = 10 * 60 * 1000;
const AUTH_POLL_INTERVAL_MS: u32 = 2000;

/// Result of `auth_start`; the browser is opened outside the app.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AuthStartDto {
    pub auth_id: String,
    pub authorize_url: String,
    pub expires_at_ms: i64,
    pub poll_interval_ms: u32,
}

/// Acknowledgement for `auth_cancel`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AuthCancelAckDto {
    pub auth_id: String,
    pub cancelled: bool,
}

/// Write-only payload for creating an API-key provider.
///
/// `kind` is `custom` or a built-in API-key preset (`chatgpt`, `openai`,
/// `anthropic`, `gemini`, `deepseek`, `kimi`, `glm`, `minimax`, `qwen`,
/// `openrouter`, `ollama`, `lmstudio`). An empty `kind` is treated as `custom`.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProviderCreateDto {
    pub name: String,
    pub protocol: String,
    pub base_url: String,
    pub api_key: String,
    pub allow_insecure_http: bool,
    pub model_ids: Vec<String>,
    pub kind: String,
}

/// Editable fields for an existing custom provider. The API key is optional and
/// only replaces the stored secret when non-empty.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProviderUpdateDto {
    pub provider_id: String,
    pub name: String,
    pub protocol: String,
    pub base_url: String,
    pub api_key: String,
    pub allow_insecure_http: bool,
}

/// Write-only payload for probing an endpoint before it is saved.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProviderProbeDto {
    pub protocol: String,
    pub base_url: String,
    pub api_key: String,
    pub allow_insecure_http: bool,
    pub model_id: Option<String>,
}

/// Result of a short model connectivity check. No upstream body is returned.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProviderTestDto {
    pub ok: bool,
    pub duration_ms: u64,
}

/// Provider summary exposed to Flutter. Never includes secret references.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ProviderDto {
    pub id: String,
    pub kind: String,
    pub name: String,
    pub protocol: Option<String>,
    pub base_url: Option<String>,
    pub has_account: bool,
    pub account_status: Option<String>,
    pub model_count: u32,
    /// Whether the provider can be used for chat. Missing values are treated as enabled.
    pub enabled: bool,
    /// Subscription plan label, when the provider is a subscription.
    pub plan_name: Option<String>,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// Current subscription-period usage. Money fields are USD cents.
/// Missing values stay unset instead of being reported as zero.
#[derive(Debug, Clone, PartialEq)]
pub struct PlanUsageDto {
    pub spend_cents: Option<i64>,
    pub limit_cents: Option<i64>,
    pub remaining_cents: Option<i64>,
    pub total_percent: Option<f64>,
    pub auto_percent: Option<f64>,
    pub api_percent: Option<f64>,
    pub cycle_end_ms: Option<i64>,
}

impl From<PlanUsage> for PlanUsageDto {
    fn from(usage: PlanUsage) -> Self {
        Self {
            spend_cents: usage.spend_cents,
            limit_cents: usage.limit_cents,
            remaining_cents: usage.remaining_cents,
            total_percent: usage.total_percent,
            auto_percent: usage.auto_percent,
            api_percent: usage.api_percent,
            cycle_end_ms: usage.cycle_end_ms,
        }
    }
}

/// Account summary exposed to Flutter. `has_secret` is always true for
/// connected accounts; plaintext tokens and `secret_ref` never cross FFI.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct AccountDto {
    pub id: String,
    pub provider_id: String,
    pub label: String,
    pub status: String,
    pub has_secret: bool,
    /// A short masked suffix for display; never the plaintext secret.
    pub secret_hint: Option<String>,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// Model catalog entry exposed to Flutter.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ModelDto {
    pub provider_id: String,
    pub model_id: String,
    pub display_name: String,
    pub supports_thinking: bool,
    pub supports_images: bool,
    /// Context window in tokens, when the catalog reports it.
    pub context_token_limit: Option<u32>,
    /// Max-mode context window, when it differs from the base window.
    pub context_token_limit_max: Option<u32>,
    /// Account-relative price multiplier in thousandths. `1000` means `1x`.
    pub price_milli: Option<u32>,
    /// Max output tokens from models.dev, when known.
    pub max_output_tokens: Option<u32>,
    /// Comma-separated reasoning effort values from models.dev.
    pub reasoning_levels: Option<String>,
    /// USD per million input tokens, in micro-USD.
    pub input_price_micros: Option<i64>,
    /// USD per million output tokens, in micro-USD.
    pub output_price_micros: Option<i64>,
    pub updated_at_ms: i64,
    pub enabled: Option<bool>,
}

/// Persisted conversation summary.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ConversationDto {
    pub id: String,
    pub title: String,
    pub provider_id: String,
    pub model_id: String,
    pub created_at_ms: i64,
    pub updated_at_ms: i64,
}

/// Persisted chat message.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ChatMessageDto {
    pub seq: u32,
    pub conversation_id: String,
    pub role: String,
    pub content: String,
    pub created_at_ms: i64,
    pub model_id: Option<String>,
    pub duration_ms: Option<u64>,
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    pub thinking: Option<String>,
    pub thinking_duration_ms: Option<u64>,
}

/// One finished chat turn in the usage ledger. Message text is not included.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UsageRecordDto {
    pub id: String,
    pub conversation_id: String,
    pub provider_id: String,
    pub provider_name: String,
    pub account_id: Option<String>,
    pub model_id: String,
    pub created_at_ms: i64,
    pub duration_ms: Option<u64>,
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    /// Cache-read tokens reported by the upstream. Empty when not reported.
    pub cache_read_tokens: Option<u64>,
    /// Estimated micro-USD. Empty when the catalog has no price.
    pub cost_micros: Option<i64>,
    pub status: String,
    pub error_code: Option<String>,
}

/// Totals for one usage range.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UsageSummaryDto {
    pub request_count: u64,
    pub success_count: u64,
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    pub cache_read_tokens: Option<u64>,
    pub cost_micros: Option<i64>,
    pub unknown_cost_count: u64,
}

/// One local day with usage. `day_start_ms` is local midnight as UTC milliseconds.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UsageDayDto {
    pub day_start_ms: i64,
    pub request_count: u64,
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    pub cache_read_tokens: Option<u64>,
    pub cost_micros: Option<i64>,
}

/// Usage grouped by provider, model, or account.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct UsageBreakdownDto {
    pub key: String,
    pub label: String,
    pub request_count: u64,
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    pub cache_read_tokens: Option<u64>,
    pub cost_micros: Option<i64>,
}

/// Request for one streamed chat turn.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ChatSendDto {
    pub conversation_id: Option<String>,
    pub provider_id: String,
    pub model_id: String,
    pub text: String,
    /// Client-generated id used by `chat_cancel`. Empty means the turn cannot be cancelled.
    pub request_id: Option<String>,
}

/// Event from the chat stream. `error_code` carries a stable Core error code
/// when the turn fails; `done` is always the final event.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ChatEventDto {
    pub seq: u32,
    pub conversation_id: String,
    pub delta: String,
    pub done: bool,
    pub error_code: Option<String>,
    pub model_id: Option<String>,
    pub duration_ms: Option<u64>,
    pub input_tokens: Option<u64>,
    pub output_tokens: Option<u64>,
    pub thinking_delta: Option<String>,
    pub thinking_duration_ms: Option<u64>,
}

impl CoreEngine {
    fn start_cursor_auth(&mut self) -> Result<AuthStartDto, CoreError> {
        let now = now_ms();
        self.pending_auth
            .retain(|_, pending| pending.expires_at_ms > now);
        let provider = self
            .storage
            .ensure_cursor_provider(now)
            .map_err(CoreError::from)?;
        let pair = generate_pkce();
        let uuid = generate_uuid();
        let auth_id = generate_uuid();
        let expires_at_ms = now.saturating_add(AUTH_SESSION_TTL_MS);
        let authorize_url = self.client.login_url(&pair.challenge, &uuid);
        self.pending_auth.insert(
            auth_id.clone(),
            PendingAuth {
                uuid,
                verifier: Zeroizing::new(pair.verifier),
                provider_id: provider.id,
                expires_at_ms,
            },
        );
        Ok(AuthStartDto {
            auth_id,
            authorize_url,
            expires_at_ms,
            poll_interval_ms: AUTH_POLL_INTERVAL_MS,
        })
    }

    fn complete_cursor_auth(&mut self, auth_id: &str) -> Result<AccountDto, CoreError> {
        let now = now_ms();
        let (uuid, verifier, provider_id, expires_at_ms) = {
            let pending = self
                .pending_auth
                .get(auth_id)
                .ok_or_else(|| CoreError::from_code(codes::AUTH_SESSION_NOT_FOUND))?;
            (
                pending.uuid.clone(),
                pending.verifier.clone(),
                pending.provider_id.clone(),
                pending.expires_at_ms,
            )
        };
        if expires_at_ms <= now {
            self.pending_auth.remove(auth_id);
            return Err(CoreError::from_code(codes::AUTH_FAILED));
        }
        match self
            .client
            .poll_login(&uuid, &verifier)
            .map_err(sanitize_provider_error)?
        {
            PollOutcome::Pending => Err(CoreError::from_code(codes::AUTH_PENDING)),
            PollOutcome::Authenticated(tokens) => {
                let label = self
                    .client
                    .fetch_account_identity(&tokens.access_token)
                    .unwrap_or_else(|| "Cursor".to_string());
                let row = self
                    .storage
                    .upsert_account(
                        &provider_id,
                        &label,
                        &tokens.access_token,
                        &tokens.refresh_token,
                        now,
                    )
                    .map_err(CoreError::from)?;
                self.pending_auth.remove(auth_id);
                Ok(account_dto(
                    &row,
                    self.storage
                        .secret_hint(&row.secret_ref)
                        .map_err(CoreError::from)?,
                ))
            }
        }
    }

    fn cancel_auth(&mut self, auth_id: &str) -> AuthCancelAckDto {
        let cancelled = self.pending_auth.remove(auth_id).is_some();
        AuthCancelAckDto {
            auth_id: auth_id.to_string(),
            cancelled,
        }
    }

    fn list_providers(&self) -> Result<Vec<ProviderDto>, CoreError> {
        let providers = self.storage.list_providers().map_err(CoreError::from)?;
        let accounts = self.storage.list_accounts(None).map_err(CoreError::from)?;
        let mut result = Vec::with_capacity(providers.len());
        for provider in providers {
            let account = accounts
                .iter()
                .find(|account| account.provider_id == provider.id);
            let model_count = self
                .storage
                .list_models(&provider.id)
                .map_err(CoreError::from)?
                .len() as u32;
            result.push(ProviderDto {
                id: provider.id,
                kind: provider.kind,
                name: provider.name,
                protocol: provider.protocol,
                base_url: provider.base_url,
                has_account: account.is_some(),
                account_status: account.map(|account| account.status.clone()),
                model_count,
                enabled: provider.enabled,
                plan_name: provider.plan_name.clone(),
                created_at_ms: provider.created_at_ms,
                updated_at_ms: provider.updated_at_ms,
            });
        }
        Ok(result)
    }

    fn set_provider_enabled(
        &mut self,
        provider_id: &str,
        enabled: bool,
    ) -> Result<ProviderDto, CoreError> {
        let changed = self
            .storage
            .set_provider_enabled(provider_id, enabled, now_ms())
            .map_err(CoreError::from)?;
        if !changed {
            return Err(CoreError::from_code(codes::PROVIDER_NOT_FOUND));
        }
        if !enabled {
            if let Some((default_provider, _)) =
                self.storage.get_default_model().map_err(CoreError::from)?
            {
                if default_provider == provider_id {
                    self.storage
                        .clear_default_model()
                        .map_err(CoreError::from)?;
                }
            }
        }
        self.list_providers()?
            .into_iter()
            .find(|item| item.id == provider_id)
            .ok_or_else(|| CoreError::from_code(codes::PROVIDER_NOT_FOUND))
    }

    fn account_plan_usage(&mut self, account_id: &str) -> Result<Option<PlanUsageDto>, CoreError> {
        let accounts = self.storage.list_accounts(None).map_err(CoreError::from)?;
        let account = accounts
            .into_iter()
            .find(|item| item.id == account_id)
            .ok_or_else(|| CoreError::from_code(codes::ACCOUNT_NOT_FOUND))?;
        let provider = self
            .storage
            .find_provider(&account.provider_id)
            .map_err(CoreError::from)?
            .ok_or_else(|| CoreError::from_code(codes::PROVIDER_NOT_FOUND))?;
        if provider.kind != "cursor" {
            return Ok(None);
        }
        let Ok((access_token, _)) = self.storage.read_secret(&account.secret_ref) else {
            return Ok(None);
        };
        let token = Zeroizing::new(access_token);
        Ok(self.client.fetch_plan_usage(&token).map(PlanUsageDto::from))
    }

    fn refresh_plan(&mut self, provider_id: &str) -> Result<ProviderDto, CoreError> {
        let provider = self
            .storage
            .find_provider(provider_id)
            .map_err(CoreError::from)?
            .ok_or_else(|| CoreError::from_code(codes::PROVIDER_NOT_FOUND))?;
        if provider.kind == "cursor" {
            let access_token = self.cursor_access_token(provider_id);
            if let Some(token) = access_token.as_deref() {
                if let Some(plan) = self.client.fetch_plan_name(token) {
                    self.storage
                        .set_provider_plan(provider_id, Some(&plan), now_ms())
                        .map_err(CoreError::from)?;
                }
                if let Some(identity) = self.client.fetch_account_identity(token) {
                    self.storage
                        .set_account_label(provider_id, &identity, now_ms())
                        .map_err(CoreError::from)?;
                }
            }
        }
        self.list_providers()?
            .into_iter()
            .find(|item| item.id == provider_id)
            .ok_or_else(|| CoreError::from_code(codes::PROVIDER_NOT_FOUND))
    }

    fn cursor_access_token(&self, provider_id: &str) -> Option<Zeroizing<String>> {
        let account = self
            .storage
            .list_accounts(Some(provider_id))
            .ok()?
            .into_iter()
            .next()?;
        let (access_token, _) = self.storage.read_secret(&account.secret_ref).ok()?;
        Some(Zeroizing::new(access_token))
    }

    fn list_accounts(&self, provider_id: Option<&str>) -> Result<Vec<AccountDto>, CoreError> {
        let rows = self
            .storage
            .list_accounts(provider_id)
            .map_err(CoreError::from)?;
        rows.into_iter()
            .map(|row| {
                let hint = self
                    .storage
                    .secret_hint(&row.secret_ref)
                    .map_err(CoreError::from)?;
                Ok(account_dto(&row, hint))
            })
            .collect()
    }

    fn create_api_key_account(
        &mut self,
        provider_id: &str,
        label: &str,
        api_key: &str,
    ) -> Result<AccountDto, CoreError> {
        let provider = self
            .storage
            .find_provider(provider_id)
            .map_err(CoreError::from)?
            .ok_or_else(|| CoreError::from_code(codes::PROVIDER_NOT_FOUND))?;
        if !is_api_key_kind(&provider.kind) {
            return Err(CoreError::invalid_argument(
                "provider_id",
                "only API key providers accept API key accounts",
            ));
        }
        let label = label.trim();
        if label.is_empty() || label.chars().count() > 80 {
            return Err(CoreError::invalid_argument("label", "label is required"));
        }
        let api_key = api_key.trim();
        if api_key.is_empty() {
            return Err(CoreError::invalid_argument(
                "api_key",
                "API key is required",
            ));
        }
        let now = now_ms();
        let row = self
            .storage
            .insert_account(provider_id, label, api_key, "", now)
            .map_err(CoreError::from)?;
        let hint = self
            .storage
            .secret_hint(&row.secret_ref)
            .map_err(CoreError::from)?;
        Ok(account_dto(&row, hint))
    }

    fn delete_account(&mut self, account_id: &str) -> Result<bool, CoreError> {
        let accounts = self.storage.list_accounts(None).map_err(CoreError::from)?;
        let account = accounts
            .iter()
            .find(|item| item.id == account_id)
            .ok_or_else(|| CoreError::from_code(codes::ACCOUNT_NOT_FOUND))?;
        let provider_accounts = accounts
            .iter()
            .filter(|item| item.provider_id == account.provider_id)
            .count();
        if provider_accounts <= 1 {
            return Err(CoreError::invalid_argument(
                "account_id",
                "at least one account is required",
            ));
        }
        self.storage
            .delete_account(account_id)
            .map_err(CoreError::from)
    }

    fn fetch_models(&mut self, provider_id: &str) -> Result<Vec<ModelDto>, CoreError> {
        let provider = self
            .storage
            .find_provider(provider_id)
            .map_err(CoreError::from)?
            .ok_or_else(|| CoreError::from_code(codes::PROVIDER_NOT_FOUND))?;
        if is_api_key_kind(&provider.kind) {
            return self.fetch_custom_models(&provider);
        }
        if provider.kind != "cursor" {
            return Err(CoreError::invalid_argument(
                "provider_id",
                "unsupported provider kind",
            ));
        }
        let account = self
            .storage
            .list_accounts(Some(provider_id))
            .map_err(CoreError::from)?
            .into_iter()
            .next()
            .ok_or_else(|| CoreError::from_code(codes::AUTH_REAUTH_REQUIRED))?;
        let (access_token, _refresh_token) = self
            .storage
            .read_secret(&account.secret_ref)
            .map_err(CoreError::from)?;
        let access_token = Zeroizing::new(access_token);
        let models = self
            .client
            .fetch_models(&access_token)
            .map_err(sanitize_provider_error)?;
        if let Some(plan) = self.client.fetch_plan_name(&access_token) {
            self.storage
                .set_provider_plan(provider_id, Some(&plan), now_ms())
                .map_err(CoreError::from)?;
        }
        let now = now_ms();
        let records: Vec<ModelRecord> = models
            .into_iter()
            .map(|model| ModelRecord {
                provider_id: provider.id.clone(),
                model_id: model.id,
                display_name: model.display_name,
                supports_thinking: model.supports_thinking,
                supports_images: model.supports_images,
                context_token_limit: model.context_token_limit,
                context_token_limit_max: model.context_token_limit_max,
                price_milli: model.price_milli,
                max_output_tokens: None,
                reasoning_levels: None,
                input_price_micros: None,
                output_price_micros: None,
                updated_at_ms: now,
                enabled: true,
            })
            .collect();
        self.storage
            .replace_models(provider_id, &records, now)
            .map_err(CoreError::from)?;
        self.list_models(provider_id)
    }

    fn fetch_custom_models(
        &mut self,
        provider: &polyroute_storage::ProviderRecord,
    ) -> Result<Vec<ModelDto>, CoreError> {
        let protocol = custom_protocol(provider)?;
        let base_url = provider
            .base_url
            .as_deref()
            .ok_or_else(|| CoreError::invalid_argument("base_url", "missing base URL"))?;
        let api_key = self.provider_secret(&provider.id)?;
        let models = self
            .custom
            .fetch_models(protocol, base_url, &api_key, provider.allow_insecure_http)
            .map_err(sanitize_provider_error)?;
        let now = now_ms();
        let mut records = catalog_records(&provider.id, models, now);
        self.enrich_records(&provider.kind, provider.base_url.as_deref(), &mut records);
        self.storage
            .insert_models(&provider.id, &records, now)
            .map_err(CoreError::from)?;
        self.list_models(&provider.id)
    }

    fn provider_secret(&self, provider_id: &str) -> Result<Zeroizing<String>, CoreError> {
        let account = self
            .storage
            .list_accounts(Some(provider_id))
            .map_err(CoreError::from)?
            .into_iter()
            .next()
            .ok_or_else(|| CoreError::from_code(codes::ACCOUNT_NOT_FOUND))?;
        let (access_token, _) = self
            .storage
            .read_secret(&account.secret_ref)
            .map_err(CoreError::from)?;
        Ok(Zeroizing::new(access_token))
    }

    fn create_custom_provider(
        &mut self,
        request: ProviderCreateDto,
    ) -> Result<ProviderDto, CoreError> {
        let name = request.name.trim();
        if name.is_empty() || name.chars().count() > 80 {
            return Err(CoreError::invalid_argument("name", "name is required"));
        }
        let protocol = ProtocolKind::parse(request.protocol.trim())
            .ok_or_else(|| CoreError::invalid_argument("protocol", "unsupported protocol"))?;
        let endpoint = check_base_url(&request.base_url, request.allow_insecure_http)?;
        let model_ids = normalize_model_ids(&request.model_ids)?;
        let kind = api_key_provider_kind(&request.kind)?;
        if preset_requires_api_key(kind) && request.api_key.trim().is_empty() {
            return Err(CoreError::invalid_argument(
                "api_key",
                "API key is required",
            ));
        }
        let now = now_ms();
        let provider = self
            .storage
            .create_api_key_provider(
                kind,
                name,
                protocol.as_str(),
                &endpoint.base_url,
                endpoint.insecure_http,
                now,
            )
            .map_err(CoreError::from)?;
        self.storage
            .upsert_account(&provider.id, name, request.api_key.trim(), "", now)
            .map_err(CoreError::from)?;
        if !model_ids.is_empty() {
            let mut records = manual_records(&provider.id, &model_ids, now);
            self.enrich_records(kind, Some(&endpoint.base_url), &mut records);
            self.storage
                .insert_models(&provider.id, &records, now)
                .map_err(CoreError::from)?;
        }
        self.list_providers()?
            .into_iter()
            .find(|item| item.id == provider.id)
            .ok_or_else(|| CoreError::from_code(codes::PROVIDER_NOT_FOUND))
    }

    fn update_custom_provider(
        &mut self,
        request: ProviderUpdateDto,
    ) -> Result<ProviderDto, CoreError> {
        let name = request.name.trim();
        if name.is_empty() || name.chars().count() > 80 {
            return Err(CoreError::invalid_argument("name", "name is required"));
        }
        let protocol = ProtocolKind::parse(request.protocol.trim())
            .ok_or_else(|| CoreError::invalid_argument("protocol", "unsupported protocol"))?;
        let endpoint = check_base_url(&request.base_url, request.allow_insecure_http)?;
        let provider = self
            .storage
            .find_provider(&request.provider_id)
            .map_err(CoreError::from)?
            .ok_or_else(|| CoreError::from_code(codes::PROVIDER_NOT_FOUND))?;
        if !is_api_key_kind(&provider.kind) {
            return Err(CoreError::invalid_argument(
                "provider_id",
                "only API key providers can be edited",
            ));
        }
        let now = now_ms();
        self.storage
            .update_custom_provider(
                &provider.id,
                name,
                protocol.as_str(),
                &endpoint.base_url,
                endpoint.insecure_http,
                now,
            )
            .map_err(CoreError::from)?;
        if !request.api_key.trim().is_empty() {
            self.storage
                .upsert_account(&provider.id, name, request.api_key.trim(), "", now)
                .map_err(CoreError::from)?;
        }
        self.list_providers()?
            .into_iter()
            .find(|item| item.id == provider.id)
            .ok_or_else(|| CoreError::from_code(codes::PROVIDER_NOT_FOUND))
    }

    fn add_models(
        &mut self,
        provider_id: &str,
        model_ids: &[String],
    ) -> Result<Vec<ModelDto>, CoreError> {
        let provider = self
            .storage
            .find_provider(provider_id)
            .map_err(CoreError::from)?
            .ok_or_else(|| CoreError::from_code(codes::PROVIDER_NOT_FOUND))?;
        if !is_api_key_kind(&provider.kind) {
            return Err(CoreError::invalid_argument(
                "provider_id",
                "manual models require an API key provider",
            ));
        }
        let model_ids = normalize_model_ids(model_ids)?;
        if model_ids.is_empty() {
            return Err(CoreError::invalid_argument(
                "model_ids",
                "at least one model id is required",
            ));
        }
        let now = now_ms();
        let mut records = manual_records(provider_id, &model_ids, now);
        self.enrich_records(&provider.kind, provider.base_url.as_deref(), &mut records);
        self.storage
            .insert_models(provider_id, &records, now)
            .map_err(CoreError::from)?;
        self.list_models(provider_id)
    }

    fn list_models(&self, provider_id: &str) -> Result<Vec<ModelDto>, CoreError> {
        let rows = self
            .storage
            .list_models(provider_id)
            .map_err(CoreError::from)?;
        Ok(rows.iter().map(model_dto).collect())
    }

    fn set_models_enabled(
        &mut self,
        provider_id: &str,
        model_ids: &[String],
        enabled: bool,
    ) -> Result<Vec<ModelDto>, CoreError> {
        let updated = self
            .storage
            .set_models_enabled(provider_id, model_ids, enabled)
            .map_err(CoreError::from)?;
        if !updated {
            return Err(CoreError::invalid_argument(
                "model_ids",
                "expected non-empty ids from the current catalog",
            ));
        }
        self.list_models(provider_id)
    }

    fn get_default_model(&self) -> Result<Option<ModelDto>, CoreError> {
        let Some((provider_id, model_id)) =
            self.storage.get_default_model().map_err(CoreError::from)?
        else {
            return Ok(None);
        };
        let provider = self
            .storage
            .find_provider(&provider_id)
            .map_err(CoreError::from)?;
        if provider.as_ref().is_some_and(|provider| !provider.enabled) {
            return Ok(None);
        }
        let model = self
            .storage
            .find_model(&provider_id, &model_id)
            .map_err(CoreError::from)?;
        Ok(model.as_ref().filter(|model| model.enabled).map(model_dto))
    }

    fn require_enabled_model(
        &self,
        provider_id: &str,
        model_id: &str,
    ) -> Result<ModelRecord, CoreError> {
        self.storage
            .find_model(provider_id, model_id)
            .map_err(CoreError::from)?
            .filter(|model| model.enabled)
            .ok_or_else(|| CoreError::invalid_argument("model_id", "model is unavailable"))
    }

    fn require_enabled_provider(&self, provider_id: &str) -> Result<(), CoreError> {
        let provider = self
            .storage
            .find_provider(provider_id)
            .map_err(CoreError::from)?
            .ok_or_else(|| CoreError::from_code(codes::PROVIDER_NOT_FOUND))?;
        if !provider.enabled {
            return Err(CoreError::invalid_argument(
                "provider_id",
                "provider is disabled",
            ));
        }
        Ok(())
    }

    fn set_default_model(
        &mut self,
        provider_id: &str,
        model_id: &str,
    ) -> Result<ModelDto, CoreError> {
        let model = self.require_enabled_model(provider_id, model_id)?;
        self.require_enabled_provider(provider_id)?;
        let has_account = self
            .storage
            .list_accounts(Some(provider_id))
            .map_err(CoreError::from)?
            .into_iter()
            .next()
            .is_some();
        if !has_account {
            return Err(CoreError::from_code(codes::ACCOUNT_NOT_FOUND));
        }
        self.storage
            .set_default_model(provider_id, model_id, now_ms())
            .map_err(CoreError::from)?;
        Ok(model_dto(&model))
    }

    fn list_conversations(&self) -> Result<Vec<ConversationDto>, CoreError> {
        let rows = self.storage.list_conversations().map_err(CoreError::from)?;
        Ok(rows.iter().map(conversation_dto).collect())
    }

    fn usage_summary(&self, from_ms: i64, to_ms: i64) -> Result<UsageSummaryDto, CoreError> {
        let summary = self
            .storage
            .usage_summary(from_ms, to_ms)
            .map_err(CoreError::from)?;
        Ok(usage_summary_dto(&summary))
    }

    fn list_usage_records(
        &self,
        from_ms: i64,
        to_ms: i64,
        limit: u32,
        offset: u32,
    ) -> Result<Vec<UsageRecordDto>, CoreError> {
        let rows = self
            .storage
            .list_usage_records(from_ms, to_ms, limit, offset)
            .map_err(CoreError::from)?;
        Ok(rows.iter().map(usage_record_dto).collect())
    }

    fn usage_daily(
        &self,
        from_ms: i64,
        to_ms: i64,
        tz_offset_ms: i64,
    ) -> Result<Vec<UsageDayDto>, CoreError> {
        let days = self
            .storage
            .usage_daily(from_ms, to_ms, tz_offset_ms)
            .map_err(CoreError::from)?;
        Ok(days.iter().map(usage_day_dto).collect())
    }

    fn usage_breakdown(
        &self,
        from_ms: i64,
        to_ms: i64,
        group: &str,
    ) -> Result<Vec<UsageBreakdownDto>, CoreError> {
        if !matches!(group, "provider" | "model" | "account") {
            return Err(CoreError::invalid_argument(
                "group",
                "must be provider, model, or account",
            ));
        }
        let rows = self
            .storage
            .usage_breakdown(from_ms, to_ms, group)
            .map_err(CoreError::from)?;
        Ok(rows.iter().map(usage_breakdown_dto).collect())
    }

    fn record_usage(&mut self, record: &NewUsageRecord) -> Result<(), CoreError> {
        self.storage
            .insert_usage_record(record, now_ms())
            .map(|_| ())
            .map_err(CoreError::from)
    }

    fn list_chat_messages(&self, conversation_id: &str) -> Result<Vec<ChatMessageDto>, CoreError> {
        let rows = self
            .storage
            .list_messages(conversation_id)
            .map_err(CoreError::from)?;
        Ok(rows.iter().map(chat_message_dto).collect())
    }

    fn start_chat(
        &mut self,
        conversation_id: Option<&str>,
        provider_id: &str,
        model_id: &str,
        text: &str,
    ) -> Result<ChatStart, CoreError> {
        let text = text.trim();
        if text.is_empty() {
            return Err(CoreError::invalid_argument("text", "must not be empty"));
        }
        let provider = self
            .storage
            .find_provider(provider_id)
            .map_err(CoreError::from)?
            .ok_or_else(|| CoreError::from_code(codes::PROVIDER_NOT_FOUND))?;
        if !provider.enabled {
            return Err(CoreError::invalid_argument(
                "provider_id",
                "provider is disabled",
            ));
        }
        let model = self.require_enabled_model(provider_id, model_id)?;
        let account = self
            .storage
            .list_accounts(Some(provider_id))
            .map_err(CoreError::from)?
            .into_iter()
            .next()
            .ok_or_else(|| CoreError::from_code(codes::ACCOUNT_NOT_FOUND))?;
        let (access_token, _refresh_token) = self
            .storage
            .read_secret(&account.secret_ref)
            .map_err(CoreError::from)?;
        let access_token = Zeroizing::new(access_token);
        let now = now_ms();
        let conversation_id = match conversation_id {
            Some(id) if !id.is_empty() => id.to_string(),
            _ => {
                let title: String = text.chars().take(40).collect();
                self.storage
                    .create_conversation(provider_id, model_id, &title, now)
                    .map_err(CoreError::from)?
                    .id
            }
        };
        let mut messages: Vec<ChatMessage> = self
            .storage
            .list_messages(&conversation_id)
            .map_err(CoreError::from)?
            .into_iter()
            .map(|row| ChatMessage {
                role: row.role,
                content: row.content,
            })
            .collect();
        self.storage
            .append_message(&conversation_id, "user", text, now)
            .map_err(CoreError::from)?;
        messages.push(ChatMessage {
            role: "user".to_string(),
            content: text.to_string(),
        });
        let cursor_state = if provider.kind == "cursor" {
            let (checkpoint, blobs) = self
                .storage
                .load_cursor_state(&conversation_id)
                .map_err(CoreError::from)?;
            CursorTurnState { checkpoint, blobs }
        } else {
            CursorTurnState::default()
        };
        Ok(ChatStart {
            conversation_id,
            provider_id: provider.id.clone(),
            provider_name: provider.name.clone(),
            account_id: account.id,
            model_id: model.model_id,
            input_price_micros: model.input_price_micros,
            output_price_micros: model.output_price_micros,
            access_token,
            messages,
            cursor_state,
            backend: chat_backend(&provider, &self.client, &self.custom)?,
            include_thoughts: model.supports_thinking,
        })
    }

    fn save_cursor_state(
        &mut self,
        conversation_id: &str,
        state: &CursorTurnState,
    ) -> Result<(), CoreError> {
        self.storage
            .save_cursor_state(conversation_id, &state.checkpoint, &state.blobs, now_ms())
            .map_err(CoreError::from)
    }

    fn append_assistant_message(
        &mut self,
        conversation_id: &str,
        content: &str,
        meta: AssistantTurnMeta,
    ) -> Result<ChatMessageDto, CoreError> {
        let row = self
            .storage
            .append_message_with_meta(conversation_id, "assistant", content, now_ms(), meta)
            .map_err(CoreError::from)?;
        Ok(chat_message_dto(&row))
    }
}

struct ChatStart {
    conversation_id: String,
    provider_id: String,
    provider_name: String,
    account_id: String,
    model_id: String,
    input_price_micros: Option<i64>,
    output_price_micros: Option<i64>,
    access_token: Zeroizing<String>,
    messages: Vec<ChatMessage>,
    cursor_state: CursorTurnState,
    backend: ChatBackend,
    include_thoughts: bool,
}

enum ChatBackend {
    Cursor(CursorClient),
    Custom {
        client: CustomClient,
        protocol: ProtocolKind,
        base_url: String,
        allow_insecure_http: bool,
    },
}

fn conversation_dto(row: &ConversationRecord) -> ConversationDto {
    ConversationDto {
        id: row.id.clone(),
        title: row.title.clone(),
        provider_id: row.provider_id.clone(),
        model_id: row.model_id.clone(),
        created_at_ms: row.created_at_ms,
        updated_at_ms: row.updated_at_ms,
    }
}

fn usage_summary_dto(summary: &UsageSummary) -> UsageSummaryDto {
    UsageSummaryDto {
        request_count: summary.request_count,
        success_count: summary.success_count,
        input_tokens: summary.input_tokens,
        output_tokens: summary.output_tokens,
        cache_read_tokens: summary.cache_read_tokens,
        cost_micros: summary.cost_micros,
        unknown_cost_count: summary.unknown_cost_count,
    }
}

fn usage_day_dto(day: &polyroute_storage::UsageDay) -> UsageDayDto {
    UsageDayDto {
        day_start_ms: day.day_start_ms,
        request_count: day.request_count,
        input_tokens: day.input_tokens,
        output_tokens: day.output_tokens,
        cache_read_tokens: day.cache_read_tokens,
        cost_micros: day.cost_micros,
    }
}

fn usage_breakdown_dto(row: &polyroute_storage::UsageBreakdownRow) -> UsageBreakdownDto {
    UsageBreakdownDto {
        key: row.key.clone(),
        label: row.label.clone(),
        request_count: row.request_count,
        input_tokens: row.input_tokens,
        output_tokens: row.output_tokens,
        cache_read_tokens: row.cache_read_tokens,
        cost_micros: row.cost_micros,
    }
}

fn usage_record_dto(row: &UsageRecord) -> UsageRecordDto {
    UsageRecordDto {
        id: row.id.clone(),
        conversation_id: row.conversation_id.clone(),
        provider_id: row.provider_id.clone(),
        provider_name: row.provider_name.clone(),
        account_id: row.account_id.clone(),
        model_id: row.model_id.clone(),
        created_at_ms: row.created_at_ms,
        duration_ms: row.duration_ms,
        input_tokens: row.input_tokens,
        output_tokens: row.output_tokens,
        cache_read_tokens: row.cache_read_tokens,
        cost_micros: row.cost_micros,
        status: row.status.clone(),
        error_code: row.error_code.clone(),
    }
}

/// Catalog prices are micro-USD per million tokens. Cost stays unknown unless
/// both token counts and both prices are present, so a partial price is not
/// shown as the full charge.
fn estimate_cost_micros(
    input_tokens: Option<u64>,
    output_tokens: Option<u64>,
    input_price_micros: Option<i64>,
    output_price_micros: Option<i64>,
) -> Option<i64> {
    let (input_tokens, output_tokens, input_price, output_price) = (
        input_tokens?,
        output_tokens?,
        input_price_micros?,
        output_price_micros?,
    );
    let total = i128::from(input_tokens) * i128::from(input_price) / 1_000_000
        + i128::from(output_tokens) * i128::from(output_price) / 1_000_000;
    i64::try_from(total).ok()
}

fn usage_status(error_code: Option<&str>) -> &'static str {
    match error_code {
        None => "ok",
        Some("chat.cancelled") => "cancelled",
        Some(_) => "error",
    }
}

fn record_chat_usage(
    start: &ChatStart,
    duration_ms: Option<u64>,
    input_tokens: Option<u64>,
    output_tokens: Option<u64>,
    cache_read_tokens: Option<u64>,
    error_code: Option<&str>,
) {
    let record = NewUsageRecord {
        conversation_id: start.conversation_id.clone(),
        provider_id: start.provider_id.clone(),
        provider_name: start.provider_name.clone(),
        account_id: Some(start.account_id.clone()),
        model_id: start.model_id.clone(),
        duration_ms,
        input_tokens,
        output_tokens,
        cache_read_tokens,
        cost_micros: estimate_cost_micros(
            input_tokens,
            output_tokens,
            start.input_price_micros,
            start.output_price_micros,
        ),
        status: usage_status(error_code).to_string(),
        error_code: error_code.map(str::to_string),
    };
    let _ = with_runtime(|runtime| runtime.engine_mut()?.record_usage(&record));
}

fn chat_message_dto(row: &ChatMessageRecord) -> ChatMessageDto {
    ChatMessageDto {
        seq: row.seq,
        conversation_id: row.conversation_id.clone(),
        role: row.role.clone(),
        content: row.content.clone(),
        created_at_ms: row.created_at_ms,
        model_id: row.model_id.clone(),
        duration_ms: row.duration_ms,
        input_tokens: row.input_tokens,
        output_tokens: row.output_tokens,
        thinking: row.thinking.clone(),
        thinking_duration_ms: row.thinking_duration_ms,
    }
}

fn account_dto(row: &polyroute_storage::AccountRow, secret_hint: Option<String>) -> AccountDto {
    AccountDto {
        id: row.id.clone(),
        provider_id: row.provider_id.clone(),
        label: row.label.clone(),
        status: row.status.clone(),
        has_secret: true,
        secret_hint,
        created_at_ms: row.created_at_ms,
        updated_at_ms: row.updated_at_ms,
    }
}

fn model_dto(row: &ModelRecord) -> ModelDto {
    ModelDto {
        provider_id: row.provider_id.clone(),
        model_id: row.model_id.clone(),
        display_name: row.display_name.clone(),
        supports_thinking: row.supports_thinking,
        supports_images: row.supports_images,
        context_token_limit: row.context_token_limit,
        context_token_limit_max: row.context_token_limit_max,
        price_milli: row.price_milli,
        max_output_tokens: row.max_output_tokens,
        reasoning_levels: row.reasoning_levels.clone(),
        input_price_micros: row.input_price_micros,
        output_price_micros: row.output_price_micros,
        updated_at_ms: row.updated_at_ms,
        enabled: Some(row.enabled),
    }
}

fn sanitize_provider_error(error: CoreError) -> CoreError {
    CoreError {
        message: String::new(),
        ..error
    }
}

fn custom_protocol(
    provider: &polyroute_storage::ProviderRecord,
) -> Result<ProtocolKind, CoreError> {
    provider
        .protocol
        .as_deref()
        .and_then(ProtocolKind::parse)
        .ok_or_else(|| CoreError::invalid_argument("protocol", "unsupported protocol"))
}

fn normalize_model_ids(model_ids: &[String]) -> Result<Vec<String>, CoreError> {
    let mut normalized = Vec::new();
    for raw in model_ids {
        let id = raw.trim();
        if id.is_empty() {
            continue;
        }
        if id.chars().count() > 200 || id.chars().any(char::is_whitespace) {
            return Err(CoreError::invalid_argument(
                "model_ids",
                "model id is invalid",
            ));
        }
        if !normalized.iter().any(|existing| existing == id) {
            normalized.push(id.to_string());
        }
    }
    if normalized.len() > 200 {
        return Err(CoreError::invalid_argument(
            "model_ids",
            "too many model ids",
        ));
    }
    Ok(normalized)
}

fn catalog_records(
    provider_id: &str,
    models: Vec<polyroute_protocol::CatalogModel>,
    now_ms: i64,
) -> Vec<ModelRecord> {
    models
        .into_iter()
        .map(|model| ModelRecord {
            provider_id: provider_id.to_string(),
            model_id: model.id,
            display_name: model.display_name,
            supports_thinking: false,
            supports_images: false,
            context_token_limit: None,
            context_token_limit_max: None,
            price_milli: None,
            max_output_tokens: None,
            reasoning_levels: None,
            input_price_micros: None,
            output_price_micros: None,
            updated_at_ms: now_ms,
            enabled: true,
        })
        .collect()
}

/// API-key providers share catalog fetch, edit, and chat. Built-in presets
/// keep their own kind; `chatgpt` is an API-key preset, not a subscription
/// login.
fn is_api_key_kind(kind: &str) -> bool {
    is_api_key_provider_kind(kind)
}

fn api_key_provider_kind(kind: &str) -> Result<&'static str, CoreError> {
    match kind.trim() {
        "" | "custom" => Ok("custom"),
        value => API_KEY_PROVIDER_KINDS
            .iter()
            .copied()
            .find(|preset| *preset != "custom" && *preset == value)
            .ok_or_else(|| CoreError::invalid_argument("kind", "unsupported provider kind")),
    }
}

/// Local presets accept an empty API key; hosted presets require one.
fn preset_requires_api_key(kind: &str) -> bool {
    !matches!(kind, "custom" | "ollama" | "lmstudio")
}

fn manual_records(provider_id: &str, model_ids: &[String], now_ms: i64) -> Vec<ModelRecord> {
    model_ids
        .iter()
        .map(|model_id| ModelRecord {
            provider_id: provider_id.to_string(),
            model_id: model_id.clone(),
            display_name: model_id.clone(),
            supports_thinking: false,
            supports_images: false,
            context_token_limit: None,
            context_token_limit_max: None,
            price_milli: None,
            max_output_tokens: None,
            reasoning_levels: None,
            input_price_micros: None,
            output_price_micros: None,
            updated_at_ms: now_ms,
            enabled: true,
        })
        .collect()
}

impl CoreEngine {
    fn enrich_records(&self, kind: &str, base_url: Option<&str>, records: &mut [ModelRecord]) {
        if kind == "cursor" || records.is_empty() {
            return;
        }
        let catalog = self.models_dev.load();
        for record in records {
            if let Some(meta) = catalog.lookup(kind, base_url, &record.model_id) {
                apply_meta(record, meta);
            }
        }
    }
}

fn apply_meta(record: &mut ModelRecord, meta: &ModelMeta) {
    let bare_name = record.display_name.trim().is_empty()
        || record.display_name == record.model_id
        || record
            .model_id
            .rsplit_once('/')
            .is_some_and(|(_, rest)| record.display_name == rest);
    if bare_name && !meta.name.trim().is_empty() {
        record.display_name = meta.name.clone();
    }
    if record.context_token_limit.is_none() {
        record.context_token_limit = meta.context;
    }
    record.max_output_tokens = meta.output;
    record.supports_thinking = record.supports_thinking || meta.reasoning;
    record.supports_images = record.supports_images || meta.image;
    if !meta.efforts.is_empty() {
        record.reasoning_levels = Some(meta.efforts.join(","));
    }
    record.input_price_micros = meta.input_price_micros;
    record.output_price_micros = meta.output_price_micros;
}

fn chat_backend(
    provider: &polyroute_storage::ProviderRecord,
    cursor: &CursorClient,
    custom: &CustomClient,
) -> Result<ChatBackend, CoreError> {
    if provider.kind == "cursor" {
        return Ok(ChatBackend::Cursor(cursor.clone()));
    }
    if !is_api_key_kind(&provider.kind) {
        return Err(CoreError::invalid_argument(
            "provider_id",
            "unsupported provider kind",
        ));
    }
    let base_url = provider
        .base_url
        .clone()
        .ok_or_else(|| CoreError::invalid_argument("base_url", "missing base URL"))?;
    Ok(ChatBackend::Custom {
        client: custom.clone(),
        protocol: custom_protocol(provider)?,
        base_url,
        allow_insecure_http: provider.allow_insecure_http,
    })
}

fn chat_cancels() -> &'static Mutex<HashMap<String, ChatCancel>> {
    static CANCELS: OnceLock<Mutex<HashMap<String, ChatCancel>>> = OnceLock::new();
    CANCELS.get_or_init(|| Mutex::new(HashMap::new()))
}

fn forget_chat_cancel(request_id: &str) {
    if request_id.is_empty() {
        return;
    }
    chat_cancels()
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner())
        .remove(request_id);
}

fn stream_started_chat(
    start: &ChatStart,
    state: &mut CursorTurnState,
    cancel: &ChatCancel,
    on_delta: &mut dyn FnMut(ChatDelta),
) -> Result<String, CoreError> {
    match &start.backend {
        ChatBackend::Cursor(client) => client.stream_chat(
            &start.access_token,
            &start.model_id,
            &start.conversation_id,
            &start.messages,
            state,
            cancel,
            on_delta,
        ),
        ChatBackend::Custom {
            client,
            protocol,
            base_url,
            allow_insecure_http,
        } => {
            let messages: Vec<ProtocolMessage> = start
                .messages
                .iter()
                .map(|message| ProtocolMessage {
                    role: message.role.clone(),
                    content: message.content.clone(),
                })
                .collect();
            client.stream_chat(
                *protocol,
                base_url,
                &start.access_token,
                &start.model_id,
                *allow_insecure_http,
                &messages,
                start.include_thoughts,
                cancel,
                on_delta,
            )
        }
    }
}

/// Stops the in-flight chat turn identified by `request_id`.
/// Unknown or finished ids are ignored.
#[frb(sync)]
pub fn chat_cancel(request_id: String) -> bool {
    if request_id.is_empty() {
        return false;
    }
    let guard = chat_cancels()
        .lock()
        .unwrap_or_else(|poisoned| poisoned.into_inner());
    if let Some(cancel) = guard.get(&request_id) {
        cancel.cancel();
        true
    } else {
        false
    }
}

/// Starts a browser sign-in flow for an experimental subscription provider.
pub fn auth_start(provider_kind: String) -> Result<AuthStartDto, CoreErrorDto> {
    with_runtime(|runtime| {
        if provider_kind != "cursor" {
            return Err(CoreError::invalid_argument(
                "provider_kind",
                "unsupported provider kind",
            ));
        }
        runtime.engine_mut()?.start_cursor_auth()
    })
}

/// Polls a pending sign-in. Returns `auth.pending` (retryable) until the
/// browser flow completes, then stores tokens in the encrypted vault.
pub fn auth_complete(auth_id: String) -> Result<AccountDto, CoreErrorDto> {
    with_runtime(|runtime| runtime.engine_mut()?.complete_cursor_auth(&auth_id))
}

/// Cancels and clears a pending sign-in session (idempotent).
pub fn auth_cancel(auth_id: String) -> Result<AuthCancelAckDto, CoreErrorDto> {
    with_runtime(|runtime| Ok(runtime.engine_mut()?.cancel_auth(&auth_id)))
}

/// Lists configured providers with account and catalog summaries.
pub fn provider_list() -> Result<Vec<ProviderDto>, CoreErrorDto> {
    with_runtime(|runtime| runtime.engine_mut()?.list_providers())
}

/// Lists accounts, optionally filtered to one provider.
pub fn account_list(provider_id: Option<String>) -> Result<Vec<AccountDto>, CoreErrorDto> {
    with_runtime(|runtime| runtime.engine_mut()?.list_accounts(provider_id.as_deref()))
}

/// Adds another API key account to a custom provider. The key is write-only.
pub fn account_create(
    provider_id: String,
    label: String,
    api_key: String,
) -> Result<AccountDto, CoreErrorDto> {
    with_runtime(|runtime| {
        runtime
            .engine_mut()?
            .create_api_key_account(&provider_id, &label, &api_key)
    })
}

/// Deletes an account and its stored secret, keeping at least one per provider.
pub fn account_delete(account_id: String) -> Result<bool, CoreErrorDto> {
    with_runtime(|runtime| runtime.engine_mut()?.delete_account(&account_id))
}

/// Fetches the remote model catalog and persists it atomically.
pub fn provider_fetch_models(provider_id: String) -> Result<Vec<ModelDto>, CoreErrorDto> {
    with_runtime(|runtime| runtime.engine_mut()?.fetch_models(&provider_id))
}

/// Creates an API-key provider. The API key is write-only.
pub fn provider_create(request: ProviderCreateDto) -> Result<ProviderDto, CoreErrorDto> {
    with_runtime(|runtime| runtime.engine_mut()?.create_custom_provider(request))
}

/// Updates an existing custom provider. The API key is optional and write-only.
pub fn provider_update(request: ProviderUpdateDto) -> Result<ProviderDto, CoreErrorDto> {
    with_runtime(|runtime| runtime.engine_mut()?.update_custom_provider(request))
}

/// Adds model ids that were entered by hand.
pub fn provider_add_models(
    provider_id: String,
    model_ids: Vec<String>,
) -> Result<Vec<ModelDto>, CoreErrorDto> {
    with_runtime(|runtime| runtime.engine_mut()?.add_models(&provider_id, &model_ids))
}

/// Lists models from an endpoint before the provider is saved.
pub fn provider_probe_models(request: ProviderProbeDto) -> Result<Vec<ModelDto>, CoreErrorDto> {
    with_runtime(|runtime| {
        let engine = runtime.engine_mut()?;
        let protocol = ProtocolKind::parse(request.protocol.trim())
            .ok_or_else(|| CoreError::invalid_argument("protocol", "unsupported protocol"))?;
        let models = engine
            .custom
            .fetch_models(
                protocol,
                &request.base_url,
                &request.api_key,
                request.allow_insecure_http,
            )
            .map_err(sanitize_provider_error)?;
        let mut records = catalog_records("", models, 0);
        engine.enrich_records("custom", Some(&request.base_url), &mut records);
        Ok(records.iter().map(model_dto).collect())
    })
}

/// Sends one short request to check a model and key.
pub fn provider_test_model(request: ProviderProbeDto) -> Result<ProviderTestDto, CoreErrorDto> {
    with_runtime(|runtime| {
        let engine = runtime.engine_mut()?;
        let protocol = ProtocolKind::parse(request.protocol.trim())
            .ok_or_else(|| CoreError::invalid_argument("protocol", "unsupported protocol"))?;
        let model_id = request
            .model_id
            .as_deref()
            .map(str::trim)
            .filter(|value| !value.is_empty())
            .ok_or_else(|| CoreError::invalid_argument("model_id", "model id is required"))?;
        let started = std::time::Instant::now();
        engine
            .custom
            .probe_model(
                protocol,
                &request.base_url,
                &request.api_key,
                model_id,
                request.allow_insecure_http,
            )
            .map_err(sanitize_provider_error)?;
        Ok(ProviderTestDto {
            ok: true,
            duration_ms: started.elapsed().as_millis() as u64,
        })
    })
}

/// Enables or disables a provider. Disabling clears that provider's default model.
pub fn provider_set_enabled(
    provider_id: String,
    enabled: bool,
) -> Result<ProviderDto, CoreErrorDto> {
    with_runtime(|runtime| {
        runtime
            .engine_mut()?
            .set_provider_enabled(&provider_id, enabled)
    })
}

/// Refreshes the stored subscription plan label when the upstream call succeeds.
pub fn provider_refresh_plan(provider_id: String) -> Result<ProviderDto, CoreErrorDto> {
    with_runtime(|runtime| runtime.engine_mut()?.refresh_plan(&provider_id))
}

/// Reads current subscription usage for one account. Non-Cursor accounts and failed reads return null.
pub fn account_plan_usage(account_id: String) -> Result<Option<PlanUsageDto>, CoreErrorDto> {
    with_runtime(|runtime| runtime.engine_mut()?.account_plan_usage(&account_id))
}

/// Lists the cached model catalog for a provider.
pub fn model_list(provider_id: String) -> Result<Vec<ModelDto>, CoreErrorDto> {
    with_runtime(|runtime| runtime.engine_mut()?.list_models(&provider_id))
}

/// Updates availability for current catalog entries atomically.
pub fn models_set_enabled(
    provider_id: String,
    model_ids: Vec<String>,
    enabled: bool,
) -> Result<Vec<ModelDto>, CoreErrorDto> {
    with_runtime(|runtime| {
        runtime
            .engine_mut()?
            .set_models_enabled(&provider_id, &model_ids, enabled)
    })
}

/// Returns the persisted default model, if any.
pub fn default_model_get() -> Result<Option<ModelDto>, CoreErrorDto> {
    with_runtime(|runtime| runtime.engine_mut()?.get_default_model())
}

/// Persists the default model used by new conversations.
pub fn default_model_set(provider_id: String, model_id: String) -> Result<ModelDto, CoreErrorDto> {
    with_runtime(|runtime| {
        runtime
            .engine_mut()?
            .set_default_model(&provider_id, &model_id)
    })
}

/// Lists conversations ordered by most recent activity.
pub fn chat_conversation_list() -> Result<Vec<ConversationDto>, CoreErrorDto> {
    with_runtime(|runtime| runtime.engine_mut()?.list_conversations())
}

/// Lists persisted messages for a conversation.
pub fn chat_message_list(conversation_id: String) -> Result<Vec<ChatMessageDto>, CoreErrorDto> {
    with_runtime(|runtime| runtime.engine_mut()?.list_chat_messages(&conversation_id))
}

/// Summarizes finished chat turns in `[from_ms, to_ms]`.
pub fn usage_summary(from_ms: i64, to_ms: i64) -> Result<UsageSummaryDto, CoreErrorDto> {
    with_runtime(|runtime| runtime.engine_mut()?.usage_summary(from_ms, to_ms))
}

/// Lists finished chat turns in `[from_ms, to_ms]`, newest first.
pub fn usage_record_list(
    from_ms: i64,
    to_ms: i64,
    limit: u32,
    offset: u32,
) -> Result<Vec<UsageRecordDto>, CoreErrorDto> {
    with_runtime(|runtime| {
        runtime
            .engine_mut()?
            .list_usage_records(from_ms, to_ms, limit, offset)
    })
}

/// Groups usage rows by local calendar day. Days with no rows are omitted.
pub fn usage_daily(
    from_ms: i64,
    to_ms: i64,
    tz_offset_ms: i64,
) -> Result<Vec<UsageDayDto>, CoreErrorDto> {
    with_runtime(|runtime| {
        runtime
            .engine_mut()?
            .usage_daily(from_ms, to_ms, tz_offset_ms)
    })
}

/// Groups usage by `provider`, `model`, or `account`.
pub fn usage_breakdown(
    from_ms: i64,
    to_ms: i64,
    group: String,
) -> Result<Vec<UsageBreakdownDto>, CoreErrorDto> {
    with_runtime(|runtime| {
        runtime
            .engine_mut()?
            .usage_breakdown(from_ms, to_ms, &group)
    })
}

/// Streams one chat turn. Emits incremental text deltas followed by a final
/// event with `done = true`. Validation or upstream failures are surfaced as a
/// stable `error_code` on the terminal event.
pub fn chat_stream(request: ChatSendDto, sink: StreamSink<ChatEventDto>) {
    let request_id = request.request_id.clone().unwrap_or_default();
    let cancel = ChatCancel::new();
    if !request_id.is_empty() {
        chat_cancels()
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .insert(request_id.clone(), cancel.clone());
    }
    let start = match with_runtime(|runtime| {
        runtime.engine_mut()?.start_chat(
            request.conversation_id.as_deref(),
            &request.provider_id,
            &request.model_id,
            &request.text,
        )
    }) {
        Ok(start) => start,
        Err(error) => {
            forget_chat_cancel(&request_id);
            let _ = sink.add(ChatEventDto {
                seq: 1,
                conversation_id: request.conversation_id.unwrap_or_default(),
                delta: String::new(),
                done: true,
                error_code: Some(error.code),
                model_id: None,
                duration_ms: None,
                input_tokens: None,
                output_tokens: None,
                thinking_delta: None,
                thinking_duration_ms: None,
            });
            return;
        }
    };
    let conversation_id = start.conversation_id.clone();
    thread::spawn(move || {
        let mut seq = 1u32;
        let mut assistant = String::new();
        let mut thinking = String::new();
        let mut thinking_started: Option<std::time::Instant> = None;
        let mut thinking_duration_ms: Option<u64> = None;
        let mut input_tokens = None;
        let mut output_tokens = None;
        let mut cache_read_tokens = None;
        let started = std::time::Instant::now();
        let mut cursor_state = start.cursor_state.clone();
        let result = if cancel.is_cancelled() {
            Err(polyroute_provider::chat_cancelled())
        } else {
            stream_started_chat(
                &start,
                &mut cursor_state,
                &cancel,
                &mut |delta| match delta {
                    ChatDelta::Text(text) => {
                        assistant.push_str(&text);
                        let _ = sink.add(ChatEventDto {
                            seq,
                            conversation_id: conversation_id.clone(),
                            delta: text,
                            done: false,
                            error_code: None,
                            model_id: None,
                            duration_ms: None,
                            input_tokens: None,
                            output_tokens: None,
                            thinking_delta: None,
                            thinking_duration_ms: None,
                        });
                        seq = seq.saturating_add(1);
                        if thinking_started.is_some() && thinking_duration_ms.is_none() {
                            thinking_duration_ms =
                                thinking_started.map(|at| at.elapsed().as_millis() as u64);
                        }
                    }
                    ChatDelta::TurnUsage {
                        input_tokens: reported_input,
                        output_tokens: reported_output,
                        cache_read_tokens: reported_cache,
                    } => {
                        if reported_input.is_some() {
                            input_tokens = reported_input;
                        }
                        if reported_output.is_some() {
                            output_tokens = reported_output;
                        }
                        if reported_cache.is_some() {
                            cache_read_tokens = reported_cache;
                        }
                    }
                    ChatDelta::Thinking(piece) => {
                        if piece.is_empty() {
                            return;
                        }
                        if thinking_started.is_none() {
                            thinking_started = Some(std::time::Instant::now());
                        }
                        thinking.push_str(&piece);
                        let _ = sink.add(ChatEventDto {
                            seq,
                            conversation_id: conversation_id.clone(),
                            delta: String::new(),
                            done: false,
                            error_code: None,
                            model_id: None,
                            duration_ms: None,
                            input_tokens: None,
                            output_tokens: None,
                            thinking_delta: Some(piece),
                            thinking_duration_ms: None,
                        });
                        seq = seq.saturating_add(1);
                    }
                },
            )
        };
        if thinking_duration_ms.is_none() {
            thinking_duration_ms = thinking_started.map(|at| at.elapsed().as_millis() as u64);
        }
        let duration_ms = Some(started.elapsed().as_millis() as u64);
        let thinking_meta = if thinking.is_empty() {
            None
        } else {
            Some(thinking.clone())
        };
        let save_error = if matches!(start.backend, ChatBackend::Cursor(_)) {
            with_runtime(|runtime| {
                runtime
                    .engine_mut()?
                    .save_cursor_state(&conversation_id, &cursor_state)
            })
            .err()
            .map(|error| error.code)
        } else {
            None
        };
        match result {
            Ok(full_text) => {
                let meta = AssistantTurnMeta {
                    model_id: Some(start.model_id.clone()),
                    duration_ms,
                    input_tokens,
                    output_tokens,
                    thinking: thinking_meta.clone(),
                    thinking_duration_ms,
                };
                let persisted = if full_text.is_empty() && thinking.is_empty() {
                    Ok(())
                } else {
                    with_runtime(|runtime| {
                        runtime
                            .engine_mut()?
                            .append_assistant_message(&conversation_id, &full_text, meta.clone())
                            .map(|_| ())
                    })
                    .map_err(|error| error.code)
                };
                let error_code = persisted.err().or(save_error);
                record_chat_usage(
                    &start,
                    duration_ms,
                    input_tokens,
                    output_tokens,
                    cache_read_tokens,
                    error_code.as_deref(),
                );
                let _ = sink.add(ChatEventDto {
                    seq,
                    conversation_id,
                    delta: String::new(),
                    done: true,
                    error_code,
                    model_id: meta.model_id,
                    duration_ms: meta.duration_ms,
                    input_tokens: meta.input_tokens,
                    output_tokens: meta.output_tokens,
                    thinking_delta: None,
                    thinking_duration_ms,
                });
            }
            Err(error) => {
                if !assistant.is_empty() || !thinking.is_empty() {
                    let _ = with_runtime(|runtime| {
                        runtime
                            .engine_mut()?
                            .append_assistant_message(
                                &conversation_id,
                                &assistant,
                                AssistantTurnMeta {
                                    model_id: Some(start.model_id.clone()),
                                    duration_ms,
                                    input_tokens,
                                    output_tokens,
                                    thinking: thinking_meta,
                                    thinking_duration_ms,
                                },
                            )
                            .map(|_| ())
                    });
                }
                let error_code = Some(error.code).or(save_error);
                record_chat_usage(
                    &start,
                    duration_ms,
                    input_tokens,
                    output_tokens,
                    cache_read_tokens,
                    error_code.as_deref(),
                );
                let _ = sink.add(ChatEventDto {
                    seq,
                    conversation_id,
                    delta: String::new(),
                    done: true,
                    error_code,
                    model_id: None,
                    duration_ms: None,
                    input_tokens: None,
                    output_tokens: None,
                    thinking_delta: None,
                    thinking_duration_ms,
                });
            }
        }
        forget_chat_cancel(&request_id);
    });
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
        std::env::set_var("POLYROUTE_MODELS_DEV_URL", "offline");
        CoreInitDto {
            client_contract_version: version.to_string(),
            app_version: "0.1.0".to_string(),
            platform: "windows".to_string(),
            locale: "zh-CN".to_string(),
            data_dir: std::env::temp_dir()
                .join(format!(
                    "polyroute-ffi-tests-{}-{:?}",
                    std::process::id(),
                    std::thread::current().id()
                ))
                .to_string_lossy()
                .into_owned(),
            master_key: vec![5u8; 32],
        }
    }

    #[test]
    fn disabled_model_cannot_be_selected_or_used_for_chat() {
        let mut runtime = CoreRuntime::default();
        let request = init(CONTRACT_VERSION);
        let data_dir = request.data_dir.clone();
        runtime.initialize(request).unwrap();
        let engine = runtime.engine_mut().unwrap();
        let provider = engine.storage.ensure_cursor_provider(1).unwrap();
        engine
            .storage
            .upsert_account(&provider.id, "test", "fake-access", "fake-refresh", 1)
            .unwrap();
        let model_id = "test-model".to_string();
        engine
            .storage
            .replace_models(
                &provider.id,
                &[ModelRecord {
                    provider_id: provider.id.clone(),
                    model_id: model_id.clone(),
                    display_name: "Test model".into(),
                    supports_thinking: false,
                    supports_images: false,
                    context_token_limit: None,
                    context_token_limit_max: None,
                    price_milli: None,
                    max_output_tokens: None,
                    reasoning_levels: None,
                    input_price_micros: None,
                    output_price_micros: None,
                    updated_at_ms: 1,
                    enabled: true,
                }],
                1,
            )
            .unwrap();
        engine.set_default_model(&provider.id, &model_id).unwrap();
        let models = engine
            .set_models_enabled(&provider.id, std::slice::from_ref(&model_id), false)
            .unwrap();
        assert_eq!(models[0].enabled, Some(false));
        assert!(engine.get_default_model().unwrap().is_none());
        assert_eq!(
            engine
                .set_default_model(&provider.id, &model_id)
                .unwrap_err()
                .code,
            codes::VALIDATION_INVALID_ARGUMENT
        );
        let start = engine.start_chat(None, &provider.id, &model_id, "Hello");
        assert_eq!(
            start.err().unwrap().code,
            codes::VALIDATION_INVALID_ARGUMENT
        );
        assert!(engine.list_conversations().unwrap().is_empty());

        let models = engine
            .set_models_enabled(&provider.id, std::slice::from_ref(&model_id), true)
            .unwrap();
        assert_eq!(models[0].enabled, Some(true));
        assert_eq!(
            engine
                .set_default_model(&provider.id, &model_id)
                .unwrap()
                .enabled,
            Some(true)
        );

        let disabled = engine.set_provider_enabled(&provider.id, false).unwrap();
        assert!(!disabled.enabled);
        assert!(engine.get_default_model().unwrap().is_none());
        assert_eq!(
            engine
                .set_default_model(&provider.id, &model_id)
                .unwrap_err()
                .code,
            codes::VALIDATION_INVALID_ARGUMENT
        );
        let start = engine.start_chat(None, &provider.id, &model_id, "Hello");
        assert_eq!(
            start.err().unwrap().code,
            codes::VALIDATION_INVALID_ARGUMENT
        );
        let enabled = engine.set_provider_enabled(&provider.id, true).unwrap();
        assert!(enabled.enabled);
        drop(runtime);
        std::fs::remove_dir_all(data_dir).unwrap();
    }

    #[test]
    fn api_key_accounts_can_be_added_and_deleted_but_not_all_removed() {
        let mut runtime = CoreRuntime::default();
        let request = init(CONTRACT_VERSION);
        let data_dir = request.data_dir.clone();
        runtime.initialize(request).unwrap();
        let engine = runtime.engine_mut().unwrap();
        let provider = engine
            .create_custom_provider(ProviderCreateDto {
                name: "Relay".to_string(),
                protocol: "openai_chat".to_string(),
                base_url: "https://relay.example.com/v1".to_string(),
                api_key: "first-key".to_string(),
                allow_insecure_http: false,
                model_ids: vec![],
                kind: String::new(),
            })
            .unwrap();
        let added = engine
            .create_api_key_account(&provider.id, "Backup", "second-key")
            .unwrap();
        assert_eq!(added.label, "Backup");
        assert!(added.secret_hint.is_some());
        assert!(!format!("{added:?}").contains("second-key"));
        let accounts = engine.list_accounts(Some(&provider.id)).unwrap();
        assert_eq!(accounts.len(), 2);
        assert!(engine.delete_account(&added.id).unwrap());
        let only = engine.list_accounts(Some(&provider.id)).unwrap();
        assert_eq!(only.len(), 1);
        let error = engine.delete_account(&only[0].id).unwrap_err();
        assert_eq!(error.code, codes::VALIDATION_INVALID_ARGUMENT);
        let missing = engine.delete_account("missing").unwrap_err();
        assert_eq!(missing.code, codes::ACCOUNT_NOT_FOUND);
        drop(runtime);
        std::fs::remove_dir_all(data_dir).unwrap();
    }

    #[test]
    fn chatgpt_preset_stores_kind_and_requires_an_api_key() {
        let mut runtime = CoreRuntime::default();
        let request = init(CONTRACT_VERSION);
        let data_dir = request.data_dir.clone();
        runtime.initialize(request).unwrap();
        let engine = runtime.engine_mut().unwrap();
        let missing_key = engine
            .create_custom_provider(ProviderCreateDto {
                name: "ChatGPT".to_string(),
                protocol: "openai_chat".to_string(),
                base_url: "https://api.openai.com/v1".to_string(),
                api_key: " ".to_string(),
                allow_insecure_http: false,
                model_ids: vec![],
                kind: "chatgpt".to_string(),
            })
            .unwrap_err();
        assert_eq!(missing_key.code, codes::VALIDATION_INVALID_ARGUMENT);
        let provider = engine
            .create_custom_provider(ProviderCreateDto {
                name: "ChatGPT".to_string(),
                protocol: "openai_chat".to_string(),
                base_url: "https://api.openai.com/v1".to_string(),
                api_key: "preset-key".to_string(),
                allow_insecure_http: false,
                model_ids: vec![],
                kind: "chatgpt".to_string(),
            })
            .unwrap();
        assert_eq!(provider.kind, "chatgpt");
        assert_eq!(
            provider.base_url.as_deref(),
            Some("https://api.openai.com/v1")
        );
        assert!(!format!("{provider:?}").contains("preset-key"));
        let updated = engine
            .update_custom_provider(ProviderUpdateDto {
                provider_id: provider.id.clone(),
                name: "ChatGPT".to_string(),
                protocol: "openai_responses".to_string(),
                base_url: "https://api.openai.com/v1".to_string(),
                api_key: String::new(),
                allow_insecure_http: false,
            })
            .unwrap();
        assert_eq!(updated.kind, "chatgpt");
        assert_eq!(updated.protocol.as_deref(), Some("openai_responses"));
        let rejected = engine
            .create_custom_provider(ProviderCreateDto {
                name: "Other".to_string(),
                protocol: "openai_chat".to_string(),
                base_url: "https://api.openai.com/v1".to_string(),
                api_key: "preset-key".to_string(),
                allow_insecure_http: false,
                model_ids: vec![],
                kind: "cursor".to_string(),
            })
            .unwrap_err();
        assert_eq!(rejected.code, codes::VALIDATION_INVALID_ARGUMENT);
        drop(runtime);
        std::fs::remove_dir_all(data_dir).unwrap();
    }

    #[test]
    fn manual_models_are_enriched_from_the_offline_seed() {
        let mut runtime = CoreRuntime::default();
        let request = init(CONTRACT_VERSION);
        let data_dir = request.data_dir.clone();
        runtime.initialize(request).unwrap();
        let engine = runtime.engine_mut().unwrap();
        let provider = engine
            .create_custom_provider(ProviderCreateDto {
                name: "ChatGPT".to_string(),
                protocol: "openai_chat".to_string(),
                base_url: "https://api.openai.com/v1".to_string(),
                api_key: "preset-key".to_string(),
                allow_insecure_http: false,
                model_ids: vec!["gpt-4o".to_string()],
                kind: "chatgpt".to_string(),
            })
            .unwrap();
        let models = engine.list_models(&provider.id).unwrap();
        let model = models
            .iter()
            .find(|item| item.model_id == "gpt-4o")
            .unwrap();
        assert_eq!(model.display_name, "GPT-4o");
        assert_eq!(model.context_token_limit, Some(128000));
        assert_eq!(model.max_output_tokens, Some(16384));
        assert_eq!(model.input_price_micros, Some(2_500_000));
        assert_eq!(model.output_price_micros, Some(10_000_000));
        assert!(model.supports_images);
        assert_eq!(model.price_milli, None);
        drop(runtime);
        std::fs::remove_dir_all(data_dir).unwrap();
    }

    #[test]
    fn api_key_presets_validate_kind_and_key_requirements() {
        let mut runtime = CoreRuntime::default();
        let request = init(CONTRACT_VERSION);
        let data_dir = request.data_dir.clone();
        runtime.initialize(request).unwrap();
        let engine = runtime.engine_mut().unwrap();

        for kind in ["anthropic", "gemini", "deepseek", "openrouter"] {
            let missing_key = engine
                .create_custom_provider(ProviderCreateDto {
                    name: kind.to_string(),
                    protocol: "openai_chat".to_string(),
                    base_url: "https://example.com/v1".to_string(),
                    api_key: String::new(),
                    allow_insecure_http: false,
                    model_ids: vec![],
                    kind: kind.to_string(),
                })
                .unwrap_err();
            assert_eq!(missing_key.code, codes::VALIDATION_INVALID_ARGUMENT);
        }

        let anthropic = engine
            .create_custom_provider(ProviderCreateDto {
                name: "Anthropic".to_string(),
                protocol: "anthropic_messages".to_string(),
                base_url: "https://api.anthropic.com".to_string(),
                api_key: "preset-key".to_string(),
                allow_insecure_http: false,
                model_ids: vec![],
                kind: "anthropic".to_string(),
            })
            .unwrap();
        assert_eq!(anthropic.kind, "anthropic");
        let updated = engine
            .update_custom_provider(ProviderUpdateDto {
                provider_id: anthropic.id.clone(),
                name: "Anthropic".to_string(),
                protocol: "anthropic_messages".to_string(),
                base_url: "https://api.anthropic.com".to_string(),
                api_key: String::new(),
                allow_insecure_http: false,
            })
            .unwrap();
        assert_eq!(updated.kind, "anthropic");

        for (kind, base_url) in [
            ("ollama", "http://localhost:11434/v1"),
            ("lmstudio", "http://localhost:1234/v1"),
        ] {
            let provider = engine
                .create_custom_provider(ProviderCreateDto {
                    name: kind.to_string(),
                    protocol: "openai_chat".to_string(),
                    base_url: base_url.to_string(),
                    api_key: String::new(),
                    allow_insecure_http: true,
                    model_ids: vec![],
                    kind: kind.to_string(),
                })
                .unwrap();
            assert_eq!(provider.kind, kind);
            assert_eq!(provider.base_url.as_deref(), Some(base_url));
        }
        drop(runtime);
        std::fs::remove_dir_all(data_dir).unwrap();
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

        let newer_client = runtime.initialize(init("1.17.0")).unwrap_err();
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
    fn chat_cancel_stops_a_registered_request_and_ignores_unknown_ids() {
        assert!(!chat_cancel(String::new()));
        assert!(!chat_cancel("missing-chat-request".to_string()));
        let cancel = ChatCancel::new();
        chat_cancels()
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner())
            .insert("live-chat-request".to_string(), cancel.clone());
        assert!(chat_cancel("live-chat-request".to_string()));
        assert!(cancel.is_cancelled());
        forget_chat_cancel("live-chat-request");
        assert!(!chat_cancel("live-chat-request".to_string()));
    }

    #[test]
    fn cost_stays_unknown_without_both_prices() {
        assert_eq!(
            estimate_cost_micros(
                Some(1_000_000),
                Some(500_000),
                Some(2_000_000),
                Some(4_000_000)
            ),
            Some(4_000_000)
        );
        assert_eq!(
            estimate_cost_micros(Some(1_000_000), Some(500_000), Some(2_000_000), None),
            None
        );
        assert_eq!(
            estimate_cost_micros(None, Some(500_000), Some(2_000_000), Some(4_000_000)),
            None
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
