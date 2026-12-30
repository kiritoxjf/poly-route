import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/app.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/ffi/core_providers.dart';
import 'package:polyroute/core/shell/polyroute_navigation.dart';
import 'package:polyroute/core/theme/polyroute_tokens.dart';
import 'package:polyroute/core/widgets/polyroute_page.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

class _EmptyBridge implements CoreBridge {
  const _EmptyBridge();

  @override
  Future<HandshakeView> initialize(CoreInitRequest request) async =>
      handshake();

  @override
  HandshakeView handshake() => const HandshakeView(
    contractVersion: '1.0.0',
    coreVersion: '0.1.0',
    schemaVersion: 1,
    capabilities: ['dev.echo'],
    initializedAtMs: 0,
  );

  @override
  LifecycleAckView setLifecycle(CoreLifecycleState state) =>
      LifecycleAckView(state: state, accepted: true);

  @override
  Future<AuthStartView> authStart({required String providerKind}) =>
      throw UnimplementedError();

  @override
  Future<AccountView> authComplete({required String authId}) =>
      throw UnimplementedError();

  @override
  Future<void> authCancel({required String authId}) async {}

  @override
  Future<List<ProviderView>> providerList() async => const [];

  @override
  Future<ProviderView> providerSetEnabled({
    required String providerId,
    required bool enabled,
  }) => throw UnimplementedError();

  @override
  Future<ProviderView> providerRefreshPlan({required String providerId}) =>
      throw UnimplementedError();

  @override
  Future<PlanUsageView?> accountPlanUsage({required String accountId}) async =>
      null;

  @override
  Future<ProviderView> providerCreate({
    required String name,
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
    required List<String> modelIds,
    String kind = 'custom',
  }) => throw UnimplementedError();

  @override
  Future<ProviderView> providerUpdate({
    required String providerId,
    required String name,
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
  }) => throw UnimplementedError();

  @override
  Future<List<ModelView>> providerProbeModels({
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
  }) async => const [];

  @override
  Future<int> providerTestModel({
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
    required String modelId,
  }) => throw UnimplementedError();

  @override
  Future<List<ModelView>> providerAddModels({
    required String providerId,
    required List<String> modelIds,
  }) async => const [];

  @override
  Future<List<AccountView>> accountList({String? providerId}) async => const [];

  @override
  Future<AccountView> accountCreate({
    required String providerId,
    required String label,
    required String apiKey,
  }) => throw UnimplementedError();

  @override
  Future<bool> accountDelete({required String accountId}) async => false;

  @override
  Future<List<ModelView>> providerFetchModels({required String providerId}) =>
      throw UnimplementedError();

  @override
  Future<List<ModelView>> modelList({required String providerId}) async =>
      const [];

  @override
  Future<List<ModelView>> modelsSetEnabled({
    required String providerId,
    required List<String> modelIds,
    required bool enabled,
  }) => throw UnimplementedError();

  @override
  Future<ModelView?> defaultModelGet() async => null;

  @override
  Future<ModelView> defaultModelSet({
    required String providerId,
    required String modelId,
  }) => throw UnimplementedError();

  @override
  Future<List<ConversationView>> chatConversationList() async => const [];

  @override
  Future<List<ChatMessageView>> chatMessageList({
    required String conversationId,
  }) async => const [];

  @override
  Stream<ChatEventView> chatStream({
    String? conversationId,
    required String providerId,
    required String modelId,
    required String text,
    String? requestId,
  }) => const Stream.empty();

  @override
  bool chatCancel({required String requestId}) => false;

  @override
  Future<UsageSummaryView> usageSummary({
    required int fromMs,
    required int toMs,
  }) async => const UsageSummaryView(
    requestCount: 0,
    successCount: 0,
    unknownCostCount: 0,
  );

  @override
  Future<List<UsageRecordView>> usageRecordList({
    required int fromMs,
    required int toMs,
    required int limit,
    required int offset,
  }) async => const [];

  @override
  Future<List<UsageDayView>> usageDaily({
    required int fromMs,
    required int toMs,
    required int tzOffsetMs,
  }) async => const [];

  @override
  Future<List<UsageBreakdownView>> usageBreakdown({
    required int fromMs,
    required int toMs,
    required String group,
  }) async => const [];

  @override
  Stream<EchoEventView> echoStream({
    required String text,
    required int chunkSize,
    required int delayMs,
  }) => const Stream.empty();
}

Future<void> _pumpAppAt(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [coreBridgeProvider.overrideWithValue(const _EmptyBridge())],
      child: const PolyRouteApp(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('compact width shows five-tab bottom navigation', (tester) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    await _pumpAppAt(tester, const Size(400, 800));

    expect(find.byType(PolyRouteBottomNavBar), findsOneWidget);
    expect(find.byType(PolyRouteNavRail), findsNothing);
    expect(find.text(l10n.chatNoEnabledModelsTitle), findsOneWidget);

    final nav = find.byType(PolyRouteBottomNavBar);
    for (final tab in [
      l10n.tabChat,
      l10n.tabRouting,
      l10n.tabProviders,
      l10n.tabUsage,
      l10n.tabSettings,
    ]) {
      expect(
        find.descendant(of: nav, matching: find.text(tab)),
        findsOneWidget,
      );
    }

    await tester.tap(
      find.descendant(of: nav, matching: find.text(l10n.tabProviders)),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.providersEmptyTitle), findsOneWidget);

    await tester.tap(
      find.descendant(of: nav, matching: find.text(l10n.tabUsage)),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.usageEmptyTitle), findsOneWidget);
  });

  testWidgets('wide width shows navigation rail instead of bottom bar', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    await _pumpAppAt(tester, const Size(900, 800));

    expect(find.byType(PolyRouteNavRail), findsOneWidget);
    expect(find.byType(PolyRouteBottomNavBar), findsNothing);

    final rail = find.byType(PolyRouteNavRail);
    expect(
      find.descendant(of: rail, matching: find.text(l10n.tabSettings)),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(of: rail, matching: find.text(l10n.tabRouting)),
    );
    await tester.pumpAndSettle();
    expect(find.text(l10n.routingEmptyTitle), findsOneWidget);
  });

  testWidgets('main content and bottom navigation occupy separate zones', (
    tester,
  ) async {
    await _pumpAppAt(tester, const Size(400, 800));

    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold).first);
    expect(scaffold.extendBody, isFalse);

    final pageRect = tester.getRect(find.byType(PolyRoutePage));
    final zone = find.byKey(PolyRouteBottomNavBar.zoneKey);
    final pill = find.byKey(PolyRouteBottomNavBar.pillKey);
    final zoneRect = tester.getRect(zone);
    final pillRect = tester.getRect(pill);

    expect(pageRect.bottom, lessThanOrEqualTo(zoneRect.top));
    expect(pillRect.top, greaterThan(zoneRect.top));

    final zoneBox = tester.widget<DecoratedBox>(zone);
    final decoration = zoneBox.decoration as BoxDecoration;
    final tokens = Theme.of(tester.element(zone)).extension<PolyRouteTokens>()!;
    expect(decoration.color, tokens.colors.canvas);
    expect(
      decoration.border,
      Border(top: BorderSide(color: tokens.colors.hairline)),
    );
  });

  testWidgets('short wide window keeps rail labels readable', (tester) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    await _pumpAppAt(tester, const Size(780, 360));

    expect(find.byType(PolyRouteNavRail), findsOneWidget);
    final rail = find.byType(PolyRouteNavRail);
    for (final tab in [
      l10n.tabChat,
      l10n.tabRouting,
      l10n.tabProviders,
      l10n.tabUsage,
      l10n.tabSettings,
    ]) {
      expect(
        find.descendant(of: rail, matching: find.text(tab)),
        findsOneWidget,
      );
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('bottom navigation is a floating translucent pill with bubble', (
    tester,
  ) async {
    await _pumpAppAt(tester, const Size(400, 800));

    final nav = find.byType(PolyRouteBottomNavBar);
    final pill = find.byKey(PolyRouteBottomNavBar.pillKey);
    expect(pill, findsOneWidget);
    expect(
      find.descendant(of: nav, matching: find.byType(BackdropFilter)),
      findsOneWidget,
    );

    final clip = tester.widget<ClipRRect>(pill);
    expect(clip.borderRadius, isNot(BorderRadius.zero));

    final context = tester.element(nav);
    final tokens = Theme.of(context).extension<PolyRouteTokens>()!;
    BoxDecoration bubble(String tab) {
      final container = tester.widget<AnimatedContainer>(
        find.byKey(ValueKey('polyroute_nav_bubble_$tab')),
      );
      return container.decoration! as BoxDecoration;
    }

    expect(bubble('chat').shape, BoxShape.circle);
    expect(bubble('chat').color, tokens.colors.primary);
    expect(bubble('providers').color, Colors.transparent);

    // The pill floats with side margins instead of filling the full width.
    final size = tester.getSize(nav);
    final pillSize = tester.getSize(pill);
    expect(pillSize.width, lessThan(size.width));
    expect(pillSize.width, lessThanOrEqualTo(tokens.navigation.maxWidth));
    // The capsule hugs its content instead of stretching to the screen height.
    expect(pillSize.height, lessThan(80));
    expect(pillSize.height, greaterThan(44));

    final l10n = await AppLocalizations.delegate.load(const Locale('en'));

    await tester.tap(
      find.descendant(of: nav, matching: find.text(l10n.tabProviders)),
    );
    await tester.pumpAndSettle();

    expect(bubble('chat').color, Colors.transparent);
    expect(bubble('providers').color, tokens.colors.primary);
  });

  testWidgets('bottom navigation labels survive 200% text scaling', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2.0;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await _pumpAppAt(tester, const Size(360, 800));
    expect(find.byType(PolyRouteBottomNavBar), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings lists the core diagnostics entry', (tester) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    await _pumpAppAt(tester, const Size(400, 800));

    await tester.tap(find.text(l10n.tabSettings));
    await tester.pumpAndSettle();

    expect(find.text(l10n.settingsDefaultModel), findsOneWidget);
    expect(find.text(l10n.settingsDiagnostics), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
