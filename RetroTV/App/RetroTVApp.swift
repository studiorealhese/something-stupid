import SwiftUI

@main
struct RetroTVApp: App {
    @State private var app = AppModel.live()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(app.router)
                .environment(app.television)
                .onOpenURL { url in app.handle(url) }
                .task { await app.start() }
        }
        .onChange(of: scenePhase) { _, phase in
            app.setActive(phase == .active)
        }
        .backgroundTask(.appRefresh(AppModel.refreshTaskID)) {
            await app.backgroundRefresh()
        }
    }
}

/// App-level navigation: one main screen and a stack of sheets.
@Observable
final class AppRouter {
    /// The four main destinations of the redesign.
    enum MainTab: String, CaseIterable, Identifiable {
        case home, studio, friends, drops
        var id: String { rawValue }
    }

    var tab: MainTab = .home
    /// Set by Home's "Check Drop": the Drops tab starts a check when it appears.
    var pendingDropCheck = false
    /// Recipient preselected when "Send a Drop" is tapped on a friend.
    var dropRecipient: String?

    enum Sheet: Identifiable, Equatable {
        case settings
        case widgetSetup
        case drawer(DrawerID)
        case invitation(String)
        case studio
        case finish
        case stickers
        case decor
        case channels
        case compose(String?)
        case spotify
        case mixtape(String?)
        case burnCD(String?)

        var id: String {
            switch self {
            case .settings: return "settings"
            case .widgetSetup: return "widgetSetup"
            case .drawer(let d): return "drawer-\(d.rawValue)"
            case .invitation(let code): return "invitation-\(code)"
            case .studio: return "studio"
            case .finish: return "finish"
            case .stickers: return "stickers"
            case .decor: return "decor"
            case .channels: return "channels"
            case .compose(let id): return "compose-\(id ?? "")"
            case .spotify: return "spotify"
            case .mixtape(let id): return "mixtape-\(id ?? "")"
            case .burnCD(let id): return "burnCD-\(id ?? "")"
            }
        }
    }

    var sheet: Sheet?

    func present(_ sheet: Sheet) {
        self.sheet = sheet
    }

    func handle(_ url: URL) {
        guard let link = DeepLink(url: url) else { return }
        switch link {
        case .television: sheet = nil
        case .widgetSetup: sheet = .widgetSetup
        }
    }
}

/// Persisted app preferences (standard UserDefaults; nothing leaves the device).
enum AppSettingsKeys {
    static let hapticsEnabled = "settings.hapticsEnabled"
    static let reduceMotion = "settings.reduceMotion"
}
