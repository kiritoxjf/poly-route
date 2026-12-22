import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:polyroute/core/theme/polyroute_tokens.dart';

double _relativeLuminance(Color color) {
  double linearize(double channel) {
    if (channel <= 0.04045) return channel / 12.92;
    return math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  }

  final r = linearize(color.r);
  final g = linearize(color.g);
  final b = linearize(color.b);
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

double _contrast(Color foreground, Color background) {
  final a = _relativeLuminance(foreground);
  final b = _relativeLuminance(background);
  final lighter = math.max(a, b);
  final darker = math.min(a, b);
  return (lighter + 0.05) / (darker + 0.05);
}

void main() {
  const colors = PolyRouteColors.dark;

  test('text and semantic tokens meet WCAG AA contrast on dark surfaces', () {
    final surfaces = <String, Color>{
      'canvas': colors.canvas,
      'surface1': colors.surface1,
      'surface2': colors.surface2,
      'surface3': colors.surface3,
      'surface4': colors.surface4,
    };

    final textTokens = <String, Color>{
      'ink': colors.ink,
      'inkMuted': colors.inkMuted,
      'inkSubtle': colors.inkSubtle,
      'primaryText': colors.primaryText,
      'success': colors.success,
      'warning': colors.warning,
      'error': colors.error,
      'info': colors.info,
    };

    for (final surface in surfaces.entries) {
      for (final token in textTokens.entries) {
        final ratio = _contrast(token.value, surface.value);
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason:
              '${token.key} on ${surface.key} has contrast ${ratio.toStringAsFixed(2)}',
        );
      }
    }
  });

  test('primary button label meets AA on primary fill', () {
    final ratio = _contrast(colors.onPrimary, colors.primary);
    expect(ratio, greaterThanOrEqualTo(4.5));
  });

  test(
    'floating navigation text stays AA over composited translucent pill',
    () {
      for (final backdrop in [
        colors.canvas,
        colors.surface1,
        colors.surface2,
      ]) {
        final composited = Color.alphaBlend(colors.navSurface, backdrop);
        for (final token in {
          'inkSubtle': colors.inkSubtle,
          'primaryText': colors.primaryText,
        }.entries) {
          final ratio = _contrast(token.value, composited);
          expect(
            ratio,
            greaterThanOrEqualTo(4.5),
            reason:
                '${token.key} on nav pill over $backdrop = '
                '${ratio.toStringAsFixed(2)}',
          );
        }
      }
    },
  );

  test('control borders and focus ring meet 3:1 non-text contrast', () {
    for (final surface in [colors.canvas, colors.surface1, colors.surface2]) {
      expect(
        _contrast(colors.borderControl, surface),
        greaterThanOrEqualTo(3.0),
      );
      expect(
        _contrast(colors.primaryFocus, surface),
        greaterThanOrEqualTo(3.0),
      );
    }
  });
}
