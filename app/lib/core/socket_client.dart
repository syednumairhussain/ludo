import 'dart:async';

import 'package:socket_io_client/socket_io_client.dart' as IO;

import 'api_client.dart';

/// Socket.IO wrapper with promise-style acknowledgements.
class SocketClient {
  IO.Socket? _socket;
  String? _baseUrl;
  String? _token;
  final Map<String, List<void Function(dynamic)>> _handlers = {};

  bool get connected => _socket?.connected ?? false;

  Future<void> connect(String baseUrl, String token) async {
    if (_socket != null && connected && _baseUrl == baseUrl && _token == token) return;
    dispose();

    _baseUrl = baseUrl;
    _token = token;
    final socket = IO.io(
      baseUrl,
      IO.OptionBuilder()
          .setTransports(['websocket'])
          .setPath('/socket.io')
          .setExtraHeaders({'Authorization': 'Bearer $token'})
          .enableReconnection()
          .enableAutoConnect()
          .build(),
    );
    _socket = socket;

    for (final entry in _handlers.entries) {
      for (final handler in entry.value) {
        socket.on(entry.key, handler);
      }
    }

    final completer = Completer<void>();
    late final void Function(dynamic) onConnect;
    late final void Function(dynamic) onError;
    onConnect = (_) {
      socket.off('connect', onConnect);
      socket.off('connect_error', onError);
      if (!completer.isCompleted) completer.complete();
    };
    onError = (error) {
      socket.off('connect', onConnect);
      socket.off('connect_error', onError);
      if (!completer.isCompleted) {
        completer.completeError(ApiException(0, 'SOCKET', 'Could not connect to the game server'));
      }
    };
    socket.on('connect', onConnect);
    socket.on('connect_error', onError);
    socket.connect();

    await completer.future.timeout(
      const Duration(seconds: 12),
      onTimeout: () {
        dispose();
        throw ApiException(0, 'SOCKET_TIMEOUT', 'The game server did not respond');
      },
    );
  }

  void on(String event, void Function(dynamic) handler) {
    _handlers.putIfAbsent(event, () => []).add(handler);
    _socket?.on(event, handler);
  }

  void off(String event, [void Function(dynamic)? handler]) {
    final list = _handlers[event];
    if (list != null) {
      if (handler == null) {
        list.clear();
      } else {
        list.remove(handler);
      }
    }
    _socket?.off(event, handler);
  }

  void emit(String event, [dynamic data]) {
    _socket?.emit(event, data);
  }

  Future<Map<String, dynamic>> emitAck(String event, [dynamic data]) {
    final socket = _socket;
    if (socket == null || !socket.connected) {
      throw ApiException(0, 'SOCKET_OFFLINE', 'Not connected to the game server');
    }
    final completer = Completer<Map<String, dynamic>>();
    final timer = Timer(const Duration(seconds: 15), () {
      if (!completer.isCompleted) {
        completer.completeError(ApiException(0, 'SOCKET_TIMEOUT', 'The server did not respond'));
      }
    });
    socket.emitWithAck(
      event,
      data ?? <String, dynamic>{},
      ack: (response) {
        if (completer.isCompleted) return;
        timer.cancel();
        if (response is Map) {
          final map = Map<String, dynamic>.from(response);
          if (map['ok'] == true) {
            final result = map['data'];
            completer.complete(result is Map ? Map<String, dynamic>.from(result) : <String, dynamic>{});
            return;
          }
          final error = map['error'];
          if (error is Map) {
            completer.completeError(ApiException(
              0,
              error['code'] as String? ?? 'ERROR',
              error['message'] as String? ?? 'Action failed',
              error['details'],
            ));
            return;
          }
        }
        completer.completeError(ApiException(0, 'ERROR', 'Unexpected server response'));
      },
    );
    return completer.future;
  }

  void dispose() {
    final socket = _socket;
    _socket = null;
    if (socket != null) {
      socket.dispose();
    }
  }
}
