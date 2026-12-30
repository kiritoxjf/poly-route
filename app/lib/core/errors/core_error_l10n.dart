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
    'auth.pending' => l10n.errorAuthPending,
    'auth.failed' => l10n.errorAuthFailed,
    'auth.reauth_required' => l10n.errorAuthReauthRequired,
    'auth.session_not_found' => l10n.errorAuthSessionNotFound,
    'quota.exceeded' => l10n.errorQuotaExceeded,
    'permission.upstream_denied' => l10n.errorPermissionUpstreamDenied,
    'network.unreachable' => l10n.errorNetworkUnreachable,
    'timeout.deadline_exceeded' => l10n.errorTimeoutDeadlineExceeded,
    'upstream.unavailable' => l10n.errorUpstreamUnavailable,
    'upstream.client_outdated' => l10n.errorUpstreamClientOutdated,
    'upstream.protocol_error' => l10n.errorUpstreamProtocolError,
    'provider.auth_invalid' => l10n.errorProviderAuthInvalid,
    'provider.rate_limited' => l10n.errorProviderRateLimited,
    'provider.not_found' => l10n.errorProviderNotFound,
    'account.not_found' => l10n.errorAccountNotFound,
    'storage.failed' => l10n.errorStorageFailed,
    'core.storage_migration_failed' => l10n.errorCoreStorageMigrationFailed,
    'crypto.vault_unavailable' => l10n.errorCryptoVaultUnavailable,
    'internal.unexpected' => l10n.errorInternalUnexpected,
    'chat.cancelled' => l10n.errorChatCancelled,
    _ => l10n.errorUnknown,
  };
}

/// Localized message for a typed Core error.
String localizeCoreError(AppLocalizations l10n, CoreErrorView error) {
  return coreErrorMessageForCode(l10n, error.code);
}
