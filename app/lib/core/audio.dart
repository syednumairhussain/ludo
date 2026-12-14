import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';

import '../models/user.dart';

/// Sound effects and haptics, honouring the player's settings.
class AudioService {
  final Map<String, List<AudioPlayer>> _pools = {};
  final Map<String, int> _cursor = {};
  AudioPlayer? _music;

  bool enabled = true;
  bool hapticsEnabled = true;
  bool musicEnabled = false;
  double effectsVolume = 0.8;
  double musicVolume = 0.5;
  bool _disposed = false;

  void apply(AppSettings settings, {required double effects, required double music}) {
    enabled = settings.soundEnabled;
    hapticsEnabled = settings.hapticsEnabled;
    musicEnabled = settings.musicEnabled;
    effectsVolume = effects.clamp(0, 1);
    musicVolume = music.clamp(0, 1);
    if (musicEnabled) {
      unawaited(_startMusic());
    } else {
      unawaited(_stopMusic());
    }
  }

  Future<void> play(String name) async {
    if (!enabled || _disposed) return;
    final pool = _pools.putIfAbsent(
      name,
      () => List.generate(3, (_) => AudioPlayer()),
    );
    final index = ((_cursor[name] ?? 0) + 1) % pool.length;
    _cursor[name] = index;
    final player = pool[index];
    try {
      await player.stop();
      await player.play(AssetSource('sounds/$name.wav'), volume: effectsVolume);
    } catch (_) {
      // Audio is a nicety; never let a missing device mixer break gameplay.
    }
  }

  void tap() => unawaited(play('tap'));
  void dice() => unawaited(play('dice'));
  void move() => unawaited(play('move'));
  void capture() => unawaited(play('capture'));
  void finish() => unawaited(play('finish'));
  void win() => unawaited(play('win'));
  void lose() => unawaited(play('lose'));
  void turn() => unawaited(play('turn'));
  void error() => unawaited(play('error'));

  Future<void> _startMusic() async {
    if (_disposed) return;
    try {
      final player = _music ??= AudioPlayer();
      await player.setReleaseMode(ReleaseMode.loop);
      await player.setVolume(musicVolume);
      if (player.state != PlayerState.playing) {
        await player.play(AssetSource('sounds/music.wav'), volume: musicVolume);
      }
    } catch (_) {
      // Ignore unavailable audio output.
    }
  }

  Future<void> _stopMusic() async {
    try {
      await _music?.stop();
    } catch (_) {}
  }

  void lightHaptic() {
    if (hapticsEnabled) unawaited(HapticFeedback.lightImpact());
  }

  void mediumHaptic() {
    if (hapticsEnabled) unawaited(HapticFeedback.mediumImpact());
  }

  Future<void> dispose() async {
    _disposed = true;
    for (final pool in _pools.values) {
      for (final player in pool) {
        await player.dispose();
      }
    }
    _pools.clear();
    await _music?.dispose();
  }
}
