import 'package:flutter/foundation.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/socket_client.dart';
import '../engine/types.dart';
import '../models/room.dart';

/// Room creation, lobby state and start handshake.
class RoomController extends ChangeNotifier {
  RoomController({required AppState app, this.mode = BoardMode.four}) : _app = app;

  final AppState _app;
  final BoardMode mode;

  SocketClient? _socket;
  RoomView? room;
  Map<String, dynamic>? startedView;
  bool busy = false;
  String? error;
  bool _disposed = false;
  final Map<String, void Function(dynamic)> _handlers = {};

  String get code => room?.code ?? '';

  Future<void> init() async {
    try {
      final socket = await _app.ensureSocket();
      _socket = socket;
      _register(socket);
    } on ApiException catch (e) {
      error = e.message;
      notifyListeners();
    }
  }

  void _register(SocketClient socket) {
    void onRoom(dynamic payload) {
      if (payload is Map && payload['room'] is Map) {
        room = RoomView.fromJson(Map<String, dynamic>.from(payload['room'] as Map));
        notifyListeners();
      }
    }

    void onStarted(dynamic payload) {
      if (payload is Map) {
        startedView = Map<String, dynamic>.from(payload);
        notifyListeners();
      }
    }

    void onError(dynamic payload) {
      if (payload is Map) {
        error = payload['message'] as String? ?? 'Action failed';
        notifyListeners();
      }
    }

    _handlers['room:update'] = onRoom;
    _handlers['game:started'] = onStarted;
    _handlers['game:error'] = onError;
    for (final entry in _handlers.entries) {
      socket.on(entry.key, entry.value);
    }
  }

  /// Room events return the room view in the `room` field, while the
  /// create/join/ready/bot acknowledgements return the room itself.
  void _applyRoom(Map<String, dynamic> payload) {
    final map = payload['room'] is Map ? payload['room'] as Map : payload;
    if (map['id'] is! String || map['seats'] is! List) return;
    room = RoomView.fromJson(Map<String, dynamic>.from(map));
    notifyListeners();
  }

  Future<void> create({
    required BoardMode mode,
    required String visibility,
    required bool fillWithBots,
    required Difficulty difficulty,
  }) async {
    await _run(() async {
      final socket = _socket ?? await _app.ensureSocket();
      _socket = socket;
      final result = await socket.emitAck('room:create', {
        'mode': mode.value,
        'visibility': visibility,
        'fillWithBots': fillWithBots,
        'aiDifficulty': difficulty.name,
      });
      _applyRoom(result);
    });
  }

  Future<void> join(String code) async {
    await _run(() async {
      final socket = _socket ?? await _app.ensureSocket();
      _socket = socket;
      final result = await socket.emitAck('room:join', {'code': code.trim().toUpperCase()});
      _applyRoom(result);
    });
  }

  Future<void> setReady(bool ready) async {
    await _run(() async {
      final result = await _socket!.emitAck('room:ready', {'ready': ready});
      _applyRoom(result);
    }, quiet: true);
  }

  Future<void> addBot(Difficulty difficulty) async {
    await _run(() async {
      final result = await _socket!.emitAck('room:add-bot', {'difficulty': difficulty.name});
      _applyRoom(result);
    });
  }

  Future<void> removeBot(int seat) async {
    await _run(() async {
      final result = await _socket!.emitAck('room:remove-bot', {'seat': seat});
      _applyRoom(result);
    });
  }

  Future<void> start() async {
    if (room == null) return;
    await _run(() async {
      final result = await _socket!.emitAck('room:start', {'roomId': room!.id});
      startedView = result;
    });
  }

  Future<void> invite(String username) async {
    if (room == null) return;
    await _run(() async {
      await _socket!.emitAck('room:invite', {'code': room!.code, 'username': username.trim()});
    });
  }

  void leave() {
    _socket?.emit('room:leave');
  }

  Future<void> _run(Future<void> Function() action, {bool quiet = false}) async {
    busy = true;
    if (!quiet) error = null;
    notifyListeners();
    try {
      await action();
    } on ApiException catch (e) {
      error = e.message;
    } catch (_) {
      error = 'Something went wrong, please try again';
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    final socket = _socket;
    if (socket != null) {
      for (final entry in _handlers.entries) {
        socket.off(entry.key, entry.value);
      }
    }
    super.dispose();
  }
}
