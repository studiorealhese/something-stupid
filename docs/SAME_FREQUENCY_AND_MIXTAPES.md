# Same Frequency and Mixtapes

## Same Frequency

Spotify has no public API for Jams or for who is listening together. Same
Frequency is the app's own estimate, worked out on each iPhone from listening
that friends already share (opt-in, "Share my listening"). The app never says
an official Spotify Jam was detected; the default label is "Same frequency ♡".

### Detection rules (`SameFrequencyRules`)

| Rule | Value |
| --- | --- |
| Both actively playing, identical Spotify track ID | required |
| Estimated positions apart (each report extrapolated to now) | ≤ 5 s |
| My own reading must be younger than | 30 s |
| A friend's report must be younger than | 60 s |
| Readings closer than this count as one observation | 3 s |
| Confirmed after | 3 matching observations, ≥ 2 separate friend reports, ≥ 10 s |
| Confidence "strong" | the session survived a song change |
| Ends | 2 diverging observations in a row (a candidate ends at the first) |
| Song-change grace | different songs while one side should be at a song boundary, or the other's report predates the change, are not divergence |
| Lost signal | no usable observation for 90 s |

More than two friends work: every friend has a separate session, and the
TV shows "My channel · with Alex & Sam".

### Cadence, rate limits and stale data

- Spotify is polled every 5 s while playing and every 10 s otherwise. A 429
  waits for Retry-After, doubling for each further 429 in a row (max 10
  min); `QUOTA_EXCEEDED` pauses for at least an hour. While paused, my
  reading ages past 30 s and no observations are made, so nothing is
  decided from stale data.
- Friends are refreshed every 20 s, 5 s while a match is being confirmed
  (or while listening along), and 10 s during a confirmed session.
- My listening is republished on any song or play change, after a seek of
  more than 2.5 s, and every 30 s while playing (8 s while a session is
  active), so friends get fresh reports.

### What the user sees and controls

- The TV screen and the widget show a small indicator in the top-left
  corner: their choice of words ("Same frequency ♡", "Listening together",
  "On the same wave", "Tuned in together" or their own, 24 characters) and
  style (filled, outline, text only). Black and white like the rest.
- The channel bar and the Friends list name the friends; the home hint
  says "you + Alex · same frequency ♡" when nothing else is waiting.
- Alerts: a banner in the app (or a local notification if the app is in the
  background) when a session is confirmed, at most once every 20 minutes
  per friend. Settings → Same frequency turns detection, the indicator or
  the alerts off.
- Limit: without a push server, alerts only appear while the app is running
  (or during iOS's occasional background refresh). Server-side detection with
  push notifications would be the next step if alerts matter when the app is
  closed.

## Mixtapes

- Compose from the gift drawer ("Make a mixtape") or a friend's page: cassette
  or CD, case and label colours (black and white presets plus any colour),
  up to 3 stickers, a title (40), a dedication (300) and 1 to 30 songs found
  with Spotify search (10 results per page) or the song playing now.
- It is delivered through the surprise drawer (gift drawer + the widget's gift
  badge + a notification), wrapped until the friend unwraps it.
- "Open in Spotify" creates a private playlist with the mixtape's title in
  the recipient's own Spotify (once; later taps reuse it) and opens it. Every
  song also has its own Spotify link. The app has no play, pause or skip
  controls: the music plays in Spotify.
- Demo mixtapes use the fictional demo songs, are marked demo and can't be
  opened in Spotify.

## How to test

Automated (Codemagic `ios-tests`):

- `SameFrequencyDetectorTests`: 5 s tolerance, extrapolation, a single
  reading never confirms, one old report can't confirm, minimum gap, drift,
  candidate and confirmed endings, pause, song change (stays and becomes
  strong), switching songs midway, stale data, my stale reading (rate
  limit), several friends, settings decoding, publishing cadence.
- `SpotifyLimitsTests`: scopes, search limit, quota vs rate-limit 429s,
  back-off, search parsing, playlist requests.
- `MixtapeRulesTests` and `MixtapeBackendTests`: validation, stickers, real vs
  demo songs, server decoding, idempotent sending, only to friends, only the
  recipient unwraps, blocking, old saved data.
- `WidgetDiagnosticsTests`: latency pairing, logs, the widget state.
- UI test `testCaptureSameFrequencyAndMixtapeScreenshots`: demo friend Alex
  (1.5 s behind) is confirmed within 50 s and the TV shows the indicator; the
  mixtape is unwrapped, composed and sent.

On two real iPhones (both on the Spotify tester list, both sharing listening):

1. Both play the same song within a few seconds: the indicator should appear
   within about 10 to 30 s. Note the time in Settings → Diagnostics.
2. Seek one phone by 10 s: it should disappear within about 15 s.
3. Let the song roll into the next one on both: the indicator should stay and
   the session should become "Strong".
4. Turn on airplane mode on one phone: the indicator should go within about
   2.5 minutes (their last report counts for 60 s, then 90 s of silence).
5. Diagnostics → Spotify shows granted scopes, the poll interval and any
   429s seen.

Widget refresh latency (physical iPhone only):

1. Add the widget. Open Settings → Diagnostics → Ping the widget.
2. Go to the Home Screen and note when the "ping hh:mm:ss" stamp appears.
3. Back in Diagnostics, "Median request → build" shows how long iOS took to
   rebuild the widget after the app asked. iOS budgets widget refreshes, so
   expect a few seconds when the app was just open and minutes otherwise.
