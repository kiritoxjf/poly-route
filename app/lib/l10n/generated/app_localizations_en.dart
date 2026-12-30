// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'PolyRoute';

  @override
  String get m1SkeletonTitle => 'M1 skeleton';

  @override
  String get m1SkeletonSubtitle => 'Flutter shell + Rust Core streaming probe';

  @override
  String get handshakeSectionTitle => 'Core handshake';

  @override
  String get handshakeContractLabel => 'Contract';

  @override
  String get handshakeCoreLabel => 'Core';

  @override
  String get handshakeSchemaLabel => 'Schema';

  @override
  String get handshakeCapabilitiesLabel => 'Capabilities';

  @override
  String get echoSectionTitle => 'Streaming echo';

  @override
  String get echoInputLabel => 'Text to echo';

  @override
  String get echoInputHint => 'Type a message to test the Rust stream';

  @override
  String get echoSendButton => 'Send echo';

  @override
  String get echoStopButton => 'Stop';

  @override
  String get echoEmptyState =>
      'Enter text and send it to watch chunks arrive from Rust Core.';

  @override
  String get echoStatusIdle => 'Ready';

  @override
  String get echoStatusStreaming => 'Streaming…';

  @override
  String get echoStatusDone => 'Stream complete';

  @override
  String get echoStatusStopped => 'Stopped';

  @override
  String get echoStatusError => 'Stream interrupted';

  @override
  String echoChunkCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chunks',
      one: '1 chunk',
      zero: 'No chunks',
    );
    return '$_temp0';
  }

  @override
  String get tabChat => 'Chat';

  @override
  String get tabRouting => 'Routing';

  @override
  String get tabProviders => 'Providers';

  @override
  String get tabUsage => 'Usage';

  @override
  String get tabSettings => 'Settings';

  @override
  String get chatTitle => 'Chat';

  @override
  String get chatEmptyTitle => 'Start your first conversation';

  @override
  String get chatEmptyMessage =>
      'Choose a default model to chat here. History is saved automatically.';

  @override
  String get chatComposerHint => 'Type a message…';

  @override
  String get chatSendButton => 'Send message';

  @override
  String get chatSendComingSoon =>
      'Chat sending is not available in this milestone';

  @override
  String get routingTitle => 'Routing';

  @override
  String get routingEmptyTitle => 'No routing groups yet';

  @override
  String get routingEmptyMessage =>
      'Group providers, set fallback order and quotas. Routing groups decide which provider serves each request.';

  @override
  String get routingCreateAction => 'Create routing group';

  @override
  String get routingComingSoon =>
      'Routing group editing is not available in this milestone';

  @override
  String get providersTitle => 'Providers';

  @override
  String get providersEmptyTitle => 'No providers connected';

  @override
  String get providersEmptyMessage =>
      'Use Add provider in the top-right corner to connect one.';

  @override
  String get providersAddAction => 'Add provider';

  @override
  String get providersQuickAddTitle => 'Add provider';

  @override
  String get providersCustomAddAction => 'Custom provider';

  @override
  String get providersQuickAddMessage =>
      'Subscription accounts and API-key providers are added separately.';

  @override
  String get providersQuickAddSubscription => 'Subscription';

  @override
  String get providersQuickAddApi => 'API';

  @override
  String get providersChatGptName => 'ChatGPT';

  @override
  String get providersChatGptApiKeyHint =>
      'Uses an OpenAI API key, not a ChatGPT subscription sign-in';

  @override
  String providersPresetApiKeyRequired(String name) {
    return 'Enter an API key for $name.';
  }

  @override
  String get providersPresetApiKeyHint => 'This provider requires an API key';

  @override
  String get providersCustomTitle => 'Custom provider';

  @override
  String get providersCustomName => 'Name';

  @override
  String get providersCustomProtocol => 'Protocol';

  @override
  String get providersProtocolOpenAiChat => 'OpenAI Chat';

  @override
  String get providersProtocolOpenAiResponses => 'OpenAI Responses';

  @override
  String get providersProtocolAnthropic => 'Anthropic Messages';

  @override
  String get providersProtocolGemini => 'Gemini';

  @override
  String get providersCustomBaseUrl => 'Base URL';

  @override
  String get providersCustomApiKey => 'API key';

  @override
  String get providersCustomApiKeyHint =>
      'Leave empty if the endpoint does not need a key';

  @override
  String get providersCustomShowKey => 'Show';

  @override
  String get providersCustomHideKey => 'Hide';

  @override
  String get providersCustomModels => 'Model IDs';

  @override
  String get providersCustomModelsHint => 'Separate ids with commas';

  @override
  String get providersCustomFetchedModels => 'Available models';

  @override
  String get providersCustomSelectAllModels => 'Select all';

  @override
  String get providersCustomClearModels => 'Clear';

  @override
  String get providersCustomSearchModels => 'Search models';

  @override
  String get providersCustomNoMatchingModels => 'No matching models';

  @override
  String get providersCustomFetch => 'Fetch models';

  @override
  String get providersCustomTest => 'Test model';

  @override
  String get providersCustomSave => 'Add';

  @override
  String get providersCustomSaveManual => 'Save with these models';

  @override
  String get providersCustomFetchFailed =>
      'Could not fetch models. The provider is saved; you can retry or keep the model IDs you entered.';

  @override
  String providersCustomTestOk(int duration) {
    return 'The model responded in $duration ms.';
  }

  @override
  String get providersCleartextTitle => 'Allow cleartext HTTP?';

  @override
  String get providersCleartextBody =>
      'This address uses HTTP on a local network. Traffic, including the API key, is not encrypted.';

  @override
  String get providersCleartextContinue => 'Allow HTTP';

  @override
  String providersCustomProtocolLabel(String protocol) {
    return '$protocol';
  }

  @override
  String get providersComingSoon =>
      'Provider setup is not available in this milestone';

  @override
  String get usageTitle => 'Usage';

  @override
  String get usageEmptyTitle => 'No usage recorded';

  @override
  String get usageEmptyMessage =>
      'Token counts, cost and request history will appear here after the first request completes.';

  @override
  String get usageRefreshAction => 'Refresh usage';

  @override
  String get usageComingSoon => 'Usage sync is not available in this milestone';

  @override
  String get usageRangeToday => 'Today';

  @override
  String get usageRange7d => '7 days';

  @override
  String get usageRange30d => '30 days';

  @override
  String get usageRequests => 'Requests';

  @override
  String get usageSuccessRate => 'Success';

  @override
  String get usageInputTokens => 'Input';

  @override
  String get usageOutputTokens => 'Output';

  @override
  String get usageCost => 'Cost';

  @override
  String get usageUnknownCost => 'Price unknown';

  @override
  String get usageCostEstimate => 'Catalog estimate';

  @override
  String get usageRecent => 'Recent requests';

  @override
  String get usageStatusOk => 'OK';

  @override
  String get usageStatusError => 'Error';

  @override
  String get usageStatusCancelled => 'Stopped';

  @override
  String get usageUnknownValue => '—';

  @override
  String get usageLoadFailed => 'Usage could not be loaded. Try again.';

  @override
  String usageTokenCount(int count) {
    return '$count';
  }

  @override
  String usageCostAmount(String amount) {
    return '\$$amount';
  }

  @override
  String usageSuccessPercent(int percent) {
    return '$percent%';
  }

  @override
  String get usageCacheReads => 'Cache reads';

  @override
  String get usageTrend => 'Daily tokens';

  @override
  String usageTrendSummary(int days, int tokens) {
    return '$days days, $tokens tokens';
  }

  @override
  String get usageShowTable => 'Show table';

  @override
  String get usageShowChart => 'Show chart';

  @override
  String get usageBreakdown => 'Breakdown';

  @override
  String get usageGroupProvider => 'Provider';

  @override
  String get usageGroupModel => 'Model';

  @override
  String get usageGroupAccount => 'Account';

  @override
  String get usageOther => 'Other';

  @override
  String get usageUnknownAccount => 'Unknown account';

  @override
  String get settingsTitle => 'Settings';

  @override
  String get settingsSectionModelsAgents => 'Models & agents';

  @override
  String get settingsDefaultModel => 'Default model';

  @override
  String get settingsDefaultModelSubtitle =>
      'Choose the model used by new chats';

  @override
  String get settingsAgents => 'Agents';

  @override
  String get settingsAgentsSubtitle => 'Configure agent loop and tools';

  @override
  String get settingsSectionIntegrations => 'Integrations';

  @override
  String get settingsMcpServers => 'MCP servers';

  @override
  String get settingsMcpServersSubtitle => 'Manage HTTP/SSE tool servers';

  @override
  String get settingsNetwork => 'Network & proxy';

  @override
  String get settingsNetworkSubtitle => 'Proxy, TLS and local network access';

  @override
  String get settingsSectionData => 'Data & privacy';

  @override
  String get settingsPrivacy => 'Privacy & security';

  @override
  String get settingsPrivacySubtitle =>
      'Secret vault, masking rules and app lock';

  @override
  String get settingsBackup => 'Backup & sync';

  @override
  String get settingsBackupSubtitle =>
      'Encrypted backups and sync destinations';

  @override
  String get settingsSectionApp => 'App';

  @override
  String get settingsAppearance => 'Appearance';

  @override
  String get settingsAppearanceSubtitle => 'Theme, density and text size';

  @override
  String get settingsDiagnostics => 'Core diagnostics';

  @override
  String get settingsDiagnosticsSubtitle => 'Handshake and streaming echo (M1)';

  @override
  String get settingsAbout => 'About';

  @override
  String get settingsAboutSubtitle => 'Version, licenses and project info';

  @override
  String get settingsItemComingSoon =>
      'This setting is not available in this milestone';

  @override
  String get aboutTitle => 'About PolyRoute';

  @override
  String get aboutDescription =>
      'An on-device AI routing workspace built with Flutter and Rust.';

  @override
  String get aboutVersionLabel => 'Version';

  @override
  String get aboutLicenseLabel => 'License';

  @override
  String get aboutLicenseValue => 'Apache License 2.0';

  @override
  String get aboutFontsNotice =>
      'Fonts: Inter and JetBrains Mono (SIL Open Font License 1.1)';

  @override
  String get aboutOpenSourceLicensesAction => 'Open-source licenses';

  @override
  String get aboutOpenSourceLicensesSubtitle =>
      'Licenses for Flutter, Rust crates and packages used by PolyRoute';

  @override
  String get startupBlockedTitle => 'PolyRoute can\'t start';

  @override
  String get errorValidationInvalidArgument =>
      'Some input is invalid. Check the values and try again.';

  @override
  String get errorCoreContractIncompatible =>
      'This app and core build are incompatible. Update PolyRoute and try again.';

  @override
  String get errorCoreNotInitialized =>
      'Core is not initialized yet. Restart the app and try again.';

  @override
  String get errorCoreAlreadyInitialized =>
      'Core is already initialized with different settings.';

  @override
  String get errorInternalUnexpected =>
      'PolyRoute hit an unexpected error. Restart the app and try again.';

  @override
  String get errorUnknown => 'Something went wrong. Try again.';

  @override
  String get errorAuthPending => 'Waiting for browser authorization.';

  @override
  String get errorAuthFailed => 'Authorization failed. Start sign-in again.';

  @override
  String get errorAuthReauthRequired =>
      'The subscription sign-in expired. Sign in again.';

  @override
  String get errorAuthSessionNotFound =>
      'The authorization session is no longer available.';

  @override
  String get errorQuotaExceeded => 'The subscription usage limit was reached.';

  @override
  String get errorPermissionUpstreamDenied =>
      'Your region, plan, or model permissions do not allow this request.';

  @override
  String get errorNetworkUnreachable => 'Could not reach the service.';

  @override
  String get errorTimeoutDeadlineExceeded => 'The request timed out.';

  @override
  String get errorUpstreamUnavailable =>
      'The upstream service is temporarily unavailable.';

  @override
  String get errorUpstreamClientOutdated =>
      'This provider requires a newer client version. Update PolyRoute and try again.';

  @override
  String get errorUpstreamProtocolError =>
      'The upstream response could not be understood.';

  @override
  String get errorProviderAuthInvalid =>
      'The API key was rejected. Check the key and try again.';

  @override
  String get errorProviderRateLimited =>
      'The provider rate-limited this request. Wait and try again.';

  @override
  String get errorProviderNotFound => 'The provider was not found.';

  @override
  String get errorAccountNotFound => 'The account was not found.';

  @override
  String get errorStorageFailed => 'Local storage failed.';

  @override
  String get errorCoreStorageMigrationFailed =>
      'The local database could not be migrated.';

  @override
  String get errorCryptoVaultUnavailable =>
      'The credential vault is unavailable.';

  @override
  String get providersCursorName => 'Cursor';

  @override
  String get providersCursorSubtitle =>
      'Experimental subscription adapter (unofficial)';

  @override
  String get providersExperimentalTitle => 'Experimental adapter';

  @override
  String get providersExperimentalBody =>
      'Cursor support uses unofficial sign-in and API behavior. It may stop working or conflict with Cursor terms. Continue only if you understand the risk.';

  @override
  String get providersExperimentalContinue => 'Continue';

  @override
  String get providersCancel => 'Cancel';

  @override
  String get providersAuthWaitingTitle => 'Waiting for browser sign-in';

  @override
  String get providersAuthWaitingBody =>
      'Finish signing in to Cursor in your browser. Keep this screen open.';

  @override
  String get providersAuthOpenAgain => 'Open browser again';

  @override
  String get providersAuthPolling => 'Waiting for authorization…';

  @override
  String get providersAddCursor => 'Connect Cursor subscription';

  @override
  String get providersConnected => 'Connected';

  @override
  String get providersEdit => 'Edit provider';

  @override
  String providersAccountCount(Object count) {
    return '$count accounts';
  }

  @override
  String providersKeyCount(Object count) {
    return '$count keys';
  }

  @override
  String get providersSecretConfigured => 'Key configured';

  @override
  String get providersFetchModels => 'Fetch models';

  @override
  String get providersRefreshModels => 'Refresh models';

  @override
  String get providersFetchingModels => 'Fetching models…';

  @override
  String providersModelsTitle(Object count) {
    return 'Models ($count)';
  }

  @override
  String providersEnabledModelCount(Object count) {
    return '$count models';
  }

  @override
  String get providersModelsEmpty => 'No models cached yet';

  @override
  String get providersModelsError => 'Could not fetch models';

  @override
  String get providersRetry => 'Retry';

  @override
  String get providersSubscriptionTag => 'Subscription';

  @override
  String get providersSubscriptionAccount => 'Subscription account';

  @override
  String providersSubscriptionSummary(String account, int count) {
    return '$account·$count models';
  }

  @override
  String get providersEnable => 'Enable provider';

  @override
  String get providersEnableModel => 'Enable model';

  @override
  String get providersCursorAccountLabel => 'Cursor subscription';

  @override
  String get providersModelAvailabilityHint =>
      'Enabled models are available in Chat. Changes apply to all listed variants of a model.';

  @override
  String get providersAccountsTitle => 'Accounts';

  @override
  String get providersAddAccount => 'Add account';

  @override
  String get providersAddAccountLabel => 'Account name';

  @override
  String get providersAddAccountKey => 'API Key';

  @override
  String get providersAddAccountConfirm => 'Add';

  @override
  String get providersAddAccountMissing => 'Enter an account name and API key.';

  @override
  String get providersDeleteAccountTitle => 'Delete account';

  @override
  String providersDeleteAccountBody(String label) {
    return 'Delete account \"$label\"? Its saved key will also be removed.';
  }

  @override
  String get providersDelete => 'Delete';

  @override
  String get providersConfigTitle => 'Provider configuration';

  @override
  String get providersSaved => 'Saved';

  @override
  String get providersPlanUsageTitle => 'Plan usage';

  @override
  String get providersPlanUsageUnavailable =>
      'Plan usage is unavailable right now';

  @override
  String providersPlanUsagePercent(int percent) {
    return '$percent% used';
  }

  @override
  String providersPlanUsageAmounts(
    String spent,
    String limit,
    String remaining,
  ) {
    return 'Used $spent · Limit $limit · Left $remaining';
  }

  @override
  String providersPlanUsageResets(String date) {
    return 'Resets $date';
  }

  @override
  String providersModelPriceTag(String multiplier) {
    return '${multiplier}x';
  }

  @override
  String providersModelTokenPrice(String input, String output) {
    return '\$$input / \$$output';
  }

  @override
  String providersModelMaxOutput(String limit) {
    return 'out $limit';
  }

  @override
  String get chatSelectDefaultModel => 'Select default model';

  @override
  String get chatGoProviders => 'Go to Providers';

  @override
  String get chatNoDefaultModelTitle => 'No default model selected';

  @override
  String get chatNoDefaultModelMessage =>
      'Choose a model from the list below to start chatting.';

  @override
  String get chatNoEnabledModelsTitle => 'No models available';

  @override
  String get chatNoEnabledModelsMessage =>
      'Connect an account, fetch its models, and enable at least one on the Providers page.';

  @override
  String get chatModelSelectorLabel => 'Model';

  @override
  String chatModelWithProvider(String model, String provider) {
    return '$model·$provider';
  }

  @override
  String get chatPlaceholderModel => 'No model selected';

  @override
  String get chatSending => 'Generating…';

  @override
  String get chatStopButton => 'Stop generating';

  @override
  String get chatStopped => 'Stopped';

  @override
  String get errorChatCancelled => 'Generation was stopped.';

  @override
  String get chatAssistantRole => 'Assistant';

  @override
  String get chatYouRole => 'You';

  @override
  String chatSentYesterday(String time) {
    return 'Yesterday $time';
  }

  @override
  String get chatDefaultBadge => 'Default';

  @override
  String get chatModelSetDefault => 'Set as default model';

  @override
  String get chatThinkingSelectorLabel => 'Thinking';

  @override
  String get chatThinkingDefault => 'Default';

  @override
  String get chatThinkingNone => 'None';

  @override
  String get chatThinkingMinimal => 'Minimal';

  @override
  String get chatThinkingLow => 'Low';

  @override
  String get chatThinkingMedium => 'Medium';

  @override
  String get chatThinkingHigh => 'High';

  @override
  String get chatThinkingXhigh => 'Extra High';

  @override
  String get chatThinkingMax => 'Max';

  @override
  String get chatCodeBlockLabel => 'Code';

  @override
  String get chatCopyCode => 'Copy code';

  @override
  String get chatCodeCopied => 'Copied';

  @override
  String chatTurnDuration(String seconds) {
    return '${seconds}s';
  }

  @override
  String chatTurnTokens(int input, int output) {
    return '$input in · $output out';
  }

  @override
  String chatTurnInputTokens(int input) {
    return '$input in';
  }

  @override
  String chatTurnOutputTokens(int output) {
    return '$output out';
  }

  @override
  String get chatReasoning => 'Reasoning';

  @override
  String chatReasoningDuration(String seconds) {
    return 'Reasoning · ${seconds}s';
  }

  @override
  String get chatReasoningExpand => 'Show reasoning';

  @override
  String get chatReasoningCollapse => 'Hide reasoning';
}
