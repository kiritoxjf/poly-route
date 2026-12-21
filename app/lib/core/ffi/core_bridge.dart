import 'package:flutter/foundation.dart';

/// Handshake values exposed to the UI layer.
@immutable
class HandshakeView {
  const HandshakeView({
    required this.contractVersion,
    required this.coreVersion,
    required this.schemaVersion,
    required this.capabilities,
    required this.initializedAtMs,
  });

  final String contractVersion;
  final String coreVersion;
  final int schemaVersion;
  final List<String> capabilities;
  final int initializedAtMs;
}

/// One event from the M1 development echo stream.
@immutable
class EchoEventView {
  const EchoEventView({
    required this.seq,
    required this.delta,
    required this.done,
  });

  final int seq;
  final String delta;
  final bool done;
}

/// Boundary between Flutter features and Rust Core.
///
/// Features depend on this interface so widget tests can replace the native
/// bridge with a deterministic fake.
abstract interface class CoreBridge {
  HandshakeView handshake();

  Stream<EchoEventView> echoStream({
    required String text,
    required int chunkSize,
    required int delayMs,
  });
}
