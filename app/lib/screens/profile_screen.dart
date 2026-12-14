import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../widgets/app_button.dart';
import '../widgets/app_text_field.dart';
import '../widgets/avatar.dart';
import '../widgets/section_card.dart';
import 'signup_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  static const List<String> _avatars = [
    'avatar_1',
    'avatar_2',
    'avatar_3',
    'avatar_4',
    'avatar_5',
    'avatar_6',
    'avatar_7',
    'avatar_8',
  ];

  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _bio;
  late final TextEditingController _country;
  late String _avatar;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final user = context.read<AppState>().user;
    _name = TextEditingController(text: user?.displayName ?? '');
    _bio = TextEditingController(text: user?.bio ?? '');
    _country = TextEditingController(text: user?.country ?? '');
    _avatar = user?.avatar ?? 'avatar_1';
  }

  @override
  void dispose() {
    _name.dispose();
    _bio.dispose();
    _country.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final app = context.read<AppState>();
    try {
      await app.updateProfile(
        displayName: _name.text.trim(),
        bio: _bio.text.trim(),
        avatar: _avatar,
        country: _country.text.trim().isEmpty ? null : _country.text.trim(),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Profile updated')),
      );
    } on ApiException catch (error) {
      setState(() => _error = error.message);
    } catch (_) {
      setState(() => _error = 'Could not save your profile, please try again');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int _seed(String avatar) {
    final digits = RegExp(r'(\d+)$').firstMatch(avatar)?.group(1);
    return (int.tryParse(digits ?? '1') ?? 1) - 1;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final app = context.watch<AppState>();
    final user = app.user;

    if (user == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Profile')),
        body: const Center(child: Text('Sign in to view your profile')),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            SectionCard(
              child: Column(
                children: [
                  InitialsAvatar(
                    name: user.displayName,
                    size: 76,
                    seed: _seed(_avatar),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    user.displayName,
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    user.isGuest ? 'Guest player' : '@${user.username}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface.withOpacity(0.6),
                    ),
                  ),
                  if (user.isAdmin) ...[
                    const SizedBox(height: 8),
                    const AppPill(label: 'Administrator', icon: Icons.admin_panel_settings_outlined),
                  ],
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _Stat(label: 'Games', value: '${user.stats.gamesPlayed}'),
                      _Stat(label: 'Wins', value: '${user.stats.gamesWon}'),
                      _Stat(label: 'Win rate', value: '${user.stats.winRate.toStringAsFixed(0)}%'),
                      _Stat(label: 'Streak', value: '${user.stats.currentStreak}'),
                    ],
                  ),
                ],
              ),
            ),
            if (user.isGuest) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: theme.dividerColor),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Keep your progress',
                      style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Create a free account to save your stats, history and leaderboard position.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurface.withOpacity(0.65),
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 12),
                    AppButton(
                      label: 'Create an account',
                      secondary: true,
                      icon: Icons.person_add_alt_1_outlined,
                      onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(builder: (_) => const SignupScreen()),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 14),
            SectionCard(
              title: 'Avatar',
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final avatar in _avatars)
                    InkWell(
                      borderRadius: BorderRadius.circular(12),
                      onTap: () => setState(() => _avatar = avatar),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: _avatar == avatar ? theme.colorScheme.primary : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: InitialsAvatar(
                          name: user.displayName,
                          seed: _seed(avatar),
                          size: 44,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SectionCard(
              title: 'Details',
              child: Column(
                children: [
                  AppTextField(
                    label: 'Display name',
                    controller: _name,
                    maxLength: 30,
                    textInputAction: TextInputAction.next,
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.length < 2) return 'Use at least 2 characters';
                      if (text.length > 30) return 'Use at most 30 characters';
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  AppTextField(
                    label: 'Bio',
                    controller: _bio,
                    hint: 'A short line about you',
                    maxLength: 160,
                    minLines: 2,
                    maxLines: 3,
                    textInputAction: TextInputAction.newline,
                  ),
                  const SizedBox(height: 14),
                  AppTextField(
                    label: 'Country',
                    controller: _country,
                    hint: 'Optional',
                    maxLength: 56,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _save(),
                  ),
                ],
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.error),
              ),
            ],
            const SizedBox(height: 18),
            AppButton(
              label: 'Save changes',
              icon: Icons.check,
              busy: _busy,
              onPressed: _save,
            ),
            const SizedBox(height: 14),
            Text(
              user.isGuest
                  ? 'Guest accounts are temporary and cannot be recovered.'
                  : 'Member since ${_date(user.createdAt)}',
              textAlign: TextAlign.center,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurface.withOpacity(0.5),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _date(String? raw) {
    final parsed = raw == null ? null : DateTime.tryParse(raw);
    if (parsed == null) return '—';
    return '${parsed.year}-${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')}';
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(value, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 2),
        Text(
          label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurface.withOpacity(0.55),
          ),
        ),
      ],
    );
  }
}
