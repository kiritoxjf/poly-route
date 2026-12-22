import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/shell/polyroute_navigation.dart';
import 'package:polyroute/core/theme/polyroute_tokens.dart';

/// Root layout with the 5 fixed primary destinations.
///
/// Compact widths (< 600dp) use the bottom navigation bar; Medium and
/// Expanded widths use a navigation rail. Each destination keeps its own
/// navigation stack through `StatefulNavigationShell`.
class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  void _select(int index) {
    if (index == navigationShell.currentIndex) return;
    HapticFeedback.selectionClick();
    navigationShell.goBranch(index);
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final useRail = width >= kPolyRouteWideBreakpoint;
    final colors = Theme.of(context).extension<PolyRouteTokens>()!.colors;

    if (useRail) {
      return Scaffold(
        backgroundColor: colors.canvas,
        body: Row(
          children: [
            PolyRouteNavRail(
              currentIndex: navigationShell.currentIndex,
              onSelected: _select,
            ),
            Expanded(child: navigationShell),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: colors.canvas,
      extendBody: true,
      body: navigationShell,
      bottomNavigationBar: PolyRouteBottomNavBar(
        currentIndex: navigationShell.currentIndex,
        onSelected: _select,
      ),
    );
  }
}
