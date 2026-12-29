import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/errors/core_error_l10n.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/ffi/core_providers.dart';
import 'package:polyroute/core/models/model_catalog.dart';
import 'package:polyroute/core/platform/external_browser.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/core/widgets/polyroute_page.dart';
import 'package:polyroute/features/providers/presentation/provider_logo.dart';
import 'package:polyroute/features/providers/presentation/provider_presets.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

const _protocols = [
  ('openai_chat', 'providersProtocolOpenAiChat'),
  ('openai_responses', 'providersProtocolOpenAiResponses'),
  ('anthropic_messages', 'providersProtocolAnthropic'),
  ('gemini', 'providersProtocolGemini'),
];

class ProviderDetailPage extends ConsumerStatefulWidget {
  const ProviderDetailPage({super.key, required this.providerId});

  final String providerId;

  @override
  ConsumerState<ProviderDetailPage> createState() => _ProviderDetailPageState();
}

class _ProviderDetailPageState extends ConsumerState<ProviderDetailPage> {
  bool _loading = true;
  String? _loadError;
  ProviderView? _provider;
  List<AccountView> _accounts = const [];
  List<ModelView> _models = const [];
  Map<String, PlanUsageView?> _accountUsage = const {};
  String? _modelsError;
  bool _fetchingModels = false;
  String? _accountsError;
  final Set<String> _updatingGroups = {};
  final Set<String> _deletingAccounts = {};
  bool _addingAccount = false;

  AuthStartView? _auth;
  int _authToken = 0;
  bool _completingAuth = false;

  final _nameController = TextEditingController();
  final _baseUrlController = TextEditingController();
  String _protocol = 'openai_chat';
  bool _configInitialized = false;
  bool _savingConfig = false;
  String? _configError;
  bool _configSaved = false;

  CoreBridge get _bridge => ref.read(coreBridgeProvider);

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _authToken++;
    _nameController.dispose();
    _baseUrlController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final providers = await _bridge.providerList();
      if (!mounted) return;
      final l10n = AppLocalizations.of(context);
      ProviderView? provider;
      for (final item in providers) {
        if (item.id == widget.providerId) {
          provider = item;
          break;
        }
      }
      if (provider == null) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _provider = null;
          _loadError = l10n.errorUnknown;
        });
        return;
      }
      final found = provider;
      final accounts = await _bridge.accountList(providerId: found.id);
      var loaded = found;
      if (loaded.kind == 'cursor' && accounts.isNotEmpty) {
        try {
          loaded = await _bridge.providerRefreshPlan(providerId: loaded.id);
        } on CoreErrorView {
          // Keep the local label when the upstream plan refresh fails.
        }
      }
      final models = await _bridge.modelList(providerId: loaded.id);
      final usage = <String, PlanUsageView?>{};
      if (loaded.kind == 'cursor') {
        for (final account in accounts) {
          try {
            usage[account.id] = await _bridge.accountPlanUsage(
              accountId: account.id,
            );
          } on CoreErrorView {
            usage[account.id] = null;
          }
        }
      }
      if (!mounted) return;
      setState(() {
        _provider = loaded;
        _accounts = accounts;
        _models = models;
        _accountUsage = usage;
        _loading = false;
        _loadError = null;
        if (!_configInitialized && _isApiKeyProvider(loaded.kind)) {
          _configInitialized = true;
          _nameController.text = loaded.name;
          _baseUrlController.text = loaded.baseUrl ?? '';
          _protocol = loaded.protocol ?? 'openai_chat';
        }
      });
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = localizeCoreError(AppLocalizations.of(context), error);
      });
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  String _providerTitle(ProviderView provider, AppLocalizations l10n) {
    return provider.kind == 'cursor' ? l10n.providersCursorName : provider.name;
  }

  bool _isApiKeyProvider(String kind) => isApiKeyProviderKind(kind);

  Future<void> _addAccount() async {
    final provider = _provider;
    if (provider == null || _addingAccount || _auth != null) return;
    if (provider.kind == 'cursor') {
      await _confirmCursorSubscription();
    } else {
      await _showAddApiKeyAccountDialog(provider);
    }
  }

  Future<void> _showAddApiKeyAccountDialog(ProviderView provider) async {
    final account = await showDialog<AccountView>(
      context: context,
      builder: (_) =>
          _AddAccountDialog(providerId: provider.id, bridge: _bridge),
    );
    if (account == null || !mounted) return;
    await _load();
    if (mounted) {
      ref.read(modelCatalogRevisionProvider.notifier).bump();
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
    setState(() {
      _addingAccount = true;
      _accountsError = null;
    });
    try {
      final start = await _bridge.authStart(providerKind: 'cursor');
      if (!mounted) return;
      setState(() => _auth = start);
      await _openBrowser(start.authorizeUrl);
      unawaited(_pollAuth(start));
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() => _accountsError = localizeCoreError(l10n, error));
    } finally {
      if (mounted) setState(() => _addingAccount = false);
    }
  }

  Future<void> _openBrowser(String url) async {
    final opener = ref.read(externalBrowserProvider);
    try {
      await opener(Uri.parse(url));
    } catch (_) {
      if (!mounted) return;
      _showSnack(AppLocalizations.of(context).errorUnknown);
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
        await _bridge.authComplete(authId: start.authId);
        if (!mounted || _authToken != token) return;
        setState(() {
          _auth = null;
          _completingAuth = false;
        });
        await _load();
        try {
          await _bridge.providerFetchModels(providerId: widget.providerId);
          if (mounted) await _load();
        } on CoreErrorView {
          // Account is connected even if the model catalog refresh fails.
        }
        if (mounted) {
          ref.read(modelCatalogRevisionProvider.notifier).bump();
        }
        return;
      } on CoreErrorView catch (error) {
        if (!mounted || _authToken != token) return;
        if (error.code == 'auth.pending' || error.retryable) {
          setState(() => _completingAuth = false);
          continue;
        }
        setState(() {
          _auth = null;
          _completingAuth = false;
        });
        _showSnack(localizeCoreError(AppLocalizations.of(context), error));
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
        // Best effort; the pending session also expires server-side.
      }
    }
  }

  Future<void> _deleteAccount(AccountView account) async {
    final l10n = AppLocalizations.of(context);
    if (_accounts.length <= 1 || _deletingAccounts.contains(account.id)) return;
    final label = account.label.trim().isEmpty
        ? l10n.providersSubscriptionAccount
        : account.label.trim();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = dialogContext.tokens.colors;
        return AlertDialog(
          backgroundColor: colors.surface2,
          title: Text(l10n.providersDeleteAccountTitle),
          content: Text(
            l10n.providersDeleteAccountBody(label),
            style: Theme.of(dialogContext).textTheme.bodyMedium
                ?.copyWith(color: colors.inkMuted),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: Text(l10n.providersCancel),
            ),
            FilledButton(
              key: const ValueKey('account_delete_confirm'),
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: Text(l10n.providersDelete),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _deletingAccounts.add(account.id);
      _accountsError = null;
    });
    try {
      await _bridge.accountDelete(accountId: account.id);
      if (mounted) {
        ref.read(modelCatalogRevisionProvider.notifier).bump();
        await _load();
      }
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() => _accountsError = localizeCoreError(l10n, error));
    } finally {
      if (mounted) setState(() => _deletingAccounts.remove(account.id));
    }
  }

  Future<void> _refreshModels() async {
    final l10n = AppLocalizations.of(context);
    if (_fetchingModels) return;
    setState(() {
      _fetchingModels = true;
      _modelsError = null;
    });
    try {
      await _bridge.providerFetchModels(providerId: widget.providerId);
      final models = await _bridge.modelList(providerId: widget.providerId);
      if (!mounted) return;
      setState(() => _models = models);
      ref.read(modelCatalogRevisionProvider.notifier).bump();
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() {
        _modelsError =
            '${l10n.providersModelsError} ${localizeCoreError(l10n, error)}';
      });
    } finally {
      if (mounted) setState(() => _fetchingModels = false);
    }
  }

  Future<void> _toggleModelGroup(ModelGroup group, bool enabled) async {
    if (_updatingGroups.contains(group.key)) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _updatingGroups.add(group.key));
    try {
      final models = await _bridge.modelsSetEnabled(
        providerId: widget.providerId,
        modelIds: group.variants
            .map((variant) => variant.model.modelId)
            .toList(growable: false),
        enabled: enabled,
      );
      if (!mounted) return;
      setState(() {
        _models = models;
        _modelsError = null;
      });
      ref.read(modelCatalogRevisionProvider.notifier).bump();
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      _showSnack(localizeCoreError(l10n, error));
    } finally {
      if (mounted) setState(() => _updatingGroups.remove(group.key));
    }
  }

  Future<bool> _confirmCleartext() async {
    final l10n = AppLocalizations.of(context);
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

  Future<void> _saveConfig() async {
    final l10n = AppLocalizations.of(context);
    final name = _nameController.text.trim();
    final baseUrl = _baseUrlController.text.trim();
    if (name.isEmpty || baseUrl.isEmpty) {
      setState(() {
        _configError = l10n.errorValidationInvalidArgument;
        _configSaved = false;
      });
      return;
    }
    final insecure = baseUrl.startsWith('http://');
    if (insecure && !await _confirmCleartext()) return;
    if (!mounted) return;
    setState(() {
      _savingConfig = true;
      _configError = null;
      _configSaved = false;
    });
    try {
      await _bridge.providerUpdate(
        providerId: widget.providerId,
        name: name,
        protocol: _protocol,
        baseUrl: baseUrl,
        apiKey: '',
        allowInsecureHttp: insecure,
      );
      ref.read(modelCatalogRevisionProvider.notifier).bump();
      await _load();
      if (!mounted) return;
      setState(() => _configSaved = true);
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() => _configError = localizeCoreError(l10n, error));
    } finally {
      if (mounted) setState(() => _savingConfig = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final provider = _provider;
    final title = provider == null
        ? l10n.providersEdit
        : _providerTitle(provider, l10n);

    return PolyRoutePage(
      key: ValueKey('provider_detail_${widget.providerId}'),
      title: title,
      leading: IconButton(
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        onPressed: () => context.pop(true),
        icon: const Icon(LucideIcons.arrowLeft, size: 24),
      ),
      child: _loading
          ? Padding(
              padding: EdgeInsets.all(tokens.spacing.s24),
              child: const Center(child: CircularProgressIndicator()),
            )
          : provider == null
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _loadError ?? l10n.errorUnknown,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.error,
                  ),
                ),
                SizedBox(height: tokens.spacing.s12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton(
                    onPressed: () {
                      setState(() => _loading = true);
                      unawaited(_load());
                    },
                    child: Text(l10n.providersRetry),
                  ),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildProviderHeader(context, provider, title),
                SizedBox(height: tokens.spacing.s24),
                _buildAccountsSection(context, provider, l10n),
                SizedBox(height: tokens.spacing.s24),
                _buildModelsSection(context, l10n),
                if (_isApiKeyProvider(provider.kind)) ...[
                  SizedBox(height: tokens.spacing.s24),
                  _buildConfigSection(context, l10n),
                ],
              ],
            ),
    );
  }

  Widget _buildProviderHeader(
    BuildContext context,
    ProviderView provider,
    String title,
  ) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final subscription = provider.kind == 'cursor';
    return Row(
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
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  if (subscription) ...[
                    SizedBox(width: tokens.spacing.s8),
                    _Tag(label: l10n.providersSubscriptionTag),
                  ],
                ],
              ),
              SizedBox(height: tokens.spacing.s4),
              Text(
                l10n.providersAccountCount(_accounts.length),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.inkSubtle,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildAccountsSection(
    BuildContext context,
    ProviderView provider,
    AppLocalizations l10n,
  ) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final cursor = provider.kind == 'cursor';
    final busy = _addingAccount || _savingConfig;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.providersAccountsTitle,
                style: theme.textTheme.titleMedium,
              ),
            ),
            OutlinedButton.icon(
              key: const ValueKey('provider_add_account'),
              onPressed: busy || _auth != null ? null : _addAccount,
              icon: const Icon(LucideIcons.plus, size: 16),
              label: Text(l10n.providersAddAccount),
            ),
          ],
        ),
        SizedBox(height: tokens.spacing.s8),
        if (_auth != null) ...[
          _buildAuthCard(context),
          SizedBox(height: tokens.spacing.s8),
        ],
        if (_accountsError != null) ...[
          Text(
            _accountsError!,
            key: const ValueKey('provider_accounts_error'),
            style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
          ),
          SizedBox(height: tokens.spacing.s8),
        ],
        for (final account in _accounts)
          Padding(
            padding: EdgeInsets.only(bottom: tokens.spacing.s8),
            child: _buildAccountRow(
              context,
              account: account,
              cursor: cursor,
              l10n: l10n,
              canDelete: _accounts.length > 1 && _auth == null && !busy,
            ),
          ),
      ],
    );
  }

  Widget _buildAccountUsage(
    BuildContext context,
    AppLocalizations l10n,
    String accountId,
  ) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final usage = _accountUsage[accountId];
    final locale = Localizations.localeOf(context).toString();
    final money = NumberFormat.simpleCurrency(name: 'USD', locale: locale);
    return Column(
      key: ValueKey('account_plan_usage_$accountId'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          l10n.providersPlanUsageTitle,
          style: theme.textTheme.bodySmall?.copyWith(color: colors.inkSubtle),
        ),
        SizedBox(height: tokens.spacing.s8),
        if (usage == null)
          Text(
            l10n.providersPlanUsageUnavailable,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.inkSubtle),
          )
        else ...[
          if (usage.totalPercent != null) ...[
            _UsageBar(percent: usage.totalPercent!),
            SizedBox(height: tokens.spacing.s8),
          ],
          if (usage.totalPercent != null ||
              usage.cycleEndMs != null ||
              (usage.spendCents != null &&
                  usage.limitCents != null &&
                  usage.remainingCents != null))
            Text(
              [
                if (usage.totalPercent != null)
                  l10n.providersPlanUsagePercent(usage.totalPercent!.round()),
                if (usage.spendCents != null &&
                    usage.limitCents != null &&
                    usage.remainingCents != null)
                  l10n.providersPlanUsageAmounts(
                    money.format(usage.spendCents! / 100),
                    money.format(usage.limitCents! / 100),
                    money.format(usage.remainingCents! / 100),
                  ),
                if (usage.cycleEndMs != null)
                  l10n.providersPlanUsageResets(
                    DateFormat.yMMMd(locale).format(
                      DateTime.fromMillisecondsSinceEpoch(
                        usage.cycleEndMs!,
                        isUtc: true,
                      ).toLocal(),
                    ),
                  ),
              ].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.inkSubtle,
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildAuthCard(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    return Container(
      key: const ValueKey('provider_auth_waiting'),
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

  Widget _buildAccountRow(
    BuildContext context, {
    required AccountView account,
    required bool cursor,
    required AppLocalizations l10n,
    required bool canDelete,
  }) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final label = account.label.trim().isEmpty
        ? l10n.providersSubscriptionAccount
        : account.label.trim();
    final hint = account.secretHint ?? l10n.providersSecretConfigured;
    final subtitle = cursor
        ? l10n.providersConnected
        : '${l10n.providersConnected} · $hint';
    final deleting = _deletingAccounts.contains(account.id);
    return Container(
      key: ValueKey('provider_account_${account.id}'),
      padding: EdgeInsets.fromLTRB(
        tokens.spacing.s12,
        tokens.spacing.s8,
        tokens.spacing.s8,
        tokens.spacing.s8,
      ),
      decoration: BoxDecoration(
        color: colors.surface1,
        borderRadius: BorderRadius.circular(tokens.radii.card),
        border: Border.all(color: colors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium,
                    ),
                    SizedBox(height: tokens.spacing.s4),
                    Text(
                      deleting ? l10n.providersFetchingModels : subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.inkSubtle,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                key: ValueKey('account_delete_${account.id}'),
                tooltip: l10n.providersDelete,
                onPressed: canDelete && !deleting
                    ? () => _deleteAccount(account)
                    : null,
                icon: const Icon(LucideIcons.trash2, size: 20),
              ),
            ],
          ),
          if (cursor) ...[
            SizedBox(height: tokens.spacing.s8),
            _buildAccountUsage(context, l10n, account.id),
          ],
        ],
      ),
    );
  }

  Widget _buildModelsSection(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final groups = groupModels(_models);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.providersModelsTitle(groups.length),
                style: theme.textTheme.titleMedium,
              ),
            ),
            OutlinedButton.icon(
              key: const ValueKey('provider_refresh_models'),
              onPressed: _fetchingModels ? null : _refreshModels,
              icon: _fetchingModels
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(LucideIcons.refreshCw, size: 16),
              label: Text(
                _fetchingModels
                    ? l10n.providersFetchingModels
                    : l10n.providersRefreshModels,
              ),
            ),
          ],
        ),
        SizedBox(height: tokens.spacing.s4),
        Text(
          l10n.providersModelAvailabilityHint,
          style: theme.textTheme.bodySmall?.copyWith(color: colors.inkSubtle),
        ),
        if (_modelsError != null) ...[
          SizedBox(height: tokens.spacing.s8),
          Row(
            children: [
              Expanded(
                child: Text(
                  _modelsError!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.error,
                  ),
                ),
              ),
              TextButton(
                onPressed: _fetchingModels ? null : _refreshModels,
                child: Text(l10n.providersRetry),
              ),
            ],
          ),
        ],
        SizedBox(height: tokens.spacing.s8),
        if (groups.isEmpty)
          Text(
            l10n.providersModelsEmpty,
            key: const ValueKey('provider_models_empty'),
            style: theme.textTheme.bodySmall?.copyWith(color: colors.inkSubtle),
          )
        else
          Container(
            decoration: BoxDecoration(
              color: colors.surface1,
              borderRadius: BorderRadius.circular(tokens.radii.card),
              border: Border.all(color: colors.hairline),
            ),
            child: Column(
              children: [
                for (final group in groups)
                  _buildModelRow(context, group, l10n),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildModelRow(
    BuildContext context,
    ModelGroup group,
    AppLocalizations l10n,
  ) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final enabled = group.variants.every((variant) => variant.model.enabled);
    final updating = _updatingGroups.contains(group.key);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        tokens.spacing.s12,
        tokens.spacing.s8,
        tokens.spacing.s8,
        tokens.spacing.s8,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: tokens.spacing.s8,
                  runSpacing: tokens.spacing.s4,
                  children: [
                    Text(
                      group.displayLabel,
                      style: context.monoText(color: colors.ink),
                    ),
                    if (_groupPriceMilli(group) case final price?)
                      _Tag(
                        label: l10n.providersModelPriceTag(
                          _formatMultiplier(price),
                        ),
                      )
                    else if (_groupTokenPrice(group) case final price?)
                      _Tag(label: price),
                    if (_groupMaxOutput(group) case final limit?)
                      _Tag(
                        label: l10n.providersModelMaxOutput(
                          formatContextWindow(limit),
                        ),
                      ),
                  ],
                ),
                if (group.displayLabel != group.baseId) ...[
                  SizedBox(height: tokens.spacing.s4),
                  Text(
                    group.baseId,
                    style: context.monoText(color: colors.inkMuted),
                  ),
                ],
              ],
            ),
          ),
          Semantics(
            label: l10n.providersEnableModel,
            child: SizedBox(
              width: tokens.spacing.touchTarget,
              height: tokens.spacing.touchTarget,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Switch(
                  key: ValueKey('provider_model_${group.switchKey}'),
                  value: enabled,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: updating
                      ? null
                      : (value) => _toggleModelGroup(group, value),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  int? _groupPriceMilli(ModelGroup group) {
    for (final variant in group.variants) {
      final price = variant.model.priceMilli;
      if (price != null) return price;
    }
    return null;
  }

  String? _groupTokenPrice(ModelGroup group) {
    for (final variant in group.variants) {
      final input = variant.model.inputPriceMicros;
      final output = variant.model.outputPriceMicros;
      if (input == null || output == null) continue;
      return AppLocalizations.of(context).providersModelTokenPrice(
        _formatUsd(input),
        _formatUsd(output),
      );
    }
    return null;
  }

  int? _groupMaxOutput(ModelGroup group) {
    for (final variant in group.variants) {
      final limit = variant.model.maxOutputTokens;
      if (limit != null) return limit;
    }
    return null;
  }

  Widget _buildConfigSection(BuildContext context, AppLocalizations l10n) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(l10n.providersConfigTitle, style: theme.textTheme.titleMedium),
        SizedBox(height: tokens.spacing.s12),
        TextField(
          key: const ValueKey('detail_provider_name'),
          controller: _nameController,
          enabled: !_savingConfig,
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
              _DetailProtocolChip(
                key: ValueKey('detail_protocol_$id'),
                label: _protocolLabel(l10n, key),
                selected: _protocol == id,
                enabled: !_savingConfig,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _protocol = id;
                    _configSaved = false;
                  });
                },
              ),
          ],
        ),
        SizedBox(height: tokens.spacing.s12),
        TextField(
          key: const ValueKey('detail_provider_base_url'),
          controller: _baseUrlController,
          enabled: !_savingConfig,
          keyboardType: TextInputType.url,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(labelText: l10n.providersCustomBaseUrl),
        ),
        SizedBox(height: tokens.spacing.s12),
        Text(
          l10n.providersCustomApiKeyHint,
          style: theme.textTheme.bodySmall?.copyWith(color: colors.inkSubtle),
        ),
        SizedBox(height: tokens.spacing.s12),
        Align(
          alignment: Alignment.centerLeft,
          child: FilledButton(
            key: const ValueKey('detail_provider_save'),
            onPressed: _savingConfig ? null : _saveConfig,
            child: Text(l10n.providersCustomSave),
          ),
        ),
        if (_configError != null) ...[
          SizedBox(height: tokens.spacing.s8),
          Text(
            _configError!,
            key: const ValueKey('detail_provider_error'),
            style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
          ),
        ],
        if (_configSaved) ...[
          SizedBox(height: tokens.spacing.s8),
          Text(
            l10n.providersSaved,
            key: const ValueKey('detail_provider_saved'),
            style: theme.textTheme.bodySmall?.copyWith(color: colors.success),
          ),
        ],
      ],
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

String _formatUsd(int micros) {
  final dollars = micros / 1000000;
  if (dollars == dollars.roundToDouble()) return dollars.round().toString();
  var text = dollars.toStringAsFixed(4);
  text = text.replaceFirst(RegExp(r'0+$'), '');
  return text.replaceFirst(RegExp(r'\.$'), '');
}

String _formatMultiplier(int priceMilli) {
  if (priceMilli % 1000 == 0) return '${priceMilli ~/ 1000}';
  final text = (priceMilli / 1000).toStringAsFixed(2);
  return text.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

class _UsageBar extends StatelessWidget {
  const _UsageBar({required this.percent});

  final double percent;

  @override
  Widget build(BuildContext context) {
    final colors = context.tokens.colors;
    final clamped = percent.clamp(0, 100) / 100;
    final fill = percent >= 98
        ? colors.error
        : percent >= 90
        ? colors.warning
        : colors.primary;
    return Semantics(
      value: '${percent.round()}%',
      child: SizedBox(
        height: 3,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(1.5),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: colors.hairline),
              FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: clamped,
                child: ColoredBox(color: fill),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: colors.surface2,
        borderRadius: BorderRadius.circular(tokens.radii.pill),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(color: colors.inkMuted),
      ),
    );
  }
}

class _AddAccountDialog extends StatefulWidget {
  const _AddAccountDialog({required this.providerId, required this.bridge});

  final String providerId;
  final CoreBridge bridge;

  @override
  State<_AddAccountDialog> createState() => _AddAccountDialogState();
}

class _AddAccountDialogState extends State<_AddAccountDialog> {
  final _labelController = TextEditingController();
  final _keyController = TextEditingController();
  bool _busy = false;
  bool _showKey = false;
  String? _error;

  @override
  void dispose() {
    _labelController.dispose();
    _keyController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = AppLocalizations.of(context);
    final label = _labelController.text.trim();
    final key = _keyController.text.trim();
    if (label.isEmpty || key.isEmpty) {
      setState(() => _error = l10n.providersAddAccountMissing);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final account = await widget.bridge.accountCreate(
        providerId: widget.providerId,
        label: label,
        apiKey: key,
      );
      if (mounted) Navigator.of(context).pop(account);
    } on CoreErrorView catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = localizeCoreError(l10n, error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    return AlertDialog(
      backgroundColor: colors.surface2,
      title: Text(l10n.providersAddAccount),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('account_label_field'),
            controller: _labelController,
            enabled: !_busy,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              labelText: l10n.providersAddAccountLabel,
            ),
          ),
          SizedBox(height: tokens.spacing.s12),
          TextField(
            key: const ValueKey('account_key_field'),
            controller: _keyController,
            enabled: !_busy,
            obscureText: !_showKey,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: l10n.providersAddAccountKey,
              suffixIcon: IconButton(
                onPressed: () => setState(() => _showKey = !_showKey),
                icon: Icon(
                  _showKey ? LucideIcons.eyeOff : LucideIcons.eye,
                  size: 18,
                ),
              ),
            ),
          ),
          if (_error != null) ...[
            SizedBox(height: tokens.spacing.s8),
            Text(
              _error!,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: Text(l10n.providersCancel),
        ),
        FilledButton(
          key: const ValueKey('account_add_confirm'),
          onPressed: _busy ? null : _submit,
          child: Text(l10n.providersAddAccountConfirm),
        ),
      ],
    );
  }
}

class _DetailProtocolChip extends StatelessWidget {
  const _DetailProtocolChip({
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
