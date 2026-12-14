import 'package:flutter/material.dart';

import '../core/config.dart';
import '../widgets/section_card.dart';
import 'splash_screen.dart';

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('About')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
        children: [
          Column(
            children: [
              const BrandMark(size: 78),
              const SizedBox(height: 16),
              Text(
                AppConfig.appName,
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                AppConfig.tagline,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurface.withOpacity(0.6),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Version ${AppConfig.version}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurface.withOpacity(0.45),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          SectionCard(
            title: 'About the game',
            child: Text(
              'Ludo is a turn-based board game for four or six players. This app includes the classic '
              'cross board, a dedicated hexagonal board, offline matches against rule-based AI, and online '
              'play with private rooms, matchmaking and reconnection support.\n\n'
              'Everything is a game of luck and timing: roll the dice, move legally, protect your tokens and '
              'bring all four home before your opponents.',
              style: theme.textTheme.bodySmall?.copyWith(height: 1.55),
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Fair play',
            child: Column(
              children: const [
                _InfoRow(
                  icon: Icons.verified_user_outlined,
                  title: 'Server-authoritative online games',
                  body: 'Online dice rolls are generated on the server and every move is validated against the rules.',
                ),
                _InfoRow(
                  icon: Icons.smart_toy_outlined,
                  title: 'AI without cheating',
                  body: 'Bots only choose from the same legal moves available to a human player. They never see hidden information.',
                ),
                _InfoRow(
                  icon: Icons.block_outlined,
                  title: 'No gambling',
                  body: 'There is no wagering, no real-money prizes and no loot boxes. Matches are played for fun and ranking.',
                  last: true,
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Privacy',
            child: Text(
              'Settings and offline game saves stay on this device. When you create an account or play online, '
              'your display name, username, email, match results and settings are stored on the game server so '
              'your profile, history and leaderboard position can sync.\n\n'
              'Guest accounts are temporary. Signing out of a guest session permanently discards access to that profile.\n\n'
              'You can report abusive players from the game menu. Reports include the reported account, the reason '
              'and any details you provide, and are visible to the game administrators.',
              style: theme.textTheme.bodySmall?.copyWith(height: 1.55),
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Technology',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _Bullet('Flutter app for Android and iOS'),
                const _Bullet('Node.js, Express and Socket.IO backend'),
                const _Bullet('PostgreSQL database with SQL migrations'),
                const _Bullet('Shared rules engine for offline and online play'),
                const _Bullet('Rule-based AI with easy, medium and hard levels'),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Support',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'If a match behaves unexpectedly, reopen the app to restore the session. Online matches keep '
                  'your seat for a short reconnect window before a bot takes over.\n\n'
                  'Use the match menu to resign or report a player. Administrators can review reports and ban accounts '
                  'that break the fair-play rules.',
                  style: theme.textTheme.bodySmall?.copyWith(height: 1.55),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => showLicensePage(
                    context: context,
                    applicationName: AppConfig.appName,
                    applicationVersion: AppConfig.version,
                  ),
                  icon: const Icon(Icons.description_outlined, size: 18),
                  label: const Text('Open source licenses'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Text(
            'Made by Syed Numair Hussain',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurface.withOpacity(0.55),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '© ${DateTime.now().year} Ludo. All rights reserved.',
            textAlign: TextAlign.center,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurface.withOpacity(0.45),
            ),
          ),
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.title,
    required this.body,
    this.last = false,
  });

  final IconData icon;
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
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary.withOpacity(0.08),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, size: 18, color: theme.colorScheme.primary),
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
  const _Bullet(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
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
              ),
            ),
          ),
        ],
      ),
    );
  }
}
