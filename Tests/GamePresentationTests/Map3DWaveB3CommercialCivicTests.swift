import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1669: Wave B3-A studio commercial buildings (4 buildings, 8 GLBs)
/// and Wave B3-B studio civic halls (3 buildings, 6 GLBs), decoded from
/// `Map3DMeshData` at `perMetre = 1000` with zero custom colours, closed
/// outward CCW topology, near/far LOD budgets, and strict non-overwrite guards
/// for ``Map3DCommercialPilot``, Wave A1/A2 props, ``Map3DCivicRedesign``
/// (`.clinic`, `.communityHall`) and ``Map3DPlayerSchoolHospital``.
final class Map3DWaveB3CommercialCivicTests: XCTestCase {
    private struct CommercialSpec {
        let part: Map3DCommercialKit.Part
        let far: Bool
        let x: Float
        let y: Float
        let z: Float
        let triangles: Int
        let budget: Int
    }

    private struct CivicSpec {
        let unit: Map3DCivicWave2.Unit
        let far: Bool
        let x: Float
        let y: Float
        let z: Float
        let triangles: Int
        let budget: Int
        let symmetricY: Bool
    }

    private let commercialSpecs: [CommercialSpec] = [
        .init(part: .yellowCafe, far: false, x: 11.50, y: 13.00, z: 9.60, triangles: 1_278, budget: 1_300),
        .init(part: .yellowCafe, far: true, x: 11.50, y: 13.00, z: 9.60, triangles: 564, budget: 580),
        .init(part: .stackedShopHouse, far: false, x: 11.98, y: 8.50, z: 14.20, triangles: 1_392, budget: 1_500),
        .init(part: .stackedShopHouse, far: true, x: 11.95, y: 8.50, z: 14.20, triangles: 612, budget: 650),
        .init(part: .supermarket, far: false, x: 16.00, y: 22.00, z: 7.20, triangles: 936, budget: 1_100),
        .init(part: .supermarket, far: true, x: 16.00, y: 22.00, z: 7.20, triangles: 410, budget: 480),
        .init(part: .gasStation, far: false, x: 13.50, y: 16.00, z: 6.00, triangles: 754, budget: 950),
        .init(part: .gasStation, far: true, x: 13.50, y: 16.00, z: 6.00, triangles: 246, budget: 380),
    ]

    private let civicSpecs: [CivicSpec] = [
        .init(unit: .libraryCenter, far: false, x: 16.00, y: 18.00, z: 11.20, triangles: 1_324, budget: 1_400, symmetricY: false),
        .init(unit: .libraryCenter, far: true, x: 16.00, y: 18.00, z: 11.20, triangles: 580, budget: 580, symmetricY: false),
        .init(unit: .municipalHall, far: false, x: 18.00, y: 15.00, z: 12.80, triangles: 1_406, budget: 1_500, symmetricY: true),
        .init(unit: .municipalHall, far: true, x: 18.00, y: 15.00, z: 12.80, triangles: 644, budget: 650, symmetricY: true),
        .init(unit: .servicePost, far: false, x: 12.00, y: 12.50, z: 8.20, triangles: 1_184, budget: 1_200, symmetricY: true),
        .init(unit: .servicePost, far: true, x: 12.00, y: 12.50, z: 8.20, triangles: 488, budget: 500, symmetricY: true),
    ]

    // MARK: - Wave B3-A Commercial Buildings (8 GLBs)

    func testWaveB3AAllEightCommercialGLBsDecodeWithinBudgetAndClosedBounds() throws {
        XCTAssertEqual(Map3DCommercialWave2.parts, [.yellowCafe, .stackedShopHouse, .supermarket, .gasStation])
        XCTAssertEqual(Map3DCommercialWave2.encoded.count, 8)
        XCTAssertEqual(commercialSpecs.count, 8)

        let palette = Set(Map3DCommercialWave2.meshPalette)
        var totalTriangles = 0

        for spec in commercialSpecs {
            let label = "\(spec.part.id)\(spec.far ? "-far" : "")"
            let model = Map3DCommercialKit.model(for: spec.part, far: spec.far)
            let studio = try XCTUnwrap(Map3DCommercialWave2.model(spec.part, far: spec.far), label)
            XCTAssertEqual(model.vertices, studio.vertices, label)
            XCTAssertEqual(model.name, label)
            XCTAssertEqual(model.triangleCount, spec.triangles, label)
            XCTAssertLessThanOrEqual(model.triangleCount, spec.budget, label)
            totalTriangles += model.triangleCount

            XCTAssertEqual(model.maximum.x - model.minimum.x, spec.x, accuracy: 0.01, label + " X")
            XCTAssertEqual(model.maximum.y - model.minimum.y, spec.y, accuracy: 0.01, label + " Y")
            XCTAssertEqual(model.maximum.z - model.minimum.z, spec.z, accuracy: 0.01, label + " Z")
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.001, label + " grounded on z=0")
            XCTAssertEqual(model.minimum.x + model.maximum.x, 0, accuracy: 0.03, label + " centred X")
            XCTAssertEqual(model.minimum.y + model.maximum.y, 0, accuracy: 0.03, label + " centred Y")
            XCTAssertTrue(model.vertices.contains { $0.nz < -0.5 && abs($0.z) < 0.001 }, label + " closed ground underside")

            for v in model.vertices {
                XCTAssertTrue([v.x, v.y, v.z, v.nx, v.ny, v.nz].allSatisfy(\.isFinite), label)
                XCTAssertEqual(v.color >> 24, 255, label + " opaque")
                XCTAssertEqual(v.layer, Map3DVertex.plain, label + " zero emissive")
                XCTAssertTrue(palette.contains(v.color), label + " palette colour")
                XCTAssertEqual(v.nx * v.nx + v.ny * v.ny + v.nz * v.nz, 1, accuracy: 0.0001, label)
                XCTAssertLessThanOrEqual(max(abs(v.x), max(abs(v.y), abs(v.z))), 15.0, label + " Int16 mm safety")
            }

            let audit = Map3DClosedMeshAudit.audit(model)
            XCTAssertTrue(audit.isClosedOutwardCCW, label + " closed outward CCW")
            XCTAssertEqual(audit.boundaryEdgeCount, 0, label)
            XCTAssertEqual(audit.degenerateTriangleCount, 0, label)
        }

        XCTAssertEqual(totalTriangles, 6_192)

        for part in Map3DCommercialWave2.parts {
            let near = Map3DCommercialKit.model(for: part, far: false)
            let far = Map3DCommercialKit.model(for: part, far: true)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, part.id + " far < 50% near")
            XCTAssertEqual(far.maximum.x - far.minimum.x, near.maximum.x - near.minimum.x, accuracy: 0.01 * (near.maximum.x - near.minimum.x), part.id + " far X envelope")
            XCTAssertEqual(far.maximum.y - far.minimum.y, near.maximum.y - near.minimum.y, accuracy: 0.01 * (near.maximum.y - near.minimum.y), part.id + " far Y envelope")
            XCTAssertEqual(far.maximum.z, near.maximum.z, accuracy: 0.01, part.id + " far Z envelope")
            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(near.vertices.map(\.color))), part.id + " far colours subset of near")
        }
    }

    /// PR #1678 C4 highway gas station checks: unscaled 13.50 × 16.00 × 6.00 m,
    /// white parapet coping at z = 6.00 m surrounding the inset `cityRoof` deck
    /// at z = 5.74 m in both near and far, `slatGold` bollards on the islands,
    /// and zero isolated corner totem.
    func testWaveB3AGasStationFixR1CanopyRoofAndFootprint() throws {
        for far in [false, true] {
            let label = far ? "gasStation-far" : "gasStation"
            let m = Map3DCommercialKit.model(for: .gasStation, far: far)
            XCTAssertEqual(m.minimum.x, -6.75, accuracy: 0.01, label)
            XCTAssertEqual(m.maximum.x, 6.75, accuracy: 0.01, label)
            XCTAssertEqual(m.minimum.y, -8.00, accuracy: 0.01, label)
            XCTAssertEqual(m.maximum.y, 8.00, accuracy: 0.01, label)
            XCTAssertEqual(m.maximum.z, 6.00, accuracy: 0.01, label)

            // Top coping at z = 6.00 m is awningWhite (`shopAwnings[3]`).
            let topFaces = m.vertices.filter { $0.z > 5.95 && $0.nz > 0.9 }
            XCTAssertFalse(topFaces.isEmpty, label)
            XCTAssertTrue(topFaces.allSatisfy { $0.color == Map3DPalette.shopAwnings[3] }, label + " coping white")

            // Inset mid-grey canopy roof deck (`cityRoof`) sits below the coping (~5.74 m).
            let insetRoof = m.vertices.filter { $0.color == Map3DPalette.cityRoof && $0.nz > 0.9 && $0.z > 5.5 && $0.z < 5.9 }
            XCTAssertFalse(insetRoof.isEmpty, label + " inset cityRoof deck")
        }

        let near = Map3DCommercialKit.model(for: .gasStation, far: false)
        XCTAssertTrue(near.vertices.contains { $0.color == Map3DPalette.slatGold }, "safetyYellow bollards mapped to slatGold")
        // Near canopy carries structural steel ribs / service box above the 5.74 m deck and below the 6.00 m coping.
        let ribs = near.vertices.filter { $0.color == Map3DPalette.steel && $0.z > 5.75 && $0.z < 5.96 }
        XCTAssertFalse(ribs.isEmpty, "canopy roof structural steel ribs")
    }

    /// Decision 1692: the C4 revision-1 refinement, checked shell by shell
    /// (each closed component of the decoded mesh). No free-standing price
    /// pylon or loose ground part: the only slender grounded shells are the
    /// four canopy posts, each buried in the canopy, and every shell touches
    /// another and reaches the ground through them. The `cityRoof` deck sits
    /// 0.26 m below the 6.00 m white coping inside a 0.35 m frame (87% of the
    /// canopy), and the near model's three steel ribs and service box stand
    /// 0.16–0.18 m above the deck, under the coping, the two long ribs buried
    /// in the frame at both ends; the far model has none.
    func testWaveB3AGasStationRevision1NoLonePylonAndSunkenCanopyRoof() throws {
        for far in [false, true] {
            let label = far ? "gasStation-far" : "gasStation"
            let m = Map3DCommercialKit.model(for: .gasStation, far: far)
            XCTAssertEqual(m.triangleCount, far ? 246 : 754, label)
            if far { XCTAssertTrue((150...260).contains(m.triangleCount), label + " far target band") }

            let shells = Self.shells(of: m)
            XCTAssertEqual(shells.count, far ? 13 : 31, label + " shells")

            // Exactly seven parts stand on the ground: 4 posts, 2 islands, the store.
            let grounded = shells.filter { $0.min.z < 0.001 }
            XCTAssertEqual(grounded.count, 7, label + " grounded parts")
            let slender = grounded.filter { $0.max.x - $0.min.x <= 0.6 && $0.max.y - $0.min.y <= 0.6 }
            XCTAssertEqual(slender.count, 4, label + " only the four canopy posts are slender grounded parts")

            let canopy = try XCTUnwrap(shells.first { $0.max.z > 5.99 && $0.min.z > 4.9 }, label + " canopy")
            XCTAssertEqual(canopy.min.x, -0.90, accuracy: 0.005, label)
            XCTAssertEqual(canopy.max.x, 6.75, accuracy: 0.005, label)
            XCTAssertEqual(canopy.min.y, -8.00, accuracy: 0.005, label)
            XCTAssertEqual(canopy.max.y, 8.00, accuracy: 0.005, label)
            XCTAssertEqual(canopy.min.z, 5.00, accuracy: 0.005, label)
            for post in slender {
                XCTAssertGreaterThanOrEqual(post.max.z, canopy.min.z + 0.1, label + " post buried in canopy")
                XCTAssertTrue(post.min.x >= canopy.min.x && post.max.x <= canopy.max.x
                    && post.min.y >= canopy.min.y && post.max.y <= canopy.max.y, label + " post under canopy")
            }
            XCTAssertEqual(Set(slender.map { $0.min.y < 0 }).count, 2, label + " posts on both islands")

            // No lone part, and every part reaches the ground through touching parts.
            var reached = Set(shells.indices.filter { shells[$0].min.z < 0.001 })
            var frontier = Array(reached)
            while let i = frontier.popLast() {
                for j in shells.indices where !reached.contains(j) && Self.touch(shells[i], shells[j]) {
                    reached.insert(j)
                    frontier.append(j)
                }
            }
            XCTAssertEqual(reached.count, shells.count, label + " every part supported from the ground")
            for i in shells.indices {
                XCTAssertTrue(shells.indices.contains { $0 != i && Self.touch(shells[i], shells[$0]) }, label + " shell \(i) touches another")
            }

            // Sunken cityRoof deck inside the white coping frame.
            var deckArea: Float = 0
            var deckMin = Map3DPoint(.infinity, .infinity, .infinity)
            var deckMax = Map3DPoint(-.infinity, -.infinity, -.infinity)
            for t in stride(from: 0, to: m.vertices.count, by: 3) {
                let a = m.vertices[t], b = m.vertices[t + 1], c = m.vertices[t + 2]
                guard a.color == Map3DPalette.cityRoof, a.nz > 0.9, a.z > 5.0 else { continue }
                for v in [a, b, c] {
                    XCTAssertEqual(v.z, 5.74, accuracy: 0.001, label + " deck height")
                    deckMin = Map3DPoint(min(deckMin.x, v.x), min(deckMin.y, v.y), min(deckMin.z, v.z))
                    deckMax = Map3DPoint(max(deckMax.x, v.x), max(deckMax.y, v.y), max(deckMax.z, v.z))
                }
                let ux = b.x - a.x, uy = b.y - a.y, wx = c.x - a.x, wy = c.y - a.y
                deckArea += abs(ux * wy - uy * wx) / 2
            }
            XCTAssertEqual(canopy.max.z - deckMax.z, 0.26, accuracy: 0.002, label + " deck drop below coping")
            XCTAssertEqual(deckMin.x - canopy.min.x, 0.35, accuracy: 0.002, label + " coping frame width")
            XCTAssertEqual(canopy.max.x - deckMax.x, 0.35, accuracy: 0.002, label + " coping frame width")
            XCTAssertEqual(deckMin.y - canopy.min.y, 0.35, accuracy: 0.002, label + " coping frame width")
            XCTAssertEqual(canopy.max.y - deckMax.y, 0.35, accuracy: 0.002, label + " coping frame width")
            let canopyArea = (canopy.max.x - canopy.min.x) * (canopy.max.y - canopy.min.y)
            XCTAssertEqual(deckArea / canopyArea, 0.869, accuracy: 0.005, label + " deck share of canopy")

            // Ribs and service box above the deck, under the coping.
            let roofParts = shells.filter { $0.min.z > 5.5 }
            XCTAssertEqual(roofParts.count, far ? 0 : 3, label + " roof ribs and box")
            for part in roofParts {
                XCTAssertEqual(part.colors, [Map3DPalette.steel], label + " steel")
                XCTAssertLessThan(part.min.z, deckMax.z, label + " sunk into the deck")
                XCTAssertGreaterThanOrEqual(part.max.z - deckMax.z, 0.16 - 0.001, label + " stands proud of the deck")
                XCTAssertLessThanOrEqual(part.max.z, 5.92 + 0.001, label + " below the coping")
            }
            let longRibs = roofParts.filter { $0.max.x - $0.min.x > 5 }
            XCTAssertEqual(longRibs.count, far ? 0 : 2, label + " two long ribs")
            for rib in longRibs {
                XCTAssertTrue(rib.min.x < deckMin.x && rib.max.x > deckMax.x, label + " rib ends buried in the frame")
                XCTAssertTrue(slender.contains { abs(($0.min.y + $0.max.y) / 2 - (rib.min.y + rib.max.y) / 2) < 0.01 },
                              label + " rib above a row of posts")
            }
        }
    }

    private struct Shell {
        var min: Map3DPoint
        var max: Map3DPoint
        var colors: Set<UInt32>
    }

    /// The closed components of `model`, joined by shared vertex positions
    /// (millimetres), with their bounds and colours.
    private static func shells(of model: Map3DModelPack.Model) -> [Shell] {
        struct Key: Hashable { let x, y, z: Int32 }
        func key(_ v: Map3DVertex) -> Key {
            Key(x: Int32((v.x * 1000).rounded()), y: Int32((v.y * 1000).rounded()), z: Int32((v.z * 1000).rounded()))
        }
        var ids: [Key: Int] = [:]
        var parent: [Int] = []
        func id(_ k: Key) -> Int {
            if let i = ids[k] { return i }
            ids[k] = parent.count
            parent.append(parent.count)
            return parent.count - 1
        }
        func root(_ i: Int) -> Int {
            var i = i
            while parent[i] != i {
                parent[i] = parent[parent[i]]
                i = parent[i]
            }
            return i
        }
        let v = model.vertices
        for t in stride(from: 0, to: v.count, by: 3) {
            let a = root(id(key(v[t]))), b = root(id(key(v[t + 1]))), c = root(id(key(v[t + 2])))
            parent[b] = a
            parent[c] = a
        }
        var shells: [Int: Shell] = [:]
        for vertex in v {
            let r = root(id(key(vertex)))
            var s = shells[r] ?? Shell(min: Map3DPoint(.infinity, .infinity, .infinity),
                                       max: Map3DPoint(-.infinity, -.infinity, -.infinity), colors: [])
            s.min = Map3DPoint(min(s.min.x, vertex.x), min(s.min.y, vertex.y), min(s.min.z, vertex.z))
            s.max = Map3DPoint(max(s.max.x, vertex.x), max(s.max.y, vertex.y), max(s.max.z, vertex.z))
            s.colors.insert(vertex.color)
            shells[r] = s
        }
        return shells.keys.sorted().map { shells[$0]! }
    }

    /// Whether two shells' bounds overlap or meet (1 mm).
    private static func touch(_ a: Shell, _ b: Shell) -> Bool {
        a.min.x <= b.max.x + 0.001 && b.min.x <= a.max.x + 0.001
            && a.min.y <= b.max.y + 0.001 && b.min.y <= a.max.y + 0.001
            && a.min.z <= b.max.z + 0.001 && b.min.z <= a.max.z + 0.001
    }

    // MARK: - Wave B3-B Civic Halls (6 GLBs)

    func testWaveB3BAllSixCivicGLBsDecodeWithinBudgetAndClosedBounds() throws {
        XCTAssertEqual(Map3DCivicWave2.Unit.allCases.count, 3)
        XCTAssertEqual(Map3DCivicWave2.encoded.count, 6)
        XCTAssertEqual(civicSpecs.count, 6)

        let palette = Set(Map3DCivicWave2.meshPalette)
        var totalTriangles = 0

        for spec in civicSpecs {
            let label = Map3DCivicWave2.meshName(spec.unit, far: spec.far)
            let model = try XCTUnwrap(Map3DCivicWave2.model(spec.unit, far: spec.far), label)
            XCTAssertEqual(model.name, label)
            XCTAssertEqual(model.triangleCount, spec.triangles, label)
            XCTAssertLessThanOrEqual(model.triangleCount, spec.budget, label)
            totalTriangles += model.triangleCount

            XCTAssertEqual(model.maximum.x - model.minimum.x, spec.x, accuracy: 0.01, label + " X")
            XCTAssertEqual(model.maximum.y - model.minimum.y, spec.y, accuracy: 0.01, label + " Y")
            XCTAssertEqual(model.maximum.z - model.minimum.z, spec.z, accuracy: 0.01, label + " Z")
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.001, label + " grounded on z=0")
            XCTAssertEqual(model.minimum.x + model.maximum.x, 0, accuracy: 0.02, label + " centred X")
            XCTAssertEqual(model.minimum.y + model.maximum.y, 0, accuracy: spec.symmetricY ? 0.002 : 0.02, label + " centred Y")
            XCTAssertTrue(model.vertices.contains { $0.nz < -0.5 && abs($0.z) < 0.001 }, label + " closed ground underside")

            for v in model.vertices {
                XCTAssertTrue([v.x, v.y, v.z, v.nx, v.ny, v.nz].allSatisfy(\.isFinite), label)
                XCTAssertEqual(v.color >> 24, 255, label + " opaque")
                XCTAssertEqual(v.layer, Map3DVertex.plain, label + " zero emissive")
                XCTAssertTrue(palette.contains(v.color), label + " palette colour")
                XCTAssertEqual(v.nx * v.nx + v.ny * v.ny + v.nz * v.nz, 1, accuracy: 0.0001, label)
                XCTAssertLessThanOrEqual(max(abs(v.x), max(abs(v.y), abs(v.z))), 15.0, label + " Int16 mm safety")
            }

            let audit = Map3DClosedMeshAudit.audit(model)
            XCTAssertTrue(audit.isClosedOutwardCCW, label + " closed outward CCW")
            XCTAssertEqual(audit.boundaryEdgeCount, 0, label)
            XCTAssertEqual(audit.degenerateTriangleCount, 0, label)
        }

        XCTAssertEqual(totalTriangles, 5_626)

        for unit in Map3DCivicWave2.Unit.allCases {
            let near = try XCTUnwrap(Map3DCivicWave2.model(unit, far: false), unit.rawValue)
            let far = try XCTUnwrap(Map3DCivicWave2.model(unit, far: true), unit.rawValue)
            XCTAssertLessThan(far.triangleCount * 2, near.triangleCount, unit.rawValue + " far < 50% near")
            XCTAssertEqual(far.minimum.x, near.minimum.x, accuracy: 0.002, unit.rawValue + " min.x")
            XCTAssertEqual(far.maximum.x, near.maximum.x, accuracy: 0.002, unit.rawValue + " max.x")
            XCTAssertEqual(far.minimum.y, near.minimum.y, accuracy: 0.002, unit.rawValue + " min.y")
            XCTAssertEqual(far.maximum.y, near.maximum.y, accuracy: 0.002, unit.rawValue + " max.y")
            XCTAssertEqual(far.minimum.z, near.minimum.z, accuracy: 0.002, unit.rawValue + " min.z")
            XCTAssertEqual(far.maximum.z, near.maximum.z, accuracy: 0.002, unit.rawValue + " max.z")
            XCTAssertTrue(Set(far.vertices.map(\.color)).isSubset(of: Set(near.vertices.map(\.color))), unit.rawValue + " far colours subset of near")
        }
    }

    // MARK: - Zero Custom Colours & Map3DPalette Lock

    func testWaveB3PalettesMatchExactMap3DPaletteSlotsWithZeroCustomColours() throws {
        let expectedCommercialHex: [UInt32] = [
            0xEFE5CF, 0xEDEFF0, 0xF2F0EA, 0xCFCBC2, 0xE3DCCB, 0xDDD2BE, 0xBABDC8, 0x8A9099,
            0x464B51, 0x4F5660, 0x9E5846, 0xB56A4C, 0x6D8E82, 0x2F6DB5, 0x3E8C8C, 0x9A7657,
            0x4E392F, 0xFFE2A6, 0xE5C581, 0xDB9E7F, 0x7A93A6, 0xA8904A,
        ]
        XCTAssertEqual(Map3DCommercialWave2.meshPalette.count, 22)
        XCTAssertEqual(Map3DCommercialWave2.meshPalette, expectedCommercialHex.map(Map3DColor.rgb))

        let expectedCivicHex: [UInt32] = [
            0xEFE5CF, 0xEDEFF0, 0xCFCBC2, 0xE3DCCB, 0xDDD2BE, 0x8A9099, 0x464B51,
            0x4F5660, 0x9E5846, 0x6D8E82, 0x2F6DB5, 0xB56A4C, 0x9A7657, 0x7A93A6,
        ]
        XCTAssertEqual(Map3DCivicWave2.meshPalette.count, 14)
        XCTAssertEqual(Map3DCivicWave2.meshPalette, expectedCivicHex.map(Map3DColor.rgb))

        // Variant palettes reuse strictly existing slots from `meshPalette`.
        let civicBaseSet = Set(Map3DCivicWave2.meshPalette)
        XCTAssertEqual(Map3DCivicWave2.dayCarePalette.count, 14)
        XCTAssertEqual(Map3DCivicWave2.postOfficePalette.count, 14)
        XCTAssertTrue(Set(Map3DCivicWave2.dayCarePalette).isSubset(of: civicBaseSet))
        XCTAssertTrue(Set(Map3DCivicWave2.postOfficePalette).isSubset(of: civicBaseSet))

        // Every colour in both palettes belongs to `Map3DPalette` source blocks (no custom hexes).
        let palette = Set(Map3DPaletteGuardTests.paletteHexes(try Map3DPaletteGuardTests.sourceFiles()).map {
            Map3DColor.rgb(UInt32($0, radix: 16)!)
        })
        XCTAssertTrue(Set(Map3DCommercialWave2.meshPalette).isSubset(of: palette), "Wave B3-A palette must be 100% Map3DPalette")
        XCTAssertTrue(civicBaseSet.isSubset(of: palette), "Wave B3-B palette must be 100% Map3DPalette")
    }

    // MARK: - Strict Non-Overwrite Guards

    func testProtectedExistingStudioAssetsAreNeverOverwritten() throws {
        // 1. Map3DCommercialPilot trio untouched.
        for (part, nearTris, farTris) in [(Map3DCommercialKit.Part.cornerOffice, 2_356, 1_072),
                                          (.bankBranch, 1_566, 506),
                                          (.metroEntrance, 532, 244)] {
            XCTAssertNil(Map3DCommercialWave2.model(part, far: false), part.id)
            XCTAssertNil(Map3DCommercialWave2.model(part, far: true), part.id)
            let near = Map3DCommercialKit.model(for: part, far: false)
            let far = Map3DCommercialKit.model(for: part, far: true)
            XCTAssertEqual(near.triangleCount, nearTris, part.id)
            XCTAssertEqual(far.triangleCount, farTris, part.id)
            XCTAssertEqual(near.vertices, try XCTUnwrap(Map3DCommercialPilot.model(part, far: false)).vertices, part.id)
            XCTAssertEqual(far.vertices, try XCTUnwrap(Map3DCommercialPilot.model(part, far: true)).vertices, part.id)
        }

        // 2. Wave A1 / A2 props in Map3DCommercialKit untouched.
        for (part, tris) in [(Map3DCommercialKit.Part.nightMarketFryer, 412),
                             (.mobileFoodCart, 412),
                             (.commercialRecycling, 164)] {
            XCTAssertNil(Map3DCommercialWave2.model(part, far: false), part.id)
            XCTAssertEqual(Map3DCommercialKit.model(for: part).triangleCount, tris, part.id)
        }

        // 3. Map3DCivicRedesign `.clinic` and `.communityHall` untouched.
        for (part, studioName, tris) in [(Map3DCivicKit.Part.clinic, Map3DCivicRedesign.clinicName, 908),
                                         (.communityHall, Map3DCivicRedesign.communityHallName, 860)] {
            XCTAssertNil(Map3DCivicWave2.model(part, far: false), part.id)
            XCTAssertNil(Map3DCivicWave2.model(part, far: true), part.id)
            let model = Map3DCivicKit.model(for: part)
            XCTAssertEqual(model.triangleCount, tris, part.id)
            XCTAssertEqual(model.vertices, try XCTUnwrap(Map3DCivicRedesign.model(studioName, named: part.id)).vertices, part.id)
        }

        // 4. Player school / gym / hospital untouched in CityKitLots and PlacedBuildingKits.
        let schoolLayout = try XCTUnwrap(Map3DScene.Builder.cityKitSchools.first { $0.lot == 36 })
        XCTAssertGreaterThan(schoolLayout.mesh.triangleCount, 1_000)
        let hospitalLayout = try XCTUnwrap(Map3DScene.Builder.cityKitOffices.first { $0.lot == 30 })
        XCTAssertGreaterThan(hospitalLayout.mesh.triangleCount, 500)
        XCTAssertEqual(Map3DScene.Builder.placedKitLayouts[.school]?.count, 2)
        XCTAssertEqual(Map3DScene.Builder.placedKitLayouts[.hospital]?.count, 2)
    }

    // MARK: - Kit, Example & CityKitLots Wiring Integration

    func testCivicKitPartsAreDistinctAcrossNearAndFarAndWiredIntoCivicStreet() throws {
        let libraryNear = Map3DCivicKit.model(for: .library, far: false)
        let libraryFar = Map3DCivicKit.model(for: .library, far: true)
        let dayCareNear = Map3DCivicKit.model(for: .dayCareCenter, far: false)
        let dayCareFar = Map3DCivicKit.model(for: .dayCareCenter, far: true)
        XCTAssertEqual(libraryNear.triangleCount, 1_324)
        XCTAssertEqual(libraryFar.triangleCount, 580)
        XCTAssertEqual(dayCareNear.triangleCount, 1_324)
        XCTAssertEqual(dayCareFar.triangleCount, 580)
        XCTAssertNotEqual(libraryNear.vertices, dayCareNear.vertices, "distinct catalogue palettes")
        XCTAssertNotEqual(libraryFar.vertices, dayCareFar.vertices, "distinct far palettes")

        let policeNear = Map3DCivicKit.model(for: .policePost, far: false)
        let policeFar = Map3DCivicKit.model(for: .policePost, far: true)
        let postNear = Map3DCivicKit.model(for: .postOffice, far: false)
        let postFar = Map3DCivicKit.model(for: .postOffice, far: true)
        XCTAssertEqual(policeNear.triangleCount, 1_184)
        XCTAssertEqual(policeFar.triangleCount, 488)
        XCTAssertEqual(postNear.triangleCount, 1_184)
        XCTAssertEqual(postFar.triangleCount, 488)
        XCTAssertNotEqual(policeNear.vertices, postNear.vertices, "distinct police vs post palettes")
        XCTAssertNotEqual(policeFar.vertices, postFar.vertices, "distinct far police vs post palettes")

        let street = Map3DCivicKit.model(for: .civicStreet)
        XCTAssertLessThanOrEqual(street.triangleCount, 15_000)
        XCTAssertGreaterThan(street.triangleCount, 908 + 1_184 + 1_184 + 1_324)
    }

    func testMunicipalHallWiredIntoCityKitOfficesAndPrototypesWithinBudget() throws {
        let hallLayout = try XCTUnwrap(Map3DScene.Builder.cityKitOffices.first { $0.lot == 22 })
        XCTAssertEqual(hallLayout.mesh.triangleCount, 1_406)
        XCTAssertEqual(hallLayout.boxes.count, 1)
        XCTAssertEqual(hallLayout.boxes.first?.top, Map3DPalette.patinaGreen)
        XCTAssertEqual(hallLayout.boxes.first?.length ?? 0, 18.00, accuracy: 0.01)
        XCTAssertEqual(hallLayout.boxes.first?.width ?? 0, 15.00, accuracy: 0.01)
        XCTAssertEqual(hallLayout.boxes.first?.height ?? 0, 12.80, accuracy: 0.01)

        // Registered as an instanceable CityKit prototype.
        let prototypeIndex = try XCTUnwrap(hallLayout.prototype)
        XCTAssertTrue(Map3DCityKitPrototypes.instanceable(prototypeIndex))
        XCTAssertEqual(Map3DCityKitPrototypes.all[prototypeIndex].triangleCount, 1_406)

        // Medium civic lots (22–25 m) select the municipal hall without disturbing
        // 26 m paired offices or 16 m community hall / 13 m clinic.
        XCTAssertEqual(Map3DScene.Builder.civicKitLayout(lot: 24, pick: 0.6, floors: 3, look: 0)?.lot, 22)
        XCTAssertEqual(Map3DScene.Builder.civicKitLayout(lot: 22, pick: 0.6, floors: 3, look: 0.5)?.lot, 22)
        XCTAssertEqual(Map3DScene.Builder.civicKitLayout(lot: 20, pick: 0.6, floors: 3, look: 0)?.lot, 16)
        XCTAssertEqual(Map3DScene.Builder.civicKitLayout(lot: 26, pick: 0.6, floors: 3, look: 0.9)?.lot, 26)
    }

    func testCommercialExamplesClearanceAndFarLOD() throws {
        // Commercial avenue: yellowCafe at (12, 0.12, -10, pi) ends at z = -3.5;
        // cafeUmbrellaSet at (12, 0.12, -1.5) stays clear of its side arcade.
        let cafe = Map3DCommercialKit.model(for: .yellowCafe)
        let umbrella = Map3DCommercialKit.model(for: .cafeUmbrellaSet)
        let cafeMaxZ = -10 + cafe.maximum.y
        let umbrellaMinZ = -1.5 - umbrella.maximum.y
        XCTAssertGreaterThan(umbrellaMinZ, cafeMaxZ, "umbrella set stays clear of arcade cafe")

        // Neighborhood retail corner: supermarket at (-8, -6) and stackedShopHouse at (-7, 10) stay apart.
        let market = Map3DCommercialKit.model(for: .supermarket)
        let shophouse = Map3DCommercialKit.model(for: .stackedShopHouse)
        let marketMaxZ = -6 - market.minimum.y
        let shophouseMinZ = 10 - shophouse.maximum.y
        XCTAssertGreaterThan(shophouseMinZ, marketMaxZ, "supermarket and shophouse stay apart")

        // Far models carry exact studio far triangle counts and sit on z = 0.
        let avenueFar = try XCTUnwrap(Map3DCommercialKit.farModel(for: .commercialAvenue))
        XCTAssertEqual(avenueFar.triangleCount, 564)
        XCTAssertEqual(avenueFar.minimum.z, 0, accuracy: 0.001)
        let cornerFar = try XCTUnwrap(Map3DCommercialKit.farModel(for: .neighborhoodRetailCorner))
        XCTAssertEqual(cornerFar.triangleCount, 410 + 612)
        XCTAssertEqual(cornerFar.minimum.z, 0, accuracy: 0.001)
    }
}
