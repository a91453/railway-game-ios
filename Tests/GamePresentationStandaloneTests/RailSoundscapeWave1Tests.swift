import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2264: ``RailSoundscapeWave1Spec`` and ``RailSoundscapeWave1Engine``.
/// Android holds the same 48 kHz constants, profiles, original copyright-free
/// chime sequences, sixteen standard cases, 10,000 random SplitMix64 questions,
/// and Swift source-sync locks in `RailSoundscapeWave1EngineTest.kt`.
final class RailSoundscapeWave1Tests: XCTestCase {
    private typealias Spec = RailSoundscapeWave1Spec
    private typealias Engine = RailSoundscapeWave1Engine

    // MARK: - 48 kHz Baseline & Catalogue Completeness

    func testBaseline48kHzConstantsAndProfilesAreComplete() {
        XCTAssertEqual(Spec.contractVersion, 1)
        XCTAssertEqual(Spec.sampleRateHz, 48_000)
        XCTAssertEqual(Spec.nyquistHz, 24_000)
        XCTAssertEqual(Spec.samplesPerMs, 48)
        XCTAssertEqual(Spec.frameBlockSamples, Spec.frameBlockDurationMs * Spec.samplesPerMs)
        XCTAssertEqual(Spec.speedOfSoundMps, 343)

        XCTAssertEqual(
            RailSoundscapeVehicleClass.allCases.map(\.rawValue),
            ["high-speed-viaduct", "freight-diesel", "commuter-emu", "light-rail"]
        )
        XCTAssertEqual(
            RailSoundscapeCameraView.allCases.map(\.rawValue),
            ["exterior-trackside", "exterior-aerial", "cab-interior", "passenger-saloon"]
        )
        XCTAssertEqual(Spec.vehicleProfiles.map(\.vehicleClass), RailSoundscapeVehicleClass.allCases)
        XCTAssertEqual(Spec.cameraProfiles.map(\.cameraView), RailSoundscapeCameraView.allCases)

        for vehicle in RailSoundscapeVehicleClass.allCases {
            let p = Spec.vehicleProfile(for: vehicle)
            XCTAssertEqual(p.vehicleClass, vehicle)
            XCTAssertGreaterThan(p.referenceSpeedKmh, p.windOnsetSpeedKmh)
            XCTAssertGreaterThan(p.windOnsetSpeedKmh, p.rollingMinSpeedKmh)
            XCTAssertGreaterThan(p.exteriorSilenceDistanceM, p.exteriorReferenceDistanceM)
            XCTAssertGreaterThan(p.baseOpenAirLowPassHz, p.cabLowPassHz)
            XCTAssertGreaterThan(p.cabLowPassHz, p.saloonLowPassHz)
            XCTAssertGreaterThanOrEqual(p.saloonLowPassHz, Spec.lowPassMinHz)
            XCTAssertTrue(Spec.isOriginalChimeID(p.defaultChimeID), p.defaultChimeID)
            XCTAssertNotNil(Spec.chimeSequence(id: p.defaultChimeID), p.defaultChimeID)
        }
    }

    // MARK: - FNV-1a 64-bit & 16 Standard Cases

    func testFnv1a64ReferenceVectors() {
        XCTAssertEqual(Spec.fnv1a64(""), 0xcbf2_9ce4_8422_2325)
        XCTAssertEqual(Spec.fnv1a64("a"), 0xaf63_dc4c_8601_ec8c)
        XCTAssertEqual(Spec.fnv1a64("foobar"), 0x8594_4171_f739_67e8)
    }

    func testAllSixteenStandardCasesAndCorpusDigestMatchBitForBit() {
        XCTAssertEqual(Spec.cases.count, 16)
        XCTAssertEqual(
            Spec.cases.map(\.id),
            (1...16).map { $0 < 10 ? "C0\($0)" : "C\($0)" }
        )
        XCTAssertEqual(Engine.verifyAllCases(), [])
        for worked in Spec.cases {
            let actual = Engine.answer(worked)
            XCTAssertEqual(actual, worked.expected, worked.id)
            XCTAssertEqual(Spec.fnv1a64(actual), worked.digest, worked.id)
        }
        XCTAssertEqual(Engine.casesCorpusDigest(), Spec.standardCasesCorpusDigest)
    }

    func testCodableRoundTripAndVerifyAllCasesMismatchDetection() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        for worked in Spec.cases {
            let output = Engine.solve(worked.input)
            let data = try encoder.encode(output)
            let decoded = try decoder.decode(RailSoundscapeMixOutput.self, from: data)
            XCTAssertEqual(decoded, output, worked.id)
        }
        let sample = Spec.cases[0]
        let badText = RailSoundscapeStandardCase(id: "BAD1", input: sample.input, expected: "wrong", digest: sample.digest)
        let badDigest = RailSoundscapeStandardCase(id: "BAD2", input: sample.input, expected: sample.expected, digest: sample.digest ^ 1)
        XCTAssertEqual(Engine.verifyAllCases([badText, badDigest, sample]), ["BAD1: text mismatch", "BAD2: digest mismatch"])
    }

    // MARK: - Rolling-Stock Acoustic Differentiation

    func testVehicleAcousticSignaturesAreDistinct() {
        // High-speed viaduct at 300 km/h: aerodynamic wind shear and viaduct resonance dominate.
        let hsr = Engine.solve(RailSoundscapeFrameInput(
            speedKmh: 300, vehicleClass: .highSpeedViaduct, cameraView: .exteriorTrackside,
            distanceM: 25, onViaduct: true
        ))
        XCTAssertGreaterThan(hsr.windShearGainPermille, hsr.propulsionGainPermille)
        XCTAssertGreaterThan(hsr.windShearGainPermille, hsr.railImpactGainPermille)
        XCTAssertGreaterThan(hsr.viaductResonanceGainPermille, hsr.propulsionGainPermille)

        // Freight diesel at 0 km/h keeps strong diesel idle while other classes stay quiet.
        let freightIdle = Engine.solve(RailSoundscapeFrameInput(
            speedKmh: 0, vehicleClass: .freightDiesel, cameraView: .exteriorTrackside, distanceM: 20
        ))
        let emuIdle = Engine.solve(RailSoundscapeFrameInput(
            speedKmh: 0, vehicleClass: .commuterEMU, cameraView: .exteriorTrackside, distanceM: 20
        ))
        let hsrIdle = Engine.solve(RailSoundscapeFrameInput(
            speedKmh: 0, vehicleClass: .highSpeedViaduct, cameraView: .exteriorTrackside, distanceM: 20
        ))
        XCTAssertEqual(freightIdle.propulsionGainPermille, 460)
        XCTAssertEqual(freightIdle.railImpactGainPermille, 0)
        XCTAssertGreaterThan(freightIdle.propulsionGainPermille, emuIdle.propulsionGainPermille * 3)
        XCTAssertGreaterThan(freightIdle.propulsionGainPermille, hsrIdle.propulsionGainPermille * 5)

        // Freight diesel at cruising speed: low-frequency rail impact dominates over light wind shear.
        let freightCruise = Engine.solve(RailSoundscapeFrameInput(
            speedKmh: 90, vehicleClass: .freightDiesel, cameraView: .exteriorTrackside, distanceM: 30
        ))
        XCTAssertGreaterThan(freightCruise.railImpactGainPermille, freightCruise.windShearGainPermille * 3)

        // Commuter EMU traction leads over rail impact at mid-high commuter speed.
        let commuter = Engine.solve(RailSoundscapeFrameInput(
            speedKmh: 90, vehicleClass: .commuterEMU, cameraView: .exteriorTrackside, distanceM: 20
        ))
        XCTAssertGreaterThan(commuter.propulsionGainPermille, commuter.railImpactGainPermille)

        // Light rail has the most compact audible range.
        let lrtSilence = Spec.vehicleProfile(for: .lightRail).exteriorSilenceDistanceM
        XCTAssertLessThan(lrtSilence, Spec.vehicleProfile(for: .commuterEMU).exteriorSilenceDistanceM)
        XCTAssertLessThan(Spec.vehicleProfile(for: .commuterEMU).exteriorSilenceDistanceM, Spec.vehicleProfile(for: .freightDiesel).exteriorSilenceDistanceM)
        XCTAssertLessThan(Spec.vehicleProfile(for: .freightDiesel).exteriorSilenceDistanceM, Spec.vehicleProfile(for: .highSpeedViaduct).exteriorSilenceDistanceM)
    }

    // MARK: - Camera Filtering, Low-Pass, Viaduct & Tunnel Acoustics

    func testInteriorLowPassIsStrictlyLowerThanOpenAirExteriorAtAllDistances() {
        for vehicle in RailSoundscapeVehicleClass.allCases {
            let cab = Engine.solve(RailSoundscapeFrameInput(
                speedKmh: 120, vehicleClass: vehicle, cameraView: .cabInterior, distanceM: 500
            ))
            let saloon = Engine.solve(RailSoundscapeFrameInput(
                speedKmh: 120, vehicleClass: vehicle, cameraView: .passengerSaloon, distanceM: 500
            ))
            XCTAssertEqual(cab.effectiveDistanceM, 0)
            XCTAssertEqual(cab.propagationDelayMs, 0)
            XCTAssertEqual(saloon.propagationDelayMs, 0)
            XCTAssertLessThan(saloon.lowPassCutoffHz, cab.lowPassCutoffHz)

            for exteriorView in [RailSoundscapeCameraView.exteriorTrackside, .exteriorAerial] {
                for distance: Int64 in [0, 20, 200, 1_500, 5_000] {
                    let ext = Engine.solve(RailSoundscapeFrameInput(
                        speedKmh: 120, vehicleClass: vehicle, cameraView: exteriorView, distanceM: distance
                    ))
                    XCTAssertLessThan(cab.lowPassCutoffHz, ext.lowPassCutoffHz, "\(vehicle) \(exteriorView) \(distance)")
                }
            }
        }
    }

    func testTunnelEarlyReflectionDecayAndAerialMuffling() {
        let tunnelTrackside = Engine.solve(RailSoundscapeFrameInput(
            speedKmh: 200, vehicleClass: .highSpeedViaduct, cameraView: .exteriorTrackside,
            distanceM: 30, inTunnel: true, onViaduct: true
        ))
        XCTAssertEqual(tunnelTrackside.viaductResonanceGainPermille, 0, "tunnel supersedes open viaduct")
        XCTAssertEqual(tunnelTrackside.earlyReflectionDelayMs, Spec.tunnelEarlyReflectionMs)
        XCTAssertEqual(tunnelTrackside.earlyReflectionSamples48k, Spec.tunnelEarlyReflectionMs * 48)
        XCTAssertEqual(tunnelTrackside.reverbDecayMs, Spec.tunnelReverbDecayMs)
        XCTAssertEqual(tunnelTrackside.reverbWetPermille, Spec.tunnelTracksideReverbWetPermille)
        XCTAssertEqual(tunnelTrackside.lowPassCutoffHz, Spec.tunnelTracksideLowPassHz)

        let tunnelAerial = Engine.solve(RailSoundscapeFrameInput(
            speedKmh: 200, vehicleClass: .highSpeedViaduct, cameraView: .exteriorAerial,
            distanceM: 30, inTunnel: true
        ))
        XCTAssertEqual(tunnelAerial.lowPassCutoffHz, Spec.tunnelAerialMuffleLowPassHz)
        XCTAssertEqual(tunnelAerial.earlyReflectionDelayMs, Spec.tunnelAerialEarlyReflectionMs)
        XCTAssertEqual(tunnelAerial.reverbDecayMs, Spec.tunnelAerialReverbDecayMs)
        XCTAssertLessThan(tunnelAerial.masterGainPermille, tunnelTrackside.masterGainPermille)

        let ugPlatform = Engine.solve(RailSoundscapeFrameInput(
            speedKmh: 20, vehicleClass: .commuterEMU, cameraView: .exteriorTrackside,
            distanceM: 20, inTunnel: true, atPlatform: true
        ))
        XCTAssertEqual(ugPlatform.earlyReflectionDelayMs, Spec.undergroundPlatformEarlyReflectionMs)
        XCTAssertEqual(ugPlatform.reverbDecayMs, Spec.undergroundPlatformReverbDecayMs)
        XCTAssertEqual(ugPlatform.reverbWetPermille, Spec.undergroundPlatformReverbWetPermille)
        XCTAssertGreaterThan(ugPlatform.reverbDecayMs, tunnelTrackside.reverbDecayMs)
    }

    // MARK: - Distance Attenuation, Silence Threshold & Speed-of-Sound Delay

    func testDistanceBoundariesAndSpeedOfSoundPropagationDelay() {
        XCTAssertEqual(Engine.propagationDelayMs(distanceM: -10), 0)
        XCTAssertEqual(Engine.propagationDelayMs(distanceM: 0), 0)
        XCTAssertEqual(Engine.propagationDelayMs(distanceM: 343), 1_000)
        XCTAssertEqual(Engine.propagationDelaySamples48k(distanceM: 343), 48_000)
        XCTAssertEqual(Engine.propagationDelayMs(distanceM: 9_999), Engine.propagationDelayMs(distanceM: Spec.maxDistanceM))

        for vehicle in RailSoundscapeVehicleClass.allCases {
            let p = Spec.vehicleProfile(for: vehicle)
            XCTAssertEqual(Engine.distanceAttenuationPermille(vehicleClass: vehicle, distanceM: 0), 1_000)
            XCTAssertEqual(Engine.distanceAttenuationPermille(vehicleClass: vehicle, distanceM: p.exteriorReferenceDistanceM), 1_000)
            XCTAssertLessThan(Engine.distanceAttenuationPermille(vehicleClass: vehicle, distanceM: p.exteriorReferenceDistanceM + 1), 1_000)
            XCTAssertGreaterThanOrEqual(
                Engine.distanceAttenuationPermille(vehicleClass: vehicle, distanceM: p.exteriorSilenceDistanceM - 1),
                Spec.silenceGainFloorPermille
            )
            XCTAssertEqual(Engine.distanceAttenuationPermille(vehicleClass: vehicle, distanceM: p.exteriorSilenceDistanceM), 0)
            XCTAssertEqual(Engine.distanceAttenuationPermille(vehicleClass: vehicle, distanceM: p.exteriorSilenceDistanceM + 1), 0)

            let silent = Engine.solve(RailSoundscapeFrameInput(
                speedKmh: 300, vehicleClass: vehicle, cameraView: .exteriorTrackside,
                distanceM: p.exteriorSilenceDistanceM, onViaduct: true
            ))
            XCTAssertFalse(silent.isAudible, vehicle.rawValue)
            XCTAssertEqual(silent.masterGainPermille, 0, vehicle.rawValue)

            // Monotonic non-increasing distance attenuation curve.
            var previous: Int64 = 1_000
            for d in stride(from: Int64(0), through: p.exteriorSilenceDistanceM + 20, by: 5) {
                let current = Engine.distanceAttenuationPermille(vehicleClass: vehicle, distanceM: d)
                XCTAssertLessThanOrEqual(current, previous)
                XCTAssertGreaterThanOrEqual(current, 0)
                previous = current
            }
        }
    }

    // MARK: - Original Copyright-Free Chime Sequences & Arrival Speed Fade

    func testOriginalChimeSequencesRespectScaleIntervalsAnd48kSchedule() {
        XCTAssertEqual(Spec.chimeSequences.count, 5)
        XCTAssertEqual(Set(Spec.chimeSequences.map(\.id)).count, Spec.chimeSequences.count)
        XCTAssertEqual(Spec.midiFrequenciesHz.count, Int(Spec.midiMaxNote - Spec.midiMinNote + 1))
        XCTAssertEqual(Spec.midiFrequencyHz(for: 69), 440)
        XCTAssertEqual(Spec.midiFrequencyHz(for: 81), 880)
        XCTAssertEqual(Spec.midiFrequencyHz(for: 57), 220)
        XCTAssertNil(Spec.midiFrequencyHz(for: 47))
        XCTAssertNil(Spec.midiFrequencyHz(for: 97))

        for seq in Spec.chimeSequences {
            XCTAssertTrue(Spec.isOriginalChimeID(seq.id), seq.id)
            XCTAssertFalse(seq.notes.isEmpty, seq.id)
            XCTAssertLessThanOrEqual(seq.totalDurationMs, Spec.maxChimeDurationMs, seq.id)

            let allowed = Set(seq.scaleKind.allowedSemitoneOffsets)
            for note in seq.notes {
                XCTAssertNotNil(Spec.midiFrequencyHz(for: note.midiNote), seq.id)
                let interval = ((note.midiNote - seq.rootMidiNote) % 12 + 12) % 12
                XCTAssertTrue(allowed.contains(interval), "\(seq.id) pitch \(note.midiNote) outside \(seq.scaleKind)")
                XCTAssertGreaterThan(note.durationMs, 0, seq.id)
                XCTAssertTrue((1...Spec.permilleScale).contains(note.velocityPermille), seq.id)
            }

            let schedule = Engine.chimeSchedule48k(chimeID: seq.id)
            XCTAssertEqual(schedule?.count, seq.notes.count, seq.id)
            if let first = schedule?.first, let firstNote = seq.notes.first {
                XCTAssertEqual(first.startSample48k, firstNote.onsetMs * 48)
                XCTAssertEqual(first.durationSamples48k, firstNote.durationMs * 48)
                XCTAssertEqual(first.frequencyHz, Spec.midiFrequencyHz(for: firstNote.midiNote))
            }
        }
        XCTAssertNil(Engine.chimeSchedule48k(chimeID: "unknown-melody"))
        XCTAssertFalse(Spec.isOriginalChimeID("orig-w1-"))
        XCTAssertFalse(Spec.isOriginalChimeID("commercial-melody"))
    }

    func testArrivalChimeSpeedFadeAndPassThroughSuppression() {
        let at40 = Engine.solve(RailSoundscapeFrameInput(
            speedKmh: 40, vehicleClass: .commuterEMU, cameraView: .exteriorTrackside, distanceM: 20, atPlatform: true
        ))
        let at50 = Engine.solve(RailSoundscapeFrameInput(
            speedKmh: 50, vehicleClass: .commuterEMU, cameraView: .exteriorTrackside, distanceM: 20, atPlatform: true
        ))
        let at60 = Engine.solve(RailSoundscapeFrameInput(
            speedKmh: 60, vehicleClass: .commuterEMU, cameraView: .exteriorTrackside, distanceM: 20, atPlatform: true
        ))
        XCTAssertEqual(at40.arrivalChimeGainPermille, Spec.chimeBaseGainPermille)
        XCTAssertEqual(at40.activeChimeID, "orig-w1-commuter-pentatonic-wave")
        XCTAssertEqual(at50.arrivalChimeGainPermille, Spec.chimeBaseGainPermille / 2)
        XCTAssertEqual(at60.arrivalChimeGainPermille, 0)
        XCTAssertNil(at60.activeChimeID)
    }

    // MARK: - Extreme Clamping & Range Safety

    func testExtremeInputsStayBoundedWithoutOverflow() {
        let extremes: [Int64] = [Int64.min, -500, -1, 0, 1, 50, 400, 10_000, Int64.max]
        for vehicle in RailSoundscapeVehicleClass.allCases {
            for camera in RailSoundscapeCameraView.allCases {
                for speed in extremes {
                    for dist in [Int64.min, -1, 0, 25, 1_200, Int64.max] {
                        let out = Engine.solve(RailSoundscapeFrameInput(
                            speedKmh: speed, vehicleClass: vehicle, cameraView: camera,
                            distanceM: dist, inTunnel: dist > 0, onViaduct: speed > 0, atPlatform: dist <= 25
                        ))
                        XCTAssertTrue((0...Spec.maxSpeedKmh).contains(out.effectiveSpeedKmh))
                        XCTAssertTrue((0...Spec.maxDistanceM).contains(out.effectiveDistanceM))
                        XCTAssertTrue((0...Spec.permilleScale).contains(out.propulsionGainPermille))
                        XCTAssertTrue((0...Spec.permilleScale).contains(out.railImpactGainPermille))
                        XCTAssertTrue((0...Spec.permilleScale).contains(out.windShearGainPermille))
                        XCTAssertTrue((0...Spec.permilleScale).contains(out.viaductResonanceGainPermille))
                        XCTAssertTrue((0...Spec.permilleScale).contains(out.platformAmbienceGainPermille))
                        XCTAssertTrue((0...Spec.permilleScale).contains(out.arrivalChimeGainPermille))
                        XCTAssertTrue((0...Spec.permilleScale).contains(out.masterGainPermille))
                        XCTAssertTrue((0...Spec.permilleScale).contains(out.distanceAttenuationPermille))
                        XCTAssertTrue((Spec.lowPassMinHz...Spec.lowPassMaxHz).contains(out.lowPassCutoffHz))
                        XCTAssertTrue((0...Spec.permilleScale).contains(out.reverbWetPermille))
                        XCTAssertEqual(out.earlyReflectionSamples48k, out.earlyReflectionDelayMs * Spec.samplesPerMs)
                        XCTAssertGreaterThanOrEqual(out.propagationDelayMs, 0)
                        XCTAssertGreaterThanOrEqual(out.propagationDelaySamples48k, 0)
                        XCTAssertEqual(out.isAudible, out.masterGainPermille > 0)
                    }
                }
            }
        }
    }

    // MARK: - 10,000-Question Cross-Platform SplitMix64 Random Parity

    static let randomBatchDigests = [
        "504889c91c899c5e", "74038c343f5b891b", "dde081ef75dc9e8b", "93a3ae6968d5e8ec", "13afe7ded25b1f50",
        "6a5e80730068d76b", "6b28ef268c7c1c49", "c2b54ffede50d514", "95b9be95ef6d263a", "b5559644d4105101",
    ]

    func testTenThousandRandomSplitMix64ParityBatches() {
        var state: UInt64 = 2_264
        func next(_ bound: Int) -> Int64 {
            state = state &+ 0x9e37_79b9_7f4a_7c15
            var z = state
            z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
            z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
            return Int64((z ^ (z >> 31)) % UInt64(bound))
        }

        let vehicles = RailSoundscapeVehicleClass.allCases
        let cameras = RailSoundscapeCameraView.allCases
        var computed: [String] = []
        computed.reserveCapacity(10)

        for _ in 0..<10 {
            var block = ""
            for _ in 0..<1_000 {
                let vehicle = vehicles[Int(next(vehicles.count))]
                let camera = cameras[Int(next(cameras.count))]
                let speed = next(480) - 30
                let distance = next(1_600) - 50
                let inTunnel = next(2) == 1
                let onViaduct = next(2) == 1
                let atPlatform = next(2) == 1
                let input = RailSoundscapeFrameInput(
                    speedKmh: speed,
                    vehicleClass: vehicle,
                    cameraView: camera,
                    distanceM: distance,
                    inTunnel: inTunnel,
                    onViaduct: onViaduct,
                    atPlatform: atPlatform
                )
                let out = Engine.solve(input)
                XCTAssertEqual(out.isAudible, out.masterGainPermille > 0)
                block += Engine.canonicalSummary(for: out)
                block += "\n"
            }
            let hex = String(Spec.fnv1a64(block), radix: 16)
            computed.append(String(repeating: "0", count: max(0, 16 - hex.count)) + hex)
        }
        XCTAssertEqual(computed, Self.randomBatchDigests)
    }
}
