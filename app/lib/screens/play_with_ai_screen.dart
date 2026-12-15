import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';

import '../core/app_state.dart';
import '../engine/game_engine.dart';
import '../engine/types.dart';
import '../widgets/app_button.dart';
import '../widgets/app_text_field.dart';
import '../widgets/section_card.dart';
import 'game_screen.dart';

class PlayWithAiScreen extends StatefulWidget {
  const PlayWithAiScreen({super.key, this.initialMode = BoardMode.four});

  final BoardMode initialMode;

  @override
  State<PlayWithAiScreen> createState() => _PlayWithAiScreenState();
}

class _PlayWithAiScreenState extends State<PlayWithAiScreen> {
  late BoardMode _mode = widget.initialMode;
  int _count = 4;
  Difficulty _difficulty = Difficulty.medium;
  final _name = TextEditingController();

  int get _playerCount => _mode == BoardMode.six ? 6 : _count;

  @override
  void initState() {
    super.initState();
    final app = context.read<AppState>();
    _name.text = app.user?.displayName ?? 'You';
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _start() {
    final humanName = _name.text.trim().isEmpty ? 'You' : _name.text.trim();
    final state = createGame(
      id: const Uuid().v4(),
      mode: _mode,
      players: [
        PlayerInit(id: 'you', name: humanName),
        for (var i = 1; i < _playerCount; i++)
          PlayerInit(
            id: 'ai:$i',
            name: 'Bot $i',
            isAI: true,
            difficulty: _difficulty,
          ),
      ],
    );
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => GameScreen(
          mode: _mode,
          local: LocalGameLaunch(state: state, difficulty: _difficulty),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Play with AI')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          SectionCard(
            title: 'Board',
            child: Column(
              children: [
                _ChoiceRow(
                  selected: _mode == BoardMode.four,
                  title: 'Classic',
                  subtitle: 'Cross board',
                  icon: Icons.grid_view_rounded,
                  onTap: () => setState(() => _mode = BoardMode.four),
                ),
                const SizedBox(height: 8),
                _ChoiceRow(
                  selected: _mode == BoardMode.six,
                  title: 'Hexagon',
                  subtitle: 'Six seats',
                  icon: Icons.hexagon_outlined,
                  onTap: () => setState(() => _mode = BoardMode.six),
                ),
              ],
            ),
          ),
          if (_mode == BoardMode.four) ...[
            const SizedBox(height: 14),
            SectionCard(
              title: 'Players',
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 2, label: Text('2'), icon: Icon(Icons.person_outline)),
                  ButtonSegment(value: 4, label: Text('4'), icon: Icon(Icons.groups_outlined)),
                ],
                selected: {_count},
                onSelectionChanged: (value) => setState(() => _count = value.first),
              ),
            ),
          ],
          const SizedBox(height: 14),
          SectionCard(
            title: 'Difficulty',
            child: Column(
              children: [
                _DifficultyRow(
                  difficulty: Difficulty.easy,
                  selected: _difficulty == Difficulty.easy,
                  description: 'Relaxed',
                  onTap: () => setState(() => _difficulty = Difficulty.easy),
                ),
                const SizedBox(height: 8),
                _DifficultyRow(
                  difficulty: Difficulty.medium,
                  selected: _difficulty == Difficulty.medium,
                  description: 'Balanced',
                  onTap: () => setState(() => _difficulty = Difficulty.medium),
                ),
                const SizedBox(height: 8),
                _DifficultyRow(
                  difficulty: Difficulty.hard,
                  selected: _difficulty == Difficulty.hard,
                  description: 'Calculating',
                  onTap: () => setState(() => _difficulty = Difficulty.hard),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Your name',
            child: AppTextField(
              label: 'Shown on the board',
              controller: _name,
              maxLength: 30,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _start(),
            ),
          ),
          const SizedBox(height: 20),
          AppButton(
            label: 'Start $_playerCount-player game',
            icon: Icons.play_arrow_rounded,
            onPressed: _start,
          ),
        ],
      ),
    );
  }
}

class _ChoiceRow extends StatelessWidget {
  const _ChoiceRow({
    required this.selected,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.onTap,
  });

  final bool selected;
  final String title;
  final String subtitle;
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        decoration: BoxDecoration(
          color: selected ? theme.colorScheme.primary.withOpacity(0.07) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? theme.colorScheme.primary : theme.dividerColor,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, color: selected ? theme.colorScheme.primary : theme.colorScheme.onSurface.withOpacity(0.6)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  Text(
                    subtitle,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurface.withOpacity(0.55),
                    ),
                  ),
                ],
              ),
            ),
            if (selected) Icon(Icons.check_circle, size: 20, color: theme.colorScheme.primary),
          ],
        ),
      ),
    );
  }
}

class _DifficultyRow extends StatelessWidget {
  const _DifficultyRow({
    required this.difficulty,
    required this.selected,
    required this.description,
    required this.onTap,
  });

  final Difficulty difficulty;
  final bool selected;
  final String description;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: selected ? theme.colorScheme.primary.withOpacity(0.07) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? theme.colorScheme.primary : theme.dividerColor,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(difficulty.label, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 2),
                  Text(
                    description,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurface.withOpacity(0.55),
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
            if (selected) Icon(Icons.check_circle, size: 20, color: theme.colorScheme.primary),
          ],
        ),
      ),
    );
  }
}
