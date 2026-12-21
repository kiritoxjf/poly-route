import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/ffi/core_providers.dart';

enum EchoStatus { idle, streaming, done, stopped, failed }

@immutable
class EchoState {
  const EchoState({
    this.status = EchoStatus.idle,
    this.output = '',
    this.chunkCount = 0,
  });

  final EchoStatus status;
  final String output;
  final int chunkCount;

  bool get isStreaming => status == EchoStatus.streaming;

  EchoState copyWith({EchoStatus? status, String? output, int? chunkCount}) {
    return EchoState(
      status: status ?? this.status,
      output: output ?? this.output,
      chunkCount: chunkCount ?? this.chunkCount,
    );
  }
}

/// Drives the M1 echo stream through [CoreBridge].
class EchoController extends Notifier<EchoState> {
  static const int _demoChunkSize = 3;
  static const int _demoDelayMs = 60;

  StreamSubscription<EchoEventView>? _subscription;
  int _generation = 0;

  @override
  EchoState build() {
    ref.onDispose(() {
      _generation++;
      _subscription?.cancel();
      _subscription = null;
    });
    return const EchoState();
  }

  void start(String text) {
    if (text.trim().isEmpty) return;

    _generation++;
    final generation = _generation;
    _subscription?.cancel();
    _subscription = null;

    state = const EchoState(status: EchoStatus.streaming);

    final stream = ref
        .read(coreBridgeProvider)
        .echoStream(
          text: text,
          chunkSize: _demoChunkSize,
          delayMs: _demoDelayMs,
        );

    _subscription = stream.listen(
      (event) {
        if (generation != _generation) return;

        if (event.done) {
          state = state.copyWith(status: EchoStatus.done);
          return;
        }

        if (event.delta.isEmpty) return;
        state = state.copyWith(
          output: state.output + event.delta,
          chunkCount: state.chunkCount + 1,
        );
      },
      onError: (Object error, StackTrace stackTrace) {
        if (generation != _generation) return;
        state = state.copyWith(status: EchoStatus.failed);
      },
      onDone: () {
        if (generation != _generation) return;
        if (state.isStreaming) {
          state = state.copyWith(status: EchoStatus.done);
        }
        _subscription = null;
      },
      cancelOnError: true,
    );
  }

  void stop() {
    if (!state.isStreaming) return;

    _generation++;
    _subscription?.cancel();
    _subscription = null;
    state = state.copyWith(status: EchoStatus.stopped);
  }
}

final echoControllerProvider = NotifierProvider<EchoController, EchoState>(
  EchoController.new,
);
