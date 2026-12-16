# RetroTV (provisional name), v0.1

A native iPhone app (SwiftUI + WidgetKit, iOS 17+) built around a black-and-white,
early-2000s cartoon television, plus a Home Screen widget that makes the TV look
like it is sitting right on your wallpaper.

Phase 1 is the interactive TV. Phase 2 is the floating widget. Spotify, accounts,
friends, stickers, messages and colour customisation are **not** in this version.

---

## Build status (read this first)

| What | Status |
|---|---|
| Source code, Xcode project spec, widget, tests, Codemagic config | Written |
| Compiled with Xcode (app + widget) | **Yes.** Codemagic, Xcode `latest`, iOS Simulator, 2026-12-16 |
| Unit tests (33) + UI tests (3) | **36 passed, 0 failed** on Codemagic (Simulator) |
| Physical iPhone test | **Not done yet.** Needs a TestFlight build (see below). |

Simulator results don’t prove the floating widget lines up on a real Home Screen. Only a physical iPhone can show that.

---

## What's implemented

### Phase 1: the television
- The TV is built from the **separate numbered PNG layers** (`01_antenna` … `13_decoration_overlay`)
  in the shared 800 × 900 canvas from `layer_manifest.json`. It is never one flattened image.
  It is fitted without distortion on every iPhone size, with safe areas respected.
- **Four independent drawers.** Tap to open, tap again to close. Opening one closes the others.
  The animation follows `11_drawer_open_template`: the front is scaled uniformly and
  pulled forward, with a dark projected depth shape and an empty lighter floor. It works
  for all four positions and takes about 300 ms ease-in-out.
- **Reduce Motion** (system setting, or the in-app toggle) switches the drawers to instant changes.
- **Power button** toggles a subtle grayscale CRT glow with scanlines, clipped to the exact screen
  mask (`12_screen_mask`). The screen stays blank, as the v0.1 brief asks: no song, no text.
- **Channel knob** turns in 45° clicks. Both controls have press feedback and haptics, which can be switched off.
- **Future-customisation architecture:** `TVAppearance` / `TVDecoration` (position, rotation,
  scale, z-order, optional screen clipping) and a `DecorationLayer` already in the
  render stack. The list is empty by default.
- Accessibility labels, values and hints on every drawer and control. Native Settings and
  Widget Setup buttons sit outside the artwork.
- **Settings:** haptics, reduce motion, widget status, recalibrate, delete saved widget data,
  an honest "How the floating effect works" page, and the version.

### Phase 2: the floating widget
Seven-step flow (`RetroTV/Features/WidgetSetup`):
1. **Intro:** an ordinary square widget next to a floating TV.
2. **Screenshot:** asks for a screenshot of an **empty Home Screen page** (jiggle mode, swipe past the last page),
   so the widget background is pure wallpaper and the TV can go in any spot. Uses `PhotosPicker` with `preferredItemEncoding: .current`,
   so the original PNG pixels are kept with no JPEG transcoding. Cancelling changes nothing.
3. **Detect:** reads pixel size and EXIF orientation (rotation is applied), and suggests a
   device layout. Landscape and too-small images are blocked. Unusual proportions, a
   screenshot from another device, likely Display Zoom and estimated layouts get warnings.
   You confirm that it is a Home Screen (not a Lock Screen) screenshot.
   **Icon check:** on-device text recognition (Vision) finds app labels, so the app can tell an empty page
   from one with icons. Slots with icons get a badge, and Position, Align and Preview warn by name
   ("Spotify and WhatsApp are inside this spot") before icons get baked into the widget.
   **Wallpaper photo (icons removed automatically):** with any screenshot, the user can also pick the original
   wallpaper photo. `WallpaperMatcher` finds how iOS shows it (extra zoom, offset, Home Screen blur, Dark Mode
   dimming) by comparing it with the screenshot, ignoring icons, then rebuilds an icon-free Home Screen
   from the photo. If the photo doesn't match (wrong photo), the app says so and keeps the screenshot.
4. **Position:** Small (TV only) or Large (TV and cabinet). Tap one of the grid slots drawn over your screenshot.
5. **Align:** drag the crop box, nudge in 1 px or 10 px steps, resize while keeping the aspect ratio, or reset to the grid.
   You can also set TV size and horizontal and vertical offset. A live widget preview shows the real crop and the TV together.
   A warning explains that anything inside the box (icons, labels) gets baked in.
6. **Preview:** a full Home Screen mock-up with an optional widget-edge outline, plus rough
   simulations of the Tinted and Clear styles.
7. **Save & install:** the crop is cut 1:1 from the source pixels with CoreGraphics (no
   resampling) and saved as lossless PNG with JSON config in the **App Group** container.
   WidgetKit timelines are reloaded. Then come instructions for adding the widget by hand.

The original screenshot is kept **in memory only** and never written to disk.

Widget extension (`RetroTVWidget`):
- `systemSmall` and `systemLarge`, `.contentMarginsDisabled()`, with the wallpaper crop in
  `containerBackground(for: .widget)` and the TV drawn on top.
- In the default (full-colour) style the TV stays grayscale, exactly as drawn. In Tinted/Clear styles iOS
  removes the background. On iOS 18+ the TV uses `widgetAccentedRenderingMode(.desaturated)`
  so it keeps its shading.
- If nothing is configured it shows a neutral fallback background.
- There is no timer or animation (`.never` policy). Tapping the widget opens the app (`retrotv://tv`).
- The app's preview uses the **same `WidgetFaceView`** as the widget, so the calibrated layout and the rendered widget match.

---

## Honest limitations of the floating effect

- WidgetKit has **no real transparency** and no free-form widget shapes. Apps can't read the
  wallpaper or find out where a widget was placed. RetroTV fakes transparency with a screenshot
  crop, and you place the widget yourself.
- Grid positions for known iPhones are **starting estimates** based on community measurements
  for the standard view. Newer phones (16 Pro, 17 series, Air) are **extrapolated**. Display Zoom, larger icons and
  iOS layout changes can shift positions, which is why calibration is built in.
- Wallpaper **perspective zoom / parallax** and the **dark-mode wallpaper dimming** can make
  the crop and the live wallpaper drift apart slightly.
- **Tinted / Clear (Liquid Glass) styles:** iOS strips the widget background and recolours
  the content, so the TV shows on the real wallpaper with iOS's tint or glass treatment. The app's
  simulation of these styles is approximate.
- iOS still clips the widget to rounded corners. With a matched crop the corners are invisible.
- The in-app preview reuses your own screenshot, so it always looks seamless.
  **Only a physical iPhone shows the real result.**

---

## Project structure

```
project.yml                 XcodeGen spec (targets, App Group, bundle IDs, schemes)
codemagic.yaml              Cloud build, test and TestFlight workflows
RetroTV/                    App target
  App/                      Entry point, root view, router, theme
  Features/Television/      Layered TV, drawers, shapes, model
  Features/WidgetSetup/     7-step floating-widget flow + model
  Features/Settings/        Settings + limitations page
  Support/                  Screenshot loading/cropping (CoreGraphics)
  Resources/                Layers.xcassets (TV layers), Assets.xcassets (icon), privacy manifest
RetroTVWidget/              WidgetKit extension
Shared/                     Compiled into BOTH targets
  Model/                    Canvas spec, widget config, device profiles, App Group store, deep links, appearance model
  Rendering/WidgetFaceView  The widget's exact rendering, also used for previews
  Art.xcassets              Precomposed transparent widget TVs
RetroTVTests/               Unit tests (geometry, profiles, crop accuracy, PNG, store)
RetroTVUITests/             Launch / drawer / setup-flow UI tests
Design/                     Original kit: SVG masters, PNGs, manifest, brief, reference
```

`RetroTV.xcodeproj` is **generated** from `project.yml` (in Codemagic, or with
`xcodegen generate` on a Mac). It isn't committed.

Identifiers live in one place, `project.yml → settings.base`:

| Setting | Value |
|---|---|
| App bundle ID | `com.studiorealhese.retrotv` |
| Widget bundle ID | `com.studiorealhese.retrotv.widget` |
| App Group | `group.com.studiorealhese.retrotv` |

If you change them, also change `APP_BUNDLE_ID` / `WIDGET_BUNDLE_ID` in `codemagic.yaml`.

---

## Cloud builds with Codemagic (no Mac needed)

### What you need
- An **Apple Developer Program** membership (paid, 99 USD/year). TestFlight needs it.
- The GitHub repo (`studiorealhese/something-stupid`).
- A free Codemagic account.

Everything below happens in a web browser on Windows.

### 1. Apple Developer portal: identifiers and App Group
At <https://developer.apple.com/account/resources>:
1. **Identifiers → + → App Groups.** Create `group.com.studiorealhese.retrotv`.
2. **Identifiers → + → App IDs → App.** Create `com.studiorealhese.retrotv` and tick
   **App Groups**, then *Configure* and select the group.
3. Repeat for `com.studiorealhese.retrotv.widget` with the same App Group.

> Do this **before** the first TestFlight build. Codemagic can create bundle IDs on its own,
> but not with the App Group attached, and the build then fails with an entitlements error.

### 2. App Store Connect: app record and API key
At <https://appstoreconnect.apple.com>:
1. **Apps → + → New App.** Platform iOS, any name (it can change later), bundle ID
   `com.studiorealhese.retrotv`, any SKU. Open the app, go to **App Information**, and copy the
   numeric **Apple ID**. It goes in `codemagic.yaml` as `APP_STORE_APPLE_ID` (already set: `6847912928`).
2. **Users and Access → Integrations → App Store Connect API → Team Keys → +.**
   Name it "Codemagic" with role **App Manager**. Download the `.p8` file (you can only download it once) and
   note the **Issuer ID** and **Key ID**.

### 3. Codemagic: connect GitHub
1. Sign up at <https://codemagic.io> with GitHub and grant access to `studiorealhese/something-stupid`.
2. **Add application**, pick the repo, and choose *codemagic.yaml* as the configuration.

### 4. Codemagic: App Store Connect integration
**Team settings → Integrations → Developer Portal → Connect.** Name it exactly
**`RetroTV App Store Connect`**, which is the name `codemagic.yaml` expects. Enter the Issuer ID and Key ID, and upload the `.p8` file.

### 5. Codemagic: signing key variable group
Codemagic creates or fetches the distribution certificate and provisioning profiles for
**both** targets. It needs a private key for the certificate. In Git Bash on Windows:

```bash
ssh-keygen -t rsa -b 2048 -m PEM -f retrotv_cert_key -q -N ""
```

In the app's **Environment variables** tab, add this to a group named **`retrotv_signing`**:
- `CERTIFICATE_PRIVATE_KEY`: paste the whole contents of `retrotv_cert_key` and mark it **Secret**.

Keep `retrotv_cert_key` somewhere safe and **never commit it**. If you already have an Apple
Distribution certificate, use *its* private key instead, or Apple's certificate limit may be hit.

### 6. Run the builds
- **`ios-tests`** runs on every push. It generates the project, builds app and widget for the
  Simulator (unsigned) and runs the unit and UI tests. Results show under *Tests*.
- **`ios-testflight`** starts from *Start new build* or by pushing a tag:
  `git tag v0.1.0 && git push origin v0.1.0`. It sets the build number to latest TestFlight
  build + 1, fetches signing files for the app and widget, archives, uploads, and submits to TestFlight.

### 7. Install on your iPhone
1. In App Store Connect go to **TestFlight → Internal Testing**, create a group, and add yourself
   (your Apple ID must be a user on the team).
2. When the build has processed (about 5–30 min), install **TestFlight** from the App Store and accept the invite.
3. Open RetroTV and go to **Widget**. Follow the steps, then add the widget by hand from the Home Screen gallery.

---

## Physical-device test checklist (acceptance check 6)

Use a **busy, non-uniform wallpaper**. Solid colours hide misalignment.

- [ ] App launches in Airplane Mode with no sign-in. TV and 4 drawers fully visible.
- [ ] Each drawer opens and closes. Opening one closes the others. No layout jumps. Turn on
      Settings → Accessibility → Motion → Reduce Motion and check again.
- [ ] Picker: cancel, a landscape image, a cropped image and a Lock Screen screenshot are all handled.
- [ ] Small widget in each slot: edges invisible? Note any offset in pixels.
- [ ] Large widget, top and lower half.
- [ ] Settings show the saved slots. Kill the app, reopen, and they persist.
- [ ] Tap the widget and the app opens.
- [ ] Home Screen **Edit → Customize**: Dark, Tinted, Clear. Write down what iOS does.
- [ ] Change wallpaper, recalibrate, confirm. Then Settings → Delete saved widget wallpaper and check for the neutral fallback.
- [ ] Display Zoom on: note the mismatch.

Record what you see per device and iOS version. Don't record "perfect" unless it is.

---

## Decisions where the two briefs disagreed
The longer project brief mentions mock song info, placeholder album art and letters in
the drawer. The v0.1 build brief says *blank screen, no fake song, empty drawer interiors*.
The more specific v0.1 brief was followed. The screen clip (`ScreenMaskShape`) is ready for
future screen artwork.

## Assets
- All 14 numbered layers were used as supplied (PNG @2x = 800 × 900 pt).
- `WidgetTVSmall.png` / `WidgetTVLarge.png` were **precomposed** from the same layers
  (antenna + shell + bezel + screen + controls, plus the cabinet and drawers for Large) at 1.5×, so the widget
  stays within its memory limit.
- The app icon was generated from the same artwork on a light gray background (opaque, 1024 px).
- The channel knob and power button have exact vector replicas (from `06_controls.svg`)
  drawn over the raster so they can animate.
- **Missing for future phases:** sticker/note artwork, a separate knob layer, and
  "screen-on" artwork if a styled glow is wanted. The open-drawer template only covers the top-left drawer.
  The others are derived from it.

## Remaining before Phase 3
1. Get a green Codemagic build and fix anything the first compile reports.
2. Device-test every iPhone you can reach. Replace estimated grid values with measured
   ones in `Shared/Model/HomeScreenProfile.swift`.
3. Decide the public app name and final bundle IDs. Changing them later means new App IDs.
4. Optional: medium widget, a Lock Screen accessory, and an App Intent to reload the widget.
5. Then Phase 3: now-playing data model → Spotify, accounts, social.
