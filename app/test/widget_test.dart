import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/app.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/ffi/core_providers.dart';
import 'package:polyroute/core/platform/external_browser.dart';
import 'package:polyroute/core/shell/polyroute_navigation.dart';
import 'package:polyroute/core/theme/polyroute_tokens.dart';
import 'package:polyroute/core/widgets/polyroute_page.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';
import 'package:url_launcher/url_launcher.dart';

class _FakeCoreBridge implements CoreBridge {
  _FakeCoreBridge({this.autoComplete = true, this.providerName = 'Cursor'});

  final bool autoComplete;
  final String providerName;
  final List<StreamController<EchoEventView>> controllers = [];
  bool connected = false;
  bool cursorEnabled = true;
  String? cursorPlan = 'Ultra';
  int completeCalls = 0;
  int fetchCalls = 0;
  ModelView? defaultModel;
  final Set<String> disabledModelIds = {};
  final List<String> sentTexts = [];
  final List<String> sentModelIds = [];
  List<String>? replyDeltas;
  bool manualChatStream = false;
  String? lastRequestId;
  int cancelCalls = 0;
  final List<StreamController<ChatEventView>> chatControllers = [];
  final List<ConversationView> conversations = [];
  final Map<String, List<ChatMessageView>> storedMessages = {};
  UsageSummaryView usage = const UsageSummaryView(
    requestCount: 0,
    successCount: 0,
    unknownCostCount: 0,
  );
  List<UsageRecordView> usageRecords = const [];
  List<UsageDayView> usageDays = const [];
  List<UsageBreakdownView> usageGroups = const [];
  static const providerId = 'prov-cursor';

  @override
  Future<HandshakeView> initialize(CoreInitRequest request) async {
    return handshake();
  }

  @override
  HandshakeView handshake() {
    return const HandshakeView(
      contractVersion: kCoreContractVersion,
      coreVersion: '0.1.0',
      schemaVersion: 12,
      capabilities: ['dev.echo', 'provider.subscription.cursor', 'chat.cursor'],
      initializedAtMs: 0,
    );
  }

  @override
  LifecycleAckView setLifecycle(CoreLifecycleState state) {
    return LifecycleAckView(state: state, accepted: true);
  }

  @override
  Future<AuthStartView> authStart({required String providerKind}) async {
    return const AuthStartView(
      authId: 'auth-1',
      authorizeUrl: 'https://cursor.com/loginDeepControl?uuid=test',
      expiresAtMs: 9999999999999,
      pollIntervalMs: 50,
    );
  }

  @override
  Future<AccountView> authComplete({required String authId}) async {
    completeCalls++;
    if (completeCalls == 1) {
      throw const CoreErrorView(
        code: 'auth.pending',
        category: CoreErrorCategory.auth,
        message: 'pending',
        retryable: true,
        diagnosticId: 'diag-pending',
      );
    }
    connected = true;
    return const AccountView(
      id: 'acct-1',
      providerId: providerId,
      label: 'dev@example.com',
      status: 'connected',
      hasSecret: true,
      createdAtMs: 1,
      updatedAtMs: 1,
    );
  }

  @override
  Future<void> authCancel({required String authId}) async {}

  @override
  Future<List<ProviderView>> providerList() async {
    final list = <ProviderView>[
      if (connected)
        ProviderView(
          id: providerId,
          kind: 'cursor',
          name: providerName,
          hasAccount: true,
          accountStatus: 'connected',
          modelCount: 2,
          enabled: cursorEnabled,
          planName: cursorPlan,
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      ...customProviders,
    ];
    return list;
  }

  @override
  Future<List<AccountView>> accountList({String? providerId}) async {
    final extra = extraAccounts[providerId] ?? const <AccountView>[];
    if (providerId == _FakeCoreBridge.providerId && connected) {
      return [
        const AccountView(
          id: 'acct-1',
          providerId: _FakeCoreBridge.providerId,
          label: 'dev@example.com',
          status: 'connected',
          hasSecret: true,
          secretHint: 'cur…test',
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
        ...extra,
      ];
    }
    if (providerId == 'prov-custom' && customProviders.isNotEmpty) {
      return [
        const AccountView(
          id: 'acct-custom',
          providerId: 'prov-custom',
          label: 'Relay',
          status: 'connected',
          hasSecret: true,
          secretHint: 'key…test',
          createdAtMs: 2,
          updatedAtMs: 2,
        ),
        ...extra,
      ];
    }
    return extra;
  }

  final Map<String, List<AccountView>> extraAccounts = {};
  int createdAccounts = 0;

  @override
  Future<AccountView> accountCreate({
    required String providerId,
    required String label,
    required String apiKey,
  }) async {
    final view = AccountView(
      id: 'acct-extra-${++createdAccounts}',
      providerId: providerId,
      label: label,
      status: 'connected',
      hasSecret: true,
      secretHint: 'key…extra',
      createdAtMs: 3,
      updatedAtMs: 3,
    );
    extraAccounts.putIfAbsent(providerId, () => []).add(view);
    return view;
  }

  @override
  Future<bool> accountDelete({required String accountId}) async {
    for (final entry in extraAccounts.entries) {
      final before = entry.value.length;
      entry.value.removeWhere((account) => account.id == accountId);
      if (entry.value.length != before) return true;
    }
    return false;
  }

  List<ProviderView> customProviders = [];
  bool failFetch = false;
  int probeCalls = 0;
  String? lastCreatedKind;

  @override
  Future<ProviderView> providerSetEnabled({
    required String providerId,
    required bool enabled,
  }) async {
    if (providerId == _FakeCoreBridge.providerId) {
      cursorEnabled = enabled;
      if (!enabled) defaultModel = null;
      return (await providerList()).first;
    }
    throw StateError('provider not found');
  }

  @override
  Future<ProviderView> providerRefreshPlan({required String providerId}) async {
    return (await providerList()).firstWhere(
      (provider) => provider.id == providerId,
    );
  }

  @override
  Future<PlanUsageView?> accountPlanUsage({required String accountId}) async {
    if (accountId != 'acct-1' || !connected) return null;
    return const PlanUsageView(
      spendCents: 23222,
      limitCents: 40000,
      remainingCents: 16778,
      totalPercent: 58.055,
      autoPercent: 12.5,
      apiPercent: 46.444,
    );
  }

  @override
  Future<ProviderView> providerCreate({
    required String name,
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
    required List<String> modelIds,
    String kind = 'custom',
  }) async {
    lastCreatedKind = kind;
    final view = ProviderView(
      id: 'prov-custom',
      kind: kind,
      name: name,
      protocol: protocol,
      baseUrl: baseUrl,
      hasAccount: true,
      accountStatus: 'connected',
      modelCount: modelIds.length,
      createdAtMs: 2,
      updatedAtMs: 2,
    );
    customProviders.add(view);
    return view;
  }

  @override
  Future<ProviderView> providerUpdate({
    required String providerId,
    required String name,
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
  }) async {
    final index = customProviders.indexWhere(
      (provider) => provider.id == providerId,
    );
    if (index < 0) throw StateError('provider not found');
    customProviders[index] = ProviderView(
      id: providerId,
      kind: 'custom',
      name: name,
      protocol: protocol,
      baseUrl: baseUrl,
      hasAccount: true,
      accountStatus: 'connected',
      modelCount: customProviders[index].modelCount,
      createdAtMs: 1,
      updatedAtMs: 2,
    );
    return customProviders[index];
  }

  @override
  Future<List<ModelView>> providerProbeModels({
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
  }) async {
    probeCalls++;
    return [
      const ModelView(
        providerId: '',
        modelId: 'gpt-local',
        displayName: 'Local GPT',
        supportsThinking: true,
        supportsImages: false,
        updatedAtMs: 1,
        contextTokenLimit: 128000,
        maxOutputTokens: 16000,
        inputPriceMicros: 2000000,
        outputPriceMicros: 10000000,
      ),
    ];
  }

  @override
  Future<int> providerTestModel({
    required String protocol,
    required String baseUrl,
    required String apiKey,
    required bool allowInsecureHttp,
    required String modelId,
  }) async {
    return 42;
  }

  @override
  Future<List<ModelView>> providerAddModels({
    required String providerId,
    required List<String> modelIds,
  }) async {
    return [
      for (final id in modelIds)
        ModelView(
          providerId: providerId,
          modelId: id,
          displayName: id,
          supportsThinking: false,
          supportsImages: false,
          updatedAtMs: 2,
        ),
    ];
  }

  @override
  Future<List<ModelView>> providerFetchModels({
    required String providerId,
  }) async {
    fetchCalls++;
    if (providerId == 'prov-custom') {
      if (failFetch) {
        throw const CoreErrorView(
          code: 'provider.auth_invalid',
          category: CoreErrorCategory.auth,
          message: '',
          retryable: false,
          diagnosticId: 'diag-custom',
        );
      }
      return [
        ModelView(
          providerId: providerId,
          modelId: 'gpt-local',
          displayName: 'Local GPT',
          supportsThinking: true,
          supportsImages: false,
          updatedAtMs: 2,
          contextTokenLimit: 128000,
          maxOutputTokens: 16000,
          inputPriceMicros: 2000000,
          outputPriceMicros: 10000000,
        ),
      ];
    }
    return _models(providerId);
  }

  @override
  Future<List<ModelView>> modelList({required String providerId}) async {
    return connected && fetchCalls > 0 ? _models(providerId) : const [];
  }

  List<ModelView> _models(String providerId) {
    ModelView model(String id, String name, {bool thinking = false}) {
      final gpt = id.startsWith('gpt-5');
      return ModelView(
        providerId: providerId,
        modelId: id,
        displayName: name,
        supportsThinking: thinking,
        supportsImages: true,
        updatedAtMs: 2,
        enabled: !disabledModelIds.contains(id),
        contextTokenLimit: gpt ? 200000 : null,
        contextTokenLimitMax: gpt ? 1000000 : null,
        priceMilli: gpt ? 2500 : null,
      );
    }

    return [
      model('claude-4-sonnet', 'Claude 4 Sonnet · Catalog suffix'),
      model(
        'claude-4-sonnet-thinking',
        'Claude 4 Sonnet Thinking',
        thinking: true,
      ),
      model(
        'claude-4-sonnet-low-thinking',
        'Claude 4 Sonnet Low Thinking',
        thinking: true,
      ),
      model(
        'claude-4-sonnet-high-thinking',
        'Claude 4 Sonnet High Thinking',
        thinking: true,
      ),
      model('gpt-5', 'gpt-5'),
      model('gpt-5-low', 'gpt-5 Low'),
      model('gpt-5-medium', 'gpt-5 Medium'),
      model('gpt-5-high', 'gpt-5 High'),
      model('gpt-5-high-fast', 'gpt-5 High Fast'),
      model('gpt-5-high-thinking', 'gpt-5 High Thinking', thinking: true),
    ];
  }

  @override
  Future<List<ModelView>> modelsSetEnabled({
    required String providerId,
    required List<String> modelIds,
    required bool enabled,
  }) async {
    if (enabled) {
      disabledModelIds.removeAll(modelIds);
    } else {
      disabledModelIds.addAll(modelIds);
      if (modelIds.contains(defaultModel?.modelId)) defaultModel = null;
    }
    return _models(providerId);
  }

  @override
  Future<ModelView?> defaultModelGet() async => defaultModel;

  @override
  Future<ModelView> defaultModelSet({
    required String providerId,
    required String modelId,
  }) async {
    final selected = _models(providerId)
        .firstWhere((model) => model.modelId == modelId);
    defaultModel = selected;
    return selected;
  }

  @override
  Future<List<ConversationView>> chatConversationList() async {
    return List<ConversationView>.unmodifiable(conversations);
  }

  @override
  Future<List<ChatMessageView>> chatMessageList({
    required String conversationId,
  }) async {
    return List<ChatMessageView>.unmodifiable(
      storedMessages[conversationId] ?? const [],
    );
  }

  @override
  Stream<ChatEventView> chatStream({
    String? conversationId,
    required String providerId,
    required String modelId,
    required String text,
    String? requestId,
  }) {
    lastRequestId = requestId;
    sentTexts.add(text);
    sentModelIds.add(modelId);
    if (manualChatStream) {
      final id = conversationId ?? 'conv-1';
      if (!conversations.any((item) => item.id == id)) {
        conversations.insert(
          0,
          ConversationView(
            id: id,
            title: text,
            providerId: providerId,
            modelId: modelId,
            createdAtMs: 1,
            updatedAtMs: 1,
          ),
        );
      }
      final controller = StreamController<ChatEventView>();
      chatControllers.add(controller);
      return controller.stream;
    }
    final id = conversationId ?? 'conv-1';
    if (!conversations.any((item) => item.id == id)) {
      conversations.insert(
        0,
        ConversationView(
          id: id,
          title: text,
          providerId: providerId,
          modelId: modelId,
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      );
    }
    final parts = replyDeltas ?? ['Hello from ', modelId];
    final reply = parts.join();
    storedMessages.putIfAbsent(id, () => []).addAll([
      ChatMessageView(
        seq: 1,
        conversationId: id,
        role: 'user',
        content: text,
        createdAtMs: 1,
      ),
      ChatMessageView(
        seq: 2,
        conversationId: id,
        role: 'assistant',
        content: reply,
        createdAtMs: 2,
        modelId: modelId,
        durationMs: 1200,
        inputTokens: 8,
        outputTokens: 16,
      ),
    ]);
    final events = <ChatEventView>[
      for (var i = 0; i < parts.length; i++)
        ChatEventView(
          seq: i + 1,
          conversationId: id,
          delta: parts[i],
          done: false,
        ),
      ChatEventView(
        seq: parts.length + 1,
        conversationId: id,
        delta: '',
        done: true,
        modelId: modelId,
        durationMs: 1200,
        inputTokens: 8,
        outputTokens: 16,
      ),
    ];
    return Stream<ChatEventView>.fromIterable(events);
  }

  @override
  bool chatCancel({required String requestId}) {
    cancelCalls += 1;
    return true;
  }

  @override
  Future<UsageSummaryView> usageSummary({
    required int fromMs,
    required int toMs,
  }) async => usage;

  @override
  Future<List<UsageRecordView>> usageRecordList({
    required int fromMs,
    required int toMs,
    required int limit,
    required int offset,
  }) async => usageRecords;

  @override
  Future<List<UsageDayView>> usageDaily({
    required int fromMs,
    required int toMs,
    required int tzOffsetMs,
  }) async => usageDays;

  @override
  Future<List<UsageBreakdownView>> usageBreakdown({
    required int fromMs,
    required int toMs,
    required String group,
  }) async => usageGroups;

  @override
  Stream<EchoEventView> echoStream({
    required String text,
    required int chunkSize,
    required int delayMs,
  }) {
    final controller = StreamController<EchoEventView>();
    controllers.add(controller);
    if (autoComplete) {
      unawaited(_emitAll(controller, text, chunkSize));
    }
    return controller.stream;
  }

  Future<void> _emitAll(
    StreamController<EchoEventView> controller,
    String text,
    int chunkSize,
  ) async {
    var seq = 1;
    final size = math.max(chunkSize, 1);
    for (var i = 0; i < text.length; i += size) {
      final end = math.min(i + size, text.length);
      controller.add(
        EchoEventView(seq: seq++, delta: text.substring(i, end), done: false),
      );
      await Future<void>.delayed(Duration.zero);
    }
    controller.add(EchoEventView(seq: seq, delta: '', done: true));
    await controller.close();
  }
}

Widget _buildApp(CoreBridge bridge, {List<Uri>? openedUrls}) {
  return ProviderScope(
    overrides: [
      coreBridgeProvider.overrideWithValue(bridge),
      if (openedUrls != null)
        externalBrowserProvider.overrideWithValue((uri) async {
          openedUrls.add(uri);
          return true;
        }),
    ],
    child: const PolyRouteApp(),
  );
}

// Keep the launcher import referenced when tests do not override the opener.
// ignore: unused_element
Future<bool> _unusedLauncher(Uri uri) =>
    launchUrl(uri, mode: LaunchMode.externalApplication);

Future<void> _openDiagnostics(
  WidgetTester tester,
  AppLocalizations l10n,
) async {
  await tester.tap(find.text(l10n.tabSettings));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(l10n.settingsDiagnostics));
  await tester.pumpAndSettle();
  await tester.tap(find.text(l10n.settingsDiagnostics));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows handshake values from Core', (tester) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final bridge = _FakeCoreBridge();

    await tester.pumpWidget(_buildApp(bridge));
    await tester.pumpAndSettle();
    await _openDiagnostics(tester, l10n);

    expect(find.text(l10n.m1SkeletonTitle), findsOneWidget);
    expect(find.text(kCoreContractVersion), findsOneWidget);
    expect(find.text('0.1.0'), findsOneWidget);
    expect(find.textContaining('dev.echo'), findsOneWidget);
  });

  testWidgets('streams echo chunks into the output panel', (tester) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final bridge = _FakeCoreBridge();

    await tester.pumpWidget(_buildApp(bridge));
    await tester.pumpAndSettle();
    await _openDiagnostics(tester, l10n);

    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pump();
    await tester.tap(find.text(l10n.echoSendButton));
    await tester.pumpAndSettle();

    expect(find.textContaining('Hello', findRichText: true), findsOneWidget);
    expect(find.text(l10n.echoStatusDone), findsOneWidget);
    expect(find.text(l10n.echoChunkCount(2)), findsOneWidget);
  });

  testWidgets('stops streaming and keeps partial output', (tester) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final bridge = _FakeCoreBridge(autoComplete: false);

    await tester.pumpWidget(_buildApp(bridge));
    await tester.pumpAndSettle();
    await _openDiagnostics(tester, l10n);

    await tester.enterText(find.byType(TextField), 'Hello');
    await tester.pump();
    await tester.tap(find.text(l10n.echoSendButton));
    await tester.pump();

    expect(bridge.controllers, hasLength(1));
    bridge.controllers.single.add(
      const EchoEventView(seq: 1, delta: 'Hel', done: false),
    );
    await tester.pump();
    expect(find.textContaining('Hel', findRichText: true), findsOneWidget);

    await tester.ensureVisible(find.text(l10n.echoStopButton));
    await tester.pump();
    await tester.tap(find.text(l10n.echoStopButton));
    await tester.pump();
    expect(find.text(l10n.echoStatusStopped), findsOneWidget);

    bridge.controllers.single.add(
      const EchoEventView(seq: 2, delta: 'lo', done: false),
    );
    await tester.pump();
    expect(find.textContaining('Hello', findRichText: true), findsNothing);
    expect(find.textContaining('Hel', findRichText: true), findsOneWidget);

    unawaited(bridge.controllers.single.close());
  });

  testWidgets('connects Cursor and manages model availability end to end', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final bridge = _FakeCoreBridge();
    final opened = <Uri>[];
    await tester.pumpWidget(_buildApp(bridge, openedUrls: opened));
    await tester.pumpAndSettle();

    await tester.tap(find.text(l10n.tabProviders));
    await tester.pumpAndSettle();
    expect(find.text(l10n.providersEmptyTitle), findsOneWidget);

    final addProvider = find.widgetWithText(
      OutlinedButton,
      l10n.providersAddAction,
    );
    expect(addProvider, findsOneWidget);
    final pageTitle = find.descendant(
      of: find.ancestor(of: addProvider, matching: find.byType(PolyRoutePage)),
      matching: find.text(l10n.providersTitle),
    );
    expect(pageTitle, findsOneWidget);
    final titleRect = tester.getRect(pageTitle);
    final addRect = tester.getRect(addProvider);
    final pageRect = tester.getRect(
      find.ancestor(of: addProvider, matching: find.byType(PolyRoutePage)),
    );
    expect(addRect.top, greaterThanOrEqualTo(titleRect.bottom));
    expect(addRect.center.dx, greaterThan(pageRect.center.dx));
    expect(addRect.height, lessThan(44));
    expect(addRect.height, greaterThanOrEqualTo(32));
    final addButton = tester.widget<OutlinedButton>(addProvider);
    expect(
      addButton.style?.backgroundColor?.resolve(const <WidgetState>{}),
      PolyRouteColors.dark.primary,
    );
    await tester.tap(addProvider);
    await tester.pumpAndSettle();
    expect(find.text(l10n.providersQuickAddTitle), findsOneWidget);
    expect(find.text(l10n.providersQuickAddSubscription), findsOneWidget);
    expect(find.text(l10n.providersQuickAddApi), findsOneWidget);
    expect(find.text(l10n.providersCursorName), findsOneWidget);
    final customAdd = find.byKey(const ValueKey('quick_add_custom'));
    expect(customAdd, findsOneWidget);
    expect(find.text(l10n.providersCustomAddAction), findsOneWidget);
    final customButton = tester.widget<OutlinedButton>(customAdd);
    expect(
      customButton.style?.backgroundColor?.resolve(const <WidgetState>{}),
      PolyRouteColors.dark.primary,
    );
    final customRect = tester.getRect(customAdd);
    final addPageRect = tester.getRect(
      find.ancestor(of: customAdd, matching: find.byType(PolyRoutePage)),
    );
    expect(customRect.center.dx, greaterThan(addPageRect.center.dx));
    final messageRect = tester.getRect(
      find.text(l10n.providersQuickAddMessage),
    );
    expect(messageRect.center.dy, closeTo(customRect.center.dy, 8));
    expect(messageRect.right, lessThanOrEqualTo(customRect.left));
    expect(
      customRect.bottom,
      lessThan(
        tester.getRect(find.text(l10n.providersQuickAddSubscription)).top,
      ),
    );
    expect(find.text(l10n.providersCursorSubtitle), findsNothing);
    final cursorItem = find.byKey(const ValueKey('quick_add_cursor'));
    expect(cursorItem, findsOneWidget);
    final cursorRect = tester.getRect(cursorItem);
    final quickAddRect = tester.getRect(
      find.ancestor(of: cursorItem, matching: find.byType(PolyRoutePage)),
    );
    expect(cursorRect.center.dx, lessThan(quickAddRect.center.dx));
    expect(cursorRect.width, lessThan(quickAddRect.width / 2));
    await tester.tap(find.byKey(const ValueKey('quick_add_cursor')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.providersExperimentalBody), findsOneWidget);
    await tester.tap(find.text(l10n.providersExperimentalContinue));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(opened, hasLength(1));
    expect(opened.single.host, 'cursor.com');
    expect(find.text(l10n.providersAuthWaitingTitle), findsOneWidget);

    // First poll is pending, second resolves the account and fetches models.
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pumpAndSettle();

    expect(bridge.connected, isTrue);
    expect(bridge.fetchCalls, 1);
    expect(addProvider, findsOneWidget);
    expect(find.text(l10n.providersSubscriptionTag), findsOneWidget);
    expect(
      find.text(l10n.providersSubscriptionSummary('dev@example.com', 2)),
      findsOneWidget,
    );
    expect(find.text('Ultra'), findsOneWidget);
    expect(find.text('cur…test'), findsNothing);
    final toggle = find.byKey(const ValueKey('provider_enabled_prov-cursor'));
    expect(toggle, findsOneWidget);
    expect(tester.getRect(toggle).height, lessThan(40));
    expect(
      tester.getRect(toggle).center.dx,
      greaterThan(tester.getRect(find.text('Ultra')).center.dx),
    );
    final chevron = find.descendant(
      of: find.byKey(const ValueKey('prov-cursor')),
      matching: find.byIcon(LucideIcons.chevronRight),
    );
    expect(chevron, findsOneWidget);
    expect(
      tester.getRect(chevron).left,
      greaterThan(tester.getRect(toggle).right),
    );
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(bridge.cursorEnabled, isFalse);
    expect(find.byKey(const ValueKey('prov-cursor')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('provider_details_prov-cursor')),
      findsNothing,
    );
  });

  testWidgets('shows provider names in the chat model selector', (
    tester,
  ) async {
    final bridge = _FakeCoreBridge(providerName: 'Work Cursor')
      ..connected = true
      ..fetchCalls = 1;
    await bridge.defaultModelSet(
      providerId: _FakeCoreBridge.providerId,
      modelId: 'claude-4-sonnet',
    );
    await tester.pumpWidget(_buildApp(bridge));
    await tester.pumpAndSettle();

    final selector = find.byKey(const ValueKey('chat_model_selector'));
    expect(
      find.text('Claude 4 Sonnet·Work Cursor').hitTestable(),
      findsOneWidget,
    );
    await tester.tap(selector);
    await tester.pumpAndSettle();
    await tester.tap(find.text('gpt-5 @ 200k·Work Cursor').hitTestable());
    await tester.pumpAndSettle();

    expect(find.text('gpt-5 @ 200k·Work Cursor').hitTestable(), findsOneWidget);
    expect(bridge.defaultModel?.modelId, 'gpt-5');
  });

  testWidgets('starts first conversation with the default model', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final bridge = _FakeCoreBridge()
      ..connected = true
      ..fetchCalls = 1
      ..defaultModel = ModelView(
        providerId: _FakeCoreBridge.providerId,
        modelId: 'claude-4-sonnet',
        displayName: 'Claude 4 Sonnet',
        supportsThinking: true,
        supportsImages: true,
        updatedAtMs: 2,
      );
    await tester.pumpWidget(_buildApp(bridge));
    await tester.pumpAndSettle();

    expect(find.text(l10n.chatEmptyTitle), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('chat_composer_input')),
      'Hello',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chat_send_button')));
    await tester.pumpAndSettle();

    expect(bridge.sentTexts, ['Hello']);
    expect(bridge.sentModelIds, ['claude-4-sonnet']);
    expect(find.textContaining('Hello from claude-4-sonnet'), findsOneWidget);
    expect(find.text(l10n.chatAssistantRole), findsOneWidget);
    expect(find.text(l10n.chatYouRole), findsNothing);
    expect(find.byKey(const ValueKey('chat_message_bubble')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat_message_time')), findsOneWidget);
    expect(
      find.ancestor(
        of: find.textContaining('Hello from claude-4-sonnet'),
        matching: find.byKey(const ValueKey('chat_message_bubble')),
      ),
      findsNothing,
    );
    expect(find.byIcon(LucideIcons.plus), findsNothing);
    expect(find.byKey(const ValueKey('chat_message_meta')), findsOneWidget);
    expect(find.textContaining('Claude 4 Sonnet·Cursor'), findsWidgets);
    expect(find.textContaining('1.2s'), findsOneWidget);
    expect(find.textContaining('8 in'), findsOneWidget);
    expect(find.textContaining('16 out'), findsOneWidget);
  });

  testWidgets('renders assistant markdown with code blocks and links', (
    tester,
  ) async {
    final bridge = _FakeCoreBridge()
      ..connected = true
      ..fetchCalls = 1
      ..replyDeltas = [
        '## Summary\n\n',
        'This is **bold** and `inline`.\n\n',
        '```dart\nvoid main() {}\n```\n\n',
        '[Docs](https://example.com)\n',
      ]
      ..defaultModel = ModelView(
        providerId: _FakeCoreBridge.providerId,
        modelId: 'claude-4-sonnet',
        displayName: 'Claude 4 Sonnet',
        supportsThinking: true,
        supportsImages: true,
        updatedAtMs: 2,
      );
    final openedUrls = <Uri>[];
    await tester.pumpWidget(_buildApp(bridge, openedUrls: openedUrls));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('chat_composer_input')),
      'Render markdown',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chat_send_button')));
    await tester.pumpAndSettle();

    expect(find.byType(MarkdownBody), findsOneWidget);
    expect(
      find.byKey(const ValueKey('chat_markdown_code_block')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('chat_markdown_copy_code')),
      findsOneWidget,
    );
    expect(find.textContaining('**bold**'), findsNothing);
    expect(find.textContaining('This is bold and inline.'), findsOneWidget);
    expect(find.textContaining('void main() {}'), findsOneWidget);

    final docs = find.textContaining('Docs');
    expect(docs, findsOneWidget);
    await tester.tap(docs);
    await tester.pump();
    expect(openedUrls, [Uri.parse('https://example.com')]);
  });

  testWidgets('groups model variants and adjusts thinking level in chat', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final bridge = _FakeCoreBridge()
      ..connected = true
      ..fetchCalls = 1
      ..defaultModel = ModelView(
        providerId: _FakeCoreBridge.providerId,
        modelId: 'claude-4-sonnet',
        displayName: 'Claude 4 Sonnet',
        supportsThinking: true,
        supportsImages: true,
        updatedAtMs: 2,
      );
    await tester.pumpWidget(_buildApp(bridge));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('chat_thinking_selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.chatThinkingHigh).last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('chat_composer_input')),
      'Think hard',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chat_send_button')));
    await tester.pumpAndSettle();

    expect(bridge.sentModelIds, ['claude-4-sonnet-high-thinking']);
  });

  testWidgets('keeps chat selectors and send action inside one input bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final bridge = _FakeCoreBridge()
      ..connected = true
      ..fetchCalls = 1
      ..defaultModel = ModelView(
        providerId: _FakeCoreBridge.providerId,
        modelId: 'claude-4-sonnet',
        displayName: 'Claude 4 Sonnet',
        supportsThinking: true,
        supportsImages: true,
        updatedAtMs: 2,
      );
    await tester.pumpWidget(_buildApp(bridge));
    await tester.pumpAndSettle();

    final composer = find.byKey(const ValueKey('chat_composer'));
    expect(composer, findsOneWidget);
    for (final key in const [
      'chat_composer_input',
      'chat_model_selector',
      'chat_thinking_selector',
      'chat_send_button',
    ]) {
      expect(
        find.descendant(of: composer, matching: find.byKey(ValueKey(key))),
        findsOneWidget,
      );
    }

    final scroll = find.descendant(
      of: find.byType(PolyRoutePage),
      matching: find.byType(SingleChildScrollView),
    );
    final composerRect = tester.getRect(composer);
    expect(tester.getRect(scroll).bottom, lessThanOrEqualTo(composerRect.top));
    expect(
      composerRect.bottom,
      lessThanOrEqualTo(
        tester.getRect(find.byKey(PolyRouteBottomNavBar.zoneKey)).top,
      ),
    );

    for (final key in const ['chat_model_selector', 'chat_thinking_selector']) {
      final trigger = find.byKey(ValueKey(key));
      final triggerRect = tester.getRect(trigger);
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      final items = find.byType(MenuItemButton);
      expect(items, findsWidgets);
      for (final element in items.evaluate()) {
        final box = element.renderObject! as RenderBox;
        final rect = box.localToGlobal(Offset.zero) & box.size;
        expect(rect.overlaps(triggerRect), isFalse);
      }
      await tester.tapAt(const Offset(380, 80));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('follows streamed output at bottom until the user scrolls up', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final bridge = _FakeCoreBridge()
      ..connected = true
      ..fetchCalls = 1
      ..manualChatStream = true
      ..defaultModel = ModelView(
        providerId: _FakeCoreBridge.providerId,
        modelId: 'claude-4-sonnet',
        displayName: 'Claude 4 Sonnet',
        supportsThinking: true,
        supportsImages: true,
        updatedAtMs: 2,
      );
    await tester.pumpWidget(_buildApp(bridge));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('chat_composer_input')),
      'Start',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chat_send_button')));
    await tester.pump();
    final stream = bridge.chatControllers.single;
    addTearDown(stream.close);
    var seq = 1;

    stream.add(
      ChatEventView(
        seq: seq++,
        conversationId: 'conv-1',
        delta: List.generate(30, (i) => 'Line $i').join('\n\n'),
        done: false,
      ),
    );
    await tester.pump();
    await tester.pump();

    final scrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byType(SingleChildScrollView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final position = scrollable.position;
    expect(position.maxScrollExtent, greaterThan(100));
    expect(position.pixels, closeTo(position.maxScrollExtent, 1));

    await tester.drag(find.byType(SingleChildScrollView), const Offset(0, 300));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(position.pixels, lessThan(position.maxScrollExtent - 48));
    final before = position.pixels;

    stream.add(
      ChatEventView(
        seq: seq++,
        conversationId: 'conv-1',
        delta: List.generate(12, (i) => 'Extra line $i').join('\n\n'),
        done: false,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(position.maxScrollExtent, greaterThan(before + 48));
    expect(position.pixels, closeTo(before, 1));

    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    stream.add(
      ChatEventView(
        seq: seq++,
        conversationId: 'conv-1',
        delta: '\n\nFollowed line.',
        done: true,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(position.pixels, closeTo(position.maxScrollExtent, 1));
  });

  testWidgets('keeps reasoning collapsed until the summary is tapped', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final bridge = _FakeCoreBridge()
      ..connected = true
      ..fetchCalls = 1
      ..manualChatStream = true
      ..defaultModel = ModelView(
        providerId: _FakeCoreBridge.providerId,
        modelId: 'claude-4-sonnet',
        displayName: 'Claude 4 Sonnet',
        supportsThinking: true,
        supportsImages: true,
        updatedAtMs: 2,
      );
    await tester.pumpWidget(_buildApp(bridge));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('chat_composer_input')),
      'Why',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chat_send_button')));
    await tester.pump();
    final stream = bridge.chatControllers.single;
    addTearDown(stream.close);
    stream.add(
      const ChatEventView(
        seq: 1,
        conversationId: 'conv-1',
        delta: '',
        done: false,
        thinkingDelta: 'Check the premise',
      ),
    );
    await tester.pump();

    expect(find.text(l10n.chatReasoning), findsOneWidget);
    expect(find.text('Check the premise'), findsNothing);
    expect(find.text(l10n.chatSending), findsNothing);

    await tester.tap(find.byKey(const ValueKey('chat_reasoning_toggle')));
    await tester.pump();
    expect(find.text('Check the premise'), findsOneWidget);

    stream.add(
      const ChatEventView(
        seq: 2,
        conversationId: 'conv-1',
        delta: 'Because.',
        done: false,
      ),
    );
    stream.add(
      const ChatEventView(
        seq: 3,
        conversationId: 'conv-1',
        delta: '',
        done: true,
        thinkingDurationMs: 1200,
      ),
    );
    await tester.pump();

    expect(find.textContaining('Because.'), findsOneWidget);
    expect(find.text(l10n.chatReasoningDuration('1.2')), findsOneWidget);
  });

  testWidgets('stops an in-flight chat and keeps the partial reply', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final bridge = _FakeCoreBridge()
      ..connected = true
      ..fetchCalls = 1
      ..manualChatStream = true
      ..defaultModel = ModelView(
        providerId: _FakeCoreBridge.providerId,
        modelId: 'claude-4-sonnet',
        displayName: 'Claude 4 Sonnet',
        supportsThinking: true,
        supportsImages: true,
        updatedAtMs: 2,
      );
    await tester.pumpWidget(_buildApp(bridge));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('chat_composer_input')),
      'Stop me',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('chat_send_button')));
    await tester.pump();
    final stream = bridge.chatControllers.single;
    addTearDown(stream.close);

    stream.add(
      const ChatEventView(
        seq: 1,
        conversationId: 'conv-1',
        delta: 'Partial reply',
        done: false,
      ),
    );
    await tester.pump();
    expect(find.text('Partial reply'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('chat_stop_button')));
    await tester.pump();
    expect(bridge.cancelCalls, 1);
    expect(bridge.lastRequestId, isNotNull);

    stream.add(
      const ChatEventView(
        seq: 2,
        conversationId: 'conv-1',
        delta: '',
        done: true,
        errorCode: 'chat.cancelled',
      ),
    );
    await tester.pump();
    expect(find.text('Partial reply'), findsOneWidget);
    expect(find.text(l10n.chatStopped), findsOneWidget);
    expect(find.text(l10n.errorChatCancelled), findsNothing);
    expect(find.byKey(const ValueKey('chat_send_button')), findsOneWidget);
  });

  testWidgets('directs users to Providers when no models are available', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final bridge = _FakeCoreBridge();
    await tester.pumpWidget(_buildApp(bridge));
    await tester.pumpAndSettle();

    expect(find.text(l10n.chatNoEnabledModelsTitle), findsOneWidget);
    expect(find.text(l10n.chatGoProviders), findsOneWidget);
    await tester.tap(find.text(l10n.chatGoProviders));
    await tester.pumpAndSettle();
    expect(find.text(l10n.providersEmptyTitle), findsOneWidget);
  });

  testWidgets('displays fetched models separately from manual model ids', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final bridge = _FakeCoreBridge();
    await tester.pumpWidget(_buildApp(bridge));
    await tester.pumpAndSettle();

    await tester.tap(find.text(l10n.tabProviders));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(OutlinedButton, l10n.providersAddAction),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('quick_add_custom')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const ValueKey('custom_provider_name')),
      'Relay',
    );
    await tester.enterText(
      find.byKey(const ValueKey('custom_provider_base_url')),
      'https://relay.example.com/v1',
    );
    await tester.tap(find.byKey(const ValueKey('custom_provider_fetch')));
    await tester.pumpAndSettle();

    final models = tester.widget<TextField>(
      find.byKey(const ValueKey('custom_provider_models')),
    );
    expect(models.controller?.text, isEmpty);
    expect(
      find.byKey(const ValueKey('custom_provider_fetched_gpt-local')),
      findsOneWidget,
    );
    expect(find.text(l10n.providersCustomFetchedModels), findsOneWidget);
    expect(find.text('Local GPT'), findsOneWidget);
    expect(
      find.text('gpt-local · 128k · \$2 / \$10'),
      findsOneWidget,
    );
  });

  testWidgets('shows recorded usage and hides an unknown cost', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final bridge = _FakeCoreBridge()
      ..usage = const UsageSummaryView(
        requestCount: 1,
        successCount: 1,
        unknownCostCount: 1,
        inputTokens: 12,
        outputTokens: 8,
        cacheReadTokens: 3,
      )
      ..usageDays = [
        UsageDayView(
          dayStartMs: DateTime.now().millisecondsSinceEpoch,
          requestCount: 1,
          inputTokens: 12,
          outputTokens: 8,
          cacheReadTokens: 3,
        ),
      ]
      ..usageGroups = const [
        UsageBreakdownView(
          key: 'prov-cursor',
          label: 'Cursor',
          requestCount: 1,
          inputTokens: 12,
          outputTokens: 8,
          cacheReadTokens: 3,
        ),
      ]
      ..usageRecords = [
        UsageRecordView(
          id: 'use-1',
          conversationId: 'conv-1',
          providerId: 'prov-cursor',
          providerName: 'Cursor',
          modelId: 'claude-4-sonnet',
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
          status: 'ok',
          inputTokens: 12,
          outputTokens: 8,
        ),
      ];
    await tester.pumpWidget(_buildApp(bridge));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.tabUsage));
    await tester.pumpAndSettle();

    expect(find.text(l10n.usageEmptyTitle), findsNothing);
    expect(find.text('Cursor · claude-4-sonnet'), findsOneWidget);
    expect(find.text(l10n.usageUnknownCost), findsOneWidget);
    expect(find.text(l10n.usageUnknownValue), findsWidgets);
    expect(find.text(l10n.usageCacheReads), findsOneWidget);
    expect(find.text(l10n.usageTrend), findsOneWidget);
    expect(find.text(l10n.usageBreakdown), findsOneWidget);
    expect(find.text('Cursor'), findsWidgets);
  });

  testWidgets(
    'adds a custom provider and keeps manual models on fetch failure',
    (tester) async {
      final l10n = await AppLocalizations.delegate.load(const Locale('en'));
      final bridge = _FakeCoreBridge()..failFetch = true;
      await tester.pumpWidget(_buildApp(bridge));
      await tester.pumpAndSettle();

      await tester.tap(find.text(l10n.tabProviders));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(OutlinedButton, l10n.providersAddAction),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('quick_add_custom')));
      await tester.pumpAndSettle();
      expect(find.text(l10n.providersCustomTitle), findsOneWidget);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(
        tester
            .getSemantics(
              find.byKey(const ValueKey('custom_protocol_openai_chat')),
            )
            .flagsCollection
            .isSelected
            .toString(),
        'Tristate.isTrue',
      );
      await tester.tap(find.byKey(const ValueKey('custom_protocol_gemini')));
      await tester.pump();
      expect(
        tester
            .getSemantics(find.byKey(const ValueKey('custom_protocol_gemini')))
            .flagsCollection
            .isSelected
            .toString(),
        'Tristate.isTrue',
      );
      await tester.tap(
        find.byKey(const ValueKey('custom_protocol_openai_chat')),
      );
      await tester.pump();

      await tester.enterText(
        find.byKey(const ValueKey('custom_provider_name')),
        'Relay',
      );
      await tester.enterText(
        find.byKey(const ValueKey('custom_provider_base_url')),
        'https://relay.example.com/v1',
      );
      await tester.enterText(
        find.byKey(const ValueKey('custom_provider_api_key')),
        'fake-key',
      );
      await tester.enterText(
        find.byKey(const ValueKey('custom_provider_models')),
        'gpt-local',
      );
      await tester.tap(find.byKey(const ValueKey('custom_provider_fetch')));
      await tester.pumpAndSettle();
      expect(bridge.probeCalls, 1);
      final models = tester.widget<TextField>(
        find.byKey(const ValueKey('custom_provider_models')),
      );
      expect(models.controller?.text, 'gpt-local');
      expect(
        find.byKey(const ValueKey('custom_provider_fetched_gpt-local')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('custom_provider_save')));
      await tester.pumpAndSettle();
      expect(bridge.customProviders, hasLength(1));
      expect(
        find.byKey(const ValueKey('custom_provider_error')),
        findsOneWidget,
      );
      final saveManual = find.byKey(
        const ValueKey('custom_provider_save_manual'),
      );
      await tester.ensureVisible(saveManual);
      await tester.pumpAndSettle();
      await tester.tap(saveManual);
      await tester.pumpAndSettle();
      expect(find.text('key…test'), findsOneWidget);
      expect(find.text(l10n.providersSubscriptionTag), findsNothing);
    },
  );

  testWidgets('adds the ChatGPT API key preset from quick add', (tester) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final bridge = _FakeCoreBridge();
    await tester.pumpWidget(_buildApp(bridge));
    await tester.pumpAndSettle();

    await tester.tap(find.text(l10n.tabProviders));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(OutlinedButton, l10n.providersAddAction),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('quick_add_chatgpt')), findsOneWidget);
    expect(find.text(l10n.providersChatGptName), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('quick_add_chatgpt')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.providersChatGptName), findsWidgets);
    final name = tester.widget<TextField>(
      find.byKey(const ValueKey('custom_provider_name')),
    );
    final baseUrl = tester.widget<TextField>(
      find.byKey(const ValueKey('custom_provider_base_url')),
    );
    expect(name.controller?.text, 'ChatGPT');
    expect(baseUrl.controller?.text, 'https://api.openai.com/v1');
    expect(find.text(l10n.providersChatGptApiKeyHint), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('custom_provider_save')));
    await tester.pumpAndSettle();
    expect(
      find.text(l10n.providersPresetApiKeyRequired('ChatGPT')),
      findsOneWidget,
    );
    expect(bridge.customProviders, isEmpty);

    await tester.enterText(
      find.byKey(const ValueKey('custom_provider_api_key')),
      'fake-openai-key',
    );
    await tester.tap(find.byKey(const ValueKey('custom_provider_save')));
    await tester.pumpAndSettle();

    expect(bridge.lastCreatedKind, 'chatgpt');
    expect(bridge.customProviders, hasLength(1));
    expect(bridge.customProviders.single.kind, 'chatgpt');
    expect(find.text(l10n.providersChatGptName), findsOneWidget);
    expect(find.text(l10n.providersSubscriptionTag), findsNothing);
  });

  testWidgets('adds built-in API key presets from quick add', (tester) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final bridge = _FakeCoreBridge();
    await tester.pumpWidget(_buildApp(bridge));
    await tester.pumpAndSettle();

    await tester.tap(find.text(l10n.tabProviders));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(OutlinedButton, l10n.providersAddAction),
    );
    await tester.pumpAndSettle();

    final anthropicItem = find.byKey(const ValueKey('quick_add_anthropic'));
    await tester.ensureVisible(anthropicItem);
    await tester.pumpAndSettle();
    await tester.tap(anthropicItem);
    await tester.pumpAndSettle();

    final name = tester.widget<TextField>(
      find.byKey(const ValueKey('custom_provider_name')),
    );
    final baseUrl = tester.widget<TextField>(
      find.byKey(const ValueKey('custom_provider_base_url')),
    );
    expect(name.controller?.text, 'Anthropic');
    expect(baseUrl.controller?.text, 'https://api.anthropic.com');
    expect(find.text(l10n.providersPresetApiKeyHint), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('custom_provider_save')));
    await tester.pumpAndSettle();
    expect(
      find.text(l10n.providersPresetApiKeyRequired('Anthropic')),
      findsOneWidget,
    );
    expect(bridge.customProviders, isEmpty);

    await tester.enterText(
      find.byKey(const ValueKey('custom_provider_api_key')),
      'fake-anthropic-key',
    );
    await tester.tap(find.byKey(const ValueKey('custom_provider_save')));
    await tester.pumpAndSettle();
    expect(bridge.lastCreatedKind, 'anthropic');
    expect(bridge.customProviders.single.kind, 'anthropic');
    expect(bridge.customProviders.single.protocol, 'anthropic_messages');
    expect(bridge.customProviders.single.baseUrl, 'https://api.anthropic.com');

    // Local presets allow an empty key and explain the cleartext endpoint.
    bridge.customProviders.clear();
    await tester.tap(
      find.widgetWithText(OutlinedButton, l10n.providersAddAction),
    );
    await tester.pumpAndSettle();
    final ollamaItem = find.byKey(const ValueKey('quick_add_ollama'));
    await tester.ensureVisible(ollamaItem);
    await tester.pumpAndSettle();
    await tester.tap(ollamaItem);
    await tester.pumpAndSettle();
    final ollamaBaseUrl = tester.widget<TextField>(
      find.byKey(const ValueKey('custom_provider_base_url')),
    );
    expect(ollamaBaseUrl.controller?.text, 'http://localhost:11434/v1');
    expect(find.text(l10n.providersCustomApiKeyHint), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('custom_provider_save')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.providersCleartextTitle), findsOneWidget);
    await tester.tap(find.text(l10n.providersCleartextContinue));
    await tester.pumpAndSettle();
    expect(bridge.lastCreatedKind, 'ollama');
    expect(bridge.customProviders, hasLength(1));
    expect(bridge.customProviders.single.kind, 'ollama');
  });

  testWidgets('opens provider detail to manage accounts and models', (
    tester,
  ) async {
    final l10n = await AppLocalizations.delegate.load(const Locale('en'));
    final bridge = _FakeCoreBridge()
      ..connected = true
      ..fetchCalls = 1
      ..customProviders = [
        const ProviderView(
          id: 'prov-custom',
          kind: 'custom',
          name: 'Relay',
          protocol: 'openai_chat',
          baseUrl: 'https://relay.example.com/v1',
          hasAccount: true,
          accountStatus: 'connected',
          modelCount: 1,
          createdAtMs: 1,
          updatedAtMs: 1,
        ),
      ];
    final opened = <Uri>[];
    await tester.pumpWidget(_buildApp(bridge, openedUrls: opened));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.tabProviders));
    await tester.pumpAndSettle();

    // Cursor card opens the detail page and toggles model availability.
    await tester.tap(find.byKey(const ValueKey('prov-cursor')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('provider_detail_prov-cursor')),
      findsOneWidget,
    );
    expect(find.text(l10n.providersAccountsTitle), findsOneWidget);
    expect(
      find.byKey(const ValueKey('account_plan_usage_acct-1')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('provider_account_acct-1')),
        matching: find.textContaining(l10n.providersPlanUsagePercent(58)),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Auto '), findsNothing);
    expect(find.textContaining('\$167.78'), findsOneWidget);
    expect(find.text(l10n.providersModelsTitle(2)), findsOneWidget);
    expect(find.text('gpt-5 @ 200k'), findsOneWidget);
    expect(find.text(l10n.providersModelPriceTag('2.5')), findsOneWidget);
    final modelToggle = find.byKey(
      const ValueKey('provider_model_gpt-5@200000'),
    );
    expect(modelToggle, findsOneWidget);
    expect(tester.widget<Switch>(modelToggle).value, isTrue);
    await tester.ensureVisible(modelToggle);
    await tester.pumpAndSettle();
    await tester.tap(modelToggle);
    await tester.pumpAndSettle();
    expect(bridge.disabledModelIds, contains('gpt-5'));
    expect(bridge.disabledModelIds, contains('gpt-5-high-thinking'));

    // Cursor add-account reuses the experimental confirmation and auth flow.
    await tester.tap(find.byKey(const ValueKey('provider_add_account')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.providersExperimentalBody), findsOneWidget);
    await tester.tap(find.text(l10n.providersExperimentalContinue));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(opened, hasLength(1));
    expect(opened.single.host, 'cursor.com');
    expect(find.text(l10n.providersAuthWaitingTitle), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pumpAndSettle();
    expect(find.text(l10n.providersAuthWaitingTitle), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Custom provider: add and delete a key account, save configuration.
    await tester.tap(find.byKey(const ValueKey('prov-custom')));
    await tester.pumpAndSettle();
    expect(find.textContaining('key…test'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('account_plan_usage_acct-custom')),
      findsNothing,
    );
    final baseDelete = tester.widget<IconButton>(
      find.byKey(const ValueKey('account_delete_acct-custom')),
    );
    expect(baseDelete.onPressed, isNull);
    await tester.tap(find.byKey(const ValueKey('provider_add_account')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('account_add_confirm')));
    await tester.pump();
    expect(find.text(l10n.providersAddAccountMissing), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('account_label_field')),
      'Backup',
    );
    await tester.enterText(
      find.byKey(const ValueKey('account_key_field')),
      'sk-test-secret',
    );
    await tester.tap(find.byKey(const ValueKey('account_add_confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Backup'), findsOneWidget);
    expect(find.text('sk-test-secret'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('account_delete_acct-extra-1')));
    await tester.pumpAndSettle();
    expect(find.text(l10n.providersDeleteAccountTitle), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('account_delete_confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Backup'), findsNothing);
    expect(find.text('Relay'), findsWidgets);

    final nameField = find.byKey(const ValueKey('detail_provider_name'));
    await tester.ensureVisible(nameField);
    await tester.enterText(nameField, 'Relay Two');
    await tester.tap(find.byKey(const ValueKey('detail_provider_save')));
    await tester.pumpAndSettle();
    expect(bridge.customProviders.first.name, 'Relay Two');
    expect(find.text(l10n.providersSaved), findsOneWidget);
  });
}
