import PhotosUI
import SwiftUI

/// Make a Drop: any mix of a message, a song / songs or a playlist, and
/// stickers to give. Packaging is decided by the recipient's device.
struct DropComposerView: View {
    var initialRecipientID: String?
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    @State private var recipientID: String?
    @State private var message = ""
    @State private var tracks: [MixtapeTrack] = []
    @State private var playlistLink = ""
    @State private var stickers: [String] = []
    @State private var palette: ScreenPalette = .night
    @State private var font: ScreenFont = .rounded
    @State private var query = ""
    @State private var results: [TrackInfo] = []
    @State private var searching = false
    @State private var searchError: String?
    @State private var sending = false
    @State private var error: String?
    @State private var sent = false
    @State private var idempotencyKey = UUID().uuidString
    @State private var photoPicks: [PhotosPickerItem] = []
    /// Picked photos (original data), in order.
    @State private var photos: [PickedPhoto] = []
    /// Already uploaded, so a retried send doesn't upload twice.
    @State private var uploaded: [UUID: String] = [:]
    @State private var progress: String?

    struct PickedPhoto: Identifiable {
        let id = UUID()
        let data: Data
        let preview: UIImage
    }

    private static let maxScreenMessage = 300

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if sent { sentView } else { form }
                }
                .padding(20)
            }
            .y2kScreen()
            .navigationTitle(sent ? "" : "New Drop")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sent ? "Done" : "Cancel") { dismiss() }.accessibilityIdentifier("composer.cancel")
                }
            }
        }
        .onAppear { if recipientID == nil { recipientID = initialRecipientID ?? app.social.connections.first?.id } }
    }

    // MARK: Form

    @ViewBuilder
    private var form: some View {
        section("TO") {
            if app.social.connections.isEmpty {
                Text("Add a friend first (Friends tab).").font(Y2K.body(14)).foregroundStyle(Y2K.soft)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(app.social.connections) { c in
                            Y2KChoice(selected: recipientID == c.id, action: { recipientID = c.id }) {
                                Text(c.friend.displayName)
                            }
                            .accessibilityIdentifier("composer.recipient")
                        }
                    }
                }
            }
        }

        section("MESSAGE") {
            TextField("Say something…", text: $message, axis: .vertical)
                .font(font.font(size: 18, weight: .semibold))
                .lineLimit(3...8)
                .padding(14)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Y2K.ink, lineWidth: Y2K.line))
                .accessibilityIdentifier("composer.message")
                .onChange(of: message) { _, v in if v.count > Self.maxScreenMessage { message = String(v.prefix(Self.maxScreenMessage)) } }
            HStack {
                Spacer()
                Text("\(message.count)/\(Self.maxScreenMessage)").font(Y2K.label(10)).foregroundStyle(Y2K.soft)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ScreenFont.allCases) { f in
                        Y2KChoice(selected: font == f, action: { font = f }) { Text(f.displayName) }
                    }
                    Rectangle().fill(Y2K.ink.opacity(0.3)).frame(width: 1, height: 26)
                    ForEach(ScreenPalette.allCases) { p in
                        Button { palette = p } label: {
                            Circle().fill(p.background).frame(width: 30, height: 30)
                                .overlay(Circle().stroke(Y2K.ink, lineWidth: palette == p ? 3 : 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Screen color \(p.displayName)")
                    }
                }
            }
        }

        section("MUSIC") { musicPicker }

        section("STICKERS TO GIVE · \(stickers.count)/\(MixtapeDesign.maxGiftStickers)") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 8)], spacing: 8) {
                ForEach(StickerCatalog.all, id: \.self) { id in
                    let on = stickers.contains(id)
                    Button {
                        if on { stickers.removeAll { $0 == id } }
                        else if stickers.count < MixtapeDesign.maxGiftStickers { stickers.append(id) }
                    } label: {
                        CatalogStickerImage(stickerID: id).frame(width: 48, height: 48).padding(4)
                            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Y2K.ink, lineWidth: on ? 2.5 : 0))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(StickerCatalog.displayName(id))\(on ? ", selected" : "")")
                }
            }
        }

        section("PHOTOS · \(photos.count)/\(MixtapeDesign.maxPhotos)") {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(photos) { photo in
                        Image(uiImage: photo.preview).resizable().scaledToFill()
                            .frame(width: 84, height: 84).clipShape(RoundedRectangle(cornerRadius: 12))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Y2K.ink, lineWidth: 1))
                            .overlay(alignment: .topTrailing) {
                                Button {
                                    photos.removeAll { $0.id == photo.id }
                                } label: {
                                    Image(systemName: "xmark.circle.fill").font(.system(size: 20)).symbolRenderingMode(.palette)
                                        .foregroundStyle(Y2K.paper, Y2K.ink)
                                }
                                .buttonStyle(.plain).padding(3)
                                .accessibilityLabel("Remove photo")
                            }
                    }
                    if photos.count < MixtapeDesign.maxPhotos {
                        PhotosPicker(selection: $photoPicks, maxSelectionCount: MixtapeDesign.maxPhotos - photos.count,
                                     matching: .images) {
                            Image(systemName: "plus").font(.system(size: 22, weight: .bold))
                                .frame(width: 84, height: 84)
                                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Y2K.ink, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])))
                        }
                        .accessibilityLabel("Add photos")
                        .accessibilityIdentifier("composer.photos")
                    }
                }
            }
            Text("Only you and your friend can see Drop photos.").font(Y2K.body(12)).foregroundStyle(Y2K.soft)
        }
        .onChange(of: photoPicks) { _, picks in
            guard !picks.isEmpty else { return }
            Task {
                for item in picks where photos.count < MixtapeDesign.maxPhotos {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        let preview = image.preparingThumbnail(of: CGSize(width: 240, height: 240)) ?? image
                        photos.append(PickedPhoto(data: data, preview: preview))
                    }
                }
                photoPicks = []
            }
        }

        if let progress { Text(progress).font(Y2K.label(11)).foregroundStyle(Y2K.soft) }

        if let error { Text(error).font(Y2K.body(14)).accessibilityIdentifier("composer.error") }

        Button {
            Task { await send() }
        } label: {
            if sending { ProgressView().tint(Y2K.paper) } else { Text("Send Drop") }
        }
        .buttonStyle(.y2k)
        .disabled(!canSend || sending)
        .accessibilityIdentifier("composer.send")
    }

    @ViewBuilder
    private var musicPicker: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !tracks.isEmpty {
                ForEach(tracks) { track in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(track.title).font(Y2K.body(15).weight(.bold)).lineLimit(1)
                            Text(track.artist).font(Y2K.body(12)).foregroundStyle(Y2K.soft).lineLimit(1)
                        }
                        Spacer()
                        Button { tracks.removeAll { $0.id == track.id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.plain).accessibilityLabel("Remove \(track.title)")
                    }
                }
            }
            if playlistLink.isEmpty {
                HStack {
                    TextField(app.music.isSpotifyConnected ? "Search Spotify" : "Search demo songs", text: $query)
                        .textInputAutocapitalization(.never)
                        .submitLabel(.search)
                        .onSubmit { Task { await search() } }
                        .accessibilityIdentifier("composer.search")
                    if searching { ProgressView() }
                }
                .padding(12)
                .overlay(Capsule().stroke(Y2K.ink, lineWidth: Y2K.line))
                if let searchError { Text(searchError).font(Y2K.body(13)).foregroundStyle(Y2K.soft) }
                ForEach(results.prefix(8), id: \.id) { track in
                    Button {
                        if !tracks.contains(where: { $0.id == track.id }), tracks.count < MixtapeRules.maxTracks {
                            tracks.append(MixtapeTrack(track))
                        }
                    } label: {
                        HStack {
                            VStack(alignment: .leading) {
                                Text(track.title).font(Y2K.body(14).weight(.semibold)).lineLimit(1)
                                Text(track.artist).font(Y2K.body(12)).foregroundStyle(Y2K.soft).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: "plus")
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("composer.result")
                }
            }
            if tracks.isEmpty {
                TextField("…or paste a Spotify playlist link", text: $playlistLink)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .font(Y2K.body(14))
                    .padding(12)
                    .overlay(Capsule().stroke(Y2K.ink.opacity(0.5), lineWidth: 1))
                    .accessibilityIdentifier("composer.playlist")
            }
        }
    }

    private var sentView: some View {
        VStack(spacing: 16) {
            Image("drop_digital_envelope").resizable().scaledToFit().frame(height: 140).accessibilityHidden(true)
            Text("Drop sent.").font(Y2K.display(30))
            Text("It'll be a surprise: they find it when they check.")
                .font(Y2K.body(15)).foregroundStyle(Y2K.soft).multilineTextAlignment(.center)
            Button("Done") { dismiss() }.buttonStyle(.y2k).accessibilityIdentifier("composer.done")
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 60)
        .accessibilityElement(children: .contain)
            .accessibilityIdentifier("composer.sent")
    }

    private func section<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(Y2K.label(11)).foregroundStyle(Y2K.soft)
            content()
        }
    }

    // MARK: Logic

    private var canSend: Bool {
        recipientID != nil && (!message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !tracks.isEmpty
                               || !playlistLink.trimmingCharacters(in: .whitespaces).isEmpty || !stickers.isEmpty || !photos.isEmpty)
    }

    private func search() async {
        let text = query.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return }
        searchError = nil
        guard app.music.isSpotifyConnected else {
            let q = text.lowercased()
            results = DemoCatalog.tracks.filter { $0.title.lowercased().contains(q) || $0.artist.lowercased().contains(q) }
            if results.isEmpty { results = DemoCatalog.tracks }
            searchError = "Connect Spotify to send real songs. These demo songs won't play."
            return
        }
        searching = true
        defer { searching = false }
        do {
            results = try await app.music.searchTracks(text)
            if results.isEmpty { searchError = "No songs found." }
        } catch {
            searchError = "Search didn't work. Try again in a moment."
        }
    }

    private func send() async {
        guard let recipientID else { return }
        error = nil
        sending = true
        defer { sending = false }
        var draft = MixtapeDraft()
        let me = app.social.me?.displayName ?? "a friend"
        draft.title = String("A Drop from \(me)".prefix(MixtapeRules.maxTitle))
        draft.tracks = tracks
        draft.design.letter = message
        draft.design.playlistURL = playlistLink.isEmpty ? nil : playlistLink
        draft.design.giftStickers = stickers
        draft.design.dropPalette = palette
        draft.design.dropFont = font
        draft.design.dropVersion = 1
        defer { progress = nil }
        do {
            // Check everything else first, so a bad playlist link doesn't
            // upload photos for nothing.
            draft.design.photoPaths = photos.map { _ in "pending" }
            _ = try MixtapeRules.validate(draft)
            var paths: [String] = []
            for (index, photo) in photos.enumerated() {
                if let done = uploaded[photo.id] { paths.append(done); continue }
                progress = "UPLOADING PHOTO \(index + 1) OF \(photos.count)…"
                let path = try await app.social.uploadDropPhoto(photo.data)
                uploaded[photo.id] = path
                paths.append(path)
            }
            progress = "SENDING…"
            draft.design.photoPaths = paths
            let clean = try MixtapeRules.validate(draft)
            _ = try await app.social.sendMixtape(clean, to: recipientID, idempotencyKey: idempotencyKey)
            sent = true
        } catch let e as SocialError {
            error = e.errorDescription ?? "Couldn't send it. Try again."
        } catch {
            self.error = "Couldn't send it. Check your connection and try again."
        }
    }
}
