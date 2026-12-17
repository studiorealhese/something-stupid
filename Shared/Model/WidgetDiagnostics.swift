import Foundation

/// Measures how long the Home Screen widget takes to pick up a change, on a
/// real iPhone. The app logs each reload request; the widget logs each time
/// WidgetKit asks it for a timeline. Two files, so the two processes never
/// write the same one.
///
///   RetroTV/widget-reload-requests.json  – written by the app
///   RetroTV/widget-timeline-builds.json  – written by the widget
///
/// WidgetKit doesn't report when a timeline is actually drawn on screen, so
/// "build" time is the closest measurable point; the ping stamp drawn on the
/// widget lets a person confirm the on-screen moment by eye.
enum WidgetDiagnostics {
    struct Build: Codable, Hashable {
        var builtAt: Date
        var family: String
        /// `WidgetState.updatedAt` of the state the widget read.
        var stateUpdatedAt: Date?
        /// The ping the widget saw, if any.
        var ping: Date?
    }

    struct Sample: Hashable {
        var requestedAt: Date
        var builtAt: Date
        var family: String
        var latency: TimeInterval { builtAt.timeIntervalSince(requestedAt) }
    }

    static let requestsFile = "widget-reload-requests.json"
    static let buildsFile = "widget-timeline-builds.json"
    static let keep = 40

    static func recordReloadRequest(in store: SharedWidgetStore, at date: Date = .now) {
        var list = load([Date].self, file: requestsFile, in: store) ?? []
        list.append(date)
        save(Array(list.suffix(keep)), file: requestsFile, in: store)
    }

    static func recordBuild(_ build: Build, in store: SharedWidgetStore) {
        var list = load([Build].self, file: buildsFile, in: store) ?? []
        list.append(build)
        save(Array(list.suffix(keep)), file: buildsFile, in: store)
    }

    static func requests(in store: SharedWidgetStore) -> [Date] { load([Date].self, file: requestsFile, in: store) ?? [] }
    static func builds(in store: SharedWidgetStore) -> [Build] { load([Build].self, file: buildsFile, in: store) ?? [] }

    /// Pairs each build with the latest reload request before it (within 15 min).
    static func samples(requests: [Date], builds: [Build]) -> [Sample] {
        let sorted = requests.sorted()
        return builds.compactMap { build in
            guard let request = sorted.last(where: { $0 <= build.builtAt }),
                  build.builtAt.timeIntervalSince(request) <= 15 * 60 else { return nil }
            return Sample(requestedAt: request, builtAt: build.builtAt, family: build.family)
        }
    }

    static func median(_ values: [TimeInterval]) -> TimeInterval? {
        guard !values.isEmpty else { return nil }
        let s = values.sorted()
        return s.count % 2 == 1 ? s[s.count / 2] : (s[s.count / 2 - 1] + s[s.count / 2]) / 2
    }

    static func clear(in store: SharedWidgetStore) {
        for file in [requestsFile, buildsFile] {
            try? FileManager.default.removeItem(at: store.directory.appendingPathComponent(file))
        }
    }

    private static func load<T: Decodable>(_ type: T.Type, file: String, in store: SharedWidgetStore) -> T? {
        guard let data = try? Data(contentsOf: store.directory.appendingPathComponent(file)) else { return nil }
        // Default date encoding keeps sub-second precision.
        let decoder = JSONDecoder()
        return try? decoder.decode(T.self, from: data)
    }

    private static func save<T: Encodable>(_ value: T, file: String, in store: SharedWidgetStore) {
        let encoder = JSONEncoder()
        guard let data = try? encoder.encode(value) else { return }
        try? FileManager.default.createDirectory(at: store.directory, withIntermediateDirectories: true)
        try? data.write(to: store.directory.appendingPathComponent(file), options: .atomic)
    }
}
