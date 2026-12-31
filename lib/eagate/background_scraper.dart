import 'dart:async';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'eagate_page.dart';
import 'scraper_message.dart';

sealed class ScrapeResult {
  const ScrapeResult();
}

class ScrapeSucceeded extends ScrapeResult {
  const ScrapeSucceeded(this.csv);

  final String csv;
}

/// ログインなど、画面を出して操作してもらう必要がある
class ScrapeNeedsLogin extends ScrapeResult {
  const ScrapeNeedsLogin();
}

enum ScrapeFailure { network, timeout, empty, scraper, login }

class ScrapeFailed extends ScrapeResult {
  const ScrapeFailed(this.reason);

  final ScrapeFailure reason;
}

/// 画面に出さない WebView でスコアを取る。Cookie はログインの画面と共有される。
class BackgroundScraper {
  BackgroundScraper({required this.onProgress});

  final void Function(ScraperProgress progress) onProgress;

  static const _loadTimeout = Duration(seconds: 30);
  static const _stallTimeout = Duration(seconds: 60);

  final _result = Completer<ScrapeResult>();
  Timer? _watchdog;
  bool _pageLoaded = false;
  bool _reading = false;

  Future<ScrapeResult> run() async {
    final webView = HeadlessInAppWebView(
      initialUrlRequest: URLRequest(url: eagateScoreUrl),
      initialSettings: eagateSettings(),
      onWebViewCreated: (controller) => controller.addJavaScriptHandler(
        handlerName: scraperChannel,
        callback: (args) {
          if (args.isNotEmpty) _onMessage(args[0] as String);
        },
      ),
      onLoadStop: _onLoadStop,
      onReceivedError: (_, request, error) {
        if (request.isForMainFrame != true) return;
        // 移動で取り消された読み込みは、次のページの読み込みに任せる
        if (error.type == WebResourceErrorType.CANCELLED) return;
        _finish(const ScrapeFailed(ScrapeFailure.network));
      },
    );
    // 知らないページで止まったときは、画面を出して見てもらう
    _watch(
      _loadTimeout,
      () => _pageLoaded && !_reading
          ? const ScrapeNeedsLogin()
          : const ScrapeFailed(ScrapeFailure.timeout),
    );
    try {
      await webView.run();
      return await _result.future;
    } finally {
      _watchdog?.cancel();
      await webView.dispose();
    }
  }

  Future<void> _onLoadStop(
    InAppWebViewController controller,
    WebUri? url,
  ) async {
    if (_reading || _result.isCompleted) return;
    _pageLoaded = true;
    final loginRequired = await isLoginRequired(controller);
    if (_reading || _result.isCompleted) return;
    if (loginRequired) return _finish(const ScrapeNeedsLogin());
    if (!isScorePage(url)) return;

    _reading = true;
    final csv = await readOfficialCsv(controller);
    if (_result.isCompleted) return;
    if (csv != null) return _finish(ScrapeSucceeded(csv));
    _watchScraper();
    await startScraper(controller);
  }

  void _onMessage(String raw) {
    if (_result.isCompleted) return;
    switch (ScraperMessage.parse(raw)) {
      case final ScraperProgress progress:
        _watchScraper();
        onProgress(progress);
      // 途中でログインが切れると、エラーにならず 0 曲で終わる
      case ScraperDone(songs: 0):
        _finish(const ScrapeFailed(ScrapeFailure.empty));
      case ScraperDone(:final csv):
        _finish(ScrapeSucceeded(csv));
      case ScraperError():
        _finish(const ScrapeFailed(ScrapeFailure.scraper));
    }
  }

  void _watchScraper() =>
      _watch(_stallTimeout, () => const ScrapeFailed(ScrapeFailure.timeout));

  void _watch(Duration timeout, ScrapeResult Function() onTimeout) {
    _watchdog?.cancel();
    _watchdog = Timer(timeout, () => _finish(onTimeout()));
  }

  void _finish(ScrapeResult result) {
    if (!_result.isCompleted) _result.complete(result);
  }
}
