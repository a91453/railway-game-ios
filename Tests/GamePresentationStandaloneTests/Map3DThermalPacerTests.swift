import Foundation
import XCTest
@testable import GamePresentation

/// Decision 1893: how the 3D map slows down while nobody touches it, stops
/// while it cannot be seen, and gives way when the frames take too long.
final class Map3DThermalPacerTests: XCTestCase {
    private typealias Conditions = Map3DThermalPacer.Conditions

    private func rate(_ now: Conditions, touched: Bool = false) -> Int {
        var pacer = Map3DThermalPacer()
        if touched { pacer.noteTouch(at: 100) }
        return pacer.pace(now, at: 100.1).framesPerSecond
    }

    // MARK: - The rate

    func testARestingCameraDrawsThirtyAndAMovingOneSixty() {
        XCTAssertEqual(rate(Conditions(isCameraStill: true)), 30)
        XCTAssertEqual(rate(Conditions(isCameraStill: false)), 60)
        XCTAssertEqual(rate(Conditions(isCameraStill: true, isFollowing: true)), 60, "following a train")
        XCTAssertEqual(rate(Conditions(isCameraStill: true, isDriving: true)), 60, "driving by hand")
        XCTAssertEqual(rate(Conditions(isCameraStill: true, isFlying: true)), 60, "on its way to another view")
        XCTAssertEqual(rate(Conditions(isCameraStill: true, isGamePaused: true)), Map3DFramePacing.pausedIdleFPS, "paused, as before")
        XCTAssertEqual(rate(Conditions(isCovered: true)), Map3DFramePacing.sheetCoveredFPS, "under a sheet, as before")
    }

    /// The camera's tracker and the pacer together: 60 until a second and a
    /// half after the last movement, 60 again at once on a touch.
    func testTheMapSlowsAfterASecondAndAHalfAndWakesAtOnce() {
        var pacer = Map3DThermalPacer(), tracker = Map3DIdleCameraTracker()
        var camera = Map3DCamera(target: Map3DPoint(0, 0, 0), distance: 300, viewport: (width: 800, height: 600))
        func rate(at time: Double) -> Int {
            let still = tracker.isStill(camera: camera, at: time, idleDelay: Map3DThermalPacer.restSeconds)
            return pacer.pace(Conditions(isCameraStill: still), at: time).framesPerSecond
        }
        XCTAssertEqual(rate(at: 10), 60)
        XCTAssertEqual(rate(at: 11.4), 60, "not yet")
        XCTAssertEqual(rate(at: 11.6), 30)

        pacer.noteTouch(at: 12)
        XCTAssertEqual(rate(at: 12), 60, "at once, though the camera has not moved")
        XCTAssertEqual(rate(at: 13.4), 60)
        XCTAssertEqual(rate(at: 13.6), 30)

        camera.target = Map3DPoint(5, 0, 0)
        XCTAssertEqual(rate(at: 14), 60, "the camera moved by itself")
    }

    func testSavingPowerOrAHotPhoneDrawsFewerUntilTouched() {
        for now in [Conditions(isFollowing: true, powerSaver: true), Conditions(isFollowing: true, heat: .serious), Conditions(powerSaver: true)] {
            XCTAssertEqual(rate(now), 30)
            XCTAssertEqual(rate(now, touched: true), 60)
        }
        XCTAssertEqual(rate(Conditions(heat: .fair)), 60)
        XCTAssertEqual(rate(Conditions(heat: .critical)), 20)
        XCTAssertEqual(rate(Conditions(heat: .critical), touched: true), 30)
        XCTAssertEqual(rate(Conditions(isDriving: true, heat: .critical)), 30)
        XCTAssertEqual(rate(Conditions(isDriving: true, powerSaver: true)), 60, "driving is the player's hand on the map")
    }

    func testNothingIsDrawnWhileHidden() {
        for now in [Conditions(isHidden: true), Conditions(isFollowing: true, isDriving: true, isHidden: true)] {
            var pacer = Map3DThermalPacer()
            pacer.noteTouch(at: 5)
            let pace = pacer.pace(now, at: 5)
            XCTAssertEqual(pace.framesPerSecond, 0)
            XCTAssertTrue(pace.isPaused)
            XCTAssertNil(pace.governorAim)
        }
        XCTAssertFalse(Map3DThermalPacer().pace(Conditions(isCovered: true), at: 0).isPaused)
    }

    /// Nothing ever draws more than the 3D look's own rate.
    func testTheLooksOwnRateIsNeverExceeded() {
        let flags = [false, true]
        for base in [10, 30, 60] {
            for heat in [Map3DQuality.Heat.nominal, .fair, .serious, .critical] {
                for still in flags { for following in flags { for driving in flags { for covered in flags { for saver in flags { for touched in flags {
                    let now = Conditions(base: base, isCameraStill: still, isFollowing: following, isDriving: driving, isCovered: covered,
                                         heat: heat, powerSaver: saver)
                    XCTAssertLessThanOrEqual(rate(now, touched: touched), base)
                    XCTAssertGreaterThan(rate(now, touched: touched), 0)
                } } } } } }
            }
        }
        XCTAssertEqual(rate(Conditions(isCovered: true), touched: true), 60, "a finger on the part a sheet leaves free")
    }

    /// The load governor judges only frames that are not held back on purpose.
    func testTheGovernorIsToldWhatToJudge() {
        func aim(_ now: Conditions) -> Int? { Map3DThermalPacer().pace(now, at: 0).governorAim }
        XCTAssertEqual(aim(Conditions()), 60)
        XCTAssertNil(aim(Conditions(isCameraStill: true)))
        XCTAssertNil(aim(Conditions(isCovered: true)))
        XCTAssertNil(aim(Conditions(isFollowing: true, powerSaver: true)))
        XCTAssertEqual(aim(Conditions(base: 30, isCameraStill: true)), 30, "Battery Saver's own rate, judged as before")
    }

    // MARK: - Frames that take too long

    /// Feeds `count` frames of `work` milliseconds, each on time, and
    /// returns the rate after them.
    private func feed(_ pacer: inout Map3DThermalPacer, _ count: Int, work: Double, _ now: Conditions, at time: Double = 0) -> Int {
        for _ in 0..<count {
            let shown = pacer.pace(now, at: time).framesPerSecond
            pacer.noteFrame(work: work, interval: max(1_000 / Double(max(shown, 1)), work), now, at: time)
        }
        return pacer.pace(now, at: time).framesPerSecond
    }

    func testFourLateFramesStepDownToSixtySixMillisecondsAndFifteenSteadyOnesBackUp() {
        let now = Conditions(isFollowing: true)
        var pacer = Map3DThermalPacer()
        XCTAssertEqual(feed(&pacer, 3, work: 60, now), 60, "three may be a hitch")
        XCTAssertEqual(feed(&pacer, 1, work: 60, now), 30)
        XCTAssertEqual(feed(&pacer, 4, work: 60, now), 20)
        XCTAssertEqual(feed(&pacer, 4, work: 60, now), 15)
        XCTAssertEqual(feed(&pacer, 50, work: 100, now), 15, "no slower")

        XCTAssertEqual(feed(&pacer, 14, work: 12, now), 15)
        XCTAssertEqual(feed(&pacer, 1, work: 12, now), 20)
        XCTAssertEqual(feed(&pacer, 15, work: 12, now), 30)
        XCTAssertEqual(feed(&pacer, 15, work: 12, now), 60)
        XCTAssertNil(pacer.lagRate)
    }

    func testALoneHitchOrAGoodFrameBetweenChangesNothing() {
        let now = Conditions(isFollowing: true)
        var pacer = Map3DThermalPacer()
        for _ in 0..<20 {
            _ = feed(&pacer, 3, work: 50, now)
            _ = feed(&pacer, 1, work: 10, now)
        }
        XCTAssertNil(pacer.lagRate)
    }

    /// Frames that only just take longer than a sixtieth are the load
    /// governor's; the pacer steps to a rate the work fits and stays there.
    func testItSettlesOnTheRateTheWorkFits() {
        let now = Conditions(isFollowing: true)
        var pacer = Map3DThermalPacer()
        XCTAssertEqual(feed(&pacer, 200, work: 25, now), 60)
        XCTAssertEqual(feed(&pacer, 200, work: 40, now), 20)
        XCTAssertEqual(feed(&pacer, 200, work: 55, now), 15)
    }

    /// The game's own work holds the frames up too: the interval tells.
    func testMissedFramesCountThoughTheirWorkIsShort() {
        let now = Conditions(isFollowing: true)
        var pacer = Map3DThermalPacer()
        for _ in 0..<4 { pacer.noteFrame(work: 5, interval: 50, now, at: 0) }
        XCTAssertEqual(pacer.lagRate, 30)
        // On time at the lower rate, the screen's beat a little late.
        for _ in 0..<15 { pacer.noteFrame(work: 5, interval: 34, now, at: 0) }
        XCTAssertNil(pacer.lagRate)
    }

    func testAFingerIsNeverSlowedByLagAndDoesNotCauseIt() {
        let now = Conditions(isFollowing: true)
        var pacer = Map3DThermalPacer()
        pacer.noteTouch(at: 0)
        for _ in 0..<50 { pacer.noteFrame(work: 60, interval: 60, now, at: 0.5) }
        XCTAssertNil(pacer.lagRate)
        _ = feed(&pacer, 4, work: 60, now, at: 10)
        XCTAssertEqual(pacer.pace(now, at: 10).framesPerSecond, 30)
        pacer.noteTouch(at: 11)
        XCTAssertEqual(pacer.pace(now, at: 11).framesPerSecond, 60)
        XCTAssertEqual(pacer.pace(now, at: 13).framesPerSecond, 30, "let go, still held")
    }

    /// While the frames lag the look must still step down: the governor
    /// judges them against the rate they lag behind, but not while they are
    /// steady on their way back up.
    func testTheGovernorStillSeesLaggingFrames() {
        let now = Conditions(isFollowing: true)
        var pacer = Map3DThermalPacer()
        _ = feed(&pacer, 4, work: 60, now)
        XCTAssertEqual(pacer.pace(now, at: 0).governorAim, 60)
        _ = feed(&pacer, 1, work: 10, now)
        XCTAssertNil(pacer.pace(now, at: 0).governorAim)
    }

    /// Work that fits only while slow: each step up that does not last
    /// makes the next one longer in coming.
    func testARateThatDoesNotLastIsTriedLessOften() {
        let now = Conditions(isFollowing: true)
        func stepsUp(frames: Int) -> Int {
            var pacer = Map3DThermalPacer(), steps = 0, last = 60
            for _ in 0..<frames {
                let shown = pacer.pace(now, at: 0).framesPerSecond
                if shown > last { steps += 1 }
                last = shown
                pacer.noteFrame(work: 10, interval: shown == 60 ? 60 : 1_000 / Double(shown), now, at: 0)
            }
            return steps
        }
        XCTAssertGreaterThan(stepsUp(frames: 60), 1)
        XCTAssertLessThan(stepsUp(frames: 2_000), 14, "without waiting longer it would be about a hundred")
    }

    func testTheSameFramesAlwaysGiveTheSamePace() {
        func run() -> [Int] {
            var pacer = Map3DThermalPacer(), rates: [Int] = []
            for frame in 0..<600 {
                let time = Double(frame) / 60
                if frame % 170 == 0 { pacer.noteTouch(at: time) }
                let now = Conditions(isFollowing: frame % 300 < 200, heat: frame > 400 ? .serious : .nominal)
                pacer.noteFrame(work: Double((frame * 37) % 70), interval: Double((frame * 13) % 80), now, at: time)
                rates.append(pacer.pace(now, at: time).framesPerSecond)
            }
            return rates
        }
        XCTAssertEqual(run(), run())
        XCTAssertGreaterThan(Set(run()).count, 2)
    }

    // MARK: - Pixels

    func testTheScaleStepsDownWithTheHeat() {
        func scale(_ native: Double, _ heat: Map3DQuality.Heat, saver: Bool = false, sharpest: Bool = false) -> Double {
            Map3DThermalPacer.effectiveContentScale(nativeScale: native, thermalState: heat, powerSaver: saver, sharpest: sharpest)
        }
        XCTAssertEqual(scale(3, .nominal), 2)
        XCTAssertEqual(scale(3, .fair), 2)
        XCTAssertEqual(scale(3, .serious), 1.5)
        XCTAssertEqual(scale(3, .critical), 1.5)
        XCTAssertEqual(scale(3, .nominal, saver: true), 2)
        XCTAssertEqual(scale(3, .nominal, sharpest: true), 2.25, "High Quality on a cool phone")
        XCTAssertEqual(scale(3, .fair, sharpest: true), 2)
        XCTAssertEqual(scale(3, .nominal, saver: true, sharpest: true), 2)
        XCTAssertEqual(scale(3, .serious, sharpest: true), 1.5)
        XCTAssertEqual(scale(2, .nominal, sharpest: true), 2, "never more than the screen has")
        XCTAssertEqual(scale(1, .critical), 1)
    }

    // MARK: - The sun's shadow map

    /// Toward a sun `degrees` above the horizon.
    private func sun(_ degrees: Double) -> Map3DPoint {
        Map3DPoint(Float(cos(degrees * .pi / 180)), Float(sin(degrees * .pi / 180)), 0)
    }

    private func region(_ sun: Map3DPoint, target: Map3DPoint = .zero, distance: Float = 600, size: Int = 2_048) throws -> Map3DSunShadow.Region {
        try XCTUnwrap(Map3DSunShadow.region(target: target, distance: distance, sun: sun, size: size))
    }

    func testAHighSunsMapIsKeptForTwoDegrees() throws {
        let drawn = try region(sun(60))
        XCTAssertTrue(drawn.isStale(for: try region(sun(61))), "what used to draw it again")
        XCTAssertTrue(Map3DThermalPacer.keepsSunMap(drawn, for: try region(sun(61.9))))
        XCTAssertFalse(Map3DThermalPacer.keepsSunMap(drawn, for: try region(sun(62.1))))
    }

    /// Low down, the long shadows run: no worse than before.
    func testALowSunsMapIsDrawnAgainAsOftenAsBefore() throws {
        XCTAssertEqual(Map3DThermalPacer.sunTurnAllowed(sun: sun(5)), Map3DSunShadow.turn)
        XCTAssertEqual(Map3DThermalPacer.sunTurnAllowed(sun: sun(30)), Map3DThermalPacer.sunTurn / 2, accuracy: 1e-5)
        XCTAssertEqual(Map3DThermalPacer.sunTurnAllowed(sun: sun(80)), Map3DThermalPacer.sunTurn)
        XCTAssertFalse(Map3DThermalPacer.keepsSunMap(try region(sun(10)), for: try region(sun(10.7))))
    }

    func testAnotherSquareOrTheRainsShelterIsNotKept() throws {
        let drawn = try region(sun(60))
        XCTAssertTrue(Map3DThermalPacer.keepsSunMap(drawn, for: try region(sun(60), target: Map3DPoint(5, 0, 5))), "within the square's own step")
        XCTAssertFalse(Map3DThermalPacer.keepsSunMap(drawn, for: try region(sun(60), target: Map3DPoint(900, 0, 0))))
        XCTAssertFalse(Map3DThermalPacer.keepsSunMap(drawn, for: try region(sun(60), distance: 1_600)))
        XCTAssertFalse(Map3DThermalPacer.keepsSunMap(drawn, for: try region(sun(60), size: 1_024)))
        let shelter = try region(Map3DShelter.overhead)
        XCTAssertFalse(Map3DThermalPacer.keepsSunMap(shelter, for: shelter), "left to the shelter's own rule")
        XCTAssertFalse(Map3DThermalPacer.keepsSunMap(try region(sun(89.5)), for: shelter))
    }

    // MARK: - The view

    /// The Metal view is not built on Linux: what it must keep doing.
    func testTheViewTakesThePace() throws {
        let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views/Map3D")
        let view = try String(contentsOf: views.appendingPathComponent("Map3DMetalView.swift"), encoding: .utf8)
        for line in [
            "preferredFramesPerSecond = pace.framesPerSecond",
            "isPaused = pace.isPaused",
            "SettingsCache.shared.bool(forKey: Map3DThermalPacer.powerSaverKey, default: false)",
            "idleDelay: Map3DThermalPacer.restSeconds",
            "if !sunSceneChanged, Map3DThermalPacer.keepsSunMap(drawn, for: wanted) { return (drawn, nil) }",
            "CGFloat(captures.isEmpty ? min(own, most) : own)",
            "framePacingThrottled: governorAim == nil",
            "UIApplication.didEnterBackgroundNotification",
        ] {
            XCTAssertTrue(view.contains(line), line)
        }
        let representable = try String(contentsOf: views.appendingPathComponent("Map3DViewRepresentable.swift"), encoding: .utf8)
        XCTAssertTrue(representable.contains("isDriving: manualDriveSpeedKMH?() != nil"))
    }
}
