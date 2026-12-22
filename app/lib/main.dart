import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:polyroute/core/platform/secure_key_store.dart';
import 'package:polyroute/app.dart';
import 'package:polyroute/core/ffi/core_bridge.dart';
import 'package:polyroute/core/ffi/core_providers.dart';
import 'package:polyroute/core/ffi/frb_core_bridge.dart';
import 'package:polyroute/core/ffi/generated/frb_generated.dart';
import 'package:polyroute/core/startup/core_startup_error_app.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/core/theme/polyroute_tokens.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LucideIcons.forceCompileTimeTreeShaking();
  SystemChrome.setSystemUIOverlayStyle(
    PolyRouteTheme.systemOverlayStyle(PolyRouteColors.dark),
  );
  await RustLib.init();

  final dataDir = (await getApplicationSupportDirectory()).path;
  final masterKey = await loadOrCreateMasterKey(dataDir);

  const bridge = FrbCoreBridge();
  try {
    await bridge.initialize(
      CoreInitRequest(
        clientContractVersion: kCoreContractVersion,
        appVersion: kAppVersion,
        platform: _platformName(),
        locale: WidgetsBinding.instance.platformDispatcher.locale
            .toLanguageTag(),
        dataDir: dataDir,
        masterKey: masterKey,
      ),
    );
  } on CoreErrorView catch (error) {
    runApp(CoreStartupErrorApp(error: error));
    return;
  }

  runApp(
    ProviderScope(
      overrides: [coreBridgeProvider.overrideWithValue(bridge)],
      child: const PolyRouteApp(),
    ),
  );
}

String _platformName() {
  return switch (defaultTargetPlatform) {
    TargetPlatform.android => 'android',
    TargetPlatform.iOS => 'ios',
    TargetPlatform.windows => 'windows',
    TargetPlatform.macOS => 'macos',
    TargetPlatform.linux => 'linux',
    TargetPlatform.fuchsia => 'fuchsia',
  };
}
