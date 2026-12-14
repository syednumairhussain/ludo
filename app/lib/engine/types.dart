/// Pure Dart mirror of the server's Ludo rules engine.
///
/// The same rule maths runs on the backend (authoritative) and on-device for
/// offline games. Keep this file in sync with `backend/src/engine/types.ts`.
library;

enum BoardMode {
  four(4),
  six(6);

  const BoardMode(this.value);
  final int value;

  static BoardMode fromValue(int value) => value == 6 ? BoardMode.six : BoardMode.four;
  int get tokensPerPlayer => 4;
}

enum Difficulty {
  easy,
  medium,
  hard;

  static Difficulty parse(String? value) => switch (value) {
        'easy' => Difficulty.easy,
        'hard' => Difficulty.hard,
        _ => Difficulty.medium,
      };

  String get label => switch (this) {
        Difficulty.easy => 'Easy',
        Difficulty.medium => 'Medium',
        Difficulty.hard => 'Hard',
      };
}

enum GamePhase {
  roll,
  move,
  finished;

  static GamePhase parse(String? value) => switch (value) {
        'move' => GamePhase.move,
        'finished' => GamePhase.finished,
        _ => GamePhase.roll,
      };

  String get value => name;
}

class RuleSet {
  const RuleSet({
    this.requireSixToEnter = true,
    this.extraTurnOnSix = true,
    this.extraTurnOnCapture = true,
    this.extraTurnOnFinish = true,
    this.threeSixesForfeit = true,
    this.exactRollToFinish = true,
    this.allowStacking = true,
    this.blockadeEnabled = false,
    this.captureOnSafe = false,
  });

  final bool requireSixToEnter;
  final bool extraTurnOnSix;
  final bool extraTurnOnCapture;
  final bool extraTurnOnFinish;
  final bool threeSixesForfeit;
  final bool exactRollToFinish;
  final bool allowStacking;
  final bool blockadeEnabled;
  final bool captureOnSafe;

  factory RuleSet.fromJson(Map<String, dynamic> json) => RuleSet(
        requireSixToEnter: json['requireSixToEnter'] as bool? ?? true,
        extraTurnOnSix: json['extraTurnOnSix'] as bool? ?? true,
        extraTurnOnCapture: json['extraTurnOnCapture'] as bool? ?? true,
        extraTurnOnFinish: json['extraTurnOnFinish'] as bool? ?? true,
        threeSixesForfeit: json['threeSixesForfeit'] as bool? ?? true,
        exactRollToFinish: json['exactRollToFinish'] as bool? ?? true,
        allowStacking: json['allowStacking'] as bool? ?? true,
        blockadeEnabled: json['blockadeEnabled'] as bool? ?? false,
        captureOnSafe: json['captureOnSafe'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'requireSixToEnter': requireSixToEnter,
        'extraTurnOnSix': extraTurnOnSix,
        'extraTurnOnCapture': extraTurnOnCapture,
        'extraTurnOnFinish': extraTurnOnFinish,
        'threeSixesForfeit': threeSixesForfeit,
        'exactRollToFinish': exactRollToFinish,
        'allowStacking': allowStacking,
        'blockadeEnabled': blockadeEnabled,
        'captureOnSafe': captureOnSafe,
      };

  RuleSet copyWith({
    bool? requireSixToEnter,
    bool? extraTurnOnSix,
    bool? extraTurnOnCapture,
    bool? extraTurnOnFinish,
    bool? threeSixesForfeit,
    bool? exactRollToFinish,
    bool? allowStacking,
    bool? blockadeEnabled,
    bool? captureOnSafe,
  }) =>
      RuleSet(
        requireSixToEnter: requireSixToEnter ?? this.requireSixToEnter,
        extraTurnOnSix: extraTurnOnSix ?? this.extraTurnOnSix,
        extraTurnOnCapture: extraTurnOnCapture ?? this.extraTurnOnCapture,
        extraTurnOnFinish: extraTurnOnFinish ?? this.extraTurnOnFinish,
        threeSixesForfeit: threeSixesForfeit ?? this.threeSixesForfeit,
        exactRollToFinish: exactRollToFinish ?? this.exactRollToFinish,
        allowStacking: allowStacking ?? this.allowStacking,
        blockadeEnabled: blockadeEnabled ?? this.blockadeEnabled,
        captureOnSafe: captureOnSafe ?? this.captureOnSafe,
      );

  /// Rules a private room host may not change (server-authoritative defaults).
  RuleSet get competitive => this;
}

const RuleSet defaultRules = RuleSet();

class CapturedToken {
  const CapturedToken({required this.seat, required this.token});
  final int seat;
  final int token;

  factory CapturedToken.fromJson(Map<String, dynamic> json) => CapturedToken(
        seat: (json['seat'] as num).toInt(),
        token: (json['token'] as num).toInt(),
      );

  Map<String, dynamic> toJson() => {'seat': seat, 'token': token};
}

class GameEvent {
  const GameEvent({
    required this.type,
    this.seat,
    this.value,
    this.autoPass = false,
    this.token,
    this.from,
    this.to,
    this.captured = const [],
    this.finishedToken = false,
    this.toSafe = false,
    this.extra = false,
    this.rank,
    this.rankings,
    this.winnerId,
  });

  final String type;
  final int? seat;
  final int? value;
  final bool autoPass;
  final int? token;
  final int? from;
  final int? to;
  final List<CapturedToken> captured;
  final bool finishedToken;
  final bool toSafe;
  final bool extra;
  final int? rank;
  final List<String>? rankings;
  final String? winnerId;

  bool get isRolled => type == 'rolled';
  bool get isMoved => type == 'moved';
  bool get isTurn => type == 'turn';
  bool get isGameFinished => type == 'gameFinished';
  bool get isPlayerFinished => type == 'playerFinished';
  bool get isTripleSix => type == 'tripleSix';

  factory GameEvent.fromJson(Map<String, dynamic> json) => GameEvent(
        type: json['type'] as String? ?? 'unknown',
        seat: (json['seat'] as num?)?.toInt(),
        value: (json['value'] as num?)?.toInt(),
        autoPass: json['autoPass'] as bool? ?? false,
        token: (json['token'] as num?)?.toInt(),
        from: (json['from'] as num?)?.toInt(),
        to: (json['to'] as num?)?.toInt(),
        captured: (json['captured'] as List? ?? [])
            .whereType<Map>()
            .map((e) => CapturedToken.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        finishedToken: json['finishedToken'] as bool? ?? false,
        toSafe: json['toSafe'] as bool? ?? false,
        extra: json['extra'] as bool? ?? false,
        rank: (json['rank'] as num?)?.toInt(),
        rankings: (json['rankings'] as List?)?.map((e) => '$e').toList(),
        winnerId: json['winnerId'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'type': type,
        if (seat != null) 'seat': seat,
        if (value != null) 'value': value,
        if (type == 'rolled') 'autoPass': autoPass,
        if (token != null) 'token': token,
        if (from != null) 'from': from,
        if (to != null) 'to': to,
        if (type == 'moved') 'captured': captured.map((c) => c.toJson()).toList(),
        if (type == 'moved') 'finishedToken': finishedToken,
        if (type == 'moved') 'toSafe': toSafe,
        if (type == 'turn') 'extra': extra,
        if (rank != null) 'rank': rank,
        if (rankings != null) 'rankings': rankings,
        if (winnerId != null) 'winnerId': winnerId,
      };
}

class Player {
  Player({
    required this.id,
    required this.name,
    required this.seat,
    required this.color,
    required this.tokens,
    this.isAI = false,
    this.difficulty = Difficulty.medium,
    this.connected = true,
    this.finished = 0,
  });

  final String id;
  final String name;
  final int seat;
  String color;
  bool isAI;
  Difficulty difficulty;
  bool connected;

  /// -1 = yard, 0..home = progress on the player's own path.
  List<int> tokens;
  int finished;

  factory Player.fromJson(Map<String, dynamic> json) => Player(
        id: json['id'] as String,
        name: json['name'] as String? ?? 'Player',
        seat: (json['seat'] as num).toInt(),
        color: json['color'] as String? ?? '#356AC3',
        isAI: json['isAI'] as bool? ?? false,
        difficulty: Difficulty.parse(json['difficulty'] as String?),
        connected: json['connected'] as bool? ?? true,
        tokens: (json['tokens'] as List? ?? []).map((e) => (e as num).toInt()).toList(),
        finished: (json['finished'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'seat': seat,
        'color': color,
        'isAI': isAI,
        'difficulty': difficulty.name,
        'connected': connected,
        'tokens': tokens,
        'finished': finished,
      };

  Player copy() => Player(
        id: id,
        name: name,
        seat: seat,
        color: color,
        isAI: isAI,
        difficulty: difficulty,
        connected: connected,
        tokens: List<int>.from(tokens),
        finished: finished,
      );
}

class GameState {
  GameState({
    required this.id,
    required this.mode,
    required this.rules,
    required this.players,
    required this.turn,
    required this.phase,
    required this.dice,
    required this.sixStreak,
    required this.rankings,
    required this.seq,
    required this.winnerId,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final BoardMode mode;
  final RuleSet rules;
  final List<Player> players;
  int turn;
  GamePhase phase;
  int? dice;
  int sixStreak;
  List<String> rankings;
  int seq;
  String? winnerId;
  final String createdAt;
  String updatedAt;

  Player get currentPlayer => players[turn];
  Player? playerById(String id) {
    for (final player in players) {
      if (player.id == id) return player;
    }
    return null;
  }

  int get home => mode == BoardMode.four ? 56 : 64;
  int get ringSteps => mode == BoardMode.four ? 51 : 59;
  int get pathLength => mode == BoardMode.four ? 52 : 60;

  factory GameState.fromJson(Map<String, dynamic> json) => GameState(
        id: json['id'] as String? ?? '',
        mode: BoardMode.fromValue((json['mode'] as num?)?.toInt() ?? 4),
        rules: json['rules'] is Map
            ? RuleSet.fromJson(Map<String, dynamic>.from(json['rules'] as Map))
            : defaultRules,
        players: (json['players'] as List? ?? [])
            .whereType<Map>()
            .map((e) => Player.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
        turn: (json['turn'] as num?)?.toInt() ?? 0,
        phase: GamePhase.parse(json['phase'] as String?),
        dice: (json['dice'] as num?)?.toInt(),
        sixStreak: (json['sixStreak'] as num?)?.toInt() ?? 0,
        rankings: (json['rankings'] as List? ?? []).map((e) => '$e').toList(),
        seq: (json['seq'] as num?)?.toInt() ?? 0,
        winnerId: json['winnerId'] as String?,
        createdAt: json['createdAt'] as String? ?? DateTime.now().toIso8601String(),
        updatedAt: json['updatedAt'] as String? ?? DateTime.now().toIso8601String(),
      );

  Map<String, dynamic> toJson() => {
        'version': 1,
        'id': id,
        'mode': mode.value,
        'rules': rules.toJson(),
        'players': players.map((p) => p.toJson()).toList(),
        'turn': turn,
        'phase': phase.value,
        'dice': dice,
        'sixStreak': sixStreak,
        'rankings': rankings,
        'seq': seq,
        'winnerId': winnerId,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  GameState copy() => GameState(
        id: id,
        mode: mode,
        rules: rules,
        players: players.map((p) => p.copy()).toList(),
        turn: turn,
        phase: phase,
        dice: dice,
        sixStreak: sixStreak,
        rankings: List<String>.from(rankings),
        seq: seq,
        winnerId: winnerId,
        createdAt: createdAt,
        updatedAt: updatedAt,
      );
}

class LegalMove {
  const LegalMove({
    required this.token,
    required this.from,
    required this.to,
    this.captures = 0,
    this.finishes = false,
    this.entersHomeColumn = false,
    this.toSafe = false,
  });

  final int token;
  final int from;
  final int to;
  final int captures;
  final bool finishes;
  final bool entersHomeColumn;
  final bool toSafe;

  factory LegalMove.fromJson(Map<String, dynamic> json) => LegalMove(
        token: (json['token'] as num).toInt(),
        from: (json['from'] as num).toInt(),
        to: (json['to'] as num).toInt(),
        captures: (json['captures'] as num?)?.toInt() ?? 0,
        finishes: json['finishes'] as bool? ?? false,
        entersHomeColumn: json['entersHomeColumn'] as bool? ?? false,
        toSafe: json['toSafe'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
        'token': token,
        'from': from,
        'to': to,
        'captures': captures,
        'finishes': finishes,
        'entersHomeColumn': entersHomeColumn,
        'toSafe': toSafe,
      };
}

class ActionResult {
  const ActionResult(this.state, this.events);
  final GameState state;
  final List<GameEvent> events;
}

class GameException implements Exception {
  GameException(this.code, this.message);
  final String code;
  final String message;

  @override
  String toString() => message;
}
