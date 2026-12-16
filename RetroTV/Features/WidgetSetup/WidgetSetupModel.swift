import CoreGraphics
import Foundation
import Observation
import UIKit
import WidgetKit

/// State machine for the Floating TV setup flow.
@MainActor
@Observable
final class WidgetSetupModel {
    enum Step: Int, CaseIterable {
        case intro, screenshot, detect, position, align, preview, install

        var title: String {
            switch self {
            case .intro: return "Floating TV"
            case .screenshot: return "Screenshot"
            case .detect: return "Your screen"
            case .position: return "Position"
            case .align: return "Align"
            case .preview: return "Preview"
            case .install: return "Add widget"
            }
        }
    }

    var step: Step = .intro

    // Screenshot (memory only, never written to disk)
    private(set) var screenshot: LoadedScreenshot?
    private(set) var assessment: ScreenshotAssessment?
    var isLoading = false
    var errorMessage: String?
    var confirmedHomeScreen = false

    // Icon detection (text labels found in the screenshot)
    private(set) var detectedLabels: [DetectedLabel] = []
    private(set) var isDetectingIcons = false
    @ObservationIgnored private var detectionTask: Task<Void, Never>?

    // Wallpaper photo: rebuilds an icon-free Home Screen from the original photo
    enum WallpaperState: Equatable {
        case none
        case matching
        case matched
        case failed(String)
    }
    private(set) var wallpaperState: WallpaperState = .none
    /// The user's own screenshot, kept while `screenshot` holds the rebuilt one.
    @ObservationIgnored private var originalScreenshot: LoadedScreenshot?
    @ObservationIgnored private var originalLabels: [DetectedLabel] = []

    // Layout
    private(set) var profile: HomeScreenProfile = HomeScreenProfiles.measured[0]
    private(set) var size: TVWidgetSize = .small
    private(set) var slot: GridSlot = GridSlot(column: 0, row: 0)
    /// Crop rectangle in screenshot pixels. Always inside the image.
    private(set) var cropRect: CGRect = .zero

    // TV alignment inside the widget
    var tvScale: Double = Double(TVWidgetSize.small.defaultTVScale)
    var tvOffsetX: Double = 0
    var tvOffsetY: Double = 0

    // Save state
    private(set) var isSaving = false
    private(set) var savedConfig: WidgetPlacementConfig?

    let store: SharedWidgetStore
    @ObservationIgnored private var deviceScreen: (native: CGSize, logical: CGSize)?

    init(store: SharedWidgetStore = .live()) {
        self.store = store
    }

    // MARK: Import

    func loadDeviceScreen() {
        deviceScreen = DeviceScreen.current
    }

    func importScreenshot(data: Data) {
        errorMessage = nil
        do {
            let shot = try ScreenshotProcessor.load(data: data)
            screenshot = shot
            originalScreenshot = nil
            originalLabels = []
            wallpaperState = .none
            confirmedHomeScreen = false
            applyProfile(HomeScreenProfiles.suggestedProfile(for: shot.pixelSize))
            if let assessment, assessment.isBlocking {
                errorMessage = Self.message(for: assessment.issues.first { $0 == .landscape || $0 == .tooSmall } ?? .tooSmall)
            }
            startIconDetection(for: shot.image)
            step = .detect
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func startIconDetection(for image: CGImage) {
        detectionTask?.cancel()
        detectedLabels = []
        isDetectingIcons = true
        detectionTask = Task { [weak self] in
            let labels = await Task.detached(priority: .userInitiated) {
                IconDetector.detectLabels(in: image)
            }.value
            guard !Task.isCancelled, let self else { return }
            self.detectedLabels = labels
            self.isDetectingIcons = false
        }
    }

    /// App icons (found by their labels) inside the current crop.
    var iconsInCrop: [DetectedLabel] {
        IconDetector.labels(inside: cropRect, from: detectedLabels)
    }

    /// Whether a grid slot has app icons in it.
    func slotHasIcons(_ slot: GridSlot) -> Bool {
        !IconDetector.labels(inside: slotRect(slot), from: detectedLabels).isEmpty
    }

    /// True once detection has finished and found no app labels on the whole
    /// Home Screen area, i.e. the screenshot is of an empty page.
    var looksLikeEmptyPage: Bool {
        guard let shot = screenshot, !isDetectingIcons else { return false }
        // Ignore the status bar (time) and the Edit/Done buttons of jiggle mode at the very top.
        let statusBar = CGFloat(shot.pixelSize.height) * 0.09
        return !detectedLabels.contains { $0.pixelRect.minY > statusBar }
    }

    /// Lines the original wallpaper photo up with the screenshot and, if it fits,
    /// replaces the screenshot with an icon-free rebuild of the Home Screen.
    func importWallpaper(data: Data) async {
        guard let base = originalScreenshot ?? screenshot else { return }
        errorMessage = nil
        let wallpaper: LoadedScreenshot
        do {
            wallpaper = try ScreenshotProcessor.load(data: data)
        } catch {
            wallpaperState = .failed("That photo couldn't be read. Try choosing it again.")
            return
        }
        wallpaperState = .matching
        let baseImage = base.image
        let wallImage = wallpaper.image
        let size = base.pixelSize
        let inputs = SendableImages(base: baseImage, wallpaper: wallImage)
        let rebuilt: CGImage? = await Task.detached(priority: .userInitiated) { () -> SendableImages? in
            guard let match = WallpaperMatcher.match(screenshot: inputs.base, wallpaper: inputs.wallpaper),
                  match.isConfident,
                  let image = WallpaperMatcher.renderHomeScreen(wallpaper: inputs.wallpaper, match: match, size: size,
                                                                colorSpace: inputs.base.colorSpace) else { return nil }
            return SendableImages(base: image, wallpaper: inputs.wallpaper)
        }.value?.base
        guard let rebuilt else {
            wallpaperState = .failed("That photo doesn't line up with the wallpaper in your screenshot. Choose the exact photo you set as your wallpaper, or use an empty-page screenshot instead.")
            return
        }
        if originalScreenshot == nil {
            originalScreenshot = base
            originalLabels = detectedLabels
        }
        detectionTask?.cancel()
        isDetectingIcons = false
        detectedLabels = [] // rebuilt from the photo: no icons
        screenshot = LoadedScreenshot(image: rebuilt, pixelSize: size, sourceOrientation: .up)
        wallpaperState = .matched
    }

    /// Goes back to the user's own screenshot.
    func undoWallpaper() {
        if let original = originalScreenshot {
            screenshot = original
            if originalLabels.isEmpty {
                startIconDetection(for: original.image) // detection may not have finished before
            } else {
                detectedLabels = originalLabels
            }
        }
        originalScreenshot = nil
        originalLabels = []
        wallpaperState = .none
    }

    func clearScreenshot() {
        detectionTask?.cancel()
        detectedLabels = []
        isDetectingIcons = false
        originalScreenshot = nil
        originalLabels = []
        wallpaperState = .none
        screenshot = nil
        assessment = nil
        confirmedHomeScreen = false
        cropRect = .zero
        step = .screenshot
    }

    // MARK: Layout

    func applyProfile(_ profile: HomeScreenProfile) {
        self.profile = profile
        if let shot = screenshot {
            assessment = ScreenshotAssessment.assess(shot.pixelSize,
                                                     deviceNativePixels: deviceScreen?.native,
                                                     deviceLogicalPixels: deviceScreen?.logical,
                                                     profile: profile)
        }
        resetCropToSlot()
    }

    /// Profiles to offer: all known ones plus the custom estimate for this size.
    var availableProfiles: [HomeScreenProfile] {
        var list = HomeScreenProfiles.all
        if let shot = screenshot {
            let suggested = HomeScreenProfiles.suggestedProfile(for: shot.pixelSize)
            if !list.contains(where: { $0.id == suggested.id }) { list.insert(suggested, at: 0) }
        }
        return list
    }

    func select(size: TVWidgetSize) {
        guard size != self.size else { return }
        self.size = size
        let slots = GridSlot.slots(for: size)
        if !slots.contains(slot) { slot = slots[0] }
        if let saved = store.config(for: size) {
            tvScale = saved.tvScale; tvOffsetX = saved.tvOffsetX; tvOffsetY = saved.tvOffsetY
        } else {
            resetTV()
        }
        resetCropToSlot()
    }

    func select(slot: GridSlot) {
        self.slot = slot
        resetCropToSlot()
    }

    func slotRect(_ slot: GridSlot) -> CGRect {
        profile.pixelRect(for: size, slot: slot)
    }

    func resetCropToSlot() {
        guard let shot = screenshot else { cropRect = .zero; return }
        let rect = profile.pixelRect(for: size, slot: slot)
        cropRect = PixelMath.clampedIntegral(rect, within: shot.pixelSize)
    }

    /// Moves the crop by whole pixels, staying inside the screenshot.
    func moveCrop(by delta: CGSize) {
        guard let shot = screenshot else { return }
        setCrop(cropRect.offsetBy(dx: delta.width, dy: delta.height), within: shot.pixelSize)
    }

    func setCropOrigin(_ origin: CGPoint) {
        guard let shot = screenshot else { return }
        setCrop(CGRect(origin: origin, size: cropRect.size), within: shot.pixelSize)
    }

    /// Grows/shrinks the crop around its centre, keeping the widget's aspect ratio.
    func resizeCrop(byPixels delta: CGFloat) {
        guard let shot = screenshot else { return }
        let target = profile.widgetPixelSize(size)
        let aspect = target.height / max(target.width, 1)
        let newW = min(max(cropRect.width + delta, 40), CGFloat(shot.pixelSize.width))
        let newH = (newW * aspect).rounded()
        let rect = CGRect(x: cropRect.midX - newW / 2, y: cropRect.midY - newH / 2, width: newW, height: newH)
        setCrop(rect, within: shot.pixelSize)
    }

    private func setCrop(_ rect: CGRect, within size: PixelSize) {
        cropRect = PixelMath.clampedIntegral(rect, within: size)
    }

    var cropDiffersFromGrid: Bool {
        cropRect != profile.pixelRect(for: size, slot: slot)
    }

    func resetTV() {
        tvScale = Double(size.defaultTVScale)
        tvOffsetX = 0
        tvOffsetY = 0
    }

    /// Live crop of the in-memory screenshot (no copy of pixel data).
    var croppedPreview: CGImage? {
        guard let shot = screenshot, cropRect.width >= 1 else { return nil }
        return try? ScreenshotProcessor.crop(shot.image, to: cropRect)
    }

    // MARK: Save

    func save() async {
        guard let shot = screenshot else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            let crop = try ScreenshotProcessor.crop(shot.image, to: cropRect)
            let png = try ScreenshotProcessor.pngData(crop)
            let config = WidgetPlacementConfig(
                size: size,
                profileID: profile.id,
                slot: slot,
                screenshotPixelSize: shot.pixelSize,
                cropRect: NormalizedRect(pixelRect: cropRect, in: shot.pixelSize),
                cropPixelSize: PixelSize(width: crop.width, height: crop.height),
                tvScale: tvScale,
                tvOffsetX: tvOffsetX,
                tvOffsetY: tvOffsetY,
                backgroundFileName: SharedWidgetStore.backgroundFileName(for: size),
                updatedAt: Date())
            try store.save(config, backgroundPNG: png)
            WidgetCenter.shared.reloadTimelines(ofKind: DeepLink.widgetKind)
            savedConfig = config.sanitized()
            step = .install
        } catch {
            errorMessage = "Couldn't save: \(error.localizedDescription)"
        }
    }

    // MARK: Navigation

    var canGoNext: Bool {
        switch step {
        case .intro: return true
        case .screenshot: return screenshot != nil
        case .detect: return screenshot != nil && confirmedHomeScreen && !(assessment?.isBlocking ?? true)
        case .position, .align: return screenshot != nil && cropRect.width >= 1
        case .preview: return false // "Save" button instead
        case .install: return false
        }
    }

    func next() {
        guard canGoNext, let nextStep = Step(rawValue: step.rawValue + 1) else { return }
        step = nextStep
    }

    func back() {
        guard let previous = Step(rawValue: step.rawValue - 1) else { return }
        step = previous
    }

    // MARK: Messages

    static func message(for issue: ScreenshotAssessment.Issue) -> String {
        switch issue {
        case .landscape:
            return "This screenshot is landscape. The iPhone Home Screen must be captured in portrait."
        case .tooSmall:
            return "This image is too small to be a full iPhone screenshot. Choose an original, uncropped screenshot."
        case .unusualAspect:
            return "The proportions don't look like a full iPhone screenshot. It may be cropped or from another device. You can continue, but check the alignment carefully."
        case .doesNotMatchThisDevice:
            return "The size doesn't match this iPhone's screen. Use a screenshot taken on the iPhone where the widget will live."
        case .displayZoomLikely:
            return "Display Zoom (or a scaled display) seems to be on. Grid positions are estimates for the standard view, so check the alignment."
        case .estimatedProfile:
            return "No measured layout for this resolution yet. Positions are estimated, so calibrate them in the Align step."
        }
    }
}

/// CGImage is immutable, so handing it to a background task is safe.
private struct SendableImages: @unchecked Sendable {
    let base: CGImage
    let wallpaper: CGImage
}
