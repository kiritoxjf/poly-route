import 'package:flutter/foundation.dart';

/// FFI contract version shipped by this Flutter build.
///
/// Must be compatible with the Rust Core `CONTRACT_VERSION`: equal major and
/// client minor not newer than Core minor.
const String kCoreContractVersion = '1.16.0';

/// App version shown in About and sent during Core initialization.
const String kAppVersion = '0.1.0';

/// Parameters sent to `core_initialize`; see docs/spec/ffi-contract.md §3.
@immutable
class CoreInitRequest {
  const CoreInitRequest({
    required this.clientContractVersion,
    required this.appVersion,
    required this.platform,
    required this.locale,
    required this.dataDir,
    required this.masterKey,
  });

  final String clientContractVersion;
  final String appVersion;
  final String platform;
  final String locale;
  final String dataDir;

  /// 32-byte vault master key from platform secure storage. Write-only.
  final List<int> masterKey;

  @override
  String toString() =>
      'CoreInitRequest($clientContractVersion, $appVersion, $platform, '
      '$locale, dataDir: $dataDir, masterKey: <redacted>)';
}

/// Handshake values exposed to the UI layer.
@immutable
class HandshakeView {
  const HandshakeView({
    required this.contractVersion,
    required this.coreVersion,
    required this.schemaVersion,
    required this.capabilities,
    required this.initializedAtMs,
  });

  final String contractVersion;
  final String coreVersion;
  final int schemaVersion;
  final List<String> capabilities;
  final int initializedAtMs;
}

/// Lifecycle signal forwarded to Core by the Flutter shell.
enum CoreLifecycleState { foreground, background, backgroundExpiring }

/// Acknowledgement from `core_set_lifecycle`.
@immutable
class LifecycleAckView {
  const LifecycleAckView({required this.state, required this.accepted});

  final CoreLifecycleState state;
  final bool accepted;
}

/// Result of `auth_start`; the authorize URL must open in the system browser.
@immutable
class AuthStartView {
  const AuthStartView({
    required this.authId,
    required this.authorizeUrl,
    required this.expiresAtMs,
    required this.pollIntervalMs,
  });

  final String authId;
  final String authorizeUrl;
  final int expiresAtMs;
  final int pollIntervalMs;
}

@immutable
class ProviderView {
  const ProviderView({
    required this.id,
    required this.kind,
    required this.name,
    this.protocol,
    this.baseUrl,
    required this.hasAccount,
    required this.accountStatus,
    required this.modelCount,
    this.enabled = true,
    this.planName,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  final String id;
  final String kind;
  final String name;
  final String? protocol;
  final String? baseUrl;
  final bool hasAccount;
  final String? accountStatus;
  final int modelCount;
  final bool enabled;
  final String? planName;
  final int createdAtMs;
  final int updatedAtMs;
}

/// Current subscription-period usage. Money fields are USD cents.
/// Missing values stay null instead of being shown as zero.
@immutable
class PlanUsageView {
  const PlanUsageView({
    this.spendCents,
    this.limitCents,
    this.remainingCents,
    this.totalPercent,
    this.autoPercent,
    this.apiPercent,
    this.cycleEndMs,
  });

  final int? spendCents;
  final int? limitCents;
  final int? remainingCents;
  final double? totalPercent;
  final double? autoPercent;
  final double? apiPercent;
  final int? cycleEndMs;
}

@immutable
class AccountView {
  const AccountView({
    required this.id,
    required this.providerId,
    required this.label,
    required this.status,
    required this.hasSecret,
    this.secretHint,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  final String id;
  final String providerId;
  final String label;
  final String status;
  final bool hasSecret;
  final String? secretHint;
  final int createdAtMs;
  final int updatedAtMs;
}

@immutable
class ModelView {
  const ModelView({
    required this.providerId,
    required this.modelId,
    required this.displayName,
    required this.supportsThinking,
    required this.supportsImages,
    required this.updatedAtMs,
    this.enabled = true,
    this.contextTokenLimit,
    this.contextTokenLimitMax,
    this.priceMilli,
    this.maxOutputTokens,
    this.reasoningLevels,
    this.inputPriceMicros,
    this.outputPriceMicros,
  });

  final String providerId;
  final String modelId;
  final String displayName;
  final bool supportsThinking;
  final bool supportsImages;
  final int updatedAtMs;
  final bool enabled;
  final int? contextTokenLimit;
  final int? contextTokenLimitMax;
  final int? priceMilli;
  final int? maxOutputTokens;
  final String? reasoningLevels;
  final int? inputPriceMicros;
  final int? outputPriceMicros;
}

/// Persisted conversation summary.
class ConversationView {
  const ConversationView({
    required this.id,
    required this.title,
    required this.providerId,
    required this.modelId,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  final String id;
  final String title;
  final String providerId;
  final String modelId;
  final int createdAtMs;
  final int updatedAtMs;
}

/// Persisted chat message.
class ChatMessageView {
  const ChatMessageView({
    required this.seq,
    required this.conversationId,
    required this.role,
    required this.content,
    required this.createdAtMs,
    this.modelId,
    this.durationMs,
    this.inputTokens,
    this.outputTokens,
    this.thinking,
    this.thinkingDurationMs,
  });

  final int seq;
  final String conversationId;
  final String role;
  final String content;
  final int createdAtMs;
  final String? modelId;
  final int? durationMs;
  final int? inputTokens;
  final int? outputTokens;
  final String? thinking;
  final int? thinkingDurationMs;
}

/// Event from a chat stream; `done` is always the terminal event.
class ChatEventView {
  const ChatEventView({
    required this.seq,
    required this.conversationId,
    required this.delta,
    required this.done,
    this.errorCode,
    this.modelId,
    this.durationMs,
    this.inputTokens,
    this.outputTokens,
    this.thinkingDelta,
    this.thinkingDurationMs,
  });

  final int seq;
  final String conversationId;
  final String delta;
  final bool done;
  final String? errorCode;
  final String? modelId;
  final int? durationMs;
  final int? inputTokens;
  final int? outputTokens;
  final String? thinkingDelta;
  final int? thinkingDurationMs;
}

/// One finished chat turn in the usage ledger. Message text is not included.
@immutable
class UsageRecordView {
  const UsageRecordView({
    required this.id,
    required this.conversationId,
    required this.providerId,
    required this.providerName,
    this.accountId,
    required this.modelId,
    required this.createdAtMs,
    this.durationMs,
    this.inputTokens,
    this.outputTokens,
    this.cacheReadTokens,
    this.costMicros,
    required this.status,
    this.errorCode,
  });

  final String id;
  final String conversationId;
  final String providerId;
  final String providerName;
  final String? accountId;
  final String modelId;
  final int createdAtMs;
  final int? durationMs;
  final int? inputTokens;
  final int? outputTokens;
  final int? cacheReadTokens;
  final int? costMicros;
  final String status;
  final String? errorCode;
}

/// Totals for one usage range.
@immutable
class UsageSummaryView {
  const UsageSummaryView({
    required this.requestCount,
    required this.successCount,
    this.inputTokens,
    this.outputTokens,
    this.cacheReadTokens,
    this.costMicros,
    required this.unknownCostCount,
  });

  final int requestCount;
  final int successCount;
  final int? inputTokens;
  final int? outputTokens;
  final int? cacheReadTokens;
  final int? costMicros;
  final int unknownCostCount;
}

/// One local day of usage. `dayStartMs` is local midnight as UTC milliseconds.
@immutable
class UsageDayView {
  const UsageDayView({
    required this.dayStartMs,
    required this.requestCount,
    this.inputTokens,
    this.outputTokens,
    this.cacheReadTokens,
    this.costMicros,
  });

  final int dayStartMs;
  final int requestCount;
  final int? inputTokens;
  final int? outputTokens;
  final int? cacheReadTokens;
  final int? costMicros;
}

/// Usage grouped by provider, model, or account.
@immutable
class UsageBreakdownView {
  const UsageBreakdownView({
    required this.key,
    required this.label,
    required this.requestCount,
    this.inputTokens,
    this.outputTokens,
    this.cacheReadTokens,
    this.costMicros,
  });

  final String key;
  final String label;
  final int requestCount;
  final int? inputTokens;
  final int? outputTokens;
  final int? cacheReadTokens;
  final int? costMicros;
}

/// One event from the M1 development echo stream.
@immutable
class EchoEventView {
  const EchoEventView({
    required this.seq,
    required this.delta,
    required this.done,
  });

  final int seq;
  final String delta;
  final bool done;
}

/// Coarse error categories from docs/spec/error-model.md §3.
enum CoreErrorCategory {
  validation,
  auth,
  permission,
  notFound,
  conflict,
  rateLimit,
  quota,
  network,
  timeout,
  cancelled,
  upstream,
  routing,
  agent,
  tool,
  mcp,
  stream,
  storage,
  crypto,
  backup,
  sync,
  core,
  internal,
  unknown,
}

/// Structured follow-up action kinds from error-model.md §4.
enum CoreSuggestedActionKind {
  retry,
  reauth,
  openSettings,
  editProvider,
  editRouting,
  switchModel,
  wait,
  updateApp,
  compactContext,
  unknown,
}

/// Settings destinations referenced by `open_settings` actions.
enum CoreSettingsSection {
  network,
  providers,
  mcp,
  usage,
  privacy,
  appearance,
  backup,
  about,
  unknown,
}

/// Whitelisted context keys from error-model.md §5.
enum CoreDetailKey {
  contractExpected,
  contractActual,
  schemaVersion,
  resetAtMs,
  limit,
  actual,
}

@immutable
class CoreActionTargetView {
  const CoreActionTargetView({this.settingsSection});

  final CoreSettingsSection? settingsSection;
}

@immutable
class CoreSuggestedActionView {
  const CoreSuggestedActionView({required this.kind, this.target});

  final CoreSuggestedActionKind kind;
  final CoreActionTargetView? target;
}

@immutable
class CoreFieldErrorView {
  const CoreFieldErrorView({
    required this.field,
    required this.code,
    required this.message,
  });

  final String field;
  final String code;
  final String message;
}

@immutable
class CoreErrorDetailsView {
  const CoreErrorDetailsView({
    this.fieldErrors = const [],
    this.context = const {},
  });

  final List<CoreFieldErrorView> fieldErrors;
  final Map<CoreDetailKey, String> context;
}

/// Typed Dart error preserving the stable code, category, retryability,
/// suggested actions and sanitized details from `CoreErrorDto`.
@immutable
class CoreErrorView implements Exception {
  const CoreErrorView({
    required this.code,
    required this.category,
    required this.message,
    required this.retryable,
    this.retryAfterMs,
    this.suggestedActions = const [],
    this.details = const CoreErrorDetailsView(),
    required this.diagnosticId,
  });

  final String code;
  final CoreErrorCategory category;
  final String message;
  final bool retryable;
  final int? retryAfterMs;
  final List<CoreSuggestedActionView> suggestedActions;
  final CoreErrorDetailsView details;
  final String diagnosticId;

  bool get hasUpdateAppAction => suggestedActions.any(
    (action) => action.kind == CoreSuggestedActionKind.updateApp,
  );

  @override
  String toString() => 'CoreErrorView($code, $diagnosticId)';
}

/// Returns whether a client contract version is compatible with [coreVersion].
///
/// Major versions must match and the client minor must not exceed Core's minor.
/// Invalid semver strings are treated as incompatible.
bool isCoreContractCompatible(String clientVersion, String coreVersion) {
  final client = _parseContractVersion(clientVersion);
  final core = _parseContractVersion(coreVersion);
  if (client == null || core == null) return false;
  return client.major == core.major && client.minor <= core.minor;
}

({int major, int minor, int patch})? _parseContractVersion(String raw) {
  final match = RegExp(r'^(\d+)\.(\d+)\.(\d+)$').firstMatch(raw);
  if (match == null) return null;
  return (
    major: int.parse(match.group(1)!),
    minor: int.parse(match.group(2)!),
    patch: int.parse(match.group(3)!),
  );
}

/// Boundary between Flutter features and Rust Core.
///
/// Features depend on this interface so widget tests can replace the native
/// bridge with a deterministic fake.
abstract interface class CoreBridge {
  /// Initializes Core and returns the handshake. Must complete before
  /// [handshake] succeeds against the real bridge.
  Future<HandshakeView> initialize(CoreInitRequest request);

  /// Returns the stored handshake snapshot.
  HandshakeView handshake();

  /// Forwards a lifecycle state change to Core.
  LifecycleAckView setLifecycle(CoreLifecycleState state);

  /// Starts a browser sign-in flow for a subscription provider kind.
  Future<AuthStartView> authStart({required String providerKind});

  /// Polls a pending sign-in; throws `auth.pending` until it completes.
  Future<AccountView> authComplete({required String authId});

  /// Cancels a pending sign-in session.
  Future<void> authCancel({required String authId});

  /// Lists providers with account and model summaries.
  Future<List<ProviderView>> providerList();

  /// Enables or disables a provider.
  Future<ProviderView> providerSetEnabled({
    required String providerId,
    required bool enabled,
  });

  /// Refreshes a subscription plan label when the upstream call succeeds.
  Future<ProviderView> providerRefreshPlan({required String providerId});

  /// Reads current subscription usage for one account. Returns null when unavailable.
  Future<PlanUsageView?> accountPlanUsage({required String accountId});

  /// Creates an API-key provider. The key is write-only.
  ///
  /// `kind` is `custom` or a built-in API-key preset kind (for example
  /// `chatgpt`, `anthropic`, `gemini`, `ollama`).
  Future<ProviderView> providerCreate({
    required String name,
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
    required List<String> modelIds,
    String kind = 'custom',
  });

  /// Updates a custom provider. The API key is optional and write-only.
  Future<ProviderView> providerUpdate({
    required String providerId,
    required String name,
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
  });

  /// Lists models from an endpoint before the provider is saved.
  Future<List<ModelView>> providerProbeModels({
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
  });

  /// Sends one short request for a model id.
  Future<int> providerTestModel({
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
    required String modelId,
  });

  /// Adds model ids entered by hand.
  Future<List<ModelView>> providerAddModels({
    required String providerId,
    required List<String> modelIds,
  });

  /// Lists accounts, optionally filtered by provider.
  Future<List<AccountView>> accountList({String? providerId});

  /// Adds an API key account to a custom provider. The key is write-only.
  Future<AccountView> accountCreate({
    required String providerId,
    required String label,
    required String apiKey,
  });

  /// Deletes an account and its stored secret, keeping at least one account.
  Future<bool> accountDelete({required String accountId});

  /// Fetches and persists the provider's remote model catalog.
  Future<List<ModelView>> providerFetchModels({required String providerId});

  /// Lists cached models for a provider.
  Future<List<ModelView>> modelList({required String providerId});

  /// Updates availability atomically and returns the provider's current catalog.
  Future<List<ModelView>> modelsSetEnabled({
    required String providerId,
    required List<String> modelIds,
    required bool enabled,
  });

  /// Returns the persisted default model, if any.
  Future<ModelView?> defaultModelGet();

  /// Persists the default model for new conversations.
  Future<ModelView> defaultModelSet({
    required String providerId,
    required String modelId,
  });

  /// Lists conversations ordered by most recent activity.
  Future<List<ConversationView>> chatConversationList();

  /// Lists persisted messages in a conversation.
  Future<List<ChatMessageView>> chatMessageList({
    required String conversationId,
  });

  /// Streams one chat turn, emitting deltas and a terminal event.
  Stream<ChatEventView> chatStream({
    String? conversationId,
    required String providerId,
    required String modelId,
    required String text,
    String? requestId,
  });

  /// Stops the in-flight chat turn. Returns false when the id is unknown or finished.
  bool chatCancel({required String requestId});

  /// Summarizes finished chat turns in the inclusive millisecond range.
  Future<UsageSummaryView> usageSummary({
    required int fromMs,
    required int toMs,
  });

  /// Lists finished chat turns, newest first.
  Future<List<UsageRecordView>> usageRecordList({
    required int fromMs,
    required int toMs,
    required int limit,
    required int offset,
  });

  /// Groups usage by local calendar day. Days with no rows are omitted.
  Future<List<UsageDayView>> usageDaily({
    required int fromMs,
    required int toMs,
    required int tzOffsetMs,
  });

  /// Groups usage by `provider`, `model`, or `account`.
  Future<List<UsageBreakdownView>> usageBreakdown({
    required int fromMs,
    required int toMs,
    required String group,
  });

  /// Development echo stream used by the M1 diagnostics page.
  Stream<EchoEventView> echoStream({
    required String text,
    required int chunkSize,
    required int delayMs,
  });
}
