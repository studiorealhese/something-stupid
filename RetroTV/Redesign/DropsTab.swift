import SwiftUI

/// Drops: check for a new one (a surprise: no counts anywhere), create one,
/// and the library of Drops already found or made.
struct DropsTab: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var flow: DropFlowRequest?
    @State private var composer: ComposerRequest?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Y2KTitle(title: "Drops", kicker: app.social.isDemoBackend ? "Demo mode" : nil)

                VStack(spacing: 12) {
                    Button {
                        flow = DropFlowRequest(mode: .check)
                    } label: {
                        Label("Check Drop", systemImage: "shippingbox")
                    }
                    .buttonStyle(.y2k)
                    .accessibilityIdentifier("drops.check")

                    Button {
                        composer = ComposerRequest(recipientID: nil)
                    } label: {
                        Label("Create Drop", systemImage: "plus")
                    }
                    .buttonStyle(.y2kOutline)
                    .accessibilityIdentifier("drops.create")
                }

                library
            }
            .padding(20)
        }
        .refreshable { try? await app.social.refreshDrops() }
        .onAppear(perform: handlePending)
        .onChange(of: router.pendingDropCheck) { _, _ in handlePending() }
        .onChange(of: router.dropRecipient) { _, _ in handlePending() }
        .fullScreenCover(item: $flow) { request in
            DropFlowView(mode: request.mode)
                .environment(app)
                .environment(router)
        }
        .sheet(item: $composer) { request in
            DropComposerView(initialRecipientID: request.recipientID)
                .environment(app)
                .environment(router)
        }
    }

    private func handlePending() {
        if router.pendingDropCheck {
            router.pendingDropCheck = false
            flow = DropFlowRequest(mode: .check)
        } else if let recipient = router.dropRecipient {
            router.dropRecipient = nil
            // Let a sheet that sent us here finish closing first.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(450))
                composer = ComposerRequest(recipientID: recipient)
            }
        }
    }

    @ViewBuilder
    private var library: some View {
        let saved = app.drops.saved(from: app.social)
        let sent = app.social.sentMixtapes.filter(\.design.isDrop)
        VStack(alignment: .leading, spacing: 10) {
            Text("SAVED DROPS").font(Y2K.label(11)).foregroundStyle(Y2K.soft).padding(.top, 8)
            if saved.isEmpty {
                Text("Drops you open stay here.").font(Y2K.body(14)).foregroundStyle(Y2K.soft)
            } else {
                Y2KPanel {
                    ForEach(Array(saved.enumerated()), id: \.element.id) { index, drop in
                        if index > 0 { Rectangle().fill(Y2K.ink.opacity(0.15)).frame(height: 1) }
                        Button {
                            flow = DropFlowRequest(mode: drop.isOpened ? .view(drop, asSender: false) : .open(drop))
                        } label: {
                            DropRow(drop: drop, name: "From \(drop.sender.displayName)", sealed: !drop.isOpened)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("drops.saved")
                    }
                }
            }

            if !sent.isEmpty {
                Text("MADE BY ME").font(Y2K.label(11)).foregroundStyle(Y2K.soft).padding(.top, 8)
                Y2KPanel {
                    ForEach(Array(sent.enumerated()), id: \.element.id) { index, drop in
                        if index > 0 { Rectangle().fill(Y2K.ink.opacity(0.15)).frame(height: 1) }
                        Button {
                            flow = DropFlowRequest(mode: .view(drop, asSender: true))
                        } label: {
                            DropRow(drop: drop, name: "To \(drop.recipient.displayName)", sealed: false)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("drops.sent")
                    }
                }
            }
        }
    }
}

struct DropFlowRequest: Identifiable {
    enum Mode {
        case check
        case open(Mixtape)
        case view(Mixtape, asSender: Bool)
    }
    let id = UUID()
    var mode: Mode
}

struct ComposerRequest: Identifiable {
    let id = UUID()
    var recipientID: String?
}

private struct DropRow: View {
    let drop: Mixtape
    let name: String
    let sealed: Bool
    @Environment(AppModel.self) private var app

    var body: some View {
        HStack(spacing: 12) {
            Image(app.customization.currentSkin.dropMedia)
                .resizable().scaledToFit().frame(width: 52, height: 52)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(Y2K.body(15).weight(.heavy)).lineLimit(1)
                Text(sealed ? "Not opened yet" : summary).font(Y2K.body(13)).foregroundStyle(Y2K.soft).lineLimit(1)
            }
            Spacer()
            Text(drop.createdAt, format: .dateTime.day().month(.abbreviated)).font(Y2K.label(10)).foregroundStyle(Y2K.soft)
        }
        .padding(12)
        .contentShape(Rectangle())
    }

    private var summary: String {
        var parts: [String] = []
        if drop.design.playlistOpenURL != nil { parts.append("Playlist") }
        else if drop.tracks.count == 1, let t = drop.tracks.first { parts.append(t.title) }
        else if drop.tracks.count > 1 { parts.append("\(drop.tracks.count) songs") }
        if !drop.dropMessage.isEmpty { parts.append("Message") }
        if !drop.design.photoPaths.isEmpty { parts.append("Photos") }
        if !drop.design.giftStickers.isEmpty { parts.append("Stickers") }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Check / open / view

/// The no-slot flow: check → reveal sender and object → "Play/Open this
/// Drop?" → device animation → contents on the device screen + viewer.
struct DropFlowView: View {
    enum Phase: Equatable {
        case checking
        case empty
        case failed(String)
        case found(Mixtape)
        case animating(Mixtape)
        case revealed(Mixtape, asSender: Bool)
    }

    let mode: DropFlowRequest.Mode
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: Phase = .checking
    @State private var music: MusicStatus = .idle
    @State private var newStickers: [String] = []
    @State private var openError: String?

    enum MusicStatus: Equatable {
        case idle, starting
        case playing(String)
        case handed
        case needsLink(URL, String?)
        case failed(String)
        case demo
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark").font(.system(size: 16, weight: .heavy))
                        .frame(width: 44, height: 44).overlay(Circle().stroke(Y2K.ink, lineWidth: Y2K.line))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("drop.close")
            }
            .padding(.horizontal, 20).padding(.top, 8)

            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .y2kScreen()
        .task { await start() }
    }

    @ViewBuilder
    private var content: some View {
        switch phase {
        case .checking:
            VStack(spacing: 16) {
                ProgressView().controlSize(.large)
                Text("Checking for a Drop…").font(Y2K.label(13))
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("drop.checking")
        case .empty:
            VStack(spacing: 14) {
                Image(app.customization.currentSkin.dropMedia).resizable().scaledToFit()
                    .frame(height: 120).opacity(0.25).accessibilityHidden(true)
                Text("Nothing new right now.").font(Y2K.display(24))
                Text("When a friend sends you a Drop, it'll be waiting here.")
                    .font(Y2K.body(15)).foregroundStyle(Y2K.soft).multilineTextAlignment(.center)
                Button("OK") { dismiss() }.buttonStyle(.y2kOutline).padding(.top, 8)
            }
            .padding(28)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("drop.empty")
        case .failed(let message):
            VStack(spacing: 14) {
                Text("Couldn't check").font(Y2K.display(24))
                Text(message).font(Y2K.body(15)).foregroundStyle(Y2K.soft).multilineTextAlignment(.center)
                Button("Retry") { Task { await check() } }.buttonStyle(.y2k).padding(.top, 8)
                    .accessibilityIdentifier("drop.retry")
            }
            .padding(28)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("drop.failed")
        case .found(let drop):
            foundView(drop)
        case .animating(let drop):
            DropBootView(skin: app.customization.currentSkin, reduceMotion: reduceMotion) {
                withAnimation(.easeInOut(duration: 0.2)) { phase = .revealed(drop, asSender: false) }
                Task { await afterReveal(drop) }
            }
            .padding(.horizontal, 20)
        case .revealed(let drop, let asSender):
            DropViewer(drop: drop, asSender: asSender, music: music, newStickers: newStickers,
                       play: { Task { await play(drop) } })
        }
    }

    private func foundView(_ drop: Mixtape) -> some View {
        let skin = app.customization.currentSkin
        return VStack(spacing: 18) {
            Spacer()
            Text("FROM \(drop.sender.displayName.uppercased())").font(Y2K.label(13)).tracking(1.5)
            Image(skin.dropMedia).resizable().scaledToFit()
                .frame(maxHeight: 220)
                .accessibilityLabel("A \(skin.dropObjectName)")
            Text(drop.hasMusic || drop.hasDemoMusicOnly ? "Play this Drop?" : "Open this Drop?")
                .font(Y2K.display(28))
            if let openError { Text(openError).font(Y2K.body(14)).multilineTextAlignment(.center) }
            Spacer()
            VStack(spacing: 10) {
                Button(drop.hasMusic ? "Play" : "Open") { Task { await open(drop) } }
                    .buttonStyle(.y2k)
                    .accessibilityIdentifier("drop.accept")
                Button("Not now") { dismiss() }
                    .buttonStyle(.y2kOutline)
                    .accessibilityIdentifier("drop.notNow")
            }
            .padding(.horizontal, 20).padding(.bottom, 16)
        }
        .padding(.horizontal, 20)
        .accessibilityElement(children: .contain)
            .accessibilityIdentifier("drop.found")
    }

    // MARK: Actions

    private func start() async {
        switch mode {
        case .check: await check()
        case .open(let drop): phase = .found(drop)
        case .view(let drop, let asSender): phase = .revealed(drop, asSender: asSender)
        }
    }

    private func check() async {
        phase = .checking
        let started = Date.now
        do {
            try await app.social.refreshDrops()
            // A short beat so the check feels like a check, not a flicker.
            let elapsed = Date.now.timeIntervalSince(started)
            if elapsed < 0.6 { try? await Task.sleep(for: .seconds(0.6 - elapsed)) }
            if let drop = app.drops.next(from: app.social) {
                app.drops.discover(drop.id)
                phase = .found(drop)
            } else {
                phase = .empty
            }
        } catch SocialError.notSignedIn {
            phase = .failed("Sign in again from Settings, then try once more.")
        } catch {
            phase = .failed("Check your connection and try again.")
        }
    }

    private func open(_ drop: Mixtape) async {
        openError = nil
        do {
            let opened = try await app.social.open(drop)
            newStickers = app.drops.grantStickers(from: opened)
            phase = .animating(opened)
        } catch {
            openError = "Couldn't open it. Check your connection and try again."
        }
    }

    /// The person said "Play" already: start the music without asking again.
    private func afterReveal(_ drop: Mixtape) async {
        if drop.hasMusic {
            await play(drop)
        } else if drop.hasDemoMusicOnly {
            music = .demo
        }
    }

    private func play(_ drop: Mixtape) async {
        music = .starting
        switch await app.playGift(drop) {
        case .playing(let device): music = .playing(device)
        case .handedToSpotify: music = .handed
        case .openLink(let url, let note): music = .needsLink(url, note)
        case .failed(let message): music = .failed(message)
        }
    }
}

// MARK: - Boot animation

/// 1–2 s, device-specific. Tap to skip. Reduce Motion: a 200 ms crossfade.
/// No flashing: brightness only ever ramps gently.
struct DropBootView: View {
    let skin: DeviceSkin
    let reduceMotion: Bool
    let onFinish: () -> Void
    @State private var start = Date.now
    @State private var finished = false

    var body: some View {
        let duration = reduceMotion ? 0.2 : Double(skin.dropAnimation.durationMs) / 1000
        TimelineView(.animation) { context in
            let t = min(max(context.date.timeIntervalSince(start) / duration, 0), 1)
            ZStack {
                SkinDeviceView(skin: skin) { index, size in
                    BootScreen(animation: skin.dropAnimation, t: reduceMotion ? 1 : t, size: size, secondary: index > 0)
                }
                if !reduceMotion { insertedObject(t: t) }
            }
            .opacity(reduceMotion ? t : 1)
            .onChange(of: t >= 1) { _, done in if done { finish() } }
        }
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .accessibilityElement()
        .accessibilityLabel("Opening the Drop")
        .accessibilityAddTraits(.allowsDirectInteraction)
        .accessibilityAction(named: "Skip") { finish() }
        .accessibilityIdentifier("drop.animation")
        .onAppear { start = .now }
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        onFinish()
    }

    /// The object slides into the device during the first 45 %, then fades.
    @ViewBuilder
    private func insertedObject(t: Double) -> some View {
        let p = min(t / 0.45, 1)
        let eased = 1 - pow(1 - p, 3)
        let fade = t < 0.45 ? 1 : max(0, 1 - (t - 0.45) / 0.15)
        GeometryReader { geo in
            let w = geo.size.width
            let target = CGPoint(x: geo.size.width / 2, y: geo.size.height * 0.5)
            let from: CGPoint = {
                switch skin.dropAnimation {
                case .cartridgeBoot, .pixelBoot: return CGPoint(x: target.x, y: -geo.size.height * 0.2)
                case .chipBoot, .floppyBoot: return CGPoint(x: geo.size.width * 1.2, y: target.y)
                case .discBoot: return CGPoint(x: -geo.size.width * 0.2, y: target.y)
                case .crtBoot: return CGPoint(x: target.x, y: geo.size.height * 1.2)
                case .fileTransfer: return CGPoint(x: target.x, y: -geo.size.height * 0.2)
                }
            }()
            Image(skin.dropMedia).resizable().scaledToFit()
                .frame(width: w * 0.34)
                .rotationEffect(.degrees(skin.dropAnimation == .discBoot ? eased * 300 : 0))
                .scaleEffect(1 - eased * 0.35)
                .position(x: from.x + (target.x - from.x) * eased, y: from.y + (target.y - from.y) * eased)
                .opacity(fade)
        }
        .allowsHitTesting(false)
    }
}

/// What the screen does while booting, per animation ID.
private struct BootScreen: View {
    let animation: DropAnimationID
    let t: Double
    let size: CGSize
    let secondary: Bool

    var body: some View {
        let glow = Color(red: 0.55, green: 1, blue: 0.75)
        ZStack {
            Color.black
            switch animation {
            case .crtBoot:
                // A line opens into a picture.
                let open = max(0, (t - 0.45) / 0.4)
                Rectangle().fill(Color.white.opacity(0.8))
                    .frame(width: size.width * min(1, t / 0.45), height: max(2, size.height * min(open, 1)))
                    .opacity(t > 0.85 ? 1 - (t - 0.85) / 0.15 * 0.6 : 1)
            case .pixelBoot:
                let cols = 12, rows = 9
                let lit = Int(Double(cols * rows) * max(0, (t - 0.4) / 0.5))
                Canvas { ctx, s in
                    let cw = s.width / CGFloat(cols), rh = s.height / CGFloat(rows)
                    for i in 0..<min(lit, cols * rows) {
                        let x = (i * 7) % cols, y = (i * 5 + i / cols) % rows
                        ctx.fill(Path(CGRect(x: CGFloat(x) * cw + 1, y: CGFloat(y) * rh + 1, width: cw - 2, height: rh - 2)),
                                 with: .color(.white.opacity(0.75)))
                    }
                }
            case .cartridgeBoot, .chipBoot, .floppyBoot:
                VStack(spacing: 6) {
                    Text(animation == .floppyBoot ? "A:\\> LOAD" : "LOADING").font(.system(size: min(size.width, size.height) * 0.12, weight: .heavy, design: .monospaced))
                    ProgressBar(value: max(0, (t - 0.45) / 0.5)).frame(width: size.width * 0.6, height: max(6, size.height * 0.06))
                }
                .foregroundStyle(glow)
                .opacity(t > 0.4 ? 1 : 0)
            case .discBoot:
                Circle().stroke(glow.opacity(0.8), lineWidth: 3)
                    .frame(width: min(size.width, size.height) * 0.5)
                    .rotationEffect(.degrees(t * 720))
                    .opacity(t > 0.45 ? 1 : 0)
            case .fileTransfer:
                VStack(spacing: 6) {
                    Text("RECEIVING").font(.system(size: min(size.width, size.height) * 0.12, weight: .heavy, design: .monospaced))
                    ProgressBar(value: t).frame(width: size.width * 0.65, height: max(6, size.height * 0.06))
                }
                .foregroundStyle(glow)
            }
            if secondary { Text("♪").font(.system(size: size.height * 0.5, weight: .heavy)).foregroundStyle(glow).opacity(t) }
        }
    }
}

private struct ProgressBar: View {
    var value: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().stroke(lineWidth: 1.5)
                Rectangle().frame(width: geo.size.width * min(max(value, 0), 1))
            }
        }
    }
}

// MARK: - Viewer

/// The contents: shown on my device's screen, plus everything expanded below.
struct DropViewer: View {
    let drop: Mixtape
    let asSender: Bool
    let music: DropFlowView.MusicStatus
    let newStickers: [String]
    let play: () -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                deviceWithContent
                    .frame(maxHeight: 320)
                    .frame(maxWidth: .infinity)

                Text(asSender ? "TO \(drop.recipient.displayName.uppercased())" : "FROM \(drop.sender.displayName.uppercased())")
                    .font(Y2K.label(12)).tracking(1.5)

                if !drop.dropMessage.isEmpty {
                    Text(drop.dropMessage)
                        .font((drop.design.dropFont ?? .rounded).font(size: 20, weight: .bold))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                        .overlay(RoundedRectangle(cornerRadius: Y2K.radius).stroke(Y2K.ink, lineWidth: Y2K.line))
                        .accessibilityIdentifier("drop.message")
                }

                if !drop.design.photoPaths.isEmpty { DropPhotosView(paths: drop.design.photoPaths) }

                if drop.hasMusic || drop.hasDemoMusicOnly { musicSection }

                if !drop.design.giftStickers.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(asSender ? "STICKERS IN THIS DROP" : (newStickers.isEmpty ? "STICKERS" : "NEW STICKERS FOR YOUR COLLECTION"))
                            .font(Y2K.label(11)).foregroundStyle(Y2K.soft)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 12) {
                                ForEach(drop.design.giftStickers, id: \.self) { id in
                                    CatalogStickerImage(stickerID: id).frame(width: 64, height: 64)
                                }
                            }
                        }
                        if !asSender {
                            Text("Find them in Studio → Stickers.").font(Y2K.body(13)).foregroundStyle(Y2K.soft)
                        }
                    }
                    .accessibilityElement(children: .contain)
            .accessibilityIdentifier("drop.stickers")
                }
            }
            .padding(20)
        }
        .accessibilityElement(children: .contain)
            .accessibilityIdentifier("drop.viewer")
    }

    private var deviceWithContent: some View {
        let skin = app.customization.currentSkin
        var look = app.customization.currentLook
        if let palette = drop.design.dropPalette { look.palette = palette }
        if let font = drop.design.dropFont { look.font = font }
        look.style = .song
        let content: ScreenContent = {
            if !drop.dropMessage.isEmpty {
                return ScreenContent(kind: .message, title: drop.dropMessage, subtitle: "from \(drop.sender.displayName)")
            }
            if let track = drop.tracks.first, drop.design.playlistOpenURL == nil {
                return ScreenContent(kind: .song, title: track.title, subtitle: track.artist, isPlaying: music.isPlaying,
                                     isSimulated: !track.isSpotifyTrack)
            }
            if drop.design.playlistOpenURL != nil {
                return ScreenContent(kind: .message, title: "♪ A playlist", subtitle: "from \(drop.sender.displayName)")
            }
            return ScreenContent(kind: .message, title: "✦ Stickers!", subtitle: "from \(drop.sender.displayName)")
        }()
        return SkinDeviceView(skin: skin, stickers: look.stickers) { index, size in
            DeviceScreenView(content: content, look: look, index: index, size: size)
        }
    }

    @ViewBuilder
    private var musicSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("MUSIC").font(Y2K.label(11)).foregroundStyle(Y2K.soft)
            if drop.design.playlistOpenURL != nil {
                Text("A Spotify playlist").font(Y2K.body(16).weight(.heavy))
            } else {
                ForEach(drop.tracks.prefix(8)) { track in
                    HStack {
                        Text(track.title).font(Y2K.body(15).weight(.bold)).lineLimit(1)
                        Text(track.artist).font(Y2K.body(13)).foregroundStyle(Y2K.soft).lineLimit(1)
                    }
                }
                if drop.tracks.count > 8 { Text("+ \(drop.tracks.count - 8) more").font(Y2K.body(13)).foregroundStyle(Y2K.soft) }
            }
            statusLine
            // Spotify attribution: content comes from Spotify and links back.
            if let link = drop.design.playlistOpenURL ?? drop.spotifyTracks.first?.openURL {
                Button {
                    openURL(link)
                } label: {
                    Label("Open in Spotify", systemImage: "arrow.up.right")
                }
                .buttonStyle(.y2kChip)
                .accessibilityIdentifier("drop.openSpotify")
            }
        }
        .padding(16)
        .overlay(RoundedRectangle(cornerRadius: Y2K.radius).stroke(Y2K.ink, lineWidth: Y2K.line))
        .accessibilityElement(children: .contain)
            .accessibilityIdentifier("drop.music")
    }

    @ViewBuilder
    private var statusLine: some View {
        switch music {
        case .idle:
            if drop.hasMusic {
                Button("Play", action: play).buttonStyle(.y2k).accessibilityIdentifier("drop.play")
            }
        case .starting:
            HStack(spacing: 8) { ProgressView(); Text("Starting Spotify…").font(Y2K.body(14)) }
        case .playing(let device):
            Text("▶ Playing on \(device)").font(Y2K.label(12))
        case .handed:
            Text("Opened in Spotify.").font(Y2K.body(14))
        case .needsLink(let url, let note):
            VStack(alignment: .leading, spacing: 8) {
                Text(note ?? "Spotify needs you to press play there.").font(Y2K.body(14))
                HStack {
                    Button("Retry", action: play).buttonStyle(.y2kChip)
                    Button("Open in Spotify") { openURL(url) }.buttonStyle(Y2KButtonStyle(filled: true, compact: true))
                }
            }
        case .failed(let message):
            VStack(alignment: .leading, spacing: 8) {
                Text(message).font(Y2K.body(14))
                Button("Retry", action: play).buttonStyle(.y2kChip).accessibilityIdentifier("drop.retryPlay")
            }
        case .demo:
            Text("Demo songs don't play. Real Drops play through Spotify.").font(Y2K.body(14)).foregroundStyle(Y2K.soft)
        }
    }
}

extension DropFlowView.MusicStatus {
    var isPlaying: Bool { if case .playing = self { return true } else { return false } }
}

/// A Drop's photos, loaded from the server once and then kept on this phone.
struct DropPhotosView: View {
    let paths: [String]
    @Environment(AppModel.self) private var app
    @State private var images: [String: UIImage] = [:]
    @State private var failed: Set<String> = []
    @State private var expanded: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("PHOTOS").font(Y2K.label(11)).foregroundStyle(Y2K.soft)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(paths, id: \.self) { path in
                        ZStack {
                            RoundedRectangle(cornerRadius: 14).stroke(Y2K.ink, lineWidth: 1)
                            if let image = images[path] {
                                Image(uiImage: image).resizable().scaledToFill()
                                    .frame(width: 220, height: 220).clipShape(RoundedRectangle(cornerRadius: 14))
                                    .onTapGesture { expanded = path }
                            } else if failed.contains(path) {
                                VStack(spacing: 6) {
                                    Text("Couldn't load").font(Y2K.label(10))
                                    Button("Retry") { Task { await load(path) } }.buttonStyle(.y2kChip)
                                }
                            } else {
                                ProgressView()
                            }
                        }
                        .frame(width: 220, height: 220)
                        .accessibilityLabel("Photo")
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
            .accessibilityIdentifier("drop.photos")
        .task { for path in paths where images[path] == nil { await load(path) } }
        .fullScreenCover(item: Binding(get: { expanded.map(ExpandedPhoto.init) }, set: { expanded = $0?.id })) { item in
            ZStack(alignment: .topTrailing) {
                Color.black.ignoresSafeArea()
                if let image = images[item.id] {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                Button { expanded = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 16, weight: .heavy)).foregroundStyle(.white)
                        .frame(width: 44, height: 44).overlay(Circle().stroke(.white, lineWidth: 1.5))
                }
                .padding()
                .accessibilityLabel("Close photo")
            }
        }
    }

    private struct ExpandedPhoto: Identifiable { let id: String }

    private func load(_ path: String) async {
        failed.remove(path)
        do {
            let data = try await app.social.dropPhoto(path: path)
            if let image = UIImage(data: data) { images[path] = image } else { failed.insert(path) }
        } catch {
            failed.insert(path)
        }
    }
}
