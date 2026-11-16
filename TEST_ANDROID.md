# Test GrinoBeats on your Android phone

Requires Android 7.0 or newer on an ARM64 phone. This test version connects to the GrinoBeats backend. It does not contain a live hosted marketplace or an embedded database of beats.

1. On your Windows PC, extract the source ZIP and double-click `START_WINDOWS.bat`. Python 3.12 and FFmpeg with the flite filter must be installed as described in README.md.
2. In `.env`, set `HOST=0.0.0.0`, then restart the server. Keep the PC and phone on the same trusted Wi-Fi network. Allow the server through the Windows firewall for the private network only.
3. Find your PC's IPv4 LAN address using `ipconfig`, for example `192.168.1.10`.
4. Install the supplied Android test APK on the phone. Android may ask you to allow installation from the browser or file manager you use. This APK is a debug build for testing, not a Google Play release.
5. Tap the server icon at the top of GrinoBeats. Enter your PC address, for example `http://192.168.1.10:8000`, and tap Connect. Do not add `/api`.
6. Register a producer, upload a WAV, and submit it for review. Use the private administrator setup command in README.md to create an admin and approve the producer/listing through the web console.
7. For payment testing, use a separate development database with `DEMO_PAYMENTS=true`, or configure a Paystack test secret on the backend. Never use real customer money during these checks.

Changing the test server clears the previous session so credentials are not forwarded to another server. Release builds require HTTPS.

For worldwide access, the next step is deploying the backend at a public HTTPS domain. Running the test server on your PC only makes it available while that PC is running and reachable on your network.
