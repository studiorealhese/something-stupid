import Foundation
import Security

/// Small Codable documents in Application Support (app-private, backed up).
struct JSONFileStore {
    let directory: URL

    static let live: JSONFileStore = {
        let base = (try? FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? FileManager.default.temporaryDirectory
        return JSONFileStore(directory: base.appendingPathComponent("SomethingStupid", isDirectory: true))
    }()

    /// A throwaway store for tests and UI-test launches.
    static func temporary() -> JSONFileStore {
        JSONFileStore(directory: FileManager.default.temporaryDirectory.appendingPathComponent("ss-\(UUID().uuidString)", isDirectory: true))
    }

    func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = try? Data(contentsOf: url(key)) else { return nil }
        return try? Self.decoder.decode(T.self, from: data)
    }

    func save<T: Encodable>(_ value: T, key: String) {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try Self.encoder.encode(value)
            try data.write(to: url(key), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        } catch {
            #if DEBUG
            print("JSONFileStore: could not save \(key): \(error)")
            #endif
        }
    }

    func remove(key: String) {
        try? FileManager.default.removeItem(at: url(key))
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func url(_ key: String) -> URL { directory.appendingPathComponent("\(key).json") }

    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}

/// Generic-password Keychain items for tokens. Accessible after first unlock so
/// background refresh can use them; never synced to iCloud.
struct KeychainStore {
    let service: String

    static let tokens = KeychainStore(service: "com.studiorealhese.retrotv.tokens")

    func data(for account: String) -> Data? {
        var query = baseQuery(account)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    @discardableResult
    func set(_ data: Data, for account: String) -> Bool {
        let query = baseQuery(account)
        let attributes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            var add = query
            add.merge(attributes) { $1 }
            return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
        }
        return status == errSecSuccess
    }

    func remove(_ account: String) {
        SecItemDelete(baseQuery(account) as CFDictionary)
    }

    func load<T: Decodable>(_ type: T.Type, account: String) -> T? {
        guard let data = data(for: account) else { return nil }
        return try? JSONFileStore.decoder.decode(T.self, from: data)
    }

    func save<T: Encodable>(_ value: T, account: String) {
        guard let data = try? JSONFileStore.encoder.encode(value) else { return }
        set(data, for: account)
    }

    private func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }
}

/// Values injected at build time (Codemagic environment variables → Info.plist).
/// Empty values mean the matching service is not configured in this build.
enum AppConfig {
    static var spotifyClientID: String { string("SpotifyClientID") }
    static var supabaseURL: URL? {
        let raw = string("SupabaseURL")
        guard !raw.isEmpty, let url = URL(string: raw), url.scheme == "https" else { return nil }
        return url
    }
    static var supabaseAnonKey: String { string("SupabaseAnonKey") }

    static var isSpotifyConfigured: Bool { !spotifyClientID.isEmpty }
    static var isBackendConfigured: Bool { supabaseURL != nil && !supabaseAnonKey.isEmpty }

    /// UI tests launch with this argument to start from a clean, offline state.
    static var isUITesting: Bool { ProcessInfo.processInfo.arguments.contains("-ui-testing") }

    private static func string(_ key: String) -> String {
        let value = (Bundle.main.object(forInfoDictionaryKey: key) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // An unexpanded build setting means "not set".
        return value.hasPrefix("$(") ? "" : value
    }
}
