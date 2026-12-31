import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../eagate/eagate_page.dart';
import '../eagate/scraper_message.dart';
import '../widgets/keyboard_inset.dart';

/// eAMUSEMENT GATE を開き、必要ならログインしてもらってスコアを取る。閉じるときに CSV を返す。
/// [loginOnly] のときは取得せず、ログインが済んだら空文字を返して閉じる。
class EagateImportScreen extends StatefulWidget {
  const EagateImportScreen({super.key, this.loginOnly = false});

  final bool loginOnly;

  @override
  State<EagateImportScreen> createState() => _EagateImportScreenState();
}

class _EagateImportScreenState extends State<EagateImportScreen> {
  bool _loginRequired = false;
  bool _processing = false;
  String _statusText = '';

  Future<void> _onPageLoaded(
    InAppWebViewController controller,
    WebUri? url,
  ) async {
    if (_processing) return;

    final loginRequired = await isLoginRequired(controller);
    if (_processing || !mounted) return;

    if (loginRequired) {
      if (mounted) {
        setState(() {
          _loginRequired = true;
          _processing = false;
        });
      }
      return;
    }

    if (mounted) setState(() => _loginRequired = false);

    if (!isScorePage(url)) return;

    if (widget.loginOnly) {
      _processing = true;
      if (mounted) Navigator.pop(context, '');
      return;
    }

    if (mounted) {
      setState(() {
        _processing = true;
        _statusText = 'スコアデータを確認中...';
      });
    }
    await _tryExtractCsv(controller);
  }

  void _previewCsv(String csv, {required String source}) {
    final lines = csv.split('\n');
    debugPrint('=== CSV取得完了 (source: $source) ===');
    debugPrint('総行数: ${lines.length}行');
    final preview = lines.take(5).join('\n');
    debugPrint('--- 先頭5行 ---\n$preview');
    debugPrint('===============');
  }

  Future<void> _tryExtractCsv(InAppWebViewController controller) async {
    final csvValue = await readOfficialCsv(controller);
    if (csvValue != null) {
      _previewCsv(csvValue, source: 'textarea#score_data');
      if (mounted) Navigator.pop(context, csvValue);
      return;
    }

    // Fallback: scraper.js
    if (mounted) setState(() => _statusText = 'スクレイパーを実行中...');
    await startScraper(controller);
  }

  void _onScraperMessage(String raw) {
    switch (ScraperMessage.parse(raw)) {
      case ScraperProgress(:final level, :final page, :final songs):
        if (mounted) {
          setState(() => _statusText = '$level ($pageページ目) $songs曲');
        }
      case ScraperDone(:final csv):
        _previewCsv(csv, source: 'scraper.js');
        if (mounted) Navigator.pop(context, csv);
      case ScraperError(:final message):
        if (mounted) {
          setState(() => _processing = false);
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('エラー: $message'),
              backgroundColor: Colors.red,
            ),
          );
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: const Text('スコア取得'),
        backgroundColor: const Color(0xFF260606),
        foregroundColor: Colors.white,
        leading: IconButton(
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: KeyboardInset(
        child: Stack(
        children: [
          InAppWebView(
            initialUrlRequest: URLRequest(url: eagateScoreUrl),
            initialSettings: eagateSettings(),
            onWebViewCreated: (controller) {
              controller.addJavaScriptHandler(
                handlerName: scraperChannel,
                callback: (args) {
                  if (args.isNotEmpty) _onScraperMessage(args[0] as String);
                },
              );
            },
            onLoadStop: (controller, url) => _onPageLoaded(controller, url),
          ),
          if (_loginRequired)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: Material(
                color: Colors.orange.shade700,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.lock_outline, color: Colors.white, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          widget.loginOnly
                              ? 'ログインが必要です。ログイン後、裏側でスコアを取得します。'
                              : 'ログインが必要です。ログイン後、自動的にスコアを取得します。',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (_processing)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Material(
                color: Color(0xEB5B21B6),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          color: Colors.white,
                          strokeWidth: 2,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _statusText,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
      ),
    );
  }
}
