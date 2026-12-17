import SwiftUI

/// Friends: who's listening to what (only friends who chose to share, and
/// only recent readings), "Listening to the same song" when the detector
/// confirms it, and a quick way to send a Drop. Never called a Jam.
struct FriendsTab: View {
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router
    @State private var addOptions = false
    @State private var inviting = false
    @State private var enteringCode = false
    @State private var managing: ManagedFriend?

    struct ManagedFriend: Identifiable { let id: String }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .bottom) {
                    Y2KTitle(title: "Friends", kicker: app.social.isDemoBackend ? "Demo friends" : nil)
                    Button {
                        addOptions = true
                    } label: {
                        Image(systemName: "person.badge.plus").font(.system(size: 17, weight: .bold))
                            .frame(width: 44, height: 44).overlay(Circle().stroke(Y2K.ink, lineWidth: Y2K.line))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Add a friend")
                    .accessibilityIdentifier("friends.add")
                }

                if app.social.connections.isEmpty {
                    emptyState
                } else {
                    TimelineView(.periodic(from: .now, by: 20)) { context in
                        Y2KPanel {
                            ForEach(Array(sortedFriends.enumerated()), id: \.element.id) { index, connection in
                                if index > 0 { Rectangle().fill(Y2K.ink.opacity(0.15)).frame(height: 1) }
                                FriendRow(friend: connection.friend, now: context.date)
                                    .contextMenu {
                                        Button("Manage \(connection.friend.displayName)") { managing = ManagedFriend(id: connection.id) }
                                    }
                            }
                        }
                    }
                }

                ShareListeningRow()
            }
            .padding(20)
        }
        .refreshable { await app.social.refreshAll() }
        .confirmationDialog("Add a friend", isPresented: $addOptions) {
            Button("Invite with a link") { inviting = true }
            Button("Enter a code") { enteringCode = true }
        }
        .sheet(isPresented: $inviting) { InviteView().environment(app) }
        .sheet(isPresented: $enteringCode) { EnterCodeView().environment(app) }
        .sheet(item: $managing) { friend in
            NavigationStack { FriendDetailView(friendID: friend.id) }.environment(app).environment(router)
        }
        .task { await app.social.refreshAll() }
    }

    private var sortedFriends: [Connection] {
        let same = Set(app.sameFrequency.confirmedFriendIDs)
        return app.social.connections.sorted { a, b in
            let sa = same.contains(a.id), sb = same.contains(b.id)
            if sa != sb { return sa }
            let la = listening(a.id) != nil, lb = listening(b.id) != nil
            if la != lb { return la }
            return a.friend.displayName.localizedCaseInsensitiveCompare(b.friend.displayName) == .orderedAscending
        }
    }

    private func listening(_ id: String) -> PlaybackSnapshot? {
        guard let s = app.social.friendListening[id], s.track != nil, s.isPlaying,
              !s.isStale(at: .now, maxAge: ScreenStateBuilder.staleAfter) else { return nil }
        return s
    }

    private var emptyState: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("No friends yet.").font(Y2K.display(22))
            Text("Invite someone with a link. You'll see what they play only if they choose to share it.")
                .font(Y2K.body(15)).foregroundStyle(Y2K.soft)
            Button("Invite a friend") { inviting = true }
                .buttonStyle(.y2k)
                .accessibilityIdentifier("friends.invite")
        }
        .padding(.vertical, 20)
    }
}

private struct FriendRow: View {
    let friend: Profile
    let now: Date
    @Environment(AppModel.self) private var app
    @Environment(AppRouter.self) private var router

    var body: some View {
        HStack(spacing: 12) {
            Text(friend.initial)
                .font(Y2K.display(18))
                .frame(width: 44, height: 44)
                .overlay(Circle().stroke(Y2K.ink, lineWidth: Y2K.line))
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(friend.displayName).font(Y2K.body(16).weight(.heavy)).lineLimit(1)
                    if friend.isDemo { Text("DEMO").font(Y2K.label(9)).padding(.horizontal, 5).overlay(Capsule().stroke(lineWidth: 1)) }
                }
                status
            }
            Spacer(minLength: 8)
            Button {
                router.dropRecipient = friend.id
                router.tab = .drops
            } label: {
                Image(systemName: "shippingbox").font(.system(size: 15, weight: .bold))
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(Y2K.ink)).foregroundStyle(Y2K.paper)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Send \(friend.displayName) a Drop")
            .accessibilityIdentifier("friends.sendDrop")
        }
        .padding(14)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var status: some View {
        let same = app.sameFrequency.confirmedFriendIDs.contains(friend.id)
        if let snapshot = app.social.friendListening[friend.id], let track = snapshot.track,
           snapshot.isPlaying, !snapshot.isStale(at: now, maxAge: ScreenStateBuilder.staleAfter) {
            VStack(alignment: .leading, spacing: 2) {
                if same {
                    Text("♪ LISTENING TO THE SAME SONG").font(Y2K.label(10))
                }
                Text("\(track.title) · \(track.artist)").font(Y2K.body(13)).foregroundStyle(Y2K.soft).lineLimit(1)
            }
        } else {
            Text("Not sharing anything right now").font(Y2K.body(13)).foregroundStyle(Y2K.soft)
        }
    }
}

private struct ShareListeningRow: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Toggle(isOn: Binding(get: { app.social.shareListening }, set: { app.social.shareListening = $0 })) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Share what I'm listening to").font(Y2K.body(15).weight(.bold))
                Text("Friends see the song you're playing on Spotify. Off by default.")
                    .font(Y2K.body(12)).foregroundStyle(Y2K.soft)
            }
        }
        .tint(Y2K.ink)
        .padding(14)
        .overlay(RoundedRectangle(cornerRadius: Y2K.radius).stroke(Y2K.ink, lineWidth: Y2K.line))
        .accessibilityIdentifier("friends.shareListening")
    }
}
