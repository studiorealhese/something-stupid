# Permission requests: lyrics in Something Stupid

Two requests, both needed before real lyrics can ship. Send them yourself
(they must come from the app's owner). Fill in the [brackets].

## 1. Spotify: written permission (lyrics alongside Spotify playback)

Where: Spotify for Developers → Support (developer.spotify.com, "Support" /
contact form), and in the Extended Quota / Business application when you apply.

> Subject: Request for written permission: licensed lyrics in an iOS app (Developer Policy III.5 / III.6)
>
> Hello,
>
> I'm the developer of Something Stupid, an iOS app (bundle ID
> com.studiorealhese.retrotv, Spotify app Client ID [CLIENT ID]) that shows
> what a user is listening to on a customizable retro device on their Home
> Screen and lets friends send each other songs and playlists, which play in
> Spotify only after the recipient taps Play.
>
> We would like to show song lyrics for the track the user is playing in
> Spotify. Lyrics would come from a licensed provider (we are requesting a
> commercial licence from Musixmatch), never from Spotify and never scraped.
>
> We understand the Developer Policy forbids integrating content from
> another service, including lyrics, and synchronizing Spotify recordings
> with lyrics or visuals. We are asking:
>
> 1. Can Spotify grant written permission for licensed, time-synced lyrics
>    displayed alongside the currently playing Spotify track (title, artist,
>    cover, with Spotify attribution and a link back to Spotify)?
> 2. If not, is it acceptable to show licensed lyrics on a separate screen
>    that contains no Spotify content (no cover art, metadata or playback
>    controls), unsynchronized?
> 3. Which approval path applies (Extended Quota / Business / partnership)?
>
> The app is currently in development mode with a few testers. We will not
> ship lyrics for Spotify tracks until we have your written answer.
>
> Thank you,
> [Your name], [Business name if any], [Country]

## 2. Musixmatch: commercial lyrics licence quote

Where: Musixmatch for Developers / API (musixmatch.com → Developers →
"Contact sales" or the API pricing page).

> Subject: Quote request: synced lyrics licence for an iOS app
>
> Hello,
>
> I'm building Something Stupid, an iOS app and Home Screen widget that shows
> the song a user is listening to on a small retro device screen. We'd like
> to license lyrics, ideally time-synced (line level), for display in the app
> and widget.
>
> Could you share:
> 1. Plans and pricing for full and synced lyrics in a consumer iOS app.
> 2. Required attribution, tracking and caching rules (for example, can a
>    few upcoming lines be cached for a Home Screen widget?).
> 3. Territory coverage and any minimum commitments.
> 4. Whether your licence allows use alongside Spotify playback data; we
>    are separately asking Spotify for permission.
> 5. Your own app shows synced lyrics during a user's Spotify streams.
>    Is there a partner, SDK or white-label route that would let a
>    third-party app do the same under your agreements?
> 6. Coverage for Arabic, Hebrew, Korean, Japanese and Chinese songs: how
>    many have synced lyrics, and which licensed translations exist?
>
> Expected scale: [number] testers now; [estimate] users in the first year.
>
> Thank you,
> [Your name], [Business name if any], [Country]

## What happens after

- Spotify says yes (with sync): plug the licensed provider into
  `LyricsService` (one new `LyricsProvider`) and drop the "licensed partner
  needed" note.
- Spotify says only a separate screen: add a lyrics page with no Spotify
  content; the device screen keeps showing only demo lyrics.
- Spotify says no: lyrics stay for demo songs and your own original songs.

## 3. LyricFind: second licence quote (compare with Musixmatch)

Where: lyricfind.com → Contact / Partners (business enquiry form).

> Subject: Licensing enquiry: synced lyrics for an iOS lyrics player
>
> Hello, I'm building Something Stupid, an iOS app whose core feature is
> showing synchronized lyrics on customizable retro device screens and a
> Home Screen widget, with friends sending each other songs. Playback comes
> from Spotify (we are asking Spotify for permission separately). Could you share options and
> pricing for word- or line-synced lyrics in a consumer iOS app, the
> attribution and caching rules (including widgets), territories covered,
> and any minimum commitment? About [number] testers now, [number] users
> expected in year one. Thank you, [Your name], [Country]
