import GameCore
@testable import GamePresentation
import XCTest

/// Decision 224 (1C): the promotion line and the score train.
final class PromotionLineTests: XCTestCase {
    func testTheTrainStandsAtTheTitleHeldAsFarAsTheScoreHasCome() {
        let rank = CompanyRank(world: DemoWorld.make(in: .english))
        let line = PromotionLine(rank: rank)
        XCTAssertEqual(line.titles, CompanyTitle.allCases)
        XCTAssertEqual(line.titles.count, 15)
        let index = Double(CompanyTitle.allCases.firstIndex(of: rank.title)!)
        XCTAssertGreaterThanOrEqual(line.position, index)
        XCTAssertLessThanOrEqual(line.position, index + 1)
        XCTAssertTrue(line.isReached(0))
        XCTAssertTrue(line.isReached(Int(index)))
        XCTAssertFalse(line.isReached(Int(index) + 2))
    }

    func testMonotonicTitleStandsAtHighestStationWhenScoreDips() {
        let dipped = CompanyRank(figures: CompanyFigures(stations: 5), highestTitle: .chiefDispatcher)
        let line = PromotionLine(rank: dipped)
        let expectedIndex = CompanyTitle.allCases.firstIndex(of: .chiefDispatcher)!
        XCTAssertEqual(line.currentTitleIndex, expectedIndex)
        XCTAssertEqual(line.position, Double(expectedIndex), accuracy: 1e-9)
        XCTAssertTrue(line.isReached(expectedIndex))
        XCTAssertFalse(line.isReached(expectedIndex + 1))
    }

    func testTheProgressBetweenTwoTitles() {
        let title = CompanyTitle.stationClerk
        let next = title.next!
        XCTAssertEqual(StationMasterTitleProgress.progress(score: title.minimumScore, title: title), 0)
        XCTAssertEqual(StationMasterTitleProgress.progress(score: (title.minimumScore + next.minimumScore) / 2, title: title), 0.5, accuracy: 0.02)
        XCTAssertEqual(StationMasterTitleProgress.progress(score: 1_000, title: .tycoon), 1)
    }

    /// Decision 1804: 15 stations on narrow iPhone rows scroll horizontally
    /// with comfortable dot spacing and never overlap or clip the current/next
    /// title labels across standard and enlarged Dynamic Type sizes.
    func testLayoutFitsFifteenStationsWithoutOverlapOrClipping() throws {
        let count = CompanyTitle.allCases.count
        XCTAssertEqual(count, 15)

        for width in [256.0, 311.0, 375.0, 600.0] {
            for titleWidth in [80.0, 120.0, 160.0] {
                let layout = PromotionLine.Layout(
                    stationCount: count,
                    availableWidth: width,
                    preferredTitleWidth: titleWidth
                )
                XCTAssertEqual(layout.scrollsHorizontally, width < 504.0, "width \(width)")
                // Adjacent dots stay at least minimumStationSpacing apart.
                for i in 0..<(count - 1) {
                    let step = layout.stationX(at: Double(i + 1)) - layout.stationX(at: Double(i))
                    XCTAssertGreaterThanOrEqual(step, PromotionLine.Layout.minimumStationSpacing - 1e-6)
                }
                for currentIndex in 0..<count {
                    let frames = layout.labelFrames(currentIndex: currentIndex)
                    XCTAssertGreaterThanOrEqual(frames.current.x, -1e-6)
                    XCTAssertLessThanOrEqual(frames.current.maxX, layout.trackWidth + 1e-6)
                    if currentIndex == count - 1 {
                        XCTAssertNil(frames.next)
                    } else {
                        let next = try XCTUnwrap(frames.next)
                        XCTAssertGreaterThanOrEqual(
                            next.x, frames.current.maxX + PromotionLine.Layout.labelGap - 1e-6,
                            "overlap at width=\(width), titleWidth=\(titleWidth), index=\(currentIndex)"
                        )
                        XCTAssertLessThanOrEqual(next.maxX, layout.trackWidth + 1e-6)
                    }
                }
            }
        }
    }

    func testACarFillsItsSquaresAsFarAsItsPointsGo() {
        let rank = CompanyRank(world: DemoWorld.make(in: .english))
        for part in rank.parts {
            let filled = part.filledCells(of: 6)
            XCTAssertTrue((0...6).contains(filled))
            XCTAssertEqual(filled == 0, part.points == 0)
            if part.points == part.maximum { XCTAssertEqual(filled, 6) }
        }
    }
}
