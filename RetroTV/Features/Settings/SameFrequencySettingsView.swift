import SwiftUI
import UIKit
import WidgetKit

/// Settings → Same frequency: detection, the TV indicator and alerts.
struct SameFrequencySettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var customLabel = ""

    var body: some View {
        let settings = Binding(get: { app.sameFrequencySettings }, set: { app.sameFrequencySettings = $0 })
        Form {
            Section {
                Toggle("Notice when we're in sync", isOn: settings.detectionEnabled)
                    .accessibilityIdentifier("sameFrequency.detection")
            } footer: {
                Text("Compares the song you're playing with what your friends share: same song, both playing, within 5 seconds of each other, checked a few times before it counts. It's our own estimate; Spotify doesn't tell apps about Jams.")
            }
            Section("On the TV and widget") {
                Toggle("Show the indicator", isOn: settings.showIndicator)
                    .accessibilityIdentifier("sameFrequency.indicator")
                SharedListeningBadgeView(badge: SharedListeningBadge(text: app.sameFrequencySettings.displayLabel,
                                                                     style: app.sameFrequencySettings.style), light: false)
                    .frame(height: 40)
                    .padding(.leading, -26)
                    .padding(.top, -16)
                    .listRowBackground(Color.white)
                    .accessibilityHidden(true)
                ForEach(SameFrequencySettings.presets, id: \.self) { preset in
                    Button {
                        app.sameFrequencySettings.label = preset
                        customLabel = ""
                    } label: {
                        HStack {
                            Text(preset).foregroundStyle(Theme.ink)
                            Spacer()
                            if app.sameFrequencySettings.label == preset { Image(systemName: "checkmark") }
                        }
                    }
                }
                TextField("Your own words", text: $customLabel)
                    .onSubmit { applyCustom() }
                    .onChange(of: customLabel) { _, _ in applyCustom() }
                    .accessibilityIdentifier("sameFrequency.customLabel")
                Picker("Style", selection: settings.style) {
                    ForEach(SharedListeningBadge.Style.allCases) { Text($0.displayName).tag($0) }
                }
            }
            .disabled(!app.sameFrequencySettings.detectionEnabled)
            Section {
                Toggle("Same frequency alerts", isOn: settings.alertsEnabled)
                    .accessibilityIdentifier("sameFrequency.alerts")
            } footer: {
                Text("A short banner (or a notification if the app is in the background) when you and a friend start listening together. At most one every 20 minutes per friend. Notes and gifts aren't affected.")
            }
            .disabled(!app.sameFrequencySettings.detectionEnabled)
            Section("Right now") {
                let ids = app.sameFrequency.confirmedFriendIDs
                if !app.sameFrequencySettings.detectionEnabled {
                    Text("Off").foregroundStyle(.secondary)
                } else if ids.isEmpty {
                    Text("Nobody on your frequency at the moment.").foregroundStyle(.secondary)
                } else {
                    ForEach(ids, id: \.self) { id in
                        LabeledContent(app.social.friend(id)?.displayName ?? "Friend",
                                       value: app.sameFrequency.session(for: id)?.confidence.displayName ?? "")
                    }
                }
            }
        }
        .navigationTitle("Same frequency")
        .onAppear {
            let label = app.sameFrequencySettings.label
            customLabel = SameFrequencySettings.presets.contains(label) ? "" : label
        }
        .kitSheet()
    }

    private func applyCustom() {
        let trimmed = String(customLabel.trimmingCharacters(in: .whitespacesAndNewlines).prefix(SameFrequencySettings.maxLabelLength))
        guard !trimmed.isEmpty else { return }
        app.sameFrequencySettings.label = trimmed
    }
}

/// Settings → Diagnostics: numbers for testing on a real iPhone.
struct DiagnosticsView: View {
    @Environment(AppModel.self) private var app
    @State private var samples: [WidgetDiagnostics.Sample] = []
    @State private var builds: [WidgetDiagnostics.Build] = []
    @State private var requests: [Date] = []

    private let store = SharedWidgetStore.live()

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            Form {
                widgetSection
                sameFrequencySection(at: context.date)
                spotifySection
            }
        }
        .navigationTitle("Diagnostics")
        .onAppear(perform: reload)
        .refreshable { reload() }
        .kitSheet()
    }

    @ViewBuilder
    private var widgetSection: some View {
        Section {
            Button("Ping the widget") {
                app.widgetPing = .now
            }
            .accessibilityIdentifier("diagnostics.ping")
            if let ping = app.widgetPing {
                LabeledContent("Last ping", value: ping.formatted(date: .omitted, time: .standard))
            }
            let latencies = samples.map(\.latency)
            LabeledContent("Reload requests", value: "\(requests.count)")
            LabeledContent("Timeline builds", value: "\(builds.count)")
            if let median = WidgetDiagnostics.median(latencies) {
                LabeledContent("Median request → build", value: String(format: "%.1f s", median))
                LabeledContent("Slowest", value: String(format: "%.1f s", latencies.max() ?? 0))
            }
            ForEach(samples.suffix(8).reversed(), id: \.self) { sample in
                LabeledContent("\(sample.family) · \(sample.builtAt.formatted(date: .omitted, time: .standard))",
                               value: String(format: "%.1f s", sample.latency))
                    .font(.footnote)
            }
            Button("Refresh numbers") { reload() }
            Button("Clear log", role: .destructive) {
                WidgetDiagnostics.clear(in: store)
                reload()
            }
        } header: {
            Text("Widget refresh")
        } footer: {
            Text("Tap Ping, go to the Home Screen and note when the time stamp appears on the widget. The app logs when it asked for a reload and the widget logs when iOS let it rebuild. iOS decides the timing and limits how often widgets refresh, so expect seconds to minutes.")
        }
    }

    @ViewBuilder
    private func sameFrequencySection(at date: Date) -> some View {
        Section("Same frequency") {
            let mine = app.music.snapshot
            LabeledContent("My reading", value: mine.map { "\(Int(date.timeIntervalSince($0.capturedAt))) s old" } ?? "none")
            ForEach(app.social.connections) { connection in
                let id = connection.friend.id
                let theirs = app.social.friendListening[id]
                let reading = SameFrequencyDetector.compare(mine: mine, theirs: theirs, at: date)
                VStack(alignment: .leading, spacing: 2) {
                    Text(connection.friend.displayName).font(.body.weight(.semibold))
                    Text("Now: \(Self.describe(reading)) · their report \(theirs.map { "\(Int(date.timeIntervalSince($0.capturedAt))) s old" } ?? "none")")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let session = app.sameFrequency.session(for: id) {
                        Text("Session: \(session.confidence.displayName) · \(session.observations) checks · \(session.friendReports) reports · \(session.trackIDs.count) song(s)")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var spotifySection: some View {
        Section("Spotify") {
            NavigationLink("Spotify log") { SpotifyLogView() }
                .accessibilityIdentifier("diagnostics.spotifyLog")
            LabeledContent("Account", value: app.music.isSpotifyConnected ? "connected" : "not connected")
            LabeledContent("Live updates (App Remote)", value: Self.remoteStatus(app.music))
            if let track = app.music.snapshot?.track, app.music.snapshot?.source == .spotify {
                LabeledContent("Now", value: "\(track.title) · \(track.artist)")
                LabeledContent("Track ID", value: track.id).font(.footnote.monospaced())
                LabeledContent("State", value: (app.music.snapshot?.isPlaying ?? false) ? "playing" : "paused")
                LabeledContent("Artwork", value: track.artworkURL == nil ? "not yet" : "yes")
            } else {
                LabeledContent("Now", value: "nothing from Spotify")
            }
            if let context = app.music.contextURI {
                LabeledContent("Playing from", value: context).font(.footnote.monospaced())
            }
            LabeledContent("Track changes seen", value: "\(app.music.trackChangeCount)")
            if let change = app.music.lastTrackChange {
                LabeledContent("Last change", value: "\(change.at.formatted(date: .omitted, time: .standard)) · \(change.via)")
            }
            DeviceListRow()
            LabeledContent("Polling every", value: String(format: "%.0f s", app.music.pollInterval))
            LabeledContent("Last reading", value: app.music.lastPollAt?.formatted(date: .omitted, time: .standard) ?? "–")
            LabeledContent("Rate limits hit", value: "\(app.music.rateLimitCount)")
            if let last = app.music.lastRateLimit {
                let title: String = last.quota ? "Quota used up" : "Last 429"
                LabeledContent(title,
                               value: "\(last.at.formatted(date: .omitted, time: .standard)) · wait \(Int(last.retryAfter)) s")
            }
            LabeledContent("Friends refresh every", value: String(format: "%.0f s", app.social.pollInterval))
            VStack(alignment: .leading, spacing: 4) {
                Text("Permissions granted")
                let granted = app.music.grantedScopes
                ForEach(SpotifyConfig.scopes, id: \.self) { scope in
                    Label(scope, systemImage: granted.contains(scope) ? "checkmark.circle.fill" : "xmark.circle")
                        .font(.footnote)
                }
            }
        }
    }

    @MainActor
    static func remoteStatus(_ music: MusicModel) -> String {
        if !SpotifyRemote.isSDKAvailable { return "SDK missing from build" }
        if !SpotifyRemote.isSpotifyInstalled { return "Spotify app not installed" }
        if music.isRemoteConnected { return "connected" }
        if music.isSpotifyConnected && !music.canUseAppRemote { return "reconnect Spotify to allow" }
        return "off (Spotify not running here)"
    }

    static func describe(_ reading: SameFrequencyReading) -> String {
        switch reading {
        case .match(let ms, _): return "in sync (\(ms) ms apart)"
        case .drift(let ms): return "same song, \(ms / 1000) s apart"
        case .differentTrack: return "different songs"
        case .notPlaying: return "not both playing"
        case .noData: return "no data"
        }
    }

    private func reload() {
        requests = WidgetDiagnostics.requests(in: store)
        builds = WidgetDiagnostics.builds(in: store)
        samples = WidgetDiagnostics.samples(requests: requests, builds: builds)
    }
}

/// Diagnostics: which Spotify devices the Web API can see right now.
struct DeviceListRow: View {
    @Environment(AppModel.self) private var app
    @State private var devices: [SpotifyAPI.Device]?
    @State private var error: String?
    @State private var loading = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button(loading ? "Looking…" : "List my Spotify devices") {
                Task {
                    loading = true
                    defer { loading = false }
                    do {
                        devices = try await app.music.listDevices()
                        error = nil
                    } catch {
                        self.error = (error as? LocalizedError)?.errorDescription ?? "\(error)"
                    }
                }
            }
            .disabled(loading || !app.music.isSpotifyConnected)
            if let devices {
                if devices.isEmpty {
                    Text("None. Open Spotify on any device and play something for a second.").font(.footnote).foregroundStyle(.secondary)
                }
                ForEach(devices, id: \.identifier) { device in
                    Text("\(device.is_active ? "▶︎ " : "")\(device.name) · \(device.type)\(device.is_restricted == true ? " · restricted" : "")")
                        .font(.footnote)
                }
            }
            if let error { Text(error).font(.footnote).foregroundStyle(.red) }
        }
    }
}

/// Settings → Diagnostics → Spotify log: what the integration did, for
/// debugging on a real iPhone. Contains no tokens.
struct SpotifyLogView: View {
    @State private var entries: [SpotifyLog.Entry] = []

    var body: some View {
        List {
            Section {
                ShareLink(item: SpotifyLog.shared.exportText) { Label("Share log", systemImage: "square.and.arrow.up") }
                Button("Copy log") { UIPasteboard.general.string = SpotifyLog.shared.exportText }
                Button("Clear log", role: .destructive) {
                    SpotifyLog.shared.clear()
                    entries = []
                }
            } footer: {
                Text("Endpoints, status codes, Spotify IDs and what the app decided. Never tokens or passwords.")
            }
            Section("Newest first") {
                if entries.isEmpty { Text("Nothing logged yet.").foregroundStyle(.secondary) }
                ForEach(entries.reversed()) { entry in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(entry.at.formatted(date: .omitted, time: .standard)) · \(entry.category)")
                            .font(.caption.monospaced()).foregroundStyle(.secondary)
                        Text(entry.message).font(.footnote.monospaced()).textSelection(.enabled)
                    }
                }
            }
        }
        .navigationTitle("Spotify log")
        .onAppear { entries = SpotifyLog.shared.entries }
        .refreshable { entries = SpotifyLog.shared.entries }
    }
}
