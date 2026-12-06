import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PatternLockPad extends StatefulWidget {
  final Color accentColor;
  final bool isError;
  final ValueChanged<List<int>> onPatternCompleted;

  const PatternLockPad({
    super.key,
    required this.accentColor,
    required this.onPatternCompleted,
    this.isError = false,
  });

  @override
  State<PatternLockPad> createState() => _PatternLockPadState();
}

class _PatternLockPadState extends State<PatternLockPad> {
  final List<int> _selectedIndices = [];
  Offset? _currentDragOffset;

  static const double _padSize = 260.0;
  static const double _hitRadius = 32.0;

  Offset _dotCenter(int index) {
    final row = index ~/ 3;
    final col = index % 3;
    final cell = _padSize / 3.0;
    return Offset(col * cell + cell / 2.0, row * cell + cell / 2.0);
  }

  void _checkHit(Offset localPos) {
    for (int i = 0; i < 9; i++) {
      if (_selectedIndices.contains(i)) continue;
      final center = _dotCenter(i);
      if ((localPos - center).distance <= _hitRadius) {
        HapticFeedback.selectionClick();
        setState(() {
          _selectedIndices.add(i);
        });
        break;
      }
    }
  }

  void _onPanStart(DragStartDetails details) {
    setState(() {
      _selectedIndices.clear();
      _currentDragOffset = details.localPosition;
    });
    _checkHit(details.localPosition);
  }

  void _onPanUpdate(DragUpdateDetails details) {
    setState(() {
      _currentDragOffset = details.localPosition;
    });
    _checkHit(details.localPosition);
  }

  void _onPanEnd(DragEndDetails details) {
    final result = List<int>.from(_selectedIndices);
    setState(() {
      _currentDragOffset = null;
    });
    if (result.isNotEmpty) {
      widget.onPatternCompleted(result);
    }
    Future<void>.delayed(const Duration(milliseconds: 350), () {
      if (mounted) {
        setState(() => _selectedIndices.clear());
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final activeColor =
        widget.isError ? Colors.redAccent : widget.accentColor;

    return GestureDetector(
      onPanStart: _onPanStart,
      onPanUpdate: _onPanUpdate,
      onPanEnd: _onPanEnd,
      child: SizedBox(
        width: _padSize,
        height: _padSize,
        child: CustomPaint(
          painter: _PatternPainter(
            selectedIndices: _selectedIndices,
            currentDragOffset: _currentDragOffset,
            activeColor: activeColor,
            dotCenterBuilder: _dotCenter,
          ),
        ),
      ),
    );
  }
}

class _PatternPainter extends CustomPainter {
  final List<int> selectedIndices;
  final Offset? currentDragOffset;
  final Color activeColor;
  final Offset Function(int) dotCenterBuilder;

  _PatternPainter({
    required this.selectedIndices,
    required this.currentDragOffset,
    required this.activeColor,
    required this.dotCenterBuilder,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = activeColor.withValues(alpha: 0.85)
      ..strokeWidth = 4.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    // رسم الخطوط الواصلة بين النقاط المختارة
    for (int i = 0; i < selectedIndices.length - 1; i++) {
      final p1 = dotCenterBuilder(selectedIndices[i]);
      final p2 = dotCenterBuilder(selectedIndices[i + 1]);
      canvas.drawLine(p1, p2, linePaint);
    }

    // رسم خط التتبع الحي نحو إصبع المستخدم
    if (selectedIndices.isNotEmpty && currentDragOffset != null) {
      final lastCenter = dotCenterBuilder(selectedIndices.last);
      canvas.drawLine(lastCenter, currentDragOffset!, linePaint);
    }

    // رسم النقاط التسع بدون أرقام
    for (int i = 0; i < 9; i++) {
      final center = dotCenterBuilder(i);
      final isSelected = selectedIndices.contains(i);

      if (isSelected) {
        final haloPaint = Paint()
          ..color = activeColor.withValues(alpha: 0.22)
          ..style = PaintingStyle.fill;
        canvas.drawCircle(center, 24, haloPaint);

        final ringPaint = Paint()
          ..color = activeColor
          ..strokeWidth = 2.2
          ..style = PaintingStyle.stroke;
        canvas.drawCircle(center, 24, ringPaint);
      } else {
        final outerRing = Paint()
          ..color = Colors.white24
          ..strokeWidth = 1.5
          ..style = PaintingStyle.stroke;
        canvas.drawCircle(center, 18, outerRing);
      }

      final corePaint = Paint()
        ..color = isSelected ? activeColor : Colors.white70
        ..style = PaintingStyle.fill;
      canvas.drawCircle(center, isSelected ? 7.5 : 5.5, corePaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PatternPainter oldDelegate) => true;
}