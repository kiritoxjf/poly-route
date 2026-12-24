import 'dart:ui' show ImageFilter;

import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/shell/app_tab.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

/// Width at which the shell switches from bottom navigation to a rail
/// (DESIGN.md §8: Medium breakpoint 600dp).
const double kPolyRouteWideBreakpoint = 600;

/// Compact-width bottom navigation: a floating translucent pill with 5 fixed
/// entries, labels always visible, and the selected icon wrapped in a
/// circular `primary` bubble (DESIGN.md §4).
class PolyRouteBottomNavBar extends StatelessWidget {
  const PolyRouteBottomNavBar({
    super.key,
    required this.currentIndex,
    required this.onSelected,
  });

  static const pillKey = ValueKey('polyroute_nav_pill');
  static const zoneKey = ValueKey('polyroute_nav_zone');

  final int currentIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;
    final nav = tokens.navigation;
    final radius = BorderRadius.circular(tokens.radii.pill);

    return DecoratedBox(
      key: zoneKey,
      decoration: BoxDecoration(
        color: colors.canvas,
        border: Border(top: BorderSide(color: colors.hairline)),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          nav.horizontalInset,
          nav.topInset,
          nav.horizontalInset,
          nav.bottomInset,
        ),
        child: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: nav.maxWidth),
              child: ClipRRect(
                key: pillKey,
                borderRadius: radius,
                child: BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: nav.blurSigma,
                    sigmaY: nav.blurSigma,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.navSurface,
                      borderRadius: radius,
                      border: Border.all(color: colors.navBorder),
                    ),
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: tokens.spacing.s4,
                        vertical: tokens.spacing.s4 / 2,
                      ),
                      child: Row(
                        children: [
                          for (
                            var index = 0;
                            index < AppTab.values.length;
                            index++
                          )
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
                ),
              ),
            ),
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

    final isRail = widget.layout == _NavItemLayout.rail;
    final selected = widget.selected;
    final foreground = selected ? colors.primaryText : colors.inkSubtle;
    final iconData = selected
        ? widget.destination.selectedIcon
        : widget.destination.icon;
    final stateMotion = reduceMotion ? motion.instant : motion.fast;

    final Widget itemContent;
    if (isRail) {
      itemContent = Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedScale(
            scale: selected && !reduceMotion ? 1.06 : 1.0,
            duration: stateMotion,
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
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ],
      );
    } else {
      final bubbleSize = tokens.navigation.bubbleSize;
      itemContent = Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          AnimatedScale(
            scale: selected && !reduceMotion ? 1.0 : 0.9,
            duration: stateMotion,
            curve: motion.standard,
            child: AnimatedContainer(
              key: ValueKey('polyroute_nav_bubble_${widget.destination.name}'),
              duration: stateMotion,
              curve: motion.standard,
              width: bubbleSize,
              height: bubbleSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? colors.primary : Colors.transparent,
              ),
              child: Icon(
                iconData,
                size: 20,
                color: selected ? colors.onPrimary : colors.inkSubtle,
              ),
            ),
          ),
          SizedBox(height: tokens.spacing.s4 / 2),
          Text(
            widget.label,
            textAlign: TextAlign.center,
            softWrap: true,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: foreground,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ],
      );
    }

    final horizontalPadding = isRail
        ? tokens.spacing.s4
        : tokens.spacing.s4 / 2;
    final radius = BorderRadius.circular(
      isRail ? tokens.radii.control : tokens.radii.pill,
    );

    final item = Material(
      color: selected && isRail ? colors.surface2 : Colors.transparent,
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
            minHeight: isRail ? 60 : tokens.spacing.touchTarget,
            minWidth: tokens.spacing.touchTarget,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: isRail ? tokens.spacing.s8 : tokens.spacing.s4 / 2,
            ),
            child: Center(heightFactor: 1, child: itemContent),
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
                ),
                child: item,
              ),
      ),
    );
  }
}
