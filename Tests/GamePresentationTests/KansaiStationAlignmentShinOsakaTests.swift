import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1415: the Shinkansen's six tracks and the JR Kyoto Line's at
/// Shin-Osaka (`KansaiStationAlignment`). Decision 1452 (CIOPT-35): a
/// class of its own, in its own CI shard.
@MainActor
final class KansaiStationAlignmentShinOsakaTests: XCTestCase {
    // MARK: - Shin-Osaka

    /// ``Map3DShinOsakaStation``'s platforms (its mesh, measured, decision
    /// 1415): the Shinkansen's five islands along 21.9 degrees north of
    /// east, each island's south and north faces across them (metres north
    /// of the model's middle) as straight lines `a + b * along` over their
    /// full width, from 175 m west to 100 m east (they narrow toward their
    /// ends, so they are no nearer the tracks there); the three middle
    /// islands from 216.5 m west to 192 m east, the five across from
    /// 59.9 m south to 25.2 m north; the JR lines' on the ground 78.5
    /// degrees north of east.
    enum ShinOsaka {
        static let shinkansenBearing = 21.9
        static let islands: [(south: (a: Double, b: Double), north: (a: Double, b: Double))] = [
            ((-59.91, -0.00457), (-52.52, -0.00442)),
            ((-41.95, -0.00464), (-30.85, -0.00386)),
            ((-22.56, -0.00362), (-11.41, -0.00464)),
            ((-1.45, -0.00004), (8.41, -0.00497)),
            ((17.29, -0.00466), (25.21, 0.00058)),
        ]
        static let fullWidth = -175.0 ... 100.0
        static let shinkansenAcross = -59.91 ... 25.21
        static let middleIslandsAlong = -216.5 ... 192.0
        /// The six tracks' trackways (decision 1415, ``RealBranchLine/platformTrack(system:network:name:)``
        /// and ``RealBranchLine/realLoops(system:network:name:end:)``):
        /// across at the model's middle, south first, each 0.0037 m
        /// further south a metre east, as the trackways run.
        static let tracks = [-44.085, -29.085, -24.085, -8.885, -3.885, 11.115]
        static let tilt = -0.0037
        static let groundBearing = 78.5
    }

    /// How far `point` (along, across ``ShinOsaka/shinkansenBearing``) is
    /// from the nearest face of ``ShinOsaka/islands``, negative inside one.
    static func clearOfShinOsakasIslands(_ point: (u: Double, v: Double)) -> Double {
        ShinOsaka.islands.map { island in
            let south = island.south.a + island.south.b * point.u, north = island.north.a + island.north.b * point.u
            return point.v < south ? south - point.v : point.v > north ? point.v - north : -min(point.v - south, north - point.v)
        }.min() ?? .infinity
    }

    /// Shin-Osaka's Shinkansen in the model's trackways (decision 1415),
    /// the Sanyo bought first (the bundle's order: the Tokaido runs onto
    /// its tracks) and the Tokaido first (the Sanyo then ends at its own
    /// platforms beside them): the six tracks the first lays stand in the
    /// trackways either side of the three middle islands, a metre or so
    /// off their faces and none over an island, their platforms along the
    /// islands' length; and the JR Kyoto Line's platforms lie along the
    /// model's ground platforms to within a degree. Before (decision
    /// 1385), the six stood across the islands from 4.5 m south of the
    /// model's middle to 38.5 m north (their middle 35.2 m north of the
    /// islands', two past the north island), and their platforms' middle
    /// 127.8 m east of the islands'.
    func testShinOsakasTracksAreMeasuredAgainstItsModel() throws {
        let sanyo = KansaiShinkansenThroughTests.sanyo, tokaido = KansaiShinkansenThroughTests.tokaido
        for order in [[sanyo, tokaido, Map3DKansaiStationsTests.jr], [tokaido, sanyo, Map3DKansaiStationsTests.jr]] {
            let said = order.joined(separator: ", ")
            let session = try KansaiRailwaysTests.kansai(rules: .realistic)
            let laidBy = try SharedStationLayoutTests.buy(order, on: session)
            let world = session.world
            let local = try KansaiStationAlignment.registered(Map3DShinOsakaStation.registration, in: world)
            let station = try XCTUnwrap(world.stations.first { $0.name == "新大阪" })
            let platforms = world.railwaySnapshot().platforms.filter { $0.platform.station == station.id }

            // The station's six, laid by the Shinkansen bought first.
            let fast = platforms.filter { laidBy[$0.platform] == order[0] }.map { $0.points.map(local) }
            XCTAssertEqual(fast.count, 6, "\(said): the Shinkansen's six platform tracks")
            var acrosses: [Double] = [], alongs: [Double] = []
            var ends: [ClosedRange<Double>] = []
            for platform in fast {
                guard let first = platform.first, let last = platform.last else { continue }
                let turn = KansaiStationAlignment.bearing(first, last) - ShinOsaka.shinkansenBearing
                let points = platform.map { $0.along(ShinOsaka.shinkansenBearing) }
                let across = points.map(\.v).reduce(0, +) / Double(points.count), along = points.map(\.u).reduce(0, +) / Double(points.count)
                let clear = points.filter { ShinOsaka.fullWidth.contains($0.u) }.map(Self.clearOfShinOsakasIslands).min() ?? .infinity
                acrosses.append(across)
                alongs.append(along)
                ends.append((points.map(\.u).min() ?? 0)...(points.map(\.u).max() ?? 0))
                print("KANSAI-ALIGN shin-osaka \(said) Shinkansen track: across \(across) m, along \(along) m (\(ends[ends.count - 1])), "
                      + "turned \(turn) degrees from the model's platforms, \(clear) m clear of its islands")
                // Along the trackways, 0.21 degrees clockwise of the islands' axis.
                XCTAssertLessThan(abs(turn), 0.6, "\(said): along the model's islands")
                // The two main tracks, 5 m apart in a trackway 8.2 to 8.4 m
                // wide, some 1.45 m off its islands' faces (the cut
                // clear of a car, 1.9 m, takes a strip of their edges);
                // the others 1.9 m and more.
                XCTAssertGreaterThan(clear, 1.3, "\(said): in a trackway, clear of the islands")
            }
            acrosses.sort()
            let middle = acrosses.reduce(0, +) / Double(max(1, acrosses.count))
            let band = ShinOsaka.shinkansenAcross, bandMiddle = (band.lowerBound + band.upperBound) / 2
            let outside = acrosses.count { !band.contains($0) }
            let alongMiddle = alongs.reduce(0, +) / Double(max(1, alongs.count))
            let islandsAlong = (ShinOsaka.middleIslandsAlong.lowerBound + ShinOsaka.middleIslandsAlong.upperBound) / 2
            print("KANSAI-ALIGN shin-osaka \(said) Shinkansen: tracks across \(acrosses), their middle \(middle) m against the islands' \(bandMiddle) m "
                  + "(\(middle - bandMiddle) m north), \(outside) outside the islands; along \(alongMiddle) m against \(islandsAlong) m (\(alongMiddle - islandsAlong) m east)")
            for (found, planned) in zip(acrosses, ShinOsaka.tracks) {
                XCTAssertEqual(found, planned + ShinOsaka.tilt * alongMiddle, accuracy: 0.75, "\(said): on its trackway")
            }
            // Before: 35.2 m north, 127.8 m east, two outside.
            XCTAssertLessThan(abs(middle - bandMiddle), 2, "\(said): across the islands' middle")
            XCTAssertLessThan(abs(alongMiddle - islandsAlong), 5, "\(said): along it")
            XCTAssertEqual(outside, 0, said)
            for end in ends {
                XCTAssertGreaterThan(end.lowerBound, ShinOsaka.middleIslandsAlong.lowerBound - 5, "\(said): along the islands")
                XCTAssertLessThan(end.upperBound, ShinOsaka.middleIslandsAlong.upperBound + 5, "\(said): along the islands")
            }
            // The other Shinkansen's own, where it lays any (the Sanyo
            // bought after the Tokaido): printed.
            for platform in platforms.filter({ laidBy[$0.platform] == order[1] }) {
                let points = platform.points.map(local).map { $0.along(ShinOsaka.shinkansenBearing) }
                print("KANSAI-ALIGN shin-osaka \(said) \(order[1]) track: across \(points.map(\.v).reduce(0, +) / Double(points.count)) m, "
                      + "along \(points.map(\.u).reduce(0, +) / Double(points.count)) m")
            }

            let ground = platforms.filter { laidBy[$0.platform] == Map3DKansaiStationsTests.jr }.map { $0.points.map(local) }
            XCTAssertFalse(ground.isEmpty, said)
            for platform in ground {
                guard let first = platform.first, let last = platform.last else { continue }
                let turn = KansaiStationAlignment.bearing(first, last) - ShinOsaka.groundBearing
                print("KANSAI-ALIGN shin-osaka \(said) JR Kyoto Line track: \(KansaiStationAlignment.bearing(first, last)) degrees north of east, turned \(turn) degrees from the model's ground platforms")
                XCTAssertLessThan(abs(turn), 2, "\(said): no further from the model's ground platforms than measured on 2026-12-13")
            }
        }
    }
}
