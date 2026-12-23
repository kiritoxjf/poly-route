import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/errors/core_error_l10n.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/ffi/core_providers.dart';
import 'package:polyroute/core/models/model_catalog.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/core/widgets/polyroute_page.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

class _UiMessage {
  _UiMessage({required this.role, required this.content});

  final String role;
  String content;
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
  StreamSubscription<ChatEventView>? _subscription;
  final TextEditingController _inputController = TextEditingController();

  CoreBridge get _bridge => ref.read(coreBridgeProvider);

  ModelGroup? get _selectedGroup {
    final model = _defaultModel;
    if (model == null) return null;
    return groupForModel(_models, model);
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _subscription?.cancel();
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
          rows.map((row) => _UiMessage(role: row.role, content: row.content)),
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
      if (!provider.hasAccount) continue;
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

  void _startNewConversation() {
    if (_sending) return;
    setState(() {
      _messages = [];
      _conversationId = null;
      _sendError = null;
    });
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
    setState(() {
      _sending = true;
      _sendError = null;
      _messages.add(_UiMessage(role: 'user', content: text));
      _messages.add(_UiMessage(role: 'assistant', content: ''));
    });
    _subscription = _bridge
        .chatStream(
          conversationId: _conversationId,
          providerId: model.providerId,
          modelId: modelId,
          text: text,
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
              if (event.errorCode != null) {
                _sendError = coreErrorMessageForCode(
                  AppLocalizations.of(context),
                  event.errorCode!,
                );
              }
              if (event.done) {
                _sending = false;
              }
            });
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _sending = false;
              _sendError = error is CoreErrorView
                  ? localizeCoreError(AppLocalizations.of(context), error)
                  : AppLocalizations.of(context).errorUnknown;
            });
          },
          onDone: () {
            if (!mounted || !_sending) return;
            setState(() => _sending = false);
          },
        );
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

    return PolyRoutePage(
      title: l10n.chatTitle,
      actions: [
        if (_messages.isNotEmpty)
          IconButton(
            tooltip: l10n.chatNewAction,
            onPressed: _sending ? null : _startNewConversation,
            icon: const Icon(LucideIcons.plus, size: 20),
          ),
      ],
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
              ),
            SizedBox(height: tokens.spacing.s8),
            _buildModelSelector(context, l10n),
            if (_selectedGroup != null) ...[
              SizedBox(height: tokens.spacing.s8),
              _buildThinkingSelector(context, l10n, _selectedGroup!),
            ],
            SizedBox(height: tokens.spacing.s8),
            _buildComposer(context, l10n),
          ],
        ],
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
    if (isAssistant && message.content.isEmpty && !_sending) {
      return const SizedBox.shrink();
    }
    final content = message.content.isEmpty && isAssistant
        ? l10n.chatSending
        : message.content;
    return Padding(
      padding: EdgeInsets.only(bottom: tokens.spacing.s8),
      child: Container(
        padding: EdgeInsets.all(tokens.spacing.s12),
        decoration: BoxDecoration(
          color: isAssistant ? colors.surface1 : colors.surface2,
          borderRadius: BorderRadius.circular(tokens.radii.card),
          border: Border.all(color: colors.hairline),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isAssistant ? l10n.chatAssistantRole : l10n.chatYouRole,
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.inkSubtle,
              ),
            ),
            SizedBox(height: tokens.spacing.s4),
            SelectableText(
              content,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: message.content.isEmpty && isAssistant
                    ? colors.inkSubtle
                    : colors.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildModelSelector(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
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

    return Container(
      padding: EdgeInsets.symmetric(horizontal: tokens.spacing.s12),
      decoration: BoxDecoration(
        color: colors.surface1,
        borderRadius: BorderRadius.circular(tokens.radii.control),
        border: Border.all(color: colors.hairline),
      ),
      child: Row(
        children: [
          Text(
            l10n.chatModelSelectorLabel,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.inkSubtle,
            ),
          ),
          SizedBox(width: tokens.spacing.s8),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: const ValueKey('chat_model_selector'),
                isExpanded: true,
                dropdownColor: colors.surface2,
                value: selectedKey,
                hint: Text(
                  l10n.chatPlaceholderModel,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.inkSubtle,
                    fontFamily: 'JetBrainsMono',
                  ),
                ),
                items: [
                  for (final group in groups)
                    DropdownMenuItem<String>(
                      value: group.key,
                      child: Text(
                        modelLabel(group),
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.ink,
                          fontFamily: 'JetBrainsMono',
                        ),
                      ),
                    ),
                ],
                onChanged: _sending || groups.isEmpty
                    ? null
                    : (value) {
                        if (value != null) unawaited(_selectModel(value));
                      },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildThinkingSelector(
    BuildContext context,
    AppLocalizations l10n,
    ModelGroup group,
  ) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final efforts = group.availableEfforts;
    final current = _thinkingEffort;
    final selected = current != null && efforts.contains(current)
        ? current
        : group.defaultEffort;
    final enabled = !_sending && efforts.length > 1;

    return Container(
      padding: EdgeInsets.symmetric(horizontal: tokens.spacing.s12),
      decoration: BoxDecoration(
        color: colors.surface1,
        borderRadius: BorderRadius.circular(tokens.radii.control),
        border: Border.all(color: colors.hairline),
      ),
      child: Row(
        children: [
          Text(
            l10n.chatThinkingSelectorLabel,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.inkSubtle,
            ),
          ),
          SizedBox(width: tokens.spacing.s8),
          Expanded(
            child: DropdownButtonHideUnderline(
              child: DropdownButton<ThinkingEffort>(
                key: const ValueKey('chat_thinking_selector'),
                isExpanded: true,
                dropdownColor: colors.surface2,
                value: selected,
                items: [
                  for (final effort in efforts)
                    DropdownMenuItem<ThinkingEffort>(
                      value: effort,
                      child: Text(
                        _thinkingLabel(l10n, effort),
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colors.ink,
                          fontFamily: 'JetBrainsMono',
                        ),
                      ),
                    ),
                ],
                onChanged: enabled ? _selectThinking : null,
              ),
            ),
          ),
        ],
      ),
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
    final tokens = context.tokens;
    final colors = tokens.colors;
    final canSend =
        !_sending &&
        _defaultModel != null &&
        _inputController.text.trim().isNotEmpty;
    return Container(
      padding: EdgeInsets.all(tokens.spacing.s8),
      decoration: BoxDecoration(
        color: colors.surface1,
        borderRadius: BorderRadius.circular(tokens.radii.card),
        border: Border.all(color: colors.hairline),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: TextField(
              key: const ValueKey('chat_composer_input'),
              controller: _inputController,
              enabled: !_sending,
              minLines: 1,
              maxLines: 4,
              textInputAction: TextInputAction.send,
              onSubmitted: (_) => _send(),
              onChanged: (_) => setState(() {}),
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colors.ink),
              decoration: InputDecoration(
                isDense: true,
                border: InputBorder.none,
                hintText: _defaultModel == null
                    ? l10n.chatPlaceholderModel
                    : l10n.chatComposerHint,
                hintStyle: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: colors.inkSubtle),
              ),
            ),
          ),
          SizedBox(width: tokens.spacing.s4),
          if (_sending)
            Padding(
              padding: EdgeInsets.all(tokens.spacing.s8),
              child: SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            IconButton(
              key: const ValueKey('chat_send_button'),
              tooltip: l10n.chatSendButton,
              onPressed: canSend ? _send : null,
              icon: const Icon(LucideIcons.arrowUp, size: 20),
            ),
        ],
      ),
    );
  }
}
