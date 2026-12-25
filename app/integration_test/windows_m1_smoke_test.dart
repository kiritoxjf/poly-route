import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/shell/polyroute_navigation.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';
import 'package:polyroute/main.dart' as app;

Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 10),
}) async {
  final end = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isNotEmpty) return;
  }
  fail('Timed out waiting for $finder');
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Windows M1 smoke test with real Rust Core', (tester) async {
    tester.binding.platformDispatcher.localeTestValue = const Locale('en');
    tester.binding.platformDispatcher.localesTestValue = const [Locale('en')];
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);
    addTearDown(tester.binding.platformDispatcher.clearLocalesTestValue);

    await app.main();
    await tester.pumpAndSettle();

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final rail = find.byType(PolyRouteNavRail);
    expect(rail, findsOneWidget);
    expect(find.text(l10n.chatNoEnabledModelsTitle), findsOneWidget);
    for (final label in [
      l10n.tabChat,
      l10n.tabRouting,
      l10n.tabProviders,
      l10n.tabUsage,
      l10n.tabSettings,
    ]) {
      expect(
        find.descendant(of: rail, matching: find.text(label)),
        findsOneWidget,
      );
    }

    Future<void> tapRail(String label) async {
      await tester.tap(find.descendant(of: rail, matching: find.text(label)));
      await tester.pumpAndSettle();
    }

    await tapRail(l10n.tabRouting);
    expect(find.text(l10n.routingEmptyTitle), findsOneWidget);
    await tapRail(l10n.tabProviders);
    expect(find.text(l10n.providersEmptyTitle), findsOneWidget);
    await tapRail(l10n.tabUsage);
    expect(find.text(l10n.usageEmptyTitle), findsOneWidget);
    await tapRail(l10n.tabSettings);
    expect(find.text(l10n.settingsDefaultModel), findsOneWidget);

    await tester.ensureVisible(find.text(l10n.settingsDiagnostics));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.settingsDiagnostics));
    await tester.pumpAndSettle();

    expect(find.text(l10n.m1SkeletonTitle), findsOneWidget);
    expect(find.text(kCoreContractVersion), findsOneWidget);
    expect(find.text(kAppVersion), findsOneWidget);
    expect(find.textContaining('dev.echo'), findsOneWidget);
    expect(find.text(l10n.echoStatusIdle), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'hello polyroute windows');
    await tester.pump();
    await tester.tap(find.text(l10n.echoSendButton));
    await _pumpUntilFound(tester, find.text(l10n.echoStatusDone));
    expect(find.text(l10n.echoStatusDone), findsOneWidget);
    expect(find.text(l10n.echoChunkCount(8)), findsOneWidget);
    expect(
      find.textContaining('hello polyroute windows', findRichText: true),
      findsOneWidget,
    );

    await tester.tap(find.byIcon(LucideIcons.arrowLeft));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(l10n.settingsAbout));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.settingsAbout));
    await tester.pumpAndSettle();

    expect(find.text(l10n.aboutTitle), findsOneWidget);
    expect(find.text(l10n.aboutLicenseValue), findsOneWidget);
    expect(find.text(l10n.aboutFontsNotice), findsOneWidget);
    await tester.ensureVisible(find.text(l10n.aboutOpenSourceLicensesAction));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.aboutOpenSourceLicensesAction));
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(LucideIcons.arrowLeft));
    await tester.pumpAndSettle();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    await tapRail(l10n.tabChat);
    expect(find.text(l10n.chatNoEnabledModelsTitle), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
