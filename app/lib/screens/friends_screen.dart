import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../widgets/avatar.dart';
import '../widgets/section_card.dart';

/// Friends, friend requests and the in-app notification inbox.
class FriendsScreen extends StatefulWidget {
  const FriendsScreen({super.key});

  @override
  State<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends State<FriendsScreen> {
  final _username = TextEditingController();
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _notice;
  List<Map<String, dynamic>> _friends = const [];
  List<Map<String, dynamic>> _incoming = const [];
  List<Map<String, dynamic>> _outgoing = const [];
  List<Map<String, dynamic>> _notifications = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _username.dispose();
    super.dispose();
  }

  ApiClient get _api => context.read<AppState>().api;

  List<Map<String, dynamic>> _list(Object? value) => value is List
      ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList()
      : const <Map<String, dynamic>>[];

  Future<void> _load({bool silent = false}) async {
    final api = _api;
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait([
        api.get('/friends'),
        api.get('/me/notifications'),
      ]);
      if (!mounted) return;
      final friends = results[0];
      final notifications = results[1];
      setState(() {
        _friends = _list(friends['friends']);
        _incoming = _list(friends['incoming']);
        _outgoing = _list(friends['outgoing']);
        _notifications = _list(notifications['notifications']);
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
        _error = 'Could not load friends right now';
        _loading = false;
      });
    }
  }

  Future<void> _run(Future<void> Function(ApiClient api) action, {String? success}) async {
    if (_busy) return;
    final api = _api;
    setState(() {
      _busy = true;
      _error = null;
      _notice = null;
    });
    try {
      await action(api);
      if (!mounted) return;
      setState(() => _notice = success);
      await _load(silent: true);
    } on ApiException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Something went wrong, please try again');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addFriend() async {
    final username = _username.text.trim();
    if (username.length < 3) {
      setState(() => _error = 'Enter a username of at least 3 characters');
      return;
    }
    await _run((api) async {
      await api.post('/friends/requests', {'username': username});
      _username.clear();
    }, success: 'Friend request sent');
  }

  Future<void> _accept(String id) => _run(
        (api) async => api.post('/friends/requests/$id/accept'),
        success: 'Request accepted',
      );

  Future<void> _decline(String id) => _run(
        (api) async => api.post('/friends/requests/$id/decline'),
      );

  Future<void> _remove(String id) => _run(
        (api) async => api.delete('/friends/$id'),
        success: 'Removed',
      );

  Future<void> _markRead(String id) => _run(
        (api) async => api.post('/me/notifications/$id/read'),
      );

  Future<void> _markAllRead() => _run(
        (api) async => api.post('/me/notifications/read-all'),
        success: 'All notifications read',
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unread = _notifications.where((n) => n['read'] != true).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Friends'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _busy ? null : () => _load(),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: () => _load(),
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                children: [
                  if (_error != null)
                    _Banner(text: _error!, icon: Icons.error_outline, error: true),
                  if (_notice != null)
                    _Banner(text: _notice!, icon: Icons.check_circle_outline, error: false),
                  SectionCard(
                    title: 'Add a friend',
                    child: Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _username,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _addFriend(),
                            decoration: const InputDecoration(
                              hintText: 'username',
                              prefixIcon: Icon(Icons.person_add_alt_1_outlined),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: _busy ? null : _addFriend,
                          child: const Text('Send'),
                        ),
                      ],
                    ),
                  ),
                  if (_incoming.isNotEmpty || _outgoing.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    SectionCard(
                      title: 'Requests',
                      child: Column(
                        children: [
                          for (final request in _incoming)
                            _PersonRow(
                              data: request,
                              caption: 'Wants to be friends',
                              actions: [
                                _TinyButton(
                                  label: 'Accept',
                                  filled: true,
                                  onPressed: _busy ? null : () => _accept('${request['requestId']}'),
                                ),
                                _TinyButton(
                                  label: 'Decline',
                                  onPressed: _busy ? null : () => _decline('${request['requestId']}'),
                                ),
                              ],
                            ),
                          for (final request in _outgoing)
                            _PersonRow(
                              data: request,
                              caption: 'Request sent',
                              actions: [
                                _TinyButton(
                                  label: 'Cancel',
                                  onPressed: _busy ? null : () => _remove('${request['requestId']}'),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  SectionCard(
                    title: 'Friends (${_friends.length})',
                    child: _friends.isEmpty
                        ? Text(
                            'No friends yet. Send a request with a username above.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurface.withOpacity(0.6),
                            ),
                          )
                        : Column(
                            children: [
                              for (final friend in _friends)
                                _PersonRow(
                                  data: friend,
                                  caption: 'Friend',
                                  actions: [
                                    _TinyButton(
                                      label: 'Remove',
                                      onPressed: _busy ? null : () => _remove('${friend['requestId']}'),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 14),
                  SectionCard(
                    title: 'Notifications${unread > 0 ? ' ($unread new)' : ''}',
                    trailing: _notifications.isEmpty
                        ? null
                        : TextButton(
                            onPressed: _busy || unread == 0 ? null : _markAllRead,
                            child: const Text('Mark all read'),
                          ),
                    child: _notifications.isEmpty
                        ? Text(
                            'Nothing here yet. Match results and friend activity appear here.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurface.withOpacity(0.6),
                            ),
                          )
                        : Column(
                            children: [
                              for (final notification in _notifications)
                                _NotificationRow(
                                  notification: notification,
                                  onTap: notification['read'] == true || _busy
                                      ? null
                                      : () => _markRead('${notification['id']}'),
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
    );
  }
}

class _PersonRow extends StatelessWidget {
  const _PersonRow({required this.data, required this.caption, this.actions = const []});

  final Map<String, dynamic> data;
  final String caption;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final user = data['user'] is Map
        ? Map<String, dynamic>.from(data['user'] as Map)
        : const <String, dynamic>{};
    final name = user['displayName'] as String? ?? user['username'] as String? ?? 'Player';
    final username = user['username'] as String? ?? '';
    final wins = (user['gamesWon'] as num?)?.toInt() ?? 0;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          InitialsAvatar(name: name, size: 38, seed: username.length),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                Text(
                  username.isEmpty ? caption : '@$username · $wins wins',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurface.withOpacity(0.55),
                  ),
                ),
              ],
            ),
          ),
          ...actions,
        ],
      ),
    );
  }
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow({required this.notification, this.onTap});

  final Map<String, dynamic> notification;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final read = notification['read'] == true;
    final title = notification['title'] as String? ?? 'Notification';
    final body = notification['body'] as String? ?? '';

    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 2),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: read ? theme.dividerColor : theme.colorScheme.primary,
                  shape: BoxShape.circle,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: read ? FontWeight.w500 : FontWeight.w700,
                    ),
                  ),
                  if (body.isNotEmpty)
                    Text(
                      body,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurface.withOpacity(0.6),
                        height: 1.3,
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TinyButton extends StatelessWidget {
  const _TinyButton({required this.label, this.onPressed, this.filled = false});

  final String label;
  final VoidCallback? onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
      textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
    );
    if (filled) {
      return FilledButton(onPressed: onPressed, style: style, child: Text(label));
    }
    return OutlinedButton(onPressed: onPressed, style: style, child: Text(label));
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.text, required this.icon, required this.error});

  final String text;
  final IconData icon;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = error ? theme.colorScheme.error : theme.colorScheme.primary;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withOpacity(0.07),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withOpacity(0.35)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 17, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: theme.textTheme.bodySmall?.copyWith(color: color)),
          ),
        ],
      ),
    );
  }
}
