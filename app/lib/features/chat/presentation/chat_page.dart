import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/errors/core_error_l10n.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/ffi/core_providers.dart';
import 'package:polyroute/core/models/model_catalog.dart';
import 'package:polyroute/core/platform/external_browser.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/core/widgets/polyroute_page.dart';
import 'package:polyroute/features/chat/presentation/chat_markdown.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

class _UiMessage {
  _UiMessage({
    required this.role,
    required this.content,
    this.createdAtMs,
    this.modelId,
    this.durationMs,
    this.inputTokens,
    this.outputTokens,
    this.thinking = '',
    this.thinkingDurationMs,
  });

  final String role;
  String content;
  int? createdAtMs;
  String? modelId;
  int? durationMs;
  int? inputTokens;
  int? outputTokens;
  String thinking;
  int? thinkingDurationMs;
  bool thinkingExpanded = false;
}

class ChatPage extends ConsumerStatefulWidget {
  const ChatPage({super.key});

  @override
  ConsumerState<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends ConsumerState<ChatPage> {
  bool _loading = true;
  String? _loadError;
  String? _sendError;
  ModelView? _defaultModel;
  ThinkingEffort? _thinkingEffort;
  List<ModelView> _models = const [];
  Map<String, String> _providerNames = const {};
  List<_UiMessage> _messages = [];
  String? _conversationId;
  bool _sending = false;
  bool _stopped = false;
  String? _requestId;
  StreamSubscription<ChatEventView>? _subscription;
  final TextEditingController _inputController = TextEditingController();
  final FocusNode _inputFocusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();
  bool _followBottom = true;
  bool _scrollScheduled = false;
  static const double _bottomFollowThreshold = 48;

  CoreBridge get _bridge => ref.read(coreBridgeProvider);

  ModelGroup? get _selectedGroup {
    final model = _defaultModel;
    if (model == null) return null;
    return groupForModel(_models, model);
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_handleScroll);
    _inputFocusNode.addListener(_handleInputFocusChange);
    unawaited(_load());
  }

  void _handleInputFocusChange() {
    if (mounted) setState(() {});
  }

  void _handleScroll() {
    if (!_scrollController.hasClients) return;
    final position = _scrollController.position;
    _followBottom =
        position.maxScrollExtent - position.pixels <= _bottomFollowThreshold;
  }

  void _scheduleFollowToBottom() {
    if (!_followBottom || _scrollScheduled) return;
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      if (!mounted || !_followBottom || !_scrollController.hasClients) {
        return;
      }
      final position = _scrollController.position;
      final target = position.maxScrollExtent;
      if ((target - position.pixels).abs() > 0.5) {
        _scrollController.jumpTo(target);
      }
    });
  }

  @override
  void dispose() {
    _stopGeneration();
    _subscription?.cancel();
    _scrollController.removeListener(_handleScroll);
    _scrollController.dispose();
    _inputFocusNode.removeListener(_handleInputFocusChange);
    _inputFocusNode.dispose();
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final conversations = await _bridge.chatConversationList();
      String? conversationId;
      final messages = <_UiMessage>[];
      if (conversations.isNotEmpty) {
        conversationId = conversations.first.id;
        final rows = await _bridge.chatMessageList(
          conversationId: conversationId,
        );
        messages.addAll(
          rows.map(
            (row) => _UiMessage(
              role: row.role,
              content: row.content,
              createdAtMs: row.createdAtMs,
              modelId: row.modelId,
              durationMs: row.durationMs,
              inputTokens: row.inputTokens,
              outputTokens: row.outputTokens,
              thinking: row.thinking ?? '',
              thinkingDurationMs: row.thinkingDurationMs,
            ),
          ),
        );
      }
      if (!mounted) return;
      await _loadModelCatalog();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = null;
        _conversationId = conversationId;
        _messages = messages;
      });
      if (messages.isNotEmpty) {
        _followBottom = true;
        _scheduleFollowToBottom();
      }
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = localizeCoreError(AppLocalizations.of(context), error);
      });
    }
  }

  Future<void> _loadModelCatalog() async {
    final revision = ref.read(modelCatalogRevisionProvider);
    final bridge = _bridge;
    final providers = await bridge.providerList();
    final models = <ModelView>[];
    for (final provider in providers) {
      if (!provider.hasAccount || !provider.enabled) continue;
      final catalog = await bridge.modelList(providerId: provider.id);
      models.addAll(catalog.where((model) => model.enabled));
    }
    final saved = await bridge.defaultModelGet();
    if (!mounted || ref.read(modelCatalogRevisionProvider) != revision) return;

    final defaultModel =
        saved != null &&
            models.any(
              (model) =>
                  model.providerId == saved.providerId &&
                  model.modelId == saved.modelId,
            )
        ? saved
        : null;
    final group = defaultModel == null
        ? null
        : groupForModel(models, defaultModel);
    final currentEffort = _thinkingEffort;
    setState(() {
      _models = models;
      _providerNames = {
        for (final provider in providers) provider.id: provider.name.trim(),
      };
      _defaultModel = defaultModel;
      _thinkingEffort = group == null
          ? null
          : currentEffort != null && group.containsEffort(currentEffort)
          ? currentEffort
          : group.variantForModelId(defaultModel!.modelId)?.effort ??
                group.defaultEffort;
    });
  }

  Future<void> _refreshModelCatalog() async {
    try {
      await _loadModelCatalog();
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() {
        _sendError = localizeCoreError(AppLocalizations.of(context), error);
      });
    }
  }

  Future<void> _selectModel(String key) async {
    final groups = groupModels(_models);
    ModelGroup? group;
    for (final candidate in groups) {
      if (candidate.key == key) {
        group = candidate;
        break;
      }
    }
    if (group == null) return;
    final revision = ref.read(modelCatalogRevisionProvider);
    try {
      final selected = await _bridge.defaultModelSet(
        providerId: group.providerId,
        modelId: group.defaultVariant.model.modelId,
      );
      if (!mounted) return;
      if (ref.read(modelCatalogRevisionProvider) != revision) {
        await _refreshModelCatalog();
        return;
      }
      final selectedGroup = groupForModel(_models, selected);
      final currentEffort = _thinkingEffort;
      setState(() {
        _defaultModel = selected;
        _thinkingEffort =
            currentEffort != null && selectedGroup.containsEffort(currentEffort)
            ? currentEffort
            : selectedGroup.defaultEffort;
      });
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() {
        _sendError = localizeCoreError(AppLocalizations.of(context), error);
      });
    }
  }

  void _selectThinking(ThinkingEffort? effort) {
    if (effort == null || _sending) return;
    setState(() => _thinkingEffort = effort);
  }

  void _send() {
    final text = _inputController.text.trim();
    final model = _defaultModel;
    if (text.isEmpty || _sending || model == null) return;
    final group = groupForModel(_models, model);
    final effort =
        _thinkingEffort != null && group.containsEffort(_thinkingEffort!)
        ? _thinkingEffort!
        : group.defaultEffort;
    final variant =
        group.variantFor(effort) ?? group.variantForModelId(model.modelId);
    final modelId = variant?.model.modelId ?? model.modelId;
    _inputController.clear();
    _followBottom = true;
    setState(() {
      _sending = true;
      _stopped = false;
      _sendError = null;
      _messages.add(
        _UiMessage(
          role: 'user',
          content: text,
          createdAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      _messages.add(_UiMessage(role: 'assistant', content: ''));
    });
    _scheduleFollowToBottom();
    final requestId = DateTime.now().microsecondsSinceEpoch.toString();
    _requestId = requestId;
    _subscription = _bridge
        .chatStream(
          conversationId: _conversationId,
          providerId: model.providerId,
          modelId: modelId,
          text: text,
          requestId: requestId,
        )
        .listen(
          (event) {
            if (!mounted) return;
            setState(() {
              if (event.conversationId.isNotEmpty) {
                _conversationId = event.conversationId;
              }
              if (event.delta.isNotEmpty && _messages.isNotEmpty) {
                _messages.last.content += event.delta;
              }
              final thinkingDelta = event.thinkingDelta;
              if (thinkingDelta != null &&
                  thinkingDelta.isNotEmpty &&
                  _messages.isNotEmpty) {
                _messages.last.thinking += thinkingDelta;
              }
              if (event.thinkingDurationMs != null && _messages.isNotEmpty) {
                _messages.last.thinkingDurationMs = event.thinkingDurationMs;
              }
              if (event.errorCode == 'chat.cancelled') {
                _stopped = true;
              } else if (event.errorCode != null) {
                _sendError = coreErrorMessageForCode(
                  AppLocalizations.of(context),
                  event.errorCode!,
                );
              }
              if (event.done) {
                _sending = false;
                _requestId = null;
                if (_messages.isNotEmpty) {
                  final last = _messages.last;
                  last.modelId = event.modelId;
                  last.durationMs = event.durationMs;
                  last.inputTokens = event.inputTokens;
                  last.outputTokens = event.outputTokens;
                }
              }
            });
            if (_followBottom) _scheduleFollowToBottom();
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _sending = false;
              _requestId = null;
              _sendError = error is CoreErrorView
                  ? localizeCoreError(AppLocalizations.of(context), error)
                  : AppLocalizations.of(context).errorUnknown;
            });
          },
          onDone: () {
            if (!mounted || !_sending) return;
            setState(() {
              _sending = false;
              _requestId = null;
            });
          },
        );
  }

  void _stopGeneration() {
    final requestId = _requestId;
    if (requestId == null) return;
    _bridge.chatCancel(requestId: requestId);
  }

  void _retryLoad() {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    unawaited(_load());
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(modelCatalogRevisionProvider, (_, _) {
      unawaited(_refreshModelCatalog());
    });
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final theme = Theme.of(context);

    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        if (_followBottom) _scheduleFollowToBottom();
        return false;
      },
      child: PolyRoutePage(
        title: l10n.chatTitle,
        scrollController: _scrollController,
        footer: _loading || _loadError != null
            ? null
            : _buildComposer(context, l10n),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_loading)
              Padding(
                padding: EdgeInsets.all(tokens.spacing.s24),
                child: const Center(child: CircularProgressIndicator()),
              )
            else if (_loadError != null)
              Padding(
                padding: EdgeInsets.symmetric(vertical: tokens.spacing.s24),
                child: Column(
                  children: [
                    Text(
                      _loadError!,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.error,
                      ),
                    ),
                    SizedBox(height: tokens.spacing.s8),
                    OutlinedButton(
                      onPressed: _retryLoad,
                      child: Text(l10n.providersRetry),
                    ),
                  ],
                ),
              )
            else ...[
              if (_messages.isEmpty) _buildEmpty(context, l10n),
              for (final message in _messages) _buildMessage(context, message),
              if (_sendError != null)
                Padding(
                  padding: EdgeInsets.only(bottom: tokens.spacing.s8),
                  child: Text(
                    _sendError!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.error,
                    ),
                  ),
                )
              else if (_stopped)
                Padding(
                  padding: EdgeInsets.only(bottom: tokens.spacing.s8),
                  child: Text(
                    l10n.chatStopped,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.inkSubtle,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildEmpty(BuildContext context, AppLocalizations l10n) {
    final tokens = context.tokens;
    final hasDefault = _defaultModel != null;
    final hasModels = _models.isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PolyRouteEmptyState(
          icon: LucideIcons300.messageSquare,
          title: hasDefault
              ? l10n.chatEmptyTitle
              : hasModels
              ? l10n.chatNoDefaultModelTitle
              : l10n.chatNoEnabledModelsTitle,
          message: hasDefault
              ? l10n.chatEmptyMessage
              : hasModels
              ? l10n.chatNoDefaultModelMessage
              : l10n.chatNoEnabledModelsMessage,
          actions: [
            if (!hasModels)
              FilledButton.icon(
                onPressed: () => context.go('/providers'),
                icon: const Icon(LucideIcons.plug, size: 16),
                label: Text(l10n.chatGoProviders),
              ),
          ],
        ),
        SizedBox(height: tokens.spacing.s16),
      ],
    );
  }

  Widget _buildMessage(BuildContext context, _UiMessage message) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final isAssistant = message.role == 'assistant';
    if (isAssistant &&
        message.content.isEmpty &&
        message.thinking.isEmpty &&
        !_sending) {
      return const SizedBox.shrink();
    }
    final content = message.content.isEmpty && isAssistant
        ? l10n.chatSending
        : message.content;
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (isAssistant) ...[
          Text(
            l10n.chatAssistantRole,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.inkSubtle,
            ),
          ),
          SizedBox(height: tokens.spacing.s4),
        ],
        if (isAssistant && message.thinking.isNotEmpty) ...[
          _buildReasoning(context, l10n, message),
          SizedBox(height: tokens.spacing.s8),
        ],
        if (isAssistant && message.content.isNotEmpty)
          ChatMarkdown(
            data: message.content,
            onOpenLink: (uri) =>
                unawaited(ref.read(externalBrowserProvider)(uri)),
          )
        else if (!(isAssistant &&
            message.content.isEmpty &&
            message.thinking.isNotEmpty))
          SelectableText(
            content,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: message.content.isEmpty && isAssistant
                  ? colors.inkSubtle
                  : colors.ink,
            ),
          ),
        if (isAssistant && message.content.isNotEmpty) ...[
          if (_messageMeta(context, l10n, message) case final meta?) ...[
            SizedBox(height: tokens.spacing.s4),
            meta,
          ],
        ],
      ],
    );
    return RepaintBoundary(
      key: ObjectKey(message),
      child: Padding(
        padding: EdgeInsets.only(bottom: tokens.spacing.s8),
        child: isAssistant
            ? body
            : Align(
                alignment: Alignment.centerRight,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      key: const ValueKey('chat_message_bubble'),
                      padding: EdgeInsets.all(tokens.spacing.s12),
                      decoration: BoxDecoration(
                        color: colors.surface2,
                        borderRadius: BorderRadius.only(
                          topLeft: Radius.circular(tokens.radii.card),
                          topRight: Radius.circular(tokens.radii.card),
                          bottomLeft: Radius.circular(tokens.radii.card),
                          bottomRight: Radius.circular(tokens.radii.control),
                        ),
                      ),
                      child: body,
                    ),
                    if (message.createdAtMs case final createdAtMs?) ...[
                      SizedBox(height: tokens.spacing.s4),
                      Text(
                        _formatSentTime(context, l10n, createdAtMs),
                        key: const ValueKey('chat_message_time'),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.inkSubtle,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  String _formatSentTime(
    BuildContext context,
    AppLocalizations l10n,
    int createdAtMs,
  ) {
    final local = DateTime.fromMillisecondsSinceEpoch(createdAtMs).toLocal();
    final locale = Localizations.localeOf(context).toString();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(local.year, local.month, local.day);
    final time = DateFormat.Hm(locale).format(local);
    if (day == today) return time;
    if (day == today.subtract(const Duration(days: 1))) {
      return l10n.chatSentYesterday(time);
    }
    if (local.year == now.year) {
      return DateFormat.MMMd(locale).add_Hm().format(local);
    }
    return DateFormat.yMMMd(locale).add_Hm().format(local);
  }

  Widget _buildReasoning(
    BuildContext context,
    AppLocalizations l10n,
    _UiMessage message,
  ) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final durationMs = message.thinkingDurationMs;
    final summary = durationMs == null
        ? l10n.chatReasoning
        : l10n.chatReasoningDuration(_formatSeconds(durationMs));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          button: true,
          label: message.thinkingExpanded
              ? l10n.chatReasoningCollapse
              : l10n.chatReasoningExpand,
          child: InkWell(
            key: const ValueKey('chat_reasoning_toggle'),
            onTap: () => setState(
              () => message.thinkingExpanded = !message.thinkingExpanded,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: tokens.spacing.touchTarget,
              ),
              child: Row(
                children: [
                  Icon(
                    message.thinkingExpanded
                        ? LucideIcons.chevronDown
                        : LucideIcons.chevronRight,
                    size: 16,
                    color: colors.inkSubtle,
                  ),
                  SizedBox(width: tokens.spacing.s4),
                  Expanded(
                    child: Text(
                      summary,
                      style: context.monoText(
                        color: colors.inkSubtle,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (message.thinkingExpanded)
          Container(
            key: const ValueKey('chat_reasoning_panel'),
            width: double.infinity,
            padding: EdgeInsets.all(tokens.spacing.s12),
            decoration: BoxDecoration(
              color: colors.surface1,
              borderRadius: BorderRadius.circular(tokens.radii.card),
              border: Border.all(color: colors.hairline),
            ),
            child: SelectableText(
              message.thinking,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: colors.inkMuted,
              ),
            ),
          ),
      ],
    );
  }

  String _formatSeconds(int durationMs) {
    final seconds = durationMs / 1000;
    return seconds >= 10
        ? seconds.toStringAsFixed(0)
        : seconds.toStringAsFixed(1);
  }

  Widget? _messageMeta(
    BuildContext context,
    AppLocalizations l10n,
    _UiMessage message,
  ) {
    final parts = <String>[];
    final modelId = message.modelId?.trim();
    if (modelId != null && modelId.isNotEmpty) {
      ModelView? matched;
      for (final model in _models) {
        if (model.modelId == modelId) {
          matched = model;
          break;
        }
      }
      final name = matched == null
          ? modelId
          : groupForModel(_models, matched).displayLabel;
      final providerId = matched?.providerId ?? _defaultModel?.providerId;
      final provider = providerId == null ? null : _providerNames[providerId];
      parts.add(
        l10n.chatModelWithProvider(
          name,
          provider == null || provider.isEmpty
              ? (providerId ?? modelId)
              : provider,
        ),
      );
    }
    final durationMs = message.durationMs;
    if (durationMs != null) {
      final seconds = durationMs / 1000;
      parts.add(
        l10n.chatTurnDuration(
          seconds >= 10
              ? seconds.toStringAsFixed(0)
              : seconds.toStringAsFixed(1),
        ),
      );
    }
    final inputTokens = message.inputTokens;
    final outputTokens = message.outputTokens;
    if (inputTokens != null && outputTokens != null) {
      parts.add(l10n.chatTurnTokens(inputTokens, outputTokens));
    } else if (inputTokens != null) {
      parts.add(l10n.chatTurnInputTokens(inputTokens));
    } else if (outputTokens != null) {
      parts.add(l10n.chatTurnOutputTokens(outputTokens));
    }
    if (parts.isEmpty) return null;
    final colors = context.tokens.colors;
    return Text(
      parts.join(' · '),
      key: const ValueKey('chat_message_meta'),
      style: context.monoText(color: colors.inkSubtle, fontSize: 11),
    );
  }

  Widget _buildModelSelector(BuildContext context, AppLocalizations l10n) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final groups = groupModels(_models);
    final selectedKey = _selectedGroup?.key;

    String modelLabel(ModelGroup group) {
      final provider = _providerNames[group.providerId];
      return l10n.chatModelWithProvider(
        group.displayLabel,
        provider == null || provider.isEmpty ? group.providerId : provider,
      );
    }

    final selected = groups
        .where((group) => group.key == selectedKey)
        .firstOrNull;
    final selectedLabel = selected == null
        ? l10n.chatPlaceholderModel
        : modelLabel(selected);

    const menuWidth = 232.0;
    return _selectorAnchor(
      context: context,
      key: const ValueKey('chat_model_selector'),
      tooltip: l10n.chatModelSelectorLabel,
      enabled: !_sending && groups.isNotEmpty,
      menuWidth: menuWidth,
      label: selectedLabel,
      labelColor: selected == null ? colors.inkSubtle : colors.ink,
      menuChildren: [
        for (final group in groups)
          _selectorMenuItem(
            context: context,
            label: modelLabel(group),
            selected: group.key == selectedKey,
            width: menuWidth,
            onPressed: () => unawaited(_selectModel(group.key)),
          ),
      ],
    );
  }

  Widget _selectorAnchor({
    required BuildContext context,
    required Key key,
    required String tooltip,
    required bool enabled,
    required double menuWidth,
    required String label,
    required Color labelColor,
    required List<Widget> menuChildren,
  }) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    return MenuAnchor(
      alignmentOffset: Offset(0, tokens.spacing.s4),
      consumeOutsideTap: true,
      style: MenuStyle(
        alignment: Alignment.bottomLeft,
        backgroundColor: WidgetStatePropertyAll(colors.surface2),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(0),
        padding: WidgetStatePropertyAll(
          EdgeInsets.symmetric(vertical: tokens.spacing.s8),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.radii.card),
            side: BorderSide(color: colors.borderControl),
          ),
        ),
        minimumSize: WidgetStatePropertyAll(Size(menuWidth, 0)),
        maximumSize: WidgetStatePropertyAll(Size(menuWidth, 320)),
      ),
      menuChildren: menuChildren,
      builder: (context, controller, child) => Tooltip(
        message: tooltip,
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(tokens.radii.control),
          onTap: enabled
              ? () {
                  if (controller.isOpen) {
                    controller.close();
                  } else {
                    controller.open();
                  }
                }
              : null,
          child: child,
        ),
      ),
      child: Container(
        constraints: const BoxConstraints(minHeight: 40),
        padding: EdgeInsets.symmetric(horizontal: tokens.spacing.s8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: labelColor,
                  fontFamily: 'JetBrainsMono',
                ),
              ),
            ),
            SizedBox(width: tokens.spacing.s4),
            Icon(LucideIcons.chevronDown, size: 16, color: colors.inkSubtle),
          ],
        ),
      ),
    );
  }

  Widget _selectorMenuItem({
    required BuildContext context,
    required String label,
    required bool selected,
    required double width,
    required VoidCallback onPressed,
  }) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    return MenuItemButton(
      onPressed: onPressed,
      style: ButtonStyle(
        minimumSize: WidgetStatePropertyAll(Size(width, 44)),
        padding: WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: tokens.spacing.s12),
        ),
        backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
        overlayColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.pressed) ||
              states.contains(WidgetState.hovered) ||
              states.contains(WidgetState.focused)) {
            return colors.hairline;
          }
          return Colors.transparent;
        }),
        foregroundColor: WidgetStatePropertyAll(colors.ink),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(tokens.radii.control),
          ),
        ),
      ),
      child: SizedBox(
        width: width - tokens.spacing.s12 * 2,
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.ink,
                  fontFamily: 'JetBrainsMono',
                ),
              ),
            ),
            if (selected) ...[
              SizedBox(width: tokens.spacing.s8),
              Icon(LucideIcons.check, size: 16, color: colors.primaryText),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildThinkingSelector(
    BuildContext context,
    AppLocalizations l10n,
    ModelGroup group,
  ) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final efforts = group.availableEfforts;
    final current = _thinkingEffort;
    final selected = current != null && efforts.contains(current)
        ? current
        : group.defaultEffort;
    final enabled = !_sending && efforts.length > 1;

    const menuWidth = 176.0;
    return _selectorAnchor(
      context: context,
      key: const ValueKey('chat_thinking_selector'),
      tooltip: l10n.chatThinkingSelectorLabel,
      enabled: enabled,
      menuWidth: menuWidth,
      label: _thinkingLabel(l10n, selected),
      labelColor: enabled ? colors.ink : colors.inkSubtle,
      menuChildren: [
        for (final effort in efforts)
          _selectorMenuItem(
            context: context,
            label: _thinkingLabel(l10n, effort),
            selected: effort == selected,
            width: menuWidth,
            onPressed: () => _selectThinking(effort),
          ),
      ],
    );
  }

  String _thinkingLabel(AppLocalizations l10n, ThinkingEffort effort) {
    return switch (effort) {
      ThinkingEffort.standard => l10n.chatThinkingDefault,
      ThinkingEffort.none => l10n.chatThinkingNone,
      ThinkingEffort.minimal => l10n.chatThinkingMinimal,
      ThinkingEffort.low => l10n.chatThinkingLow,
      ThinkingEffort.medium => l10n.chatThinkingMedium,
      ThinkingEffort.high => l10n.chatThinkingHigh,
      ThinkingEffort.xhigh => l10n.chatThinkingXhigh,
      ThinkingEffort.max => l10n.chatThinkingMax,
    };
  }

  Widget _buildComposer(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final motion = context.motion;
    final selectedGroup = _selectedGroup;
    final focused = _inputFocusNode.hasFocus;
    final canSend =
        !_sending &&
        _defaultModel != null &&
        _inputController.text.trim().isNotEmpty;
    return AnimatedContainer(
      key: const ValueKey('chat_composer'),
      duration: context.reduceMotion ? motion.instant : motion.fast,
      curve: motion.standard,
      padding: EdgeInsets.fromLTRB(
        tokens.spacing.s12,
        tokens.spacing.s12,
        tokens.spacing.s8,
        tokens.spacing.s8,
      ),
      decoration: BoxDecoration(
        color: colors.surface1,
        borderRadius: BorderRadius.circular(tokens.radii.card),
        border: Border.all(
          color: focused ? colors.primaryFocus : colors.borderControl,
          width: focused ? 2 : 1,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('chat_composer_input'),
            controller: _inputController,
            focusNode: _inputFocusNode,
            enabled: !_sending,
            minLines: 1,
            maxLines: 6,
            textInputAction: TextInputAction.send,
            onSubmitted: (_) => _send(),
            onChanged: (_) => setState(() {}),
            style: theme.textTheme.bodyMedium?.copyWith(color: colors.ink),
            cursorColor: colors.primaryFocus,
            decoration: InputDecoration(
              isDense: true,
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              errorBorder: InputBorder.none,
              focusedErrorBorder: InputBorder.none,
              hintText: _defaultModel == null
                  ? l10n.chatPlaceholderModel
                  : l10n.chatComposerHint,
              hintStyle: theme.textTheme.bodySmall?.copyWith(
                color: colors.inkSubtle,
              ),
            ),
          ),
          SizedBox(height: tokens.spacing.s8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: Row(
                      children: [
                        Flexible(
                          flex: 3,
                          child: _buildModelSelector(context, l10n),
                        ),
                        if (selectedGroup != null) ...[
                          SizedBox(width: tokens.spacing.s8),
                          Flexible(
                            flex: 2,
                            child: _buildThinkingSelector(
                              context,
                              l10n,
                              selectedGroup,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(width: tokens.spacing.s8),
              if (_sending)
                SizedBox(
                  width: tokens.spacing.touchTarget,
                  height: tokens.spacing.touchTarget,
                  child: Tooltip(
                    message: l10n.chatStopButton,
                    child: Semantics(
                      button: true,
                      label: l10n.chatStopButton,
                      child: InkResponse(
                        key: const ValueKey('chat_stop_button'),
                        onTap: _stopGeneration,
                        radius: tokens.spacing.s24,
                        child: const Center(
                          child: Icon(LucideIcons.square, size: 16),
                        ),
                      ),
                    ),
                  ),
                )
              else
                SizedBox(
                  width: tokens.spacing.touchTarget,
                  height: tokens.spacing.touchTarget,
                  child: Tooltip(
                    message: l10n.chatSendButton,
                    child: Semantics(
                      button: true,
                      enabled: canSend,
                      label: l10n.chatSendButton,
                      child: InkResponse(
                        key: const ValueKey('chat_send_button'),
                        onTap: canSend ? _send : null,
                        radius: tokens.spacing.s24,
                        containedInkWell: false,
                        child: Center(
                          child: AnimatedContainer(
                            duration: context.reduceMotion
                                ? motion.instant
                                : motion.fast,
                            curve: motion.standard,
                            width: tokens.spacing.s32,
                            height: tokens.spacing.s32,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: canSend ? colors.primary : colors.surface2,
                            ),
                            alignment: Alignment.center,
                            child: Icon(
                              LucideIcons.arrowUp,
                              size: 16,
                              color: canSend
                                  ? colors.onPrimary
                                  : colors.inkSubtle,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
