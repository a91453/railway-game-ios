import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1180 (TRAIN-SIM-AUDIO-PACK): verifies the 8 newly bundled cab,
/// trackside and station audio files along with their presentation triggers,
/// preserving existing engine/motor loops and GameCore intact.
final class TrainSimAudioPackTests: XCTestCase {
    private static let west = StationID(rawValue: 1)
    private static let east = StationID(rawValue: 2)
    private static let tram = TrainID(rawValue: 1)

    func testNewAudioFilesAreBundledInManifestAndXcodeProject() throws {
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

        let expected: [(file: String, kind: String, loops: Bool)] = [
            ("notch-click.wav", "sound", false),
            ("air-brake.wav", "sound", false),
            ("brake-release.wav", "sound", false),
            ("passing-wind.wav", "sound", false),
            ("door-lock.wav", "sound", false),
            ("run-bridge.caf", "running", true),
            ("rain-cab.caf", "weather", true),
            ("crowd-murmur.caf", "ambience", true),
        ]

        for item in expected {
            let entry = try XCTUnwrap(entries.first { $0["file"] as? String == item.file }, item.file)
            XCTAssertEqual(entry["kind"] as? String, item.kind, item.file)
            if item.loops {
                XCTAssertNotNil(entry["loopSeam"], item.file)
            } else {
                XCTAssertNotNil(entry["endLevel"], item.file)
            }
            let audioPath = root.appendingPathComponent("RailwayGameApp/Resources/Audio/\(item.file)").path
            XCTAssertTrue(FileManager.default.fileExists(atPath: audioPath), "\(item.file) exists")
            XCTAssertTrue(project.contains("\(item.file) in Resources"), "\(item.file) bundled in Xcode project")
        }

        let newCues: [SoundCue] = [.notchClick, .airBrake, .brakeRelease, .passingTrain, .doorLock]
        for cue in newCues {
            XCTAssertEqual(cue.category, .effects)
            let file = "\(cue.resource.name).\(cue.resource.extension)"
            XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent("RailwayGameApp/Resources/Audio/\(file)").path), file)
        }
    }

    func testManualDriveNotchCuesEmitClickBrakeAndRelease() {
        let n = ManualDrive.Notch.neutral
        let p1 = ManualDrive.Notch(step: 1)
        let p2 = ManualDrive.Notch(step: 2)
        let b1 = ManualDrive.Notch(step: -1)
        let b3 = ManualDrive.Notch(step: -3)
        let eb = ManualDrive.Notch.emergency

        XCTAssertEqual(ManualDrive.notchCues(from: n, to: n), [])
        XCTAssertEqual(ManualDrive.notchCues(from: n, to: p1), [.notchClick])
        XCTAssertEqual(ManualDrive.notchCues(from: p1, to: p2), [.notchClick])
        XCTAssertEqual(ManualDrive.notchCues(from: p1, to: n), [.notchClick])

        XCTAssertEqual(ManualDrive.notchCues(from: n, to: b1), [.notchClick, .airBrake])
        XCTAssertEqual(ManualDrive.notchCues(from: b1, to: b3), [.notchClick, .airBrake])
        XCTAssertEqual(ManualDrive.notchCues(from: p2, to: b1), [.notchClick, .airBrake])
        XCTAssertEqual(ManualDrive.notchCues(from: b3, to: eb), [.notchClick, .airBrake])

        XCTAssertEqual(ManualDrive.notchCues(from: b3, to: b1), [.notchClick, .brakeRelease])
        XCTAssertEqual(ManualDrive.notchCues(from: b1, to: n), [.notchClick, .brakeRelease])
        XCTAssertEqual(ManualDrive.notchCues(from: eb, to: n), [.notchClick, .brakeRelease])
    }

    func testWeatherSoundSwitchesToCabRainInCabView() {
        XCTAssertNil(WeatherSound(weather: .clear, inCab: true))

        let exteriorRain = WeatherSound(weather: MapWeather(sky: .rain), inCab: false)
        let cabRain = WeatherSound(weather: MapWeather(sky: .rain), inCab: true)
        XCTAssertEqual(exteriorRain?.loop, .rain)
        XCTAssertEqual(cabRain?.loop, .cabRain)
        XCTAssertEqual(cabRain?.volume ?? 0, exteriorRain?.volume ?? -1, accuracy: 1e-9)
        XCTAssertEqual(cabRain?.thunders, false)

        let cabStorm = WeatherSound(weather: MapWeather(sky: .thunderstorm), inCab: true)
        XCTAssertEqual(cabStorm, WeatherSound(loop: .cabRain, volume: 1, thunders: true))

        let cabTyphoon = WeatherSound(weather: MapWeather(sky: .typhoon), inCab: true)
        XCTAssertEqual(cabTyphoon, WeatherSound(loop: .cabRain, volume: 1, thunders: true))
    }

    func testRunningSoundAddsBridgeRumbleOnlyOnBridgeSpans() throws {
        var world = try makeWorld(width: 400_000, height: 8_192, balance: 100_000_000, speed: .x60)
        let n0 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 3_072))
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 20_480, y: 3_072))
        let n2 = try world.buildTrackNode(at: WorldCoordinate(x: 350_000, y: 3_072))
        let n3 = try world.buildTrackNode(at: WorldCoordinate(x: 385_024, y: 3_072))
        let approach = try world.buildTrackEdge(from: n0, to: n1, structure: .surface)
        let bridgeEdge = try world.buildTrackEdge(from: n1, to: n2, structure: .bridge)
        let arrival = try world.buildTrackEdge(from: n2, to: n3, structure: .surface)
        try world.buildStation(named: "West", at: PlanPoint(x: 7_000, y: 3_584))
        try world.buildStation(named: "East", at: PlanPoint(x: 377_000, y: 3_584))
        try world.addTrackPlatform(Self.west, on: approach, from: 0, to: 12_800)
        try world.addTrackPlatform(Self.east, on: arrival, from: 20_000, to: 32_800)

        try world.purchaseTrain(named: "Tram")
        try world.setTrainCars(Self.tram, to: 2)
        try world.placeTrain(Self.tram, at: .onEdge(TrackTraversal(edge: approach, direction: .forward), offset: 12_800))
        try world.setTrainContinuation(Self.tram, along: [], stoppingAt: 12_800)
        try world.setTrainMovementRate(Self.tram, to: 1_024)
        try world.setTrainTimetable(Self.tram, to: [
            ScheduledStop(station: Self.west, arrival: GameTime(minutes: 0), departure: GameTime(minutes: 2)),
            ScheduledStop(station: Self.east, arrival: GameTime(minutes: 6), departure: GameTime(minutes: 8)),
        ])
        try world.startTrainService(Self.tram)

        let surfaceTrain = world.train(id: Self.tram)
        let surfaceSound = RunningSound.of(following: surfaceTrain, in: world, driven: (kmh: 60, drive: .powering))
        XCTAssertNil(surfaceSound?.bridge)

        // Bridge edge begins 104 m ahead of initial offset (19_456 - 12_800 = 6_656 units = 104 m).
        let manualTrack = try XCTUnwrap(ManualDriveTrack(train: try XCTUnwrap(surfaceTrain), in: world, remaining: 330_000))
        XCTAssertFalse(manualTrack.isOnBridge(at: 50))
        XCTAssertTrue(manualTrack.isOnBridge(at: 200))

        let manualBridgeSound = RunningSound.of(following: surfaceTrain, in: world, driven: (kmh: 60, drive: .powering), onBridge: true)
        XCTAssertEqual(manualBridgeSound?.bridge?.rate ?? 0, 1.0, accuracy: 1e-6)
        XCTAssertGreaterThan(manualBridgeSound?.bridge?.volume ?? 0, 0.2)

        var onBridgeWorld = world
        try onBridgeWorld.stopTrainService(Self.tram)
        try onBridgeWorld.unplaceTrain(Self.tram)
        try onBridgeWorld.placeTrain(Self.tram, at: .onEdge(TrackTraversal(edge: bridgeEdge, direction: .forward), offset: 20_000))
        let worldBridgeSound = RunningSound.of(following: onBridgeWorld.train(id: Self.tram), in: onBridgeWorld, driven: (kmh: 80, drive: .holding))
        XCTAssertEqual(worldBridgeSound?.bridge?.volume ?? 0, 1.0, accuracy: 1e-6)
    }

    func testDoorLockFiresOnceOnDepartureAtSlowSpeedOnly() throws {
        var world = try makeWorld(width: 16_384, height: 6_144, balance: 1_000_000, speed: .x60)
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 3_072))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 15_360, y: 3_072))
        let edge = try world.buildTrackEdge(from: a, to: b)
        try world.buildStation(named: "West", at: PlanPoint(x: 2_560, y: 3_584))
        try world.buildStation(named: "East", at: PlanPoint(x: 12_800, y: 3_584))
        try world.addTrackPlatform(Self.west, on: edge, from: 1_024, to: 5_120)
        try world.addTrackPlatform(Self.east, on: edge, from: 9_216, to: 13_312)
        try world.purchaseTrain(named: "Tram")
        try world.setTrainCars(Self.tram, to: 2)
        try world.placeTrain(Self.tram, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 5_120))
        try world.setTrainContinuation(Self.tram, along: [], stoppingAt: 5_120)
        try world.setTrainMovementRate(Self.tram, to: 1_024)
        try world.setTrainTimetable(Self.tram, to: [
            ScheduledStop(station: Self.west, arrival: GameTime(minutes: 0), departure: GameTime(minutes: 2)),
            ScheduledStop(station: Self.east, arrival: GameTime(minutes: 6), departure: GameTime(minutes: 8)),
        ])
        try world.startTrainService(Self.tram)

        var locks = 0
        var before = world
        for _ in 0..<250 {
            try world.advance(ticks: 1)
            let fired = SoundCue.doorLocks(from: before, to: world, watched: [Self.tram])
            locks += fired.count
            before = world
        }
        XCTAssertEqual(locks, 1, "door lock fires once as the followed train leaves West at 60x")

        // No trigger at 600x or without watched train.
        var fastWorld = before
        var fastBefore = before
        fastBefore.setSpeed(.normal)
        fastWorld.setSpeed(.normal)
        XCTAssertTrue(SoundCue.doorLocks(from: before, to: world, watched: []).isEmpty)
        var fastLocks = 0
        for _ in 0..<60 {
            try fastWorld.advance(ticks: 1)
            fastLocks += SoundCue.doorLocks(from: fastBefore, to: fastWorld, watched: [Self.tram]).count
            fastBefore = fastWorld
        }
        XCTAssertEqual(fastLocks, 0)
    }

    func testTrainPassingDetectorTriggersOnceOnCloseOppositeMeet() {
        var detector = TrainPassingDetector()
        let me = TrainPassingTarget(
            id: "player:1",
            nose: Map3DPoint(0, 0, 0),
            forward: Map3DPoint(1, 0, 0),
            speed: 20
        )
        let sameWay = TrainPassingTarget(
            id: "player:2",
            nose: Map3DPoint(5, 0, 4),
            forward: Map3DPoint(1, 0, 0),
            speed: 25
        )
        XCTAssertFalse(detector.step(followed: me, others: [sameWay], at: 1.0, isActive: true))

        let tooFar = TrainPassingTarget(
            id: "real:1",
            nose: Map3DPoint(5, 0, 25),
            forward: Map3DPoint(-1, 0, 0),
            speed: 20
        )
        XCTAssertFalse(detector.step(followed: me, others: [tooFar], at: 1.1, isActive: true))

        let approaching = TrainPassingTarget(
            id: "real:2",
            nose: Map3DPoint(40, 0, 5),
            forward: Map3DPoint(-1, 0, 0),
            speed: 20
        )
        XCTAssertFalse(detector.step(followed: me, others: [approaching], at: 1.2, isActive: true))

        let meeting = TrainPassingTarget(
            id: "real:2",
            nose: Map3DPoint(8, 0, 5),
            forward: Map3DPoint(-1, 0, 0),
            speed: 20
        )
        XCTAssertTrue(detector.step(followed: me, others: [meeting], at: 2.0, isActive: true))
        XCTAssertFalse(detector.step(followed: me, others: [meeting], at: 2.1, isActive: true), "cooldown suppresses repeat")

        XCTAssertFalse(detector.step(followed: me, others: [meeting], at: 9.0, isActive: false))
    }

    func testPlatformAmbienceSoundFollowsDwellCabAndCamera() throws {
        var world = try makeWorld(width: 16_384, height: 6_144, balance: 1_000_000, speed: .x60)
        let a = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 3_072))
        let b = try world.buildTrackNode(at: WorldCoordinate(x: 15_360, y: 3_072))
        let edge = try world.buildTrackEdge(from: a, to: b)
        try world.buildStation(named: "West", at: PlanPoint(x: 2_560, y: 3_584))
        try world.buildStation(named: "East", at: PlanPoint(x: 12_800, y: 3_584))
        try world.addTrackPlatform(Self.west, on: edge, from: 1_024, to: 5_120)
        try world.addTrackPlatform(Self.east, on: edge, from: 9_216, to: 13_312)
        try world.purchaseTrain(named: "Tram")
        try world.setTrainCars(Self.tram, to: 2)
        try world.placeTrain(Self.tram, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 5_120))
        try world.setTrainContinuation(Self.tram, along: [], stoppingAt: 5_120)
        try world.setTrainMovementRate(Self.tram, to: 1_024)
        try world.setTrainTimetable(Self.tram, to: [
            ScheduledStop(station: Self.west, arrival: GameTime(minutes: 0), departure: GameTime(minutes: 2)),
            ScheduledStop(station: Self.east, arrival: GameTime(minutes: 6), departure: GameTime(minutes: 8)),
        ])
        try world.startTrainService(Self.tram)

        let train = world.train(id: Self.tram)
        let open = try XCTUnwrap(PlatformAmbienceSound.of(following: train, in: world, isCab: false))
        let cab = try XCTUnwrap(PlatformAmbienceSound.of(following: train, in: world, isCab: true))
        XCTAssertLessThan(cab.volume, open.volume)

        world.setSpeed(.normal)
        XCTAssertNil(PlatformAmbienceSound.of(following: train, in: world))

        world.setSpeed(.paused)
        XCTAssertNil(PlatformAmbienceSound.of(following: train, in: world))

        let nearRight = PlatformAmbienceSound.ofCamera(
            eye: .zero,
            right: Map3DPoint(1, 0, 0),
            platformPoints: [Map3DPoint(15, 0, 0)],
            isCab: false
        )
        XCTAssertEqual(nearRight?.volume ?? 0, 1.0, accuracy: 1e-6)
        XCTAssertGreaterThan(nearRight?.pan ?? 0, 0)

        let farAway = PlatformAmbienceSound.ofCamera(
            eye: .zero,
            right: Map3DPoint(1, 0, 0),
            platformPoints: [Map3DPoint(200, 0, 0)],
            isCab: false
        )
        XCTAssertNil(farAway)
    }
}
