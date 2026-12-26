import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';

/// キーボードぶんの余白を、開閉の動きが終わってから 1 回だけ付ける。
/// WebView は大きさを変えるのが重く、毎フレーム追従させると開閉がもたつく。
/// Scaffold は resizeToAvoidBottomInset: false にして使う。
class KeyboardInset extends StatefulWidget {
  const KeyboardInset({super.key, required this.child});

  final Widget child;

  @override
  State<KeyboardInset> createState() => _KeyboardInsetState();
}

class _KeyboardInsetState extends State<KeyboardInset> {
  static const _settle = Duration(milliseconds: 100);

  Timer? _timer;
  double _target = 0;
  double _applied = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final inset = max(
      0.0,
      MediaQuery.viewInsetsOf(context).bottom -
          MediaQuery.viewPaddingOf(context).bottom,
    );
    if (inset == _target) return;
    // 閉じ始めたら先に広げて、キーボードの下に何も無い状態を見せない
    if (inset < _target) _applied = 0;
    _target = inset;
    _timer?.cancel();
    if (inset > 0) {
      _timer = Timer(_settle, () {
        if (mounted) setState(() => _applied = _target);
      });
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: _applied),
      child: SafeArea(maintainBottomViewPadding: true, child: widget.child),
    );
  }
}
