import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1414 (PREP-D1): the photo mode's lens presets and lights,
/// ``PhotoLensPreset``, ``PhotoLightingOverride`` and ``PhotoComposition``.
final class PhotoCameraPresetsTests: XCTestCase {
    private let live = GameTime(seconds: 171 * GameTime.secondsPerDay + 37) // 21 June
    private let winter = GameTime(seconds: 354 * GameTime.secondsPerDay + 41)
    private let arctic = Map3DSunPlace(latitude: 69.908, longitude: 27.027, standardOffset: 120, summerOffset: 180)

    // MARK: - Lenses

    func testFocalLengthsAreDecision1310LensesAndTheirAnglesNarrow() {
        XCTAssertEqual(PhotoLensPreset.allCases.map(\.focalLength), [14, 24, 35, 50, 85, 135, 200])
        XCTAssertEqual(PhotoLensPreset.allCases.map(\.lens), [.mm14, .mm24, .mm35, .mm50, .mm85, .mm135, .mm200])
        let degrees: [Float] = [81.20259, 53.13010, 37.84929, 26.99147, 16.07142, 10.15922, 6.86726]
        for (preset, expected) in zip(PhotoLensPreset.allCases, degrees) {
            XCTAssertEqual(preset.verticalFieldOfView, Map3DCamera.fieldOfView(for: preset.lens))
            XCTAssertEqual(preset.verticalFieldOfView * 180 / .pi, expected, accuracy: 0.0001)
        }
        let landscape: Float = 844 / 390
        for (a, b) in zip(PhotoLensPreset.allCases, PhotoLensPreset.allCases.dropFirst()) {
            XCTAssertGreaterThan(a.verticalFieldOfView, b.verticalFieldOfView)
            XCTAssertGreaterThan(a.horizontalFieldOfView(aspect: landscape), b.horizontalFieldOfView(aspect: landscape))
            XCTAssertLessThan(a.framingDistanceScale, b.framingDistanceScale)
            XCTAssertGreaterThan(a.eyeClearance, b.eyeClearance)
        }
    }

    func testHorizontalAngleIsWhatTheProjectionDraws() {
        for viewport: (width: Float, height: Float) in [(844, 390), (390, 844), (1_024, 1_024)] {
            for preset in PhotoLensPreset.allCases {
                var camera = Map3DCamera(viewport: viewport)
                camera.lens = preset.verticalFieldOfView
                let wide = preset.horizontalFieldOfView(on: camera)
                XCTAssertEqual(1 / tanf(wide / 2), camera.projection[0, 0], accuracy: 0.0001)
                XCTAssertEqual(1 / tanf(camera.fieldOfViewTall / 2), camera.projection[1, 1], accuracy: 0.0001)
                if viewport.width == viewport.height {
                    XCTAssertEqual(wide, preset.verticalFieldOfView, accuracy: 0.00001)
                }
            }
        }
    }

    func testFramingScaleKeepsTheSubjectTheSameSizeAndClearanceMatchesTheSkyline() {
        let native = Map3DCamera(distance: 400, viewport: (844, 390))
        for preset in PhotoLensPreset.allCases {
            var camera = native
            camera.lens = preset.verticalFieldOfView
            camera.distance = native.distance * preset.framingDistanceScale
            XCTAssertEqual(camera.metresPerPoint * camera.viewport.height / camera.distance,
                           2 * tanf(preset.verticalFieldOfView / 2), accuracy: 0.00001)
            XCTAssertEqual(camera.metresPerPoint, native.metresPerPoint, accuracy: 0.0001, "\(preset)")
        }
        XCTAssertEqual(PhotoLensPreset.wide.framingDistanceScale, 0.6306, accuracy: 0.001)
        XCTAssertEqual(PhotoLensPreset.telephoto.framingDistanceScale, 2.2334, accuracy: 0.001)
        XCTAssertEqual(PhotoLensPreset.framingDistanceScale(from: Map3DCamera.fieldOfView, to: Map3DCamera.fieldOfView), 1)
        // With the map's own lens the clearance is the skyline spot's.
        let nearest = PhotoSpots.skylineClearance / tanf(PhotoLensPreset.lowestLook + Map3DCamera.fieldOfView / 2)
        for preset in PhotoLensPreset.allCases {
            XCTAssertEqual(preset.eyeClearance / tanf(PhotoLensPreset.lowestLook + preset.verticalFieldOfView / 2), nearest, accuracy: 0.001)
        }
        XCTAssertEqual(PhotoLensPreset.wide.eyeClearance, 42.75, accuracy: 0.05)
        XCTAssertEqual(PhotoLensPreset.telephoto.eyeClearance, 18.77, accuracy: 0.05)
    }

    func testFramingKeepsWhereItLooksAndLiftsTheEyeOverAHill() throws {
        var spot = Map3DCamera(target: Map3DPoint(120, 4, -80), distance: 300, heading: 0.7, viewport: (844, 390))
        spot.pitch = PhotoSpots.stationTilt
        for preset in PhotoLensPreset.allCases {
            let flat = preset.camera(framing: spot) { _, _ in 0 }
            XCTAssertEqual(flat.target, spot.target)
            XCTAssertEqual(flat.heading, spot.heading)
            XCTAssertEqual(flat.pitch, spot.pitch)
            XCTAssertEqual(flat.lens, preset.verticalFieldOfView)
            XCTAssertEqual(flat.metresPerPoint, spot.metresPerPoint, accuracy: 0.001)

            // Ground 400 m up beyond 60 m of the target: the eye tilts over it.
            // Decision 2315: the 135 and 200 mm lenses stand over 400 m, so theirs is as high as the eye.
            let top = max(400, flat.eye.y)
            let hill: (Float, Float) -> Float = { x, z in (Map3DPoint(x, 0, z) - Map3DPoint(spot.target.x, 0, spot.target.z)).length > 60 ? top : 0 }
            let lifted = preset.camera(framing: spot, ground: hill)
            XCTAssertLessThan(try XCTUnwrap(lifted.pitch), try XCTUnwrap(spot.pitch))
            XCTAssertGreaterThanOrEqual(lifted.eye.y, hill(lifted.eye.x, lifted.eye.z) + preset.eyeClearance)
            XCTAssertEqual(lifted.distance, flat.distance)
            XCTAssertEqual(lifted.target, spot.target)
        }
        // A camera with its tilt left to the distance keeps that tilt.
        let free = Map3DCamera(distance: 500, viewport: (390, 844))
        let framed = PhotoLensPreset.telephoto.camera(framing: free) { _, _ in -1_000 }
        XCTAssertEqual(try XCTUnwrap(framed.pitch), free.tilt, accuracy: 0.00001)
        // Never nearer than the map lets the eye come.
        let close = PhotoLensPreset.wide.camera(framing: Map3DCamera(distance: Map3DCamera.nearest)) { _, _ in -1_000 }
        XCTAssertEqual(close.distance, Map3DCamera.nearest)
        // From one preset to another, the same as from the map's own lens.
        let direct = PhotoLensPreset.telephoto.camera(framing: spot) { _, _ in 0 }
        let viaWide = PhotoLensPreset.telephoto.camera(framing: PhotoLensPreset.wide.camera(framing: spot) { _, _ in 0 }) { _, _ in 0 }
        XCTAssertEqual(viaWide.distance, direct.distance, accuracy: 0.01)
    }

    // MARK: - Lights

    func testLightsAreDecision1310SolarEventsWithTheSunWhereItShouldBe() throws {
        let place = Map3DSunPlace.taipei
        let day = Map3DSunPath.day(at: live, place: place)
        XCTAssertNil(PhotoLightingOverride.followWorld.parameters(at: live, place: place))
        let pairs: [(PhotoLightingOverride, PhotoModeLight.Preset)] = [(.dawn, .dawn), (.noon, .solarNoon), (.dusk, .goldenHour)]
        for (override, preset) in pairs {
            let parameters = try XCTUnwrap(override.parameters(at: live, place: place))
            let config = PhotoModeLight(preset: preset)
            XCTAssertEqual(parameters.time, config.time(at: live, on: day))
            XCTAssertEqual(parameters.lighting, config.lighting(at: live, place: place, on: day))
        }
        let all = try [PhotoLightingOverride.dawn, .noon, .dusk, .night].map { try XCTUnwrap($0.parameters(at: live, place: place)) }
        let (dawn, noon, dusk, night) = (all[0], all[1], all[2], all[3])
        for parameters in all {
            XCTAssertEqual(parameters.time.date, live.date)
            XCTAssertTrue((0..<360).contains(parameters.sunAzimuth))
            XCTAssertEqual(parameters.ambientTint, parameters.lighting.sky)
            XCTAssertEqual(parameters.ambient, parameters.lighting.ambient)
            XCTAssertEqual(parameters.lighting.weather, .clear)
        }
        XCTAssertEqual(night.time.minuteOfDay, Int(try XCTUnwrap(day.sunset).rounded()) + PhotoLightingOverride.nightAfterSunset)
        XCTAssertGreaterThan(noon.sunElevation, 80)
        XCTAssertTrue((0...15).contains(dawn.sunElevation))
        XCTAssertTrue((0...15).contains(dusk.sunElevation))
        XCTAssertLessThan(night.sunElevation, PhotoLightingOverride.nightDepth)
        XCTAssertLessThan(dawn.sunAzimuth, 180, "a morning sun in the east")
        XCTAssertGreaterThan(dusk.sunAzimuth, 180, "an evening sun in the west")
        XCTAssertLessThan(noon.nightIntensity, 0.05)
        XCTAssertGreaterThan(night.nightIntensity, dusk.nightIntensity)
        XCTAssertGreaterThan(night.nightIntensity, 0.5)
        XCTAssertGreaterThan(noon.lighting.sunStrength, night.lighting.sunStrength)
    }

    func testWhiteNightsHaveNoNightAndPolarNightsAreLitAtTheTrueMidnight() throws {
        let summer = Map3DSunPath.day(at: live, place: arctic)
        XCTAssertTrue(summer.upAllDay)
        XCTAssertEqual(Set(PhotoLightingOverride.allCases.filter { $0.isAvailable(on: summer) }), [.followWorld, .dawn, .noon])
        XCTAssertNil(PhotoLightingOverride.dusk.parameters(at: live, place: arctic))
        XCTAssertNil(PhotoLightingOverride.night.parameters(at: live, place: arctic))
        XCTAssertNotNil(PhotoLightingOverride.noon.parameters(at: live, place: arctic))

        let dark = Map3DSunPath.day(at: winter, place: arctic)
        XCTAssertTrue(dark.downAllDay)
        XCTAssertEqual(Set(PhotoLightingOverride.allCases.filter { $0.isAvailable(on: dark) }), [.followWorld, .dawn, .noon, .night])
        let night = try XCTUnwrap(PhotoLightingOverride.night.parameters(at: winter, place: arctic))
        XCTAssertEqual(night.time.minuteOfDay, (Int(dark.noon.rounded()) + 720) % 1_440)
        XCTAssertEqual(night.time.date, winter.date)
        XCTAssertLessThan(night.sunElevation, PhotoLightingOverride.nightDepth)
    }

    func testANightPastMidnightWrapsIntoTheSameDate() {
        let late = Map3DSunPath.Day(sunrise: 240, noon: 720, sunset: 1_400, highest: 60, lowest: -30)
        let config = PhotoLightingOverride.night.light(on: late)
        XCTAssertEqual(config.preset, .custom)
        let time = config.time(at: live, on: late)
        XCTAssertEqual(time.date, live.date)
        XCTAssertEqual(time.minuteOfDay, 1_400 + 120 - 1_440)
    }

    // MARK: - Entering and leaving

    func testLeavingGivesTheEntryCompositionBackWhateverWasChosen() {
        let ground: (Float, Float) -> Float = { x, z in 20 * sinf(x / 90) * cosf(z / 70) }
        for lens: Float? in [nil, Map3DFollow.cabLens, 0.734567] {
            for pitch: Float? in [nil, PhotoSpots.stationTilt] {
                var entry = Map3DCamera(target: Map3DPoint(-40, 3, 260), distance: 350, heading: -1.2, viewport: (844, 390))
                entry.lens = lens
                entry.pitch = pitch
                var composition = PhotoComposition(entering: entry)
                var camera = entry
                for preset in PhotoLensPreset.allCases + PhotoLensPreset.allCases.reversed() {
                    camera = composition.choose(preset, for: camera, ground: ground)
                    XCTAssertEqual(composition.lens, preset)
                    XCTAssertEqual(camera.lens, preset.verticalFieldOfView)
                }
                for lighting in PhotoLightingOverride.allCases { composition.choose(lighting) }
                XCTAssertEqual(composition.lighting, .night)

                let none = composition.choose(nil, for: camera, ground: ground)
                XCTAssertNil(composition.lens)
                XCTAssertEqual(none.lens, entry.lens)
                XCTAssertEqual(none.distance, entry.distance)
                XCTAssertEqual(none.pitch, entry.pitch)
                XCTAssertEqual(none.target, camera.target)

                camera = composition.choose(.telephoto, for: none, ground: ground)
                camera.viewport = (390, 844)
                let left = composition.leaving(camera)
                var expected = entry
                expected.viewport = (390, 844)
                XCTAssertEqual(left, expected)
                XCTAssertNil(composition.lens)
                XCTAssertEqual(composition.lighting, .followWorld)
                XCTAssertEqual(composition.entry, entry)
            }
        }
    }

    @MainActor
    func testLightsAndLensesLeaveARunningGameItsClockMoneyAndSoundsAlone() throws {
        var world = DemoWorld.make(in: .english)
        try world.advance(ticks: 30)
        world.setSpeed(.x10)
        let session = GameSession(world: world)
        let before = session.map3DWorld
        let revision = session.commandRevision
        session.playSound = { _ in XCTFail("A preview must be silent") }
        let place = Map3DSunPlace(world: before)
        let now = before.clock.now
        var composition = PhotoComposition(entering: Map3DCamera())
        var camera = composition.entry
        for lighting in PhotoLightingOverride.allCases {
            composition.choose(lighting)
            if let parameters = lighting.parameters(at: now, place: place) {
                XCTAssertNotEqual(parameters.time.seconds, now.seconds)
            }
        }
        for preset in PhotoLensPreset.allCases {
            camera = composition.choose(preset, for: camera) { _, _ in 0 }
        }
        let left = composition.leaving(camera)
        XCTAssertEqual(left, composition.entry)
        XCTAssertEqual(session.map3DWorld, before, "clock, trains, money and weather")
        XCTAssertEqual(session.commandRevision, revision)
        session.playSound = nil
        session.advance(ticks: 1)
        var control = before
        try control.advance(ticks: 1)
        XCTAssertEqual(session.map3DWorld, control)
        XCTAssertEqual(session.map3DWorld.clock.now.seconds, now.seconds + 1)
    }

    // MARK: - Values and words

    func testValuesAreSendableAndEquatable() throws {
        func sendable<T: Sendable & Equatable>(_ value: T) -> T { value }
        XCTAssertEqual(sendable(PhotoLensPreset.standard), .standard)
        XCTAssertEqual(sendable(PhotoLightingOverride.dusk), .dusk)
        let parameters = try XCTUnwrap(PhotoLightingOverride.dusk.parameters(at: live, place: .taipei))
        XCTAssertEqual(sendable(parameters), PhotoLightingOverride.dusk.parameters(at: live, place: .taipei))
        let composition = PhotoComposition(entering: Map3DCamera())
        XCTAssertEqual(sendable(composition), PhotoComposition(entering: Map3DCamera()))
        XCTAssertEqual(PhotoLightingOverride(rawValue: "night"), .night)
        XCTAssertEqual(PhotoLensPreset(rawValue: 85), .telephoto)
    }

    func testEveryNameAndHintIsWrittenInAllThreeLanguages() {
        var lines: [(english: String, chinese: String, japanese: String)] = []
        for preset in PhotoLensPreset.allCases {
            lines.append((preset.title(in: .english), preset.title(in: .traditionalChinese), preset.title(in: .japanese)))
            lines.append((preset.hint(in: .english), preset.hint(in: .traditionalChinese), preset.hint(in: .japanese)))
            XCTAssertTrue(preset.title(in: .japanese).hasPrefix("\(preset.focalLength) mm"))
        }
        for lighting in PhotoLightingOverride.allCases {
            lines.append((lighting.title(in: .english), lighting.title(in: .traditionalChinese), lighting.title(in: .japanese)))
            lines.append((lighting.hint(in: .english), lighting.hint(in: .traditionalChinese), lighting.hint(in: .japanese)))
            if let english = lighting.unavailable(in: .english) {
                lines.append((english, lighting.unavailable(in: .traditionalChinese) ?? "", lighting.unavailable(in: .japanese) ?? ""))
            }
        }
        XCTAssertEqual(lines.count, 7 * 2 + 5 * 2 + 2)
        for line in lines {
            XCTAssertFalse(line.chinese.isEmpty)
            XCTAssertNotEqual(line.chinese, line.english)
            XCTAssertNotEqual(line.japanese, line.english, "no Japanese for \(line.english)")
        }
    }
}
