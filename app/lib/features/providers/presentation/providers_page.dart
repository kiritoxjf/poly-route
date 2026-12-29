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
import 'package:polyroute/core/platform/external_browser.dart';
import 'package:polyroute/features/providers/presentation/provider_logo.dart';
import 'package:polyroute/features/providers/presentation/provider_presets.dart';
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
  final Map<String, List<AccountView>> _accounts = {};
  AuthStartView? _auth;
  int _authToken = 0;
  bool _completingAuth = false;
  bool _adding = false;
  final Set<String> _updatingProviders = {};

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
      final accounts = <String, List<AccountView>>{};
      final refreshed = <ProviderView>[];
      for (final provider in providers) {
        var current = provider;
        if (provider.kind == 'cursor' && provider.hasAccount) {
          try {
            current = await _bridge.providerRefreshPlan(
              providerId: provider.id,
            );
          } on CoreErrorView {
            current = provider;
          }
        }
        refreshed.add(current);
        models[current.id] = await _bridge.modelList(providerId: current.id);
        accounts[current.id] = await _bridge.accountList(
          providerId: current.id,
        );
      }
      if (!mounted) return;
      setState(() {
        _providers = refreshed;
        _accounts
          ..clear()
          ..addAll(accounts);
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

  Future<void> _openQuickAdd() async {
    if (_adding || _auth != null) return;
    final kind = await context.push<String>('/providers/add');
    if (!mounted || kind == null) return;
    if (isApiKeyProviderKind(kind)) {
      ref.read(modelCatalogRevisionProvider.notifier).bump();
      await _load();
      return;
    }
    if (kind != 'cursor') return;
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
        await _fetchModelsAfterAuth(account.providerId);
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

  Future<void> _setProviderEnabled(ProviderView provider, bool enabled) async {
    if (_updatingProviders.contains(provider.id)) return;
    setState(() => _updatingProviders.add(provider.id));
    try {
      await _bridge.providerSetEnabled(
        providerId: provider.id,
        enabled: enabled,
      );
      ref.read(modelCatalogRevisionProvider.notifier).bump();
      if (mounted) await _load();
    } on CoreErrorView catch (error) {
      if (mounted) {
        _showError(localizeCoreError(AppLocalizations.of(context), error));
      }
    } finally {
      if (mounted) setState(() => _updatingProviders.remove(provider.id));
    }
  }

  Future<void> _openProvider(ProviderView provider) async {
    final result = await context.push<bool>(
      '/providers/provider/${provider.id}',
    );
    if (mounted && result == true) {
      ref.read(modelCatalogRevisionProvider.notifier).bump();
      await _load();
    }
  }

  Future<void> _fetchModelsAfterAuth(String providerId) async {
    try {
      await _bridge.providerFetchModels(providerId: providerId);
      ref.read(modelCatalogRevisionProvider.notifier).bump();
      if (mounted) await _load();
    } on CoreErrorView catch (error) {
      if (mounted) {
        _showError(localizeCoreError(AppLocalizations.of(context), error));
      }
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: _adding || _auth != null ? null : _openQuickAdd,
              style: OutlinedButton.styleFrom(
                backgroundColor: tokens.colors.primary,
                disabledBackgroundColor: tokens.colors.primary,
                foregroundColor: tokens.colors.onPrimary,
                disabledForegroundColor: tokens.colors.onPrimary,
                side: BorderSide.none,
                minimumSize: Size(
                  tokens.spacing.touchTarget,
                  tokens.spacing.s32,
                ),
                padding: EdgeInsets.symmetric(
                  horizontal: tokens.spacing.s12,
                  vertical: tokens.spacing.s4,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
              ),
              icon: const Icon(LucideIcons.plus, size: 16),
              label: Text(l10n.providersAddAction),
            ),
          ),
          SizedBox(height: tokens.spacing.s8),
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
    final enabledModelCount = groupModels(
      models.where((model) => model.enabled).toList(growable: false),
    ).length;
    final accounts = _accounts[provider.id] ?? const <AccountView>[];
    final credentialSummary = accounts.length == 1
        ? (accounts.first.secretHint ?? l10n.providersSecretConfigured)
        : l10n.providersKeyCount(accounts.length);
    final title = provider.kind == 'cursor'
        ? l10n.providersCursorName
        : provider.name;
    final subscription = provider.kind == 'cursor';
    final titleColor = provider.enabled ? colors.ink : colors.inkTertiary;
    final accountLabel =
        accounts.length == 1 && accounts.first.label.trim().isNotEmpty
        ? accounts.first.label.trim()
        : l10n.providersSubscriptionAccount;
    final middle = subscription
        ? [
            if (provider.planName?.trim().isNotEmpty ?? false)
              provider.planName!.trim(),
          ]
        : [credentialSummary];

    return Semantics(
      button: true,
      label: '${l10n.providersEdit} · $title',
      child: Material(
        color: colors.surface1,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(tokens.radii.card),
          side: BorderSide(color: colors.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _openProvider(provider),
          child: Padding(
            padding: EdgeInsets.all(tokens.spacing.s12),
            child: Row(
              children: [
                ProviderLogo(kind: provider.kind, name: title),
                SizedBox(width: tokens.spacing.s12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: titleColor,
                              ),
                            ),
                          ),
                          if (subscription) ...[
                            SizedBox(width: tokens.spacing.s8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surface2,
                                borderRadius: BorderRadius.circular(
                                  tokens.radii.pill,
                                ),
                              ),
                              child: Text(
                                l10n.providersSubscriptionTag,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: colors.inkMuted,
                                ),
                              ),
                            ),
                          ],
                          if (middle.isNotEmpty) ...[
                            SizedBox(width: tokens.spacing.s8),
                            Flexible(
                              child: Text(
                                middle.first,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.end,
                                style: context.monoText(color: colors.inkMuted),
                              ),
                            ),
                          ],
                        ],
                      ),
                      SizedBox(height: tokens.spacing.s4),
                      Text(
                        subscription
                            ? l10n.providersSubscriptionSummary(
                                accountLabel,
                                enabledModelCount,
                              )
                            : l10n.providersEnabledModelCount(
                                enabledModelCount,
                              ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.inkSubtle,
                        ),
                      ),
                    ],
                  ),
                ),
                Semantics(
                  label: l10n.providersEnable,
                  child: SizedBox(
                    width: tokens.spacing.touchTarget,
                    height: tokens.spacing.touchTarget,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Switch(
                        key: ValueKey('provider_enabled_${provider.id}'),
                        value: provider.enabled,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        onChanged: _updatingProviders.contains(provider.id)
                            ? null
                            : (value) => _setProviderEnabled(provider, value),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: tokens.spacing.s8),
                Icon(
                  LucideIcons.chevronRight,
                  color: colors.inkMuted,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
