import XCTest
@testable import GamePresentation

final class Map3DGPUPackingTests: XCTestCase {
    func testPackedVertexMemoryLayoutMatchesMetalDescriptor() {
        XCTAssertEqual(MemoryLayout<Map3DPackedVertex>.stride, 32)
        XCTAssertEqual(MemoryLayout<Map3DPackedVertex>.size, 32)
        XCTAssertEqual(MemoryLayout<Map3DPackedVertex>.offset(of: \.x), 0)
        XCTAssertEqual(MemoryLayout<Map3DPackedVertex>.offset(of: \.octX), 12)
        XCTAssertEqual(MemoryLayout<Map3DPackedVertex>.offset(of: \.octY), 14)
        XCTAssertEqual(MemoryLayout<Map3DPackedVertex>.offset(of: \.color), 16)
        XCTAssertEqual(MemoryLayout<Map3DPackedVertex>.offset(of: \.u), 20)
        XCTAssertEqual(MemoryLayout<Map3DPackedVertex>.offset(of: \.v), 24)
        XCTAssertEqual(MemoryLayout<Map3DPackedVertex>.offset(of: \.layer), 28)
        XCTAssertEqual(MemoryLayout<Map3DPackedVertex>.offset(of: \.pad), 30)
    }

    func testPackedInstanceMemoryLayoutMatchesMetalStruct() {
        XCTAssertEqual(MemoryLayout<Map3DPackedInstance>.stride, 56)
        XCTAssertEqual(MemoryLayout<Map3DPackedInstance>.size, 56)
        XCTAssertEqual(MemoryLayout<Map3DPackedInstance>.offset(of: \.c0x), 0)
        XCTAssertEqual(MemoryLayout<Map3DPackedInstance>.offset(of: \.c1x), 12)
        XCTAssertEqual(MemoryLayout<Map3DPackedInstance>.offset(of: \.c2x), 24)
        XCTAssertEqual(MemoryLayout<Map3DPackedInstance>.offset(of: \.c3x), 36)
        XCTAssertEqual(MemoryLayout<Map3DPackedInstance>.offset(of: \.stripeRGBA), 48)
        XCTAssertEqual(MemoryLayout<Map3DPackedInstance>.offset(of: \.flags), 52)
    }

    func testOctahedralNormalRoundTripsCardinalAndArbitraryDirections() {
        let cardinals: [Map3DPoint] = [
            Map3DPoint(1, 0, 0), Map3DPoint(-1, 0, 0),
            Map3DPoint(0, 1, 0), Map3DPoint(0, -1, 0),
            Map3DPoint(0, 0, 1), Map3DPoint(0, 0, -1),
        ]
        for dir in cardinals {
            let enc = Map3DPackedVertex.encodeOctNormal(nx: dir.x, ny: dir.y, nz: dir.z)
            let dec = Map3DPackedVertex.decodeOctNormal(x: enc.x, y: enc.y)
            XCTAssertEqual(dec.x, dir.x, accuracy: 1e-4)
            XCTAssertEqual(dec.y, dir.y, accuracy: 1e-4)
            XCTAssertEqual(dec.z, dir.z, accuracy: 1e-4)
        }

        // Sweep across hemisphere & negative-Z octants (36 × 18 = 648 directions).
        var maxError: Float = 0
        for phiStep in -8...8 {
            let phi = Float(phiStep) * (.pi / 18)
            let cosPhi = cos(phi), sinPhi = sin(phi)
            for thetaStep in 0..<36 {
                let theta = Float(thetaStep) * (.pi / 18)
                let nx = cosPhi * cos(theta)
                let ny = sinPhi
                let nz = cosPhi * sin(theta)
                let enc = Map3DPackedVertex.encodeOctNormal(nx: nx, ny: ny, nz: nz)
                let dec = Map3DPackedVertex.decodeOctNormal(x: enc.x, y: enc.y)
                let err = ((dec.x - nx) * (dec.x - nx) + (dec.y - ny) * (dec.y - ny) + (dec.z - nz) * (dec.z - nz)).squareRoot()
                if err > maxError { maxError = err }
            }
        }
        XCTAssertLessThan(maxError, 0.00025, "16-bit octahedral normal error must stay below 0.00025")
    }

    func testPackedVertexPreservesFarOriginUVsAndAllLayers() {
        // 350 km from Taipei origin (Kaohsiung HSR): Float32 UVs must stay exact.
        let v = Map3DVertex(
            Map3DPoint(12_345.5, 18.25, 350_000.75),
            normal: Map3DPoint(0, 1, 0),
            color: 0xFFAABBCC,
            u: 1543.1875,
            v: 43_750.09375,
            layer: 274
        )
        let packed = Map3DPackedVertex(v)
        XCTAssertEqual(packed.x, v.x)
        XCTAssertEqual(packed.y, v.y)
        XCTAssertEqual(packed.z, v.z)
        XCTAssertEqual(packed.color, v.color)
        XCTAssertEqual(packed.u, v.u)
        XCTAssertEqual(packed.v, v.v)
        XCTAssertEqual(packed.layer, 274)

        let negativeLayer = Map3DVertex(Map3DPoint(0, 0, 0), normal: Map3DPoint(0, 0, -1), color: 0xFF000000, layer: Map3DVertex.water)
        XCTAssertEqual(Map3DPackedVertex(negativeLayer).layer, -3)

        let unpacked = Map3DPackedVertex.unpack([packed, Map3DPackedVertex(negativeLayer)])
        XCTAssertEqual(unpacked.count, 2)
        XCTAssertEqual(unpacked[0].x, v.x)
        XCTAssertEqual(unpacked[0].y, v.y)
        XCTAssertEqual(unpacked[0].z, v.z)
        XCTAssertEqual(unpacked[0].color, v.color)
        XCTAssertEqual(unpacked[0].u, v.u)
        XCTAssertEqual(unpacked[0].v, v.v)
        XCTAssertEqual(unpacked[0].layer, v.layer)
        XCTAssertEqual(unpacked[1].layer, Float(-3))
    }

    func testPackedInstancePreservesAffineTransformStripeAndLit() {
        var inst = Map3DInstance(
            model: 7,
            transform: [
                0.5, 0.0, 0.866, 0.0,
                0.0, 1.0, 0.0, 0.0,
                -0.866, 0.0, 0.5, 0.0,
                1234.5, 22.0, -5678.25, 1.0,
            ],
            stripe: (0.2, 0.6, 1.0)
        )
        inst.lit = 1.0
        let packed = inst.packed
        XCTAssertEqual(packed.c0x, 0.5)
        XCTAssertEqual(packed.c0z, 0.866)
        XCTAssertEqual(packed.c1y, 1.0)
        XCTAssertEqual(packed.c2x, -0.866)
        XCTAssertEqual(packed.c3x, 1234.5)
        XCTAssertEqual(packed.c3y, 22.0)
        XCTAssertEqual(packed.c3z, -5678.25)
        XCTAssertEqual(packed.stripeRGBA & 0xFF, 51)          // 0.2 * 255
        XCTAssertEqual((packed.stripeRGBA >> 8) & 0xFF, 153)  // 0.6 * 255
        XCTAssertEqual((packed.stripeRGBA >> 16) & 0xFF, 255) // 1.0 * 255
        XCTAssertEqual((packed.stripeRGBA >> 24) & 0xFF, 255) // lit = 1.0
        XCTAssertEqual(packed.flags, 0)
    }

    func testUInt16IndexPackingThreshold() {
        XCTAssertTrue(Map3DPackedVertex.canUseUInt16Indices(vertexCount: 0))
        XCTAssertTrue(Map3DPackedVertex.canUseUInt16Indices(vertexCount: 65_535))
        XCTAssertFalse(Map3DPackedVertex.canUseUInt16Indices(vertexCount: 65_536))
        XCTAssertEqual(Map3DPackedVertex.packUInt16Indices([0, 1, 2, 65_535]), [0, 1, 2, 65_535])
    }
}
