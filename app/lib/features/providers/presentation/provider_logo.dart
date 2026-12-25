import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';

/// Official provider mark in the 28px `surface-2` tile from DESIGN.md §12.
class ProviderLogo extends StatelessWidget {
  const ProviderLogo({super.key, required this.kind, required this.name});

  final String kind;
  final String name;

  static const double size = 28;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final asset = switch (kind) {
      'cursor' => 'assets/providers/cursor.svg',
      _ => null,
    };
    final letter = name.trim().isEmpty
        ? '?'
        : name.trim().substring(0, 1).toUpperCase();

    return Semantics(
      excludeSemantics: true,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: colors.surface2,
          borderRadius: BorderRadius.circular(tokens.radii.control),
          border: Border.all(color: colors.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: asset == null
            ? Text(
                letter,
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  fontFamily: 'JetBrainsMono',
                  fontWeight: FontWeight.w600,
                  color: colors.ink,
                ),
              )
            : SvgPicture.asset(asset, width: size, height: size),
      ),
    );
  }
}
