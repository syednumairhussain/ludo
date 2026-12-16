import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../engine/boards.dart';
import '../engine/types.dart';

/// Normalised board geometry (0..1 on both axes).
///
/// The four-player board uses the classic 15x15 grid. The six-player board has
/// its own hexagonal track; it is not a stretched four-player board.
class BoardGeometry {
  BoardGeometry(this.mode);

  final BoardMode mode;
  bool get isHex => mode == BoardMode.six;
  BoardSpec get spec => boardSpec(mode);

  /// Classic ring in (x, y) cell coordinates, indexed by the engine's global
  /// ring index.
  static const List<Offset> fourRingCells = <Offset>[
    Offset(1, 6), Offset(2, 6), Offset(3, 6), Offset(4, 6), Offset(5, 6),
    Offset(6, 5), Offset(6, 4), Offset(6, 3), Offset(6, 2), Offset(6, 1), Offset(6, 0),
    Offset(7, 0),
    Offset(8, 0), Offset(8, 1), Offset(8, 2), Offset(8, 3), Offset(8, 4), Offset(8, 5),
    Offset(9, 6), Offset(10, 6), Offset(11, 6), Offset(12, 6), Offset(13, 6), Offset(14, 6),
    Offset(14, 7),
    Offset(14, 8), Offset(13, 8), Offset(12, 8), Offset(11, 8), Offset(10, 8), Offset(9, 8),
    Offset(8, 9), Offset(8, 10), Offset(8, 11), Offset(8, 12), Offset(8, 13), Offset(8, 14),
    Offset(7, 14),
    Offset(6, 14), Offset(6, 13), Offset(6, 12), Offset(6, 11), Offset(6, 10), Offset(6, 9),
    Offset(5, 8), Offset(4, 8), Offset(3, 8), Offset(2, 8), Offset(1, 8), Offset(0, 8),
    Offset(0, 7),
    Offset(0, 6),
  ];

  static const List<List<Offset>> fourHomeCells = <List<Offset>>[
    [Offset(1, 7), Offset(2, 7), Offset(3, 7), Offset(4, 7), Offset(5, 7)],
    [Offset(7, 1), Offset(7, 2), Offset(7, 3), Offset(7, 4), Offset(7, 5)],
    [Offset(13, 7), Offset(12, 7), Offset(11, 7), Offset(10, 7), Offset(9, 7)],
    [Offset(7, 13), Offset(7, 12), Offset(7, 11), Offset(7, 10), Offset(7, 9)],
  ];

  static const List<Offset> fourYards = <Offset>[
    Offset(1.8, 1.8),
    Offset(10.7, 1.8),
    Offset(10.7, 10.7),
    Offset(1.8, 10.7),
  ];

  static const List<Offset> fourHomeAnchors = <Offset>[
    Offset(6.62, 7.5),
    Offset(7.5, 6.62),
    Offset(8.38, 7.5),
    Offset(7.5, 8.38),
  ];

  static const List<double> fourYardSpread = <double>[0, 1.55];

  // Hex geometry (normalised to a unit square).
  static const double hexRadius = 0.435;
  static const double hexYardRadius = 0.225;
  static const double hexHomeRadius = 0.40;
  static const double hexHomeSpacing = 0.042;
  static const double hexCenterRadius = 0.135;

  static const List<int> hexStartOffsets = <int>[0, 10, 20, 30, 40, 50];

  double get cellSize => isHex ? 0.042 : 1 / 15;

  Offset get boardCenter => const Offset(0.5, 0.5);

  /// Angle of hexagonal vertex [index] (0 = top, clockwise).
  double hexVertexAngle(int index) => (-90 + 60 * index) * math.pi / 180;

  /// Angle of the midpoint of hexagonal side [index].
  double hexSideAngle(int index) => (-60 + 60 * index) * math.pi / 180;

  Offset _unit(double angle, double radius) =>
      Offset(0.5 + radius * math.cos(angle), 0.5 + radius * math.sin(angle));

  Offset hexVertex(int index) => _unit(hexVertexAngle(index), hexRadius);

  Offset ringCenter(int global) {
    if (!isHex) {
      final cell = fourRingCells[global % fourRingCells.length];
      return Offset((cell.dx + 0.5) / 15, (cell.dy + 0.5) / 15);
    }
    final side = (global % 60) ~/ 10;
    final step = global % 10;
    final from = hexVertex(side);
    final to = hexVertex(side + 1);
    final t = (step + 0.5) / 10;
    return Offset.lerp(from, to, t)!;
  }

  /// Visual direction of the track at a ring cell, used to rotate cell marks.
  double ringAngle(int global) {
    if (!isHex) return 0;
    final side = (global % 60) ~/ 10;
    final from = hexVertex(side);
    final to = hexVertex(side + 1);
    return math.atan2(to.dy - from.dy, to.dx - from.dx);
  }

  Offset homeCellCenter(int seat, int index) {
    if (!isHex) {
      final cells = fourHomeCells[seat % 4];
      final cell = cells[index.clamp(0, cells.length - 1)];
      return Offset((cell.dx + 0.5) / 15, (cell.dy + 0.5) / 15);
    }
    final angle = hexVertexAngle(seat);
    return _unit(angle, hexHomeRadius - index * hexHomeSpacing);
  }

  Offset homeSlot(int seat, int slot) {
    final index = seat % (isHex ? 6 : 4);
    if (!isHex) {
      final anchor = fourHomeAnchors[index];
      final dx = (slot % 2 == 0 ? -1 : 1) * 0.22;
      final dy = (slot < 2 ? -1 : 1) * 0.22;
      return Offset((anchor.dx + dx) / 15, (anchor.dy + dy) / 15);
    }
    final baseAngle = hexVertexAngle(index);
    final tangent = baseAngle + math.pi / 2;
    final dx = (slot % 2 == 0 ? -1 : 1) * 0.032;
    final dy = (slot < 2 ? -1 : 1) * 0.032;
    final base = _unit(baseAngle, hexCenterRadius);
    return base + Offset(math.cos(tangent) * dx - math.sin(tangent) * dy,
        math.sin(tangent) * dx + math.cos(tangent) * dy);
  }

  Offset yardSlot(int seat, int token) {
    if (!isHex) {
      final yard = fourYards[seat % 4];
      final dx = (token % 2 == 0 ? -1 : 1) * 0.9;
      final dy = (token < 2 ? -1 : 1) * 0.9;
      return Offset((yard.dx + dx) / 15, (yard.dy + dy) / 15);
    }
    final index = seat % 6;
    final angle = hexSideAngle(index);
    final radial = Offset(math.cos(angle), math.sin(angle));
    final tangent = Offset(-math.sin(angle), math.cos(angle));
    final dx = (token % 2 == 0 ? -1 : 1) * 0.05;
    final dy = (token < 2 ? -1 : 1) * 0.05;
    final base = _unit(angle, hexYardRadius);
    return base + radial * dy + tangent * dx;
  }

  Offset yardBase(int seat) {
    if (!isHex) {
      final yard = fourYards[seat % 4];
      return Offset(yard.dx / 15, yard.dy / 15);
    }
    return _unit(hexSideAngle(seat % 6), hexYardRadius);
  }

  /// Normalised centre of a token, or null when the token has no board square.
  Offset? tokenCenter({
    required int seat,
    required int pos,
    required int finishedSlot,
    int token = 0,
  }) {
    final s = spec;
    if (pos == -1) return yardSlot(seat, token);
    if (pos < s.ringSteps) {
      final global = globalIndex(s, seat, pos);
      if (global == null) return null;
      return ringCenter(global);
    }
    if (pos < s.home) return homeCellCenter(seat, pos - s.ringSteps);
    return homeSlot(seat, finishedSlot);
  }

  /// Normalised diameter of a token relative to the board side.
  double get tokenDiameter => isHex ? 0.039 : 0.056;

  /// Normalised diameter of a board square.
  double get squareSize => isHex ? 0.038 : 0.052;
}
