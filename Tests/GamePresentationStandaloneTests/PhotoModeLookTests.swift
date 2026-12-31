import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1598: the photo mode's menus on decision 1414's presets,
/// ``PhotoModeLook``: entering, choosing a lens and a light, Cancel and
/// leaving give everything back, and the game is never touched.
final class PhotoModeLookTests: XCTestCase {
    private let live = GameTime(seconds: 171 * GameTime.secondsPerDay + 37) // 21 June
    private let arctic = Map3DSunPlace(latitude: 69.908, longitude: 27.027, standardOffset: 120, summerOffset: 180)
    private let ground: (Float, Float) -> Float = { x, z in 20 * sinf(x / 90) * cosf(z / 70) }

    private func entries() -> [Map3DCamera] {
        var cameras: [Map3DCamera] = []
        for lens: Float? in [nil, Map3DFollow.cabLens] {
            for pitch: Float? in [nil, PhotoSpots.stationTilt] {
                var camera = Map3DCamera(target: Map3DPoint(-40, 3, 260), distance: 350, heading: -1.2, viewport: (844, 390))
                camera.lens = lens
                camera.pitch = pitch
                cameras.append(camera)
            }
        }
        return cameras
    }

    // MARK: - Entering, choosing, leaving

    func testLensAndLightChosenThenLeftGiveTheEntryCameraAndLightBack() throws {
        let place = Map3DSunPlace.taipei
        let day = Map3DSunPath.day(at: live, place: place)
        for entry in entries() {
            var look = PhotoModeLook(entering: entry)
            XCTAssertFalse(look.isChanged)
            XCTAssertEqual(look.frame(on: day), PhotoModeLight(), "nothing borrowed before a choice")
            var camera = entry
            for preset in PhotoLensPreset.allCases.reversed() + PhotoLensPreset.allCases {
                camera = look.choose(preset, for: camera, ground: ground)
                XCTAssertEqual(look.lens, preset)
                XCTAssertEqual(camera.lens, preset.verticalFieldOfView)
                XCTAssertEqual(look.frame(on: day).lens, preset.lens, "a followed camera draws with the lens too")
            }
            for light in PhotoModeLook.Light.menu {
                look.choose(light, at: live, on: day)
                XCTAssertEqual(look.light, light)
                XCTAssertTrue(look.isChanged)
            }
            // Turned and flown elsewhere while the mode was open.
            camera.target = Map3DPoint(900, 12, -300)
            camera.heading = 2.1
            camera.viewport = (390, 844)

            // Each frame borrows the light and the lens and gives both back.
            var drawn = camera, lighting = Map3DLighting(minute: 12 * 60)
            let before = (drawn, lighting)
            let config = look.frame(on: day)
            var frame = PhotoModeLight.Frame()
            frame.apply(try XCTUnwrap(config.lighting(at: live, place: place, on: day)), to: &lighting)
            frame.apply(try XCTUnwrap(config.lens), to: &drawn)
            XCTAssertNotEqual(lighting, before.1)
            frame.restore(camera: &drawn, lighting: &lighting)
            XCTAssertEqual(drawn, before.0)
            XCTAssertEqual(lighting, before.1)

            let left = look.leaving(camera)
            var expected = entry
            expected.viewport = (390, 844)
            XCTAssertEqual(left, expected, "lens, tilt, distance and place as entered, on the screen as it is now")
            XCTAssertEqual(left.fieldOfViewTall, entry.fieldOfViewTall)
            XCTAssertEqual(left.tilt, entry.tilt)
            XCTAssertNil(look.lens)
            XCTAssertEqual(look.light, .live)
            XCTAssertEqual(look.composition.lighting, .followWorld)
            XCTAssertFalse(look.isChanged)
            XCTAssertEqual(look.frame(on: day), PhotoModeLight(), "nothing borrowed after leaving")
        }
    }

    func testLeavingInPlaceGivesTheLensAndTiltBackWhereTheCameraStands() {
        for entry in entries() {
            var look = PhotoModeLook(entering: entry)
            var camera = look.choose(.telephoto, for: entry, ground: ground)
            look.choose(.preset(.night), at: live, on: Map3DSunPath.day(at: live, place: .taipei))
            camera.target = Map3DPoint(5, 0, 5)
            camera.distance = 1_200
            let left = look.leavingInPlace(camera)
            XCTAssertEqual(left.lens, entry.lens)
            XCTAssertEqual(left.pitch, entry.pitch)
            XCTAssertEqual(left.target, camera.target)
            XCTAssertEqual(left.distance, camera.distance)
            XCTAssertFalse(look.isChanged)
            XCTAssertEqual(look.composition.lighting, .followWorld)
        }
    }

    @MainActor
    func testCancelGivesTheDefaultsBackAndLeavesTheGameAlone() throws {
        var world = DemoWorld.make(in: .english)
        try world.advance(ticks: 30)
        world.setSpeed(.x10)
        let session = GameSession(world: world)
        let before = session.map3DWorld
        let revision = session.commandRevision
        session.playSound = { _ in XCTFail("The menus must be silent") }
        let place = Map3DSunPlace(world: before)
        let now = before.clock.now
        let day = Map3DSunPath.day(at: now, place: place)

        for entry in entries() {
            // Only a light chosen: Cancel leaves the camera where a spot took it.
            var look = PhotoModeLook(entering: entry)
            look.choose(.preset(.noon), at: now, on: day)
            XCTAssertNil(look.reset(entry))
            XCTAssertFalse(look.isChanged)

            var camera = look.choose(.wide, for: entry, ground: ground)
            look.choose(.custom, at: now, on: day)
            look.customMinute = 5 * 60
            camera.target = Map3DPoint(120, 0, -80)
            let back = try XCTUnwrap(look.reset(camera))
            XCTAssertEqual(back.lens, entry.lens)
            XCTAssertEqual(back.distance, entry.distance)
            XCTAssertEqual(back.pitch, entry.pitch)
            XCTAssertEqual(back.target, camera.target, "Cancel keeps where it looks")
            XCTAssertNil(look.lens)
            XCTAssertEqual(look.light, .live)
            XCTAssertFalse(look.isChanged)
            XCTAssertEqual(look.composition.entry, entry, "the entry is still what leaving gives back")
        }
        XCTAssertEqual(session.map3DWorld, before, "clock, trains, money and weather")
        XCTAssertEqual(session.commandRevision, revision)
        session.playSound = nil
    }

    // MARK: - The time-of-day menu

    func testTheMenuIsDecision1414sLightsWithDecision1310sBlueHourAndCustom() throws {
        XCTAssertEqual(PhotoModeLook.Light.menu, [
            .preset(.followWorld), .preset(.dawn), .preset(.noon), .preset(.dusk), .blueHour, .preset(.night), .custom,
        ])
        for preset in PhotoLightingOverride.allCases {
            XCTAssertTrue(PhotoModeLook.Light.menu.contains(.preset(preset)))
        }
        let place = Map3DSunPlace.taipei
        let day = Map3DSunPath.day(at: live, place: place)
        var look = PhotoModeLook(entering: Map3DCamera())
        for preset in PhotoLightingOverride.allCases {
            look.choose(.preset(preset), at: live, on: day)
            XCTAssertEqual(look.frame(on: day), preset.light(on: day), "\(preset) draws as decision 1414 lights it")
            XCTAssertEqual(look.composition.lighting, preset)
        }
        look.choose(.blueHour, at: live, on: day)
        XCTAssertEqual(look.frame(on: day).preset, .blueHour)

        // Custom starts at the minute shown, here the blue hour's.
        let shown = look.frame(on: day).time(at: live, on: day).minuteOfDay
        look.choose(.custom, at: live, on: day)
        XCTAssertEqual(look.customMinute, shown)
        XCTAssertEqual(look.frame(on: day).time(at: live, on: day).minuteOfDay, shown)
        look.customMinute = -5
        XCTAssertEqual(look.customMinute, 0)
        look.customMinute = 99_999
        XCTAssertEqual(look.customMinute, Int(GameTime.minutesPerDay) - 1)
    }

    func testADayWithoutTheLightChosenGivesTheGamesBack() {
        let summer = Map3DSunPath.day(at: live, place: arctic)
        XCTAssertFalse(PhotoModeLook.Light.preset(.dusk).isAvailable(on: summer))
        XCTAssertFalse(PhotoModeLook.Light.blueHour.isAvailable(on: summer))
        XCTAssertFalse(PhotoModeLook.Light.preset(.night).isAvailable(on: summer))
        XCTAssertTrue(PhotoModeLook.Light.custom.isAvailable(on: summer))
        let taipei = Map3DSunPath.day(at: live, place: .taipei)
        for light in [PhotoModeLook.Light.preset(.night), .blueHour, .preset(.dusk)] {
            var look = PhotoModeLook(entering: Map3DCamera())
            look.choose(light, at: live, on: taipei)
            look.keepAvailable(on: taipei)
            XCTAssertEqual(look.light, light)
            look.keepAvailable(on: summer)
            XCTAssertEqual(look.light, .live)
            XCTAssertEqual(look.composition.lighting, .followWorld)
        }
        var look = PhotoModeLook(entering: Map3DCamera())
        _ = look.choose(.standard, for: Map3DCamera()) { _, _ in 0 }
        look.choose(.preset(.noon), at: live, on: summer)
        look.keepAvailable(on: summer)
        XCTAssertEqual(look.light, .preset(.noon))
        XCTAssertEqual(look.lens, .standard, "a day's light leaves the lens alone")
    }

    // MARK: - Values and words

    func testValuesAreSendableAndHashable() {
        func sendable<T: Sendable & Hashable>(_ value: T) -> T { value }
        let look = PhotoModeLook(entering: Map3DCamera())
        XCTAssertEqual(sendable(look), PhotoModeLook(entering: Map3DCamera()))
        XCTAssertEqual(Set(PhotoModeLook.Light.menu).count, PhotoModeLook.Light.menu.count)
    }

    func testEveryLightIsNamedInAllThreeLanguages() {
        for light in PhotoModeLook.Light.menu {
            let english = light.title(in: .english)
            let chinese = light.title(in: .traditionalChinese)
            let japanese = light.title(in: .japanese)
            XCTAssertFalse(english.isEmpty)
            XCTAssertNotEqual(chinese, english, "no Chinese for \(english)")
            XCTAssertNotEqual(japanese, english, "no Japanese for \(english)")
            if case .preset(let preset) = light {
                XCTAssertEqual(english, preset.title(in: .english), "decision 1414's own words")
                XCTAssertEqual(light.hint(in: .japanese), preset.hint(in: .japanese))
            }
        }
    }

    func testIsometricInkChoiceRotationAndRestore() throws {
        let place = Map3DSunPlace.taipei
        let day = Map3DSunPath.day(at: live, place: place)
        for entry in entries() {
            var look = PhotoModeLook(entering: entry)
            let preChosen = look.choose(.wide, for: entry, ground: ground)
            let isoCam = look.choose(style: .isometricInk, for: preChosen, ground: ground)
            XCTAssertEqual(look.style, .isometricInk)
            XCTAssertTrue(look.isChanged)
            XCTAssertEqual(isoCam.lens ?? 0, Map3DIsometricInkConfig.standard.verticalFieldOfViewRadians, accuracy: 1e-5)
            XCTAssertEqual(isoCam.target, preChosen.target)
            XCTAssertEqual(look.frame(on: day).style, .isometricInk)

            let step0 = look.isometricStep
            let rotated = try XCTUnwrap(look.rotateIsometric(by: 1, for: isoCam, ground: ground))
            XCTAssertEqual(look.isometricStep, (step0 + 1) % 8)
            XCTAssertEqual(rotated.distance, isoCam.distance, accuracy: 1e-3, "rotation keeps distance stable")
            XCTAssertEqual(rotated.heading, Float(look.isometricStep) * 45 * .pi / 180, accuracy: 1e-5)

            // Frame borrows style and restores it cleanly
            var drawn = rotated
            var light = Map3DLighting(minute: 720)
            var style = Map3DPhotoRenderStyle.standard
            var ink = Map3DIsometricInkConfig.standard
            let config = look.frame(on: day)
            var frame = PhotoModeLight.Frame()
            frame.apply(config.style, inkConfig: config.inkConfig, to: &style, inkConfig: &ink)
            XCTAssertEqual(style, .isometricInk)
            frame.restore(camera: &drawn, lighting: &light, style: &style, inkConfig: &ink)
            XCTAssertEqual(style, .standard)

            // Returning to standard restores active lens preset framing
            let backToWide = look.choose(style: .standard, for: rotated, ground: ground)
            XCTAssertEqual(look.style, .standard)
            XCTAssertEqual(backToWide.lens, PhotoLensPreset.wide.verticalFieldOfView)
            XCTAssertEqual(look.frame(on: day).style, .standard)

            // Cancel resets style as well as camera & light
            _ = look.choose(style: .isometricInk, for: backToWide, ground: ground)
            let reset = try XCTUnwrap(look.reset(rotated))
            XCTAssertEqual(look.style, .standard)
            XCTAssertEqual(reset.lens, entry.lens)
            XCTAssertEqual(reset.pitch, entry.pitch)
            XCTAssertFalse(look.isChanged)

            // Leaving resets style and restores entry camera
            _ = look.choose(style: .isometricInk, for: entry, ground: ground)
            let left = look.leaving(rotated)
            XCTAssertEqual(look.style, .standard)
            XCTAssertEqual(left.lens, entry.lens)
            XCTAssertEqual(left.pitch, entry.pitch)
        }
    }
}
