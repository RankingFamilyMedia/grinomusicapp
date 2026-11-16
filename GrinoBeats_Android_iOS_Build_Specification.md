# GrinoBeats — Complete Android and iOS Build Specification

Prepared 15 November 2026. This is an implementation brief for a developer or coding agent, not compiled applications. Build a real connected marketplace, not a UI-only demonstration.

## 1. Product and scope

Build GrinoBeats, a beat marketplace by GrinoMusic. Producers register, upload original beats, set prices, publish listings, track sales and request withdrawals. Artists discover, preview, purchase and download beats with a licence certificate. Admin manages approval, ownership disputes, payments and payouts.

Use one Flutter codebase for Android and iOS, a shared backend and a responsive web administration console. Include a responsive web storefront for Paystack purchases. Keep the initial service independently deployable; integrate existing GrinoMusic accounts only through a documented, authenticated API after inspecting that system. Do not assume access to its database or alter its records.

Default business model: exclusive listings only. Non-exclusive leases may be added later through a separate licence type. Do not represent a beat with previous leases as never licensed. Require disclosure before publication. Brand name and proposed identifiers are configurable: GrinoBeats / com.grinomusic.grinobeats. Verify identifier availability before store configuration.

## 2. Visual design

Follow the approved concept: charcoal background, warm gold action buttons, ivory text and restrained emerald highlights. Reference the GrinoBeats Marketplace and Producer Dashboard image supplied in this conversation. Use original artwork and licensed fonts. Implement accessible contrast, large touch targets, screen-reader labels, text scaling and responsive layouts.

Buyer bottom navigation: Discover, Search, Favourites, Library, Account. Producer workspace: Overview, My Beats, Upload, Sales, Earnings. Let an account be both buyer and producer. Keep the persistent preview player above navigation. Design proper loading, empty, offline, error, unavailable and sold states. Sample metrics must exist only in a clearly marked demo environment.

## 3. Architecture and repository

Recommended architecture: Flutter mobile; TypeScript backend API; PostgreSQL; private S3-compatible object storage; a durable job queue; isolated FFmpeg audio workers; React web storefront and admin console. These are design choices, not claims about current package versions. At implementation, select supported releases, validate compatibility against official documentation and commit dependency lockfiles.

Suggested structure:

```text
apps/mobile/
apps/storefront/
apps/admin/
services/api/
services/worker/
packages/contracts/
infra/
docs/
```

Separate development, staging and production configuration, databases, storage and payment credentials. Supply a local development setup and repeatable database migrations. Use integer minor currency units and explicit currency codes. Store timestamps in UTC and display local time. Do not introduce exchange rates without a defined source and accounting policy.

## 4. Accounts and permissions

Implement email/password registration, email verification, login, password reset, logout, session revocation and account deletion requests. Use a maintained authentication solution or securely hashed passwords, short-lived access tokens and rotating refresh sessions. Store mobile credentials in platform secure storage. Require MFA for administrators and sensitive producer payout changes.

Producer onboarding collects display name, unique handle, biography, country, genres, profile image and ownership declarations. Separate legal/payout information from public profiles. States: pending, approved, restricted, suspended. Default publication requires admin approval; allow trusted-producer auto-publication only through an admin setting. Permission checks belong on the server for every operation. Never accept role changes from client claims.

Include terms and privacy acceptance with version, timestamp and account identity. Support reporting listings and users, blocking users and contacting support. Account deletion removes or anonymises eligible personal data while retaining necessary transaction records under a documented retention policy.

## 5. Producer dashboard and upload workflow

Dashboard shows published beats, unique qualifying preview plays, completed sales, pending earnings, available balance and payout history. Calculate actual metrics from backend events; explain reporting delays.

Beat editor fields: title, description, artwork, genre, subgenre, mood, BPM, musical key, tags, currency, exclusive price, producer credits, collaborator splits, samples and previous-licence disclosures. Require a WAV master; permit an MP3 master and optional stems ZIP. Limits must be configurable, documented and enforced server-side. Validate true media formats, duration, checksums, archive contents and upload ownership. Protect workers from archive bombs and malformed media. Scan uploads before processing.

Upload states: draft → uploading → processing → awaiting_review → published; additional rejected, suspended, reserved, sold and archived states. Support retry/resume for large uploads. Failed audio processing must leave originals private and expose an actionable error. Listing publication requires approved assets, a valid price, confirmed rights and an approved licence version.

Generate a tagged, lower-quality streaming preview using the worker. Keep masters, stems and purchased deliverables private. Public preview tagging discourages copying but cannot prevent recording. Detect BPM/key only as optional suggestions; producers confirm them. Draft edits must not overwrite the asset and licence snapshots attached to completed purchases.

Producer actions: save draft, submit for review, edit, unpublish, view sale details and request payout. Sold exclusive beats cannot be relisted or repriced. Rights disputes may restrict distribution without deleting the audit trail.

## 6. Discovery and audio

Discovery includes featured beats, new releases and genre collections, especially Afrobeats, Dancehall, Highlife and Amapiano. Search/filter by producer, title, tags, genre, mood, BPM range, key, price and availability. Use pagination and indexed queries. Mark paid placements clearly. Start recommendation ranking with transparent rules rather than claiming an unbuilt AI engine.

Beat detail includes artwork, producer profile, metadata, tagged preview, included files, exclusive status, previous licences if any, price and readable licence summary. Implement one audio session across screens, seek/progress, queue, interruption handling, headphone disconnect behaviour and background playback where configured. Artwork and metadata should appear in native media controls. Favourites require authentication; discovery and previews may be used as a guest.

## 7. Licensing and ownership

Collect an exclusive-listing warranty: the producer controls the stated rights, has disclosed collaborators, cleared samples, disclosed existing licences and will not sell the listing elsewhere while exclusively listed. A declaration is evidence, not proof of ownership. Provide admin review and a documented rights-complaint process.

Before checkout, show what the buyer receives: files, permitted commercial use, distribution, credits, publishing/master ownership, royalty terms, Content ID restrictions and treatment of earlier licences. Do not equate exclusivity with automatic copyright transfer. Use versioned licence templates reviewed before launch. No silent licence changes after purchase.

Generate an immutable certificate/PDF from the purchased snapshot, including order ID, beat ID, asset checksum, buyer/producer names, licence version, purchase timestamp, currency and amount. Any public verification page must reveal minimal information. Record acceptance and maintain an audit trail. Do not auto-enrol sold beats in Content ID.

## 8. Payments and exclusive-sale safety

Implement payment providers behind a common adapter. Paystack serves the web storefront; use the public key already supplied through environment configuration. Never embed secret keys in Flutter, JavaScript bundles or source control. Configure secrets only on the backend. Begin in test mode. A public key alone is insufficient for production payments or payouts.

Mobile store distribution: assess current Apple and Google digital-goods requirements for the actual storefront and distribution channel. Do not assume commercial beat licences automatically qualify for an exception or a reader-app entitlement. Use store billing where required; enable alternative checkout or external links only where the applicable programme permits and all enrolment requirements are met. Default unsupported routes to disabled, with truthful availability text. No disguised WebView checkout or unapproved steering.

Prepare Apple/Google billing adapters with server receipt or purchase-token verification, transaction ownership binding, transaction deduplication, refunds/revocation notifications and entitlement reconciliation. Resolve each store product/price mapping before displaying a buy button. Arbitrary producer prices cannot simply be assumed to map to store products. Document the supported mobile pricing model and any storefront constraints. A checkout route is not complete until tested in the relevant sandbox.

Server checkout flow:

1. Authenticate the buyer and reject self-purchase. Load the current approved beat and server price.
2. In a database transaction, lock the beat and create an exclusive reservation, order, price snapshot and licence snapshot. Enforce one active reservation or completed exclusive sale per beat with database constraints.
3. Create a provider payment attempt with a server-generated unique reference and idempotency key. Record uncertain/time-out responses for reconciliation instead of initiating duplicate charges blindly.
4. Present the approved provider flow. A client callback is never evidence of payment.
5. For Paystack, authenticate the webhook signature, deduplicate events and verify the transaction with Paystack on the server. Match reference, account/order binding, successful status, currency and exact expected amount. Persist provider IDs uniquely.
6. Atomically commit the winning exclusive sale, record the financial ledger, mark the beat sold and create its entitlement. Generate documents and notifications with retryable background jobs.
7. A competing or late successful payment must never create a second exclusive entitlement. Route it to refund/reconciliation, notify the buyer and retain the complete audit trail.

Reservations need configurable expiry, provider-pending reconciliation and payment-window handling. Never release an uncertain paid order solely because a browser closed. Before accepting a later order, reconcile the earlier provider state where practical; the database winning-sale rule remains authoritative. Refunds need explicit rights handling: do not automatically relist a beat after assets have been delivered.

Use a durable webhook inbox and transactional outbox. Handle duplicate, delayed and out-of-order provider events. Never credit earnings from an unverified client response.

## 9. Downloads and buyer library

The buyer library lists fulfilled purchases, pending payments, licences, receipts and download actions. Check ownership, order status and restrictions before issuing a short-lived signed download URL. Never expose permanent private object paths. Add rate limits and download logs. Expired links can be regenerated after reauthorisation. Support native file saving/sharing and resume where supported. Keep invoice and licence access clear even when a payment is under review.

Store reconciliation must recover a verified transaction after an app reinstall or interrupted callback using the same authenticated account. Restore access only for the correct purchaser. Do not promise that already downloaded files can be remotely revoked.

## 10. Earnings, splits and withdrawals

Use an append-only financial ledger, separating gross receipts, provider/store fees, taxes where applicable, platform commission, producer payable, holds, refunds and payout movements. Commission is admin configurable with versioned changes; for development only seed a clearly labelled 15% example. Snapshot the applicable rate at sale. Define who bears fees and refunds before production.

Collaborator splits must total 100% of the producer share and be accepted before publication. If split onboarding is incomplete, block that listing rather than silently redirect money. Separate pending, held, available and paid balances. Availability depends on settlement and configured hold rules, not just a successful payment message.

Payout details are private, access controlled and verified using supported provider/country capabilities. Do not assume every country supports Mobile Money payouts or automated transfers. Start with admin-reviewed payout requests. Reserve the balance transactionally, require approval, track provider references and reconcile completion/failure. Prevent duplicate withdrawals and release reserved funds only on a confirmed failed/cancelled payout. Manual payouts require recorded evidence and audit history. Changing payout details triggers re-verification and a configurable security hold.

## 11. Admin console

Provide user/producer approval, beat moderation, processing errors, licence-template versioning, order/payment investigation, transaction reconciliation, refund review, payout approval, reports, support tickets, ownership disputes, featured collections and configuration.

Use least-privilege roles for support, moderator, finance and super admin. Log sensitive actions with actor, time, reason and relevant before/after values. Protect admin sessions with MFA. Never add an unauthenticated setup endpoint or fixed default password. Bootstrap the first admin through a controlled deployment command. CSV exports must escape spreadsheet formulas and respect permissions.

## 12. Data and API contracts

Core entities: users, sessions, profiles, producer_verifications, beats, beat_versions, beat_assets, genres, tags, beat_tags, favourites, preview_events, licence_templates, licence_versions, ownership_declarations, collaborator_splits, split_acceptances, reservations, orders, order_items, payment_attempts, provider_events, store_transactions, entitlements, licence_certificates, ledger_accounts, ledger_entries, payout_accounts, payouts, refunds, disputes, reports, notifications, audit_events and outbox_jobs.

Document foreign keys, indexes, state-transition constraints and deletion rules in migrations. Enforce unique payment references/provider transaction IDs and one winning exclusive sale per beat. Balance ledger transactions per currency. Scope object storage paths and database queries to authorised users.

Publish an OpenAPI contract covering auth/profile, producer onboarding, upload initiation/finalisation, beat management, search/detail, preview, favourites, checkout, payment status, provider webhooks, store verification, orders, licences, signed downloads, earnings, payout requests, moderation, reports and account deletion. Use consistent error codes, request IDs, pagination and server validation. A client must never be able to submit an authoritative balance, commission, role or paid status.

## 13. Security and operations

Use TLS, strict secret handling, parameterised queries, server validation, per-route rate limits, upload quotas, webhook authentication and dependency scanning. Configure CORS narrowly; protect cookie-based admin requests against CSRF. Do not log access tokens, private audio URLs, full payment credentials or sensitive identity documents.

Add structured logs, crash reporting with personal-data scrubbing, health checks, queue monitoring, failed-job retry/dead-letter handling, payment reconciliation alerts, database backups and a tested restoration procedure. Define storage/bandwidth limits and retention. Provide an admin kill switch for checkout and uploads without removing access to existing purchased files unnecessarily.

## 14. Verification and acceptance criteria

Automate meaningful backend integration tests against PostgreSQL and critical mobile flows. Specifically verify:

- Producer onboarding → upload → processing → approval → publication.
- Invalid files, unauthorised asset access and failed processing.
- Search, preview audio, favourites and buyer library.
- Client price tampering, wrong currency/amount, forged webhook and cross-account transaction reuse.
- Duplicate webhooks and store notifications cause one sale and one ledger posting.
- Two simultaneous exclusive checkouts result in one entitlement; late second payment enters refund handling.
- Pending payment across reservation expiry, interrupted callbacks and provider downtime.
- Expired signed links, blocked private files and authorised re-downloads.
- Collaborator splits, fee/commission snapshots, refunds, payout reservations and failed-payout reconciliation.
- Role escalation, another producer's listing edit, account deletion and admin audit events.
- Android/iOS audio interruption, backgrounding, file saving, accessibility and small-screen layouts.

Run Flutter analysis/tests, backend lint/type checks, database integration tests and responsive web checks. Validate Android on an emulator and physical device; iOS on simulator and physical device where available. Report exactly which checks ran. If an SDK, credential or Apple build environment is missing, mark the affected step blocked rather than claiming it passed.

## 15. Build and release deliverables

Deliver the complete source repository, migrations, sample environment files without secrets, local setup, API documentation, architecture notes, operator guide, payment/payout configuration instructions, CI workflows and test results.

Android: generate a signed release AAB for Google Play and a signed APK for direct testing once signing credentials are configured. Keep keystores/passwords out of source control and document secure backup. Confirm current Play target SDK requirements before release.

iOS: include the Xcode project, capabilities, usage descriptions and an archive/IPA build workflow on macOS or Codemagic with the user's Apple signing setup. Never claim a Linux-only environment produced a verified signed iOS release. Submit to TestFlight only when explicitly authorised and signing/account configuration is available.

Provide app icon, launch screen, store screenshot checklist, support/privacy/account-deletion URLs, review-account setup and accurate privacy/Data Safety disclosures. Use current store forms and declare actual SDK data collection. Leave no production sample accounts, fake sales, hard-coded earnings or exposed admin credentials.

## 16. Implementation order and completion reporting

1. Create architecture, migrations, authentication and permissions.
2. Build upload processing and producer dashboard.
3. Build catalogue, search, player and responsive storefront.
4. Implement licences, reservation-safe checkout, verified payments and private delivery.
5. Add ledger, split acceptance, reviewed payouts and admin operations.
6. Complete mobile store billing routes, device testing, release configuration and documentation.

Proceed with reasonable implementation defaults and document them. Ask only for actual blockers such as unavailable backend credentials, existing GrinoMusic integration access, production commercial terms or signing accounts. Never request secret keys in a chat message. Keep deployment and real-money activation as explicit release operations. At handover distinguish working/tested code, sandbox-only integrations, externally blocked configuration and remaining release actions.

## Official payment-policy references

Checked for this brief on 15 November 2026; recheck before implementation and submission because requirements vary by storefront and programme.

- Apple App Review Guidelines: https://developer.apple.com/app-store/review/guidelines/
- Apple reader-app eligibility: https://developer.apple.com/support/reader-apps/
- Google Play Payments policy guidance: https://support.google.com/googleplay/android-developer/answer/10281818

