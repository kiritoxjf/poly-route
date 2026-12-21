import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons_300.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/core/widgets/polyroute_page.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

class ChatPage extends StatelessWidget {
  const ChatPage({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tokens = context.tokens;
    final colors = tokens.colors;

    return PolyRoutePage(
      title: l10n.chatTitle,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PolyRouteEmptyState(
            icon: LucideIcons300.messageSquare,
            title: l10n.chatEmptyTitle,
            message: l10n.chatEmptyMessage,
            actions: [
              FilledButton.icon(
                onPressed: () =>
                    showComingSoon(context, l10n.chatSendComingSoon),
                icon: const Icon(LucideIcons.plus, size: 16),
                label: Text(l10n.chatNewAction),
              ),
            ],
          ),
          SizedBox(height: tokens.spacing.s16),
          Container(
            padding: EdgeInsets.all(tokens.spacing.s8),
            decoration: BoxDecoration(
              color: colors.surface1,
              borderRadius: BorderRadius.circular(tokens.radii.card),
              border: Border.all(color: colors.hairline),
            ),
            child: Row(
              children: [
                SizedBox(width: tokens.spacing.s8),
                Icon(
                  LucideIcons300.messageSquare,
                  size: 20,
                  color: colors.inkSubtle,
                ),
                SizedBox(width: tokens.spacing.s8),
                Expanded(
                  child: Text(
                    l10n.chatComposerHint,
                    style: Theme.of(context).textTheme.bodySmall
                        ?.copyWith(color: colors.inkSubtle),
                  ),
                ),
                Tooltip(
                  message: l10n.chatSendComingSoon,
                  child: IconButton(
                    onPressed: () =>
                        showComingSoon(context, l10n.chatSendComingSoon),
                    icon: const Icon(LucideIcons.arrowUp, size: 20),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
