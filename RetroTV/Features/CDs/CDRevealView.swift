import SwiftUI

/// Receiving (or replaying) a burned CD: the case is lifted out of the drawer,
/// opened, the letter read, the disc taken out and put into the TV. Spotify
/// CDs then open in Spotify; Memory CDs play on the TV screen in the app.
/// Nothing here changes the widget, so its setup stays exactly as it was.
struct CDRevealView: View {
    enum Stage: Int, Comparable {
        case arriving, closed, open, disc, inserted
        static func < (a: Stage, b: Stage) -> Bool { a.rawValue < b.rawValue }
    }

    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let mixtape: Mixtape
    /// Previewing a CD that is still being made: nothing is marked opened.
    var isPreview = false

    @State private var stage: Stage = .arriving
    @State private var current: Mixtape?
    @State private var readingLetter = false
    @State private var playingMemories = false
    @State private var isWorking = false
    @State private var message: String?
    @State private var spin = false

    private var tape: Mixtape { current ?? mixtape }
    private var design: MixtapeDesign { tape.design }
    private var kind: CDKind { design.cdKind ?? .mixtape }
    private var isMine: Bool { !isPreview && tape.sender.id == app.social.me?.id }
    private var letterText: String { design.letter.isEmpty ? tape.dedication : design.letter }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .bold))
                        .frame(width: 34, height: 34).background(Circle().fill(Theme.fill)).frame(width: 44, height: 44)
                }
                .foregroundStyle(Theme.ink)
                .accessibilityLabel("Close")
                .accessibilityIdentifier("cd.close")
            }
            .padding(.horizontal, 12)

            header
                .padding(.horizontal, 24)

            ZStack { art }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 20)

            if let message {
                KitNotice(text: message).padding(.horizontal, 20).padding(.bottom, 6)
            }
            actions
                .padding(.horizontal, 20)
                .padding(.bottom, 12)
        }
        .background(Theme.paper.ignoresSafeArea())
        .sheet(isPresented: $readingLetter) { CDLetterView(text: letterText, from: tape.sender.displayName) }
        .fullScreenCover(isPresented: $playingMemories) {
            MemoryPresentationView(mixtape: tape).environment(app)
        }
        .onAppear {
            guard stage == .arriving else { return }
            let opened = tape.isOpened || isMine
            withAnimation(reduceMotion ? nil : .spring(response: 0.75, dampingFraction: 0.72).delay(0.15)) {
                stage = opened ? .open : .closed
            }
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(spacing: 6) {
            Text(stage <= .closed ? "Surprise!" : (tape.title.isEmpty ? kind.displayName : tape.title))
                .font(.system(size: 38, weight: .bold, design: .serif).italic())
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text(subtitle)
                .font(.caption.weight(.semibold))
                .tracking(2.5)
                .foregroundStyle(Theme.softInk)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(Theme.ink)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: stage)
    }

    private var subtitle: String {
        let who = isMine ? "FOR \(tape.recipient.displayName.uppercased())" : "FROM \(tape.sender.displayName.uppercased())"
        return "✦ A \(kind.displayName.uppercased()) \(who) ✦"
    }

    // MARK: Art

    @ViewBuilder
    private var art: some View {
        switch stage {
        case .arriving, .closed:
            JewelCaseView(design: design, title: tape.title)
                .frame(maxWidth: 330)
                .rotation3DEffect(.degrees(stage == .arriving ? 28 : 0), axis: (x: 1, y: 0, z: 0), perspective: 0.6)
                .offset(y: stage == .arriving ? 420 : 0)
                .scaleEffect(stage == .arriving ? 0.7 : 1)
                .shadow(color: .black.opacity(0.18), radius: 22, y: 16)
                .accessibilityIdentifier("cd.case")
        case .open:
            OpenJewelCaseView(design: design, title: tape.title, discTaken: false,
                              onLetter: letterText.isEmpty ? nil : { readingLetter = true })
                .shadow(color: .black.opacity(0.15), radius: 18, y: 12)
                .transition(.asymmetric(insertion: .scale(scale: 0.6, anchor: .leading).combined(with: .opacity), removal: .opacity))
                .accessibilityIdentifier("cd.openCase")
        case .disc:
            CDDiscView(design: design, title: tape.title)
                .frame(maxWidth: 300)
                .rotationEffect(.degrees(spin && !reduceMotion ? 360 : 0))
                .animation(reduceMotion ? nil : .linear(duration: 9).repeatForever(autoreverses: false), value: spin)
                .onAppear { spin = true }
                .transition(.move(edge: .trailing).combined(with: .opacity))
                .accessibilityIdentifier("cd.disc")
        case .inserted:
            DeviceScreenFrame(appearance: app.customization.appearance) {
                NowPlayingCard(title: tape.title, line: insertedLine)
            }
            .frame(maxWidth: 360)
            .transition(.scale(scale: 0.85).combined(with: .opacity))
            .accessibilityIdentifier("cd.inTV")
        }
    }

    private var insertedLine: String {
        switch kind {
        case .memory: return "\(design.memories.count) memor\(design.memories.count == 1 ? "y" : "ies") · from \(tape.sender.displayName)"
        case .single: return tape.tracks.first.map { "\($0.title) · \($0.artist)" } ?? "a single"
        default: return design.playlistOpenURL != nil ? "a Spotify playlist" : "\(tape.tracks.count) songs"
        }
    }

    // MARK: Actions

    @ViewBuilder
    private var actions: some View {
        VStack(spacing: 10) {
            switch stage {
            case .arriving, .closed:
                Button("Open the case") { advance(to: .open) }
                    .buttonStyle(.kitPrimary)
                    .accessibilityIdentifier("cd.openCaseButton")
            case .open:
                HStack(spacing: 10) {
                    if !letterText.isEmpty {
                        Button { readingLetter = true } label: { Label("Open note", systemImage: "envelope.open") }
                            .buttonStyle(.kitSecondary)
                            .accessibilityIdentifier("cd.openNote")
                    }
                    Button { advance(to: .disc) } label: { Label("Take out disc", systemImage: "opticaldisc") }
                        .buttonStyle(.kitPrimary)
                        .accessibilityIdentifier("cd.takeDisc")
                }
            case .disc:
                Button { advance(to: .inserted) } label: { Label("Put it in my TV", systemImage: "tv") }
                    .buttonStyle(.kitPrimary)
                    .accessibilityIdentifier("cd.insert")
            case .inserted:
                playButton
                Button("Keep it on my shelf") { dismiss() }
                    .buttonStyle(.kitSecondary)
                    .accessibilityIdentifier("cd.keep")
            }
        }
    }

    @ViewBuilder
    private var playButton: some View {
        if kind == .memory {
            Button { playingMemories = true } label: { Label("Play the memories", systemImage: "play.rectangle") }
                .buttonStyle(.kitPrimary)
                .accessibilityIdentifier("cd.playMemories")
        } else {
            Button {
                Task { await openInSpotify() }
            } label: {
                if isWorking { ProgressView().tint(Theme.paper) } else { Label("Play in Spotify", systemImage: "play.fill") }
            }
            .buttonStyle(.kitPrimary)
            .disabled(isWorking)
            .accessibilityIdentifier("cd.openSpotify")
        }
    }

    private func advance(to next: Stage) {
        withAnimation(reduceMotion ? nil : .spring(response: 0.55, dampingFraction: 0.8)) { stage = next }
        if next == .open, !isPreview, !isMine, !tape.isOpened {
            Task {
                if let opened = try? await app.social.open(tape) { current = opened }
            }
        }
    }

    private func openInSpotify() async {
        message = nil
        if isPreview {
            message = "In the real gift this opens in their Spotify."
            return
        }
        if kind == .single, let track = tape.tracks.first, track.openURL == nil {
            message = "\(track.title) is a demo song, so it isn't on Spotify."
            return
        }
        if design.playlistOpenURL == nil, tape.spotifyTracks.isEmpty {
            message = "These are demo songs, so they aren't on Spotify. A real CD plays in your Spotify."
            return
        }
        isWorking = true
        defer { isWorking = false }
        switch await app.playGift(tape) {
        case .playing(let device):
            message = "Playing in Spotify on \(device)."
        case .handedToSpotify:
            message = nil
        case .openLink(let url, let note):
            openURL(url)
            message = note
        case .failed(let text):
            message = text
        }
    }
}

/// What the TV shows once the disc is in.
struct NowPlayingCard: View {
    var title: String
    var line: String

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            ZStack {
                Color(white: 0.04)
                VStack(spacing: w * 0.025) {
                    Text("▶ CD LOADED").font(.system(size: w * 0.05, weight: .bold, design: .monospaced)).opacity(0.7)
                    Text(title.isEmpty ? "Untitled" : title)
                        .font(.system(size: w * 0.085, weight: .bold, design: .monospaced))
                        .lineLimit(2).minimumScaleFactor(0.6)
                    Text(line).font(.system(size: w * 0.045, design: .monospaced)).opacity(0.75).lineLimit(1).minimumScaleFactor(0.6)
                }
                .multilineTextAlignment(.center)
                .foregroundStyle(.white)
                .padding(w * 0.08)
                GlassGlare()
            }
        }
    }
}

/// The letter tucked inside the case.
struct CDLetterView: View {
    @Environment(\.dismiss) private var dismiss
    var text: String
    var from: String

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Image("cd_note").resizable().interpolation(.high).scaledToFit()
                        .frame(maxHeight: 150)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)
                    NotePaperView(paper: .lined) {
                        VStack(alignment: .leading, spacing: 14) {
                            Text(text)
                                .font(.custom("Noteworthy-Bold", size: 21))
                                .foregroundStyle(Color(white: TVCanvasSpec.inkGray))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text("— \(from)")
                                .font(.custom("Noteworthy-Bold", size: 19))
                                .foregroundStyle(Color(white: 0.35))
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        .padding(.vertical, 6)
                    }
                    .accessibilityIdentifier("cd.letter")
                }
                .padding(20)
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton(identifier: "cd.letterClose") } }
        }
        .kitSheet()
    }
}

/// The chosen device with content on its screen (no live channel).
struct DeviceScreenFrame<Content: View>: View {
    var appearance: TVAppearance
    @ViewBuilder var content: () -> Content

    var body: some View {
        let g = DeviceGeometry.stage(appearance.device)
        GeometryReader { geo in
            let k = TVCanvasSpec.fitScale(in: geo.size)
            let side = TVCanvasSpec.canvasSize.width * k
            ZStack(alignment: .topLeading) {
                if appearance.device.isRaster {
                    DeviceArtView(geometry: g, tint: appearance.bodyColor, canvasScale: k)
                } else {
                    TVBodyBackView(appearance: appearance, canvasScale: k)
                }
                content()
                    .frame(width: g.screenRect.width * k, height: g.screenRect.height * k)
                    .clipShape(DeviceScreenShape(geometry: g, scale: k))
                    .position(x: g.screenRect.midX * k, y: g.screenRect.midY * k)
                if !appearance.device.isRaster {
                    TVBodyFrontView(appearance: appearance, canvasScale: k, isPowerOn: true)
                }
            }
            .frame(width: side, height: side)
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// A Memory CD playing on the TV: title, each memory (photo behind words
/// typed out), the letter, and who made it. Tap to skip ahead.
struct MemoryPresentationView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let mixtape: Mixtape

    @State private var index = 0
    @State private var shown = 0

    private struct Slide: Hashable {
        var text: String
        var photo: String?
        var big: Bool
    }

    private var slides: [Slide] {
        var list = [Slide(text: mixtape.title, photo: nil, big: true)]
        for memory in mixtape.design.memories {
            list.append(Slide(text: memory.text, photo: memory.photoFileName, big: false))
        }
        if !mixtape.design.letter.isEmpty { list.append(Slide(text: mixtape.design.letter, photo: nil, big: false)) }
        for track in mixtape.tracks.prefix(5) {
            list.append(Slide(text: "♪ \(track.title)\n\(track.artist)", photo: nil, big: false))
        }
        list.append(Slide(text: "with love,\n\(mixtape.sender.displayName) ♡", photo: nil, big: true))
        return list
    }

    var body: some View {
        let slide = slides[min(index, slides.count - 1)]
        ZStack {
            Color.black.ignoresSafeArea()
            VStack {
                HStack {
                    Text("\(min(index + 1, slides.count)) / \(slides.count)")
                        .font(.system(.caption, design: .monospaced)).foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    Button("Done") { dismiss() }
                        .font(.body.weight(.semibold)).foregroundStyle(.white)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("memories.done")
                }
                .padding(.horizontal, 20)
                Spacer()
                DeviceScreenFrame(appearance: app.customization.appearance) {
                    GeometryReader { geo in
                        let w = geo.size.width
                        ZStack {
                            Color(white: 0.04)
                            if let file = slide.photo, let image = MediaImageCache.shared.image(file, maxPixel: 1200) {
                                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fill)
                                    .frame(width: geo.size.width, height: geo.size.height).clipped()
                                    .opacity(0.55)
                            }
                            Text(String(slide.text.prefix(shown)))
                                .font(.system(size: w * (slide.big ? 0.085 : 0.058), weight: slide.big ? .bold : .medium, design: .monospaced))
                                .foregroundStyle(.white)
                                .multilineTextAlignment(.center)
                                .minimumScaleFactor(0.5)
                                .padding(w * 0.09)
                            GlassGlare()
                        }
                    }
                }
                .padding(.horizontal, 12)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(slide.text)
                .accessibilityHint("Double-tap for the next one")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { next() }
                .accessibilityIdentifier("memories.screen")
                .id(index)
                .transition(.opacity)
                Spacer()
                Text("Tap to continue").font(.footnote).foregroundStyle(.white.opacity(0.5)).padding(.bottom, 20)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { next() }
        .task(id: index) { await typeOut(slide.text) }
    }

    private func next() {
        if shown < slides[min(index, slides.count - 1)].text.count {
            shown = Int.max
            return
        }
        if index + 1 < slides.count {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.45)) { index += 1 }
        } else {
            dismiss()
        }
    }

    private func typeOut(_ text: String) async {
        if reduceMotion { shown = text.count; return }
        shown = 0
        for i in 0...text.count {
            if Task.isCancelled || shown == Int.max { return }
            shown = i
            try? await Task.sleep(nanoseconds: 38_000_000)
        }
    }
}
