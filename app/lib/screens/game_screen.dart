import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../boards/ludo_board.dart';
import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/theme.dart';
import '../engine/types.dart';
import '../game/game_controller.dart';
import '../game/local_game_controller.dart';
import '../game/online_game_controller.dart';
import '../widgets/dice_widget.dart';
import '../widgets/loading.dart';
import '../widgets/player_badge.dart';
import 'results_screen.dart';

/// Launches an offline match with a pre-built state (new or resumed).
class LocalGameLaunch {
  const LocalGameLaunch({required this.state, required this.difficulty});

  final GameState state;
  final Difficulty difficulty;
}

/// Launches an online match, optionally seeded with the start payload.
class OnlineGameLaunch {
  const OnlineGameLaunch({this.initialView, this.gameId, this.roomId});

  final Map<String, dynamic>? initialView;
  final String? gameId;
  final String? roomId;
}

class GameScreen extends StatefulWidget {
  const GameScreen({
    super.key,
    required this.mode,
    this.local,
    this.online,
  });

  final BoardMode mode;
  final LocalGameLaunch? local;
  final OnlineGameLaunch? online;

  @override
  State<GameScreen> createState() => _GameScreenState();
}

class _GameScreenState extends State<GameScreen> {
  GameController? _controller;
  bool _resultsShown = false;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    final local = widget.local;
    final online = widget.online;
    if (local != null) {
      _controller = LocalGameController.resume(
        state: local.state,
        difficulty: local.difficulty,
        audio: app.audio,
        storage: app.storage,
      );
    } else if (online != null) {
      final controller = OnlineGameController(
        app: app,
        mode: widget.mode,
        initialView: online.initialView,
        gameId: online.gameId,
        roomId: online.roomId,
      );
      _controller = controller;
      unawaited(controller.init());
    }
    _controller?.addListener(_onControllerChanged);
  }

  void _onControllerChanged() {
    if (!mounted) return;
    setState(() {});
    final controller = _controller;
    if (controller == null) return;
    if (controller.ready && controller.state.phase == GamePhase.finished && !_resultsShown) {
      _resultsShown = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _openResults(controller));
    }
  }

  void _openResults(GameController controller) {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => ResultsScreen(
          state: controller.state,
          myPlayerId: controller.myPlayerId,
          isOnline: controller.isOnline,
          difficulty: widget.local?.difficulty ?? Difficulty.medium,
        ),
      ),
    );
  }

  Future<void> _confirmLeave() async {
    final controller = _controller;
    if (controller == null || _leaving) return;
    final theme = Theme.of(context);
    final leave = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Leave this match?'),
        content: Text(
          controller.isOnline
              ? 'Your seat will be handed to a bot so the other players can finish the game.'
              : 'Your progress is saved. You can continue from the dashboard.',
          style: theme.textTheme.bodyMedium,
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Stay')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Leave')),
        ],
      ),
    );
    if (leave != true || !mounted) return;
    setState(() => _leaving = true);
    if (controller.isOnline) {
      try {
        await controller.resign();
      } catch (_) {
        // Leaving is best effort; the server forfeits the seat after the grace period.
      }
    }
    if (!mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  void dispose() {
    _controller?.removeListener(_onControllerChanged);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final theme = Theme.of(context);

    return PopScope(
      canPop: false,
      onPopInvoked: (didPop) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Leave match',
            icon: const Icon(Icons.arrow_back),
            onPressed: _confirmLeave,
          ),
          title: Text('${widget.mode.value} Player · Ludo'),
          actions: [
            if (controller?.isOnline == true)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: Center(
                  child: Icon(
                    Icons.wifi,
                    size: 17,
                    color: theme.colorScheme.onSurface.withOpacity(0.5),
                  ),
                ),
              ),
          ],
        ),
        body: controller == null
            ? const LoadingView(message: 'Setting up the board…')
            : SafeArea(
                child: Column(
                  children: [
                    SizedBox(
                      height: 3,
                      child: controller.busy
                          ? const LinearProgressIndicator(minHeight: 3)
                          : const SizedBox.shrink(),
                    ),
                    if (controller.ready) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                        child: _TurnHeader(controller: controller),
                      ),
                      SizedBox(
                        height: 74,
                        child: _PlayerStrip(controller: controller),
                      ),
                    ],
                    Expanded(
                      child: controller.ready
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 620),
                                  child: Container(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(18),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withOpacity(
                                            theme.brightness == Brightness.dark ? 0.35 : 0.10,
                                          ),
                                          blurRadius: 22,
                                          offset: const Offset(0, 10),
                                        ),
                                      ],
                                    ),
                                    child: LudoBoard(
                                      mode: widget.mode,
                                      players: controller.state.players,
                                      currentSeat: controller.state.turn,
                                      mySeat: controller.mySeat,
                                      movableTokens: controller.movableTokens.toSet(),
                                      showHints: controller.isOnline || !controller.state.currentPlayer.isAI,
                                      onTokenTap: controller.move,
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : LoadingView(message: controller.error ?? 'Joining the table…'),
                    ),
                    if (controller.error != null)
                      _ErrorBar(message: controller.error!, onClose: controller.clearError),
                    if (controller.ready) _ActionBar(controller: controller),
                  ],
                ),
              ),
      ),
    );
  }
}

class _TurnHeader extends StatelessWidget {
  const _TurnHeader({required this.controller});

  final GameController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = controller.state;
    final player = state.currentPlayer;
    final seatColor = AppColors.parseHex(player.color);
    final mine = controller.isMyTurn;

    String subtitle;
    if (state.phase == GamePhase.finished) {
      subtitle = 'Game finished';
    } else if (mine) {
      subtitle = state.phase == GamePhase.roll ? 'Tap the dice to roll' : 'Choose a highlighted token';
    } else if (player.isAI) {
      subtitle = 'Thinking…';
    } else if (!player.connected) {
      subtitle = 'Reconnecting…';
    } else {
      subtitle = state.phase == GamePhase.roll ? 'Rolling the dice' : 'Choosing a move';
    }

    return Row(
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: seatColor, shape: BoxShape.circle),
        ),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                mine ? 'Your turn' : '${player.name}\'s turn',
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                subtitle,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurface.withOpacity(0.6),
                ),
              ),
            ],
          ),
        ),
        if (state.sixStreak > 0)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: theme.dividerColor),
            ),
            child: Text(
              '${state.sixStreak} six${state.sixStreak == 1 ? '' : 'es'}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurface.withOpacity(0.65),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}

class _PlayerStrip extends StatelessWidget {
  const _PlayerStrip({required this.controller});

  final GameController controller;

  @override
  Widget build(BuildContext context) {
    final state = controller.state;
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
      itemCount: state.players.length,
      separatorBuilder: (_, __) => const SizedBox(width: 8),
      itemBuilder: (context, index) {
        final player = state.players[index];
        return SizedBox(
          width: 170,
          child: PlayerBadge(
            name: player.name,
            seat: player.seat,
            isAI: player.isAI,
            connected: player.connected,
            finished: player.finished,
            active: state.turn == player.seat && state.phase != GamePhase.finished,
            isYou: player.id == controller.myPlayerId,
            color: player.color,
            compact: true,
          ),
        );
      },
    );
  }
}

class _ActionBar extends StatelessWidget {
  const _ActionBar({required this.controller});

  final GameController controller;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = controller.state;
    final finished = state.phase == GamePhase.finished;

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: theme.scaffoldBackgroundColor,
        border: Border(top: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          DiceWidget(
            value: state.dice,
            size: 62,
            busy: controller.busy,
            enabled: controller.canRoll,
            onTap: controller.roll,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  finished
                      ? 'Match complete'
                      : controller.isMyTurn
                          ? (state.phase == GamePhase.roll ? 'Your move' : 'Pick a token')
                          : (state.currentPlayer.isAI ? 'Bot turn' : 'Opponent turn'),
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 3),
                Text(
                  _hint(controller),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurface.withOpacity(0.6),
                    height: 1.3,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Match options',
            onPressed: () => _showOptions(context),
            icon: const Icon(Icons.more_vert),
          ),
        ],
      ),
    );
  }

  String _hint(GameController controller) {
    final state = controller.state;
    if (state.phase == GamePhase.finished) return 'See the results for final rankings.';
    if (controller.isOnline && controller.room == null) return 'Connected to the game server.';
    if (controller.canRoll) return 'Three sixes in a row forfeits your turn.';
    if (controller.isMyTurn) {
      return '${controller.legalMoves.length} legal move${controller.legalMoves.length == 1 ? '' : 's'} available.';
    }
    return state.currentPlayer.isAI
        ? 'The bot only uses legal moves.'
        : 'Waiting for ${state.currentPlayer.name}.';
  }

  Future<void> _showOptions(BuildContext context) async {
    final controller = this.controller;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: const Text('Resign match'),
              subtitle: Text(controller.isOnline ? 'A bot takes over your seat' : 'Return to the dashboard'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                _confirmResign(context);
              },
            ),
            if (controller.isOnline)
              ListTile(
                leading: const Icon(Icons.report_outlined),
                title: const Text('Report a player'),
                subtitle: const Text('Send a report to the moderators'),
                onTap: () {
                  Navigator.of(sheetContext).pop();
                  _reportPlayer(context);
                },
              ),
            ListTile(
              leading: const Icon(Icons.close),
              title: const Text('Close'),
              onTap: () => Navigator.of(sheetContext).pop(),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _reportPlayer(BuildContext context) async {
    final controller = this.controller;
    final targets = (controller.room?.seats ?? const [])
        .where((seat) => !seat.isAI && seat.userId != null && seat.userId != controller.myPlayerId)
        .toList();
    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No other human players to report in this match.')),
      );
      return;
    }

    var target = targets.first;
    var reason = 'abuse';
    var message = '';
    final submitted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('Report a player'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (targets.length > 1) ...[
                  DropdownButtonFormField<String>(
                    value: target.userId,
                    decoration: const InputDecoration(labelText: 'Player'),
                    items: [
                      for (final seat in targets)
                        DropdownMenuItem(value: seat.userId, child: Text(seat.name)),
                    ],
                    onChanged: (value) {
                      if (value == null) return;
                      setDialogState(() {
                        target = targets.firstWhere((seat) => seat.userId == value);
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                ] else
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text('Player: ${target.name}'),
                  ),
                DropdownButtonFormField<String>(
                  value: reason,
                  decoration: const InputDecoration(labelText: 'Reason'),
                  items: const [
                    DropdownMenuItem(value: 'abuse', child: Text('Abusive behaviour')),
                    DropdownMenuItem(value: 'cheating', child: Text('Cheating')),
                    DropdownMenuItem(value: 'inappropriate_name', child: Text('Inappropriate name')),
                    DropdownMenuItem(value: 'harassment', child: Text('Harassment')),
                    DropdownMenuItem(value: 'other', child: Text('Other')),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setDialogState(() => reason = value);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  maxLength: 500,
                  maxLines: 3,
                  onChanged: (value) => message = value,
                  decoration: const InputDecoration(
                    labelText: 'Details (optional)',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Send report')),
          ],
        ),
      ),
    );

    final reportedId = target.userId;
    final detailsText = message.trim();
    if (submitted != true || reportedId == null || !context.mounted) return;

    try {
      await context.read<AppState>().api.post('/api/reports', {
        'reportedUserId': reportedId,
        'reason': reason,
        'details': detailsText,
      });
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Report sent to the moderators.')),
      );
    } on ApiException catch (error) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.message)));
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not send the report. Try again.')),
      );
    }
  }

  Future<void> _confirmResign(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Resign this match?'),
        content: const Text('You will leave the board and the result will count as a loss.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Resign')),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await controller.resign();
    } catch (_) {}
    if (!context.mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
  }
}

class _ErrorBar extends StatelessWidget {
  const _ErrorBar({required this.message, required this.onClose});

  final String message;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      color: theme.colorScheme.error.withOpacity(0.1),
      child: Row(
        children: [
          Icon(Icons.error_outline, size: 16, color: theme.colorScheme.error),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.error),
            ),
          ),
          IconButton(
            onPressed: onClose,
            icon: const Icon(Icons.close, size: 16),
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }
}
