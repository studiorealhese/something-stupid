import CoreImage
import PhotosUI
import SwiftUI
import Vision

/// Bottom-left drawer: the sticker collection.
struct StickerCollectionView: View {
    enum Tab: String, CaseIterable { case mine = "Mine", free = "Free", premium = "Premium" }
    @Environment(AppModel.self) private var app
    @State private var tab: Tab = .mine
    @State private var placing: TVDecoration?
    @State private var makingSticker = false

    private let columns = [GridItem(.adaptive(minimum: 88), spacing: 16)]

    var body: some View {
        Group {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    KitHeader(title: "Stickers", subtitle: "Little decorations for your TV.")
                    KitPillPicker(options: Tab.allCases, selection: $tab) { $0.rawValue }
                    switch tab {
                    case .mine: mine
                    case .free: free
                    case .premium: premium
                    }
                    if !app.customization.appearance.decorations.isEmpty {
                        Button("Arrange stickers on my TV") { placing = app.customization.appearance.decorations.last }
                            .buttonStyle(.kitSecondary)
                    }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                Button("Make a sticker") { makingSticker = true }
                    .buttonStyle(.kitSecondary)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                    .background(Theme.paper)
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
            .navigationDestination(item: $placing) { decoration in
                PlaceStickerView(selectedID: decoration.id)
            }
            .sheet(isPresented: $makingSticker) { CustomStickerView() }
        }
        .kitSheet()
    }

    private var mine: some View {
        let items = app.social.allStickers
        return Group {
            if items.isEmpty {
                KitNotice(text: app.social.me == nil ? "Create your account to get the starter stickers." : "Your stickers appear here.")
            } else {
                LazyVGrid(columns: columns, spacing: 16) {
                    ForEach(items) { item in
                        Button { place(item) } label: {
                            VStack(spacing: 6) {
                                StickerImage(item: item).frame(width: 64, height: 64)
                                Text(caption(for: item)).font(.system(.caption2, design: .default)).foregroundStyle(Theme.softInk).lineLimit(1)
                            }
                            .frame(maxWidth: .infinity, minHeight: 96)
                            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
                            .overlay(alignment: .topTrailing) {
                                if isPlaced(item) {
                                    Image(systemName: "checkmark.circle.fill").padding(6).accessibilityLabel("On your TV")
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(item.definition?.name ?? "Custom sticker"), \(caption(for: item))")
                        .accessibilityHint("Places it on your TV")
                    }
                }
                .accessibilityIdentifier("stickers.grid")
            }
        }
    }

    private var free: some View {
        LazyVGrid(columns: columns, spacing: 16) {
            ForEach(StickerDefinition.catalog.filter { !$0.isPremium }) { def in
                VStack(spacing: 6) {
                    Image(def.assetName).resizable().interpolation(.high).scaledToFit().frame(width: 64, height: 64)
                    Text(def.name).font(.system(.caption2, design: .default)).foregroundStyle(Theme.softInk)
                }
                .frame(maxWidth: .infinity, minHeight: 96)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var premium: some View {
        KitNotice(text: "Premium decorations will live here later. Nothing is for sale in this test version, and basic TV customisation will always be free.")
    }

    private func caption(for item: InventoryItem) -> String {
        switch item.source {
        case .starter: return "Starter"
        case .gift: return "From \(item.receivedFrom?.displayName ?? "a friend")"
        case .custom: return "Made by you"
        }
    }

    private func isPlaced(_ item: InventoryItem) -> Bool {
        app.customization.appearance.decorations.contains { $0.itemID == item.id }
    }

    private func place(_ item: InventoryItem) {
        if let existing = app.customization.appearance.decorations.first(where: { $0.itemID == item.id }) {
            placing = existing
        } else {
            placing = app.customization.addSticker(item)
        }
    }
}

/// "Place sticker": drag, pinch and rotate on a preview of the TV.
struct PlaceStickerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State var selectedID: UUID
    @State private var dragStart: CGPoint?
    @State private var scaleStart: Double?
    @State private var rotationStart: Double?

    var body: some View {
        VStack(spacing: 14) {
            KitHeader(title: "Place sticker", subtitle: "Drag, pinch and rotate. Tap a sticker to select it.")
            GeometryReader { geo in
                let k = TVCanvasSpec.fitScale(in: geo.size)
                let decorations = app.customization.appearance.decorations
                ZStack(alignment: .topLeading) {
                    TVBodyBackView(appearance: app.customization.appearance, canvasScale: k)
                    TVBodyFrontView(appearance: app.customization.appearance, canvasScale: k, isPowerOn: true, knobDegrees: 0)
                    ForEach(decorations.sorted { $0.zIndex < $1.zIndex }) { item in
                        DecorationImage(decoration: item)
                            .frame(width: item.size.width * k, height: item.size.height * k)
                            .scaleEffect(item.scale)
                            .rotationEffect(.degrees(item.rotationDegrees))
                            .overlay {
                                if item.id == selectedID {
                                    RoundedRectangle(cornerRadius: 6)
                                        .stroke(Theme.ink, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                                        .frame(width: item.size.width * k * item.scale + 10, height: item.size.height * k * item.scale + 10)
                                        .rotationEffect(.degrees(item.rotationDegrees))
                                }
                            }
                            .position(x: item.center.x * k, y: item.center.y * k)
                            .onTapGesture { selectedID = item.id }
                            .accessibilityLabel("Sticker")
                            .accessibilityAddTraits(item.id == selectedID ? .isSelected : [])
                    }
                }
                .frame(width: TVCanvasSpec.canvasSize.width * k, height: TVCanvasSpec.canvasSize.height * k)
                .contentShape(Rectangle())
                .gesture(dragGesture(k: k).simultaneously(with: magnifyGesture).simultaneously(with: rotateGesture))
                .position(x: geo.size.width / 2, y: geo.size.height / 2)
            }
            .aspectRatio(TVCanvasSpec.canvasSize, contentMode: .fit)

            HStack(spacing: 8) {
                KitPill(title: "Rotate", isSelected: false) { modify { $0.rotationDegrees += 15 } }
                KitPill(title: "Bigger", isSelected: false) { modify { $0.scale *= 1.15 } }
                KitPill(title: "Smaller", isSelected: false) { modify { $0.scale /= 1.15 } }
            }
            HStack(spacing: 8) {
                KitPill(title: "To front", isSelected: false) { app.customization.bringToFront(selectedID) }
                KitPill(title: "To back", isSelected: false) { app.customization.sendToBack(selectedID) }
                KitPill(title: "Remove", isSelected: false) {
                    app.customization.remove(selectedID)
                    if let next = app.customization.appearance.decorations.last { selectedID = next.id } else { dismiss() }
                }
            }
            Button("Save placement") { dismiss() }
                .buttonStyle(.kitPrimary)
                .accessibilityIdentifier("place.save")
        }
        .padding(20)
        .navigationBarTitleDisplayMode(.inline)
        .kitSheet()
    }

    private var selected: TVDecoration? {
        app.customization.appearance.decorations.first { $0.id == selectedID }
    }

    private func modify(_ change: (inout TVDecoration) -> Void) {
        guard var item = selected else { return }
        change(&item)
        app.customization.update(item)
    }

    private func dragGesture(k: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                guard let item = selected, k > 0 else { return }
                let start = dragStart ?? item.center
                if dragStart == nil { dragStart = start }
                modify { $0.center = CGPoint(x: start.x + value.translation.width / k, y: start.y + value.translation.height / k) }
            }
            .onEnded { _ in dragStart = nil }
    }

    private var magnifyGesture: some Gesture {
        MagnifyGesture()
            .onChanged { value in
                guard let item = selected else { return }
                let start = scaleStart ?? item.scale
                if scaleStart == nil { scaleStart = start }
                modify { $0.scale = start * Double(value.magnification) }
            }
            .onEnded { _ in scaleStart = nil }
    }

    private var rotateGesture: some Gesture {
        RotateGesture()
            .onChanged { value in
                guard let item = selected else { return }
                let start = rotationStart ?? item.rotationDegrees
                if rotationStart == nil { rotationStart = start }
                modify { $0.rotationDegrees = start + value.rotation.degrees }
            }
            .onEnded { _ in rotationStart = nil }
    }
}

/// "Make a sticker": pick a photo; the subject is cut out on-device.
struct CustomStickerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var pick: PhotosPickerItem?
    @State private var result: CGImage?
    @State private var isWorking = false
    @State private var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            KitHeader(title: "Make a sticker", subtitle: "Use your own photo or drawing. It stays on this iPhone.")
            PhotosPicker(selection: $pick, matching: .images) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16).fill(Theme.silver.opacity(0.5))
                    RoundedRectangle(cornerRadius: 16).stroke(Theme.ink, lineWidth: 2)
                    if let result {
                        Image(decorative: result, scale: 1).resizable().scaledToFit().padding(20)
                    } else if isWorking {
                        ProgressView()
                    } else {
                        Text("Choose an image").font(.system(.headline, design: .default)).foregroundStyle(Theme.ink)
                    }
                }
                .frame(height: 280)
            }
            .accessibilityIdentifier("custom.pick")
            if let note { KitNotice(text: note) }
            Spacer()
            Button("Save sticker") { save() }
                .buttonStyle(.kitPrimary)
                .disabled(result == nil)
        }
        .padding(20)
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task { await load(item) }
        }
        .kitSheet()
    }

    private func load(_ item: PhotosPickerItem) async {
        isWorking = true
        defer { isWorking = false }
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = MediaLibrary.decode(data, maxPixel: 1200) else {
            note = "That image couldn't be opened."
            return
        }
        if let lifted = await StickerCutout.liftSubject(from: image) {
            result = lifted
            note = "The background was removed automatically."
        } else {
            result = StickerCutout.roundedSquare(image)
            note = "No clear subject found, so the whole picture becomes the sticker."
        }
    }

    private func save() {
        guard let result, let png = SharedWidgetStore.pngData(result) else { return }
        do {
            let item = try app.social.addCustomSticker(png: png)
            _ = app.customization.addSticker(item)
            dismiss()
        } catch {
            note = "The sticker couldn't be saved."
        }
    }
}

enum StickerCutout {
    /// Vision foreground mask (iOS 17), cropped to the subject.
    static func liftSubject(from image: CGImage) async -> CGImage? {
        await Task.detached(priority: .userInitiated) { () -> CGImage? in
            let request = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
                guard let observation = request.results?.first, !observation.allInstances.isEmpty else { return nil }
                let buffer = try observation.generateMaskedImage(ofInstances: observation.allInstances, from: handler, croppedToInstancesExtent: true)
                let ci = CIImage(cvPixelBuffer: buffer)
                return CIContext().createCGImage(ci, from: ci.extent)
            } catch {
                return nil
            }
        }.value
    }

    /// Fallback: the centred square with rounded corners.
    static func roundedSquare(_ image: CGImage) -> CGImage? {
        let side = min(image.width, image.height)
        let rect = CGRect(x: (image.width - side) / 2, y: (image.height - side) / 2, width: side, height: side)
        guard let square = image.cropping(to: rect) else { return nil }
        let out = min(side, 800)
        guard let ctx = CGContext(data: nil, width: out, height: out, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: out, height: out)
        ctx.addPath(CGPath(roundedRect: bounds, cornerWidth: CGFloat(out) * 0.12, cornerHeight: CGFloat(out) * 0.12, transform: nil))
        ctx.clip()
        ctx.interpolationQuality = .high
        ctx.draw(square, in: bounds)
        return ctx.makeImage()
    }
}

// MARK: - Gifts

/// Top-right drawer: gifts received, and sending one.
struct GiftsDrawerView: View {
    @Environment(AppModel.self) private var app
    @State private var sending = false
    @State private var makingMixtape = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    KitHeader(title: "Gifts", subtitle: "Little things from your people.")
                        .listRowBackground(Color.clear)
                }
                if !app.social.receivedMixtapes.filter({ !$0.isCD }).isEmpty {
                    Section("Mixtapes") {
                        ForEach(app.social.receivedMixtapes.filter { !$0.isCD }) { tape in
                            NavigationLink(value: tape) { MixtapeRow(mixtape: tape, incoming: true) }
                                .accessibilityIdentifier("gifts.mixtape.\(tape.sender.displayName)")
                        }
                    }
                }
                Section("Sticker gifts") {
                    if app.social.receivedGifts.isEmpty {
                        Text("No gifts yet.").foregroundStyle(Theme.softInk)
                    }
                    ForEach(app.social.receivedGifts) { gift in
                        NavigationLink(value: gift) {
                            HStack(spacing: 12) {
                                Image(gift.isOpened ? (StickerDefinition.find(gift.stickerID)?.assetName ?? "gift_box") : "gift_box")
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: 42, height: 42)
                                .accessibilityHidden(true)
                                KitRow(title: "From \(gift.sender.displayName)", subtitle: gift.isOpened ? "Unwrapped" : "Waiting to be unwrapped", showsChevron: false)
                            }
                        }
                    }
                }
                if !app.social.sentMixtapes.filter({ !$0.isCD }).isEmpty {
                    Section("Mixtapes you sent") {
                        ForEach(app.social.sentMixtapes.filter { !$0.isCD }) { tape in
                            NavigationLink(value: tape) { MixtapeRow(mixtape: tape, incoming: false) }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .navigationDestination(for: Gift.self) { gift in ReceivedGiftView(gift: gift) }
            .navigationDestination(for: Mixtape.self) { tape in MixtapeDetailView(mixtape: tape) }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    Button("Send a gift") { sending = true }
                        .buttonStyle(.kitSecondary)
                        .accessibilityIdentifier("gifts.send")
                    Button("Make a mixtape") { makingMixtape = true }
                        .buttonStyle(.kitPrimary)
                        .accessibilityIdentifier("gifts.makeMixtape")
                }
                .disabled(app.social.connections.isEmpty)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
            .sheet(isPresented: $sending) { SendGiftView() }
            .sheet(isPresented: $makingMixtape) { MixtapeComposerView(initialRecipientID: nil) }
            .refreshable { await app.social.refreshAll() }
        }
        .kitSheet()
    }
}

/// "A gift for you": unwrap, then put it on the TV or keep it.
struct ReceivedGiftView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let gift: Gift
    @State private var item: InventoryItem?
    @State private var error: String?
    @State private var placing: TVDecoration?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            KitHeader(title: "A gift for you", subtitle: "From \(gift.sender.displayName)")
            ZStack {
                RoundedRectangle(cornerRadius: 18).fill(Theme.card)
                RoundedRectangle(cornerRadius: 18).stroke(Theme.ink, lineWidth: 2)
                if let def = StickerDefinition.find(gift.stickerID), item != nil || gift.isOpened {
                    Image(def.assetName).resizable().interpolation(.high).scaledToFit().padding(50)
                        .transition(.scale.combined(with: .opacity))
                        .accessibilityLabel(def.name)
                } else {
                    Image(gift.wrapping == .envelope ? "envelope_closed" : "gift_box")
                        .resizable().interpolation(.high).scaledToFit().padding(50)
                        .accessibilityLabel("Wrapped gift")
                }
            }
            .frame(height: 280)
            if !gift.message.isEmpty {
                Text("“\(gift.message)”").font(.system(.body, design: .serif)).foregroundStyle(Theme.ink)
            }
            if let error { KitNotice(text: error, tone: .error) }
            Spacer()
            if item == nil && !gift.isOpened {
                Button("Unwrap gift") { Task { await unwrap() } }
                    .buttonStyle(.kitPrimary)
                    .accessibilityIdentifier("gift.unwrap")
                Button("Save for later") { dismiss() }
                    .buttonStyle(.kitSecondary)
            } else {
                Button("Put it on my TV") { Task { await putOnTV() } }
                    .buttonStyle(.kitPrimary)
                Button("Keep in my collection") { dismiss() }
                    .buttonStyle(.kitSecondary)
            }
        }
        .padding(20)
        .navigationDestination(item: $placing) { decoration in PlaceStickerView(selectedID: decoration.id) }
        .kitSheet()
    }

    private func unwrap() async {
        do {
            let opened = try await app.social.open(gift)
            withAnimation(reduceMotion ? nil : .spring(response: 0.5, dampingFraction: 0.7)) { item = opened }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't unwrap it. Try again."
        }
    }

    private func putOnTV() async {
        var owned = item
        if owned == nil { owned = try? await app.social.open(gift) }
        guard let owned else { return }
        if let existing = app.customization.appearance.decorations.first(where: { $0.itemID == owned.id }) {
            placing = existing
        } else {
            placing = app.customization.addSticker(owned)
        }
    }
}

/// "Send a gift": sticker, recipient, wrapping and a message.
struct SendGiftView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var stickerID = ""
    @State private var recipientID = ""
    @State private var wrapping: GiftWrapping = .box
    @State private var message = ""
    @State private var isSending = false
    @State private var error: String?
    @State private var sent = false
    /// One key per gift being composed: retries never send twice.
    @State private var idempotencyKey = UUID().uuidString

    var body: some View {
        NavigationStack {
            let friends = app.social.connections.map(\.friend)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    KitHeader(title: "Send a gift", subtitle: "Choose a little moment.")
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(app.social.giftableStickers) { def in
                                Button { stickerID = def.id } label: {
                                    Image(def.assetName).resizable().interpolation(.high).scaledToFit()
                                        .frame(width: 60, height: 60)
                                        .padding(10)
                                        .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
                                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.ink, lineWidth: stickerID == def.id ? 3 : 1))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(def.name)
                                .accessibilityAddTraits(stickerID == def.id ? .isSelected : [])
                            }
                        }
                    }
                    Picker("To", selection: $recipientID) {
                        ForEach(friends) { friend in Text(friend.isDemo ? "\(friend.displayName) (demo)" : friend.displayName).tag(friend.id) }
                    }
                    .pickerStyle(.menu)
                    Text("Wrapping").font(.system(.subheadline, design: .default).weight(.semibold))
                    KitPillPicker(options: GiftWrapping.allCases, selection: $wrapping) { $0.displayName }
                    TextField("Message (optional)", text: $message, axis: .vertical)
                        .lineLimit(2...4)
                        .padding(12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.silver, lineWidth: 1))
                    KitNotice(text: "Free stickers are copied: you keep yours too.")
                    if let error { KitNotice(text: error, tone: .error) }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await send() }
                } label: {
                    if isSending { ProgressView().tint(Theme.paper) } else { Text(sent ? "Sent ✓" : "Send gift") }
                }
                .buttonStyle(.kitPrimary)
                .disabled(stickerID.isEmpty || recipientID.isEmpty || isSending || sent)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .background(Theme.paper)
                .accessibilityIdentifier("gift.sendButton")
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
            .onAppear {
                if recipientID.isEmpty { recipientID = friends.first?.id ?? "" }
                if stickerID.isEmpty { stickerID = app.social.giftableStickers.first?.id ?? "" }
            }
        }
        .kitSheet()
    }

    private func send() async {
        isSending = true
        defer { isSending = false }
        do {
            _ = try await app.social.sendGift(stickerID: stickerID, to: recipientID, message: message, wrapping: wrapping, idempotencyKey: idempotencyKey)
            sent = true
            try? await Task.sleep(nanoseconds: 700_000_000)
            dismiss()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "The gift wasn't sent. Try again."
        }
    }
}

/// The glossy TV's single drawer: CDs and gifts, letters and stickers, one
/// tap apart. Nothing in it is announced before it is opened.
struct SurpriseDrawerView: View {
    enum Compartment: String, CaseIterable, Identifiable {
        case cds = "CDs", gifts = "Gifts", letters = "Letters", stickers = "Stickers"
        var id: String { rawValue }
    }

    @State private var compartment: Compartment = .cds

    var body: some View {
        VStack(spacing: 0) {
            Picker("Drawer", selection: $compartment) {
                ForEach(Compartment.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 4)
            .accessibilityIdentifier("drawer.compartment")
            switch compartment {
            case .cds:
                NavigationStack {
                    CDShelfView()
                        .navigationTitle("My CDs")
                        .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
                }
            case .gifts: GiftsDrawerView()
            case .letters: LettersDrawerView()
            case .stickers: NavigationStack { StickerCollectionView() }
            }
        }
        .kitSheet()
    }
}
