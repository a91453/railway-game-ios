import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1495: the corridor's mix keeps its rules on every structure,
/// from every camera, at every speed and in every weather
/// (``JapanCorridorAudioEngine``); every region has its own melodies, each
/// the game's own and short (``JapanCorridorAudioSpec``); and a louder
/// sound turns the quieter ones down in a fixed order.
final class JapanCorridorAudioTests: XCTestCase {
    private static let speeds = Array(0...300)
    private static let weathers = [0, 250, 500, 750, 1_000]

    private func mix(
        _ surface: TrackAcousticSurface, _ speed: Int, _ camera: CorridorCameraPerspective, weather: Int = 0
    ) -> CorridorAudioMixFrame {
        JapanCorridorAudioEngine.evaluateMix(
            surface: surface, speedKmh: speed, cameraPerspective: camera, weatherHazardLevel: weather
        )
    }

    // MARK: The tables

    func testSixStructuresAndFourCameras() {
        XCTAssertEqual(
            TrackAcousticSurface.allCases,
            [.ballastOpen, .slabViaduct, .steelTrussBridge, .longTunnel, .undergroundMetro, .streetTramway]
        )
        XCTAssertEqual(CorridorCameraPerspective.allCases, [.exteriorTrackside, .aerialOverview, .cabInterior, .passengerSaloon])
        XCTAssertEqual(TrackAcousticSurface.allCases.filter { !$0.isOpenAir }, [.longTunnel, .undergroundMetro])
        XCTAssertEqual(CorridorCameraPerspective.allCases.filter(\.isInsideTrain), [.cabInterior, .passengerSaloon])
        for surface in TrackAcousticSurface.allCases {
            let profile = surface.profile
            XCTAssertGreaterThan(profile.referenceSpeedKmh, profile.windOnsetKmh, "\(surface)")
            XCTAssertLessThanOrEqual(profile.rollingFloorPerMille, profile.rollingFullPerMille, "\(surface)")
            XCTAssertLessThanOrEqual(profile.motorIdlePerMille, profile.motorFullPerMille, "\(surface)")
            for value in [
                profile.rollingFloorPerMille, profile.rollingFullPerMille, profile.windFullPerMille,
                profile.bridgeResonanceFullPerMille, profile.reverbPerMille, profile.ambientCityPerMille,
                profile.motorIdlePerMille, profile.motorFullPerMille,
            ] {
                XCTAssertTrue(JapanCorridorAudioSpec.perMilleRange.contains(value), "\(surface)")
            }
        }
        XCTAssertEqual(CorridorCameraPerspective.exteriorTrackside.transmission.lowPassPerMille, 1_000)
    }

    // MARK: The mix's rules

    func testStandingStillMakesNoRunningNoise() {
        for surface in TrackAcousticSurface.allCases {
            for camera in CorridorCameraPerspective.allCases {
                for weather in Self.weathers {
                    for speed in [0, -1, -300] {
                        let frame = mix(surface, speed, camera, weather: weather)
                        XCTAssertEqual(frame.rollingNoiseGainPerMille, 0, "\(surface) \(camera) \(weather) \(speed)")
                        XCTAssertEqual(frame.bridgeResonancePerMille, 0, "\(surface) \(camera) \(weather) \(speed)")
                        XCTAssertEqual(frame.windRushGainPerMille, 0, "\(surface) \(camera) \(weather) \(speed)")
                    }
                }
            }
        }
    }

    func testWheelsAndWindNeverFallAsTheTrainSpeedsUp() {
        for surface in TrackAcousticSurface.allCases {
            for camera in CorridorCameraPerspective.allCases {
                for weather in Self.weathers {
                    var previous = mix(surface, 0, camera, weather: weather)
                    for speed in Self.speeds.dropFirst() {
                        let frame = mix(surface, speed, camera, weather: weather)
                        let at = "\(surface) \(camera) \(weather) \(speed) km/h"
                        XCTAssertGreaterThanOrEqual(frame.rollingNoiseGainPerMille, previous.rollingNoiseGainPerMille, at)
                        XCTAssertGreaterThanOrEqual(frame.windRushGainPerMille, previous.windRushGainPerMille, at)
                        XCTAssertGreaterThanOrEqual(frame.bridgeResonancePerMille, previous.bridgeResonancePerMille, at)
                        XCTAssertGreaterThanOrEqual(frame.motorTractionGainPerMille, previous.motorTractionGainPerMille, at)
                        previous = frame
                    }
                    XCTAssertGreaterThan(mix(surface, 1, camera, weather: weather).rollingNoiseGainPerMille, 0, "\(surface) \(camera)")
                }
            }
        }
    }

    func testInsideTheTrainTheHighNotesAreCut() {
        for surface in TrackAcousticSurface.allCases {
            for weather in Self.weathers {
                for speed in stride(from: 0, through: 300, by: 10) {
                    let outside = mix(surface, speed, .exteriorTrackside, weather: weather).lowPassCutoffHz
                    for camera in CorridorCameraPerspective.allCases where camera.isInsideTrain {
                        XCTAssertLessThan(mix(surface, speed, camera, weather: weather).lowPassCutoffHz, outside, "\(surface) \(camera) \(weather) \(speed)")
                    }
                    XCTAssertLessThan(mix(surface, speed, .passengerSaloon, weather: weather).lowPassCutoffHz,
                                      mix(surface, speed, .cabInterior, weather: weather).lowPassCutoffHz, "\(surface)")
                }
            }
        }
    }

    func testALongTunnelReverberatesMostAndHearsNoCity() {
        for camera in CorridorCameraPerspective.allCases {
            for weather in Self.weathers {
                for speed in stride(from: 0, through: 300, by: 5) {
                    let tunnel = mix(.longTunnel, speed, camera, weather: weather)
                    XCTAssertEqual(tunnel.ambientCityGainPerMille, 0, "\(camera) \(weather) \(speed)")
                    for surface in TrackAcousticSurface.allCases where surface != .longTunnel {
                        XCTAssertGreaterThan(tunnel.tunnelReverbPerMille, mix(surface, speed, camera, weather: weather).tunnelReverbPerMille,
                                             "\(surface) \(camera) \(weather) \(speed)")
                    }
                    for surface in TrackAcousticSurface.allCases where surface.isOpenAir {
                        XCTAssertGreaterThan(mix(surface, speed, camera, weather: weather).ambientCityGainPerMille, 0, "\(surface) \(camera)")
                    }
                }
            }
        }
    }

    func testOnlyBridgesAndViaductsRing() {
        for camera in CorridorCameraPerspective.allCases {
            for speed in stride(from: 10, through: 300, by: 10) {
                let truss = mix(.steelTrussBridge, speed, camera).bridgeResonancePerMille
                XCTAssertGreaterThan(truss, mix(.slabViaduct, speed, camera).bridgeResonancePerMille, "\(camera) \(speed)")
                for surface in [TrackAcousticSurface.ballastOpen, .longTunnel, .undergroundMetro, .streetTramway] {
                    XCTAssertEqual(mix(surface, speed, camera).bridgeResonancePerMille, 0, "\(surface) \(camera) \(speed)")
                }
            }
        }
    }

    func testTheWeatherIsHeardOnlyInTheOpen() {
        for camera in CorridorCameraPerspective.allCases {
            for surface in TrackAcousticSurface.allCases where !surface.isOpenAir {
                XCTAssertEqual(mix(surface, 200, camera, weather: 1_000), mix(surface, 200, camera), "\(surface) \(camera)")
            }
            let calm = mix(.ballastOpen, 100, camera)
            let storm = mix(.ballastOpen, 100, camera, weather: 1_000)
            XCTAssertGreaterThan(storm.windRushGainPerMille, calm.windRushGainPerMille, "\(camera)")
            XCTAssertLessThan(storm.ambientCityGainPerMille, calm.ambientCityGainPerMille, "\(camera)")
            XCTAssertLessThan(storm.lowPassCutoffHz, calm.lowPassCutoffHz, "\(camera)")
        }
    }

    func testInputsOutOfRangeAreHeldToIt() {
        for surface in TrackAcousticSurface.allCases {
            for camera in CorridorCameraPerspective.allCases {
                XCTAssertEqual(mix(surface, 900, camera), mix(surface, JapanCorridorAudioSpec.speedCeilingKmh, camera), "\(surface)")
                XCTAssertEqual(mix(surface, 120, camera, weather: -40), mix(surface, 120, camera, weather: 0), "\(surface)")
                XCTAssertEqual(mix(surface, 120, camera, weather: 9_000), mix(surface, 120, camera, weather: 1_000), "\(surface)")
            }
        }
    }

    func testTwoFramesWorkedOutByHand() {
        XCTAssertEqual(mix(.ballastOpen, 130, .exteriorTrackside), CorridorAudioMixFrame(
            rollingNoiseGainPerMille: 820, motorTractionGainPerMille: 448, bridgeResonancePerMille: 0,
            tunnelReverbPerMille: 60, lowPassCutoffHz: 16_000, windRushGainPerMille: 520, ambientCityGainPerMille: 480
        ))
        XCTAssertEqual(mix(.longTunnel, 300, .cabInterior, weather: 700), CorridorAudioMixFrame(
            rollingNoiseGainPerMille: 394, motorTractionGainPerMille: 630, bridgeResonancePerMille: 0,
            tunnelReverbPerMille: 368, lowPassCutoffHz: 2_790, windRushGainPerMille: 294, ambientCityGainPerMille: 0
        ))
    }

    func testTheSameInputsGiveTheSameMix() {
        for surface in TrackAcousticSurface.allCases {
            for camera in CorridorCameraPerspective.allCases {
                for speed in stride(from: 0, through: 300, by: 37) {
                    XCTAssertEqual(mix(surface, speed, camera, weather: 333), mix(surface, speed, camera, weather: 333))
                }
            }
        }
    }

    func testTheTunnelPortalsPulse() {
        for camera in CorridorCameraPerspective.allCases {
            XCTAssertEqual(JapanCorridorAudioEngine.tunnelEntryPulsePerMille(surface: .longTunnel, speedKmh: 120, cameraPerspective: camera), 0)
            var previous = 0
            for speed in 121...300 {
                let pulse = JapanCorridorAudioEngine.tunnelEntryPulsePerMille(surface: .longTunnel, speedKmh: speed, cameraPerspective: camera)
                XCTAssertGreaterThanOrEqual(pulse, previous, "\(camera) \(speed)")
                previous = pulse
            }
            XCTAssertGreaterThan(previous, 0, "\(camera)")
            for surface in TrackAcousticSurface.allCases where surface != .longTunnel {
                XCTAssertEqual(JapanCorridorAudioEngine.tunnelEntryPulsePerMille(surface: surface, speedKmh: 300, cameraPerspective: camera), 0)
            }
        }
        XCTAssertEqual(JapanCorridorAudioEngine.tunnelEntryPulsePerMille(surface: .longTunnel, speedKmh: 300, cameraPerspective: .exteriorTrackside), 1_000)
    }

    func testRailJointsAndTramGongKeepTime() {
        XCTAssertEqual(JapanCorridorAudioEngine.rhythmIntervalMilliseconds(surface: .ballastOpen, speedKmh: 90), 1_000)
        XCTAssertEqual(JapanCorridorAudioEngine.rhythmIntervalMilliseconds(surface: .ballastOpen, speedKmh: 120), 750)
        XCTAssertEqual(JapanCorridorAudioEngine.rhythmIntervalMilliseconds(surface: .streetTramway, speedKmh: 20), 1_000)
        XCTAssertEqual(JapanCorridorAudioEngine.rhythmIntervalMilliseconds(surface: .streetTramway, speedKmh: 80), 800)
        for surface in TrackAcousticSurface.allCases {
            XCTAssertNil(JapanCorridorAudioEngine.rhythmIntervalMilliseconds(surface: surface, speedKmh: 0), "\(surface)")
        }
        for surface in [TrackAcousticSurface.slabViaduct, .steelTrussBridge, .longTunnel, .undergroundMetro] {
            XCTAssertNil(JapanCorridorAudioEngine.rhythmIntervalMilliseconds(surface: surface, speedKmh: 200), "\(surface)")
        }
    }

    // MARK: The melodies

    func testEveryRegionHasItsOwnShortOriginalMelodies() {
        XCTAssertEqual(JapanCorridorAudioSpec.regions, [.jpTokyo, .jpNagoya, .jpKansai, .jpSanyo, .fukuoka])
        XCTAssertTrue(JapanCorridorAudioSpec.regions.allSatisfy(\.isJapanRegion))
        let assignments = JapanCorridorAudioSpec.assignments
        XCTAssertEqual(assignments.count, JapanCorridorAudioSpec.regions.count * CorridorRailSystemKind.allCases.count)
        for region in JapanCorridorAudioSpec.regions {
            let own = assignments.filter { $0.region == region }
            XCTAssertEqual(own.map(\.system), CorridorRailSystemKind.allCases, "\(region)")
            XCTAssertEqual(Set(own.map(\.tonalStyle)).count, own.count, "no two of \(region)'s railways share a style")
            for system in CorridorRailSystemKind.allCases {
                XCTAssertEqual(JapanCorridorAudioSpec.assignment(for: region, system: system)?.system, system)
            }
        }
        for assignment in assignments {
            XCTAssertTrue(assignment.melodyID.hasPrefix("orig-"), assignment.melodyID)
            XCTAssertTrue(JapanCorridorAudioSpec.isOriginalMelodyID(assignment.melodyID), assignment.melodyID)
            XCTAssertLessThanOrEqual(assignment.maxPlaySeconds, 12, assignment.melodyID)
            XCTAssertGreaterThan(assignment.maxPlaySeconds, 0, assignment.melodyID)
            XCTAssertTrue(OriginalChimeAssignment.rootPitchRange.contains(assignment.rootPitch), assignment.melodyID)
            XCTAssertTrue(OriginalChimeAssignment.tempoRange.contains(assignment.tempoBPM), assignment.melodyID)
            XCTAssertEqual(assignment.priority, .departureMelody)
        }
        XCTAssertEqual(Set(assignments.map(\.melodyID)).count, assignments.count)
        XCTAssertEqual(Set(assignments.map(\.seedKey)).count, assignments.count)
        let shinkansen = assignments.filter { $0.system == .shinkansen }
        XCTAssertEqual(Set(shinkansen.map(\.tonalStyle)).count, JapanCorridorAudioSpec.regions.count,
                       "each region's Shinkansen sounds unlike the next")
        XCTAssertEqual(JapanCorridorAudioSpec.assignment(for: .jpTokyo, system: .shinkansen)?.melodyID, "orig-jp-tokyo-shinkansen")
        XCTAssertNil(JapanCorridorAudioSpec.assignment(for: .taiwan, system: .shinkansen))
        XCTAssertNil(JapanCorridorAudioSpec.assignment(for: .jpHokuriku, system: .shinkansen))
        XCTAssertEqual(JapanCorridorAudioSpec.seedKey(of: ""), 0x811C_9DC5)
    }

    func testACabinChimeGreetsEachRegionAcrossEachPortal() {
        let portals = JapanCorridorAudioSpec.corridorPortals
        XCTAssertEqual(portals.map(\.id), ["portal-kanmon", "portal-sanyo-kansai", "portal-tokaido-central", "portal-tokaido-east"])
        let chimes = JapanCorridorAudioSpec.crossRegionCabinChimes
        XCTAssertEqual(chimes.count, portals.count * 2)
        for portal in portals {
            let entered = chimes.filter { $0.portalID == portal.id }.map(\.enteringRegion)
            XCTAssertEqual(entered, [portal.toRegion, portal.fromRegion], portal.id)
        }
        for chime in chimes {
            XCTAssertTrue(JapanCorridorAudioSpec.isOriginalMelodyID(chime.melodyID), chime.melodyID)
            XCTAssertLessThanOrEqual(chime.maxPlaySeconds, JapanCorridorAudioSpec.maxMelodySeconds)
            XCTAssertEqual(chime.priority, .cabinChime)
            XCTAssertEqual(chime.tonalStyle, JapanCorridorAudioSpec.assignment(for: chime.enteringRegion, system: .shinkansen)?.tonalStyle)
        }
        XCTAssertEqual(Set(chimes.map(\.melodyID)).count, chimes.count)
        let melodies = Set(JapanCorridorAudioSpec.assignments.map(\.melodyID))
        XCTAssertTrue(chimes.allSatisfy { !melodies.contains($0.melodyID) })
    }

    // MARK: Who gives way

    func testLouderSoundsTurnQuieterOnesDownInOrder() {
        XCTAssertEqual(
            CorridorAudioPriority.allCases.sorted(),
            [.ambience, .departureMelody, .cabinChime, .stationAnnouncement, .safetyAlarm]
        )
        for priority in CorridorAudioPriority.allCases {
            XCTAssertEqual(JapanCorridorAudioEngine.duckingGainPerMille(for: priority, while: []), 1_000)
            XCTAssertEqual(JapanCorridorAudioEngine.duckingGainPerMille(for: priority, while: [priority]), 1_000)
            var previous = 1_000
            for louder in CorridorAudioPriority.allCases where louder > priority {
                let gain = JapanCorridorAudioEngine.duckingGainPerMille(for: priority, while: [louder])
                XCTAssertLessThan(gain, previous, "\(priority) under \(louder)")
                previous = gain
            }
            for quieter in CorridorAudioPriority.allCases where quieter < priority {
                XCTAssertEqual(JapanCorridorAudioEngine.duckingGainPerMille(for: priority, while: [quieter]), 1_000)
            }
        }
        XCTAssertEqual(JapanCorridorAudioEngine.duckingGainPerMille(for: .safetyAlarm, while: CorridorAudioPriority.allCases), 1_000)
        XCTAssertEqual(JapanCorridorAudioEngine.duckingGainPerMille(for: .ambience, while: [.departureMelody, .safetyAlarm]), 60)
        XCTAssertEqual(JapanCorridorAudioEngine.duckingGainPerMille(for: .departureMelody, while: [.cabinChime]), 500)
        XCTAssertEqual(
            JapanCorridorAudioEngine.mixOrder([.ambience, .departureMelody, .safetyAlarm, .stationAnnouncement, .cabinChime, .ambience]),
            [.safetyAlarm, .stationAnnouncement, .cabinChime, .departureMelody, .ambience, .ambience]
        )
    }

    // MARK: Codable

    func testFramesAndMelodiesReadBackAsWritten() throws {
        let frames = TrackAcousticSurface.allCases.flatMap { surface in
            CorridorCameraPerspective.allCases.map { mix(surface, 180, $0, weather: 400) }
        }
        let frameData = try JSONEncoder().encode(frames)
        XCTAssertEqual(try JSONDecoder().decode([CorridorAudioMixFrame].self, from: frameData), frames)
        let assignmentData = try JSONEncoder().encode(JapanCorridorAudioSpec.assignments)
        XCTAssertEqual(try JSONDecoder().decode([OriginalChimeAssignment].self, from: assignmentData), JapanCorridorAudioSpec.assignments)
    }

    func testOutOfShapeDataIsRefused() {
        let goodFrame = #"{"rollingNoiseGainPerMille":1,"motorTractionGainPerMille":2,"bridgeResonancePerMille":3,"tunnelReverbPerMille":4,"lowPassCutoffHz":5000,"windRushGainPerMille":5,"ambientCityGainPerMille":6}"#
        XCTAssertNoThrow(try JSONDecoder().decode(CorridorAudioMixFrame.self, from: Data(goodFrame.utf8)))
        for bad in [
            goodFrame.replacingOccurrences(of: #""rollingNoiseGainPerMille":1"#, with: #""rollingNoiseGainPerMille":1001"#),
            goodFrame.replacingOccurrences(of: #""windRushGainPerMille":5"#, with: #""windRushGainPerMille":-1"#),
            goodFrame.replacingOccurrences(of: #""lowPassCutoffHz":5000"#, with: #""lowPassCutoffHz":30000"#),
        ] {
            XCTAssertThrowsError(try JSONDecoder().decode(CorridorAudioMixFrame.self, from: Data(bad.utf8)), bad)
        }

        let goodMelody = #"{"region":"jp-tokyo","system":"shinkansen","melodyID":"orig-test-melody","tonalStyle":"majorBright","rootPitch":72,"tempoBPM":120,"maxPlaySeconds":12}"#
        XCTAssertNoThrow(try JSONDecoder().decode(OriginalChimeAssignment.self, from: Data(goodMelody.utf8)))
        for bad in [
            goodMelody.replacingOccurrences(of: #""maxPlaySeconds":12"#, with: #""maxPlaySeconds":13"#),
            goodMelody.replacingOccurrences(of: #""maxPlaySeconds":12"#, with: #""maxPlaySeconds":0"#),
            goodMelody.replacingOccurrences(of: "orig-test-melody", with: "station-melody"),
            goodMelody.replacingOccurrences(of: "orig-test-melody", with: "orig-Test"),
            goodMelody.replacingOccurrences(of: #""rootPitch":72"#, with: #""rootPitch":30"#),
            goodMelody.replacingOccurrences(of: #""tempoBPM":120"#, with: #""tempoBPM":200"#),
            goodMelody.replacingOccurrences(of: "jp-tokyo", with: "jp-nowhere"),
        ] {
            XCTAssertThrowsError(try JSONDecoder().decode(OriginalChimeAssignment.self, from: Data(bad.utf8)), bad)
        }
        XCTAssertNil(CorridorAudioMixFrame(
            rollingNoiseGainPerMille: 0, motorTractionGainPerMille: 0, bridgeResonancePerMille: 0,
            tunnelReverbPerMille: 0, lowPassCutoffHz: 100, windRushGainPerMille: 0, ambientCityGainPerMille: 0
        ))
        XCTAssertFalse(JapanCorridorAudioSpec.isOriginalMelodyID("orig-"))
    }
}
