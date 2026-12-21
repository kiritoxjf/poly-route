import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/errors/core_error_l10n.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

/// Blocking startup screen shown when Core initialization fails, such as an
/// incompatible contract version or an unexpected core error.
class CoreStartupErrorApp extends StatelessWidget {
  const CoreStartupErrorApp({super.key, required this.error});

  final CoreErrorView error;

  @override
  Widget build(BuildContext context) {
    final darkTheme = PolyRouteTheme.dark();

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: darkTheme,
      darkTheme: darkTheme,
      themeMode: ThemeMode.dark,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      home: Builder(
        builder: (context) {
          final l10n = AppLocalizations.of(context);
          final tokens = context.tokens;
          final colors = tokens.colors;
          final layout = context.layoutTokens;

          return Scaffold(
            backgroundColor: colors.canvas,
            body: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: EdgeInsets.all(layout.pagePadding),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Container(
                      padding: EdgeInsets.all(layout.cardPadding),
                      decoration: BoxDecoration(
                        color: colors.surface1,
                        borderRadius: BorderRadius.circular(tokens.radii.card),
                        border: Border.all(color: colors.hairline),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            LucideIcons.terminal,
                            size: 24,
                            color: colors.primaryText,
                          ),
                          SizedBox(height: tokens.spacing.s16),
                          Text(
                            l10n.startupBlockedTitle,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          SizedBox(height: tokens.spacing.s8),
                          Text(
                            localizeCoreError(l10n, error),
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(color: colors.inkMuted),
                          ),
                          SizedBox(height: tokens.spacing.s12),
                          Text(
                            '${error.code} · ${error.diagnosticId}',
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(
                                  fontFamily: 'JetBrainsMono',
                                  color: colors.inkSubtle,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
