import 'package:flutter/material.dart';

import '../engine/types.dart';
import '../widgets/app_button.dart';
import '../widgets/section_card.dart';
import 'room_lobby_screen.dart';

class CreateRoomScreen extends StatefulWidget {
  const CreateRoomScreen({super.key, this.initialMode = BoardMode.four});

  final BoardMode initialMode;

  @override
  State<CreateRoomScreen> createState() => _CreateRoomScreenState();
}

class _CreateRoomScreenState extends State<CreateRoomScreen> {
  late BoardMode _mode = widget.initialMode;
  bool _public = false;
  bool _fillWithBots = false;
  Difficulty _difficulty = Difficulty.medium;

  void _create() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => RoomLobbyScreen.create(
          mode: _mode,
          visibility: _public ? 'public' : 'private',
          fillWithBots: _fillWithBots,
          difficulty: _difficulty,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Create a room')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          SectionCard(
            title: 'Board',
            child: Row(
              children: [
                Expanded(
                  child: _SelectTile(
                    title: '4 Player',
                    subtitle: 'Classic cross',
                    selected: _mode == BoardMode.four,
                    onTap: () => setState(() => _mode = BoardMode.four),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _SelectTile(
                    title: '6 Player',
                    subtitle: 'Hexagon',
                    selected: _mode == BoardMode.six,
                    onTap: () => setState(() => _mode = BoardMode.six),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Visibility',
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Public room'),
                  subtitle: const Text('Listed in the online room browser'),
                  value: _public,
                  onChanged: (value) => setState(() => _public = value),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Fill empty seats with bots'),
                  subtitle: const Text('Bots are added when you create the room'),
                  value: _fillWithBots,
                  onChanged: (value) => setState(() => _fillWithBots = value),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Bot difficulty',
            child: Row(
              children: [
                for (final difficulty in Difficulty.values) ...[
                  Expanded(
                    child: _SelectTile(
                      title: difficulty.label,
                      selected: _difficulty == difficulty,
                      onTap: () => setState(() => _difficulty = difficulty),
                    ),
                  ),
                  if (difficulty != Difficulty.values.last) const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 20),
          AppButton(
            label: 'Create ${_mode.value}-player room',
            icon: Icons.add,
            onPressed: _create,
          ),
          const SizedBox(height: 12),
          Text(
            'You will get a six-character room code to share. Empty seats are filled with medium bots when the match starts.',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurface.withOpacity(0.5),
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

class _SelectTile extends StatelessWidget {
  const _SelectTile({
    required this.title,
    this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? theme.colorScheme.primary.withOpacity(0.08) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? theme.colorScheme.primary : theme.dividerColor,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: 2),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurface.withOpacity(0.55),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
