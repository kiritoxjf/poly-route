import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:polyroute/core/shell/app_shell.dart';
import 'package:polyroute/features/chat/presentation/chat_page.dart';
import 'package:polyroute/features/echo/presentation/echo_page.dart';
import 'package:polyroute/features/providers/presentation/custom_provider_page.dart';
import 'package:polyroute/features/providers/presentation/provider_detail_page.dart';
import 'package:polyroute/features/providers/presentation/providers_page.dart';
import 'package:polyroute/features/providers/presentation/quick_add_provider_page.dart';
import 'package:polyroute/features/routing/presentation/routing_page.dart';
import 'package:polyroute/features/settings/presentation/about_page.dart';
import 'package:polyroute/features/settings/presentation/settings_page.dart';
import 'package:polyroute/features/usage/presentation/usage_page.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/chat',
    redirect: (context, state) => state.uri.path == '/' ? '/chat' : null,
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) =>
            AppShell(navigationShell: navigationShell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/chat',
                name: 'chat',
                builder: (context, state) => const ChatPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/routing',
                name: 'routing',
                builder: (context, state) => const RoutingPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/providers',
                name: 'providers',
                builder: (context, state) => const ProvidersPage(),
                routes: [
                  GoRoute(
                    path: 'provider/:providerId',
                    name: 'providers-provider',
                    builder: (context, state) => ProviderDetailPage(
                      providerId: state.pathParameters['providerId']!,
                    ),
                  ),
                  GoRoute(
                    path: 'add',
                    name: 'providers-add',
                    builder: (context, state) => const QuickAddProviderPage(),
                    routes: [
                      GoRoute(
                        path: 'custom',
                        name: 'providers-add-custom',
                        builder: (context, state) => const CustomProviderPage(),
                      ),
                      GoRoute(
                        path: 'preset/:presetKind',
                        name: 'providers-add-preset',
                        builder: (context, state) => CustomProviderPage(
                          presetKind: state.pathParameters['presetKind'],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/usage',
                name: 'usage',
                builder: (context, state) => const UsagePage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/settings',
                name: 'settings',
                builder: (context, state) => const SettingsPage(),
                routes: [
                  GoRoute(
                    path: 'echo',
                    name: 'echo',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => const EchoPage(),
                  ),
                  GoRoute(
                    path: 'about',
                    name: 'about',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => const AboutPage(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
