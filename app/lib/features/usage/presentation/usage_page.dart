import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/ffi/core_providers.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/core/widgets/polyroute_page.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

enum _UsageRange { today, days7, days30 }

class UsagePage extends ConsumerStatefulWidget {
  const UsagePage({super.key});

  @override
  ConsumerState<UsagePage> createState() => _UsagePageState();
}

class _UsagePageState extends ConsumerState<UsagePage> {
  _UsageRange _range = _UsageRange.today;
  UsageSummaryView? _summary;
  List<UsageRecordView> _records = const [];
  bool _loading = true;
  bool _failed = false;

  CoreBridge get _bridge => ref.read(coreBridgeProvider);

  @override
  void initState() {
    super.initState();
    _load();
  }

  (int, int) _bounds() {
    final now = DateTime.now();
    final end = now.millisecondsSinceEpoch;
    final start = switch (_range) {
      _UsageRange.today => DateTime(now.year, now.month, now.day),
      _UsageRange.days7 => DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(const Duration(days: 6)),
      _UsageRange.days30 => DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(const Duration(days: 29)),
    };
    return (start.millisecondsSinceEpoch, end);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _failed = false;
    });
    final (fromMs, toMs) = _bounds();
    try {
      final summary = await _bridge.usageSummary(fromMs: fromMs, toMs: toMs);
      final records = await _bridge.usageRecordList(
        fromMs: fromMs,
        toMs: toMs,
        limit: 50,
        offset: 0,
      );
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _records = records;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final summary = _summary;

    return PolyRoutePage(
      title: l10n.usageTitle,
      actions: [
        IconButton(
          tooltip: l10n.usageRefreshAction,
          onPressed: _loading ? null : _load,
          icon: const Icon(LucideIcons.refreshCw, size: 20),
        ),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: tokens.spacing.s8,
            children: [
              _rangeChip(l10n.usageRangeToday, _UsageRange.today),
              _rangeChip(l10n.usageRange7d, _UsageRange.days7),
              _rangeChip(l10n.usageRange30d, _UsageRange.days30),
            ],
          ),
          SizedBox(height: tokens.spacing.s12),
          if (_loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_failed)
            Text(
              l10n.usageLoadFailed,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: colors.error),
            )
          else if (summary == null || summary.requestCount == 0)
            PolyRouteEmptyState(
              icon: LucideIcons300.barChart3,
              title: l10n.usageEmptyTitle,
              message: l10n.usageEmptyMessage,
              actions: [
                OutlinedButton.icon(
                  onPressed: _load,
                  icon: const Icon(LucideIcons.refreshCw, size: 16),
                  label: Text(l10n.usageRefreshAction),
                ),
              ],
            )
          else ...[
            _metrics(l10n, summary),
            SizedBox(height: tokens.spacing.s16),
            Text(
              l10n.usageRecent,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            SizedBox(height: tokens.spacing.s8),
            for (final record in _records) _recordRow(l10n, record),
          ],
        ],
      ),
    );
  }

  Widget _rangeChip(String label, _UsageRange range) {
    final selected = _range == range;
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) {
        if (_range == range) return;
        setState(() => _range = range);
        _load();
      },
    );
  }

  Widget _metrics(AppLocalizations l10n, UsageSummaryView summary) {
    final tokens = context.tokens;
    final success = summary.requestCount == 0
        ? null
        : ((summary.successCount * 100) / summary.requestCount).round();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: tokens.spacing.s8,
          runSpacing: tokens.spacing.s8,
          children: [
            _metric(l10n.usageRequests, '${summary.requestCount}'),
            _metric(
              l10n.usageSuccessRate,
              success == null
                  ? l10n.usageUnknownValue
                  : l10n.usageSuccessPercent(success),
            ),
            _metric(l10n.usageInputTokens, _tokens(l10n, summary.inputTokens)),
            _metric(
              l10n.usageOutputTokens,
              _tokens(l10n, summary.outputTokens),
            ),
            _metric(l10n.usageCost, _cost(l10n, summary.costMicros)),
          ],
        ),
        if (summary.unknownCostCount > 0) ...[
          SizedBox(height: tokens.spacing.s8),
          Text(
            l10n.usageUnknownCost,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: tokens.colors.inkSubtle,
            ),
          ),
        ] else if (summary.costMicros != null) ...[
          SizedBox(height: tokens.spacing.s8),
          Text(
            l10n.usageCostEstimate,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: tokens.colors.inkSubtle,
            ),
          ),
        ],
      ],
    );
  }

  Widget _metric(String label, String value) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    return Container(
      width: 148,
      padding: EdgeInsets.all(tokens.spacing.s12),
      decoration: BoxDecoration(
        color: colors.surface1,
        borderRadius: BorderRadius.circular(tokens.radii.card),
        border: Border.all(color: colors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.inkSubtle),
          ),
          SizedBox(height: tokens.spacing.s4),
          Text(value, style: context.monoText(fontSize: 16)),
        ],
      ),
    );
  }

  Widget _recordRow(AppLocalizations l10n, UsageRecordView record) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final time = DateFormat.Hm().format(
      DateTime.fromMillisecondsSinceEpoch(record.createdAtMs),
    );
    final status = switch (record.status) {
      'ok' => l10n.usageStatusOk,
      'cancelled' => l10n.usageStatusCancelled,
      _ => l10n.usageStatusError,
    };
    final tokensText =
        '${_tokens(l10n, record.inputTokens)} / ${_tokens(l10n, record.outputTokens)}';
    return Container(
      margin: EdgeInsets.only(bottom: tokens.spacing.s8),
      padding: EdgeInsets.all(tokens.spacing.s12),
      decoration: BoxDecoration(
        color: colors.surface1,
        borderRadius: BorderRadius.circular(tokens.radii.card),
        border: Border.all(color: colors.hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${record.providerName} · ${record.modelId}',
            style: context.monoText(fontSize: 12),
          ),
          SizedBox(height: tokens.spacing.s4),
          Text(
            '$time · $status · $tokensText · ${_cost(l10n, record.costMicros)}',
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: colors.inkSubtle),
          ),
        ],
      ),
    );
  }

  String _tokens(AppLocalizations l10n, int? value) {
    if (value == null) return l10n.usageUnknownValue;
    return l10n.usageTokenCount(value);
  }

  String _cost(AppLocalizations l10n, int? micros) {
    if (micros == null) return l10n.usageUnknownValue;
    final dollars = micros / 1000000;
    final amount = dollars >= 0.01 || dollars == 0
        ? dollars.toStringAsFixed(2)
        : dollars.toStringAsFixed(4);
    return l10n.usageCostAmount(amount);
  }
}
