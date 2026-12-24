import GamePresentation
import XCTest

final class StationDwellAdvisorTests: XCTestCase {
    func testComparesEachChangeAloneAndTogether() throws {
        let result = try XCTUnwrap(StationDwellAdvisor.compare(
            alighting: 11, boarding: 49, standing: 17, proposedWidthCM: 480, proposedBoarding: .dualSide
        ))
        // At 320 cm the formula gives 51.358 and 48.663 s. Scaling those
        // before rounding gives 43.669 and 41.377 s at 480 cm.
        XCTAssertTrue(result.isAdvisory)
        XCTAssertEqual(result.baselineSeconds, 51)
        XCTAssertEqual(result.widenedSeconds, 44)
        XCTAssertEqual(result.dualSideSeconds, 49)
        XCTAssertEqual(result.proposedSeconds, 41)
        XCTAssertEqual(result.deltaSeconds, -10)
        XCTAssertEqual(result.bottleneck, .boarding)
    }

    func testBothWidthsUseTheSameReference() throws {
        let result = try XCTUnwrap(StationDwellAdvisor.compare(
            alighting: 23, boarding: 37, standing: 17, baselineWidthCM: 250, proposedWidthCM: 435
        ))
        XCTAssertEqual(result.baselineSeconds, 62)
        XCTAssertEqual(result.dualSideSeconds, 57)
        XCTAssertEqual(result.widenedSeconds, 50)
        XCTAssertEqual(result.proposedSeconds, 50)
        XCTAssertEqual(result.deltaSeconds, -12)
    }

    func testOneWayFlowHasNoOpposingPenalty() throws {
        let flows: [(Int64, Int64, StationDwellAdvisor.Bottleneck)] = [
            (36, 0, .alighting), (0, 36, .boarding), (0, 0, .none),
        ]
        for (a, b, bottleneck) in flows {
            let result = try XCTUnwrap(StationDwellAdvisor.compare(
                alighting: a, boarding: b, standing: 20,
                proposedWidthCM: 480, proposedBoarding: .dualSide
            ))
            XCTAssertEqual(result.baselineSeconds, result.dualSideSeconds)
            XCTAssertEqual(result.widenedSeconds, result.proposedSeconds)
            XCTAssertEqual(result.bottleneck, bottleneck)
        }
    }

    func testRoundsAtHalfASecond() {
        // One boarding rider takes the total from 11.498 s to 11.505 s
        // as the number standing at the door rises from 14 to 15.
        for (standing, expected) in [(14, 11), (15, 12)] {
            let result = StationDwellAdvisor.compare(
                alighting: 0, boarding: 1, standing: Int64(standing), proposedWidthCM: 320
            )
            XCTAssertEqual(result?.baselineSeconds, Int64(expected))
        }
    }

    func testDualSideRemovesOnlyTheOpposingFlowTerm() throws {
        let result = try XCTUnwrap(StationDwellAdvisor.compare(
            alighting: 160, boarding: 160, standing: 0, proposedWidthCM: 320, proposedBoarding: .dualSide
        ))
        XCTAssertEqual(result.bottleneck, .opposingFlow)
        XCTAssertEqual(result.baselineSeconds, 253)
        XCTAssertEqual(result.proposedSeconds, 125)
        XCTAssertEqual(result.deltaSeconds, -128)  // −0.005 × 160 × 160
    }

    func testStandingRidersCapAtFortyBeforeArithmetic() throws {
        func compare(_ standing: Int64) throws -> StationDwellAdvisor.Comparison {
            try XCTUnwrap(StationDwellAdvisor.compare(
                alighting: 90, boarding: 90, standing: standing, proposedWidthCM: 640, proposedBoarding: .dualSide
            ))
        }
        let capped = try compare(40)
        XCTAssertEqual(capped.bottleneck, .standing)
        XCTAssertEqual(capped.baselineSeconds, 178)
        XCTAssertLessThan(try compare(39).baselineSeconds, capped.baselineSeconds)
        XCTAssertEqual(try compare(41), capped)
        XCTAssertEqual(try compare(.max), capped)
    }

    func testWiderPlatformNeverSlowerAcrossLookupIntervals() throws {
        for side in [StationDwellAdvisor.Boarding.singleSide, .dualSide] {
            var previous: Int64 = 300
            for width: Int64 in 100...1_024 {
                let result = try XCTUnwrap(StationDwellAdvisor.compare(
                    alighting: 63, boarding: 51, standing: 22, baselineWidthCM: 100,
                    proposedWidthCM: width, proposedBoarding: side
                ))
                XCTAssertLessThanOrEqual(result.proposedSeconds, previous)
                previous = result.proposedSeconds
            }
        }
    }

    func testClampsEachEstimateOnlyAfterWidthScaling() throws {
        let quiet = try XCTUnwrap(StationDwellAdvisor.compare(
            alighting: 1, boarding: 0, standing: 0, proposedWidthCM: 640
        ))
        XCTAssertEqual(quiet.baselineSeconds, 12)
        XCTAssertEqual(quiet.proposedSeconds, 10)

        let busy = try XCTUnwrap(StationDwellAdvisor.compare(
            alighting: 200, boarding: 200, standing: 0, proposedWidthCM: 640
        ))
        XCTAssertEqual(busy.baselineSeconds, 300)
        XCTAssertEqual(busy.proposedSeconds, 261)  // 344.659 × 0.757858
        XCTAssertEqual(busy.deltaSeconds, -39)
    }

    func testRejectsInvalidInputsAndOverflow() {
        func compare(_ a: Int64, _ b: Int64, _ s: Int64, _ from: Int64, _ to: Int64) -> StationDwellAdvisor.Comparison? {
            StationDwellAdvisor.compare(
                alighting: a, boarding: b, standing: s, baselineWidthCM: from, proposedWidthCM: to
            )
        }
        XCTAssertNil(compare(-1, 1, 1, 320, 400))
        XCTAssertNil(compare(1, -1, 1, 320, 400))
        XCTAssertNil(compare(1, 1, -1, 320, 400))
        XCTAssertNil(compare(1, 1, 1, 400, 320))
        for invalid in [Int64.min, -1, 0, .max] {
            XCTAssertNil(compare(1, 1, 1, invalid, 400))
            XCTAssertNil(compare(1, 1, 1, 320, invalid))
        }
        XCTAssertNil(compare(.max, .max, .max, 320, 400))
        XCTAssertNil(compare(1_000_000, 1_000_000, 40, 320, 400))  // Width multiplication overflows.
    }

    func testFixedPointResultsRepeatWithInterpolatedCountsAndWidths() throws {
        func compare() throws -> StationDwellAdvisor.Comparison {
            try XCTUnwrap(StationDwellAdvisor.compare(
                alighting: 129, boarding: 137, standing: 12,
                baselineWidthCM: 321, proposedWidthCM: 531, proposedBoarding: .dualSide
            ))
        }
        let first = try compare()
        XCTAssertEqual(first.baselineSeconds, 221)
        XCTAssertEqual(first.widenedSeconds, 181)
        XCTAssertEqual(first.dualSideSeconds, 133)
        XCTAssertEqual(first.proposedSeconds, 109)
        for _ in 0..<20 { XCTAssertEqual(try compare(), first) }
    }
}
