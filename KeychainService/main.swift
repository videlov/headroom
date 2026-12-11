import Foundation
import Security

// Headroom's keychain service: an XPC service inside Headroom.app that keeps Headroom's
// secrets in the login keychain. Without an Apple team ID, a keychain item trusts the code
// hash of the program that created it, and every new build of Headroom has a new one, so
// macOS used to ask for the cookie after every update. This service is built and signed once
// (scripts/build-keychain-service.sh) and copied into every build unchanged, so its code
// hash, and with it the items' trust, stays the same.

/// Only Headroom, signed with the certificate this service was signed with, may connect.
let callerRequirement =
    #"identifier "io.github.videlov.headroom" and certificate leaf = H"66bdd82d38d45cacdd844830a35c94026e69df37""#

final class KeychainService: NSObject, KeychainServiceProtocol {
    /// SecKeychainSetUserInteractionAllowed is process-wide, so one call at a time.
    private static let lock = NSLock()

    private func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: KeychainServiceInfo.itemService,
         kSecAttrAccount as String: account]
    }

    private func run<T>(interactive: Bool, _ body: () -> T) -> T {
        Self.lock.lock()
        defer { Self.lock.unlock() }
        SecKeychainSetUserInteractionAllowed(interactive)
        defer { SecKeychainSetUserInteractionAllowed(true) }
        return body()
    }

    func read(account: String, interactive: Bool, reply: @escaping (Data?, Int32) -> Void) {
        var request = query(account)
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = run(interactive: interactive) { SecItemCopyMatching(request as CFDictionary, &result) }
        reply(status == errSecSuccess ? result as? Data : nil, status)
    }

    func save(account: String, data: Data, interactive: Bool, reply: @escaping (Int32) -> Void) {
        let status = run(interactive: interactive) { () -> OSStatus in
            let updated = SecItemUpdate(query(account) as CFDictionary,
                                        [kSecValueData as String: data] as CFDictionary)
            guard updated == errSecItemNotFound else { return updated }
            var item = query(account)
            item[kSecValueData as String] = data
            item[kSecAttrLabel as String] = "Headroom: \(account)"
            return SecItemAdd(item as CFDictionary, nil)
        }
        reply(status)
    }

    func delete(account: String, interactive: Bool, reply: @escaping (Int32) -> Void) {
        reply(run(interactive: interactive) { SecItemDelete(query(account) as CFDictionary) })
    }
}

final class ListenerDelegate: NSObject, NSXPCListenerDelegate {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.setCodeSigningRequirement(callerRequirement)
        connection.exportedInterface = NSXPCInterface(with: KeychainServiceProtocol.self)
        connection.exportedObject = KeychainService()
        connection.resume()
        return true
    }
}

let delegate = ListenerDelegate()
let listener = NSXPCListener.service()
listener.delegate = delegate
listener.resume()
