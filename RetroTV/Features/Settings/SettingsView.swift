import SwiftUI
import WidgetKit

/// Minimal settings. Colour customisation is reserved for a later phase.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    @AppStorage(AppSettingsKeys.hapticsEnabled) private var hapticsEnabled = true
    @AppStorage(AppSettingsKeys.reduceMotion) private var reduceMotion = false
    @State private var configs: [TVWidgetSize: WidgetPlacementConfig] = [:]
    @State private var confirmDelete = false
    @State private var message: String?

    private let store = SharedWidgetStore.live()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Haptic feedback", isOn: $hapticsEnabled)
                    Toggle("Reduce motion", isOn: $reduceMotion)
                } header: {
                    Text("Television")
                } footer: {
                    Text("RetroTV also follows the system Reduce Motion setting.")
                }

                Section {
                    ForEach(TVWidgetSize.allCases) { size in
                        HStack {
                            Text("\(size.displayName) widget")
                            Spacer()
                            if let config = configs[size] {
                                Text(config.slot.label(for: size))
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Not set up").foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Button("Set up or recalibrate…") {
                        router.sheet = .widgetSetup
                    }
                    Button("Delete saved widget wallpaper", role: .destructive) {
                        confirmDelete = true
                    }
                    .disabled(configs.isEmpty)
                } header: {
                    Text("Floating widget")
                } footer: {
                    Text("Recalibrate after changing your wallpaper, moving the widget, or changing Display Zoom, icon size or Home Screen appearance.")
                }

                if !store.isSharedWithWidget {
                    Section {
                        Label("The App Group container is unavailable in this build, so the widget cannot read your settings. Check the App Group capability and signing.", systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                    }
                }

                Section("About") {
                    NavigationLink("How the floating effect works") { FloatingLimitationsView() }
                    LabeledContent("Version", value: Self.versionString)
                    Text("Everything stays on this iPhone. No account, no network.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog("Delete the saved wallpaper crops? Widgets will show a plain background until you set them up again.",
                                isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { deleteAll() }
            }
            .alert("Widget", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
            .onAppear { configs = store.loadConfigs() }
        }
        .fontDesign(.rounded)
        .tint(Theme.ink)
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

    static var versionString: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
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
        .fontDesign(.rounded)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("•")
            Text(text)
        }
    }
}
