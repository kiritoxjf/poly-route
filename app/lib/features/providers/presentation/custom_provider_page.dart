import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/errors/core_error_l10n.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/ffi/core_providers.dart';
import 'package:polyroute/core/models/model_catalog.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/core/theme/polyroute_tokens.dart';
import 'package:polyroute/core/widgets/polyroute_page.dart';
import 'package:polyroute/features/providers/presentation/provider_presets.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

String _formatUsd(int micros) {
  final dollars = micros / 1000000;
  if (dollars == dollars.roundToDouble()) return dollars.round().toString();
  var text = dollars.toStringAsFixed(4);
  text = text.replaceFirst(RegExp(r'0+$'), '');
  return text.replaceFirst(RegExp(r'\.$'), '');
}

const _protocols = <(String, String)>[
  ('openai_chat', 'providersProtocolOpenAiChat'),
  ('openai_responses', 'providersProtocolOpenAiResponses'),
  ('anthropic_messages', 'providersProtocolAnthropic'),
  ('gemini', 'providersProtocolGemini'),
];

/// Form for adding or editing a custom or preset API-key provider.
class CustomProviderPage extends ConsumerStatefulWidget {
  const CustomProviderPage({super.key, this.providerId, this.presetKind});

  final String? providerId;

  /// When set to a built-in preset kind, the form is prefilled and the saved
  /// provider keeps that kind.
  final String? presetKind;

  @override
  ConsumerState<CustomProviderPage> createState() => _CustomProviderPageState();
}

class _CustomProviderPageState extends ConsumerState<CustomProviderPage> {
  final _name = TextEditingController();
  final _baseUrl = TextEditingController();
  final _apiKey = TextEditingController();
  final _models = TextEditingController();
  final _modelSearch = TextEditingController();
  String _protocol = 'openai_chat';
  bool _showKey = false;
  bool _busy = false;
  bool _loadingProvider = false;
  String? _error;
  String? _status;
  String? _createdProviderId;
  List<ModelView> _fetchedModels = const [];
  final Set<String> _selectedFetchedModelIds = <String>{};

  CoreBridge get _bridge => ref.read(coreBridgeProvider);
  bool get _isEditing => widget.providerId != null;
  ProviderPreset? get _preset => providerPresetByKind(widget.presetKind);
  bool get _isChatGptPreset => _preset?.kind == 'chatgpt';

  @override
  void initState() {
    super.initState();
    if (_isEditing) {
      _loadProvider();
    } else if (_preset != null) {
      _name.text = _preset!.name;
      _protocol = _preset!.protocol;
      _baseUrl.text = _preset!.baseUrl;
    }
  }

  Future<void> _loadProvider() async {
    setState(() => _loadingProvider = true);
    try {
      final providers = await _bridge.providerList();
      final provider = providers.firstWhere(
        (item) => item.id == widget.providerId,
      );
      final accounts = await _bridge.accountList(providerId: provider.id);
      final models = await _bridge.modelList(providerId: provider.id);
      if (!mounted) return;
      setState(() {
        _name.text = provider.name;
        _baseUrl.text = provider.baseUrl ?? '';
        _protocol = provider.protocol ?? _protocol;
        // Cached models belong to the selectable exposure list, not the
        // manual Model IDs field.
        _models.clear();
        _selectedFetchedModelIds.addAll(
          models.where((model) => model.enabled).map((model) => model.modelId),
        );
        _fetchedModels = models;
        _createdProviderId = provider.id;
        _status = accounts.isEmpty ? null : accounts.first.label;
      });
    } on Object catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _loadingProvider = false);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _baseUrl.dispose();
    _apiKey.dispose();
    _models.dispose();
    _modelSearch.dispose();
    super.dispose();
  }

  List<String> _manualModelIds() {
    return _models.text
        .split(RegExp(r'[,\n]'))
        .map((item) => item.trim())
        .where((item) => item.isNotEmpty)
        .toSet()
        .toList();
  }

  List<String> _modelIds() {
    return {..._manualModelIds(), ..._selectedFetchedModelIds}.toList();
  }

  List<ModelView> _visibleFetchedModels() {
    final query = _modelSearch.text.trim().toLowerCase();
    if (query.isEmpty) return _fetchedModels;
    return _fetchedModels
        .where((model) {
          return model.modelId.toLowerCase().contains(query) ||
              model.displayName.toLowerCase().contains(query);
        })
        .toList(growable: false);
  }

  String? _validate(AppLocalizations l10n) {
    if (_name.text.trim().isEmpty) return l10n.errorValidationInvalidArgument;
    if (_baseUrl.text.trim().isEmpty) {
      return l10n.errorValidationInvalidArgument;
    }
    if (_preset != null &&
        _preset!.requiresApiKey &&
        !_isEditing &&
        _apiKey.text.trim().isEmpty) {
      return l10n.providersPresetApiKeyRequired(_preset!.name);
    }
    return null;
  }

  Future<bool> _confirmCleartext(AppLocalizations l10n) async {
    final uri = Uri.tryParse(_baseUrl.text.trim());
    if (uri == null || uri.scheme != 'http') return true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = dialogContext.tokens.colors;
        return AlertDialog(
          backgroundColor: colors.surface2,
          title: Text(l10n.providersCleartextTitle),
          content: Text(
            l10n.providersCleartextBody,
            style: Theme.of(dialogContext).textTheme.bodyMedium
                ?.copyWith(color: colors.inkMuted),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.providersCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.providersCleartextContinue),
            ),
          ],
        );
      },
    );
    return confirmed ?? false;
  }

  bool get _allowInsecureHttp => _baseUrl.text.trim().startsWith('http://');

  Future<void> _probe(AppLocalizations l10n) async {
    final error = _validate(l10n);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    if (!await _confirmCleartext(l10n)) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _status = null;
      _fetchedModels = const [];
      _selectedFetchedModelIds.clear();
    });
    try {
      final models = await _bridge.providerProbeModels(
        protocol: _protocol,
        baseUrl: _baseUrl.text.trim(),
        apiKey: _apiKey.text.trim(),
        allowInsecureHttp: _allowInsecureHttp,
      );
      if (!mounted) return;
      final uniqueModels = <String, ModelView>{
        for (final model in models) model.modelId: model,
      }.values.toList(growable: false);
      setState(() {
        _fetchedModels = uniqueModels;
        _selectedFetchedModelIds
          ..clear()
          ..addAll(uniqueModels.map((model) => model.modelId));
      });
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() => _error = localizeCoreError(l10n, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _test(AppLocalizations l10n) async {
    final error = _validate(l10n);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    final ids = _modelIds();
    if (ids.isEmpty) {
      setState(() => _error = l10n.providersCustomModelsHint);
      return;
    }
    if (!await _confirmCleartext(l10n)) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _status = null;
    });
    try {
      final duration = await _bridge.providerTestModel(
        protocol: _protocol,
        baseUrl: _baseUrl.text.trim(),
        apiKey: _apiKey.text.trim(),
        allowInsecureHttp: _allowInsecureHttp,
        modelId: ids.first,
      );
      if (!mounted) return;
      setState(() => _status = l10n.providersCustomTestOk(duration));
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() => _error = localizeCoreError(l10n, error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(AppLocalizations l10n) async {
    if (_isEditing && _createdProviderId != null) {
      await _updateExisting(l10n, _createdProviderId!);
      return;
    }
    if (_createdProviderId != null) {
      await _fetchAfterSave(l10n, _createdProviderId!);
      return;
    }
    final error = _validate(l10n);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    if (!await _confirmCleartext(l10n)) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _status = null;
    });
    ProviderView created;
    try {
      created = await _bridge.providerCreate(
        name: _name.text.trim(),
        protocol: _protocol,
        baseUrl: _baseUrl.text.trim(),
        apiKey: _apiKey.text.trim(),
        allowInsecureHttp: _allowInsecureHttp,
        modelIds: _modelIds(),
        kind: _preset?.kind ?? 'custom',
      );
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = localizeCoreError(l10n, error);
      });
      return;
    }
    _createdProviderId = created.id;
    await _fetchAfterSave(l10n, created.id);
  }

  Future<void> _updateExisting(AppLocalizations l10n, String providerId) async {
    final error = _validate(l10n);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    if (!await _confirmCleartext(l10n)) return;
    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _bridge.providerUpdate(
        providerId: providerId,
        name: _name.text.trim(),
        protocol: _protocol,
        baseUrl: _baseUrl.text.trim(),
        apiKey: _apiKey.text.trim(),
        allowInsecureHttp: _allowInsecureHttp,
      );
      final modelIds = _fetchedModels.map((model) => model.modelId).toList();
      final disabledIds = modelIds
          .where((modelId) => !_selectedFetchedModelIds.contains(modelId))
          .toList();
      final enabledIds = modelIds
          .where(_selectedFetchedModelIds.contains)
          .toList();
      if (disabledIds.isNotEmpty) {
        await _bridge.modelsSetEnabled(
          providerId: providerId,
          modelIds: disabledIds,
          enabled: false,
        );
      }
      if (enabledIds.isNotEmpty) {
        await _bridge.modelsSetEnabled(
          providerId: providerId,
          modelIds: enabledIds,
          enabled: true,
        );
      }
      final manualIds = _manualModelIds();
      if (manualIds.isNotEmpty) {
        await _bridge.providerAddModels(
          providerId: providerId,
          modelIds: manualIds,
        );
      }
      ref.read(modelCatalogRevisionProvider.notifier).bump();
      if (!mounted) return;
      context.pop(true);
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = localizeCoreError(l10n, error);
      });
    }
  }

  Future<void> _fetchAfterSave(AppLocalizations l10n, String providerId) async {
    setState(() {
      _busy = true;
      _error = null;
      _status = null;
    });
    try {
      await _bridge.providerFetchModels(providerId: providerId);
      if (!mounted) return;
      context.pop(true);
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error =
            '${l10n.providersCustomFetchFailed} '
            '${localizeCoreError(l10n, error)}';
      });
    }
  }

  Future<void> _addManualModels(AppLocalizations l10n) async {
    final ids = _modelIds();
    final providerId = _createdProviderId;
    if (ids.isEmpty || providerId == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _bridge.providerAddModels(providerId: providerId, modelIds: ids);
      if (!mounted) return;
      context.pop(true);
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = localizeCoreError(l10n, error);
      });
    }
  }

  void _setFetchedModelsSelected(bool selected) {
    setState(() {
      if (selected) {
        _selectedFetchedModelIds.addAll(
          _fetchedModels.map((model) => model.modelId),
        );
      } else {
        _selectedFetchedModelIds.clear();
      }
    });
  }

  Widget _buildFetchedModelList(BuildContext context, AppLocalizations l10n) {
    if (_fetchedModels.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final visibleModels = _visibleFetchedModels();
    final allSelected =
        _selectedFetchedModelIds.length == _fetchedModels.length;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(tokens.spacing.s8),
      decoration: BoxDecoration(
        color: colors.surface1,
        border: Border.all(color: colors.hairline),
        borderRadius: BorderRadius.circular(tokens.radii.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.providersCustomFetchedModels,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => _setFetchedModelsSelected(!allSelected),
                child: Text(
                  allSelected
                      ? l10n.providersCustomClearModels
                      : l10n.providersCustomSelectAllModels,
                ),
              ),
            ],
          ),
          SizedBox(height: tokens.spacing.s4),
          TextField(
            key: const ValueKey('custom_provider_model_search'),
            controller: _modelSearch,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: l10n.providersCustomSearchModels,
              prefixIcon: const Icon(LucideIcons.search, size: 18),
            ),
          ),
          SizedBox(height: tokens.spacing.s4),
          if (visibleModels.isEmpty)
            Padding(
              padding: EdgeInsets.all(tokens.spacing.s8),
              child: Text(
                l10n.providersCustomNoMatchingModels,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.inkMuted,
                ),
              ),
            )
          else
            for (final model in visibleModels)
              Material(
                color: Colors.transparent,
                child: CheckboxListTile(
                  key: ValueKey('custom_provider_fetched_${model.modelId}'),
                  value: _selectedFetchedModelIds.contains(model.modelId),
                  onChanged: _busy
                      ? null
                      : (selected) {
                          setState(() {
                            if (selected ?? false) {
                              _selectedFetchedModelIds.add(model.modelId);
                            } else {
                              _selectedFetchedModelIds.remove(model.modelId);
                            }
                          });
                        },
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  side: BorderSide(color: colors.borderControl),
                  title: Text(
                    model.displayName.isEmpty
                        ? model.modelId
                        : model.displayName,
                    style: context.monoText(color: colors.ink),
                  ),
                  subtitle: _fetchedSubtitle(model, colors),
                ),
              ),
        ],
      ),
    );
  }

  Widget? _fetchedSubtitle(ModelView model, PolyRouteColors colors) {
    final parts = <String>[
      if (model.displayName != model.modelId) model.modelId,
      if (model.contextTokenLimit case final limit?)
        formatContextWindow(limit),
      if (model.inputPriceMicros case final input?)
        if (model.outputPriceMicros case final output?)
          AppLocalizations.of(context).providersModelTokenPrice(
            _formatUsd(input),
            _formatUsd(output),
          ),
    ];
    if (parts.isEmpty) return null;
    return Text(
      parts.join(' · '),
      style: context.monoText(color: colors.inkMuted),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;

    return PolyRoutePage(
      title: _isEditing
          ? l10n.providersEdit
          : _preset?.name ?? l10n.providersCustomTitle,
      leading: IconButton(
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        onPressed: _busy || _loadingProvider ? null : () => context.pop(),
        icon: const Icon(LucideIcons.arrowLeft, size: 24),
      ),
      footer: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton(
            onPressed: _busy || _loadingProvider ? null : () => context.pop(),
            child: Text(l10n.providersCancel),
          ),
          SizedBox(width: tokens.spacing.s8),
          FilledButton(
            key: const ValueKey('custom_provider_save'),
            onPressed: _busy || _loadingProvider ? null : () => _save(l10n),
            child: Text(l10n.providersCustomSave),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('custom_provider_name'),
            controller: _name,
            enabled: !_busy,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(labelText: l10n.providersCustomName),
          ),
          SizedBox(height: tokens.spacing.s12),
          Text(
            l10n.providersCustomProtocol,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.inkSubtle),
          ),
          SizedBox(height: tokens.spacing.s8),
          Wrap(
            spacing: tokens.spacing.s8,
            runSpacing: tokens.spacing.s8,
            children: [
              for (final (id, key) in _protocols)
                _ProtocolChip(
                  key: ValueKey('custom_protocol_$id'),
                  label: _protocolLabel(l10n, key),
                  selected: _protocol == id,
                  enabled: !_busy,
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _protocol = id);
                  },
                ),
            ],
          ),
          SizedBox(height: tokens.spacing.s12),
          TextField(
            key: const ValueKey('custom_provider_base_url'),
            controller: _baseUrl,
            enabled: !_busy,
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(labelText: l10n.providersCustomBaseUrl),
          ),
          SizedBox(height: tokens.spacing.s12),
          TextField(
            key: const ValueKey('custom_provider_api_key'),
            controller: _apiKey,
            enabled: !_busy,
            obscureText: !_showKey,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: l10n.providersCustomApiKey,
              helperText: _isChatGptPreset
                  ? l10n.providersChatGptApiKeyHint
                  : _preset != null && _preset!.requiresApiKey
                  ? l10n.providersPresetApiKeyHint
                  : l10n.providersCustomApiKeyHint,
              suffixIcon: TextButton(
                onPressed: () => setState(() => _showKey = !_showKey),
                child: Text(
                  _showKey
                      ? l10n.providersCustomHideKey
                      : l10n.providersCustomShowKey,
                ),
              ),
            ),
          ),
          SizedBox(height: tokens.spacing.s12),
          TextField(
            key: const ValueKey('custom_provider_models'),
            controller: _models,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: l10n.providersCustomModels,
              hintText: l10n.providersCustomModelsHint,
            ),
          ),
          if (_fetchedModels.isNotEmpty) ...[
            SizedBox(height: tokens.spacing.s12),
            _buildFetchedModelList(context, l10n),
          ],
          SizedBox(height: tokens.spacing.s12),
          Wrap(
            spacing: tokens.spacing.s8,
            runSpacing: tokens.spacing.s8,
            children: [
              OutlinedButton(
                key: const ValueKey('custom_provider_fetch'),
                onPressed: _busy ? null : () => _probe(l10n),
                child: Text(l10n.providersCustomFetch),
              ),
              OutlinedButton(
                key: const ValueKey('custom_provider_test'),
                onPressed: _busy ? null : () => _test(l10n),
                child: Text(l10n.providersCustomTest),
              ),
            ],
          ),
          if (_error != null) ...[
            SizedBox(height: tokens.spacing.s12),
            Text(
              _error!,
              key: const ValueKey('custom_provider_error'),
              style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
            ),
            if (_createdProviderId != null && _modelIds().isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  key: const ValueKey('custom_provider_save_manual'),
                  onPressed: _busy ? null : () => _addManualModels(l10n),
                  child: Text(l10n.providersCustomSaveManual),
                ),
              ),
          ],
          if (_status != null) ...[
            SizedBox(height: tokens.spacing.s12),
            Text(
              _status!,
              key: const ValueKey('custom_provider_status'),
              style: theme.textTheme.bodySmall?.copyWith(color: colors.success),
            ),
          ],
        ],
      ),
    );
  }

  String _protocolLabel(AppLocalizations l10n, String key) {
    return switch (key) {
      'providersProtocolOpenAiChat' => l10n.providersProtocolOpenAiChat,
      'providersProtocolOpenAiResponses' =>
        l10n.providersProtocolOpenAiResponses,
      'providersProtocolAnthropic' => l10n.providersProtocolAnthropic,
      _ => l10n.providersProtocolGemini,
    };
  }
}

class _ProtocolChip extends StatelessWidget {
  const _ProtocolChip({
    required this.label,
    required this.selected,
    required this.enabled,
    required this.onTap,
    super.key,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final theme = Theme.of(context);
    final background = selected ? colors.primary : colors.surface2;
    final foreground = selected ? colors.onPrimary : colors.inkMuted;
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(tokens.radii.control),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: tokens.spacing.touchTarget,
              minHeight: tokens.spacing.touchTarget,
            ),
            child: Align(
              widthFactor: 1,
              heightFactor: 1,
              child: AnimatedContainer(
                duration: context.reduceMotion
                    ? Duration.zero
                    : context.motion.fast,
                padding: EdgeInsets.symmetric(
                  horizontal: tokens.spacing.s8,
                  vertical: tokens.spacing.s4,
                ),
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(tokens.radii.control),
                  border: Border.all(
                    color: selected ? colors.primary : colors.hairline,
                  ),
                ),
                child: Text(
                  label,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: foreground,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
