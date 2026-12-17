# Spotify

Something Stupid never plays or stores audio. Spotify plays the music; this
app reads what is playing and, only after the user taps Play, asks Spotify to
start a song or playlist.

## What is implemented

| Piece | How | Where |
| --- | --- | --- |
| Sign-in | Authorization Code + **PKCE** in `ASWebAuthenticationSession`, redirect `retrotv-spotify://callback`. No client secret anywhere. `state` checked. | `Spotify.swift` (`SpotifyAuth`) |
| Tokens | Keychain only. Refresh 60 s before expiry, **single-flight** (Spotify may rotate the refresh token). Refused refresh (`invalid_grant`) → "session expired, connect again". | `MusicModel.validAccessToken` |
| Disconnect | Deletes tokens from the Keychain, drops the App Remote token, clears state. Revoke fully at spotify.com/account/apps. | `MusicModel.disconnect` |
| Now playing (pull) | `GET /v1/me/player/currently-playing`: track, artists, album, artwork, track ID, progress, playing/paused, **context** (playlist/album URI). Every 5 s while playing, 10 s paused, foreground only. | `SpotifyAPI.currentlyPlaying` |
| Now playing (push) | **App Remote** (Spotify iOS SDK 5.0.1) subscribes to player state while the Spotify app runs on this iPhone. Track changes arrive instantly; polling drops to a 30 s safety net. One Web API call per new song fills in artwork. | `SpotifyRemote.swift`, `MusicModel.applyRemote` |
| Play a gift | User taps **Play in Spotify** on a CD. Order: App Remote `play` (Spotify connected) → Web API `PUT /me/player/play` on the active or best device (`GET /me/player/devices`) → App Remote `authorizeAndPlayURI` (opens Spotify and plays, works with no active device) → open the `open.spotify.com` link. | `MusicModel.playGift`, `AppModel.playGift` |
| Playlist gifts | Pasted playlist link → `context_uri`. Picked songs → a private playlist in the recipient's account (once), else `uris` in order. | `AppModel.playGift`, `createPlaylist` |
| Rate limits | 429: wait `Retry-After`, doubling on repeats (max 10 min). 429 `QUOTA_EXCEEDED`: stop for ≥ 1 h, no auto-retry. | `MusicModel.refreshNow` |
| Debug log | Settings → Diagnostics → **Spotify log**: auth steps, endpoints + status codes, devices, track changes, gift decisions. Share/copy. Tokens are never logged and are also regex-redacted. | `SpotifyLog.swift` |

### Scopes (and why)

| Scope | Used for |
| --- | --- |
| `user-read-currently-playing` | the TV screen, Same Frequency |
| `user-read-playback-state` | device list for gift playback |
| `user-modify-playback-state` | start a gift / listen along (Premium) |
| `playlist-modify-private` | turn a picked-songs CD into a private playlist |
| `app-remote-control` | App Remote live updates and playback on this iPhone |

Not requested: email, country, product, library, follows, top items. People
who connected before a scope was added see **Reconnect to allow new
permissions** in the Spotify screen.

## What Spotify does not offer (so we don't fake it)

- No friends' activity, **no Jam API**. Friends' listening is shared through
  our own backend, only when each person turns on "Share my listening".
  **Same Frequency** compares two shared track IDs and positions and never
  claims to be a Jam.
- No lyrics API. The LRCLIB test source was **removed**: Developer Policy
  III.5 forbids combining Spotify content with lyrics from another service,
  and III.6 forbids syncing sound recordings with visual media. Only the
  original lyrics written for the three demo songs remain.
- No playback through this app. No audio download, caching or relay.

## Dashboard setup (account owner)

1. developer.spotify.com → Dashboard → your app (Client ID
   `b57c8fdb73024e1ea34665f8f46bdefd`).
2. **Redirect URIs**: `retrotv-spotify://callback` (sign-in *and* App Remote).
3. Scopes are not set in the Dashboard: the app requests them at sign-in (list above). The current Dashboard has no separate "APIs used" checkbox.
4. **iOS app bundle**: `com.studiorealhese.retrotv`. App Remote refuses apps
   whose bundle ID isn't registered.
5. **User Management**: add each tester's name and Spotify account email.
   Personal tier: you plus **5** people.
6. Your own account needs **Premium** (Spotify requires it for every
   Personal/Development app since March 2026).

See `docs/SPOTIFY_INTEGRATION_REPORT.md` for access tiers, policy and the
iPhone test plan.
