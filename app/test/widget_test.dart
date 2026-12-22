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
  _FakeCoreBridge({this.autoComplete = true});

  final bool autoComplete;
  final List<StreamController<EchoEventView>> controllers = [];
  bool connected = false;
  int completeCalls = 0;
  int fetchCalls = 0;
  static const providerId = 'prov-cursor';

  @override
  Future<HandshakeView> initialize(CoreInitRequest request) async {
    return handshake();
  }

  @override
  HandshakeView handshake() {
    return const HandshakeView(
      contractVersion: '1.0.0',
      coreVersion: '0.1.0',
      schemaVersion: 1,
      capabilities: ['dev.echo', 'provider.subscription.cursor'],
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
    return const [
      ProviderView(
        id: providerId,
        kind: 'cursor',
        name: 'Cursor',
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
    return [
      ModelView(
        providerId: providerId,
        modelId: 'claude-4-sonnet',
        displayName: 'Claude 4 Sonnet',
        supportsThinking: true,
        supportsImages: true,
        updatedAtMs: 2,
      ),
      ModelView(
        providerId: providerId,
        modelId: 'gpt-5',
        displayName: 'gpt-5',
        supportsThinking: false,
        supportsImages: false,
        updatedAtMs: 2,
      ),
    ];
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
    expect(find.text('1.0.0'), findsOneWidget);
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

  testWidgets('adds Cursor subscription and fetches models end to end', (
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

    await tester.tap(find.text(l10n.providersAddAction));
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
    expect(find.textContaining('Claude 4 Sonnet'), findsOneWidget);
    expect(find.textContaining('gpt-5'), findsOneWidget);
    expect(find.text(l10n.providersModelsTitle(2)), findsOneWidget);
  });
}
