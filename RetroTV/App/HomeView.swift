import SwiftUI

/// The three main places: My TV, Friends and Settings (V3 tab bar).
struct MainTabsView: View {
    enum Tab: String, CaseIterable, Identifiable {
        case tv, friends, settings
        var id: String { rawValue }
        var title: String {
            switch self {
            case .tv: return "My TV"
            case .friends: return "Friends"
            case .settings: return "Settings"
            }
        }
        var icon: String {
            switch self {
            case .tv: return "tv"
            case .friends: return "person.2"
            case .settings: return "gearshape"
            }
        }
        var identifier: String {
            switch self {
            case .tv: return "home.myTV"
            case .friends: return "home.friends"
            case .settings: return "home.settings"
            }
        }
    }

    @State private var tab: Tab = .tv
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            switch tab {
            case .tv: HomeView()
            case .friends: FriendsView()
            case .settings: SettingsView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            KitTabBar(selection: $tab)
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: tab)
    }
}

/// Bottom bar from the approved concept: icon over label, soft selected tile.
struct KitTabBar: View {
    @Binding var selection: MainTabsView.Tab

    var body: some View {
        HStack(spacing: 6) {
            ForEach(MainTabsView.Tab.allCases) { tab in
                let selected = tab == selection
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: selected ? tab.icon + ".fill" : tab.icon)
                            .font(.system(size: 19, weight: .semibold))
                            .frame(height: 24)
                        Text(tab.title)
                            .font(.system(size: 11, weight: .semibold))
                    }
                    .foregroundStyle(selected ? Theme.ink : Theme.softInk)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(selected ? Theme.fill : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
                .accessibilityIdentifier(tab.identifier)
            }
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 2)
        .background(Theme.paper.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) { Rectangle().fill(Theme.hairline).frame(height: 0.5) }
    }
}

/// "My TV": the wordmark, the device with the live screen, the channel and
/// two actions. No hints about what is in the drawer (it is a surprise).
struct HomeView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @Environment(TelevisionModel.self) private var television
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @AppStorage(AppSettingsKeys.reduceMotion) private var appReduceMotion = false

    private var reduceMotion: Bool { systemReduceMotion || appReduceMotion }

    var body: some View {
        VStack(spacing: 0) {
            header
                .padding(.horizontal, 22)
                .padding(.top, 6)

            TVStageView(model: television, appearance: app.customization.appearance, reduceMotion: reduceMotion,
                        screen: AnyView(LiveScreenView(reduceMotion: reduceMotion).environment(app)))
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .shadow(color: .black.opacity(0.08), radius: 24, y: 18)

            Text(hint)
                .font(.footnote)
                .foregroundStyle(Theme.softInk)
                .padding(.bottom, 10)
                .accessibilityIdentifier("home.hint")

            ChannelPill()
                .padding(.horizontal, 22)

            HStack(spacing: 10) {
                Button { router.present(.studio) } label: {
                    Label("Decorate", systemImage: "sparkle")
                }
                .buttonStyle(.kitSecondary)
                .accessibilityIdentifier("home.decorate")
                Button { router.present(.mixtape(nil)) } label: {
                    Label("Burn a CD", systemImage: "opticaldisc")
                }
                .buttonStyle(.kitPrimary)
                .accessibilityIdentifier("home.burnCD")
            }
            .padding(.horizontal, 22)
            .padding(.top, 10)
            .padding(.bottom, 10)
        }
        .overlay(alignment: .top) {
            if let banner = app.sameFrequencyBanner {
                SameFrequencyBannerView(text: banner.text)
                    .padding(.top, 8)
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

    private var header: some View {
        HStack(alignment: .top) {
            Wordmark()
                .accessibilityIdentifier("home.title")
            Spacer()
            Button { router.present(.widgetSetup) } label: {
                Image(systemName: "square.grid.2x2")
                    .font(.system(size: 16, weight: .semibold))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Theme.fill))
                    .frame(width: 44, height: 44)
            }
            .foregroundStyle(Theme.ink)
            .accessibilityLabel("Widget setup")
            .accessibilityIdentifier("button.widgetSetup")
        }
    }

    private var hint: String {
        if app.sameFrequencySettings.detectionEnabled, let first = app.sameFrequency.confirmedFriendIDs.first,
           let friend = app.social.friend(first) {
            return "you + \(friend.displayName) · \(app.sameFrequencySettings.displayLabel.lowercased())"
        }
        return "Tap the drawer to look inside"
    }
}

/// "something / stupid" in heavy, tightly set SF Pro.
struct Wordmark: View {
    var size: CGFloat = 38

    var body: some View {
        VStack(alignment: .leading, spacing: -size * 0.34) {
            Text("something")
            Text("stupid")
        }
        .font(.system(size: size, weight: .black))
        .tracking(-size * 0.045)
        .foregroundStyle(Theme.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("something stupid")
        .accessibilityAddTraits(.isHeader)
    }
}

/// "My channel ⌄" with previous / next, and a menu of every channel and what
/// the screen shows.
struct ChannelPill: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        let channel = app.currentChannel
        HStack(spacing: 0) {
            Button { previous() } label: {
                Image(systemName: "chevron.left").font(.system(size: 14, weight: .bold)).frame(width: 44, height: 50)
            }
            .accessibilityLabel("Previous channel")
            Menu {
                Section("Channels") {
                    ForEach(app.channels) { item in
                        Button {
                            app.selectChannel(item.id)
                        } label: {
                            if item.id == channel.id {
                                Label("CH \(item.label) · \(item.name)", systemImage: "checkmark")
                            } else {
                                Text("CH \(item.label) · \(item.name)")
                            }
                        }
                    }
                }
                Section("Screen shows") {
                    Picker("Screen shows", selection: Binding(get: { app.customization.displayMode },
                                                              set: { app.customization.displayMode = $0 })) {
                        ForEach(ScreenDisplayMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                }
            } label: {
                VStack(spacing: 1) {
                    HStack(spacing: 6) {
                        Text(channel.isMe ? "My channel" : channel.name)
                            .font(.system(.body, design: .monospaced).weight(.semibold))
                            .lineLimit(1)
                        Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                    }
                    Text(channel.isDemo ? "CH \(channel.label) · \(channel.status) · demo" : "CH \(channel.label) · \(channel.status)")
                        .font(.caption)
                        .foregroundStyle(Theme.softInk)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: 50)
                .contentShape(Rectangle())
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("home.channel")
            Button { app.nextChannel() } label: {
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).frame(width: 44, height: 50)
            }
            .accessibilityLabel("Next channel")
            .accessibilityIdentifier("home.nextChannel")
        }
        .foregroundStyle(Theme.ink)
        .background(Capsule().fill(Theme.fill))
        .overlay(Capsule().stroke(Theme.hairline, lineWidth: 1))
    }

    private func previous() {
        let list = app.channels
        guard let index = list.firstIndex(where: { $0.id == app.currentChannel.id }) else { return }
        app.selectChannel(list[(index - 1 + list.count) % list.count].id)
    }
}
