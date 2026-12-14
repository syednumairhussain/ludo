import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../core/audio.dart';
import '../core/config.dart';
import '../core/storage.dart';
import '../engine/ai.dart';
import '../engine/game_engine.dart';
import '../engine/types.dart';
import 'game_controller.dart';

/// Offline game against rule-based bots. The device is authoritative here, but
/// the same engine math runs on the server for online matches.
class LocalGameController extends GameController {
  LocalGameController({
    required BoardMode mode,
    required Difficulty difficulty,
    required AudioService audio,
    required AppStorage storage,
    RuleSet rules = defaultRules,
    GameState? resume,
    String humanName = 'You',
  })  : _audio = audio,
        _storage = storage,
        _difficulty = difficulty,
        _state = resume ??
            createGame(
              id: const Uuid().v4(),
              mode: mode,
              rules: rules,
              players: [
                PlayerInit(id: 'you', name: humanName),
                for (var i = 1; i < mode.value; i++)
                  PlayerInit(id: 'ai:$i', name: 'Bot $i', isAI: true, difficulty: difficulty),
              ],
            ) {
    _myPlayerId = _state.players.first.id;
    _scheduleAi();
  }

  factory LocalGameController.resume({
    required GameState state,
    required Difficulty difficulty,
    required AudioService audio,
    required AppStorage storage,
  }) =>
      LocalGameController(
        mode: state.mode,
        difficulty: difficulty,
        audio: audio,
        storage: storage,
        resume: state,
      );

  final AudioService _audio;
  final AppStorage _storage;
  final Difficulty _difficulty;
  final Random _rng = Random();
  GameState _state;
  late String _myPlayerId;
  final List<LegalMove> _legal = [];
  Timer? _aiTimer;
  bool _busy = false;
  String? _error;
  bool _disposed = false;
  bool _recorded = false;

  @override
  GameState get state => _state;

  @override
  List<LegalMove> get legalMoves =>
      _legal.isEmpty && _state.phase == GamePhase.move ? getLegalMoves(_state) : _legal;

  @override
  bool get ready => true;

  @override
  bool get busy => _busy;

  @override
  String? get error => _error;

  @override
  int get mySeat => 0;

  @override
  String get myPlayerId => _myPlayerId;

  @override
  Future<void> roll() async {
    if (!canRoll) return;
    _error = null;
    _busy = true;
    notifyListeners();
    try {
      final result = rollDice(_state, _myPlayerId, _rng);
      _apply(result);
    } on GameException catch (e) {
      _error = e.message;
    } finally {
      _busy = false;
      _afterAction();
    }
  }

  @override
  Future<void> move(int token) async {
    if (!isMyTurn || _state.phase != GamePhase.move) return;
    _error = null;
    _busy = true;
    notifyListeners();
    try {
      final result = applyMove(_state, _myPlayerId, token);
      _apply(result);
    } on GameException catch (e) {
      _error = e.message;
    } finally {
      _busy = false;
      _afterAction();
    }
  }

  void _apply(ActionResult result) {
    _state = result.state;
    _legal
      ..clear()
      ..addAll(getLegalMoves(_state));
    _playEvents(result.events);
  }

  void _playEvents(List<GameEvent> events) {
    for (final event in events) {
      if (event.isRolled) {
        _audio.dice();
      } else if (event.isMoved) {
        if (event.captured.isNotEmpty) {
          _audio.capture();
          _audio.mediumHaptic();
        } else {
          _audio.move();
        }
        if (event.finishedToken) _audio.finish();
      } else if (event.isPlayerFinished) {
        _audio.finish();
      }
    }
  }

  void _afterAction() {
    if (_state.phase == GamePhase.finished && !_recorded) {
      _recorded = true;
      _persist(clear: true);
      final rank = _state.rankings.indexOf(_myPlayerId) + 1;
      unawaited(_storage.addLocalHistory({
        'id': _state.id,
        'mode': _state.mode.value,
        'players': _state.players.map((p) => p.name).toList(),
        'rank': rank <= 0 ? _state.players.length : rank,
        'result': _state.winnerId == _myPlayerId ? 'win' : (rank == 2 ? 'runnerUp' : 'loss'),
        'difficulty': _difficulty.name,
        'date': DateTime.now().toIso8601String(),
        'source': 'offline',
      }));
      if (_state.winnerId == _myPlayerId) {
        _audio.win();
      } else {
        _audio.lose();
      }
    } else {
      _persist();
      _scheduleAi();
    }
    notifyListeners();
  }

  void _persist({bool clear = false}) {
    unawaited(_storage.saveLocalGame(
      clear
          ? null
          : {
              'state': _state.toJson(),
              'difficulty': _difficulty.name,
              'savedAt': DateTime.now().toIso8601String(),
            },
    ));
  }

  void _scheduleAi() {
    _aiTimer?.cancel();
    _aiTimer = null;
    if (_disposed || _state.phase == GamePhase.finished) return;
    final current = _state.currentPlayer;
    if (!current.isAI) return;
    _aiTimer = Timer(AppConfig.aiThinkTime, _aiTurn);
  }

  Future<void> _aiTurn() async {
    if (_disposed || _state.phase == GamePhase.finished) return;
    final current = _state.currentPlayer;
    if (!current.isAI) return;
    try {
      if (_state.phase == GamePhase.roll) {
        _apply(rollDice(_state, current.id, _rng));
      } else if (_state.phase == GamePhase.move) {
        final choice = chooseAiMove(_state, current.difficulty, _rng);
        if (choice != null) _apply(applyMove(_state, current.id, choice.token));
      }
    } on GameException {
      // Engine rejects only illegal requests; the bot never sends those.
    }
    _afterAction();
  }

  @override
  Future<void> resign() async {
    _error = 'Surrendered';
    notifyListeners();
  }

  @override
  void clearError() {
    _error = null;
    notifyListeners();
  }

  GameState snapshot() => _state.copy();

  @override
  void dispose() {
    _disposed = true;
    _aiTimer?.cancel();
    super.dispose();
  }
}

/// Kept for tests and future same-device pass-and-play.
@visibleForTesting
LegalMove? chooseMoveForTest(GameState state, Difficulty difficulty) => chooseAiMove(state, difficulty);
