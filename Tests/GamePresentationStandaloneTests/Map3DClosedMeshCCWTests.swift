import Foundation
@testable import GamePresentation
import XCTest

final class Map3DClosedMeshCCWTests: XCTestCase {
    private static func makeCubeVertices(invertedWinding: Bool = false, invertedNormals: Bool = false) -> [Map3DVertex] {
        let corners: [(Float, Float, Float)] = [
            (0, 0, 0), (1, 0, 0), (1, 1, 0), (0, 1, 0),
            (0, 0, 1), (1, 0, 1), (1, 1, 1), (0, 1, 1),
        ]
        let quads: [([Int], (Float, Float, Float))] = [
            ([0, 3, 2, 1], (0, 0, -1)),
            ([4, 5, 6, 7], (0, 0, 1)),
            ([0, 1, 5, 4], (0, -1, 0)),
            ([2, 3, 7, 6], (0, 1, 0)),
            ([1, 2, 6, 5], (1, 0, 0)),
            ([3, 0, 4, 7], (-1, 0, 0)),
        ]
        var out: [Map3DVertex] = []
        for (q, n) in quads {
            let ns: Float = invertedNormals ? -1 : 1
            let normal = Map3DPoint(n.0 * ns, n.1 * ns, n.2 * ns)
            let p0 = Map3DPoint(corners[q[0]].0, corners[q[0]].1, corners[q[0]].2)
            let p1 = Map3DPoint(corners[q[1]].0, corners[q[1]].1, corners[q[1]].2)
            let p2 = Map3DPoint(corners[q[2]].0, corners[q[2]].1, corners[q[2]].2)
            let p3 = Map3DPoint(corners[q[3]].0, corners[q[3]].1, corners[q[3]].2)
            if invertedWinding {
                out.append(Map3DVertex(p0, normal: normal, color: 0xFFFF_FFFF))
                out.append(Map3DVertex(p2, normal: normal, color: 0xFFFF_FFFF))
                out.append(Map3DVertex(p1, normal: normal, color: 0xFFFF_FFFF))
                out.append(Map3DVertex(p0, normal: normal, color: 0xFFFF_FFFF))
                out.append(Map3DVertex(p3, normal: normal, color: 0xFFFF_FFFF))
                out.append(Map3DVertex(p2, normal: normal, color: 0xFFFF_FFFF))
            } else {
                out.append(Map3DVertex(p0, normal: normal, color: 0xFFFF_FFFF))
                out.append(Map3DVertex(p1, normal: normal, color: 0xFFFF_FFFF))
                out.append(Map3DVertex(p2, normal: normal, color: 0xFFFF_FFFF))
                out.append(Map3DVertex(p0, normal: normal, color: 0xFFFF_FFFF))
                out.append(Map3DVertex(p2, normal: normal, color: 0xFFFF_FFFF))
                out.append(Map3DVertex(p3, normal: normal, color: 0xFFFF_FFFF))
            }
        }
        return out
    }

    func testSyntheticTopologyAndWindingChecks() {
        let validCube = Map3DClosedMeshAudit.audit(Self.makeCubeVertices())
        XCTAssertTrue(validCube.isClosedOutwardCCW)
        XCTAssertEqual(validCube.triangleCount, 12)
        XCTAssertEqual(validCube.boundaryEdgeCount, 0)
        XCTAssertEqual(validCube.inconsistentEdgeCount, 0)
        XCTAssertEqual(validCube.invertedNormalCount, 0)
        XCTAssertEqual(validCube.signedVolume, 1.0, accuracy: 1e-5)

        let clockwiseCube = Map3DClosedMeshAudit.audit(Self.makeCubeVertices(invertedWinding: true, invertedNormals: true))
        XCTAssertFalse(clockwiseCube.isClosedOutwardCCW)
        XCTAssertLessThan(clockwiseCube.signedVolume, 0)

        let mismatchedNormals = Map3DClosedMeshAudit.audit(Self.makeCubeVertices(invertedWinding: false, invertedNormals: true))
        XCTAssertFalse(mismatchedNormals.isClosedOutwardCCW)
        XCTAssertEqual(mismatchedNormals.invertedNormalCount, 12)

        // Open box (missing one face)
        let openCube = Map3DClosedMeshAudit.audit(Array(Self.makeCubeVertices().dropLast(6)))
        XCTAssertFalse(openCube.isClosedOutwardCCW)
        XCTAssertGreaterThan(openCube.boundaryEdgeCount, 0)

        // Back-to-back double-sided thin sheet
        let p0 = Map3DPoint(0, 0, 0), p1 = Map3DPoint(1, 0, 0), p2 = Map3DPoint(1, 1, 0)
        let doubleSided = [
            Map3DVertex(p0, normal: Map3DPoint(0, 0, 1), color: 0xFFFF_FFFF),
            Map3DVertex(p1, normal: Map3DPoint(0, 0, 1), color: 0xFFFF_FFFF),
            Map3DVertex(p2, normal: Map3DPoint(0, 0, 1), color: 0xFFFF_FFFF),
            Map3DVertex(p0, normal: Map3DPoint(0, 0, -1), color: 0xFFFF_FFFF),
            Map3DVertex(p2, normal: Map3DPoint(0, 0, -1), color: 0xFFFF_FFFF),
            Map3DVertex(p1, normal: Map3DPoint(0, 0, -1), color: 0xFFFF_FFFF),
        ]
        let sheetReport = Map3DClosedMeshAudit.audit(doubleSided)
        XCTAssertFalse(sheetReport.isClosedOutwardCCW)
    }

    func testAuditStandardPackModelsAndPackingPrecision() throws {
        let pack = Map3DModelPack.standard
        let closedIndices = Map3DClosedMeshAudit.closedCCWModelIndices(in: pack.models)

        // Verify all closed models satisfy strict invariants, and check expected families.
        XCTAssertGreaterThan(closedIndices.count, 500)

        let expectedClosed = [
            "prop-tree-sakura", "prop-tree-sakura-far",
            "prop-tree-icho", "prop-tree-icho-far",
            "prop-tree-broadleaf", "prop-tree-broadleaf-far",
            "prop-tree-spruce", "prop-tree-spruce-far",
            "prop-tree-cypress", "prop-tree-cypress-far",
            "prop-tree-palm", "prop-tree-palm-far",
            "prop-shrub-round", "prop-shrub-round-far",
            "prop-shrub-bank", "prop-shrub-bank-far",
            "prop-shrub-flower", "prop-shrub-flower-far",
            "prop-tree-banyan", "prop-tree-banyan-far",
            "life-keiWagon", "life-keiTruck",
            "life-scooter", "life-doubleDecker", "life-minibus",
            "ped-office-standing",
            "set-emu3000-head", "set-emu800-head", "set-emu900-head",
            "aircraft-narrowJet-single",
        ]
        for name in expectedClosed {
            let idx = try XCTUnwrap(pack.index(of: name), "Missing expected model \(name)")
            XCTAssertTrue(closedIndices.contains(idx), "Expected \(name) to be closed outward CCW")
        }

        // Thin sheets / transparent glass / open-edge shells must stay excluded (.none cull mode).
        for (index, model) in pack.models.enumerated() {
            if model.name.hasPrefix("light-set-") || model.vertices.contains(where: \.isTransparentGlass) {
                XCTAssertFalse(closedIndices.contains(index), "\(model.name) must not use .back culling")
            }
            if closedIndices.contains(index) {
                let report = Map3DClosedMeshAudit.audit(model)
                XCTAssertTrue(report.isClosedOutwardCCW)
                XCTAssertGreaterThan(report.signedVolume, 0)
                XCTAssertEqual(report.boundaryEdgeCount, 0)
                XCTAssertEqual(report.invertedNormalCount, 0)
            }
        }

        // Check layer range (Int16 lossless) and octahedral normal round-trip accuracy across all models.
        var maxNormalCompErr: Float = 0
        for model in pack.models {
            for v in model.vertices {
                XCTAssertEqual(v.layer, v.layer.rounded(), "Non-integer layer in \(model.name): \(v.layer)")
                XCTAssertGreaterThanOrEqual(v.layer, Float(Int16.min))
                XCTAssertLessThanOrEqual(v.layer, Float(Int16.max))

                let packed = Map3DPackedVertex(v)
                XCTAssertEqual(packed.layer, Int16(v.layer))

                let len = (v.nx * v.nx + v.ny * v.ny + v.nz * v.nz).squareRoot()
                guard len > 1e-6 else { continue }
                let dec = Map3DPackedVertex.decodeOctNormal(x: packed.octX, y: packed.octY)
                let compErr = max(
                    abs(dec.x - v.nx / len),
                    max(abs(dec.y - v.ny / len), abs(dec.z - v.nz / len))
                )
                if compErr > maxNormalCompErr { maxNormalCompErr = compErr }
            }
        }
        XCTAssertLessThan(maxNormalCompErr, 1e-4)
    }
}
