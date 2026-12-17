# Burn a CD

Friends burn each other CDs. A CD waits, sealed, in the recipient's TV drawer.
There is no badge, counter or notification: you only find it by opening the drawer.

## What works now

| CD | Contents | Plays |
|----|----------|-------|
| **Single** | exactly one Spotify song | **Play in Spotify** starts the song (see docs/SPOTIFY_INTEGRATION_REPORT.md §4) |
| **Mixtape** | a pasted Spotify playlist link, and/or up to 30 picked songs | **Play in Spotify** starts the playlist (picked songs become a private playlist in the recipient's Spotify, as before) |
| **Memory CD** | up to 12 written memories (≤ 280 characters each), optional photos, a letter, optional song dedications | plays as a typewriter slideshow on your TV screen, inside the app |
| **Original CD** | — | **placeholder: "Soon"**. Needs private audio storage and a licensing check before it can be built |

### Making a CD (`CDStudioView`)

- **Home**: tap **Burn a CD**, then choose the CD type.
- **The disc**:
  - a handwritten or printed title;
  - a finish: chrome, silver, printable white, black, transparent, holographic or glitter;
  - a tint and an ink colour;
  - up to 3 stickers.
- **The jewel case**: clear, smoke, frost or black.
- **Inside**: a letter (≤ 1000 characters).
- **Preview** plays the exact receiving experience without sending anything.

### Receiving a CD (`CDRevealView`)

The drawer opens on the **CDs** compartment, a glossy shelf of jewel cases. A new CD shows as **Sealed**. Opening it runs these steps:

1. The case lifts in.
2. You open the case.
3. You read the folded letter.
4. You take out the disc. It spins.
5. You put it in your TV (whichever console you use).
6. You tap **Play in Spotify** (it starts in Spotify), or play the memories.

The widget is never changed by any of this.

### My CDs (`CDShelfView`)

- **Received / Made by me**: shows the creator and the title.
- **Tap** a CD to replay the whole thing.
- **Long-press** a CD to move it left or right, or take it off the shelf.
- The shelf order and removed CDs are stored on this phone only. Removing a CD never deletes it for the sender.

## Storage

- CDs reuse the `mixtapes` table. The extra fields live in the `design` jsonb: `cdKind`, `finish`, `caseStyle`, `handwritten`, `letter`, `playlistURL`, `memories`.
  - The design limit is raised to 12 KB.
  - A burned CD (with `cdKind` set) may hold 0 songs; a plain mixtape still needs at least 1.
- **Re-run `backend/supabase/schema.sql`** to apply this change.
- Memory photos stay on the sender's phone. They are removed before sending, because there is no private media storage yet. The recipient gets the words, the letter and the songs.

## Spotify rules kept

- Only official links and the Web API are used.
- No audio download.
- No lyrics on CDs.
- No Jam claims.
- Spotify playback is never synced with visuals; Memory CD slides are not timed to music.

## Not built yet

- Original audio upload, and its presentation editor (captions, karaoke or typewriter, backgrounds).
- Photo delivery to the recipient.
- Custom printed covers. The cover art for each type comes from the CD pack.
