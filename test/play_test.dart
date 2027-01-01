import 'package:bpim2_flutter/play/app_updater.dart';
import 'package:bpim2_flutter/play/review_prompter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeReview implements InAppReview {
  bool available = true;
  int requests = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<void> requestReview() async => requests++;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final day0 = DateTime(2027, 1, 1);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('評価のお願い', () {
    test('3 回目の更新で頼み、次は 90 日あける', () async {
      final review = _FakeReview();
      Future<void> update(int day) => onScoresUpdated(
        review: review,
        now: () => day0.add(Duration(days: day)),
      );
      await update(0);
      await update(0);
      expect(review.requests, 0);
      await update(0);
      expect(review.requests, 1);
      await update(89);
      expect(review.requests, 1);
      await update(90);
      expect(review.requests, 2);
    });

    test('使えない端末では頼まず、使えるようになったら頼む', () async {
      SharedPreferences.setMockInitialValues({'review_import_count': 5});
      final review = _FakeReview()..available = false;
      await onScoresUpdated(review: review);
      expect(review.requests, 0);
      review.available = true;
      await onScoresUpdated(review: review);
      expect(review.requests, 1);
    });
  });

  group('アプリの更新', () {
    const channel = MethodChannel('de.ffuf.in_app_update/methods');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];

    void mock({
      int availability = 2,
      int installStatus = 0,
      Object? Function()? start,
    }) {
      calls.clear();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method != 'checkForUpdate') return start?.call();
        return {
          'updateAvailability': availability,
          'immediateAllowed': true,
          'flexibleAllowed': true,
          'availableVersionCode': 12,
          'installStatus': installStatus,
          'packageName': 'com.BPIManager.bpim2_flutter',
          'clientVersionStalenessDays': null,
          'updatePriority': 0,
        };
      });
    }

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test('新しい版があればダウンロードし、断られても 1 日は聞き直さない', () async {
      mock(start: () => throw PlatformException(code: 'USER_DENIED_UPDATE'));
      expect(await downloadAppUpdate(now: () => day0), false);
      expect(calls, ['checkForUpdate', 'startFlexibleUpdate']);

      mock();
      final later = day0.add(const Duration(hours: 23));
      expect(await downloadAppUpdate(now: () => later), false);
      expect(calls, ['checkForUpdate']);

      final nextDay = day0.add(const Duration(days: 1));
      expect(await downloadAppUpdate(now: () => nextDay), true);
    });

    test('前回ダウンロードした版が残っていれば、聞かずに再起動を勧める', () async {
      mock(availability: 3, installStatus: 11);
      expect(await downloadAppUpdate(), true);
      expect(calls, ['checkForUpdate']);
    });

    test('新しい版が無いときや、Play から入れていないときは何もしない', () async {
      mock(availability: 1);
      expect(await downloadAppUpdate(), false);
      messenger.setMockMethodCallHandler(
        channel,
        (_) async => throw PlatformException(code: 'TASK_FAILURE'),
      );
      expect(await downloadAppUpdate(), false);
    });
  });
}
