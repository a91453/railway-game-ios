// Decision 1573: the Taiwan overlay container (`TWX1`), its reader and its
// writer. A pack of this format is built and signed outside this
// repository; the repository keeps only this generic reader, the public
// keys it trusts and tests on made-up boxes. With no pack (or a pack that
// fails any check) every layer is empty and the map is drawn as today.
//
// Layout, little-endian, version 1:
//
//     header   magic "TWX1", version u16, layer u8, flags u8 (0),
//              chunk count u32
//     index    per chunk: id u32 (strictly ascending), offset u32,
//              length u32, compression u8 (0, stored), 3 reserved bytes (0)
//     chunks   back to back in index order, the first right after the
//              index: record count u32, then that many records
//     trailer  SHA-256 of every byte before it
//
// Records by layer (``TaiwanOverlayLayer``):
//
//     1 heights        key u64 (strictly ascending through the file),
//                      storeys u8 (1–200)
//     2 railCorridor   a mesh record (below); flags bit 0 a station
//                      building, followed by its station key u32
//     3 cityLandmarks  a mesh record; flags bit 0 must be 0; far required
//     4 placeNames     latitude i32, longitude i32 (1e-6°), kind u8,
//                      name length u8 (1–96), the name in UTF-8
//     5 roadLOD        id u32 (unique), lodTier u8 (1–4), roadClass u8
//                      (0–11), flags u8 (bit 0 elevated, bits 1..7 0),
//                      vertexCount u16 (2–256), then vertexCount pairs
//                      of latitude i32, longitude i32 (1e-6°, Taiwan box)
//
//     mesh record      id u32 (unique), latitude i32, longitude i32
//                      (1e-6°), flags u8 (bit 0 station, bit 1 glass),
//                      [station key u32], palette count u8 (1–6), palette
//                      colours u32 each (vertex colours, only the building
//                      colours of ``TaiwanOverlaySpec/allowedColours``),
//                      glass mask u8, near length u32, near bytes, far
//                      length u32 (0: use near; layer 3 needs one), far
//                      bytes. Near and far are the landmark mesh encoding
//                      (``LandmarkMesh/decodedLandmark(_:full:palette:glass:bandedGlass:)``):
//                      vertex count u16, x y i16 cm, z u16 cm, triangle
//                      count u16, three u16 vertex indices and a u8
//                      palette index each. Flat colours, no textures.
//
// Every read is bounds-checked and every failure is a thrown
// ``TaiwanOverlayError``; nothing here traps on a hostile file.

import Foundation

/// Decision 1573 / 1787: the five layers of the Taiwan overlay.
public enum TaiwanOverlayLayer: UInt8, Sendable, CaseIterable {
    /// L1: storeys for buildings whose height was only guessed or tagged.
    case heights = 1
    /// L2: buildings along the railway, station buildings among them.
    case railCorridor = 2
    /// L3: city landmarks, each with a far version.
    case cityLandmarks = 3
    /// L4: names and places of sights, temples and schools.
    case placeNames = 4
    /// L5 (Decision 1787): multi-tier road LOD polylines (L1–L4).
    case roadLOD = 5
}

/// Decision 1573: why a container was refused.
public enum TaiwanOverlayError: Error, Equatable, Sendable {
    /// The file is larger than ``TaiwanOverlaySpec/maximumBytes``.
    case tooLarge(Int)
    /// The file ended where more was declared (at that byte).
    case truncated(at: Int)
    case badMagic
    case unsupportedVersion(UInt16)
    case unknownLayer(UInt8)
    /// The caller asked for another layer.
    case wrongLayer(TaiwanOverlayLayer)
    /// A reserved byte or flag bit is not zero (at that byte).
    case reservedBits(at: Int)
    case unsupportedCompression(UInt8)
    /// A chunk's id is not above the one before it, or it does not start
    /// right where the one before it ended.
    case chunkOutOfOrder(chunk: Int)
    /// Bytes left over: after the trailer, or inside a chunk after its
    /// records.
    case trailingBytes(Int)
    case checksumMismatch
    case badSignature
    case badRecord(chunk: Int, record: Int, Reason)

    public enum Reason: Equatable, Sendable {
        case coordinate
        case flags
        case storeys
        case keyOrder
        case duplicateRecordID
        /// Two station buildings for one station.
        case duplicateStation
        case paletteSize
        case colourNotAllowed(UInt32)
        case glassMask
        case emptyMesh
        case vertexIndex
        case paletteIndex
        case meshLength
        case missingFar
        /// The far version has more triangles than the near one.
        case farNotSimpler
        /// The far version reaches past the near one's plan.
        case farWiderThanNear
        case placeKind
        case name
        /// L5 roadLOD: tier byte outside 1...4.
        case roadLODTier
        /// L5 roadLOD: class byte outside 0...11.
        case roadClass
        /// L5 roadLOD: vertex count outside 2...256.
        case vertexCount
    }
}

/// Decision 1573: the format's constants and the colours a mesh may use.
public enum TaiwanOverlaySpec {
    public static let magic: [UInt8] = Array("TWX1".utf8)
    public static let version: UInt16 = 1
    /// A whole file, bytes (the pack's mesh budget).
    public static let maximumBytes = 12 * 1024 * 1024
    public static let headerBytes = 12
    public static let indexEntryBytes = 16
    public static let checksumBytes = 32
    public static let maximumMaterials = 6
    public static let maximumStoreys: UInt8 = 200
    public static let maximumNameBytes = 96
    /// Decision 1787: minimum and maximum vertices in one L5 road polyline.
    public static let minimumRoadVertices = 2
    public static let maximumRoadVertices = 256
    /// Decision 1787: valid geographic bounds (1e-6°) for L5 Taiwan road
    /// polylines (covers Taiwan, Penghu, Kinmen, Matsu and outlying islets
    /// while rejecting out-of-region or hostile coordinates).
    public static let taiwanLatitudeE6Range: ClosedRange<Int32> = 21_500_000...26_500_000
    public static let taiwanLongitudeE6Range: ClosedRange<Int32> = 118_000_000...122_500_000

    /// The building colours of ``Map3DPalette`` a mesh may use (the flat,
    /// low-poly look; no other colour, no texture, decision 1573).
    public static let allowedColours: Set<UInt32> = {
        var colours: Set<UInt32> = [
            Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.roof, Map3DPalette.slateRoofTile,
            Map3DPalette.terracottaTile, Map3DPalette.redBrick, Map3DPalette.heritageBrick, Map3DPalette.steel,
            Map3DPalette.dark, Map3DPalette.paneSky,
        ]
        colours.formUnion(Map3DPalette.cityConcreteWalls)
        colours.formUnion(Map3DPalette.cityOfficeWalls)
        colours.formUnion(Map3DPalette.cityRoofs.map { $0.color })
        return colours
    }()

    /// The key a station building carries: FNV-1a (32-bit) of the station
    /// catalog's id (`station-…`), so the pack names no station in words.
    public static func stationKey(_ catalogID: String) -> UInt32 {
        var hash: UInt32 = 0x811C_9DC5
        for byte in catalogID.utf8 {
            hash ^= UInt32(byte)
            hash = hash &* 0x0100_0193
        }
        return hash
    }

    /// Decision 1787: canonical spatial chunk ID for L5 `roadLOD` containers.
    /// Bits 28..31 carry `tier` (1...4), bits 14..27 carry `row` (0...16383),
    /// and bits 0..13 carry `column` (0...16383). Sorting chunks by
    /// `(tier, row, column)` naturally produces strictly ascending chunk IDs.
    public static func roadLODChunkID(tier: TaiwanOverlayRoadLODTier, row: UInt16, column: UInt16) -> UInt32 {
        (UInt32(tier.rawValue) << 28) | (UInt32(row & 0x3FFF) << 14) | UInt32(column & 0x3FFF)
    }

    /// Decision 1787: decodes a canonical L5 `roadLOD` chunk ID back into its
    /// LOD tier and spatial grid cell, or `nil` when bits 28..31 do not hold
    /// a valid ``TaiwanOverlayRoadLODTier``.
    public static func decodeRoadLODChunkID(_ id: UInt32) -> (tier: TaiwanOverlayRoadLODTier, row: UInt16, column: UInt16)? {
        guard let tier = TaiwanOverlayRoadLODTier(rawValue: UInt8((id >> 28) & 0x0F)) else { return nil }
        let row = UInt16((id >> 14) & 0x3FFF)
        let column = UInt16(id & 0x3FFF)
        return (tier, row, column)
    }
}

// MARK: - Contents

/// L1: storeys by building key, for buildings whose storeys were only a
/// guess or an OpenStreetMap tag.
public struct TaiwanOverlayHeights: Equatable, Sendable {
    /// Strictly ascending.
    public let keys: [UInt64]
    public let storeys: [UInt8]

    /// A footprint tile's building: z16 tile x and y and the building's
    /// index in the tile.
    public static func key(tileX: UInt16, tileY: UInt16, index: UInt32) -> UInt64 {
        UInt64(tileX) << 48 | UInt64(tileY) << 32 | UInt64(index)
    }

    public func storeys(forKey key: UInt64) -> Int? {
        var low = 0, high = keys.count
        while low < high {
            let middle = (low + high) / 2
            if keys[middle] < key { low = middle + 1 } else { high = middle }
        }
        return low < keys.count && keys[low] == key ? Int(storeys[low]) : nil
    }

    /// Whether the layer may replace storeys that came `from` there: only
    /// a guess or a tag, never a measured or official record.
    static func overrides(_ from: Map3DFootprints.StoreysFrom) -> Bool {
        from == .guess || from == .tags
    }

    /// The storeys to draw for `key`: the layer's where it has one and the
    /// building's own came only from a guess or a tag, else `current`.
    /// The outline is never touched.
    func storeys(forKey key: UInt64, current: Int, from: Map3DFootprints.StoreysFrom) -> Int {
        guard Self.overrides(from), let override = storeys(forKey: key) else { return current }
        return override
    }
}

/// L2 and L3: one building as flat-coloured meshes.
public struct TaiwanOverlayMesh: Equatable, Sendable {
    public var recordID: UInt32
    /// 1e-6°.
    public var latitudeE6: Int32
    public var longitudeE6: Int32
    /// L2 only: the station this building stands for
    /// (``TaiwanOverlaySpec/stationKey(_:)``); `nil` for any other building.
    public var stationKey: UInt32?
    /// Vertex colours, from ``TaiwanOverlaySpec/allowedColours``.
    public var palette: [UInt32]
    /// The palette indices drawn as curtain glass.
    public var glass: Set<Int>
    public var near: [UInt8]
    /// `nil`: draw the near mesh far away too (L2 only).
    public var far: [UInt8]?

    public init(recordID: UInt32, latitudeE6: Int32, longitudeE6: Int32, stationKey: UInt32? = nil,
                palette: [UInt32], glass: Set<Int> = [], near: [UInt8], far: [UInt8]? = nil) {
        self.recordID = recordID
        self.latitudeE6 = latitudeE6
        self.longitudeE6 = longitudeE6
        self.stationKey = stationKey
        self.palette = palette
        self.glass = glass
        self.near = near
        self.far = far
    }
}

/// L4: a place's name and where it is.
public struct TaiwanOverlayPlace: Equatable, Sendable {
    public enum Kind: UInt8, Sendable, CaseIterable {
        case sight = 1
        case temple = 2
        case school = 3
    }

    public var kind: Kind
    public var latitudeE6: Int32
    public var longitudeE6: Int32
    public var name: String

    public init(kind: Kind, latitudeE6: Int32, longitudeE6: Int32, name: String) {
        self.kind = kind
        self.latitudeE6 = latitudeE6
        self.longitudeE6 = longitudeE6
        self.name = name
    }
}

/// Decision 1787: multi-level road LOD tiers carried inside L5 `roadLOD`.
public enum TaiwanOverlayRoadLODTier: UInt8, Equatable, Hashable, Comparable, Sendable, CaseIterable {
    /// L1: close-up detailed streets and lanes.
    case detail = 1
    /// L2: metropolitan arterials and collectors.
    case urban = 2
    /// L3: intercity provincial and county highways.
    case regional = 3
    /// L4: island-wide national freeways and expressway backbone.
    case island = 4

    /// Camera height threshold (metres) at or above which only L4 (`island`) is active.
    public static let islandThresholdMetres: Double = 6_000
    /// Camera height threshold (metres) at or above which L3 (`regional`) becomes the finest tier.
    public static let regionalThresholdMetres: Double = 2_000
    /// Camera height threshold (metres) at or above which L2 (`urban`) becomes the finest tier.
    public static let urbanThresholdMetres: Double = 700

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// The finest LOD tier active for a camera at `cameraHeightMetres`.
    public static func tier(forCameraHeightMetres cameraHeightMetres: Double) -> TaiwanOverlayRoadLODTier {
        if cameraHeightMetres >= islandThresholdMetres { return .island }
        if cameraHeightMetres >= regionalThresholdMetres { return .regional }
        if cameraHeightMetres >= urbanThresholdMetres { return .urban }
        return .detail
    }

    /// The set of LOD tiers active for `cameraHeightMetres`.
    /// When `includeHigherBackbone` is `true` (default), includes the selected
    /// tier and every coarser higher-order backbone tier above it so freeways
    /// and highways remain continuous as the camera zooms in.
    public static func activeTiers(forCameraHeightMetres cameraHeightMetres: Double,
                                   includeHigherBackbone: Bool = true) -> Set<TaiwanOverlayRoadLODTier> {
        let finest = tier(forCameraHeightMetres: cameraHeightMetres)
        guard includeHigherBackbone else { return [finest] }
        return Set(Self.allCases.filter { $0 >= finest })
    }
}

/// Decision 1787: road classification (0...11) for L5 `roadLOD` polylines.
public enum TaiwanOverlayRoadClass: UInt8, Equatable, Hashable, Comparable, Sendable, CaseIterable {
    /// 0: National freeway (國道).
    case freeway = 0
    /// 1: Expressway (快速道路).
    case expressway = 1
    /// 2: Provincial highway (省道).
    case provincialHighway = 2
    /// 3: County highway or major trunk arterial (縣道／主幹道).
    case countyHighway = 3
    /// 4: Metropolitan major arterial (都會幹道一級).
    case urbanMajor = 4
    /// 5: Metropolitan arterial (都會幹道二級).
    case urbanArterial = 5
    /// 6: Metropolitan collector (都會幹道三級).
    case urbanCollector = 6
    /// 7: Secondary major street (次要幹道).
    case secondaryMajor = 7
    /// 8: Secondary street (次要街道).
    case secondaryStreet = 8
    /// 9: Local street (地區道路).
    case localStreet = 9
    /// 10: Lane (巷道).
    case lane = 10
    /// 11: Alley (弄／細巷).
    case alley = 11

    public static func < (lhs: Self, rhs: Self) -> Bool {
        lhs.rawValue < rhs.rawValue
    }
}

/// Decision 1787: one WGS-84 polyline vertex stored in 1e-6 degrees.
public struct TaiwanOverlayRoadPoint: Equatable, Hashable, Sendable {
    public var latitudeE6: Int32
    public var longitudeE6: Int32

    public init(latitudeE6: Int32, longitudeE6: Int32) {
        self.latitudeE6 = latitudeE6
        self.longitudeE6 = longitudeE6
    }

    public var latitude: Double { Double(latitudeE6) / 1e6 }
    public var longitude: Double { Double(longitudeE6) / 1e6 }
}

/// Decision 1787: one L5 road LOD polyline segment.
public struct TaiwanOverlayRoadSegment: Equatable, Hashable, Sendable {
    /// Bit 0 of `flags`: road deck is elevated (viaduct / overpass).
    public static let elevatedFlag: UInt8 = 1 << 0
    /// Valid flag bits (bits 1..7 are reserved and must be 0).
    public static let allowedFlagsMask: UInt8 = elevatedFlag

    public var recordID: UInt32
    public var lodTier: TaiwanOverlayRoadLODTier
    public var roadClass: TaiwanOverlayRoadClass
    public var isElevated: Bool
    public var points: [TaiwanOverlayRoadPoint]

    public init(recordID: UInt32, lodTier: TaiwanOverlayRoadLODTier, roadClass: TaiwanOverlayRoadClass,
                isElevated: Bool = false, points: [TaiwanOverlayRoadPoint]) {
        self.recordID = recordID
        self.lodTier = lodTier
        self.roadClass = roadClass
        self.isElevated = isElevated
        self.points = points
    }

    /// Geographic bounding box of `points` in 1e-6 degrees, or `nil` when empty.
    public var boundsE6: (minLatitudeE6: Int32, maxLatitudeE6: Int32, minLongitudeE6: Int32, maxLongitudeE6: Int32)? {
        guard let first = points.first else { return nil }
        var minLat = first.latitudeE6, maxLat = first.latitudeE6
        var minLon = first.longitudeE6, maxLon = first.longitudeE6
        for point in points.dropFirst() {
            if point.latitudeE6 < minLat { minLat = point.latitudeE6 }
            if point.latitudeE6 > maxLat { maxLat = point.latitudeE6 }
            if point.longitudeE6 < minLon { minLon = point.longitudeE6 }
            if point.longitudeE6 > maxLon { maxLon = point.longitudeE6 }
        }
        return (minLat, maxLat, minLon, maxLon)
    }
}

/// Decision 1787: WGS-84 geographic bounding box (degrees) for querying road LOD segments.
public struct TaiwanOverlayGeoBounds: Equatable, Hashable, Sendable {
    public var minLatitude: Double
    public var maxLatitude: Double
    public var minLongitude: Double
    public var maxLongitude: Double

    public init(minLatitude: Double, maxLatitude: Double, minLongitude: Double, maxLongitude: Double) {
        self.minLatitude = min(minLatitude, maxLatitude)
        self.maxLatitude = max(minLatitude, maxLatitude)
        self.minLongitude = min(minLongitude, maxLongitude)
        self.maxLongitude = max(minLongitude, maxLongitude)
    }

    public var minLatitudeE6: Int32 { Int32(clamping: Int64((minLatitude * 1e6).rounded(.down))) }
    public var maxLatitudeE6: Int32 { Int32(clamping: Int64((maxLatitude * 1e6).rounded(.up))) }
    public var minLongitudeE6: Int32 { Int32(clamping: Int64((minLongitude * 1e6).rounded(.down))) }
    public var maxLongitudeE6: Int32 { Int32(clamping: Int64((maxLongitude * 1e6).rounded(.up))) }
}

/// A read container.
public enum TaiwanOverlayPack: Equatable, Sendable {
    case heights(TaiwanOverlayHeights)
    case railCorridor([TaiwanOverlayMesh])
    case cityLandmarks([TaiwanOverlayMesh])
    case placeNames([TaiwanOverlayPlace])
    case roadLOD([TaiwanOverlayRoadSegment])

    public var layer: TaiwanOverlayLayer {
        switch self {
        case .heights: .heights
        case .railCorridor: .railCorridor
        case .cityLandmarks: .cityLandmarks
        case .placeNames: .placeNames
        case .roadLOD: .roadLOD
        }
    }
}

// MARK: - Queries

public enum TaiwanOverlayRailCorridor {
    /// The stations the studio has built by hand: their own building wins,
    /// so a pack's station building for one is skipped. A station the
    /// studio finishes later joins this set and replaces the pack's.
    static var studioStationKeys: Set<UInt32> {
        Set(Map3DStudioStation.allCases.map { TaiwanOverlaySpec.stationKey($0.rawValue) })
    }

    /// The meshes to draw: every building that is not a station, and each
    /// station building whose station has no studio building.
    public static func drawable(_ meshes: [TaiwanOverlayMesh], studioStations: Set<UInt32>) -> [TaiwanOverlayMesh] {
        meshes.filter { mesh in
            guard let key = mesh.stationKey else { return true }
            return !studioStations.contains(key)
        }
    }
}

public enum TaiwanOverlayPlaces {
    /// The nearest place within `metres` of a point, if any.
    public static func nearest(_ places: [TaiwanOverlayPlace], latitude: Double, longitude: Double,
                               within metres: Double) -> TaiwanOverlayPlace? {
        let metresPerDegree = 111_320.0
        let squeeze = Foundation.cos(latitude * .pi / 180)
        var best: (place: TaiwanOverlayPlace, distance: Double)?
        for place in places {
            let north = (Double(place.latitudeE6) / 1e6 - latitude) * metresPerDegree
            let east = (Double(place.longitudeE6) / 1e6 - longitude) * metresPerDegree * squeeze
            let distance = (north * north + east * east).squareRoot()
            if distance <= metres, distance < best?.distance ?? .infinity { best = (place, distance) }
        }
        return best?.place
    }
}

// MARK: - Reader

/// A little-endian cursor that never reads past `end`.
private struct TaiwanOverlayCursor {
    let bytes: [UInt8]
    var at: Int
    let end: Int

    var remaining: Int { end - at }

    mutating func take(_ count: Int) throws -> ArraySlice<UInt8> {
        guard count >= 0, count <= remaining else { throw TaiwanOverlayError.truncated(at: end) }
        defer { at += count }
        return bytes[at..<(at + count)]
    }

    mutating func u8() throws -> UInt8 { try take(1).first ?? 0 }

    mutating func unsigned(_ width: Int) throws -> UInt64 {
        var value: UInt64 = 0
        for (shift, byte) in try take(width).enumerated() { value |= UInt64(byte) << (8 * shift) }
        return value
    }

    mutating func u16() throws -> UInt16 { UInt16(truncatingIfNeeded: try unsigned(2)) }
    mutating func u32() throws -> UInt32 { UInt32(truncatingIfNeeded: try unsigned(4)) }
    mutating func i32() throws -> Int32 { Int32(truncatingIfNeeded: try unsigned(4)) }
    mutating func u64() throws -> UInt64 { try unsigned(8) }
}

public enum TaiwanOverlayReader {
    /// The public Ed25519 keys a pack's signature may be made with. Empty
    /// until the owner's key is added, so until then no pack loads.
    public static let trustedKeys: [[UInt8]] = []

    /// Reads a signed container: the detached Ed25519 `signature` over the
    /// whole file must be one of `trustedKeys`' before anything is parsed.
    public static func read(_ bytes: [UInt8], signature: [UInt8], trustedKeys: [[UInt8]] = TaiwanOverlayReader.trustedKeys,
                            expecting layer: TaiwanOverlayLayer? = nil) throws -> TaiwanOverlayPack {
        guard bytes.count <= TaiwanOverlaySpec.maximumBytes else { throw TaiwanOverlayError.tooLarge(bytes.count) }
        guard trustedKeys.contains(where: {
            TaiwanOverlayCrypto.ed25519Verify(signature: signature, message: bytes, publicKey: $0)
        }) else { throw TaiwanOverlayError.badSignature }
        return try read(bytes, expecting: layer)
    }

    /// Reads a container's structure and records (no signature: for file
    /// checks and tests). Decision 1596 (REVIEW-L55 P3-8): internal, so
    /// the app can reach a pack only through the signed
    /// ``read(_:signature:trustedKeys:expecting:)``; tests reach it with
    /// `@testable import`.
    static func read(_ bytes: [UInt8], expecting layer: TaiwanOverlayLayer? = nil) throws -> TaiwanOverlayPack {
        guard bytes.count <= TaiwanOverlaySpec.maximumBytes else { throw TaiwanOverlayError.tooLarge(bytes.count) }
        var header = TaiwanOverlayCursor(bytes: bytes, at: 0, end: bytes.count)
        guard Array(try header.take(4)) == TaiwanOverlaySpec.magic else { throw TaiwanOverlayError.badMagic }
        let version = try header.u16()
        guard version == TaiwanOverlaySpec.version else { throw TaiwanOverlayError.unsupportedVersion(version) }
        let layerByte = try header.u8()
        guard let found = TaiwanOverlayLayer(rawValue: layerByte) else { throw TaiwanOverlayError.unknownLayer(layerByte) }
        if let layer, layer != found { throw TaiwanOverlayError.wrongLayer(found) }
        guard try header.u8() == 0 else { throw TaiwanOverlayError.reservedBits(at: 7) }
        let chunkCount = Int(try header.u32())
        guard chunkCount <= header.remaining / TaiwanOverlaySpec.indexEntryBytes else {
            throw TaiwanOverlayError.truncated(at: bytes.count)
        }

        var chunks: [Range<Int>] = []
        chunks.reserveCapacity(chunkCount)
        var cursor = TaiwanOverlaySpec.headerBytes + chunkCount * TaiwanOverlaySpec.indexEntryBytes
        var previousID: UInt32?
        for chunk in 0..<chunkCount {
            let id = try header.u32()
            let offset = Int(try header.u32())
            let length = Int(try header.u32())
            let compression = try header.u8()
            guard compression == 0 else { throw TaiwanOverlayError.unsupportedCompression(compression) }
            let reservedAt = header.at
            guard try header.take(3).allSatisfy({ $0 == 0 }) else { throw TaiwanOverlayError.reservedBits(at: reservedAt) }
            if let previousID, id <= previousID { throw TaiwanOverlayError.chunkOutOfOrder(chunk: chunk) }
            guard offset == cursor else { throw TaiwanOverlayError.chunkOutOfOrder(chunk: chunk) }
            guard length <= bytes.count - cursor else { throw TaiwanOverlayError.truncated(at: bytes.count) }
            chunks.append(cursor..<(cursor + length))
            cursor += length
            previousID = id
        }

        let declared = cursor + TaiwanOverlaySpec.checksumBytes
        guard bytes.count >= declared else { throw TaiwanOverlayError.truncated(at: bytes.count) }
        guard bytes.count == declared else { throw TaiwanOverlayError.trailingBytes(bytes.count - declared) }
        guard TaiwanOverlayCrypto.sha256(Array(bytes[0..<cursor])) == Array(bytes[cursor...]) else {
            throw TaiwanOverlayError.checksumMismatch
        }

        // Decision 1851: room for every record at once, so the lists never
        // double as they grow. A count past what its chunk can hold is
        // refused below; here it asks for no more than the chunk's bytes.
        var capacity = 0
        for range in chunks where range.count >= 4 {
            var payload = TaiwanOverlayCursor(bytes: bytes, at: range.lowerBound, end: range.upperBound)
            capacity += min(Int(try payload.u32()), payload.remaining / found.minimumRecordBytes)
        }
        var records = RecordReader(layer: found, capacity: capacity)
        for (chunk, range) in chunks.enumerated() {
            var payload = TaiwanOverlayCursor(bytes: bytes, at: range.lowerBound, end: range.upperBound)
            let count = Int(try payload.u32())
            guard count <= payload.remaining / found.minimumRecordBytes else {
                throw TaiwanOverlayError.truncated(at: range.upperBound)
            }
            for record in 0..<count {
                try records.read(&payload, chunk: chunk, record: record)
            }
            guard payload.remaining == 0 else { throw TaiwanOverlayError.trailingBytes(payload.remaining) }
        }
        return records.pack
    }

    /// Collects one layer's records and checks what spans records.
    private struct RecordReader {
        let layer: TaiwanOverlayLayer
        var keys: [UInt64] = []
        var storeys: [UInt8] = []
        var meshes: [TaiwanOverlayMesh] = []
        var places: [TaiwanOverlayPlace] = []
        var roadSegments: [TaiwanOverlayRoadSegment] = []
        var recordIDs: Set<UInt32> = []
        var stations: Set<UInt32> = []

        init(layer: TaiwanOverlayLayer, capacity: Int) {
            self.layer = layer
            switch layer {
            case .heights:
                keys.reserveCapacity(capacity)
                storeys.reserveCapacity(capacity)
            case .placeNames:
                places.reserveCapacity(capacity)
            case .railCorridor, .cityLandmarks:
                meshes.reserveCapacity(capacity)
                recordIDs.reserveCapacity(capacity)
            case .roadLOD:
                roadSegments.reserveCapacity(capacity)
                recordIDs.reserveCapacity(capacity)
            }
        }

        var pack: TaiwanOverlayPack {
            switch layer {
            case .heights: .heights(TaiwanOverlayHeights(keys: keys, storeys: storeys))
            case .railCorridor: .railCorridor(meshes)
            case .cityLandmarks: .cityLandmarks(meshes)
            case .placeNames: .placeNames(places)
            case .roadLOD: .roadLOD(roadSegments)
            }
        }

        mutating func read(_ c: inout TaiwanOverlayCursor, chunk: Int, record: Int) throws {
            func bad(_ reason: TaiwanOverlayError.Reason) -> TaiwanOverlayError {
                .badRecord(chunk: chunk, record: record, reason)
            }
            switch layer {
            case .heights:
                let key = try c.u64()
                let value = try c.u8()
                guard (1...TaiwanOverlaySpec.maximumStoreys).contains(value) else { throw bad(.storeys) }
                if let last = keys.last, key <= last { throw bad(.keyOrder) }
                keys.append(key)
                storeys.append(value)
            case .placeNames:
                let latitude = try c.i32(), longitude = try c.i32()
                guard Self.validCoordinate(latitude, longitude) else { throw bad(.coordinate) }
                guard let kind = TaiwanOverlayPlace.Kind(rawValue: try c.u8()) else { throw bad(.placeKind) }
                let length = Int(try c.u8())
                guard (1...TaiwanOverlaySpec.maximumNameBytes).contains(length) else { throw bad(.name) }
                let raw = Array(try c.take(length))
                let name = String(decoding: raw, as: UTF8.self)
                guard Array(name.utf8) == raw, !name.unicodeScalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F })
                else { throw bad(.name) }
                places.append(TaiwanOverlayPlace(kind: kind, latitudeE6: latitude, longitudeE6: longitude, name: name))
            case .railCorridor, .cityLandmarks:
                let id = try c.u32()
                let latitude = try c.i32(), longitude = try c.i32()
                guard Self.validCoordinate(latitude, longitude) else { throw bad(.coordinate) }
                let flags = try c.u8()
                let isStation = flags & 1 != 0
                guard flags & ~0b11 == 0, !(isStation && layer == .cityLandmarks) else { throw bad(.flags) }
                let stationKey = isStation ? try c.u32() : nil
                let paletteCount = Int(try c.u8())
                guard (1...TaiwanOverlaySpec.maximumMaterials).contains(paletteCount) else { throw bad(.paletteSize) }
                var palette: [UInt32] = []
                for _ in 0..<paletteCount {
                    let colour = try c.u32()
                    guard TaiwanOverlaySpec.allowedColours.contains(colour) else { throw bad(.colourNotAllowed(colour)) }
                    palette.append(colour)
                }
                let glassMask = try c.u8()
                let hasGlass = flags & 0b10 != 0
                guard Int(glassMask) >> paletteCount == 0, (glassMask != 0) == hasGlass else { throw bad(.glassMask) }
                let near = Array(try c.take(Int(try c.u32())))
                let nearShape = try Self.shape(near, paletteCount: paletteCount, bad: bad)
                let farLength = Int(try c.u32())
                var far: [UInt8]?
                if farLength > 0 {
                    let bytes = Array(try c.take(farLength))
                    let farShape = try Self.shape(bytes, paletteCount: paletteCount, bad: bad)
                    guard farShape.triangles <= nearShape.triangles else { throw bad(.farNotSimpler) }
                    guard farShape.minimum.x >= nearShape.minimum.x, farShape.minimum.y >= nearShape.minimum.y,
                          farShape.maximum.x <= nearShape.maximum.x, farShape.maximum.y <= nearShape.maximum.y
                    else { throw bad(.farWiderThanNear) }
                    far = bytes
                } else if layer == .cityLandmarks {
                    throw bad(.missingFar)
                }
                guard recordIDs.insert(id).inserted else { throw bad(.duplicateRecordID) }
                if let stationKey { guard stations.insert(stationKey).inserted else { throw bad(.duplicateStation) } }
                let glass = Set((0..<paletteCount).filter { glassMask >> $0 & 1 != 0 })
                meshes.append(TaiwanOverlayMesh(recordID: id, latitudeE6: latitude, longitudeE6: longitude,
                                                stationKey: stationKey, palette: palette, glass: glass, near: near, far: far))
            case .roadLOD:
                let id = try c.u32()
                let tierByte = try c.u8()
                guard let lodTier = TaiwanOverlayRoadLODTier(rawValue: tierByte) else { throw bad(.roadLODTier) }
                let classByte = try c.u8()
                guard let roadClass = TaiwanOverlayRoadClass(rawValue: classByte) else { throw bad(.roadClass) }
                let flags = try c.u8()
                guard flags & ~TaiwanOverlayRoadSegment.allowedFlagsMask == 0 else { throw bad(.flags) }
                let vertexCount = Int(try c.u16())
                guard (TaiwanOverlaySpec.minimumRoadVertices...TaiwanOverlaySpec.maximumRoadVertices).contains(vertexCount) else {
                    throw bad(.vertexCount)
                }
                guard vertexCount <= c.remaining / 8 else { throw TaiwanOverlayError.truncated(at: c.end) }
                var points: [TaiwanOverlayRoadPoint] = []
                points.reserveCapacity(vertexCount)
                for _ in 0..<vertexCount {
                    let latitude = try c.i32(), longitude = try c.i32()
                    guard Self.validTaiwanCoordinate(latitude, longitude) else { throw bad(.coordinate) }
                    points.append(TaiwanOverlayRoadPoint(latitudeE6: latitude, longitudeE6: longitude))
                }
                guard recordIDs.insert(id).inserted else { throw bad(.duplicateRecordID) }
                roadSegments.append(TaiwanOverlayRoadSegment(
                    recordID: id, lodTier: lodTier, roadClass: roadClass,
                    isElevated: flags & TaiwanOverlayRoadSegment.elevatedFlag != 0, points: points
                ))
            }
        }

        static func validCoordinate(_ latitude: Int32, _ longitude: Int32) -> Bool {
            (-90_000_000...90_000_000).contains(latitude) && (-180_000_000...180_000_000).contains(longitude)
        }

        static func validTaiwanCoordinate(_ latitude: Int32, _ longitude: Int32) -> Bool {
            TaiwanOverlaySpec.taiwanLatitudeE6Range.contains(latitude)
                && TaiwanOverlaySpec.taiwanLongitudeE6Range.contains(longitude)
        }

        struct Shape {
            var triangles: Int
            var minimum: (x: Int16, y: Int16)
            var maximum: (x: Int16, y: Int16)
        }

        /// Checks a mesh in the landmark encoding whole: every index in
        /// range and not a byte over.
        static func shape(_ bytes: [UInt8], paletteCount: Int,
                          bad: (TaiwanOverlayError.Reason) -> TaiwanOverlayError) throws -> Shape {
            var c = TaiwanOverlayCursor(bytes: bytes, at: 0, end: bytes.count)
            do {
                let vertexCount = Int(try c.u16())
                guard vertexCount >= 3 else { throw bad(.emptyMesh) }
                var shape = Shape(triangles: 0, minimum: (.max, .max), maximum: (.min, .min))
                for _ in 0..<vertexCount {
                    let x = Int16(bitPattern: try c.u16()), y = Int16(bitPattern: try c.u16())
                    _ = try c.u16()
                    shape.minimum = (min(shape.minimum.x, x), min(shape.minimum.y, y))
                    shape.maximum = (max(shape.maximum.x, x), max(shape.maximum.y, y))
                }
                shape.triangles = Int(try c.u16())
                guard shape.triangles >= 1 else { throw bad(.emptyMesh) }
                for _ in 0..<shape.triangles {
                    for _ in 0..<3 { guard Int(try c.u16()) < vertexCount else { throw bad(.vertexIndex) } }
                    guard Int(try c.u8()) < paletteCount else { throw bad(.paletteIndex) }
                }
                guard c.remaining == 0 else { throw bad(.meshLength) }
                return shape
            } catch TaiwanOverlayError.truncated(at: _) {
                throw bad(.meshLength)
            }
        }
    }
}

private extension TaiwanOverlayLayer {
    /// The fewest bytes one record takes: bounds a declared record count
    /// before anything is reserved.
    var minimumRecordBytes: Int {
        switch self {
        case .heights: 9
        case .placeNames: 11
        // id, position, flags, one colour, glass mask, two lengths, and
        // the smallest mesh (3 vertices, 1 triangle).
        case .railCorridor, .cityLandmarks: 4 + 8 + 1 + 1 + 4 + 1 + 4 + 4 + (2 + 18 + 2 + 7)
        // id (4), lodTier (1), roadClass (1), flags (1), vertexCount (2),
        // and at least 2 vertices (2 * 8).
        case .roadLOD: 4 + 1 + 1 + 1 + 2 + TaiwanOverlaySpec.minimumRoadVertices * 8
        }
    }
}

// MARK: - Writer

/// Writes containers: what the pack builder does, and what the tests use
/// to make their made-up packs.
public enum TaiwanOverlayWriter {
    /// A mesh in the landmark encoding: vertices in centimetres (x, y, z)
    /// and triangles (three vertex indices and a palette index).
    public static func mesh(vertices: [(x: Int16, y: Int16, z: UInt16)],
                            triangles: [(a: UInt16, b: UInt16, c: UInt16, paint: UInt8)]) -> [UInt8] {
        var out: [UInt8] = []
        put(&out, UInt16(clamping: vertices.count))
        for v in vertices {
            put(&out, UInt16(bitPattern: v.x))
            put(&out, UInt16(bitPattern: v.y))
            put(&out, v.z)
        }
        put(&out, UInt16(clamping: triangles.count))
        for t in triangles {
            put(&out, t.a)
            put(&out, t.b)
            put(&out, t.c)
            out.append(t.paint)
        }
        return out
    }

    public static func heightsChunk(_ entries: [(key: UInt64, storeys: UInt8)]) -> [UInt8] {
        var out: [UInt8] = []
        put(&out, UInt32(clamping: entries.count))
        for entry in entries {
            put(&out, entry.key)
            out.append(entry.storeys)
        }
        return out
    }

    public static func meshChunk(_ meshes: [TaiwanOverlayMesh]) -> [UInt8] {
        var out: [UInt8] = []
        put(&out, UInt32(clamping: meshes.count))
        for mesh in meshes {
            put(&out, mesh.recordID)
            put(&out, UInt32(bitPattern: mesh.latitudeE6))
            put(&out, UInt32(bitPattern: mesh.longitudeE6))
            out.append((mesh.stationKey == nil ? 0 : 1) | (mesh.glass.isEmpty ? 0 : 2))
            if let key = mesh.stationKey { put(&out, key) }
            out.append(UInt8(clamping: mesh.palette.count))
            for colour in mesh.palette { put(&out, colour) }
            out.append(mesh.glass.reduce(UInt8(0)) { mask, index in (0..<8).contains(index) ? mask | UInt8(1) << UInt8(index) : mask })
            put(&out, UInt32(clamping: mesh.near.count))
            out += mesh.near
            put(&out, UInt32(clamping: mesh.far?.count ?? 0))
            out += mesh.far ?? []
        }
        return out
    }

    public static func placesChunk(_ places: [TaiwanOverlayPlace]) -> [UInt8] {
        var out: [UInt8] = []
        put(&out, UInt32(clamping: places.count))
        for place in places {
            put(&out, UInt32(bitPattern: place.latitudeE6))
            put(&out, UInt32(bitPattern: place.longitudeE6))
            out.append(place.kind.rawValue)
            let name = Array(place.name.utf8)
            out.append(UInt8(clamping: name.count))
            out += name
        }
        return out
    }

    /// Decision 1787: encodes one L5 `roadLOD` chunk payload (little-endian).
    public static func roadLODChunk(_ segments: [TaiwanOverlayRoadSegment]) -> [UInt8] {
        var out: [UInt8] = []
        put(&out, UInt32(clamping: segments.count))
        for segment in segments {
            put(&out, segment.recordID)
            out.append(segment.lodTier.rawValue)
            out.append(segment.roadClass.rawValue)
            out.append(segment.isElevated ? TaiwanOverlayRoadSegment.elevatedFlag : 0)
            put(&out, UInt16(clamping: segment.points.count))
            for point in segment.points {
                put(&out, UInt32(bitPattern: point.latitudeE6))
                put(&out, UInt32(bitPattern: point.longitudeE6))
            }
        }
        return out
    }

    /// A whole container: header, index, `chunks` in order, checksum.
    public static func container(layer: TaiwanOverlayLayer, chunks: [(id: UInt32, payload: [UInt8])],
                                 version: UInt16 = TaiwanOverlaySpec.version) -> [UInt8] {
        var out = TaiwanOverlaySpec.magic
        put(&out, version)
        out.append(layer.rawValue)
        out.append(0)
        put(&out, UInt32(clamping: chunks.count))
        var offset = TaiwanOverlaySpec.headerBytes + chunks.count * TaiwanOverlaySpec.indexEntryBytes
        for chunk in chunks {
            put(&out, chunk.id)
            put(&out, UInt32(clamping: offset))
            put(&out, UInt32(clamping: chunk.payload.count))
            out += [0, 0, 0, 0]
            offset += chunk.payload.count
        }
        for chunk in chunks { out += chunk.payload }
        return out + TaiwanOverlayCrypto.sha256(out)
    }

    private static func put<T: FixedWidthInteger & UnsignedInteger>(_ out: inout [UInt8], _ value: T) {
        for shift in 0..<(T.bitWidth / 8) { out.append(UInt8(truncatingIfNeeded: value >> (8 * shift))) }
    }
}
