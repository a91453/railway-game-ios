import GameCore
@testable import GamePresentation
import XCTest

/// ``WorldPath/Near``: the segments of a path by cell answer what
/// ``WorldPath/nearest(_:)`` does for every point within the reach, to the
/// bit, and nothing for a point further off. Laying a real line on
/// Fukuoka's map asks it of every sample of every bridge and tunnel near
/// the line (``RealRailStructures``), where measuring all of a long
/// line's points for each sample took SharedStationLayoutKyushuTests to
/// 10-15 minutes and timed its CI jobs out.
final class WorldPathNearTests: XCTestCase {
    private let metre = Double(WorldCoordinate.unitsPerMetre)

    /// A fixed walk of numbers in 0..<1, the same on every run.
    private struct Walk: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state
        }
        mutating func next() -> Double {
            Double((next() as UInt64) >> 11) / Double(1 << 53)
        }
    }

    /// A winding path of short and long pieces (a smoothed line's 5 m, a
    /// surveyed straight's kilometres), some points repeated, far from
    /// the origin and on both sides of it.
    private func path(_ walk: inout Walk, from start: WorldVector, pieces: Int) -> WorldPath {
        var points = [start]
        var heading = walk.next() * 2 * .pi
        for _ in 0..<pieces {
            heading += (walk.next() - 0.5) * 0.6
            let length = walk.next() < 0.1 ? walk.next() * 3_000 * metre : (walk.next() < 0.05 ? 0 : 5 * metre)
            let last = points[points.count - 1]
            points.append(WorldVector(x: last.x + cos(heading) * length, y: last.y + sin(heading) * length))
        }
        return WorldPath(points)
    }

    func testTheNearSegmentsAnswerAsTheWholePathDoes() {
        var walk = Walk(state: 1_134)
        let reach = RealRailStructures.reach
        for start in [WorldVector(x: 0, y: 0), WorldVector(x: 12_000_000, y: -9_000_000), WorldVector(x: -25_000_000, y: 30_000_000)] {
            let path = path(&walk, from: start, pieces: 1_500)
            for lane in [0.0, 3.5 * metre] {
                let near = WorldPath.Near(path, reach: reach + lane)
                var within = 0
                for _ in 0..<3_000 {
                    // Points round the path, some on it, some just inside
                    // or outside the reach, some far off.
                    let along = walk.next() * path.length
                    let side = (walk.next() - 0.5) * 2 * (walk.next() < 0.2 ? 400 * metre : near.reach * 1.2)
                    let base = path.point(at: along), tangent = path.tangent(at: along)
                    let point = WorldVector(x: base.x - tangent.y * side, y: base.y + tangent.x * side)
                    let whole = path.nearest(point)
                    if whole.away <= near.reach {
                        within += 1
                        let found = near.nearest(point)
                        XCTAssertEqual(found?.along.bitPattern, whole.along.bitPattern, "\(point)")
                        XCTAssertEqual(found?.away.bitPattern, whole.away.bitPattern, "\(point)")
                    } else {
                        XCTAssertNil(near.nearest(point), "\(point): \(whole.away / metre) m off")
                    }
                }
                XCTAssertGreaterThan(within, 1_000, "most of the points lie within the reach")
            }
        }
    }

    /// Decision 1889: a point as far from two segments gets the first of
    /// them, whichever cell is read first: the way out and the way back of
    /// a hairpin, walked from either end, asked midway between them.
    func testOfTwoSegmentsAsNearTheFirstIsFound() throws {
        let out = [WorldVector(x: 0, y: 0), WorldVector(x: 1_000 * metre, y: 0), WorldVector(x: 1_000 * metre, y: 20 * metre), WorldVector(x: 0, y: 20 * metre)]
        for points in [out, out.reversed()] {
            let path = WorldPath(points)
            let near = WorldPath.Near(path, reach: 15 * metre)
            let middle = WorldVector(x: 400 * metre, y: 10 * metre)
            let found = try XCTUnwrap(near.nearest(middle)), whole = path.nearest(middle)
            XCTAssertEqual(found.along, 400 * metre, "on the way out, not 620 m further on the way back")
            XCTAssertEqual(found.along.bitPattern, whole.along.bitPattern)
            XCTAssertEqual(found.away.bitPattern, whole.away.bitPattern)
        }
    }

    /// ``WorldPath/points(from:to:)`` finds the points between its ends by
    /// halving, the same points the filter over all of them found.
    func testThePointsBetweenTwoDistancesAreTheFiltersOnes() {
        var walk = Walk(state: 77)
        let path = path(&walk, from: WorldVector(x: 5_000_000, y: 5_000_000), pieces: 800)
        var ends = [0, path.length, -1, path.length + 1] + path.distances.prefix(20)
        for _ in 0..<400 { ends.append(walk.next() * path.length) }
        for start in ends {
            for end in ends.shuffled(using: &walk).prefix(12) {
                let from = min(max(start, 0), path.length), to = min(max(end, 0), path.length)
                let inside = zip(path.points, path.distances).filter { $0.1 > from && $0.1 < to }.map(\.0)
                XCTAssertEqual(path.points(from: start, to: end), [path.point(at: from)] + inside + [path.point(at: to)], "\(start) to \(end)")
            }
        }
    }

    /// A point exactly the reach off a long straight piece, and one a hair
    /// further: the first is found, the second is not.
    func testAPointAtTheReachIsFound() throws {
        let reach = RealRailStructures.reach
        let path = WorldPath([WorldVector(x: -50_000 * metre, y: 7 * metre), WorldVector(x: 50_000 * metre, y: 7 * metre)])
        let near = WorldPath.Near(path, reach: reach)
        let at = try XCTUnwrap(near.nearest(WorldVector(x: 1_234 * metre, y: 7 * metre + reach)))
        XCTAssertEqual(at.away, reach)
        XCTAssertEqual(at.along, 51_234 * metre)
        XCTAssertNil(near.nearest(WorldVector(x: 1_234 * metre, y: 7 * metre - reach - 1)))
        XCTAssertNil(WorldPath.Near(WorldPath([WorldVector(x: 0, y: 0)]), reach: reach).nearest(WorldVector(x: 0, y: 0)), "a path of one point has no segment")
    }
}
