import 'package:bpim2_flutter/auth/device_google_sign_in.dart';
import 'package:bpim2_flutter/eagate/scraper_message.dart';
import 'package:bpim2_flutter/widgets/draggable_fab.dart';
import 'package:bpim2_flutter/widgets/external_links.dart';
import 'package:bpim2_flutter/widgets/keyboard_inset.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('scraper.js のメッセージを読み分ける', () {
    final progress = ScraperMessage.parse(
      '{"type":"progress","level":"☆12","page":2,"songs":340}',
    );
    expect(progress, isA<ScraperProgress>().having((p) => p.songs, 'songs', 340));
    final done = ScraperMessage.parse(
      '{"type":"done","csv":"a,b","songs":1,"pages":1}',
    );
    expect(done, isA<ScraperDone>().having((d) => d.csv, 'csv', 'a,b'));
    expect(
      ScraperMessage.parse('{"type":"error","message":"HTTP 500"}'),
      isA<ScraperError>().having((e) => e.message, 'message', 'HTTP 500'),
    );
  });

  test('Google ログインの設定不足を、キャンセルと見分ける', () {
    String status(GoogleSignInExceptionCode code, [String? description]) =>
        googleFailureStatus(
          GoogleSignInException(code: code, description: description),
        );
    expect(status(GoogleSignInExceptionCode.canceled), 'canceled');
    expect(
      status(
        GoogleSignInExceptionCode.canceled,
        '[16] Account reauth failed.',
      ),
      'unavailable',
    );
    expect(status(GoogleSignInExceptionCode.unknownError), 'unavailable');
  });

  test('Notion は外で開き、BPIM2 とログインの画面はアプリ内に残す', () {
    bool external(String url) => isExternalLink(Uri.parse(url));
    expect(external('https://www.notion.so/BPIM2-abc'), isTrue);
    expect(external('https://app.notion.com/p/abc'), isTrue);
    expect(external('mailto:a@example.com'), isTrue);
    expect(external('https://bpi2.poyashi.me/import'), isFalse);
    expect(external('https://accounts.google.com/o/oauth2/auth'), isFalse);
    expect(external('https://notion.so.example.com/'), isFalse);
    expect(external('about:blank'), isFalse);
    expect(isExternalLink(null), isFalse);
  });

  testWidgets('更新ボタンは長押しで動かせて、場所を保存する', (tester) async {
    SharedPreferences.setMockInitialValues({});
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Stack(
            children: [
              Positioned.fill(
                child: DraggableFab(
                  child: FloatingActionButton(
                    onPressed: () => taps++,
                    child: const Icon(Icons.sync),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final fab = find.byType(FloatingActionButton);
    final before = tester.getCenter(fab);

    await tester.tap(fab);
    expect(taps, 1);

    final gesture = await tester.startGesture(before);
    await tester.pump(const Duration(seconds: 1));
    await gesture.moveBy(const Offset(-2000, -100));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(tester.getCenter(fab).dx, 44);
    expect(tester.getCenter(fab).dy, closeTo(before.dy - 100, 0.5));
    expect(taps, 1);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getDouble('fab_x'), 0);
  });

  testWidgets('キーボードの余白は、開閉が落ち着いてから 1 回だけ付ける', (tester) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          resizeToAvoidBottomInset: false,
          body: KeyboardInset(child: SizedBox.expand(key: Key('content'))),
        ),
      ),
    );
    double height() => tester.getSize(find.byKey(const Key('content'))).height;
    final full = height();

    tester.view.viewInsets = const FakeViewPadding(bottom: 150);
    await tester.pump(const Duration(milliseconds: 16));
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump(const Duration(milliseconds: 16));
    expect(height(), full);
    await tester.pump(const Duration(milliseconds: 100));
    expect(height(), full - 300);

    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    await tester.pump();
    expect(height(), full);
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump();
    expect(height(), full);
  });
}
