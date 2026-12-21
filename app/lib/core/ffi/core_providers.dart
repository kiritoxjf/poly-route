import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/ffi/frb_core_bridge.dart';

/// Replaced in widget tests with a deterministic fake bridge.
final coreBridgeProvider = Provider<CoreBridge>((ref) {
  return const FrbCoreBridge();
});

/// Synchronous M1 handshake snapshot read once when the shell starts.
final handshakeProvider = Provider<HandshakeView>((ref) {
  return ref.watch(coreBridgeProvider).handshake();
});
