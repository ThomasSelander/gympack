import CryptoKit
import Foundation
import Security

/// Brukes kun fra GymAPI. Passord og invitasjonskoder skal aldri lagres.
struct Login: Codable, Sendable {
    let uid: String
    let access: String
    let refresh: String
    let expires: Date
    let cacheKey: Data

    init(answer: JSON, previous: Login? = nil) throws {
        let fields = answer.object
        let id = fields["user"]?.object["id"]?.string ?? ""
        guard let uuid = UUID(uuidString: id),
            let access = fields["access_token"]?.string, !access.isEmpty,
            let refresh = fields["refresh_token"]?.string, !refresh.isEmpty,
            let lifetime = fields["expires_in"]?.double, lifetime > 0
        else {
            throw APIError.invalidResponse
        }
        self.uid = uuid.uuidString.lowercased()
        if let previous, uid != previous.uid { throw APIError.expired }
        self.access = access
        self.refresh = refresh
        self.expires = Date().addingTimeInterval(lifetime)
        self.cacheKey = previous?.cacheKey ?? SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
    }
}

protocol LoginStore: Sendable {
    func read() throws -> Login?
    func write(_ value: Login?) throws
}

struct DeviceKeychain: LoginStore {
    let project: String

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "GymPack") + ".login",
            kSecAttrAccount as String: project,
            kSecAttrSynchronizable as String: false,
            kSecUseDataProtectionKeychain as String: true,
        ]
    }

    func read() throws -> Login? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(request as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data,
            let login = try? JSONDecoder().decode(Login.self, from: data)
        else {
            throw APIError.keychain
        }
        return login
    }

    func write(_ value: Login?) throws {
        guard let value else {
            let status = SecItemDelete(query as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { throw APIError.keychain }
            return
        }
        let attributes =
            [
                kSecValueData as String: try JSONEncoder().encode(value),
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            ] as [String: Any]
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { _, rhs in rhs } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw APIError.keychain }
    }
}

/// Kun egen treningslogg, egen profil og sesongregler. Ingen bilder eller data fra andre medlemmer.
struct OfflineLog: Codable {
    let savedAt: Date
    let docs: [Doc]

    init(_ docs: [Doc], owner: String, now: Date = Date()) {
        savedAt = now
        self.docs = docs.compactMap { doc in
            guard Self.includes(doc.path, owner: owner) else { return nil }
            var local = doc
            local.data.removeValue(forKey: "profilePhoto")
            return local
        }
    }

    static func includes(_ path: String, owner: String) -> Bool {
        path == "players/\(owner)" || path == "config/season" || path.hasPrefix("workouts/\(owner)/items/")
    }

    func save(to url: URL, login: Login) throws {
        let data = try JSONEncoder().encode(self)
        let sealed = try AES.GCM.seal(data, using: SymmetricKey(data: login.cacheKey))
        guard let combined = sealed.combined else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
            try combined.write(to: url, options: [.atomic, .completeFileProtection])
        #else
            // macOS-testene kjører også på låst skjerm. Innholdet er fortsatt kryptert.
            try combined.write(to: url, options: .atomic)
        #endif
    }

    static func read(from url: URL, login: Login) throws -> [Doc]? {
        let sealed = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        let data = try AES.GCM.open(sealed, using: SymmetricKey(data: login.cacheKey))
        let log = try JSONDecoder().decode(Self.self, from: data)
        guard Date().timeIntervalSince(log.savedAt) < 7 * 86_400 else { return nil }
        return log.docs
    }
}
