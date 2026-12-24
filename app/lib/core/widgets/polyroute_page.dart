import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';

/// Shared page frame: safe area, compact top bar (44–56dp, title left,
/// optional actions right), and a centered column capped at 720dp.
class PolyRoutePage extends StatelessWidget {
  const PolyRoutePage({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.leading,
    this.footer,
    this.scrollController,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;
  final Widget? leading;

  /// Optional controller for the main scroll view, e.g. for chat bottom-follow.
  final ScrollController? scrollController;

  /// Optional bottom-pinned content, such as the chat composer, kept above the
  /// navigation bar in its own layout slot.
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final layout = context.layoutTokens;

    return ColoredBox(
      color: colors.canvas,
      child: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              constraints: BoxConstraints(minHeight: layout.appBarMinHeight),
              padding: EdgeInsets.symmetric(
                horizontal: layout.pagePadding,
                vertical: tokens.spacing.s8,
              ),
              decoration: BoxDecoration(
                color: colors.canvas,
                border: Border(bottom: BorderSide(color: colors.hairline)),
              ),
              child: Row(
                children: [
                  if (leading != null) ...[
                    leading!,
                    SizedBox(width: tokens.spacing.s4),
                  ],
                  Expanded(
                    child: Text(title, style: theme.textTheme.headlineSmall),
                  ),
                  if (actions.isNotEmpty) ...[
                    SizedBox(width: tokens.spacing.s8),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < actions.length; i++) ...[
                          if (i > 0) SizedBox(width: tokens.spacing.s4),
                          actions[i],
                        ],
                      ],
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                controller: scrollController,
                padding: EdgeInsets.fromLTRB(
                  layout.pagePadding,
                  tokens.spacing.s12,
                  layout.pagePadding,
                  footer == null
                      ? layout.pageBottomPadding
                      : tokens.spacing.s12,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: child,
                  ),
                ),
              ),
            ),
            if (footer != null)
              Padding(
                padding: EdgeInsets.fromLTRB(
                  layout.pagePadding,
                  tokens.spacing.s8,
                  layout.pagePadding,
                  layout.pageBottomPadding,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: footer!,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Empty-state card: icon + what/why copy + primary next step (DESIGN.md §13).
class PolyRouteEmptyState extends StatelessWidget {
  const PolyRouteEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actions = const [],
  });

  final IconData icon;
  final String title;
  final String message;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final layout = context.layoutTokens;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(layout.cardPadding + tokens.spacing.s4),
      decoration: BoxDecoration(
        color: colors.surface1,
        borderRadius: BorderRadius.circular(tokens.radii.card),
        border: Border.all(color: colors.hairline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              color: colors.surface2,
              borderRadius: BorderRadius.circular(tokens.radii.control),
              border: Border.all(color: colors.hairline),
            ),
            child: Icon(icon, size: 24, color: colors.primaryText),
          ),
          SizedBox(height: tokens.spacing.s16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge,
          ),
          SizedBox(height: tokens.spacing.s8),
          Text(
            message,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.inkSubtle),
          ),
          if (actions.isNotEmpty) ...[
            SizedBox(height: tokens.spacing.s16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: tokens.spacing.s8,
              runSpacing: tokens.spacing.s8,
              children: actions,
            ),
          ],
        ],
      ),
    );
  }
}

/// Shared snackbar used by placeholders that are not wired up yet.
void showComingSoon(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Arrow chevron icon sized per DESIGN.md §12 (16dp metadata size).
class PolyRouteChevron extends StatelessWidget {
  const PolyRouteChevron({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Icon(
      LucideIcons.chevronRight,
      size: 16,
      color: color ?? context.tokens.colors.inkSubtle,
    );
  }
}
