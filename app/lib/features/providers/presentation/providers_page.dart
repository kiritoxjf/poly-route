import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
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
import 'package:polyroute/l10n/generated/app_localizations.dart';

class ProvidersPage extends ConsumerStatefulWidget {
  const ProvidersPage({super.key});

  @override
  ConsumerState<ProvidersPage> createState() => _ProvidersPageState();
}

class _ProvidersPageState extends ConsumerState<ProvidersPage> {
  bool _loading = true;
  String? _loadError;
  List<ProviderView> _providers = const [];
  final Map<String, List<ModelView>> _models = {};
  final Set<String> _fetching = {};
  final Map<String, String> _modelErrors = {};
  ModelView? _defaultModel;
  String? _settingDefaultKey;
  AuthStartView? _auth;
  int _authToken = 0;
  bool _completingAuth = false;

  CoreBridge get _bridge => ref.read(coreBridgeProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final providers = await _bridge.providerList();
      final models = <String, List<ModelView>>{};
      for (final provider in providers) {
        models[provider.id] = await _bridge.modelList(providerId: provider.id);
      }
      final defaultModel = await _bridge.defaultModelGet();
      if (!mounted) return;
      setState(() {
        _providers = providers;
        _defaultModel = defaultModel;
        _models
          ..clear()
          ..addAll(models);
        _loading = false;
        _loadError = null;
      });
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = localizeCoreError(AppLocalizations.of(context), error);
      });
    }
  }

  Future<void> _setDefaultModel(ModelGroup group) async {
    if (_settingDefaultKey == group.key) return;
    setState(() => _settingDefaultKey = group.key);
    try {
      final selected = await _bridge.defaultModelSet(
        providerId: group.providerId,
        modelId: group.defaultVariant.model.modelId,
      );
      if (!mounted) return;
      setState(() {
        _defaultModel = selected;
        _settingDefaultKey = null;
      });
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() => _settingDefaultKey = null);
      _showError(localizeCoreError(AppLocalizations.of(context), error));
    }
  }

  Future<void> _confirmCursor() async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = dialogContext.tokens.colors;
        return AlertDialog(
          backgroundColor: colors.surface2,
          title: Text(l10n.providersExperimentalTitle),
          content: Text(
            l10n.providersExperimentalBody,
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
              child: Text(l10n.providersExperimentalContinue),
            ),
          ],
        );
      },
    );
    if (confirmed == true && mounted) {
      await _startCursorAuth();
    }
  }

  Future<void> _startCursorAuth() async {
    final l10n = AppLocalizations.of(context);
    try {
      final start = await _bridge.authStart(providerKind: 'cursor');
      if (!mounted) return;
      setState(() => _auth = start);
      await _openBrowser(start.authorizeUrl);
      unawaited(_pollAuth(start));
    } on CoreErrorView catch (error) {
      _showError(localizeCoreError(l10n, error));
    }
  }

  Future<void> _openBrowser(String url) async {
    final opener = ref.read(externalBrowserProvider);
    try {
      await opener(Uri.parse(url));
    } catch (_) {
      if (!mounted) return;
      _showError(AppLocalizations.of(context).errorUnknown);
    }
  }

  Future<void> _pollAuth(AuthStartView start) async {
    final token = ++_authToken;
    final delay = Duration(milliseconds: start.pollIntervalMs.clamp(50, 10000));
    while (mounted && _authToken == token && _auth?.authId == start.authId) {
      await Future<void>.delayed(delay);
      if (!mounted || _authToken != token) return;
      setState(() => _completingAuth = true);
      try {
        final account = await _bridge.authComplete(authId: start.authId);
        if (!mounted || _authToken != token) return;
        setState(() {
          _auth = null;
          _completingAuth = false;
        });
        await _load();
        await _fetchModels(account.providerId);
        return;
      } on CoreErrorView catch (error) {
        if (!mounted || _authToken != token) return;
        if (error.code == 'auth.pending') {
          setState(() => _completingAuth = false);
          continue;
        }
        if (error.retryable) {
          setState(() => _completingAuth = false);
          continue;
        }
        setState(() {
          _auth = null;
          _completingAuth = false;
        });
        _showError(localizeCoreError(AppLocalizations.of(context), error));
        return;
      }
    }
  }

  Future<void> _cancelAuth() async {
    final current = _auth;
    _authToken++;
    if (!mounted) return;
    setState(() {
      _auth = null;
      _completingAuth = false;
    });
    if (current != null) {
      try {
        await _bridge.authCancel(authId: current.authId);
      } on CoreErrorView {
        // Cancelling is best effort; the pending session also expires server-side.
      }
    }
  }

  Future<void> _fetchModels(String providerId) async {
    if (_fetching.contains(providerId)) return;
    setState(() {
      _fetching.add(providerId);
      _modelErrors.remove(providerId);
    });
    try {
      final models = await _bridge.providerFetchModels(providerId: providerId);
      if (!mounted) return;
      setState(() {
        _models[providerId] = models;
        _fetching.remove(providerId);
      });
      await _load();
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() {
        _fetching.remove(providerId);
        _modelErrors[providerId] = localizeCoreError(
          AppLocalizations.of(context),
          error,
        );
      });
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _loadError = message);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return PolyRoutePage(
      title: l10n.providersTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_auth != null) _buildAuthCard(context),
          if (_auth != null) SizedBox(height: context.tokens.spacing.s12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_providers.isEmpty)
            PolyRouteEmptyState(
              icon: LucideIcons300.plug,
              title: l10n.providersEmptyTitle,
              message: l10n.providersEmptyMessage,
              actions: [
                FilledButton.icon(
                  onPressed: _confirmCursor,
                  icon: const Icon(LucideIcons.plus, size: 16),
                  label: Text(l10n.providersAddAction),
                ),
              ],
            )
          else ...[
            if (_loadError != null)
              Padding(
                padding: EdgeInsets.only(bottom: context.tokens.spacing.s12),
                child: Text(
                  _loadError!,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: context.tokens.colors.error),
                ),
              ),
            for (final provider in _providers)
              Padding(
                padding: EdgeInsets.only(bottom: context.tokens.spacing.s12),
                child: _buildProviderCard(context, provider),
              ),
            OutlinedButton.icon(
              onPressed: _confirmCursor,
              icon: const Icon(LucideIcons.plus, size: 16),
              label: Text(l10n.providersAddAction),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildAuthCard(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    return Container(
      padding: EdgeInsets.all(tokens.spacing.s16),
      decoration: BoxDecoration(
        color: colors.surface1,
        borderRadius: BorderRadius.circular(tokens.radii.card),
        border: Border.all(color: colors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.providersAuthWaitingTitle,
            style: theme.textTheme.titleMedium,
          ),
          SizedBox(height: tokens.spacing.s4),
          Text(
            l10n.providersAuthWaitingBody,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.inkSubtle),
          ),
          SizedBox(height: tokens.spacing.s12),
          Row(
            children: [
              if (_completingAuth)
                const Padding(
                  padding: EdgeInsets.only(right: 8),
                  child: SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              Expanded(
                child: Text(
                  l10n.providersAuthPolling,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.primaryText,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: tokens.spacing.s12),
          Wrap(
            spacing: tokens.spacing.s8,
            runSpacing: tokens.spacing.s8,
            children: [
              OutlinedButton(
                onPressed: () => _openBrowser(_auth!.authorizeUrl),
                child: Text(l10n.providersAuthOpenAgain),
              ),
              TextButton(
                onPressed: _cancelAuth,
                child: Text(l10n.providersCancel),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildProviderCard(BuildContext context, ProviderView provider) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final models = _models[provider.id] ?? const <ModelView>[];
    final groups = groupModels(models);
    final fetching = _fetching.contains(provider.id);
    final modelError = _modelErrors[provider.id];
    final isCursor = provider.kind == 'cursor';
    final title = isCursor ? l10n.providersCursorName : provider.name;

    return Container(
      padding: EdgeInsets.all(tokens.spacing.s16),
      decoration: BoxDecoration(
        color: colors.surface1,
        borderRadius: BorderRadius.circular(tokens.radii.card),
        border: Border.all(color: colors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleMedium),
                    SizedBox(height: tokens.spacing.s4),
                    Text(
                      isCursor ? l10n.providersCursorSubtitle : provider.kind,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.inkSubtle,
                      ),
                    ),
                  ],
                ),
              ),
              if (provider.hasAccount)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      LucideIcons.circleCheck,
                      size: 14,
                      color: colors.success,
                    ),
                    SizedBox(width: tokens.spacing.s4),
                    Text(
                      l10n.providersConnected,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.success,
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (!provider.hasAccount) ...[
            SizedBox(height: tokens.spacing.s12),
            FilledButton.icon(
              onPressed: isCursor ? _confirmCursor : null,
              icon: const Icon(LucideIcons.link, size: 16),
              label: Text(
                isCursor ? l10n.providersAddCursor : l10n.providersAddAction,
              ),
            ),
          ] else ...[
            SizedBox(height: tokens.spacing.s12),
            Row(
              children: [
                OutlinedButton.icon(
                  onPressed: fetching ? null : () => _fetchModels(provider.id),
                  icon: fetching
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(LucideIcons.refreshCw, size: 16),
                  label: Text(
                    fetching
                        ? l10n.providersFetchingModels
                        : models.isEmpty
                        ? l10n.providersFetchModels
                        : l10n.providersRefreshModels,
                  ),
                ),
                SizedBox(width: tokens.spacing.s8),
                Text(
                  l10n.providersModelsTitle(groups.length),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.inkSubtle,
                    fontFamily: 'JetBrainsMono',
                  ),
                ),
              ],
            ),
            if (modelError != null) ...[
              SizedBox(height: tokens.spacing.s8),
              Text(
                modelError,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            if (groups.isEmpty) ...[
              SizedBox(height: tokens.spacing.s8),
              Text(
                l10n.providersModelsEmpty,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.inkSubtle,
                ),
              ),
            ] else ...[
              SizedBox(height: tokens.spacing.s12),
              Wrap(
                spacing: tokens.spacing.s8,
                runSpacing: tokens.spacing.s8,
                children: [
                  for (final group in groups) _buildModelChip(context, group),
                ],
              ),
              SizedBox(height: tokens.spacing.s8),
              Text(
                l10n.providersSetDefaultHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.inkSubtle,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildModelChip(BuildContext context, ModelGroup group) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final selected =
        _defaultModel != null && group.containsModel(_defaultModel!);
    final busy = _settingDefaultKey == group.key;
    final label = group.displayLabel;

    return Semantics(
      button: true,
      selected: selected,
      label: '$label, ${l10n.chatModelSetDefault}',
      child: InkWell(
        key: ValueKey('model_chip_${group.providerId}_${group.baseId}'),
        borderRadius: BorderRadius.circular(tokens.radii.control),
        onTap: busy ? null : () => _setDefaultModel(group),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: tokens.spacing.s8,
            vertical: tokens.spacing.s4,
          ),
          decoration: BoxDecoration(
            color: colors.surface2,
            borderRadius: BorderRadius.circular(tokens.radii.control),
            border: Border.all(
              color: selected ? colors.primaryText : colors.hairline,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (selected) ...[
                Icon(
                  LucideIcons.circleCheck,
                  size: 12,
                  color: colors.primaryText,
                ),
                SizedBox(width: tokens.spacing.s4),
              ],
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: selected ? colors.primaryText : colors.inkMuted,
                  fontFamily: 'JetBrainsMono',
                ),
              ),
              if (selected) ...[
                SizedBox(width: tokens.spacing.s4),
                Text(
                  l10n.providersDefaultBadge,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: colors.primaryText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
