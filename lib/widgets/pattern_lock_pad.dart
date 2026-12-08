import 'package:flutter/material.dart';
import '../screens/settings_screen.dart';

class PatternLockPad extends StatefulWidget {
  final ValueChanged<List<int>> onPatternCompleted;
  final ValueChanged<List<int>>? onPatternChanged;
  final Color? accentColor;
  final bool hasError;
  final bool isError;
  final double size;

  const PatternLockPad({
    super.key,
    required this.onPatternCompleted,
    this.onPatternChanged,
    this.accentColor,
    this.hasError = false,
    this.isError = false,
    this.size = 270,
  });

  @override
  State<PatternLockPad> createState() => PatternLockPadState();
}

class PatternLockPadState extends State<PatternLockPad> {
  final List<int> _selectedDots = [];
  Offset? _currentDragPos;

  void clearPattern() {
    setState(() {
      _selectedDots.clear();
      _currentDragPos = null;
    });
    widget.onPatternChanged?.call(const []);
  }

  List<int> get currentPattern => List<int>.unmodifiable(_selectedDots);

  Offset _dotCenter(int index, double cellSize) {
    final row = index ~/ 3;
    final col = index % 3;
    return Offset(
      col * cellSize + cellSize / 2,
      row * cellSize + cellSize / 2,
    );
  }

  void _handleTouch(Offset localPos, double cellSize) {
    setState(() {
      _currentDragPos = localPos;
      for (int i = 0; i < 9; i++) {
        if (_selectedDots.contains(i)) continue;
        final center = _dotCenter(i, cellSize);
        if ((localPos - center).distance <= cellSize * 0.34) {
          _selectedDots.add(i);
          widget.onPatternChanged?.call(List<int>.from(_selectedDots));
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final errored = widget.hasError || widget.isError;
    final accent = errored
        ? Colors.redAccent
        : (widget.accentColor ??
            AppThemeController.activeTheme.value.primaryColor);
    final cellSize = widget.size / 3;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanStart: (details) {
        _selectedDots.clear();
        _handleTouch(details.localPosition, cellSize);
      },
      onPanUpdate: (details) {
        _handleTouch(details.localPosition, cellSize);
      },
      onPanEnd: (_) {
        setState(() => _currentDragPos = null);
        if (_selectedDots.isNotEmpty) {
          widget.onPatternCompleted(List<int>.from(_selectedDots));
        }
      },
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _PatternPainter(
            selectedDots: _selectedDots,
            dragPos: _currentDragPos,
            accent: accent,
            cellSize: cellSize,
          ),
        ),
      ),
    );
  }
}

class _PatternPainter extends CustomPainter {
  final List<int> selectedDots;
  final Offset? dragPos;
  final Color accent;
  final double cellSize;

  _PatternPainter({
    required this.selectedDots,
    required this.dragPos,
    required this.accent,
    required this.cellSize,
  });

  Offset _dotCenter(int index) {
    final row = index ~/ 3;
    final col = index % 3;
    return Offset(
      col * cellSize + cellSize / 2,
      row * cellSize + cellSize / 2,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (selectedDots.isNotEmpty) {
      final glowPaint = Paint()
        ..color = accent.withValues(alpha: 0.32)
        ..strokeWidth = 10.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      final linePaint = Paint()
        ..color = accent
        ..strokeWidth = 4.2
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      final path = Path();
      final first = _dotCenter(selectedDots.first);
      path.moveTo(first.dx, first.dy);

      for (int i = 1; i < selectedDots.length; i++) {
        final next = _dotCenter(selectedDots[i]);
        path.lineTo(next.dx, next.dy);
      }

      if (dragPos != null) {
        path.lineTo(dragPos!.dx, dragPos!.dy);
      }

      canvas.drawPath(path, glowPaint);
      canvas.drawPath(path, linePaint);
    }

    for (int i = 0; i < 9; i++) {
      final center = _dotCenter(i);
      final isSelected = selectedDots.contains(i);

      if (isSelected) {
        canvas.drawCircle(
          center,
          24,
          Paint()..color = accent.withValues(alpha: 0.16),
        );
      }

      canvas.drawCircle(
        center,
        isSelected ? 21 : 17,
        Paint()
          ..color = isSelected
              ? accent
              : Colors.white.withValues(alpha: 0.24)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSelected ? 2.4 : 1.5,
      );

      canvas.drawCircle(
        center,
        isSelected ? 7.5 : 4.5,
        Paint()
          ..color =
              isSelected ? accent : Colors.white.withValues(alpha: 0.55),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PatternPainter oldDelegate) => true;
}