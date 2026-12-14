import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_state.dart';
import '../models/user.dart';
import '../widgets/section_card.dart';

class SoundSettingsScreen extends StatefulWidget {
  const SoundSettingsScreen({super.key});

  @override
  State<SoundSettingsScreen> createState() => _SoundSettingsScreenState();
}

class _SoundSettingsScreenState extends State<SoundSettingsScreen> {
  late double _effects;
  late double _music;

  @override
  void initState() {
    super.initState();
    final volumes = context.read<AppState>().storage.readVolumes();
    _effects = volumes['effects'] ?? 0.8;
    _music = volumes['music'] ?? 0.5;
  }

  Future<void> _saveVolumes() async {
    await context.read<AppState>().saveVolumes(effects: _effects, music: _music);
  }

  Future<void> _update(AppSettings next) async {
    await context.read<AppState>().updateSettings(next);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final app = context.watch<AppState>();
    final settings = app.settings;

    return Scaffold(
      appBar: AppBar(title: const Text('Sound settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          SectionCard(
            title: 'Switches',
            child: Column(
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Sound effects'),
                  value: settings.soundEnabled,
                  onChanged: (value) => _update(settings.copyWith(soundEnabled: value)),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Background music'),
                  value: settings.musicEnabled,
                  onChanged: (value) => _update(settings.copyWith(musicEnabled: value)),
                ),
                const Divider(height: 1),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Haptics'),
                  value: settings.hapticsEnabled,
                  onChanged: (value) => _update(settings.copyWith(hapticsEnabled: value)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Volume',
            child: Column(
              children: [
                _VolumeRow(
                  label: 'Effects',
                  value: _effects,
                  enabled: settings.soundEnabled,
                  onChanged: (value) => setState(() => _effects = value),
                  onChangeEnd: (_) => _saveVolumes(),
                ),
                const SizedBox(height: 8),
                _VolumeRow(
                  label: 'Music',
                  value: _music,
                  enabled: settings.musicEnabled,
                  onChanged: (value) => setState(() => _music = value),
                  onChangeEnd: (_) {
                    _saveVolumes();
                    if (settings.musicEnabled) {
                      // Re-apply so a running loop picks up the new volume.
                      app.audio.apply(settings, effects: _effects, music: _music);
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          SectionCard(
            title: 'Preview',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  settings.soundEnabled
                      ? 'Tap a sound to hear it at the current effects volume.'
                      : 'Sound effects are off. Turn them on to preview.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurface.withOpacity(0.6),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final sound in const ['tap', 'dice', 'move', 'capture', 'finish', 'win', 'lose', 'turn', 'error'])
                      OutlinedButton(
                        onPressed: settings.soundEnabled ? () => app.audio.play(sound) : null,
                        style: OutlinedButton.styleFrom(minimumSize: const Size(0, 38), padding: const EdgeInsets.symmetric(horizontal: 14)),
                        child: Text(_title(sound)),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Preferences are saved on this device. Signed-in accounts also sync them to the server, so the same settings follow you to another device.',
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

  String _title(String sound) {
    if (sound.isEmpty) return sound;
    return sound[0].toUpperCase() + sound.substring(1);
  }
}

class _VolumeRow extends StatelessWidget {
  const _VolumeRow({
    required this.label,
    required this.value,
    required this.enabled,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String label;
  final double value;
  final bool enabled;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            Text(
              '${(value * 100).round()}%',
              style: theme.textTheme.labelMedium?.copyWith(
                color: theme.colorScheme.onSurface.withOpacity(0.6),
              ),
            ),
          ],
        ),
        Slider(
          value: value,
          divisions: 20,
          label: '${(value * 100).round()}%',
          onChanged: enabled ? onChanged : null,
          onChangeEnd: enabled ? onChangeEnd : null,
        ),
      ],
    );
  }
}
