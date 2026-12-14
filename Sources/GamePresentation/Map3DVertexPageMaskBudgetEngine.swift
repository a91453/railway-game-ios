import Foundation

// MARK: - Decision 1506: the integer engine

/// Why a budget question has no answer. Nothing is clamped or truncated
/// silently: a count that does not fit is an error.
enum Map3DVertexPageMaskBudgetError: Error, Sendable, Equatable, Codable {
    case negativeCount(field: String, value: Int)
    /// A page must hold at least one quad, a whole number of quads, and
    /// fit page-local 16-bit indices.
    case invalidPageCapacity(Int)
    case invalidRecentWindow(Int)
    /// The vertices of one draw do not fit the index width asked for.
    case indexOverflow(vertexCount: Int, limit: Int)
    case invalidMaskEdge(Int)
    /// Masks are linear data; an sRGB texture would bend the coverage.
    case sRGBMaskRejected
    /// Only the top-left origin, north up, is accepted.
    case orientationRejected(Map3DMaskOrientation)
    case duplicateMaskChannel(Map3DMaskChannel)
    case coverageOutOfRange(channel: Map3DMaskChannel, covered: Int, texels: Int)
    case invalidResidentTiles(Int)
    case unknownScenario(String)
    case unknownTier(Map3DDeviceMemoryTierID)
}

// MARK: - Results

/// A tile's buildings in bytes.
struct Map3DBuildingMeshBudget: Sendable, Equatable, Codable {
    let vertexCount: Int
    let indexCount: Int
    let pageCount: Int
    let indexWidth: Map3DIndexWidth
    let drawCalls: Int
    /// Corners the recent window resolved to a vertex already written.
    let windowDedupSavedVertices: Int
    let vertexBufferBytes: Int
    let indexBufferBytes: Int
    /// One vertex buffer and one index buffer per tile (none when empty).
    let bufferAllocations: Int
    /// Both buffers, each rounded up to the allocation alignment.
    let alignedBytes: Int
    /// The same topology as `legacyFloat32` vertices and 32-bit indices.
    let legacyBytes: Int
    let savedBytes: Int
    /// `savedBytes` per thousand of `legacyBytes`, rounded down.
    let savedPermille: Int
}

/// A tile's mask texture in bytes.
struct Map3DMaskTextureBudget: Sendable, Equatable, Codable {
    let format: Map3DMaskTextureFormat
    let activeChannels: [Map3DMaskChannel]
    let emptyChannelsDropped: Int
    /// Slots the format stores that no channel uses (three masks in RGBA8).
    let wastedChannelSlots: Int
    let mipLevels: Int
    /// The exact sum of every level's texels times the bytes per texel.
    let rawBytes: Int
    /// The `4/3` rule of thumb, rounded down, for comparison only.
    let approximateMipBytes: Int
    let alignedBytes: Int
    /// What dropping the empty channels saved against the format every
    /// declared channel would have needed.
    let emptyChannelSavedBytes: Int
}

enum Map3DBudgetGateStatus: String, Sendable, Equatable, Codable, CaseIterable {
    case withinBudget
    case pressureWarning
    case exceeded
}

/// The downgrades the gate tries, in this order, each at most once, until
/// the total is within the soft limit.
enum Map3DBudgetDowngradeAction: String, Sendable, Equatable, Codable, CaseIterable {
    case dropMaskMipmaps
    case halveMaskResolution
    case switchToPerPageUInt16
    case trimResidentRing
}

struct Map3DBudgetGateResult: Sendable, Equatable, Codable {
    let scenarioID: String
    let tier: Map3DDeviceMemoryTierID
    let buildingBytesPerTile: Int
    let maskBytesPerTile: Int
    let totalBytes: Int
    let status: Map3DBudgetGateStatus
    let actions: [Map3DBudgetDowngradeAction]
    let projectedBytes: Int
    let projectedStatus: Map3DBudgetGateStatus
}

// MARK: - The engine

/// Decision 1506's arithmetic: integers only, the same answer on every
/// platform, every number read from ``Map3DVertexPageMaskBudgetRegistry``.
enum Map3DVertexPageMaskBudgetEngine {
    private typealias Registry = Map3DVertexPageMaskBudgetRegistry

    // MARK: Integer helpers

    /// `ceil(numerator / denominator)` for a numerator of zero or more and
    /// a positive denominator.
    static func ceilDiv(_ numerator: Int, _ denominator: Int) -> Int {
        (numerator + denominator - 1) / denominator
    }

    /// `bytes` rounded up to a whole number of `alignment`; zero stays zero
    /// (no allocation).
    static func alignUp(_ bytes: Int, to alignment: Int = Registry.allocationAlignmentBytes) -> Int {
        bytes == 0 ? 0 : ceilDiv(bytes, alignment) * alignment
    }

    // MARK: Pages and indices

    /// Pages for a vertex count when vertices can fill every slot.
    static func pageCount(vertexCount: Int, pageCapacity: Int = Registry.pageVertexCapacity) -> Int {
        ceilDiv(vertexCount, pageCapacity)
    }

    static func validatePageCapacity(_ capacity: Int) throws(Map3DVertexPageMaskBudgetError) {
        let quadVertices = 4
        guard capacity >= quadVertices, capacity % quadVertices == 0, capacity <= Registry.uint16VertexLimit else {
            throw .invalidPageCapacity(capacity)
        }
    }

    /// Pages ``Map3DVertexPagePacker`` fills with `quads` independent
    /// quads followed by `looseTriangles` triangles: a triangle never
    /// splits across pages, so a page of loose triangles keeps
    /// `capacity / 3` of them.
    static func packedPageCount(quads: Int, looseTriangles: Int, pageCapacity: Int = Registry.pageVertexCapacity) throws(Map3DVertexPageMaskBudgetError) -> Int {
        try validatePageCapacity(pageCapacity)
        guard quads >= 0 else { throw .negativeCount(field: "quads", value: quads) }
        guard looseTriangles >= 0 else { throw .negativeCount(field: "looseTriangles", value: looseTriangles) }
        let quadsPerPage = pageCapacity / 4
        var pages = quads / quadsPerPage
        let rest = quads % quadsPerPage
        var used = 0
        if rest > 0 {
            pages += 1
            used = 4 * rest
        }
        var triangles = looseTriangles
        if triangles > 0, used > 0 {
            triangles -= min((pageCapacity - used) / 3, triangles)
        }
        if triangles > 0 {
            pages += ceilDiv(triangles, pageCapacity / 3)
        }
        return pages
    }

    /// The index width a draw of `vertexCount` vertices needs. Per-page
    /// draws are always 16-bit; a merged draw is 16-bit up to 65,535
    /// vertices (0xFFFF stays the restart value) and 32-bit beyond; a
    /// forced 16-bit merged draw beyond that is an error, never a
    /// truncation.
    static func indexWidth(vertexCount: Int, drawMode: Map3DBuildingDrawMode) throws(Map3DVertexPageMaskBudgetError) -> Map3DIndexWidth {
        guard vertexCount >= 0 else { throw .negativeCount(field: "vertexCount", value: vertexCount) }
        switch drawMode {
        case .perPageUInt16:
            return .uint16
        case .mergedAdaptive, .mergedForcedUInt16:
            guard vertexCount <= Registry.uint32VertexLimit else {
                throw .indexOverflow(vertexCount: vertexCount, limit: Registry.uint32VertexLimit)
            }
            if vertexCount <= Registry.uint16VertexLimit { return .uint16 }
            guard drawMode == .mergedAdaptive else {
                throw .indexOverflow(vertexCount: vertexCount, limit: Registry.uint16VertexLimit)
            }
            return .uint32
        }
    }

    static func stride(_ id: Map3DVertexLayoutID, includesUV: Bool) -> Int {
        Registry.layout(id)?.stride(includesUV: includesUV) ?? 0
    }

    /// The bytes of a tile's buildings in the quantized layout, beside the
    /// float32 baseline.
    static func evaluateBuilding(
        _ load: Map3DBuildingMeshLoad,
        pageCapacity: Int = Registry.pageVertexCapacity,
        alignment: Int = Registry.allocationAlignmentBytes
    ) throws(Map3DVertexPageMaskBudgetError) -> Map3DBuildingMeshBudget {
        let pages = try packedPageCount(quads: load.quadCount, looseTriangles: load.looseTriangleCount, pageCapacity: pageCapacity)
        let vertices = 4 * load.quadCount + 3 * load.looseTriangleCount
        let indices = 6 * load.quadCount + 3 * load.looseTriangleCount
        let width = try indexWidth(vertexCount: vertices, drawMode: load.drawMode)
        let draws: Int = switch load.drawMode {
        case .perPageUInt16: pages
        case .mergedAdaptive, .mergedForcedUInt16: vertices > 0 ? 1 : 0
        }
        let vertexBytes = vertices * stride(.packedQuantized8, includesUV: load.includesUV)
        let indexBytes = indices * width.bytes
        let legacy = vertices * stride(.legacyFloat32, includesUV: load.includesUV) + indices * Map3DIndexWidth.uint32.bytes
        let saved = legacy - vertexBytes - indexBytes
        return Map3DBuildingMeshBudget(
            vertexCount: vertices,
            indexCount: indices,
            pageCount: pages,
            indexWidth: width,
            drawCalls: draws,
            windowDedupSavedVertices: 2 * load.quadCount,
            vertexBufferBytes: vertexBytes,
            indexBufferBytes: indexBytes,
            bufferAllocations: (vertexBytes > 0 ? 1 : 0) + (indexBytes > 0 ? 1 : 0),
            alignedBytes: alignUp(vertexBytes, to: alignment) + alignUp(indexBytes, to: alignment),
            legacyBytes: legacy,
            savedBytes: saved,
            savedPermille: legacy > 0 ? saved * 1000 / legacy : 0
        )
    }

    // MARK: Masks

    /// The narrowest format holding `activeChannelCount` masks.
    static func selectFormat(activeChannelCount: Int) -> Map3DMaskTextureFormat {
        switch activeChannelCount {
        case ...0: .none
        case 1: .r8Unorm
        case 2: .rg8Unorm
        default: .rgba8Unorm
        }
    }

    /// Texels of a square texture and, when mipmapped, every level down to
    /// 1×1, added exactly.
    static func mipTexelCount(edge: Int, mipmapped: Bool) -> Int {
        var total = 0
        var size = edge
        while size > 0 {
            total += size * size
            if !mipmapped || size == 1 { break }
            size /= 2
        }
        return total
    }

    /// Levels of a power-of-two square texture.
    static func mipLevelCount(edge: Int, mipmapped: Bool) -> Int {
        guard edge > 0 else { return 0 }
        return mipmapped ? Int.bitWidth - edge.leadingZeroBitCount : 1
    }

    static func evaluateMask(
        _ request: Map3DMaskTextureRequest,
        alignment: Int = Registry.allocationAlignmentBytes
    ) throws(Map3DVertexPageMaskBudgetError) -> Map3DMaskTextureBudget {
        guard Registry.maskEdges.contains(request.edgeTexels) else { throw .invalidMaskEdge(request.edgeTexels) }
        guard request.colorSpace == .linear else { throw .sRGBMaskRejected }
        guard request.orientation == .northUpTopLeftOrigin else { throw .orientationRejected(request.orientation) }
        let texelsPerLevel = request.edgeTexels * request.edgeTexels
        var seen: [Map3DMaskChannel] = []
        for coverage in request.channels {
            guard !seen.contains(coverage.channel) else { throw .duplicateMaskChannel(coverage.channel) }
            seen.append(coverage.channel)
            guard coverage.coveredTexels >= 0, coverage.coveredTexels <= texelsPerLevel else {
                throw .coverageOutOfRange(channel: coverage.channel, covered: coverage.coveredTexels, texels: texelsPerLevel)
            }
        }
        let active = request.channels.filter { $0.coveredTexels > 0 }.map(\.channel)
        let format = selectFormat(activeChannelCount: active.count)
        let declared = selectFormat(activeChannelCount: request.channels.count)
        let texels = mipTexelCount(edge: request.edgeTexels, mipmapped: request.mipmapped)
        let raw = texels * format.bytesPerTexel
        let aligned = alignUp(raw, to: alignment)
        let baseBytes = texelsPerLevel * format.bytesPerTexel
        return Map3DMaskTextureBudget(
            format: format,
            activeChannels: active,
            emptyChannelsDropped: request.channels.count - active.count,
            wastedChannelSlots: format.channelSlots - active.count,
            mipLevels: format == .none ? 0 : mipLevelCount(edge: request.edgeTexels, mipmapped: request.mipmapped),
            rawBytes: raw,
            approximateMipBytes: request.mipmapped ? baseBytes * 4 / 3 : baseBytes,
            alignedBytes: aligned,
            emptyChannelSavedBytes: alignUp(texels * declared.bytesPerTexel, to: alignment) - aligned
        )
    }

    // MARK: The gate

    static func status(totalBytes: Int, tier: Map3DDeviceMemoryTier) -> Map3DBudgetGateStatus {
        if totalBytes <= tier.softLimitBytes { return .withinBudget }
        if totalBytes <= tier.hardLimitBytes { return .pressureWarning }
        return .exceeded
    }

    private static func tileBytes(_ building: Map3DBuildingMeshLoad, _ mask: Map3DMaskTextureRequest) throws(Map3DVertexPageMaskBudgetError) -> (building: Int, mask: Int) {
        let buildingBytes = try evaluateBuilding(building).alignedBytes
        let maskBytes = try evaluateMask(mask).alignedBytes
        return (buildingBytes, maskBytes)
    }

    /// The resident tiles' buildings and masks against a device tier, and
    /// the downgrades that bring them back under the soft limit.
    static func evaluateGate(_ scenario: Map3DBudgetScenario, tier: Map3DDeviceMemoryTier) throws(Map3DVertexPageMaskBudgetError) -> Map3DBudgetGateResult {
        guard scenario.residentTiles >= 1 else { throw .invalidResidentTiles(scenario.residentTiles) }
        let perTile = try tileBytes(scenario.building, scenario.mask)
        let total = scenario.residentTiles * (perTile.building + perTile.mask)
        let initial = status(totalBytes: total, tier: tier)
        var building = scenario.building
        var mask = scenario.mask
        var tiles = scenario.residentTiles
        var projected = total
        var actions: [Map3DBudgetDowngradeAction] = []
        if initial != .withinBudget {
            for action in Map3DBudgetDowngradeAction.allCases {
                if projected <= tier.softLimitBytes { break }
                let maskBudget = try evaluateMask(mask)
                switch action {
                case .dropMaskMipmaps:
                    guard mask.mipmapped, maskBudget.format != .none else { continue }
                    mask = Map3DMaskTextureRequest(edgeTexels: mask.edgeTexels, mipmapped: false, colorSpace: mask.colorSpace, orientation: mask.orientation, channels: mask.channels)
                case .halveMaskResolution:
                    guard maskBudget.format != .none, mask.edgeTexels > Registry.maskMinimumEdgeAfterHalving else { continue }
                    let channels = mask.channels.map { Map3DMaskChannelCoverage(channel: $0.channel, coveredTexels: ceilDiv($0.coveredTexels, 4)) }
                    mask = Map3DMaskTextureRequest(edgeTexels: mask.edgeTexels / 2, mipmapped: mask.mipmapped, colorSpace: mask.colorSpace, orientation: mask.orientation, channels: channels)
                case .switchToPerPageUInt16:
                    guard building.drawMode == .mergedAdaptive, try evaluateBuilding(building).indexWidth == .uint32 else { continue }
                    building = Map3DBuildingMeshLoad(quadCount: building.quadCount, looseTriangleCount: building.looseTriangleCount, includesUV: building.includesUV, drawMode: .perPageUInt16)
                case .trimResidentRing:
                    guard tiles > 1 else { continue }
                    tiles = max(1, tiles * Registry.residentRingTrimNumerator / Registry.residentRingTrimDenominator)
                }
                actions.append(action)
                let bytes = try tileBytes(building, mask)
                projected = tiles * (bytes.building + bytes.mask)
            }
        }
        return Map3DBudgetGateResult(
            scenarioID: scenario.id,
            tier: tier.id,
            buildingBytesPerTile: perTile.building,
            maskBytesPerTile: perTile.mask,
            totalBytes: total,
            status: initial,
            actions: actions,
            projectedBytes: projected,
            projectedStatus: status(totalBytes: projected, tier: tier)
        )
    }

    static func evaluateGate(scenarioID: String, tierID: Map3DDeviceMemoryTierID) throws(Map3DVertexPageMaskBudgetError) -> Map3DBudgetGateResult {
        guard let scenario = Registry.scenario(id: scenarioID) else { throw .unknownScenario(scenarioID) }
        guard let tier = Registry.tier(tierID) else { throw .unknownTier(tierID) }
        return try evaluateGate(scenario, tier: tier)
    }

    // MARK: The 16 reference cases

    static func line(_ reference: Map3DVertexPageReferenceCase) throws(Map3DVertexPageMaskBudgetError) -> String {
        let r = try evaluateBuilding(reference.load)
        return "\(reference.id) vertices=\(r.vertexCount) pages=\(r.pageCount) index=\(r.indexWidth.rawValue) draws=\(r.drawCalls) "
            + "vertexBytes=\(r.vertexBufferBytes) indexBytes=\(r.indexBufferBytes) alignedBytes=\(r.alignedBytes) "
            + "legacyBytes=\(r.legacyBytes) savedPermille=\(r.savedPermille)"
    }

    static func line(_ reference: Map3DMaskReferenceCase) throws(Map3DVertexPageMaskBudgetError) -> String {
        let r = try evaluateMask(reference.request)
        return "\(reference.id) format=\(r.format.rawValue) mipLevels=\(r.mipLevels) rawBytes=\(r.rawBytes) "
            + "alignedBytes=\(r.alignedBytes) emptyDropped=\(r.emptyChannelsDropped) wastedSlots=\(r.wastedChannelSlots) "
            + "savedBytes=\(r.emptyChannelSavedBytes)"
    }

    static func line(_ reference: Map3DBudgetReferenceCase) throws(Map3DVertexPageMaskBudgetError) -> String {
        let r = try evaluateGate(scenarioID: reference.scenarioID, tierID: reference.tier)
        let actions = r.actions.isEmpty ? "none" : r.actions.map(\.rawValue).joined(separator: ",")
        return "\(reference.id) total=\(r.totalBytes) status=\(r.status.rawValue) actions=\(actions) "
            + "projected=\(r.projectedBytes) projectedStatus=\(r.projectedStatus.rawValue)"
    }

    /// The 16 canonical lines, vertex cases, then mask cases, then budget
    /// cases: what the decision's text block and the audit print.
    static func referenceLines() throws(Map3DVertexPageMaskBudgetError) -> [String] {
        var lines: [String] = []
        for reference in Registry.vertexCases { lines.append(try line(reference)) }
        for reference in Registry.maskCases { lines.append(try line(reference)) }
        for reference in Registry.budgetCases { lines.append(try line(reference)) }
        return lines
    }

    /// The lines the registry expects, in the same order.
    static func expectedReferenceLines() -> [String] {
        Registry.vertexCases.map { "\($0.id) \($0.expected)" }
            + Registry.maskCases.map { "\($0.id) \($0.expected)" }
            + Registry.budgetCases.map { "\($0.id) \($0.expected)" }
    }

    /// Every reference case whose recomputed line differs from its
    /// expected one; empty when all 16 agree.
    static func referenceProblems() -> [String] {
        let expected = expectedReferenceLines()
        do {
            let actual = try referenceLines()
            guard actual.count == expected.count else { return ["\(actual.count) lines, expected \(expected.count)"] }
            return zip(actual, expected).compactMap { pair in pair.0 == pair.1 ? nil : "got \(pair.0), expected \(pair.1)" }
        } catch {
            return ["\(error)"]
        }
    }
}

// MARK: - The page packer

/// A vertex as the packer compares it: position in millimetres (the GPU
/// keeps float32 metres), SNORM8 normal, RGBA8 colour and a material.
struct Map3DPackedVertexKey: Sendable, Hashable, Codable {
    let xMillimetres: Int32
    let yMillimetres: Int32
    let zMillimetres: Int32
    let normalX: Int8
    let normalY: Int8
    let normalZ: Int8
    let rgba: UInt32
    let material: UInt16

    func sharesPosition(with other: Map3DPackedVertexKey) -> Bool {
        xMillimetres == other.xMillimetres && yMillimetres == other.yMillimetres && zMillimetres == other.zMillimetres
    }
}

struct Map3DPackedTriangle: Sendable, Equatable, Codable {
    let a: Map3DPackedVertexKey
    let b: Map3DPackedVertexKey
    let c: Map3DPackedVertexKey

    var corners: [Map3DPackedVertexKey] { [a, b, c] }
}

/// One page: at most the page capacity of vertices, indices local to it.
struct Map3DVertexPage: Sendable, Equatable, Codable {
    var vertices: [Map3DPackedVertexKey]
    var indices: [UInt16]
}

struct Map3DVertexPackResult: Sendable, Equatable, Codable {
    let pages: [Map3DVertexPage]
    /// Corners resolved to a vertex already in the page by the window.
    let windowHits: Int
    /// Corners written again because the window held a vertex at the same
    /// position with another normal, colour or material: hard edges stay.
    let hardEdgeRejections: Int
    /// Corners the window held on the page before, written once into the
    /// new page so later corners on the seam reuse them.
    let seamReemits: Int

    var vertexCount: Int { pages.reduce(0) { $0 + $1.vertices.count } }
    var indexCount: Int { pages.reduce(0) { $0 + $1.indices.count } }
}

/// Packs triangles into pages, comparing each corner only with the last
/// `recentWindow` vertices written (constant work per corner). Only an
/// exact match of position, normal, colour and material is merged; a
/// triangle never splits across pages.
struct Map3DVertexPagePacker: Sendable, Equatable {
    let pageCapacity: Int
    let recentWindow: Int

    init(
        pageCapacity: Int = Map3DVertexPageMaskBudgetRegistry.pageVertexCapacity,
        recentWindow: Int = Map3DVertexPageMaskBudgetRegistry.recentWindow
    ) throws(Map3DVertexPageMaskBudgetError) {
        try Map3DVertexPageMaskBudgetEngine.validatePageCapacity(pageCapacity)
        guard recentWindow >= 0 else { throw .invalidRecentWindow(recentWindow) }
        self.pageCapacity = pageCapacity
        self.recentWindow = recentWindow
    }

    private struct WindowEntry {
        let page: Int
        let local: Int
        let key: Map3DPackedVertexKey
    }

    func pack(_ triangles: [Map3DPackedTriangle]) -> Map3DVertexPackResult {
        var pages: [Map3DVertexPage] = []
        var current = Map3DVertexPage(vertices: [], indices: [])
        var pageNumber = 0
        var window: [WindowEntry] = []
        var hits = 0
        var hardEdges = 0
        var seams = 0

        func find(_ key: Map3DPackedVertexKey, in entries: [WindowEntry]) -> Int? {
            entries.last { $0.page == pageNumber && $0.key == key }?.local
        }

        // The writes a triangle needs, found by running it on a copy of the
        // window: a vertex the window drops while the triangle is written
        // is written again, so counting the misses beforehand is not enough.
        func writesNeeded(_ corners: [Map3DPackedVertexKey]) -> Int {
            var entries = window
            var writes = 0
            for corner in corners where find(corner, in: entries) == nil {
                entries.append(WindowEntry(page: pageNumber, local: current.vertices.count + writes, key: corner))
                writes += 1
                if entries.count > recentWindow { entries.removeFirst() }
            }
            return writes
        }

        for triangle in triangles {
            let corners = triangle.corners
            if current.vertices.count + writesNeeded(corners) > pageCapacity {
                pages.append(current)
                current = Map3DVertexPage(vertices: [], indices: [])
                pageNumber += 1
            }
            for corner in corners {
                if let local = find(corner, in: window) {
                    hits += 1
                    current.indices.append(UInt16(local))
                    continue
                }
                if window.contains(where: { $0.key == corner }) {
                    seams += 1
                } else if window.contains(where: { $0.key.sharesPosition(with: corner) }) {
                    hardEdges += 1
                }
                let local = current.vertices.count
                current.vertices.append(corner)
                current.indices.append(UInt16(local))
                window.append(WindowEntry(page: pageNumber, local: local, key: corner))
                if window.count > recentWindow { window.removeFirst() }
            }
        }
        if !current.indices.isEmpty { pages.append(current) }
        return Map3DVertexPackResult(pages: pages, windowHits: hits, hardEdgeRejections: hardEdges, seamReemits: seams)
    }
}
