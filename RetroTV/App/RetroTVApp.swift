import SwiftUI

@main
struct RetroTVApp: App {
    @State private var router = AppRouter()
    @State private var television = TelevisionModel()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(router)
                .environment(television)
                .onOpenURL { url in router.handle(url) }
        }
    }
}

/// App-level navigation. Kept tiny on purpose: one main screen, two sheets.
@Observable
final class AppRouter {
    enum Sheet: String, Identifiable {
        case settings
        case widgetSetup
        var id: String { rawValue }
    }

    var sheet: Sheet?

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
