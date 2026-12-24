import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1664: Wave A1 street furniture (6 GLBs) and Wave A2 night-market,
/// park/plaza and freight/works miniature assets (7 models, 9 GLBs), decoded
/// from `Map3DMeshData` at `perMetre = 1000` with zero custom colours and
/// wired into kits and live 3D scene builders without modifying the locked
/// `Map3DModelPack.standard` table.
final class Map3DWaveAPropsTests: XCTestCase {
    private struct WaveA1Spec {
        let unit: Map3DStreetFurnitureWaveA1.Unit
        let triangles: Int
        let budget: Int
        let litFaces: Int
        let x: Float
        let y: Float
        let z: Float
    }

    private struct WaveA2Spec {
        let unit: Map3DMarketParkWorksWaveA2.Unit
        let far: Bool
        let triangles: Int
        let budget: Int
        let x: Float
        let y: Float
        let z: Float
    }

    private let waveA1Specs: [WaveA1Spec] = [
        .init(unit: .arterialLamp, triangles: 160, budget: 180, litFaces: 2, x: 0.60, y: 3.20, z: 10.20),
        .init(unit: .busShelter, triangles: 356, budget: 380, litFaces: 0, x: 4.80, y: 1.90, z: 2.50),
        .init(unit: .parkingBarrier, triangles: 180, budget: 260, litFaces: 0, x: 4.60, y: 0.52, z: 1.15),
        .init(unit: .plazaBench, triangles: 128, budget: 220, litFaces: 0, x: 1.80, y: 0.56, z: 0.46),
        .init(unit: .retroLamp, triangles: 252, budget: 260, litFaces: 8, x: 0.68, y: 0.68, z: 4.20),
        .init(unit: .trashBin, triangles: 164, budget: 180, litFaces: 0, x: 0.56, y: 0.56, z: 1.05),
    ]

    private let waveA2Specs: [WaveA2Spec] = [
        .init(unit: .freightCargoCrates, far: false, triangles: 448, budget: 480, x: 5.40, y: 2.00, z: 1.65),
        .init(unit: .parkShelterPavilion, far: false, triangles: 384, budget: 450, x: 7.20, y: 4.20, z: 3.80),
        .init(unit: .plazaFountain, far: false, triangles: 504, budget: 550, x: 6.40, y: 6.40, z: 3.40),
        .init(unit: .plazaFountain, far: true, triangles: 216, budget: 220, x: 6.40, y: 6.40, z: 3.40),
        .init(unit: .stallCanopy, far: false, triangles: 412, budget: 550, x: 2.60, y: 2.00, z: 2.85),
        .init(unit: .stallUmbrella, far: false, triangles: 412, budget: 550, x: 2.50, y: 2.50, z: 2.60),
        .init(unit: .worksBulldozer, far: false, triangles: 504, budget: 600, x: 4.60, y: 2.70, z: 2.80),
        .init(unit: .worksTowerCrane, far: false, triangles: 1_168, budget: 1_200, x: 30.00, y: 4.60, z: 28.00),
        .init(unit: .worksTowerCrane, far: true, triangles: 376, budget: 500, x: 30.00, y: 4.60, z: 28.00),
    ]

    // MARK: - Wave A1 Decode, Palette, Emissive & Closed Topology

    func testWaveA1AllSixModelsDecodeWithinBudgetAndClosedBounds() throws {
        XCTAssertEqual(Map3DStreetFurnitureWaveA1.Unit.allCases.count, 6)
        XCTAssertEqual(Map3DStreetFurnitureWaveA1.encoded.count, 6)
        XCTAssertEqual(waveA1Specs.count, 6)

        let palette = Set(Map3DStreetFurnitureWaveA1.meshPalette)
        var totalTriangles = 0

        for spec in waveA1Specs {
            let label = spec.unit.rawValue
            let model = try XCTUnwrap(Map3DStreetFurnitureWaveA1.model(spec.unit), label)
            XCTAssertEqual(model.name, label)
            XCTAssertEqual(model.triangleCount, spec.triangles, label)
            XCTAssertLessThanOrEqual(model.triangleCount, spec.budget, label)
            totalTriangles += model.triangleCount

            XCTAssertEqual(model.maximum.x - model.minimum.x, spec.x, accuracy: 0.01, label + " X")
            XCTAssertEqual(model.maximum.y - model.minimum.y, spec.y, accuracy: 0.01, label + " Y")
            XCTAssertEqual(model.maximum.z - model.minimum.z, spec.z, accuracy: 0.01, label + " Z")
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.001, label + " stands on z=0")

            for v in model.vertices {
                XCTAssertTrue([v.x, v.y, v.z, v.nx, v.ny, v.nz].allSatisfy(\.isFinite), label)
                XCTAssertEqual(v.color >> 24, 255, label + " opaque")
                XCTAssertTrue(palette.contains(v.color), label + " palette colour")
                XCTAssertEqual(v.nx * v.nx + v.ny * v.ny + v.nz * v.nz, 1, accuracy: 0.0001, label)
            }

            let audit = Map3DClosedMeshAudit.audit(model)
            XCTAssertTrue(audit.isClosedOutwardCCW, label + " closed outward CCW")
            XCTAssertEqual(audit.boundaryEdgeCount, 0, label)
            XCTAssertEqual(audit.degenerateTriangleCount, 0, label)
        }

        XCTAssertEqual(totalTriangles, 1_240)
    }

    func testWaveA1PaletteMatchesMap3DPaletteAndOnlyTwoLampsGlow() throws {
        let expectedHex: [UInt32] = [
            0xCFCBC2, 0x8A9099, 0xC8CDD2, 0x4F5660, 0x30363D,
            0x7A93A6, 0x9A7657, 0x5A4E4A, 0x2F6DB5, 0x3C8A5A,
            0xB56A4C, 0xF1EBE0, 0xA8904A, 0xE5C581, 0xFFE2A6,
        ]
        XCTAssertEqual(Map3DStreetFurnitureWaveA1.meshPalette.count, 15)
        XCTAssertEqual(Map3DStreetFurnitureWaveA1.meshPalette, expectedHex.map(Map3DColor.rgb))

        for spec in waveA1Specs {
            let model = try XCTUnwrap(Map3DStreetFurnitureWaveA1.model(spec.unit))
            let glowing = model.vertices.filter { $0.layer == Map3DVertex.glowing }
            XCTAssertEqual(glowing.count, spec.litFaces * 3, spec.unit.rawValue)
            XCTAssertTrue(glowing.allSatisfy { $0.color == Map3DPalette.tunnelLamp }, spec.unit.rawValue)
            if spec.litFaces == 0 {
                XCTAssertTrue(model.vertices.allSatisfy { $0.layer == Map3DVertex.plain }, spec.unit.rawValue)
            }
        }

        // Arterial lamp emits from its downward LED lens out over +Y (~2.81 m, Z ~9.85 m).
        let arterial = try XCTUnwrap(Map3DStreetFurnitureWaveA1.streetLamp(arterial: true))
        let arterialGlow = arterial.vertices.filter(\.glows)
        XCTAssertEqual(arterialGlow.count, 6)
        XCTAssertTrue(arterialGlow.allSatisfy { $0.nz < -0.9 })
        let avgY = arterialGlow.map(\.y).reduce(0, +) / Float(arterialGlow.count)
        let avgZ = arterialGlow.map(\.z).reduce(0, +) / Float(arterialGlow.count)
        XCTAssertEqual(avgY, Map3DStreetFurnitureWaveA1.arterialLampReach, accuracy: 0.05)
        XCTAssertEqual(avgZ, 9.85, accuracy: 0.05)

        // Retro lamp emits symmetrically across its 4 lantern faces (8 triangles).
        let retro = try XCTUnwrap(Map3DStreetFurnitureWaveA1.streetLamp(arterial: false))
        let retroGlow = retro.vertices.filter(\.glows)
        XCTAssertEqual(retroGlow.count, 24)
        XCTAssertEqual(retroGlow.map(\.x).reduce(0, +) / Float(retroGlow.count), 0, accuracy: 0.01)
        XCTAssertEqual(retroGlow.map(\.y).reduce(0, +) / Float(retroGlow.count), 0, accuracy: 0.01)

        // Quarter-turn helper preserves closed topology and swaps X/Y extents cleanly.
        let turned = try XCTUnwrap(Map3DStreetFurnitureWaveA1.model(.busShelter, facingPlusX: true))
        XCTAssertEqual(turned.triangleCount, 356)
        XCTAssertEqual(turned.maximum.x - turned.minimum.x, 1.90, accuracy: 0.01)
        XCTAssertEqual(turned.maximum.y - turned.minimum.y, 4.80, accuracy: 0.01)
        XCTAssertTrue(Map3DClosedMeshAudit.audit(turned).isClosedOutwardCCW)
    }

    // MARK: - Wave A2 Decode, Palette, Dual LOD & Closed Topology

    func testWaveA2AllNineGLBsDecodeWithinBudgetAndClosedBounds() throws {
        XCTAssertEqual(Map3DMarketParkWorksWaveA2.Unit.allCases.count, 7)
        XCTAssertEqual(Map3DMarketParkWorksWaveA2.encoded.count, 9)
        XCTAssertEqual(waveA2Specs.count, 9)

        let expectedHex: [UInt32] = [
            0xCFCBC2, 0xDDD2BE, 0x8A9099, 0xC8CDD2, 0x4F5660, 0x30363D,
            0x7A93A6, 0x9A7657, 0x5A4E4A, 0x2F6DB5, 0x3C8A5A, 0xB56A4C,
            0x9E5846, 0xF1EBE0, 0xA8904A, 0xE5C581, 0x86D3E3,
        ]
        XCTAssertEqual(Map3DMarketParkWorksWaveA2.meshPalette.count, 17)
        XCTAssertEqual(Map3DMarketParkWorksWaveA2.meshPalette, expectedHex.map(Map3DColor.rgb))

        let palette = Set(Map3DMarketParkWorksWaveA2.meshPalette)
        var totalTriangles = 0

        for spec in waveA2Specs {
            let label = spec.unit.rawValue + (spec.far ? "-far" : "")
            let model = try XCTUnwrap(Map3DMarketParkWorksWaveA2.model(spec.unit, far: spec.far), label)
            XCTAssertEqual(model.name, label)
            XCTAssertEqual(model.triangleCount, spec.triangles, label)
            XCTAssertLessThanOrEqual(model.triangleCount, spec.budget, label)
            totalTriangles += model.triangleCount

            XCTAssertEqual(model.maximum.x - model.minimum.x, spec.x, accuracy: 0.01, label + " X")
            XCTAssertEqual(model.maximum.y - model.minimum.y, spec.y, accuracy: 0.01, label + " Y")
            XCTAssertEqual(model.maximum.z - model.minimum.z, spec.z, accuracy: 0.01, label + " Z")
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.001, label + " stands on z=0")

            for v in model.vertices {
                XCTAssertTrue([v.x, v.y, v.z, v.nx, v.ny, v.nz].allSatisfy(\.isFinite), label)
                XCTAssertEqual(v.color >> 24, 255, label)
                XCTAssertEqual(v.layer, Map3DVertex.plain, label + " zero emissive")
                XCTAssertTrue(palette.contains(v.color), label + " palette colour")
                XCTAssertEqual(v.nx * v.nx + v.ny * v.ny + v.nz * v.nz, 1, accuracy: 0.0001, label)
                // Int16 millimetre safety margin (<= 32.767 m).
                XCTAssertLessThan(max(abs(v.x), max(abs(v.y), abs(v.z))), 32.0, label)
            }

            let audit = Map3DClosedMeshAudit.audit(model)
            XCTAssertTrue(audit.isClosedOutwardCCW, label + " closed outward CCW")
            XCTAssertEqual(audit.boundaryEdgeCount, 0, label)
            XCTAssertEqual(audit.degenerateTriangleCount, 0, label)
        }

        XCTAssertEqual(totalTriangles, 4_424)

        // Single-LOD units return nil for far requests.
        for unit in Map3DMarketParkWorksWaveA2.Unit.allCases where !unit.hasFar {
            XCTAssertNil(Map3DMarketParkWorksWaveA2.model(unit, far: true), unit.rawValue)
        }
    }

    func testWaveA2DualLODRatiosAndZeroEnvelopeDrift() throws {
        XCTAssertEqual(Map3DMarketParkWorksWaveA2.dualLODUnits, [.plazaFountain, .worksTowerCrane])
        for unit in Map3DMarketParkWorksWaveA2.dualLODUnits {
            let near = try XCTUnwrap(Map3DMarketParkWorksWaveA2.model(unit, far: false), unit.rawValue)
            let far = try XCTUnwrap(Map3DMarketParkWorksWaveA2.model(unit, far: true), unit.rawValue)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue + " far < 50% near")
            XCTAssertEqual(far.minimum.x, near.minimum.x, accuracy: 0.001, unit.rawValue + " min.x")
            XCTAssertEqual(far.maximum.x, near.maximum.x, accuracy: 0.001, unit.rawValue + " max.x")
            XCTAssertEqual(far.minimum.y, near.minimum.y, accuracy: 0.001, unit.rawValue + " min.y")
            XCTAssertEqual(far.maximum.y, near.maximum.y, accuracy: 0.001, unit.rawValue + " max.y")
            XCTAssertEqual(far.minimum.z, near.minimum.z, accuracy: 0.001, unit.rawValue + " min.z")
            XCTAssertEqual(far.maximum.z, near.maximum.z, accuracy: 0.001, unit.rawValue + " max.z")
        }

        // Tower crane sits at mast origin (X -9..+21 m) with grounded ballast blocks.
        let crane = try XCTUnwrap(Map3DMarketParkWorksWaveA2.worksTowerCrane)
        XCTAssertEqual(crane.minimum.x, -9.0, accuracy: 0.01)
        XCTAssertEqual(crane.maximum.x, 21.0, accuracy: 0.01)
    }

    // MARK: - Scene & Kit Wiring Integration

    func testStreetStopsAndStationKitAndPlatformPropsWireWaveA1() throws {
        // Map3DStreetStops bus shelter variant selection and decode.
        XCTAssertEqual(Map3DStreetStops.shelterVariant(for: .primary, pavement: 3.0, seed: 1), .cantileverWaveA1)
        XCTAssertEqual(Map3DStreetStops.shelterVariant(for: .trunk, pavement: 2.5, seed: 3), .cantileverWaveA1)
        XCTAssertEqual(Map3DStreetStops.shelterVariant(for: .primary, pavement: 2.0, seed: 1), .standard)
        let stopShelter = try XCTUnwrap(Map3DStreetStops.shelterModel(.cantileverWaveA1))
        XCTAssertEqual(stopShelter.triangleCount, 356)
        let stdShelter = try XCTUnwrap(Map3DStreetStops.shelterModel(.standard))
        XCTAssertEqual(stdShelter.name, Map3DProp.busStop.modelName)

        // StationKit modular parts wired to Wave A1 studio meshes.
        XCTAssertEqual(Map3DStationKit.model(for: .busShelter).triangleCount, 356)
        XCTAssertEqual(Map3DStationKit.model(for: .backlessBench).triangleCount, 128)
        XCTAssertEqual(Map3DStationKit.model(for: .binPair).triangleCount, 164)
        let lampPole = Map3DStationKit.model(for: .lampPole)
        XCTAssertEqual(lampPole.triangleCount, 252)
        XCTAssertEqual(lampPole.vertices.filter(\.glows).count, 24)

        // Platform recycling bin wired to Wave A1 trash-bin.
        XCTAssertEqual(Map3DScene.Builder.binMesh.triangleCount, 164)
    }

    func testCommercialParkAndWorksKitsWireWaveA1AndWaveA2() throws {
        // CommercialKit night market stalls & recycling bin.
        let fryer = Map3DCommercialKit.model(for: .nightMarketFryer)
        XCTAssertEqual(fryer.triangleCount, 412)
        XCTAssertEqual(fryer.maximum.x - fryer.minimum.x, 2.00, accuracy: 0.01, "front rotated to +X")
        XCTAssertEqual(fryer.maximum.y - fryer.minimum.y, 2.60, accuracy: 0.01)

        let cart = Map3DCommercialKit.model(for: .mobileFoodCart)
        XCTAssertEqual(cart.triangleCount, 412)
        XCTAssertEqual(cart.maximum.x - cart.minimum.x, 2.50, accuracy: 0.01)

        let recycling = Map3DCommercialKit.model(for: .commercialRecycling)
        XCTAssertEqual(recycling.triangleCount, 164)

        // CommercialKit examples carry glowing Wave A1 lamps while keeping transit hub farModel pure.
        let avenue = Map3DCommercialKit.model(for: .commercialAvenue)
        XCTAssertTrue(avenue.vertices.contains(where: \.glows))
        let hub = Map3DCommercialKit.model(for: .stationTransitHub)
        XCTAssertTrue(hub.vertices.contains(where: \.glows))
        let hubFar = try XCTUnwrap(Map3DCommercialKit.farModel(for: .stationTransitHub))
        XCTAssertFalse(hubFar.vertices.contains(where: \.glows))

        // ParkKit shade shelter pavilion & dual-LOD plaza fountain.
        let shelter = Map3DParkKit.model(for: .pergola)
        XCTAssertEqual(shelter.triangleCount, 384)
        let fountainNear = Map3DParkKit.model(for: .steppedFountain, far: false)
        let fountainFar = Map3DParkKit.model(for: .steppedFountain, far: true)
        XCTAssertEqual(fountainNear.triangleCount, 504)
        XCTAssertEqual(fountainFar.triangleCount, 216)
        let pocketFar = try XCTUnwrap(Map3DParkKit.farModel(for: .pocketPark))
        XCTAssertEqual(pocketFar.triangleCount, 216)
        XCTAssertNil(Map3DParkKit.farModel(for: .playground))

        // ParkKit examples include Wave A1 glowing retro lamps.
        for example in Map3DParkKit.Example.allCases {
            let model = Map3DParkKit.model(for: example)
            XCTAssertTrue(model.vertices.contains(where: \.glows), example.id)
        }

        // WorksKit bulldozer, dual-LOD tower crane, cargo crates & far example.
        XCTAssertEqual(Map3DWorksKit.model(for: .miniExcavator).triangleCount, 504)
        XCTAssertEqual(Map3DWorksKit.model(for: .crawlerCrane, far: false).triangleCount, 1_168)
        XCTAssertEqual(Map3DWorksKit.model(for: .crawlerCrane, far: true).triangleCount, 376)
        XCTAssertEqual(Map3DWorksKit.model(for: .ibcTank).triangleCount, 448)
        let construction = Map3DWorksKit.model(for: .construction)
        XCTAssertLessThanOrEqual(construction.triangleCount, 15_000)
        XCTAssertTrue(construction.vertices.contains { $0.color == Map3DPalette.slatGold })
        XCTAssertTrue(construction.vertices.contains { $0.color == Map3DPalette.awningCream })
        let constructionFar = try XCTUnwrap(Map3DWorksKit.farModel(for: .construction))
        XCTAssertEqual(constructionFar.triangleCount, 376)
        XCTAssertNil(Map3DWorksKit.farModel(for: .cargoDepot))

        // CityKit works yard & FreightYard contain Wave A1/A2 assets within budgets.
        let worksYard = Map3DScene.Builder.cityKitWorksYard
        XCTAssertLessThan(worksYard.mesh.triangleCount, 6_000)
        XCTAssertTrue(worksYard.mesh.vertices.contains { $0.color == Map3DPalette.awningCream })
        XCTAssertTrue(worksYard.mesh.vertices.contains { $0.color == Map3DPalette.terracottaTile })

        let goodsYard = Map3DFreightYard.mesh(.goods)
        XCTAssertTrue(goodsYard.vertices.contains { $0.color == Map3DPalette.awningCream })
        let stoneYard = Map3DFreightYard.mesh(.materials)
        XCTAssertTrue(stoneYard.vertices.contains { $0.color == Map3DPalette.slatGold })
    }
}
