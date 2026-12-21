import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/ffi/generated/api.dart' as rust;

/// Production bridge backed by the FRB-generated bindings.
///
/// `RustLib.init()` must complete in `main()` before any method is called.
class FrbCoreBridge implements CoreBridge {
  const FrbCoreBridge();

  @override
  HandshakeView handshake() {
    final dto = rust.coreHandshake();
    return HandshakeView(
      contractVersion: dto.contractVersion,
      coreVersion: dto.coreVersion,
      schemaVersion: dto.schemaVersion,
      capabilities: List<String>.unmodifiable(dto.capabilities),
      initializedAtMs: dto.initializedAtMs,
    );
  }

  @override
  Stream<EchoEventView> echoStream({
    required String text,
    required int chunkSize,
    required int delayMs,
  }) {
    final request = rust.EchoRequestDto(
      text: text,
      chunkSize: chunkSize,
      delayMs: delayMs,
    );
    return rust
        .echoStream(request: request)
        .map(
          (event) => EchoEventView(
            seq: event.seq,
            delta: event.delta,
            done: event.done,
          ),
        );
  }
}
