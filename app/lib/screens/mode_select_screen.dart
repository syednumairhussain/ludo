import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../engine/types.dart';
import '../widgets/section_card.dart';
import 'create_room_screen.dart';
import 'how_to_play_screen.dart';
import 'join_room_screen.dart';
import 'online_screen.dart';
import 'play_with_ai_screen.dart';

class ModeSelectScreen extends StatelessWidget {
  const ModeSelectScreen({super.key, required this.mode});

  final BoardMode mode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final offline = context.watch<AppState>().isOfflineSession;
    final title = mode == BoardMode.four ? '4 Player Classic' : '6 Player Hexagon';
    final description = mode == BoardMode.four
        ? 'A 52-square cross board for four players. Move all four tokens from your yard to the centre before the others.'
        : 'A dedicated 60-square hexagonal board for six players, with its own start squares, safe squares and home columns.';

    return Scaffold(
      appBar: AppBar(title: const Text('Choose a match')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Text(
                  description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withOpacity(0.65),
                    height: 1.45,
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _Fact(icon: Icons.groups_outlined, text: '${mode.value} players'),
                    const SizedBox(width: 16),
                    _Fact(icon: Icons.timer_outlined, text: '15–30 min'),
                    const SizedBox(width: 16),
                    _Fact(icon: Icons.smart_toy_outlined, text: 'AI or humans'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _Option(
            icon: Icons.smart_toy_outlined,
            title: 'Play with AI',
            subtitle: 'Offline match against easy, medium or hard bots.',
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => PlayWithAiScreen(initialMode: mode)),
            ),
          ),
          if (!offline) ...[
            const SizedBox(height: 10),
            _Option(
              icon: Icons.bolt_outlined,
              title: 'Quick match',
              subtitle: 'Join the online queue and get matched with other players.',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => OnlineScreen(initialMode: mode, autoMatch: true)),
              ),
            ),
            const SizedBox(height: 10),
            _Option(
              icon: Icons.lock_outline,
              title: 'Create a private room',
              subtitle: 'Share a six-character code with friends, or fill empty seats with bots.',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => CreateRoomScreen(initialMode: mode)),
              ),
            ),
            const SizedBox(height: 10),
            _Option(
              icon: Icons.key_outlined,
              title: 'Join with a code',
              subtitle: 'Enter the code a host shared with you.',
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const JoinRoomScreen()),
              ),
            ),
          ] else ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: theme.colorScheme.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: theme.dividerColor),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 18, color: theme.colorScheme.onSurface.withOpacity(0.55)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Online rooms need an account and a running server. Offline AI matches work without either.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurface.withOpacity(0.65),
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const HowToPlayScreen()),
            ),
            icon: const Icon(Icons.menu_book_outlined, size: 18),
            label: const Text('How to play'),
          ),
        ],
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 15, color: theme.colorScheme.onSurface.withOpacity(0.55)),
        const SizedBox(width: 5),
        Text(
          text,
          style: theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurface.withOpacity(0.65)),
        ),
      ],
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: theme.colorScheme.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.dividerColor),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: theme.colorScheme.primary.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: theme.colorScheme.primary, size: 22),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurface.withOpacity(0.62),
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: theme.colorScheme.onSurface.withOpacity(0.45)),
            ],
          ),
        ),
      ),
    );
  }
}
