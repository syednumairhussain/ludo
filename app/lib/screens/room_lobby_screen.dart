import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../engine/types.dart';
import '../game/room_controller.dart';
import '../models/room.dart';
import '../widgets/app_button.dart';
import '../widgets/loading.dart';
import '../widgets/player_badge.dart';
import '../widgets/section_card.dart';
import 'game_screen.dart';

class RoomLobbyScreen extends StatefulWidget {
  const RoomLobbyScreen.create({
    super.key,
    required BoardMode mode,
    required String visibility,
    required bool fillWithBots,
    required Difficulty difficulty,
  })  : joinCode = null,
        createMode = mode,
        visibility = visibility,
        fillWithBots = fillWithBots,
        difficulty = difficulty;

  const RoomLobbyScreen.join({super.key, required String code})
      : joinCode = code,
        createMode = BoardMode.four,
        visibility = 'private',
        fillWithBots = false,
        difficulty = Difficulty.medium;

  final String? joinCode;
  final BoardMode createMode;
  final String visibility;
  final bool fillWithBots;
  final Difficulty difficulty;

  @override
  State<RoomLobbyScreen> createState() => _RoomLobbyScreenState();
}

class _RoomLobbyScreenState extends State<RoomLobbyScreen> {
  RoomController? _controller;
  bool _started = false;
  bool _navQueued = false;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    final controller = RoomController(app: app, mode: widget.createMode);
    _controller = controller;
    controller.addListener(_onChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _boot(controller));
  }

  Future<void> _boot(RoomController controller) async {
    await controller.init();
    if (!mounted) return;
    if (controller.error != null) return;
    final code = widget.joinCode;
    if (code != null) {
      await controller.join(code);
    } else {
      await controller.create(
        mode: widget.createMode,
        visibility: widget.visibility,
        fillWithBots: widget.fillWithBots,
        difficulty: widget.difficulty,
      );
    }
  }

  void _onChanged() {
    if (!mounted) return;
    final controller = _controller;
    if (controller == null) return;
    final view = controller.startedView;
    if (view != null && !_started) {
      _started = true;
      if (!_navQueued) {
        _navQueued = true;
        WidgetsBinding.instance.addPostFrameCallback((_) => _openGame(view));
      }
    }
    setState(() {});
  }

  void _openGame(Map<String, dynamic> view) {
    if (!mounted) return;
    final stateMap = view['state'];
    final modeValue = stateMap is Map ? (stateMap['mode'] as num?)?.toInt() : null;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => GameScreen(
          mode: BoardMode.fromValue(modeValue ?? _controller?.room?.mode ?? widget.createMode.value),
          online: OnlineGameLaunch(
            initialView: view,
            gameId: view['gameId'] as String?,
          ),
        ),
      ),
    );
  }

  void _leave() {
    _controller?.leave();
    Navigator.of(context).pop();
  }

  Future<void> _copyCode(String code) async {
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Room code copied')),
    );
  }

  Future<void> _invite() async {
    final controller = _controller;
    if (controller == null) return;
    final name = TextEditingController();
    final username = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Invite a friend'),
        content: TextField(
          controller: name,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Username', hintText: 'player_name'),
          textInputAction: TextInputAction.done,
          onSubmitted: (value) => Navigator.of(dialogContext).pop(value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(name.text),
            child: const Text('Send invite'),
          ),
        ],
      ),
    );
    name.dispose();
    if (username == null || username.trim().length < 3 || !mounted) return;
    await controller.invite(username);
    if (!mounted) return;
    if (controller.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(controller.error!)));
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Invite sent to ${username.trim()}')),
      );
    }
  }

  @override
  void dispose() {
    _controller?.removeListener(_onChanged);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final app = context.watch<AppState>();
    final controller = _controller;
    final room = controller?.room;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Room lobby'),
        leading: IconButton(
          tooltip: 'Leave room',
          icon: const Icon(Icons.close),
          onPressed: _leave,
        ),
        actions: [
          if (room != null)
            IconButton(
              tooltip: 'Invite a friend',
              icon: const Icon(Icons.person_add_alt_1_outlined),
              onPressed: _invite,
            ),
        ],
      ),
      body: controller == null
          ? const LoadingView(message: 'Setting up the room…')
          : room == null
              ? (controller.error != null
                  ? ErrorView(
                      message: controller.error!,
                      onRetry: () => setState(() {
                        _started = false;
                        _navQueued = false;
                        _boot(controller);
                      }),
                    )
                  : const LoadingView(message: 'Setting up the room…'))
              : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
              children: [
                SectionCard(
                  child: Column(
                    children: [
                      Text(
                        'ROOM CODE',
                        style: theme.textTheme.labelSmall?.copyWith(
                          letterSpacing: 1.6,
                          color: theme.colorScheme.onSurface.withOpacity(0.55),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            room.code,
                            style: theme.textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              letterSpacing: 5,
                            ),
                          ),
                          const SizedBox(width: 6),
                          IconButton(
                            tooltip: 'Copy code',
                            onPressed: () => _copyCode(room.code),
                            icon: const Icon(Icons.copy, size: 19),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 8,
                        children: [
                          _Tag(label: '${room.mode} players'),
                          _Tag(label: room.visibility == 'public' ? 'Public' : 'Private'),
                          _Tag(label: '${room.seats.length}/${room.mode} joined'),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Seats',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                for (var seatIndex = 0; seatIndex < room.mode; seatIndex++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _SeatTile(
                      seatIndex: seatIndex,
                      seat: _seatAt(room, seatIndex),
                      isHost: room.isHost(app.user?.id),
                      isYou: room.seatOf(app.user?.id)?.seat == seatIndex,
                      onRemoveBot: (relative) => controller.removeBot(relative),
                    ),
                  ),
                const SizedBox(height: 10),
                if (room.isHost(app.user?.id) && room.seats.length < room.mode) ...[
                  OutlinedButton.icon(
                    onPressed: controller.busy
                        ? null
                        : () => controller.addBot(widget.difficulty),
                    icon: const Icon(Icons.smart_toy_outlined, size: 18),
                    label: Text('Add ${widget.difficulty.label.toLowerCase()} bot'),
                  ),
                  const SizedBox(height: 8),
                ],
                if (controller.error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    controller.error!,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
                  ),
                  const SizedBox(height: 8),
                ],
                const SizedBox(height: 12),
                if (room.isHost(app.user?.id))
                  AppButton(
                    label: room.canStart ? 'Start match' : 'Waiting for players to be ready',
                    icon: Icons.play_arrow_rounded,
                    busy: controller.busy,
                    onPressed: room.canStart ? controller.start : null,
                  )
                else
                  Builder(
                    builder: (context) {
                      final mine = room.seatOf(app.user?.id);
                      final ready = mine?.ready ?? false;
                      return Column(
                        children: [
                          AppButton(
                            label: ready ? 'Ready — tap to cancel' : 'I\'m ready',
                            icon: ready ? Icons.check_circle_outline : Icons.check,
                            secondary: ready,
                            onPressed: () => controller.setReady(!ready),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'The host starts the match when everyone is ready.',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurface.withOpacity(0.55),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                const SizedBox(height: 20),
                Text(
                  'Empty seats become medium bots when the host starts the match.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurface.withOpacity(0.45),
                    height: 1.4,
                  ),
                ),
              ],
            ),
    );
  }

  RoomSeat? _seatAt(RoomView room, int index) {
    for (final seat in room.seats) {
      if (seat.seat == index) return seat;
    }
    return null;
  }
}

class _SeatTile extends StatelessWidget {
  const _SeatTile({
    required this.seatIndex,
    required this.seat,
    required this.isHost,
    required this.isYou,
    required this.onRemoveBot,
  });

  final int seatIndex;
  final RoomSeat? seat;
  final bool isHost;
  final bool isYou;
  final ValueChanged<int> onRemoveBot;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final occupied = seat != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: theme.dividerColor),
      ),
      child: Row(
        children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.colorScheme.onSurface.withOpacity(0.05),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              '${seatIndex + 1}',
              style: theme.textTheme.labelSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: theme.colorScheme.onSurface.withOpacity(0.6),
              ),
            ),
          ),
          const SizedBox(width: 10),
          if (!occupied)
            Expanded(
              child: Text(
                'Open seat',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withOpacity(0.45),
                ),
              ),
            )
          else
            Expanded(
              child: PlayerBadge(
                name: seat!.name,
                seat: seat!.seat,
                isAI: seat!.isAI,
                connected: seat!.connected,
                isYou: isYou,
                color: seat!.color,
                compact: true,
                subtitle: seat!.isAI
                    ? 'AI · ${seat!.difficulty ?? 'medium'}'
                    : seat!.ready
                        ? 'Ready'
                        : 'Not ready',
                trailing: seat!.isAI && isHost
                    ? IconButton(
                        tooltip: 'Remove bot',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => onRemoveBot(seat!.seat),
                        icon: const Icon(Icons.delete_outline, size: 17),
                      )
                    : seat!.ready
                        ? Icon(Icons.check_circle, size: 18, color: theme.colorScheme.primary)
                        : const Icon(Icons.schedule, size: 18),
              ),
            ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.onSurface.withOpacity(0.05),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelSmall?.copyWith(
          color: theme.colorScheme.onSurface.withOpacity(0.65),
        ),
      ),
    );
  }
}
