import Foundation
import Security

/// Which Claude model analyses photos, and how hard it thinks. Stored in UserDefaults.
enum VisionModel: String, CaseIterable, Identifiable {
    case opus = "claude-opus-5-5"
    case sonnet = "claude-sonnet-5-5"
    case haiku = "claude-haiku-5-5"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .opus: return "Claude Opus 5.5 (le plus précis)"
        case .sonnet: return "Claude Sonnet 5.5 (rapide)"
        case .haiku: return "Claude Haiku 5.5 (très rapide, économique)"
        }
    }

    /// Server-side refusal fallback exists for Opus 5.5 and Sonnet 5.5, not for Haiku 5.5.
    var supportsServerFallback: Bool { self != .haiku }
}

enum VisionSettings {
    private static let modelKey = "vision.model"
    private static let deepKey = "vision.deepAnalysis"

    static var model: VisionModel {
        get { UserDefaults.standard.string(forKey: modelKey).flatMap(VisionModel.init) ?? .opus }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: modelKey) }
    }

    /// false → effort "low" (a few seconds); true → effort "high" (slower, more careful portions).
    static var deepAnalysis: Bool {
        get { UserDefaults.standard.bool(forKey: deepKey) }
        set { UserDefaults.standard.set(newValue, forKey: deepKey) }
    }

    static var apiKey: String? {
        get { KeychainStore.read(account: "anthropic-api-key") }
        set {
            let trimmed = newValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmed.isEmpty {
                KeychainStore.delete(account: "anthropic-api-key")
            } else {
                KeychainStore.write(trimmed, account: "anthropic-api-key")
            }
        }
    }

    static var hasAPIKey: Bool { !(apiKey ?? "").isEmpty }
}

/// Minimal Keychain wrapper (generic password, this device only).
enum KeychainStore {
    private static let service = "CalAi.vision"

    private static func query(_ account: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: account]
    }

    static func read(account: String) -> String? {
        var q = query(account)
        q[kSecReturnData] = true
        q[kSecMatchLimit] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func write(_ value: String, account: String) {
        let data = Data(value.utf8)
        let status = SecItemUpdate(query(account) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var q = query(account)
            q[kSecValueData] = data
            q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(q as CFDictionary, nil)
        }
    }

    static func delete(account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}
