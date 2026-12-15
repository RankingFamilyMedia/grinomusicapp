# GrinoMusic and GrinoBeats catalogue boundary

The GrinoMusic source inspected for this release exposes a streaming catalogue of `tracks`, artist profiles and track purchases. It does not expose a GrinoBeats-compatible feed of beats with producer ownership, exclusive-sale rights, WAV masters and approved licence disclosures.

GrinoBeats therefore does **not** automatically convert or copy GrinoMusic tracks into exclusive beat listings. Doing that would risk changing an artist's rights, price, producer attribution or existing release state. The app instead promotes GrinoMusic for streaming, monetisation and music sales using the links returned by `/api/config`.

To import existing beats safely, create an approved manifest outside production containing, for each beat:

- the producer's GrinoBeats account ID or a verified account-mapping decision;
- title, genre, BPM, musical key and artwork;
- the original MP3/WAV master and a SHA-256 checksum;
- the producer's ownership declaration, disclosures and approval decision;
- an explicit instruction that the initial price is GHS 300.00 (stored as `30000` integer pesewas).

Import only through an operator-reviewed migration or the normal producer upload/moderation workflow. Do not import public GrinoMusic tracks merely because their metadata contains words such as “beat” or “instrumental”.

Before any future sync is enabled, define and test a signed, read-only source endpoint and a mapping for producer identities. Until then, the existing website catalogue remains untouched.

## Explicit account linking

The integration now supports an explicit account-linking flow. A signed-in GrinoBeats user can select **Connect GrinoMusic** from the account screen. GrinoMusic must already be signed in in the browser; it issues a short-lived, one-time code, and the GrinoBeats server exchanges that code over HTTPS with a server-only bridge key.

The link synchronizes identity metadata only: the GrinoMusic user ID, display name and artist flag. It does not copy passwords, automatically match by email, grant producer approval, change artist verification, copy beats, or move earnings. GrinoBeats remains the source of truth for producer approval, beat ownership, exclusive sales and payouts. Configure `GRINOMUSIC_BRIDGE_KEY` and the matching `GRINO_BEATS_BRIDGE_KEY` on the two servers before enabling it. Keep the feature disabled until both callback URLs and the HTTPS deployment have been tested with dedicated accounts.
