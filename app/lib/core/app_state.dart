import 'dart:async';

import 'package:flutter/material.dart';

import 'api_client.dart';
import 'audio.dart';
import 'config.dart';
import 'socket_client.dart';
import 'storage.dart';
import '../models/user.dart';

/// Global session, settings and connectivity state.
class AppState extends ChangeNotifier {
  AppState(this.storage) {
    api = ApiClient(storage: storage, baseUrl: storage.serverUrl);
    api.onTokensRefreshed = (access, refresh) async {
      accessToken = access;
      refreshToken = refresh;
      await storage.saveTokens(accessToken: access, refreshToken: refresh);
      notifyListeners();
    };
    api.onSessionExpired = () async {
      await clearSession();
    };
  }

  final AppStorage storage;
  late final ApiClient api;
  final AudioService audio = AudioService();

  User? user;
  AppSettings settings = AppSettings.defaults;
  String? accessToken;
  String? refreshToken;
  bool initialized = false;
  String? _serverUrl;
  SocketClient? _socket;

  String get serverUrl => _serverUrl ?? storage.serverUrl;
  bool get isSignedIn => user != null;
  bool get isGuest => user?.isGuest ?? false;

  ThemeMode get themeMode => switch (settings.theme) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  Future<void> init() async {
    settings = AppSettings.fromJson(storage.readSettings() ?? const {});
    final cached = storage.readUser();
    if (cached != null) {
      try {
        user = User.fromJson(cached);
      } catch (_) {
        user = null;
      }
    }
    accessToken = await storage.readAccessToken();
    refreshToken = await storage.readRefreshToken();
    api.accessToken = accessToken;
    api.refreshToken = refreshToken;
    _serverUrl = storage.serverUrl;
    final volumes = storage.readVolumes();
    audio.apply(settings, effects: volumes['effects'] ?? 0.8, music: volumes['music'] ?? 0.5);
    initialized = true;
    notifyListeners();
  }

  /// Validates the stored session. Falls back to the cached profile when the
  /// device is offline so the player is not signed out by a dropped network.
  Future<bool> restoreSession() async {
    // A device-local identity never needs the network to come back.
    if (isOfflineSession) return true;
    if (accessToken == null && refreshToken == null) return false;
    try {
      if (refreshToken != null) {
        final payload = await api.refreshSession();
        await _applySession(payload);
      } else {
        await refreshProfile();
      }
      return user != null;
    } on ApiException catch (error) {
      if (error.status == 401 || error.code == 'SESSION_EXPIRED') {
        await clearSession();
        return false;
      }
      return user != null;
    } catch (_) {
      return user != null;
    }
  }

  Future<void> login(String identifier, String password) async {
    final payload = await api.post('/auth/login', {
      'identifier': identifier.trim(),
      'password': password,
    });
    await _applySession(payload);
  }

  Future<void> register({
    required String username,
    required String email,
    required String password,
    required String displayName,
  }) async {
    final payload = await api.post('/auth/register', {
      'username': username.trim(),
      'email': email.trim(),
      'password': password,
      'displayName': displayName.trim(),
    });
    await _applySession(payload);
  }

  Future<void> loginAsGuest(String displayName) async {
    final payload = await api.post('/auth/guest', {
      if (displayName.trim().isNotEmpty) 'displayName': displayName.trim(),
    });
    await _applySession(payload);
  }

  /// Starts a device-local session that needs no server at all. Offline
  /// matches (AI / pass-and-play) run on the built-in Dart rules engine.
  Future<void> startOffline(String displayName) async {
    final name = displayName.trim().isEmpty ? 'Guest' : displayName.trim();
    _socket?.dispose();
    _socket = null;
    user = User(
      id: 'local:${DateTime.now().millisecondsSinceEpoch}',
      username: 'guest',
      displayName: name,
      isGuest: true,
    );
    accessToken = null;
    refreshToken = null;
    api.accessToken = null;
    api.refreshToken = null;
    await storage.clearTokens();
    await storage.saveUser(user!.toJson());
    notifyListeners();
  }

  /// True when the current identity exists only on this device.
  bool get isOfflineSession => user?.id.startsWith('local:') ?? false;

  Future<void> _applySession(dynamic payload) async {
    if (payload is! Map) throw ApiException(0, 'BAD_RESPONSE', 'Unexpected server response');
    final map = Map<String, dynamic>.from(payload);
    final userMap = map['user'];
    final tokens = map['tokens'];
    if (userMap is Map) {
      user = User.fromJson(Map<String, dynamic>.from(userMap));
      await storage.saveUser(user!.toJson());
    }
    if (tokens is Map) {
      accessToken = tokens['accessToken'] as String?;
      refreshToken = tokens['refreshToken'] as String?;
      api.accessToken = accessToken;
      api.refreshToken = refreshToken;
      if (accessToken != null && refreshToken != null) {
        await storage.saveTokens(accessToken: accessToken!, refreshToken: refreshToken!);
      }
    }
    notifyListeners();
  }

  Future<void> refreshProfile() async {
    final payload = await api.get('/me');
    final userMap = payload['user'];
    if (userMap is Map) {
      user = User.fromJson(Map<String, dynamic>.from(userMap));
      await storage.saveUser(user!.toJson());
    }
    final settingsMap = payload['settings'];
    if (settingsMap is Map) {
      settings = AppSettings.fromJson(Map<String, dynamic>.from(settingsMap));
      await storage.saveSettings(settings.toJson());
      _applyAudio();
    }
    notifyListeners();
  }

  Future<void> updateProfile({String? displayName, String? bio, String? avatar, String? country}) async {
    if (isOfflineSession) {
      user = user!.copyWith(
        displayName: displayName,
        bio: bio,
        avatar: avatar,
        country: country,
      );
      await storage.saveUser(user!.toJson());
      notifyListeners();
      return;
    }
    final payload = await api.patch('/me', {
      if (displayName != null) 'displayName': displayName,
      if (bio != null) 'bio': bio,
      if (avatar != null) 'avatar': avatar,
      if (country != null) 'country': country,
    });
    final userMap = payload['user'];
    if (userMap is Map) {
      user = User.fromJson(Map<String, dynamic>.from(userMap));
      await storage.saveUser(user!.toJson());
      notifyListeners();
    }
  }

  Future<void> updateSettings(AppSettings next, {bool sync = true}) async {
    settings = next;
    await storage.saveSettings(settings.toJson());
    _applyAudio();
    notifyListeners();
    if (!sync || user == null || isOfflineSession) return;
    try {
      final payload = await api.put('/me/settings', next.toJson());
      final map = payload['settings'];
      if (map is Map) {
        settings = AppSettings.fromJson(Map<String, dynamic>.from(map));
        await storage.saveSettings(settings.toJson());
        _applyAudio();
        notifyListeners();
      }
    } on ApiException {
      // Keep the local preference; it will sync on the next change.
    }
  }

  void setTheme(String theme) {
    unawaited(updateSettings(settings.copyWith(theme: theme), sync: user != null));
  }

  Future<void> saveVolumes({required double effects, required double music}) async {
    await storage.saveVolumes(effects: effects, music: music);
    audio.apply(settings, effects: effects, music: music);
    notifyListeners();
  }

  void _applyAudio() {
    final volumes = storage.readVolumes();
    audio.apply(settings, effects: volumes['effects'] ?? 0.8, music: volumes['music'] ?? 0.5);
  }

  Future<void> updateServerUrl(String value) async {
    await storage.setServerUrl(value);
    _serverUrl = storage.serverUrl;
    api.baseUrl = _serverUrl!;
    _socket?.dispose();
    _socket = null;
    notifyListeners();
  }

  Future<SocketClient> ensureSocket() async {
    if (accessToken == null) {
      throw ApiException(401, 'UNAUTHORIZED', 'Please sign in to play online');
    }
    final socket = _socket ??= SocketClient();
    try {
      await socket.connect(serverUrl, accessToken!);
    } on ApiException {
      try {
        final payload = await api.refreshSession();
        await _applySession(payload);
        if (accessToken == null) rethrow;
        await socket.connect(serverUrl, accessToken!);
      } catch (_) {
        throw ApiException(401, 'SESSION_EXPIRED', 'Please sign in again');
      }
    }
    return socket;
  }

  SocketClient? get socketOrNull => _socket;

  Future<void> logout() async {
    final refresh = refreshToken;
    if (refresh != null) {
      try {
        await api.post('/auth/logout', {'refreshToken': refresh});
      } catch (_) {}
    }
    await clearSession();
  }

  Future<void> clearSession() async {
    _socket?.dispose();
    _socket = null;
    user = null;
    accessToken = null;
    refreshToken = null;
    api.accessToken = null;
    api.refreshToken = null;
    await storage.clearSession();
    notifyListeners();
  }

  Future<void> recordLocalResult(Map<String, dynamic> entry) => storage.addLocalHistory(entry);

  @override
  void dispose() {
    _socket?.dispose();
    audio.dispose();
    api.close();
    super.dispose();
  }
}
