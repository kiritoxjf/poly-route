import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:polyroute/core/theme/polyroute_theme.dart';
import 'package:polyroute/features/providers/presentation/provider_logo.dart';
import 'package:polyroute/features/providers/presentation/provider_presets.dart';

Widget _host(Widget child) => MaterialApp(
  theme: PolyRouteTheme.dark(),
  home: Scaffold(body: Row(children: [child])),
);

void main() {
  final kinds = ['cursor', for (final preset in providerPresets) preset.kind];

  testWidgets('every built-in provider has a loadable logo', (tester) async {
    for (final kind in kinds) {
      final asset = ProviderLogo.assetFor(kind);
      expect(asset, isNotNull, reason: kind);

      final info = await tester.runAsync(
        () => vg.loadPicture(SvgAssetLoader(asset!), null),
      );
      expect(info!.size.isEmpty, isFalse, reason: kind);
      info.picture.dispose();

      await tester.pumpWidget(_host(ProviderLogo(kind: kind, name: kind)));
      expect(find.byType(SvgPicture), findsOneWidget, reason: kind);
      expect(find.byType(Text), findsNothing, reason: kind);
      expect(
        tester.getSize(find.byType(ProviderLogo)),
        const Size.square(ProviderLogo.size),
        reason: kind,
      );
    }
  });

  testWidgets('custom providers fall back to a letter', (tester) async {
    await tester.pumpWidget(
      _host(const ProviderLogo(kind: 'custom', name: 'local')),
    );
    expect(find.byType(SvgPicture), findsNothing);
    expect(find.text('L'), findsOneWidget);
  });
}
