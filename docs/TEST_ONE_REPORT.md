# Something Stupid — Test One report

Build: commit on `main`, Codemagic workflow `ios-tests` (Xcode latest,
iPhone Simulator). **Result (16 Dec 2026): 75/75 passed** (70 unit, 5 UI), 0 failures.

## 1. Implemented and verified (automated tests on the simulator)

| Area | What is covered |
|---|---|
| Television | Launch offline, 4 drawers visible and hittable, power, knob; drawer opens its sheet and closes on dismiss (UI test). |
| Onboarding | Welcome → permissions → name → account created (UI test, demo backend). |
| Notes | Unread indicator on the letters drawer, open envelope, save note, write and send a reply, sent list (UI test); validation, connections-only, 600-char limit (unit). |
| Gifts / stickers | Unwrap a received gift, "Put it on my TV" offered (UI test); idempotent send by key, idempotent open, one sticker per gift (unit). |
| Friends | Invite codes: generation, parsing from link/text, look-alike rejection; own invitation can't be accepted; block removes connection; delete account clears everything (unit, demo backend). |
| Spotify | PKCE (RFC 7636 test vector), state check on callback, token refresh keeps the refresh token, currently-playing parsing incl. podcasts (unit). |
| Lyrics | LRC parsing, current/next line and progress, widget schedule, demo lyrics are synced and never attached to real songs (unit). |
| Screen states | Off / connect / idle / song / together / stale friend → offline, unknown channel fallback, demo radio labelled simulated (unit). |
| Media | Crop math round trip, clamping, screen-still render size (unit). |
| Widget data | Widget state round trip, both widget regions match the artwork aspect, customization survives Floating ↔ Classic switch, old appearance documents still decode (unit). |
| Existing features | Wallpaper matching, icon detection, placement profiles: all original tests still pass. |

## 2. Implemented, not yet tested on a device

Needs a real iPhone (TestFlight) to confirm:
- Widget rendering of both appearances on the Home Screen, snapshot memory use, Tinted/Clear modes.
- Widget refresh cadence (lyric entries, song end, hourly reload; iOS budgets decide).
- Photo slideshow, looping muted video, pattern backgrounds; crop editor gestures.
- Studio colours/patterns, sticker placement gestures, custom sticker cut-out (Vision subject lift).
- Background refresh task, local notifications for new notes and gifts.
- Spotify sign-in and live currently-playing (needs a Client ID, below).
- Supabase backend end to end (needs a project, below). `schema.sql` has not been run against a real database yet.

## 3. Mock / demo (clearly labelled in the app)

- **Demo backend** when no server is configured: Jules and Alex are simulated friends, marked "demo"; replies to notes are simulated.
- **Demo radio**: three fictional songs with original lyrics, badge "DEMO" on the screen.
- **Sample lyrics** only for the demo songs. Real songs show the song card.

## 4. Blocked by accounts or approvals (needs the owner)

| Item | What's needed | Doc |
|---|---|---|
| Spotify | Developer app (owner needs Premium), redirect `retrotv-spotify://callback`, add up to 5 tester emails, `SPOTIFY_CLIENT_ID` in Codemagic | `docs/SPOTIFY.md` |
| Backend | Supabase project (free tier), anonymous sign-ins on, run `backend/supabase/schema.sql`, `SUPABASE_URL` + `SUPABASE_ANON_KEY` in Codemagic | `docs/BACKEND.md` |
| Licensed lyrics | Commercial agreement (Musixmatch / LyricFind) | — |
| Premium catalog | Monetization model + StoreKit review; nothing is for sale | — |
| Sign in with Apple / account recovery | Capability + profile regeneration; Test One uses device-bound anonymous accounts | — |

## 5. Not supported by the platform

- **Spotify Jam / shared sessions**: no public API. "Listen together" opens the song in Spotify and explains how to start a Jam there.
- **Spotify friend activity**: no public API; friends share through our backend, opt-in, off by default.
- **Spotify lyrics**: not available to third parties and not scraped.
- **Truly transparent widgets**: iOS widgets are rectangles; the Floating look uses the on-device wallpaper match. Screenshots are never uploaded.
- **Real-time widget lyrics**: widgets refresh on a schedule iOS controls, so lyrics on the widget are best effort; the app is exact.
