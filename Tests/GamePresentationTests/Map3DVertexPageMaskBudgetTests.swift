import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1506: ``Map3DVertexPageMaskBudgetRegistry`` and
/// ``Map3DVertexPageMaskBudgetEngine``: the registry, 512-vertex pages
/// (511/512/513), the six-vertex window and hard edges, 16- and 32-bit
/// indices (65,535/65,536), R/RG/RGBA masks with exact mip chains, the
/// linear-only and orientation rules, the device budget gate, and the 16
/// reference cases line for line against the decision's text.
final class Map3DVertexPageMaskBudgetTests: XCTestCase {
    private typealias Registry = Map3DVertexPageMaskBudgetRegistry
    private typealias Engine = Map3DVertexPageMaskBudgetEngine

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: - Helpers

    private func key(_ x: Int32, _ y: Int32, _ z: Int32, normal: (Int8, Int8, Int8) = (0, 0, 127), rgba: UInt32 = 0xFF80_8080, material: UInt16 = 0) -> Map3DPackedVertexKey {
        Map3DPackedVertexKey(xMillimetres: x, yMillimetres: y, zMillimetres: z, normalX: normal.0, normalY: normal.1, normalZ: normal.2, rgba: rgba, material: material)
    }

    private func triangle(_ a: Map3DPackedVertexKey, _ b: Map3DPackedVertexKey, _ c: Map3DPackedVertexKey) -> Map3DPackedTriangle {
        Map3DPackedTriangle(a: a, b: b, c: c)
    }

    /// `quads` independent quads (two triangles each) and then `loose`
    /// triangles, every one at its own place: the budget model's stream.
    private func stream(quads: Int, loose: Int) -> [Map3DPackedTriangle] {
        var triangles: [Map3DPackedTriangle] = []
        for index in 0..<quads {
            let x = Int32(index) * 10_000
            let a = key(x, 0, 0), b = key(x + 1_000, 0, 0), c = key(x + 1_000, 1_000, 0), d = key(x, 1_000, 0)
            triangles.append(triangle(a, b, c))
            triangles.append(triangle(a, c, d))
        }
        for index in 0..<loose {
            let x = Int32(index) * 10_000
            triangles.append(triangle(key(x, 50_000, 0), key(x + 1_000, 50_000, 0), key(x, 51_000, 0)))
        }
        return triangles
    }

    private func packer(capacity: Int = Registry.pageVertexCapacity) throws -> Map3DVertexPagePacker {
        try Map3DVertexPagePacker(pageCapacity: capacity)
    }

    private func load(quads: Int, loose: Int = 0, uv: Bool = false, draw: Map3DBuildingDrawMode = .perPageUInt16) -> Map3DBuildingMeshLoad {
        Map3DBuildingMeshLoad(quadCount: quads, looseTriangleCount: loose, includesUV: uv, drawMode: draw)
    }

    private func mask(edge: Int = 1024, mip: Bool = false, colorSpace: Map3DMaskColorSpace = .linear, orientation: Map3DMaskOrientation = .northUpTopLeftOrigin, _ channels: [(Map3DMaskChannel, Int)]) -> Map3DMaskTextureRequest {
        Map3DMaskTextureRequest(
            edgeTexels: edge, mipmapped: mip, colorSpace: colorSpace, orientation: orientation,
            channels: channels.map { Map3DMaskChannelCoverage(channel: $0.0, coveredTexels: $0.1) }
        )
    }

    private func assertThrows(_ expected: Map3DVertexPageMaskBudgetError, _ body: () throws -> Void, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try body(), file: file, line: line) { error in
            XCTAssertEqual(error as? Map3DVertexPageMaskBudgetError, expected, file: file, line: line)
        }
    }

    // MARK: - The registry

    func testConstantsAreUniqueAndMatchTheirStaticLets() throws {
        let ids = Registry.constants.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "a constant appears twice")
        let lets: [String: Int] = [
            "pageVertexCapacity": Registry.pageVertexCapacity,
            "comparisonPageCapacitySmall": Registry.comparisonPageCapacitySmall,
            "comparisonPageCapacityLarge": Registry.comparisonPageCapacityLarge,
            "recentWindow": Registry.recentWindow,
            "uint16VertexLimit": Registry.uint16VertexLimit,
            "uint32VertexLimit": Registry.uint32VertexLimit,
            "uint16IndexBytes": Registry.uint16IndexBytes,
            "uint32IndexBytes": Registry.uint32IndexBytes,
            "vertexStrideAlignment": Registry.vertexStrideAlignment,
            "allocationAlignmentBytes": Registry.allocationAlignmentBytes,
            "r8BytesPerTexel": Registry.r8BytesPerTexel,
            "rg8BytesPerTexel": Registry.rg8BytesPerTexel,
            "rgba8BytesPerTexel": Registry.rgba8BytesPerTexel,
            "maskEdgeSmall": Registry.maskEdgeSmall,
            "maskEdgeMedium": Registry.maskEdgeMedium,
            "maskEdgeLarge": Registry.maskEdgeLarge,
            "maskMinimumEdgeAfterHalving": Registry.maskMinimumEdgeAfterHalving,
            "residentRingTrimNumerator": Registry.residentRingTrimNumerator,
            "residentRingTrimDenominator": Registry.residentRingTrimDenominator,
            "mebibyte": Registry.mebibyte,
        ]
        XCTAssertEqual(Set(ids), Set(lets.keys))
        for constant in Registry.constants {
            XCTAssertEqual(constant.value, lets[constant.id], constant.id)
            XCTAssertFalse(constant.note.isEmpty, constant.id)
        }
        XCTAssertEqual(Registry.pageVertexCapacity, 512)
        XCTAssertEqual(Registry.recentWindow, 6)
        XCTAssertEqual(Registry.uint16VertexLimit, 65_535)
        XCTAssertEqual(Registry.allocationAlignmentBytes, 4096)
        // What has not been measured on a device is a game default.
        for id in ["pageVertexCapacity", "recentWindow", "allocationAlignmentBytes", "maskMinimumEdgeAfterHalving"] {
            XCTAssertEqual(try XCTUnwrap(Registry.constant(id: id)).source, .gameDefault, id)
        }
        XCTAssertEqual(try XCTUnwrap(Registry.constant(id: "uint16VertexLimit")).source, .metalSpec)
    }

    func testVertexLayoutStrides() throws {
        XCTAssertEqual(Registry.vertexLayouts.map(\.id), Map3DVertexLayoutID.allCases)
        let legacy = try XCTUnwrap(Registry.layout(.legacyFloat32))
        let packed = try XCTUnwrap(Registry.layout(.packedQuantized8))
        XCTAssertEqual(legacy.stride(includesUV: false), 40)
        XCTAssertEqual(legacy.stride(includesUV: true), 48)
        XCTAssertEqual(packed.stride(includesUV: false), 20)
        XCTAssertEqual(packed.stride(includesUV: true), 24)
        XCTAssertEqual(packed.positionBytes, 12, "positions stay full float32 metres")
        XCTAssertEqual(packed.normalBytes, 4, "SNORM8×3 plus a flags byte")
        for layout in Registry.vertexLayouts {
            for uv in [false, true] {
                XCTAssertEqual(layout.stride(includesUV: uv) % Registry.vertexStrideAlignment, 0, "\(layout.id) uv \(uv)")
            }
        }
    }

    func testDeviceTiersAscendAndAreGameDefaults() {
        XCTAssertEqual(Registry.deviceTiers.map(\.id), Map3DDeviceMemoryTierID.allCases)
        XCTAssertEqual(Registry.deviceTiers.map(\.minimumRAMGiB), [4, 6, 8, 12])
        var previous: Map3DDeviceMemoryTier?
        for tier in Registry.deviceTiers {
            XCTAssertLessThan(tier.softLimitBytes, tier.hardLimitBytes, "\(tier.id)")
            XCTAssertEqual(tier.softLimitBytes, tier.softLimitMiB * 1_048_576)
            XCTAssertEqual(tier.source, .gameDefault)
            if let previous {
                XCTAssertGreaterThan(tier.hardLimitBytes, previous.hardLimitBytes)
                XCTAssertGreaterThan(tier.softLimitBytes, previous.softLimitBytes)
            }
            previous = tier
        }
    }

    func testTwelveScenariosCoverTheRegionsAndEdgeCases() throws {
        let scenarios = Registry.scenarios
        XCTAssertEqual(scenarios.count, 12)
        XCTAssertEqual(Set(scenarios.map(\.id)).count, 12)
        let regions = Dictionary(grouping: scenarios, by: \.region).mapValues(\.count)
        XCTAssertGreaterThanOrEqual(regions[.taiwan] ?? 0, 3)
        XCTAssertGreaterThanOrEqual(regions[.japanKansai] ?? 0, 2)
        XCTAssertGreaterThanOrEqual(regions[.japanKanto] ?? 0, 2)
        XCTAssertGreaterThanOrEqual(regions[.japanChubu] ?? 0, 1)
        XCTAssertGreaterThanOrEqual(regions[.hongKong] ?? 0, 1)
        for scenario in scenarios {
            XCTAssertNoThrow(try Engine.evaluateBuilding(scenario.building), scenario.id)
            XCTAssertNoThrow(try Engine.evaluateMask(scenario.mask), scenario.id)
            XCTAssertNotEqual(scenario.building.drawMode, .mergedForcedUInt16, scenario.id)
        }
        let empty = try XCTUnwrap(Registry.scenario(id: "open-sea-empty"))
        XCTAssertEqual(try Engine.evaluateMask(empty.mask).format, .none)
        XCTAssertEqual(try Engine.evaluateBuilding(empty.building).alignedBytes, 0)
        let mega = try XCTUnwrap(Registry.scenario(id: "tokyo-nishi-shinjuku-megablock"))
        XCTAssertEqual(try Engine.evaluateBuilding(mega.building).indexWidth, .uint32)
        XCTAssertEqual(Registry.vertexCases.count + Registry.maskCases.count + Registry.budgetCases.count, 16)
    }

    // MARK: - Pages

    func testPageCountJumpsAt513() throws {
        XCTAssertEqual(Engine.pageCount(vertexCount: 511), 1)
        XCTAssertEqual(Engine.pageCount(vertexCount: 512), 1)
        XCTAssertEqual(Engine.pageCount(vertexCount: 513), 2)
        XCTAssertEqual(Engine.pageCount(vertexCount: 0), 0)
        // 127 quads + 1 triangle = 511, 128 quads = 512, 126 quads + 3 triangles = 513.
        XCTAssertEqual(try Engine.evaluateBuilding(load(quads: 127, loose: 1)).pageCount, 1)
        XCTAssertEqual(try Engine.evaluateBuilding(load(quads: 128)).pageCount, 1)
        XCTAssertEqual(try Engine.evaluateBuilding(load(quads: 126, loose: 3)).pageCount, 2)
        XCTAssertEqual(try Engine.evaluateBuilding(load(quads: 127, loose: 1)).vertexCount, 511)
        XCTAssertEqual(try Engine.evaluateBuilding(load(quads: 126, loose: 3)).vertexCount, 513)
    }

    func testPackerMatchesTheBudgetModel() throws {
        let packer = try packer()
        for (quads, loose) in [(127, 1), (128, 0), (126, 3), (300, 50), (1_000, 200), (0, 171), (0, 170), (5, 0)] {
            let result = packer.pack(stream(quads: quads, loose: loose))
            let model = try Engine.evaluateBuilding(load(quads: quads, loose: loose))
            XCTAssertEqual(result.pages.count, model.pageCount, "\(quads)+\(loose)")
            XCTAssertEqual(result.vertexCount, model.vertexCount, "\(quads)+\(loose)")
            XCTAssertEqual(result.indexCount, model.indexCount, "\(quads)+\(loose)")
            XCTAssertEqual(result.windowHits, model.windowDedupSavedVertices, "\(quads)+\(loose)")
            XCTAssertEqual(result.hardEdgeRejections, 0)
            XCTAssertEqual(result.seamReemits, 0)
            for page in result.pages {
                XCTAssertLessThanOrEqual(page.vertices.count, Registry.pageVertexCapacity)
                XCTAssertEqual(page.indices.count % 3, 0, "a triangle split across pages")
                XCTAssertTrue(page.indices.allSatisfy { Int($0) < page.vertices.count })
            }
        }
    }

    func testPageLengthComparison() throws {
        let xinyi = try XCTUnwrap(Registry.scenario(id: "taipei-xinyi-highrise")).building
        let pages = try [Registry.comparisonPageCapacitySmall, Registry.pageVertexCapacity, Registry.comparisonPageCapacityLarge].map {
            try Engine.packedPageCount(quads: xinyi.quadCount, looseTriangles: xinyi.looseTriangleCount, pageCapacity: $0)
        }
        XCTAssertEqual(pages, [727, 364, 182])
        assertThrows(.invalidPageCapacity(510)) { _ = try Engine.packedPageCount(quads: 1, looseTriangles: 0, pageCapacity: 510) }
        assertThrows(.invalidPageCapacity(65_536)) { _ = try Map3DVertexPagePacker(pageCapacity: 65_536) }
    }

    // MARK: - The recent window and hard edges

    func testWindowComparesOnlyTheLastSixVertices() throws {
        let v = (0..<8).map { key(Int32($0) * 1_000, 0, 0) }
        // v1 is still in the window when the third triangle starts with it.
        let reused = try packer().pack([triangle(v[0], v[1], v[2]), triangle(v[3], v[4], v[5]), triangle(v[0], v[6], v[7])])
        XCTAssertEqual(reused.vertexCount, 8)
        XCTAssertEqual(reused.windowHits, 1)
        // Written after v7 and v8 it has dropped out of the six and is written again.
        let rewritten = try packer().pack([triangle(v[0], v[1], v[2]), triangle(v[3], v[4], v[5]), triangle(v[6], v[7], v[0])])
        XCTAssertEqual(rewritten.vertexCount, 9)
        XCTAssertEqual(rewritten.windowHits, 0)
    }

    func testHardEdgeNormalsAreNeverMerged() throws {
        // Four walls of a 10 m box, each with its own normal: the corners
        // share positions but must keep their own normals.
        let corners: [(Int32, Int32)] = [(0, 0), (10_000, 0), (10_000, 10_000), (0, 10_000)]
        let normals: [(Int8, Int8, Int8)] = [(0, -127, 0), (127, 0, 0), (0, 127, 0), (-127, 0, 0)]
        var triangles: [Map3DPackedTriangle] = []
        for wall in 0..<4 {
            let (x0, y0) = corners[wall], (x1, y1) = corners[(wall + 1) % 4]
            let n = normals[wall]
            let a = key(x0, y0, 0, normal: n), b = key(x1, y1, 0, normal: n), c = key(x1, y1, 3_000, normal: n), d = key(x0, y0, 3_000, normal: n)
            triangles += [triangle(a, b, c), triangle(a, c, d)]
        }
        let result = try packer().pack(triangles)
        XCTAssertEqual(result.vertexCount, 16, "no wall corner merged with its neighbour's")
        XCTAssertEqual(result.windowHits, 8)
        XCTAssertEqual(result.hardEdgeRejections, 6)
        let page = try XCTUnwrap(result.pages.first)
        for wall in 0..<4 {
            let indices = page.indices[(wall * 6)..<(wall * 6 + 6)]
            XCTAssertTrue(indices.allSatisfy { Int($0) / 4 == wall }, "wall \(wall) uses another wall's vertex")
        }
    }

    func testDifferentColourOrMaterialIsNeverMerged() throws {
        let base = key(0, 0, 0)
        let otherColour = key(0, 0, 0, rgba: 0xFF00_00FF)
        let otherMaterial = key(0, 0, 0, material: 3)
        let b = key(1_000, 0, 0), c = key(0, 1_000, 0)
        let result = try packer().pack([triangle(base, b, c), triangle(otherColour, b, c), triangle(otherMaterial, b, c), triangle(base, b, c)])
        XCTAssertEqual(result.vertexCount, 5)
        XCTAssertEqual(result.hardEdgeRejections, 2)
        XCTAssertEqual(result.windowHits, 7)
    }

    func testSeamVerticesAreWrittenOnceIntoTheNextPage() throws {
        let a = key(0, 0, 0), b = key(1_000, 0, 0), c = key(1_000, 1_000, 0), d = key(0, 1_000, 0)
        let e = key(2_000, 1_000, 0), f = key(2_000, 2_000, 0)
        let result = try packer(capacity: 4).pack([triangle(a, b, c), triangle(a, c, d), triangle(c, d, e), triangle(d, e, f)])
        XCTAssertEqual(result.pages.count, 2)
        XCTAssertEqual(result.pages.map(\.vertices.count), [4, 4])
        XCTAssertEqual(result.seamReemits, 2)
        XCTAssertEqual(result.windowHits, 4)
    }

    // MARK: - Index width

    func testMergedDrawSwitchesTo32BitAbove65535() throws {
        // 16,383 quads + 1 triangle = 65,535 vertices; 16,384 quads = 65,536.
        let atLimit = try Engine.evaluateBuilding(load(quads: 16_383, loose: 1, draw: .mergedAdaptive))
        XCTAssertEqual(atLimit.vertexCount, 65_535)
        XCTAssertEqual(atLimit.indexWidth, .uint16)
        XCTAssertEqual(atLimit.indexBufferBytes, atLimit.indexCount * 2)
        XCTAssertEqual(atLimit.drawCalls, 1)
        let over = try Engine.evaluateBuilding(load(quads: 16_384, draw: .mergedAdaptive))
        XCTAssertEqual(over.vertexCount, 65_536)
        XCTAssertEqual(over.indexWidth, .uint32)
        XCTAssertEqual(over.indexBufferBytes, over.indexCount * 4)
        XCTAssertEqual(try Engine.indexWidth(vertexCount: 65_535, drawMode: .mergedForcedUInt16), .uint16)
        assertThrows(.indexOverflow(vertexCount: 65_536, limit: 65_535)) {
            _ = try Engine.evaluateBuilding(self.load(quads: 16_384, draw: .mergedForcedUInt16))
        }
        assertThrows(.indexOverflow(vertexCount: 4_294_967_296, limit: 4_294_967_295)) {
            _ = try Engine.indexWidth(vertexCount: 4_294_967_296, drawMode: .mergedAdaptive)
        }
        assertThrows(.negativeCount(field: "quads", value: -1)) { _ = try Engine.evaluateBuilding(self.load(quads: -1)) }
    }

    func testPerPageDrawsAlwaysUse16BitIndices() throws {
        let big = try Engine.evaluateBuilding(load(quads: 16_384, draw: .perPageUInt16))
        XCTAssertEqual(big.indexWidth, .uint16)
        XCTAssertEqual(big.drawCalls, big.pageCount)
        XCTAssertEqual(big.pageCount, 128)
        XCTAssertEqual(big.bufferAllocations, 2)
    }

    func testSavingsAgainstTheFloat32Baseline() throws {
        let page = try Engine.evaluateBuilding(load(quads: 128))
        XCTAssertEqual(page.vertexBufferBytes, 512 * 20)
        XCTAssertEqual(page.legacyBytes, 512 * 40 + 768 * 4)
        XCTAssertEqual(page.savedBytes, page.legacyBytes - page.vertexBufferBytes - page.indexBufferBytes)
        XCTAssertEqual(page.savedPermille, 500)
        XCTAssertEqual(page.alignedBytes, 12_288 + 4_096)
        let empty = try Engine.evaluateBuilding(load(quads: 0))
        XCTAssertEqual([empty.alignedBytes, empty.bufferAllocations, empty.savedPermille, empty.drawCalls], [0, 0, 0, 0])
    }

    // MARK: - Masks

    func testMask1024IsExactlyOneTwoFourMiB() throws {
        let r = try Engine.evaluateMask(mask([(.water, 1)]))
        let rg = try Engine.evaluateMask(mask([(.water, 1), (.farmland, 1)]))
        let rgba = try Engine.evaluateMask(mask([(.water, 1), (.farmland, 1), (.coast, 1), (.roadOcclusion, 1)]))
        XCTAssertEqual([r.format, rg.format, rgba.format], [.r8Unorm, .rg8Unorm, .rgba8Unorm])
        XCTAssertEqual([r.rawBytes, rg.rawBytes, rgba.rawBytes], [1_048_576, 2_097_152, 4_194_304])
        XCTAssertEqual([r.alignedBytes, rg.alignedBytes, rgba.alignedBytes], [1_048_576, 2_097_152, 4_194_304])
    }

    func testThreeMasksTakeRGBAWithOneSlotWasted() throws {
        let three = try Engine.evaluateMask(mask([(.water, 5), (.coast, 5), (.roadOcclusion, 5)]))
        XCTAssertEqual(three.format, .rgba8Unorm)
        XCTAssertEqual(three.wastedChannelSlots, 1)
    }

    func testExactMipChainAndAlignment() throws {
        XCTAssertEqual(Engine.mipTexelCount(edge: 1024, mipmapped: true), 1_398_101)
        XCTAssertEqual(Engine.mipLevelCount(edge: 1024, mipmapped: true), 11)
        XCTAssertEqual(Engine.mipLevelCount(edge: 256, mipmapped: false), 1)
        let rgba = try Engine.evaluateMask(mask(mip: true, [(.water, 1), (.coast, 1), (.roadOcclusion, 1)]))
        XCTAssertEqual(rgba.rawBytes, 5_592_404)
        XCTAssertEqual(rgba.approximateMipBytes, 5_592_405, "4/3 of 4 MiB, rounded down")
        XCTAssertEqual(rgba.alignedBytes, 5_595_136)
        XCTAssertEqual(rgba.alignedBytes % Registry.allocationAlignmentBytes, 0)
        let small = try Engine.evaluateMask(mask(edge: 256, mip: true, [(.water, 1)]))
        XCTAssertEqual(small.rawBytes, 87_381)
        XCTAssertEqual(small.alignedBytes, 90_112)
    }

    func testEmptyChannelsAreDroppedDownToNone() throws {
        let empty = try Engine.evaluateMask(mask(edge: 256, [(.water, 0), (.farmland, 0)]))
        XCTAssertEqual(empty.format, .none)
        XCTAssertEqual(empty.alignedBytes, 0)
        XCTAssertEqual(empty.mipLevels, 0)
        XCTAssertEqual(empty.emptyChannelsDropped, 2)
        XCTAssertEqual(empty.emptyChannelSavedBytes, 256 * 256 * 2)
        let one = try Engine.evaluateMask(mask([(.water, 0), (.farmland, 10), (.coast, 0)]))
        XCTAssertEqual(one.format, .r8Unorm)
        XCTAssertEqual(one.activeChannels, [.farmland])
        XCTAssertEqual(one.emptyChannelSavedBytes, 4_194_304 - 1_048_576)
        XCTAssertEqual(try Engine.evaluateMask(mask([])).format, .none)
    }

    func testMasksAreLinearNorthUpAndValidated() {
        assertThrows(.sRGBMaskRejected) { _ = try Engine.evaluateMask(self.mask(colorSpace: .sRGB, [(.water, 1)])) }
        assertThrows(.orientationRejected(.southUpBottomLeftOrigin)) {
            _ = try Engine.evaluateMask(self.mask(orientation: .southUpBottomLeftOrigin, [(.water, 1)]))
        }
        assertThrows(.invalidMaskEdge(2_000)) { _ = try Engine.evaluateMask(self.mask(edge: 2_000, [(.water, 1)])) }
        assertThrows(.duplicateMaskChannel(.water)) { _ = try Engine.evaluateMask(self.mask([(.water, 1), (.water, 2)])) }
        assertThrows(.coverageOutOfRange(channel: .coast, covered: 65_537, texels: 65_536)) {
            _ = try Engine.evaluateMask(self.mask(edge: 256, [(.coast, 65_537)]))
        }
        // Even an empty sRGB mask is refused: the rule is about the texture, not its content.
        assertThrows(.sRGBMaskRejected) { _ = try Engine.evaluateMask(self.mask(colorSpace: .sRGB, [])) }
    }

    // MARK: - The gate

    func testGateStatusesAndDowngradeOrder() throws {
        let harbour = try Engine.evaluateGate(scenarioID: "hongkong-victoria-harbour", tierID: .ram4GB)
        XCTAssertEqual(harbour.status, .exceeded)
        XCTAssertEqual(harbour.actions, [.dropMaskMipmaps, .halveMaskResolution, .trimResidentRing])
        XCTAssertEqual(harbour.projectedStatus, .pressureWarning, "the listed downgrades are not enough on a 4 GB device")
        XCTAssertLessThan(harbour.projectedBytes, harbour.totalBytes)
        let mega = try Engine.evaluateGate(scenarioID: "tokyo-nishi-shinjuku-megablock", tierID: .ram4GB)
        XCTAssertEqual(mega.actions.first, .switchToPerPageUInt16, "no mipmaps to drop, the mask is already at its smallest")
        let roomy = try Engine.evaluateGate(scenarioID: "tokyo-shinjuku", tierID: .ram12GBPlus)
        XCTAssertEqual(roomy.status, .withinBudget)
        XCTAssertEqual(roomy.actions, [])
        XCTAssertEqual(roomy.projectedBytes, roomy.totalBytes)
        for scenario in Registry.scenarios {
            var last = Int.max
            for tier in Registry.deviceTiers {
                let result = try Engine.evaluateGate(scenario, tier: tier)
                XCTAssertEqual(result.totalBytes, scenario.residentTiles * (result.buildingBytesPerTile + result.maskBytesPerTile))
                XCTAssertLessThanOrEqual(result.projectedBytes, result.totalBytes)
                XCTAssertLessThanOrEqual(result.actions.count, last, "a larger device needs more downgrades for \(scenario.id)")
                last = result.actions.count
            }
        }
        assertThrows(.unknownScenario("nowhere")) { _ = try Engine.evaluateGate(scenarioID: "nowhere", tierID: .ram4GB) }
    }

    // MARK: - The 16 reference cases

    func testReferenceCasesMatchTheRegistry() throws {
        XCTAssertEqual(Engine.referenceProblems(), [])
        XCTAssertEqual(try Engine.referenceLines(), Engine.expectedReferenceLines())
        XCTAssertEqual(try Engine.referenceLines().count, 16)
    }

    func testReferenceCasesMatchTheDecisionTextVerbatim() throws {
        let decision = try String(contentsOf: Self.root.appendingPathComponent("docs/decisions/1506.md"), encoding: .utf8)
        let block = try XCTUnwrap(decision.components(separatedBy: "```text\n").dropFirst().first?.components(separatedBy: "```").first)
        let lines = block.split(separator: "\n").map(String.init)
        XCTAssertEqual(lines, try Engine.referenceLines())
    }

    // MARK: - Values

    func testDeterministicAndCodable() throws {
        XCTAssertEqual(try Engine.referenceLines(), try Engine.referenceLines())
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let scenarios = try encoder.encode(Registry.scenarios)
        XCTAssertEqual(try JSONDecoder().decode([Map3DBudgetScenario].self, from: scenarios), Registry.scenarios)
        XCTAssertEqual(try encoder.encode(Registry.scenarios), scenarios)
        let result = try Engine.evaluateGate(scenarioID: "osaka-umeda", tierID: .ram6GB)
        XCTAssertEqual(try JSONDecoder().decode(Map3DBudgetGateResult.self, from: encoder.encode(result)), result)
        let error = Map3DVertexPageMaskBudgetError.indexOverflow(vertexCount: 65_536, limit: 65_535)
        XCTAssertEqual(try JSONDecoder().decode(Map3DVertexPageMaskBudgetError.self, from: encoder.encode(error)), error)
        let packed = try packer().pack(stream(quads: 3, loose: 1))
        XCTAssertEqual(try JSONDecoder().decode(Map3DVertexPackResult.self, from: encoder.encode(packed)), packed)
    }
}
