import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/app.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/ffi/core_providers.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

class _FakeCoreBridge implements CoreBridge {
  _FakeCoreBridge({this.autoComplete = true});

  final bool autoComplete;
  final List<StreamController<EchoEventView>> controllers = [];

  @override
  Future<HandshakeView> initialize(CoreInitRequest request) async {
    return handshake();
  }

  @override
  HandshakeView handshake() {
    return const HandshakeView(
      contractVersion: '1.0.0',
      coreVersion: '0.1.0',
      schemaVersion: 0,
      capabilities: ['dev.echo'],
      initializedAtMs: 0,
    );
  }

  @override
  LifecycleAckView setLifecycle(CoreLifecycleState state) {
    return LifecycleAckView(state: state, accepted: true);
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

Widget _buildApp(CoreBridge bridge) {
  return ProviderScope(
    overrides: [coreBridgeProvider.overrideWithValue(bridge)],
    child: const PolyRouteApp(),
  );
}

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
    expect(find.text('dev.echo'), findsOneWidget);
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
}
