import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/app.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/ffi/core_providers.dart';
import 'package:polyroute/core/platform/external_browser.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';
import 'package:url_launcher/url_launcher.dart';

class _FakeCoreBridge implements CoreBridge {
  _FakeCoreBridge({this.autoComplete = true, this.providerName = 'Cursor'});

  final bool autoComplete;
  final String providerName;
  final List<StreamController<EchoEventView>> controllers = [];
  bool connected = false;
  int completeCalls = 0;
  int fetchCalls = 0;
  ModelView? defaultModel;
  final Set<String> disabledModelIds = {};
  final List<String> sentTexts = [];
  final List<String> sentModelIds = [];
  final List<ConversationView> conversations = [];
  final Map<String, List<ChatMessageView>> storedMessages = {};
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
      schemaVersion: 3,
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
      label: 'Cursor',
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
    if (!connected) return const [];
    return [
      ProviderView(
        id: providerId,
        kind: 'cursor',
        name: providerName,
        hasAccount: true,
        accountStatus: 'connected',
        modelCount: 2,
        createdAtMs: 1,
        updatedAtMs: 1,
      ),
    ];
  }

  @override
  Future<List<AccountView>> accountList({String? providerId}) async {
    return const [];
  }

  @override
  Future<List<ModelView>> providerFetchModels({
    required String providerId,
  }) async {
    fetchCalls++;
    return _models(providerId);
  }

  @override
  Future<List<ModelView>> modelList({required String providerId}) async {
    return connected && fetchCalls > 0 ? _models(providerId) : const [];
  }

  List<ModelView> _models(String providerId) {
    ModelView model(String id, String name, {bool thinking = false}) {
      return ModelView(
        providerId: providerId,
        modelId: id,
        displayName: name,
        supportsThinking: thinking,
        supportsImages: true,
        updatedAtMs: 2,
        enabled: !disabledModelIds.contains(id),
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
  }) {
    sentTexts.add(text);
    sentModelIds.add(modelId);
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
    final reply = 'Hello from $modelId';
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
      ),
    ]);
    return Stream<ChatEventView>.fromIterable([
      ChatEventView(
        seq: 1,
        conversationId: id,
        delta: 'Hello from ',
        done: false,
      ),
      ChatEventView(seq: 2, conversationId: id, delta: modelId, done: false),
      ChatEventView(seq: 3, conversationId: id, delta: '', done: true),
    ]);
  }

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

    final addProvider = find.byTooltip(l10n.providersAddAction);
    expect(addProvider, findsOneWidget);
    expect(
      tester.getCenter(addProvider).dx,
      greaterThan(tester.getCenter(find.text(l10n.providersTitle).first).dx),
    );
    await tester.tap(addProvider);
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
    expect(find.text(l10n.providersConnected), findsOneWidget);
    expect(addProvider, findsOneWidget);
    final providerDetails = find.byKey(
      const ValueKey('provider_details_prov-cursor'),
    );
    final providerHeader = find.descendant(
      of: providerDetails,
      matching: find.text(l10n.providersCursorName),
    );
    expect(find.text('Claude 4 Sonnet'), findsNothing);
    await tester.tap(providerHeader);
    await tester.pumpAndSettle();
    expect(find.text('Claude 4 Sonnet'), findsOneWidget);
    expect(find.text('gpt-5'), findsOneWidget);
    expect(find.text(l10n.providersModelsTitle(2)), findsOneWidget);

    final toggle = find.byKey(
      const ValueKey('model_enabled_prov-cursor_gpt-5'),
    );
    expect(tester.widget<CheckboxListTile>(toggle).value, isTrue);
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(toggle).value, isFalse);
    expect(bridge.disabledModelIds, {
      'gpt-5',
      'gpt-5-low',
      'gpt-5-medium',
      'gpt-5-high',
      'gpt-5-high-fast',
      'gpt-5-high-thinking',
    });
    expect(bridge.defaultModel, isNull);

    await tester.tap(find.text(l10n.providersRefreshModels).hitTestable());
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(toggle).value, isFalse);
    await tester.ensureVisible(providerHeader);
    await tester.tap(providerHeader);
    await tester.pumpAndSettle();
    expect(toggle, findsNothing);
    await tester.tap(providerHeader);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(toggle).value, isFalse);

    await tester.tap(find.text(l10n.tabChat));
    await tester.pumpAndSettle();
    expect(find.text(l10n.chatNoDefaultModelTitle), findsOneWidget);
    expect(find.text(l10n.chatGoProviders), findsNothing);
    final selector = find.byKey(const ValueKey('chat_model_selector'));
    await tester.tap(selector);
    await tester.pumpAndSettle();
    expect(find.text('gpt-5·Cursor'), findsNothing);
    await tester.tap(find.text('Claude 4 Sonnet·Cursor').hitTestable());
    await tester.pumpAndSettle();
    expect(bridge.defaultModel?.modelId, 'claude-4-sonnet');

    await tester.tap(find.text(l10n.tabProviders));
    await tester.pumpAndSettle();
    await tester.ensureVisible(toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(toggle).value, isTrue);
    expect(bridge.disabledModelIds, isEmpty);
    expect(bridge.defaultModel?.modelId, 'claude-4-sonnet');

    final claudeToggle = find.byKey(
      const ValueKey('model_enabled_prov-cursor_claude-4-sonnet'),
    );
    await tester.ensureVisible(claudeToggle);
    await tester.tap(claudeToggle);
    await tester.pumpAndSettle();
    expect(bridge.defaultModel, isNull);
    await tester.tap(find.text(l10n.tabChat));
    await tester.pumpAndSettle();
    await tester.tap(selector);
    await tester.pumpAndSettle();
    expect(find.text('Claude 4 Sonnet·Cursor'), findsNothing);
    await tester.tap(find.text('gpt-5·Cursor').hitTestable());
    await tester.pumpAndSettle();
    expect(bridge.defaultModel?.modelId, 'gpt-5');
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
    await tester.tap(find.text('gpt-5·Work Cursor').hitTestable());
    await tester.pumpAndSettle();

    expect(find.text('gpt-5·Work Cursor').hitTestable(), findsOneWidget);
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
}
