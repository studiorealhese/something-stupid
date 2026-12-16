import SwiftUI

struct RootView: View {
    @Environment(AppRouter.self) private var router
    @Environment(TelevisionModel.self) private var television
    @Environment(\.accessibilityReduceMotion) private var systemReduceMotion
    @AppStorage(AppSettingsKeys.hapticsEnabled) private var hapticsEnabled = true
    @AppStorage(AppSettingsKeys.reduceMotion) private var appReduceMotion = false

    var body: some View {
        @Bindable var router = router
        ZStack {
            Theme.paper.ignoresSafeArea()

            VStack(spacing: 0) {
                TopBar(
                    onSetup: { router.sheet = .widgetSetup },
                    onSettings: { router.sheet = .settings })
                TVStageView(model: television, reduceMotion: systemReduceMotion || appReduceMotion)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .sensoryFeedback(.impact(weight: .light, intensity: 0.7), trigger: television.feedbackTick) { _, _ in hapticsEnabled }
        .sheet(item: $router.sheet) { sheet in
            switch sheet {
            case .settings:
                SettingsView()
            case .widgetSetup:
                WidgetSetupFlowView()
                    .interactiveDismissDisabled()
            }
        }
    }
}

/// Unobtrusive native controls kept outside the artwork.
private struct TopBar: View {
    var onSetup: () -> Void
    var onSettings: () -> Void

    var body: some View {
        HStack {
            Button(action: onSetup) {
                Label("Widget", systemImage: "square.grid.2x2")
                    .font(.system(.subheadline, design: .rounded).weight(.semibold))
                    .frame(minHeight: 44)
            }
            .accessibilityLabel("Widget setup")
            .accessibilityIdentifier("button.widgetSetup")
            Spacer()
            Button(action: onSettings) {
                Image(systemName: "gearshape")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("button.settings")
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 12)
    }
}

/// Grayscale palette used everywhere outside the artwork.
enum Theme {
    static let paper = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.11, alpha: 1) : UIColor(white: 0.955, alpha: 1) })
    static let ink = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.93, alpha: 1) : UIColor(white: 0.09, alpha: 1) })
    static let softInk = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.65, alpha: 1) : UIColor(white: 0.38, alpha: 1) })
    static let card = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.17, alpha: 1) : UIColor(white: 1.0, alpha: 1) })
    static let rounded = Font.Design.rounded
}
