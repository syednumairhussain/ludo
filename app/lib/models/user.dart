/// Account, profile and settings models shared across screens.
class UserStats {
  const UserStats({
    this.gamesPlayed = 0,
    this.gamesWon = 0,
    this.tokensCaptured = 0,
    this.currentStreak = 0,
    this.bestStreak = 0,
    this.winRate = 0,
  });

  final int gamesPlayed;
  final int gamesWon;
  final int tokensCaptured;
  final int currentStreak;
  final int bestStreak;
  final double winRate;

  factory UserStats.fromJson(Map<String, dynamic> json) => UserStats(
        gamesPlayed: _int(json['gamesPlayed']),
        gamesWon: _int(json['gamesWon']),
        tokensCaptured: _int(json['tokensCaptured']),
        currentStreak: _int(json['currentStreak']),
        bestStreak: _int(json['bestStreak']),
        winRate: _double(json['winRate']),
      );

  Map<String, dynamic> toJson() => {
        'gamesPlayed': gamesPlayed,
        'gamesWon': gamesWon,
        'tokensCaptured': tokensCaptured,
        'currentStreak': currentStreak,
        'bestStreak': bestStreak,
        'winRate': winRate,
      };
}

class User {
  const User({
    required this.id,
    required this.username,
    required this.displayName,
    this.email,
    this.role = 'player',
    this.isGuest = false,
    this.isBanned = false,
    this.createdAt,
    this.avatar = 'avatar_1',
    this.bio = '',
    this.country,
    this.stats = const UserStats(),
  });

  final String id;
  final String? email;
  final String username;
  final String displayName;
  final String role;
  final bool isGuest;
  final bool isBanned;
  final String? createdAt;
  final String avatar;
  final String bio;
  final String? country;
  final UserStats stats;

  bool get isAdmin => role == 'admin';
  String get initials {
    final parts = displayName.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first.substring(0, 1) + parts.last.substring(0, 1)).toUpperCase();
  }

  factory User.fromJson(Map<String, dynamic> json) => User(
        id: json['id'] as String,
        email: json['email'] as String?,
        username: json['username'] as String? ?? 'player',
        displayName: json['displayName'] as String? ?? 'Player',
        role: json['role'] as String? ?? 'player',
        isGuest: json['isGuest'] as bool? ?? false,
        isBanned: json['isBanned'] as bool? ?? false,
        createdAt: json['createdAt'] as String?,
        avatar: json['avatar'] as String? ?? 'avatar_1',
        bio: json['bio'] as String? ?? '',
        country: json['country'] as String?,
        stats: json['stats'] is Map
            ? UserStats.fromJson(Map<String, dynamic>.from(json['stats'] as Map))
            : const UserStats(),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'email': email,
        'username': username,
        'displayName': displayName,
        'role': role,
        'isGuest': isGuest,
        'isBanned': isBanned,
        'createdAt': createdAt,
        'avatar': avatar,
        'bio': bio,
        'country': country,
        'stats': stats.toJson(),
      };

  User copyWith({
    String? displayName,
    String? bio,
    String? avatar,
    String? country,
    UserStats? stats,
  }) =>
      User(
        id: id,
        email: email,
        username: username,
        displayName: displayName ?? this.displayName,
        role: role,
        isGuest: isGuest,
        isBanned: isBanned,
        createdAt: createdAt,
        avatar: avatar ?? this.avatar,
        bio: bio ?? this.bio,
        country: country ?? this.country,
        stats: stats ?? this.stats,
      );
}

class AppSettings {
  const AppSettings({
    this.soundEnabled = true,
    this.musicEnabled = false,
    this.hapticsEnabled = true,
    this.theme = 'system',
    this.language = 'en',
    this.notificationsEnabled = true,
  });

  final bool soundEnabled;
  final bool musicEnabled;
  final bool hapticsEnabled;
  final String theme;
  final String language;
  final bool notificationsEnabled;

  static const defaults = AppSettings();

  factory AppSettings.fromJson(Map<String, dynamic> json) => AppSettings(
        soundEnabled: json['soundEnabled'] as bool? ?? true,
        musicEnabled: json['musicEnabled'] as bool? ?? false,
        hapticsEnabled: json['hapticsEnabled'] as bool? ?? true,
        theme: json['theme'] as String? ?? 'system',
        language: json['language'] as String? ?? 'en',
        notificationsEnabled: json['notificationsEnabled'] as bool? ?? true,
      );

  Map<String, dynamic> toJson() => {
        'soundEnabled': soundEnabled,
        'musicEnabled': musicEnabled,
        'hapticsEnabled': hapticsEnabled,
        'theme': theme,
        'language': language,
        'notificationsEnabled': notificationsEnabled,
      };

  AppSettings copyWith({
    bool? soundEnabled,
    bool? musicEnabled,
    bool? hapticsEnabled,
    String? theme,
    String? language,
    bool? notificationsEnabled,
  }) =>
      AppSettings(
        soundEnabled: soundEnabled ?? this.soundEnabled,
        musicEnabled: musicEnabled ?? this.musicEnabled,
        hapticsEnabled: hapticsEnabled ?? this.hapticsEnabled,
        theme: theme ?? this.theme,
        language: language ?? this.language,
        notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      );
}

int _int(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? 0;
}

double _double(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? 0;
}
