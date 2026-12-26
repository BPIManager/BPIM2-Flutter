import 'package:url_launcher/url_launcher.dart';

const _externalHosts = ['notion.so', 'notion.site', 'notion.com'];

/// アプリ内の WebView で開かず、端末のブラウザや対応アプリに任せるリンクか。
/// ログインの画面はアプリ内に残す必要があるので、外に出す先は名指しする。
bool isExternalLink(Uri? uri) {
  if (uri == null) return false;
  if (uri.scheme == 'http' || uri.scheme == 'https') {
    return _externalHosts.any(
      (host) => uri.host == host || uri.host.endsWith('.$host'),
    );
  }
  return const ['mailto', 'tel', 'notion'].contains(uri.scheme);
}

Future<void> openExternally(Uri uri) async {
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}
