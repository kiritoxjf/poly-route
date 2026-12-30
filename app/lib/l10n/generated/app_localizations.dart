import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('zh'),
  ];

  /// Application name.
  ///
  /// In en, this message translates to:
  /// **'PolyRoute'**
  String get appTitle;

  /// Title of the temporary M1 scaffold screen.
  ///
  /// In en, this message translates to:
  /// **'M1 skeleton'**
  String get m1SkeletonTitle;

  /// Subtitle of the temporary M1 scaffold screen.
  ///
  /// In en, this message translates to:
  /// **'Flutter shell + Rust Core streaming probe'**
  String get m1SkeletonSubtitle;

  /// Section title for the Core handshake details.
  ///
  /// In en, this message translates to:
  /// **'Core handshake'**
  String get handshakeSectionTitle;

  /// Label for the FFI contract version.
  ///
  /// In en, this message translates to:
  /// **'Contract'**
  String get handshakeContractLabel;

  /// Label for the Core package version.
  ///
  /// In en, this message translates to:
  /// **'Core'**
  String get handshakeCoreLabel;

  /// Label for the local storage schema version.
  ///
  /// In en, this message translates to:
  /// **'Schema'**
  String get handshakeSchemaLabel;

  /// Label for the Core capability list.
  ///
  /// In en, this message translates to:
  /// **'Capabilities'**
  String get handshakeCapabilitiesLabel;

  /// Section title for the M1 echo stream demo.
  ///
  /// In en, this message translates to:
  /// **'Streaming echo'**
  String get echoSectionTitle;

  /// Label for the echo input field.
  ///
  /// In en, this message translates to:
  /// **'Text to echo'**
  String get echoInputLabel;

  /// Placeholder for the echo input field.
  ///
  /// In en, this message translates to:
  /// **'Type a message to test the Rust stream'**
  String get echoInputHint;

  /// Primary button that starts the echo stream.
  ///
  /// In en, this message translates to:
  /// **'Send echo'**
  String get echoSendButton;

  /// Button that cancels the active echo stream.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get echoStopButton;

  /// Empty state shown before any echo stream starts.
  ///
  /// In en, this message translates to:
  /// **'Enter text and send it to watch chunks arrive from Rust Core.'**
  String get echoEmptyState;

  /// Status badge when no echo stream is active.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get echoStatusIdle;

  /// Status badge while echo chunks are streaming.
  ///
  /// In en, this message translates to:
  /// **'Streaming…'**
  String get echoStatusStreaming;

  /// Status badge after the echo stream completes.
  ///
  /// In en, this message translates to:
  /// **'Stream complete'**
  String get echoStatusDone;

  /// Status badge after the user stops the echo stream.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get echoStatusStopped;

  /// Status badge when the echo stream ends with an error.
  ///
  /// In en, this message translates to:
  /// **'Stream interrupted'**
  String get echoStatusError;

  /// Number of non-empty chunks received from the echo stream.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No chunks} =1{1 chunk} other{{count} chunks}}'**
  String echoChunkCount(int count);

  /// Bottom navigation label for the Chat tab.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get tabChat;

  /// Bottom navigation label for the Routing tab.
  ///
  /// In en, this message translates to:
  /// **'Routing'**
  String get tabRouting;

  /// Bottom navigation label for the Providers tab.
  ///
  /// In en, this message translates to:
  /// **'Providers'**
  String get tabProviders;

  /// Bottom navigation label for the Usage tab.
  ///
  /// In en, this message translates to:
  /// **'Usage'**
  String get tabUsage;

  /// Bottom navigation label for the Settings tab.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get tabSettings;

  /// Page title for the Chat tab.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get chatTitle;

  /// Start your first conversation
  ///
  /// In en, this message translates to:
  /// **'Start your first conversation'**
  String get chatEmptyTitle;

  /// Choose a default model to chat here. History is saved automatically.
  ///
  /// In en, this message translates to:
  /// **'Choose a default model to chat here. History is saved automatically.'**
  String get chatEmptyMessage;

  /// Type a message…
  ///
  /// In en, this message translates to:
  /// **'Type a message…'**
  String get chatComposerHint;

  /// Accessible label and tooltip for the chat send button.
  ///
  /// In en, this message translates to:
  /// **'Send message'**
  String get chatSendButton;

  /// Snackbar message when the placeholder chat action is tapped.
  ///
  /// In en, this message translates to:
  /// **'Chat sending is not available in this milestone'**
  String get chatSendComingSoon;

  /// Page title for the Routing tab.
  ///
  /// In en, this message translates to:
  /// **'Routing'**
  String get routingTitle;

  /// Empty state title on the Routing page.
  ///
  /// In en, this message translates to:
  /// **'No routing groups yet'**
  String get routingEmptyTitle;

  /// Empty state body explaining what routing groups do.
  ///
  /// In en, this message translates to:
  /// **'Group providers, set fallback order and quotas. Routing groups decide which provider serves each request.'**
  String get routingEmptyMessage;

  /// Button that creates a routing group.
  ///
  /// In en, this message translates to:
  /// **'Create routing group'**
  String get routingCreateAction;

  /// Snackbar message when the placeholder routing action is tapped.
  ///
  /// In en, this message translates to:
  /// **'Routing group editing is not available in this milestone'**
  String get routingComingSoon;

  /// Page title for the Providers tab.
  ///
  /// In en, this message translates to:
  /// **'Providers'**
  String get providersTitle;

  /// Empty state title on the Providers page.
  ///
  /// In en, this message translates to:
  /// **'No providers connected'**
  String get providersEmptyTitle;

  /// Empty state body explaining how to connect a provider.
  ///
  /// In en, this message translates to:
  /// **'Use Add provider in the top-right corner to connect one.'**
  String get providersEmptyMessage;

  /// Button that opens the quick-add provider page.
  ///
  /// In en, this message translates to:
  /// **'Add provider'**
  String get providersAddAction;

  /// Title of the add-provider page.
  ///
  /// In en, this message translates to:
  /// **'Add provider'**
  String get providersQuickAddTitle;

  /// Button that starts adding a custom provider.
  ///
  /// In en, this message translates to:
  /// **'Custom provider'**
  String get providersCustomAddAction;

  /// Intro text on the quick-add provider page.
  ///
  /// In en, this message translates to:
  /// **'Subscription accounts and API-key providers are added separately.'**
  String get providersQuickAddMessage;

  /// Section title for subscription providers on the add-provider page.
  ///
  /// In en, this message translates to:
  /// **'Subscription'**
  String get providersQuickAddSubscription;

  /// Section title for API-key providers on the add-provider page.
  ///
  /// In en, this message translates to:
  /// **'API'**
  String get providersQuickAddApi;

  /// Name of the ChatGPT API-key preset.
  ///
  /// In en, this message translates to:
  /// **'ChatGPT'**
  String get providersChatGptName;

  /// Helper text on the ChatGPT preset API key field.
  ///
  /// In en, this message translates to:
  /// **'Uses an OpenAI API key, not a ChatGPT subscription sign-in'**
  String get providersChatGptApiKeyHint;

  /// Validation error when an API-key preset is saved without a key.
  ///
  /// In en, this message translates to:
  /// **'Enter an API key for {name}.'**
  String providersPresetApiKeyRequired(String name);

  /// Helper text on the API key field for presets that require a key.
  ///
  /// In en, this message translates to:
  /// **'This provider requires an API key'**
  String get providersPresetApiKeyHint;

  /// Title of the custom provider form.
  ///
  /// In en, this message translates to:
  /// **'Custom provider'**
  String get providersCustomTitle;

  /// Custom provider name field.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get providersCustomName;

  /// Custom provider protocol field.
  ///
  /// In en, this message translates to:
  /// **'Protocol'**
  String get providersCustomProtocol;

  /// OpenAI Chat Completions protocol.
  ///
  /// In en, this message translates to:
  /// **'OpenAI Chat'**
  String get providersProtocolOpenAiChat;

  /// OpenAI Responses protocol.
  ///
  /// In en, this message translates to:
  /// **'OpenAI Responses'**
  String get providersProtocolOpenAiResponses;

  /// Anthropic Messages protocol.
  ///
  /// In en, this message translates to:
  /// **'Anthropic Messages'**
  String get providersProtocolAnthropic;

  /// Gemini protocol.
  ///
  /// In en, this message translates to:
  /// **'Gemini'**
  String get providersProtocolGemini;

  /// Custom provider base URL field.
  ///
  /// In en, this message translates to:
  /// **'Base URL'**
  String get providersCustomBaseUrl;

  /// Custom provider API key field.
  ///
  /// In en, this message translates to:
  /// **'API key'**
  String get providersCustomApiKey;

  /// Hint that a local endpoint may omit the API key.
  ///
  /// In en, this message translates to:
  /// **'Leave empty if the endpoint does not need a key'**
  String get providersCustomApiKeyHint;

  /// Reveals the API key field.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get providersCustomShowKey;

  /// Masks the API key field.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get providersCustomHideKey;

  /// Comma-separated model ids.
  ///
  /// In en, this message translates to:
  /// **'Model IDs'**
  String get providersCustomModels;

  /// Hint for manual model ids.
  ///
  /// In en, this message translates to:
  /// **'Separate ids with commas'**
  String get providersCustomModelsHint;

  /// Heading for the models returned by the provider.
  ///
  /// In en, this message translates to:
  /// **'Available models'**
  String get providersCustomFetchedModels;

  /// Selects every fetched model.
  ///
  /// In en, this message translates to:
  /// **'Select all'**
  String get providersCustomSelectAllModels;

  /// Clears the fetched model selection.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get providersCustomClearModels;

  /// Filters the fetched model list.
  ///
  /// In en, this message translates to:
  /// **'Search models'**
  String get providersCustomSearchModels;

  /// Shown when model search has no results.
  ///
  /// In en, this message translates to:
  /// **'No matching models'**
  String get providersCustomNoMatchingModels;

  /// Fetches the model list from the endpoint.
  ///
  /// In en, this message translates to:
  /// **'Fetch models'**
  String get providersCustomFetch;

  /// Sends one short request for the first model id.
  ///
  /// In en, this message translates to:
  /// **'Test model'**
  String get providersCustomTest;

  /// Saves the custom provider.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get providersCustomSave;

  /// Finishes saving using the model ids entered by hand.
  ///
  /// In en, this message translates to:
  /// **'Save with these models'**
  String get providersCustomSaveManual;

  /// Shown when model fetch fails after save.
  ///
  /// In en, this message translates to:
  /// **'Could not fetch models. The provider is saved; you can retry or keep the model IDs you entered.'**
  String get providersCustomFetchFailed;

  /// Successful model probe.
  ///
  /// In en, this message translates to:
  /// **'The model responded in {duration} ms.'**
  String providersCustomTestOk(int duration);

  /// Title of the cleartext confirmation.
  ///
  /// In en, this message translates to:
  /// **'Allow cleartext HTTP?'**
  String get providersCleartextTitle;

  /// Body of the cleartext confirmation.
  ///
  /// In en, this message translates to:
  /// **'This address uses HTTP on a local network. Traffic, including the API key, is not encrypted.'**
  String get providersCleartextBody;

  /// Confirms cleartext HTTP for this provider.
  ///
  /// In en, this message translates to:
  /// **'Allow HTTP'**
  String get providersCleartextContinue;

  /// Protocol shown on a custom provider card.
  ///
  /// In en, this message translates to:
  /// **'{protocol}'**
  String providersCustomProtocolLabel(String protocol);

  /// Snackbar message when the placeholder provider action is tapped.
  ///
  /// In en, this message translates to:
  /// **'Provider setup is not available in this milestone'**
  String get providersComingSoon;

  /// Page title for the Usage tab.
  ///
  /// In en, this message translates to:
  /// **'Usage'**
  String get usageTitle;

  /// Empty state title on the Usage page.
  ///
  /// In en, this message translates to:
  /// **'No usage recorded'**
  String get usageEmptyTitle;

  /// Empty state body explaining when usage data appears.
  ///
  /// In en, this message translates to:
  /// **'Token counts, cost and request history will appear here after the first request completes.'**
  String get usageEmptyMessage;

  /// Button and tooltip that refreshes usage data.
  ///
  /// In en, this message translates to:
  /// **'Refresh usage'**
  String get usageRefreshAction;

  /// Snackbar message when the placeholder usage refresh is tapped.
  ///
  /// In en, this message translates to:
  /// **'Usage sync is not available in this milestone'**
  String get usageComingSoon;

  /// Usage range: the current local day.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get usageRangeToday;

  /// Usage range: the last 7 local days.
  ///
  /// In en, this message translates to:
  /// **'7 days'**
  String get usageRange7d;

  /// Usage range: the last 30 local days.
  ///
  /// In en, this message translates to:
  /// **'30 days'**
  String get usageRange30d;

  /// Metric label for the number of finished chat turns.
  ///
  /// In en, this message translates to:
  /// **'Requests'**
  String get usageRequests;

  /// Metric label for the share of successful turns.
  ///
  /// In en, this message translates to:
  /// **'Success'**
  String get usageSuccessRate;

  /// Metric label for input tokens.
  ///
  /// In en, this message translates to:
  /// **'Input'**
  String get usageInputTokens;

  /// Metric label for output tokens.
  ///
  /// In en, this message translates to:
  /// **'Output'**
  String get usageOutputTokens;

  /// Metric label for estimated cost.
  ///
  /// In en, this message translates to:
  /// **'Cost'**
  String get usageCost;

  /// Note shown when some turns have no catalog price.
  ///
  /// In en, this message translates to:
  /// **'Price unknown'**
  String get usageUnknownCost;

  /// Note that displayed cost is estimated from catalog prices.
  ///
  /// In en, this message translates to:
  /// **'Catalog estimate'**
  String get usageCostEstimate;

  /// Section title for the recent usage rows.
  ///
  /// In en, this message translates to:
  /// **'Recent requests'**
  String get usageRecent;

  /// Usage row status for a successful turn.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get usageStatusOk;

  /// Usage row status for a failed turn.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get usageStatusError;

  /// Usage row status for a cancelled turn.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get usageStatusCancelled;

  /// Placeholder for a missing token count or cost.
  ///
  /// In en, this message translates to:
  /// **'—'**
  String get usageUnknownValue;

  /// Error shown when usage queries fail.
  ///
  /// In en, this message translates to:
  /// **'Usage could not be loaded. Try again.'**
  String get usageLoadFailed;

  /// Exact token count.
  ///
  /// In en, this message translates to:
  /// **'{count}'**
  String usageTokenCount(int count);

  /// Estimated cost in US dollars.
  ///
  /// In en, this message translates to:
  /// **'\${amount}'**
  String usageCostAmount(String amount);

  /// Success rate as a whole percent.
  ///
  /// In en, this message translates to:
  /// **'{percent}%'**
  String usageSuccessPercent(int percent);

  /// Metric label for cache-read tokens reported by the upstream.
  ///
  /// In en, this message translates to:
  /// **'Cache reads'**
  String get usageCacheReads;

  /// Section title for the daily token trend.
  ///
  /// In en, this message translates to:
  /// **'Daily tokens'**
  String get usageTrend;

  /// Screen reader summary of the daily token trend.
  ///
  /// In en, this message translates to:
  /// **'{days} days, {tokens} tokens'**
  String usageTrendSummary(int days, int tokens);

  /// Button that switches a chart to a data table.
  ///
  /// In en, this message translates to:
  /// **'Show table'**
  String get usageShowTable;

  /// Button that switches a data table back to a chart.
  ///
  /// In en, this message translates to:
  /// **'Show chart'**
  String get usageShowChart;

  /// Section title for usage grouped by provider, model, or account.
  ///
  /// In en, this message translates to:
  /// **'Breakdown'**
  String get usageBreakdown;

  /// Breakdown group: provider.
  ///
  /// In en, this message translates to:
  /// **'Provider'**
  String get usageGroupProvider;

  /// Breakdown group: model.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get usageGroupModel;

  /// Breakdown group: account.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get usageGroupAccount;

  /// Label for breakdown rows beyond the top five.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get usageOther;

  /// Label when a usage row has no account name.
  ///
  /// In en, this message translates to:
  /// **'Unknown account'**
  String get usageUnknownAccount;

  /// Page title for the Settings tab.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTitle;

  /// Settings section heading for model and agent settings.
  ///
  /// In en, this message translates to:
  /// **'Models & agents'**
  String get settingsSectionModelsAgents;

  /// Settings row title for the default model.
  ///
  /// In en, this message translates to:
  /// **'Default model'**
  String get settingsDefaultModel;

  /// Settings row subtitle for the default model.
  ///
  /// In en, this message translates to:
  /// **'Choose the model used by new chats'**
  String get settingsDefaultModelSubtitle;

  /// Settings row title for agents.
  ///
  /// In en, this message translates to:
  /// **'Agents'**
  String get settingsAgents;

  /// Settings row subtitle for agents.
  ///
  /// In en, this message translates to:
  /// **'Configure agent loop and tools'**
  String get settingsAgentsSubtitle;

  /// Settings section heading for integrations.
  ///
  /// In en, this message translates to:
  /// **'Integrations'**
  String get settingsSectionIntegrations;

  /// Settings row title for MCP servers.
  ///
  /// In en, this message translates to:
  /// **'MCP servers'**
  String get settingsMcpServers;

  /// Settings row subtitle for MCP servers.
  ///
  /// In en, this message translates to:
  /// **'Manage HTTP/SSE tool servers'**
  String get settingsMcpServersSubtitle;

  /// Settings row title for network and proxy settings.
  ///
  /// In en, this message translates to:
  /// **'Network & proxy'**
  String get settingsNetwork;

  /// Settings row subtitle for network and proxy settings.
  ///
  /// In en, this message translates to:
  /// **'Proxy, TLS and local network access'**
  String get settingsNetworkSubtitle;

  /// Settings section heading for data and privacy.
  ///
  /// In en, this message translates to:
  /// **'Data & privacy'**
  String get settingsSectionData;

  /// Settings row title for privacy and security.
  ///
  /// In en, this message translates to:
  /// **'Privacy & security'**
  String get settingsPrivacy;

  /// Settings row subtitle for privacy and security.
  ///
  /// In en, this message translates to:
  /// **'Secret vault, masking rules and app lock'**
  String get settingsPrivacySubtitle;

  /// Settings row title for backup and sync.
  ///
  /// In en, this message translates to:
  /// **'Backup & sync'**
  String get settingsBackup;

  /// Settings row subtitle for backup and sync.
  ///
  /// In en, this message translates to:
  /// **'Encrypted backups and sync destinations'**
  String get settingsBackupSubtitle;

  /// Settings section heading for app-level settings.
  ///
  /// In en, this message translates to:
  /// **'App'**
  String get settingsSectionApp;

  /// Settings row title for appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// Settings row subtitle for appearance.
  ///
  /// In en, this message translates to:
  /// **'Theme, density and text size'**
  String get settingsAppearanceSubtitle;

  /// Settings row title for Core diagnostics.
  ///
  /// In en, this message translates to:
  /// **'Core diagnostics'**
  String get settingsDiagnostics;

  /// Settings row subtitle for Core diagnostics.
  ///
  /// In en, this message translates to:
  /// **'Handshake and streaming echo (M1)'**
  String get settingsDiagnosticsSubtitle;

  /// Settings row title for About.
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get settingsAbout;

  /// Settings row subtitle for About.
  ///
  /// In en, this message translates to:
  /// **'Version, licenses and project info'**
  String get settingsAboutSubtitle;

  /// Snackbar message when a placeholder settings row is tapped.
  ///
  /// In en, this message translates to:
  /// **'This setting is not available in this milestone'**
  String get settingsItemComingSoon;

  /// No description provided for @aboutTitle.
  ///
  /// In en, this message translates to:
  /// **'About PolyRoute'**
  String get aboutTitle;

  /// No description provided for @aboutDescription.
  ///
  /// In en, this message translates to:
  /// **'An on-device AI routing workspace built with Flutter and Rust.'**
  String get aboutDescription;

  /// No description provided for @aboutVersionLabel.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get aboutVersionLabel;

  /// No description provided for @aboutLicenseLabel.
  ///
  /// In en, this message translates to:
  /// **'License'**
  String get aboutLicenseLabel;

  /// No description provided for @aboutLicenseValue.
  ///
  /// In en, this message translates to:
  /// **'Apache License 2.0'**
  String get aboutLicenseValue;

  /// No description provided for @aboutFontsNotice.
  ///
  /// In en, this message translates to:
  /// **'Fonts: Inter and JetBrains Mono (SIL Open Font License 1.1)'**
  String get aboutFontsNotice;

  /// No description provided for @aboutOpenSourceLicensesAction.
  ///
  /// In en, this message translates to:
  /// **'Open-source licenses'**
  String get aboutOpenSourceLicensesAction;

  /// No description provided for @aboutOpenSourceLicensesSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Licenses for Flutter, Rust crates and packages used by PolyRoute'**
  String get aboutOpenSourceLicensesSubtitle;

  /// No description provided for @startupBlockedTitle.
  ///
  /// In en, this message translates to:
  /// **'PolyRoute can\'t start'**
  String get startupBlockedTitle;

  /// User-facing message for error code validation.invalid_argument.
  ///
  /// In en, this message translates to:
  /// **'Some input is invalid. Check the values and try again.'**
  String get errorValidationInvalidArgument;

  /// User-facing message for error code core.contract_incompatible.
  ///
  /// In en, this message translates to:
  /// **'This app and core build are incompatible. Update PolyRoute and try again.'**
  String get errorCoreContractIncompatible;

  /// User-facing message for error code core.not_initialized.
  ///
  /// In en, this message translates to:
  /// **'Core is not initialized yet. Restart the app and try again.'**
  String get errorCoreNotInitialized;

  /// User-facing message for error code core.already_initialized.
  ///
  /// In en, this message translates to:
  /// **'Core is already initialized with different settings.'**
  String get errorCoreAlreadyInitialized;

  /// User-facing message for error code internal.unexpected.
  ///
  /// In en, this message translates to:
  /// **'PolyRoute hit an unexpected error. Restart the app and try again.'**
  String get errorInternalUnexpected;

  /// Fallback user-facing message for an unrecognized error code.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get errorUnknown;

  /// Waiting for browser authorization.
  ///
  /// In en, this message translates to:
  /// **'Waiting for browser authorization.'**
  String get errorAuthPending;

  /// Authorization failed. Start sign-in again.
  ///
  /// In en, this message translates to:
  /// **'Authorization failed. Start sign-in again.'**
  String get errorAuthFailed;

  /// The subscription sign-in expired. Sign in again.
  ///
  /// In en, this message translates to:
  /// **'The subscription sign-in expired. Sign in again.'**
  String get errorAuthReauthRequired;

  /// The authorization session is no longer available.
  ///
  /// In en, this message translates to:
  /// **'The authorization session is no longer available.'**
  String get errorAuthSessionNotFound;

  /// The subscription usage limit was reached.
  ///
  /// In en, this message translates to:
  /// **'The subscription usage limit was reached.'**
  String get errorQuotaExceeded;

  /// The upstream service denied this request.
  ///
  /// In en, this message translates to:
  /// **'Your region, plan, or model permissions do not allow this request.'**
  String get errorPermissionUpstreamDenied;

  /// Could not reach the service.
  ///
  /// In en, this message translates to:
  /// **'Could not reach the service.'**
  String get errorNetworkUnreachable;

  /// The request timed out.
  ///
  /// In en, this message translates to:
  /// **'The request timed out.'**
  String get errorTimeoutDeadlineExceeded;

  /// The upstream service is temporarily unavailable.
  ///
  /// In en, this message translates to:
  /// **'The upstream service is temporarily unavailable.'**
  String get errorUpstreamUnavailable;

  /// The upstream provider rejected the request as an outdated client.
  ///
  /// In en, this message translates to:
  /// **'This provider requires a newer client version. Update PolyRoute and try again.'**
  String get errorUpstreamClientOutdated;

  /// The upstream response could not be understood.
  ///
  /// In en, this message translates to:
  /// **'The upstream response could not be understood.'**
  String get errorUpstreamProtocolError;

  /// The API key was rejected.
  ///
  /// In en, this message translates to:
  /// **'The API key was rejected. Check the key and try again.'**
  String get errorProviderAuthInvalid;

  /// The provider rate-limited the request.
  ///
  /// In en, this message translates to:
  /// **'The provider rate-limited this request. Wait and try again.'**
  String get errorProviderRateLimited;

  /// The provider was not found.
  ///
  /// In en, this message translates to:
  /// **'The provider was not found.'**
  String get errorProviderNotFound;

  /// The account was not found.
  ///
  /// In en, this message translates to:
  /// **'The account was not found.'**
  String get errorAccountNotFound;

  /// Local storage failed.
  ///
  /// In en, this message translates to:
  /// **'Local storage failed.'**
  String get errorStorageFailed;

  /// The local database could not be migrated.
  ///
  /// In en, this message translates to:
  /// **'The local database could not be migrated.'**
  String get errorCoreStorageMigrationFailed;

  /// The credential vault is unavailable.
  ///
  /// In en, this message translates to:
  /// **'The credential vault is unavailable.'**
  String get errorCryptoVaultUnavailable;

  /// Cursor
  ///
  /// In en, this message translates to:
  /// **'Cursor'**
  String get providersCursorName;

  /// Experimental subscription adapter (unofficial)
  ///
  /// In en, this message translates to:
  /// **'Experimental subscription adapter (unofficial)'**
  String get providersCursorSubtitle;

  /// Experimental adapter
  ///
  /// In en, this message translates to:
  /// **'Experimental adapter'**
  String get providersExperimentalTitle;

  /// Cursor support uses unofficial sign-in and API behavior. It may stop working or conflict with Cursor terms. Continue only if you understand the risk.
  ///
  /// In en, this message translates to:
  /// **'Cursor support uses unofficial sign-in and API behavior. It may stop working or conflict with Cursor terms. Continue only if you understand the risk.'**
  String get providersExperimentalBody;

  /// Continue
  ///
  /// In en, this message translates to:
  /// **'Continue'**
  String get providersExperimentalContinue;

  /// Cancel
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get providersCancel;

  /// Waiting for browser sign-in
  ///
  /// In en, this message translates to:
  /// **'Waiting for browser sign-in'**
  String get providersAuthWaitingTitle;

  /// Finish signing in to Cursor in your browser. Keep this screen open.
  ///
  /// In en, this message translates to:
  /// **'Finish signing in to Cursor in your browser. Keep this screen open.'**
  String get providersAuthWaitingBody;

  /// Open browser again
  ///
  /// In en, this message translates to:
  /// **'Open browser again'**
  String get providersAuthOpenAgain;

  /// Waiting for authorization…
  ///
  /// In en, this message translates to:
  /// **'Waiting for authorization…'**
  String get providersAuthPolling;

  /// Connect Cursor subscription
  ///
  /// In en, this message translates to:
  /// **'Connect Cursor subscription'**
  String get providersAddCursor;

  /// Connected
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get providersConnected;

  /// Accessible label for opening a provider editor.
  ///
  /// In en, this message translates to:
  /// **'Edit provider'**
  String get providersEdit;

  /// Account count shown for a provider.
  ///
  /// In en, this message translates to:
  /// **'{count} accounts'**
  String providersAccountCount(Object count);

  /// Key count shown for a provider.
  ///
  /// In en, this message translates to:
  /// **'{count} keys'**
  String providersKeyCount(Object count);

  /// Fallback when a key exists but has no display hint.
  ///
  /// In en, this message translates to:
  /// **'Key configured'**
  String get providersSecretConfigured;

  /// Fetch models
  ///
  /// In en, this message translates to:
  /// **'Fetch models'**
  String get providersFetchModels;

  /// Refresh models
  ///
  /// In en, this message translates to:
  /// **'Refresh models'**
  String get providersRefreshModels;

  /// Fetching models…
  ///
  /// In en, this message translates to:
  /// **'Fetching models…'**
  String get providersFetchingModels;

  /// Models ({count})
  ///
  /// In en, this message translates to:
  /// **'Models ({count})'**
  String providersModelsTitle(Object count);

  /// Enabled model count shown in a provider summary row.
  ///
  /// In en, this message translates to:
  /// **'{count} models'**
  String providersEnabledModelCount(Object count);

  /// No models cached yet
  ///
  /// In en, this message translates to:
  /// **'No models cached yet'**
  String get providersModelsEmpty;

  /// Could not fetch models
  ///
  /// In en, this message translates to:
  /// **'Could not fetch models'**
  String get providersModelsError;

  /// Retry
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get providersRetry;

  /// Tag shown after a subscription provider name.
  ///
  /// In en, this message translates to:
  /// **'Subscription'**
  String get providersSubscriptionTag;

  /// Fallback when a subscription provider has no plan name.
  ///
  /// In en, this message translates to:
  /// **'Subscription account'**
  String get providersSubscriptionAccount;

  /// Subscription account or plan, then the enabled model count.
  ///
  /// In en, this message translates to:
  /// **'{account}·{count} models'**
  String providersSubscriptionSummary(String account, int count);

  /// Accessible label for the provider enable switch.
  ///
  /// In en, this message translates to:
  /// **'Enable provider'**
  String get providersEnable;

  /// Accessible label for the model enable switch.
  ///
  /// In en, this message translates to:
  /// **'Enable model'**
  String get providersEnableModel;

  /// Cursor subscription
  ///
  /// In en, this message translates to:
  /// **'Cursor subscription'**
  String get providersCursorAccountLabel;

  /// Explains the catalog availability switches on the provider detail page.
  ///
  /// In en, this message translates to:
  /// **'Enabled models are available in Chat. Changes apply to all listed variants of a model.'**
  String get providersModelAvailabilityHint;

  /// Section title for accounts on the provider edit page.
  ///
  /// In en, this message translates to:
  /// **'Accounts'**
  String get providersAccountsTitle;

  /// Button that adds another account to the provider.
  ///
  /// In en, this message translates to:
  /// **'Add account'**
  String get providersAddAccount;

  /// Label field for a new API-key account.
  ///
  /// In en, this message translates to:
  /// **'Account name'**
  String get providersAddAccountLabel;

  /// Write-only API key field for a new account.
  ///
  /// In en, this message translates to:
  /// **'API Key'**
  String get providersAddAccountKey;

  /// Confirms adding a new account.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get providersAddAccountConfirm;

  /// Validation message when account name or key is missing.
  ///
  /// In en, this message translates to:
  /// **'Enter an account name and API key.'**
  String get providersAddAccountMissing;

  /// Title of the account deletion confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'Delete account'**
  String get providersDeleteAccountTitle;

  /// Body of the account deletion confirmation dialog.
  ///
  /// In en, this message translates to:
  /// **'Delete account \"{label}\"? Its saved key will also be removed.'**
  String providersDeleteAccountBody(String label);

  /// Destructive confirmation button for deleting an account.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get providersDelete;

  /// Section title for editing a custom provider's connection settings.
  ///
  /// In en, this message translates to:
  /// **'Provider configuration'**
  String get providersConfigTitle;

  /// Confirmation shown after provider configuration is saved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get providersSaved;

  /// Section title for subscription plan balance and usage.
  ///
  /// In en, this message translates to:
  /// **'Plan usage'**
  String get providersPlanUsageTitle;

  /// Shown when the subscription usage request fails.
  ///
  /// In en, this message translates to:
  /// **'Plan usage is unavailable right now'**
  String get providersPlanUsageUnavailable;

  /// Percent of the subscription plan already used.
  ///
  /// In en, this message translates to:
  /// **'{percent}% used'**
  String providersPlanUsagePercent(int percent);

  /// Spend, plan limit, and remaining balance for the current billing period.
  ///
  /// In en, this message translates to:
  /// **'Used {spent} · Limit {limit} · Left {remaining}'**
  String providersPlanUsageAmounts(
    String spent,
    String limit,
    String remaining,
  );

  /// Billing-period end date for plan usage.
  ///
  /// In en, this message translates to:
  /// **'Resets {date}'**
  String providersPlanUsageResets(String date);

  /// Account-relative price multiplier tag on a model row.
  ///
  /// In en, this message translates to:
  /// **'{multiplier}x'**
  String providersModelPriceTag(String multiplier);

  /// USD price per million input and output tokens.
  ///
  /// In en, this message translates to:
  /// **'\${input} / \${output}'**
  String providersModelTokenPrice(String input, String output);

  /// Max output token tag on a model row.
  ///
  /// In en, this message translates to:
  /// **'out {limit}'**
  String providersModelMaxOutput(String limit);

  /// Select default model
  ///
  /// In en, this message translates to:
  /// **'Select default model'**
  String get chatSelectDefaultModel;

  /// Go to Providers
  ///
  /// In en, this message translates to:
  /// **'Go to Providers'**
  String get chatGoProviders;

  /// No default model selected
  ///
  /// In en, this message translates to:
  /// **'No default model selected'**
  String get chatNoDefaultModelTitle;

  /// Shown when enabled models exist but none is selected.
  ///
  /// In en, this message translates to:
  /// **'Choose a model from the list below to start chatting.'**
  String get chatNoDefaultModelMessage;

  /// Chat empty state title when no models are available.
  ///
  /// In en, this message translates to:
  /// **'No models available'**
  String get chatNoEnabledModelsTitle;

  /// How to make a model available in Chat.
  ///
  /// In en, this message translates to:
  /// **'Connect an account, fetch its models, and enable at least one on the Providers page.'**
  String get chatNoEnabledModelsMessage;

  /// Model
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get chatModelSelectorLabel;

  /// Model and provider names in the chat model selector
  ///
  /// In en, this message translates to:
  /// **'{model}·{provider}'**
  String chatModelWithProvider(String model, String provider);

  /// No model selected
  ///
  /// In en, this message translates to:
  /// **'No model selected'**
  String get chatPlaceholderModel;

  /// Generating…
  ///
  /// In en, this message translates to:
  /// **'Generating…'**
  String get chatSending;

  /// Stops the in-flight chat turn
  ///
  /// In en, this message translates to:
  /// **'Stop generating'**
  String get chatStopButton;

  /// Shown after the user stops generation
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get chatStopped;

  /// Chat stream was cancelled by the user
  ///
  /// In en, this message translates to:
  /// **'Generation was stopped.'**
  String get errorChatCancelled;

  /// Assistant
  ///
  /// In en, this message translates to:
  /// **'Assistant'**
  String get chatAssistantRole;

  /// You
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get chatYouRole;

  /// Send time of a user message from yesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday {time}'**
  String chatSentYesterday(String time);

  /// Default
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get chatDefaultBadge;

  /// Set as default model
  ///
  /// In en, this message translates to:
  /// **'Set as default model'**
  String get chatModelSetDefault;

  /// Thinking level selector label
  ///
  /// In en, this message translates to:
  /// **'Thinking'**
  String get chatThinkingSelectorLabel;

  /// Default thinking level
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get chatThinkingDefault;

  /// No thinking level
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get chatThinkingNone;

  /// Minimal thinking level
  ///
  /// In en, this message translates to:
  /// **'Minimal'**
  String get chatThinkingMinimal;

  /// Low thinking level
  ///
  /// In en, this message translates to:
  /// **'Low'**
  String get chatThinkingLow;

  /// Medium thinking level
  ///
  /// In en, this message translates to:
  /// **'Medium'**
  String get chatThinkingMedium;

  /// High thinking level
  ///
  /// In en, this message translates to:
  /// **'High'**
  String get chatThinkingHigh;

  /// Extra high thinking level
  ///
  /// In en, this message translates to:
  /// **'Extra High'**
  String get chatThinkingXhigh;

  /// Max thinking level
  ///
  /// In en, this message translates to:
  /// **'Max'**
  String get chatThinkingMax;

  /// Fallback code block language label
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get chatCodeBlockLabel;

  /// Copy code block action
  ///
  /// In en, this message translates to:
  /// **'Copy code'**
  String get chatCopyCode;

  /// Code copied confirmation
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get chatCodeCopied;

  /// Assistant turn duration
  ///
  /// In en, this message translates to:
  /// **'{seconds}s'**
  String chatTurnDuration(String seconds);

  /// Assistant turn token usage
  ///
  /// In en, this message translates to:
  /// **'{input} in · {output} out'**
  String chatTurnTokens(int input, int output);

  /// Assistant turn input tokens
  ///
  /// In en, this message translates to:
  /// **'{input} in'**
  String chatTurnInputTokens(int input);

  /// Assistant turn output tokens
  ///
  /// In en, this message translates to:
  /// **'{output} out'**
  String chatTurnOutputTokens(int output);

  /// Collapsed reasoning summary without a duration
  ///
  /// In en, this message translates to:
  /// **'Reasoning'**
  String get chatReasoning;

  /// Collapsed reasoning summary with duration
  ///
  /// In en, this message translates to:
  /// **'Reasoning · {seconds}s'**
  String chatReasoningDuration(String seconds);

  /// Accessibility label for expanding reasoning
  ///
  /// In en, this message translates to:
  /// **'Show reasoning'**
  String get chatReasoningExpand;

  /// Accessibility label for collapsing reasoning
  ///
  /// In en, this message translates to:
  /// **'Hide reasoning'**
  String get chatReasoningCollapse;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
