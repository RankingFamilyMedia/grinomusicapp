# GrinoBeats configuration handoff

## Android release

The current build uses the existing GrinoMusic publisher values requested for this handoff:

- AdMob application ID: `ca-app-pub-6208745110537063~3563818325`
- Banner unit: `ca-app-pub-6208745110537063/9383031926`

Debug and profile builds use Google's test application and banner IDs. Before publishing GrinoBeats, confirm in AdMob that the `com.grinomusic.grinobeats` Android app is registered. If AdMob supplies a separate app ID or unit for GrinoBeats, set `GRINOBEATS_ADMOB_APP_ID` and `GRINOBEATS_ADMOB_BANNER_ID` in the build environment; do not commit account credentials.

## Firebase

No GrinoApp Firebase configuration was found in the GrinoApp source. The Firebase files found elsewhere on the computer belong to different applications and were intentionally not copied into this app. Add the Firebase Android app registration for `com.grinomusic.grinobeats` and the matching iOS registration/bundle ID before enabling Firebase services. Never commit service-account keys or production secrets.
