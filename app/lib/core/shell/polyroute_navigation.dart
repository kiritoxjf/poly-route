import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/shell/app_tab.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

/// Width at which the shell switches from bottom navigation to a rail
/// (DESIGN.md §8: Medium breakpoint 600dp).
const double kPolyRouteWideBreakpoint = 600;

/// Compact-width bottom navigation: 5 fixed entries, labels always visible,
/// selected state uses `primary-text` plus the heavier icon weight.
class PolyRouteBottomNavBar extends StatelessWidget {
  const PolyRouteBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onSelected,
  });

  final int currentIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final colors = context.tokens.colors;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface1,
        border: Border(top: BorderSide(color: colors.hairline)),
      ),
      child: SafeArea(
        top: false,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var index = 0; index < AppTab.values.length; index++)
                Expanded(
                  child: _NavItem(
                    destination: AppTab.values[index],
                    label: AppTab.values[index].label(l10n),
                    selected: index == currentIndex,
                    layout: _NavItemLayout.bottom,
                    onTap: () => onSelected(index),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Medium/Expanded navigation rail with the same 5 primary destinations.
class PolyRouteNavRail extends StatelessWidget {
  const PolyRouteNavRail({
    super.key,
    required this.currentIndex,
    required this.onSelected,
  });

  final int currentIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final leftSafeInset = MediaQuery.paddingOf(context).left;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface1,
        border: Border(right: BorderSide(color: colors.hairline)),
      ),
      child: SizedBox(
        width: 88 + leftSafeInset,
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: IntrinsicHeight(
                child: SafeArea(
                  right: false,
                  child: Column(
                    children: [
                      SizedBox(height: tokens.spacing.s12),
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: colors.surface2,
                          borderRadius: BorderRadius.circular(
                            tokens.radii.control,
                          ),
                          border: Border.all(color: colors.hairline),
                        ),
                        child: Icon(
                          LucideIcons300.terminal,
                          size: 20,
                          color: colors.primaryText,
                        ),
                      ),
                      SizedBox(height: tokens.spacing.s12),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            for (
                              var index = 0;
                              index < AppTab.values.length;
                              index++
                            )
                              Padding(
                                padding: EdgeInsets.symmetric(
                                  horizontal: tokens.spacing.s8,
                                  vertical: tokens.spacing.s4 / 2,
                                ),
                                child: SizedBox(
                                  width: double.infinity,
                                  child: _NavItem(
                                    destination: AppTab.values[index],
                                    label: AppTab.values[index].label(l10n),
                                    selected: index == currentIndex,
                                    layout: _NavItemLayout.rail,
                                    onTap: () => onSelected(index),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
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

enum _NavItemLayout { bottom, rail }

class _NavItem extends StatefulWidget {
  const _NavItem({
    required this.destination,
    required this.label,
    required this.selected,
    required this.layout,
    required this.onTap,
  });

  final AppTab destination;
  final String label;
  final bool selected;
  final _NavItemLayout layout;
  final VoidCallback onTap;

  @override
  State<_NavItem> createState() => _NavItemState();
}

class _NavItemState extends State<_NavItem> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final motion = context.motion;
    final reduceMotion = context.reduceMotion;

    final foreground = widget.selected ? colors.primaryText : colors.inkSubtle;
    final iconData = widget.selected
        ? widget.destination.selectedIcon
        : widget.destination.icon;

    final content = Column(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        AnimatedScale(
          scale: widget.selected && !reduceMotion ? 1.06 : 1.0,
          duration: reduceMotion ? motion.instant : motion.fast,
          curve: motion.standard,
          child: Icon(iconData, size: 24, color: foreground),
        ),
        SizedBox(height: tokens.spacing.s4),
        Text(
          widget.label,
          textAlign: TextAlign.center,
          softWrap: true,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            color: foreground,
            fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ],
    );

    final isRail = widget.layout == _NavItemLayout.rail;
    final horizontalPadding = isRail
        ? tokens.spacing.s4
        : tokens.spacing.s4 / 2;
    final radius = BorderRadius.circular(tokens.radii.control);

    final item = Material(
      color: widget.selected && isRail ? colors.surface2 : Colors.transparent,
      borderRadius: radius,
      child: InkWell(
        onTap: widget.onTap,
        onFocusChange: (focused) => setState(() => _focused = focused),
        borderRadius: radius,
        hoverColor: colors.surface2,
        highlightColor: colors.surface2,
        focusColor: Colors.transparent,
        splashFactory: NoSplash.splashFactory,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: isRail ? 60 : 56,
            minWidth: tokens.spacing.touchTarget,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: tokens.spacing.s8,
            ),
            child: Center(child: content),
          ),
        ),
      ),
    );

    return Semantics(
      container: true,
      button: true,
      selected: widget.selected,
      label: widget.label,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: motion.instant,
        curve: motion.standard,
        foregroundDecoration: BoxDecoration(
          borderRadius: radius,
          border: _focused
              ? Border.all(color: colors.primaryFocus, width: 2)
              : null,
        ),
        child: isRail
            ? Padding(
                padding: EdgeInsets.symmetric(horizontal: tokens.spacing.s4),
                child: item,
              )
            : Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: tokens.spacing.s4 / 2,
                  vertical: tokens.spacing.s4,
                ),
                child: item,
              ),
      ),
    );
  }
}
