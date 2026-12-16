# Version 0.1 — Vintage TV widget

Build a working native iPhone prototype, not just screenshots. Use SwiftUI, WidgetKit, PhotosPicker, CoreGraphics and an App Group. Use a provisional project name RetroTV; do not decide the public app name. Target iOS 17+ unless a newer SDK is required for submission. Keep everything local; no Spotify, accounts, backend, social features or paid services.

## Assets and design
Use assets/00_default_composite.png as reference and compose individual numbered PNG layers in a shared 800x900 coordinate system using layer_manifest.json. PNGs are 1600x1800 with transparency. SVGs are editable masters; do not assume SwiftUI can render SVG directly. visual_reference.png is the hand-drawn aesthetic reference, not the layered runtime asset. Default palette strictly neutral grayscale. No stickers, notes, text inside screen, fake song, or permanent decorations. Keep screen blank. Fit artwork without distortion. Add unobtrusive native Settings and Widget Setup controls outside artwork; accessibility labels and reduced-motion support. Preserve shell, screen, controls, drawer fronts and decoration layer independently. Future colors belong in Settings; do not implement now.

## Phase 1
- Main screen displays TV and four drawers; each drawer is independently tappable. Animate opening and closing using a projected depth shape, dark interior and movable front, based on 11_drawer_open_template; adapt for other positions. Use about 300 ms ease-in-out or spring; close other drawers when opening one. Empty interiors, no fake messages. Respect Reduce Motion. Use a screen clip matching the mask for future artwork.
- Keep logical layer positions consistent across phone sizes. Implement accessible controls; do not add unnecessary tabs. Store local settings.

## Phase 2
- Add a Widget Setup flow: select a clean Home Screen screenshot using PhotosPicker, choose small or large widget and intended grid position, inspect preview and save. Small shows TV only; large shows TV and cabinet. Medium optional, not required.
- Read image pixel dimensions and orientation; suggest matching device profile using pixel dimensions and current screen geometry, but allow manual calibration because dimensions alone do not uniquely identify layout, display zoom, OS or placement. Never pretend to detect actual installed widget location automatically.
- Provide manual drag/scale alignment and a crop rectangle overlay, with adjustable corner/position if needed. Crop source pixels using normalized coordinates with bounds checking. Use a screenshot of the actual Home Screen with a clean target region, not a Lock Screen screenshot; warn about icons baked into the crop. Do not stretch wallpaper. Preview actual crop and TV silhouette together.
- Save only the selected cropped background and configuration to an App Group container; keep original screenshot local in memory where practical; offer reset/delete. Share assets between app and widget targets. Reload WidgetKit timelines after save. Use widget containerBackground, rendering-mode handling and appropriate content margins. Support full-color mode first; preview/test tinted and clear modes where available. Always keep artwork grayscale in full-color mode. System may tint it otherwise.
- The floating effect is simulated by matching wallpaper; WidgetKit does not allow arbitrary freeform widget shape or reliable live wallpaper transparency. System can clip, tint or substitute backgrounds. Do not use private APIs. Provide neutral fallback background, explain limitations, and allow recalibration. No continuous widget animation. Tap widget to open app using a deep link. Let user manually add widget through iOS Home Screen gallery.

## Acceptance checks
1. App launches offline; no sign-in. Blank TV and 4 drawers visible without clipping.
2. Each drawer opens/closes independently, no overlapping or jumping layout. Reduce Motion works.
3. Screenshot picker handles cancel, orientation and unsupported dimensions gracefully.
4. Select widget family and position, adjust crop, preview, save, reopen; state persists.
5. Both widget sizes appear in gallery; widget uses saved crop and correct TV composition, tap opens app.
6. Test alignment on physical iPhone in normal and available alternate rendering modes; document mismatch instead of claiming perfect transparency. Try changed wallpaper and reset.
7. Build both targets with Xcode, run tests and document results. Create README with signing, App Group setup and TestFlight upload instructions. Do not claim tests passed unless actually run.

## Distribution
Create Xcode project, app target and WidgetKit extension, unique bundle identifiers, matching App Group capabilities, and signing settings. Use current App Store Connect required SDK. Archive on macOS with Xcode (local Mac or macOS CI); upload via App Store Connect to an Apple Developer Program account. Add owner as internal TestFlight tester, install app, add widgets manually, verify on real device. If working on Windows only, write code there but use Mac/macOS CI for iOS compilation and signing. Do not embed credentials. Return source project and exact build/test status; no promises of background work.
