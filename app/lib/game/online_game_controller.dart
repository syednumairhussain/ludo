import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/socket_client.dart';
import '../engine/game_engine.dart';
import '../engine/types.dart';
import '../models/room.dart';
import 'game_controller.dart';

/// Authoritative online game driven entirely by Socket.IO events. The client
/// never rolls the dice or decides legality; it only asks the server.
class OnlineGameController extends GameController {
  OnlineGameController({
    required AppState app,
    required this.mode,
    this.gameId,
    this.roomId,
    Map<String, dynamic>? initialView,
  })  : _app = app,
        _initialView = initialView;

  final AppState _app;
  final BoardMode mode;
  String? gameId;
  final String? roomId;
  final Map<String, dynamic>? _initialView;

  SocketClient? _socket;
  GameState? _state;
  RoomView? _room;
  List<LegalMove> _legal = const [];
  List<GameEvent> _events = const [];
  bool _busy = false;
  String? _error;
  bool _finished = false;
  bool _initialised = false;
  final Map<String, void Function(dynamic)> _handlers = {};

  @override
  GameState get state => _state!;

  @override
  List<LegalMove> get legalMoves => _legal;

  @override
  RoomView? get room => _room;

  @override
  bool get ready => _state != null;

  @override
  bool get busy => _busy;

  @override
  String? get error => _error;

  @override
  bool get isOnline => true;

  @override
  int get mySeat {
    final current = _state;
    final id = myPlayerId;
    if (current == null) return 0;
    for (final player in current.players) {
      if (player.id == id) return player.seat;
    }
    return 0;
  }

  @override
  String get myPlayerId => _app.user?.id ?? '';

  bool get gameOver => _finished || (_state?.phase == GamePhase.finished);

  Future<void> init() async {
    if (_initialised) return;
    _initialised = true;
    try {
      final socket = await _app.ensureSocket();
      _socket = socket;
      _register(socket);
      if (_initialView != null) {
        _applyView(_initialView);
      }
      await _resume();
    } on ApiException catch (error) {
      _error = error.message;
      notifyListeners();
    } catch (_) {
      _error = 'Could not join the game session';
      notifyListeners();
    }
  }

  void _register(SocketClient socket) {
    void onState(dynamic payload) {
      if (payload is Map) _applyView(Map<String, dynamic>.from(payload));
    }

    void onFinished(dynamic payload) {
      if (payload is! Map) return;
      final map = Map<String, dynamic>.from(payload);
      final stateMap = map['state'];
      if (stateMap is Map) {
        _state = GameState.fromJson(Map<String, dynamic>.from(stateMap));
        _legal = getLegalMoves(_state!);
      }
      final roomMap = map['room'];
      if (roomMap is Map) _room = RoomView.fromJson(Map<String, dynamic>.from(roomMap));
      _finished = true;
      if (_state?.winnerId == myPlayerId) {
        _app.audio.win();
      } else {
        _app.audio.lose();
      }
      notifyListeners();
    }

    void onRoom(dynamic payload) {
      if (payload is Map && payload['room'] is Map) {
        _room = RoomView.fromJson(Map<String, dynamic>.from(payload['room'] as Map));
        notifyListeners();
      }
    }

    void onError(dynamic payload) {
      if (payload is Map) {
        _error = payload['message'] as String? ?? 'Action failed';
        notifyListeners();
      }
    }

    void onResume(dynamic payload) {
      if (payload is! Map) return;
      final map = Map<String, dynamic>.from(payload);
      final roomMap = map['room'];
      if (roomMap is Map) _room = RoomView.fromJson(Map<String, dynamic>.from(roomMap));
      final game = map['game'];
      if (game is Map) _applyView(Map<String, dynamic>.from(game));
      notifyListeners();
    }

    _handlers['game:state'] = onState;
    _handlers['game:started'] = onState;
    _handlers['game:finished'] = onFinished;
    _handlers['room:update'] = onRoom;
    _handlers['game:error'] = onError;
    _handlers['session:resume'] = onResume;
    for (final entry in _handlers.entries) {
      socket.on(entry.key, entry.value);
    }
  }

  Future<void> _resume() async {
    final socket = _socket;
    if (socket == null) return;
    try {
      final result = await socket.emitAck('game:resume');
      final roomMap = result['room'];
      if (roomMap is Map) _room = RoomView.fromJson(Map<String, dynamic>.from(roomMap));
      final view = result['game'];
      if (view is Map) {
        _applyView(Map<String, dynamic>.from(view));
      } else {
        notifyListeners();
      }
    } catch (_) {
      // A fresh game may already have been delivered in the start ack; the
      // resume call is only a safety net.
      notifyListeners();
    }
  }

  void _applyView(Map<String, dynamic> view) {
    final stateMap = view['state'];
    if (stateMap is Map) {
      _state = GameState.fromJson(Map<String, dynamic>.from(stateMap));
      final moves = view['legalMoves'];
      if (moves is List) {
        _legal = moves.whereType<Map>().map((e) => LegalMove.fromJson(Map<String, dynamic>.from(e))).toList();
      } else {
        _legal = getLegalMoves(_state!);
      }
      _events = (view['events'] as List? ?? [])
          .whereType<Map>()
          .map((e) => GameEvent.fromJson(Map<String, dynamic>.from(e)))
          .toList();
      _playEvents(_events);
    }
    final roomMap = view['room'];
    if (roomMap is Map) _room = RoomView.fromJson(Map<String, dynamic>.from(roomMap));
    final id = view['gameId'];
    if (id is String) gameId = id;
    if (_state?.phase == GamePhase.finished) _finished = true;
    notifyListeners();
  }

  void _playEvents(List<GameEvent> events) {
    for (final event in events) {
      if (event.isRolled) {
        _app.audio.dice();
      } else if (event.isMoved) {
        if (event.captured.isNotEmpty) {
          _app.audio.capture();
          _app.audio.mediumHaptic();
        } else {
          _app.audio.move();
        }
        if (event.finishedToken) _app.audio.finish();
      } else if (event.isGameFinished) {
        // Final cue is played by game:finished when the view arrives.
      }
    }
  }

  Future<void> _send(String event, Map<String, dynamic> payload) async {
    final socket = _socket;
    if (socket == null) {
      _error = 'Not connected';
      notifyListeners();
      return;
    }
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      final view = await socket.emitAck(event, payload);
      _applyView(view);
    } on ApiException catch (error) {
      _error = error.message;
      _app.audio.error();
    } catch (_) {
      _error = 'Something went wrong, please try again';
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  @override
  Future<void> roll() async {
    if (!canRoll || gameId == null) return;
    _app.audio.lightHaptic();
    await _send('game:roll', {'gameId': gameId});
  }

  @override
  Future<void> move(int token) async {
    if (gameId == null || !isMyTurn) return;
    _app.audio.lightHaptic();
    await _send('game:move', {'gameId': gameId, 'token': token});
  }

  @override
  Future<void> resign() async {
    if (gameId == null) return;
    try {
      final view = await (_socket?.emitAck('game:resign', {'gameId': gameId}) ?? Future.value(<String, dynamic>{}));
      if (view.isNotEmpty) _applyView(view);
    } catch (_) {
      // Leaving is best-effort; the original session still expires server-side.
    }
  }

  @override
  void clearError() {
    _error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    final socket = _socket;
    if (socket != null) {
      for (final entry in _handlers.entries) {
        socket.off(entry.key, entry.value);
      }
    }
    super.dispose();
  }
}
