import 'dart:math';

import 'boards.dart';
import 'game_engine.dart';
import 'types.dart';

class _Evaluated {
  const _Evaluated(this.move, this.score, this.signature);
  final LegalMove move;
  final double score;
  final String signature;
}

/// Rule-based AI.
///
/// The AI only inspects the same public state a human sees, only chooses from
/// the legal move list and never influences the dice. Difficulty changes the
/// evaluation depth and the amount of noise, never which moves are allowed.
LegalMove? chooseAiMove(GameState state, Difficulty difficulty, [Random? random]) {
  final rng = random ?? Random();
  final moves = getLegalMoves(state);
  if (moves.isEmpty) return null;
  final seat = state.turn;

  final evaluated = moves
      .map((move) => _Evaluated(
            move,
            _scoreMove(state, move, seat, difficulty, rng),
            _moveSignature(state, move, seat),
          ))
      .toList();

  // Collapse identical board outcomes (four tokens in the yard, for example).
  final best = <String, _Evaluated>{};
  for (final item in evaluated) {
    final existing = best[item.signature];
    if (existing == null || item.score > existing.score) best[item.signature] = item;
  }
  final candidates = best.values.toList();

  if (difficulty == Difficulty.easy && rng.nextDouble() < 0.35) {
    return candidates[rng.nextInt(candidates.length)].move;
  }

  candidates.sort((a, b) => b.score.compareTo(a.score));
  return candidates.first.move;
}

String _moveSignature(GameState state, LegalMove move, int seat) {
  final tokens = List<int>.from(state.players[seat].tokens);
  tokens[move.token] = move.to;
  tokens.sort();
  return tokens.join(',');
}

double _scoreMove(GameState state, LegalMove move, int seat, Difficulty difficulty, Random rng) {
  final spec = boardSpec(state.mode);
  final player = state.players[seat];
  final tokensOnTrack = player.tokens.where((t) => t >= 0 && t < spec.home).length;
  final progress = move.from < 0 ? 0 : move.to - move.from;

  var score = 0.0;
  score += move.captures * (difficulty == Difficulty.easy ? 45 : difficulty == Difficulty.medium ? 85 : 110);
  if (move.captures > 0) score += 15;
  if (move.finishes) {
    score += difficulty == Difficulty.easy ? 70 : difficulty == Difficulty.medium ? 130 : 170;
  }
  if (move.entersHomeColumn) score += 30;
  if (move.from == -1) score += tokensOnTrack <= 1 ? 55 : 30;
  if (move.toSafe) score += difficulty == Difficulty.easy ? 4 : 18;
  score += progress * (difficulty == Difficulty.easy ? 2 : 4);
  score += move.to * 0.6;

  if (difficulty == Difficulty.easy) {
    return score + rng.nextDouble() * 35;
  }

  final dangerBefore = move.from >= 0 ? _countThreats(state, seat, move.from) : 0;
  final dangerAfter = _countThreats(state, seat, move.to);
  final riskChange = dangerBefore - dangerAfter;

  if (difficulty == Difficulty.medium) {
    score += riskChange * 12 - dangerAfter * 10;
    score += (rng.nextDouble() - 0.5) * 12;
    return score;
  }

  score += riskChange * 26;
  score -= dangerAfter * (dangerAfter >= 2 ? 55 : 30);
  if (move.toSafe) score += 12;
  if (move.from == -1 && tokensOnTrack >= 2) score -= 15;
  if (move.captures > 0) score += _capturedProgress(state, seat, move.to) * 1.5;
  if (move.to == 0 && player.tokens.contains(-1)) score -= 3;
  return score + (rng.nextDouble() - 0.5) * 3;
}

int _countThreats(GameState state, int seat, int pos) {
  final spec = boardSpec(state.mode);
  if (pos < 0 || pos >= spec.ringSteps) return 0;
  final target = globalIndex(spec, seat, pos);
  if (target == null) return 0;
  if (isSafeCell(spec, target)) return 0;

  var threats = 0;
  for (final other in state.players) {
    if (other.seat == seat) continue;
    for (final oppPos in other.tokens) {
      if (oppPos < 0 || oppPos >= spec.ringSteps) continue;
      final oppGlobal = globalIndex(spec, other.seat, oppPos);
      if (oppGlobal == null) continue;
      final distance = (target - oppGlobal + spec.pathLength) % spec.pathLength;
      if (distance >= 1 && distance <= 6 && oppPos + distance < spec.ringSteps) {
        threats += 1;
      }
    }
  }
  return threats;
}

int _capturedProgress(GameState state, int seat, int to) {
  final spec = boardSpec(state.mode);
  if (to < 0 || to >= spec.ringSteps) return 0;
  final target = globalIndex(spec, seat, to);
  if (target == null) return 0;
  var progress = 0;
  for (final other in state.players) {
    if (other.seat == seat) continue;
    for (final pos in other.tokens) {
      if (pos <= 0 || pos >= spec.ringSteps) continue;
      if (globalIndex(spec, other.seat, pos) == target) progress += pos;
    }
  }
  return progress;
}
