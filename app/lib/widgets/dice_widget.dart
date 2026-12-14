import 'package:flutter/material.dart';

/// Dice face rendered from pips. Solid surfaces only, no glow or gradients.
class DiceWidget extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final face = value == null ? 0 : value!.clamp(1, 6);
    return Semantics(
      button: enabled,
      label: value == null ? 'Dice not rolled' : 'Dice shows $value',
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedOpacity(
              duration: const Duration(milliseconds: 140),
              opacity: enabled ? 1 : 0.55,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(size * 0.2),
                  border: Border.all(
                    color: enabled ? theme.colorScheme.primary : theme.dividerColor,
                    width: enabled ? 2 : 1.2,
                  ),
                ),
                child: busy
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
                    : AnimatedSwitcher(
                        duration: const Duration(milliseconds: 180),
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
                            : CustomPaint(
                                key: ValueKey(face),
                                painter: _DiceFacePainter(
                                  face: face,
                                  color: theme.colorScheme.onSurface,
                                ),
                                size: Size.square(size),
                              ),
                      ),
              ),
            ),
            if (enabled && !busy) ...[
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
