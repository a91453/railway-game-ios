import Foundation
@testable import GamePresentation
import XCTest

/// Phase 2b (docs/research/MAP3D_TRAIN_FIRST_TIERING_PERF_ANIM_SPEC_2026-12-03.md §2.1):
/// Proves that every face of ``Map3DBoxInstance`` has strict outward
/// counter-clockwise winding in both world space and Metal NDC under
/// ``Map3DCamera/viewProjection``, and guards the Metal encoder state in
/// `Map3DMetalView.swift` (`setFrontFacing(.counterClockwise)`, `.back` culling
/// scoped to `farBoxes`, and `visibleNearest` front-to-back chunk submission).
final class Map3DBoxBackfaceCullingTests: XCTestCase {
    private static func project(_ point: Map3DPoint, through matrix: Map3DMatrix) -> (x: Float, y: Float, w: Float) {
        let m = matrix.columns
        let x = m[0] * point.x + m[4] * point.y + m[8] * point.z + m[12]
        let y = m[1] * point.x + m[5] * point.y + m[9] * point.z + m[13]
        let w = m[3] * point.x + m[7] * point.y + m[11] * point.z + m[15]
        return (x / w, y / w, w)
    }

    func testEveryBoxFaceIsStrictlyOutwardCCWInWorldSpace() throws {
        let angles: [Float] = (0..<8).map { Float($0) * .pi / 4 }
        for angle in angles {
            let along = Map3DPoint(cosf(angle), 0, sinf(angle))
            for capped in [true, false] {
                let box = try XCTUnwrap(Map3DBoxInstance(
                    base: Map3DPoint(12, 4, -8),
                    along: along,
                    length: 14,
                    width: 9,
                    height: 22,
                    top: Map3DPalette.roof,
                    side: Map3DPalette.concrete,
                    topPaint: nil,
                    frontPaint: nil,
                    flankPaint: nil,
                    capped: capped
                ))
                let faceRange = capped ? 0..<5 : 1..<5
                for face in faceRange {
                    let corners = (0..<4).map { box.vertex(face: face, corner: $0) }
                    for tri in [[0, 1, 2], [0, 2, 3]] {
                        let a = corners[tri[0]].position
                        let b = corners[tri[1]].position
                        let c = corners[tri[2]].position
                        let cross = (b - a).cross(c - a)
                        let outward = Map3DPoint(corners[tri[0]].nx, corners[tri[0]].ny, corners[tri[0]].nz)
                        XCTAssertGreaterThan(cross.dot(outward), 1e-3,
                                             "angle=\(angle) capped=\(capped) face=\(face) tri=\(tri) must wind outward CCW")
                    }
                }
            }
        }
    }

    func testFrontFacesWindCCWAndBackFacesWindCWInMetalNDC() throws {
        let box = try XCTUnwrap(Map3DBoxInstance(
            base: Map3DPoint(0, 0, 0),
            along: Map3DPoint(1, 0, 0),
            length: 20,
            width: 14,
            height: 30,
            top: Map3DPalette.roof,
            side: Map3DPalette.concrete,
            topPaint: nil,
            frontPaint: nil,
            flankPaint: nil,
            capped: true
        ))
        // Tilted camera looking at the origin from south-east and above:
        // top (+y), front (+x), and right (+z) face the camera; back (-x) and left (-z) face away.
        var camera = Map3DCamera(target: Map3DPoint(0, 10, 0), distance: 120, heading: -Float.pi / 4, viewport: (390, 844))
        camera.pitch = 45 * .pi / 180
        let vp = camera.viewProjection
        let eye = camera.eye

        var frontFaces = 0
        var backFaces = 0
        for face in 0..<5 {
            let corners = (0..<4).map { box.vertex(face: face, corner: $0) }
            let centre = (corners[0].position + corners[1].position + corners[2].position + corners[3].position) * 0.25
            let normal = Map3DPoint(corners[0].nx, corners[0].ny, corners[0].nz)
            let facingCamera = normal.dot(eye - centre) > 0
            if facingCamera { frontFaces += 1 } else { backFaces += 1 }

            for tri in [[0, 1, 2], [0, 2, 3]] {
                let p0 = Self.project(corners[tri[0]].position, through: vp)
                let p1 = Self.project(corners[tri[1]].position, through: vp)
                let p2 = Self.project(corners[tri[2]].position, through: vp)
                XCTAssertGreaterThan(p0.w, 0)
                XCTAssertGreaterThan(p1.w, 0)
                XCTAssertGreaterThan(p2.w, 0)
                // Positive signed area in NDC (+x right, +y up) == MTLWinding.counterClockwise.
                let signedArea2 = (p1.x - p0.x) * (p2.y - p0.y) - (p1.y - p0.y) * (p2.x - p0.x)
                if facingCamera {
                    XCTAssertGreaterThan(signedArea2, 0, "front-facing face \(face) must be CCW in Metal NDC")
                } else {
                    XCTAssertLessThan(signedArea2, 0, "back-facing face \(face) must be CW (culled by .back) in Metal NDC")
                }
            }
        }
        XCTAssertEqual(frontFaces, 3, "expect top + 2 visible side faces from oblique view")
        XCTAssertEqual(backFaces, 2, "expect 2 hidden side faces culled by .back")
    }

    func testMetalViewEnablesCounterClockwiseBackfaceCullingForBoxesAndNearestFirstOrder() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DMetalView.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("encoder.setFrontFacing(.counterClockwise)"),
                      "Metal defaults to .clockwise; must explicitly set .counterClockwise before .back culling")
        XCTAssertTrue(source.contains("for chunk in visibleNearest"),
                      "Opaque chunks must submit in nearestFirst order for Early-Z / HSR")
        let farBoxesRange = try XCTUnwrap(source.range(of: "if !farBoxes.isEmpty {"))
        let farBoxesTail = source[farBoxesRange.lowerBound...]
        let cullBackRange = try XCTUnwrap(farBoxesTail.range(of: "encoder.setCullMode(.back)"),
                                          "boxPipeline / boxSeeThroughPipeline must enable .back culling")
        let restoreNoneRange = try XCTUnwrap(farBoxesTail[cullBackRange.upperBound...].range(of: "encoder.setCullMode(.none)"),
                                             "must restore .none culling immediately after farBoxes")
        XCTAssertLessThan(cullBackRange.lowerBound, restoreNoneRange.lowerBound)
    }

    /// Decision 1212: `Map3DSunShadow.Region.matrix` uses the same left-handed
    /// NDC handedness as `Map3DCamera`, so sun-facing box faces wind CCW and
    /// back-facing faces wind CW and are culled by `.back` when `drawSunMap`
    /// sets `.counterClockwise`.
    func testSunShadowMatrixPreservesOutwardCCWWindingForBoxes() throws {
        let sunDirections = [
            Map3DLighting(minute: 8 * 60).sunDirection,
            Map3DLighting(minute: 12 * 60).sunDirection,
            Map3DLighting(minute: 16 * 60).sunDirection,
        ]
        for angle in [Float(0), Float.pi / 4, Float.pi / 2] {
            let box = try XCTUnwrap(Map3DBoxInstance(
                base: Map3DPoint(40, 0, -25),
                along: Map3DPoint(cosf(angle), 0, sinf(angle)),
                length: 16,
                width: 12,
                height: 28,
                top: Map3DPalette.roof,
                side: Map3DPalette.concrete,
                topPaint: nil,
                frontPaint: nil,
                flankPaint: nil,
                capped: true
            ))
            for sun in sunDirections {
                let region = try XCTUnwrap(Map3DSunShadow.region(target: box.base, distance: 800, sun: sun, size: 2_048))
                let matrix = region.matrix
                let sunWay = Map3DSunShadow.sunWay(sun)
                var frontFaces = 0
                var backFaces = 0
                for face in 0..<5 {
                    let corners = (0..<4).map { box.vertex(face: face, corner: $0) }
                    let normal = Map3DPoint(corners[0].nx, corners[0].ny, corners[0].nz)
                    let dot = normal.dot(sunWay)
                    if abs(dot) < 1e-3 { continue }
                    let facingSun = dot > 0
                    if facingSun { frontFaces += 1 } else { backFaces += 1 }
                    for tri in [[0, 1, 2], [0, 2, 3]] {
                        let p0 = Self.project(corners[tri[0]].position, through: matrix)
                        let p1 = Self.project(corners[tri[1]].position, through: matrix)
                        let p2 = Self.project(corners[tri[2]].position, through: matrix)
                        let signedArea2 = (p1.x - p0.x) * (p2.y - p0.y) - (p1.y - p0.y) * (p2.x - p0.x)
                        if facingSun {
                            XCTAssertGreaterThan(signedArea2, 0, "sun-facing face \(face) must be CCW in sun NDC")
                        } else {
                            XCTAssertLessThan(signedArea2, 0, "away-facing face \(face) must be CW (culled by .back) in sun NDC")
                        }
                    }
                }
                XCTAssertGreaterThanOrEqual(frontFaces, 1)
                XCTAssertGreaterThanOrEqual(backFaces, 1)
            }
        }
    }

    func testMetalViewDrawSunMapEnablesCCWBackfaceCullingForBatchedFarBoxes() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/Map3D/Map3DMetalView.swift"), encoding: .utf8)
        let sunStart = try XCTUnwrap(source.range(of: "private func drawSunMap("))
        let sunBody = source[sunStart.lowerBound...]
        XCTAssertTrue(sunBody.contains("encoder.setFrontFacing(.counterClockwise)"))
        let boxBatchStart = try XCTUnwrap(sunBody.range(of: "encoder.setRenderPipelineState(sunDrawing.boxes)"))
        let afterBoxes = sunBody[boxBatchStart.lowerBound...]
        let cullBack = try XCTUnwrap(afterBoxes.range(of: "encoder.setCullMode(.back)"))
        let restoreNone = try XCTUnwrap(afterBoxes[cullBack.upperBound...].range(of: "encoder.setCullMode(.none)"))
        XCTAssertLessThan(cullBack.lowerBound, restoreNone.lowerBound)
    }
}
