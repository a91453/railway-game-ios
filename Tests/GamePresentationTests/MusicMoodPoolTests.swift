import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class MusicMoodPoolTests: XCTestCase {
    func testSixteenPoolsHaveUniqueIDsDistinctProfilesAndTrilingualLabels() {
        let all = MusicMoodPool.allCases
        XCTAssertEqual(all.count, 20)
        XCTAssertEqual(Set(all.map(\.id)).count, 20)

        // Every pool round-trips through its id, exposes gentle profile bounds,
        // and has non-empty labels in all 3 languages.
        var profiles: [MusicMoodProfile] = []
        for pool in all {
            XCTAssertEqual(MusicMoodPool(id: pool.id), pool)
            XCTAssertFalse(pool.customTrackResource.name.isEmpty)
            XCTAssertFalse(pool.zoneTrackResource.name.isEmpty)
            XCTAssertTrue((0.90...1.05).contains(pool.profile.tempoRate), "\(pool.id) tempoRate")
            XCTAssertTrue((0.75...1.00).contains(pool.profile.volumeScale), "\(pool.id) volumeScale")

            for language in DisplayLanguage.allCases {
                let label = pool.label(in: language)
                XCTAssertFalse(label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(pool.id) \(language)")
                XCTAssertFalse(label.contains("舊版"))
                XCTAssertFalse(label.lowercased().contains("earlier version"))
            }
            profiles.append(pool.profile)
        }
        XCTAssertNil(MusicMoodPool(id: "invalid"))
        XCTAssertNil(MusicMoodPool(id: "metro-noon"))

        // Every one of the 16 pools has a distinct playback balance profile.
        for i in 0..<profiles.count {
            for j in (i + 1)..<profiles.count {
                XCTAssertNotEqual(profiles[i], profiles[j], "Pools \(all[i].id) and \(all[j].id) should differ")
            }
        }
    }

    func testBundledTrackSlotsSupportCafAndM4aInPriorityOrder() {
        let coastalDusk = MusicMoodPool(zone: .coastal, period: .dusk)
        XCTAssertEqual(
            coastalDusk.bundledTrackNames,
            [
                "music-mood-coastal-dusk.caf",
                "music-mood-coastal-dusk.m4a",
                "music-mood-coastal.caf",
                "music-mood-coastal.m4a",
            ]
        )

        for pool in MusicMoodPool.allCases {
            let names = pool.bundledTrackNames
            XCTAssertEqual(names.count, 4)
            XCTAssertEqual(Set(names).count, 4)
            XCTAssertEqual(names[0], "music-mood-\(pool.id).caf")
            XCTAssertEqual(names[1], "music-mood-\(pool.id).m4a")
            XCTAssertEqual(names[2], "music-mood-\(pool.zone.rawValue).caf")
            XCTAssertEqual(names[3], "music-mood-\(pool.zone.rawValue).m4a")
            XCTAssertEqual(pool.bundledTrackResources.count, 4)
        }
    }

    func testTimeOfDayPeriodBoundaries() {
        // Night -> Dawn at 04:30 (270)
        XCTAssertEqual(MusicMoodPeriod(minuteOfDay: 0), .night)
        XCTAssertEqual(MusicMoodPeriod(minuteOfDay: 269), .night)
        XCTAssertEqual(MusicMoodPeriod(minuteOfDay: 270), .dawn)
        // Dawn -> Day at 07:30 (450)
        XCTAssertEqual(MusicMoodPeriod(minuteOfDay: 449), .dawn)
        XCTAssertEqual(MusicMoodPeriod(minuteOfDay: 450), .day)
        // Day -> Dusk at 16:30 (990)
        XCTAssertEqual(MusicMoodPeriod(minuteOfDay: 989), .day)
        XCTAssertEqual(MusicMoodPeriod(minuteOfDay: 990), .dusk)
        // Dusk -> Night at 19:30 (1170)
        XCTAssertEqual(MusicMoodPeriod(minuteOfDay: 1169), .dusk)
        XCTAssertEqual(MusicMoodPeriod(minuteOfDay: 1170), .night)
        XCTAssertEqual(MusicMoodPeriod(minuteOfDay: 1439), .night)
        // Wrapping for negative or multi-day minutes
        XCTAssertEqual(MusicMoodPeriod(minuteOfDay: 1440 + 450), .day)
        XCTAssertEqual(MusicMoodPeriod(minuteOfDay: -60), .night)
    }

    func testZoneClassificationAcrossRegionsAndPlaces() {
        // Rovaniemi (snow / far north) -> nordic
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 66.5039, longitude: 25.7294, isNordic: true), .nordic)
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 66.5039, longitude: 25.7294, isNordic: false), .nordic)

        // Taiwan: Taipei urban -> metro
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 25.0478, longitude: 121.5170), .metro)
        // Taiwan: Hualien East Coast -> coastal
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 23.9910, longitude: 121.6011), .coastal)
        // Taiwan: Alishan -> mountain
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 23.5106, longitude: 120.8045), .mountain)
        // Taiwan: Chishang East Rift Valley & Dongshan Lanyang Plain -> countryside
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 23.1259, longitude: 121.2194), .countryside)
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 24.6345, longitude: 121.7921), .countryside)
        // Taiwan: Pingxi -> mountain
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 25.0256, longitude: 121.7385), .mountain)
        // Taiwan: Neiwan -> mountain
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 24.7052, longitude: 121.1823), .mountain)

        // Hong Kong: Victoria Harbour waterfront -> coastal
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 22.2930, longitude: 114.1720), .coastal)
        // Hong Kong: Kowloon urban -> metro
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 22.3370, longitude: 114.1750), .metro)

        // Japan: Fukuoka Hakata urban -> metro
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 33.5902, longitude: 130.4207), .metro)
        // Japan: Kagoshima Bay -> coastal
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 31.5966, longitude: 130.5571), .coastal)
        // Japan: Kirishima highlands -> mountain
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 31.9300, longitude: 130.8700), .mountain)

        // Place-name cues override urban coordinates when looking at named coastal/mountain spots
        let alishanPlace = CurrentPlaceName(primary: "阿里山車站", secondary: "Alishan Station", kind: .station)
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 25.0478, longitude: 121.5170, place: alishanPlace), .mountain)
        let tamsuiPlace = CurrentPlaceName(primary: "淡水老街", secondary: "Tamsui Old Street", kind: .place)
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 25.0478, longitude: 121.5170, place: tamsuiPlace), .coastal)
        let chishangPlace = CurrentPlaceName(primary: "池上車站", secondary: "Chishang Station", kind: .station)
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 25.0478, longitude: 121.5170, place: chishangPlace), .countryside)

        // Hong Kong New Territories & Kyushu Saga plains -> countryside
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 22.4445, longitude: 114.0222), .countryside)
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 33.2635, longitude: 130.3008), .countryside)

        // Elevation cue
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: 25.0478, longitude: 121.5170, elevationMetres: 600), .mountain)

        // Blank map (no coordinates) -> metro
        XCTAssertEqual(MusicMoodPool.resolveZone(latitude: nil, longitude: nil), .metro)
    }

    func testTrackerHysteresisAndManualLockOverride() {
        let metroDay = MusicMoodPool(zone: .metro, period: .day)
        let coastalDusk = MusicMoodPool(zone: .coastal, period: .dusk)
        let mountainDawn = MusicMoodPool(zone: .mountain, period: .dawn)
        let nordicNight = MusicMoodPool(zone: .nordic, period: .night)

        var tracker = MusicMoodTracker(
            initialPool: metroDay,
            mode: .automatic,
            dwellSeconds: 4.0,
            minimumSwitchIntervalSeconds: 6.0
        )

        // First observation adopts initial target immediately.
        XCTAssertTrue(tracker.update(target: coastalDusk, at: 10.0))
        XCTAssertEqual(tracker.activePool, coastalDusk)

        // Rapid drag to mountainDawn for only 2s does not switch.
        XCTAssertFalse(tracker.update(target: mountainDawn, at: 12.0))
        XCTAssertFalse(tracker.update(target: mountainDawn, at: 14.0))
        XCTAssertEqual(tracker.activePool, coastalDusk)
        XCTAssertEqual(tracker.pendingTarget, mountainDawn)

        // Dragging back to coastalDusk cancels the pending switch.
        XCTAssertFalse(tracker.update(target: coastalDusk, at: 14.5))
        XCTAssertNil(tracker.pendingTarget)

        // Staying in mountainDawn past dwell (4s) AND switch interval (6s from 10.0 -> 16.0) commits.
        XCTAssertFalse(tracker.update(target: mountainDawn, at: 15.0))
        XCTAssertNotNil(tracker.pendingDwellRemaining(at: 16.0))
        XCTAssertFalse(tracker.update(target: mountainDawn, at: 18.5))
        XCTAssertTrue(tracker.update(target: mountainDawn, at: 19.0))
        XCTAssertEqual(tracker.activePool, mountainDawn)

        // Manual lock switches immediately and ignores automatic updates.
        XCTAssertTrue(tracker.setMode(.locked(nordicNight), at: 20.0))
        XCTAssertEqual(tracker.activePool, nordicNight)
        XCTAssertFalse(tracker.update(target: coastalDusk, at: 30.0))
        XCTAssertEqual(tracker.activePool, nordicNight)

        // Returning to automatic adopts the last observed automatic target.
        XCTAssertTrue(tracker.setMode(.automatic, at: 31.0))
        XCTAssertEqual(tracker.activePool, coastalDusk)
    }

    func testModeSerializationAndTrilingualStrings() {
        XCTAssertEqual(MusicMoodMode(rawValue: nil), .automatic)
        XCTAssertEqual(MusicMoodMode(rawValue: "auto"), .automatic)
        XCTAssertEqual(MusicMoodMode(rawValue: "unknown-value"), .automatic)
        XCTAssertEqual(MusicMoodMode.allChoices.count, 21)

        for pool in MusicMoodPool.allCases {
            let locked = MusicMoodMode.locked(pool)
            XCTAssertEqual(MusicMoodMode(rawValue: locked.rawValue), locked)
        }

        for language in DisplayLanguage.allCases {
            XCTAssertFalse(MusicMoodMode.settingTitle(in: language).isEmpty)
            XCTAssertFalse(MusicMoodMode.currentMoodTitle(in: language).isEmpty)
            XCTAssertFalse(MusicMoodMode.automaticTitle(in: language).isEmpty)
            XCTAssertFalse(MusicMoodMode.footerNote(in: language).isEmpty)
            XCTAssertFalse(MusicMoodMode.footerNote(in: language).contains("舊版"))
        }
    }

    @MainActor
    func testGameSessionNotifiesMusicMoodTargetOnFocusUpdate() {
        let session = GameSession(world: GameWorld.newGame(), language: .traditionalChinese)
        var received: [MusicMoodPool] = []
        session.musicMoodTarget = { pool, _ in received.append(pool) }

        let place = CurrentPlaceName(primary: "阿里山車站", secondary: "Alishan", kind: .station)
        session.updateMusicMoodFocus(worldX: 0, worldY: 0, place: place, at: 1.0)
        XCTAssertEqual(received.last?.zone, .mountain)
    }

    /// Decision 1088 (later): every scenic zone has its own bespoke real-instrument
    /// `.m4a` track bundled in the app, listed in `tools/audio/manifest.json` at the
    /// same loudness as the main theme (`-15.95 LUFS ± 0.5 LU`), ringing out cleanly
    /// to silence, and at least 60 seconds long to avoid ear fatigue.
    func testEveryZoneMoodTrackIsBundledAndMeasuredInManifest() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let manifestData = try Data(contentsOf: root.appendingPathComponent("tools/audio/manifest.json"))
        let manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: manifestData) as? [String: Any])
        let entries = manifest["files"] as? [[String: Any]] ?? []
        let project = try String(
            contentsOf: root.appendingPathComponent("RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj"),
            encoding: .utf8
        )

        var loudness: [Double] = []
        for zone in MusicMoodZone.allCases {
            let file = "music-mood-\(zone.rawValue).m4a"
            let entry = try XCTUnwrap(entries.first { $0["file"] as? String == file }, file)
            XCTAssertEqual(entry["kind"] as? String, "music", file)
            XCTAssertEqual(entry["tune"] as? String, "mood-\(zone.rawValue)", file)
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(entry["seconds"] as? Double, file), 60.0, file)
            XCTAssertEqual(try XCTUnwrap(entry["endLevel"] as? Double, file), 0.0, accuracy: 0.001, "\(file) rings out to silence")
            let lufs = try XCTUnwrap(entry["loudnessLufs"] as? Double, file)
            XCTAssertEqual(lufs, -15.95, accuracy: 0.5, "\(file) matches theme loudness")
            loudness.append(lufs)

            let audioPath = root.appendingPathComponent("RailwayGameApp/Resources/Audio/\(file)").path
            XCTAssertTrue(FileManager.default.fileExists(atPath: audioPath), "\(file) exists in Resources/Audio")
            XCTAssertTrue(project.contains("\(file) in Resources"), "\(file) is bundled in project.pbxproj")
        }
        XCTAssertLessThanOrEqual((loudness.max() ?? 0) - (loudness.min() ?? 0), 0.5)
    }
}
