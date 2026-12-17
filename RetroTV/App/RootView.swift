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
                RedesignTabsView()
            } else {
                OnboardingView()
                    .transition(.opacity)
            }
        }
        .fontDesign(.default)
        .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("-ui-dark") ? .dark : nil)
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
            case .center:
                if app.customization.appearance.device.isRaster { SurpriseDrawerView() } else { LettersDrawerView() }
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
        case .burnCD(let recipient):
            CDStudioView(initialRecipientID: recipient)
        }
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
                         animatesLyrics: !reduceMotion, geometry: .stage(app.customization.appearance.device)) {
                ScreenMediaBackground(config: app.customization.screenBackground, date: context.date, reduceMotion: reduceMotion)
            }
            .environment(\.rollingLyrics, builder.rollingLyrics(at: context.date))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.15), value: state.kind)
            .onTapGesture { openCurrentSong(state) }
        }
        .accessibilityIdentifier("tv.screen")
    }

    private func openCurrentSong(_ state: ScreenState) {
        if state.kind == .connect { app.router.present(.spotify) }
    }
}

/// "You + Alex: Same frequency ♡", dropped in from the top for a few seconds.
struct SameFrequencyBannerView: View {
    var text: String

    var body: some View {
        Label(text, systemImage: "dot.radiowaves.left.and.right")
            .font(.system(.subheadline, design: .default).weight(.bold))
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
