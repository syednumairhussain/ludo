import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/socket_client.dart';
import '../engine/types.dart';
import '../models/room.dart';
import '../widgets/app_button.dart';
import '../widgets/loading.dart';
import '../widgets/section_card.dart';
import 'create_room_screen.dart';
import 'game_screen.dart';
import 'join_room_screen.dart';
import 'room_lobby_screen.dart';

class OnlineScreen extends StatefulWidget {
  const OnlineScreen({super.key, this.initialMode = BoardMode.four, this.autoMatch = false});

  final BoardMode initialMode;
  final bool autoMatch;

  @override
  State<OnlineScreen> createState() => _OnlineScreenState();
}

class _OnlineScreenState extends State<OnlineScreen> {
  late BoardMode _mode = widget.initialMode;
  SocketClient? _socket;
  bool _connecting = true;
  bool _searching = false;
  bool _busy = false;
  int _waiting = 0;
  String? _error;
  List<RoomView> _rooms = const [];
  final Map<String, void Function(dynamic)> _handlers = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
  }

  Future<void> _connect() async {
    setState(() {
      _connecting = true;
      _error = null;
    });
    final app = context.read<AppState>();
    try {
      final socket = _socket ?? await app.ensureSocket();
      if (!mounted) return;
      _socket = socket;
      if (_handlers.isEmpty) _register(socket);
      setState(() => _connecting = false);
      await _loadRooms();
      if (widget.autoMatch && !_searching) {
        await _joinQueue();
      }
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _error = error.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _connecting = false;
        _error = 'Could not connect to the online service';
      });
    }
  }

  void _register(SocketClient socket) {
    _handlers['matchmaking:status'] = (dynamic payload) {
      if (!mounted || payload is! Map) return;
      setState(() {
        _searching = true;
        _waiting = (payload['waiting'] as num?)?.toInt() ?? 0;
      });
    };
    _handlers['matchmaking:matched'] = (dynamic payload) {
      if (!mounted || payload is! Map) return;
      final map = Map<String, dynamic>.from(payload);
      setState(() => _searching = false);
      final mode = (map['mode'] as num?)?.toInt() ?? _mode.value;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => GameScreen(
            mode: BoardMode.fromValue(mode),
            online: OnlineGameLaunch(
              roomId: map['roomId'] as String?,
            ),
          ),
        ),
      );
    };
    _handlers['matchmaking:cancelled'] = (_) {
      if (mounted) setState(() => _searching = false);
    };
    _handlers['game:error'] = (dynamic payload) {
      if (!mounted || payload is! Map) return;
      setState(() => _error = payload['message'] as String? ?? 'Online action failed');
    };
    _handlers['room:update'] = (_) {};
    for (final entry in _handlers.entries) {
      socket.on(entry.key, entry.value);
    }
  }

  Future<void> _loadRooms() async {
    final socket = _socket;
    if (socket == null) return;
    setState(() => _busy = true);
    try {
      final result = await socket.emitAck('rooms:list', {'mode': _mode.value});
      final list = result['rooms'];
      if (list is List) {
        setState(() {
          _rooms = list
              .whereType<Map>()
              .map((e) => RoomView.fromJson(Map<String, dynamic>.from(e)))
              .toList();
        });
      }
    } catch (_) {
      // Browsing rooms is optional; quick match still works.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _joinQueue() async {
    final socket = _socket;
    if (socket == null || _searching) return;
    setState(() {
      _error = null;
      _searching = true;
      _waiting = 0;
    });
    try {
      final result = await socket.emitAck('matchmaking:join', {'mode': _mode.value});
      if (!mounted) return;
      setState(() => _waiting = (result['waiting'] as num?)?.toInt() ?? 0);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _searching = false;
        _error = error.message;
      });
    }
  }

  Future<void> _cancelQueue() async {
    final socket = _socket;
    if (socket == null) return;
    try {
      await socket.emitAck('matchmaking:leave');
    } catch (_) {}
    if (mounted) setState(() => _searching = false);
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Online')),
      body: _connecting
          ? const LoadingView(message: 'Connecting to the game server…')
          : RefreshIndicator(
              onRefresh: _loadRooms,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  SectionCard(
                    title: 'Mode',
                    child: Row(
                      children: [
                        Expanded(
                          child: _ModeChip(
                            label: '4 Player',
                            selected: _mode == BoardMode.four,
                            onTap: () {
                              setState(() => _mode = BoardMode.four);
                              _loadRooms();
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: _ModeChip(
                            label: '6 Player',
                            selected: _mode == BoardMode.six,
                            onTap: () {
                              setState(() => _mode = BoardMode.six);
                              _loadRooms();
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_searching)
                    SectionCard(
                      child: Column(
                        children: [
                          const SizedBox(
                            width: 30,
                            height: 30,
                            child: CircularProgressIndicator(strokeWidth: 2.4),
                          ),
                          const SizedBox(height: 14),
                          Text(
                            'Finding a ${_mode.value}-player table',
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _waiting > 1
                                ? '$_waiting players in the queue. The match starts automatically.'
                                : 'If no one joins in time, empty seats are filled with bots.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurface.withOpacity(0.6),
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 16),
                          AppButton(label: 'Cancel search', secondary: true, onPressed: _cancelQueue),
                        ],
                      ),
                    )
                  else
                    SectionCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Quick match',
                            style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Get paired with other online players. Empty seats become medium bots.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurface.withOpacity(0.62),
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 14),
                          AppButton(
                            label: 'Search for a ${_mode.value}-player game',
                            icon: Icons.bolt_outlined,
                            onPressed: _joinQueue,
                          ),
                        ],
                      ),
                    ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.error.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: theme.colorScheme.error.withOpacity(0.3)),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.error_outline, size: 17, color: theme.colorScheme.error),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _error!,
                              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
                            ),
                          ),
                          TextButton(onPressed: _connect, child: const Text('Retry')),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: AppButton(
                          label: 'Create room',
                          icon: Icons.add,
                          secondary: true,
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => CreateRoomScreen(initialMode: _mode),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: AppButton(
                          label: 'Join code',
                          icon: Icons.key_outlined,
                          secondary: true,
                          onPressed: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(builder: (_) => const JoinRoomScreen()),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Public rooms',
                          style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh rooms',
                        onPressed: _busy ? null : _loadRooms,
                        icon: const Icon(Icons.refresh, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  if (_rooms.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 18),
                      child: Text(
                        'No open public rooms right now. Create one or use quick match.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface.withOpacity(0.55),
                        ),
                      ),
                    )
                  else
                    for (final room in _rooms)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SectionCard(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => RoomLobbyScreen.join(code: room.code),
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.surface,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: theme.dividerColor),
                                ),
                                child: Text(
                                  room.code,
                                  style: theme.textTheme.labelMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  '${room.mode}-player · ${room.seats.length}/${room.mode} seats',
                                  style: theme.textTheme.bodySmall,
                                ),
                              ),
                              const Icon(Icons.chevron_right, size: 20),
                            ],
                          ),
                        ),
                      ),
                  const SizedBox(height: 20),
                  Text(
                    'Online games are server-authoritative: dice rolls and move legality are decided on the server.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurface.withOpacity(0.45),
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? theme.colorScheme.primary.withOpacity(0.08) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? theme.colorScheme.primary : theme.dividerColor,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? theme.colorScheme.primary : theme.colorScheme.onSurface,
          ),
        ),
      ),
    );
  }
}
