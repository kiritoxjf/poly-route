// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'PolyRoute';

  @override
  String get m1SkeletonTitle => 'M1 skeleton';

  @override
  String get m1SkeletonSubtitle => 'Flutter shell + Rust Core streaming probe';

  @override
  String get handshakeSectionTitle => 'Core handshake';

  @override
  String get handshakeContractLabel => 'Contract';

  @override
  String get handshakeCoreLabel => 'Core';

  @override
  String get handshakeSchemaLabel => 'Schema';

  @override
  String get handshakeCapabilitiesLabel => 'Capabilities';

  @override
  String get echoSectionTitle => 'Streaming echo';

  @override
  String get echoInputLabel => 'Text to echo';

  @override
  String get echoInputHint => 'Type a message to test the Rust stream';

  @override
  String get echoSendButton => 'Send echo';

  @override
  String get echoStopButton => 'Stop';

  @override
  String get echoEmptyState =>
      'Enter text and send it to watch chunks arrive from Rust Core.';

  @override
  String get echoStatusIdle => 'Ready';

  @override
  String get echoStatusStreaming => 'Streaming…';

  @override
  String get echoStatusDone => 'Stream complete';

  @override
  String get echoStatusStopped => 'Stopped';

  @override
  String get echoStatusError => 'Stream interrupted';

  @override
  String echoChunkCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count chunks',
      one: '1 chunk',
      zero: 'No chunks',
    );
    return '$_temp0';
  }
}
