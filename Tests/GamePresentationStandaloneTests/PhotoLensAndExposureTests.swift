import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2315: the photo mode's 14 to 200 mm lenses and its ±2 EV
/// exposure compensation.
final class PhotoLensAndExposureTests: XCTestCase {
    private let live = GameTime(seconds: 171 * GameTime.secondsPerDay + 37) // 21 June
    private let level: (Float, Float) -> Float = { _, _ in 0 }

    // MARK: - Lenses

    func testTheThreeNewLensesAreFullFrameAndTheOldFourAreAsTheyWere() {
        let expected: [(PhotoLensPreset, Int, Float)] = [
            (.ultraWide, 14, 81.20259), (.wide, 24, 53.13010), (.street, 35, 37.84929), (.standard, 50, 26.99147),
            (.telephoto, 85, 16.07142), (.mediumTelephoto, 135, 10.15922), (.superTelephoto, 200, 6.86726),
        ]
        XCTAssertEqual(PhotoLensPreset.allCases, expected.map(\.0), "the menu, the widest first")
        XCTAssertEqual(PhotoModeLight.Lens.allCases.map(\.rawValue), [0] + expected.map(\.1))
        for (preset, focal, degrees) in expected {
            XCTAssertEqual(preset.focalLength, focal)
            XCTAssertEqual(preset.lens.rawValue, focal)
            XCTAssertEqual(preset.verticalFieldOfView * 180 / .pi, degrees, accuracy: 0.0001)
            XCTAssertEqual(preset.framingDistanceScale, tanf(Map3DCamera.fieldOfView / 2) * Float(focal) / 12, accuracy: 0.0001)
        }
        XCTAssertEqual(PhotoLensPreset.ultraWide.framingDistanceScale, 0.3678, accuracy: 0.001)
        XCTAssertEqual(PhotoLensPreset.superTelephoto.framingDistanceScale, 5.2550, accuracy: 0.001)
    }

    /// From the map's nearest view to its farthest, at every tilt a spot
    /// uses: the planes in order, the target and the nearest ground in the
    /// picture past the near one, the eye over the ground.
    func testNoLensPutsTheGroundOrTheSubjectBehindTheNearPlane() {
        for distance: Float in [Map3DCamera.nearest, 150, 300, 800, 3_000, Map3DCamera.farthest] {
            for tilt in PhotoSpots.skylineTilts + [PhotoSpots.stationTilt, 0] {
                for viewport: (width: Float, height: Float) in [(844, 390), (390, 844)] {
                    var spot = Map3DCamera(target: Map3DPoint(40, 0, -90), distance: distance, heading: 0.4, viewport: viewport)
                    spot.pitch = tilt
                    for preset in PhotoLensPreset.allCases {
                        let camera = preset.camera(framing: spot, ground: level), name = "\(preset) \(distance) \(tilt)"
                        XCTAssertTrue((Map3DCamera.nearest...Map3DCamera.farthest).contains(camera.distance), name)
                        XCTAssertGreaterThanOrEqual(camera.eye.y, preset.framingClearance, name)
                        let (near, far) = camera.depthRange
                        XCTAssertGreaterThanOrEqual(near, 1, name)
                        XCTAssertGreaterThan(camera.distance, near, name)
                        XCTAssertLessThan(camera.distance, far, name)
                        XCTAssertTrue(camera.viewProjection.columns.allSatisfy(\.isFinite), name)
                        // The picture's lower edge on level ground, its depth along the view.
                        let down = Float.pi / 2 - camera.tilt + camera.fieldOfViewTall / 2
                        let slant = camera.eye.y / sinf(min(down, .pi / 2))
                        XCTAssertGreaterThan(slant * cosf(camera.fieldOfViewTall / 2), near, name)
                    }
                }
            }
        }
    }

    /// Its own clearance, 70 m, is more than the nearest eye has: every
    /// close view would look straight down.
    func testTheUltraWideLensKeepsACloseViewLeaning() throws {
        XCTAssertGreaterThan(PhotoLensPreset.ultraWide.eyeClearance, Map3DCamera.nearest)
        for preset in PhotoLensPreset.allCases where preset != .ultraWide {
            XCTAssertEqual(preset.framingClearance, preset.eyeClearance, "\(preset) as before")
        }
        var spot = Map3DCamera(distance: 120, viewport: (844, 390))
        spot.pitch = PhotoSpots.stationTilt
        let close = PhotoLensPreset.ultraWide.camera(framing: spot, ground: level)
        XCTAssertEqual(close.distance, Map3DCamera.nearest)
        XCTAssertEqual(try XCTUnwrap(close.pitch), try XCTUnwrap(PhotoLensPreset.wide.camera(framing: close, ground: level).pitch), accuracy: 0.0001)
        XCTAssertGreaterThan(try XCTUnwrap(close.pitch) * 180 / .pi, 40)
    }

    // MARK: - The dial

    func testTheDialHasThirteenStopsAThirdApart() {
        XCTAssertEqual(PhotoExposureBias.all.map(\.steps), Array(-6...6))
        XCTAssertEqual(PhotoExposureBias.all.map(\.text), [
            "-2.0 EV", "-1.7 EV", "-1.3 EV", "-1.0 EV", "-0.7 EV", "-0.3 EV", "0 EV",
            "+0.3 EV", "+0.7 EV", "+1.0 EV", "+1.3 EV", "+1.7 EV", "+2.0 EV",
        ])
        let gains: [Float] = [0.25, 0.31498, 0.39685, 0.5, 0.62996, 0.79370, 1, 1.25992, 1.58740, 2, 2.51984, 3.17480, 4]
        for (bias, gain) in zip(PhotoExposureBias.all, gains) {
            XCTAssertEqual(bias.ev, Float(bias.steps) / 3)
            XCTAssertEqual(bias.gain, gain, accuracy: 0.0001)
        }
    }

    func testTheDialStopsAtItsEnds() {
        XCTAssertEqual(PhotoExposureBias(steps: 99).steps, 6)
        XCTAssertEqual(PhotoExposureBias(steps: .min).steps, -6)
        XCTAssertEqual(PhotoExposureBias.zero.adjusted(by: 1).text, "+0.3 EV")
        XCTAssertEqual(PhotoExposureBias(steps: 6).adjusted(by: 1).steps, 6)
        XCTAssertEqual(PhotoExposureBias(steps: -6).adjusted(by: .min).steps, -6)
        XCTAssertEqual(PhotoExposureBias(steps: -6).adjusted(by: .max).steps, 6)
    }

    // MARK: - The light

    private func lights() -> [Map3DLighting] {
        var lights = (0..<48).map { Map3DLighting(minute: Double($0) * 30) }
        lights += (0..<24).map { Map3DLighting(at: GameTime(minutes: live.minute + Int64($0) * 60), place: .taipei) }
        return lights
    }

    func testZeroLeavesEveryHourExactlyAsItIs() {
        for light in lights() { XCTAssertEqual(PhotoExposureBias.zero.exposed(light), light) }
    }

    func testEachStopIsBrighterThanTheLastWithinTheCeilingAndTheHueKept() {
        for light in lights() {
            var last: Map3DLighting?
            for bias in PhotoExposureBias.all {
                let photo = bias.exposed(light), gain = bias.appliedGain(on: light), name = "\(light.hour) \(bias.text)"
                // The sun, the sky's and the ground's light all by the one gain.
                XCTAssertEqual(photo.sunLight.x, light.sunLight.x * gain, accuracy: 0.001, name)
                XCTAssertEqual(photo.skyLight.sum(), light.skyLight.sum() * gain, accuracy: 0.03, name)
                XCTAssertEqual(photo.groundLight.sum(), light.groundLight.sum() * gain, accuracy: 0.03, name)
                XCTAssertLessThanOrEqual(photo.sunStrength * 0.16 + light.ambient * gain * 0.5, PhotoExposureBias.ceiling, name)
                for channel in [photo.sunLight, photo.skyLight, photo.groundLight, photo.background] {
                    XCTAssertGreaterThanOrEqual(channel.min(), 0, name)
                    XCTAssertTrue(channel.max().isFinite, name)
                }
                XCTAssertLessThanOrEqual(photo.background.max(), 1, name)
                // The sky's channels keep their order: blue stays blue.
                if bias.steps > 0 {
                    let was = light.background, now = photo.background
                    XCTAssertEqual(now.x * was.z, now.z * was.x, accuracy: 0.02, name)
                }
                if bias.steps <= 0 { XCTAssertEqual(gain, bias.gain, name) }
                // Only how bright it is.
                XCTAssertEqual(photo.sunDirection, light.sunDirection)
                XCTAssertEqual(photo.hour, light.hour)
                XCTAssertEqual(photo.night, light.night)
                XCTAssertEqual(photo.lights, light.lights)
                XCTAssertEqual(photo.moonLit, light.moonLit)
                XCTAssertEqual(photo.moonSunward, light.moonSunward)
                XCTAssertEqual(photo.aurora, light.aurora)
                if let last {
                    XCTAssertGreaterThan(photo.sunStrength, last.sunStrength, name)
                    XCTAssertGreaterThan(photo.skyLight.sum(), last.skyLight.sum(), name)
                    XCTAssertGreaterThanOrEqual(photo.background.sum(), last.background.sum(), name)
                }
                last = photo
            }
        }
    }

    func testTheNightTakesTheWholeStopAndNoonIsHeldBack() {
        let night = Map3DLighting(minute: 0), noon = Map3DLighting(minute: 720)
        let one = PhotoExposureBias(steps: 3), two = PhotoExposureBias(steps: 6)
        XCTAssertEqual(one.appliedGain(on: night), 2)
        XCTAssertLessThan(two.appliedGain(on: noon), 2.5)
        XCTAssertGreaterThan(two.appliedGain(on: noon), one.appliedGain(on: noon))
    }

    // MARK: - Borrowed for a frame

    func testTheFrameGivesTheLiveLightBack() {
        var original = Map3DLighting(at: live, place: .taipei)
        original.weather = .rain
        for preview in [nil, Map3DLighting(minute: 17 * 60)] {
            for bias in PhotoExposureBias.all {
                var light = original, camera = Map3DCamera(), frame = PhotoModeLight.Frame()
                frame.apply(preview, exposure: bias, to: &light)
                XCTAssertEqual(light.weather, .rain)
                if preview == nil, bias == .zero { XCTAssertEqual(light, original) } else { XCTAssertNotEqual(light, original) }
                frame.restore(camera: &camera, lighting: &light)
                XCTAssertEqual(light, original, bias.text)

                // A tick that lands before the frame ends is kept.
                let next = Map3DLighting(at: GameTime(seconds: live.seconds + 60), place: .taipei)
                frame.apply(preview, exposure: bias, to: &light)
                light = next
                frame.restore(camera: &camera, lighting: &light)
                XCTAssertEqual(light, next)
            }
        }
        // A thousand frames do not add up.
        var light = original, camera = Map3DCamera()
        for _ in 0..<1_000 {
            var frame = PhotoModeLight.Frame()
            frame.apply(nil, exposure: PhotoExposureBias(steps: 6), to: &light)
            frame.restore(camera: &camera, lighting: &light)
        }
        XCTAssertEqual(light, original)
    }

    func testResetLeavingAndLeavingInPlaceAllGoBackToZero() {
        let day = Map3DSunPath.day(at: live, place: .taipei), entry = Map3DCamera()
        XCTAssertEqual(PhotoModeLight().exposure, .zero)
        for way in 0..<3 {
            var look = PhotoModeLook(entering: entry)
            look.exposure = PhotoExposureBias(steps: 2)
            XCTAssertTrue(look.isChanged, "so Reset is offered")
            XCTAssertEqual(look.frame(on: day).exposure.text, "+0.7 EV")
            look.choose(.preset(.dusk), at: live, on: day)
            XCTAssertEqual(look.frame(on: day).exposure.steps, 2, "another light keeps the dial")
            switch way {
            case 0: XCTAssertNil(look.reset(entry), "the camera stays where it is")
            case 1: XCTAssertEqual(look.leaving(entry), entry)
            default: XCTAssertEqual(look.leavingInPlace(entry), entry)
            }
            XCTAssertEqual(look.exposure, .zero)
            XCTAssertFalse(look.isChanged)
            XCTAssertEqual(look.frame(on: day), PhotoModeLight())
        }
    }

    // MARK: - The app

    /// The app's target does not build on Linux, so its view is read as text.
    func testTheAppDrawsWithTheDialAndOffersIt() throws {
        let file = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DPhotoMode.swift")
        let text = try String(contentsOf: file, encoding: .utf8)
        XCTAssertTrue(text.contains("preview?.exposure = light.exposure"))
        XCTAssertTrue(text.contains("frame?.apply(lighting, exposure: exposure, to: &view.lighting)"))
        XCTAssertTrue(text.contains("ForEach(PhotoLensPreset.allCases, id: \\.self)"), "all seven lenses in the menu")
        XCTAssertTrue(text.contains("Button { state.choose(.zero) }"), "one tap back to 0 EV")
        for identifier in ["exposureDown", "exposure", "exposureUp"] {
            XCTAssertTrue(text.contains("\"map3D.photoMode.\(identifier)\""), identifier)
        }
        for (english, chinese) in [("Exposure Compensation", "曝光補償"), ("Decrease Exposure", "降低曝光"),
                                   ("Increase Exposure", "提高曝光"), ("Sets the exposure back to 0 EV.", "把曝光調回 0 EV。")] {
            XCTAssertTrue(text.contains("language.text(\"\(english)\", \"\(chinese)\")"), english)
            XCTAssertNotEqual(DisplayLanguage.japanese.text(english, chinese), english, "no Japanese for \(english)")
        }
    }
}
