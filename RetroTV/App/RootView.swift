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
            case .topLeft: LettersDrawerView()
            case .topRight: GiftsDrawerView()
            case .bottomLeft: NavigationStack { StickerCollectionView() }
            case .bottomRight: NavigationStack { BackgroundEditorView() }
            }
        case .invitation(let code):
            InvitationView(code: code)
        case .studio:
            NavigationStack { StudioView() }
        case .channels:
            FriendsView()
        case .compose(let recipient):
            ComposeNoteView(initialRecipientID: recipient)
        case .spotify:
            NavigationStack { SpotifyConnectView() }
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
            VStack(alignment: .leading, spacing: 2) {
                Text("something stupid")
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .accessibilityAddTraits(.isHeader)
                Text("Your little corner of the world.")
                    .font(.system(.subheadline, design: .rounded))
                    .foregroundStyle(Theme.softInk)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)

            TVStageView(model: television, appearance: app.customization.appearance, reduceMotion: reduceMotion,
                        unreadNotes: !app.social.unreadNotes.isEmpty, unopenedGifts: !app.social.unopenedGifts.isEmpty,
                        screen: AnyView(LiveScreenView(reduceMotion: reduceMotion).environment(app)))
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            ChannelBar()
                .padding(.horizontal, 16)

            HStack(spacing: 8) {
                KitPill(title: "My TV", isSelected: true) { router.present(.studio) }
                    .accessibilityIdentifier("home.myTV")
                KitPill(title: "Friends", isSelected: false) { router.present(.channels) }
                    .accessibilityIdentifier("home.friends")
                KitPill(title: "Settings", isSelected: false) { router.present(.settings) }
            }
            .padding(.top, 6)

            Text(app.social.isDemoBackend ? "Tap a drawer to open it · Demo friends" : "Tap a drawer to open it.")
                .font(.system(.footnote, design: .rounded))
                .foregroundStyle(Theme.softInk)
                .padding(.vertical, 8)
        }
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
                HStack(spacing: 6) {
                    KitIcon(name: "widget", size: 20)
                    Text("Widget").font(.system(.subheadline, design: .rounded).weight(.semibold))
                }
                .frame(minHeight: 44)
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
