import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../engine/game_engine.dart';
import '../engine/types.dart';
import '../models/user.dart';
import '../widgets/avatar.dart';
import '../widgets/section_card.dart';
import 'history_screen.dart';
import 'friends_screen.dart';
import 'leaderboard_screen.dart';
import 'mode_select_screen.dart';
import 'online_screen.dart';
import 'play_with_ai_screen.dart';
import 'profile_screen.dart';
import 'settings_screen.dart';
import 'game_screen.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    final app = context.read<AppState>();
    if (!app.isSignedIn || app.isOfflineSession) return;
    setState(() => _loading = true);
    try {
      await app.refreshProfile();
    } catch (_) {
      // Offline: keep the cached profile visible.
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, dynamic>? _resumePayload(AppState app) {
    final saved = app.storage.readLocalGame();
    if (saved == null) return null;
    final stateMap = saved['state'];
    if (stateMap is! Map) return null;
    try {
      final state = GameState.fromJson(Map<String, dynamic>.from(stateMap));
      if (state.phase == GamePhase.finished) return null;
      return saved;
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final user = app.user;
    final theme = Theme.of(context);
    final resume = _resumePayload(app);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ludo'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _refresh,
            icon: _loading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
          ),
          IconButton(
            tooltip: 'Settings',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsScreen()),
            ),
            icon: const Icon(Icons.settings_outlined),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            if (user != null)
              SectionCard(
                onTap: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const ProfileScreen()),
                ),
                child: Row(
                  children: [
                    InitialsAvatar(name: user.displayName, size: 52, seed: user.username.length),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Hi, ${user.displayName}',
                            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            user.isGuest
                                ? 'Guest session'
                                : '@${user.username} · ${_rankLabel(user.stats, user.isAdmin)}',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurface.withOpacity(0.6),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right),
                  ],
                ),
              ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: StatTile(label: 'Games', value: '${user?.stats.gamesPlayed ?? 0}', icon: Icons.grid_view_rounded)),
                const SizedBox(width: 10),
                Expanded(child: StatTile(label: 'Wins', value: '${user?.stats.gamesWon ?? 0}', icon: Icons.emoji_events_outlined)),
                const SizedBox(width: 10),
                Expanded(child: StatTile(label: 'Win rate', value: '${(user?.stats.winRate ?? 0).toStringAsFixed(0)}%', icon: Icons.trending_up)),
              ],
            ),
            if (user?.isGuest == true) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.dividerColor),
                ),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, size: 18, color: theme.colorScheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Guest progress is not saved to the leaderboard. Create a free account to keep your record.',
                        style: theme.textTheme.bodySmall?.copyWith(height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            if (resume != null) ...[
              const SizedBox(height: 14),
              _ResumeCard(
                payload: resume,
                onResume: () => _resumeGame(context, resume),
                onDiscard: () async {
                  await app.storage.saveLocalGame(null);
                  setState(() {});
                },
              ),
            ],
            const SizedBox(height: 22),
            Text('Play', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            _ModeCard(
              title: '4 Player Classic',
              subtitle: 'The traditional cross board. First to bring all four tokens home wins.',
              seatCount: 4,
              onTap: () => _openModeSelect(context, BoardMode.four),
            ),
            const SizedBox(height: 12),
            _ModeCard(
              title: '6 Player Hexagon',
              subtitle: 'A dedicated hexagonal track with six seats, built for busy tables.',
              seatCount: 6,
              onTap: () => _openModeSelect(context, BoardMode.six),
            ),
            const SizedBox(height: 22),
            Text('More', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            _ActionGrid(
              items: [
                _ActionItem(
                  icon: Icons.smart_toy_outlined,
                  label: 'Play with AI',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const PlayWithAiScreen()),
                  ),
                ),
                if (!app.isOfflineSession) ...[
                  _ActionItem(
                    icon: Icons.public,
                    label: 'Online',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const OnlineScreen()),
                    ),
                  ),
                  _ActionItem(
                    icon: Icons.group_outlined,
                    label: 'Friends',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const FriendsScreen()),
                    ),
                  ),
                  _ActionItem(
                    icon: Icons.leaderboard_outlined,
                    label: 'Leaderboard',
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(builder: (_) => const LeaderboardScreen()),
                    ),
                  ),
                ],
                _ActionItem(
                  icon: Icons.history,
                  label: 'History',
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const HistoryScreen()),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _openModeSelect(BuildContext context, BoardMode mode) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => ModeSelectScreen(mode: mode)),
    );
  }

  String _rankLabel(UserStats stats, bool isAdmin) {
    if (isAdmin) return 'Administrator';
    if (stats.gamesPlayed == 0) return 'New player';
    if (stats.winRate >= 60) return 'Strong player';
    if (stats.winRate >= 40) return 'Regular player';
    return 'Learning the board';
  }

  Future<void> _resumeGame(BuildContext context, Map<String, dynamic> payload) async {
    final app = context.read<AppState>();
    final stateMap = payload['state'] as Map;
    final state = GameState.fromJson(Map<String, dynamic>.from(stateMap));
    final difficulty = Difficulty.parse(payload['difficulty'] as String?);
    await app.storage.saveLocalGame(null);
    if (!context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => GameScreen(
          mode: state.mode,
          local: LocalGameLaunch(state: state, difficulty: difficulty),
        ),
      ),
    );
    if (mounted) setState(() {});
  }
}

class _ResumeCard extends StatelessWidget {
  const _ResumeCard({required this.payload, required this.onResume, required this.onDiscard});

  final Map<String, dynamic> payload;
  final VoidCallback onResume;
  final VoidCallback onDiscard;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stateMap = payload['state'] as Map;
    final state = GameState.fromJson(Map<String, dynamic>.from(stateMap));
    final turn = finishedCount(state.currentPlayer, state.mode);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.primary.withOpacity(0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.play_circle_outline, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Continue your ${state.mode.value}-player game',
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${state.currentPlayer.name} to play · ${turn}/4 tokens home',
            style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurface.withOpacity(0.65)),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onResume,
                  icon: const Icon(Icons.play_arrow_rounded, size: 18),
                  label: const Text('Resume'),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: onDiscard,
                child: const Text('Discard'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ModeCard extends StatelessWidget {
  const _ModeCard({
    required this.title,
    required this.subtitle,
    required this.seatCount,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final int seatCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.dividerColor),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 54,
                height: 54,
                child: _BoardThumb(seats: seatCount),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurface.withOpacity(0.65),
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, color: theme.colorScheme.onSurface.withOpacity(0.5)),
            ],
          ),
        ),
      ),
    );
  }
}

class _BoardThumb extends StatelessWidget {
  const _BoardThumb({required this.seats});

  final int seats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = List.generate(seats, (i) => AppColors.seat(i));
    if (seats == 4) {
      return Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: theme.dividerColor),
        ),
        padding: const EdgeInsets.all(6),
        child: Column(
          children: [
            for (var row = 0; row < 2; row++)
              Expanded(
                child: Row(
                  children: [
                    for (var col = 0; col < 2; col++)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Container(
                            decoration: BoxDecoration(
                              color: colors[row * 2 + col],
                              borderRadius: BorderRadius.circular(3),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: theme.dividerColor),
      ),
      padding: const EdgeInsets.all(6),
      child: Stack(
        alignment: Alignment.center,
        children: [
          for (var i = 0; i < 6; i++)
            Transform.rotate(
              angle: i * 3.14159 / 3,
              child: Align(
                alignment: Alignment.topCenter,
                child: Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: colors[i], shape: BoxShape.circle),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ActionGrid extends StatelessWidget {
  const _ActionGrid({required this.items});

  final List<_ActionItem> items;

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 2.4,
      children: items,
    );
  }
}

class _ActionItem extends StatelessWidget {
  const _ActionItem({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: theme.dividerColor),
          ),
          child: Row(
            children: [
              Icon(icon, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
