import 'dart:math';

import 'boards.dart';
import 'types.dart';

class PlayerInit {
  const PlayerInit({required this.id, required this.name, this.isAI = false, this.difficulty = Difficulty.medium});
  final String id;
  final String name;
  final bool isAI;
  final Difficulty difficulty;
}

GameState createGame({
  required String id,
  required BoardMode mode,
  required List<PlayerInit> players,
  RuleSet rules = defaultRules,
  String? now,
}) {
  final spec = boardSpec(mode);
  // The 4-player board also seats a head-to-head 2-player match; the
  // hexagonal board is always played with all six seats.
  final allowed = mode == BoardMode.four ? [2, 4] : [mode.value];
  if (!allowed.contains(players.length)) {
    throw ArgumentError('Mode ${mode.value} requires ${allowed.join(' or ')} players');
  }
  final ids = players.map((p) => p.id).toSet();
  if (ids.length != players.length) throw ArgumentError('Player ids must be unique');
  final timestamp = now ?? DateTime.now().toIso8601String();
  return GameState(
    id: id,
    mode: mode,
    rules: rules,
    players: List.generate(players.length, (seat) {
      final input = players[seat];
      return Player(
        id: input.id,
        name: input.name,
        seat: seat,
        color: spec.colors[seat],
        isAI: input.isAI,
        difficulty: input.difficulty,
        tokens: List<int>.filled(BoardMode.four.tokensPerPlayer, -1),
      );
    }),
    turn: 0,
    phase: GamePhase.roll,
    dice: null,
    sixStreak: 0,
    rankings: [],
    seq: 0,
    winnerId: null,
    createdAt: timestamp,
    updatedAt: timestamp,
  );
}

int homeFor(BoardMode mode) => boardSpec(mode).home;

int finishedCount(Player player, BoardMode mode) {
  final home = homeFor(mode);
  return player.tokens.where((t) => t == home).length;
}

void _syncFinished(GameState state) {
  final home = homeFor(state.mode);
  for (final player in state.players) {
    player.finished = player.tokens.where((t) => t == home).length;
  }
}

void _touch(GameState state) {
  state.seq += 1;
  state.updatedAt = DateTime.now().toIso8601String();
}

bool isFinishedSeat(GameState state, int seat) =>
    finishedCount(state.players[seat], state.mode) == BoardMode.four.tokensPerPlayer;

int _nextActiveSeat(GameState state, int from) {
  final count = state.players.length;
  for (var i = 1; i <= count; i++) {
    final seat = (from + i) % count;
    if (!isFinishedSeat(state, seat)) return seat;
  }
  return from;
}

Player _assertTurn(GameState state, String playerId) {
  if (state.phase == GamePhase.finished) {
    throw GameException('GAME_OVER', 'The game has already finished');
  }
  final player = state.players[state.turn];
  if (player.id != playerId) throw GameException('NOT_YOUR_TURN', 'It is not your turn');
  return player;
}

int diceFrom(Random rng) {
  final value = 1 + (rng.nextDouble() * 6).floor();
  return value.clamp(1, 6);
}

List<LegalMove> getLegalMoves(GameState state) {
  if (state.phase != GamePhase.move || state.dice == null) return [];
  return legalMovesFor(state, state.turn, state.dice!);
}

List<LegalMove> legalMovesFor(GameState state, int seat, int dice) {
  final spec = boardSpec(state.mode);
  final player = state.players[seat];
  final home = spec.home;
  final moves = <LegalMove>[];

  for (var token = 0; token < player.tokens.length; token++) {
    final from = player.tokens[token];
    if (from == home) continue;

    int to;
    if (from == -1) {
      if (state.rules.requireSixToEnter && dice != 6) continue;
      to = 0;
    } else {
      to = from + dice;
      if (to > home) continue;
    }

    if (!_canOccupy(state, spec, seat, token, to)) continue;

    final captures = from == -1 ? 0 : _countCaptures(state, spec, seat, to);
    final global = globalIndex(spec, seat, to);
    moves.add(LegalMove(
      token: token,
      from: from,
      to: to,
      captures: captures,
      finishes: to == home,
      entersHomeColumn: to >= spec.ringSteps && to < home,
      toSafe: to >= spec.ringSteps || (global != null && isSafeCell(spec, global)),
    ));
  }
  return moves;
}

bool _canOccupy(GameState state, BoardSpec spec, int seat, int movingToken, int to) {
  if (to == spec.home) return true;
  final player = state.players[seat];
  final targetGlobal = to < spec.ringSteps ? globalIndex(spec, seat, to) : null;

  if (targetGlobal != null) {
    var opponents = 0;
    for (final other in state.players) {
      if (other.seat == seat) continue;
      for (var t = 0; t < other.tokens.length; t++) {
        final pos = other.tokens[t];
        if (pos < 0 || pos >= spec.ringSteps) continue;
        if (globalIndex(spec, other.seat, pos) == targetGlobal) opponents += 1;
      }
    }
    if (state.rules.blockadeEnabled && opponents >= 2) return false;

    if (!state.rules.allowStacking) {
      for (var t = 0; t < player.tokens.length; t++) {
        if (t == movingToken) continue;
        final pos = player.tokens[t];
        if (pos < 0 || pos >= spec.ringSteps) continue;
        if (globalIndex(spec, seat, pos) == targetGlobal) return false;
      }
    }
    return true;
  }

  if (!state.rules.allowStacking) {
    for (var t = 0; t < player.tokens.length; t++) {
      if (t == movingToken) continue;
      if (player.tokens[t] == to) return false;
    }
  }
  return true;
}

int _countCaptures(GameState state, BoardSpec spec, int seat, int to) {
  if (to < 0 || to >= spec.ringSteps) return 0;
  final targetGlobal = globalIndex(spec, seat, to);
  if (targetGlobal == null) return 0;
  if (!state.rules.captureOnSafe && isSafeCell(spec, targetGlobal)) return 0;
  var count = 0;
  for (final other in state.players) {
    if (other.seat == seat) continue;
    for (final pos in other.tokens) {
      if (pos < 0 || pos >= spec.ringSteps) continue;
      if (globalIndex(spec, other.seat, pos) == targetGlobal) count += 1;
    }
  }
  return count;
}

List<CapturedToken> _capturesAt(GameState state, BoardSpec spec, int seat, int to) {
  if (to < 0 || to >= spec.ringSteps) return [];
  final targetGlobal = globalIndex(spec, seat, to);
  if (targetGlobal == null) return [];
  if (!state.rules.captureOnSafe && isSafeCell(spec, targetGlobal)) return [];
  final captured = <CapturedToken>[];
  for (final other in state.players) {
    if (other.seat == seat) continue;
    for (var t = 0; t < other.tokens.length; t++) {
      final pos = other.tokens[t];
      if (pos < 0 || pos >= spec.ringSteps) continue;
      if (globalIndex(spec, other.seat, pos) == targetGlobal) {
        captured.add(CapturedToken(seat: other.seat, token: t));
      }
    }
  }
  return captured;
}

ActionResult rollDice(GameState state, String playerId, Random rng) {
  final player = _assertTurn(state, playerId);
  if (state.phase != GamePhase.roll) {
    throw GameException('WRONG_PHASE', 'The dice has already been rolled');
  }

  final next = state.copy();
  final events = <GameEvent>[];
  final value = diceFrom(rng);

  if (value == 6) {
    next.sixStreak += 1;
  } else {
    next.sixStreak = 0;
  }

  if (value == 6 && next.rules.threeSixesForfeit && next.sixStreak >= 3) {
    next.dice = null;
    next.sixStreak = 0;
    next.phase = GamePhase.roll;
    _touch(next);
    events.add(GameEvent(type: 'rolled', seat: player.seat, value: value, autoPass: true));
    events.add(GameEvent(type: 'tripleSix', seat: player.seat));
    _advanceTurn(next, events);
    return ActionResult(next, events);
  }

  next.dice = value;
  next.phase = GamePhase.move;
  _touch(next);
  var rollEvent = GameEvent(type: 'rolled', seat: player.seat, value: value);
  events.add(rollEvent);

  if (legalMovesFor(next, player.seat, value).isEmpty) {
    rollEvent = GameEvent(type: 'rolled', seat: player.seat, value: value, autoPass: true);
    events[0] = rollEvent;
    next.dice = null;
    next.phase = GamePhase.roll;
    next.sixStreak = 0;
    _advanceTurn(next, events);
  }

  return ActionResult(next, events);
}

ActionResult applyMove(GameState state, String playerId, int token) {
  final player = _assertTurn(state, playerId);
  if (state.phase != GamePhase.move || state.dice == null) {
    throw GameException('WRONG_PHASE', 'Roll the dice before moving');
  }
  final legal = getLegalMoves(state);
  if (token < 0 || token >= player.tokens.length) {
    throw GameException('BAD_TOKEN', 'That token does not exist');
  }
  LegalMove? move;
  for (final candidate in legal) {
    if (candidate.token == token) {
      move = candidate;
      break;
    }
  }
  if (move == null) throw GameException('ILLEGAL_MOVE', 'That move is not legal');

  final spec = boardSpec(state.mode);
  final next = state.copy();
  final events = <GameEvent>[];
  final actingPlayer = next.players[next.turn];
  final dice = next.dice!;

  final captured = move.from == -1 ? <CapturedToken>[] : _capturesAt(next, spec, actingPlayer.seat, move.to);
  for (final cap in captured) {
    next.players[cap.seat].tokens[cap.token] = -1;
  }

  actingPlayer.tokens[token] = move.to;
  final finishedToken = move.to == spec.home;
  _syncFinished(next);
  _touch(next);

  final global = globalIndex(spec, actingPlayer.seat, move.to);
  final toSafe = move.to >= spec.ringSteps || (global != null && isSafeCell(spec, global));

  events.add(GameEvent(
    type: 'moved',
    seat: actingPlayer.seat,
    token: token,
    from: move.from,
    to: move.to,
    captured: captured,
    finishedToken: finishedToken,
    toSafe: toSafe,
  ));

  var playerJustFinished = false;
  if (finishedToken &&
      finishedCount(actingPlayer, next.mode) == BoardMode.four.tokensPerPlayer &&
      !next.rankings.contains(actingPlayer.id)) {
    next.rankings.add(actingPlayer.id);
    playerJustFinished = true;
    events.add(GameEvent(type: 'playerFinished', seat: actingPlayer.seat, rank: next.rankings.length));
  }

  final unfinished = next.players
      .where((p) => finishedCount(p, next.mode) < BoardMode.four.tokensPerPlayer)
      .toList();
  if (unfinished.length <= 1) {
    for (final p in unfinished) {
      if (!next.rankings.contains(p.id)) next.rankings.add(p.id);
    }
    for (final p in next.players) {
      if (!next.rankings.contains(p.id)) next.rankings.add(p.id);
    }
    next.phase = GamePhase.finished;
    next.dice = null;
    next.winnerId = next.rankings.isNotEmpty ? next.rankings.first : actingPlayer.id;
    _touch(next);
    events.add(GameEvent(
      type: 'gameFinished',
      rankings: List<String>.from(next.rankings),
      winnerId: next.winnerId,
    ));
    return ActionResult(next, events);
  }

  if (playerJustFinished) {
    _advanceTurn(next, events);
    return ActionResult(next, events);
  }

  final extra = (dice == 6 && next.rules.extraTurnOnSix) ||
      (captured.isNotEmpty && next.rules.extraTurnOnCapture) ||
      (finishedToken && next.rules.extraTurnOnFinish);

  if (extra) {
    next.phase = GamePhase.roll;
    next.dice = null;
    if (dice != 6) next.sixStreak = 0;
    _touch(next);
    events.add(GameEvent(type: 'turn', seat: actingPlayer.seat, extra: true));
  } else {
    _advanceTurn(next, events);
  }

  return ActionResult(next, events);
}

void _advanceTurn(GameState state, List<GameEvent> events) {
  final nextSeat = _nextActiveSeat(state, state.turn);
  state.turn = nextSeat;
  state.phase = GamePhase.roll;
  state.dice = null;
  state.sixStreak = 0;
  _touch(state);
  events.add(GameEvent(type: 'turn', seat: nextSeat));
}

bool playerHasWon(GameState state, String playerId) => state.winnerId == playerId;

Player activePlayer(GameState state) => state.players[state.turn];

List<({String id, String name, int rank})> rankingsWithNames(GameState state) => [
      for (var i = 0; i < state.rankings.length; i++)
        (
          id: state.rankings[i],
          name: state.playerById(state.rankings[i])?.name ?? 'Unknown',
          rank: i + 1,
        )
    ];

void validateState(GameState state) {
  final spec = boardSpec(state.mode);
  if (state.players.length != state.mode.value) throw StateError('Wrong player count');
  if (state.turn < 0 || state.turn >= state.players.length) throw StateError('Bad turn');
  for (final player in state.players) {
    if (player.tokens.length != BoardMode.four.tokensPerPlayer) throw StateError('Bad token count');
    for (final token in player.tokens) {
      if (token < -1 || token > spec.home) throw StateError('Bad token position');
    }
    player.finished = player.tokens.where((t) => t == spec.home).length;
  }
  if (state.phase == GamePhase.move && state.dice == null) {
    throw StateError('Move phase without dice');
  }
}
