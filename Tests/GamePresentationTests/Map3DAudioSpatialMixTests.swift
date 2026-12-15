import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1517: ``Map3DAudioSpatialMixRegistry`` and
/// ``Map3DAudioSpatialMixEngine`` — distance and speed, the steel bridge's
/// cap, tunnels, underground stations and buildings, the device voice
/// quotas with their deterministic tie-break, ducking at 500 permille, and
/// the sixteen verification cases the audit script recomputes.
final class Map3DAudioSpatialMixTests: XCTestCase {
    private typealias Registry = Map3DAudioSpatialMixRegistry
    private typealias Engine = Map3DAudioSpatialMixEngine

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func voice(_ id: String, _ category: Map3DAudioSourceCategory, _ distance: Int, _ speed: Int = 0, source: Map3DAcousticEnvironment = .openAir, listener: Map3DAcousticEnvironment = .openAir, occluders: Int = 0, followed: Bool = false) -> Map3DAudioVoiceInput {
        Map3DAudioVoiceInput(sourceID: id, category: category, distanceM: distance, speedKmh: speed, sourceEnvironment: source, listenerEnvironment: listener, occludingBuildings: occluders, isFollowedTrain: followed)
    }

    private func gain(_ category: Map3DAudioSourceCategory, _ distance: Int, _ speed: Int = 0, source: Map3DAcousticEnvironment = .openAir, listener: Map3DAcousticEnvironment = .openAir, occluders: Int = 0) -> Int {
        Engine.evaluate(voice("v", category, distance, speed, source: source, listener: listener, occluders: occluders)).finalGainPermille
    }

    private func caseNamed(_ id: String) throws -> Map3DAudioVerificationCase {
        try XCTUnwrap(Registry.verificationCases.first { $0.id == id })
    }

    private func voices(of id: String) throws -> [Map3DAudioVoiceInput] {
        try caseNamed(id).voices.map { try XCTUnwrap(Map3DAudioVoiceInput(spec: $0)) }
    }

    // MARK: Registry

    func testRegistryIsComplete() {
        XCTAssertEqual(Registry.sources.map(\.category), Map3DAudioSourceCategory.allCases)
        XCTAssertEqual(Registry.environments.map(\.environment), Map3DAcousticEnvironment.allCases)
        XCTAssertEqual(Registry.deviceQuotas.map(\.tier), Map3DAudioDeviceTier.allCases)
        XCTAssertEqual(Map3DAudioDeviceTier.allCases.map(Registry.maxActiveVoices), [12, 18, 24, 32])
        XCTAssertEqual(Registry.environments.filter(\.isEnclosed).map(\.environment), [.insideTunnel, .undergroundStation])

        let priorities = Dictionary(uniqueKeysWithValues: Registry.sources.map { ($0.category, $0.priority) })
        XCTAssertEqual(priorities, [.hornWhistle: 100, .stationChimeTTS: 90, .crossingBell: 80, .tractionMotor: 55, .railJointRoll: 45, .ambientCityNature: 20])
        XCTAssertEqual(Registry.followedTrainPriority, 75)

        for profile in Registry.sources {
            XCTAssertGreaterThan(profile.refDistanceM, 0, "\(profile.category)")
            XCTAssertLessThan(profile.refDistanceM, profile.maxAudibleDistanceM, "\(profile.category)")
        }

        XCTAssertEqual(Registry.scenarios.count, 12)
        XCTAssertEqual(Set(Registry.scenarios.map(\.id)).count, 12)
        XCTAssertEqual(Registry.verificationCases.count, 16)
        XCTAssertEqual(Set(Registry.verificationCases.map(\.id)).count, 16)
        let scenarioIDs = Set(Registry.scenarios.map(\.id))
        XCTAssertEqual(Set(Registry.verificationCases.map(\.scenarioID)), scenarioIDs)
        for verificationCase in Registry.verificationCases {
            XCTAssertEqual(verificationCase.kind == .mix, verificationCase.deviceTier != nil, verificationCase.id)
        }
        let regions = Set(Registry.scenarios.map(\.region))
        XCTAssertTrue(regions.contains("taiwan"))
        XCTAssertTrue(regions.contains("hongkong"))
        XCTAssertTrue(regions.contains("rovaniemi"))
        XCTAssertFalse(regions.isDisjoint(with: ["jp-tokyo", "jp-kansai", "fukuoka"]))
    }

    func testTunablesDescribeTheRegistryAndPendingIsEveryGameDefault() {
        var actual: [String: Int] = [
            "gainCeilingPermille": Registry.gainCeilingPermille,
            "silenceDeciDb": Registry.silenceDeciDb,
            "bridgeResonanceBoostPermille": Registry.bridgeResonanceBoostPermille,
            "openAirLowPassHz": Registry.openAirLowPassHz,
            "occlusionStepHz": Registry.occlusionStepHz,
            "occlusionFloorHz": Registry.occlusionFloorHz,
            "muffledLowPassHz": Registry.muffledLowPassHz,
            "muffledGainPermille": Registry.muffledGainPermille,
            "enclosedLowPassHz": Registry.enclosedLowPassHz,
            "enclosedReverbWetPermille": Registry.enclosedReverbWetPermille,
            "followedTrainPriority": Registry.followedTrainPriority,
            "duckTriggerPermille": Registry.duckTriggerPermille,
            "duckGainPermille": Registry.duckGainPermille,
            "urbanCanyon.openReverbWetPermille": Registry.environment(.urbanCanyon).openReverbWetPermille,
        ]
        for profile in Registry.sources {
            let name = profile.category.rawValue
            actual["\(name).refDistanceM"] = profile.refDistanceM
            actual["\(name).maxAudibleDistanceM"] = profile.maxAudibleDistanceM
            actual["\(name).priority"] = profile.priority
            if profile.fullSpeedKmh > 0 {
                actual["\(name).minSpeedKmh"] = profile.minSpeedKmh
                actual["\(name).fullSpeedKmh"] = profile.fullSpeedKmh
                actual["\(name).stationaryFloorPermille"] = profile.stationaryFloorPermille
            }
        }
        for quota in Registry.deviceQuotas {
            actual["maxActiveVoices.\(quota.tier.rawValue)"] = quota.maxActiveVoices
        }
        let registered = Dictionary(uniqueKeysWithValues: Registry.tunables.map { ($0.key, $0.value) })
        XCTAssertEqual(registered, actual)

        let exact = Registry.tunables.filter { $0.basis == .exactMath }.map(\.key)
        XCTAssertEqual(exact, ["gainCeilingPermille", "silenceDeciDb"])
        XCTAssertEqual(Registry.pendingItems.count, Registry.tunables.count - 2)
        let pending = Set(Registry.pendingItems.map(\.key))
        for category in Map3DAudioSourceCategory.allCases {
            XCTAssertTrue(pending.contains("\(category.rawValue).refDistanceM"))
            XCTAssertTrue(pending.contains("\(category.rawValue).maxAudibleDistanceM"))
        }
        for key in ["muffledLowPassHz", "enclosedLowPassHz", "occlusionFloorHz", "maxActiveVoices.gb4", "maxActiveVoices.gb12Plus"] {
            XCTAssertTrue(pending.contains(key), key)
        }
    }

    // MARK: 1. Distance, speed and bridge

    func testDistanceBoundariesOfEverySource() {
        for profile in Registry.sources {
            let category = profile.category
            XCTAssertEqual(Engine.distanceGainPermille(category: category, distanceM: 0), 1_000, "\(category)")
            XCTAssertEqual(Engine.distanceGainPermille(category: category, distanceM: profile.refDistanceM), 1_000, "\(category)")
            XCTAssertLessThan(Engine.distanceGainPermille(category: category, distanceM: profile.refDistanceM + 1), 1_000, "\(category)")
            let atMax = Engine.distanceGainPermille(category: category, distanceM: profile.maxAudibleDistanceM)
            switch profile.rolloff {
            case .linear: XCTAssertEqual(atMax, 0, "\(category)")
            case .inverse: XCTAssertEqual(atMax, 1_000 * profile.refDistanceM / profile.maxAudibleDistanceM, "\(category)")
            }
            XCTAssertEqual(Engine.distanceGainPermille(category: category, distanceM: profile.maxAudibleDistanceM + 1), 0, "\(category)")
            XCTAssertEqual(gain(category, profile.maxAudibleDistanceM + 1, 200), 0, "\(category)")
            XCTAssertEqual(Engine.attenuationDeciDb(gainPermille: gain(category, profile.maxAudibleDistanceM + 1, 200)), -600)
            var previous = 1_000
            for distance in stride(from: 0, through: profile.maxAudibleDistanceM + 10, by: 5) {
                let value = Engine.distanceGainPermille(category: category, distanceM: distance)
                XCTAssertLessThanOrEqual(value, previous, "\(category) at \(distance) m")
                XCTAssertGreaterThanOrEqual(value, 0)
                previous = value
            }
        }
        XCTAssertEqual(Engine.distanceGainPermille(category: .crossingBell, distanceM: 40), 875)
        XCTAssertEqual(Engine.distanceGainPermille(category: .hornWhistle, distanceM: 2_000), 25)
        XCTAssertEqual(Engine.distanceGainPermille(category: .hornWhistle, distanceM: 2_001), 0)
        XCTAssertEqual(Engine.distanceGainPermille(category: .tractionMotor, distanceM: -5), 1_000)
    }

    func testStoppedTrainRollsSilentlyAndTheMotorKeepsItsFloor() {
        XCTAssertEqual(Engine.speedFactorPermille(category: .railJointRoll, speedKmh: 0), 0)
        XCTAssertEqual(Engine.speedFactorPermille(category: .railJointRoll, speedKmh: 2), 0)
        XCTAssertGreaterThan(Engine.speedFactorPermille(category: .railJointRoll, speedKmh: 3), 0)
        XCTAssertEqual(gain(.railJointRoll, 1, 0), 0)
        XCTAssertEqual(gain(.railJointRoll, 1, 0, source: .steelBridge), 0, "a stopped train on a bridge does not rumble")
        XCTAssertEqual(Engine.speedFactorPermille(category: .tractionMotor, speedKmh: 0), 150)
        XCTAssertEqual(gain(.tractionMotor, 12, 0), 150)
        XCTAssertEqual(Engine.speedFactorPermille(category: .tractionMotor, speedKmh: 160), 1_000)
        XCTAssertEqual(Engine.speedFactorPermille(category: .tractionMotor, speedKmh: 400), 1_000)
        for category in [Map3DAudioSourceCategory.tractionMotor, .railJointRoll] {
            var previous = -1
            for speed in 0...320 {
                let value = Engine.speedFactorPermille(category: category, speedKmh: speed)
                XCTAssertGreaterThanOrEqual(value, previous, "\(category) at \(speed) km/h")
                previous = value
            }
        }
        for category in [Map3DAudioSourceCategory.crossingBell, .stationChimeTTS, .hornWhistle, .ambientCityNature] {
            XCTAssertEqual(Engine.speedFactorPermille(category: category, speedKmh: 0), 1_000)
            XCTAssertEqual(Engine.speedFactorPermille(category: category, speedKmh: 300), 1_000)
        }
    }

    func testSteelBridgeBoostIsCappedAtOneThousand() {
        let near = Engine.spatialGain(category: .railJointRoll, distanceM: 10, speedKmh: 130, sourceEnvironment: .steelBridge)
        XCTAssertEqual(near.bridgeBoostPermille, 200)
        XCTAssertEqual(near.spatialGainPermille, 1_000)
        let motor = Engine.spatialGain(category: .tractionMotor, distanceM: 10, speedKmh: 130, sourceEnvironment: .steelBridge)
        XCTAssertEqual(motor.speedFactorPermille, 840)
        XCTAssertEqual(motor.spatialGainPermille, 1_000)
        let far = Engine.spatialGain(category: .railJointRoll, distanceM: 60, speedKmh: 100, sourceEnvironment: .steelBridge)
        XCTAssertEqual(far.spatialGainPermille, 192 + 200)
        let ground = Engine.spatialGain(category: .railJointRoll, distanceM: 60, speedKmh: 100, sourceEnvironment: .openAir)
        XCTAssertEqual(ground.spatialGainPermille, 192)
        let bell = Engine.spatialGain(category: .crossingBell, distanceM: 60, speedKmh: 0, sourceEnvironment: .steelBridge)
        XCTAssertEqual(bell.bridgeBoostPermille, 0)
        let beyond = Engine.spatialGain(category: .railJointRoll, distanceM: 501, speedKmh: 130, sourceEnvironment: .steelBridge)
        XCTAssertEqual(beyond.spatialGainPermille, 0, "the bridge never makes a sound beyond its range audible")
        for distance in 0...600 {
            for speed in stride(from: 0, through: 300, by: 30) {
                for category in Map3DAudioSourceCategory.allCases {
                    let value = Engine.spatialGain(category: category, distanceM: distance, speedKmh: speed, sourceEnvironment: .steelBridge).spatialGainPermille
                    XCTAssertTrue((0...1_000).contains(value))
                }
            }
        }
    }

    // MARK: 2. Tunnel, underground and buildings

    func testTunnelUndergroundAndBuildingFilters() {
        let muffled = Map3DAcousticFilter(lowPassCutoffHz: 1_200, reverbWetPermille: 0, gainPermille: 350)
        XCTAssertEqual(Engine.acousticFilter(source: .insideTunnel, listener: .openAir, occludingBuildings: 0), muffled)
        XCTAssertEqual(Engine.acousticFilter(source: .insideTunnel, listener: .steelBridge, occludingBuildings: 3), muffled)
        XCTAssertEqual(Engine.acousticFilter(source: .openAir, listener: .insideTunnel, occludingBuildings: 0), muffled)
        XCTAssertEqual(Engine.acousticFilter(source: .undergroundStation, listener: .urbanCanyon, occludingBuildings: 0), muffled)

        let enclosed = Map3DAcousticFilter(lowPassCutoffHz: 6_500, reverbWetPermille: 450, gainPermille: 1_000)
        XCTAssertEqual(Engine.acousticFilter(source: .insideTunnel, listener: .insideTunnel, occludingBuildings: 0), enclosed)
        XCTAssertEqual(Engine.acousticFilter(source: .undergroundStation, listener: .undergroundStation, occludingBuildings: 2), enclosed)
        XCTAssertEqual(Engine.acousticFilter(source: .insideTunnel, listener: .undergroundStation, occludingBuildings: 0), enclosed)

        let cutoffs = (0...10).map { Engine.acousticFilter(source: .openAir, listener: .openAir, occludingBuildings: $0).lowPassCutoffHz }
        XCTAssertEqual(cutoffs, [18_000, 15_500, 13_000, 10_500, 8_000, 5_500, 3_000, 2_200, 2_200, 2_200, 2_200])
        XCTAssertEqual(Engine.acousticFilter(source: .openAir, listener: .openAir, occludingBuildings: 99).lowPassCutoffHz, 2_200)
        XCTAssertEqual(Engine.acousticFilter(source: .openAir, listener: .urbanCanyon, occludingBuildings: 3), Map3DAcousticFilter(lowPassCutoffHz: 10_500, reverbWetPermille: 150, gainPermille: 1_000))
        XCTAssertEqual(Engine.acousticFilter(source: .steelBridge, listener: .openAir, occludingBuildings: 0), Map3DAcousticFilter(lowPassCutoffHz: 18_000, reverbWetPermille: 0, gainPermille: 1_000))

        XCTAssertEqual(gain(.tractionMotor, 80, 90, source: .insideTunnel), 157 * 350 / 1_000)
    }

    func testAttenuationTableAndFormatting() {
        let table = Registry.decibelTablePpm
        XCTAssertEqual(table.count, 61)
        XCTAssertEqual(table.first, 1_000_000)
        XCTAssertEqual(table.last, 1_000)
        XCTAssertEqual(table[20], 100_000)
        XCTAssertEqual(table[40], 10_000)
        XCTAssertTrue(zip(table, table.dropFirst()).allSatisfy { $0 > $1 })
        XCTAssertEqual(Engine.attenuationDeciDb(gainPermille: 1_000), 0)
        XCTAssertEqual(Engine.attenuationDeciDb(gainPermille: 1_200), 0)
        XCTAssertEqual(Engine.attenuationDeciDb(gainPermille: 501), -60)
        XCTAssertEqual(Engine.attenuationDeciDb(gainPermille: 100), -200)
        XCTAssertEqual(Engine.attenuationDeciDb(gainPermille: 1), -600)
        XCTAssertEqual(Engine.attenuationDeciDb(gainPermille: 0), -600)
        var previous = -600
        for gain in 0...1_000 {
            let value = Engine.attenuationDeciDb(gainPermille: gain)
            XCTAssertGreaterThanOrEqual(value, previous)
            XCTAssertTrue((-600...0).contains(value))
            previous = value
        }
        XCTAssertEqual(Engine.formatDeciDb(0), "0.0")
        XCTAssertEqual(Engine.formatDeciDb(-5), "-0.5")
        XCTAssertEqual(Engine.formatDeciDb(-123), "-12.3")
        XCTAssertEqual(Engine.formatDeciDb(-600), "-60.0")
    }

    // MARK: 3. Voice pool and ducking

    func testGB4ShinjukuKeepsMelodyFollowedTrainAndNearestCrossing() throws {
        let voices = try voices(of: "C01-shinjuku-gb4-36-voices")
        XCTAssertEqual(voices.count, 36)
        let mix = Engine.mix(voices, tier: .gb4)
        XCTAssertEqual(mix.maxActiveVoices, 12)
        XCTAssertEqual(mix.active.count, 12)
        XCTAssertEqual(mix.audibleCount, 34)
        XCTAssertEqual(mix.silent.map(\.sourceID), ["xing-far-2", "xing-far-3"])
        let kept = mix.active.map(\.result.sourceID)
        XCTAssertEqual(Array(kept.prefix(4)), ["chime-shinjuku-p14", "xing-okubo-1", "follow-e235-motor", "follow-e235-rail"])
        XCTAssertFalse(mix.active.contains { $0.result.category == .railJointRoll && !$0.result.input.isFollowedTrain })
        XCTAssertFalse(mix.active.contains { $0.result.category == .ambientCityNature })
        XCTAssertTrue(mix.culled.contains { $0.sourceID == "chuo-rapid-01-rail" })
        XCTAssertTrue(mix.duckingActive)
        XCTAssertEqual(mix.bgmDuckPermille, 650)

        // The same voices in any order give the same mix.
        XCTAssertEqual(Engine.mix(voices.reversed(), tier: .gb4).active.map(\.result.sourceID), kept)
        for shift in [1, 7, 13, 29] {
            let rotated = Array(voices[shift...] + voices[..<shift])
            XCTAssertEqual(Engine.lines(for: Engine.mix(rotated, tier: .gb4)), try caseNamed("C01-shinjuku-gb4-36-voices").expected)
        }

        // Larger devices keep more, in the same order.
        let gb8 = Engine.mix(voices, tier: .gb8)
        XCTAssertEqual(gb8.active.count, 24)
        XCTAssertEqual(Array(gb8.active.map(\.result.sourceID).prefix(12)), kept)
        XCTAssertEqual(Engine.mix(voices, tier: .gb12Plus).active.count, 32)
    }

    func testTieBreakIsByIdAfterRankAndDistance() throws {
        let mix = Engine.mix(try voices(of: "C16-kansai-gb6-tie-break"), tier: .gb6)
        let kept = mix.active.map(\.result.sourceID)
        XCTAssertEqual(Array(kept[1...6]), ["xing-kyoto-a", "xing-kyoto-b", "xing-kyoto-c", "xing-kyoto-d", "follow-kansai-motor", "follow-kansai-rail"])
        XCTAssertEqual(kept.last, "ambient-kansai-2")
        XCTAssertEqual(mix.culled.map(\.sourceID), ["ambient-kansai-3", "ambient-kansai-4"])

        let a = Engine.evaluate(voice("b-id", .tractionMotor, 50, 60))
        let b = Engine.evaluate(voice("a-id", .tractionMotor, 50, 60))
        XCTAssertTrue(Engine.precedes(b, a))
        XCTAssertFalse(Engine.precedes(a, b))
        let near = Engine.evaluate(voice("z-id", .tractionMotor, 49, 60))
        XCTAssertTrue(Engine.precedes(near, b))
        let followedHorn = Engine.evaluate(voice("horn", .hornWhistle, 900, followed: true))
        XCTAssertEqual(followedHorn.priority, 100)
        XCTAssertEqual(Engine.evaluate(voice("m", .tractionMotor, 900, 10, followed: true)).priority, 75)
        XCTAssertEqual(Engine.evaluate(voice("x", .crossingBell, 20, followed: true)).priority, 80)
    }

    func testDuckingBoundaryIsFiveHundredPermille() {
        for category in [Map3DAudioSourceCategory.stationChimeTTS, .hornWhistle] {
            XCTAssertFalse(Engine.isDuckTrigger(category: category, gainPermille: 499))
            XCTAssertTrue(Engine.isDuckTrigger(category: category, gainPermille: 500))
        }
        for category in [Map3DAudioSourceCategory.crossingBell, .tractionMotor, .railJointRoll, .ambientCityNature] {
            XCTAssertFalse(Engine.isDuckTrigger(category: category, gainPermille: 1_000))
        }
        XCTAssertEqual(gain(.stationChimeTTS, 115), 500)
        XCTAssertEqual(gain(.stationChimeTTS, 116), 494)

        let ambient = voice("bed", .ambientCityNature, 300)
        let on = Engine.mix([voice("tts", .stationChimeTTS, 115), ambient], tier: .gb4)
        XCTAssertTrue(on.duckingActive)
        XCTAssertEqual(on.bgmDuckPermille, 650)
        XCTAssertEqual(on.active.first { $0.result.sourceID == "bed" }?.mixedGainPermille, 714 * 650 / 1_000)
        XCTAssertEqual(on.active.first { $0.result.sourceID == "tts" }?.mixedGainPermille, 500, "the announcement itself is not ducked")

        let off = Engine.mix([voice("tts", .stationChimeTTS, 116), ambient], tier: .gb4)
        XCTAssertFalse(off.duckingActive)
        XCTAssertEqual(off.bgmDuckPermille, 1_000)
        XCTAssertEqual(off.active.first { $0.result.sourceID == "bed" }?.mixedGainPermille, 714)

        // A horn that lost its slot does not duck: only what plays counts.
        var crowd = (0..<12).map { voice("horn-\($0 < 10 ? "0" : "")\($0)", .hornWhistle, 1_000 + $0) }
        crowd.append(voice("chime", .stationChimeTTS, 10))
        let pool = Engine.mix(crowd, tier: .gb4)
        XCTAssertEqual(pool.culled.map(\.sourceID), ["chime"])
        XCTAssertFalse(pool.duckingActive)
    }

    // MARK: 4. Verification cases

    func testSixteenVerificationCasesMatchVerbatim() throws {
        XCTAssertEqual(Engine.verifyAllCases(), [])
        for verificationCase in Registry.verificationCases {
            XCTAssertEqual(Engine.lines(for: verificationCase), verificationCase.expected, verificationCase.id)
        }
        let changed = try caseNamed("C02-sanli-tunnel-muffled")
        let broken = Map3DAudioVerificationCase(id: changed.id, scenarioID: changed.scenarioID, kind: changed.kind, deviceTier: changed.deviceTier, voices: changed.voices, expected: changed.expected.map { $0.replacingOccurrences(of: "lp=1200Hz", with: "lp=1300Hz") })
        XCTAssertEqual(Engine.verifyAllCases([broken]), ["C02-sanli-tunnel-muffled: differs at line 1"])
        XCTAssertTrue(try caseNamed("C02-sanli-tunnel-muffled").expected[0].contains("lp=1200Hz wet=0‰ occl=350‰"))
        XCTAssertTrue(try caseNamed("C03-taipei-metro-platform-reverb").expected[0].contains("lp=6500Hz wet=450‰"))
        XCTAssertTrue(try caseNamed("C05-steel-bridge-capped").expected[0].contains("bridge=+200‰ spatial=1000‰"))
        XCTAssertTrue(try caseNamed("C08-stopped-train-rail-zero").expected[0].contains("v=0kmh"))
        XCTAssertTrue(try caseNamed("C08-stopped-train-rail-zero").expected[0].contains("gain=0‰ att=-60.0dB"))
        XCTAssertTrue(try caseNamed("C10-hongkong-canyon-3-buildings").expected[0].contains("lp=10500Hz"))
        XCTAssertTrue(try caseNamed("C12-taipei-tts-duck-on").expected[0].hasSuffix("duck=on bgm=650‰"))
        XCTAssertTrue(try caseNamed("C13-fukuoka-seaside-duck-off").expected[0].hasSuffix("duck=off bgm=1000‰"))
    }

    func testCaseTextMatchesTheAuditScript() throws {
        let url = Self.root.appendingPathComponent("tools/map3d-preview/audio_spatial_mix_audit.py")
        guard let script = try? String(contentsOf: url, encoding: .utf8) else {
            throw XCTSkip("audit script not found at \(url.path)")
        }
        let line = try XCTUnwrap(script.split(separator: "\n").first { $0.hasPrefix("CASE_LINES_FNV1A64 = 0x") })
        let hex = String(line.dropFirst("CASE_LINES_FNV1A64 = 0x".count))
        XCTAssertEqual(UInt64(hex, radix: 16), Engine.caseTextDigest())
    }

    func testDecisionListsEveryCaseScenarioAndValue() throws {
        let url = Self.root.appendingPathComponent("docs/decisions/1517.md")
        guard let decision = try? String(contentsOf: url, encoding: .utf8) else {
            throw XCTSkip("decision not found at \(url.path)")
        }
        XCTAssertTrue(decision.hasPrefix("### 1517. "))
        for verificationCase in Registry.verificationCases {
            XCTAssertTrue(decision.contains("`\(verificationCase.id)`"), verificationCase.id)
        }
        for scenario in Registry.scenarios {
            XCTAssertTrue(decision.contains("`\(scenario.id)`"), scenario.id)
        }
        for tunable in Registry.tunables {
            XCTAssertTrue(decision.contains("| `\(tunable.key)` |"), tunable.key)
        }
    }

    // MARK: Values

    func testVoiceSpecParsing() {
        let parsed = Map3DAudioVoiceInput(spec: "a-1|hornWhistle|12|3|steelBridge|urbanCanyon|2|1")
        XCTAssertEqual(parsed, voice("a-1", .hornWhistle, 12, 3, source: .steelBridge, listener: .urbanCanyon, occluders: 2, followed: true))
        XCTAssertNil(Map3DAudioVoiceInput(spec: "a|hornWhistle|12|3|steelBridge|urbanCanyon|2"))
        XCTAssertNil(Map3DAudioVoiceInput(spec: "a|horn|12|3|openAir|openAir|0|0"))
        XCTAssertNil(Map3DAudioVoiceInput(spec: "a|hornWhistle|-1|3|openAir|openAir|0|0"))
        XCTAssertNil(Map3DAudioVoiceInput(spec: "a|hornWhistle|1|3|openAir|cave|0|0"))
        XCTAssertNil(Map3DAudioVoiceInput(spec: "a|hornWhistle|1|3|openAir|openAir|0|2"))
        XCTAssertNil(Map3DAudioVoiceInput(spec: "|hornWhistle|1|3|openAir|openAir|0|0"))
        XCTAssertNil(Map3DAudioVoiceInput(spec: "列車|hornWhistle|1|3|openAir|openAir|0|0"))
    }

    func testCodableRoundTripAndDeterminism() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let cases = try JSONDecoder().decode([Map3DAudioVerificationCase].self, from: encoder.encode(Registry.verificationCases))
        XCTAssertEqual(cases, Registry.verificationCases)
        let tunables = try JSONDecoder().decode([Map3DAudioTunable].self, from: encoder.encode(Registry.tunables))
        XCTAssertEqual(tunables, Registry.tunables)
        let mix = Engine.mix(try voices(of: "C12-taipei-tts-duck-on"), tier: .gb4)
        XCTAssertEqual(try JSONDecoder().decode(Map3DAudioMixResult.self, from: encoder.encode(mix)), mix)
        XCTAssertEqual(try encoder.encode(mix), try encoder.encode(Engine.mix(try voices(of: "C12-taipei-tts-duck-on"), tier: .gb4)))
    }
}
