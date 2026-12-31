import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

/// scraper.js が結果を送ってくる JavaScript ハンドラーの名前
const scraperChannel = 'ScraperChannel';

final eagateScoreUrl = WebUri(
  'https://p.eagate.573.jp/game/2dx/34/djdata/score_download.html?style=SP',
);

/// ログインの画面と裏側の取得で同じ設定を使い、同じ端末からの接続に見せる
InAppWebViewSettings eagateSettings() => InAppWebViewSettings(
  javaScriptEnabled: true,
  domStorageEnabled: true,
  databaseEnabled: true,
  mediaPlaybackRequiresUserGesture: false,
  allowsInlineMediaPlayback: true,
);

bool isScorePage(Uri? url) =>
    url?.toString().contains('score_download') ?? false;

Future<bool> isLoginRequired(InAppWebViewController controller) async {
  final text = await controller.evaluateJavascript(
    source: 'document.body?.innerText ?? ""',
  );
  return text is String && text.contains('ご利用にはe-amusementへのログインが必要です。');
}

/// 公式の CSV。プレミアムコースに入っていないなどで載っていなければ null
Future<String?> readOfficialCsv(InAppWebViewController controller) async {
  final csv = await controller.evaluateJavascript(
    source: '''
      (function() {
        const ta = document.querySelector('textarea#score_data');
        return ta && ta.value ? ta.value : null;
      })();
    ''',
  );
  return csv is String && csv.isNotEmpty ? csv : null;
}

/// 楽曲一覧からの集計を始める。結果は [scraperChannel] に届く
Future<void> startScraper(InAppWebViewController controller) async {
  final js = await rootBundle.loadString('assets/scraper.js');
  await controller.evaluateJavascript(
    source: js.replaceFirst('"__MODE__"', '"all"'),
  );
}
