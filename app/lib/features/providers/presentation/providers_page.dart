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
  final Set<String> _updatingModels = {};
  final Set<String> _expandedProviders = {};
  AuthStartView? _auth;
  int _authToken = 0;
  bool _completingAuth = false;
  bool _adding = false;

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
      if (!mounted) return;
      setState(() {
        _providers = providers;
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

  Future<void> _setModelEnabled(ModelGroup group, bool enabled) async {
    final providerId = group.providerId;
    if (_updatingModels.contains(providerId) ||
        _fetching.contains(providerId)) {
      return;
    }
    final revision = ref.read(modelCatalogRevisionProvider.notifier);
    setState(() {
      _updatingModels.add(providerId);
      _modelErrors.remove(providerId);
    });
    try {
      final models = await _bridge.modelsSetEnabled(
        providerId: providerId,
        modelIds: [for (final variant in group.variants) variant.model.modelId],
        enabled: enabled,
      );
      revision.bump();
      if (!mounted) return;
      setState(() => _models[providerId] = models);
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() {
        _modelErrors[providerId] = localizeCoreError(
          AppLocalizations.of(context),
          error,
        );
      });
    } finally {
      if (mounted) setState(() => _updatingModels.remove(providerId));
    }
  }

  Future<void> _confirmCursor() async {
    if (_adding || _auth != null) return;
    setState(() => _adding = true);
    try {
      await _confirmCursorSubscription();
    } finally {
      if (mounted) setState(() => _adding = false);
    }
  }

  Future<void> _confirmCursorSubscription() async {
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
    if (_fetching.contains(providerId) ||
        _updatingModels.contains(providerId)) {
      return;
    }
    final revision = ref.read(modelCatalogRevisionProvider.notifier);
    setState(() {
      _fetching.add(providerId);
      _modelErrors.remove(providerId);
    });
    try {
      final models = await _bridge.providerFetchModels(providerId: providerId);
      revision.bump();
      if (!mounted) return;
      setState(() => _models[providerId] = models);
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() {
        _modelErrors[providerId] = localizeCoreError(
          AppLocalizations.of(context),
          error,
        );
      });
    } finally {
      if (mounted) setState(() => _fetching.remove(providerId));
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
    final tokens = context.tokens;
    final providers = _providers.where((provider) => provider.hasAccount);
    return PolyRoutePage(
      title: l10n.providersTitle,
      actions: [
        IconButton(
          tooltip: l10n.providersAddAction,
          onPressed: _adding || _auth != null ? null : _confirmCursor,
          icon: const Icon(LucideIcons.plus),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_auth != null) ...[
            _buildAuthCard(context),
            SizedBox(height: tokens.spacing.s12),
          ],
          if (_loadError != null)
            Padding(
              padding: EdgeInsets.only(bottom: tokens.spacing.s12),
              child: Text(
                _loadError!,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: tokens.colors.error),
              ),
            ),
          if (_loading)
            Padding(
              padding: EdgeInsets.all(tokens.spacing.s24),
              child: const Center(child: CircularProgressIndicator()),
            )
          else if (providers.isEmpty && _auth == null)
            PolyRouteEmptyState(
              icon: LucideIcons300.plug,
              title: l10n.providersEmptyTitle,
              message: l10n.providersEmptyMessage,
            )
          else
            for (final provider in providers)
              Padding(
                key: ValueKey(provider.id),
                padding: EdgeInsets.only(bottom: tokens.spacing.s12),
                child: _buildProviderCard(context, provider),
              ),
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
    final busy = fetching || _updatingModels.contains(provider.id);
    final modelError = _modelErrors[provider.id];
    final isCursor = provider.kind == 'cursor';
    final title = isCursor ? l10n.providersCursorName : provider.name;

    final expanded = _expandedProviders.contains(provider.id);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(tokens.radii.card),
      side: BorderSide(color: colors.hairline),
    );
    final animation = context.reduceMotion
        ? AnimationStyle.noAnimation
        : AnimationStyle(
            duration: context.motion.base,
            curve: context.motion.standard,
          );

    return Material(
      color: colors.surface1,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: ValueKey('provider_details_${provider.id}'),
        shape: const Border(),
        collapsedShape: const Border(),
        expansionAnimationStyle: animation,
        onExpansionChanged: (value) {
          setState(() {
            if (value) {
              _expandedProviders.add(provider.id);
            } else {
              _expandedProviders.remove(provider.id);
            }
          });
        },
        title: Text(title, style: theme.textTheme.titleMedium),
        subtitle: Padding(
          padding: EdgeInsets.only(top: tokens.spacing.s4),
          child: Wrap(
            spacing: tokens.spacing.s8,
            runSpacing: tokens.spacing.s4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                isCursor ? l10n.providersCursorSubtitle : provider.kind,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.inkSubtle,
                ),
              ),
              Text(
                l10n.providersConnected,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.success,
                ),
              ),
            ],
          ),
        ),
        trailing: Icon(
          expanded ? LucideIcons.chevronUp : LucideIcons.chevronDown,
          color: colors.inkMuted,
        ),
        tilePadding: EdgeInsets.symmetric(
          horizontal: tokens.spacing.s16,
          vertical: tokens.spacing.s4,
        ),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        childrenPadding: EdgeInsets.fromLTRB(
          tokens.spacing.s16,
          tokens.spacing.s8,
          tokens.spacing.s16,
          tokens.spacing.s16,
        ),
        children: [
          Wrap(
            spacing: tokens.spacing.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: busy ? null : () => _fetchModels(provider.id),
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
            Text(
              l10n.providersModelAvailabilityHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.inkSubtle,
              ),
            ),
            Material(
              type: MaterialType.transparency,
              child: Column(
                children: [
                  for (final group in groups)
                    _buildModelToggle(context, group, busy: busy),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildModelToggle(
    BuildContext context,
    ModelGroup group, {
    required bool busy,
  }) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final count = group.variants
        .where((variant) => variant.model.enabled)
        .length;
    final bool? enabled = count == 0
        ? false
        : count == group.variants.length
        ? true
        : null;

    return CheckboxListTile(
      key: ValueKey('model_enabled_${group.providerId}_${group.baseId}'),
      value: enabled,
      tristate: true,
      onChanged: busy ? null : (_) => _setModelEnabled(group, enabled != true),
      contentPadding: EdgeInsets.symmetric(horizontal: tokens.spacing.s8),
      side: BorderSide(color: colors.borderControl),
      title: Text(
        group.displayLabel,
        style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'JetBrainsMono'),
      ),
    );
  }
}
