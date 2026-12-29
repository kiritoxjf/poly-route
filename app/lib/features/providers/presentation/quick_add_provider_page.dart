import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/core/widgets/polyroute_page.dart';
import 'package:polyroute/features/providers/presentation/provider_logo.dart';
import 'package:polyroute/features/providers/presentation/provider_presets.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

/// Preset picker opened from the Providers page. Subscription and API-key
/// providers are listed in separate sections and use different add flows.
class QuickAddProviderPage extends StatelessWidget {
  const QuickAddProviderPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;

    return PolyRoutePage(
      title: l10n.providersQuickAddTitle,
      leading: IconButton(
        tooltip: MaterialLocalizations.of(context).backButtonTooltip,
        onPressed: () => context.pop(),
        icon: const Icon(LucideIcons.arrowLeft, size: 24),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Text(
                  l10n.providersQuickAddMessage,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.inkSubtle,
                  ),
                ),
              ),
              SizedBox(width: tokens.spacing.s8),
              OutlinedButton.icon(
                key: const ValueKey('quick_add_custom'),
                onPressed: () async {
                  final saved = await context.push<bool>(
                    '/providers/add/custom',
                  );
                  if (saved == true && context.mounted) {
                    context.pop('custom');
                  }
                },
                style: OutlinedButton.styleFrom(
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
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
                label: Text(l10n.providersCustomAddAction),
              ),
            ],
          ),
          SizedBox(height: tokens.spacing.s16),
          _QuickAddSection(
            title: l10n.providersQuickAddSubscription,
            children: [
              _QuickAddItem(
                kind: 'cursor',
                name: l10n.providersCursorName,
                onTap: () => context.pop('cursor'),
              ),
            ],
          ),
          SizedBox(height: tokens.spacing.s16),
          _QuickAddSection(
            title: l10n.providersQuickAddApi,
            children: [
              for (final preset in providerPresets)
                _QuickAddItem(
                  kind: preset.kind,
                  name: preset.name,
                  onTap: () async {
                    final saved = await context.push<bool>(
                      '/providers/add/preset/${preset.kind}',
                    );
                    if (saved == true && context.mounted) {
                      context.pop(preset.kind);
                    }
                  },
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _QuickAddSection extends StatelessWidget {
  const _QuickAddSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        SizedBox(height: tokens.spacing.s8),
        LayoutBuilder(
          builder: (context, constraints) {
            final gap = tokens.spacing.s8;
            final itemWidth = (constraints.maxWidth - gap) / 2;
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (final child in children)
                  SizedBox(width: itemWidth, child: child),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _QuickAddItem extends StatelessWidget {
  const _QuickAddItem({
    required this.kind,
    required this.name,
    required this.onTap,
  });

  final String kind;
  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return InkWell(
      key: ValueKey('quick_add_$kind'),
      onTap: onTap,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: tokens.spacing.touchTarget),
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: tokens.spacing.s8),
          child: Row(
            children: [
              ProviderLogo(kind: kind, name: name),
              SizedBox(width: tokens.spacing.s8),
              Expanded(
                child: Text(
                  name,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
