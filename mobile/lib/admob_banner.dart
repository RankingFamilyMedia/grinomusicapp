import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

/// Uses Google's test unit for debug/profile builds and the configured
/// GrinoMusic banner unit for release builds. AdMob app IDs remain in the
/// native manifest; no credentials are stored here.
class GrinoBeatsAdBanner extends StatefulWidget {
  const GrinoBeatsAdBanner({super.key});

  @override
  State<GrinoBeatsAdBanner> createState() => _GrinoBeatsAdBannerState();
}

class _GrinoBeatsAdBannerState extends State<GrinoBeatsAdBanner> {
  BannerAd? _banner;
  bool _loaded = false;

  static const releaseUnit = String.fromEnvironment(
    'GRINOBEATS_ADMOB_BANNER_ID',
    defaultValue: 'ca-app-pub-6208745110537063/9383031926',
  );

  String get unitId =>
      kReleaseMode ? releaseUnit : 'ca-app-pub-3940256099942544/9214589741';

  @override
  void initState() {
    super.initState();
    final banner = BannerAd(
      adUnitId: unitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (!mounted) {
            ad.dispose();
            return;
          }
          setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          debugPrint('GrinoBeats AdMob banner failed: $error');
          if (mounted) setState(() => _banner = null);
        },
      ),
    );
    banner.load();
    _banner = banner;
  }

  @override
  void dispose() {
    _banner?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final banner = _banner;
    if (banner == null || !_loaded) return const SizedBox.shrink();
    return SizedBox(
      width: banner.size.width.toDouble(),
      height: banner.size.height.toDouble(),
      child: AdWidget(ad: banner),
    );
  }
}
