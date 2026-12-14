import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../widgets/loading.dart';
import '../widgets/section_card.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  static const int _pageSize = 20;
  String _filter = 'online';
  bool _loading = true;
  String? _error;
  int _page = 1;
  int _total = 0;
  List<Map<String, dynamic>> _games = const [];
  List<Map<String, dynamic>> _local = const [];

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    _local = app.storage.readLocalHistory();
    if (app.isOfflineSession) {
      _filter = 'offline';
      _loading = false;
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  Future<void> _load({bool more = false}) async {
    final app = context.read<AppState>();
    if (!more) {
      setState(() {
        _loading = true;
        _error = null;
        _page = 1;
      });
    }
    try {
      final payload = await app.api.get('/me/history', query: {
        'page': '${more ? _page + 1 : 1}',
        'limit': '$_pageSize',
      });
      final games = payload['games'];
      if (!mounted) return;
      setState(() {
        final incoming = games is List
            ? games.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
            : const <Map<String, dynamic>>[];
        _games = more ? [..._games, ...incoming] : incoming;
        _page = more ? _page + 1 : 1;
        _total = (payload['total'] as num?)?.toInt() ?? _games.length;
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
        _error = 'Could not load your match history';
        _loading = false;
      });
    }
  }

  void _refreshLocal() {
    setState(() => _local = context.read<AppState>().storage.readLocalHistory());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final offline = context.watch<AppState>().isOfflineSession;
    final items = _filter == 'online' ? _games : _local;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Match history'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: () {
              _refreshLocal();
              if (!offline) _load();
            },
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          _refreshLocal();
          if (!offline) await _load();
        },
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            Row(
              children: [
                if (!offline) ...[
                  Expanded(
                    child: _FilterButton(
                      label: 'Online',
                      selected: _filter == 'online',
                      onTap: () => setState(() => _filter = 'online'),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: _FilterButton(
                    label: 'Offline',
                    selected: _filter == 'offline',
                    onTap: () => setState(() => _filter = 'offline'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_filter == 'online' && _loading && _games.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 48),
                child: LoadingView(message: 'Loading your matches…'),
              )
            else if (_filter == 'online' && _error != null && _games.isEmpty)
              ErrorView(message: _error!, onRetry: _load)
            else if (items.isEmpty)
              EmptyState(
                title: _filter == 'online' ? 'No online matches yet' : 'No offline matches yet',
                message: _filter == 'online'
                    ? 'Play a quick match or join a room and the result will appear here.'
                    : 'Games against the AI are saved on this device.',
                icon: Icons.history,
              )
            else ...[
              if (_filter == 'online' && _error != null) ...[
                _ErrorBanner(message: _error!, onRetry: _load),
                const SizedBox(height: 12),
              ],
              SectionCard(
                padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                child: Column(
                  children: [
                    if (_filter == 'online')
                      for (final game in items) _OnlineRow(game: game)
                    else
                      for (final game in items) _LocalRow(game: game),
                  ],
                ),
              ),
              if (_filter == 'online' && _games.length < _total) ...[
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _loading ? null : () => _load(more: true),
                  icon: const Icon(Icons.expand_more, size: 18),
                  label: Text(_loading ? 'Loading…' : 'Load more'),
                ),
              ],
              const SizedBox(height: 14),
              Text(
                _filter == 'online'
                    ? 'Online results are stored on your account. $_total match${_total == 1 ? '' : 'es'} recorded.'
                    : 'Offline results are stored on this device only.',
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

class _FilterButton extends StatelessWidget {
  const _FilterButton({required this.label, required this.selected, required this.onTap});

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

class _OnlineRow extends StatelessWidget {
  const _OnlineRow({required this.game});

  final Map<String, dynamic> game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mode = (game['mode'] as num?)?.toInt() ?? 4;
    final status = game['status'] as String? ?? 'finished';
    final rank = (game['rank'] as num?)?.toInt();
    final playerCount = (game['playerCount'] as num?)?.toInt() ?? mode;
    final winnerName = game['winnerName'] as String?;
    final finished = status == 'finished';
    final won = finished && rank == 1;

    return _RowShell(
      icon: won ? Icons.emoji_events_outlined : Icons.grid_view_rounded,
      highlight: won,
      title: '$mode-player match',
      subtitle: finished
          ? (rank == null
              ? (winnerName == null ? 'Finished' : 'Won by $winnerName')
              : 'Rank #$rank of $playerCount${winnerName == null ? '' : ' · won by $winnerName'}')
          : 'In progress',
      trailing: finished && rank != null ? '#$rank' : 'Live',
      trailingColor: won ? theme.colorScheme.primary : null,
      date: game['finishedAt'] as String? ?? game['createdAt'] as String?,
    );
  }
}

class _LocalRow extends StatelessWidget {
  const _LocalRow({required this.game});

  final Map<String, dynamic> game;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mode = (game['mode'] as num?)?.toInt() ?? 4;
    final players = (game['players'] as List? ?? []).whereType<String>().toList();
    final result = game['result'] as String? ?? 'loss';
    final rank = (game['rank'] as num?)?.toInt();
    final difficulty = game['difficulty'] as String?;
    final label = switch (result) {
      'win' => 'Win',
      'runnerUp' => 'Runner-up',
      _ => 'Loss',
    };
    final won = result == 'win';

    return _RowShell(
      icon: won ? Icons.emoji_events_outlined : Icons.smart_toy_outlined,
      highlight: won,
      title: '$mode-player vs AI',
      subtitle: players.isEmpty
          ? (difficulty == null ? label : '$label · $difficulty')
          : '$label · ${difficulty ?? 'AI'} · ${players.take(3).join(', ')}${players.length > 3 ? '…' : ''}',
      trailing: rank == null ? label : '#$rank',
      trailingColor: won ? theme.colorScheme.primary : null,
      date: game['date'] as String?,
    );
  }
}

class _RowShell extends StatelessWidget {
  const _RowShell({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    this.trailingColor,
    this.highlight = false,
    this.date,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String trailing;
  final Color? trailingColor;
  final bool highlight;
  final String? date;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: highlight ? theme.colorScheme.primary.withOpacity(0.1) : theme.colorScheme.onSurface.withOpacity(0.05),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(
              icon,
              size: 19,
              color: highlight ? theme.colorScheme.primary : theme.colorScheme.onSurface.withOpacity(0.6),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurface.withOpacity(0.58),
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  _formatDate(date),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurface.withOpacity(0.42),
                    fontSize: 10,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            trailing,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: trailingColor ?? theme.colorScheme.onSurface.withOpacity(0.7),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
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
              message,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _formatDate(String? raw) {
  if (raw == null) return 'Date unknown';
  final parsed = DateTime.tryParse(raw);
  if (parsed == null) return 'Date unknown';
  final local = parsed.toLocal();
  final minute = local.minute.toString().padLeft(2, '0');
  final hour = local.hour.toString().padLeft(2, '0');
  return '${local.day} ${_months[local.month - 1]} ${local.year} · $hour:$minute';
}
