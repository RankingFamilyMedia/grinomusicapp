# GrinoBeats / GrinoMusic synchronization

GrinoBeats is a separate native marketplace backend. The Android app must be
built with the real HTTPS GrinoBeats API origin through `--dart-define=API_URL`;
`https://grinomusic.org` is the main PHP website and is not a substitute for
that REST origin. The app's read-only catalogue connection is configured
separately with `--dart-define=GRINOMUSIC_URL=https://grinomusic.org`.

## What is synchronized

- Existing GrinoMusic accounts can be explicitly linked from GrinoBeats using
  the one-time authorization bridge.
- The bridge shares only the main user ID, display name and artist flag. It
  never copies passwords, automatically matches by email, grants producer
  approval, transfers earnings, or changes copyright ownership.
- GrinoBeats producer accounts, beat uploads, orders, licences and payouts stay
  in the GrinoBeats backend. A producer must still be approved in GrinoBeats.
- Public GrinoMusic catalogue and Spotlight are read-only sections requested
  from `/native/catalog` and `/native/spotlight` and filtered to the approved
  instrumental accounts. Ordinary songs are not converted into purchasable
  beats.

## Required server configuration

Configure the same randomly generated 32+ character bridge secret on both
servers, but never commit it:

- Main platform: `GRINO_BEATS_BRIDGE_KEY` and
  `GRINO_BEATS_BRIDGE_CALLBACK_URL=https://<beats-api>/api/integrations/grinomusic/callback`.
- GrinoBeats backend: `GRINOMUSIC_BRIDGE_KEY`,
  `GRINOMUSIC_URL=https://grinomusic.org`, and
  `PUBLIC_URL=https://<beats-api>`.

Keep the bridge disabled until the GrinoBeats API is deployed with persistent
database/storage and both callback directions have been tested with dedicated
accounts. The app should not be published with `API_URL=https://grinomusic.org`.
