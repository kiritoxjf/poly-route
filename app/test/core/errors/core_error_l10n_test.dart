import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/errors/core_error_l10n.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

void main() {
  test('maps every registered Core error code to localized text', () async {
    final en = await AppLocalizations.delegate.load(const Locale('en'));
    final zh = await AppLocalizations.delegate.load(const Locale('zh'));

    expect(
      coreErrorMessageForCode(en, 'core.contract_incompatible'),
      en.errorCoreContractIncompatible,
    );
    expect(
      coreErrorMessageForCode(zh, 'core.contract_incompatible'),
      zh.errorCoreContractIncompatible,
    );
    expect(
      coreErrorMessageForCode(en, 'validation.invalid_argument'),
      en.errorValidationInvalidArgument,
    );
    expect(
      coreErrorMessageForCode(en, 'core.not_initialized'),
      en.errorCoreNotInitialized,
    );
    expect(
      coreErrorMessageForCode(en, 'core.already_initialized'),
      en.errorCoreAlreadyInitialized,
    );
    expect(
      coreErrorMessageForCode(en, 'internal.unexpected'),
      en.errorInternalUnexpected,
    );
    expect(coreErrorMessageForCode(en, 'unknown.code'), en.errorUnknown);
    expect(coreErrorMessageForCode(zh, 'unknown.code'), zh.errorUnknown);
  });

  test(
    'localizeCoreError uses the stable error code, not raw message',
    () async {
      final en = await AppLocalizations.delegate.load(const Locale('en'));
      const error = CoreErrorView(
        code: 'core.contract_incompatible',
        category: CoreErrorCategory.core,
        message: 'English fallback only',
        retryable: false,
        diagnosticId: 'diag-test',
      );

      expect(localizeCoreError(en, error), en.errorCoreContractIncompatible);
      expect(
        error.toString(),
        'CoreErrorView(core.contract_incompatible, diag-test)',
      );
    },
  );

  test('contract compatibility matrix matches FFI spec', () {
    expect(isCoreContractCompatible('1.0.0', '1.2.0'), isTrue);
    expect(isCoreContractCompatible('1.2.0', '1.2.9'), isTrue);
    expect(isCoreContractCompatible('1.3.0', '1.2.0'), isFalse);
    expect(isCoreContractCompatible('2.0.0', '1.2.0'), isFalse);
    expect(isCoreContractCompatible('1.2', '1.2.0'), isFalse);
    expect(isCoreContractCompatible('latest', '1.2.0'), isFalse);
  });
}
