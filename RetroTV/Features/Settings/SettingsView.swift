import SwiftUI
import WidgetKit

/// Settings, laid out like the kit's settings screen: one row per area.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @AppStorage(TestLyrics.enabledKey) private var testLyricsOn = true

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Y2KTitle(title: "Settings")
                        .listRowBackground(Color.clear)
                }
                Section {
                    row("Spotify", spotifySubtitle) { SpotifyConnectView() }
                    row("Your account", "Name, friends: \(app.social.connections.count)") { AccountView() }
                    row("Same frequency", sameFrequencySubtitle) { SameFrequencySettingsView() }
                        .accessibilityIdentifier("settings.sameFrequency")
                    row("Privacy", "Sharing, blocked people, your data") { PrivacyView() }
                    row("Accessibility", "Motion and haptics") { AccessibilitySettingsView() }
                }
                Section {
                    NavigationLink {
                        BlendSetupView()
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Seamless widget")
                            Text("Blend the device into your wallpaper").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("settings.seamless")
                    Text("Touch and hold your Home Screen, tap Edit → Add Widget, search “Something Stupid” and pick the small or medium size. Your device and stickers from Studio appear automatically. iOS decides when widgets refresh, so the song can lag behind by a few minutes.")
                        .font(.footnote)
                } header: {
                    Text("Home Screen widget")
                }
                if TestLyrics.isPrivateBuild {
                    Section {
                        Toggle(isOn: $testLyricsOn) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Lyrics for real songs (test)")
                                Text("Looks up synced lyrics on LRCLIB. Only the song title, artist, album and length are sent.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("settings.testLyrics")
                        Text("Private testing only. These lyrics aren't licensed, so this switch exists only in TestFlight and development builds, never in the App Store version.")
                            .font(.footnote)
                    } header: {
                        Text("Private testing")
                    }
                }
                Section("About") {
                    NavigationLink("Diagnostics") { DiagnosticsView() }
                        .accessibilityIdentifier("settings.diagnostics")
                    LabeledContent("Version", value: Self.versionString)
                    if app.social.isDemoBackend {
                        Text("Demo mode: no server is connected in this build. Friends and Drops are simulated on this iPhone.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("settings.done") }
            }
        }
        .kitSheet()
    }

    private var sameFrequencySubtitle: String {
        let s = app.sameFrequencySettings
        guard s.detectionEnabled else { return "Off" }
        return "\(s.displayLabel) · alerts \(s.alertsEnabled ? "on" : "off")"
    }

    private var spotifySubtitle: String {
        switch app.music.connection {
        case .connected(let name): return "Connected as \(name)"
        case .notConfigured: return "Not available in this build"
        case .connecting: return "Connecting…"
        case .failed: return "Couldn't connect"
        case .disconnected: return app.music.demoMode ? "Not connected · demo songs on" : "Not connected"
        }
    }

    private func row<Destination: View>(_ title: String, _ subtitle: String, @ViewBuilder destination: @escaping () -> Destination) -> some View {
        NavigationLink {
            destination()
        } label: {
            KitRow(title: title, subtitle: subtitle, showsChevron: false)
        }
    }

    static var versionString: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }
}

/// Widget appearance plus the floating-effect calibration (unchanged from v0.1).
struct WidgetSettingsView: View {
    @Environment(AppRouter.self) private var router
    @State private var configs: [TVWidgetSize: WidgetPlacementConfig] = [:]
    @State private var confirmDelete = false
    @State private var message: String?

    private let store = SharedWidgetStore.live()

    var body: some View {
        List {
            Section {
                NavigationLink { WidgetStyleView() } label: {
                    KitRow(title: "Appearance", subtitle: "Floating or Classic", showsChevron: false)
                }
            }
            Section {
                ForEach(TVWidgetSize.allCases) { size in
                    HStack {
                        Text("\(size.displayName) widget")
                        Spacer()
                        if let config = configs[size] {
                            Text(config.slot.label(for: size)).foregroundStyle(.secondary)
                        } else {
                            Text("Not set up").foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
                Button("Set up or recalibrate…") { router.sheet = .widgetSetup }
                Button("Delete saved widget wallpaper", role: .destructive) { confirmDelete = true }
                    .disabled(configs.isEmpty)
            } header: {
                Text("Floating widget")
            } footer: {
                Text("Recalibrate after changing your wallpaper, moving the widget, or changing Display Zoom, icon size or Home Screen appearance. Screenshots are processed on this iPhone and never uploaded.")
            }
            if !store.isSharedWithWidget {
                Section {
                    Label("The App Group container is unavailable in this build, so the widget cannot read your settings. Check the App Group capability and signing.", systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                }
            }
        }
        .navigationTitle("Widget")
        .confirmationDialog("Delete the saved wallpaper crops? Floating widgets will show a plain background until you set them up again.",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { deleteAll() }
        }
        .alert("Widget", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
        .onAppear { configs = store.loadConfigs() }
        .kitSheet()
    }

    private func deleteAll() {
        do {
            try store.deleteAll()
            WidgetCenter.shared.reloadTimelines(ofKind: DeepLink.widgetKind)
            configs = [:]
        } catch {
            message = "Could not delete: \(error.localizedDescription)"
        }
    }
}

/// Your name and your friends.
struct AccountView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var name = ""
    @State private var error: String?

    var body: some View {
        Form {
            if let me = app.social.me {
                Section("Your name") {
                    TextField("Name", text: $name)
                        .onSubmit { save() }
                    Button("Save name") { save() }
                        .disabled(SocialRules.validateDisplayName(name) == nil || name == me.displayName)
                }
                Section {
                    Button("Open my channels") { router.present(.channels) }
                }
            } else {
                Section {
                    TextField("Your name", text: $name)
                    Button("Create account") {
                        Task {
                            do { try await app.social.signUp(displayName: name) } catch { self.error = (error as? LocalizedError)?.errorDescription }
                        }
                    }
                    .disabled(SocialRules.validateDisplayName(name) == nil)
                }
            }
            if let error { Section { Text(error).foregroundStyle(.red) } }
        }
        .navigationTitle("Friends")
        .onAppear { name = app.social.me?.displayName ?? "" }
        .kitSheet()
    }

    private func save() {
        Task {
            do { try await app.social.rename(name); error = nil } catch { self.error = (error as? LocalizedError)?.errorDescription }
        }
    }
}

struct PrivacyView: View {
    @Environment(AppModel.self) private var app
    @State private var confirmDelete = false
    @State private var confirmSignOut = false
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Toggle("Share my listening", isOn: Binding(get: { app.social.shareListening }, set: { app.social.shareListening = $0 }))
            } footer: {
                Text("When on, the song you're playing (title, artist, artwork link) is visible to connected friends. Off by default.")
            }
            Section("Blocked") {
                if app.social.blocked.isEmpty {
                    Text("No one is blocked.").foregroundStyle(.secondary)
                }
                ForEach(app.social.blocked) { person in
                    HStack {
                        Text(person.displayName)
                        Spacer()
                        Button("Unblock") { Task { try? await app.social.unblock(person.id) } }
                    }
                }
            }
            Section {
                Text("Stays on this iPhone: photos, videos, Home Screen screenshots, wallpaper crops, custom stickers, Spotify tokens (Keychain).")
                Text("Stored on our server when connected: your display name, friend connections, notes, gifts, mixtapes (title, dedication, design and song list), sticker ownership, and your listening status if you share it. Same Frequency is worked out on your iPhone from the listening your friends already share.")
            } header: {
                Text("Your data")
            }
            .font(.footnote)
            Section {
                Button("Sign out") { confirmSignOut = true }
                Button("Delete account", role: .destructive) { confirmDelete = true }
                    .accessibilityIdentifier("privacy.delete")
            } footer: {
                Text("Deleting removes your profile, connections, notes, gifts and stickers from the server, and the local copy on this iPhone. It can't be undone.")
            }
            if let error { Section { Text(error).foregroundStyle(.red) } }
        }
        .navigationTitle("Privacy")
        .task { await app.social.refreshBlocked() }
        .confirmationDialog("Delete your account? This permanently removes your notes, gifts, stickers and friends. It can't be undone.",
                            isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete account", role: .destructive) {
                Task {
                    do {
                        try await app.social.deleteAccount()
                        app.hasOnboarded = false
                        app.router.sheet = nil
                    } catch {
                        self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't delete the account. Try again."
                    }
                }
            }
        }
        .confirmationDialog("Sign out? In this test version accounts can't be recovered on another device, so you'd start fresh.",
                            isPresented: $confirmSignOut, titleVisibility: .visible) {
            Button("Sign out", role: .destructive) {
                Task {
                    await app.social.signOut()
                    app.hasOnboarded = false
                    app.router.sheet = nil
                }
            }
        }
        .kitSheet()
    }
}

struct AccessibilitySettingsView: View {
    @AppStorage(AppSettingsKeys.hapticsEnabled) private var hapticsEnabled = true
    @AppStorage(AppSettingsKeys.reduceMotion) private var reduceMotion = false

    var body: some View {
        Form {
            Section {
                Toggle("Haptic feedback", isOn: $hapticsEnabled)
                Toggle("Reduce motion", isOn: $reduceMotion)
            } footer: {
                Text("The app also follows the system Reduce Motion, Dynamic Type and VoiceOver settings.")
            }
        }
        .navigationTitle("Accessibility")
        .kitSheet()
    }
}

/// Honest explanation of what WidgetKit allows.
struct FloatingLimitationsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("iOS widgets are always rectangles. Apps cannot make a widget truly transparent or read your wallpaper or the widget's position.")
                Text("RetroTV fakes the floating look: you give it a screenshot of your Home Screen, it saves the exact patch of wallpaper behind the widget, and draws the TV on top. When the patch lines up, the square disappears.")
                Text("What can break the illusion").font(.headline)
                VStack(alignment: .leading, spacing: 8) {
                    bullet("Changing wallpaper, moving the widget, or switching Focus pages with other wallpapers.")
                    bullet("Display Zoom, larger icons or a different iOS layout. Positions are starting estimates and may need calibrating.")
                    bullet("Wallpaper parallax/perspective zoom and the dimmed dark-mode wallpaper shift the background slightly.")
                    bullet("Tinted and Clear Home Screen styles: iOS removes the widget background and recolours the TV. The TV then floats on the real wallpaper, tinted by iOS.")
                    bullet("Rounded widget corners are still clipped by iOS. With a matched crop they are invisible.")
                }
                Text("No private APIs are used, and the widget never animates in the background.")
                    .foregroundStyle(.secondary)
            }
            .padding()
        }
        .navigationTitle("Floating effect")
        .fontDesign(.default)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•")
            Text(text)
        }
    }
}
