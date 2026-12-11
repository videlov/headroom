import Foundation

/// What the keychain service in Contents/XPCServices offers Headroom: generic passwords under
/// the keychain service `KeychainServiceInfo.itemService`, by account. The service is built
/// once and kept signed in Resources/, so its code hash, which the keychain items it creates
/// trust, stays the same in every version of Headroom. Changing this protocol means building
/// a new service (scripts/build-keychain-service.sh), and macOS asks once more for the items.
@objc(HeadroomKeychainProtocol)
protocol KeychainServiceProtocol {
    /// The item's data, or nil and an OSStatus (errSecItemNotFound when there is none).
    /// With `interactive` false, the keychain fails instead of asking the user.
    func read(account: String, interactive: Bool, reply: @escaping (Data?, Int32) -> Void)
    /// Creates or replaces the item; replies with an OSStatus.
    func save(account: String, data: Data, interactive: Bool, reply: @escaping (Int32) -> Void)
    /// Deletes the item; replies with an OSStatus (errSecItemNotFound when there was none).
    func delete(account: String, interactive: Bool, reply: @escaping (Int32) -> Void)
}

enum KeychainServiceInfo {
    /// The XPC service's bundle identifier, which is also its name for NSXPCConnection.
    static let name = "io.github.videlov.headroom.keychain"
    /// The keychain service attribute of the service's items.
    static let itemService = "io.github.videlov.headroom.keychain"
}
