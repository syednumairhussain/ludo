import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Dice face rendered from pips, with a short shuffle animation whenever the
/// value changes. Solid surfaces only, no glow or gradients.
class DiceWidget extends StatefulWidget {
  const DiceWidget({
    super.key,
    required this.value,
    this.size = 64,
    this.onTap,
    this.enabled = false,
    this.busy = false,
  });

  final int? value;
  final double size;
  final VoidCallback? onTap;
  final bool enabled;
  final bool busy;

  @override
  State<DiceWidget> createState() => _DiceWidgetState();
}

class _DiceWidgetState extends State<DiceWidget> with SingleTickerProviderStateMixin {
  late final AnimationController _roll = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void didUpdateWidget(covariant DiceWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value && widget.value != null) {
      _roll.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _roll.dispose();
    super.dispose();
  }

  int get _face {
    if (_roll.isAnimating) {
      final step = (_roll.value * 24).floor();
      return 1 + (step * 5 + 3) % 6;
    }
    return widget.value == null ? 0 : widget.value!.clamp(1, 6);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = widget.size;
    final enabled = widget.enabled;
    return Semantics(
      button: enabled,
      label: widget.value == null ? 'Dice not rolled' : 'Dice shows ${widget.value}',
      child: GestureDetector(
        onTap: enabled ? widget.onTap : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedOpacity(
              duration: const Duration(milliseconds: 140),
              opacity: enabled ? 1 : 0.55,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(size * 0.2),
                  border: Border.all(
                    color: enabled ? theme.colorScheme.primary : theme.dividerColor,
                    width: enabled ? 2 : 1.2,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(theme.brightness == Brightness.dark ? 0.35 : 0.12),
                      blurRadius: size * 0.14,
                      offset: Offset(0, size * 0.05),
                    ),
                  ],
                ),
                child: widget.busy
                    ? Center(
                        child: SizedBox(
                          width: size * 0.42,
                          height: size * 0.42,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.4,
                            color: theme.colorScheme.primary,
                          ),
                        ),
                      )
                    : AnimatedBuilder(
                        animation: _roll,
                        builder: (context, _) {
                          final face = _face;
                          return AnimatedSwitcher(
                            duration: const Duration(milliseconds: 120),
                            transitionBuilder: (child, animation) => ScaleTransition(
                              scale: animation,
                              child: FadeTransition(opacity: animation, child: child),
                            ),
                            child: face == 0
                                ? Icon(
                                    Icons.casino_outlined,
                                    key: const ValueKey('empty'),
                                    size: size * 0.46,
                                    color: theme.colorScheme.onSurface.withOpacity(0.4),
                                  )
                                : Transform.rotate(
                                    key: ValueKey(face),
                                    angle: _roll.isAnimating ? math.sin(_roll.value * math.pi * 4) * 0.12 : 0,
                                    child: CustomPaint(
                                      painter: _DiceFacePainter(
                                        face: face,
                                        color: theme.colorScheme.onSurface,
                                      ),
                                      size: Size.square(size),
                                    ),
                                  ),
                          );
                        },
                      ),
              ),
            ),
            if (enabled && !widget.busy) ...[
              const SizedBox(height: 8),
              Text(
                'Tap to roll',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DiceFacePainter extends CustomPainter {
  const _DiceFacePainter({required this.face, required this.color});

  final int face;
  final Color color;

  static const List<List<int>> _pipMap = [
    [4],
    [0, 8],
    [0, 4, 8],
    [0, 2, 6, 8],
    [0, 2, 4, 6, 8],
    [0, 2, 3, 5, 6, 8],
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final pips = _pipMap[(face - 1).clamp(0, 5)];
    final radius = size.width * 0.075;
    final step = size.width / 4;
    final paint = Paint()..color = color;
    for (final slot in pips) {
      final column = slot % 3;
      final row = slot ~/ 3;
      final center = Offset(step + column * step, step + row * step);
      canvas.drawCircle(center, radius, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DiceFacePainter oldDelegate) =>
      oldDelegate.face != face || oldDelegate.color != color;
}
