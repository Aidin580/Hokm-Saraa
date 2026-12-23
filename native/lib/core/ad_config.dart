/// Ad network configuration (Tapsell Mediation).
///
/// Real publisher key/zones (app created in the Tapsell panel,
/// package ir.hokmsara.game, platform Flutter; App Key lives in
/// android/app/build.gradle.kts).
///
/// Go-live hardening still pending before *public* release: enable
/// S2S verification (publishers@tapsell.ir), adapt /api/ads/callback
/// to the Tapsell postback payload, then switch the server config
/// adMode to server_callback so coins are only ever granted by the
/// verified postback. Until then the server runs in sandbox mode
/// (nonce + min-watch + daily cap) — fine for closed testing.
class AdConfig {
  AdConfig._();

  static const bool useTestAds = false;

  static const String rewardedZoneId = useTestAds
      ? '1d710cc7-5e96-46ac-a3e9-8463300333e6'
      : '6b2bf1a79ad10c590cd593b3';
  static const String bannerZoneId = useTestAds
      ? 'e3d5999c-5990-4e31-8ce9-642ce040a7f4'
      : '6b2bf1c8c3e91a3aecf09f80';
}
