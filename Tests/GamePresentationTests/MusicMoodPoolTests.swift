import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class MusicMoodPoolTests: XCTestCase {
    func testSixteenPoolsHaveUniqueIDsDistinctProfilesAndTrilingualLabels() {
        let all = MusicMoodPool.allCases
        XCTAssertEqual(all.count, 16)
        XCTAssertEqual(Set(all.map(\.id)).count, 16)

        // Every pool round-trips through its id and has non-empty labels in all 3 languages.
        var profiles: [MusicMoodProfile] = []
        for pool in all {
            XCTAssertEqual(MusicMoodPool(id: pool.id), pool)
            XCTAssertFalse(pool.customTrackResource.name.isEmpty)
            XCTAssertFalse(pool.zoneTrackResource.name.isEmpty)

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

        // Every one of the 16 pools has a distinct acoustic profile.
        for i in 0..<profiles.count {
            for j in (i + 1)..<profiles.count {
                XCTAssertNotEqual(profiles[i], profiles[j], "Pools \(all[i].id) and \(all[j].id) should differ")
            }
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
        XCTAssertEqual(MusicMoodMode.allChoices.count, 17)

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

    func testProceduralPadSynthProducesCleanSeamlessWAV() {
        let metroDay = MusicMoodPool(zone: .metro, period: .day)
        let nordicNight = MusicMoodPool(zone: .nordic, period: .night)

        let framesA = MusicMoodPadSynth.renderFrames(for: metroDay)
        let framesB = MusicMoodPadSynth.renderFrames(for: nordicNight)

        XCTAssertEqual(framesA.count, MusicMoodPadSynth.frameCount)
        XCTAssertEqual(framesB.count, MusicMoodPadSynth.frameCount)
        XCTAssertNotEqual(framesA, framesB)

        let peakA = framesA.map { abs($0) }.max() ?? 0
        XCTAssertGreaterThan(peakA, 0.05)
        XCTAssertLessThanOrEqual(peakA, MusicMoodPadSynth.peakAmplitude + 1e-4)

        // Exact integer cycle snapping ensures smooth wrap between last and first sample.
        XCTAssertLessThan(abs((framesA.first ?? 0) - (framesA.last ?? 0)), 0.08)

        let wav = MusicMoodPadSynth.wav(for: coastalDuskPool)
        XCTAssertEqual(wav.count, 44 + MusicMoodPadSynth.frameCount * 2)
        XCTAssertEqual(String(bytes: wav[0..<4], encoding: .ascii), "RIFF")
        XCTAssertEqual(String(bytes: wav[8..<12], encoding: .ascii), "WAVE")
    }

    private var coastalDuskPool: MusicMoodPool {
        MusicMoodPool(zone: .coastal, period: .dusk)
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
}
