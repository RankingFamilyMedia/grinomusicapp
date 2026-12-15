# GrinoBeats CMS for Windows

This is an installable desktop shell for the existing GrinoBeats web
administration console. It uses the same backend, database and role checks as
the storefront. It does not contain an admin password, bypass approval rules,
or create a second copy of marketplace data.

The admin console currently provides the backend controls for:

- producer approval and restriction;
- beat moderation and suspension;
- payout review and manual payment evidence;
- order/payment verification and refund review;
- reports and audit history.
- full account control: create buyer, producer and administrator accounts,
  edit roles and profile data, disable accounts, and reset passwords;
- catalogue control: create beat listings for approved producers, upload MP3
  or WAV masters and artwork, edit metadata and prices, and send listings through the
  existing audited moderation flow;
- first-run mobile notification controls: enable/disable the prompt, edit its
  buyer/producer question, change producer guidance, and choose its frequency.

## Configure and build

From this directory in PowerShell:

```powershell
$env:GRINOBEATS_CMS_URL = "https://YOUR-DEPLOYED-GRINOBEATS-BACKEND"
npm install
npm run dist:win
```

The installer is written to `dist/`. For local development, use
The packaged installer opens `https://beats.grinomusic.org` by default. For
local development, set `GRINOBEATS_CMS_URL=http://127.0.0.1:8000` before
`npm start`.

The desktop CMS cannot make `grinomusic.org` act as the GrinoBeats API. The
configured URL must be the deployed FastAPI GrinoBeats origin, with persistent
database/storage and production payment configuration. Sign in with an
administrator account after installation; normal users do not receive the
Admin navigation or admin API access.

Account and catalogue changes are written to the same GrinoBeats database as
the mobile app. Accounts are disabled rather than deleted, paid beats and
orders remain locked, and every administrative change is written to the audit
history. The CMS installer itself does not contain a password or payment key.

The notification panel is part of that shared admin console. It does not send
email or push notifications by itself; it controls the in-app onboarding
message shown by the native app. Push delivery requires a separate approved
FCM/APNs deployment and is intentionally not implied by this setting.
