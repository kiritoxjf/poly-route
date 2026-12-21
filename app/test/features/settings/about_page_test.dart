import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/startup/core_startup_error_app.dart';
import 'package:polyroute/features/settings/presentation/about_page.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

Widget _localized(Widget home) {
  final theme = PolyRouteTheme.dark();
  return MaterialApp(
    theme: theme,
    darkTheme: theme,
    themeMode: ThemeMode.dark,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: const [Locale('zh'), Locale('en')],
    home: home,
  );
}

void main() {
  testWidgets('About page opens the built-in license page', (tester) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    await tester.pumpWidget(_localized(const AboutPage()));
    await tester.pumpAndSettle();

    expect(find.text(l10n.aboutTitle), findsOneWidget);
    expect(find.text(l10n.aboutDescription), findsOneWidget);
    expect(find.text(kAppVersion), findsOneWidget);

    await tester.ensureVisible(find.text(l10n.aboutOpenSourceLicensesAction));
    await tester.tap(find.text(l10n.aboutOpenSourceLicensesAction));
    await tester.pumpAndSettle();

    expect(find.byType(LicensePage), findsOneWidget);
    expect(find.text(l10n.aboutLicenseValue), findsWidgets);
  });

  testWidgets('startup error screen localizes incompatibility and shows code', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    const error = CoreErrorView(
      code: 'core.contract_incompatible',
      category: CoreErrorCategory.core,
      message: 'Core contract 1.0.0 is incompatible with client 2.0.0.',
      retryable: false,
      diagnosticId: 'diag-startup-1',
    );

    await tester.pumpWidget(const CoreStartupErrorApp(error: error));
    await tester.pumpAndSettle();

    expect(find.text(l10n.startupBlockedTitle), findsOneWidget);
    expect(find.text(l10n.errorCoreContractIncompatible), findsOneWidget);
    expect(
      find.text('core.contract_incompatible · diag-startup-1'),
      findsOneWidget,
    );
  });
}
