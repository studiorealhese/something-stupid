import SwiftUI
import AuthenticationServices
import UserNotifications

/// Welcome → Make it yours → Your name. Spotify and notifications are optional.
struct OnboardingView: View {
    @Environment(AppModel.self) private var app
    @State private var step = 0

    var body: some View {
        VStack(spacing: 0) {
            switch step {
            case 0: WelcomeStep(onStart: { step = 1 }, onExisting: { step = 3 })
            case 1: PermissionsStep(onContinue: { step = 2 })
            case 2: AccountStep()
            default: ExistingAccountStep(onBack: { step = 0 }, onCreate: { step = 1 })
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 16)
        .animation(.easeInOut(duration: 0.2), value: step)
    }
}

private struct WelcomeStep: View {
    var onStart: () -> Void
    var onExisting: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            VStack(spacing: 22) {
                Image("brand_monogram")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 150, height: 150)
                    .accessibilityHidden(true)
                Image("brand_wordmark")
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(maxWidth: 300)
                    .accessibilityLabel("Something Stupid")
                    .accessibilityAddTraits(.isHeader)
                Text("A tiny TV for the people you care about.")
                    .font(.body)
                    .foregroundStyle(Theme.softInk)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12)
            Spacer()
            Button("Get started", action: onStart)
                .buttonStyle(.kitPrimary)
                .accessibilityIdentifier("onboarding.start")
            Button("I already have an account", action: onExisting)
                .buttonStyle(.kitSecondary)
                .padding(.top, 10)
        }
    }
}

private struct PermissionsStep: View {
    @Environment(AppModel.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var notificationsOn = false
    var onContinue: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            KitHeader(title: "Make it yours", subtitle: "You decide what to share.")
                .padding(.top, 24)
            VStack(spacing: 0) {
                Button {
                    Task { await app.music.connect(using: webAuth) }
                } label: {
                    KitRow(title: "Music", subtitle: musicSubtitle)
                }
                .disabled(!AppConfig.isSpotifyConfigured || app.music.isSpotifyConnected)
                Divider()
                KitRow(title: "Photos", subtitle: "Only the photos and videos you pick are used, and they stay on this iPhone.", showsChevron: false)
                Divider()
                Toggle(isOn: Binding(get: { notificationsOn }, set: { on in
                    notificationsOn = on
                    if on { Task { await requestNotifications() } }
                })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Notifications").font(.system(.body, design: .default).weight(.semibold))
                        Text("Know when someone leaves a note").font(.system(.footnote, design: .default)).foregroundStyle(Theme.softInk)
                    }
                }
                .frame(minHeight: 52)
                Divider()
                Toggle(isOn: Binding(get: { app.social.shareListening }, set: { app.social.shareListening = $0 })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Share my listening").font(.system(.body, design: .default).weight(.semibold))
                        Text("Connected friends can see the song on your channel. Off by default.")
                            .font(.system(.footnote, design: .default)).foregroundStyle(Theme.softInk)
                    }
                }
                .frame(minHeight: 52)
            }
            .padding(.top, 20)
            Spacer()
            Button("Continue", action: onContinue)
                .buttonStyle(.kitPrimary)
                .accessibilityIdentifier("onboarding.permissionsContinue")
        }
    }

    private var musicSubtitle: String {
        if !AppConfig.isSpotifyConfigured { return "Spotify isn't set up in this build yet: demo songs play instead." }
        switch app.music.connection {
        case .connected(let name): return "Connected as \(name)"
        case .connecting: return "Connecting…"
        case .failed(let message): return message
        default: return "Connect Spotify when ready"
        }
    }

    private func requestNotifications() async {
        let granted = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        notificationsOn = granted
    }
}

private struct AccountStep: View {
    @Environment(AppModel.self) private var app
    @State private var name = ""
    @State private var isWorking = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            KitHeader(title: "What should friends call you?", subtitle: "This name appears on your channel and your notes.")
                .padding(.top, 24)
            TextField("Your name", text: $name)
                .textContentType(.nickname)
                .submitLabel(.done)
                .focused($focused)
                .font(.system(.title3, design: .default))
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Theme.ink, lineWidth: 1.5))
                .accessibilityIdentifier("onboarding.name")
            if app.social.isDemoBackend {
                KitNotice(text: "The server isn't connected in this build, so your account and friends stay on this iPhone (demo mode).")
            } else {
                KitNotice(text: "No email or password needed. Your account is tied to this iPhone.")
            }
            if let error { KitNotice(text: error, tone: .error) }
            Spacer()
            Button {
                Task { await create() }
            } label: {
                if isWorking { ProgressView().tint(Theme.paper) } else { Text("Continue") }
            }
            .buttonStyle(.kitPrimary)
            .disabled(SocialRules.validateDisplayName(name) == nil || isWorking)
            .accessibilityIdentifier("onboarding.create")
        }
        .onAppear { focused = true }
    }

    private func create() async {
        isWorking = true
        defer { isWorking = false }
        do {
            try await app.social.signUp(displayName: name)
            withAnimation { app.hasOnboarded = true }
            app.syncWidget(renderSnapshots: true)
            if let code = app.social.pendingInviteCode { app.router.present(.invitation(code)) }
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't create your account. Try again."
        }
    }
}

private struct ExistingAccountStep: View {
    var onBack: () -> Void
    var onCreate: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            KitHeader(title: "Welcome back", subtitle: nil)
                .padding(.top, 24)
            Text("In this test version your account lives on the iPhone where you created it. If you reinstalled the app or switched phones, create a new account and ask your friends to send you a new invitation.")
                .font(.system(.body, design: .default))
                .foregroundStyle(Theme.ink)
            Spacer()
            Button("Create an account", action: onCreate).buttonStyle(.kitPrimary)
            Button("Back", action: onBack).buttonStyle(.kitSecondary)
        }
    }
}
