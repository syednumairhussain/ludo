import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ludo/engine/ai.dart';
import 'package:ludo/engine/boards.dart';
import 'package:ludo/engine/game_engine.dart';
import 'package:ludo/engine/types.dart';

/// Deterministic [Random] so dice are predictable in tests.
class FixedRandom implements Random {
  FixedRandom(this.value);

  final double value;

  @override
  bool nextBool() => value >= 0.5;

  @override
  double nextDouble() => value;

  @override
  int nextInt(int max) => (value * max).floor();
}

/// Returns a value that makes `diceFrom` produce exactly [face] (1..6).
FixedRandom always(int face) => FixedRandom((face - 0.01) / 6);

GameState game(BoardMode mode) => createGame(
      id: 'game-1',
      mode: mode,
      players: [
        for (var i = 0; i < mode.value; i++) PlayerInit(id: 'p$i', name: 'Player $i'),
      ],
    );

void forceTurn(GameState state, int seat, int? dice, GamePhase phase) {
  state.turn = seat;
  state.dice = dice;
  state.phase = phase;
}

void main() {
  group('board geometry', () {
    test('defines independent four and six player boards', () {
      final b4 = boardSpec(BoardMode.four);
      final b6 = boardSpec(BoardMode.six);
      expect(b4.pathLength, 52);
      expect(b4.startOffsets, [0, 13, 26, 39]);
      expect(b4.home, 56);
      expect(b6.pathLength, 60);
      expect(b6.startOffsets, [0, 10, 20, 30, 40, 50]);
      expect(b6.home, 64);
      expect(b6.safeCells.length, 12);
      expect(b6.home, isNot(b4.home));
    });

    test('maps relative positions to different global cells for six players', () {
      final b6 = boardSpec(BoardMode.six);
      expect(globalIndex(b6, 0, 3), 3);
      expect(globalIndex(b6, 1, 3), 13);
      expect(globalIndex(b6, 5, 3), 53);
      expect(globalIndex(b6, 0, 59), isNull);
    });

    test('marks the correct safe cells', () {
      final b4 = boardSpec(BoardMode.four);
      expect(isSafeCell(b4, 8), isTrue);
      expect(isSafeCell(b4, 9), isFalse);
      final b6 = boardSpec(BoardMode.six);
      expect(isSafeCell(b6, 55), isTrue);
      expect(isSafeCell(b6, 56), isFalse);
    });
  });

  group('game creation', () {
    test('creates four-player and six-player games', () {
      expect(game(BoardMode.four).players.length, 4);
      expect(game(BoardMode.six).players.length, 6);
      expect(
        game(BoardMode.four).players.map((p) => p.color).toList(),
        boardSpec(BoardMode.four).colors,
      );
      expect(
        () => createGame(id: 'x', mode: BoardMode.four, players: [
          for (var i = 0; i < 6; i++) PlayerInit(id: 'p$i', name: 'P$i'),
        ]),
        throwsArgumentError,
      );
      expect(
        () => createGame(id: 'x', mode: BoardMode.six, players: [
          for (var i = 0; i < 4; i++) PlayerInit(id: 'p$i', name: 'P$i'),
        ]),
        throwsArgumentError,
      );
    });

    test('rejects duplicate player ids', () {
      expect(
        () => createGame(id: 'x', mode: BoardMode.four, players: const [
          PlayerInit(id: 'a', name: 'A'),
          PlayerInit(id: 'a', name: 'B'),
          PlayerInit(id: 'c', name: 'C'),
          PlayerInit(id: 'd', name: 'D'),
        ]),
        throwsArgumentError,
      );
    });

    test('validates a serialised state', () {
      final state = game(BoardMode.six);
      state.players[2].tokens = [0, 5, 10, -1];
      expect(() => validateState(state), returnsNormally);
      state.players[2].tokens[0] = 99;
      expect(() => validateState(state), throwsStateError);
    });
  });

  group('rolling', () {
    test('only lets the active player roll', () {
      final state = game(BoardMode.four);
      state.turn = 1;
      expect(() => rollDice(state, 'p0', always(6)), throwsA(isA<GameException>()));
    });

    test('will not roll twice', () {
      final state = game(BoardMode.four);
      final first = rollDice(state, 'p0', always(6));
      expect(() => rollDice(first.state, 'p0', always(3)), throwsA(isA<GameException>()));
    });

    test('requires a six to leave the yard', () {
      final result = rollDice(game(BoardMode.four), 'p0', always(4));
      expect(result.state.phase, GamePhase.roll);
      expect(getLegalMoves(result.state), isEmpty);
    });

    test('creates four release moves on a six', () {
      final result = rollDice(game(BoardMode.four), 'p0', always(6));
      expect(result.state.phase, GamePhase.move);
      final moves = getLegalMoves(result.state);
      expect(moves.length, 4);
      expect(moves.every((m) => m.from == -1 && m.to == 0), isTrue);
    });

    test('passes the turn when no move is possible', () {
      final state = game(BoardMode.four);
      state.players[0].tokens = [56, 56, 56, 55];
      final result = rollDice(state, 'p0', always(5));
      expect(result.state.phase, GamePhase.roll);
      expect(result.state.turn, 1);
      expect(result.events.any((e) => e.isRolled && e.autoPass), isTrue);
    });

    test('handles three consecutive sixes', () {
      var state = game(BoardMode.four);
      var result = rollDice(state, 'p0', always(6));
      state = applyMove(result.state, 'p0', 0).state;
      result = rollDice(state, 'p0', always(6));
      state = applyMove(result.state, 'p0', 0).state;
      result = rollDice(state, 'p0', always(6));
      expect(result.state.turn, 1);
      expect(result.state.sixStreak, 0);
      expect(result.events.any((e) => e.isTripleSix), isTrue);
    });

    test('keeps the turn after a six', () {
      final first = rollDice(game(BoardMode.four), 'p0', always(6));
      final second = applyMove(first.state, 'p0', 0);
      expect(second.state.turn, 0);
      expect(second.state.phase, GamePhase.roll);
    });
  });

  group('movement', () {
    test('moves a released token and passes the turn on a non-six', () {
      final state = game(BoardMode.four);
      state.players[0].tokens = [0, -1, -1, -1];
      forceTurn(state, 0, 3, GamePhase.move);
      final result = applyMove(state, 'p0', 0);
      expect(result.state.players[0].tokens[0], 3);
      expect(result.state.turn, 1);
    });

    test('rejects moving the wrong token or without dice', () {
      final state = game(BoardMode.four);
      forceTurn(state, 0, null, GamePhase.roll);
      expect(() => applyMove(state, 'p0', 0), throwsA(isA<GameException>()));

      final state2 = game(BoardMode.four);
      state2.players[0].tokens = [0, -1, -1, -1];
      forceTurn(state2, 0, 3, GamePhase.move);
      expect(
        () => applyMove(state2, 'p0', 3),
        throwsA(isA<GameException>().having((e) => e.code, 'code', 'ILLEGAL_MOVE')),
      );
      expect(
        () => applyMove(state2, 'p0', 9),
        throwsA(isA<GameException>().having((e) => e.code, 'code', 'BAD_TOKEN')),
      );
    });

    test('captures opponents on open squares', () {
      final state = game(BoardMode.four);
      state.players[0].tokens = [3, -1, -1, -1];
      state.players[1].tokens = [44, -1, -1, -1]; // seat 1, pos 44 -> global 5
      forceTurn(state, 0, 2, GamePhase.move);
      final result = applyMove(state, 'p0', 0);
      expect(result.state.players[0].tokens[0], 5);
      expect(result.state.players[1].tokens[0], -1);
      expect(result.state.turn, 0); // capture grants an extra turn
    });

    test('never captures on a safe square', () {
      final state = game(BoardMode.four);
      state.players[0].tokens = [6, -1, -1, -1];
      state.players[1].tokens = [47, -1, -1, -1]; // seat 1, pos 47 -> global 8 (safe)
      forceTurn(state, 0, 2, GamePhase.move);
      final result = applyMove(state, 'p0', 0);
      expect(result.state.players[0].tokens[0], 8);
      expect(result.state.players[1].tokens[0], 47);
    });

    test('requires the exact number to finish', () {
      final state = game(BoardMode.four);
      state.players[0].tokens = [50, 55, -1, -1];
      forceTurn(state, 0, 6, GamePhase.move);
      var moves = getLegalMoves(state);
      expect(moves.firstWhere((m) => m.token == 0).finishes, isTrue);
      expect(moves.where((m) => m.token == 1), isEmpty);

      state.players[0].tokens = [55, -1, -1, -1];
      forceTurn(state, 0, 2, GamePhase.move);
      moves = getLegalMoves(state);
      expect(moves, isEmpty);
    });

    test('does not overshoot the home square', () {
      final state = game(BoardMode.four);
      state.players[0].tokens = [54, 56, 56, 56];
      forceTurn(state, 0, 6, GamePhase.move);
      expect(getLegalMoves(state), isEmpty);
    });

    test('finishes a token and awards the ranking only when all four are home', () {
      final state = game(BoardMode.four);
      state.players[0].tokens = [56, 56, 56, 53];
      forceTurn(state, 0, 3, GamePhase.move);
      final result = applyMove(state, 'p0', 3);
      expect(result.state.players[0].tokens[3], 56);
      expect(result.state.rankings, ['p0']);
      expect(result.state.phase, isNot(GamePhase.finished));
      expect(result.state.turn, 1);
      expect(result.events.any((e) => e.isPlayerFinished), isTrue);
    });

    test('finishes the game and ranks the remaining player', () {
      final state = game(BoardMode.four);
      for (final p in state.players.skip(1)) {
        p.tokens = [56, 56, 56, 56];
      }
      state.rankings = ['p1', 'p2', 'p3'];
      state.players[0].tokens = [56, 56, 56, 53];
      forceTurn(state, 0, 3, GamePhase.move);
      final result = applyMove(state, 'p0', 3);
      expect(result.state.phase, GamePhase.finished);
      expect(result.state.rankings, ['p1', 'p2', 'p3', 'p0']);
      expect(result.state.winnerId, 'p1');
      expect(result.events.any((e) => e.isGameFinished), isTrue);
      expect(() => rollDice(result.state, 'p1', always(1)), throwsA(isA<GameException>()));
    });

    test('runs an independent six-player game to completion', () {
      var state = game(BoardMode.six);
      for (final player in state.players) {
        player.tokens = [64, 64, 64, 61];
      }
      forceTurn(state, 0, 3, GamePhase.move);
      state = applyMove(state, 'p0', 3).state;
      expect(state.rankings, ['p0']);
      expect(state.players[0].finished, 4);
      expect(state.turn, 1);
    });
  });

  group('six-player engine', () {
    test('uses the six-player start offsets and does not capture across arms', () {
      final state = game(BoardMode.six);
      state.players[0].tokens = [15, -1, -1, -1];
      state.players[1].tokens = [44, -1, -1, -1];
      forceTurn(state, 0, 2, GamePhase.move);
      final result = applyMove(state, 'p0', 0);
      expect(result.state.players[0].tokens[0], 17);
      expect(result.state.players[1].tokens[0], 44);

      expect(globalIndex(boardSpec(BoardMode.six), 0, 17), 17);
      expect(globalIndex(boardSpec(BoardMode.six), 1, 17), 27);
      expect(globalIndex(boardSpec(BoardMode.six), 5, 17), 7);
    });

    test('captures multiple opponent tokens on an open cell', () {
      final state = game(BoardMode.six);
      state.players[0].tokens = [48, -1, -1, -1]; // seat 0 pos 49 -> global 49
      state.players[3].tokens = [19, 19, -1, -1]; // seat 3 pos 19 -> global 49
      forceTurn(state, 0, 1, GamePhase.move);
      final result = applyMove(state, 'p0', 0);
      expect(result.state.players[0].tokens[0], 49);
      expect(result.state.players[3].tokens, [-1, -1, -1, -1]);
      expect(result.state.turn, 0); // capture grants an extra turn
    });
  });

  group('AI', () {
    test('prefers a capture over releasing a new token', () {
      final state = game(BoardMode.four);
      state.players[0].tokens = [10, -1, -1, -1];
      state.players[1].tokens = [3, -1, -1, -1]; // global 16
      forceTurn(state, 0, 6, GamePhase.move);
      final move = chooseAiMove(state, Difficulty.hard, FixedRandom(0.5));
      expect(move?.token, 0);
      expect(move?.captures, 1);
    });

    test('prefers finishing a token', () {
      final state = game(BoardMode.four);
      state.players[0].tokens = [54, 20, -1, -1];
      forceTurn(state, 0, 2, GamePhase.move);
      final move = chooseAiMove(state, Difficulty.hard, FixedRandom(0.5));
      expect(move?.token, 0);
      expect(move?.finishes, isTrue);
    });

    test('never returns an illegal move at any difficulty', () {
      for (final difficulty in Difficulty.values) {
        final state = game(BoardMode.six);
        state.players[0].tokens = [0, 7, 20, -1];
        forceTurn(state, 0, 4, GamePhase.move);
        final legal = getLegalMoves(state);
        for (var i = 0; i < 100; i++) {
          final move = chooseAiMove(state, difficulty, Random(i));
          expect(move, isNotNull);
          expect(legal.any((m) => m.token == move!.token), isTrue);
        }
      }
    });

    test('completes a four-player AI game', () {
      var state = game(BoardMode.four);
      for (final player in state.players) {
        player.isAI = true;
        player.difficulty = Difficulty.medium;
      }
      final rng = Random(7);
      var guard = 0;
      while (state.phase != GamePhase.finished && guard++ < 50000) {
        state = rollDice(state, state.players[state.turn].id, rng).state;
        if (state.phase == GamePhase.move) {
          final move = chooseAiMove(state, Difficulty.easy, rng);
          expect(move, isNotNull);
          if (move == null) break;
          state = applyMove(state, state.players[state.turn].id, move.token).state;
        }
        validateState(state);
      }
      expect(state.phase, GamePhase.finished);
      expect(state.rankings.length, 4);
    });
  });
}
