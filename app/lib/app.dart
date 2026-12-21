import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/router/app_router.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

class PolyRouteApp extends ConsumerWidget {
  const PolyRouteApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final darkTheme = PolyRouteTheme.dark();

    return MaterialApp.router(
      onGenerateTitle: (context) => AppLocalizations.of(context).appTitle,
      debugShowCheckedModeBanner: false,
      theme: darkTheme,
      darkTheme: darkTheme,
      themeMode: ThemeMode.dark,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: const [Locale('zh'), Locale('en')],
      routerConfig: router,
    );
  }
}
