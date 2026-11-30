import Foundation
import Security

/// Gemini models usable for photo analysis. All are on Google's free tier (each with its own daily
/// quota), so when one runs out the service moves on to the next one in `fallbackChain`.
enum VisionModel: String, CaseIterable, Identifiable {
    case flash = "gemini-3.8-flash"
    case flashLite = "gemini-3.5-flash-lite"
    case flashLiteOld = "gemini-3.1-flash-lite"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .flash: return "Gemini 3.8 Flash (le plus précis)"
        case .flashLite: return "Gemini 3.5 Flash-Lite (rapide)"
        case .flashLiteOld: return "Gemini 3.1 Flash-Lite (le moins cher)"
        }
    }

    /// Lightest thinking level the model accepts ("minimal" is near-off; 3.8 Flash starts at "low").
    var fastThinkingLevel: String { self == .flash ? "low" : "minimal" }

    /// Selected model first, then the others: a 429 on one free quota falls through to the next.
    var fallbackChain: [VisionModel] { [self] + VisionModel.allCases.filter { $0 != self } }
}

enum VisionSettings {
    private static let modelKey = "vision.geminiModel"
    private static let deepKey = "vision.deepAnalysis"
    private static let keyAccount = "gemini-api-key"

    static var model: VisionModel {
        get { UserDefaults.standard.string(forKey: modelKey).flatMap(VisionModel.init) ?? .flash }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: modelKey) }
    }

    /// false → light thinking (fast, cheapest); true → "high" (slower, more careful portions).
    static var deepAnalysis: Bool {
        get { UserDefaults.standard.bool(forKey: deepKey) }
        set { UserDefaults.standard.set(newValue, forKey: deepKey) }
    }

    static var apiKey: String? {
        get { KeychainStore.read(account: keyAccount) }
        set {
            let trimmed = newValue?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if trimmed.isEmpty {
                KeychainStore.delete(account: keyAccount)
            } else {
                KeychainStore.write(trimmed, account: keyAccount)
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
