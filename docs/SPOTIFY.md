# Spotify

Implemented: Authorization Code with PKCE (no client secret in the app),
custom-scheme redirect `retrotv-spotify://callback`, token refresh, tokens in
the Keychain, `GET /v1/me/player/currently-playing` polled every 5 s while
the app is open, 429 Retry-After respected, "open in Spotify" links.
Scopes: `user-read-currently-playing user-read-playback-state`.

## Platform limits (checked December 2026)

- New apps run in **Development Mode**: the app owner needs Spotify Premium
  and at most **5 users** you add by email can sign in. Everyone else gets a
  403 ("not allowed"), which the app explains. Extended quota is only granted
  to established businesses.
- There is **no public API** for friends' listening activity, Jam, or lyrics.
  Friends' listening is therefore shared through our own backend, opt-in.
  "Listen together" opens the song in Spotify; Jam must be started in Spotify.
- Lyrics need a licensed provider (Musixmatch / LyricFind commercial
  agreement). The app has a provider interface and ships only original sample
  lyrics for three fictional demo songs.

## Setup (done by the account owner)

1. developer.spotify.com → Dashboard → Create app.
2. Redirect URI: `retrotv-spotify://callback`. APIs: Web API. iOS bundle ID
   `com.studiorealhese.retrotv`.
3. User Management → add each tester's Spotify email (max 5).
4. Copy the **Client ID** (not the secret) into Codemagic env var
   `SPOTIFY_CLIENT_ID` in group `retrotv_signing`, then rebuild.
