import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/widgets/polyroute_page.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

class ProvidersPage extends StatelessWidget {
  const ProvidersPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    return PolyRoutePage(
      title: l10n.providersTitle,
      child: PolyRouteEmptyState(
        icon: LucideIcons300.plug,
        title: l10n.providersEmptyTitle,
        message: l10n.providersEmptyMessage,
        actions: [
          FilledButton.icon(
            onPressed: () => showComingSoon(context, l10n.providersComingSoon),
            icon: const Icon(LucideIcons.plus, size: 16),
            label: Text(l10n.providersAddAction),
          ),
        ],
      ),
    );
  }
}
