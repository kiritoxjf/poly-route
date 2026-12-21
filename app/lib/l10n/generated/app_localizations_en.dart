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
  String get chatEmptyTitle => 'No conversations yet';

  @override
  String get chatEmptyMessage =>
      'Start a chat after adding a provider and route. Your conversations will appear here.';

  @override
  String get chatNewAction => 'New chat';

  @override
  String get chatComposerHint =>
      'Message input will be available with Chat in M2';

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
      'Add an API provider or connect a remote Magpie instance to start routing requests.';

  @override
  String get providersAddAction => 'Add provider';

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
}
