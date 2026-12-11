import Foundation
import Security

/// The claude.ai session cookie, kept in the login keychain by Headroom's keychain service
/// (KeychainService/), so macOS doesn't ask again after an update: the item trusts the
/// service, which is the same in every version, not this build of Headroom.
///
/// Up to 3.3.3, Headroom kept the cookie itself, as a keychain item that trusts each build
/// that was allowed to read it. The first read moves that item over: macOS asks one last time,
/// then the service keeps it and the old item is deleted. When the service turns Headroom away
/// (a build not signed with the certificate it expects, see callerRequirement), Headroom keeps
/// the cookie itself as before.
enum CookieStore {
    private static let account = "claude.ai session cookie"
    private static let legacyQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "io.github.videlov.headroom",
        kSecAttrAccount as String: account,
    ]

    static func read() -> String? {
        switch KeychainClient.read(account: account) {
        case .some(.success(let data)):
            return String(data: data, encoding: .utf8)
        case .some(.failure(let error)) where error.status == errSecItemNotFound:
            guard let cookie = legacyRead() else { return nil }
            if KeychainClient.save(account: account, data: Data(cookie.utf8)) == errSecSuccess {
                SecItemDelete(legacyQuery as CFDictionary)
            }
            return cookie
        case .some(.failure):
            return nil
        case nil:
            return legacyRead()
        }
    }

    @discardableResult
    static func save(_ cookie: String) -> Bool {
        let data = Data(cookie.utf8)
        guard let status = KeychainClient.save(account: account, data: data) else {
            return legacySave(data)
        }
        return status == errSecSuccess
    }

    static func delete() {
        KeychainClient.delete(account: account)
        SecItemDelete(legacyQuery as CFDictionary)
    }

    // MARK: Without the service

    private static func legacyRead() -> String? {
        var request = legacyQuery
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func legacySave(_ data: Data) -> Bool {
        let status = SecItemUpdate(legacyQuery as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        guard status == errSecItemNotFound else { return status == errSecSuccess }
        var item = legacyQuery
        item[kSecValueData as String] = data
        item[kSecAttrLabel as String] = "Headroom: claude.ai session cookie"
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }
}

/// Synchronous calls to the keychain service; nil when it can't be reached or turns this
/// build away.
enum KeychainClient {
    static func read(account: String) -> Result<Data, OSStatusError>? {
        var result: Result<Data, OSStatusError>?
        call { service in
            service.read(account: account, interactive: true) { data, status in
                result = data.map { .success($0) } ?? .failure(OSStatusError(status: status))
            }
        }
        return result
    }

    @discardableResult
    static func save(account: String, data: Data) -> OSStatus? {
        var result: OSStatus?
        call { $0.save(account: account, data: data, interactive: true) { result = $0 } }
        return result
    }

    @discardableResult
    static func delete(account: String) -> OSStatus? {
        var result: OSStatus?
        call { $0.delete(account: account, interactive: true) { result = $0 } }
        return result
    }

    /// Runs `body` against a synchronous proxy: its reply has come, or the connection failed,
    /// by the time this returns.
    private static func call(_ body: (KeychainServiceProtocol) -> Void) {
        let connection = NSXPCConnection(serviceName: KeychainServiceInfo.name)
        connection.remoteObjectInterface = NSXPCInterface(with: KeychainServiceProtocol.self)
        connection.resume()
        defer { connection.invalidate() }
        let proxy = connection.synchronousRemoteObjectProxyWithErrorHandler { error in
            NSLog("Headroom: keychain service unavailable: %@", error.localizedDescription)
        }
        guard let service = proxy as? KeychainServiceProtocol else { return }
        body(service)
    }
}

struct OSStatusError: Error, Equatable {
    let status: OSStatus
}
