import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme.dart';
import '../engine/boards.dart';
import '../engine/types.dart';
import 'board_geometry.dart';

/// The playable board. Board squares are painted; tokens are widgets so they
/// can animate, carry labels and accept taps when they are movable.
class LudoBoard extends StatelessWidget {
  const LudoBoard({
    super.key,
    required this.mode,
    required this.players,
    required this.currentSeat,
    required this.movableTokens,
    this.onTokenTap,
    this.mySeat,
    this.showHints = true,
  });

  final BoardMode mode;
  final List<Player> players;
  final int currentSeat;
  final Set<int> movableTokens;
  final ValueChanged<int>? onTokenTap;
  final int? mySeat;
  final bool showHints;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final geometry = BoardGeometry(mode);
    final colors = _BoardColors(
      surface: theme.colorScheme.surface,
      background: theme.scaffoldBackgroundColor,
      border: theme.dividerColor,
      muted: theme.colorScheme.onSurface.withOpacity(0.42),
      dark: theme.brightness == Brightness.dark,
      accent: theme.colorScheme.primary,
    );

    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final side = math.min(constraints.maxWidth, constraints.maxHeight);
          return SizedBox(
            width: side,
            height: side,
            child: Stack(
              children: [
                Positioned.fill(
                  child: CustomPaint(painter: _BoardPainter(geometry, colors)),
                ),
                ..._tokenWidgets(context, geometry, colors, side),
              ],
            ),
          );
        },
      ),
    );
  }

  List<Widget> _tokenWidgets(
    BuildContext context,
    BoardGeometry geometry,
    _BoardColors colors,
    double side,
  ) {
    final widgets = <Widget>[];
    final diameter = side * geometry.tokenDiameter;
    final occupied = <String, int>{};

    for (final player in players) {
      var finishedSeen = 0;
      for (var token = 0; token < player.tokens.length; token++) {
        final pos = player.tokens[token];
        var finishedSlot = 0;
        if (pos == geometry.spec.home) {
          finishedSlot = finishedSeen;
          finishedSeen += 1;
        }
        final center = geometry.tokenCenter(
          seat: player.seat,
          pos: pos,
          finishedSlot: finishedSlot,
          token: token,
        );
        if (center == null) continue;

        final key = pos == -1
            ? 'yard:${player.seat}:$token'
            : pos >= geometry.spec.home
                ? 'home:${player.seat}:$finishedSlot'
                : pos >= geometry.spec.ringSteps
                    ? 'homecol:${player.seat}:$pos'
                    : 'ring:${globalIndex(geometry.spec, player.seat, pos)}';
        final index = occupied[key] ?? 0;
        occupied[key] = index + 1;

        var jitter = Offset.zero;
        if (index > 0 && pos != -1) {
          final angle = (index - 1) * (math.pi * 2 / 4);
          final radius = geometry.tokenDiameter * 0.46;
          jitter = Offset(math.cos(angle), math.sin(angle)) * radius;
        }

        final position = center + jitter;
        final isMine = mySeat == null || player.seat == mySeat;
        final movable = showHints && isMine && movableTokens.contains(token) && player.seat == currentSeat;

        widgets.add(
          AnimatedPositioned(
            key: ValueKey('token:${player.seat}:$token'),
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            left: position.dx * side - diameter / 2,
            top: position.dy * side - diameter / 2,
            width: diameter,
            height: diameter,
            child: _Token(
              color: AppColors.parseHex(player.color),
              label: '${token + 1}',
              diameter: diameter,
              movable: movable,
              dimmed: !player.connected,
              onTap: movable && onTokenTap != null
                  ? () {
                      onTokenTap!(token);
                    }
                  : null,
            ),
          ),
        );
      }
    }
    return widgets;
  }
}

class _Token extends StatelessWidget {
  const _Token({
    required this.color,
    required this.label,
    required this.diameter,
    required this.movable,
    required this.dimmed,
    this.onTap,
  });

  final Color color;
  final String label;
  final double diameter;
  final bool movable;
  final bool dimmed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final token = Container(
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: movable ? Colors.white : Colors.white.withOpacity(0.85),
          width: movable ? 2.4 : 1.4,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.24),
            blurRadius: diameter * 0.18,
            offset: Offset(0, diameter * 0.08),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned(
            top: diameter * 0.14,
            left: diameter * 0.18,
            child: Container(
              width: diameter * 0.2,
              height: diameter * 0.2,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.42),
                shape: BoxShape.circle,
              ),
            ),
          ),
          Text(
            label,
            style: TextStyle(
              color: Colors.white,
              fontSize: diameter * 0.44,
              fontWeight: FontWeight.w700,
              height: 1,
            ),
          ),
        ],
      ),
    );

    return Opacity(
      opacity: dimmed ? 0.75 : 1,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Transform.scale(
          scale: movable ? 1.08 : 1,
          child: movable
              ? Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  padding: EdgeInsets.all(diameter * 0.06),
                  child: token,
                )
              : token,
        ),
      ),
    );
  }
}

class _BoardColors {
  const _BoardColors({
    required this.surface,
    required this.background,
    required this.border,
    required this.muted,
    required this.dark,
    required this.accent,
  });

  final Color surface;
  final Color background;
  final Color border;
  final Color muted;
  final bool dark;
  final Color accent;

  Color get safeTint => accent.withOpacity(dark ? 0.32 : 0.18);
  Color get homeTint => dark ? surface.withOpacity(0.35) : background;
  Color get cellBorder => muted.withOpacity(dark ? 0.5 : 0.32);
}

class _BoardPainter extends CustomPainter {
  _BoardPainter(this.geometry, this.colors);

  final BoardGeometry geometry;
  final _BoardColors colors;

  static const List<Color> seatColors = AppColors.seats;

  @override
  void paint(Canvas canvas, Size size) {
    final side = math.min(size.width, size.height);
    canvas.save();
    canvas.translate((size.width - side) / 2, (size.height - side) / 2);
    canvas.clipRect(Rect.fromLTWH(0, 0, side, side));
    if (geometry.isHex) {
      _paintHex(canvas, side);
    } else {
      _paintGrid(canvas, side);
    }
    canvas.restore();
  }

  // ---------------------------------------------------------------- 4 player

  void _paintGrid(Canvas canvas, double side) {
    final cell = side / 15;
    final spec = geometry.spec;
    final startSeats = <int, int>{0: 0, 13: 1, 26: 2, 39: 3};

    final bg = Paint()..color = colors.background;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, side, side), const Radius.circular(14)),
      bg,
    );

    // Yards.
    for (var seat = 0; seat < 4; seat++) {
      final base = geometry.yardBase(seat);
      final rect = Rect.fromCenter(
        center: Offset(base.dx * side, base.dy * side),
        width: cell * 6.2,
        height: cell * 6.2,
      );
      final color = seatColors[seat];
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(14)),
        Paint()..color = color,
      );
      final inner = rect.deflate(cell * 0.75);
      canvas.drawRRect(
        RRect.fromRectAndRadius(inner, const Radius.circular(10)),
        Paint()..color = colors.surface,
      );
      for (var token = 0; token < 4; token++) {
        final slot = geometry.yardSlot(seat, token);
        canvas.drawCircle(
          Offset(slot.dx * side, slot.dy * side),
          cell * 0.34,
          Paint()
            ..color = color.withOpacity(0.18)
            ..style = PaintingStyle.fill,
        );
        canvas.drawCircle(
          Offset(slot.dx * side, slot.dy * side),
          cell * 0.34,
          Paint()
            ..color = color.withOpacity(0.45)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.2,
        );
      }
    }

    // Home columns.
    for (var seat = 0; seat < 4; seat++) {
      final color = seatColors[seat];
      for (var index = 0; index < 5; index++) {
        final center = geometry.homeCellCenter(seat, index);
        final rect = Rect.fromCenter(
          center: Offset(center.dx * side, center.dy * side),
          width: cell * 0.94,
          height: cell * 0.94,
        );
        canvas.drawRect(rect, Paint()..color = color);
      }
    }

    // Ring track.
    for (var global = 0; global < BoardGeometry.fourRingCells.length; global++) {
      final cellPos = BoardGeometry.fourRingCells[global];
      final rect = Rect.fromLTWH(
        cellPos.dx * cell + cell * 0.05,
        cellPos.dy * cell + cell * 0.05,
        cell * 0.9,
        cell * 0.9,
      );
      final startSeat = startSeats[global];
      final safe = isSafeCell(spec, global);
      final fill = startSeat != null
          ? seatColors[startSeat]
          : safe
              ? colors.safeTint
              : colors.surface;
      canvas.drawRect(rect, Paint()..color = fill);
      canvas.drawRect(
        rect,
        Paint()
          ..color = colors.cellBorder
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      if (safe && startSeat == null) {
        _paintStar(canvas, rect.center, cell * 0.24,
            colors.dark ? colors.muted : colors.muted.withOpacity(0.75));
      }
    }

    // Centre home: four coloured triangles.
    final centerStart = cell * 6;
    final centerSize = cell * 3;
    final centerRect = Rect.fromLTWH(centerStart, centerStart, centerSize, centerSize);
    final center = centerRect.center;
    final corners = [
      centerRect.topLeft,
      centerRect.topRight,
      centerRect.bottomRight,
      centerRect.bottomLeft,
    ];
    for (var seat = 0; seat < 4; seat++) {
      final path = Path()
        ..moveTo(center.dx, center.dy)
        ..lineTo(corners[seat].dx, corners[seat].dy)
        ..lineTo(corners[(seat + 1) % 4].dx, corners[(seat + 1) % 4].dy)
        ..close();
      canvas.drawPath(path, Paint()..color = seatColors[seat]);
      canvas.drawPath(
        path,
        Paint()
          ..color = colors.background.withOpacity(0.35)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
    canvas.drawCircle(center, cell * 0.28, Paint()..color = colors.surface);
    canvas.drawCircle(
      center,
      cell * 0.28,
      Paint()
        ..color = colors.border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
  }

  // ---------------------------------------------------------------- 6 player

  void _paintHex(Canvas canvas, double side) {
    final spec = geometry.spec;
    Offset px(Offset o) => Offset(o.dx * side, o.dy * side);

    final outline = Path();
    for (var i = 0; i < 6; i++) {
      final vertex = px(geometry.hexVertex(i));
      if (i == 0) {
        outline.moveTo(vertex.dx, vertex.dy);
      } else {
        outline.lineTo(vertex.dx, vertex.dy);
      }
    }
    outline.close();
    canvas.drawPath(outline, Paint()..color = colors.surface);
    canvas.drawPath(
      outline,
      Paint()
        ..color = colors.border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );

    // Yards.
    for (var seat = 0; seat < 6; seat++) {
      final base = px(geometry.yardBase(seat));
      final angle = geometry.hexSideAngle(seat);
      final rect = Rect.fromCenter(center: base, width: side * 0.135, height: side * 0.135);
      canvas.save();
      canvas.translate(base.dx, base.dy);
      canvas.rotate(angle);
      canvas.translate(-base.dx, -base.dy);
      final color = seatColors[seat];
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(side * 0.018)),
        Paint()..color = color,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect.deflate(side * 0.012), Radius.circular(side * 0.014)),
        Paint()..color = colors.surface,
      );
      canvas.restore();

      for (var token = 0; token < 4; token++) {
        final slot = px(geometry.yardSlot(seat, token));
        canvas.drawCircle(slot, side * 0.014, Paint()..color = seatColors[seat].withOpacity(0.2));
        canvas.drawCircle(
          slot,
          side * 0.014,
          Paint()
            ..color = seatColors[seat].withOpacity(0.5)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1,
        );
      }
    }

    // Home spokes.
    for (var seat = 0; seat < 6; seat++) {
      final angle = geometry.hexVertexAngle(seat);
      for (var index = 0; index < 5; index++) {
        final center = px(geometry.homeCellCenter(seat, index));
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.rotate(angle);
        final rect = Rect.fromCenter(
          center: Offset.zero,
          width: side * 0.034,
          height: side * 0.034,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(side * 0.008)),
          Paint()..color = seatColors[seat],
        );
        canvas.restore();
      }
    }

    // Centre home: one wedge per seat.
    final center = Offset(side / 2, side / 2);
    final inner = side * 0.115;
    for (var seat = 0; seat < 6; seat++) {
      final from = Offset(
        center.dx + inner * math.cos(geometry.hexVertexAngle(seat)),
        center.dy + inner * math.sin(geometry.hexVertexAngle(seat)),
      );
      final to = Offset(
        center.dx + inner * math.cos(geometry.hexVertexAngle(seat + 1)),
        center.dy + inner * math.sin(geometry.hexVertexAngle(seat + 1)),
      );
      final path = Path()
        ..moveTo(center.dx, center.dy)
        ..lineTo(from.dx, from.dy)
        ..lineTo(to.dx, to.dy)
        ..close();
      canvas.drawPath(path, Paint()..color = seatColors[seat].withOpacity(0.9));
    }
    canvas.drawCircle(center, side * 0.024, Paint()..color = colors.surface);
    canvas.drawCircle(
      center,
      side * 0.024,
      Paint()
        ..color = colors.border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );

    // Ring squares.
    for (var global = 0; global < 60; global++) {
      final center = px(geometry.ringCenter(global));
      final seatStart = geometry.spec.startOffsets.indexOf(global);
      final safe = isSafeCell(spec, global);
      final fill = seatStart >= 0
          ? seatColors[seatStart]
          : safe
              ? colors.safeTint
              : colors.surface;
      final rect = Rect.fromCenter(
        center: center,
        width: side * geometry.squareSize,
        height: side * geometry.squareSize,
      );
      final rrect = RRect.fromRectAndRadius(rect, Radius.circular(side * 0.009));
      canvas.drawRRect(rrect, Paint()..color = fill);
      canvas.drawRRect(
        rrect,
        Paint()
          ..color = colors.cellBorder
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      if (safe && seatStart < 0) {
        _paintStar(canvas, center, side * 0.009, colors.muted);
      }
    }
  }

  void _paintStar(Canvas canvas, Offset center, double radius, Color color) {
    final path = Path();
    const points = 5;
    for (var i = 0; i < points * 2; i++) {
      final r = i.isEven ? radius : radius * 0.44;
      final angle = -math.pi / 2 + i * math.pi / points;
      final point = Offset(center.dx + r * math.cos(angle), center.dy + r * math.sin(angle));
      if (i == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _BoardPainter oldDelegate) =>
      oldDelegate.geometry.mode != geometry.mode ||
      oldDelegate.colors.dark != colors.dark ||
      oldDelegate.colors.surface != colors.surface ||
      oldDelegate.colors.border != colors.border;
}
