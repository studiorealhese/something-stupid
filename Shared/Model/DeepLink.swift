import Foundation

/// URL scheme registered in the app's Info.plist (`retrotv://`).
enum DeepLink: Equatable {
    case television
    case widgetSetup

    static let scheme = "retrotv"
    static let widgetKind = "RetroTVWidget"
    static let lockWidgetKind = "RetroTVLockWidget"

    var url: URL {
        switch self {
        case .television: return URL(string: "retrotv://tv")!
        case .widgetSetup: return URL(string: "retrotv://widget-setup")!
        }
    }

    init?(url: URL) {
        guard url.scheme?.lowercased() == Self.scheme else { return nil }
        switch url.host?.lowercased() ?? "" {
        case "tv", "": self = .television
        case "widget-setup": self = .widgetSetup
        default: return nil
        }
    }
}
