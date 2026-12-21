import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:polyroute/features/echo/presentation/echo_page.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        name: 'echo',
        builder: (context, state) => const EchoPage(),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
