import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

/// Renders assistant Markdown using the app's dark design tokens.
///
/// The style sheet is cached for the lifetime of the message so streaming
/// deltas only reparse the message that changed.
class ChatMarkdown extends StatefulWidget {
  const ChatMarkdown({super.key, required this.data, this.onOpenLink});

  final String data;
  final ValueChanged<Uri>? onOpenLink;

  @override
  State<ChatMarkdown> createState() => _ChatMarkdownState();
}

class _ChatMarkdownState extends State<ChatMarkdown> {
  static final Map<String, MarkdownElementBuilder> _builders = {
    'pre': _CodeBlockBuilder(),
  };

  MarkdownStyleSheet? _styleSheet;
  ThemeData? _theme;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _refreshStyleSheet();
  }

  void _refreshStyleSheet() {
    final theme = Theme.of(context);
    if (identical(theme, _theme) && _styleSheet != null) return;
    _theme = theme;
    final tokens = context.tokens;
    final colors = tokens.colors;
    final body = theme.textTheme.bodyMedium!.copyWith(
      color: colors.ink,
      height: 1.55,
    );
    final mono = context
        .monoText(color: colors.ink, fontSize: 12)
        .copyWith(height: 1.45);
    _styleSheet = MarkdownStyleSheet(
      p: body,
      pPadding: EdgeInsets.zero,
      a: body.copyWith(
        color: colors.primaryText,
        decoration: TextDecoration.underline,
        decorationColor: colors.primaryText,
      ),
      em: body.copyWith(fontStyle: FontStyle.italic),
      strong: body.copyWith(fontWeight: FontWeight.w600),
      del: body.copyWith(decoration: TextDecoration.lineThrough),
      code: mono.copyWith(backgroundColor: colors.surface2),
      h1: body.copyWith(fontSize: 18, height: 1.3, fontWeight: FontWeight.w600),
      h2: body.copyWith(fontSize: 16, height: 1.3, fontWeight: FontWeight.w600),
      h3: body.copyWith(
        fontSize: 14,
        height: 1.35,
        fontWeight: FontWeight.w600,
      ),
      h4: body.copyWith(fontWeight: FontWeight.w600),
      h5: body.copyWith(fontWeight: FontWeight.w500),
      h6: theme.textTheme.bodySmall!.copyWith(
        color: colors.inkMuted,
        fontWeight: FontWeight.w600,
      ),
      h1Padding: EdgeInsets.zero,
      h2Padding: EdgeInsets.zero,
      h3Padding: EdgeInsets.zero,
      h4Padding: EdgeInsets.zero,
      h5Padding: EdgeInsets.zero,
      h6Padding: EdgeInsets.zero,
      blockSpacing: tokens.spacing.s8,
      listIndent: tokens.spacing.s16,
      listBullet: body,
      listBulletPadding: EdgeInsets.only(right: tokens.spacing.s4),
      blockquote: body.copyWith(color: colors.inkMuted),
      blockquoteDecoration: BoxDecoration(
        color: colors.surface2,
        border: Border(left: BorderSide(color: colors.primary, width: 2)),
      ),
      blockquotePadding: EdgeInsets.symmetric(
        horizontal: tokens.spacing.s12,
        vertical: tokens.spacing.s8,
      ),
      tableHead: body.copyWith(fontWeight: FontWeight.w600),
      tableBody: body,
      tableHeadAlign: TextAlign.left,
      tableBorder: TableBorder.all(color: colors.hairline),
      tableCellsPadding: EdgeInsets.symmetric(
        horizontal: tokens.spacing.s8,
        vertical: tokens.spacing.s4,
      ),
      tableHeadCellsDecoration: BoxDecoration(color: colors.surface2),
      tableColumnWidth: const IntrinsicColumnWidth(),
      tablePadding: EdgeInsets.only(
        top: tokens.spacing.s4,
        bottom: tokens.spacing.s8,
      ),
      codeblockDecoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(tokens.radii.control),
        border: Border.all(color: colors.hairline),
      ),
      codeblockPadding: EdgeInsets.all(tokens.spacing.s12),
      horizontalRuleDecoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.hairline)),
      ),
      img: body,
      checkbox: body,
    );
  }

  void _handleLink(String? href) {
    final callback = widget.onOpenLink;
    if (callback == null || href == null) return;
    final uri = Uri.tryParse(href);
    if (uri == null) return;
    if (uri.scheme == 'http' ||
        uri.scheme == 'https' ||
        uri.scheme == 'mailto') {
      callback(uri);
    }
  }

  @override
  Widget build(BuildContext context) {
    _refreshStyleSheet();
    return MarkdownBody(
      key: const ValueKey('chat_markdown'),
      data: widget.data,
      selectable: true,
      styleSheet: _styleSheet,
      builders: _builders,
      onTapLink: (_, href, _) => _handleLink(href),
    );
  }
}

class _CodeBlockBuilder extends MarkdownElementBuilder {
  @override
  bool isBlockElement() => true;

  @override
  Widget? visitElementAfterWithContext(
    BuildContext context,
    md.Element element,
    TextStyle? preferredStyle,
    TextStyle? parentStyle,
  ) {
    String? language;
    for (final child in element.children ?? const <md.Node>[]) {
      if (child is md.Element && child.tag == 'code') {
        final className = child.attributes['class'];
        if (className != null && className.startsWith('language-')) {
          language = className.substring('language-'.length);
        }
        break;
      }
    }
    final code = element.textContent.replaceFirst(RegExp(r'\n$'), '');
    return _CodeBlock(code: code, language: language);
  }
}

class _CodeBlock extends StatelessWidget {
  const _CodeBlock({required this.code, this.language});

  final String code;
  final String? language;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final colors = tokens.colors;
    final l10n = AppLocalizations.of(context);
    final label = language == null || language!.isEmpty
        ? l10n.chatCodeBlockLabel
        : language!;
    return Container(
      key: const ValueKey('chat_markdown_code_block'),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.canvas,
        borderRadius: BorderRadius.circular(tokens.radii.control),
        border: Border.all(color: colors.hairline),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            constraints: BoxConstraints(minHeight: tokens.spacing.touchTarget),
            padding: EdgeInsets.only(
              left: tokens.spacing.s12,
              right: tokens.spacing.s4,
            ),
            decoration: BoxDecoration(
              color: colors.surface2,
              border: Border(bottom: BorderSide(color: colors.hairline)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.monoText(
                      color: colors.inkSubtle,
                      fontSize: 11,
                    ),
                  ),
                ),
                _CopyCodeButton(code: code),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.all(tokens.spacing.s12),
            child: SelectableText(
              code,
              style: context
                  .monoText(color: colors.ink, fontSize: 12)
                  .copyWith(height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

class _CopyCodeButton extends StatefulWidget {
  const _CopyCodeButton({required this.code});

  final String code;

  @override
  State<_CopyCodeButton> createState() => _CopyCodeButtonState();
}

class _CopyCodeButtonState extends State<_CopyCodeButton> {
  Timer? _resetTimer;
  bool _copied = false;

  void _copy() {
    unawaited(Clipboard.setData(ClipboardData(text: widget.code)));
    _resetTimer?.cancel();
    setState(() => _copied = true);
    _resetTimer = Timer(const Duration(milliseconds: 1600), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  void dispose() {
    _resetTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.tokens.colors;
    final l10n = AppLocalizations.of(context);
    return IconButton(
      key: const ValueKey('chat_markdown_copy_code'),
      tooltip: _copied ? l10n.chatCodeCopied : l10n.chatCopyCode,
      onPressed: _copy,
      padding: EdgeInsets.zero,
      iconSize: 16,
      constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
      style: IconButton.styleFrom(
        foregroundColor: _copied ? colors.primaryText : colors.inkSubtle,
      ),
      icon: Icon(_copied ? LucideIcons.check : LucideIcons.copy),
    );
  }
}
