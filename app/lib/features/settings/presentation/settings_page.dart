import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/core/widgets/polyroute_page.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;

    return PolyRoutePage(
      title: l10n.settingsTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SettingsSection(
            title: l10n.settingsSectionModelsAgents,
            rows: [
              _SettingsRow(
                icon: LucideIcons300.cpu,
                title: l10n.settingsDefaultModel,
                subtitle: l10n.settingsDefaultModelSubtitle,
                onTap: () =>
                    showComingSoon(context, l10n.settingsItemComingSoon),
              ),
              _SettingsRow(
                icon: LucideIcons300.bot,
                title: l10n.settingsAgents,
                subtitle: l10n.settingsAgentsSubtitle,
                onTap: () =>
                    showComingSoon(context, l10n.settingsItemComingSoon),
              ),
            ],
          ),
          SizedBox(height: tokens.spacing.s24),
          _SettingsSection(
            title: l10n.settingsSectionIntegrations,
            rows: [
              _SettingsRow(
                icon: LucideIcons300.blocks,
                title: l10n.settingsMcpServers,
                subtitle: l10n.settingsMcpServersSubtitle,
                onTap: () =>
                    showComingSoon(context, l10n.settingsItemComingSoon),
              ),
              _SettingsRow(
                icon: LucideIcons300.network,
                title: l10n.settingsNetwork,
                subtitle: l10n.settingsNetworkSubtitle,
                onTap: () =>
                    showComingSoon(context, l10n.settingsItemComingSoon),
              ),
            ],
          ),
          SizedBox(height: tokens.spacing.s24),
          _SettingsSection(
            title: l10n.settingsSectionData,
            rows: [
              _SettingsRow(
                icon: LucideIcons300.shieldCheck,
                title: l10n.settingsPrivacy,
                subtitle: l10n.settingsPrivacySubtitle,
                onTap: () =>
                    showComingSoon(context, l10n.settingsItemComingSoon),
              ),
              _SettingsRow(
                icon: LucideIcons300.cloudUpload,
                title: l10n.settingsBackup,
                subtitle: l10n.settingsBackupSubtitle,
                onTap: () =>
                    showComingSoon(context, l10n.settingsItemComingSoon),
              ),
            ],
          ),
          SizedBox(height: tokens.spacing.s24),
          _SettingsSection(
            title: l10n.settingsSectionApp,
            rows: [
              _SettingsRow(
                icon: LucideIcons300.palette,
                title: l10n.settingsAppearance,
                subtitle: l10n.settingsAppearanceSubtitle,
                onTap: () =>
                    showComingSoon(context, l10n.settingsItemComingSoon),
              ),
              _SettingsRow(
                icon: LucideIcons300.terminal,
                title: l10n.settingsDiagnostics,
                subtitle: l10n.settingsDiagnosticsSubtitle,
                onTap: () => context.push('/settings/echo'),
              ),
              _SettingsRow(
                icon: LucideIcons300.info,
                title: l10n.settingsAbout,
                subtitle: l10n.settingsAboutSubtitle,
                onTap: () => context.push('/settings/about'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.rows});

  final String title;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.only(
            left: tokens.spacing.s4,
            bottom: tokens.spacing.s8,
          ),
          child: Text(
            title,
            style: theme.textTheme.labelSmall?.copyWith(
              color: colors.inkSubtle,
              letterSpacing: 0.6,
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: colors.surface1,
            borderRadius: BorderRadius.circular(tokens.radii.card),
            border: Border.all(color: colors.hairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0)
                  Divider(
                    height: 1,
                    thickness: 1,
                    color: colors.hairline,
                    indent: tokens.spacing.s12,
                  ),
                rows[i],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SettingsRow extends StatefulWidget {
  const _SettingsRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  State<_SettingsRow> createState() => _SettingsRowState();
}

class _SettingsRowState extends State<_SettingsRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final layout = context.layoutTokens;
    final motion = context.motion;

    return Semantics(
      button: true,
      label: '${widget.title}. ${widget.subtitle}',
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: motion.instant,
        curve: motion.standard,
        decoration: BoxDecoration(
          border: _focused
              ? Border.all(color: colors.primaryFocus, width: 2)
              : null,
        ),
        child: InkWell(
          onTap: widget.onTap,
          onFocusChange: (focused) => setState(() => _focused = focused),
          hoverColor: colors.surface2,
          highlightColor: colors.surface2,
          focusColor: Colors.transparent,
          splashFactory: NoSplash.splashFactory,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: layout.listRowMinHeight),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: tokens.spacing.s12,
                vertical: tokens.spacing.s8,
              ),
              child: Row(
                children: [
                  Icon(widget.icon, size: 20, color: colors.inkSubtle),
                  SizedBox(width: tokens.spacing.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(widget.title, style: theme.textTheme.bodyLarge),
                        SizedBox(height: 2),
                        Text(
                          widget.subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.inkSubtle,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(width: tokens.spacing.s8),
                  const PolyRouteChevron(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
