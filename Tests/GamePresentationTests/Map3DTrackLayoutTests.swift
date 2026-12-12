import GameCore
@testable import GamePresentation
import XCTest

final class Map3DTrackLayoutTests: XCTestCase {
    private typealias Layout = Map3DTrackLayout
    private let unit = Double(WorldCoordinate.unitsPerMetre)

    func testStandardSections() {
        let cases: [(QuadSection, [Double], [Double], [Double], Double)] = [
            (.through, [-10, -5, 0, 5], [5, 5, 5], [], 20),
            (.singleIsland, [-13, -8, 3, 8], [5, 11, 5], [-2.5], 26),
            (.twinIslands, [-16, -5, 0, 11], [11, 5, 11], [-10.5, 5.5], 32),
            (.tripleIslands, [-19, -8, 3, 14], [11, 11, 11], [-13.5, -2.5, 8.5], 38),
        ]
        for (section, centres, spacing, islands, width) in cases {
            let layout = Layout.quad(section)
            XCTAssertEqual(layout.centres, centres)
            XCTAssertEqual(zip(layout.centres, layout.centres.dropFirst()).map { $1 - $0 }, spacing)
            XCTAssertEqual(layout.deck, (-2.5 - width / 2)...(-2.5 + width / 2))
            XCTAssertEqual(layout.islands.count, islands.count)
            for (range, middle) in zip(layout.islands, islands) {
                XCTAssertEqual(range.upperBound - range.lowerBound, 7.8, accuracy: 1e-12)
                XCTAssertEqual((range.upperBound + range.lowerBound) / 2, middle, accuracy: 1e-12)
            }
            let rails = layout.rails(gauge: .cape)
            XCTAssertEqual(rails.count, 8)
            for (rail, expected) in zip(rails, centres.flatMap({ [$0 - 0.6035, $0 + 0.6035] })) {
                XCTAssertEqual(rail, expected, accuracy: 1e-12)
            }
            for (left, right) in zip(rails, rails.reversed()) {
                XCTAssertEqual(left + right, -5, accuracy: 1e-12)
            }
        }
        XCTAssertEqual(Layout.doubleTrack.centres, [-5, 0])
        XCTAssertEqual(Layout.doubleTrack.rails(gauge: .standard).count, 4)
        XCTAssertEqual(Layout.doubleTrack.rails(gauge: .standard)[3], 0.7875, accuracy: 1e-12)
    }

    func testSameDirectionSplitAndMergeMeetWithZeroSlope() throws {
        for side in [ExpressSide.outer, .inner] {
            let order = QuadTrackOrder.directional(side)
            for (slot, track) in order.slots.enumerated() {
                let split = try XCTUnwrap(Layout.Transition(track: track, order: order, from: .doubleTrack, to: .quad(.through), over: 20...120))
                let merge = try XCTUnwrap(Layout.Transition(track: track, order: order, from: .quad(.through), to: .doubleTrack, over: 20...120))
                let start = track.up ? -5.0 : 0
                let end = [-10.0, -5, 0, 5][slot]
                XCTAssertEqual(split.offset(at: 0), start)
                XCTAssertEqual(split.offset(at: 20), start)
                XCTAssertEqual(split.offset(at: 45), start + (end - start) * 0.15625)
                XCTAssertEqual(split.offset(at: 70), (start + end) / 2)
                XCTAssertEqual(split.offset(at: 120), end)
                XCTAssertEqual(split.offset(at: 150), end)
                XCTAssertEqual(split.offset(at: 20.001), start, accuracy: 2e-9)
                XCTAssertEqual(split.offset(at: 119.999), end, accuracy: 2e-9)
                for s in 0...140 {
                    XCTAssertEqual(split.offset(at: Double(s)), merge.offset(at: Double(140 - s)), accuracy: 1e-12)
                }
            }
        }
        let track = QuadTrackLaying.Track(lane: .local, up: true)
        XCTAssertNil(Layout.Transition(track: track, order: .directional(.inner), from: .doubleTrack, to: .quad(.through), over: 20...20))
        XCTAssertNil(Layout.Transition(track: track, order: .byLine(left: .local), from: .quad(.through), to: .doubleTrack, over: 20...120))
    }

    func testArcLengthUsesEachTracksOwnPathThroughTheRamp() throws {
        let path = WorldPath([0.0, 20, 70, 120, 140].map { WorldVector(x: $0 * unit, y: 0) })
        let order = QuadTrackOrder.directional(.outer)
        for track in order.slots {
            let ramp = try XCTUnwrap(Layout.Transition(track: track, order: order, from: .doubleTrack, to: .quad(.through), over: 20...120))
            let samples = try XCTUnwrap(ramp.samples(on: path))
            XCTAssertEqual(samples.first?.arc, 0)
            XCTAssertEqual(samples.first { $0.reference == 20 }?.arc, 20)
            let middle = try XCTUnwrap(samples.first { $0.reference == 70 })
            XCTAssertEqual(middle.point.y, (track.up ? -1 : 1) * (track.lane == .express ? 2.5 : 0) + (track.up ? -5 : 0))
            // Integrating sqrt(1 + (0.3t(1-t))²) over the 100 m ramp
            // gives 100.14984 m for either diverging track.
            let total = try XCTUnwrap(samples.last?.arc)
            XCTAssertEqual(total, track.lane == .express ? 140.14984 : 140, accuracy: 0.003)
            XCTAssertEqual(middle.arc, total / 2, accuracy: 1e-10)
            for (a, b) in zip(samples, samples.dropFirst()) {
                XCTAssertGreaterThan(b.reference, a.reference)
                XCTAssertLessThanOrEqual(b.reference - a.reference, 16)
                XCTAssertGreaterThan(b.arc, a.arc)
                XCTAssertEqual(b.arc - a.arc, (b.point - a.point).length, accuracy: 1e-12)
            }
        }
    }

    func testReversingACurveKeepsTheSamePhysicalSide() throws {
        let path = WorldPath([(0, 0), (50, 0), (90, 30), (90, 80)].map {
            WorldVector(x: Double($0.0) * unit, y: Double($0.1) * unit)
        })
        let ramp = try XCTUnwrap(Layout.Transition(
            track: .init(lane: .express, up: false), order: .directional(.outer),
            from: .quad(.through), to: .quad(.twinIslands), over: 20...130
        ))
        let forward = try XCTUnwrap(ramp.samples(on: path))
        let reverse = try XCTUnwrap(ramp.samples(on: path, reverse: true))
        XCTAssertEqual(reverse, Array(forward.reversed()))
        XCTAssertEqual(reverse.first?.point, WorldVector(x: 79, y: 80))
        XCTAssertEqual(reverse.last?.point, WorldVector(x: 0, y: 5))
        XCTAssertEqual(forward.filter { $0.reference == 20 || $0.reference == 130 }.map(\.reference), [20, 130])
        XCTAssertNil(ramp.samples(on: WorldPath([])))
    }
}
