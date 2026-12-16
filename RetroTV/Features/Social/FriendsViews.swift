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
                        .font(.system(.footnote, design: .rounded)).foregroundStyle(Theme.softInk)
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
                    .font(.system(.footnote, design: .rounded)).foregroundStyle(Theme.softInk)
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

/// "Listen together": honest about what Spotify allows.
struct ListenTogetherView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.openURL) private var openURL
    let channel: Channel

    var body: some View {
        let snapshot = app.social.friendListening[channel.id]
        VStack(alignment: .leading, spacing: 16) {
            HStack { Spacer(); SheetCloseButton() }
            KitHeader(title: "Listen together", subtitle: "You + \(channel.name)")
            if let track = snapshot?.track {
                KitRow(title: track.title, subtitle: track.artist, showsChevron: false)
                Button("Play this song in Spotify") {
                    if let url = track.spotifyURL { openURL(url) }
                }
                .buttonStyle(.kitPrimary)
                .disabled(track.spotifyURL == nil)
                if track.spotifyURL == nil {
                    Text("This is a demo song, so there's nothing to open.").font(.system(.footnote, design: .rounded)).foregroundStyle(Theme.softInk)
                }
            } else {
                KitNotice(text: "\(channel.name) isn't playing anything right now.")
            }
            KitNotice(text: "A real shared session (Spotify Jam) can only be started inside the Spotify app: Spotify has no public Jam API. Start a Jam in Spotify and share its link in a note.")
            Button("Open Spotify") { openURL(URL(string: "spotify:")!) }
                .buttonStyle(.kitSecondary)
            Spacer()
        }
        .padding(20)
        .kitSheet()
    }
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
                        Text("Demo songs").font(.system(.body, design: .rounded).weight(.semibold))
                        Text("When Spotify isn't playing, show three original demo songs with lyrics. Always marked DEMO.")
                            .font(.system(.footnote, design: .rounded)).foregroundStyle(Theme.softInk)
                    }
                }
                Toggle(isOn: Binding(get: { app.social.shareListening }, set: { app.social.shareListening = $0 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Share my listening with friends").font(.system(.body, design: .rounded).weight(.semibold))
                        Text("Sends the song title, artist and artwork link to our server so your friends' TVs can show it.")
                            .font(.system(.footnote, design: .rounded)).foregroundStyle(Theme.softInk)
                    }
                }
                KitNotice(text: "We ask only for read access to what's playing. Your Spotify password never touches this app, and tokens stay in the iPhone's Keychain.")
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
