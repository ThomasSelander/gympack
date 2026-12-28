#if os(iOS)
import Foundation
import Security
import WidgetKit

// Egen nøkkelringgruppe for widgeten. Innlogging blir i appens private gruppe.
struct WidgetScore: Codable, Equatable {
    let points: Int
    let goal: Int
    let place: Int
    let members: Int

    private static var query: [String: Any]? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "ScoreAccessGroup") as? String,
              !group.isEmpty else { return nil }
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccessGroup as String: group,
            kSecAttrService as String: "GymPack.score",
            kSecAttrAccount as String: "current"
        ]
    }

    static func read() -> Self? {
        guard var request = query else { return nil }
        request[kSecReturnData as String] = true
        var item: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(Self.self, from: data)
    }

    #if !WIDGET_EXTENSION
    static func publish(_ score: Self?) {
        guard let request = query else { return }
        if let score {
            guard score != read(), let data = try? JSONEncoder().encode(score) else { return }
            let fields: [String: Any] = [kSecValueData as String: data,
                kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
            if SecItemUpdate(request as CFDictionary, fields as CFDictionary) == errSecItemNotFound {
                SecItemAdd(request.merging(fields) { _, new in new } as CFDictionary, nil)
            }
        } else {
            SecItemDelete(request as CFDictionary)
        }
        WidgetCenter.shared.reloadTimelines(ofKind: "GymPackRank")
    }
    #endif
}
#endif
