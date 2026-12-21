// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'PolyRoute';

  @override
  String get m1SkeletonTitle => 'M1 骨架';

  @override
  String get m1SkeletonSubtitle => 'Flutter 外壳 + Rust Core 流式探针';

  @override
  String get handshakeSectionTitle => 'Core 握手';

  @override
  String get handshakeContractLabel => '契约';

  @override
  String get handshakeCoreLabel => 'Core';

  @override
  String get handshakeSchemaLabel => 'Schema';

  @override
  String get handshakeCapabilitiesLabel => '能力';

  @override
  String get echoSectionTitle => '流式回显';

  @override
  String get echoInputLabel => '要回显的文本';

  @override
  String get echoInputHint => '输入消息，测试 Rust 流式通道';

  @override
  String get echoSendButton => '发送回显';

  @override
  String get echoStopButton => '停止';

  @override
  String get echoEmptyState => '输入文本并发送，查看 Rust Core 分块返回的流式结果。';

  @override
  String get echoStatusIdle => '就绪';

  @override
  String get echoStatusStreaming => '流式传输中…';

  @override
  String get echoStatusDone => '流已完成';

  @override
  String get echoStatusStopped => '已停止';

  @override
  String get echoStatusError => '流已中断';

  @override
  String echoChunkCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个分块',
      zero: '暂无分块',
    );
    return '$_temp0';
  }
}
