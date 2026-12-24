import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1968: the sound of speed at 1×: the 0.6 s blast of a passing
/// train, the beat of 25 m rails locked to the ground covered, the wind
/// that grows with the square of the speed, how a tunnel and a bridge
/// ring, how each class of train's inverter sings, and that nothing the
/// synthesizer makes is ever too loud or not a number.
final class SpeedAcousticEngineTests: XCTestCase {
    private typealias Engine = SpeedAcousticEngine
    private static let oddities: [Double] = [.nan, .infinity, -.infinity, -1e300, 1e300, -40, 0]

    // MARK: The passing blast

    func testTheBlastStrikesInSixHundredthsAndIsOverInSixTenths() {
        XCTAssertEqual(Engine.passingBlastSeconds, 0.6)
        XCTAssertEqual(Engine.passingBlastEnvelope(elapsed: 0, intensity: 1), 0)
        XCTAssertEqual(Engine.passingBlastEnvelope(elapsed: 0.06, intensity: 1), 1, accuracy: 1e-9)
        var last = 0.0
        for step in 1...60 {
            let level = Engine.passingBlastEnvelope(elapsed: Double(step) * 0.001, intensity: 1)
            XCTAssertGreaterThan(level, last, "\(step) ms: rising")
            last = level
        }
        for step in 61..<600 {
            let level = Engine.passingBlastEnvelope(elapsed: Double(step) * 0.001, intensity: 1)
            XCTAssertLessThan(level, last, "\(step) ms: dying away")
            last = level
        }
        XCTAssertLessThan(last, 0.001, "it ends without a step")
        for elapsed in [0.6, 0.6001, 5, -0.1] {
            XCTAssertEqual(Engine.passingBlastEnvelope(elapsed: elapsed, intensity: 1), 0)
        }
        XCTAssertEqual(Engine.passingBlastEnvelope(elapsed: 0.06, intensity: 0.4), 0.4, accuracy: 1e-9)
        for odd in Self.oddities {
            for level in [
                Engine.passingBlastEnvelope(elapsed: odd, intensity: 1), Engine.passingBlastEnvelope(elapsed: 0.1, intensity: odd),
                Engine.passingBlastEnvelope(elapsed: 0.1, duration: odd, intensity: 1),
            ] {
                XCTAssertTrue((0...1).contains(level), "\(odd)")
            }
        }
    }

    func testFasterNearerAndInATunnelTheBlastIsHarder() {
        let highSpeed = TrainPassingBlast(closingSpeedMPS: 550 / 3.6, lateralMetres: 4.5)
        let ordinary = TrainPassingBlast(closingSpeedMPS: 120 / 3.6, lateralMetres: 4.5)
        XCTAssertGreaterThan(highSpeed.intensity, ordinary.intensity * 2.5)
        XCTAssertGreaterThan(highSpeed.pitch, ordinary.pitch)
        XCTAssertGreaterThan(highSpeed.cueGain, ordinary.cueGain)
        XCTAssertGreaterThan(ordinary.intensity, TrainPassingBlast(closingSpeedMPS: 120 / 3.6, lateralMetres: 6).intensity)
        XCTAssertEqual(ordinary.meeting(inTunnel: true).intensity, ordinary.intensity * 1.35, accuracy: 1e-9)
        XCTAssertEqual(TrainPassingBlast(closingSpeedMPS: 165, lateralMetres: 4, inTunnel: true).intensity, 1)
        for speed in Self.oddities + [12, 80, 165, 400] {
            for lateral in Self.oddities + [3, 14] {
                let blast = TrainPassingBlast(closingSpeedMPS: speed, lateralMetres: lateral, inTunnel: true)
                XCTAssertTrue((0.15...1).contains(blast.intensity), "\(speed) \(lateral)")
                XCTAssertTrue((0...1).contains(blast.cueGain))
                // The recorded rush (0.9 s long) is over within the blast.
                XCTAssertLessThanOrEqual((0.9 - TrainPassingBlast.cueStartSeconds) / blast.cueRate, Engine.passingBlastSeconds)
            }
        }
    }

    func testTheDetectorSaysHowTheTrainsMetAndLeavesItForThePlayer() throws {
        let me = TrainPassingTarget(id: "me", nose: Map3DPoint(0, 0, 0), forward: Map3DPoint(1, 0, 0), speed: 20)
        func other(_ id: String, speed: Float, lateral: Float) -> TrainPassingTarget {
            TrainPassingTarget(id: id, nose: Map3DPoint(8, 0, lateral), forward: Map3DPoint(-1, 0, 0), speed: speed)
        }
        var detector = TrainPassingDetector()
        let slow = other("slow", speed: 15, lateral: 5), fast = other("fast", speed: 70, lateral: 5)
        let blast = try XCTUnwrap(detector.stepEvent(followed: me, others: [slow, fast], at: 1, isActive: true, inTunnel: true))
        XCTAssertEqual(blast.closingSpeedMPS, 90, accuracy: 1e-4, "the hardest of the two")
        XCTAssertEqual(blast.lateralMetres, 5, accuracy: 1e-4)
        XCTAssertTrue(blast.inTunnel)
        XCTAssertNil(detector.stepEvent(followed: me, others: [slow, fast], at: 1.1, isActive: true), "once a meeting")

        detector.reset()
        _ = TrainPassingRelay.take()
        XCTAssertTrue(detector.step(followed: me, others: [fast], at: 2, isActive: true))
        XCTAssertEqual(try XCTUnwrap(TrainPassingRelay.take()).closingSpeedMPS, 90, accuracy: 1e-4)
        XCTAssertNil(TrainPassingRelay.take(), "taken once")
        TrainPassingRelay.post(blast, at: 100)
        XCTAssertNil(TrainPassingRelay.take(at: 102), "no longer fresh")
    }

    // MARK: Rail joints

    func testEachRailBeatsFourTimesWhateverTheSteps() {
        var once = RailJointCadenceTracker()
        XCTAssertTrue(once.pulses(to: 0, speedKMH: 80, kind: .jointed25m).isEmpty)
        let rail = once.pulses(to: 25, speedKMH: 80, kind: .jointed25m)
        XCTAssertEqual(rail.map(\.beat), [0, 1, 2, 3])
        // Knock-knock, the length between the bogies, knock-knock.
        XCTAssertEqual(rail[1].distanceMetres - rail[0].distanceMetres, 2.1, accuracy: 1e-9)
        XCTAssertEqual(rail[2].distanceMetres - rail[0].distanceMetres, 13.8, accuracy: 1e-9)
        XCTAssertEqual(rail[3].distanceMetres - rail[2].distanceMetres, 2.1, accuracy: 1e-9)
        XCTAssertTrue(rail.allSatisfy { (0...1).contains($0.strength) && (0...1).contains($0.brightness) && $0.strength > 0 })

        var coupler = RailJointCadenceTracker(bogies: .acrossCoupler)
        _ = coupler.pulses(to: 0, speedKMH: 80, kind: .jointed25m)
        let across = coupler.pulses(to: 25, speedKMH: 80, kind: .jointed25m)
        XCTAssertEqual(across.count, 4)
        XCTAssertEqual(across[2].distanceMetres - across[0].distanceMetres, 6.2, accuracy: 1e-9)

        // A kilometre, in one-metre-odd steps or 100 m ones: the same beats.
        func beats(step: Double) -> [RailJointPulse] {
            var tracker = RailJointCadenceTracker(), beats: [RailJointPulse] = []
            _ = tracker.pulses(to: 0, speedKMH: 80, kind: .jointed25m)
            var at = 0.0
            while at < 1000 {
                at = min(at + step, 1000)
                beats += tracker.pulses(to: at, speedKMH: 80, kind: .jointed25m)
            }
            return beats
        }
        XCTAssertEqual(beats(step: 100).count, 160)
        XCTAssertEqual(beats(step: 1.37), beats(step: 100))
    }

    func testStandingAndWeldedRailAreSilentAndAGapBeatsOnce() {
        var tracker = RailJointCadenceTracker()
        _ = tracker.pulses(to: 0, speedKMH: 0, kind: .jointed25m)
        for _ in 0..<100 { XCTAssertTrue(tracker.pulses(to: 0, speedKMH: 0, kind: .jointed25m).isEmpty) }
        _ = tracker.pulses(to: 5, speedKMH: 40, kind: .jointed25m)
        for _ in 0..<100 { XCTAssertTrue(tracker.pulses(to: 5, speedKMH: 40, kind: .jointed25m).isEmpty) }

        var welded = RailJointCadenceTracker()
        _ = welded.pulses(to: 0, speedKMH: 280, kind: .weldedCWR)
        for step in 1...500 { XCTAssertTrue(welded.pulses(to: Double(step) * 20, speedKMH: 280, kind: .weldedCWR).isEmpty) }
        welded.markGap()
        XCTAssertTrue(welded.pulses(to: 10_000, speedKMH: 0, kind: .weldedCWR).isEmpty, "not until it moves")
        let gap = welded.pulses(to: 10_010, speedKMH: 280, kind: .weldedCWR)
        XCTAssertEqual(gap.map(\.beat), [nil], "one dull blow")
        XCTAssertLessThan(gap[0].brightness, 0.2)
        XCTAssertTrue(welded.pulses(to: 10_100, speedKMH: 280, kind: .weldedCWR).isEmpty)

        // Moved rather than run, backwards or not a number: no burst.
        XCTAssertTrue(welded.pulses(to: 90_000, speedKMH: 80, kind: .jointed25m).isEmpty)
        XCTAssertTrue(welded.pulses(to: -500, speedKMH: 80, kind: .jointed25m).isEmpty)
        XCTAssertTrue(welded.pulses(to: .nan, speedKMH: 80, kind: .jointed25m).isEmpty)
        XCTAssertEqual(welded.pulses(to: -475, speedKMH: 80, kind: .jointed25m).count, 4)
        XCTAssertGreaterThan(RailJointCadenceTracker.strength(atKMH: 100), RailJointCadenceTracker.strength(atKMH: 20))
    }

    /// Decision 1976: a turnout marked before the train was moved, on or
    /// back, is not where it is now: no blow there. One marked after it is.
    func testAGapMarkedBeforeAJumpIsForgotten() {
        for place in [90_000.0, 1_200.1, -500] {
            var tracker = RailJointCadenceTracker()
            _ = tracker.pulses(to: 1_000, speedKMH: 80, kind: .weldedCWR)
            tracker.markGap()
            XCTAssertTrue(tracker.pulses(to: place, speedKMH: 80, kind: .weldedCWR).isEmpty, "moved to \(place)")
            XCTAssertTrue(tracker.pulses(to: place + 10, speedKMH: 80, kind: .weldedCWR).isEmpty, "no turnout at \(place)")
            tracker.markGap()
            XCTAssertEqual(tracker.pulses(to: place + 20, speedKMH: 80, kind: .weldedCWR).map(\.beat), [nil], "the next one is heard")
        }
        // 200 m in one step is still a run.
        var tracker = RailJointCadenceTracker()
        _ = tracker.pulses(to: 1_000, speedKMH: 80, kind: .weldedCWR)
        tracker.markGap()
        XCTAssertEqual(tracker.pulses(to: 1_200, speedKMH: 80, kind: .weldedCWR).map(\.beat), [nil])
    }

    // MARK: Wind and structures

    func testTheWindGrowsWithTheSquareOfTheSpeed() {
        for surface in TrackAcousticSurface.allCases {
            func wind(_ kmh: Double, cab: Bool = false, weather: Double = 0) -> Double {
                Engine.aerodynamicWindGain(speedKMH: kmh, surface: surface, inCab: cab, weatherHazard: weather)
            }
            for kmh in [0.0, 30, 60] { XCTAssertEqual(wind(kmh, weather: 1), 0, "\(surface) \(kmh)") }
            // Three times as far over 60 km/h, nine times the wind.
            XCTAssertEqual(wind(240), 9 * wind(120), accuracy: 1e-9, "\(surface)")
            var last = 0.0
            for kmh in stride(from: 65.0, through: 300, by: 5) {
                XCTAssertGreaterThan(wind(kmh), last)
                last = wind(kmh)
                XCTAssertEqual(wind(kmh, cab: true) / wind(kmh), 0.6, accuracy: 1e-9)
            }
            if surface.isOpenAir {
                XCTAssertGreaterThan(wind(200, weather: 1), wind(200))
            } else {
                XCTAssertEqual(wind(200, weather: 1), wind(200), "no weather underground")
            }
            for odd in Self.oddities {
                XCTAssertTrue((0...1).contains(wind(odd, weather: odd)))
                XCTAssertTrue((0...1).contains(wind(300, weather: odd)))
            }
        }
    }

    func testTunnelsAndBridgesRingAndTheTunnelStrikesOnlyFastTrains() {
        for surface in TrackAcousticSurface.allCases {
            for speed in Self.oddities + [1, 60, 120, 300, 900] {
                for cab in [false, true] {
                    let profile = Engine.structureProfile(surface: surface, speedKMH: speed, inCab: cab)
                    XCTAssertTrue((0...1).contains(profile.tunnelResonance) && (0...1).contains(profile.bridgeBoom), "\(surface) \(speed)")
                    XCTAssertTrue((200...20_000).contains(profile.lowPassHz) && (0.5...1.2).contains(profile.wheels))
                    XCTAssertTrue((0...1).contains(Engine.tunnelEntryPulse(surface: surface, speedKMH: speed, inCab: cab)))
                }
            }
            let still = Engine.structureProfile(surface: surface, speedKMH: 0)
            XCTAssertEqual(still.tunnelResonance + still.bridgeBoom, 0, "\(surface) standing")
            // In and out smoothly: no jump from one km/h to the next.
            for kmh in 0..<320 {
                let here = Engine.structureProfile(surface: surface, speedKMH: Double(kmh))
                let next = Engine.structureProfile(surface: surface, speedKMH: Double(kmh + 1))
                XCTAssertLessThan(abs(next.tunnelResonance - here.tunnelResonance) + abs(next.bridgeBoom - here.bridgeBoom), 0.02)
            }
        }
        let open = Engine.structureProfile(surface: .ballastOpen, speedKMH: 130)
        let tunnel = Engine.structureProfile(surface: .longTunnel, speedKMH: 130)
        let bridge = Engine.structureProfile(surface: .steelTrussBridge, speedKMH: 130)
        XCTAssertEqual(open.wheels, 1)
        XCTAssertEqual(open.tunnelResonance + open.bridgeBoom, 0)
        XCTAssertGreaterThan(tunnel.tunnelResonance, 0.8)
        XCTAssertLessThan(tunnel.lowPassHz, open.lowPassHz / 2)
        XCTAssertGreaterThan(bridge.bridgeBoom, 0.5)

        for kmh in [0.0, 80, 120] { XCTAssertEqual(Engine.tunnelEntryPulse(surface: .longTunnel, speedKMH: kmh), 0) }
        XCTAssertGreaterThan(Engine.tunnelEntryPulse(surface: .longTunnel, speedKMH: 125), 0)
        XCTAssertEqual(Engine.tunnelEntryPulse(surface: .longTunnel, speedKMH: 300), 1)
        XCTAssertEqual(Engine.tunnelEntryPulse(surface: .ballastOpen, speedKMH: 300), 0)
    }

    // MARK: Traction

    func testEachClassOfTrainSingsItsOwnWay() {
        let electric: [VVVFTractionClass] = [.commuterEMU, .metro, .express, .highSpeed]
        func sung(_ traction: VVVFTractionClass, _ kmh: Double, _ drive: GameWorld.TrainDrive? = .powering) -> VVVFModulation {
            Engine.tractionModulation(traction, speedKMH: kmh, drive: drive)
        }
        for traction in electric {
            for kmh in [20.0, 44, 80, 130] {
                let away = sung(traction, kmh), braking = sung(traction, kmh, .braking)
                XCTAssertGreaterThan(away.gain, 0, "\(traction) \(kmh)")
                XCTAssertGreaterThan(braking.gain, 0, "it gives the current back")
                XCTAssertLessThan(braking.pitch, away.pitch)
                XCTAssertEqual(sung(traction, kmh, .coasting), .silent)
                XCTAssertEqual(sung(traction, kmh, nil), .silent)
            }
            XCTAssertEqual(sung(traction, 0), .silent, "standing")
        }
        for kmh in [0.0, 20, 300] {
            for drive in [GameWorld.TrainDrive.powering, .holding, .coasting, .braking] {
                XCTAssertEqual(sung(.none, kmh, drive).gain, 0)
            }
        }
        for traction in VVVFTractionClass.allCases {
            for kmh in Self.oddities + Array(stride(from: 1.0, through: 330, by: 0.5)) {
                let sound = sung(traction, kmh)
                XCTAssertTrue((0...1).contains(sound.gain) && (0.8...1.2).contains(sound.pitch), "\(traction) \(kmh)")
            }
        }
        // The commuter train's gears fall back at each change; the metro's
        // pitch only climbs.
        XCTAssertLessThan(sung(.commuterEMU, 9.2).pitch, sung(.commuterEMU, 8.8).pitch)
        XCTAssertGreaterThan(sung(.metro, 60).pitch, sung(.metro, 10).pitch)
        XCTAssertLessThan(sung(.express, 40).pitch, sung(.metro, 40).pitch, "an express sings lower")
        XCTAssertLessThan(sung(.commuterEMU, 100).gain, sung(.commuterEMU, 40).gain / 2 + 0.01)
        // The wind takes over from the high-speed train's motors.
        XCTAssertGreaterThan(sung(.highSpeed, 140).gain, 0.8)
        XCTAssertLessThan(sung(.highSpeed, 280).gain, 0.3)
        XCTAssertGreaterThan(Engine.aerodynamicWindGain(speedKMH: 280, surface: .slabViaduct, inCab: false, weatherHazard: 0),
                             sung(.highSpeed, 280).gain)
    }

    func testAFollowedTrainIsToldWithItsTrackAndItsClass() throws {
        func acoustics(_ code: String?, on structure: TrackStructure = .surface, performance: TrainPerformance? = nil,
                       driven: (kmh: Double, drive: GameWorld.TrainDrive?)? = nil, onBridge: Bool? = nil, inCab: Bool = false) throws -> RunningAcoustics {
            var world = try GameWorld(bounds: WorldBounds(width: 131_072, height: 8_192),
                                      economy: GameEconomy(balance: 100_000_000, costs: testCosts))
            world.setSpeed(.x1)
            let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 3_072))
            let b = try world.buildTrackNode(at: WorldCoordinate(x: 120_000, y: 3_072))
            let edge = try world.buildTrackEdge(from: a, to: b, structure: structure, gauge: code == "HSR" ? .shinkansen : nil)
            let id = try world.purchaseTrain(named: "T").id
            if let code { try world.setTrainType(id, to: try XCTUnwrap(TrainType(rawValue: code))) }
            if let performance { try world.setTrainPerformance(id, to: performance) }
            try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 60_000))
            // The world's train stands; `sectionKind` is what it stands on.
            let train = try XCTUnwrap(world.train(id: id))
            if let driven {
                return try XCTUnwrap(RunningSound.of(following: train, in: world, driven: driven, onBridge: onBridge, inCab: inCab)?.acoustics)
            }
            return RunningAcoustics(train, atKMH: 72.4, on: try XCTUnwrap(RunningSound.sectionKind(under: train, in: world)),
                                    traction: .of(train), drive: .powering)
        }
        let local = try acoustics("EMU800")
        XCTAssertEqual(local.speedKMH, 72)
        XCTAssertEqual(local.surface, .ballastOpen)
        XCTAssertEqual(local.joints, .jointed25m)
        XCTAssertEqual(local.traction, .commuterEMU)
        XCTAssertEqual(try acoustics("EMU3000").traction, .express)
        XCTAssertEqual(try acoustics("B").traction, .metro)
        XCTAssertEqual(try acoustics("B").joints, .weldedCWR)
        XCTAssertEqual(try acoustics("HSR").traction, .highSpeed)
        XCTAssertEqual(try acoustics("HSR").joints, .weldedCWR)
        XCTAssertEqual(try acoustics(nil, performance: .highSpeed).traction, .highSpeed)
        XCTAssertEqual(try acoustics(nil, performance: .emu3000).traction, .express)
        for (structure, surface) in [(TrackStructure.elevated, TrackAcousticSurface.slabViaduct), (.bridge, .steelTrussBridge), (.tunnel, .longTunnel)] {
            let there = try acoustics("EMU800", on: structure)
            XCTAssertEqual(there.surface, surface)
            XCTAssertEqual(there.joints, .weldedCWR)
        }
        XCTAssertEqual(try acoustics("B", on: .tunnel).surface, .undergroundMetro)
        // Driven by hand, and a diesel: joints, no inverter.
        let driven = try acoustics("DR1000", driven: (kmh: 60, drive: .powering), onBridge: false)
        XCTAssertEqual(driven.joints, .jointed25m)
        XCTAssertEqual(driven.traction, VVVFTractionClass.none)
        XCTAssertEqual(driven.motors, .silent)
        XCTAssertEqual(try acoustics("EMU800", driven: (kmh: 60, drive: .braking), onBridge: true).surface, .steelTrussBridge)
        // From the cab, whatever the weather, the wind is behind the body.
        for code in ["EMU800", "DR1000"] {
            let outside = try acoustics(code, driven: (kmh: 100, drive: .powering), onBridge: false)
            let inside = try acoustics(code, driven: (kmh: 100, drive: .powering), onBridge: false, inCab: true)
            XCTAssertFalse(outside.inCab)
            XCTAssertTrue(inside.inCab)
            let heard = SpeedAcousticMix(inside, weatherHazard: 0, volume: 1), open = SpeedAcousticMix(outside, weatherHazard: 0, volume: 1)
            XCTAssertEqual(heard.wind / open.wind, 0.6, accuracy: 1e-9)
            XCTAssertLessThanOrEqual(heard.lowPassHz, open.lowPassHz)
        }
    }

    // MARK: The synthesizer

    private func render(_ synth: inout SpeedAcousticSynth, seconds: Double) -> [Float] {
        var frames = [Float](repeating: .nan, count: Int(seconds * 48_000))
        frames.withUnsafeMutableBufferPointer { synth.render(into: $0) }
        return frames
    }

    private func mix(_ kmh: Int, _ surface: TrackAcousticSurface, _ joints: TrackRailJointKind, volume: Double = 1) -> SpeedAcousticMix {
        SpeedAcousticMix(RunningAcoustics(speedKMH: kmh, surface: surface, joints: joints, traction: .none, motors: .silent),
                         weatherHazard: 1, volume: volume)
    }

    func testTheSynthesizerIsFiniteHeldUnderItsCeilingAndSilentAtAStand() {
        for surface in TrackAcousticSurface.allCases {
            var synth = SpeedAcousticSynth(sampleRate: 48_000)
            synth.mix = mix(320, surface, .jointed25m)
            _ = render(&synth, seconds: 1)
            synth.strikeBlast(TrainPassingBlast(closingSpeedMPS: 165, lateralMetres: 3, inTunnel: true))
            synth.strikePortal(1)
            synth.strikeGap()
            let loud = render(&synth, seconds: 1)
            XCTAssertTrue(loud.allSatisfy { $0.isFinite && abs($0) <= Float(Engine.ceiling) }, "\(surface)")
            XCTAssertGreaterThan(loud.map(abs).max() ?? 0, 0.1)
            synth.mix = SpeedAcousticMix()
            _ = render(&synth, seconds: 2)
            XCTAssertTrue(render(&synth, seconds: 0.2).allSatisfy { $0 == 0 }, "\(surface): silence is silence")
        }
        // Standing with the volume up: no joint, no wind, nothing.
        var still = SpeedAcousticSynth(sampleRate: 48_000)
        still.mix = mix(0, .ballastOpen, .jointed25m)
        XCTAssertLessThan(render(&still, seconds: 2).map(abs).max() ?? 1, 1e-6)
        // Whatever it is told.
        var odd = SpeedAcousticSynth(sampleRate: .nan)
        for value in Self.oddities {
            odd.mix.speedKMH = value
            odd.mix.wind = value
            odd.mix.tunnel = value
            odd.mix.lowPassHz = value
            odd.mix.volume = 1
            odd.strikePortal(value)
            XCTAssertTrue(render(&odd, seconds: 0.1).allSatisfy { $0.isFinite && abs($0) <= Float(Engine.ceiling) }, "\(value)")
        }
        XCTAssertEqual(Engine.softLimit(.nan), 0)
        XCTAssertEqual(Engine.softLimit(0.3), 0.3)
        XCTAssertEqual(Engine.softLimit(-1e9), -Engine.ceiling, accuracy: 1e-9)
    }

    func testTheSynthesizerBeatsOnJointedRailOnly() {
        // At 45 km/h, 12.5 m/s, a rail takes 2 s and the wind is still.
        func peaks(_ joints: TrackRailJointKind) -> [Int] {
            var synth = SpeedAcousticSynth(sampleRate: 48_000)
            synth.mix = mix(45, .ballastOpen, joints)
            _ = render(&synth, seconds: 3)
            let frames = render(&synth, seconds: 20)
            var peaks: [Int] = [], last = -48_000
            for (index, frame) in frames.enumerated() where abs(frame) > 0.04 {
                if index - last > 4_000 { peaks.append(index) }
                last = index
            }
            return peaks
        }
        XCTAssertEqual(peaks(.weldedCWR), [])
        let beats = peaks(.jointed25m)
        XCTAssertEqual(Double(beats.count), 40, accuracy: 1, "ten rails, four beats each")
        // Every fourth beat is a rail later: 2 s.
        for (first, next) in zip(beats, beats.dropFirst(4)) {
            XCTAssertEqual(Double(next - first) / 48_000, 2, accuracy: 0.01)
        }
    }

    // MARK: The recorded joints

    func testTheJointsMadeIntoALoopArePatchedOver() throws {
        let rate = 8_000.0, first = 0.242
        // The diesel's note, whole turns in the loop, with four blows every 1.6 s.
        let clean = (0..<64_000).map { Float(0.2 * sin(2 * .pi * 33.75 * Double($0) / rate)) }
        var struck = clean
        for cycle in 0..<5 {
            for blow in [0, 0.126, 0.84, 0.966] {
                let start = Int((first + Double(cycle) * 1.6 + blow) * rate)
                for step in 0..<Int(0.08 * rate) { struck[(start + step) % 64_000] += Float(0.6 * exp(-Double(step) / rate * 60)) }
            }
        }
        let patched = Engine.withoutRecordedJoints(struck, sampleRate: rate, firstJoint: first)
        XCTAssertEqual(patched.count, clean.count)
        XCTAssertLessThan(zip(patched, clean).map { abs($0 - $1) }.max() ?? 1, 0.02, "only the engine's note is left, unbroken")
        // Not such a loop: left as it is.
        XCTAssertEqual(Engine.withoutRecordedJoints([0.5, 0.2], sampleRate: rate, firstJoint: 0), [0.5, 0.2])
        XCTAssertEqual(Engine.withoutRecordedJoints(struck, sampleRate: .nan, firstJoint: 0), struck)

        XCTAssertEqual(RunningSound.Loop.allCases.filter { $0.firstJointSeconds != nil }, [.electric, .diesel, .dieselCoast])
        let file = Engine.wav([0, 1, -1, .nan], sampleRate: 48_000)
        XCTAssertEqual(file.count, 52)
        XCTAssertEqual(Array(file[0..<4]), Array("RIFF".utf8))
        XCTAssertEqual(Array(file[24..<28]), [0x80, 0xBB, 0, 0], "48 000 Hz")
        XCTAssertEqual(Array(file[44...]), [0, 0, 0xFF, 0x7F, 0x01, 0x80, 0, 0])
    }
}
