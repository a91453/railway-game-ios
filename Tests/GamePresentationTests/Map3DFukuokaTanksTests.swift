import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 924: the earlier version's gas holders and water towers where
/// OpenStreetMap maps them in Fukuoka.
final class Map3DFukuokaTanksTests: XCTestCase {
    static var tanks: [Map3DLandmarkRegistration] {
        Map3DLandmarkRegistry.landmarks.filter { $0.id.hasPrefix("fukuoka-gas-holder-") || $0.id.hasPrefix("fukuoka-water-tower-") }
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
    /// r2 gas holder and 8 palette slots for the studio r1/r2 water tower.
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
