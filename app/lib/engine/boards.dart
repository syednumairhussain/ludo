import 'types.dart';

/// Static board definitions.
///
/// Four players: 52-square ring, 51 ring steps, six-square home column.
/// Six players: dedicated 60-square hexagonal ring, 59 ring steps, six-square
/// home column. The six-player board is its own geometry, not a stretched four
/// player board.
class BoardSpec {
  const BoardSpec({
    required this.mode,
    required this.pathLength,
    required this.ringSteps,
    required this.homeColumnSize,
    required this.home,
    required this.startOffsets,
    required this.safeCells,
    required this.colors,
  });

  final BoardMode mode;
  final int pathLength;
  final int ringSteps;
  final int homeColumnSize;
  final int home;
  final List<int> startOffsets;
  final List<int> safeCells;
  final List<String> colors;
}

const BoardSpec fourPlayerBoard = BoardSpec(
  mode: BoardMode.four,
  pathLength: 52,
  ringSteps: 51,
  homeColumnSize: 6,
  home: 56,
  startOffsets: [0, 13, 26, 39],
  safeCells: [0, 8, 13, 21, 26, 34, 39, 47],
  colors: ['#356AC3', '#C0453B', '#2F855A', '#6B5BA8'],
);

const BoardSpec sixPlayerBoard = BoardSpec(
  mode: BoardMode.six,
  pathLength: 60,
  ringSteps: 59,
  homeColumnSize: 6,
  home: 64,
  startOffsets: [0, 10, 20, 30, 40, 50],
  safeCells: [0, 5, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55],
  colors: ['#356AC3', '#C0453B', '#2F855A', '#6B5BA8', '#C26A2B', '#2C7A7B'],
);

BoardSpec boardSpec(BoardMode mode) => switch (mode) {
      BoardMode.four => fourPlayerBoard,
      BoardMode.six => sixPlayerBoard,
    };

BoardSpec boardSpecFor(int mode) => boardSpec(BoardMode.fromValue(mode));

/// Global ring cell for a position, or null for yard and home column.
int? globalIndex(BoardSpec spec, int seat, int pos) {
  if (pos < 0 || pos >= spec.ringSteps) return null;
  return (spec.startOffsets[seat] + pos) % spec.pathLength;
}

bool isSafeCell(BoardSpec spec, int global) => spec.safeCells.contains(global);

bool isSafePosition(BoardSpec spec, int seat, int pos) {
  final global = globalIndex(spec, seat, pos);
  return global != null && isSafeCell(spec, global);
}
