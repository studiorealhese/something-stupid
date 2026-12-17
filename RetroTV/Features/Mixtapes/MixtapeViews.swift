import AuthenticationServices
import SwiftUI

// MARK: - Artwork

/// A cassette, or a CD half out of its sleeve, drawn natively so any colour
/// works. Black and white by default, in the kit's thick ink outline.
struct MixtapeArtwork: View {
    var design: MixtapeDesign
    var title: String

    static let aspect: CGFloat = 1.6

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            ZStack(alignment: .topLeading) {
                switch design.format {
                case .cassette: cassette(w: w, h: h)
                case .cd: cd(w: w, h: h)
                }
                stickers(w: w, h: h)
            }
        }
        .aspectRatio(Self.aspect, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(design.format.displayName) mixtape: \(title)")
    }

    private var ink: Color { Color(white: TVCanvasSpec.inkGray) }
    /// Outline colour that still shows on a very dark case.
    private var edge: Color { design.shellColor.luminance < 0.12 ? Color(white: 0.55) : ink }
    private var labelInk: Color { design.labelColor.isDark ? .white : ink }

    @ViewBuilder
    private func cassette(w: CGFloat, h: CGFloat) -> some View {
        let line = max(w * 0.014, 1.5)
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: w * 0.05).fill(design.shellColor.color)
            RoundedRectangle(cornerRadius: w * 0.05).stroke(edge, lineWidth: line)
            // Label.
            RoundedRectangle(cornerRadius: w * 0.025).fill(design.labelColor.color)
                .frame(width: w * 0.84, height: h * 0.58).offset(x: w * 0.08, y: h * 0.08)
            RoundedRectangle(cornerRadius: w * 0.025).stroke(ink, lineWidth: line * 0.8)
                .frame(width: w * 0.84, height: h * 0.58).offset(x: w * 0.08, y: h * 0.08)
            Text(title.isEmpty ? "Untitled" : title)
                .font(.system(size: w * 0.06, weight: .bold, design: .serif).italic())
                .foregroundStyle(labelInk)
                .lineLimit(1).minimumScaleFactor(0.5)
                .frame(width: w * 0.72, alignment: .leading)
                .offset(x: w * 0.14, y: h * 0.12)
            Rectangle().fill(labelInk.opacity(0.35)).frame(width: w * 0.72, height: max(line * 0.4, 1)).offset(x: w * 0.14, y: h * 0.25)
            // Window with the two reels.
            RoundedRectangle(cornerRadius: w * 0.03).fill(Color(white: 0.16))
                .frame(width: w * 0.5, height: h * 0.24).offset(x: w * 0.25, y: h * 0.32)
            reel(size: w * 0.13).offset(x: w * 0.305, y: h * 0.336)
            reel(size: w * 0.13).offset(x: w * 0.565, y: h * 0.336)
            // Bottom tab.
            Path { p in
                p.move(to: CGPoint(x: w * 0.2, y: h * 0.985))
                p.addLine(to: CGPoint(x: w * 0.26, y: h * 0.76))
                p.addLine(to: CGPoint(x: w * 0.74, y: h * 0.76))
                p.addLine(to: CGPoint(x: w * 0.8, y: h * 0.985))
            }
            .stroke(edge, style: StrokeStyle(lineWidth: line, lineJoin: .round))
            ForEach([0.36, 0.64], id: \.self) { x in
                Circle().stroke(edge, lineWidth: line * 0.8).frame(width: w * 0.04, height: w * 0.04)
                    .offset(x: w * CGFloat(x) - w * 0.02, y: h * 0.84)
            }
        }
        .frame(width: w, height: h)
    }

    private func reel(size: CGFloat) -> some View {
        ZStack {
            Circle().fill(Color.white)
            Circle().stroke(ink, lineWidth: max(size * 0.08, 1))
            ForEach(0..<6) { i in
                Rectangle().fill(ink).frame(width: size * 0.1, height: size * 0.22)
                    .offset(y: -size * 0.2)
                    .rotationEffect(.degrees(Double(i) * 60))
            }
            Circle().fill(ink).frame(width: size * 0.16, height: size * 0.16)
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private func cd(w: CGFloat, h: CGFloat) -> some View {
        let line = max(w * 0.014, 1.5)
        let side = h
        ZStack(alignment: .topLeading) {
            // The disc, peeking out to the right of its sleeve.
            ZStack {
                Circle().fill(design.shellColor.color)
                Circle().stroke(edge, lineWidth: line)
                Circle().stroke(edge.opacity(0.35), lineWidth: max(line * 0.4, 1)).padding(side * 0.08)
                Circle().stroke(edge.opacity(0.35), lineWidth: max(line * 0.4, 1)).padding(side * 0.16)
                Circle().fill(design.labelColor.color).frame(width: side * 0.34, height: side * 0.34)
                Circle().stroke(ink, lineWidth: line * 0.7).frame(width: side * 0.34, height: side * 0.34)
                Circle().fill(Color.white).frame(width: side * 0.1, height: side * 0.1)
                Circle().stroke(ink, lineWidth: line * 0.7).frame(width: side * 0.1, height: side * 0.1)
            }
            .frame(width: side * 0.92, height: side * 0.92)
            .offset(x: w - side * 0.95, y: side * 0.04)
            // Sleeve.
            ZStack {
                RoundedRectangle(cornerRadius: side * 0.04).fill(design.labelColor.color)
                RoundedRectangle(cornerRadius: side * 0.04).stroke(ink, lineWidth: line)
                VStack(alignment: .leading, spacing: side * 0.04) {
                    Text("MIXTAPE")
                        .font(.system(size: side * 0.07, weight: .bold, design: .monospaced))
                        .tracking(side * 0.012)
                        .opacity(0.6)
                    Text(title.isEmpty ? "Untitled" : title)
                        .font(.system(size: side * 0.12, weight: .bold, design: .serif).italic())
                        .lineLimit(3).minimumScaleFactor(0.5)
                    Spacer(minLength: 0)
                    Rectangle().frame(height: max(line * 0.5, 1)).opacity(0.35)
                }
                .foregroundStyle(labelInk)
                .padding(side * 0.1)
            }
            .frame(width: side * 0.98, height: side * 0.98)
            .offset(x: w * 0.02, y: side * 0.01)
        }
        .frame(width: w, height: h)
    }

    /// Up to three stickers stuck at fixed, slightly crooked spots.
    private func stickers(w: CGFloat, h: CGFloat) -> some View {
        let spots: [(x: CGFloat, y: CGFloat, angle: Double)] = [(0.86, 0.2, -12), (0.12, 0.78, 10), (0.52, 0.9, -5)]
        return ForEach(Array(design.stickerIDs.prefix(MixtapeDesign.maxStickers).enumerated()), id: \.offset) { index, id in
            if let def = StickerDefinition.find(id) {
                Image(def.assetName)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: h * 0.3, height: h * 0.3)
                    .rotationEffect(.degrees(spots[index].angle))
                    .position(x: w * spots[index].x, y: h * spots[index].y)
            }
        }
    }
}

// MARK: - Compose

/// "Make a mixtape": case, colours, stickers, title, dedication and songs.
struct MixtapeComposerView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    var initialRecipientID: String?
    @State private var draft = MixtapeDraft()
    @State private var recipientID = ""
    @State private var picking = false
    @State private var isSending = false
    @State private var error: String?
    @State private var sent = false
    /// One key per mixtape being composed: a retried send never sends twice.
    @State private var idempotencyKey = UUID().uuidString

    var body: some View {
        NavigationStack {
            let friends = app.social.connections.map(\.friend)
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    KitHeader(title: "Make a mixtape", subtitle: "A little playlist, wrapped up for \(name(of: recipientID, in: friends)).")
                    MixtapeArtwork(design: draft.design, title: draft.title)
                        .frame(maxWidth: 320)
                        .frame(maxWidth: .infinity)
                        .accessibilityIdentifier("mixtape.preview")
                    if friends.isEmpty {
                        KitNotice(text: "Invite a friend first; mixtapes go to people you're connected with.")
                    } else {
                        Picker("To", selection: $recipientID) {
                            ForEach(friends) { friend in
                                Text(friend.isDemo ? "\(friend.displayName) (demo)" : friend.displayName).tag(friend.id)
                            }
                        }
                        .pickerStyle(.menu)
                        .accessibilityIdentifier("mixtape.recipient")
                    }
                    group("Case") {
                        KitPillPicker(options: MixtapeFormat.allCases, selection: $draft.design.format) { $0.displayName }
                    }
                    group("Title") {
                        TextField("Songs for slow mornings", text: $draft.title)
                            .font(.system(.title3, design: .serif).italic())
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.ink, lineWidth: 1.5))
                            .accessibilityIdentifier("mixtape.title")
                        counter(draft.title.count, MixtapeRules.maxTitle)
                    }
                    group("Colours") {
                        colorRow(draft.design.format == .cd ? "Disc" : "Case", selection: $draft.design.shellColor)
                        colorRow(draft.design.format == .cd ? "Sleeve" : "Label", selection: $draft.design.labelColor)
                    }
                    group("Stickers · up to \(MixtapeDesign.maxStickers)") { stickerPicker }
                    group("Dedication") {
                        NotePaperView(paper: .lined) {
                            TextEditor(text: $draft.dedication)
                                .font(.system(size: 18, design: .serif))
                                .foregroundStyle(Color(white: TVCanvasSpec.inkGray))
                                .scrollContentBackground(.hidden)
                                .frame(minHeight: 120)
                                .accessibilityLabel("Dedication")
                                .accessibilityIdentifier("mixtape.dedication")
                        }
                        counter(draft.dedication.count, MixtapeRules.maxDedication)
                    }
                    group("Songs · \(draft.tracks.count)") { songList }
                    KitNotice(text: "Songs play in Spotify, not in this app. \(name(of: recipientID, in: friends)) can open your mixtape as a playlist in their own Spotify.")
                    if let error { KitNotice(text: error, tone: .error) }
                }
                .padding(20)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task { await send() }
                } label: {
                    if isSending { ProgressView().tint(Theme.paper) } else { Text(sent ? "Sent ✓" : "Wrap it up & send") }
                }
                .buttonStyle(.kitPrimary)
                .disabled(!canSend)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .background(Theme.paper)
                .accessibilityIdentifier("mixtape.send")
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
            .sheet(isPresented: $picking) { MixtapeSongPicker(tracks: $draft.tracks).environment(app) }
            .onAppear {
                if recipientID.isEmpty {
                    recipientID = initialRecipientID.flatMap { id in friends.first { $0.id == id }?.id } ?? friends.first?.id ?? ""
                }
            }
        }
        .kitSheet()
    }

    private var canSend: Bool {
        !recipientID.isEmpty && !isSending && !sent && (try? MixtapeRules.validate(draft)) != nil
    }

    private func name(of id: String, in friends: [Profile]) -> String {
        friends.first { $0.id == id }?.displayName ?? "a friend"
    }

    private func group<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(.headline, design: .rounded))
            content()
        }
    }

    private func counter(_ count: Int, _ max: Int) -> some View {
        Text("\(count)/\(max)")
            .font(.system(.caption, design: .monospaced))
            .foregroundStyle(count > max ? .red : Theme.softInk)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func colorRow(_ title: String, selection: Binding<TVColor>) -> some View {
        HStack(spacing: 8) {
            Text(title).font(.system(.subheadline, design: .rounded)).frame(width: 54, alignment: .leading)
            ForEach(MixtapeDesign.colorPresets, id: \.self) { color in
                Button { selection.wrappedValue = color } label: {
                    Circle().fill(color.color)
                        .overlay(Circle().stroke(Theme.ink, lineWidth: selection.wrappedValue == color ? 3.5 : 1.5))
                        .frame(width: 30, height: 30)
                        .frame(width: 36, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Colour")
                .accessibilityAddTraits(selection.wrappedValue == color ? .isSelected : [])
            }
            ColorPicker("Custom colour", selection: Binding(get: { selection.wrappedValue.color },
                                                            set: { selection.wrappedValue = TVColor($0) }),
                        supportsOpacity: false)
                .labelsHidden()
        }
    }

    private var stickerPicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(StickerDefinition.catalog.filter { !$0.isPremium }) { def in
                    let selected = draft.design.stickerIDs.contains(def.id)
                    Button {
                        if selected {
                            draft.design.stickerIDs.removeAll { $0 == def.id }
                        } else if draft.design.stickerIDs.count < MixtapeDesign.maxStickers {
                            draft.design.stickerIDs.append(def.id)
                        }
                    } label: {
                        Image(def.assetName).resizable().interpolation(.high).scaledToFit()
                            .frame(width: 44, height: 44)
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.card))
                            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.ink, lineWidth: selected ? 3 : 1))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(def.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("mixtape.sticker.\(def.id)")
                }
            }
            .padding(2)
        }
    }

    @ViewBuilder
    private var songList: some View {
        if draft.tracks.isEmpty {
            Text("No songs yet.").font(.system(.subheadline, design: .rounded)).foregroundStyle(Theme.softInk)
        }
        ForEach(Array(draft.tracks.enumerated()), id: \.element.id) { index, track in
            HStack(spacing: 10) {
                Text(String(format: "%02d", index + 1)).font(.system(.subheadline, design: .monospaced)).foregroundStyle(Theme.softInk)
                MixtapeTrackLabel(track: track)
                Spacer()
                if index > 0 {
                    Button { draft.tracks.swapAt(index, index - 1) } label: {
                        Image(systemName: "arrow.up").frame(width: 36, height: 44)
                    }
                    .accessibilityLabel("Move up")
                }
                Button { draft.tracks.removeAll { $0.id == track.id } } label: {
                    Image(systemName: "xmark").frame(width: 36, height: 44)
                }
                .accessibilityLabel("Remove \(track.title)")
            }
            .foregroundStyle(Theme.ink)
        }
        Button(draft.tracks.isEmpty ? "Add songs" : "Add more songs") { picking = true }
            .buttonStyle(.kitSecondary)
            .disabled(draft.tracks.count >= MixtapeRules.maxTracks)
            .accessibilityIdentifier("mixtape.addSongs")
    }

    private func send() async {
        isSending = true
        defer { isSending = false }
        do {
            _ = try await app.social.sendMixtape(draft, to: recipientID, idempotencyKey: idempotencyKey)
            sent = true
            error = nil
            try? await Task.sleep(nanoseconds: 800_000_000)
            dismiss()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "The mixtape wasn't sent. Try again."
        }
    }
}

struct MixtapeTrackLabel: View {
    var track: MixtapeTrack

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(track.title).font(.system(.body, design: .rounded).weight(.semibold)).lineLimit(1)
            Text(track.isDemo ? "\(track.artist) · demo" : track.artist)
                .font(.system(.footnote, design: .rounded)).foregroundStyle(Theme.softInk).lineLimit(1)
        }
    }
}

/// "Add songs": Spotify search (10 results a page), the song playing now, or
/// the demo songs when Spotify isn't connected.
struct MixtapeSongPicker: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Binding var tracks: [MixtapeTrack]
    @State private var query = ""
    @State private var results: [TrackInfo] = []
    @State private var isSearching = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    KitHeader(title: "Add songs", subtitle: "\(tracks.count) of \(MixtapeRules.maxTracks) on your mixtape")
                        .listRowBackground(Color.clear)
                }
                if let now = app.music.snapshot?.track {
                    Section("Playing now") { row(now) }
                }
                if app.music.isSpotifyConnected {
                    Section {
                        if isSearching { ProgressView() }
                        ForEach(results, id: \.id) { row($0) }
                        if !isSearching && results.isEmpty {
                            Text(query.isEmpty ? "Search for songs or artists." : "No songs found.").foregroundStyle(Theme.softInk)
                        }
                    } header: {
                        Text("Search Spotify")
                    } footer: {
                        if let message { Text(message) }
                    }
                } else {
                    Section {
                        ForEach(DemoCatalog.tracks.filter { matches($0) }, id: \.id) { row($0) }
                    } header: {
                        Text("Demo songs")
                    } footer: {
                        Text("Connect Spotify (Settings → Spotify) to add real songs. Demo songs aren't on Spotify.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .searchable(text: $query, prompt: "Songs or artists")
            .task(id: query) { await search() }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("mixtape.pickerDone") } }
        }
        .kitSheet()
    }

    private func matches(_ track: TrackInfo) -> Bool {
        query.isEmpty || track.title.localizedCaseInsensitiveContains(query) || track.artist.localizedCaseInsensitiveContains(query)
    }

    private func row(_ track: TrackInfo) -> some View {
        let added = tracks.contains { $0.id == track.id }
        return Button {
            if added {
                tracks.removeAll { $0.id == track.id }
            } else if tracks.count < MixtapeRules.maxTracks {
                tracks.append(MixtapeTrack(track))
            }
        } label: {
            HStack {
                MixtapeTrackLabel(track: MixtapeTrack(track))
                Spacer()
                Image(systemName: added ? "checkmark.circle.fill" : "plus.circle")
                    .font(.system(size: 22))
                    .frame(width: 44, height: 44)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Theme.ink)
        .accessibilityLabel("\(track.title) by \(track.artist)")
        .accessibilityAddTraits(added ? .isSelected : [])
        .accessibilityIdentifier("mixtape.song.\(track.id)")
    }

    private func search() async {
        guard app.music.isSpotifyConnected else { return }
        let text = query
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else { results = []; return }
        // Wait for typing to pause: fewer requests, kinder to the rate limit.
        try? await Task.sleep(nanoseconds: 450_000_000)
        guard !Task.isCancelled, text == query else { return }
        isSearching = true
        defer { isSearching = false }
        do {
            let found = try await app.music.searchTracks(text)
            if text == query { results = found; message = nil }
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? "Search didn't work. Try again."
        }
    }
}

// MARK: - Receive

/// A received (or sent) mixtape: unwrap it, read the dedication, open it in Spotify.
struct MixtapeDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.webAuthenticationSession) private var webAuth
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let mixtape: Mixtape
    @State private var current: Mixtape?
    @State private var isWorking = false
    @State private var error: String?

    private var tape: Mixtape { current ?? mixtape }
    private var isMine: Bool { tape.sender.id == app.social.me?.id }
    private var unwrapped: Bool { isMine || tape.isOpened }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                KitHeader(title: unwrapped ? tape.title : "A mixtape for you",
                          subtitle: isMine ? "To \(tape.recipient.displayName) · \(tape.isOpened ? "opened" : "delivered")"
                                           : "From \(tape.sender.displayName)")
                if unwrapped {
                    MixtapeArtwork(design: tape.design, title: tape.title)
                        .frame(maxWidth: 340)
                        .frame(maxWidth: .infinity)
                        .transition(.scale(scale: 0.8).combined(with: .opacity))
                        .accessibilityIdentifier("mixtape.artwork")
                    if !tape.dedication.isEmpty {
                        NotePaperView(paper: .lined) {
                            Text(tape.dedication)
                                .font(.system(size: 18, design: .serif))
                                .foregroundStyle(Color(white: TVCanvasSpec.inkGray))
                                .frame(maxWidth: .infinity, alignment: .topLeading)
                        }
                        .accessibilityIdentifier("mixtape.dedicationText")
                    }
                    openSection
                    trackList
                } else {
                    Button { Task { await unwrap() } } label: {
                        VStack(spacing: 12) {
                            Image("gift_box").resizable().interpolation(.high).scaledToFit().frame(maxWidth: 200)
                            Text("Tap to unwrap").font(.system(.subheadline, design: .rounded)).foregroundStyle(Theme.softInk)
                        }
                        .frame(maxWidth: .infinity, minHeight: 280)
                    }
                    .buttonStyle(.plain)
                    .disabled(isWorking)
                    .accessibilityLabel("Wrapped mixtape from \(tape.sender.displayName). Unwrap")
                    .accessibilityIdentifier("mixtape.unwrap")
                }
                if let error { KitNotice(text: error, tone: .error) }
            }
            .padding(20)
        }
        .kitSheet()
    }

    @ViewBuilder
    private var openSection: some View {
        let music = app.music
        if tape.spotifyTracks.isEmpty {
            KitNotice(text: "These are demo songs, so they aren't on Spotify. A real mixtape opens as a playlist in your Spotify.")
        } else if !music.isSpotifyConnected {
            Button("Connect Spotify to open it") { Task { await music.connect(using: webAuth) } }
                .buttonStyle(.kitPrimary)
        } else if !music.canCreatePlaylists {
            Button("Reconnect Spotify to allow playlists") {
                Task {
                    music.disconnect()
                    await music.connect(using: webAuth)
                }
            }
            .buttonStyle(.kitPrimary)
        } else {
            Button {
                Task { await openPlaylist() }
            } label: {
                if isWorking { ProgressView().tint(Theme.paper) } else { Text("Open in Spotify") }
            }
            .buttonStyle(.kitPrimary)
            .disabled(isWorking)
            .accessibilityIdentifier("mixtape.openSpotify")
            Text("Makes a private playlist called “\(tape.title)” in your Spotify the first time, then opens it. The music plays in Spotify.")
                .font(.system(.footnote, design: .rounded)).foregroundStyle(Theme.softInk)
        }
        if let first = tape.spotifyTracks.first?.openURL {
            Button("Just open the first song") { openURL(first) }
                .buttonStyle(.kitSecondary)
        }
    }

    private var trackList: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Side A · \(tape.tracks.count) song\(tape.tracks.count == 1 ? "" : "s") · \(Self.duration(tape.totalDurationMs))")
                .font(.system(.headline, design: .rounded))
                .padding(.bottom, 6)
            ForEach(Array(tape.tracks.enumerated()), id: \.element.id) { index, track in
                HStack(spacing: 10) {
                    Text(String(format: "%02d", index + 1)).font(.system(.subheadline, design: .monospaced)).foregroundStyle(Theme.softInk)
                    MixtapeTrackLabel(track: track)
                    Spacer()
                    Text(Self.duration(track.durationMs)).font(.system(.footnote, design: .monospaced)).foregroundStyle(Theme.softInk)
                    if let url = track.openURL {
                        Link(destination: url) {
                            Image(systemName: "arrow.up.right.square").frame(width: 40, height: 44)
                        }
                        .accessibilityLabel("Open \(track.title) in Spotify")
                    }
                }
                .frame(minHeight: 48)
                .foregroundStyle(Theme.ink)
                Divider()
            }
        }
    }

    static func duration(_ ms: Int) -> String {
        let seconds = max(ms, 0) / 1000
        return seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func unwrap() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let opened = try await app.social.open(tape)
            withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.7)) { current = opened }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't unwrap it. Try again."
        }
    }

    private func openPlaylist() async {
        isWorking = true
        defer { isWorking = false }
        do {
            let url = try await app.playlistURL(for: tape)
            error = nil
            openURL(url)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Spotify didn't make the playlist. Try again."
        }
    }
}

/// One mixtape in the gift drawer.
struct MixtapeRow: View {
    var mixtape: Mixtape
    var incoming: Bool

    var body: some View {
        HStack(spacing: 12) {
            Group {
                if incoming && !mixtape.isOpened {
                    Image("gift_box").resizable().interpolation(.high).scaledToFit()
                } else {
                    MixtapeArtwork(design: mixtape.design, title: mixtape.title)
                }
            }
            .frame(width: 58, height: 42)
            .accessibilityHidden(true)
            KitRow(title: incoming ? "Mixtape from \(mixtape.sender.displayName)" : "To \(mixtape.recipient.displayName)",
                   subtitle: incoming && !mixtape.isOpened ? "Waiting to be unwrapped" : "“\(mixtape.title)” · \(mixtape.tracks.count) songs",
                   showsChevron: false)
        }
    }
}
