import GameCore
import GamePresentation
import XCTest

final class MapScaleTests: XCTestCase {
    func testFittingSizeIsLimitedByTheTighterAxis() {
        XCTAssertEqual(MapScale.fittingSize(width: 320, height: 1_000, worldWidth: 32_768, worldHeight: 24_576), 10)
        XCTAssertEqual(MapScale.fittingSize(width: 1_000, height: 240, worldWidth: 32_768, worldHeight: 24_576), 10)
    }

    func testPhoneSizedViewportsScrollAtATappableSize() {
        // A 512 × 384 m map (32 768 × 24 576 units) in a portrait phone's map area.
        let fitting = MapScale.fittingSize(width: 402, height: 420, worldWidth: 32_768, worldHeight: 24_576)

        XCTAssertEqual(MapScale.automaticSize(fitting: fitting), MapScale.compactSize)
        XCTAssertEqual(MapScale.minimumSize(fitting: fitting), fitting, "zooming out can show the whole map")
    }

    func testTabletSizedViewportsShowTheWholeMap() {
        let fitting = MapScale.fittingSize(width: 834, height: 700, worldWidth: 32_768, worldHeight: 24_576)

        XCTAssertEqual(fitting, 26.0625)
        XCTAssertEqual(MapScale.automaticSize(fitting: fitting), fitting)
        XCTAssertEqual(MapScale.minimumSize(fitting: fitting), fitting, "never smaller than the whole map")
    }

    func testAutomaticSizeNeverExceedsTheLargestSize() {
        XCTAssertEqual(MapScale.automaticSize(fitting: 500), MapScale.largestSize)
    }

    func testZoomStaysWithinRange() {
        let fitting = 12.5

        // Stage E1: a step doubles or halves the size, as the references'
        // zoom buttons go one zoom level.
        XCTAssertEqual(MapScale.zoomFactor, 2)
        XCTAssertEqual(MapScale.zoomedIn(from: 16, fitting: fitting), 32)
        XCTAssertEqual(MapScale.zoomedIn(from: 40, fitting: fitting), MapScale.largestSize)
        XCTAssertEqual(MapScale.zoomedOut(from: 32, fitting: fitting), 16)
        XCTAssertEqual(MapScale.zoomedOut(from: 16, fitting: fitting), fitting)
        XCTAssertEqual(MapScale.clamped(1, fitting: fitting), fitting)
    }

    /// Small tiles draw an overview; the compact phone size and larger draw
    /// everything.
    func testSmallTilesDrawAnOverview() {
        XCTAssertEqual(MapScale.detail(forReferenceSize: 8), .overview)
        XCTAssertEqual(MapScale.detail(forReferenceSize: 19.9), .overview)
        XCTAssertEqual(MapScale.detail(forReferenceSize: 20), .full)
        XCTAssertEqual(MapScale.detail(forReferenceSize: MapScale.compactSize), .full)
        XCTAssertEqual(MapScale.detail(forReferenceSize: MapScale.largestSize), .full)
    }

    func testOffscreenSegmentsAreNotEvenProjected() {
        let projection = RecordingProjection()
        let runs = MapScale.visiblePolylines(
            [WorldCoordinate(x: 200, y: 200), WorldCoordinate(x: 300, y: 250)],
            projection: projection, margin: 0
        )
        XCTAssertTrue(runs.isEmpty)
        XCTAssertTrue(projection.calls.isEmpty)
    }

    func testAnEdgeCrossingTheViewIsKeptWithBothEndsOutside() {
        let projection = RecordingProjection()
        let runs = MapScale.visiblePolylines(
            [WorldCoordinate(x: -50, y: 50), WorldCoordinate(x: 150, y: 50)],
            projection: projection, margin: 0
        )
        XCTAssertEqual(runs, [[ScreenPoint(x: 200, y: 50), ScreenPoint(x: 200, y: -150)]])
        XCTAssertEqual(projection.calls.count, 2)
    }

    func testLeavingAndReenteringTheViewDoesNotDrawAFalseConnectingLine() {
        let projection = RecordingProjection()
        let runs = MapScale.visiblePolylines([
            WorldCoordinate(x: 50, y: 50), WorldCoordinate(x: 120, y: 50),
            WorldCoordinate(x: 120, y: 150), WorldCoordinate(x: 50, y: 150),
            WorldCoordinate(x: 50, y: 50)
        ], projection: projection, margin: 0)
        XCTAssertEqual(runs, [
            [ScreenPoint(x: 200, y: -50), ScreenPoint(x: 200, y: -120)],
            [ScreenPoint(x: 400, y: -50), ScreenPoint(x: 200, y: -50)]
        ])
        XCTAssertEqual(projection.calls.count, 4)
    }

    func testStrokeMarginUsesScreenPointsAtTheCurrentZoom() {
        let projection = RecordingProjection() // two screen points per world unit
        let points = [WorldCoordinate(x: 20, y: -5), WorldCoordinate(x: 80, y: -5)]
        XCTAssertTrue(MapScale.visiblePolylines(points, projection: projection, margin: 8).isEmpty)
        XCTAssertEqual(MapScale.visiblePolylines(points, projection: projection, margin: 12).count, 1)
    }

    func testOverviewReducesCloseVerticesButKeepsBothEnds() {
        let projection = RecordingProjection()
        let points = (0...5).map { WorldCoordinate(x: Int64($0), y: 50) }
        let full = MapScale.visiblePolylines(points, projection: projection, margin: 0)
        let overview = MapScale.visiblePolylines(points, projection: projection, margin: 0, minimumSpacing: 3)
        XCTAssertEqual(full[0].count, 6)
        XCTAssertEqual(overview, [[ScreenPoint(x: 200, y: 0), ScreenPoint(x: 200, y: -3), ScreenPoint(x: 200, y: -5)]])
    }

    func testEachVertexUsesTheProjectionIncludingNonuniformScale() {
        let projection = RecordingProjection()
        let runs = MapScale.visiblePolylines([
            WorldCoordinate(x: 10, y: 10), WorldCoordinate(x: 30, y: 20),
            WorldCoordinate(x: 40, y: 40)
        ], projection: projection, margin: 0)
        XCTAssertEqual(runs, [[ScreenPoint(x: 120, y: -10), ScreenPoint(x: 140, y: -30), ScreenPoint(x: 180, y: -40)]])
        XCTAssertEqual(projection.calls, [ScreenPoint(x: 10, y: 10), ScreenPoint(x: 30, y: 20), ScreenPoint(x: 40, y: 40)])
    }

    func testMaximumSizeMapCullsDistantTrackAndRetainsACrossing() throws {
        let map = WorldBounds.standard
        // The map's north-west corner in the view's (a new camera opens in
        // the middle of the map).
        let camera = PlanCamera(bounds: map, viewport: ScreenSize(width: 402, height: 420)).panned(byX: 1e7, y: 1e7)
        let distant = [WorldCoordinate(x: 600_000, y: 600_000), WorldCoordinate(x: 700_000, y: 700_000)]
        XCTAssertTrue(MapScale.visiblePolylines(distant, projection: camera, margin: 32).isEmpty)
        let crossing = [WorldCoordinate(x: -1_024, y: 4_096), WorldCoordinate(x: 1_048_576, y: 4_096)]
        let runs = MapScale.visiblePolylines(crossing, projection: camera, margin: 32)
        XCTAssertEqual(runs, [[ScreenPoint(x: -32, y: 128), ScreenPoint(x: 32_768, y: 128)]])
    }

    // MARK: - Decision 1239: what reaches past the view (MapRenderGuard)

    private var guardWindow: ScreenFrame { ScreenFrame(x: 0, y: 0, width: 400, height: 300) }

    private func length(of points: [ScreenPoint]) -> Double {
        zip(points, points.dropFirst()).reduce(0) { sum, pair in
            let dx = pair.1.x - pair.0.x, dy = pair.1.y - pair.0.y
            return sum + (dx * dx + dy * dy).squareRoot()
        }
    }

    /// Cut points are worked out, so compared to a millionth of a point.
    private func assertRuns(
        _ runs: [MapRenderGuard.DashedRun], _ expected: [MapRenderGuard.DashedRun], file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(runs.count, expected.count, "runs", file: file, line: line)
        for (run, wanted) in zip(runs, expected) {
            XCTAssertEqual(run.points.count, wanted.points.count, "points", file: file, line: line)
            for (point, at) in zip(run.points, wanted.points) {
                XCTAssertEqual(point.x, at.x, accuracy: 1e-6, file: file, line: line)
                XCTAssertEqual(point.y, at.y, accuracy: 1e-6, file: file, line: line)
            }
            XCTAssertEqual(run.phase, wanted.phase, accuracy: 1e-6, "phase", file: file, line: line)
        }
    }

    func testADashPatternsLengthIsItsDashesAndGapsInTurn() {
        XCTAssertEqual(MapRenderGuard.dashPeriod([6, 4]), 10)
        XCTAssertEqual(MapRenderGuard.dashPeriod([0.01, 6]), 6.01)
        XCTAssertEqual(MapRenderGuard.dashPeriod([5]), 10, "an odd pattern comes round after two turns")
        XCTAssertEqual(MapRenderGuard.dashPeriod([]), 0)
    }

    func testADashedLineInViewWholeIsDrawnAsItWas() {
        // Small maps, and anything in view whole: one run of every point
        // from the line's start at phase 0, which is the stroke of before.
        let line = [ScreenPoint(x: 20, y: 30), ScreenPoint(x: 200, y: 30), ScreenPoint(x: 380, y: 280)]
        XCTAssertEqual(
            MapRenderGuard.dashedRuns(line, in: guardWindow, margin: 12, period: 10),
            [MapRenderGuard.DashedRun(points: line, phase: 0)]
        )
        // In the margin counts as in view.
        let nearby = [ScreenPoint(x: -10, y: -10), ScreenPoint(x: 410, y: 310)]
        XCTAssertEqual(
            MapRenderGuard.dashedRuns(nearby, in: guardWindow, margin: 12, period: 10),
            [MapRenderGuard.DashedRun(points: nearby, phase: 0)]
        )
    }

    func testADashedLinePastTheViewIsCutAndItsDashesStayWhereTheyWere() {
        // 993 points of it are before the view's margin: the cut starts 3
        // points into a 10-point pattern, where the whole line's dashes are.
        let line = [ScreenPoint(x: -1_003, y: 100), ScreenPoint(x: 5_000, y: 100)]
        assertRuns(
            MapRenderGuard.dashedRuns(line, in: guardWindow, margin: 10, period: 10),
            [MapRenderGuard.DashedRun(points: [ScreenPoint(x: -10, y: 100), ScreenPoint(x: 410, y: 100)], phase: 3)]
        )
        // The map moved 4 points left: the dashes moved 4 points with it.
        let moved = line.map { ScreenPoint(x: $0.x - 4, y: $0.y) }
        assertRuns(
            MapRenderGuard.dashedRuns(moved, in: guardWindow, margin: 10, period: 10),
            [MapRenderGuard.DashedRun(points: [ScreenPoint(x: -10, y: 100), ScreenPoint(x: 410, y: 100)], phase: 7)]
        )
    }

    func testACutRunsPhaseIsHowFarAlongTheWholeLineItStartsRoundItsBends() {
        // In by the left edge after 100 points, round a bend, out by the bottom.
        let line = [ScreenPoint(x: -100, y: 50), ScreenPoint(x: 200, y: 50), ScreenPoint(x: 200, y: 1_000)]
        assertRuns(
            MapRenderGuard.dashedRuns(line, in: guardWindow, margin: 0, period: 7),
            [MapRenderGuard.DashedRun(points: [ScreenPoint(x: 0, y: 50), ScreenPoint(x: 200, y: 50), ScreenPoint(x: 200, y: 300)], phase: 2)]
        )
    }

    func testADashedLineThatLeavesAndComesBackIsARunEachTimeWithNoLineBetween() {
        // Up out of the view, along 100 points outside, and down into it again.
        let line = [ScreenPoint(x: 50, y: 50), ScreenPoint(x: 50, y: -500), ScreenPoint(x: 150, y: -500), ScreenPoint(x: 150, y: 50)]
        assertRuns(
            MapRenderGuard.dashedRuns(line, in: guardWindow, margin: 0, period: 8),
            [
                MapRenderGuard.DashedRun(points: [ScreenPoint(x: 50, y: 50), ScreenPoint(x: 50, y: 0)], phase: 0),
                // 550 + 100 + 500 points along the whole line: 1,150, 6 past a pattern's start.
                MapRenderGuard.DashedRun(points: [ScreenPoint(x: 150, y: 0), ScreenPoint(x: 150, y: 50)], phase: 6),
            ]
        )
    }

    func testOnlyTheDashesInViewAreMadeHoweverLongTheLine() {
        // A waiting train's link, or a tunnel, across a whole country at
        // the closest zoom: 1,600 km is 6.4 million points, 640,000 dashes
        // of a 10-point pattern. What is stroked is the view's diagonal.
        let line = [ScreenPoint(x: -3_000_000, y: -2_250_000), ScreenPoint(x: 2_120_000, y: 1_590_000)]
        XCTAssertEqual(length(of: line), 6_400_000, accuracy: 1)
        let runs = MapRenderGuard.dashedRuns(line, in: guardWindow, margin: 12, period: 10)
        XCTAssertEqual(runs.count, 1)
        XCTAssertLessThanOrEqual(runs.reduce(0) { $0 + length(of: $1.points) }, 500 + 2 * 12 * 2.squareRoot() + 0.001)
        for point in runs.flatMap(\.points) {
            XCTAssertTrue((-12.001...412.001).contains(point.x) && (-12.001...312.001).contains(point.y), "\(point)")
        }
        // A line that never comes near the view makes nothing.
        let away = [ScreenPoint(x: -3_000_000, y: 900), ScreenPoint(x: 2_000_000, y: 900)]
        XCTAssertTrue(MapRenderGuard.dashedRuns(away, in: guardWindow, margin: 12, period: 10).isEmpty)
        // Nor one that only touches the margin's corner.
        let touching = [ScreenPoint(x: -24, y: 0), ScreenPoint(x: 0, y: -24)]
        XCTAssertTrue(MapRenderGuard.dashedRuns(touching, in: guardWindow, margin: 12, period: 10).isEmpty)
    }

    func testEveryCutRunStaysInTheGrownWindowAndStartsWhereItIsAlongTheLine() {
        // A long zigzag through and round the view, checked point by point
        // against the distance walked along the whole line.
        var line: [ScreenPoint] = []
        for step in 0..<400 {
            let x = Double(step) * 37 - 6_000
            line.append(ScreenPoint(x: x, y: step.isMultiple(of: 2) ? -250 + Double(step % 7) * 90 : 420 - Double(step % 5) * 110))
        }
        let period = 11.5, margin = 9.0
        let runs = MapRenderGuard.dashedRuns(line, in: guardWindow, margin: margin, period: period)
        XCTAssertGreaterThan(runs.count, 3)
        // How far along the whole line a point on it is.
        func along(_ point: ScreenPoint) -> Double? {
            var walked = 0.0
            for (a, b) in zip(line, line.dropFirst()) {
                let side = length(of: [a, b]), part = length(of: [a, point])
                if abs(part + length(of: [point, b]) - side) < 1e-7 { return walked + part }
                walked += side
            }
            return nil
        }
        var last = -1.0
        for run in runs {
            XCTAssertGreaterThan(run.points.count, 1)
            for point in run.points {
                XCTAssertTrue((-margin - 1e-6...400 + margin + 1e-6).contains(point.x) && (-margin - 1e-6...300 + margin + 1e-6).contains(point.y), "\(point)")
            }
            let start = try? XCTUnwrap(along(run.points[0]), "a run starts on the line")
            guard let start else { continue }
            XCTAssertGreaterThan(start, last, "runs come in the line's order and never overlap")
            last = start + length(of: run.points)
            XCTAssertEqual(run.phase, start.truncatingRemainder(dividingBy: period), accuracy: 1e-6)
        }
        XCTAssertLessThan(runs.reduce(0) { $0 + length(of: $1.points) }, length(of: line) / 5)
    }

    func testAPointThatIsNotANumberNeverReachesTheRenderer() {
        let line = [
            ScreenPoint(x: 10, y: 10), ScreenPoint(x: .nan, y: 20), ScreenPoint(x: 30, y: 30), ScreenPoint(x: 40, y: 40),
            ScreenPoint(x: .infinity, y: 40), ScreenPoint(x: 60, y: 60), ScreenPoint(x: 1e200, y: 60), ScreenPoint(x: 70, y: 70),
            ScreenPoint(x: 70, y: 70), ScreenPoint(x: 80, y: 80),
        ]
        let runs = MapRenderGuard.dashedRuns(line, in: guardWindow, margin: 12, period: 10)
        XCTAssertEqual(runs.map(\.points), [
            [ScreenPoint(x: 30, y: 30), ScreenPoint(x: 40, y: 40)],
            // The repeated point adds nothing.
            [ScreenPoint(x: 70, y: 70), ScreenPoint(x: 80, y: 80)],
        ])
        for run in runs {
            XCTAssertTrue(run.phase.isFinite && run.phase >= 0 && run.phase < 10)
        }
        XCTAssertTrue(MapRenderGuard.dashedRuns([ScreenPoint(x: 5, y: 5)], in: guardWindow, margin: 12, period: 10).isEmpty)
        XCTAssertTrue(MapRenderGuard.dashedRuns([], in: guardWindow, margin: 12, period: 10).isEmpty)
        // An undashed line cut the same way has no phase.
        let solid = MapRenderGuard.dashedRuns([ScreenPoint(x: -503, y: 9), ScreenPoint(x: 900, y: 9)], in: guardWindow, margin: 0, period: 0)
        assertRuns(solid, [MapRenderGuard.DashedRun(points: [ScreenPoint(x: 0, y: 9), ScreenPoint(x: 400, y: 9)], phase: 0)])
    }

    func testARingTheViewCanHoldStaysACircle() {
        // A station's 800 m at the phone's opening zoom is some 200 points
        // across: nothing changes for it.
        XCTAssertTrue(MapRenderGuard.drawsRingWhole(diameter: 400, in: guardWindow))
        XCTAssertFalse(MapRenderGuard.drawsRingWhole(diameter: 400.5, in: guardWindow))
        XCTAssertNil(MapRenderGuard.ringRuns(center: ScreenPoint(x: 200, y: 150), radius: 200, in: guardWindow, margin: 12, period: 10))
        XCTAssertNil(MapRenderGuard.ringRuns(center: ScreenPoint(x: 5_000, y: 150), radius: 100, in: guardWindow, margin: 12, period: 10))
    }

    func testARingLargerThanTheViewIsOnlyItsArcsInView() throws {
        // 800 m at the closest zoom: 3,200 points of radius, 20,106 round,
        // some 2,000 dashes. Its left side runs down through the view.
        let center = ScreenPoint(x: 3_300, y: 150), radius = 3_200.0
        let runs = try XCTUnwrap(MapRenderGuard.ringRuns(center: center, radius: radius, in: guardWindow, margin: 12, period: 10))
        XCTAssertEqual(runs.count, 1)
        let drawn = runs.reduce(0) { $0 + length(of: $1.points) }
        XCTAssertGreaterThan(drawn, 300)
        XCTAssertLessThan(drawn, 330, "the 300 points of the view's height and its margins, of 20,106")
        for run in runs {
            for point in run.points {
                XCTAssertTrue((-12.001...412.001).contains(point.x) && (-12.001...312.001).contains(point.y), "\(point)")
                let dx = point.x - center.x, dy = point.y - center.y
                XCTAssertEqual((dx * dx + dy * dy).squareRoot(), radius, accuracy: 0.051, "on the ring to a twentieth of a point")
            }
            XCTAssertLessThan(run.points.count, 80)
            // Its dashes are where the whole ring's are: the ring starts
            // at its rightmost point and runs by the bottom, so this arc
            // (bottom to top on the left) starts just under half way round.
            let first = run.points[0]
            XCTAssertEqual(first.y, 312, accuracy: 0.001)
            let sine = (first.y - center.y) / radius
            // The angle from the leftmost point back to the cut, small: asin by its series.
            let back = sine + sine * sine * sine / 6 + 3 * sine * sine * sine * sine * sine / 40
            let arc = radius * (Double.pi - back)
            let offset = abs(run.phase - arc.truncatingRemainder(dividingBy: 10))
            XCTAssertLessThan(min(offset, 10 - offset), 0.2, "within a fifth of a point of the true circle's dashes")
        }
        // Wholly round the view, none of its edge in it: nothing to stroke.
        let round = try XCTUnwrap(MapRenderGuard.ringRuns(center: ScreenPoint(x: 200, y: 150), radius: 3_200, in: guardWindow, margin: 12, period: 10))
        XCTAssertTrue(round.isEmpty)
        // Not a number: nothing, and never a circle.
        XCTAssertEqual(MapRenderGuard.ringRuns(center: ScreenPoint(x: .nan, y: 0), radius: 3_200, in: guardWindow, margin: 12, period: 10), [])
        XCTAssertEqual(MapRenderGuard.ringRuns(center: center, radius: .infinity, in: guardWindow, margin: 12, period: 10), [])
    }

    func testARingsDashesStartAtItsRightmostPoint() throws {
        // The rightmost point in view: the ring starts there at phase 0 and
        // comes back to it, two arcs that meet where its dashes start and
        // end.
        let runs = try XCTUnwrap(MapRenderGuard.ringRuns(center: ScreenPoint(x: 200 - 3_200, y: 150), radius: 3_200, in: guardWindow, margin: 0, period: 10))
        XCTAssertEqual(runs.count, 2)
        XCTAssertEqual(runs.first?.phase, 0)
        XCTAssertEqual(runs.first?.points.first, ScreenPoint(x: 200, y: 150))
        XCTAssertEqual(runs.last?.points.last, ScreenPoint(x: 200, y: 150))
    }

    func testMarksOffTheViewAreNotLaidOut() {
        let marks = [
            ScreenPoint(x: 200, y: 150), ScreenPoint(x: -40, y: 150), ScreenPoint(x: -60, y: 150),
            ScreenPoint(x: 9_000, y: 150), ScreenPoint(x: 200, y: 349), ScreenPoint(x: 200, y: -2_000_000),
        ]
        XCTAssertEqual(MapRenderGuard.shownMarks(marks, in: guardWindow, reach: 50), [0, 1, 4])
        XCTAssertEqual(MapRenderGuard.shownMarks(marks, in: guardWindow, reach: 0), [0])
        XCTAssertEqual(MapRenderGuard.shownMarks([], in: guardWindow, reach: 50), [])
        XCTAssertEqual(MapRenderGuard.shownMarks([ScreenPoint(x: .nan, y: 1)], in: guardWindow, reach: 50), [])
    }

    func testOfTooManyMarksInViewTheOnesNearestTheMiddleAreKeptInTheirOrder() {
        // A row of 200 across the view: the 64 round its middle.
        let row = (0..<200).map { ScreenPoint(x: Double($0) * 2, y: 150) }
        let shown = MapRenderGuard.shownMarks(row, in: guardWindow, reach: 51)
        XCTAssertEqual(shown.count, MapRenderGuard.markLimit)
        XCTAssertEqual(shown, Array(68...131))
        XCTAssertEqual(MapRenderGuard.shownMarks(row, in: guardWindow, reach: 51, limit: 3), [99, 100, 101])
        XCTAssertEqual(MapRenderGuard.shownMarks(row, in: guardWindow, reach: 51, limit: 0), [])
        // Up to the limit, every one in view, as before.
        let few = Array(row.prefix(64))
        XCTAssertEqual(MapRenderGuard.shownMarks(few, in: guardWindow, reach: 51), Array(0..<64))
    }
}

/// Turns the map and uses different scales on the two axes. A renderer
/// must call this for every point instead of using pointsPerUnit to draw.
private final class RecordingProjection: MapProjection {
    let visibleRegion = WorldRegion(minX: 0, minY: 0, maxX: 100, maxY: 100)
    let pointsPerUnit = 2.0
    var calls: [ScreenPoint] = []

    func screenPoint(worldX x: Double, worldY y: Double) -> ScreenPoint {
        calls.append(ScreenPoint(x: x, y: y))
        return ScreenPoint(x: 100 + y * 2, y: -x)
    }

    func worldPosition(at point: ScreenPoint) -> (x: Double, y: Double) {
        (-point.y, (point.x - 100) / 2)
    }
}
