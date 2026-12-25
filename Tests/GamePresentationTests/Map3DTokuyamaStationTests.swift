import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2129: JR Tokuyama Station with the library at its front, the
/// studio's model of the whole station: as it was passed, where it was
/// surveyed, its floors on the ground wherever the game began, only its own
/// outlines not drawn again, and over the Sanyo Shinkansen once that is
/// bought (`Map3DLandmarkRegistryTests` holds its hashes, size and budgets).
@MainActor
final class Map3DTokuyamaStationTests: XCTestCase {
    private static let landmark = Map3DTokuyamaStation.registration
    /// The studio's origin, from which it measured everything.
    private static let origin = (latitude: 34.051150, longitude: 131.802450)
    /// The studio's 0 (4.00 m over the sea) over the model's foot.
    private static let base: Float = 3

    /// Every triangle kept, and each model within two centimetres of where
    /// the studio measured it, though it is registered at the middle of its
    /// footprint; only its upright panes are glass.
    func testItStandsAsSurveyed() throws {
        let landmark = Self.landmark, shift = try Self.shift()
        XCTAssertEqual(Map3DLandmarkRegistry.registration(landmark.id)?.map, OverseasMap.fukuoka.packFolder)
        XCTAssertEqual(Set(landmark.palette).count, 21, "the studio's twenty-one materials keep apart")
        // From afar the yellow lines along its platforms are left out.
        for (full, triangles, colours) in [(true, 7_498, Set(landmark.palette)),
                                           (false, 2_988, Set(landmark.palette).subtracting([Map3DPalette.playerRoof]))] {
            let model = landmark.model(full: full), name = "\(full)"
            XCTAssertEqual(model.indices.count / 3, triangles, name)
            XCTAssertEqual(Set(model.vertices.map(\.color)), colours, name)
            let east = model.vertices.map { $0.x + shift.east }, north = model.vertices.map { $0.y + shift.north }
            let up = model.vertices.map { $0.z - Self.base }
            for (found, wanted) in [(east.min(), -162.27), (east.max(), 121.89), (north.min(), -173.07), (north.max(), 215.36),
                                    (up.min(), -3), (up.max(), 28.40)] as [(Float?, Float)] {
                XCTAssertEqual(try XCTUnwrap(found), wanted, accuracy: 0.02, name)
            }
            // The Shinkansen's track bed, 0.65 m under its rails at 15.50 m.
            let ballast = zip(model.vertices, up).filter { $0.0.color == Map3DPalette.ballast }.map(\.1)
            XCTAssertEqual(try XCTUnwrap(ballast.max()), 14.85, accuracy: 0.02, name)
            let glass = model.vertices.filter { $0.layer != Map3DVertex.plain }
            XCTAssertFalse(glass.isEmpty, name)
            XCTAssertTrue(glass.allSatisfy { $0.layer == Map3DVertex.curtainGlass && abs($0.nz) < 0.02 && $0.color == Map3DPalette.paneSky }, name)
        }
    }

    /// From each of the map's beginnings every foot of it, near and far, is
    /// well in the ground; the library's paving and the platforms are over
    /// the ground, the harbour side's floor no more than a step under it,
    /// and no pane of glass is in it.
    func testItStandsOnTheGroundWhereverTheGameBegan() throws {
        let landmark = Self.landmark
        let models = [true, false].map { landmark.model(full: $0) }
        let feet = models.flatMap { $0.vertices.filter { $0.z < 0.01 } }
        XCTAssertGreaterThan(feet.count, 300)
        func top(_ colour: UInt32, _ height: Float) -> [Map3DVertex] {
            models[0].vertices.filter { $0.color == colour && $0.nz > 0.99 && abs($0.z - Self.base - height) < 0.011 }
        }
        let paving = top(Map3DPalette.plaza, 2.82), platforms = top(Map3DPalette.shutterGrey, 2.85), hall = top(Map3DPalette.concrete, 0.45)
        let glass = models.flatMap { $0.vertices.filter { $0.layer == Map3DVertex.curtainGlass } }
        for part in [paving, platforms, hall, glass] { XCTAssertGreaterThan(part.count, 5) }
        let starts = try FukuokaRailwaysTests.ground().layout.starts.indices
        XCTAssertGreaterThanOrEqual(starts.count, 6)
        for start in starts {
            let m = try Map3DKansaiStationsTests.measure(landmark, in: try FukuokaRailwaysTests.fukuoka(start: start))
            XCTAssertTrue(m.built)
            XCTAssertNil(m.place.rails, "nothing bought")
            var builder = m.builder
            let place = m.place
            /// The drawn ground over `points`, lowest and highest.
            func ground(over points: [Map3DVertex]) throws -> ClosedRange<Float> {
                let over = points.map { builder.drawnGround(x: place.centre.x + $0.x, z: place.centre.z - $0.y) - place.ground - $0.z }
                return try XCTUnwrap(over.min())...XCTUnwrap(over.max())
            }
            let deep = try ground(over: feet), north = try ground(over: paving), local = try ground(over: platforms)
            let harbour = try ground(over: hall), panes = try ground(over: glass)
            print("DECISION-2129 start \(start): the ground over its feet \(deep), the library's paving \(north), "
                  + "the platforms \(local), the harbour side's floor \(harbour), its glass \(panes)")
            XCTAssertGreaterThan(deep.lowerBound, 1.5, "in the air")
            XCTAssertGreaterThan(north.lowerBound, -1.2, "the library's paving too high")
            XCTAssertLessThan(north.upperBound, 0, "the library's paving in the ground")
            XCTAssertLessThan(local.upperBound, -0.5, "a platform in the ground")
            XCTAssertLessThan(harbour.upperBound, Map3DLandmarkGroundTests.sunk, "the harbour side's floor in the ground")
            XCTAssertGreaterThan(harbour.lowerBound, -0.3, "the harbour side's floor in the air")
            XCTAssertLessThan(panes.upperBound, 0, "a pane in the ground")
        }
    }

    /// Of the map's buildings only those the model stands on (its own
    /// outlines, and two sheds the map has under them) are not drawn again;
    /// every neighbour is.
    func testOnTheMap() throws {
        let landmark = Self.landmark, session = try FukuokaRailwaysTests.fukuoka()
        let m = try Map3DKansaiStationsTests.measure(landmark, in: session)
        let builder = m.builder, centre = m.place.centre
        let frame = try XCTUnwrap(RealWorldFrame(world: session.world))
        let files = try XCTUnwrap(HongKongRailwaysTests.pack(.fukuoka)).buildingsFiles.map { try Data(contentsOf: $0, options: .alwaysMapped) }
        let footprints = try FootprintTiles(data: try XCTUnwrap(files.first), cities: Array(files.dropFirst()))
        var gone: [SIMD2<Float>] = [], drawn = 0, kept = Set<Int>()
        for building in Map3DFootprints(tiles: footprints, frame: frame, region: builder.region).buildings {
            guard let outline = building.rings.first, outline.count >= 3 else { continue }
            let ring = outline.map { builder.point(x: $0.x, y: $0.y, height: 0) }
            let middle = ring.reduce(Map3DPoint.zero) { $0 + $1 } * (1 / Float(ring.count))
            guard abs(middle.x - centre.x) < 200, abs(middle.z - centre.z) < 260 else { continue }
            let corners = ring.map { (x: Double($0.x - centre.x), y: Double(centre.z - $0.z)) }
            for (index, spot) in landmark.keeps.enumerated()
            where Map3DOceanParkRides.contains(corners, x: Double(spot.east), y: Double(spot.north)) { kept.insert(index) }
            if !builder.keptByLandmark(outline: ring), builder.underLandmark(middle) || builder.underLandmark(outline: ring) {
                gone.append(SIMD2(middle.x - centre.x, centre.z - middle.z))
            } else {
                drawn += 1
            }
        }
        print("DECISION-2129 not drawn \(gone), \(drawn) drawn")
        XCTAssertEqual(gone.count, 10, "its own outlines, and no neighbour")
        XCTAssertGreaterThan(drawn, 240)
        XCTAssertEqual(kept.count, landmark.keeps.count, "a neighbour it keeps is not there")
    }

    // MARK: -

    /// From the studio's origin to where it is registered, in the game's own
    /// metres.
    private static func shift() throws -> (east: Float, north: Float) {
        let frame = try XCTUnwrap(RealWorldFrame(world: GameWorld.newOverseasGame(try FukuokaRailwaysTests.ground())))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let from = frame.worldPosition(latitude: origin.latitude, longitude: origin.longitude)
        let to = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
        return (Float((to.x - from.x) / metre), Float(-(to.y - from.y) / metre))
    }
}
