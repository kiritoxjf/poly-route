import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/widgets/polyroute_page.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

class UsagePage extends StatelessWidget {
  const UsagePage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return PolyRoutePage(
      title: l10n.usageTitle,
      actions: [
        IconButton(
          tooltip: l10n.usageRefreshAction,
          onPressed: () => showComingSoon(context, l10n.usageComingSoon),
          icon: const Icon(LucideIcons.refreshCw, size: 20),
        ),
      ],
      child: PolyRouteEmptyState(
        icon: LucideIcons300.barChart3,
        title: l10n.usageEmptyTitle,
        message: l10n.usageEmptyMessage,
        actions: [
          OutlinedButton.icon(
            onPressed: () => showComingSoon(context, l10n.usageComingSoon),
            icon: const Icon(LucideIcons.refreshCw, size: 16),
            label: Text(l10n.usageRefreshAction),
          ),
        ],
      ),
    );
  }
}
