import Foundation
import GamePresentation
import Security

/// Decision 1791: Keychain adapter for ``AppStoreIAPCoordinator``.
///
/// Stores only the two coordinator keys (`iap.freeMap.v1` and
/// `iap.coordinatorState.v1`), with no personal data:
/// - `iap.freeMap.v1` sets `kSecAttrSynchronizable = true` so the player's
///   chosen free starter region survives reinstalls and syncs across devices
///   via iCloud Keychain.
/// - `iap.coordinatorState.v1` stays strictly device-local
///   (`kSecAttrSynchronizable = false`), matching `AppStoreCachedUnlockState`.
///
/// Any read failure other than `errSecItemNotFound` throws so the coordinator
/// reports `.storageUnavailable` and never overwrites unseen state.
struct IAPKeychainStore: IAPKeychainStoreProtocol, Sendable {
    enum KeychainError: Error {
        case unhandledStatus(OSStatus)
    }

    private let service: String
    private let synchronizableKeys: Set<String>

    init(
        service: String = (Bundle.main.bundleIdentifier ?? "io.github.a91453.RailwayGame") + ".iap",
        synchronizableKeys: Set<String>
    ) {
        self.service = service
        self.synchronizableKeys = synchronizableKeys
    }

    func readData(forKey key: String) throws -> Data? {
        let sync = isSynchronizable(forKey: key)
        let (status, data) = copyItem(forKey: key, synchronizable: sync)
        #if DEBUG && targetEnvironment(simulator)
        if sync, status == errSecMissingEntitlement {
            let (fallbackStatus, fallbackData) = copyItem(forKey: key, synchronizable: false)
            if fallbackStatus == errSecItemNotFound { return nil }
            guard fallbackStatus == errSecSuccess else {
                throw KeychainError.unhandledStatus(fallbackStatus)
            }
            return fallbackData
        }
        #endif
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess else {
            throw KeychainError.unhandledStatus(status)
        }
        return data
    }

    func writeData(_ data: Data, forKey key: String) throws {
        let sync = isSynchronizable(forKey: key)
        let status = upsertItem(data, forKey: key, synchronizable: sync)
        #if DEBUG && targetEnvironment(simulator)
        if sync, status == errSecMissingEntitlement {
            let fallbackStatus = upsertItem(data, forKey: key, synchronizable: false)
            guard fallbackStatus == errSecSuccess else {
                throw KeychainError.unhandledStatus(fallbackStatus)
            }
            return
        }
        #endif
        guard status == errSecSuccess else {
            throw KeychainError.unhandledStatus(status)
        }
    }

    private func isSynchronizable(forKey key: String) -> Bool {
        synchronizableKeys.contains(key)
    }

    private func baseQuery(forKey key: String, synchronizable: Bool) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: key,
            kSecAttrSynchronizable as String: synchronizable ? kCFBooleanTrue as Any : kCFBooleanFalse as Any,
        ]
    }

    private func copyItem(forKey key: String, synchronizable: Bool) -> (OSStatus, Data?) {
        var query = baseQuery(forKey: key, synchronizable: synchronizable)
        query[kSecReturnData as String] = kCFBooleanTrue
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        return (status, result as? Data)
    }

    private func upsertItem(_ data: Data, forKey key: String, synchronizable: Bool) -> OSStatus {
        let query = baseQuery(forKey: key, synchronizable: synchronizable)
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        let updateStatus = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if updateStatus != errSecItemNotFound {
            return updateStatus
        }
        var insert = query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        return SecItemAdd(insert as CFDictionary, nil)
    }
}
