import PhotosUI
import SwiftUI
import WidgetKit

/// Seamless widgets: cut the piece of the Home Screen wallpaper that sits
/// behind the widget out of a screenshot, so the device appears to sit right
/// on the wallpaper. Screenshot → size + spot → fine-tune → preview → save.
@MainActor
@Observable
final class BlendSetupModel {
    var shot: LoadedScreenshot?
    var assessment: ScreenshotAssessment?
    var profile: HomeScreenProfile = HomeScreenProfiles.measured[0]
    var family: BlendFamily = .small
    var slot = BlendSlot(column: 0, row: 0)
    var nudgeX = 0
    var nudgeY = 0
    var labels: [DetectedLabel] = []
    var isDetecting = false
    var error: String?
    var saved: Set<BlendFamily> = []
    private let store: SharedWidgetStore

    init(store: SharedWidgetStore = .live()) {
        self.store = store
        saved = Set(store.blendPlacements().keys)
    }

    func load(_ data: Data) {
        error = nil
        do {
            let loaded = try ScreenshotProcessor.load(data: data)
            let suggested = HomeScreenProfiles.suggestedProfile(for: loaded.pixelSize)
            let screen = UIScreen.main
            let native = screen.nativeBounds.size
            let logical = CGSize(width: screen.bounds.width * screen.scale, height: screen.bounds.height * screen.scale)
            let check = ScreenshotAssessment.assess(loaded.pixelSize, deviceNativePixels: native,
                                                    deviceLogicalPixels: logical, profile: suggested)
            if check.isBlocking {
                error = check.issues.contains(.landscape) ? "Use a portrait screenshot of your Home Screen."
                                                           : "That image is too small to be a screenshot."
                return
            }
            shot = loaded
            originalShot = nil
            photoFix = .none
            assessment = check
            profile = suggested
            nudgeX = 0; nudgeY = 0
            detect(loaded.image)
        } catch {
            self.error = error.localizedDescription
        }
    }

    // MARK: Icons in the way: rebuild from the wallpaper photo (original matcher)

    enum PhotoFix: Equatable { case none, matching, matched, failed(String) }
    var photoFix: PhotoFix = .none
    /// The user's own screenshot while `shot` holds the icon-free rebuild.
    private var originalShot: LoadedScreenshot?

    /// Lines the original wallpaper photo up with the screenshot (the original
    /// setup's `WallpaperMatcher`) and, when it fits confidently, replaces the
    /// screenshot with an icon-free rebuild of the Home Screen.
    func useWallpaperPhoto(_ data: Data) async {
        guard let base = originalShot ?? shot else { return }
        let wallpaper: LoadedScreenshot
        do { wallpaper = try ScreenshotProcessor.load(data: data) } catch {
            photoFix = .failed("That photo couldn't be read. Try choosing it again.")
            return
        }
        photoFix = .matching
        let size = base.pixelSize
        let inputs = SendableImages(base: base.image, wallpaper: wallpaper.image)
        let rebuilt: CGImage? = await Task.detached(priority: .userInitiated) { () -> SendableImages? in
            guard let match = WallpaperMatcher.match(screenshot: inputs.base, wallpaper: inputs.wallpaper),
                  match.isConfident,
                  let image = WallpaperMatcher.renderHomeScreen(wallpaper: inputs.wallpaper, match: match, size: size,
                                                                colorSpace: inputs.base.colorSpace) else { return nil }
            return SendableImages(base: image, wallpaper: inputs.wallpaper)
        }.value?.base
        guard let rebuilt else {
            photoFix = .failed("That photo doesn't line up with the wallpaper in your screenshot. Choose the exact photo you set as your wallpaper, or clear the spot and screenshot again.")
            return
        }
        if originalShot == nil { originalShot = base }
        labels = [] // rebuilt from the photo: no icons
        isDetecting = false
        shot = LoadedScreenshot(image: rebuilt, pixelSize: size, sourceOrientation: .up)
        photoFix = .matched
    }

    func undoWallpaperPhoto() {
        if let original = originalShot {
            shot = original
            detect(original.image)
        }
        originalShot = nil
        photoFix = .none
    }

    private func detect(_ image: CGImage) {
        labels = []
        isDetecting = true
        Task {
            let found = await Task.detached(priority: .userInitiated) { IconDetector.detectLabels(in: image) }.value
            labels = found
            isDetecting = false
        }
    }

    var cropRect: CGRect {
        profile.blendRect(family, slot: slot, nudgeX: nudgeX, nudgeY: nudgeY)
    }

    func hasIcons(_ slot: BlendSlot) -> Bool {
        !IconDetector.labels(inside: profile.blendRect(family, slot: slot), from: labels).isEmpty
    }

    var crop: CGImage? {
        guard let shot else { return nil }
        return try? ScreenshotProcessor.crop(shot.image, to: cropRect)
    }

    var warnings: [String] {
        guard let assessment else { return [] }
        var list: [String] = []
        if assessment.issues.contains(.doesNotMatchThisDevice) { list.append("This screenshot isn't from this iPhone's screen size; take it on the phone the widget is on.") }
        if assessment.issues.contains(.displayZoomLikely) { list.append("Display Zoom seems on. The fit may be off: use the arrows to line it up.") }
        if assessment.issues.contains(.estimatedProfile) { list.append("This iPhone's grid is estimated. Check the preview and nudge if edges show.") }
        if !isDetecting && hasIcons(slot) { list.append("App icons are in this spot. Move them away, screenshot again, or pick another spot.") }
        return list
    }

    func save() -> Bool {
        guard let shot, let crop else { return false }
        let placement = BlendPlacement(family: family, slot: slot, profileID: profile.id, screenshotSize: shot.pixelSize,
                                       nudgeX: nudgeX, nudgeY: nudgeY)
        do {
            try store.saveBlend(placement, crop: crop)
            saved.insert(family)
            WidgetCenter.shared.reloadAllTimelines()
            return true
        } catch {
            self.error = "Couldn't save the wallpaper piece."
            return false
        }
    }

    func remove(_ family: BlendFamily) {
        store.removeBlend(family)
        saved.remove(family)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

struct BlendSetupView: View {
    @State private var model = BlendSetupModel()
    @State private var item: PhotosPickerItem?
    @State private var wallpaperItem: PhotosPickerItem?
    @State private var didSave = false

    var body: some View {
        ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Y2KTitle(title: "Seamless widget", kicker: "HOME SCREEN")
                    if model.shot == nil { intro } else { editor }
                }
                .padding(20)
            }
            .y2kScreen()
            .onChange(of: item) { _, new in
                guard let new else { return }
                Task {
                    if let data = try? await new.loadTransferable(type: Data.self) { model.load(data) }
                    item = nil
                }
            }
        .accessibilityIdentifier("blend.setup")
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Make the device sit right on your wallpaper, with no box around it.")
                .font(Y2K.body(17))
            step(1, "Touch and hold the Home Screen until icons jiggle.")
            step(2, "Clear the spot where the widget will go (move icons away), or swipe to an empty page.")
            step(3, "Take a screenshot (side button + volume up), then tap Done.")
            step(4, "Choose that screenshot below.")
            PhotosPicker(selection: $item, matching: .screenshots) {
                Text("Choose screenshot").frame(maxWidth: .infinity)
            }
            .buttonStyle(.y2k)
            .accessibilityIdentifier("blend.pick")
            if let error = model.error { Text(error).font(Y2K.body(14)).foregroundStyle(.red) }
            if !model.saved.isEmpty { savedList }
            limits
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").font(Y2K.label(13)).frame(width: 24, height: 24)
                .overlay(Circle().stroke(Y2K.ink, lineWidth: Y2K.line))
            Text(text).font(Y2K.body(15))
        }
    }

    private var savedList: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("SET UP").font(Y2K.label(11)).foregroundStyle(Y2K.soft)
            ForEach(BlendFamily.allCases.filter { model.saved.contains($0) }) { family in
                HStack {
                    Text("\(family.displayName) widget").font(Y2K.body(15))
                    Spacer()
                    Button("Remove") { model.remove(family) }.buttonStyle(.y2kChip)
                        .accessibilityIdentifier("blend.remove.\(family.rawValue)")
                }
            }
        }
    }

    private var limits: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("GOOD TO KNOW").font(Y2K.label(11)).foregroundStyle(Y2K.soft)
            Text("iOS doesn't let widgets see your wallpaper, so this uses your screenshot (kept only as the small piece behind the widget). Redo it after changing wallpaper, Display Zoom or moving the widget. Tinted and Clear Home Screen styles hide widget backgrounds; the device then shows on the system background.")
                .font(Y2K.body(13)).foregroundStyle(Y2K.soft)
        }
        .padding(.top, 8)
    }

    // MARK: Editor

    private var editor: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("SIZE").font(Y2K.label(11)).foregroundStyle(Y2K.soft)
            FlowChoices(items: BlendFamily.allCases, selected: model.family, title: \.displayName) {
                model.family = $0
                model.slot = $0.slots[0]
                model.nudgeX = 0; model.nudgeY = 0
            }
            Text("WHERE IT GOES").font(Y2K.label(11)).foregroundStyle(Y2K.soft)
            screenshotMap
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: model.family == .small ? 2 : 1), spacing: 8) {
                ForEach(model.family.slots) { slot in
                    Button {
                        model.slot = slot
                        model.nudgeX = 0; model.nudgeY = 0
                    } label: {
                        Text(slot.label(for: model.family) + (model.hasIcons(slot) ? " · icons" : ""))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(Y2KButtonStyle(filled: slot == model.slot, compact: true))
                    .accessibilityIdentifier("blend.slot.\(slot.id)")
                }
            }
            Text("FINE-TUNE").font(Y2K.label(11)).foregroundStyle(Y2K.soft)
            nudgePad
            Text("PREVIEW").font(Y2K.label(11)).foregroundStyle(Y2K.soft)
            if let crop = model.crop {
                WidgetMock(family: model.family == .small ? .small : .medium, wallpaper: crop)
                    .frame(height: 170)
                    .accessibilityIdentifier("blend.preview")
            }
            ForEach(model.warnings, id: \.self) { Text("⚠︎ " + $0).font(Y2K.body(13)) }
            wallpaperPhotoRow
            if let error = model.error { Text(error).font(Y2K.body(14)).foregroundStyle(.red) }
            Button(didSave ? "Saved ✓" : "Use for \(model.family.displayName) widget") {
                didSave = model.save()
            }
            .buttonStyle(.y2k)
            .accessibilityIdentifier("blend.save")
            Text("Then add (or keep) the Something Stupid \(model.family.displayName.lowercased()) widget in that exact spot.")
                .font(Y2K.body(13)).foregroundStyle(Y2K.soft)
            HStack {
                PhotosPicker(selection: $item, matching: .screenshots) { Text("Other screenshot") }
                    .buttonStyle(.y2kOutline)
                Spacer()
                Menu {
                    ForEach(HomeScreenProfiles.all) { p in Button(p.name) { model.profile = p } }
                } label: {
                    Text("iPhone grid").font(Y2K.label(12))
                }
            }
            Text(model.profile.name).font(Y2K.body(12)).foregroundStyle(Y2K.soft)
        }
        .onChange(of: model.family) { _, _ in didSave = false }
        .onChange(of: model.slot) { _, _ in didSave = false }
    }

    /// The screenshot with the chosen widget area outlined.
    private var screenshotMap: some View {
        GeometryReader { geo in
            if let shot = model.shot {
                let scale = geo.size.height / CGFloat(shot.pixelSize.height)
                let width = CGFloat(shot.pixelSize.width) * scale
                let r = model.cropRect
                ZStack(alignment: .topLeading) {
                    Image(decorative: shot.image, scale: 1).resizable().frame(width: width, height: geo.size.height)
                    RoundedRectangle(cornerRadius: 22 * scale * 3)
                        .stroke(Color.white, lineWidth: 3)
                        .background(RoundedRectangle(cornerRadius: 22 * scale * 3).stroke(Color.black, lineWidth: 6))
                        .frame(width: r.width * scale, height: r.height * scale)
                        .offset(x: r.minX * scale, y: r.minY * scale)
                }
                .frame(width: width, height: geo.size.height)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 320)
        .accessibilityIdentifier("blend.map")
    }

    private var nudgePad: some View {
        HStack(spacing: 10) {
            nudge("←", dx: -2, dy: 0)
            nudge("→", dx: 2, dy: 0)
            nudge("↑", dx: 0, dy: -2)
            nudge("↓", dx: 0, dy: 2)
            Spacer()
            Text("\(model.nudgeX), \(model.nudgeY) px").font(Y2K.label(11)).foregroundStyle(Y2K.soft)
        }
    }

    private func nudge(_ label: String, dx: Int, dy: Int) -> some View {
        Button(label) {
            model.nudgeX = max(-60, min(60, model.nudgeX + dx))
            model.nudgeY = max(-60, min(60, model.nudgeY + dy))
            didSave = false
        }
        .buttonStyle(.y2kChip)
    }
}

extension BlendSetupView {
    /// Icons in the spot? Rebuild an icon-free Home Screen from the wallpaper
    /// photo itself (the original setup's wallpaper matching).
    @ViewBuilder
    var wallpaperPhotoRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch model.photoFix {
            case .none:
                Text("Icons in the way? Choose the photo you set as your wallpaper and the icons are removed.")
                    .font(Y2K.body(13)).foregroundStyle(Y2K.soft)
                PhotosPicker(selection: $wallpaperItem, matching: .images) { Text("Use my wallpaper photo") }
                    .buttonStyle(.y2kOutline)
                    .accessibilityIdentifier("blend.wallpaperPhoto")
            case .matching:
                HStack { ProgressView(); Text("Lining up your wallpaper…").font(Y2K.body(13)) }
            case .matched:
                HStack {
                    Text("✓ Icons removed using your wallpaper photo").font(Y2K.body(13))
                    Spacer()
                    Button("Undo") { model.undoWallpaperPhoto() }.buttonStyle(.y2kChip)
                }
            case .failed(let message):
                Text(message).font(Y2K.body(13)).foregroundStyle(.red)
                PhotosPicker(selection: $wallpaperItem, matching: .images) { Text("Try another photo") }
                    .buttonStyle(.y2kOutline)
            }
        }
        .onChange(of: wallpaperItem) { _, new in
            guard let new else { return }
            Task {
                if let data = try? await new.loadTransferable(type: Data.self) { await model.useWallpaperPhoto(data) }
                wallpaperItem = nil
            }
        }
    }
}
