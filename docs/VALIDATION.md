# Validation record — 15 November 2026

## Completed

- 20 backend integration tests passed (see backend-test-results.txt). These include WAV processing, exclusive-sale concurrency, verified/idempotent payments, private downloads and PDF licences, ownership checks, payout reservations and account/session access controls.
- Flutter 3.50.0 / Dart 3.14.0: flutter analyze completed with **no issues**.
- Six Flutter tests passed, including registration form validation, price formatting, and server-origin/HTTPS security checks.
- Android XML and iOS plist syntax checks passed; OpenAPI was generated from the actual API.
- Android ARM64 debug APK built successfully with a full JDK 21, Android compile/target SDK 36 and aligned library compile SDKs.
- apksigner verified the APK v2 signature. APK ZIP integrity and manifest/classes/ARM64 library contents verified.
- Package: com.grinomusic.grinobeats. Version: 1.0.0 (1). Minimum SDK: 24 (Android 7.0). Target SDK: 36.
- APK file: GrinoBeats_Android_Test.apk. Size: 88370350 bytes.
- APK SHA-256: acbf90a11888d032af8ec295836cf4a694aa2f77fb168be75c16fbe4e61b8297

## Resolved build issues

Flutter's optional bot detection metadata probe is skipped using explicit CI/BOT settings. The build also used isolated credential-related settings, a public-artifact-host-only proxy and metadata connection blocking. The missing Java compiler was resolved by installing a verified full JDK 21. A library SDK mismatch was resolved by aligning Android library compilation to SDK 36 without changing the device runtime target.

## Limits

- APK is a signed **debug/test** build, not a Play Store release. No physical phone installation or end-to-end device run was performed here.
- APK connects to a backend; no public backend was deployed. The debug server button supports testing on the owner's Wi-Fi network. See TEST_ANDROID.md.
- iOS project source is included, but no macOS/Xcode build, IPA signing or iPhone test was performed. Apple signing setup remains required.
- Store billing is not implemented. Store builds disable checkout by default; development demo payments and the explicitly configured direct-Android Paystack route are separate.
- No live Paystack charge or actual payout was performed. Server secrets were not supplied.
- Browser visual QA was blocked by the environment's Unix socket restriction. No browser/device visual validation is claimed.

See README.md for the full v1 scope and remaining production requirements.

## Release candidate — 16 November 2026

- Version: `1.0.2` (version code `4`; code `3` was already used).
- Package: `com.grinomusic.grinobeats`.
- Flutter analysis: passed with no issues.
- Flutter tests: 6 passed.
- Android release AAB: built and signed with the configured local upload key.
- AAB SHA-256: `F1AD5BE24446184E7A7DD2732937E0EE2B220AD46619708E2D5BBF39DFDBD6EE`.
- The release candidate was built with the safe placeholder API URL `https://example.invalid` because no production GrinoBeats backend has been deployed. Replace it with the real HTTPS beats API URL before Play submission.
- Firebase was not enabled: no GrinoApp Firebase configuration exists in the source, and unrelated Firebase files were not copied.
