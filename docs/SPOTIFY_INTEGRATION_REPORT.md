# Spotify integration: feasibility report

Date: 17 December 2026. Status: **code complete, NOT verified on an iPhone.**
Do not treat the integration as finished until the checklist at the end has
been run on a physical iPhone with a real Spotify account.

## 1. Where things stand

| Area | State |
| --- | --- |
| Real OAuth (PKCE, no secret), refresh, disconnect | Implemented earlier; hardened now: single-flight refresh, full logging. |
| Current song, artist, artwork, track ID, progress, play/pause, track changes | Implemented (Web API). **New:** live push via App Remote while Spotify runs on the iPhone; playing context (playlist/album URI). |
| Gift playback (song, playlist, picked songs) | **New:** explicit **Play in Spotify** with a 4-step fallback chain (see §4). Before this it only opened a link. |
| Friends / Same Frequency | Implemented earlier: opt-in sharing, track-ID comparison, never called a Jam. Needs Spotify's confirmation before public release (§5). |
| Lyrics | **LRCLIB removed** (policy). Real songs show no lyrics. |
| Debug logs | **New:** Settings → Diagnostics → Spotify log (share/copy), plus live status rows. |
| Mock data | Demo songs only appear when Spotify isn't connected and are labelled DEMO. A connected account never shows demo songs. |

What was checked here: the code, the official SDK headers (v5.0.1), and
Spotify's official policy and tier pages. What was **not** possible here:
compiling (this machine is Windows; builds run on Codemagic) and any test on
a phone. Unit tests for the new logic are in
`RetroTVTests/SpotifyIntegrationTests.swift` and run on the next CI build.

## 2. Authentication

- Authorization Code with PKCE (S256, 64-char verifier, `state` checked) in
  `ASWebAuthenticationSession`. The Client ID is public by design; no client
  secret exists in the app, the repo or CI.
- Tokens: Keychain. Access tokens last 1 hour; refreshed 60 s early. Only one
  refresh runs at a time, because Spotify may hand out a new refresh token
  and a second parallel refresh with the old one could fail.
- Refresh refused (revoked in Spotify, password change, app removed from
  User Management) → the app says "session expired, connect again".
- Disconnect removes tokens from this iPhone. Spotify-side revocation is at
  spotify.com → Account → Apps (we can't revoke via API).
- Scopes, and why each is needed: see `docs/SPOTIFY.md`. Five scopes, no
  email, country or subscription data.

## 3. Listening activity and quota

- **Push (preferred):** App Remote subscribes to player state while the
  Spotify app is running on the same iPhone. Track changes and play/pause
  arrive instantly; polling slows to one call per 30 s.
- **Pull (fallback):** `GET /me/player/currently-playing` every 5 s while
  playing, 10 s when paused, foreground only. This covers listening on
  another device (Mac, speaker), which App Remote can't see.
- Quota: Personal apps share one quota across all apps of the developer
  account; limits per endpoint bucket are unpublished. One foreground user
  costs ≈ 12 calls/min polling, ≈ 2–3/min with App Remote. 429 handling:
  wait `Retry-After` and double; `QUOTA_EXCEEDED` stops for ≥ 1 hour.
- Playlist information: the playing **context URI** (e.g. which playlist) is
  read. Fetching a playlist's name/cover (`GET /playlists/{id}`) is still
  available but not wired into the UI in this phase.
- Not available from Spotify: anything in the background beyond iOS's
  occasional background refresh. The widget shows the last known song.

## 4. Gifts: how a CD starts playing

Only after the recipient taps **Play in Spotify** (never automatically):

1. **App Remote `play`**: Spotify is open on this iPhone and connected → plays at once; the user stays in our app.
2. **Web API `PUT /me/player/play`** on the active device, else this iPhone, else any controllable device (`GET /me/player/devices`). Needs Premium.
3. **App Remote `authorizeAndPlayURI`**: no device active → opens the Spotify app, which plays the URI and returns to our app. The first time, Spotify shows a one-off "allow control" screen. Works even if the recipient never signed in to Spotify in our app.
4. **Link** `open.spotify.com/…`: opens the item in Spotify (or the web if Spotify isn't installed); the user presses play.

| Situation | Result |
| --- | --- |
| Premium, Spotify open anywhere | Plays on that device (step 1 or 2). |
| Premium, Spotify closed | Spotify opens and plays (step 3). |
| Free account | Step 2 returns `PREMIUM_REQUIRED` → link opens; message explains. In step 3 Spotify decides (Free often gets shuffle). |
| Not signed in to Spotify in our app | Step 3, else step 4. |
| Spotify not installed | Link opens on the web. |
| Demo songs | "Demo song, not on Spotify". |

Payload by CD type: **Single** → `spotify:track:…`; **pasted playlist** →
`spotify:playlist:…`; **picked songs** → a private playlist in the
recipient's account (made once, reused), otherwise the songs in order.
No audio is streamed, cached or relayed by us.

## 5. Friends and Same Frequency

- There is **no Jam API**. The app never says "Jam"; "Listen along" is
  described as following a friend's song through your own Spotify.
- Spotify offers no friend activity, so each person's now-playing goes to our
  backend only if they turn on **Share my listening** (off by default).
- **Same Frequency** compares the two shared track IDs and positions on the
  iPhone and says you *appear* to be listening to the same song.
- Policy risk (needs Spotify's answer during Business review): the Developer
  Terms require **explicit consent** for any use of a user's Spotify data
  other than showing it back to that user (we have an opt-in switch) and
  restrict passing Spotify Content to third parties. Showing a friend's
  now-playing is a social use Spotify should confirm in writing before public
  release.

## 6. Lyrics and custom presentations

Source: Spotify Developer Policy (the published version is "effective 7
January 2027"; Personal and Business texts are identical).

| | |
| --- | --- |
| **Supported** | Showing the current song's title, artist and cover **with Spotify attribution and a link back to Spotify** (II.4). Starting playback after a tap. Making private playlists. |
| **Needs approval or licensing** | Any lyrics alongside Spotify music, even licensed (Musixmatch/LyricFind): III.5 forbids lyrics from another service integrated with Spotify content, so this needs Spotify's written permission (in practice a partnership). Selling anything inside the app (see §7). Social sharing of now-playing (see §5). |
| **Not possible** | Spotify's own lyrics (no API). Syncing Spotify audio to visuals: photo slideshows, animations or lyrics timed to the song (III.6). Jam. Downloading or redistributing audio. |
| **Safe with original or licensed media** | Letters, stickers, photos, memories and decorations shown on their own, not timed to the Spotify song (the Memory CD slideshow already isn't). The sender's **own** recordings and **own** lyrics on an Original CD, hosted by us; no Spotify content mixed in. |

Before release: **Spotify attribution** (logo plus "Listen on/Open Spotify"
link) is required wherever cover art or metadata appears (II.4). The app
doesn't have it yet. It needs Spotify's official logo files, which is a
design task for the next phase.

## 7. Developer access and public release

Official sources (December 2026): Spotify for Developers access-tiers page,
February 2026 changelog, 23 July 2026 quota update, Developer Policy and
Terms.

| | Personal (where we are) | Business |
| --- | --- | --- |
| Who | Anyone; "build for yourself", non-commercial | Registered company/organisation with a public product |
| Users | You + **5** people added in User Management | All Spotify users |
| Owner Premium | **Required** | n/a |
| Endpoints | Reduced set since Feb 2026 (all ours are still available) | Full |
| How | Default for new apps | "Apply for Business access" in the Dashboard: business verification + review of the integration. No published timeline. |

Answers to your questions:

- **Configuration you need:** Premium on the developer account; app settings as in `docs/SPOTIFY.md` (redirect URI, iOS bundle ID `com.studiorealhese.retrotv`, testers in User Management).
- **What you can test with your own account:** everything in the checklist. Gift playback through the Web API needs Premium on the *listening* account; yours already has it.
- **How many testers:** 6 Spotify accounts in total (you + 5). TestFlight allows far more, but extra people can't sign in to Spotify (403 "not allowed", which the app explains). Treat App Remote's "open Spotify and play" as needing an allow-listed account too.
- **Is Business approval needed for public release?** **Yes.** Personal is capped at 5 users and is non-commercial.
- **Requirements for approval:** a registered business (sole trader/company registration), business verification, a public product, policy compliance (attribution, no lyrics, no sync, consent for sharing, privacy policy, no "Spot…" name: "Something Stupid" is fine), and an integration review.
- **Monetisation:** depends on whether Spotify classes us as a *Streaming* app (we start playback). Streaming apps may not sell the app, take in-app payments or show ads in the app (IV.2). Non-streaming apps may show ads/sponsorships and sell the app, but never put Spotify features behind a paywall (IV.3). Paid stickers or CD designs are therefore **not confirmed allowed**; ask Spotify about the exact model in the Business application before building payments.

## 8. TestFlight checklist (needs you)

### Before the build

1. Dashboard as in `docs/SPOTIFY.md` (done 17 Dec 2026: redirect URI saved, iOS bundle ID registered, one friend in User Management). A friend who installs from TestFlight also needs a TestFlight invite: internal testers are App Store Connect users; external testers need Beta App Review once.
2. Optional, for a real two-person gift test: set `SUPABASE_URL` and `SUPABASE_ANON_KEY` in Codemagic (`docs/BACKEND.md`). Without them the build uses the on-device demo backend: you can burn a CD to the demo friend and play it from **My CDs → Made by me**, but a second person won't receive it.
3. Push `main` (CI runs the unit and UI tests), then push a tag such as `v0.2.0` to start the TestFlight workflow.

### On the iPhone

Open Settings → Diagnostics → Spotify while testing; afterwards use **Spotify log → Share log**.

| # | Test | Pass when |
| --- | --- | --- |
| 1 | Settings → Spotify → Connect | Spotify's page lists the 5 permissions; the app shows "Connected as …"; the log shows `POST /api/token (authorization_code) → 200` with all 5 scopes granted. |
| 2 | Play a song in the Spotify app, return | The TV shows the right title, artist and cover; Diagnostics shows the track ID and "Live updates: connected". |
| 3 | Skip in Spotify (also try from a Mac) | The TV changes within ~1 s (App Remote) or ≤ 5 s (Mac, polling); "Track changes seen" goes up and the log says which way. |
| 4 | Burn a **Single** with a Spotify song | CD is sent (to the demo friend, or a real friend with a backend). |
| 5 | Open it (recipient, or My CDs → Made by me) | The case, letter, disc and insert steps all work. |
| 6 | Tap **Play in Spotify**: Spotify open, then again with Spotify force-quit | First: "Playing in Spotify on …"; second: Spotify opens and plays. The log shows which step worked. |
| 7 | Repeat with a pasted playlist link, and with picked songs | The playlist plays from its first track; picked songs become a private playlist that plays. |
| 8 | Disconnect, reconnect; also remove the app at spotify.com/account/apps, reopen | Disconnect clears everything; reconnect works; after revocation the app asks to connect again (log: `token error: invalid_grant`). |

Also try a Free account (expect the Premium message plus the link) and an
account that isn't in User Management (expect the "not on the tester list"
message).
