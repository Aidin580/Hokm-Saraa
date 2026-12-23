/// Ad network configuration (Tapsell Plus).
///
/// The app/zones were created in the classic publisher panel
/// (app.tapsell.ir — the same panel as the old «مغزی» app), so the
/// integration uses tapsell_plus, NOT tapsell_mediation: mediation
/// placements are a separate product and don't recognise these
/// key/zones (vc64 on-device check: mediation requested with
/// Plus key/zones returned no fill for banner or rewarded).
///
/// Go-live hardening still pending before *public* release: enable
/// the postback script (S2S ticket filed with Tapsell support),
/// adapt /api/ads/callback to the Tapsell postback payload, then
/// switch the server config adMode to server_callback so coins are
/// only ever granted by the verified postback. Until then the
/// server runs in sandbox mode (nonce + min-watch + daily cap) —
/// fine for closed testing.
class AdConfig {
  AdConfig._();

  static const bool useTestAds = false;

  /// Plus test app id (official sample) vs the real publisher key
  /// from the panel (app «حکم‌سرا», package ir.hokmsara.game).
  static const String appKey = useTestAds
      ? 'alsoatsrtrotpqacegkehkaiieckldhrgsbspqtgqnbrrfccrtbdomgjtahflchkqtqosa'
      : 'btrjgstofnoiikcahodooqlsasnjqnggprdacmkerhmfflkahftdpbroiogqjgteckihbf';

  /// Plus test zones (official sample, Tapsell network) vs the real
  /// zones created in the panel.
  static const String rewardedZoneId = useTestAds
      ? '5cfaa802e8d17f0001ffb28e'
      : '6b2bf1a79ad10c590cd593b3';
  static const String bannerZoneId = useTestAds
      ? '5cfaaa30e8d17f0001ffb294'
      : '6b2bf1c8c3e91a3aecf09f80';
}
