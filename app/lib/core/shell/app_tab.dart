import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

/// Primary destinations from docs/design/screens-and-flows.md §1.1.
///
/// Unselected icons use the 1.5 stroke weight (Lucide 300); the selected
/// bottom-navigation item switches to the 2.0 stroke weight (Lucide regular)
/// per DESIGN.md §12.
enum AppTab {
  chat(
    path: '/chat',
    icon: LucideIcons300.messageSquare,
    selectedIcon: LucideIcons.messageSquare,
  ),
  routing(
    path: '/routing',
    icon: LucideIcons300.route,
    selectedIcon: LucideIcons.route,
  ),
  providers(
    path: '/providers',
    icon: LucideIcons300.plug,
    selectedIcon: LucideIcons.plug,
  ),
  usage(
    path: '/usage',
    icon: LucideIcons300.barChart3,
    selectedIcon: LucideIcons.barChart3,
  ),
  settings(
    path: '/settings',
    icon: LucideIcons300.settings,
    selectedIcon: LucideIcons.settings,
  );

  const AppTab({
    required this.path,
    required this.icon,
    required this.selectedIcon,
  });

  final String path;
  final IconData icon;
  final IconData selectedIcon;

  String label(AppLocalizations l10n) {
    return switch (this) {
      AppTab.chat => l10n.tabChat,
      AppTab.routing => l10n.tabRouting,
      AppTab.providers => l10n.tabProviders,
      AppTab.usage => l10n.tabUsage,
      AppTab.settings => l10n.tabSettings,
    };
  }
}
