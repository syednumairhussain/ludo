import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../models/user.dart';
import '../widgets/app_button.dart';
import '../widgets/section_card.dart';
import 'about_screen.dart';
import 'how_to_play_screen.dart';
import 'sound_settings_screen.dart';
import 'welcome_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _busy = false;

  Future<void> _update(AppSettings next) async {
    final app = context.read<AppState>();
    await app.updateSettings(next);
  }

  Future<void> _editServer() async {
    final app = context.read<AppState>();
    final controller = TextEditingController(text: app.serverUrl);
    final value = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Server connection'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'API base URL',
                hintText: 'https://api.example.com',
              ),
              textInputAction: TextInputAction.done,
              onSubmitted: (text) => Navigator.of(dialogContext).pop(text),
            ),
            const SizedBox(height: 10),
            Text(
              'Use the address of your Ludo backend. For local development the Android emulator reaches the host at http://10.0.2.2:4000.',
              style: Theme.of(dialogContext).textTheme.labelSmall?.copyWith(height: 1.4),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(controller.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || !mounted) return;
    final trimmed = value.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a URL beginning with http:// or https://')),
      );
      return;
    }
    await app.updateServerUrl(trimmed);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Server address saved')),
    );
    setState(() {});
  }

  Future<void> _signOut() async {
    final app = context.read<AppState>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out?'),
        content: Text(
          app.isGuest
              ? 'This guest session will end and cannot be recovered.'
              : 'You can sign back in at any time. Your stats stay on your account.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.of(dialogContext).pop(true), child: const Text('Sign out')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    await app.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute<void>(builder: (_) => const WelcomeScreen()),
      (route) => false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final app = context.watch<AppState>();
    final settings = app.settings;
    final user = app.user;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          SectionCard(
            title: 'Appearance',
            child: Column(
              children: [
                _ThemeRow(
                  label: 'System default',
                  icon: Icons.brightness_auto_outlined,
                  selected: settings.theme == 'system',
                  onTap: () => _update(settings.copyWith(theme: 'system')),
                ),
                const SizedBox(height: 8),
                _ThemeRow(
                  label: 'Light',
                  icon: Icons.light_mode_outlined,
                  selected: settings.theme == 'light',
                  onTap: () => _update(settings.copyWith(theme: 'light')),
                ),
                const SizedBox(height: 8),
                _ThemeRow(
                  label: 'Dark',
                  icon: Icons.dark_mode_outlined,
                  selected: settings.theme == 'dark',
                  onTap: () => _update(settings.copyWith(theme: 'dark')),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Sound and feedback',
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Sound effects'),
                  subtitle: const Text('Interface taps, dice, moves and captures'),
                  value: settings.soundEnabled,
                  onChanged: (value) => _update(settings.copyWith(soundEnabled: value)),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Background music'),
                  subtitle: const Text('Loops quietly while the app is open'),
                  value: settings.musicEnabled,
                  onChanged: (value) => _update(settings.copyWith(musicEnabled: value)),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Haptics'),
                  subtitle: const Text('Short vibration on dice rolls and moves'),
                  value: settings.hapticsEnabled,
                  onChanged: (value) => _update(settings.copyWith(hapticsEnabled: value)),
                ),
                const SizedBox(height: 6),
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const SoundSettingsScreen()),
                  ),
                  icon: const Icon(Icons.volume_up_outlined, size: 18),
                  label: const Text('Sound settings and volume'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Notifications',
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Match notifications'),
              subtitle: const Text('Room invites and game updates'),
              value: settings.notificationsEnabled,
              onChanged: (value) => _update(settings.copyWith(notificationsEnabled: value)),
            ),
          ),
          const SizedBox(height: 14),
          if (!app.isOfflineSession) ...[
            SectionCard(
              title: 'Connection',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Server', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                            const SizedBox(height: 2),
                            Text(
                              app.serverUrl,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurface.withOpacity(0.6),
                              ),
                            ),
                          ],
                        ),
                      ),
                      TextButton(onPressed: _editServer, child: const Text('Change')),
                    ],
                  ),
                  Text(
                    'Online play and account sync use this backend.',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurface.withOpacity(0.5),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          SectionCard(
            title: 'Help and information',
            child: Column(
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.menu_book_outlined),
                  title: const Text('How to play'),
                  subtitle: const Text('Rules for the 4 and 6 player boards'),
                  trailing: const Icon(Icons.chevron_right, size: 20),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const HowToPlayScreen()),
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.info_outline),
                  title: const Text('About Ludo'),
                  subtitle: const Text('Version, technology and policies'),
                  trailing: const Icon(Icons.chevron_right, size: 20),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(builder: (_) => const AboutScreen()),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Account',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  user == null
                      ? 'Not signed in'
                      : app.isOfflineSession
                          ? 'Playing offline as ${user.displayName}'
                          : user.isGuest
                              ? 'Signed in as a guest'
                              : 'Signed in as @${user.username}',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  app.isOfflineSession
                      ? 'Matches, history and settings stay on this device.'
                      : user?.isGuest == true
                          ? 'Guest progress is not saved to the leaderboard.'
                          : 'Your profile, history and settings sync with the server.',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurface.withOpacity(0.55),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                AppButton(
                  label: app.isOfflineSession ? 'Exit to menu' : 'Sign out',
                  icon: Icons.logout,
                  secondary: true,
                  busy: _busy,
                  onPressed: user == null ? null : _signOut,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ThemeRow extends StatelessWidget {
  const _ThemeRow({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        decoration: BoxDecoration(
          color: selected ? theme.colorScheme.primary.withOpacity(0.07) : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? theme.colorScheme.primary : theme.dividerColor,
            width: selected ? 1.5 : 1,
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: selected ? theme.colorScheme.primary : theme.colorScheme.onSurface.withOpacity(0.6)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
            ),
            if (selected) Icon(Icons.check_circle, size: 19, color: theme.colorScheme.primary),
          ],
        ),
      ),
    );
  }
}
