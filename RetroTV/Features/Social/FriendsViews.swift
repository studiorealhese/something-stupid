import AuthenticationServices
import SwiftUI

/// "Your channels": me, then every friend, with what they're playing.
struct FriendsView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var inviting = false
    @State private var enteringCode = false
    @State private var together: Channel?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    KitHeader(title: "Your channels", subtitle: "Tune in to your people.")
                        .listRowBackground(Color.clear)
                }
                if app.social.me == nil {
                    Section { KitNotice(text: "Create your account first (Settings → Friends).").listRowBackground(Color.clear) }
                }
                Section {
                    ForEach(app.channels) { channel in
                        HStack(spacing: 12) {
                            Text(channel.label)
                                .font(.system(.headline, design: .monospaced))
                                .frame(width: 34, height: 34)
                                .background(RoundedRectangle(cornerRadius: 8).stroke(Theme.ink, lineWidth: 1.5))
                            Button {
                                app.selectChannel(channel.id)
                                dismiss()
                            } label: {
                                KitRow(title: channel.isDemo ? "\(channel.name) (demo)" : channel.name, subtitle: channel.status, showsChevron: false)
                            }
                            .buttonStyle(.plain)
                            if app.currentChannel.id == channel.id {
                                Text("ON").font(.system(.caption, design: .monospaced).weight(.bold))
                            }
                            if !channel.isMe {
                                Button { together = channel } label: {
                                    Image(systemName: "headphones")
                                        .font(.system(size: 17, weight: .semibold))
                                        .frame(width: 44, height: 44)
                                        .overlay(Circle().stroke(Theme.ink, lineWidth: 1.5).padding(4))
                                }
                                .buttonStyle(.borderless)
                                .foregroundStyle(Theme.ink)
                                .accessibilityLabel("Listen together")
                                .accessibilityIdentifier("friends.together.\(channel.label)")
                            }
                        }
                        .swipeActions {
                            if !channel.isMe {
                                Button("Listen together") { together = channel }.tint(Theme.ink)
                            }
                        }
                        .contextMenu {
                            if !channel.isMe {
                                Button("Listen together") { together = channel }
                                NavigationLink("Manage friend") { FriendDetailView(friendID: channel.id) }
                            }
                        }
                        .accessibilityIdentifier("channel.\(channel.label)")
                    }
                }
                Section {
                    ForEach(app.social.connections) { connection in
                        NavigationLink {
                            FriendDetailView(friendID: connection.friend.id)
                        } label: {
                            KitRow(title: connection.friend.displayName, subtitle: connection.friend.isDemo ? "Demo friend" : "Connected \(connection.since.formatted(date: .abbreviated, time: .omitted))", showsChevron: false)
                        }
                    }
                } header: {
                    Text("Friends")
                } footer: {
                    if app.social.isDemoBackend {
                        Text("Demo mode: the server isn't connected in this build. Jules and Alex are simulated friends on this iPhone.")
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    Button("Invite a friend") { inviting = true }
                        .buttonStyle(.kitPrimary)
                        .accessibilityIdentifier("friends.invite")
                    Button("I have a code") { enteringCode = true }
                        .buttonStyle(.kitSecondary)
                        .accessibilityIdentifier("friends.enterCode")
                }
                .disabled(app.social.me == nil)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
                .background(Theme.paper)
            }
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
            .refreshable { await app.social.refreshAll() }
            .sheet(isPresented: $inviting) { InviteView() }
            .sheet(isPresented: $enteringCode) { EnterCodeView() }
            .sheet(item: $together) { channel in ListenTogetherView(channel: channel) }
        }
        .kitSheet()
    }
}


struct FriendDetailView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let friendID: String
    @State private var confirmRemove = false
    @State private var confirmBlock = false
    @State private var error: String?

    var body: some View {
        let friend = app.social.friend(friendID)
        VStack(alignment: .leading, spacing: 16) {
            KitHeader(title: friend?.displayName ?? "Friend", subtitle: friend?.isDemo == true ? "Demo friend" : nil)
            Button("Write a note") { app.router.present(.compose(friendID)) }.buttonStyle(.kitPrimary)
            Button("Make a mixtape") { app.router.present(.mixtape(friendID)) }.buttonStyle(.kitSecondary)
            Button("Remove friend") { confirmRemove = true }.buttonStyle(.kitSecondary)
            Button("Block", role: .destructive) { confirmBlock = true }
                .frame(maxWidth: .infinity, minHeight: 44)
            if let error { KitNotice(text: error, tone: .error) }
            Spacer()
        }
        .padding(20)
        .confirmationDialog("Remove \(friend?.displayName ?? "this friend")? You can connect again with a new invitation.", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) { run { try await app.social.removeConnection(friendID) } }
        }
        .confirmationDialog("Block \(friend?.displayName ?? "this person")? They can't invite you, send notes or gifts until you unblock them in Privacy.", isPresented: $confirmBlock, titleVisibility: .visible) {
            Button("Block", role: .destructive) { run { try await app.social.block(friendID) } }
        }
        .kitSheet()
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            do { try await action(); dismiss() } catch { self.error = (error as? LocalizedError)?.errorDescription }
        }
    }
}

/// "Invite a friend": a link to share or a code to read out.
struct InviteView: View {
    @Environment(AppModel.self) private var app
    @State private var invitation: Invitation?
    @State private var error: String?
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack { Spacer(); SheetCloseButton() }
            KitHeader(title: "Invite a friend", subtitle: "Share your channel with someone you love.")
            if let invitation {
                VStack(spacing: 8) {
                    Text(InviteLink.display(invitation.code))
                        .font(.system(size: 34, weight: .bold, design: .monospaced))
                        .accessibilityLabel("Invitation code \(invitation.code.map(String.init).joined(separator: " "))")
                        .accessibilityIdentifier("invite.code")
                    Text("Expires \(invitation.expiresAt.formatted(.relative(presentation: .named)))")
                        .font(.system(.footnote, design: .default)).foregroundStyle(Theme.softInk)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(RoundedRectangle(cornerRadius: 16).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.ink, lineWidth: 1.5))
                ShareLink(item: invitation.shareURL, message: Text("Join my channel on something stupid: code \(InviteLink.display(invitation.code))")) {
                    Text("Share invitation")
                }
                .buttonStyle(.kitPrimary)
                Button(copied ? "Copied ✓" : "Copy link") {
                    UIPasteboard.general.string = invitation.shareURL.absoluteString
                    copied = true
                }
                .buttonStyle(.kitSecondary)
                KitNotice(text: "Your friend opens the link, or enters the code in Friends → I have a code. Each invitation works once.")
            } else if let error {
                KitNotice(text: error, tone: .error)
                Button("Try again") { Task { await create() } }.buttonStyle(.kitPrimary)
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
            Spacer()
        }
        .padding(20)
        .task { await create() }
        .kitSheet()
    }

    private func create() async {
        error = nil
        do { invitation = try await app.social.createInvitation() } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't create an invitation."
        }
    }
}

struct EnterCodeView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var code: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                KitHeader(title: "Enter a code", subtitle: "Paste the link or type the 8-character code.")
                TextField("ABCD-2345", text: $text)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .font(.system(.title2, design: .monospaced))
                    .padding(14)
                    .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.ink, lineWidth: 1.5))
                    .accessibilityIdentifier("code.field")
                Spacer()
                Button("Continue") { code = InviteLink.code(from: text) }
                    .buttonStyle(.kitPrimary)
                    .disabled(InviteLink.code(from: text) == nil)
                    .accessibilityIdentifier("code.continue")
            }
            .padding(20)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { SheetCloseButton() } }
            .navigationDestination(item: $code) { code in InvitationView(code: code, embedded: true) }
        }
        .kitSheet()
    }
}


/// "Invitation": accept or decline.
struct InvitationView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    let code: String
    var embedded = false
    @State private var invitation: Invitation?
    @State private var error: String?
    @State private var isWorking = false
    @State private var accepted: Connection?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !embedded { HStack { Spacer(); SheetCloseButton() } }
            if let accepted {
                KitHeader(title: "You're connected", subtitle: "\(accepted.friend.displayName) is now a channel on your TV.")
                Spacer()
                Button("Tune in") {
                    app.selectChannel(accepted.friend.id)
                    app.router.sheet = nil
                }
                .buttonStyle(.kitPrimary)
            } else if app.social.me == nil {
                KitHeader(title: "Invitation", subtitle: "Create your account first, then the invitation opens automatically.")
                Spacer()
                Button("Close") { dismiss() }.buttonStyle(.kitPrimary)
            } else if let invitation {
                KitHeader(title: "Invitation", subtitle: "\(invitation.inviter.displayName) wants to share their channel with you.")
                Image("envelope_open").resizable().interpolation(.high).scaledToFit().frame(maxWidth: 200).frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
                Text("You'll be able to see what each other is listening to (when sharing is on) and exchange notes and gifts.")
                    .font(.system(.footnote, design: .default)).foregroundStyle(Theme.softInk)
                if let error { KitNotice(text: error, tone: .error) }
                Spacer()
                Button("Accept") { Task { await accept() } }
                    .buttonStyle(.kitPrimary)
                    .disabled(isWorking)
                    .accessibilityIdentifier("invitation.accept")
                Button("Decline") { Task { await decline() } }
                    .buttonStyle(.kitSecondary)
                    .disabled(isWorking)
            } else if let error {
                KitHeader(title: "Invitation", subtitle: nil)
                KitNotice(text: error, tone: .error)
                Spacer()
                Button("Close") { dismiss() }.buttonStyle(.kitPrimary)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .padding(20)
        .task { await load() }
        .kitSheet()
    }

    private func load() async {
        guard app.social.me != nil else { return }
        do { invitation = try await app.social.invitation(code: code) } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "This invitation couldn't be opened."
        }
    }

    private func accept() async {
        isWorking = true
        defer { isWorking = false }
        do {
            accepted = try await app.social.acceptInvitation(code: code)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't accept. Try again."
        }
    }

    private func decline() async {
        isWorking = true
        defer { isWorking = false }
        try? await app.social.declineInvitation(code: code)
        dismiss()
    }
}

/// "Listen together": Same Frequency status, listen along, and real Spotify
/// Jam invites. Spotify has no public Jam API: Same Frequency is our own
/// estimate (same track, same moment, confirmed over several readings), and
/// "Listen along" follows a friend by starting their song on your own Spotify.
struct ListenTogetherView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    @Environment(\.webAuthenticationSession) private var webAuth
    let channel: Channel
    @State private var jamInvite: JamInvite?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let theirs = app.social.friendListening[channel.id]
            let reading = SameFrequencyDetector.compare(mine: app.music.snapshot, theirs: theirs, at: context.date)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack { Spacer(); SheetCloseButton() }
                    KitHeader(title: "Listen together", subtitle: "You + \(channel.name)")
                    statusCard(theirs: theirs, reading: reading)
                    listenAlong(theirs: theirs)
                    jamSection
                    if let track = theirs?.track, let url = track.spotifyURL {
                        Button("Just open their song in Spotify") { openURL(url) }
                            .buttonStyle(.kitSecondary)
                    }
                }
                .padding(20)
            }
        }
        .sheet(item: $jamInvite) { invite in
            ComposeNoteView(initialRecipientID: channel.id, initialText: invite.text).environment(app)
        }
        .kitSheet()
    }

    private func statusCard(theirs: PlaybackSnapshot?, reading: SameFrequencyReading) -> some View {
        let settings = app.sameFrequencySettings
        let session = settings.detectionEnabled ? app.sameFrequency.session(for: channel.id) : nil
        return VStack(alignment: .leading, spacing: 8) {
            if let session, session.confidence.isConfirmed {
                Label(settings.displayLabel, systemImage: "dot.radiowaves.left.and.right").font(.system(.headline, design: .default))
                Text("You and \(channel.name) are on the same song at the same moment (about \(Self.seconds(session.lastDifferenceMs)) apart)\(session.confidence == .strong ? ", across \(session.trackIDs.count) songs" : ""). It's our estimate from what you both share, not an official Spotify Jam.")
            } else if session != nil {
                Label("Tuning in…", systemImage: "antenna.radiowaves.left.and.right").font(.system(.headline, design: .default))
                Text("Same song, same spot. Checking for a few more seconds before your TVs show it.")
            } else if case .drift = reading {
                Label("Same song, different spot", systemImage: "music.note").font(.system(.headline, design: .default))
                Text("Tap Listen along to catch up to \(channel.name).")
            } else if case .match = reading, !settings.detectionEnabled {
                Label("Same song, same spot", systemImage: "music.note").font(.system(.headline, design: .default))
                Text("Same Frequency is off in Settings, so your TVs won't show it.")
            } else {
                if let track = theirs?.track, theirs?.isPlaying == true {
                    Label("\(channel.name) is playing", systemImage: "music.note").font(.system(.headline, design: .default))
                    Text("\(track.title) · \(track.artist)")
                } else {
                    Label("\(channel.name) isn't playing right now", systemImage: "moon.zzz").font(.system(.headline, design: .default))
                }
            }
        }
        .font(.system(.subheadline, design: .default))
        .foregroundStyle(Theme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 18).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(Theme.ink, lineWidth: 2))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("together.status")
    }

    @ViewBuilder
    private func listenAlong(theirs: PlaybackSnapshot?) -> some View {
        let following = app.listeningAlongWith == channel.id
        Text("Listen along").font(.system(.title3, design: .default).weight(.bold))
        Text("Your Spotify follows \(channel.name): same song, same spot, and it keeps up when they skip. Works while this app is open. Needs Spotify Premium.")
            .font(.system(.footnote, design: .default)).foregroundStyle(Theme.softInk)
        if channel.isDemo {
            KitNotice(text: "\(channel.name) is a demo friend, so there's no real Spotify to follow. Invite a real friend to try it.")
        } else if !app.music.isSpotifyConnected {
            Button("Connect Spotify first") { app.router.present(.spotify) }.buttonStyle(.kitPrimary)
        } else if !app.music.canControlPlayback {
            Button("Reconnect Spotify to allow it") {
                Task {
                    app.music.disconnect()
                    await app.music.connect(using: webAuth)
                }
            }
            .buttonStyle(.kitPrimary)
        } else if following {
            Button("Stop listening along") { app.stopListeningAlong() }
                .buttonStyle(.kitSecondary)
                .accessibilityIdentifier("together.stop")
        } else {
            Button("Listen along with \(channel.name)") { Task { await app.startListeningAlong(with: channel.id) } }
                .buttonStyle(.kitPrimary)
                .disabled(theirs?.track == nil)
                .accessibilityIdentifier("together.listenAlong")
        }
        if let message = app.listenAlongMessage { KitNotice(text: message, tone: .error) }
    }

    @ViewBuilder
    private var jamSection: some View {
        Text("Start a real Spotify Jam").font(.system(.title3, design: .default).weight(.bold))
        Text("1. In Spotify, tap the speaker icon → Start a Jam.\n2. Tap Invite → Copy link.\n3. Come back and send it to \(channel.name) in a note.")
            .font(.system(.footnote, design: .default)).foregroundStyle(Theme.softInk)
        HStack(spacing: 10) {
            Button("Open Spotify") { openURL(URL(string: "spotify:")!) }
                .buttonStyle(.kitSecondary)
            Button("Send Jam link") {
                let pasted = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let looksLikeJam = pasted.contains("spotify.link") || pasted.contains("open.spotify.com")
                jamInvite = JamInvite(text: looksLikeJam ? "Join my Jam ♡ \(pasted)\n" : "Join my Jam ♡ (paste the link here)\n")
            }
            .buttonStyle(.kitPrimary)
            .accessibilityIdentifier("together.sendJam")
        }
        Text("When you're both in the Jam, your TVs notice you're on the same frequency and the lyrics line up.")
            .font(.system(.footnote, design: .default)).foregroundStyle(Theme.softInk)
    }
}

extension ListenTogetherView {
    static func seconds(_ ms: Int) -> String {
        ms < 1000 ? "under a second" : String(format: "%.1f s", Double(ms) / 1000)
    }
}

private struct JamInvite: Identifiable {
    let id = UUID()
    var text: String
}

/// "Connect Spotify".
struct SpotifyConnectView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuth
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let music = app.music
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack { Spacer(); SheetCloseButton() }
                KitHeader(title: "Spotify", subtitle: "Show what you're listening to on your TV.")
                switch music.connection {
                case .connected(let name):
                    KitRow(title: "Connected", subtitle: name, showsChevron: false)
                    Button("Disconnect") { music.disconnect() }.buttonStyle(.kitSecondary)
                case .connecting:
                    ProgressView("Connecting…")
                case .notConfigured:
                    KitNotice(text: "Spotify isn't set up in this build yet (no client ID). Demo songs play instead.", tone: .warning)
                case .failed(let message):
                    KitNotice(text: message, tone: .error)
                    connectButton
                case .disconnected:
                    connectButton
                    Button("Not now") { dismiss() }.buttonStyle(.kitSecondary)
                }
                if let error = music.lastError { KitNotice(text: error, tone: .warning) }
                Toggle(isOn: Binding(get: { music.demoMode }, set: { music.demoMode = $0 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Demo songs").font(.system(.body, design: .default).weight(.semibold))
                        Text("When Spotify isn't playing, show three original demo songs with lyrics. Always marked DEMO.")
                            .font(.system(.footnote, design: .default)).foregroundStyle(Theme.softInk)
                    }
                }
                Toggle(isOn: Binding(get: { app.social.shareListening }, set: { app.social.shareListening = $0 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Share my listening with friends").font(.system(.body, design: .default).weight(.semibold))
                        Text("Sends the song title, artist and artwork link to our server so your friends' TVs can show it.")
                            .font(.system(.footnote, design: .default)).foregroundStyle(Theme.softInk)
                    }
                }
                KitNotice(text: "We ask to see what's playing, to start a song only when you tap Play (gifts, listen along), to make private playlists from mixtapes you receive, and to get live song changes from the Spotify app on this iPhone. Music always plays in Spotify. Your Spotify password never touches this app, and tokens stay in the iPhone's Keychain.")
                if music.isSpotifyConnected && (!music.canUseAppRemote || !music.canControlPlayback) {
                    Button("Reconnect to allow new permissions") {
                        Task {
                            music.disconnect()
                            await music.connect(using: webAuth)
                        }
                    }
                    .buttonStyle(.kitSecondary)
                    .accessibilityIdentifier("spotify.reconnect")
                }
                KitNotice(text: "Test version: Spotify only lets up to 5 people added by the developer use a new app. If connecting fails with \"not allowed\", ask to be added.")
            }
            .padding(20)
        }
        .kitSheet()
    }

    private var connectButton: some View {
        Button("Connect Spotify") { Task { await app.music.connect(using: webAuth) } }
            .buttonStyle(.kitPrimary)
            .accessibilityIdentifier("spotify.connect")
    }
}
