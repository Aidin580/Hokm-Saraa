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
  });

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
      };

  Me copyWith({int? coins, int? level, LevelProgress? levelProgress}) => Me(
        publicId: publicId,
        username: username,
        avatar: avatar,
        frame: frame,
        cardBack: cardBack,
        tableSkin: tableSkin,
        coins: coins ?? this.coins,
        level: level ?? this.level,
        levelProgress: levelProgress ?? this.levelProgress,
        activeMatchId: activeMatchId,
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
  final int offlineFee;
  final List<Announcement> announcements;
  final Map<String, String> storeUrls;

  const AppConfig({
    required this.minVersion,
    required this.latestVersion,
    required this.updateRequired,
    required this.maintenance,
    required this.entryFee,
    required this.offlineFee,
    required this.announcements,
    required this.storeUrls,
  });

  factory AppConfig.fromJson(Map<String, dynamic> json) {
    final fees = <String, int>{};
    final rawFees = json['entryFee'];
    if (rawFees is Map) {
      rawFees.forEach((k, v) => fees['$k'] = _asInt(v));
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
      offlineFee: _asInt(json['offlineFee'], 75),
      announcements: anns,
      storeUrls: urls,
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
