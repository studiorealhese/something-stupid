import Foundation
import Observation

/// Interactive state of the television. Kept separate from rendering so later
/// phases (now-playing, social) can drive the TV without touching the views.
@Observable
final class TelevisionModel {
    private(set) var openDrawer: DrawerID?
    var isPowerOn: Bool {
        didSet { defaults.set(isPowerOn, forKey: Keys.power) }
    }
    private(set) var knobTurns: Int = 0
    var appearance: TVAppearance = .default

    /// Bumped on every interaction; drives sensory feedback.
    private(set) var feedbackTick: Int = 0

    private let defaults: UserDefaults
    private enum Keys { static let power = "tv.isPowerOn" }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.isPowerOn = defaults.bool(forKey: Keys.power)
    }

    func isOpen(_ drawer: DrawerID) -> Bool { openDrawer == drawer }

    /// Opens a drawer (closing any other) or closes it if already open.
    func toggle(_ drawer: DrawerID) {
        openDrawer = (openDrawer == drawer) ? nil : drawer
        feedbackTick &+= 1
    }

    func closeAllDrawers() {
        guard openDrawer != nil else { return }
        openDrawer = nil
        feedbackTick &+= 1
    }

    func togglePower() {
        isPowerOn.toggle()
        feedbackTick &+= 1
    }

    func turnKnob() {
        knobTurns = (knobTurns + 1) % 8
        feedbackTick &+= 1
    }

    var knobDegrees: Double { Double(knobTurns) * 45 }
}
