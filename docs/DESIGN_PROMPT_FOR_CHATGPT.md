# Prompt for ChatGPT: assets and screen designs for "something stupid"

Copy everything below the line into ChatGPT. It is written so ChatGPT can
generate one asset (or one screen mockup) at a time; ask it for them in
batches, for example "Now do section B, items 1–4".

---

You are the visual designer for an iPhone app called **something stupid**.
I need you to generate image assets and screen mockups that a developer will
drop straight into an existing SwiftUI app. Follow the technical rules exactly:
the code depends on them.

## What the app is

A tiny retro television that lives on your iPhone Home Screen (as a widget)
and inside the app. It connects you with a few close friends:

- **Your TV shows music.** Each person is a "channel": 01 is you, 02, 03… are
  friends. The screen shows what that person is playing on Spotify: song card,
  album art, or **synced lyrics** in one of 7 styles (classic karaoke,
  handwritten, vintage captions, minimal centered, typewriter, soft
  cinematic, word highlight). When you and a friend play the same song
  (e.g. in a Spotify Jam) the screen says **"LISTENING TOGETHER · You + Jules"**.
- **Screen states:** off (dark glass), "Connect Spotify", "No signal"
  (nothing playing / friend offline), song, album, lyrics, together.
- **The TV has 4 drawers** you tap to open:
  - top-left: **letters** (notes from friends, with an envelope peeking out when unread)
  - top-right: **gifts** (a gift box peeks out when one is waiting)
  - bottom-left: **stickers** (your collection)
  - bottom-right: **memories / background** (photos & videos for the screen)
- **Notes:** write a short note on paper (plain, lined or grid), send it to a
  friend; they open an envelope; they can save it.
- **Stickers and gifts:** you own stickers; you can place them on your TV
  (drag, pinch, rotate) or wrap one as a gift (box, envelope, or no wrapping)
  with a message. You can make your own sticker from a photo.
- **Customize:** body colour, drawer colour, screen colour, body pattern
  (dots, checker, stripes, grid), screen background (photo slideshow, short
  looping video, or pattern), brightness and dim.
- **Widget:** two looks. **Floating**: the TV appears to float on your
  wallpaper with no box. **Classic**: the TV on a tidy square tile (colour,
  pattern or photo).
- **Friends:** invite with a link or 8-character code, accept/decline,
  remove, block.

Mood: warm, cosy, a little silly, hand-made, nostalgic but clean. It should
feel like a friendship object, not a tech product.

## Visual style (must follow)

- **Monochrome line art.** Ink #171717, paper #FFFFFF / #FAFAFA, silver
  #DDDDDD, muted grey #666666. No other colours in the base art: users
  colour the TV themselves.
- **Thick rounded outlines** (about 5 px at 800 px width), round caps and
  joins, slightly wobbly hand-drawn feel, flat fills, no gradients, no
  shadows, no texture, no 3D.
- Fonts in mockups: SF Pro Rounded (titles bold), SF Mono for small TV labels.
- Rounded corners everywhere, generous white space, black capsule buttons,
  outlined capsule "pills".

## Technical rules for every asset

1. **PNG with a real transparent background** (alpha), never a white or
   checkerboard background.
2. **Fills are pure white (#FFFFFF), outlines pure ink (#171717).** The app
   tints art by multiplying a colour over it: white areas take the user's
   colour, black lines stay black. So: no grey shading inside shapes unless I
   ask for it.
3. Exact pixel sizes as listed. Keep the subject centred with the padding given.
4. One asset per image, no text unless asked, no watermark, no frame.

## A. The television (most important, layered)

All TV layers share **one canvas: 1600 × 1800 px** (800 × 900 points at 2×).
Every layer is the full canvas, transparent except for its own part, so they
stack perfectly. Coordinates below are in points (multiply by 2 for pixels).

- Screen opening: x 173, y 245, width 370, height 287 (rounded CRT rectangle).
- Channel knob centre (621, 403), radius 27. Power button centre (621, 479), radius 20.
- Four drawers in the cabinet below the TV body (two on top, two below).

Generate these layers, each perfectly aligned with the others:
1. `01_antenna`: two rabbit-ear antennas on top of the TV.
2. `02_cabinet`: the small chest of drawers/stand the TV sits on (white fill).
3. `03_tv_shell`: the TV body (white fill, ink outline), with the screen hole cut out.
4. `04_screen_bezel`: the frame around the screen.
5. `05_screen`: the glass (very light grey #F2F2F2 is allowed here).
6. `06_controls`: the panel to the right of the screen (speaker slots, labels area).
7. `07_drawer_tl`, `08_drawer_tr`, `09_drawer_bl`, `10_drawer_br`: each drawer front, with a small handle.
8. `12_screen_mask`: the screen shape as solid black on transparent.
9. `13_decoration_overlay`: a subtle glass glint/reflection over the screen (white, semi-transparent).
10. Knob (54 × 54 pt) and power button (40 × 40 pt) as separate small images.

Also two flattened previews of the whole TV, transparent background:
- `WidgetTVSmall`: 888 × 930 px.
- `WidgetTVLarge`: 1050 × 1297 px.

## B. Small objects (transparent, 3×)

1. Stickers, 300 × 300 px each, thick ink outline with a white sticker border:
   heart, star, spark, moon, flower, vinyl record, bow, lightning, smile.
   Then 9 more in the same style for a future "premium" pack: cassette,
   cherry, cloud, mushroom, camera, sun, music note, cat, planet.
2. `envelope_closed`, `envelope_open` (240 × 180 px).
3. `folded_note` (200 × 200 px).
4. `gift_box` (240 × 240 px), plus `gift_open` (lid off, sparkle).
5. Paper backgrounds 1200 × 1600 px: `paper_plain`, `paper_lined`, `paper_grid` (light grey lines #DDDDDD on white, opaque is fine here).
6. Screen and body patterns, seamless tiles 1200 × 1200 px: dots, checker, stripes, grid, plain white, charcoal (#2B2B2B with subtle light speckles).

## C. Icons (72 × 72 px, single ink colour on transparent, 5 px stroke)

back, check, close, friends, note, pause, play, photo, plus, rotate,
settings, trash, widget, gift, sticker, music, lyrics, invite (link),
spotify-neutral (a generic "music app" glyph, NOT the Spotify logo), share,
lock, eye-off.

## D. Illustrations

1. App icon 1024 × 1024 (opaque): the TV, simplified, centred on #FAFAFA.
2. Splash / welcome illustration 1200 × 1200, transparent: the TV with a little heart on screen.
3. Empty states, 600 × 450, transparent: empty drawer ("Nothing tucked away yet"),
   no friends yet (TV with "No signal"), no gifts.
4. "Listening together" illustration: two small TVs side by side with music notes between them.

## E. Screen mockups (iPhone 15 Pro, 1179 × 2556, light mode)

Design these screens in the same style so the developer can match them:
1. Home: title "something stupid", subtitle "Your little corner of the world.", the TV,
   channel bar "CH 02 · Jules · Listening now" with arrows, segmented
   control Song / Album / Lyrics, pills My TV / Friends / Settings,
   hint "Tap a drawer to open it."
2. TV screen close-ups for every state: off, Connect Spotify, No signal,
   song card, album art, each of the 7 lyric styles, Listening together, DEMO badge.
3. Letters drawer (list with unread dot), opened note on lined paper, compose note.
4. Sticker collection (tabs Mine / Free / Premium), placing a sticker on the TV.
5. Send a gift, receiving a gift ("A gift for you", Unwrap gift).
6. Friends: "Your channels" list, invite screen with big code "ABCD-2345", invitation accept/decline.
7. Decorate your TV (Body / Drawers / Screen / Patterns + colour swatches).
8. Background (Photos / Video / Patterns, crop, brightness, dim).
9. Widget choice: Floating vs Classic, shown on a Home Screen.
10. Onboarding: Welcome, "Make it yours" permissions, "What should friends call you?".

## Do not

- No Spotify logo, green, or Spotify UI; no real album covers; no real song lyrics
  (use invented placeholder lines).
- No real people's photos or names except the placeholder friends Jules and Alex.
- No logos or characters from other brands or games.
- No drop shadows, gradients, or photorealism in the art assets.

Start with section A item 3 (`03_tv_shell`) and show me the full TV stacked,
so I can approve the look before you do the rest.
