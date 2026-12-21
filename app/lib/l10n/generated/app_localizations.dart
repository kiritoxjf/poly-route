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
