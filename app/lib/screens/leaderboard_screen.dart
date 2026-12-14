import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../widgets/avatar.dart';
import '../widgets/loading.dart';
import '../widgets/section_card.dart';

class LeaderboardScreen extends StatefulWidget {
  const LeaderboardScreen({super.key});

  @override
  State<LeaderboardScreen> createState() => _LeaderboardScreenState();
}

class _LeaderboardScreenState extends State<LeaderboardScreen> {
  String _period = 'all';
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _entries = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final app = context.read<AppState>();
    try {
      final payload = await app.api.get('/leaderboard', query: {
        'period': _period,
        'limit': '50',
      });
      final entries = payload['entries'];
      if (!mounted) return;
      setState(() {
        _entries = entries is List
            ? entries.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : const [];
        _loading = false;
      });
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not load the leaderboard';
        _loading = false;
      });
    }
  }

  void _select(String period) {
    if (_period == period) return;
    setState(() => _period = period);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final app = context.watch<AppState>();
    final myId = app.user?.id;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Leaderboard'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            Row(
              children: [
                Expanded(
                  child: _PeriodButton(
                    label: 'All time',
                    selected: _period == 'all',
                    onTap: () => _select('all'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _PeriodButton(
                    label: 'Last 7 days',
                    selected: _period == 'weekly',
                    onTap: () => _select('weekly'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: LoadingView(message: 'Loading rankings…'),
              )
            else if (_error != null)
              ErrorView(message: _error!, onRetry: _load)
            else if (_entries.isEmpty)
              const EmptyState(
                title: 'No ranked players yet',
                message: 'Finish an online match to appear on the leaderboard.',
                icon: Icons.leaderboard_outlined,
              )
            else ...[
              SectionCard(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                child: Column(
                  children: [
                    for (var index = 0; index < _entries.length; index++)
                      _EntryRow(
                        entry: _entries[index],
                        fallbackRank: index + 1,
                        isYou: myId != null && _entries[index]['id'] == myId,
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Text(
                _period == 'all'
                    ? 'Ranked by total wins, then games played and best streak.'
                    : 'Ranked by wins in finished online games during the last seven days.',
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurface.withOpacity(0.5),
                  height: 1.4,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PeriodButton extends StatelessWidget {
  const _PeriodButton({required this.label, required this.selected, required this.onTap});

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
        padding: const EdgeInsets.symmetric(vertical: 11),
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

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.fallbackRank, required this.isYou});

  final Map<String, dynamic> entry;
  final int fallbackRank;
  final bool isYou;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rank = (entry['rank'] as num?)?.toInt() ?? fallbackRank;
    final name = entry['displayName'] as String? ?? entry['username'] as String? ?? 'Player';
    final username = entry['username'] as String? ?? '';
    final stats = entry['stats'] is Map ? Map<String, dynamic>.from(entry['stats'] as Map) : const <String, dynamic>{};
    final games = (stats['gamesPlayed'] as num?)?.toInt() ?? 0;
    final wins = (stats['gamesWon'] as num?)?.toInt() ?? 0;
    final winRate = (stats['winRate'] as num?)?.toDouble() ?? 0;
    final podium = rank <= 3;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      decoration: BoxDecoration(
        color: isYou ? theme.colorScheme.primary.withOpacity(0.06) : Colors.transparent,
        borderRadius: BorderRadius.circular(9),
        border: isYou ? Border.all(color: theme.colorScheme.primary.withOpacity(0.35)) : null,
      ),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: podium ? theme.colorScheme.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: podium ? theme.colorScheme.primary : theme.dividerColor,
              ),
            ),
            child: Text(
              '$rank',
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: podium ? Colors.white : theme.colorScheme.onSurface.withOpacity(0.7),
              ),
            ),
          ),
          const SizedBox(width: 10),
          InitialsAvatar(name: name, size: 34, seed: rank),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        isYou ? '$name (you)' : name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: isYou ? FontWeight.w700 : FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                Text(
                  username.isEmpty ? '$games games' : '@$username · $games games',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurface.withOpacity(0.55),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '$wins',
                style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
              ),
              Text(
                '${winRate.toStringAsFixed(0)}% wins',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurface.withOpacity(0.5),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
