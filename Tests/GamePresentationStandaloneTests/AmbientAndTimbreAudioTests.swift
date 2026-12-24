import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1243 (PR-A1/A2/A3): verifies the 44 bundled ambient, 3D rail event,
/// weather supplement, and melody timbre audio assets together with their
/// presentation models, manifest/Xcode registration, and device-side defaults.
final class AmbientAndTimbreAudioTests: XCTestCase {
    private static let west = StationID(rawValue: 1)
    private static let east = StationID(rawValue: 2)
    private static let trainID = TrainID(rawValue: 1)

    private var defaultsSuiteName: String!
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        defaultsSuiteName = "AmbientAndTimbreAudioTests-\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: defaultsSuiteName)
    }

    override func tearDown() {
        if let defaultsSuiteName {
            defaults?.removePersistentDomain(forName: defaultsSuiteName)
        }
        defaults = nil
        defaultsSuiteName = nil
        super.tearDown()
    }

    private static var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    // MARK: - Bundle, Manifest & Xcode Registration

    func testAll44NewAudioFilesExistInManifestAndXcodeProject() throws {
        let root = Self.repoRoot
        let manifestData = try Data(contentsOf: root.appendingPathComponent("tools/audio/manifest.json"))
        let manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: manifestData) as? [String: Any])
        let entries = try XCTUnwrap(manifest["files"] as? [[String: Any]])
        let byFile = Dictionary(uniqueKeysWithValues: entries.compactMap { entry in
            (entry["file"] as? String).map { ($0, entry) }
        })
        let project = try String(
            contentsOf: root.appendingPathComponent("RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj"),
            encoding: .utf8
        )

        let expectedM4A: [(String, String, Bool)] = [
            ("env-coastal-bed.m4a", "ambience", true),
            ("env-mountain-wind.m4a", "ambience", true),
            ("env-countryside-wind.m4a", "ambience", true),
            ("env-valley-birds.m4a", "ambience", true),
            ("env-stream-bed.m4a", "ambience", true),
            ("env-night-crickets.m4a", "ambience", true),
            ("env-wave-01.m4a", "ambience", false),
            ("env-wave-02.m4a", "ambience", false),
            ("env-wave-03.m4a", "ambience", false),
            ("env-bird-01.m4a", "ambience", false),
            ("env-bird-02.m4a", "ambience", false),
            ("env-bird-03.m4a", "ambience", false),
            ("env-bird-04.m4a", "ambience", false),
            ("env-owl-01.m4a", "ambience", false),
            ("rail-tunnel-entry.m4a", "sound", false),
            ("rail-crossing-bell.m4a", "sound", false),
            ("rail-squeal-ext-01.m4a", "sound", false),
            ("rail-squeal-ext-02.m4a", "sound", false),
            ("rail-squeal-ext-03.m4a", "sound", false),
            ("rail-squeal-int-01.m4a", "sound", false),
            ("rail-squeal-int-02.m4a", "sound", false),
            ("rail-turnout-01.m4a", "sound", false),
            ("rail-turnout-02.m4a", "sound", false),
            ("rail-compressor.m4a", "sound", false),
            ("rail-air-purge.m4a", "sound", false),
            ("rail-stop-settle.m4a", "sound", false),
            ("rain-cab-light.m4a", "weather", true),
            ("thunder-02.m4a", "weather", false),
            ("thunder-03.m4a", "weather", false),
        ]
        var expectedWAV = PlayerMelodySynth.roots.flatMap { rootPitch in
            [
                ("melody-bell-\(rootPitch).wav", "sample", false),
                ("melody-felt-\(rootPitch).wav", "sample", false),
            ]
        }
        expectedWAV.append(("melody-clockwork-click.wav", "sample", false))

        let allExpected = expectedM4A + expectedWAV
        XCTAssertEqual(allExpected.count, 44)

        for (filename, kind, hasLoopSeam) in allExpected {
            let audioURL = root.appendingPathComponent("RailwayGameApp/Resources/Audio/\(filename)")
            XCTAssertTrue(FileManager.default.fileExists(atPath: audioURL.path), "missing audio file \(filename)")
            let data = try Data(contentsOf: audioURL)
            XCTAssertGreaterThan(data.count, 0, filename)
            if filename.hasSuffix(".wav") {
                XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "RIFF", filename)
            } else {
                XCTAssertEqual(String(decoding: data.dropFirst(4).prefix(4), as: UTF8.self), "ftyp", filename)
            }
            let entry = try XCTUnwrap(byFile[filename], "missing manifest entry \(filename)")
            XCTAssertEqual(entry["kind"] as? String, kind, filename)
            let sha = try XCTUnwrap(entry["sha256"] as? String, filename)
            XCTAssertEqual(sha.count, 64, filename)
            let frames = try XCTUnwrap(entry["frames"] as? Int, filename)
            XCTAssertGreaterThan(frames, 0, filename)
            if hasLoopSeam {
                XCTAssertNotNil(entry["loopSeam"], filename)
            }
            XCTAssertTrue(project.contains("\(filename) in Resources"), "missing pbxproj registration \(filename)")
        }
    }

    func testDecision1652UrbanHarborAndWorksAudioAssetsRegisteredAndValid() throws {
        let root = Self.repoRoot
        let manifestData = try Data(contentsOf: root.appendingPathComponent("tools/audio/manifest.json"))
        let manifest = try XCTUnwrap(JSONSerialization.jsonObject(with: manifestData) as? [String: Any])
        let entries = try XCTUnwrap(manifest["files"] as? [[String: Any]])
        let byFile = Dictionary(uniqueKeysWithValues: entries.compactMap { entry in
            (entry["file"] as? String).map { ($0, entry) }
        })
        let placedData = try Data(contentsOf: root.appendingPathComponent("tools/audio/placed.json"))
        let placed = try XCTUnwrap(JSONSerialization.jsonObject(with: placedData) as? [String: Any])
        let placedEntries = try XCTUnwrap(placed["files"] as? [[String: Any]])
        let placedByFile = Dictionary(uniqueKeysWithValues: placedEntries.compactMap { entry in
            (entry["file"] as? String).map { ($0, entry) }
        })
        let project = try String(
            contentsOf: root.appendingPathComponent("RailwayGameApp/RailwayGame.xcodeproj/project.pbxproj"),
            encoding: .utf8
        )

        let expected: [(String, String, Bool)] = [
            ("env-urban-bed.m4a", "ambience", true),
            ("env-harbor-bed.m4a", "ambience", true),
            ("env-urban-accent-01.m4a", "ambience", false),
            ("env-urban-accent-02.m4a", "ambience", false),
            ("env-harbor-accent-01.m4a", "ambience", false),
            ("works-demolish.wav", "sound", false),
            ("works-dismantle.wav", "sound", false),
            ("works-heavy-place.wav", "sound", false),
        ]

        var totalBytes = 0
        for (filename, kind, isLoop) in expected {
            let audioURL = root.appendingPathComponent("RailwayGameApp/Resources/Audio/\(filename)")
            XCTAssertTrue(FileManager.default.fileExists(atPath: audioURL.path), "missing audio file \(filename)")
            let data = try Data(contentsOf: audioURL)
            totalBytes += data.count
            XCTAssertGreaterThan(data.count, 0, filename)
            if filename.hasSuffix(".wav") {
                XCTAssertEqual(String(decoding: data.prefix(4), as: UTF8.self), "RIFF", filename)
            } else {
                XCTAssertEqual(String(decoding: data.dropFirst(4).prefix(4), as: UTF8.self), "ftyp", filename)
            }
            let entry = try XCTUnwrap(byFile[filename], "missing manifest entry \(filename)")
            XCTAssertEqual(entry["kind"] as? String, kind, filename)
            let sha = try XCTUnwrap(entry["sha256"] as? String, filename)
            XCTAssertEqual(sha.count, 64, filename)
            let placedRecord = try XCTUnwrap(placedByFile[filename], "missing placed.json entry \(filename)")
            XCTAssertEqual(placedRecord["decision"] as? Int, 1652, filename)
            let provenance = try XCTUnwrap(placedRecord["provenance"] as? [String: String], filename)
            XCTAssertFalse((provenance["made"] ?? "").isEmpty, filename)
            XCTAssertFalse((provenance["by"] ?? "").isEmpty, filename)
            XCTAssertFalse((provenance["date"] ?? "").isEmpty, filename)
            XCTAssertFalse((provenance["license"] ?? "").isEmpty, filename)
            if isLoop {
                XCTAssertNotNil(entry["loopSeam"], filename)
            } else {
                XCTAssertEqual(entry["endLevel"] as? Double, 0.0, filename)
            }
            if filename.hasSuffix(".m4a") {
                let lufs = try XCTUnwrap(entry["loudnessLufs"] as? Double, filename)
                XCTAssertEqual(lufs, -22.0, accuracy: 0.5, filename)
            } else {
                let peak = try XCTUnwrap(entry["peakDbfs"] as? Double, filename)
                XCTAssertLessThanOrEqual(peak, -3.0, filename)
            }
            XCTAssertTrue(project.contains("\(filename) in Resources"), "missing pbxproj registration \(filename)")
        }
        XCTAssertLessThanOrEqual(totalBytes, 1_800_000, "new audio assets must stay within 1.8 MB budget")
    }

    // MARK: - PR-A1 + Decision 1652: BiomeAmbienceSound

    func testBiomeAmbienceZonesPeriodsMountainWindAndStreamLayer() throws {
        for period in MusicMoodPeriod.allCases {
            XCTAssertEqual(BiomeAmbienceSound.primaryBed(for: .metro, period: period), .urbanBed)
            let metro = try XCTUnwrap(
                BiomeAmbienceSound.of(
                    zone: .metro,
                    period: period,
                    weather: .clear,
                    is3D: true,
                    speed: .x1,
                    isPaused: false,
                    inCab: false,
                    overWaterBridge: false
                )
            )
            XCTAssertEqual(metro.primaryBed, .urbanBed)
            XCTAssertEqual(metro.primaryVolume, 1.0, accuracy: 1e-9)
            XCTAssertNil(metro.streamBed)
            XCTAssertEqual(metro.accents, [.urban01, .urban02])

            let metroWater = try XCTUnwrap(
                BiomeAmbienceSound.of(
                    zone: .metro,
                    period: period,
                    weather: .clear,
                    is3D: true,
                    speed: .x1,
                    isPaused: false,
                    inCab: false,
                    overWaterBridge: true
                )
            )
            XCTAssertEqual(metroWater.primaryBed, .urbanBed)
            XCTAssertEqual(metroWater.streamBed, .harborBed)
            XCTAssertEqual(metroWater.streamVolume, BiomeAmbienceSound.streamLayerScale, accuracy: 1e-9)
            XCTAssertEqual(metroWater.accents, [.urban01, .urban02, .harbor01])

            XCTAssertEqual(BiomeAmbienceSound.primaryBed(for: .coastal, period: period), .coastalBed)
            XCTAssertEqual(BiomeAmbienceSound.primaryBed(for: .coastal, period: period, isHarbor: true), .harborBed)
            XCTAssertEqual(BiomeAmbienceSound.primaryBed(for: .nordic, period: period), .mountainWind)
            XCTAssertNil(BiomeAmbienceSound.secondaryBed(for: .nordic, period: period))
        }

        XCTAssertEqual(BiomeAmbienceSound.primaryBed(for: .countryside, period: .day), .countrysideWind)
        XCTAssertEqual(BiomeAmbienceSound.primaryBed(for: .countryside, period: .night), .nightCrickets)
        XCTAssertEqual(BiomeAmbienceSound.primaryBed(for: .mountain, period: .dawn), .valleyBirds)
        XCTAssertEqual(BiomeAmbienceSound.primaryBed(for: .mountain, period: .day), .valleyBirds)
        XCTAssertEqual(BiomeAmbienceSound.primaryBed(for: .mountain, period: .dusk), .mountainWind)
        XCTAssertEqual(BiomeAmbienceSound.primaryBed(for: .mountain, period: .night), .nightCrickets)

        XCTAssertEqual(BiomeAmbienceSound.secondaryBed(for: .mountain, period: .day), .mountainWind)
        XCTAssertEqual(BiomeAmbienceSound.secondaryBed(for: .mountain, period: .night), .mountainWind)
        XCTAssertNil(BiomeAmbienceSound.secondaryBed(for: .mountain, period: .dusk))

        XCTAssertEqual(BiomeAmbienceSound.streamBed(for: .mountain, overWaterBridge: true), .streamBed)
        XCTAssertEqual(BiomeAmbienceSound.streamBed(for: .nordic, overWaterBridge: true), .streamBed)
        XCTAssertEqual(BiomeAmbienceSound.streamBed(for: .metro, overWaterBridge: true), .harborBed)
        XCTAssertNil(BiomeAmbienceSound.streamBed(for: .metro, overWaterBridge: false))
        XCTAssertNil(BiomeAmbienceSound.streamBed(for: .mountain, overWaterBridge: false))
        XCTAssertNil(BiomeAmbienceSound.streamBed(for: .coastal, overWaterBridge: true))
        XCTAssertNil(BiomeAmbienceSound.streamBed(for: .countryside, overWaterBridge: true))

        XCTAssertEqual(BiomeAmbienceSound.accents(for: .metro, period: .day, isWet: false), [.urban01, .urban02])
        XCTAssertEqual(BiomeAmbienceSound.accents(for: .metro, period: .day, isWet: true), [])
        XCTAssertEqual(BiomeAmbienceSound.accents(for: .metro, period: .day, isWet: false, isHarbor: true), [.urban01, .urban02, .harbor01])
        XCTAssertEqual(BiomeAmbienceSound.accents(for: .coastal, period: .night, isWet: true), [.wave01, .wave02, .wave03])
        XCTAssertEqual(BiomeAmbienceSound.accents(for: .coastal, period: .day, isWet: false, isHarbor: true), [.wave01, .wave02, .wave03, .harbor01])
        XCTAssertEqual(BiomeAmbienceSound.accents(for: .countryside, period: .day, isWet: false), [.bird01, .bird02, .bird03, .bird04])
        XCTAssertEqual(BiomeAmbienceSound.accents(for: .countryside, period: .day, isWet: true), [])
        XCTAssertEqual(BiomeAmbienceSound.accents(for: .mountain, period: .night, isWet: false), [.owl01])
        XCTAssertEqual(BiomeAmbienceSound.accents(for: .mountain, period: .night, isWet: true), [])
        XCTAssertEqual(BiomeAmbienceSound.accents(for: .nordic, period: .day, isWet: false), [])

        XCTAssertTrue(BiomeAmbienceSound.isHarborPlace(CurrentPlaceName(primary: "基隆港", secondary: "基隆市", kind: .place)))
        XCTAssertTrue(BiomeAmbienceSound.isHarborPlace(CurrentPlaceName(primary: "Victoria Harbour", secondary: "Hong Kong", kind: .place)))
        XCTAssertFalse(BiomeAmbienceSound.isHarborPlace(CurrentPlaceName(primary: "台北車站", secondary: "中正區", kind: .station)))
        XCTAssertFalse(BiomeAmbienceSound.isHarborPlace(nil))
    }

    func testMetroPlatformAmbienceDuckingWithin120Metres() throws {
        XCTAssertEqual(BiomeAmbienceSound.platformDuckGain(for: .metro, platformAmbience: nil), 1.0, accuracy: 1e-9)
        XCTAssertEqual(
            BiomeAmbienceSound.platformDuckGain(for: .coastal, platformAmbience: PlatformAmbienceSound(volume: 1.0)),
            1.0,
            accuracy: 1e-9
        )
        XCTAssertEqual(
            BiomeAmbienceSound.platformDuckGain(for: .metro, platformAmbience: PlatformAmbienceSound(volume: 1.0)),
            BiomeAmbienceSound.platformDuckMinGain,
            accuracy: 1e-9
        )
        let midDuck = BiomeAmbienceSound.platformDuckGain(for: .metro, platformAmbience: PlatformAmbienceSound(volume: 0.5))
        XCTAssertEqual(midDuck, pow(10.0, -3.0 / 20.0), accuracy: 1e-9)

        let unducked = try XCTUnwrap(
            BiomeAmbienceSound.of(
                zone: .metro,
                period: .day,
                weather: .clear,
                is3D: true,
                speed: .x1,
                isPaused: false,
                inCab: false,
                platformAmbience: nil
            )
        )
        let fullPlatform = try XCTUnwrap(
            BiomeAmbienceSound.of(
                zone: .metro,
                period: .day,
                weather: .clear,
                is3D: true,
                speed: .x1,
                isPaused: false,
                inCab: false,
                platformAmbience: PlatformAmbienceSound(volume: 1.0)
            )
        )
        XCTAssertEqual(unducked.primaryVolume, 1.0, accuracy: 1e-9)
        XCTAssertEqual(fullPlatform.primaryVolume, BiomeAmbienceSound.platformDuckMinGain, accuracy: 1e-9)
        XCTAssertEqual(fullPlatform.accentVolume, BiomeAmbienceSound.platformDuckMinGain, accuracy: 1e-9)
        XCTAssertLessThan(fullPlatform.primaryVolume, unducked.primaryVolume)
    }

    func testBiomeAmbienceGatingAttenuationAndAccentHelpers() throws {
        XCTAssertNil(BiomeAmbienceSound.of(zone: .coastal, period: .day, weather: .clear, is3D: false, speed: .x1, isPaused: false, inCab: false))
        XCTAssertNil(BiomeAmbienceSound.of(zone: .coastal, period: .day, weather: .clear, is3D: true, speed: .x1, isPaused: true, inCab: false))
        XCTAssertNil(BiomeAmbienceSound.of(zone: .coastal, period: .day, weather: .clear, is3D: true, speed: .normal, isPaused: false, inCab: false))

        let clearExt = try XCTUnwrap(
            BiomeAmbienceSound.of(
                zone: .mountain,
                period: .day,
                weather: .clear,
                is3D: true,
                speed: .x60,
                isPaused: false,
                inCab: false,
                overWaterBridge: true
            )
        )
        XCTAssertEqual(clearExt.primaryVolume, 1.0, accuracy: 1e-9)
        XCTAssertEqual(clearExt.secondaryVolume, BiomeAmbienceSound.secondaryWindScale, accuracy: 1e-9)
        XCTAssertEqual(clearExt.streamVolume, BiomeAmbienceSound.streamLayerScale, accuracy: 1e-9)
        XCTAssertEqual(clearExt.accentVolume, 1.0, accuracy: 1e-9)

        let wetCab = try XCTUnwrap(
            BiomeAmbienceSound.of(
                zone: .mountain,
                period: .day,
                weather: MapWeather(sky: .rain),
                is3D: true,
                speed: .x60,
                isPaused: false,
                inCab: true,
                overWaterBridge: true
            )
        )
        let expectedWetCab = 0.45 * pow(10.0, -9.0 / 20.0)
        XCTAssertEqual(wetCab.primaryVolume, expectedWetCab, accuracy: 1e-9)
        XCTAssertEqual(wetCab.secondaryVolume, expectedWetCab * BiomeAmbienceSound.secondaryWindScale, accuracy: 1e-9)
        XCTAssertEqual(wetCab.streamVolume, expectedWetCab * BiomeAmbienceSound.streamLayerScale, accuracy: 1e-9)
        XCTAssertEqual(wetCab.accents, [])

        var rng = SystemRandomNumberGenerator()
        for _ in 0..<25 {
            let delay = BiomeAmbienceSound.nextAccentInterval(using: &rng)
            XCTAssertTrue(BiomeAmbienceSound.accentIntervalRange.contains(delay))
            let picked = BiomeAmbienceSound.pickAccent(from: [.wave01, .wave02], excluding: .wave01, using: &rng)
            XCTAssertEqual(picked, .wave02)
        }
    }

    // MARK: - PR-A2: SoundCue, RailEventDetector & WeatherSound

    func testNewRailCuesAndRotatingWeatherSupplements() throws {
        let cues: [SoundCue] = [
            .tunnelEntry,
            .levelCrossingBell,
            .curveSqueal(inCab: false, variant: 0),
            .curveSqueal(inCab: false, variant: 1),
            .curveSqueal(inCab: false, variant: 2),
            .curveSqueal(inCab: true, variant: 0),
            .curveSqueal(inCab: true, variant: 1),
            .turnoutCross(variant: 0),
            .turnoutCross(variant: 1),
            .compressor,
            .airPurge,
            .stopSettle,
        ]
        for cue in cues {
            XCTAssertEqual(cue.category, .effects)
            let file = "\(cue.resource.name).\(cue.resource.extension)"
            XCTAssertTrue(
                FileManager.default.fileExists(atPath: Self.repoRoot.appendingPathComponent("RailwayGameApp/Resources/Audio/\(file)").path),
                "missing \(file)"
            )
        }
        XCTAssertEqual(SoundCue.curveSqueal(inCab: false, variant: 4).resource.name, "rail-squeal-ext-02")
        XCTAssertEqual(SoundCue.curveSqueal(inCab: true, variant: 3).resource.name, "rail-squeal-int-02")
        XCTAssertEqual(SoundCue.turnoutCross(variant: 3).resource.name, "rail-turnout-02")

        let cabSteadyRain = try XCTUnwrap(WeatherSound(weather: MapWeather(sky: .rain), inCab: true))
        XCTAssertEqual(cabSteadyRain.loop, .cabRain)
        XCTAssertFalse(cabSteadyRain.thunders)
        XCTAssertEqual(cabSteadyRain.resource.name, "rain-cab-light")
        XCTAssertEqual(cabSteadyRain.resource.extension, "m4a")

        let cabStorm = try XCTUnwrap(WeatherSound(weather: MapWeather(sky: .thunderstorm), inCab: true))
        XCTAssertEqual(cabStorm.loop, .cabRain)
        XCTAssertTrue(cabStorm.thunders)
        XCTAssertEqual(cabStorm.resource.name, "rain-cab")
        XCTAssertEqual(cabStorm.resource.extension, "caf")

        XCTAssertEqual(WeatherSound.thunderResources.map(\.name), ["thunder", "thunder-02", "thunder-03"])
        XCTAssertEqual(WeatherSound.thunderResource(at: 0).name, "thunder")
        XCTAssertEqual(WeatherSound.thunderResource(at: 1).name, "thunder-02")
        XCTAssertEqual(WeatherSound.thunderResource(at: 2).name, "thunder-03")
        XCTAssertEqual(WeatherSound.thunderResource(at: 3).name, "thunder")
    }

    func testRailEventDetectorManualAndAutoTriggersAndCooldowns() throws {
        // Track layout: surface edge (0..300m) -> junction turnout at n1 -> tunnel edge (300..900m) -> surface edge (900..1200m),
        // with a branch siding off n1 so n1 is a switch/turnout.
        var world = try makeWorld(width: 120_000, height: 12_288, balance: 100_000_000, speed: .x60)
        let n0 = try world.buildTrackNode(at: WorldCoordinate(x: 1_024, y: 4_096))
        let n1 = try world.buildTrackNode(at: WorldCoordinate(x: 20_224, y: 4_096)) // 300 m east of n0
        let nSiding = try world.buildTrackNode(at: WorldCoordinate(x: 32_000, y: 9_000))
        let n2 = try world.buildTrackNode(at: WorldCoordinate(x: 58_624, y: 4_096)) // +600 m east
        let n3 = try world.buildTrackNode(at: WorldCoordinate(x: 77_824, y: 4_096)) // +300 m east

        let startSurface = try world.buildTrackEdge(from: n0, to: n1, structure: .surface)
        _ = try world.buildTrackEdge(from: n1, to: nSiding, structure: .surface)
        _ = try world.buildTrackEdge(from: n1, to: n2, structure: .tunnel)
        let endSurface = try world.buildTrackEdge(from: n2, to: n3, structure: .surface)

        try world.buildStation(named: "West", at: PlanPoint(x: 3_000, y: 4_600))
        try world.buildStation(named: "East", at: PlanPoint(x: 75_000, y: 4_600))
        try world.addTrackPlatform(Self.west, on: startSurface, from: 0, to: 10_240) // up to 160 m along startSurface
        try world.addTrackPlatform(Self.east, on: endSurface, from: 6_400, to: 16_640)

        try world.purchaseTrain(named: "Local")
        try world.setTrainCars(Self.trainID, to: 2)
        try world.placeTrain(Self.trainID, at: .onEdge(TrackTraversal(edge: startSurface, direction: .forward), offset: 10_240))
        try world.setTrainContinuation(Self.trainID, along: [], stoppingAt: 10_240)
        try world.setTrainMovementRate(Self.trainID, to: 1_024)
        try world.setTrainTimetable(Self.trainID, to: [
            ScheduledStop(station: Self.west, arrival: GameTime(minutes: 0), departure: GameTime(minutes: 1)),
            ScheduledStop(station: Self.east, arrival: GameTime(minutes: 8), departure: GameTime(minutes: 9)),
        ])
        try world.startTrainService(Self.trainID)

        let placedTrain = try XCTUnwrap(world.train(id: Self.trainID))
        let manualTrack = try XCTUnwrap(ManualDriveTrack(train: placedTrain, in: world, remaining: 60_000))
        XCTAssertFalse(manualTrack.isInTunnel(at: 40))
        XCTAssertTrue(manualTrack.isInTunnel(at: 180))
        XCTAssertFalse(manualTrack.turnoutMetres.isEmpty)

        let tightCurveLimits = [ManualDrive.Limit(start: 30, end: 90, speed: 60.0 / 3.6)]
        var detector = RailEventDetector()

        // First baseline frame produces nothing.
        XCTAssertEqual(
            detector.step(
                world: world,
                followedTrainID: Self.trainID,
                isMap3DOpen: true,
                inCab: false,
                manual: RailEventDetector.ManualState(track: manualTrack, distance: 5, speedKMH: 40, phase: .driving, limits: tightCurveLimits),
                at: 1.0
            ),
            []
        )

        // Move into tight curve limit -> exterior curve squeal.
        let curveCues = detector.step(
            world: world,
            followedTrainID: Self.trainID,
            isMap3DOpen: true,
            inCab: false,
            manual: RailEventDetector.ManualState(track: manualTrack, distance: 40, speedKMH: 45, phase: .driving, limits: tightCurveLimits),
            at: 2.0
        )
        XCTAssertEqual(curveCues, [.curveSqueal(inCab: false, variant: 0)])

        // Same tight curve immediately again is suppressed by cooldown + edge trigger.
        XCTAssertEqual(
            detector.step(
                world: world,
                followedTrainID: Self.trainID,
                isMap3DOpen: true,
                inCab: false,
                manual: RailEventDetector.ManualState(track: manualTrack, distance: 55, speedKMH: 45, phase: .driving, limits: tightCurveLimits),
                at: 2.5
            ),
            []
        )

        // Cross turnout n1 (140m -> 150m) and enter tunnel (start of tunnelEdge is ~140m ahead) -> turnoutCross + tunnelEntry.
        let junctionDist = try XCTUnwrap(manualTrack.turnoutMetres.first)
        let junctionCues = detector.step(
            world: world,
            followedTrainID: Self.trainID,
            isMap3DOpen: true,
            inCab: true,
            manual: RailEventDetector.ManualState(track: manualTrack, distance: junctionDist + 15, speedKMH: 50, phase: .driving, limits: tightCurveLimits),
            at: 4.0
        )
        XCTAssertTrue(junctionCues.contains(.turnoutCross(variant: 0)), "got \(junctionCues)")
        XCTAssertTrue(junctionCues.contains(.tunnelEntry), "got \(junctionCues)")

        // Come to a stop -> stopSettle immediately, followed 0.7 s later by airPurge, then compressor when dwell > 2.5s and roll <= 0.18.
        let settleCues = detector.step(
            world: world,
            followedTrainID: Self.trainID,
            isMap3DOpen: true,
            inCab: false,
            manual: RailEventDetector.ManualState(track: manualTrack, distance: manualTrack.stopMetres, speedKMH: 0, phase: .over, limits: tightCurveLimits),
            at: 10.0,
            compressorRoll: { 0.99 }
        )
        XCTAssertEqual(settleCues, [.stopSettle])

        let purgeCues = detector.step(
            world: world,
            followedTrainID: Self.trainID,
            isMap3DOpen: true,
            inCab: false,
            manual: RailEventDetector.ManualState(track: manualTrack, distance: manualTrack.stopMetres, speedKMH: 0, phase: .over, limits: tightCurveLimits),
            at: 10.8,
            compressorRoll: { 0.99 }
        )
        XCTAssertEqual(purgeCues, [.airPurge])

        let compressorHighRoll = detector.step(
            world: world,
            followedTrainID: Self.trainID,
            isMap3DOpen: true,
            inCab: false,
            manual: RailEventDetector.ManualState(track: manualTrack, distance: manualTrack.stopMetres, speedKMH: 0, phase: .over, limits: tightCurveLimits),
            at: 13.0,
            compressorRoll: { 0.90 }
        )
        XCTAssertEqual(compressorHighRoll, [])

        let compressorLowRoll = detector.step(
            world: world,
            followedTrainID: Self.trainID,
            isMap3DOpen: true,
            inCab: false,
            manual: RailEventDetector.ManualState(track: manualTrack, distance: manualTrack.stopMetres, speedKMH: 0, phase: .over, limits: tightCurveLimits),
            at: 15.5,
            compressorRoll: { 0.05 }
        )
        XCTAssertEqual(compressorLowRoll, [.compressor])

        // Fast speed (>60x) suppresses all rail events.
        var fastWorld = world
        fastWorld.setSpeed(.normal)
        XCTAssertEqual(
            detector.step(
                world: fastWorld,
                followedTrainID: Self.trainID,
                isMap3DOpen: true,
                inCab: false,
                manual: RailEventDetector.ManualState(track: manualTrack, distance: 10, speedKMH: 50, phase: .driving),
                at: 20.0
            ),
            []
        )
    }

    // MARK: - PR-A3: PlayerMelodySynth.Timbre

    func testAllTimbresLoadBundledWAVSamplesRenderAndDifferentiateClockwork() throws {
        let audioDir = Self.repoRoot.appendingPathComponent("RailwayGameApp/Resources/Audio")
        let clickBytes = try [UInt8](Data(contentsOf: audioDir.appendingPathComponent("melody-clockwork-click.wav")))

        // `.clockwork` requires relay click samples.
        var bellFiles: [Int: [UInt8]] = [:]
        for root in PlayerMelodySynth.roots {
            bellFiles[root] = try [UInt8](Data(contentsOf: audioDir.appendingPathComponent(PlayerMelodySynth.Timbre.stationBell.sampleName(root) + ".wav")))
        }
        XCTAssertNil(PlayerMelodySynth(wavFiles: bellFiles, timbre: .clockwork, relayClickWAV: nil))

        let notes: [MelodyNote] = [
            MelodyNote(pitch: 84, start: 0, length: 960),
            MelodyNote(pitch: 88, start: 960, length: 960),
            MelodyNote(pitch: 91, start: 1920, length: 960),
        ]

        var bellPCM: [Float] = []
        var clockworkPCM: [Float] = []
        for timbre in PlayerMelodySynth.Timbre.allCases {
            var wavs: [Int: [UInt8]] = [:]
            for root in PlayerMelodySynth.roots {
                wavs[root] = try [UInt8](Data(contentsOf: audioDir.appendingPathComponent("\(timbre.sampleName(root)).wav")))
            }
            let synth = try XCTUnwrap(
                PlayerMelodySynth(
                    wavFiles: wavs,
                    timbre: timbre,
                    relayClickWAV: timbre == .clockwork ? clickBytes : nil
                ),
                timbre.rawValue
            )
            switch timbre {
            case .piano, .stationBell:
                XCTAssertEqual(timbre.damping, 0.12, accuracy: 1e-9)
                XCTAssertNil(timbre.relayClickName)
                XCTAssertNil(timbre.activeDecaySeconds)
                XCTAssertNil(timbre.highPassAlpha)
            case .feltPiano:
                XCTAssertEqual(timbre.damping, 0.14, accuracy: 1e-9)
                XCTAssertNil(timbre.relayClickName)
                XCTAssertNil(timbre.activeDecaySeconds)
                XCTAssertNil(timbre.highPassAlpha)
            case .clockwork:
                XCTAssertEqual(timbre.damping, 0.045, accuracy: 1e-9)
                XCTAssertEqual(timbre.relayClickGain, 0.52, accuracy: 1e-6)
                XCTAssertEqual(timbre.relayClickName, "melody-clockwork-click")
                XCTAssertEqual(timbre.activeDecaySeconds ?? 0, 0.24, accuracy: 1e-9)
                XCTAssertEqual(timbre.highPassAlpha ?? 0, 0.86, accuracy: 1e-9)
            }

            let dep = synth.render(notes, length: .departure)
            let chime = synth.render(notes, length: .chime)
            XCTAssertEqual(dep.count, Int(Double(PlayerMelodySynth.rate) * 7.8))
            XCTAssertEqual(chime.count, Int(Double(PlayerMelodySynth.rate) * 1.8))
            XCTAssertGreaterThan(dep.map { abs($0) }.max() ?? 0, 0.5, timbre.rawValue)
            XCTAssertGreaterThan(chime.map { abs($0) }.max() ?? 0, 0.5, timbre.rawValue)

            let wav = PlayerMelodySynth.wav(chime)
            XCTAssertEqual(String(decoding: wav.prefix(4), as: UTF8.self), "RIFF", timbre.rawValue)
            XCTAssertEqual(wav.count, 44 + chime.count * 2, timbre.rawValue)

            if timbre == .stationBell { bellPCM = chime }
            if timbre == .clockwork { clockworkPCM = chime }
        }

        // `.clockwork` shares `.stationBell` roots but differs due to the 0.52 relay click, alpha 0.86 HPF, 0.24 s active decay, and 0.045 s damping.
        XCTAssertEqual(bellPCM.count, clockworkPCM.count)
        let maxDiff = zip(bellPCM, clockworkPCM).map { abs($0 - $1) }.max() ?? 0
        XCTAssertGreaterThan(maxDiff, 0.05)
        let tailStart = Int(Double(PlayerMelodySynth.rate) * 1.15)
        let bellTailRMS = sqrt(bellPCM[tailStart...].reduce(Float(0)) { $0 + $1 * $1 } / Float(bellPCM.count - tailStart))
        let clockworkTailRMS = sqrt(clockworkPCM[tailStart...].reduce(Float(0)) { $0 + $1 * $1 } / Float(clockworkPCM.count - tailStart))
        XCTAssertLessThan(clockworkTailRMS, bellTailRMS * 0.75)
    }

    func testTimbrePersistenceAndLocalization() {
        XCTAssertEqual(PlayerMelodySynth.Timbre.load(stored: { defaults.object(forKey: $0) }), .piano)

        for timbre in PlayerMelodySynth.Timbre.allCases {
            PlayerMelodySynth.Timbre.save(timbre, to: defaults)
            XCTAssertEqual(PlayerMelodySynth.Timbre.load(stored: { defaults.object(forKey: $0) }), timbre)
        }

        defaults.set("unknown-timbre", forKey: PlayerMelodySynth.Timbre.storageKey)
        XCTAssertEqual(PlayerMelodySynth.Timbre.load(stored: { defaults.object(forKey: $0) }), .piano)

        for language in [DisplayLanguage.english, .traditionalChinese, .japanese] {
            XCTAssertFalse(PlayerMelodySynth.Timbre.settingTitle(in: language).isEmpty)
            XCTAssertFalse(PlayerMelodySynth.Timbre.footerNote(in: language).isEmpty)
            let titles = PlayerMelodySynth.Timbre.allCases.map { $0.title(in: language) }
            let subtitles = PlayerMelodySynth.Timbre.allCases.map { $0.subtitle(in: language) }
            XCTAssertEqual(Set(titles).count, 4)
            XCTAssertEqual(Set(subtitles).count, 4)
            XCTAssertTrue(titles.allSatisfy { !$0.isEmpty })
            XCTAssertTrue(subtitles.allSatisfy { !$0.isEmpty })
        }
    }
}
