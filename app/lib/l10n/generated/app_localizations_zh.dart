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

  @override
  String get tabChat => '对话';

  @override
  String get tabRouting => '路由';

  @override
  String get tabProviders => '供应商';

  @override
  String get tabUsage => '用量';

  @override
  String get tabSettings => '设置';

  @override
  String get chatTitle => '对话';

  @override
  String get chatEmptyTitle => '开始第一个对话';

  @override
  String get chatEmptyMessage => '选择默认模型后即可在这里对话，历史消息会自动保存。';

  @override
  String get chatComposerHint => '输入消息…';

  @override
  String get chatSendButton => '发送消息';

  @override
  String get chatSendComingSoon => '当前里程碑尚未开放发送消息';

  @override
  String get routingTitle => '路由';

  @override
  String get routingEmptyTitle => '还没有路由组';

  @override
  String get routingEmptyMessage => '将供应商编组，设置故障转移顺序与配额。路由组决定每次请求由哪个供应商处理。';

  @override
  String get routingCreateAction => '新建路由组';

  @override
  String get routingComingSoon => '当前里程碑尚未开放路由组编辑';

  @override
  String get providersTitle => '供应商';

  @override
  String get providersEmptyTitle => '尚未接入供应商';

  @override
  String get providersEmptyMessage => '点击右上角的「添加供应商」。';

  @override
  String get providersAddAction => '添加供应商';

  @override
  String get providersQuickAddTitle => '添加供应商';

  @override
  String get providersCustomAddAction => '自定义供应商';

  @override
  String get providersQuickAddMessage => '订阅账号与 API 密钥供应商分开添加。';

  @override
  String get providersQuickAddSubscription => '订阅';

  @override
  String get providersQuickAddApi => 'API';

  @override
  String get providersChatGptName => 'ChatGPT';

  @override
  String get providersChatGptApiKeyHint => '使用 OpenAI API 密钥，不是 ChatGPT 订阅登录';

  @override
  String providersPresetApiKeyRequired(String name) {
    return '请输入 $name 的 API 密钥。';
  }

  @override
  String get providersPresetApiKeyHint => '此供应商需要 API 密钥';

  @override
  String get providersCustomTitle => '自定义供应商';

  @override
  String get providersCustomName => '名称';

  @override
  String get providersCustomProtocol => '协议';

  @override
  String get providersProtocolOpenAiChat => 'OpenAI Chat';

  @override
  String get providersProtocolOpenAiResponses => 'OpenAI Responses';

  @override
  String get providersProtocolAnthropic => 'Anthropic Messages';

  @override
  String get providersProtocolGemini => 'Gemini';

  @override
  String get providersCustomBaseUrl => 'Base URL';

  @override
  String get providersCustomApiKey => 'API 密钥';

  @override
  String get providersCustomApiKeyHint => '端点不需要密钥时可以留空';

  @override
  String get providersCustomShowKey => '显示';

  @override
  String get providersCustomHideKey => '隐藏';

  @override
  String get providersCustomModels => '模型 ID';

  @override
  String get providersCustomModelsHint => '多个 ID 用逗号分隔';

  @override
  String get providersCustomFetchedModels => '可用模型';

  @override
  String get providersCustomSelectAllModels => '全选';

  @override
  String get providersCustomClearModels => '清空选择';

  @override
  String get providersCustomSearchModels => '搜索模型';

  @override
  String get providersCustomNoMatchingModels => '没有匹配的模型';

  @override
  String get providersCustomFetch => '获取模型';

  @override
  String get providersCustomTest => '测试模型';

  @override
  String get providersCustomSave => '添加';

  @override
  String get providersCustomSaveManual => '用这些模型保存';

  @override
  String get providersCustomFetchFailed => '未能获取模型。供应商已保存，可以重试或保留手动填写的模型 ID。';

  @override
  String providersCustomTestOk(int duration) {
    return '模型在 $duration 毫秒内响应。';
  }

  @override
  String get providersCleartextTitle => '允许明文 HTTP？';

  @override
  String get providersCleartextBody => '该地址在本地网络使用 HTTP。包括 API 密钥在内的流量不会加密。';

  @override
  String get providersCleartextContinue => '允许 HTTP';

  @override
  String providersCustomProtocolLabel(String protocol) {
    return '$protocol';
  }

  @override
  String get providersComingSoon => '当前里程碑尚未开放供应商配置';

  @override
  String get usageTitle => '用量';

  @override
  String get usageEmptyTitle => '暂无用量记录';

  @override
  String get usageEmptyMessage => '首条请求完成后，Token 数、费用与请求历史会显示在这里。';

  @override
  String get usageRefreshAction => '刷新用量';

  @override
  String get usageComingSoon => '当前里程碑尚未开放用量同步';

  @override
  String get usageRangeToday => '今天';

  @override
  String get usageRange7d => '7 天';

  @override
  String get usageRange30d => '30 天';

  @override
  String get usageRequests => '请求';

  @override
  String get usageSuccessRate => '成功率';

  @override
  String get usageInputTokens => '输入';

  @override
  String get usageOutputTokens => '输出';

  @override
  String get usageCost => '费用';

  @override
  String get usageUnknownCost => '价格未知';

  @override
  String get usageCostEstimate => '目录估算';

  @override
  String get usageRecent => '最近请求';

  @override
  String get usageStatusOk => '成功';

  @override
  String get usageStatusError => '失败';

  @override
  String get usageStatusCancelled => '已停止';

  @override
  String get usageUnknownValue => '—';

  @override
  String get usageLoadFailed => '用量加载失败，请重试。';

  @override
  String usageTokenCount(int count) {
    return '$count';
  }

  @override
  String usageCostAmount(String amount) {
    return '\$$amount';
  }

  @override
  String usageSuccessPercent(int percent) {
    return '$percent%';
  }

  @override
  String get usageCacheReads => '缓存读取';

  @override
  String get usageTrend => '每日 token';

  @override
  String usageTrendSummary(int days, int tokens) {
    return '$days 天，$tokens token';
  }

  @override
  String get usageShowTable => '显示数据表';

  @override
  String get usageShowChart => '显示图表';

  @override
  String get usageBreakdown => '分布';

  @override
  String get usageGroupProvider => '供应商';

  @override
  String get usageGroupModel => '模型';

  @override
  String get usageGroupAccount => '账号';

  @override
  String get usageOther => '其他';

  @override
  String get usageUnknownAccount => '未知账号';

  @override
  String get settingsTitle => '设置';

  @override
  String get settingsSectionModelsAgents => '模型与智能体';

  @override
  String get settingsDefaultModel => '默认模型';

  @override
  String get settingsDefaultModelSubtitle => '选择新对话默认使用的模型';

  @override
  String get settingsAgents => '智能体';

  @override
  String get settingsAgentsSubtitle => '配置智能体循环与工具';

  @override
  String get settingsSectionIntegrations => '集成';

  @override
  String get settingsMcpServers => 'MCP 服务器';

  @override
  String get settingsMcpServersSubtitle => '管理 HTTP/SSE 工具服务器';

  @override
  String get settingsNetwork => '网络与代理';

  @override
  String get settingsNetworkSubtitle => '代理、TLS 与局域网访问';

  @override
  String get settingsSectionData => '数据与隐私';

  @override
  String get settingsPrivacy => '隐私与安全';

  @override
  String get settingsPrivacySubtitle => '密钥保险库、脱敏规则与应用锁';

  @override
  String get settingsBackup => '备份与同步';

  @override
  String get settingsBackupSubtitle => '加密备份与同步目标';

  @override
  String get settingsSectionApp => '应用';

  @override
  String get settingsAppearance => '外观';

  @override
  String get settingsAppearanceSubtitle => '主题、密度与文字大小';

  @override
  String get settingsDiagnostics => 'Core 诊断';

  @override
  String get settingsDiagnosticsSubtitle => '握手与流式回显（M1）';

  @override
  String get settingsAbout => '关于';

  @override
  String get settingsAboutSubtitle => '版本、许可与项目信息';

  @override
  String get settingsItemComingSoon => '当前里程碑尚未开放此设置';

  @override
  String get aboutTitle => '关于 PolyRoute';

  @override
  String get aboutDescription => '基于 Flutter 与 Rust 构建的端侧 AI 路由工作台。';

  @override
  String get aboutVersionLabel => '版本';

  @override
  String get aboutLicenseLabel => '许可证';

  @override
  String get aboutLicenseValue => 'Apache License 2.0';

  @override
  String get aboutFontsNotice =>
      '字体：Inter 与 JetBrains Mono（SIL Open Font License 1.1）';

  @override
  String get aboutOpenSourceLicensesAction => '开源许可证';

  @override
  String get aboutOpenSourceLicensesSubtitle =>
      '查看 PolyRoute 使用的 Flutter、Rust crate 与软件包许可证';

  @override
  String get startupBlockedTitle => 'PolyRoute 无法启动';

  @override
  String get errorValidationInvalidArgument => '输入参数无效，请检查后重试。';

  @override
  String get errorCoreContractIncompatible => '应用与核心组件版本不兼容，请更新 PolyRoute 后重试。';

  @override
  String get errorCoreNotInitialized => '核心组件尚未初始化，请重启应用后重试。';

  @override
  String get errorCoreAlreadyInitialized => '核心组件已使用不同配置完成初始化。';

  @override
  String get errorInternalUnexpected => 'PolyRoute 遇到未预期的错误，请重启应用后重试。';

  @override
  String get errorUnknown => '出现问题，请重试。';

  @override
  String get errorAuthPending => '等待浏览器完成授权。';

  @override
  String get errorAuthFailed => '授权失败，请重新开始登录。';

  @override
  String get errorAuthReauthRequired => '订阅登录已失效，请重新登录。';

  @override
  String get errorAuthSessionNotFound => '授权会话已失效，请重新发起登录。';

  @override
  String get errorQuotaExceeded => '已达到订阅用量限制。';

  @override
  String get errorPermissionUpstreamDenied => '当前地区、套餐或模型权限不允许使用该请求。';

  @override
  String get errorNetworkUnreachable => '无法连接到服务。';

  @override
  String get errorTimeoutDeadlineExceeded => '请求超时。';

  @override
  String get errorUpstreamUnavailable => '上游服务暂时不可用。';

  @override
  String get errorUpstreamClientOutdated => '该供应商要求更新客户端版本，请更新 PolyRoute 后重试。';

  @override
  String get errorUpstreamProtocolError => '无法解析上游响应。';

  @override
  String get errorProviderAuthInvalid => 'API 密钥被拒绝。请检查密钥后重试。';

  @override
  String get errorProviderRateLimited => '供应商限制了这次请求。请稍后再试。';

  @override
  String get errorProviderNotFound => '未找到该供应商。';

  @override
  String get errorAccountNotFound => '未找到该账号。';

  @override
  String get errorStorageFailed => '本地存储操作失败。';

  @override
  String get errorCoreStorageMigrationFailed => '本地数据库迁移失败。';

  @override
  String get errorCryptoVaultUnavailable => '凭据保险库不可用。';

  @override
  String get providersCursorName => 'Cursor';

  @override
  String get providersCursorSubtitle => '实验性订阅适配器（非官方）';

  @override
  String get providersExperimentalTitle => '实验性适配器';

  @override
  String get providersExperimentalBody =>
      'Cursor 支持使用非官方登录与接口行为，可能随时失效或与 Cursor 条款冲突。请确认了解风险后再继续。';

  @override
  String get providersExperimentalContinue => '继续';

  @override
  String get providersCancel => '取消';

  @override
  String get providersAuthWaitingTitle => '等待浏览器登录';

  @override
  String get providersAuthWaitingBody => '请在浏览器中完成 Cursor 登录，并保持此页面打开。';

  @override
  String get providersAuthOpenAgain => '重新打开浏览器';

  @override
  String get providersAuthPolling => '正在等待授权…';

  @override
  String get providersAddCursor => '连接 Cursor 订阅';

  @override
  String get providersConnected => '已连接';

  @override
  String get providersEdit => '编辑供应商';

  @override
  String providersAccountCount(Object count) {
    return '$count 个账号';
  }

  @override
  String providersKeyCount(Object count) {
    return '$count 个密钥';
  }

  @override
  String get providersSecretConfigured => '已配置密钥';

  @override
  String get providersFetchModels => '获取模型';

  @override
  String get providersRefreshModels => '刷新模型';

  @override
  String get providersFetchingModels => '正在获取模型…';

  @override
  String providersModelsTitle(Object count) {
    return '模型（$count）';
  }

  @override
  String providersEnabledModelCount(Object count) {
    return '$count 个模型';
  }

  @override
  String get providersModelsEmpty => '尚未缓存模型';

  @override
  String get providersModelsError => '获取模型失败';

  @override
  String get providersRetry => '重试';

  @override
  String get providersSubscriptionTag => '订阅';

  @override
  String get providersSubscriptionAccount => '订阅账号';

  @override
  String providersSubscriptionSummary(String account, int count) {
    return '$account·$count 个模型';
  }

  @override
  String get providersEnable => '启用供应商';

  @override
  String get providersEnableModel => '启用模型';

  @override
  String get providersCursorAccountLabel => 'Cursor 订阅';

  @override
  String get providersModelAvailabilityHint =>
      '已启用的模型可在对话中使用。修改会应用到该模型在当前列表中的所有变体。';

  @override
  String get providersAccountsTitle => '账号';

  @override
  String get providersAddAccount => '添加账号';

  @override
  String get providersAddAccountLabel => '账号名称';

  @override
  String get providersAddAccountKey => 'API Key';

  @override
  String get providersAddAccountConfirm => '添加';

  @override
  String get providersAddAccountMissing => '请输入账号名称和 API Key。';

  @override
  String get providersDeleteAccountTitle => '删除账号';

  @override
  String providersDeleteAccountBody(String label) {
    return '确定删除账号「$label」吗？该账号保存的密钥也会一并移除。';
  }

  @override
  String get providersDelete => '删除';

  @override
  String get providersConfigTitle => '供应商配置';

  @override
  String get providersSaved => '已保存';

  @override
  String get providersPlanUsageTitle => '套餐用量';

  @override
  String get providersPlanUsageUnavailable => '暂时无法读取套餐用量';

  @override
  String providersPlanUsagePercent(int percent) {
    return '已用 $percent%';
  }

  @override
  String providersPlanUsageAmounts(
    String spent,
    String limit,
    String remaining,
  ) {
    return '已用 $spent · 上限 $limit · 余额 $remaining';
  }

  @override
  String providersPlanUsageResets(String date) {
    return '$date 重置';
  }

  @override
  String providersModelPriceTag(String multiplier) {
    return '${multiplier}x';
  }

  @override
  String providersModelTokenPrice(String input, String output) {
    return '\$$input / \$$output';
  }

  @override
  String providersModelMaxOutput(String limit) {
    return '输出 $limit';
  }

  @override
  String get chatSelectDefaultModel => '选择默认模型';

  @override
  String get chatGoProviders => '前往供应商';

  @override
  String get chatNoDefaultModelTitle => '尚未选择默认模型';

  @override
  String get chatNoDefaultModelMessage => '从下方的模型列表中选择一个模型，即可开始对话。';

  @override
  String get chatNoEnabledModelsTitle => '没有可用模型';

  @override
  String get chatNoEnabledModelsMessage => '请在供应商页连接账号、获取模型并至少启用一个模型。';

  @override
  String get chatModelSelectorLabel => '模型';

  @override
  String chatModelWithProvider(String model, String provider) {
    return '$model·$provider';
  }

  @override
  String get chatPlaceholderModel => '尚未选择模型';

  @override
  String get chatSending => '正在生成…';

  @override
  String get chatStopButton => '停止生成';

  @override
  String get chatStopped => '已停止';

  @override
  String get errorChatCancelled => '已停止生成。';

  @override
  String get chatAssistantRole => '助手';

  @override
  String get chatYouRole => '你';

  @override
  String chatSentYesterday(String time) {
    return '昨天 $time';
  }

  @override
  String get chatDefaultBadge => '默认';

  @override
  String get chatModelSetDefault => '设为默认模型';

  @override
  String get chatThinkingSelectorLabel => '思考程度';

  @override
  String get chatThinkingDefault => '默认';

  @override
  String get chatThinkingNone => '无';

  @override
  String get chatThinkingMinimal => '最小';

  @override
  String get chatThinkingLow => '低';

  @override
  String get chatThinkingMedium => '中';

  @override
  String get chatThinkingHigh => '高';

  @override
  String get chatThinkingXhigh => '超高';

  @override
  String get chatThinkingMax => '最高';

  @override
  String get chatCodeBlockLabel => '代码';

  @override
  String get chatCopyCode => '复制代码';

  @override
  String get chatCodeCopied => '已复制';

  @override
  String chatTurnDuration(String seconds) {
    return '$seconds 秒';
  }

  @override
  String chatTurnTokens(int input, int output) {
    return '输入 $input · 输出 $output';
  }

  @override
  String chatTurnInputTokens(int input) {
    return '输入 $input';
  }

  @override
  String chatTurnOutputTokens(int output) {
    return '输出 $output';
  }

  @override
  String get chatReasoning => '思考';

  @override
  String chatReasoningDuration(String seconds) {
    return '思考 · $seconds 秒';
  }

  @override
  String get chatReasoningExpand => '展开思考';

  @override
  String get chatReasoningCollapse => '收起思考';
}
