import PhotosUI
import SwiftUI

/// A small live preview of the TV with the current customisation.
struct TVPreview: View {
    @Environment(AppModel.self) private var app
    var appearance: TVAppearance? = nil

    var body: some View {
        TVStageView(model: app.television, appearance: appearance ?? app.customization.appearance, reduceMotion: true,
                    screen: AnyView(LiveScreenView(reduceMotion: true).environment(app)))
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel("Preview of your television")
    }
}

// MARK: - Studio ("Decorate your TV")

struct StudioView: View {
    enum Tab: String, CaseIterable { case body = "Body", cabinet = "Drawers", screen = "Screen", patterns = "Patterns" }
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var tab: Tab = .body
    @State private var customColor: Color = .white

    var body: some View {
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    KitHeader(title: "Decorate your TV", subtitle: "Make it feel like yours.")
                    TVPreview().frame(height: 300)
                    KitPillPicker(options: Tab.allCases, selection: $tab) { $0.rawValue }
                    switch tab {
                    case .body: swatches(TVAppearance.bodyPresets, selected: app.customization.appearance.bodyColor) { app.customization.appearance.bodyColor = $0 }
                    case .cabinet: swatches(TVAppearance.bodyPresets, selected: app.customization.appearance.cabinetColor) { app.customization.appearance.cabinetColor = $0 }
                    case .screen: swatches(TVAppearance.screenPresets, selected: app.customization.appearance.screenColor) { app.customization.appearance.screenColor = $0 }
                    case .patterns: patterns
                    }
                    if tab != .patterns {
                        ColorPicker("Custom colour", selection: Binding(get: { currentColor.color }, set: { setColor(TVColor($0)) }), supportsOpacity: false)
                            .font(.system(.body, design: .rounded))
                    }
                    NavigationLink {
                        StickerCollectionView()
                    } label: {
                        KitRow(title: "Stickers", subtitle: "\(app.customization.appearance.decorations.count) on your TV")
                    }
                    Button("Reset to default") {
                        var fresh = TVAppearance.default
                        fresh.decorations = app.customization.appearance.decorations
                        app.customization.appearance = fresh
                    }
                    .buttonStyle(.kitSecondary)
                    KitNotice(text: "Basic colours and patterns are free. Premium decorations aren't for sale in this test version.")
                }
                .padding(20)
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
        }
        .kitSheet()
    }

    private var currentColor: TVColor {
        switch tab {
        case .body, .patterns: return app.customization.appearance.bodyColor
        case .cabinet: return app.customization.appearance.cabinetColor
        case .screen: return app.customization.appearance.screenColor
        }
    }

    private func setColor(_ color: TVColor) {
        switch tab {
        case .body, .patterns: app.customization.appearance.bodyColor = color
        case .cabinet: app.customization.appearance.cabinetColor = color
        case .screen: app.customization.appearance.screenColor = color
        }
    }

    private func swatches(_ colors: [TVColor], selected: TVColor, set: @escaping (TVColor) -> Void) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 48), spacing: 12)], spacing: 12) {
            ForEach(colors, id: \.self) { color in
                Button { set(color) } label: {
                    Circle().fill(color.color)
                        .frame(width: 44, height: 44)
                        .overlay(Circle().stroke(Theme.ink, lineWidth: color == selected ? 3 : 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Colour")
                .accessibilityAddTraits(color == selected ? .isSelected : [])
            }
        }
    }

    private var patterns: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 12)], spacing: 12) {
            patternButton(nil, name: "None")
            ForEach(TVPatternID.bodyPatterns) { pattern in patternButton(pattern, name: pattern.displayName) }
        }
    }

    private func patternButton(_ pattern: TVPatternID?, name: String) -> some View {
        let selected = app.customization.appearance.bodyPattern == pattern
        return Button { app.customization.appearance.bodyPattern = pattern } label: {
            VStack(spacing: 4) {
                Group {
                    if let pattern { PatternFill(pattern: pattern) } else { Color.white }
                }
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.ink, lineWidth: selected ? 3 : 1))
                Text(name).font(.system(.caption, design: .rounded))
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Background ("Background": Photos / Video / Patterns)

struct BackgroundEditorView: View {
    @Environment(AppModel.self) private var app
    @State private var photoPicks: [PhotosPickerItem] = []
    @State private var videoPick: PhotosPickerItem?
    @State private var isImporting = false
    @State private var error: String?
    @State private var cropping: MediaItem?

    private let library = MediaLibrary()

    var body: some View {
        Group {
            let bg = app.customization.screenBackground
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    KitHeader(title: "Background", subtitle: "Choose what plays behind your music.")
                    TVPreview().frame(height: 260)
                    KitPillPicker(options: ScreenBackground.Kind.allCases, selection: binding(\.kind)) { $0.displayName }
                        .accessibilityIdentifier("background.kind")
                    switch bg.kind {
                    case .plain:
                        Text("The screen uses your TV's screen colour.").font(.system(.footnote, design: .rounded)).foregroundStyle(Theme.softInk)
                    case .photos: photos(bg)
                    case .video: video(bg)
                    case .pattern: patterns(bg)
                    }
                    if isImporting { ProgressView("Importing…") }
                    if let error { KitNotice(text: error, tone: .error) }
                    if bg.kind != .plain {
                        slider("Brightness", value: binding(\.brightness), range: ScreenBackground.brightnessRange)
                        slider("Dim background", value: binding(\.dim), range: ScreenBackground.dimRange)
                        slider("Lyrics contrast", value: lyricsDim, range: 0...0.8)
                    }
                    KitNotice(text: "Photos and videos stay on this iPhone. They are never uploaded.")
                }
                .padding(20)
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
            .navigationDestination(item: $cropping) { item in
                CropEditorView(item: item) { updated in replace(updated) }
            }
            .onChange(of: photoPicks) { _, picks in
                guard !picks.isEmpty else { return }
                Task { await importPhotos(picks) }
            }
            .onChange(of: videoPick) { _, pick in
                guard let pick else { return }
                Task { await importVideo(pick) }
            }
        }
        .kitSheet()
    }

    private func binding<T>(_ keyPath: WritableKeyPath<ScreenBackground, T>) -> Binding<T> {
        Binding(get: { app.customization.screenBackground[keyPath: keyPath] },
                set: { var bg = app.customization.screenBackground; bg[keyPath: keyPath] = $0; app.customization.screenBackground = bg.sanitized() })
    }

    private var lyricsDim: Binding<Double> {
        Binding(get: { app.customization.lyricsStyle.backgroundDim },
                set: { app.customization.lyricsStyle.backgroundDim = min(max($0, 0), 0.8) })
    }

    private func slider(_ title: String, value: Binding<Double>, range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(.subheadline, design: .rounded).weight(.semibold))
            Slider(value: value, in: range).accessibilityLabel(title)
        }
    }

    @ViewBuilder
    private func photos(_ bg: ScreenBackground) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(bg.photos) { item in
                    mediaThumb(item)
                }
                PhotosPicker(selection: $photoPicks, maxSelectionCount: 6, matching: .images) {
                    addTile(label: "Add photos")
                }
                .accessibilityIdentifier("background.addPhotos")
            }
        }
        if bg.photos.count > 1 {
            VStack(alignment: .leading, spacing: 4) {
                Text("Change every \(Int(bg.slideshowInterval)) s").font(.system(.subheadline, design: .rounded).weight(.semibold))
                Slider(value: binding(\.slideshowInterval), in: 3...60, step: 1).accessibilityLabel("Slideshow interval")
            }
        }
    }

    @ViewBuilder
    private func video(_ bg: ScreenBackground) -> some View {
        HStack(spacing: 10) {
            if let video = bg.video { mediaThumb(video) }
            PhotosPicker(selection: $videoPick, matching: .videos) {
                addTile(label: bg.video == nil ? "Choose video" : "Replace")
            }
        }
        Text("Up to 60 seconds. Videos play silently on a loop in the app; the widget shows a still frame.")
            .font(.system(.footnote, design: .rounded)).foregroundStyle(Theme.softInk)
    }

    private func patterns(_ bg: ScreenBackground) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 12)], spacing: 12) {
            ForEach(TVPatternID.allCases) { pattern in
                Button {
                    var copy = app.customization.screenBackground
                    copy.pattern = pattern
                    app.customization.screenBackground = copy
                } label: {
                    VStack(spacing: 4) {
                        PatternFill(pattern: pattern)
                            .frame(width: 64, height: 50)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.ink, lineWidth: bg.pattern == pattern ? 3 : 1))
                        Text(pattern.displayName).font(.system(.caption, design: .rounded))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(bg.pattern == pattern ? .isSelected : [])
            }
        }
    }

    private func mediaThumb(_ item: MediaItem) -> some View {
        let image = MediaImageCache.shared.image(item.renderedFileName ?? item.posterFileName ?? item.fileName, maxPixel: 300)
        return Menu {
            Button("Crop") { cropping = item }
            Button("Remove", role: .destructive) { remove(item) }
        } label: {
            ZStack {
                if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } else { Theme.silver }
                if item.kind == .video { Image(systemName: "play.fill").foregroundStyle(.white).shadow(radius: 2) }
            }
            .frame(width: 96, height: 74)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.ink, lineWidth: 1.5))
        }
        .accessibilityLabel(item.kind == .video ? "Video" : "Photo")
        .accessibilityHint("Crop or remove")
    }

    private func addTile(label: String) -> some View {
        VStack(spacing: 4) {
            KitIcon(name: "plus", size: 20)
            Text(label).font(.system(.caption, design: .rounded))
        }
        .foregroundStyle(Theme.ink)
        .frame(width: 96, height: 74)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Theme.ink, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
    }

    private func importPhotos(_ picks: [PhotosPickerItem]) async {
        isImporting = true
        defer { isImporting = false; photoPicks = [] }
        var added: [MediaItem] = []
        for pick in picks {
            do {
                guard let data = try await pick.loadTransferable(type: Data.self) else { continue }
                added.append(try library.importPhoto(data: data))
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? "A photo couldn't be imported."
            }
        }
        guard !added.isEmpty else { return }
        var bg = app.customization.screenBackground
        bg.photos = Array((bg.photos + added).suffix(12))
        bg.kind = .photos
        app.customization.screenBackground = bg
        error = nil
    }

    private func importVideo(_ pick: PhotosPickerItem) async {
        isImporting = true
        defer { isImporting = false; videoPick = nil }
        do {
            guard let movie = try await pick.loadTransferable(type: PickedMovie.self) else { throw MediaError.unreadableVideo }
            let item = try await library.importVideo(from: movie.url)
            var bg = app.customization.screenBackground
            if let old = bg.video { library.delete(old) }
            bg.video = item
            bg.kind = .video
            app.customization.screenBackground = bg
            error = nil
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "The video couldn't be imported."
        }
    }

    private func replace(_ item: MediaItem) {
        var bg = app.customization.screenBackground
        if let i = bg.photos.firstIndex(where: { $0.id == item.id }) { bg.photos[i] = item }
        if bg.video?.id == item.id { bg.video = item }
        app.customization.screenBackground = bg
    }

    private func remove(_ item: MediaItem) {
        var bg = app.customization.screenBackground
        bg.photos.removeAll { $0.id == item.id }
        if bg.video?.id == item.id { bg.video = nil }
        app.customization.screenBackground = bg
        library.delete(item)
    }
}

/// "Crop memory": pan and pinch the photo inside a screen-shaped frame.
struct CropEditorView: View {
    @Environment(\.dismiss) private var dismiss
    let item: MediaItem
    var onSave: (MediaItem) -> Void
    @State private var image: CGImage?
    @State private var zoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var dragBase: CGSize?
    @State private var zoomBase: CGFloat?
    @State private var frameSize: CGSize = .zero
    @State private var error: String?

    private var imageSize: CGSize { CGSize(width: item.pixelWidth, height: item.pixelHeight) }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            KitHeader(title: "Crop memory", subtitle: "Drag and pinch to frame it.")
            GeometryReader { geo in
                let frame = CGSize(width: geo.size.width, height: geo.size.width / CropMath.screenAspect)
                let s = CropMath.baseScale(image: imageSize, frame: frame) * zoom
                ZStack {
                    if let image {
                        Image(decorative: image, scale: 1)
                            .resizable()
                            .frame(width: imageSize.width * s, height: imageSize.height * s)
                            .offset(offset)
                    } else {
                        ProgressView()
                    }
                }
                .frame(width: frame.width, height: frame.height)
                .clipShape(ScreenMaskShape.local(scale: frame.width / TVCanvasSpec.screenBounds.width))
                .overlay(ScreenMaskShape.local(scale: frame.width / TVCanvasSpec.screenBounds.width).stroke(Theme.ink, lineWidth: 3))
                .contentShape(Rectangle())
                .gesture(DragGesture().onChanged { value in
                    let base = dragBase ?? offset
                    if dragBase == nil { dragBase = base }
                    offset = CropMath.clampedOffset(CGSize(width: base.width + value.translation.width, height: base.height + value.translation.height),
                                                    image: imageSize, frame: frame, zoom: zoom)
                }.onEnded { _ in dragBase = nil })
                .simultaneousGesture(MagnifyGesture().onChanged { value in
                    let base = zoomBase ?? zoom
                    if zoomBase == nil { zoomBase = base }
                    zoom = min(max(base * value.magnification, 1), 5)
                    offset = CropMath.clampedOffset(offset, image: imageSize, frame: frame, zoom: zoom)
                }.onEnded { _ in zoomBase = nil })
                .onAppear {
                    frameSize = frame
                    let t = CropMath.transform(for: item.crop, image: imageSize, frame: frame)
                    zoom = t.zoom
                    offset = t.offset
                }
                .accessibilityLabel("Crop area")
                .accessibilityAdjustableAction { direction in
                    zoom = min(max(zoom * (direction == .increment ? 1.1 : 1 / 1.1), 1), 5)
                    offset = CropMath.clampedOffset(offset, image: imageSize, frame: frame, zoom: zoom)
                }
            }
            .aspectRatio(CropMath.screenAspect, contentMode: .fit)
            HStack {
                Text("Zoom").font(.system(.subheadline, design: .rounded))
                Slider(value: Binding(get: { zoom }, set: { zoom = $0; offset = CropMath.clampedOffset(offset, image: imageSize, frame: frameSize, zoom: $0) }), in: 1...5)
                    .accessibilityLabel("Zoom")
            }
            if let error { KitNotice(text: error, tone: .error) }
            Spacer()
            Button("Save crop") { save() }.buttonStyle(.kitPrimary)
            Button("Reset") {
                let t = CropMath.transform(for: CropMath.centered(image: imageSize, aspect: CropMath.screenAspect), image: imageSize, frame: frameSize)
                zoom = t.zoom; offset = t.offset
            }
            .buttonStyle(.kitSecondary)
        }
        .padding(20)
        .task {
            let name = item.kind == .video ? (item.posterFileName ?? item.fileName) : item.fileName
            image = MediaImageCache.shared.image(name, maxPixel: 1600)
        }
        .kitSheet()
    }

    private func save() {
        do {
            let crop = CropMath.crop(image: imageSize, frame: frameSize, zoom: zoom, offset: offset)
            onSave(try MediaLibrary().updateCrop(item, crop: crop))
            dismiss()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't save the crop."
        }
    }
}

// MARK: - Lyrics

struct LyricsStyleView: View {
    @Environment(AppModel.self) private var app
    @AppStorage(LRCLibProvider.enabledKey) private var lrclibEnabled = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                KitHeader(title: "Lyrics", subtitle: "Pick a style for the words on your screen.")
                TVPreview().frame(height: 260)
                ForEach(LyricsPreset.allCases) { preset in
                    Button {
                        var style = LyricsStyle.defaults(for: preset)
                        style.backgroundDim = max(style.backgroundDim, app.customization.lyricsStyle.backgroundDim)
                        app.customization.lyricsStyle = style
                        app.customization.displayMode = .lyrics
                    } label: {
                        HStack {
                            KitRow(title: preset.displayName, subtitle: nil, showsChevron: false)
                            if app.customization.lyricsStyle.preset == preset {
                                KitIcon(name: "check", size: 18)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(app.customization.lyricsStyle.preset == preset ? .isSelected : [])
                    Divider()
                }
                Text("Customise").font(.system(.headline, design: .rounded))
                labeled("Text size") { KitPillPicker(options: LyricsStyle.TextSize.allCases, selection: style(\.size)) { $0.displayName } }
                labeled("Position") { KitPillPicker(options: LyricsStyle.Position.allCases, selection: style(\.position)) { $0.displayName } }
                labeled("Alignment") { KitPillPicker(options: LyricsStyle.Alignment.allCases, selection: style(\.alignment)) { $0.displayName } }
                labeled("Colour") { KitPillPicker(options: LyricsStyle.ColorMode.allCases, selection: style(\.colorMode)) { $0.displayName } }
                if app.customization.lyricsStyle.colorMode == .custom {
                    ColorPicker("Text colour", selection: Binding(get: { app.customization.lyricsStyle.customColor.color },
                                                                  set: { app.customization.lyricsStyle.customColor = TVColor($0) }), supportsOpacity: false)
                }
                if app.customization.lyricsStyle.preset == .wordHighlight {
                    ColorPicker("Highlight colour", selection: Binding(get: { app.customization.lyricsStyle.highlightColor.color },
                                                                       set: { app.customization.lyricsStyle.highlightColor = TVColor($0) }), supportsOpacity: false)
                }
                labeled("Transition") { KitPillPicker(options: LyricsStyle.Transition.allCases, selection: style(\.transition)) { $0.displayName } }
                labeled("Contrast") {
                    Slider(value: style(\.backgroundDim), in: 0...0.8).accessibilityLabel("Contrast")
                }
                Toggle("Show next line", isOn: style(\.showNextLine))
                Toggle(isOn: $lrclibEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Lyrics for real songs (test)").font(.system(.body, design: .rounded).weight(.semibold))
                        Text("Looks up synced lyrics on LRCLIB, a free community database. Only the song title, artist and length are sent.")
                            .font(.system(.footnote, design: .rounded)).foregroundStyle(Theme.softInk)
                    }
                }
                KitNotice(text: "Spotify doesn't share its lyrics with other apps. This test version uses LRCLIB; a licensed lyrics provider is needed before a public release. Not every song has synced lyrics.")
            }
            .padding(20)
        }
        .navigationBarTitleDisplayMode(.inline)
        .kitSheet()
    }

    private func style<T>(_ keyPath: WritableKeyPath<LyricsStyle, T>) -> Binding<T> {
        Binding(get: { app.customization.lyricsStyle[keyPath: keyPath] },
                set: { app.customization.lyricsStyle[keyPath: keyPath] = $0 })
    }

    private func labeled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.system(.subheadline, design: .rounded).weight(.semibold))
            content()
        }
    }
}

// MARK: - Widget appearance

struct WidgetStyleView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var photoPick: PhotosPickerItem?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                KitHeader(title: "Widget", subtitle: "Choose how your TV sits on your Home Screen.")
                HStack(spacing: 12) {
                    ForEach(WidgetMode.allCases) { mode in
                        Button { app.customization.widgetMode = mode } label: {
                            VStack(spacing: 8) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 18).fill(mode == .floating ? AnyShapeStyle(Theme.silver.opacity(0.4)) : AnyShapeStyle(Theme.card))
                                    if mode == .classic { RoundedRectangle(cornerRadius: 14).stroke(Theme.ink, lineWidth: 1.5).padding(14) }
                                    Image("WidgetTVSmall").resizable().scaledToFit().padding(24)
                                }
                                .frame(height: 140)
                                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.ink, lineWidth: app.customization.widgetMode == mode ? 3 : 1))
                                Text(mode.displayName).font(.system(.headline, design: .rounded))
                                Text(mode == .floating ? "Blends into your wallpaper" : "A tidy square tile")
                                    .font(.system(.caption, design: .rounded)).foregroundStyle(Theme.softInk)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("widget.mode.\(mode.rawValue)")
                        .accessibilityAddTraits(app.customization.widgetMode == mode ? .isSelected : [])
                    }
                }
                if app.customization.widgetMode == .floating {
                    Button("Set up the floating effect") { router.present(.widgetSetup) }
                        .buttonStyle(.kitPrimary)
                    Text("Uses a screenshot of your Home Screen, processed on this iPhone only.")
                        .font(.system(.footnote, design: .rounded)).foregroundStyle(Theme.softInk)
                } else {
                    Text("Classic background").font(.system(.headline, design: .rounded))
                    KitPillPicker(options: ClassicBackground.Kind.allCases, selection: classic(\.kind)) { $0.displayName }
                    switch app.customization.classicBackground.kind {
                    case .color:
                        ColorPicker("Colour", selection: Binding(get: { app.customization.classicBackground.color.color },
                                                                 set: { app.customization.classicBackground.color = TVColor($0) }), supportsOpacity: false)
                    case .pattern:
                        KitPillPicker(options: TVPatternID.allCases, selection: classic(\.pattern)) { $0.displayName }
                    case .photo:
                        PhotosPicker(selection: $photoPick, matching: .images) {
                            Text(app.customization.classicBackground.photoFileName == nil ? "Choose photo" : "Replace photo")
                        }
                        .buttonStyle(.kitSecondary)
                    }
                }
                if let error { KitNotice(text: error, tone: .error) }
                KitNotice(text: "Each widget can also follow a fixed style: long-press it, choose Edit Widget, then pick Floating or Classic. Your customisation is kept when you switch.")
                KitNotice(text: "Widgets update when iOS allows it. Lyrics on the widget follow a schedule and can drift; the app always shows the exact line.")
            }
            .padding(20)
        }
        .onChange(of: photoPick) { _, pick in
            guard let pick else { return }
            Task {
                do {
                    guard let data = try await pick.loadTransferable(type: Data.self) else { return }
                    let name = try MediaLibrary().importClassicPhoto(data: data)
                    let old = app.customization.classicBackground.photoFileName
                    app.customization.classicBackground.photoFileName = name
                    if let old { SharedWidgetStore.live().removeMedia(old) }
                } catch {
                    self.error = (error as? LocalizedError)?.errorDescription
                }
                photoPick = nil
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .kitSheet()
    }

    private func classic<T>(_ keyPath: WritableKeyPath<ClassicBackground, T>) -> Binding<T> {
        Binding(get: { app.customization.classicBackground[keyPath: keyPath] },
                set: { app.customization.classicBackground[keyPath: keyPath] = $0 })
    }
}
