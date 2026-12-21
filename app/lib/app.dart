import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/ffi/core_providers.dart';
import 'package:polyroute/core/router/app_router.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/l10n/generated/app_localizations.dart';

class PolyRouteApp extends ConsumerStatefulWidget {
  const PolyRouteApp({super.key});

  @override
  ConsumerState<PolyRouteApp> createState() => _PolyRouteAppState();
}

class _PolyRouteAppState extends ConsumerState<PolyRouteApp>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lifecycle = switch (state) {
      AppLifecycleState.resumed => CoreLifecycleState.foreground,
      AppLifecycleState.detached => CoreLifecycleState.backgroundExpiring,
      AppLifecycleState.inactive ||
      AppLifecycleState.hidden ||
      AppLifecycleState.paused => CoreLifecycleState.background,
    };
    try {
      ref.read(coreBridgeProvider).setLifecycle(lifecycle);
    } on CoreErrorView {
      // Lifecycle forwarding is best effort; UI behavior must not crash if
      // Core is temporarily unavailable during a platform transition.
    }
  }

  @override
  Widget build(BuildContext context) {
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
