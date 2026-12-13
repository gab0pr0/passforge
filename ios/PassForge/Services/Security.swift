import Foundation
import Security
import LocalAuthentication

enum Keychain {
    static func write(_ key: String, _ value: String) {
        try? writeData(key, value.isEmpty ? nil : Data(value.utf8))
    }

    static func read(_ key: String) -> String? {
        readData(key).flatMap { String(data: $0, encoding: .utf8) }
    }

    /// Guarda datos binarios; `nil` borra la entrada.
    static func writeData(_ key: String, _ value: Data?) throws {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        guard let value, !value.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = value
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        if status != errSecSuccess { throw PassCryptoError.keychain(status) }
    }

    static func readData(_ key: String) -> Data? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data, !d.isEmpty else { return nil }
        return d
    }
}

/// Bloqueo con Face ID / Touch ID / código del iPhone.
@MainActor
final class AppLock: ObservableObject {
    @Published var isUnlocked = false
    @Published var unlockedPrivate: Set<UUID> = []

    var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: "appLockEnabled") }
        set { UserDefaults.standard.set(newValue, forKey: "appLockEnabled"); objectWillChange.send() }
    }

    func authenticate(reason: String = "Desbloquea PassForge") async -> Bool {
        let ctx = LAContext()
        var err: NSError?
        guard ctx.canEvaluatePolicy(.deviceOwnerAuthentication, error: &err) else { return true }
        return (try? await ctx.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason)) ?? false
    }

    func unlockApp() async {
        if !enabled { isUnlocked = true; return }
        isUnlocked = await authenticate()
    }

    func lock() {
        if enabled { isUnlocked = false }
        unlockedPrivate.removeAll()
    }

    func unlock(_ card: PassCard) async -> Bool {
        if !card.isPrivate || unlockedPrivate.contains(card.id) { return true }
        if await authenticate(reason: "Ver \(card.displayTitle)") { unlockedPrivate.insert(card.id); return true }
        return false
    }
}
