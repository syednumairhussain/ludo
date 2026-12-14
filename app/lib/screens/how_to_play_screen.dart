import 'package:flutter/material.dart';

import '../widgets/section_card.dart';

class HowToPlayScreen extends StatelessWidget {
  const HowToPlayScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('How to play')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'The goal',
                  style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                Text(
                  'Move all four of your tokens from your yard, around the track, and into your home column. '
                  'The first player to bring every token home wins.',
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.5),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _ModeBox(seats: 4, label: '4 Player Classic'),
                    const SizedBox(width: 10),
                    _ModeBox(seats: 6, label: '6 Player Hexagon'),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Turn basics',
            child: Column(
              children: const [
                _Rule(
                  number: 1,
                  title: 'Roll the dice',
                  body: 'On your turn, roll once. If you roll a six you may roll again after your move.',
                ),
                _Rule(
                  number: 2,
                  title: 'Leave the yard',
                  body: 'A token leaves your yard only when you roll a six. Place it on your coloured start square.',
                ),
                _Rule(
                  number: 3,
                  title: 'Choose a token',
                  body: 'Tap any highlighted token. Only legal moves are shown, so every token you can tap can move.',
                ),
                _Rule(
                  number: 4,
                  title: 'Move clockwise',
                  body: 'Tokens travel around the ring in the same direction, then turn into their own home column.',
                  last: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Capturing and safety',
            child: Column(
              children: const [
                _Rule(
                  number: 1,
                  title: 'Land on an opponent',
                  body: 'If you finish your move on a square holding one opponent token, it is sent back to its yard. '
                      'You then get another roll.',
                ),
                _Rule(
                  number: 2,
                  title: 'Safe squares',
                  body: 'Squares marked with a star, and every coloured start square, are safe. '
                      'Under the default rules a token on a safe square cannot be captured.',
                ),
                _Rule(
                  number: 3,
                  title: 'Stacking',
                  body: 'Two or more of your own tokens may share a square. A blockade rule is available in custom rules '
                      'but is off by default.',
                ),
                _Rule(
                  number: 4,
                  title: 'No capture in the home column',
                  body: 'Once a token enters its own home column it cannot be captured. The home column is a race to the centre.',
                  last: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Sixes',
            child: const Column(
              children: [
                _Rule(
                  number: 1,
                  title: 'Six means another turn',
                  body: 'Rolling a six gives you an extra roll after you finish your move.',
                ),
                _Rule(
                  number: 2,
                  title: 'Three in a row forfeits',
                  body: 'If you roll three sixes in a row, your turn ends immediately and the streak resets. '
                      'The third six is not played.',
                  last: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Finishing the game',
            child: const Column(
              children: [
                _Rule(
                  number: 1,
                  title: 'Exact roll to finish',
                  body: 'A token needs the exact number to reach the final home square. If the roll would overshoot, '
                      'that token cannot move.',
                ),
                _Rule(
                  number: 2,
                  title: 'First home wins',
                  body: 'The first player to bring all four tokens home wins and takes first place.',
                ),
                _Rule(
                  number: 3,
                  title: 'Everyone keeps playing',
                  body: 'The match continues until only one player has unfinished tokens. '
                      'That last player takes the final place in the standings.',
                ),
                _Rule(
                  number: 4,
                  title: 'Leaving an online match',
                  body: 'If you leave or disconnect for longer than the reconnect grace period, a medium bot takes over '
                      'your seat so the other players can finish. Your result still counts.',
                  last: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'The 6 player board',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'The six player mode uses its own hexagonal board, not a stretched four player board.',
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.45),
                ),
                const SizedBox(height: 10),
                const _Bullet(text: '60 squares around the hexagon, 59 steps before the home column.'),
                const _Bullet(text: 'Six start squares every 10 cells, with safe squares every 5 cells.'),
                const _Bullet(text: 'Home columns run along the six spokes to a shared centre.'),
                const _Bullet(text: 'Every player still has four tokens and needs exact rolls to finish.'),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'AI and online play',
            child: const Column(
              children: [
                _Rule(
                  number: 1,
                  title: 'AI only uses legal moves',
                  body: 'Bots see the same board as you. Easy bots favour simple moves, medium bots value safety, '
                      'and hard bots weigh captures, danger and progress.',
                ),
                _Rule(
                  number: 2,
                  title: 'The server is authoritative online',
                  body: 'In online games the server rolls the dice and validates every move. '
                      'The app never sends a dice value.',
                ),
                _Rule(
                  number: 3,
                  title: 'Reconnects are supported',
                  body: 'If the connection drops, reopen the app and your active match is restored while the grace period lasts.',
                  last: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Settings allow a few rule variations, such as blockades and capture on safe squares. '
            'The defaults above match the standard game.',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurface.withOpacity(0.5),
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

class _Rule extends StatelessWidget {
  const _Rule({
    required this.number,
    required this.title,
    required this.body,
    this.last = false,
  });

  final int number;
  final String title;
  final String body;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withOpacity(0.1),
              borderRadius: BorderRadius.circular(7),
            ),
            child: Text(
              '$number',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w700,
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
                  style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                Text(
                  body,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withOpacity(0.65),
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Container(
              width: 4,
              height: 4,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface.withOpacity(0.68),
                height: 1.45,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeBox extends StatelessWidget {
  const _ModeBox({required this.seats, required this.label});

  final int seats;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: theme.colorScheme.onSurface.withOpacity(0.04),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: theme.dividerColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '$seats players',
              style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurface.withOpacity(0.55),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
