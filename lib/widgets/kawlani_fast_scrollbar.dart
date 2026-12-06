import 'dart:async';
import 'package:flutter/material.dart';
import '../screens/settings_screen.dart';

class KawlaniFastScrollbar extends StatefulWidget {
  final ScrollController controller;
  final Widget child;
  final int totalItems;
  final String Function(double ratio)? labelBuilder;

  const KawlaniFastScrollbar({
    super.key,
    required this.controller,
    required this.child,
    this.totalItems = 0,
    this.labelBuilder,
  });

  @override
  State<KawlaniFastScrollbar> createState() => _KawlaniFastScrollbarState();
}

class _KawlaniFastScrollbarState extends State<KawlaniFastScrollbar> {
  double _scrollRatio = 0.0;
  bool _isDragging = false;
  bool _isVisible = false;
  Timer? _hideTimer;

  static const double _thumbHeight = 52.0;
  static const double _thumbWidth = 26.0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScrollChanged);
  }

  @override
  void didUpdateWidget(covariant KawlaniFastScrollbar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onScrollChanged);
      widget.controller.addListener(_onScrollChanged);
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    widget.controller.removeListener(_onScrollChanged);
    super.dispose();
  }

  void _onScrollChanged() {
    if (!widget.controller.hasClients) return;
    final maxExtent = widget.controller.position.maxScrollExtent;
    if (maxExtent <= 0) {
      if (_isVisible) setState(() => _isVisible = false);
      return;
    }

    final current = widget.controller.offset.clamp(0.0, maxExtent);
    final nextRatio = (current / maxExtent).clamp(0.0, 1.0);

    if (!_isDragging) {
      setState(() {
        _scrollRatio = nextRatio;
        _isVisible = true;
      });
      _scheduleHide();
    }
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 2), () {
      if (mounted && !_isDragging) {
        setState(() => _isVisible = false);
      }
    });
  }

  void _jumpToDy(double localDy, double trackHeight) {
    if (!widget.controller.hasClients) return;
    final maxExtent = widget.controller.position.maxScrollExtent;
    if (maxExtent <= 0) return;

    final usableHeight = (trackHeight - _thumbHeight).clamp(1.0, trackHeight);
    final clampedTop =
        (localDy - (_thumbHeight / 2)).clamp(0.0, usableHeight);
    final ratio = (clampedTop / usableHeight).clamp(0.0, 1.0);

    setState(() {
      _scrollRatio = ratio;
      _isVisible = true;
    });
    widget.controller.jumpTo(ratio * maxExtent);
  }

  String _currentBadgeText() {
    if (widget.labelBuilder != null) {
      return widget.labelBuilder!(_scrollRatio);
    }
    if (widget.totalItems > 0) {
      final currentIdx =
          ((_scrollRatio * (widget.totalItems - 1)).round() + 1)
              .clamp(1, widget.totalItems);
      return '$currentIdx / ${widget.totalItems}';
    }
    return '${(_scrollRatio * 100).round()}%';
  }

  @override
  Widget build(BuildContext context) {
    final accent = AppThemeController.activeTheme.value.primaryColor;
    final cardColor = AppThemeController.effectiveSurface;
    final textColor = AppThemeController.effectiveText;

    return LayoutBuilder(
      builder: (context, constraints) {
        final trackHeight = constraints.maxHeight;
        final usableHeight =
            (trackHeight - _thumbHeight).clamp(1.0, trackHeight);
        final thumbTop = _scrollRatio * usableHeight;

        return Stack(
          children: [
            widget.child,
            if (_isVisible || _isDragging)
              Positioned(
                right: 2,
                top: 0,
                bottom: 0,
                width: 34,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onVerticalDragStart: (details) {
                    _hideTimer?.cancel();
                    setState(() {
                      _isDragging = true;
                      _isVisible = true;
                    });
                    _jumpToDy(details.localPosition.dy, trackHeight);
                  },
                  onVerticalDragUpdate: (details) {
                    _jumpToDy(details.localPosition.dy, trackHeight);
                  },
                  onVerticalDragEnd: (_) {
                    setState(() => _isDragging = false);
                    _scheduleHide();
                  },
                  onTapDown: (details) {
                    _jumpToDy(details.localPosition.dy, trackHeight);
                    _scheduleHide();
                  },
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        right: 2,
                        top: thumbTop,
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 100),
                          width: _isDragging ? _thumbWidth + 4 : _thumbWidth,
                          height: _thumbHeight,
                          decoration: BoxDecoration(
                            color: _isDragging
                                ? accent
                                : accent.withValues(alpha: 0.88),
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: const [
                              BoxShadow(
                                color: Colors.black45,
                                blurRadius: 6,
                                offset: Offset(0, 2),
                              ),
                            ],
                          ),
                          child: const Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.keyboard_arrow_up_rounded,
                                color: Colors.black,
                                size: 17,
                              ),
                              Icon(
                                Icons.keyboard_arrow_down_rounded,
                                color: Colors.black,
                                size: 17,
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (_isDragging)
                        Positioned(
                          right: 42,
                          top: (thumbTop + 6).clamp(
                              8.0, (trackHeight - 42).clamp(8.0, trackHeight)),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              color: cardColor,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: accent, width: 1.5),
                              boxShadow: const [
                                BoxShadow(
                                  color: Colors.black45,
                                  blurRadius: 8,
                                ),
                              ],
                            ),
                            child: Text(
                              _currentBadgeText(),
                              style: TextStyle(
                                color: textColor,
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}