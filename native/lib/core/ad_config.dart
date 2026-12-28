/// Ad network configuration (Tapsell Plus).
///
/// The app/zones were created in the classic publisher panel
/// (app.tapsell.ir — the same panel as the old «مغزی» app), so the
/// integration uses tapsell_plus, NOT tapsell_mediation: mediation
/// placements are a separate product and don't recognise these
/// key/zones (vc64 on-device check: mediation requested with
/// Plus key/zones returned no fill for banner or rewarded).
///
/// Bottom banner: REMOVED at the owner's request (vc118) — the
/// BannerAdSlot widget, its screen placements and this zone id
/// are all deleted; rewarded ads are the only ad format now.
///
/// Server-to-server reward verification (callback/postback):
/// Tapsell support confirmed this capability does not currently
/// exist on their platform, so the server stays in sandbox mode
/// (one-time nonce + minimum watch time before crediting). The
/// per-minute start rate-limit remains as the anti-abuse brake;
/// there is no daily cap on credited rewards (owner request).
class AdConfig {
  AdConfig._();

  static const bool useTestAds = false;

  /// Plus test app id (official sample) vs the real publisher key
  /// from the panel (app «حکم‌سرا», package ir.hokmsara.game).
  static const String appKey = useTestAds
      ? 'alsoatsrtrotpqacegkehkaiieckldhrgsbspqtgqnbrrfccrtbdomgjtahflchkqtqosa'
      : 'btrjgstofnoiikcahodooqlsasnjqnggprdacmkerhmfflkahftdpbroiogqjgteckihbf';

  /// Plus test zone (official sample, Tapsell network) vs the real
  /// rewarded zone created in the panel.
  static const String rewardedZoneId = useTestAds
      ? '5cfaa802e8d17f0001ffb28e'
      : '6b2bf1a79ad10c590cd593b3';
}
