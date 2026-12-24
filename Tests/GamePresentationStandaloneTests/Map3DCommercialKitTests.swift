import Foundation
@testable import GamePresentation
import XCTest

final class Map3DCommercialKitTests: XCTestCase {
    func testCatalogContainsDistinctModelsInThreeCategories() {
        let parts = Map3DCommercialKit.Part.allCases
        XCTAssertEqual(parts.count, 36)
        XCTAssertEqual(Set(parts.map(\.id)).count, 36)
        for c in Map3DCommercialKit.Category.allCases {
            XCTAssertEqual(parts.filter { $0.category == c }.count, 12)
        }
        let models = parts.map(Map3DCommercialKit.model(for:))
        for i in models.indices {
            for j in 0..<i {
                XCTAssertNotEqual(models[i].vertices, models[j].vertices, parts[i].id)
            }
        }
    }

    func testFiniteOpaqueClosedUndersidesWithinNativeBudget() {
        let models = Map3DCommercialKit.Part.allCases.map(Map3DCommercialKit.model(for:)) +
                     Map3DCommercialKit.Example.allCases.map(Map3DCommercialKit.model(for:))
        for m in models {
            XCTAssertGreaterThan(m.triangleCount, 0, m.name)
            XCTAssertLessThanOrEqual(m.triangleCount, 15000, m.name)
            XCTAssertTrue(m.vertices.contains { $0.nz < -0.5 }, m.name)
            for v in m.vertices {
                XCTAssertTrue([v.x, v.y, v.z, v.nx, v.ny, v.nz].allSatisfy(\.isFinite), m.name)
                XCTAssertEqual(v.color >> 24, 255, m.name)
                XCTAssertEqual(v.nx * v.nx + v.ny * v.ny + v.nz * v.nz, 1, accuracy: 0.0001, m.name)
            }
        }
    }

    func testInstallationPlanesAndConnectorNormals() {
        for p in Map3DCommercialKit.Part.allCases {
            let m = Map3DCommercialKit.model(for: p)
            switch p.mount {
            case .ground:
                XCTAssertEqual(m.minimum.z, 0, accuracy: 0.04, p.id + " ground offset")
            case .wall:
                XCTAssertEqual(m.minimum.x, 0, accuracy: 0.0001, p.id + " wall offset")
            case .ceiling:
                XCTAssertEqual(m.maximum.z, 0, accuracy: 0.0001, p.id + " ceiling offset")
            }
            for c in p.connectors {
                XCTAssertEqual(c.normal.dot(c.normal), 1, accuracy: 0.0001)
            }
        }
    }

    func testBuildingWindowsHaveBackingWithinFrameDepth() {
        // Decision 1393: the studio's three (``Map3DCommercialPilot``) and
        // Decision 1669: Wave B3-A's four (``Map3DCommercialWave2``) have
        // closed recessed windows in their own colour (`paneSky`), no glazing
        // panes (`Map3DCommercialPilotTests`, `Map3DWaveB3CommercialCivicTests`).
        let studioParts = Set(Map3DCommercialPilot.parts + Map3DCommercialWave2.parts)
        for p in Map3DCommercialKit.Part.allCases where p.category == .building && !studioParts.contains(p) {
            let m = Map3DCommercialKit.model(for: p)
            var checked = 0
            for i in stride(from: 0, to: m.vertices.count, by: 3) {
                let t = Array(m.vertices[i..<i + 3])
                guard t.allSatisfy({ $0.color == Map3DPalette.glazing && $0.nx > 0.8 }) else { continue }
                let c = t.reduce(Map3DPoint.zero) { $0 + Map3DPoint($1.x, $1.y, $1.z) * (1.0 / 3.0) }
                XCTAssertLessThan(ray(from: c + Map3DPoint(0.001, 0, 0), vertices: m.vertices), 0.12, p.id)
                checked += 1
            }
            XCTAssertGreaterThan(checked, 0, p.id)
        }
    }

    func testTransitFeederBusDimensionsAndDoors() throws {
        let bus = Map3DCommercialKit.Part.transitFeederBus
        let m = Map3DCommercialKit.model(for: bus)
        // Length around 10.4m, width around 2.5m, height around 3.2m
        XCTAssertEqual(m.maximum.x - m.minimum.x, 10.4, accuracy: 0.6)
        XCTAssertEqual(m.maximum.y - m.minimum.y, 2.5, accuracy: 0.4)
        XCTAssertGreaterThan(m.maximum.z, 2.8)
        XCTAssertEqual(m.minimum.z, 0, accuracy: 0.04)

        let frontDoor = try XCTUnwrap(bus.connectors.first { $0.name == "frontDoor" })
        let rearDoor = try XCTUnwrap(bus.connectors.first { $0.name == "rearDoor" })
        XCTAssertGreaterThan(frontDoor.position.x, rearDoor.position.x)
        XCTAssertEqual(frontDoor.normal, Map3DPoint(0, -1, 0))
    }

    func testOnDemandPackDeterminism() {
        let a = Map3DCommercialKit.model(for: .departmentStore)
        _ = Map3DCommercialKit.model(for: .transitFeederBus)
        XCTAssertEqual(a.vertices, Map3DCommercialKit.model(for: .departmentStore).vertices)

        let pack = Map3DModelPack(commercialKit: [.departmentStore, .transitFeederBus])
        XCTAssertEqual(pack.models.count, 2)
        XCTAssertEqual(pack.index(of: "commercial-transitFeederBus"), 1)
    }

    /// Decision 1428: from farther the transit hub is its three studio
    /// buildings' far models (``Map3DCommercialPilot``) and nothing else of
    /// it, each where the scene stands it, on the scene's foot; the other
    /// scenes have none. The far layer before a big station draws that
    /// (``Map3DScene/Builder/commerceFarModels``,
    /// `Map3DStationCommerceTests`).
    func testTheTransitHubsFarModelIsTheStudioBuildingsFarModels() throws {
        let hub = try XCTUnwrap(Map3DCommercialKit.farModel(for: .stationTransitHub))
        XCTAssertEqual(hub.name, "commercial-example-stationTransitHub-far")
        let office = Map3DCommercialKit.model(for: .cornerOffice, far: true), bank = Map3DCommercialKit.model(for: .bankBranch, far: true)
        let entrance = Map3DCommercialKit.model(for: .metroEntrance, far: true)
        XCTAssertEqual(hub.triangleCount, office.triangleCount + bank.triangleCount + entrance.triangleCount)
        XCTAssertEqual(hub.triangleCount, 1_072 + 506 + 244)
        let near = Map3DCommercialPilot.parts.reduce(0) { $0 + Map3DCommercialKit.model(for: $1, far: false).triangleCount }
        XCTAssertLessThan(hub.triangleCount * 2, near, "the far models, not the near ones")
        XCTAssertTrue(Set(hub.vertices.map(\.color)).isSubset(of: Set(Map3DCommercialPilot.meshPalette)), "no paving, road, stall or bus")
        // Where `Example.stationTransitHub` stands them (to the right is
        // -y): the office 9 m back and 9.2 m right, the bank 12 m forward
        // and 10 m right, turned round, the entrance 2 m back and 10 m left.
        XCTAssertEqual(hub.minimum.x, office.minimum.x - 9, accuracy: 0.001)
        XCTAssertEqual(hub.maximum.x, 12 - bank.minimum.x, accuracy: 0.001)
        XCTAssertEqual(hub.minimum.y, -10 - bank.maximum.y, accuracy: 0.001)
        XCTAssertEqual(hub.maximum.y, 10 + entrance.maximum.y, accuracy: 0.001)
        // On the scene's foot, not on its paving, which is not drawn.
        XCTAssertEqual(hub.minimum.z, 0, accuracy: 0.001)
        XCTAssertEqual(hub.maximum.z, office.maximum.z, accuracy: 0.001)
        // Decision 1669: commercialAvenue (yellowCafe) and
        // neighborhoodRetailCorner (supermarket + stackedShopHouse) now also
        // carry Wave B3-A studio far models; nightMarketAlley has none.
        let avenueFar = try XCTUnwrap(Map3DCommercialKit.farModel(for: .commercialAvenue))
        XCTAssertEqual(avenueFar.triangleCount, Map3DCommercialKit.model(for: .yellowCafe, far: true).triangleCount)
        let cornerFar = try XCTUnwrap(Map3DCommercialKit.farModel(for: .neighborhoodRetailCorner))
        XCTAssertEqual(
            cornerFar.triangleCount,
            Map3DCommercialKit.model(for: .supermarket, far: true).triangleCount
                + Map3DCommercialKit.model(for: .stackedShopHouse, far: true).triangleCount
        )
        XCTAssertNil(Map3DCommercialKit.farModel(for: .nightMarketAlley))
        // The scene in full keeps its name and everything of it.
        let whole = Map3DCommercialKit.model(for: .stationTransitHub)
        XCTAssertEqual(whole.name, "commercial-example-stationTransitHub")
        XCTAssertGreaterThan(whole.triangleCount, near)
    }

    private func ray(from origin: Map3DPoint, vertices: [Map3DVertex]) -> Float {
        let direction = Map3DPoint(-1, 0, 0)
        var result = Float.infinity
        for i in stride(from: 0, to: vertices.count, by: 3) {
            if vertices[i].color == Map3DPalette.glazing { continue }
            let p = vertices[i..<i + 3].map { Map3DPoint($0.x, $0.y, $0.z) }
            let e = p[1] - p[0], f = p[2] - p[0]
            let h = direction.cross(f)
            let det = e.dot(h)
            if abs(det) < 0.000001 { continue }
            let s = origin - p[0]
            let u = s.dot(h) / det
            let q = s.cross(e)
            let v = direction.dot(q) / det
            let d = f.dot(q) / det
            if u >= -0.00001 && v >= -0.00001 && u + v <= 1.00001 && d > 0.00001 {
                result = min(result, d)
            }
        }
        return result
    }
}
