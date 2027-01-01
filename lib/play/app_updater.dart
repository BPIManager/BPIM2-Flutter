import 'package:flutter/foundation.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _askedAtKey = 'update_asked_at';
const _askInterval = Duration(days: 1);

/// Google Play に新しい版があれば、使いながらの更新を 1 日 1 回まで勧める。
/// ダウンロードが済み、再起動すれば入る状態になったら true。
///
/// Play から入れていないとき（APK の配布など）は確かめられないので、何もしない。
Future<bool> downloadAppUpdate({DateTime Function() now = DateTime.now}) async {
  try {
    final info = await InAppUpdate.checkForUpdate();
    if (info.installStatus == InstallStatus.downloaded) return true;
    if (info.updateAvailability != UpdateAvailability.updateAvailable ||
        !info.flexibleUpdateAllowed) {
      return false;
    }

    final prefs = await SharedPreferences.getInstance();
    final askedAt = prefs.getInt(_askedAtKey);
    final today = now();
    if (askedAt != null &&
        today.difference(DateTime.fromMillisecondsSinceEpoch(askedAt)) <
            _askInterval) {
      return false;
    }
    await prefs.setInt(_askedAtKey, today.millisecondsSinceEpoch);
    return await InAppUpdate.startFlexibleUpdate() == AppUpdateResult.success;
  } catch (e) {
    debugPrint('アプリの更新を確かめられない: $e');
    return false;
  }
}

/// ダウンロード済みの版を入れて、アプリを開き直す
Future<void> restartToUpdate() async {
  try {
    await InAppUpdate.completeFlexibleUpdate();
  } catch (e) {
    debugPrint('アプリを更新できない: $e');
  }
}
