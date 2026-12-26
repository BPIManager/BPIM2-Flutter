import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../widgets/disclaimer_dialog.dart';
import '../widgets/draggable_fab.dart';
import '../widgets/external_links.dart';
import '../widgets/keyboard_inset.dart';
import 'eagate_import_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  InAppWebViewController? _bpiController;
  bool _importing = false;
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

  Future<void> _onFabPressed() async {
    if (_importing) return;

    final accepted = await isDisclaimerAccepted();
    if (!accepted && mounted) {
      final ok = await showDisclaimerDialog(context);
      if (!ok) return;
    }

    if (!mounted) return;
    final csv = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const EagateImportScreen()),
    );
    if (csv == null || !mounted) return;
    await _importCsv(csv);
  }

  Future<void> _importCsv(String csv) async {
    if (_bpiController == null) return;
    setState(() {
      _importing = true;
      _pendingCsv = csv;
    });
    await _bpiController!.loadUrl(
      urlRequest: URLRequest(url: WebUri('https://bpi2.poyashi.me/import')),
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
                  url: WebUri('https://bpi2.poyashi.me/'),
                ),
                initialSettings: _settings,
                onWebViewCreated: (c) => _bpiController = c,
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
