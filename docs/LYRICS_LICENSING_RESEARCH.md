# Real synchronized lyrics: who allows it, and what it costs

Research date: 17 December 2026. Sources are official terms where I could
reach them; anything second-hand or unverified is marked. Not legal advice:
a music-licensing lawyer should check the final route before public release.

## The rule underneath everything

Showing lyrics **in time with** a recording is treated in US law as an
audiovisual work. It needs a **synchronization licence from the song's
publishers**, not just a lyric display licence (Leadsinger v. BMG, 9th Cir.).
That's why every streaming platform restricts it: the platform's own licence
from labels and publishers doesn't cover it, so they can't pass it on.

So any legal version of Something Stupid needs **two** permissions:
1. **The audio:** whoever streams it must allow lyrics/visuals to be timed to it.
2. **The lyrics:** display + sync rights from the publishers (directly, or
   through a licensed provider such as Musixmatch or LyricFind).

## 1. Does any streaming platform explicitly allow it?

No major platform's public developer terms allow third-party synced lyrics
during playback. Several forbid it outright.

| Platform | What the official terms say | Verdict |
|---|---|---|
| **Spotify** | Bans products integrating lyrics from another service (III.5) and syncing recordings with visuals (III.6). | Only with written permission |
| **Apple Music (MusicKit)** | "MusicKit Content cannot be synchronized with any other content, unless otherwise permitted by Apple in the Documentation." No lyrics API. | Only with Apple's permission |
| **Amazon Music** | Must not integrate Amazon Music content with any third-party content or service; approval needed to launch. | No |
| **TIDAL** | Developer platform limited to non-commercial apps; integrating with other content reportedly needs written approval (second-hand). | No for a commercial app |
| **Deezer** | API for approved developers, non-commercial (second-hand); no lyrics in the API. | No for a commercial app |
| **SoundCloud** | Public API generally not for commercial use; uploader permission required to exploit content. | No |
| **YouTube** | Can't modify or add to the player; no clause allowing timed lyric overlays. | Not allowed as-is |
| **Audius** | Open Music License lets apps stream tracks (unless the artist opts out), with attribution. Lyrics aren't covered. | Audio yes; lyrics need the artist |

**Bottom line:** no platform grants it by default. It's possible only by
**negotiated permission** (Spotify/Apple), or by using music whose rights we
hold directly.

## 2. Platforms or SDKs with both playback and authorized synced lyrics

- **B2B streaming platforms** (e.g. Tuned Global, which integrated LyricFind
  in 2024; Qobuz uses LyricFind synced lyrics). These let a company run its
  *own* streaming service with lyrics, but the company must license the
  music catalogue from labels and publishers itself. That costs far more
  than a lyrics licence: realistic for funded companies, not for us now.
- **No consumer SDK** gives a small app both mainstream playback and synced
  lyrics rights. Lyrics providers (Musixmatch, LyricFind) supply lyrics, not
  audio; streaming SDKs supply audio and forbid timing other content to it.

## 3. Independent artists

This is the **only route we could make fully legal ourselves**, without
needing Spotify or Apple to change anything.

- With an artist who owns their **masters** (recording) and their
  **publishing** (song + lyrics), one written agreement can cover: streaming
  the audio in our app, showing the lyrics, and timing them to the song.
  If a label or publisher holds either right, they must sign instead.
- We'd host the audio ourselves (Supabase storage, which we already use) and
  play it in the app, so no streaming platform's terms apply.
- Cost: negotiated per artist. Independent artists often agree for free or a
  small fee in exchange for promotion; established ones won't.
- Audius's Open Music License covers streaming opted-in tracks, but not
  lyrics; the artist would still need to grant the lyrics.
- Limitation: listeners get these artists' songs with real synced lyrics,
  not the mainstream songs they play on Spotify.

## 4. Musixmatch and LyricFind

| | Musixmatch | LyricFind |
|---|---|---|
| Offers | Lyrics API; synced lyrics on paid tiers (second-hand) | Licensed lyrics API; over 1.3M word-synced songs |
| Known customers | Spotify (described in court filings as its largest), DistroKid, many apps | Google, Amazon, Deezer, Pandora, Qobuz, Tuned Global (as cited by partners) |
| Price | Not published. Third-party sites list ~$29.50 to $239/month tiers, conflicting and unverified; enterprise by quote | Not published; by quote |
| Solves the whole concept? | **No.** Their licence covers lyrics; it can't override Spotify's or Apple's ban on timing content to their music |  Same |

They're in an antitrust lawsuit with each other (2025) over Musixmatch's
exclusive Warner Chappell deal, so some catalogue may only be licensable
through one of them.

## 4b. International coverage (Arabic, Hebrew, Korean…)

| | Musixmatch | LyricFind |
|---|---|---|
| Languages | Catalogue verified in 250+ languages (Pro for Labels); Arabic and Korean named in app listings | Not published; ask in the quote request |
| Synced lyrics | Line-synced across languages; translations are also time-synced | 1.3M+ word-synced songs (all languages combined) |
| Translations | Line-by-line, synced, 60+ languages (community-made, then verified) | Translations offered in its API (languages not published) |
| Translation licence | Must be confirmed: translations are new works that need the publisher's permission too | Same |

Not found anywhere public: per-language counts (how many Arabic, Hebrew or
Korean songs have synced lyrics) or which countries are licensed. Both quote
requests now ask for this. LyricsTranslate.com is user-contributed and not
licensed, so it can't be used. Spotify shows K-pop and J-pop lyrics in their
original script, which matches our rule: always show the original first.

## 5. How existing lyrics apps are authorized

- **Musixmatch app:** links your Spotify or Apple Music account and shows
  synced lyrics during your streams. How that's authorized is not public.
  Musixmatch is Spotify's lyrics supplier, so it most likely has a direct
  agreement. That's a partnership, not something open to every developer.
- **Spotify's own lyrics:** supplied by Musixmatch under contract.
- **Smule and other karaoke apps:** use their own backing recordings with
  publisher licences (karaoke counts as an audiovisual work needing sync
  rights).
- **Lyrics apps that only search or show static lyrics:** use a licensed
  provider with no timing to someone else's playback.

## Recommendation (no money spent until it's proven)

1. **Ask first, for free.** Send the requests in `docs/PERMISSION_REQUESTS.md`
   (Spotify, Musixmatch, LyricFind). Musixmatch now also gets a key question:
   is there a partner route like the one their own app uses with Spotify?
2. **Prepare an independent-artist pilot** (no spending): find 2 or 3
   independent artists who own their rights and would sign a simple
   permission letter. A lawyer should draft that letter before it's used.
   This proves the full experience legally while the big-platform answers
   are pending.
3. **Decide only when answers arrive.**
   - Spotify (or Apple) says yes, plus a lyrics licence quote you accept:
     real synced lyrics for mainstream songs.
   - Platforms say no: Something Stupid becomes a lyrics player for
     licensed independent music (hosted by us), with Spotify kept for
     "what I'm listening to" and gifts, without lyrics on Spotify songs.
4. **Get legal review** before public release on whichever route is chosen.

Meanwhile development continues: the lyrics engine, styles, widgets, Drops
and Spotify stay as they are, using demo lyrics for testing only.

## Sources

- Spotify Developer Policy: https://developer.spotify.com/policy/
- Spotify compliance tips: https://developer.spotify.com/compliance-tips
- Apple Developer Program License Agreement (MusicKit clause in copies of the agreement): https://contracts.justia.com/companies/glu-mobile-inc-3027/contract/158903/ and https://developer.apple.com/support/downloads/terms/apple-developer-program/Apple-Developer-Program-License-Agreement-20251008-English.pdf
- Apple forum, no lyrics in MusicKit: https://developer.apple.com/forums/thread/698127
- Amazon Music Program Requirements: https://developer.amazon.com/docs/music/requ_AM-Program-Requirements.html
- TIDAL Developer Terms: https://developer.tidal.com/documentation/guidelines/guidelines-developer-terms
- Deezer terms: https://cdn-content.dzcdn.net/pdf/CGV-ww.pdf
- SoundCloud API terms and usage policy: https://developers.soundcloud.com/docs/api/terms-of-use and https://help.soundcloud.com/hc/en-us/articles/115003446727-API-usage-policies
- YouTube Developer Policies: https://developers.google.com/youtube/terms/developer-policies
- Audius Open Music License: https://audius.org/open-music-license.pdf and https://blog.audius.co/posts/audius-terms-of-service-update
- Leadsinger v. BMG (sync licence for timed lyrics): https://quimbee.com/cases/leadsinger-inc-v-bmg-music-publishing
- Tuned Global and LyricFind: https://www.musicbusinessworldwide.com/tuned-global-and-lyricfind-team-up-on-tech-integration/
- LyricFind: https://en.wikipedia.org/wiki/LyricFind
- LyricFind v. Musixmatch: https://caselaw.findlaw.com/court/us-dis-crt-n-d-cal/117676831.html and https://completemusicupdate.com/lyricfind-accuses-musixmatch-of-using-warner-chappell-exclusivity-deal-to-freeze-competitors-out-of-the-lyrics-licensing-business/
- Musixmatch pricing (third-party, unverified): https://apis.io/plans/musixmatch/musixmatch-plans-pricing/
- Musixmatch app with Spotify: https://apps.apple.com/us/app/musixmatch-lyrics-finder/id448278467 and https://appadvice.com/appnn/2015/12/you-can-now-enjoy-your-spotify-music-with-lyrics-from-musixmatch
- Licensing music from independent artists: https://www.discmakers.com/resources/music-licensing-guide and https://www.soundstripe.com/blogs/music-licensing-for-apps
