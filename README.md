# GrinoBeats — generated application source

GrinoBeats by GrinoMusic: an exclusive beat marketplace with a Flutter Android/iOS client, a responsive web storefront and administration console, and a Python/FastAPI API.

**Start here:** this package contains actual application code, not a build prompt. It is a functional v1 with the limitations listed below. It is not a claim of App Store approval or a deployed live service. Do not charge real customers before completing the release checklist.

## What works

- Buyer and producer registration, login, secure mobile session storage, logout and account deletion.
- Optional producer city/region sharing and validated producer profile image upload; exact addresses are not requested or stored by the registration form.
- Producer dashboard with real database totals, beat listing creation/editing, MP3 or PCM WAV upload, artwork upload, ownership declarations and prior-licence disclosures.
- FFmpeg processing of private masters into spoken-tag, low-bitrate public previews.
- Admin producer approval and beat approval/rejection/suspension.
- Search by title/producer/genre, genre chips, server BPM filters, audio previews and favourites.
- A paid exclusive beat is removed from the public catalogue, detail, preview/artwork and favourites endpoints immediately after verified fulfilment; the buyer's private library and licence remain available.
- Exclusive reservations protected by a database constraint and transactional checkout.
- Paystack web payment initialisation, server verification, signed webhook validation, deduplication and immutable order/licence snapshots.
- Development-only simulated payments; no fixed credentials or demo accounts in a normal database.
- Buyer purchase library, authenticated master downloads and readable/copyable purchase licence records with PDF downloads.
- Producer commission ledger, settlement holds, balance-reserved withdrawal requests and admin-recorded manual payouts.
- Listing reports, audit history, SMTP password-reset flow and responsive admin console.
- Installable Windows CMS with administrator-only account creation/editing,
  producer approval, password resets, account disabling, beat posting,
  artwork/WAV upload, catalogue metadata editing and audited moderation.
- GrinoMusic promotion links are returned from `/api/config`; privacy and deletion links can be overridden in deployment environment variables.
- Android/iOS runner source, build scripts, CI and Codemagic configuration.

## Quick start on your PC

Install Python 3.12 and FFmpeg **with the flite filter**. Confirm `ffmpeg -filters` includes `flite`. Preview processing intentionally fails instead of exposing an untagged master if this filter is missing.

Windows: double-click `START_WINDOWS.bat`.

macOS/Linux:

```bash
bash START_MAC_LINUX.sh
```

Open http://127.0.0.1:8000. Register as a producer. Your first real database is empty until you upload and publish beats. New producer forms default to GHS 300, but the producer can set another price before submission.

Create the administrator from a terminal in this folder with the virtual environment active:

```bash
python -m server.manage create-admin --email YOUR_EMAIL --name "Your Name"
```

Enter a strong password when prompted. Sign in through the website and open **Admin**. Approve your producer account, then publish submitted beats. There is no public endpoint that creates administrators.

Interactive API documentation: http://127.0.0.1:8000/docs.

## Optional demonstration catalogue

Use a separate empty data directory. Seeded audio is synthetic test audio, not commercial beats. Seeding refuses to run unless development demo payments are explicitly enabled.

macOS/Linux:

```bash
export DEMO_PAYMENTS=true
export DATA_DIR="$(pwd)/demo-data"
python -m server.manage seed-demo
python scripts/run_server.py
```

Windows PowerShell:

```powershell
$env:DEMO_PAYMENTS = "true"
$env:DATA_DIR = "$PWD\demo-data"
python -m server.manage seed-demo
python scripts/run_server.py
```

The command generates random passwords and prints the three demonstration accounts. It also saves these credentials inside the selected data directory. Never include that directory in a public upload. Demo payments are rejected at production startup.

## Build and run the Android/iOS app

Install Flutter 3.50.0 (the verified SDK version), Android Studio/Android SDK and a full JDK 21 for Android, and Xcode/CocoaPods on a Mac for iOS. Flutter must be on PATH. From the project root:

```bash
python scripts/bootstrap_mobile.py
cd mobile
flutter analyze --no-fatal-infos --no-fatal-warnings
flutter test
flutter run --dart-define=API_URL=http://10.0.2.2:8000
```

`10.0.2.2` reaches your PC from the Android emulator. For an iOS simulator use `http://127.0.0.1:8000`. The debug app has a **Connect test server** button (server icon at the top), so you can change the backend address without rebuilding. Changing servers clears the prior session. On a physical phone use your PC's LAN address, run the backend with `HOST=0.0.0.0` in `.env`, and allow the local port through your firewall. Use this only on a trusted local network. Production must use your real HTTPS backend address.

Runner source is included. Gradle wrapper files and SDK-generated plugin registrations are produced during local setup. The bootstrap script creates/refreshes the standard Flutter Android and iOS runners, applies the app name/icon, disables Android backup, adds Internet access, sets iOS 15 and Android minSdk 24, and configures release signing from environment variables. Debug builds allow local HTTP; release builds do not. It preserves `lib/` and the custom test, removes the unrelated Flutter counter test, and resolves packages.

A debug APK:

```bash
flutter build apk --debug --dart-define=API_URL=https://YOUR_BACKEND_DOMAIN
```

A signed Android release requires your own upload key. Set `GRINO_KEYSTORE` to the absolute keystore path, plus `GRINO_STORE_PASSWORD`, `GRINO_KEY_ALIAS` and `GRINO_KEY_PASSWORD` in your local environment or CI secrets. Then:

```bash
flutter build appbundle --release --dart-define=API_URL=https://YOUR_BACKEND_DOMAIN
flutter build apk --release --dart-define=API_URL=https://YOUR_BACKEND_DOMAIN
```

The Gradle configuration deliberately rejects release tasks without your signing configuration; it does not silently sign a release with a debug key. Back up the keystore securely. Never commit it.

On a Mac, open `mobile/ios/Runner.xcworkspace`, configure your Apple team, bundle ID and signing, then:

```bash
flutter build ipa --release --dart-define=API_URL=https://YOUR_BACKEND_DOMAIN
```

`codemagic.yaml` includes Android debug and unsigned iOS validation workflows. Configure your real API_URL. The iOS workflow produces an unsigned `.app`, **not an installable or App Store signed IPA**. Add your own Apple signing setup for distribution. CI examples do not publish automatically.

## Payment channels

**Web storefront:** Paystack hosted checkout. Put a Paystack **test secret** in backend `.env` or server environment; secret keys never go into Flutter or the browser. The supplied public key alone cannot verify or initialise server transactions. This integration uses Paystack's server initialisation endpoint and therefore does not need a client public key to display its hosted checkout.

Set PUBLIC_URL to your HTTPS origin. In Paystack, configure your webhook to `https://YOUR_BACKEND_DOMAIN/api/paystack/webhook`. Test initialisation, successful/failed/pending payments and delayed notifications before using live credentials.

**Store-distributed Android/iOS builds:** checkout is disabled by default. They can preview, manage producer listings and access completed purchases. Apple/Google billing and storefront eligibility are not implemented in this v1; do not submit it as an in-app purchasing marketplace until that work is complete. Do not bypass this with a WebView or unapproved external link.

**Directly distributed Android APK:** external Paystack checkout can be explicitly enabled for a distribution channel where it is permitted. Set backend `ALLOW_DIRECT_MOBILE_CHECKOUT=true` and compile with `--dart-define=CHECKOUT_CHANNEL=direct`. It opens the provider in the external browser; after paying, return to Library and tap Check payment status. Do not use that build for Play/App Store submission without eligibility review. A debug build connected to a demo backend offers clearly labelled simulated purchases; release builds omit that simulator.

Pending/uncertain real Paystack payments retain their exclusive reservation. There is deliberately no time-based release that could allow a late payment to buy an already resold beat. Operator reconciliation is required for abandoned real reservations. Automatic cancellation/refunds and a durable webhook worker are future work. Duplicate paid notifications do not deliver twice. Refund/dispute notifications place identified orders into review and pause their delivery/earnings; finance must reconcile all relevant provider events, including those without a reference.

## Backend deployment

This v1 uses SQLite WAL and local private file storage to keep setup practical. Run **one API process** with persistent storage. It is not the TypeScript/PostgreSQL/S3 architecture recommended for a large marketplace. Do not run multiple workers or replicas: audio processing is an in-process background task and startup marks interrupted processing as failed. Owners can retry a failed upload.

A Dockerfile is supplied. Build and run with a persistent `/data` volume and a reverse proxy terminating HTTPS. Configure APP_ENV=production, PUBLIC_URL and your secrets through the hosting environment. The production startup guard rejects demo payments and unapproved live-key activation. `.env` must remain private. The Docker image uses an unprivileged user. Do not expose HTTP directly to the public Internet.

Back up the SQLite database using SQLite's online backup API together with the private `masters`, `previews` and `artworks` directories. Test restoration. Copying only the database will not restore purchased audio.

## Commission and payouts

Development default: 15% platform commission, 85% producer share. Each order stores the applied percentage. Provider fees/taxes are not automatically calculated; the platform absorbs provider fees under this v1 ledger model. Set production commercial terms before launch. Amounts are integer Ghana pesewas; currency is GHS. No currency conversion is performed.

Default settlement hold: 7 days. A verified successful payment creates pending producer earnings; time-based maturity makes them available after the hold. This is not proof of provider settlement. Admin must confirm actual settlement before paying a request. Payout instructions are account-private and visible to authorised admin. Withdrawals are manual; no automatic Paystack transfer is performed. Admin must record real transfer evidence before marking a request paid.

## Important scope limits before launch

- No Apple/Google native billing or store purchase verification. Mobile store builds are companion clients.
- No verified email onboarding, admin MFA, collaborator split settlement or automated ownership verification. The ownership declaration and moderation workflow are implemented.
- Password reset requires a working SMTP configuration. Terms/privacy pages are clearly labelled launch templates; supply operator identity, contact, actual retention periods and approved commercial terms.
- Licence records are available as text and generated PDFs; they are not digitally signed contracts. Licence templates require review; exclusivity does not automatically transfer copyright or publishing.
- Uploads support MP3 or WAV masters and PNG/JPEG artwork. Stems ZIPs, resumable uploads, antivirus integration and background download resumes are not implemented.
- Tagged previews are a deterrent, not DRM. Native lock-screen media controls and resilient background playback are not included.
- Files are served through authenticated endpoints, not public buckets. Downloads load the WAV into mobile memory before invoking native Save; default upload limit is 100 MB. Lower it if your target devices require that.
- Authentication uses expiring opaque seven-day sessions, not refresh-token rotation. In-memory rate limits reset on restart and are designed for one process; add a durable gateway before scaling.
- SQLite/local assets and in-process audio jobs should migrate to PostgreSQL/private object storage/a durable queue before material traffic.
- No production crash analytics, automated settlement reconciliation or real refund execution. Logs/audits and development tests exist.

These differences from the original specification are explicit so that this package is not mistaken for an audited, fully launched marketplace.

## Tests

```bash
python -m unittest discover -s tests -v
node --check web/app.js
cd mobile
flutter test
```

See `docs/VALIDATION.md` for checks actually completed in the generation environment. Mobile platform builds and store submission are separate from backend test results.

## Source map

- `mobile/lib/api.dart` — session/API, uploads and purchased downloads.
- `mobile/lib/main.dart` — native catalogue, player, account, editor, producer dashboard and library.
- `server/app.py` — API, security checks, media processing, Paystack, ledger, moderation.
- `server/schema.sql` — database schema and integrity constraints.
- `server/manage.py` — private admin bootstrap and optional demo seeding.
- `web/` — responsive storefront and admin console served by the same origin.
- `desktop-cms/` — installable Windows shell for that same authenticated admin console.
- `scripts/` — local server and native runner generation.
- `tests/` — integration tests for marketplace and payment invariants.

## Official references

- https://docs.flutter.dev/deployment/android
- https://docs.flutter.dev/deployment/ios
- https://paystack.com/docs/payments/webhooks/
- https://paystack.com/docs/payments/verify-payments/
- https://developer.apple.com/app-store/review/guidelines/
- https://support.google.com/googleplay/android-developer/answer/10281818
