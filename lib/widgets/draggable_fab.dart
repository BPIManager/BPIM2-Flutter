import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 長押しでつかんで好きな場所へ置けるボタン。場所は端末に保存する。
/// Stack の中に Positioned.fill で置く。
class DraggableFab extends StatefulWidget {
  const DraggableFab({super.key, required this.child});

  final Widget child;

  @override
  State<DraggableFab> createState() => _DraggableFabState();
}

class _DraggableFabState extends State<DraggableFab> {
  static const _size = 56.0;
  static const _margin = 16.0;
  static const _xKey = 'fab_x';
  static const _yKey = 'fab_y';

  /// 動ける範囲に対する割合（0〜1）。画面の向きや大きさが変わっても外に出ない
  Offset _position = const Offset(1, 1);
  Offset _dragStart = const Offset(1, 1);
  bool _dragging = false;

  @override
  void initState() {
    super.initState();
    _restore();
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    final x = prefs.getDouble(_xKey);
    final y = prefs.getDouble(_yKey);
    if (x == null || y == null || !mounted) return;
    setState(() => _position = Offset(x, y));
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_xKey, _position.dx);
    await prefs.setDouble(_yKey, _position.dy);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth - _size - _margin * 2;
        final height = constraints.maxHeight - _size - _margin * 2;
        return Stack(
          children: [
            Positioned(
              left: _margin + width * _position.dx,
              top: _margin + height * _position.dy,
              child: GestureDetector(
                onLongPressStart: (_) {
                  HapticFeedback.mediumImpact();
                  _dragStart = _position;
                  setState(() => _dragging = true);
                },
                onLongPressMoveUpdate: (details) {
                  if (width <= 0 || height <= 0) return;
                  final moved = details.offsetFromOrigin;
                  setState(() {
                    _position = Offset(
                      (_dragStart.dx + moved.dx / width).clamp(0.0, 1.0),
                      (_dragStart.dy + moved.dy / height).clamp(0.0, 1.0),
                    );
                  });
                },
                onLongPressEnd: (_) {
                  setState(() => _dragging = false);
                  _save();
                },
                onLongPressCancel: () => setState(() => _dragging = false),
                child: AnimatedScale(
                  scale: _dragging ? 1.2 : 1,
                  duration: const Duration(milliseconds: 150),
                  child: widget.child,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
