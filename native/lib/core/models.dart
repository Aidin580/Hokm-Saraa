/// Data models mirroring the web API JSON shapes
/// (src/components/ctx.tsx Me/Cfg, /api/config and /api/me responses).

int _asInt(dynamic v, [int fallback = 0]) =>
    v is num ? v.toInt() : int.tryParse('$v') ?? fallback;

String _asString(dynamic v, [String fallback = '']) =>
    v == null ? fallback : '$v';

class LevelProgress {
  final int into;
  final int need;
  const LevelProgress({this.into = 0, this.need = 0});

  factory LevelProgress.fromJson(Map<String, dynamic> json) =>
      LevelProgress(
        into: _asInt(json['into']),
        need: _asInt(json['need']),
      );

  Map<String, dynamic> toJson() => {'into': into, 'need': need};
}

class Me {
  final int publicId;
  final String username;
  final String avatar;
  final String frame;
  final String cardBack;
  final String tableSkin;
  final int coins;
  final int level;
  final LevelProgress levelProgress;
  final int? activeMatchId;
  final int xp;
  final int wins;
  final int matches;
  final String role;
  final String lang;
  final Map<String, bool> notifPrefs;
  final List<String> badges;
  final String email;
  final bool linked;
  final bool nameChangeFree;
  final int nameChangeCost;
  final String? nameChangeNextFreeAt;
  final String? onlineBanUntil;
  final String? restrictedUntil;

  const Me({
    required this.publicId,
    required this.username,
    required this.avatar,
    required this.frame,
    this.cardBack = '',
    this.tableSkin = '',
    required this.coins,
    required this.level,
    this.levelProgress = const LevelProgress(),
    this.activeMatchId,
    this.xp = 0,
    this.wins = 0,
    this.matches = 0,
    this.role = 'player',
    this.lang = 'fa',
    this.notifPrefs = const {},
    this.badges = const [],
    this.email = '',
    this.linked = false,
    this.nameChangeFree = true,
    this.nameChangeCost = 0,
    this.nameChangeNextFreeAt,
    this.onlineBanUntil,
    this.restrictedUntil,
  });

  bool get isRestricted => onlineBanUntil != null || restrictedUntil != null;

  factory Me.fromJson(Map<String, dynamic> json) => Me(
        publicId: _asInt(json['publicId']),
        username: _asString(json['username']),
        avatar: _asString(json['avatar']),
        frame: _asString(json['frame']),
        cardBack: _asString(json['cardBack']),
        tableSkin: _asString(json['tableSkin']),
        coins: _asInt(json['coins']),
        level: _asInt(json['level']),
        levelProgress: json['levelProgress'] is Map
            ? LevelProgress.fromJson(
                Map<String, dynamic>.from(json['levelProgress'] as Map))
            : const LevelProgress(),
        activeMatchId:
            json['activeMatchId'] is num ? _asInt(json['activeMatchId']) : null,
        xp: _asInt(json['xp']),
        wins: _asInt(json['wins']),
        matches: _asInt(json['matches']),
        role: _asString(json['role'], 'player'),
        lang: _asString(json['lang'], 'fa'),
        notifPrefs: json['notifPrefs'] is Map
            ? (json['notifPrefs'] as Map)
                .map((k, v) => MapEntry('$k', v == true))
            : const {},
        badges: json['badges'] is List
            ? List<String>.from((json['badges'] as List).map((e) => '$e'))
            : const [],
        email: _asString(json['email']),
        linked: json['linked'] == true ||
            (json['email'] != null && _asString(json['email']).isNotEmpty),
        nameChangeFree: json['nameChange'] is Map
            ? (json['nameChange'] as Map)['free'] == true
            : true,
        nameChangeCost: json['nameChange'] is Map
            ? _asInt((json['nameChange'] as Map)['cost'])
            : 0,
        nameChangeNextFreeAt: json['nameChange'] is Map &&
                (json['nameChange'] as Map)['nextFreeAt'] != null
            ? _asString((json['nameChange'] as Map)['nextFreeAt'])
            : null,
        onlineBanUntil: json['onlineBanUntil'] == null
            ? null
            : _asString(json['onlineBanUntil']),
        restrictedUntil: json['restrictedUntil'] == null
            ? null
            : _asString(json['restrictedUntil']),
      );

  /// Subset cached on-device for offline mode (mirrors web CachedMe).
  Map<String, dynamic> toCacheJson() => {
        'publicId': publicId,
        'username': username,
        'avatar': avatar,
        'frame': frame,
        'cardBack': cardBack,
        'tableSkin': tableSkin,
        'coins': coins,
        'level': level,
        'xp': xp,
        'wins': wins,
        'matches': matches,
        'badges': badges,
        'email': email,
        'linked': linked,
        'lang': lang,
        'notifPrefs': notifPrefs,
      };

  Me copyWith({
    int? coins,
    int? level,
    LevelProgress? levelProgress,
    String? username,
    String? avatar,
    String? frame,
    String? cardBack,
    String? tableSkin,
    List<String>? badges,
    Map<String, bool>? notifPrefs,
  }) =>
      Me(
        publicId: publicId,
        username: username ?? this.username,
        avatar: avatar ?? this.avatar,
        frame: frame ?? this.frame,
        cardBack: cardBack ?? this.cardBack,
        tableSkin: tableSkin ?? this.tableSkin,
        coins: coins ?? this.coins,
        level: level ?? this.level,
        levelProgress: levelProgress ?? this.levelProgress,
        activeMatchId: activeMatchId,
        xp: xp,
        wins: wins,
        matches: matches,
        role: role,
        lang: lang,
        notifPrefs: notifPrefs ?? this.notifPrefs,
        badges: badges ?? this.badges,
        email: email,
        linked: linked,
        nameChangeFree: nameChangeFree,
        nameChangeCost: nameChangeCost,
        nameChangeNextFreeAt: nameChangeNextFreeAt,
        onlineBanUntil: onlineBanUntil,
        restrictedUntil: restrictedUntil,
      );
}

class Announcement {
  final String titleFa;
  final String titleEn;
  final String bodyFa;
  final String bodyEn;
  const Announcement({
    required this.titleFa,
    required this.titleEn,
    required this.bodyFa,
    required this.bodyEn,
  });

  factory Announcement.fromJson(Map<String, dynamic> json) => Announcement(
        titleFa: _asString(json['titleFa']),
        titleEn: _asString(json['titleEn']),
        bodyFa: _asString(json['bodyFa']),
        bodyEn: _asString(json['bodyEn']),
      );
}

class AppConfig {
  final String minVersion;
  final String latestVersion;
  final bool updateRequired;
  final bool maintenance;
  final Map<String, int> entryFee;
  final Map<String, int> winReward;
  final Map<String, int> xpWin;
  final int offlineFee;
  final List<Announcement> announcements;
  final Map<String, String> storeUrls;
  final int adReward;
  final String adMode;
  final int adMinSeconds;
  final bool paymentsEnabled;

  const AppConfig({
    required this.minVersion,
    required this.latestVersion,
    required this.updateRequired,
    required this.maintenance,
    required this.entryFee,
    this.winReward = const {'3': 150, '5': 350, '7': 550},
    this.xpWin = const {'3': 50, '5': 90, '7': 130},
    required this.offlineFee,
    required this.announcements,
    required this.storeUrls,
    this.adReward = 150,
    this.adMode = 'sandbox',
    this.adMinSeconds = 5,
    this.paymentsEnabled = false,
  });

  factory AppConfig.fromJson(Map<String, dynamic> json) {
    final fees = <String, int>{};
    final rawFees = json['entryFee'];
    if (rawFees is Map) {
      rawFees.forEach((k, v) => fees['$k'] = _asInt(v));
    }
    final rewards = <String, int>{'3': 150, '5': 350, '7': 550};
    final rawRewards = json['winReward'];
    if (rawRewards is Map) {
      rawRewards.forEach((k, v) => rewards['$k'] = _asInt(v));
    }
    final xps = <String, int>{'3': 50, '5': 90, '7': 130};
    final rawXps = json['xpWin'];
    if (rawXps is Map) {
      rawXps.forEach((k, v) => xps['$k'] = _asInt(v));
    }
    final urls = <String, String>{};
    final rawUrls = json['storeUrls'];
    if (rawUrls is Map) {
      rawUrls.forEach((k, v) => urls['$k'] = _asString(v));
    }
    final anns = <Announcement>[];
    final rawAnns = json['announcements'];
    if (rawAnns is List) {
      for (final a in rawAnns) {
        if (a is Map) anns.add(Announcement.fromJson(Map<String, dynamic>.from(a)));
      }
    }
    return AppConfig(
      minVersion: _asString(json['minVersion'], '1.0.0'),
      latestVersion: _asString(json['latestVersion'], '1.0.0'),
      updateRequired: json['updateRequired'] == true,
      maintenance: json['maintenance'] == true,
      entryFee: fees,
      winReward: rewards,
      xpWin: xps,
      offlineFee: _asInt(json['offlineFee'], 0),
      announcements: anns,
      storeUrls: urls,
      adReward: _asInt(json['adReward'], 150),
      adMode: _asString(json['adMode'], 'sandbox'),
      adMinSeconds: _asInt(json['adMinSeconds'], 5),
      paymentsEnabled: json['paymentsEnabled'] == true,
    );
  }
}

class DailyReward {
  final int coins;
  final String? item;
  const DailyReward({required this.coins, this.item});
}

class DailyStatus {
  final int stage;
  final bool available;
  final List<DailyReward> rewards;
  const DailyStatus({
    required this.stage,
    required this.available,
    required this.rewards,
  });

  factory DailyStatus.fromJson(Map<String, dynamic> json) {
    final rewards = <DailyReward>[];
    final raw = json['rewards'];
    if (raw is List) {
      for (final r in raw) {
        if (r is Map) {
          rewards.add(DailyReward(
            coins: _asInt(r['coins']),
            item: r['item'] == null ? null : _asString(r['item']),
          ));
        }
      }
    }
    return DailyStatus(
      stage: _asInt(json['stage']),
      available: json['available'] == true,
      rewards: rewards,
    );
  }
}
