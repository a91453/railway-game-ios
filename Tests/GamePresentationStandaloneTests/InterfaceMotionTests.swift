import GamePresentation
import XCTest

/// Decision 253: one set of motion rules for the interface, and one answer
/// for Reduce Motion.
final class InterfaceMotionTests: XCTestCase {
    /// What comes in takes 30–50% longer than what goes (LottieFiles'
    /// "Enter > Exit"), decelerating in and accelerating out.
    func testACardComesInSlowerThanItGoes() {
        let ratio = MotionRule.cardIn.seconds / MotionRule.cardOut.seconds
        XCTAssertGreaterThanOrEqual(ratio, 1.3)
        XCTAssertLessThanOrEqual(ratio, 1.5)
        XCTAssertEqual(MotionRule.cardIn.curve, .decelerate)
        XCTAssertEqual(MotionRule.cardOut.curve, .accelerate)
    }

    /// The durations of the skill's table: a press under 180 ms, a small
    /// pop and a change 150–350 ms, a card 200–350 ms, a refusal's shake
    /// 300–400 ms; only the built ring (under 1.2 s) and the floating income
    /// (read as it goes) are longer.
    func testTheDurationsAreTheTables() {
        XCTAssertLessThanOrEqual(MotionRule.press.seconds, 0.18)
        for rule in [MotionRule.pop, .confirm, .change] {
            XCTAssertTrue((0.15...0.35).contains(rule.seconds), "\(rule)")
        }
        for rule in [MotionRule.cardIn, .cardOut] {
            XCTAssertTrue((0.2...0.35).contains(rule.seconds), "\(rule)")
        }
        XCTAssertTrue((0.3...0.4).contains(MotionRule.refuse.seconds))
        XCTAssertTrue((0.6...1.2).contains(MotionRule.builtRing.seconds))
        // Decision 2569: long enough to read an amount, and still fading
        // where it stands with Reduce Motion.
        XCTAssertEqual(MotionRule.incomeFloat.seconds, 1.6)
        XCTAssertEqual(MotionRule.incomeFloat.reduced?.seconds, 0.8)
        // The 3D map turning back to north: a camera move, like a card.
        XCTAssertTrue((0.2...0.35).contains(MotionRule.turnNorth.seconds))
        XCTAssertEqual(MotionRule.turnNorth.curve, .decelerate)
        XCTAssertNil(MotionRule.turnNorth.reduced, "with Reduce Motion the map faces north at once")
        // Decision 333: the camera flying to a train, the reference's 1.2 s,
        // smooth at both ends; with Reduce Motion it is there at once.
        XCTAssertEqual(MotionRule.cameraFlight.seconds, 1.2)
        XCTAssertEqual(MotionRule.cameraFlight.curve, .standard)
        XCTAssertNil(MotionRule.cameraFlight.reduced, "with Reduce Motion the camera is there at once")
        // Decision 414: the idle mode's veil, the site's 0.7 s each way;
        // only a fade, so with Reduce Motion it fades in half the time.
        XCTAssertEqual(MotionRule.ambientCut.seconds, 0.7)
        XCTAssertFalse(MotionRule.ambientCut.moves)
        XCTAssertEqual(MotionRule.ambientCut.reduced?.seconds, 0.35)
    }

    /// A small thing pops with a little overshoot; a card, a panel and a
    /// refusal none.
    func testOnlySmallThingsOvershoot() {
        for rule in [MotionRule.pop, .confirm] {
            guard case .spring(let bounce) = rule.curve else { return XCTFail("\(rule) springs") }
            XCTAssertTrue((0.05...0.25).contains(bounce), "\(rule): a little")
        }
        for rule in [MotionRule.cardIn, .cardOut, .refuse, .change, .press, .turnNorth, .cameraFlight] {
            if case .spring = rule.curve { XCTFail("\(rule) does not spring") }
        }
    }

    /// Reduce Motion: nothing slides, scales, springs or shakes; a fade
    /// stays, in half the time or less; what only moved happens at once.
    func testReduceMotionKeepsOnlyTheFades() {
        for rule in MotionRule.all {
            XCTAssertEqual(rule.running(reduceMotion: false), rule)
            guard let reduced = rule.running(reduceMotion: true) else {
                XCTAssertFalse(rule.fades, "\(rule): a fade stays")
                continue
            }
            XCTAssertTrue(rule.fades, "\(rule)")
            XCTAssertFalse(reduced.moves, "\(rule): nothing moves")
            XCTAssertTrue(reduced.fades)
            XCTAssertLessThanOrEqual(reduced.seconds, rule.seconds / 2, "\(rule): half the time or less")
            if case .spring = reduced.curve { XCTFail("\(rule): no spring") }
        }
        XCTAssertNil(MotionRule.refuse.reduced, "the shake does not run")
        XCTAssertNil(MotionRule.confirm.reduced, "the bump does not run")
    }

    /// Decision 2569: every animation in these views asks ``MotionRule``
    /// with Reduce Motion, never a duration or spring of its own; a
    /// transition carries its own fade.
    func testTheMapsViewsAnimateByTheRules() throws {
        let views = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Views")
        for name in ["NetworkControls", "MapView", "FeedbackViews"] {
            let source = try String(contentsOf: views.appendingPathComponent(name + ".swift"), encoding: .utf8)
            var checked = 0
            for (index, line) in source.components(separatedBy: "\n").enumerated() {
                let code = line.components(separatedBy: "//")[0]
                let animates = code.contains("withAnimation(") || code.contains(".transition(")
                    || (code.contains(".animation(") && !code.contains("TimelineView(.animation("))
                guard animates else { continue }
                checked += 1
                // `running` is the rule as it runs, a line above.
                XCTAssertTrue(code.contains("reduceMotion") || code.contains("withAnimation(running?.animation)"),
                              "\(name).swift:\(index + 1) ignores Reduce Motion: \(code)")
                for own in [".easeIn", ".easeOut", ".linear(", ".spring(", ".snappy", ".bouncy", ".smooth"] {
                    XCTAssertFalse(code.contains(own), "\(name).swift:\(index + 1) has a motion of its own: \(code)")
                }
            }
            XCTAssertGreaterThan(checked, 0, "\(name).swift has animations to check")
        }
    }

    /// The refusal's shake starts and ends where the banner stands, swings
    /// three times each way, each swing smaller, never wider than its
    /// first.
    func testTheRefusalShakeSwingsThreeTimesSmallerEachTime() {
        XCTAssertEqual(RefusalShake.offset(at: 0), 0, accuracy: 1e-9)
        XCTAssertEqual(RefusalShake.offset(at: 1), 0, accuracy: 1e-9)
        let samples = (0...600).map { RefusalShake.offset(at: Double($0) / 600) }
        XCTAssertLessThanOrEqual(samples.map(abs).max() ?? 0, RefusalShake.amplitude)
        // Each half swing, between two crossings: its peak and its side.
        let halves = 2 * RefusalShake.swings, perHalf = 600 / halves
        let peaks = (0..<halves).map { half in samples[(half * perHalf)...((half + 1) * perHalf)].map(abs).max() ?? 0 }
        let sides = (0..<halves).map { half in samples[half * perHalf + perHalf / 2] > 0 }
        XCTAssertEqual(peaks, peaks.sorted(by: >), "each swing smaller: \(peaks)")
        XCTAssertEqual(sides, (0..<halves).map { $0 % 2 == 0 }, "back and forth")
        XCTAssertGreaterThan(peaks.last ?? 0, 0.1, "the last swing still shows")
        XCTAssertEqual(RefusalShake.offset(at: -1), 0, accuracy: 1e-9, "before it starts")
        XCTAssertEqual(RefusalShake.offset(at: 2), 0, accuracy: 1e-9, "after it ends")
    }
}
