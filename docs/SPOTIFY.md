# Spotify

Implemented: Authorization Code with PKCE (no client secret in the app),
custom-scheme redirect `retrotv-spotify://callback`, token refresh, tokens in
the Keychain, `GET /v1/me/player/currently-playing` polled every 5 s while
the app is playing (10 s when not), 429 Retry-After respected with doubling
back-off, `QUOTA_EXCEEDED` stops polling for at least an hour instead of
retrying, "open in Spotify" links, track search (mixtapes) and private
playlist creation (opening a received mixtape).
Scopes: `user-read-currently-playing user-read-playback-state
user-modify-playback-state playlist-modify-private`. People who connected
before a scope was added must reconnect once (the app shows a button).

| Feature | Endpoint | Scope |
| --- | --- | --- |
| My channel, Same Frequency | `GET /v1/me/player/currently-playing` | user-read-currently-playing |
| Listen along | `PUT /v1/me/player/play` (Premium) | user-modify-playback-state |
| Mixtape song search | `GET /v1/search?type=track&limit=10` | none |
| Open a mixtape in Spotify | `POST /v1/me/playlists`, then `POST /v1/playlists/{id}/items` | playlist-modify-private |

Settings → Diagnostics lists the scopes Spotify actually granted, the poll
interval, and every 429 (rate limit or quota) seen.

## Platform limits (checked December 2026)

- New apps run in **Development Mode**: the app owner needs Spotify Premium
  and at most **5 users** you add by email can sign in. Everyone else gets a
  403 ("not allowed"), which the app explains. Extended quota is only granted
  to established businesses.
- There is **no public API** for friends' listening activity, Jam, or lyrics.
  Friends' listening is therefore shared through our own backend, opt-in.
  "Listen together" opens the song in Spotify; Jam must be started in Spotify.
  **Same Frequency** is our own estimate from shared listening and never
  claims an official Jam (see docs/SAME_FREQUENCY_AND_MIXTAPES.md).
- February 2026 changes: search returns at most 10 results per page;
  playlists are created with `POST /me/playlists` and filled with
  `POST /playlists/{id}/items` (the old `/users/{id}/playlists` and
  `/tracks` paths are gone). Quota is per developer account; a 429 with
  reason `QUOTA_EXCEEDED` must not be retried automatically.
- Lyrics need a licensed provider (Musixmatch / LyricFind commercial
  agreement). The app has a provider interface and ships only original sample
  lyrics for three fictional demo songs.

## Setup (done by the account owner)

1. developer.spotify.com → Dashboard → Create app.
2. Redirect URI: `retrotv-spotify://callback`. APIs: Web API. iOS bundle ID
   `com.studiorealhese.retrotv`.
3. User Management → add each tester's Spotify email (max 5).
4. The **Client ID** (never the secret) is set as `SPOTIFY_CLIENT_ID` in
   `project.yml`. It is public by design with PKCE.
