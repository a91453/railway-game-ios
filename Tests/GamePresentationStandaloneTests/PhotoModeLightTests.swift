import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1310. A photo borrows the map's date and camera for one frame.
final class PhotoModeLightTests: XCTestCase {
    private let live = GameTime(seconds: 171 * GameTime.secondsPerDay + 37) // 21 June

    func testLiveKeepsEachGameSecondAndTheCurrentLens() {
        let config = PhotoModeLight()
        XCTAssertNil(config.lens)
        let day = Map3DSunPath.day(at: live, place: .taipei)
        for now in [live, GameTime(seconds: live.seconds + 1)] {
            XCTAssertEqual(config.time(at: now, on: day), now)
            XCTAssertNil(config.lighting(at: now, place: .taipei, on: day))
        }
    }

    func testPresetsUseTheMapsSolarEventsAndRenderOnTheGameDate() throws {
        let hongKong = Map3DSunPlace(latitude: 22.302, longitude: 114.174, standardOffset: 480)
        for place in [Map3DSunPlace.taipei, hongKong] {
            let day = Map3DSunPath.day(172, at: place)
            XCTAssertEqual(Map3DSunPath.day(at: live, place: place), day)
            let sunrise = Int(try XCTUnwrap(day.sunrise).rounded())
            let sunset = Int(try XCTUnwrap(day.sunset).rounded())
            let events: [(PhotoModeLight.Preset, Int)] = [
                (.dawn, sunrise + 20), (.solarNoon, Int(day.noon.rounded())),
                (.goldenHour, sunset - 25), (.blueHour, sunset + 55),
            ]
            for (preset, minute) in events {
                let config = PhotoModeLight(preset: preset)
                let expected = GameTime(minutes: 171 * GameTime.minutesPerDay + Int64(minute))
                XCTAssertTrue(preset.isAvailable(on: day))
                XCTAssertEqual(config.time(at: live, on: day), expected)
                XCTAssertEqual(config.lighting(at: live, place: place, on: day), Map3DLighting(at: expected, place: place))
            }
        }
    }

    func testSunsetOffsetsAndCustomMinutesWrapWithinTheSameDate() {
        let early = Map3DSunPath.Day(sunrise: nil, noon: 720, sunset: 10, highest: 15, lowest: -1)
        let late = Map3DSunPath.Day(sunrise: 240, noon: 720, sunset: 1_430, highest: 15, lowest: -1)
        XCTAssertEqual(PhotoModeLight(preset: .dawn).time(at: live, on: early).minuteOfDay, 420)
        let midnight = 171 * GameTime.minutesPerDay
        XCTAssertEqual(PhotoModeLight(preset: .goldenHour).time(at: live, on: early), GameTime(minutes: midnight + 1_425))
        XCTAssertEqual(PhotoModeLight(preset: .blueHour).time(at: live, on: late), GameTime(minutes: midnight + 45))
        for (input, minute) in [(-1, 1_439), (0, 0), (1_439, 1_439), (1_440, 0), (2_887, 7)] {
            let time = PhotoModeLight(preset: .custom, customMinute: input).time(at: live, on: late)
            XCTAssertEqual(time.date, live.date)
            XCTAssertEqual(time.minuteOfDay, minute)
        }
    }

    func testPolarDayAndNightDisableOnlyTheTwoSunsetPresets() {
        let place = Map3DSunPlace(latitude: 69.908, longitude: 27.027, standardOffset: 120, summerOffset: 180)
        for now in [live, GameTime(seconds: 354 * GameTime.secondsPerDay + 41)] {
            let day = Map3DSunPath.day(at: now, place: place)
            XCTAssertNil(day.sunrise)
            XCTAssertNil(day.sunset)
            let enabled = PhotoModeLight.Preset.allCases.filter { $0.isAvailable(on: day) }
            XCTAssertEqual(Set(enabled), [.live, .dawn, .solarNoon, .custom])
            XCTAssertEqual(PhotoModeLight(preset: .dawn).time(at: now, on: day).minuteOfDay, 7 * 60)
            for preset in [PhotoModeLight.Preset.goldenHour, .blueHour] {
                let stale = PhotoModeLight(preset: preset)
                XCTAssertEqual(stale.time(at: now, on: day), now)
                XCTAssertNil(stale.lighting(at: now, place: place, on: day))
            }
            let custom = PhotoModeLight(preset: .custom, customMinute: 1_307)
            XCTAssertEqual(custom.time(at: now, on: day).minuteOfDay, 1_307)
            XCTAssertNotNil(custom.lighting(at: now, place: place, on: day))
        }
    }

    func testFullFrameVerticalAnglesAndProjectionAreDistinctFromNative() {
        let cases: [(PhotoModeLight.Lens, Float)] = [
            (.native, 35), (.mm24, 53.13010), (.mm35, 37.84929), (.mm50, 26.99147), (.mm85, 16.07142),
        ]
        var camera = Map3DCamera(viewport: (844, 390))
        var frame = PhotoModeLight.Frame()
        for (lens, degrees) in cases {
            frame.apply(lens, to: &camera)
            XCTAssertEqual(camera.fieldOfViewTall * 180 / .pi, degrees, accuracy: 0.0001)
            if lens != .native {
                XCTAssertEqual(camera.projection[1, 1], Float(lens.rawValue) / 12, accuracy: 0.00001)
            }
        }
        XCTAssertEqual(Map3DCamera.fieldOfView(for: .native), Map3DCamera.fieldOfView)
    }

    func testLeavingOrCancellingRestoresTheExactLensAndCurrentLight() {
        var camera = Map3DCamera()
        for lens: Float? in [nil, Map3DCamera.fieldOfView, Map3DFollow.cabLens, 0.734567] {
            camera.lens = lens
            var light = Map3DLighting(at: live, place: .taipei)
            light.weather = .rain
            let original = light
            var frame = PhotoModeLight.Frame()
            frame.apply(Map3DLighting(minute: 720), to: &light)
            XCTAssertEqual(light.weather, .rain)
            XCTAssertNotEqual(light, original)
            frame.apply(.mm85, to: &camera)
            frame.apply(.native, to: &camera)
            frame.restore(camera: &camera, lighting: &light)
            XCTAssertEqual(camera.lens, lens)
            XCTAssertEqual(light, original)
        }
    }

    func testNewerClockAndFollowUpdatesSurviveTheEndOfTheFrame() {
        let next = Map3DLighting(at: GameTime(seconds: live.seconds + 1), place: .taipei)
        for lensOnly in [true, false] {
            var frame = PhotoModeLight.Frame()
            var light = Map3DLighting(at: live, place: .taipei)
            var camera = Map3DCamera()
            if !lensOnly { frame.apply(Map3DLighting(minute: 720), to: &light) }
            frame.apply(.mm50, to: &camera)
            light = next
            camera.lens = Map3DFollow.cabLens
            frame.restore(camera: &camera, lighting: &light)
            XCTAssertEqual(light, next)
            XCTAssertEqual(camera.lens, Map3DFollow.cabLens)
        }
    }

    func testExitFlightKeepsTheEntryLensEvenWhenAStationClearedIt() throws {
        var entry = Map3DCamera()
        entry.lens = 0.734567
        let spot = PhotoSpots.camera(stationAt: .zero, along: Map3DPoint(1, 0, 0), length: 150, from: entry)
        XCTAssertNil(spot.lens)
        let goal = try XCTUnwrap(spot.leavingPhotoMode(restoring: entry.lens))
        let arrived = Map3DFlight(from: spot, began: 0, rule: .cameraFlight).camera(toward: goal, at: 10)
        XCTAssertNil(arrived.pitch)
        XCTAssertEqual(arrived.lens, entry.lens)
        XCTAssertEqual(arrived.target, spot.target)
        XCTAssertNil(arrived.leavingPhotoMode(restoring: entry.lens))
    }

    func testCancellationBeforeProjectionDoesNotUndoATrainFollowStep() {
        let light = Map3DLighting(at: live, place: .taipei)
        var frame = PhotoModeLight.Frame()
        let follow = Map3DFollow(train: TrainID(rawValue: 1), view: .cab)
        let pose = Map3DFollow.Pose(forward: Map3DPoint(1, 0, 0), nose: .zero, rail: .zero)
        let followed = follow.camera(following: pose, from: Map3DCamera(), elapsed: 1 / 60)
        var camera = followed
        var preview = light
        frame.apply(Map3DLighting(minute: 720), to: &preview)
        frame.restore(camera: &camera, lighting: &preview)
        XCTAssertEqual(camera, followed)
        XCTAssertEqual(preview, light)
    }

    @MainActor
    func testPreviewLeavesARunningDemoAndItsSoundCuesAlone() async throws {
        var world = DemoWorld.make(in: .english)
        try world.advance(ticks: 30)
        world.setSpeed(.x10)
        let session = GameSession(world: world)
        let before = session.map3DWorld
        XCTAssertFalse(before.clock.isPaused)
        XCTAssertTrue(before.trains.contains { $0.position != nil })
        let revision = session.commandRevision
        session.playSound = { _ in XCTFail("A preview must be silent") }
        let place = Map3DSunPlace(world: before)
        let now = before.clock.now
        let day = Map3DSunPath.day(at: now, place: place)
        let config = PhotoModeLight(preset: .blueHour, lens: .mm50)
        let frameLight = Map3DLighting(at: now, place: place)
        var frame = PhotoModeLight.Frame()
        var light = frameLight
        frame.apply(try XCTUnwrap(config.lighting(at: now, place: place, on: day)), to: &light)
        var camera = Map3DCamera()
        frame.apply(try XCTUnwrap(config.lens), to: &camera)
        XCTAssertNotEqual(light, frameLight)
        frame.restore(camera: &camera, lighting: &light)
        XCTAssertEqual(light, frameLight)
        XCTAssertEqual(session.map3DWorld, before, "including clock, trains, economy and weather")
        XCTAssertEqual(session.commandRevision, revision)
        XCTAssertNil(camera.lens)
        session.playSound = nil
        session.advance(ticks: 1)
        var control = before
        try control.advance(ticks: 1)
        XCTAssertEqual(session.map3DWorld, control)
        XCTAssertEqual(session.map3DWorld.clock.now.seconds, now.seconds + 1)
    }
}
