import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Opens authorization URLs in the system browser (never an embedded WebView).
typedef ExternalBrowserOpener = Future<bool> Function(Uri uri);

/// Overridden in widget tests so no real browser is launched.
final externalBrowserProvider = Provider<ExternalBrowserOpener>((ref) {
  return (uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
});
