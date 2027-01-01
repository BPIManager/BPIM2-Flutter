import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../auth/device_google_sign_in.dart';
import '../eagate/background_scraper.dart';
import '../play/app_updater.dart';
import '../play/review_prompter.dart';
import '../widgets/disclaimer_dialog.dart';
import '../widgets/draggable_fab.dart';
import '../widgets/external_links.dart';
import '../widgets/keyboard_inset.dart';
import 'eagate_import_screen.dart';

const _bpimHost = 'bpi2.poyashi.me';

/// 裏側での取得と端末の Google アカウントでのログインは Android だけ。
/// ほかの環境では、Web が従来の動作をする
final _isAndroid = defaultTargetPlatform == TargetPlatform.android;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  InAppWebViewController? _bpiController;
  bool _importing = false;
  bool _scraping = false;
  String? _pendingCsv;

  final _settings = InAppWebViewSettings(
    javaScriptEnabled: true,
    domStorageEnabled: true,
    databaseEnabled: true,
    mediaPlaybackRequiresUserGesture: false,
    allowsInlineMediaPlayback: true,
    supportMultipleWindows: true,
    javaScriptCanOpenWindowsAutomatically: true,
    allowsBackForwardNavigationGestures: true,
    useShouldOverrideUrlLoading: true,
    userAgent:
        'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
  );

  @override
  void initState() {
    super.initState();
    if (!_isAndroid) return;
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_offerUpdate()),
    );
  }

  Future<void> _offerUpdate() async {
    if (!await downloadAppUpdate() || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('新しいバージョンの準備ができました'),
        duration: Duration(days: 1),
        action: SnackBarAction(label: '再起動', onPressed: restartToUpdate),
        showCloseIcon: true,
      ),
    );
  }

  Future<bool> _confirmDisclaimer() async {
    if (await isDisclaimerAccepted()) return true;
    return mounted && await showDisclaimerDialog(context);
  }

  Future<void> _onFabPressed() async {
    if (_importing) return;
    if (!await _confirmDisclaimer() || !mounted) return;

    final csv = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const EagateImportScreen()),
    );
    if (csv == null || !mounted) return;
    await _importCsv(csv);
  }

  /// Web の画面を引っ張ったときに呼ばれる。取得を始めたら true
  Future<bool> _onStartImport(InAppWebViewController controller) async {
    if (_importing || _scraping) return false;
    _scraping = true;
    if (!await _isOnBpim(controller) || !mounted) {
      _scraping = false;
      return false;
    }
    unawaited(_importInBackground(controller));
    return true;
  }

  Future<void> _importInBackground(InAppWebViewController controller) async {
    void notify(Map<String, Object> event) =>
        unawaited(_notifyWeb(controller, event));
    try {
      if (!await _confirmDisclaimer()) return;
      notify({'type': 'connecting'});
      final result = await _scrapeWithLogin(notify);
      switch (result) {
        case null:
          notify({'type': 'cancel'});
        case ScrapeSucceeded(:final csv):
          final received = await _notifyWeb(controller, {
            'type': 'done',
            'csv': csv,
          });
          // 読み込み中などで Web が受け取れなければ、インポートの画面から入れる
          if (!received && mounted) await _importCsv(csv);
        case ScrapeNeedsLogin():
          notify({'type': 'error', 'reason': ScrapeFailure.login.name});
        case ScrapeFailed(:final reason):
          notify({'type': 'error', 'reason': reason.name});
      }
    } catch (e) {
      debugPrint('裏側での取得に失敗: $e');
      notify({'type': 'error', 'reason': ScrapeFailure.scraper.name});
    } finally {
      _scraping = false;
    }
  }

  /// ログインが必要なら画面を出し、済んだら裏側で取り直す。途中で閉じられたら null
  Future<ScrapeResult?> _scrapeWithLogin(
    void Function(Map<String, Object> event) notify,
  ) async {
    Future<ScrapeResult> scrape() => BackgroundScraper(
      onProgress: (p) => notify({
        'type': 'progress',
        'level': p.level,
        'page': p.page,
        'songs': p.songs,
      }),
    ).run();

    final result = await scrape();
    if (result is! ScrapeNeedsLogin || !mounted) return result;
    final loggedIn = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => const EagateImportScreen(loginOnly: true),
      ),
    );
    return loggedIn == null ? null : scrape();
  }

  /// ID トークンは BPIM2 のページにだけ渡す。選んでいる間に移動していたら捨てる
  Future<Map<String, String>> _onGoogleSignIn(
    InAppWebViewController controller,
  ) async {
    const denied = {'status': 'unavailable'};
    if (!await _isOnBpim(controller)) return denied;
    final result = await signInWithDeviceGoogle();
    return await _isOnBpim(controller) ? result : denied;
  }

  Future<bool> _isOnBpim(InAppWebViewController controller) async {
    final url = await controller.getUrl();
    return url?.scheme == 'https' && url?.host == _bpimHost;
  }

  /// 状況を BPIM2 のページへ送る。ページが受け取ったら true
  Future<bool> _notifyWeb(
    InAppWebViewController controller,
    Map<String, Object> event,
  ) async {
    if (!mounted || !await _isOnBpim(controller)) return false;
    final received = await controller.evaluateJavascript(
      source:
          '''
      !window.dispatchEvent(new CustomEvent('bpim:import', {
        cancelable: true,
        detail: ${jsonEncode(event)},
      }));
      ''',
    );
    return received == true;
  }

  Future<void> _importCsv(String csv) async {
    if (_bpiController == null) return;
    setState(() {
      _importing = true;
      _pendingCsv = csv;
    });
    await _bpiController!.loadUrl(
      urlRequest: URLRequest(url: WebUri('https://$_bpimHost/import')),
    );
  }

  Future<void> _onPageLoaded(
    InAppWebViewController controller,
    WebUri? url,
  ) async {
    final csv = _pendingCsv;
    if (csv == null) return;
    if (url?.toString().contains('/import') != true) return;

    _pendingCsv = null;
    final csvJson = jsonEncode(csv);

    if (!mounted) return;

    await controller.evaluateJavascript(
      source:
          '''
      (async function() {
        const ta = await new Promise((resolve, reject) => {
          const deadline = Date.now() + 10000;
          const check = () => {
            const el = document.querySelector('textarea#csv-data');
            if (el) return resolve(el);
            if (Date.now() > deadline) return reject(new Error('timeout'));
            setTimeout(check, 100);
          };
          check();
        }).catch(() => null);
        if (!ta) return 'ERROR: textarea#csv-data not found';
        const setter = Object.getOwnPropertyDescriptor(
          window.HTMLTextAreaElement.prototype, 'value'
        )?.set;
        if (setter) {
          setter.call(ta, $csvJson);
        } else {
          ta.value = $csvJson;
        }
        ta.dispatchEvent(new Event('input', { bubbles: true }));
        ta.dispatchEvent(new Event('change', { bubbles: true }));
        const btn = Array.from(document.querySelectorAll('button')).find(
          b => b.textContent.trim().includes('インポートを開始')
        );
        if (!btn) return 'ERROR: button not found';
        btn.click();
        return 'OK';
      })();
      ''',
    );

    if (mounted) setState(() => _importing = false);
  }

  Future<bool> _onCreateWindow(
    InAppWebViewController controller,
    CreateWindowAction action,
  ) async {
    if (!mounted) return false;
    final url = action.request.url;
    if (isExternalLink(url)) {
      await openExternally(url!);
      return false;
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _AuthPopup(windowId: action.windowId),
      ),
    );
    return true;
  }

  Future<void> _onPopInvoked(bool didPop, dynamic result) async {
    if (didPop) return;
    final canGoBack = await _bpiController?.canGoBack() ?? false;
    if (canGoBack) {
      await _bpiController?.goBack();
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: _onPopInvoked,
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        body: KeyboardInset(
          child: Stack(
            children: [
              InAppWebView(
                initialUrlRequest: URLRequest(
                  url: WebUri('https://$_bpimHost/'),
                ),
                initialSettings: _settings,
                initialUserScripts: UnmodifiableListView([
                  // Web はこれを見て、アプリ向けの表示と動作に切り替える
                  UserScript(
                    source:
                        'window.bpimApp = '
                        '{ backgroundImport: $_isAndroid, googleSignIn: $_isAndroid };',
                    injectionTime: UserScriptInjectionTime.AT_DOCUMENT_START,
                  ),
                ]),
                onWebViewCreated: (c) {
                  _bpiController = c;
                  if (!_isAndroid) return;
                  // 更新した件数のモーダルを閉じたときに、Web が呼ぶ
                  c.addJavaScriptHandler(
                    handlerName: 'scoresUpdated',
                    callback: (_) async {
                      if (await _isOnBpim(c)) await onScoresUpdated();
                    },
                  );
                  c.addJavaScriptHandler(
                    handlerName: 'startImport',
                    callback: (_) => _onStartImport(c),
                  );
                  c.addJavaScriptHandler(
                    handlerName: 'googleSignIn',
                    callback: (_) => _onGoogleSignIn(c),
                  );
                },
                onLoadStop: _onPageLoaded,
                onCreateWindow: _onCreateWindow,
                shouldOverrideUrlLoading: _onNavigate,
              ),
              if (_importing)
                const Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: LinearProgressIndicator(),
                ),
              // Android は画面を引っ張って取り込むので、ボタンは出さない
              if (!_isAndroid)
                Positioned.fill(
                  child: DraggableFab(
                    child: FloatingActionButton(
                      onPressed: _importing ? null : _onFabPressed,
                      backgroundColor: const Color(0xFF260606),
                      foregroundColor: Colors.white,
                      child: _importing
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2,
                              ),
                            )
                          : const Icon(Icons.sync),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 同じ窓で外のリンクへ移るときは、アプリの外で開く
Future<NavigationActionPolicy> _onNavigate(
  InAppWebViewController controller,
  NavigationAction action,
) async {
  final url = action.request.url;
  if (!action.isForMainFrame || !isExternalLink(url)) {
    return NavigationActionPolicy.ALLOW;
  }
  await openExternally(url!);
  return NavigationActionPolicy.CANCEL;
}

/// ログインで開く別窓。外のリンクだと分かったら、ブラウザに渡して閉じる
class _AuthPopup extends StatefulWidget {
  const _AuthPopup({required this.windowId});

  final int windowId;

  @override
  State<_AuthPopup> createState() => _AuthPopupState();
}

class _AuthPopupState extends State<_AuthPopup> {
  bool _closed = false;

  void _close() {
    if (_closed || !mounted) return;
    _closed = true;
    Navigator.of(context).pop();
  }

  /// window.open の行き先は、開いたあとでしか分からないことがある
  Future<bool> _handOff(WebUri? url) async {
    if (_closed || !isExternalLink(url)) return false;
    _close();
    await openExternally(url!);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        toolbarHeight: 44,
        leading: IconButton(icon: const Icon(Icons.close), onPressed: _close),
      ),
      body: KeyboardInset(
        child: InAppWebView(
          windowId: widget.windowId,
          initialSettings: InAppWebViewSettings(
            javaScriptEnabled: true,
            useShouldOverrideUrlLoading: true,
            userAgent:
                'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36',
          ),
          shouldOverrideUrlLoading: (controller, action) async {
            return await _handOff(action.request.url)
                ? NavigationActionPolicy.CANCEL
                : NavigationActionPolicy.ALLOW;
          },
          onLoadStart: (controller, url) => _handOff(url),
          onCloseWindow: (_) => _close(),
        ),
      ),
    );
  }
}
