import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/core/widgets/polyroute_page.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

/// About screen with version, license summary and Flutter's built-in license
/// page for third-party packages (ADR 0005).
class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final layout = context.layoutTokens;

    return PolyRoutePage(
      title: l10n.aboutTitle,
      leading: IconButton(
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        onPressed: () => Navigator.of(context).maybePop(),
        icon: const Icon(LucideIcons.arrowLeft, size: 24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: EdgeInsets.all(layout.cardPadding),
            decoration: BoxDecoration(
              color: colors.surface1,
              borderRadius: BorderRadius.circular(tokens.radii.card),
              border: Border.all(color: colors.hairline),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.surface2,
                    borderRadius: BorderRadius.circular(tokens.radii.control),
                    border: Border.all(color: colors.hairline),
                  ),
                  child: Icon(
                    LucideIcons.terminal,
                    size: 24,
                    color: colors.primaryText,
                  ),
                ),
                SizedBox(height: tokens.spacing.s12),
                Text(l10n.appTitle, style: theme.textTheme.titleLarge),
                SizedBox(height: tokens.spacing.s4),
                Text(
                  l10n.aboutDescription,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.inkMuted,
                  ),
                ),
                SizedBox(height: tokens.spacing.s16),
                _AboutInfoRow(
                  label: l10n.aboutVersionLabel,
                  value: kAppVersion,
                  monospace: true,
                ),
                Divider(height: tokens.spacing.s24, color: colors.hairline),
                _AboutInfoRow(
                  label: l10n.aboutLicenseLabel,
                  value: l10n.aboutLicenseValue,
                ),
                SizedBox(height: tokens.spacing.s12),
                Text(
                  l10n.aboutFontsNotice,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.inkSubtle,
                  ),
                ),
              ],
            ),
          ),
          SizedBox(height: layout.sectionGap),
          Material(
            color: colors.surface1,
            borderRadius: BorderRadius.circular(tokens.radii.card),
            child: InkWell(
              borderRadius: BorderRadius.circular(tokens.radii.card),
              onTap: () {
                showLicensePage(
                  context: context,
                  applicationName: l10n.appTitle,
                  applicationVersion: kAppVersion,
                  applicationLegalese: l10n.aboutLicenseValue,
                  applicationIcon: Padding(
                    padding: EdgeInsets.all(tokens.spacing.s8),
                    child: Icon(
                      LucideIcons.terminal,
                      size: 40,
                      color: colors.primaryText,
                    ),
                  ),
                );
              },
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: layout.listRowMinHeight),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: tokens.spacing.s12,
                    vertical: tokens.spacing.s8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              l10n.aboutOpenSourceLicensesAction,
                              style: theme.textTheme.titleSmall,
                            ),
                            SizedBox(height: tokens.spacing.s4),
                            Text(
                              l10n.aboutOpenSourceLicensesSubtitle,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: colors.inkSubtle,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(width: tokens.spacing.s8),
                      Icon(
                        LucideIcons.chevronRight,
                        size: 16,
                        color: colors.inkSubtle,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AboutInfoRow extends StatelessWidget {
  const _AboutInfoRow({
    required this.label,
    required this.value,
    this.monospace = false,
  });

  final String label;
  final String value;
  final bool monospace;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.tokens.colors;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(color: colors.inkMuted),
          ),
        ),
        SizedBox(width: context.tokens.spacing.s12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.ink,
              fontFamily: monospace ? 'JetBrainsMono' : null,
              fontFeatures: monospace
                  ? const [FontFeature.tabularFigures()]
                  : null,
            ),
          ),
        ),
      ],
    );
  }
}
