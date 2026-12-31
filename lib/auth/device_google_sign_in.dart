import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Firebase プロジェクト bpimv2 の、Web 用の OAuth クライアント。公開してよい値
const _webClientId =
    '199747072203-6ejj45b1tlb0usm502p7b3hcbmfr6lvp.apps.googleusercontent.com';

Future<void>? _initialized;

/// 端末に登録された Google アカウントを選んでもらい、結果を Web へ返す形にする。
/// WebView は端末のアカウントを見られないので、選ぶところだけ Android に任せる。
///
/// 使えない環境や設定の不足では `unavailable` を返し、Web は従来の小窓を開く。
Future<Map<String, String>> signInWithDeviceGoogle() async {
  final signIn = GoogleSignIn.instance;
  try {
    await (_initialized ??= signIn.initialize(serverClientId: _webClientId));
    final account = await signIn.authenticate();
    final idToken = account.authentication.idToken;
    return idToken == null
        ? const {'status': 'unavailable'}
        : {'status': 'ok', 'idToken': idToken};
  } on GoogleSignInException catch (e) {
    debugPrint('端末の Google ログインに失敗: ${e.code} ${e.description}');
    return {'status': googleFailureStatus(e)};
  } catch (e) {
    debugPrint('端末の Google ログインに失敗: $e');
    return const {'status': 'unavailable'};
  }
}

/// 署名の未登録も「キャンセル」で届くが、説明に [16] が付くので見分ける
@visibleForTesting
String googleFailureStatus(GoogleSignInException e) =>
    e.code == GoogleSignInExceptionCode.canceled &&
        !(e.description ?? '').contains('[16]')
    ? 'canceled'
    : 'unavailable';
