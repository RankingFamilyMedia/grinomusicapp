# GrinoBeats cPanel Python application

This package runs the existing GrinoBeats FastAPI backend through cPanel
Passenger. It is separate from the GrinoMusic PHP document root and keeps the
SQLite database and uploaded masters outside the public web directory.

## cPanel setup

1. Create a dedicated subdomain, preferably `beats.grinomusic.org`, and point
   its document root at the Python application. Do not point the existing
   GrinoMusic document root at this package.
2. In **cPanel → Setup Python App**, create an application with Python 3.11 or
   newer, application root `grinobeats-api`, startup file
   `passenger_wsgi.py`, and entry point `application`.
3. Upload the contents of this deployment package into the application root.
   The root must contain `passenger_wsgi.py`, `server/`, `web/`, and `assets/`.
4. Use cPanel’s **Run Pip Install** action with `server/requirements.txt`.
5. Add the variables from `.env.example` in the Python App environment section.
   Keep Paystack and bridge secrets out of files and source control.
6. Restart the application. Verify:

   `https://beats.grinomusic.org/api/config`

   must return JSON, not the GrinoMusic HTML page.

## Required host checks

Run these in the cPanel Terminal as the account user:

```bash
command -v ffmpeg
ffmpeg -version
```

MP3 validation and tagged preview generation require FFmpeg with the `flite`
filter. If the host does not provide it, the API will remain online but MP3
uploads will correctly return a configuration error until the host enables
FFmpeg. WAV uploads still require the existing WAV validation path.

The `DATA_DIR` directory must be writable by the cPanel account and must not
be inside `public_html`. The app creates its SQLite database, previews,
artwork, profiles, incoming files, and private masters there.

## Mobile build URL

Once the health check returns JSON, build GrinoBeats with the API origin only:

```powershell
flutter build appbundle --release `
  --dart-define=API_URL=https://beats.grinomusic.org `
  --dart-define=GRINOMUSIC_URL=https://grinomusic.org
```

Do not use `https://grinomusic.org` as `API_URL`; that is the main catalogue
site, not the GrinoBeats API.
