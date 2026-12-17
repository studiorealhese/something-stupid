import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(TelevisionModel.self) private var television
    @AppStorage(AppSettingsKeys.hapticsEnabled) private var hapticsEnabled = true

    var body: some View {
        @Bindable var router = router
        ZStack {
            Theme.paper.ignoresSafeArea()
            if app.hasOnboarded {
                HomeView()
            } else {
                OnboardingView()
                    .transition(.opacity)
            }
        }
        .fontDesign(.rounded)
        .tint(Theme.ink)
        .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: television.feedbackTick) { _, _ in hapticsEnabled }
        .sheet(item: $router.sheet, onDismiss: { television.closeAllDrawers() }) { sheet in
            sheetContent(sheet)
                .environment(app)
                .environment(router)
                .environment(television)
        }
    }

    @ViewBuilder
    private func sheetContent(_ sheet: AppRouter.Sheet) -> some View {
        switch sheet {
        case .settings:
            SettingsView()
        case .widgetSetup:
            WidgetSetupFlowView()
                .interactiveDismissDisabled()
        case .drawer(let drawer):
            switch drawer {
            case .center: LettersDrawerView()
            case .left: GiftsDrawerView()
            case .right: NavigationStack { StickerCollectionView() }
            }
        case .invitation(let code):
            InvitationView(code: code)
        case .studio:
            NavigationStack { StudioView(focus: .shape) }
        case .finish:
            NavigationStack { StudioView(focus: .finish) }
        case .stickers:
            NavigationStack { StickerCollectionView() }
        case .decor:
            NavigationStack { DecorView() }
        case .channels:
            FriendsView()
        case .compose(let recipient):
            ComposeNoteView(initialRecipientID: recipient)
        case .spotify:
            NavigationStack { SpotifyConnectView() }
        case .mixtape(let recipient):
            MixtapeComposerView(initialRecipientID: recipient)
        }
    }
}

struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(TelevisionModel.self) private var television
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @AppStorage(AppSettingsKeys.reduceMotion) private var appReduceMotion = false

    private var reduceMotion: Bool { systemReduceMotion || appReduceMotion }

    var body: some View {
        VStack(spacing: 0) {
            TopBar(onSetup: { router.present(.widgetSetup) }, onSettings: { router.present(.settings) })
                .overlay {
                    Text("Something Stupid ♡")
                        .font(.system(size: 25, weight: .heavy, design: .rounded).italic())
                        .lineLimit(1).minimumScaleFactor(0.7).padding(.horizontal, 52)
                        .foregroundStyle(Theme.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("home.title")
                }

            TVStageView(model: television, appearance: app.customization.appearance, reduceMotion: reduceMotion,
                        unreadNotes: !app.social.unreadNotes.isEmpty, unopenedGifts: app.social.unopenedSurprises > 0,
                        screen: AnyView(LiveScreenView(reduceMotion: reduceMotion).environment(app)))
                .padding(.horizontal, 4)
                .padding(.top, -18)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Text(hint)
                .font(.system(.subheadline, design: .rounded).italic().weight(.medium))
                .foregroundStyle(Theme.ink)
                .padding(.bottom, 4)
                .accessibilityIdentifier("home.hint")

            ChannelBar()
                .padding(.horizontal, 16)

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                HomeCard(title: "TV Shape", id: "home.shape", action: { router.present(.studio) }) {
                    HStack(spacing: -6) {
                        ForEach([TVShapeID.classic, .cat, .bubble]) { Image($0.previewAssetName).resizable().scaledToFit() }
                    }
                }
                HomeCard(title: "Color & Finish", id: "home.finish", action: { router.present(.finish) }) {
                    HStack(spacing: 6) {
                        ForEach([TVColor.white, TVColor(hex: 0xDDDDDD), TVColor(hex: 0x555555)], id: \.self) { c in
                            Circle().fill(c.color).overlay(Circle().stroke(Theme.ink, lineWidth: 2)).frame(width: 26, height: 26)
                        }
                        Image("pattern_checker").resizable().scaledToFill().frame(width: 26, height: 26)
                            .clipShape(RoundedRectangle(cornerRadius: 5)).overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.ink, lineWidth: 2))
                    }
                }
                HomeCard(title: "Stickers", id: "home.stickers", action: { router.present(.stickers) }) {
                    HStack(spacing: 4) {
                        ForEach(["sticker_star", "sticker_bow", "sticker_cherries"], id: \.self) { Image($0).resizable().scaledToFit() }
                    }
                }
                HomeCard(title: "Decor & Room", id: "home.decor", action: { router.present(.decor) }) {
                    HStack(spacing: 2) {
                        ForEach(["accessory_lava_lamp", "accessory_books", "accessory_plant"], id: \.self) { Image($0).resizable().scaledToFit() }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)

            HStack(spacing: 6) {
                bottomLink("My TV", id: "home.myTV") { router.present(.studio) }
                Text("•").foregroundStyle(Theme.softInk)
                bottomLink("Friends", id: "home.friends") { router.present(.channels) }
                Text("•").foregroundStyle(Theme.softInk)
                bottomLink("Settings", id: "home.settings") { router.present(.settings) }
            }
            .padding(.top, 2)
        }
        .overlay(alignment: .top) {
            if let banner = app.sameFrequencyBanner {
                SameFrequencyBannerView(text: banner.text)
                    .padding(.top, 52)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .onTapGesture { app.sameFrequencyBanner = nil }
                    .task(id: banner.id) {
                        try? await Task.sleep(nanoseconds: 4_500_000_000)
                        if app.sameFrequencyBanner?.id == banner.id { app.sameFrequencyBanner = nil }
                    }
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.8), value: app.sameFrequencyBanner)
    }

    private var hint: String {
        if !app.social.unreadNotes.isEmpty { return "a letter is waiting · open your drawer ♡" }
        if !app.social.unopenedMixtapes.isEmpty { return "a mixtape is waiting · open your drawer ♡" }
        if !app.social.unopenedGifts.isEmpty { return "a gift is waiting · open your drawer ♡" }
        if let first = app.sameFrequency.confirmedFriendIDs.first, let friend = app.social.friend(first),
           app.sameFrequencySettings.detectionEnabled {
            return "you + \(friend.displayName) · \(app.sameFrequencySettings.displayLabel.lowercased())"
        }
        return app.social.isDemoBackend ? "open your drawer ♡ · demo friends" : "open your drawer ♡"
    }

    private func bottomLink(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(.body, design: .rounded)).foregroundStyle(Theme.ink).frame(minHeight: 44)
        }
        .accessibilityIdentifier(id)
    }
}

/// One of the four big outlined cards under the TV.
private struct HomeCard<Art: View>: View {
    var title: String
    var id: String
    var action: () -> Void
    @ViewBuilder var art: () -> Art

    var body: some View {
        Button(action: action) {
            VStack(spacing: 4) {
                art().frame(height: 38)
                HStack(spacing: 4) {
                    Text(title).font(.system(.subheadline, design: .rounded).italic().weight(.bold))
                    Image(systemName: "arrow.right").font(.caption.weight(.bold))
                }
                .foregroundStyle(Theme.ink)
            }
            .frame(maxWidth: .infinity, minHeight: 78)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Theme.card))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.ink, lineWidth: 2))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(id)
    }
}

/// "CH 02 · Jules · Listening now" with channel arrows and the screen mode.
private struct ChannelBar: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let channel = app.currentChannel
        VStack(spacing: 6) {
            HStack(spacing: 4) {
                Button { previous() } label: {
                    Image(systemName: "chevron.left").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Previous channel")
                VStack(spacing: 0) {
                    Text("CH \(channel.label) · \(channel.name)")
                        .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                    Text(channel.isDemo ? "\(channel.status) · demo" : channel.status)
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Theme.softInk)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("home.channel")
                Button { app.nextChannel() } label: {
                    Image(systemName: "chevron.right").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Next channel")
                .accessibilityIdentifier("home.nextChannel")
            }
            Picker("Screen shows", selection: Binding(get: { app.customization.displayMode }, set: { app.customization.displayMode = $0 })) {
                ForEach(ScreenDisplayMode.allCases) { mode in
                    Text(mode.displayName).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("home.displayMode")
        }
        .foregroundStyle(Theme.ink)
    }

    private func previous() {
        let list = app.channels
        guard let index = list.firstIndex(where: { $0.id == app.currentChannel.id }) else { return }
        app.selectChannel(list[(index - 1 + list.count) % list.count].id)
    }
}

/// The TV screen in the app: re-evaluated four times a second so lyrics and
/// progress stay in sync, with media playing underneath.
struct LiveScreenView: View {
    @Environment(AppModel.self) private var app
    var reduceMotion: Bool

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            let builder = app.screenBuilder
            let state = builder.state(at: context.date)
            TVScreenView(state: state, backgroundConfig: app.customization.screenBackground,
                         screenColor: app.customization.appearance.screenColor, lyricsStyle: app.customization.lyricsStyle,
                         artwork: app.artworkImage, lineProgress: builder.lineProgress(at: context.date),
                         animatesLyrics: !reduceMotion) {
                ScreenMediaBackground(config: app.customization.screenBackground, date: context.date, reduceMotion: reduceMotion)
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: state.kind)
            .onTapGesture { openCurrentSong(state) }
        }
        .accessibilityIdentifier("tv.screen")
    }

    private func openCurrentSong(_ state: ScreenState) {
        if state.kind == .connect { app.router.present(.spotify) }
    }
}

/// Unobtrusive native controls kept outside the artwork.
private struct TopBar: View {
    var onSetup: () -> Void
    var onSettings: () -> Void

    var body: some View {
        HStack {
            Button(action: onSetup) {
                KitIcon(name: "widget", size: 22)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Widget setup")
            .accessibilityIdentifier("button.widgetSetup")
            Spacer()
            Button(action: onSettings) {
                KitIcon(name: "settings", size: 22)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("button.settings")
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 12)
    }
}

/// "You + Alex: Same frequency ♡", dropped in from the top for a few seconds.
private struct SameFrequencyBannerView: View {
    var text: String

    var body: some View {
        Label(text, systemImage: "dot.radiowaves.left.and.right")
            .font(.system(.subheadline, design: .rounded).weight(.bold))
            .lineLimit(2)
            .foregroundStyle(Theme.paper)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(Capsule().fill(Theme.ink))
            .padding(.horizontal, 20)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isStaticText)
            .accessibilityIdentifier("home.sameFrequencyBanner")
    }
}
