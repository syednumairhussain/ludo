import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';

/// Device persistence. Refresh tokens live in the platform keystore; everything
/// else (settings, cached profile, local games) uses shared preferences.
class AppStorage {
  AppStorage(this._prefs, this._secure);

  final SharedPreferences _prefs;
  final FlutterSecureStorage _secure;

  static const _kAccessToken = 'ludo.accessToken';
  static const _kRefreshToken = 'ludo.refreshToken';
  static const _kUser = 'ludo.user';
  static const _kSettings = 'ludo.settings';
  static const _kServerUrl = 'ludo.serverUrl';
  static const _kLocalGame = 'ludo.localGame';
  static const _kLocalHistory = 'ludo.localHistory';
  static const _kVolumes = 'ludo.volumes';
  static const _kSeenWelcome = 'ludo.seenWelcome';

  static Future<AppStorage> create() async {
    final prefs = await SharedPreferences.getInstance();
    return AppStorage(prefs, const FlutterSecureStorage());
  }

  String get serverUrl => _prefs.getString(_kServerUrl) ?? AppConfig.defaultServerUrl;

  Future<void> setServerUrl(String value) => _prefs.setString(_kServerUrl, value.trim());

  bool get seenWelcome => _prefs.getBool(_kSeenWelcome) ?? false;
  Future<void> markWelcomeSeen() => _prefs.setBool(_kSeenWelcome, true);

  Future<String?> readAccessToken() => _secure.read(key: _kAccessToken);
  Future<String?> readRefreshToken() => _secure.read(key: _kRefreshToken);

  Future<void> saveTokens({required String accessToken, required String refreshToken}) async {
    await _secure.write(key: _kAccessToken, value: accessToken);
    await _secure.write(key: _kRefreshToken, value: refreshToken);
  }

  Future<void> clearTokens() async {
    await _secure.delete(key: _kAccessToken);
    await _secure.delete(key: _kRefreshToken);
  }

  Map<String, dynamic>? readUser() => _readJson(_kUser);

  Future<void> saveUser(Map<String, dynamic>? user) async {
    if (user == null) {
      await _prefs.remove(_kUser);
    } else {
      await _prefs.setString(_kUser, jsonEncode(user));
    }
  }

  Map<String, dynamic>? readSettings() => _readJson(_kSettings);

  Future<void> saveSettings(Map<String, dynamic> settings) =>
      _prefs.setString(_kSettings, jsonEncode(settings));

  Map<String, dynamic>? readLocalGame() => _readJson(_kLocalGame);

  Future<void> saveLocalGame(Map<String, dynamic>? game) async {
    if (game == null) {
      await _prefs.remove(_kLocalGame);
    } else {
      await _prefs.setString(_kLocalGame, jsonEncode(game));
    }
  }

  List<Map<String, dynamic>> readLocalHistory() {
    final raw = _prefs.getString(_kLocalHistory);
    if (raw == null) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> addLocalHistory(Map<String, dynamic> entry) async {
    final list = readLocalHistory();
    list.insert(0, entry);
    await _prefs.setString(_kLocalHistory, jsonEncode(list.take(50).toList()));
  }

  Map<String, double> readVolumes() {
    final raw = _readJson(_kVolumes);
    return {
      'effects': (raw?['effects'] as num?)?.toDouble() ?? 0.8,
      'music': (raw?['music'] as num?)?.toDouble() ?? 0.5,
    };
  }

  Future<void> saveVolumes({required double effects, required double music}) =>
      _prefs.setString(_kVolumes, jsonEncode({'effects': effects, 'music': music}));

  Map<String, dynamic>? _readJson(String key) {
    final raw = _prefs.getString(key);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> clearSession() async {
    await clearTokens();
    await _prefs.remove(_kUser);
  }
}
