import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1791 (U12) & Decision 1797: `LauncherPreferences` stays
/// backward-compatible with older preference JSON, round-trips every field
/// cleanly, and decodes field-by-field so an unknown enum value or future type
/// change in one field never wipes the rest of the player's preferences.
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

    func testFullPreferencesRoundTripPreservesEveryField() throws {
        var prefs = LauncherPreferences()
        prefs.hasLaunched = true
        prefs.tutorialCompleted = true
        prefs.firstGameCardDismissed = true
        var options = NewGameOptions()
        options.difficulty = .expert
        options.disruptionChoice = .standard
        options.buildingMaterials = false
        options.outsideConnections = false
        options.realTransfers = false
        options.buysMap = false
        options.seed = 42_017
        options.ground = .flat
        options.funds = .unlimited
        options.rules = .realistic
        prefs.newGameOptions = options
        prefs.tutorialStepToResume = "step.line"
        prefs.lessonStars = ["lesson-1": 3, "lesson-2": 2]
        var play = LessonPlay()
        play.seconds = 240
        play.passedAfter = 180
        play.step = "build"
        play.starts = 2
        prefs.lessonPlays = ["lesson-1": play]
        prefs.whatsNewSeen = "2026-12"
        prefs.firstLineGuide = .selfGuided
        prefs.airRoutesOpened = ["taiwan", "hongKong", "fukuoka"]
        prefs.freeMap = "taiwan"
        prefs.airRouteBest = ["hongKong": 1_250, "fukuoka": 980]
        prefs.airMapsChosen = true
        prefs.christmasLiveries = ["row-a": [1, 3]]
        prefs.trainPaints = ["row-a": ["1": ["highSpeed": "teal"]]]
        prefs.taiwanPlusEnabled = true

        let encoded = try JSONEncoder().encode(prefs)
        let decoded = try JSONDecoder().decode(LauncherPreferences.self, from: encoded)
        XCTAssertEqual(decoded, prefs)
        XCTAssertTrue(decoded.isTaiwanPlusEnabled)
    }

    func testUnknownFirstLineGuideEnumValuePreservesAllOtherPreferences() throws {
        let json = Data("""
        {
          "hasLaunched": true,
          "tutorialCompleted": true,
          "firstGameCardDismissed": true,
          "newGameOptions": {
            "difficulty": "easy",
            "rules": "realistic"
          },
          "tutorialStepToResume": "station-2",
          "lessonStars": { "lesson-1": 3, "lesson-2": 2 },
          "lessonPlays": {
            "lesson-1": { "seconds": 120, "passedAfter": 95, "step": "done", "starts": 3 }
          },
          "whatsNewSeen": "2026-12",
          "firstLineGuide": "futureGuideV99",
          "airRoutesOpened": ["taiwan", "hongKong"],
          "freeMap": "fukuoka",
          "airRouteBest": { "hongKong": 840 },
          "airMapsChosen": true,
          "christmasLiveries": { "save-1": [2, 5] },
          "trainPaints": { "save-1": { "2": { "commuter": "classic" } } },
          "taiwanPlusEnabled": true
        }
        """.utf8)

        let decoded = try JSONDecoder().decode(LauncherPreferences.self, from: json)
        XCTAssertNil(decoded.firstLineGuide)
        XCTAssertTrue(decoded.hasLaunched)
        XCTAssertTrue(decoded.tutorialCompleted)
        XCTAssertTrue(decoded.firstGameCardDismissed)
        XCTAssertEqual(decoded.newGameOptions.difficulty, .easy)
        XCTAssertEqual(decoded.newGameOptions.rules, .realistic)
        XCTAssertEqual(decoded.tutorialStepToResume, "station-2")
        XCTAssertEqual(decoded.lessonStars, ["lesson-1": 3, "lesson-2": 2])
        XCTAssertEqual(decoded.lessonPlays?["lesson-1"]?.seconds, 120)
        XCTAssertEqual(decoded.lessonPlays?["lesson-1"]?.starts, 3)
        XCTAssertEqual(decoded.whatsNewSeen, "2026-12")
        XCTAssertEqual(decoded.airRoutesOpened, ["taiwan", "hongKong"])
        XCTAssertEqual(decoded.freeMap, "fukuoka")
        XCTAssertEqual(decoded.airRouteBest, ["hongKong": 840])
        XCTAssertEqual(decoded.airMapsChosen, true)
        XCTAssertEqual(decoded.christmasLiveries, ["save-1": [2, 5]])
        XCTAssertEqual(decoded.trainPaints, ["save-1": ["2": ["commuter": "classic"]]])
        XCTAssertEqual(decoded.taiwanPlusEnabled, true)
    }

    func testSingleFieldTypeMismatchPreservesRemainingPreferences() throws {
        // 1. Optional field with wrong type (`airRouteBest` encoded as string)
        let badOptional = Data("""
        {
          "hasLaunched": true,
          "firstLineGuide": "tutorial",
          "airRoutesOpened": ["taiwan", "fukuoka"],
          "freeMap": "taiwan",
          "lessonStars": { "lesson-1": 3 },
          "trainPaints": { "row-1": { "1": { "metro": "blue" } } },
          "christmasLiveries": { "row-1": [1] },
          "airRouteBest": "not-a-dictionary"
        }
        """.utf8)
        let decodedOptional = try JSONDecoder().decode(LauncherPreferences.self, from: badOptional)
        XCTAssertNil(decodedOptional.airRouteBest)
        XCTAssertTrue(decodedOptional.hasLaunched)
        XCTAssertEqual(decodedOptional.firstLineGuide, .tutorial)
        XCTAssertEqual(decodedOptional.airRoutesOpened, ["taiwan", "fukuoka"])
        XCTAssertEqual(decodedOptional.freeMap, "taiwan")
        XCTAssertEqual(decodedOptional.lessonStars, ["lesson-1": 3])
        XCTAssertEqual(decodedOptional.trainPaints, ["row-1": ["1": ["metro": "blue"]]])
        XCTAssertEqual(decodedOptional.christmasLiveries, ["row-1": [1]])

        // 2. Non-optional nested struct (`newGameOptions`) with future enum value
        let badOptions = Data("""
        {
          "hasLaunched": true,
          "newGameOptions": { "difficulty": "futureImpossibleV99" },
          "airRoutesOpened": ["hongKong"],
          "freeMap": "hongKong",
          "lessonStars": { "lesson-3": 1 },
          "trainPaints": { "row-2": { "4": { "highSpeed": "gold" } } },
          "christmasLiveries": { "row-2": [4] }
        }
        """.utf8)
        let decodedOptions = try JSONDecoder().decode(LauncherPreferences.self, from: badOptions)
        XCTAssertEqual(decodedOptions.newGameOptions, NewGameOptions())
        XCTAssertTrue(decodedOptions.hasLaunched)
        XCTAssertEqual(decodedOptions.airRoutesOpened, ["hongKong"])
        XCTAssertEqual(decodedOptions.freeMap, "hongKong")
        XCTAssertEqual(decodedOptions.lessonStars, ["lesson-3": 1])
        XCTAssertEqual(decodedOptions.trainPaints, ["row-2": ["4": ["highSpeed": "gold"]]])
        XCTAssertEqual(decodedOptions.christmasLiveries, ["row-2": [4]])

        // 3. Non-optional Bool with wrong type falls back to default without losing other fields
        let badBool = Data("""
        {
          "hasLaunched": "yes",
          "freeMap": "kansai",
          "airRoutesOpened": ["taiwan", "kansai"],
          "lessonStars": { "lesson-1": 2 },
          "christmasLiveries": { "row-3": [7] },
          "trainPaints": { "row-3": { "7": { "express": "red" } } }
        }
        """.utf8)
        let decodedBool = try JSONDecoder().decode(LauncherPreferences.self, from: badBool)
        XCTAssertFalse(decodedBool.hasLaunched)
        XCTAssertEqual(decodedBool.freeMap, "kansai")
        XCTAssertEqual(decodedBool.airRoutesOpened, ["taiwan", "kansai"])
        XCTAssertEqual(decodedBool.lessonStars, ["lesson-1": 2])
        XCTAssertEqual(decodedBool.christmasLiveries, ["row-3": [7]])
        XCTAssertEqual(decodedBool.trainPaints, ["row-3": ["7": ["express": "red"]]])
    }

    func testEmptyObjectDecodesToDefaultsAndInvalidTopLevelStillThrows() throws {
        let empty = try JSONDecoder().decode(LauncherPreferences.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, LauncherPreferences())

        for invalid in ["[]", "\"hello\"", "42", "{not valid json"] {
            XCTAssertThrowsError(
                try JSONDecoder().decode(LauncherPreferences.self, from: Data(invalid.utf8)),
                "Expected top-level error for \(invalid)"
            )
        }

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LauncherPreferencesTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appendingPathComponent("launcher-preferences.data")
        try Data("[]".utf8).write(to: file)
        XCTAssertNil(LauncherPreferences.read(from: file))
    }

    func testLessonPlayToleratesWrongFieldTypesWithoutDroppingEntry() throws {
        let json = Data("""
        {
          "lessonPlays": {
            "lesson-1": { "seconds": 90, "passedAfter": "soon", "step": "track", "starts": "many" }
          },
          "freeMap": "taiwan"
        }
        """.utf8)
        let decoded = try JSONDecoder().decode(LauncherPreferences.self, from: json)
        let play = try XCTUnwrap(decoded.lessonPlays?["lesson-1"])
        XCTAssertEqual(play.seconds, 90)
        XCTAssertNil(play.passedAfter)
        XCTAssertEqual(play.step, "track")
        XCTAssertEqual(play.starts, 0)
        XCTAssertEqual(decoded.freeMap, "taiwan")
    }
}
