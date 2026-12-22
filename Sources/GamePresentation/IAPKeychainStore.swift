// Decision 1825 (first written for decision 1791): the Keychain behind
// `AppStoreIAPCoordinator`, in two layers so that its rules run in the
// package's tests:
//
// 1. `IAPKeychainStore`: which items there are, how each is protected, and how
//    an item an earlier build wrote is brought over. Pure Foundation.
// 2. `IAPSystemKeychainItems`: the `SecItem` calls themselves, compiled only
//    where the Security framework is.
//
// `IAPKeychainIO` is what the coordinator calls: it runs the store's blocking
// calls one at a time on a queue of their own, off the main thread.

import Foundation
#if canImport(Security)
import Security
#endif

// MARK: - Items

/// When an item can be read, and whether it may leave the device.
public enum IAPKeychainAccessibility: Sendable, Equatable {
    /// `kSecAttrAccessibleAfterFirstUnlock`: goes with a backup restored to
    /// another device. An item that syncs through iCloud Keychain needs it.
    case afterFirstUnlock
    /// `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`: readable at the
    /// same times, and never moved to another device.
    case afterFirstUnlockThisDeviceOnly
}

/// One generic password item.
public struct IAPKeychainItemID: Sendable, Hashable {
    public let service: String
    public let account: String
    public let synchronizable: Bool

    public init(service: String, account: String, synchronizable: Bool) {
        self.service = service
        self.account = account
        self.synchronizable = synchronizable
    }
}

/// The `OSStatus` values the store tells apart, by the system's own numbers.
public enum IAPKeychainStatus {
    public static let success: Int32 = 0
    public static let duplicateItem: Int32 = -25299
    public static let itemNotFound: Int32 = -25300
    public static let missingEntitlement: Int32 = -34018
}

public enum IAPKeychainCopyResult: Sendable, Equatable {
    /// `accessibility` is `nil` for one this app never sets.
    case found(Data, accessibility: IAPKeychainAccessibility?)
    case failed(status: Int32)
}

/// The Keychain's own calls. Each answers with a status and blocks its caller.
public protocol IAPKeychainItemsProtocol: Sendable {
    func copy(_ item: IAPKeychainItemID) -> IAPKeychainCopyResult
    /// Changes the item in place; with no `data` only how it is protected.
    func update(_ item: IAPKeychainItemID, data: Data?, accessibility: IAPKeychainAccessibility) -> Int32
    func add(_ item: IAPKeychainItemID, data: Data, accessibility: IAPKeychainAccessibility) -> Int32
}

// MARK: - Store

/// The coordinator's two items (`iap.freeMap.v1` and `iap.coordinatorState.v1`),
/// with no personal data:
/// - a key in `synchronizableKeys` (the free starter region) syncs through
///   iCloud Keychain, so it survives a reinstall and reaches the player's
///   other devices;
/// - any other (the purchase ledger) stays on this device: it neither syncs nor
///   goes along with a backup restored to another one, where the store is asked
///   again instead.
///
/// Builds before decision 1825 wrote the ledger without `ThisDeviceOnly`. Such
/// an item is read as it is and its protection changed in place, so nothing is
/// ever deleted on the way; one that cannot be changed yet is tried again at
/// the next read or write.
///
/// Any read failure other than "not found" throws, so the coordinator reports
/// `.storageUnavailable` and never overwrites state it has not seen.
public struct IAPKeychainStore: IAPKeychainStoreProtocol {
    public enum KeychainError: Error, Equatable {
        case unhandledStatus(Int32)
    }

    private let service: String
    private let synchronizableKeys: Set<String>
    private let items: any IAPKeychainItemsProtocol
    private let fallsBackToLocalItems: Bool

    /// `fallsBackToLocalItems`: keep a syncing key on the device where the
    /// Keychain refuses to sync for want of an entitlement (a Debug build on
    /// the Simulator).
    public init(service: String, synchronizableKeys: Set<String>, items: any IAPKeychainItemsProtocol, fallsBackToLocalItems: Bool = false) {
        self.service = service
        self.synchronizableKeys = synchronizableKeys
        self.items = items
        self.fallsBackToLocalItems = fallsBackToLocalItems
    }

    public func readData(forKey key: String) throws -> Data? {
        var item = item(forKey: key)
        var result = items.copy(item)
        if item.synchronizable, fallsBackToLocalItems, result == .failed(status: IAPKeychainStatus.missingEntitlement) {
            item = localItem(forKey: key)
            result = items.copy(item)
        }
        switch result {
        case .found(let data, let accessibility):
            let wanted = self.accessibility(forKey: key)
            if wanted == .afterFirstUnlockThisDeviceOnly, accessibility != wanted {
                // Refused, it stays as it was, and was read all the same.
                _ = items.update(item, data: nil, accessibility: wanted)
            }
            return data
        case .failed(status: IAPKeychainStatus.itemNotFound):
            return nil
        case .failed(let status):
            throw KeychainError.unhandledStatus(status)
        }
    }

    public func writeData(_ data: Data, forKey key: String) throws {
        let item = item(forKey: key)
        let accessibility = accessibility(forKey: key)
        var status = upsert(data, item, accessibility)
        if item.synchronizable, fallsBackToLocalItems, status == IAPKeychainStatus.missingEntitlement {
            status = upsert(data, localItem(forKey: key), accessibility)
        }
        guard status == IAPKeychainStatus.success else { throw KeychainError.unhandledStatus(status) }
    }

    private func item(forKey key: String) -> IAPKeychainItemID {
        IAPKeychainItemID(service: service, account: key, synchronizable: synchronizableKeys.contains(key))
    }

    private func localItem(forKey key: String) -> IAPKeychainItemID {
        IAPKeychainItemID(service: service, account: key, synchronizable: false)
    }

    private func accessibility(forKey key: String) -> IAPKeychainAccessibility {
        synchronizableKeys.contains(key) ? .afterFirstUnlock : .afterFirstUnlockThisDeviceOnly
    }

    private func upsert(_ data: Data, _ item: IAPKeychainItemID, _ accessibility: IAPKeychainAccessibility) -> Int32 {
        let updated = items.update(item, data: data, accessibility: accessibility)
        guard updated == IAPKeychainStatus.itemNotFound else { return updated }
        return items.add(item, data: data, accessibility: accessibility)
    }
}

#if canImport(Security)

extension IAPKeychainStore {
    /// The device's own Keychain.
    public init(
        service: String = (Bundle.main.bundleIdentifier ?? "io.github.a91453.RailwayGame") + ".iap",
        synchronizableKeys: Set<String>
    ) {
        #if DEBUG && targetEnvironment(simulator)
        let fallsBack = true
        #else
        let fallsBack = false
        #endif
        self.init(service: service, synchronizableKeys: synchronizableKeys, items: IAPSystemKeychainItems(), fallsBackToLocalItems: fallsBack)
    }
}

/// The `SecItem` calls.
public struct IAPSystemKeychainItems: IAPKeychainItemsProtocol {
    public init() {}

    public func copy(_ item: IAPKeychainItemID) -> IAPKeychainCopyResult {
        var query = Self.query(for: item)
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecReturnAttributes as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return .failed(status: status) }
        let found = result as? [String: Any] ?? [:]
        return .found(
            found[kSecValueData as String] as? Data ?? Data(),
            accessibility: Self.accessibility(found[kSecAttrAccessible as String] as? String)
        )
    }

    public func update(_ item: IAPKeychainItemID, data: Data?, accessibility: IAPKeychainAccessibility) -> Int32 {
        var changes: [String: Any] = [kSecAttrAccessible as String: Self.attribute(accessibility)]
        if let data { changes[kSecValueData as String] = data }
        return SecItemUpdate(Self.query(for: item) as CFDictionary, changes as CFDictionary)
    }

    public func add(_ item: IAPKeychainItemID, data: Data, accessibility: IAPKeychainAccessibility) -> Int32 {
        var new = Self.query(for: item)
        new[kSecValueData as String] = data
        new[kSecAttrAccessible as String] = Self.attribute(accessibility)
        return SecItemAdd(new as CFDictionary, nil)
    }

    private static func query(for item: IAPKeychainItemID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: item.service,
            kSecAttrAccount as String: item.account,
            kSecAttrSynchronizable as String: item.synchronizable ? kCFBooleanTrue as Any : kCFBooleanFalse as Any,
        ]
    }

    private static func attribute(_ accessibility: IAPKeychainAccessibility) -> CFString {
        switch accessibility {
        case .afterFirstUnlock: kSecAttrAccessibleAfterFirstUnlock
        case .afterFirstUnlockThisDeviceOnly: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        }
    }

    private static func accessibility(_ attribute: String?) -> IAPKeychainAccessibility? {
        if attribute == kSecAttrAccessibleAfterFirstUnlock as String { return .afterFirstUnlock }
        if attribute == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String { return .afterFirstUnlockThisDeviceOnly }
        return nil
    }
}

#endif

// MARK: - Off the main thread

/// Where the coordinator's Keychain calls run.
public enum IAPKeychainIOMode: Sendable, Equatable {
    /// On the caller's thread, done when the call returns: a store in memory.
    case inline
    /// On a queue of their own. `SecItemCopyMatching` blocks its caller, and
    /// called from the main thread it can hold the interface up.
    case background

    /// The app's Keychain is only ever the real one on iOS.
    public static var platformDefault: IAPKeychainIOMode {
        #if os(iOS)
        .background
        #else
        .inline
        #endif
    }
}

enum IAPKeychainRead: Sendable, Equatable {
    /// `nil` when nothing is stored.
    case read(Data?)
    case failed
}

/// Runs a store's calls in the order they are made, one at a time.
final class IAPKeychainIO: Sendable {
    let mode: IAPKeychainIOMode
    private let store: any IAPKeychainStoreProtocol
    private let queue = DispatchQueue(label: "io.github.a91453.RailwayGame.iap.keychain", qos: .userInitiated)

    init(store: any IAPKeychainStoreProtocol, mode: IAPKeychainIOMode) {
        self.store = store
        self.mode = mode
    }

    /// Reads without holding the caller's thread.
    func read(_ key: String) async -> IAPKeychainRead {
        await onQueue { self.readFromStore(key) }
    }

    /// Reads and waits for the answer. In the background mode still behind the
    /// calls already queued, which never wait on the caller in their turn.
    func readNow(_ key: String) -> IAPKeychainRead {
        mode == .inline ? readFromStore(key) : queue.sync { readFromStore(key) }
    }

    /// Whether `data` was written, without holding the caller's thread.
    func write(_ data: Data, _ key: String) async -> Bool {
        await onQueue { self.writeToStore(data, key) }
    }

    /// Whether `data` was written, on the caller's thread.
    func writeNow(_ data: Data, _ key: String) -> Bool {
        mode == .inline ? writeToStore(data, key) : queue.sync { writeToStore(data, key) }
    }

    private func onQueue<Value: Sendable>(_ body: @escaping @Sendable () -> Value) async -> Value {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: body()) }
        }
    }

    private func readFromStore(_ key: String) -> IAPKeychainRead {
        do { return .read(try store.readData(forKey: key)) } catch { return .failed }
    }

    private func writeToStore(_ data: Data, _ key: String) -> Bool {
        do { try store.writeData(data, forKey: key) } catch { return false }
        return true
    }
}
