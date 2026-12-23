/// Ad network configuration (Tapsell Mediation).
///
/// TEST key/zones are wired now so the rewarded/banner flows can be
/// exercised on device before a publisher account exists. Before any
/// release build with real ads:
///  1. Create the app in the Tapsell panel (package ir.hokmsara.game,
///     platform Flutter) and replace the manifest App Key in
///     android/app/build.gradle.kts plus the zone IDs below with the
///     real ones from the panel (rewarded + banner zones).
///  2. Set [useTestAds] to false.
///  3. Enable S2S verification (publishers@tapsell.ir) and adapt
///     /api/ads/callback to the Tapsell postback payload, then switch
///     the server config adMode to server_callback so coins are only
///     ever granted by the verified postback.
class AdConfig {
  AdConfig._();

  static const bool useTestAds = true;

  static const String rewardedZoneId = useTestAds
      ? '1d710cc7-5e96-46ac-a3e9-8463300333e6'
      : '';
  static const String bannerZoneId = useTestAds
      ? 'e3d5999c-5990-4e31-8ce9-642ce040a7f4'
      : '';
}
