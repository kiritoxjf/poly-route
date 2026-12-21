import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

/// Maps a stable Core error code to its localized user-facing message.
///
/// Unknown codes fall back to [AppLocalizations.errorUnknown]; the English
/// `CoreErrorView.message` remains available as a diagnostic fallback.
String coreErrorMessageForCode(AppLocalizations l10n, String code) {
  return switch (code) {
    'validation.invalid_argument' => l10n.errorValidationInvalidArgument,
    'core.contract_incompatible' => l10n.errorCoreContractIncompatible,
    'core.not_initialized' => l10n.errorCoreNotInitialized,
    'core.already_initialized' => l10n.errorCoreAlreadyInitialized,
    'internal.unexpected' => l10n.errorInternalUnexpected,
    _ => l10n.errorUnknown,
  };
}

/// Localized message for a typed Core error.
String localizeCoreError(AppLocalizations l10n, CoreErrorView error) {
  return coreErrorMessageForCode(l10n, error.code);
}
