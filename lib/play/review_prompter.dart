import 'package:flutter/foundation.dart';
import 'package:in_app_review/in_app_review.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _countKey = 'review_import_count';
const _askedAtKey = 'review_asked_at';
const _minImports = 3;
const _askInterval = Duration(days: 90);

/// スコアの更新を見届けたあとに呼ぶ。3 回目から、90 日に 1 回まで評価をお願いする。
/// 実際に面が出るかは Google Play が決め、結果はアプリに届かない。
Future<void> onScoresUpdated({
  InAppReview? review,
  DateTime Function() now = DateTime.now,
}) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final count = (prefs.getInt(_countKey) ?? 0) + 1;
    await prefs.setInt(_countKey, count);
    if (count < _minImports) return;

    final askedAt = prefs.getInt(_askedAtKey);
    final today = now();
    if (askedAt != null &&
        today.difference(DateTime.fromMillisecondsSinceEpoch(askedAt)) <
            _askInterval) {
      return;
    }
    final api = review ?? InAppReview.instance;
    if (!await api.isAvailable()) return;
    await prefs.setInt(_askedAtKey, today.millisecondsSinceEpoch);
    await api.requestReview();
  } catch (e) {
    debugPrint('評価をお願いできない: $e');
  }
}
