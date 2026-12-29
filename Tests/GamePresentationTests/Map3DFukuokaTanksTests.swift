import Foundation
import GameCore
@testable import GamePresentation
import Map3DMeshData
import XCTest

/// Decision 924: the earlier version's gas holders and water towers where
/// OpenStreetMap maps them in Fukuoka.
final class Map3DFukuokaTanksTests: XCTestCase {
    static var tanks: [Map3DLandmarkRegistration] {
        Map3DLandmarkRegistry.landmarks.filter { $0.id.hasPrefix("fukuoka-gas-holder-") || $0.id.hasPrefix("fukuoka-water-tower-") }
    }

    /// Decision 2397: tools still see a pair under each site's id, even
    /// when several sites draw the same pair from the pack.
    func testSharedModelsKeepTheirSiteNames() throws {
        let names: [Float: String] = [
            35.81: "fukuoka-gas-holder-large", 21.49: "fukuoka-gas-holder",
            20.98: "fukuoka-water-tower", 29.97: "fukuoka-water-tower-tall",
        ]
        let models = Map3DFukuokaTanksMesh.encoded
        for tank in Self.tanks {
            let name = try XCTUnwrap(names[tank.size.z], tank.id)
            let pair = tank.encoded
            XCTAssertEqual(pair.count, 2, tank.id)
            for suffix in ["", "-far"] {
                XCTAssertEqual(pair[tank.id + suffix], try XCTUnwrap(models[name + suffix]), tank.id)
            }
        }
    }

    /// Ten gas holders and seven water towers, each standing where it is
    /// mapped (clear of track), as high as its model, on the outline it
    /// takes the place of.
    func testEachStandsWhereItIsMapped() throws {
        XCTAssertEqual(Self.tanks.filter { $0.id.contains("gas") }.count, 10)
        XCTAssertEqual(Self.tanks.filter { $0.id.contains("water") }.count, 7)
        let world = GameWorld.newOverseasGame(try FukuokaRailwaysTests.ground())
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        for tank in Self.tanks {
            let place = frame.worldPosition(latitude: tank.latitude, longitude: tank.longitude)
            let reach = 60 * Double(WorldCoordinate.unitsPerMetre)
            let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
            var builder = Map3DScene.Builder(originX: place.x, originY: place.y, region: region, world: world, heights: nil)
            XCTAssertTrue(builder.addHongKongLandmarks(frame: frame).contains(tank.id), tank.id)
            XCTAssertTrue(builder.underLandmark(builder.point(x: place.x, y: place.y, height: 0)), tank.id)
        }
    }

    /// The colours are the game's own: 6 palette slots for the studio
    /// r3 gas holder (assets-2 #847) and 8 palette slots for the studio
    /// r1/r2/r3 water tower.
    func testTheirColours() {
        XCTAssertEqual(Map3DFukuokaTanks.gasPalette, [
            Map3DPalette.tankWhite, Map3DPalette.tankStand, Map3DPalette.trimBlue,
            Map3DPalette.tankSteel, Map3DPalette.concrete, Map3DPalette.steel,
        ])
        XCTAssertEqual(Map3DFukuokaTanks.waterPalette, [
            Map3DPalette.concrete, Map3DPalette.stone, Map3DPalette.tankWhite,
            Map3DPalette.trimBlue, Map3DPalette.tankSteel, Map3DPalette.tankStand,
            Map3DPalette.dark, Map3DPalette.glazing,
        ])
    }

    /// Studio r3 gas holder (`revision-3`, assets-2 #847): 16×8 sphere, 16-sided
    /// catwalk and concrete plinth, 10 vertical square legs, 10-bay X braces,
    /// and zero-penetration spiral stairs — 686 near / 312 far triangles at
    /// 1.0× (`34.04 × 34.04 × 35.81 m`) and 0.6× (`20.42 × 20.42 × 21.49 m`).
    func testGasHolderR3CountsAndDimensions() throws {
        for holder in Self.tanks where holder.id.contains("gas") {
            for (full, expectedTriangles) in [(true, 686), (false, 312)] {
                let mesh = holder.model(full: full)
                XCTAssertEqual(mesh.indices.count / 3, expectedTriangles, "\(holder.id) full=\(full)")
                let xs = mesh.vertices.map(\.x), ys = mesh.vertices.map(\.y), zs = mesh.vertices.map(\.z)
                let minX = try XCTUnwrap(xs.min()), maxX = try XCTUnwrap(xs.max())
                let minY = try XCTUnwrap(ys.min()), maxY = try XCTUnwrap(ys.max())
                let minZ = try XCTUnwrap(zs.min()), maxZ = try XCTUnwrap(zs.max())
                XCTAssertEqual(maxX - minX, holder.size.x, accuracy: 0.01, "\(holder.id) width")
                XCTAssertEqual(maxY - minY, holder.size.y, accuracy: 0.01, "\(holder.id) depth")
                XCTAssertEqual(maxZ, holder.size.z, accuracy: 0.01, "\(holder.id) height")
                XCTAssertEqual(minZ, 0, accuracy: 0.01, "\(holder.id) foot")
                var concreteOnGround = 0
                for start in stride(from: 0, to: mesh.indices.count, by: 3) {
                    let corners = (0..<3).map { mesh.vertices[Int(mesh.indices[start + $0])] }
                    if corners.contains(where: { $0.z < 0.01 }) && corners.allSatisfy({ $0.color == Map3DPalette.concrete }) {
                        concreteOnGround += 1
                    }
                }
                XCTAssertGreaterThanOrEqual(concreteOnGround, full ? 16 : 12, "\(holder.id) grounded plinth")
            }
        }
    }

    /// Decision 1018 (續 7): the studio-rebuilt water tower stands on a
    /// solid concrete cylindrical shaft grounded at Z = 0 (with stone
    /// buttress ribs, access door and stairwell windows on the near mesh,
    /// and a clean concrete shaft on the far mesh).
    func testAWaterTowerStandsOnASolidConcreteShaft() throws {
        let lowerNearColours: Set<UInt32> = [
            Map3DPalette.concrete, Map3DPalette.stone, Map3DPalette.tankSteel,
            Map3DPalette.tankStand, Map3DPalette.dark, Map3DPalette.glazing,
        ]
        for tower in Self.tanks where tower.id.contains("water") {
            for full in [true, false] {
                let mesh = tower.model(full: full)
                let height = try XCTUnwrap(mesh.vertices.map(\.z).max())
                XCTAssertEqual(try XCTUnwrap(mesh.vertices.map(\.z).min()), 0, accuracy: 0.01, tower.id)
                var concreteOnGround = 0
                for start in stride(from: 0, to: mesh.indices.count, by: 3) {
                    let corners = (0..<3).map { mesh.vertices[Int(mesh.indices[start + $0])] }
                    guard corners.allSatisfy({ $0.z < 0.55 * height }) else { continue }
                    if full {
                        XCTAssertTrue(corners.allSatisfy { lowerNearColours.contains($0.color) }, "\(tower.id): unexpected lower colour")
                    } else {
                        XCTAssertTrue(corners.allSatisfy { $0.color == Map3DPalette.concrete }, "\(tower.id): far shaft should be concrete")
                    }
                    if corners.contains(where: { $0.z < 0.01 }) && corners.allSatisfy({ $0.color == Map3DPalette.concrete }) {
                        concreteOnGround += 1
                    }
                }
                XCTAssertGreaterThanOrEqual(concreteOnGround, 8, "\(tower.id): grounded concrete plinth")
            }
        }
    }
}
