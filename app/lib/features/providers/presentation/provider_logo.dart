import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';

/// Official provider mark at 28px. Marks are shown directly, except the
/// square Cursor icon and the letter fallback, which keep the `surface-2`
/// tile.
class ProviderLogo extends StatelessWidget {
  const ProviderLogo({super.key, required this.kind, required this.name});

  final String kind;
  final String name;

  static const double size = 28;

  /// Asset path of the official mark for [kind], or null when none exists.
  static String? assetFor(String kind) => switch (kind) {
    'cursor' => 'assets/providers/cursor.svg',
    // ChatGPT and OpenAI share the official OpenAI Blossom.
    'chatgpt' || 'openai' => 'assets/providers/chatgpt.svg',
    'anthropic' ||
    'gemini' ||
    'deepseek' ||
    'kimi' ||
    'glm' ||
    'minimax' ||
    'qwen' ||
    'openrouter' ||
    'ollama' ||
    'lmstudio' => 'assets/providers/$kind.svg',
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final asset = assetFor(kind);
    final letter = name.trim().isEmpty
        ? '?'
        : name.trim().substring(0, 1).toUpperCase();
    final bare = kind != 'cursor' && asset != null;

    return Semantics(
      excludeSemantics: true,
      child: bare
          ? SizedBox.square(
              dimension: size,
              child: SvgPicture.asset(asset, fit: BoxFit.contain),
            )
          : Container(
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
