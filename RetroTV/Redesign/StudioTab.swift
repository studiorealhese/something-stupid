import PhotosUI
import SwiftUI

/// Customize the device: hardware, screen colours, stickers, display style,
/// background and type. Every change saves at once, per device, and the
/// preview above always shows the result.
struct StudioTab: View {
    enum Section: String, CaseIterable, Identifiable {
        case device, colors, stickers, display, background, type
        var id: String { rawValue }
        var title: String {
            switch self {
            case .device: return "Device"
            case .colors: return "Colors"
            case .stickers: return "Stickers"
            case .display: return "Display"
            case .background: return "Background"
            case .type: return "Type"
            }
        }
    }

    enum PreviewSize: String, CaseIterable { case device, small, medium }

    @Environment(AppModel.self) private var app
    @State private var section: Section = .device
    @State private var previewSize: PreviewSize = .device
    @State private var selectedSticker: UUID?
    @State private var showBlend = false

    private var customization: CustomizationModel { app.customization }

    var body: some View {
        VStack(spacing: 0) {
            Y2KTitle(title: "Studio", kicker: customization.currentSkin.name)
                .padding(.horizontal, 20).padding(.top, 8)

            preview
                .id(showBlend) // reload the wallpaper piece after setup
                .frame(height: 250)
                .padding(.horizontal, 20)
                .padding(.vertical, 8)

            HStack(spacing: 8) {
                ForEach(PreviewSize.allCases, id: \.self) { size in
                    Y2KChoice(selected: previewSize == size, action: { previewSize = size }) {
                        Text(size == .device ? "Edit" : size.rawValue)
                    }
                    .accessibilityIdentifier("studio.preview.\(size.rawValue)")
                }
                if previewSize != .device {
                    Button("Blend") { showBlend = true }
                        .buttonStyle(.y2kChip)
                        .accessibilityIdentifier("studio.blend")
                }
            }
            .padding(.bottom, 10)

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Section.allCases) { s in
                    Y2KChoice(selected: section == s, action: { section = s }) {
                        Text(s.title).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("studio.section.\(s.rawValue)")
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 8)

            Rectangle().fill(Y2K.ink).frame(height: Y2K.line)

            ScrollView {
                editor
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .sheet(isPresented: $showBlend) {
            NavigationStack {
                BlendSetupView()
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { Button("Done") { showBlend = false }.accessibilityIdentifier("blend.done") } }
            }
        }
    }

    // MARK: Preview

    @ViewBuilder
    private var preview: some View {
        switch previewSize {
        case .device:
            StickerEditorCanvas(selected: $selectedSticker, editable: section == .stickers)
        case .small:
            WidgetMock(family: .small)
        case .medium:
            WidgetMock(family: .medium)
        }
    }

    // MARK: Editors

    @ViewBuilder
    private var editor: some View {
        switch section {
        case .device: DevicePicker()
        case .colors: PalettePicker()
        case .stickers: StickerPicker(selected: $selectedSticker)
        case .display: StylePicker()
        case .background: BackdropPicker()
        case .type: FontPicker()
        }
    }
}

// MARK: - Widget mock

/// The device as it will sit in a small or medium Home Screen widget.
struct WidgetMock: View {
    enum Family { case small, medium }
    var family: Family
    /// Seamless wallpaper piece; nil uses the one saved for this size, if any.
    var wallpaper: CGImage?
    var usesSavedWallpaper = true
    @Environment(AppModel.self) private var app

    private var background: CGImage? {
        if let wallpaper { return wallpaper }
        guard usesSavedWallpaper else { return nil }
        return SharedWidgetStore.live().blendImage(family == .small ? .small : .medium, maxPixelSize: 700)
    }

    var body: some View {
        let skin = app.customization.currentSkin
        let side: CGFloat = 158
        let wall = background
        ZStack {
            if let wall {
                Image(decorative: wall, scale: 1).resizable().scaledToFill()
            } else {
                RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Y2K.paper)
                RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(Y2K.ink.opacity(0.25), lineWidth: 1)
            }
            if family == .medium && skin.family == .square {
                HStack(spacing: 12) {
                    MyDeviceView()
                    let content = app.screenContent()
                    VStack(alignment: .leading, spacing: 3) {
                        Text(content.title).font(.system(size: 16, weight: .heavy, design: .rounded)).lineLimit(2)
                        Text(content.subtitle).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(Y2K.soft).lineLimit(1)
                    }
                    .foregroundStyle(wall == nil ? Y2K.ink : .white)
                    .padding(wall == nil ? 0 : 8)
                    .background { if wall != nil { RoundedRectangle(cornerRadius: 12).fill(.black.opacity(0.38)) } }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.trailing, 14)
            } else {
                MyDeviceView().padding(skin.family == .wide && family == .small ? 6 : 0)
            }
        }
        .frame(width: family == .small ? side : side * 2.13, height: side)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("studio.widgetMock")
    }
}

// MARK: - Sticker canvas

/// The device with stickers you can drag, pinch, rotate, delete and restack.
struct StickerEditorCanvas: View {
    @Binding var selected: UUID?
    var editable: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        let customization = app.customization
        let skin = customization.currentSkin
        ZStack {
            MyDeviceView(showsStickers: false)
            GeometryReader { geo in
                ForEach(customization.currentLook.stickers.sorted { $0.z < $1.z }) { sticker in
                    EditableSticker(sticker: sticker, canvas: geo.size, isSelected: editable && selected == sticker.id,
                                    editable: editable) { updated in
                        customization.updatePlacedSticker(updated)
                    } onSelect: {
                        selected = sticker.id
                    }
                }
            }
        }
        .aspectRatio(skin.family.aspect, contentMode: .fit)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { selected = nil }
    }
}

private struct EditableSticker: View {
    let sticker: PlacedSticker
    let canvas: CGSize
    let isSelected: Bool
    let editable: Bool
    let onChange: (PlacedSticker) -> Void
    let onSelect: () -> Void

    @GestureState private var drag: CGSize = .zero
    @GestureState private var scale: CGFloat = 1
    @GestureState private var turn: Angle = .zero

    var body: some View {
        let width = sticker.size * canvas.width * scale
        CatalogStickerImage(stickerID: sticker.stickerID)
            .frame(width: width, height: width)
            .overlay {
                if isSelected {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6).stroke(Color.white, lineWidth: 4)
                        RoundedRectangle(cornerRadius: 6).stroke(Color.black, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    }
                    .padding(-6)
                    .allowsHitTesting(false)
                }
            }
            .rotationEffect(.degrees(sticker.rotation) + turn)
            .position(x: sticker.x * canvas.width + drag.width, y: sticker.y * canvas.height + drag.height)
            .gesture(gestures, including: editable ? .all : .none)
            .onTapGesture { if editable { onSelect() } }
            .accessibilityElement()
            .accessibilityLabel("Sticker \(StickerCatalog.displayName(sticker.stickerID))")
            .accessibilityIdentifier("studio.sticker")
    }

    private var gestures: some Gesture {
        let move = DragGesture(minimumDistance: 2)
            .updating($drag) { value, state, _ in state = value.translation }
            .onEnded { value in
                var s = sticker
                s.x += value.translation.width / max(canvas.width, 1)
                s.y += value.translation.height / max(canvas.height, 1)
                onChange(s)
                onSelect()
            }
        let pinch = MagnifyGesture()
            .updating($scale) { value, state, _ in state = value.magnification }
            .onEnded { value in
                var s = sticker
                s.size *= value.magnification
                onChange(s)
            }
        let rotate = RotateGesture()
            .updating($turn) { value, state, _ in state = value.rotation }
            .onEnded { value in
                var s = sticker
                s.rotation += value.rotation.degrees
                onChange(s)
            }
        return move.simultaneously(with: pinch.simultaneously(with: rotate))
    }
}

// MARK: - Pickers

private struct DevicePicker: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let customization = app.customization
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 12)], spacing: 12) {
            ForEach(DeviceSkin.ordered) { skin in
                Button {
                    customization.skin = skin.id
                } label: {
                    VStack(spacing: 6) {
                        Image(skin.frameAsset).resizable().scaledToFit().frame(height: 70)
                        Text(skin.name).font(Y2K.label(10)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Y2K.paper))
                    .overlay(RoundedRectangle(cornerRadius: 14)
                        .stroke(Y2K.ink, lineWidth: customization.skin == skin.id ? 3 : 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(skin.name)
                .accessibilityAddTraits(customization.skin == skin.id ? .isSelected : [])
                .accessibilityIdentifier("studio.device.\(skin.id.rawValue)")
            }
        }
    }
}

private struct PalettePicker: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let customization = app.customization
        VStack(alignment: .leading, spacing: 12) {
            Text("SCREEN COLOR").font(Y2K.label(11)).foregroundStyle(Y2K.soft)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 72), spacing: 12)], spacing: 12) {
                ForEach(ScreenPalette.allCases) { palette in
                    Button {
                        customization.currentLook.palette = palette
                    } label: {
                        VStack(spacing: 6) {
                            RoundedRectangle(cornerRadius: 10).fill(palette.background)
                                .overlay(Text("Aa").font(.system(size: 18, weight: .black, design: .rounded)).foregroundStyle(palette.ink))
                                .overlay(RoundedRectangle(cornerRadius: 10)
                                    .stroke(Y2K.ink, lineWidth: customization.currentLook.palette == palette ? 3 : 1))
                                .frame(height: 52)
                            Text(palette.displayName).font(Y2K.label(10))
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(palette.displayName)
                    .accessibilityAddTraits(customization.currentLook.palette == palette ? .isSelected : [])
                }
            }
            Text("Device shells keep their original colours.")
                .font(Y2K.body(13)).foregroundStyle(Y2K.soft)
        }
    }
}

private struct StylePicker: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let customization = app.customization
        VStack(alignment: .leading, spacing: 12) {
            Text("WHAT THE SCREEN SHOWS").font(Y2K.label(11)).foregroundStyle(Y2K.soft)
            FlowChoices(items: ScreenStyle.allCases, selected: customization.currentLook.style,
                        title: \.displayName) { customization.currentLook.style = $0 }
            if customization.currentLook.style == .photo && customization.currentLook.photoFileName == nil {
                Text("Pick a photo under Background.").font(Y2K.body(13)).foregroundStyle(Y2K.soft)
            }
            if customization.currentLook.style == .lyrics {
                Text("LYRIC MOTION").font(Y2K.label(11)).foregroundStyle(Y2K.soft).padding(.top, 6)
                FlowChoices(items: LyricMotion.allCases, selected: customization.currentLook.lyricMotion,
                            title: \.displayName) { customization.currentLook.lyricMotion = $0 }
                Text("LYRIC SIZE").font(Y2K.label(11)).foregroundStyle(Y2K.soft).padding(.top, 6)
                FlowChoices(items: LyricSize.allCases, selected: customization.currentLook.lyricSize,
                            title: \.displayName) { customization.currentLook.lyricSize = $0 }
                Text("Lyric colours follow Colors, the font follows Type. Lyrics show for demo songs now; for Spotify songs they need a licensed lyrics partner and Spotify's permission, so they say so instead of showing nothing.")
                    .font(Y2K.body(13)).foregroundStyle(Y2K.soft)
            }
        }
    }
}

private struct FontPicker: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let customization = app.customization
        VStack(alignment: .leading, spacing: 10) {
            ForEach(ScreenFont.allCases) { font in
                Button {
                    customization.currentLook.font = font
                } label: {
                    HStack {
                        Text("Something Stupid").font(font.font(size: 20))
                        Spacer()
                        Text(font.displayName).font(Y2K.label(10)).foregroundStyle(Y2K.soft)
                        if customization.currentLook.font == font { Image(systemName: "checkmark").font(.system(size: 14, weight: .heavy)) }
                    }
                    .padding(.horizontal, 14).frame(minHeight: 52)
                    .overlay(RoundedRectangle(cornerRadius: 12)
                        .stroke(Y2K.ink, lineWidth: customization.currentLook.font == font ? 2.5 : 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(customization.currentLook.font == font ? .isSelected : [])
            }
        }
    }
}

private struct BackdropPicker: View {
    @Environment(AppModel.self) private var app
    @State private var pick: PhotosPickerItem?
    @State private var error: String?

    var body: some View {
        let customization = app.customization
        VStack(alignment: .leading, spacing: 12) {
            Text("SCREEN BACKGROUND").font(Y2K.label(11)).foregroundStyle(Y2K.soft)
            FlowChoices(items: ScreenBackdrop.allCases.filter { $0 != .photo }, selected: customization.currentLook.backdrop,
                        title: \.displayName) { customization.currentLook.backdrop = $0 }
            PhotosPicker(selection: $pick, matching: .images) {
                Label(customization.currentLook.photoFileName == nil ? "Use a photo" : "Change photo", systemImage: "photo")
            }
            .buttonStyle(.y2kOutline)
            .accessibilityIdentifier("studio.photo")
            if customization.currentLook.photoFileName != nil {
                Button("Remove photo") {
                    customization.currentLook.photoFileName = nil
                    if customization.currentLook.backdrop == .photo { customization.currentLook.backdrop = .none }
                }
                .buttonStyle(.y2kChip)
            }
            if let error { Text(error).font(Y2K.body(13)) }
        }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                do {
                    guard let data = try await item.loadTransferable(type: Data.self) else { return }
                    let media = try MediaLibrary().importPhoto(data: data)
                    customization.currentLook.photoFileName = media.fileName
                    customization.currentLook.backdrop = .photo
                    error = nil
                } catch {
                    self.error = (error as? LocalizedError)?.errorDescription ?? "That photo couldn't be used."
                }
                pick = nil
            }
        }
    }
}

private struct StickerPicker: View {
    @Binding var selected: UUID?
    @Environment(AppModel.self) private var app

    var body: some View {
        let customization = app.customization
        let look = customization.currentLook
        VStack(alignment: .leading, spacing: 14) {
            if let id = selected, look.stickers.contains(where: { $0.id == id }) {
                HStack(spacing: 8) {
                    Button("Back") { customization.restackPlacedSticker(id, by: -1) }.buttonStyle(.y2kChip)
                    Button("Front") { customization.restackPlacedSticker(id, by: 1) }.buttonStyle(.y2kChip)
                    Spacer()
                    Button("Remove") {
                        customization.removePlacedSticker(id)
                        selected = nil
                    }
                    .buttonStyle(Y2KButtonStyle(filled: true, compact: true))
                    .accessibilityIdentifier("studio.sticker.remove")
                }
                Text("Drag to move · pinch to resize · twist to rotate").font(Y2K.body(13)).foregroundStyle(Y2K.soft)
            } else {
                Text(look.stickers.isEmpty ? "Tap a sticker to put it on your device."
                     : "Tap a sticker on the device to edit it. \(look.stickers.count)/\(DeviceLook.maxStickers)")
                    .font(Y2K.body(13)).foregroundStyle(Y2K.soft)
            }

            let gifted = app.drops.giftedStickers
            if !gifted.isEmpty {
                Text("FROM FRIENDS").font(Y2K.label(11)).foregroundStyle(Y2K.soft)
                grid(Array(NSOrderedSet(array: gifted.map(\.stickerID))) as? [String] ?? [])
            }
            Text("CUTE COMIC").font(Y2K.label(11)).foregroundStyle(Y2K.soft)
            grid(StickerCatalog.cuteComic)
            Text("RETRO").font(Y2K.label(11)).foregroundStyle(Y2K.soft)
            grid(StickerCatalog.retro)
        }
    }

    private func grid(_ ids: [String]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 64), spacing: 10)], spacing: 10) {
            ForEach(ids, id: \.self) { id in
                Button {
                    if let added = app.customization.addPlacedSticker(id) { selected = added.id }
                } label: {
                    CatalogStickerImage(stickerID: id).frame(width: 56, height: 56).padding(4)
                }
                .buttonStyle(.plain)
                .disabled(app.customization.currentLook.stickers.count >= DeviceLook.maxStickers)
                .accessibilityLabel("Add \(StickerCatalog.displayName(id))")
                .accessibilityIdentifier("studio.addSticker.\(id)")
            }
        }
    }
}

/// Wrapping row of choice chips.
struct FlowChoices<Item: Hashable>: View {
    var items: [Item]
    var selected: Item
    var title: KeyPath<Item, String>
    var onSelect: (Item) -> Void

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { item in
                Y2KChoice(selected: item == selected, action: { onSelect(item) }) {
                    Text(item[keyPath: title]).frame(maxWidth: .infinity)
                }
            }
        }
    }
}
