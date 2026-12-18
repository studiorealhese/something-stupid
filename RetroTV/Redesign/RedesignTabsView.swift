import SwiftUI

/// The redesign's shell: Home, Studio, Friends, Drops. No wardrobe, no
/// drawers, no counts or badges.
struct RedesignTabsView: View {
    @Environment(AppRouter.self) private var router

    var body: some View {
        @Bindable var router = router
        VStack(spacing: 0) {
            ZStack {
                switch router.tab {
                case .home: HomeTab()
                case .studio: StudioTab()
                case .friends: FriendsTab()
                case .drops: DropsTab()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Y2KTabBar(selection: $router.tab)
        }
        .y2kScreen()
    }
}

struct Y2KTabBar: View {
    @Binding var selection: AppRouter.MainTab

    var body: some View {
        HStack(spacing: 6) {
            ForEach(AppRouter.MainTab.allCases) { tab in
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: icon(tab)).font(.system(size: 18, weight: .bold)).frame(height: 22)
                        Text(title(tab)).font(Y2K.label(10)).frame(height: 12)
                    }
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .foregroundStyle(selection == tab ? Y2K.paper : Y2K.ink)
                    .background(Capsule().fill(selection == tab ? Y2K.ink : .clear))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title(tab))
                .accessibilityIdentifier("tab.\(tab.rawValue)")
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
            }
        }
        .padding(6)
        .background(Capsule().fill(Y2K.paper))
        .overlay(Capsule().stroke(Y2K.ink, lineWidth: Y2K.line))
        .padding(.horizontal, 16)
        .padding(.bottom, 6)
        .padding(.top, 4)
        .background(Y2K.paper)
    }

    private func title(_ tab: AppRouter.MainTab) -> String {
        switch tab {
        case .home: return "HOME"
        case .studio: return "STUDIO"
        case .friends: return "FRIENDS"
        case .drops: return "DROPS"
        }
    }

    private func icon(_ tab: AppRouter.MainTab) -> String {
        switch tab {
        case .home: return "house"
        case .studio: return "paintbrush.pointed"
        case .friends: return "person.2"
        case .drops: return "shippingbox"
        }
    }
}

// MARK: - My device (live)

/// My device with what I'm listening to now. Re-evaluated every second so
/// the reading stays honest (idle once Spotify goes quiet).
struct MyDeviceView: View {
    @Environment(AppModel.self) private var app
    /// Override the look/skin (Studio preview of unsaved choices).
    var skin: DeviceSkinID?
    var look: DeviceLook?
    var showsStickers = true
    var fullBleed = false

    private var tick: Double {
        let current = look ?? app.customization.look(for: skin ?? app.customization.skin)
        return current.style == .lyrics ? 0.25 : 1
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: tick)) { context in
            let id = skin ?? app.customization.skin
            let look = look ?? app.customization.look(for: id)
            let content = app.screenContent(at: context.date)
            let photo = DevicePhotoCache.shared.image(look.photoFileName)
            SkinDeviceView(skin: id.skin, stickers: showsStickers ? look.stickers : [], fullBleed: fullBleed) { index, size in
                DeviceScreenView(content: content, look: look, index: index, size: size,
                                 artwork: app.artworkImage, photo: photo,
                                 lyricsStyle: app.customization.lyricsStyle)
            }
            .environment(\.rollingLyrics, look.style == .lyrics ? app.screenBuilder.rollingLyrics(at: context.date) : nil)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
        .accessibilityIdentifier("device.preview")
    }

    private var accessibilityText: String {
        let content = app.screenContent()
        let name = (skin ?? app.customization.skin).skin.name
        switch content.kind {
        case .song: return "\(name). \(content.title) by \(content.subtitle)."
        case .connect: return "\(name). Spotify isn't connected."
        case .idle, .message: return "\(name). \(content.title)."
        }
    }
}

/// Small cache so the live preview doesn't decode a photo every second.
@MainActor
final class DevicePhotoCache {
    static let shared = DevicePhotoCache()
    private var name: String?
    private var cached: CGImage?

    func image(_ fileName: String?) -> CGImage? {
        guard let fileName else { return nil }
        if fileName == name { return cached }
        name = fileName
        cached = SharedWidgetStore.live().mediaImage(fileName, maxPixelSize: 1200)
        return cached
    }
}

// MARK: - Home

struct HomeTab: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                BrandWordmark(height: 24)
                Spacer()
                Button {
                    router.present(.settings)
                } label: {
                    Image(systemName: "gearshape").font(.system(size: 18, weight: .bold))
                        .frame(width: 44, height: 44)
                        .overlay(Circle().stroke(Y2K.ink, lineWidth: Y2K.line))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Settings")
                .accessibilityIdentifier("home.settings")
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)

            Spacer(minLength: 12)
            MyDeviceView()
                .padding(.horizontal, 20)
                .frame(maxHeight: 460)
            Text(app.customization.currentSkin.name.uppercased())
                .font(Y2K.label(11)).tracking(2).foregroundStyle(Y2K.soft)
                .padding(.top, 10)
            Spacer(minLength: 12)

            SpotifyStatusLine()
                .padding(.bottom, 14)

            HStack(spacing: 12) {
                Button("Customize") { router.tab = .studio }
                    .buttonStyle(.y2kOutline)
                    .accessibilityIdentifier("home.customize")
                Button("Check Drop") {
                    router.pendingDropCheck = true
                    router.tab = .drops
                }
                .buttonStyle(.y2k)
                .accessibilityIdentifier("home.checkDrop")
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)
        }
    }
}

/// Discreet: is Spotify connected, and what was the last reading. No playback controls.
struct SpotifyStatusLine: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { context in
            Button {
                router.present(.spotify)
            } label: {
                HStack(spacing: 6) {
                    Circle().fill(dotColor).frame(width: 7, height: 7)
                    Text(text(at: context.date)).font(Y2K.label(11))
                }
                .foregroundStyle(Y2K.soft)
                .padding(.horizontal, 12).frame(minHeight: 32)
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("home.spotifyStatus")
        }
    }

    private var dotColor: Color {
        app.music.isSpotifyConnected ? Y2K.ink : Y2K.soft.opacity(0.4)
    }

    private func text(at date: Date) -> String {
        guard app.music.isSpotifyConnected else {
            return app.music.isSimulated ? "DEMO SONGS · CONNECT SPOTIFY" : "SPOTIFY NOT CONNECTED"
        }
        guard let snapshot = app.music.snapshot else { return "SPOTIFY · CHECKING…" }
        let age = Int(date.timeIntervalSince(snapshot.capturedAt))
        let when = age < 60 ? "JUST NOW" : "\(age / 60) MIN AGO"
        if snapshot.track == nil { return "SPOTIFY · NOTHING PLAYING · \(when)" }
        return snapshot.isPlaying ? "SPOTIFY · PLAYING · \(when)" : "SPOTIFY · PAUSED · \(when)"
    }
}
