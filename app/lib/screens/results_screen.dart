import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../core/app_state.dart';
import '../engine/game_engine.dart';
import '../engine/types.dart';
import '../widgets/app_button.dart';
import '../widgets/section_card.dart';
import 'game_screen.dart';
import 'online_screen.dart';

class ResultsScreen extends StatelessWidget {
  const ResultsScreen({
    super.key,
    required this.state,
    required this.myPlayerId,
    required this.isOnline,
    required this.difficulty,
  });

  final GameState state;
  final String myPlayerId;
  final bool isOnline;
  final Difficulty difficulty;

  Player? _playerById(String id) {
    for (final player in state.players) {
      if (player.id == id) return player;
    }
    return null;
  }

  List<Player> get _ordered {
    final ordered = <Player>[];
    for (final id in state.rankings) {
      final player = _playerById(id);
      if (player != null && !ordered.contains(player)) ordered.add(player);
    }
    for (final player in state.players) {
      if (!ordered.contains(player)) ordered.add(player);
    }
    return ordered;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ordered = _ordered;
    final place = state.rankings.indexOf(myPlayerId) + 1;
    final rank = place > 0 ? place : ordered.indexWhere((p) => p.id == myPlayerId) + 1;
    final won = state.winnerId == myPlayerId;
    final mine = _playerById(myPlayerId);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Results'),
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: theme.dividerColor),
              ),
              child: Column(
                children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 850),
                    curve: Curves.elasticOut,
                    builder: (context, value, child) => Transform.scale(scale: value, child: child),
                    child: Container(
                      width: 66,
                      height: 66,
                      decoration: BoxDecoration(
                        color: won ? theme.colorScheme.primary : theme.colorScheme.onSurface.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Icon(
                        won ? Icons.emoji_events_outlined : Icons.flag_outlined,
                        size: 32,
                        color: won ? Colors.white : theme.colorScheme.onSurface.withOpacity(0.6),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(
                    won ? 'Victory' : 'Match complete',
                    style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    rank > 0
                        ? 'You finished #$rank of ${ordered.length}'
                        : '${ordered.length}-player match finished',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurface.withOpacity(0.62),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _MiniStat(label: 'Tokens home', value: '${mine?.finished ?? 0}/4'),
                      _MiniStat(label: 'Mode', value: '${state.players.length} player'),
                      _MiniStat(label: 'Rounds', value: '${state.seq}'),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            SectionCard(
              title: 'Final standings',
              child: Column(
                children: [
                  for (var index = 0; index < ordered.length; index++)
                    _StandingRow(
                      place: index + 1,
                      player: ordered[index],
                      isYou: ordered[index].id == myPlayerId,
                      isWinner: ordered[index].id == state.winnerId,
                    ),
                ],
              ),
            ),
            const SizedBox(height: 20),
            AppButton(
              label: isOnline ? 'Find another online match' : 'Play another AI game',
              icon: Icons.refresh,
              onPressed: () => _playAgain(context),
            ),
            const SizedBox(height: 10),
            AppButton(
              label: 'Back to dashboard',
              secondary: true,
              onPressed: () => Navigator.of(context).popUntil((route) => route.isFirst),
            ),
            if (isOnline) ...[
              const SizedBox(height: 12),
              Text(
                'Online results have been saved to your profile and history.',
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurface.withOpacity(0.5),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  void _playAgain(BuildContext context) {
    if (isOnline) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => OnlineScreen(initialMode: state.mode, autoMatch: true)),
      );
      return;
    }
    final app = context.read<AppState>();
    final name = app.user?.displayName ?? 'You';
    final newState = createGame(
      id: const Uuid().v4(),
      mode: state.mode,
      players: [
        PlayerInit(id: 'you', name: name),
        for (var i = 1; i < state.players.length; i++)
          PlayerInit(id: 'ai:$i', name: 'Bot $i', isAI: true, difficulty: difficulty),
      ],
    );
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => GameScreen(
          mode: state.mode,
          local: LocalGameLaunch(state: newState, difficulty: difficulty),
        ),
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(value, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurface.withOpacity(0.55)),
        ),
      ],
    );
  }
}

class _StandingRow extends StatelessWidget {
  const _StandingRow({
    required this.place,
    required this.player,
    required this.isYou,
    required this.isWinner,
  });

  final int place;
  final Player player;
  final bool isYou;
  final bool isWinner;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: isWinner ? theme.colorScheme.primary : theme.colorScheme.surface,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: isWinner ? theme.colorScheme.primary : theme.dividerColor),
            ),
            child: Text(
              '$place',
              style: theme.textTheme.labelMedium?.copyWith(
                color: isWinner ? Colors.white : theme.colorScheme.onSurface,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: parseHexColor(player.color), shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              isYou ? '${player.name} (you)' : player.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: isYou || isWinner ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          if (player.isAI)
            Text(
              'AI',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurface.withOpacity(0.45),
              ),
            )
          else
            Text(
              '${player.finished}/4',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurface.withOpacity(0.55),
              ),
            ),
        ],
      ),
    );
  }
}

Color parseHexColor(String hex) {
  final value = hex.replaceFirst('#', '');
  final normalized = value.length == 6 ? 'FF$value' : value;
  return Color(int.tryParse(normalized, radix: 16) ?? 0xFF356AC3);
}
