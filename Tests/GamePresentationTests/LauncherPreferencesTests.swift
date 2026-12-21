import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1791 (U12): `LauncherPreferences.freeMap` stays backward-compatible
/// with preference JSON written by earlier versions that lack the key, and
/// round-trips cleanly once written.
final class LauncherPreferencesTests: XCTestCase {
    func testDecodesLegacyPreferencesWithoutFreeMapKeyAsNil() throws {
        let legacyJSON = Data("""
        {
          "hasLaunched": true,
          "tutorialCompleted": false,
          "firstGameCardDismissed": true,
          "newGameOptions": {},
          "airRoutesOpened": ["taiwan"]
        }
        """.utf8)
        let decoded = try JSONDecoder().decode(LauncherPreferences.self, from: legacyJSON)
        XCTAssertTrue(decoded.hasLaunched)
        XCTAssertEqual(decoded.airRoutesOpened, ["taiwan"])
        XCTAssertNil(decoded.freeMap)
    }

    func testFreeMapRoundTripsThroughJSON() throws {
        var prefs = LauncherPreferences()
        prefs.freeMap = "hongKong"
        let encoded = try JSONEncoder().encode(prefs)
        let decoded = try JSONDecoder().decode(LauncherPreferences.self, from: encoded)
        XCTAssertEqual(decoded.freeMap, "hongKong")
        XCTAssertEqual(decoded, prefs)
    }
}
