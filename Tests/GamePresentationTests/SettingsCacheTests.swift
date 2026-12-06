import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1166 (MOUNTAIN-FOLLOW-FPS): settings read while the screens
/// draw are kept until a setting changes, and a change is read at once.
final class SettingsCacheTests: XCTestCase {
    private func suite() throws -> UserDefaults {
        let name = "SettingsCacheTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { UserDefaults(suiteName: name)?.removePersistentDomain(forName: name) }
        return defaults
    }

    func testAKeptValueIsReadUntilASettingChanges() throws {
        let defaults = try suite(), center = NotificationCenter()
        let cache = SettingsCache(defaults: defaults, center: center)
        XCTAssertNil(cache.string(forKey: "palette"))
        XCTAssertTrue(cache.bool(forKey: "festive", default: true))

        defaults.set("colourBlindSafe", forKey: "palette")
        defaults.set(false, forKey: "festive")
        // Kept: nothing said a setting changed (this center hears nothing).
        XCTAssertNil(cache.string(forKey: "palette"))
        XCTAssertTrue(cache.bool(forKey: "festive", default: true))

        // A change of any setting forgets them all.
        center.post(name: UserDefaults.didChangeNotification, object: defaults)
        XCTAssertEqual(cache.string(forKey: "palette"), "colourBlindSafe")
        XCTAssertFalse(cache.bool(forKey: "festive", default: true))
    }

    func testAStringAndABoolOfOneKeyAreKeptApart() throws {
        let defaults = try suite()
        defaults.set(true, forKey: "both")
        let cache = SettingsCache(defaults: defaults, center: NotificationCenter())
        XCTAssertTrue(cache.bool(forKey: "both", default: false))
        _ = cache.string(forKey: "both")
        XCTAssertTrue(cache.bool(forKey: "both", default: false))
    }

    func testForgetReadsTheSettingsAnew() throws {
        let defaults = try suite()
        let cache = SettingsCache(defaults: defaults, center: NotificationCenter())
        XCTAssertNil(cache.string(forKey: Map3DScreenDoors.PlayerDoors.key))
        defaults.set("7@1,2=full", forKey: Map3DScreenDoors.PlayerDoors.key)
        cache.forget()
        XCTAssertEqual(cache.string(forKey: Map3DScreenDoors.PlayerDoors.key), "7@1,2=full")
    }

    /// REVIEW-L46 P3-1: a cache registered on a custom `NotificationCenter`
    /// removes its observer from that same center when deallocated.
    func testDeinitRemovesObserverFromCustomCenter() throws {
        final class TrackingNotificationCenter: NotificationCenter, @unchecked Sendable {
            private let lock = NSLock()
            private var removed = 0

            var removedCount: Int {
                lock.withLock { removed }
            }

            override func removeObserver(_ observer: Any) {
                lock.withLock { removed += 1 }
                super.removeObserver(observer)
            }
        }

        let defaults = try suite()
        let center = TrackingNotificationCenter()
        do {
            var cache: SettingsCache? = SettingsCache(defaults: defaults, center: center)
            XCTAssertNil(cache?.string(forKey: "palette"))
            defaults.set("colourBlindSafe", forKey: "palette")
            center.post(name: UserDefaults.didChangeNotification, object: defaults)
            XCTAssertEqual(cache?.string(forKey: "palette"), "colourBlindSafe")
            XCTAssertEqual(center.removedCount, 0)
            cache = nil
            _ = cache
        }
        XCTAssertEqual(center.removedCount, 1)
        // Posting after deinit must remain a clean no-op with no residual observer.
        center.post(name: UserDefaults.didChangeNotification, object: defaults)
        XCTAssertEqual(center.removedCount, 1)
    }

    /// The app's own: a `set` on the standard defaults is read at once
    /// (`UserDefaults` says so with its notification).
    func testTheSharedCacheTakesAStandardChange() {
        let key = "SettingsCacheTests.shared.\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        XCTAssertNil(SettingsCache.shared.string(forKey: key))
        UserDefaults.standard.set("one", forKey: key)
        SettingsCache.shared.forget()
        XCTAssertEqual(SettingsCache.shared.string(forKey: key), "one")
        XCTAssertEqual(Map3DScreenDoors.PlayerDoors.saved(in: UserDefaults.standard), UserDefaults.standard.string(forKey: Map3DScreenDoors.PlayerDoors.key) ?? "")
    }
}
