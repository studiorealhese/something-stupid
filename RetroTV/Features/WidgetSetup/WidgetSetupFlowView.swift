import PhotosUI
import SwiftUI

/// The seven-step Floating TV setup flow.
struct WidgetSetupFlowView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var model = WidgetSetupModel()

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                StepIndicator(step: model.step)
                    .padding(.horizontal)
                    .padding(.top, 4)

                Group {
                    switch model.step {
                    case .intro: IntroStep()
                    case .screenshot: ScreenshotStep()
                    case .detect: DetectStep()
                    case .position: PositionStep()
                    case .align: AlignStep()
                    case .preview: PreviewStep()
                    case .install: InstallStep(onDone: { dismiss() })
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if model.step != .install {
                    FlowFooter()
                }
            }
            .background(Theme.paper.ignoresSafeArea())
            .navigationTitle(model.step.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .accessibilityIdentifier("setup.close")
                }
            }
            .alert("Floating TV", isPresented: Binding(get: { model.errorMessage != nil },
                                                       set: { if !$0 { model.errorMessage = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
        }
        .environment(model)
        .fontDesign(.rounded)
        .tint(Theme.ink)
        .onAppear { model.loadDeviceScreen() }
    }
}

private struct StepIndicator: View {
    let step: WidgetSetupModel.Step
    var body: some View {
        HStack(spacing: 6) {
            ForEach(WidgetSetupModel.Step.allCases, id: \.rawValue) { s in
                Capsule()
                    .fill(s.rawValue <= step.rawValue ? Theme.ink : Theme.softInk.opacity(0.3))
                    .frame(height: 4)
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Step \(step.rawValue + 1) of \(WidgetSetupModel.Step.allCases.count)")
    }
}

private struct FlowFooter: View {
    @Environment(WidgetSetupModel.self) private var model

    var body: some View {
        HStack {
            if model.step != .intro {
                Button("Back") { model.back() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("setup.back")
            }
            Spacer()
            if model.step == .preview {
                Button {
                    Task { await model.save() }
                } label: {
                    if model.isSaving { ProgressView() } else { Text("Save widget") }
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.isSaving || model.screenshot == nil)
                .accessibilityIdentifier("setup.save")
            } else if model.step != .screenshot || model.screenshot != nil {
                Button("Next") { model.next() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.canGoNext)
                    .accessibilityIdentifier("setup.next")
            }
        }
        .padding()
        .background(Theme.paper)
    }
}

// MARK: - Step 1: Intro

private struct IntroStep: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Make the TV sit right on your wallpaper, with no box around it.")
                    .font(.title3.weight(.semibold))

                HStack(spacing: 16) {
                    comparison(title: "Ordinary widget", floating: false)
                    comparison(title: "Floating TV", floating: true)
                }

                Text("iOS widgets are always rectangles. RetroTV hides the rectangle by filling it with the exact piece of your wallpaper that sits behind it. You take a screenshot of your Home Screen and RetroTV crops the matching patch.")
                Text("It's a careful illusion, not real transparency. If you change your wallpaper or move the widget, run this setup again.")
                    .foregroundStyle(Theme.softInk)
            }
            .padding()
        }
    }

    private func comparison(title: String, floating: Bool) -> some View {
        VStack(spacing: 8) {
            ZStack {
                PatternWallpaper()
                ZStack {
                    if !floating {
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color(white: 0.93))
                    }
                    WidgetFaceView(size: .small)
                        .padding(4)
                }
                .frame(width: 96, height: 96)
            }
            .frame(height: 170)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.ink, lineWidth: 2))
            Text(title).font(.footnote.weight(.semibold))
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(floating ? "Floating TV: the television sits directly on the wallpaper" : "Ordinary widget: the television sits inside a gray square")
    }
}

/// Detailed grayscale pattern standing in for a wallpaper in illustrations.
struct PatternWallpaper: View {
    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [Color(white: 0.55), Color(white: 0.82)]),
                                           startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
            var x: CGFloat = -size.height
            while x < size.width {
                var p = Path()
                p.move(to: CGPoint(x: x, y: size.height))
                p.addLine(to: CGPoint(x: x + size.height, y: 0))
                ctx.stroke(p, with: .color(.white.opacity(0.25)), lineWidth: 3)
                x += 12
            }
            for i in 0..<14 {
                let cx = CGFloat((i * 37) % 100) / 100 * size.width
                let cy = CGFloat((i * 53) % 100) / 100 * size.height
                ctx.fill(Path(ellipseIn: CGRect(x: cx - 6, y: cy - 6, width: 12, height: 12)), with: .color(.black.opacity(0.18)))
            }
        }
    }
}

// MARK: - Step 2: Screenshot

private struct ScreenshotStep: View {
    @Environment(WidgetSetupModel.self) private var model
    @State private var item: PhotosPickerItem?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Screenshot an empty Home Screen page")
                    .font(.title3.weight(.semibold))
                Text("The widget shows a copy of your wallpaper, so the screenshot must show only wallpaper, with no apps. Anything in it ends up inside the widget.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.softInk)
                VStack(alignment: .leading, spacing: 10) {
                    numbered(1, "Touch and hold an empty spot on the Home Screen until the apps jiggle.")
                    numbered(2, "Swipe left past your last page. You land on an empty page with just your wallpaper.")
                    numbered(3, "Take a screenshot there: press the side button and volume up together.")
                    numbered(4, "Tap Done, then come back here and choose that screenshot.")
                }
                Label("One empty-page screenshot works for any spot. You can put the TV wherever you like afterwards.", systemImage: "sparkles")
                    .font(.footnote)
                    .foregroundStyle(Theme.softInk)
                Label("Already have a screenshot with apps on it? Use it anyway: next you can add your wallpaper photo, and RetroTV removes the apps for you.", systemImage: "wand.and.stars")
                    .font(.footnote)
                    .foregroundStyle(Theme.softInk)
                Label("Use the Home Screen, not the Lock Screen. They can show the wallpaper differently.", systemImage: "exclamationmark.triangle")
                    .font(.footnote)
                    .foregroundStyle(Theme.softInk)
                Label("Your screenshot stays on this iPhone. Only the small cropped patch is saved for the widget.", systemImage: "lock")
                    .font(.footnote)
                    .foregroundStyle(Theme.softInk)

                PhotosPicker(selection: $item, matching: .images, preferredItemEncoding: .current) {
                    Label(model.screenshot == nil ? "Choose screenshot" : "Choose a different screenshot", systemImage: "photo.on.rectangle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("setup.pickScreenshot")

                if model.isLoading {
                    ProgressView("Reading screenshot…").frame(maxWidth: .infinity)
                }
            }
            .padding()
        }
        .onChange(of: item) { _, newItem in
            guard let newItem else { return } // cancelled: keep current state
            Task { await load(newItem) }
        }
    }

    private func load(_ item: PhotosPickerItem) async {
        model.isLoading = true
        defer { model.isLoading = false; self.item = nil }
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                model.errorMessage = ScreenshotError.unreadable.localizedDescription
                return
            }
            model.importScreenshot(data: data)
        } catch {
            model.errorMessage = "Couldn't load that photo: \(error.localizedDescription)"
        }
    }

    private func numbered(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)")
                .font(.footnote.weight(.bold))
                .frame(width: 22, height: 22)
                .background(Circle().stroke(Theme.ink, lineWidth: 1.5))
            Text(text)
        }
    }
}

// MARK: - Step 3: Detect

private struct DetectStep: View {
    @Environment(WidgetSetupModel.self) private var model

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let shot = model.screenshot {
                    HStack(alignment: .top, spacing: 16) {
                        Image(decorative: shot.image, scale: 1)
                            .resizable()
                            .aspectRatio(contentMode: .fit)
                            .frame(height: 200)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.ink, lineWidth: 1.5))
                        VStack(alignment: .leading, spacing: 6) {
                            LabeledContent("Pixels", value: "\(shot.pixelSize.width) × \(shot.pixelSize.height)")
                            LabeledContent("Orientation", value: shot.pixelSize.isPortrait ? "Portrait" : "Landscape")
                            if shot.wasRotated {
                                Text("Rotation from the photo's metadata was applied.")
                                    .font(.caption).foregroundStyle(Theme.softInk)
                            }
                            LabeledContent("Points", value: "\(Int(model.profile.pointSize.width)) × \(Int(model.profile.pointSize.height)) @\(model.profile.scale)x")
                        }
                        .font(.footnote)
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Layout").font(.headline)
                        Picker("Layout", selection: Binding(get: { model.profile.id },
                                                            set: { id in
                                                                if let p = model.availableProfiles.first(where: { $0.id == id }) { model.applyProfile(p) }
                                                            })) {
                            ForEach(model.availableProfiles) { p in
                                Text(p.name).tag(p.id)
                            }
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("setup.profile")
                        Text("Suggested from the screenshot size. Pixel size alone can't reveal Display Zoom, icon size or iOS version, so you'll fine-tune the position next.")
                            .font(.footnote).foregroundStyle(Theme.softInk)
                    }

                    if let issues = model.assessment?.issues, !issues.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(issues, id: \.self) { issue in
                                Label(WidgetSetupModel.message(for: issue), systemImage: issue == .landscape || issue == .tooSmall ? "xmark.octagon" : "exclamationmark.triangle")
                                    .font(.footnote)
                            }
                        }
                    }

                    IconScanStatus(model: model)

                    Toggle(isOn: $model.confirmedHomeScreen) {
                        Text("This is my Home Screen (not the Lock Screen).")
                            .font(.subheadline)
                    }
                    .accessibilityIdentifier("setup.confirmHomeScreen")

                    Button("Choose a different screenshot") { model.clearScreenshot() }
                        .font(.footnote)
                }
            }
            .padding()
        }
    }
}

// MARK: - Icon checks

/// Result of scanning the whole screenshot for app icons.
private struct IconScanStatus: View {
    var model: WidgetSetupModel

    var body: some View {
        Group {
            if model.wallpaperState == .matched {
                WallpaperPhotoFix(model: model)
            } else if model.isDetectingIcons {
                Label {
                    Text("Checking for app icons…")
                } icon: {
                    ProgressView()
                }
            } else if model.looksLikeEmptyPage {
                Label("Empty page: only wallpaper found. You can put the TV anywhere.", systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Label("This screenshot has app icons. Add your wallpaper photo and RetroTV removes them for you.",
                          systemImage: "app.badge")
                        .foregroundStyle(.orange)
                    WallpaperPhotoFix(model: model)
                }
            }
        }
        .font(.footnote)
        .accessibilityIdentifier("setup.iconScan")
    }
}

/// "Remove icons with my wallpaper photo": lines up the original photo with the screenshot.
private struct WallpaperPhotoFix: View {
    var model: WidgetSetupModel
    @State private var item: PhotosPickerItem?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            switch model.wallpaperState {
            case .matching:
                Label {
                    Text("Lining up your wallpaper photo…")
                } icon: {
                    ProgressView()
                }
            case .matched:
                Label("Icons removed. The background now comes from your wallpaper photo, lined up with your screen.",
                      systemImage: "checkmark.seal.fill")
                    .foregroundStyle(.green)
                Button("Undo and use my screenshot") { model.undoWallpaper() }
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                picker("Try another photo")
            case .none:
                picker("Remove icons with my wallpaper photo")
                Text("Pick the original photo you set as your wallpaper. RetroTV finds how iOS zoomed and placed it, then rebuilds your Home Screen without any apps.")
                    .foregroundStyle(Theme.softInk)
            }
        }
        .font(.footnote)
        .onChange(of: item) { _, newItem in
            guard let newItem else { return }
            Task {
                defer { item = nil }
                guard let data = try? await newItem.loadTransferable(type: Data.self) else {
                    model.errorMessage = ScreenshotError.unreadable.localizedDescription
                    return
                }
                await model.importWallpaper(data: data)
            }
        }
    }

    private func picker(_ title: String) -> some View {
        PhotosPicker(selection: $item, matching: .images, preferredItemEncoding: .current) {
            Label(title, systemImage: "wand.and.stars")
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("setup.pickWallpaper")
    }
}

/// Warning shown when the chosen widget area contains app icons.
private struct IconsInCropWarning: View {
    var model: WidgetSetupModel

    var body: some View {
        let icons = model.iconsInCrop
        if !icons.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label {
                    Text("\(IconDetector.summary(of: icons)) \(icons.count == 1 ? "is" : "are") inside this spot, so \(icons.count == 1 ? "it" : "they") would show up inside the widget.")
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
                .font(.footnote.weight(.semibold))
                Text("Remove them with your wallpaper photo, pick a spot without icons, or use an empty-page screenshot.")
                    .font(.footnote)
                    .foregroundStyle(Theme.softInk)
                WallpaperPhotoFix(model: model)
                Button("Choose a different screenshot") { model.clearScreenshot() }
                    .font(.footnote)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.12)))
            .accessibilityIdentifier("setup.iconsWarning")
        }
    }
}

// MARK: - Step 4: Position

private struct PositionStep: View {
    @Environment(WidgetSetupModel.self) private var model

    var body: some View {
        VStack(spacing: 12) {
            Picker("Widget size", selection: Binding(get: { model.size }, set: { model.select(size: $0) })) {
                ForEach(TVWidgetSize.allCases) { s in Text(s.displayName).tag(s) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .accessibilityIdentifier("setup.size")

            Text("\(model.size.detail). Tap where you'll put the widget.")
                .font(.footnote)
                .foregroundStyle(Theme.softInk)

            if let shot = model.screenshot {
                GeometryReader { geo in
                    let fit = FittedImageGeometry(imageSize: shot.pixelSize.cgSize, containerSize: geo.size)
                    ZStack(alignment: .topLeading) {
                        Image(decorative: shot.image, scale: 1)
                            .resizable()
                            .frame(width: fit.displayedSize.width, height: fit.displayedSize.height)
                            .offset(x: fit.origin.x, y: fit.origin.y)
                        ForEach(GridSlot.slots(for: model.size)) { slot in
                            let r = fit.viewRect(forPixelRect: model.slotRect(slot))
                            let selected = slot == model.slot
                            Button {
                                model.select(slot: slot)
                            } label: {
                                RoundedRectangle(cornerRadius: 22 * CGFloat(model.profile.scale) * fit.scale, style: .continuous)
                                    .fill(selected ? Color.white.opacity(0.35) : Color.black.opacity(0.08))
                                    .overlay(RoundedRectangle(cornerRadius: 22 * CGFloat(model.profile.scale) * fit.scale, style: .continuous)
                                        .stroke(selected ? Color.white : Color.white.opacity(0.8),
                                                style: StrokeStyle(lineWidth: selected ? 3 : 1.5, dash: selected ? [] : [5, 4])))
                                    .shadow(color: .black.opacity(0.4), radius: 1)
                                    .overlay(alignment: .topTrailing) {
                                        if model.slotHasIcons(slot) {
                                            Image(systemName: "app.badge.fill")
                                                .font(.caption.weight(.bold))
                                                .foregroundStyle(.white, .orange)
                                                .padding(4)
                                                .background(Circle().fill(.black.opacity(0.55)))
                                                .padding(4)
                                        }
                                    }
                            }
                            .buttonStyle(.plain)
                            .frame(width: r.width, height: r.height)
                            .position(x: r.midX, y: r.midY)
                            .accessibilityLabel(slot.label(for: model.size))
                            .accessibilityValue(model.slotHasIcons(slot) ? "Has app icons" : "")
                            .accessibilityAddTraits(selected ? .isSelected : [])
                        }
                    }
                }
                .padding(.horizontal)

                IconsInCropWarning(model: model)
                    .padding(.horizontal)
            }
        }
        .padding(.top, 8)
    }
}

// MARK: - Step 5: Align

private struct AlignStep: View {
    @Environment(WidgetSetupModel.self) private var model
    @State private var dragStart: CGPoint?

    var body: some View {
        @Bindable var model = model
        ScrollView {
            VStack(spacing: 14) {
                if let shot = model.screenshot {
                    GeometryReader { geo in
                        let fit = FittedImageGeometry(imageSize: shot.pixelSize.cgSize, containerSize: geo.size)
                        let r = fit.viewRect(forPixelRect: model.cropRect)
                        ZStack(alignment: .topLeading) {
                            Image(decorative: shot.image, scale: 1)
                                .resizable()
                                .frame(width: fit.displayedSize.width, height: fit.displayedSize.height)
                                .offset(x: fit.origin.x, y: fit.origin.y)
                            Rectangle()
                                .stroke(Color.white, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                                .background(Rectangle().stroke(Color.black.opacity(0.6), lineWidth: 4))
                                .frame(width: r.width, height: r.height)
                                .position(x: r.midX, y: r.midY)
                                .contentShape(Rectangle())
                                .gesture(DragGesture()
                                    .onChanged { value in
                                        if dragStart == nil { dragStart = model.cropRect.origin }
                                        let d = fit.pixelDelta(forViewDelta: value.translation)
                                        if let start = dragStart {
                                            model.setCropOrigin(CGPoint(x: start.x + d.width, y: start.y + d.height))
                                        }
                                    }
                                    .onEnded { _ in dragStart = nil })
                                .accessibilityLabel("Crop area")
                                .accessibilityHint("Drag to move. Use the arrow buttons for one-pixel steps.")
                        }
                    }
                    .frame(height: 300)

                    IconsInCropWarning(model: model)

                    Text("The dashed box is the patch of wallpaper the widget will show. Anything inside it, like app icons or labels, gets baked in.")
                        .font(.footnote).foregroundStyle(Theme.softInk)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    NudgePad(model: model)

                    LabeledContent("Crop", value: "x \(Int(model.cropRect.minX)) · y \(Int(model.cropRect.minY)) · \(Int(model.cropRect.width))×\(Int(model.cropRect.height)) px")
                        .font(.caption.monospacedDigit())

                    Divider()

                    HStack(alignment: .top, spacing: 16) {
                        WidgetCropPreview(model: model)
                            .frame(width: 130)
                        VStack(alignment: .leading, spacing: 10) {
                            slider("TV size", value: $model.tvScale, range: WidgetPlacementConfig.tvScaleRange)
                            slider("Left / right", value: $model.tvOffsetX, range: WidgetPlacementConfig.tvOffsetRange)
                            slider("Up / down", value: $model.tvOffsetY, range: WidgetPlacementConfig.tvOffsetRange)
                            Button("Reset TV") { model.resetTV() }.font(.footnote)
                        }
                    }
                }
            }
            .padding()
        }
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption)
            Slider(value: value, in: range)
                .accessibilityLabel(title)
        }
    }
}

private struct NudgePad: View {
    var model: WidgetSetupModel
    @State private var bigSteps = false

    var body: some View {
        let step: CGFloat = bigSteps ? 10 : 1
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                nudge("arrow.left", "Move left") { model.moveCrop(by: CGSize(width: -step, height: 0)) }
                nudge("arrow.up", "Move up") { model.moveCrop(by: CGSize(width: 0, height: -step)) }
                nudge("arrow.down", "Move down") { model.moveCrop(by: CGSize(width: 0, height: step)) }
                nudge("arrow.right", "Move right") { model.moveCrop(by: CGSize(width: step, height: 0)) }
                Divider().frame(height: 28)
                nudge("minus.magnifyingglass", "Smaller crop") { model.resizeCrop(byPixels: -2 * step) }
                nudge("plus.magnifyingglass", "Larger crop") { model.resizeCrop(byPixels: 2 * step) }
            }
            HStack {
                Toggle("10 px steps", isOn: $bigSteps).font(.caption).fixedSize()
                Spacer()
                Button("Reset to grid") { model.resetCropToSlot() }
                    .font(.caption)
                    .disabled(!model.cropDiffersFromGrid)
            }
        }
    }

    private func nudge(_ icon: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).frame(width: 36, height: 36)
        }
        .buttonStyle(.bordered)
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
    }
}

/// The widget exactly as it will render: cropped wallpaper + TV.
struct WidgetCropPreview: View {
    var model: WidgetSetupModel

    var body: some View {
        let target = model.profile.widgetPixelSize(model.size)
        ZStack {
            WidgetWallpaperView(image: model.croppedPreview)
            WidgetFaceView(size: model.size, tvScale: model.tvScale, tvOffsetX: model.tvOffsetX, tvOffsetY: model.tvOffsetY)
        }
        .aspectRatio(target.width / max(target.height, 1), contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Widget preview")
    }
}

// MARK: - Step 6: Preview

private struct PreviewStep: View {
    @Environment(WidgetSetupModel.self) private var model
    @State private var showEdge = false
    @State private var mode: PreviewMode = .fullColor

    enum PreviewMode: String, CaseIterable, Identifiable {
        case fullColor = "Default", tinted = "Tinted (approx.)", clear = "Clear (approx.)"
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 10) {
            Picker("Appearance", selection: $mode) {
                ForEach(PreviewMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)

            if let shot = model.screenshot {
                GeometryReader { geo in
                    let fit = FittedImageGeometry(imageSize: shot.pixelSize.cgSize, containerSize: geo.size)
                    let r = fit.viewRect(forPixelRect: model.cropRect)
                    ZStack(alignment: .topLeading) {
                        Image(decorative: shot.image, scale: 1)
                            .resizable()
                            .frame(width: fit.displayedSize.width, height: fit.displayedSize.height)
                            .overlay(mode == .tinted ? Color.black.opacity(0.35) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 55 * CGFloat(model.profile.scale) * fit.scale, style: .continuous))
                            .offset(x: fit.origin.x, y: fit.origin.y)
                        ZStack {
                            if mode == .fullColor {
                                WidgetWallpaperView(image: model.croppedPreview)
                            }
                            WidgetFaceView(size: model.size, tvScale: model.tvScale, tvOffsetX: model.tvOffsetX, tvOffsetY: model.tvOffsetY)
                                .saturation(mode == .fullColor ? 1 : 0)
                                .colorMultiply(mode == .tinted ? Color(white: 0.85) : .white)
                                .opacity(mode == .clear ? 0.75 : 1)
                        }
                        .frame(width: r.width, height: r.height)
                        .clipShape(RoundedRectangle(cornerRadius: 22 * CGFloat(model.profile.scale) * fit.scale, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 22 * CGFloat(model.profile.scale) * fit.scale, style: .continuous)
                                .stroke(Color.red.opacity(showEdge ? 0.9 : 0), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])))
                        .position(x: r.midX, y: r.midY)
                    }
                }
                .padding(.horizontal)
            }

            IconsInCropWarning(model: model)
                .padding(.horizontal)

            Toggle("Show widget edge", isOn: $showEdge)
                .font(.footnote)
                .padding(.horizontal)
            Text(mode == .fullColor
                 ? "This preview reuses your own screenshot, so it always looks seamless here. The real test is on your Home Screen. If you see an edge, come back and nudge the crop."
                 : "Rough simulation only. In Tinted and Clear styles iOS removes the widget background and recolours the TV itself.")
                .font(.caption)
                .foregroundStyle(Theme.softInk)
                .padding(.horizontal)
        }
        .padding(.top, 8)
    }
}

// MARK: - Step 7: Install

private struct InstallStep: View {
    @Environment(WidgetSetupModel.self) private var model
    var onDone: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label("Saved", systemImage: "checkmark.circle")
                    .font(.title3.weight(.semibold))
                if let config = model.savedConfig {
                    Text("Now add the \(config.size.displayName.lowercased()) RetroTV widget at **\(config.slot.label(for: config.size).lowercased())**:")
                }
                VStack(alignment: .leading, spacing: 10) {
                    step(1, "Touch and hold an empty area of the Home Screen until the icons jiggle.")
                    step(2, "Tap Edit (or +) in the top corner, then Add Widget.")
                    step(3, "Search for RetroTV and pick the \(model.size.displayName) size.")
                    step(4, "Tap Add Widget, then drag it into the spot you chose. Tap Done.")
                }
                Text("iOS doesn't let apps place widgets or see where they are, so this part is up to you. If the edges show, open RetroTV, go to Widget Setup and recalibrate.")
                    .font(.footnote)
                    .foregroundStyle(Theme.softInk)
                if !model.store.isSharedWithWidget {
                    Label("This build can't reach the App Group container, so the widget will show a plain background. Check the signing and App Group setup.", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                }
                Button("Done", action: onDone)
                    .buttonStyle(.borderedProminent)
                    .frame(maxWidth: .infinity)
                    .accessibilityIdentifier("setup.done")
            }
            .padding()
        }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n).").font(.body.weight(.bold).monospacedDigit())
            Text(text)
        }
    }
}
