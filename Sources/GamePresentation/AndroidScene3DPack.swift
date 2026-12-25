import Foundation
import GameCore

/// Decision 1184 (Android Spike 3): packs the game's real `Map3D` Taipei
/// landmarks (`Map3DTaipeiLandmark`) and studio train car models
/// (`Map3DTaoyuanAirport`, `Map3DEMU3000`) into a compact binary asset
/// (`Android/app/src/main/assets/scene3d/taipei_pack.m3da`) for Google
/// Filament. That lets Android Spike 3 render the real iOS 3D landmarks and
/// studio trains without pulling `GamePresentation`'s 471 `Foundation` files
/// (and 44 MB of ICU) into `libGameCoreC.so`.
///
/// Binary layout (`M3DA` v2, little-endian):
/// - Header (16 B): magic `"M3DA"`, version `UInt32(2)`, meshCount `UInt32`, flags `UInt32(0)`
/// - Per mesh:
///   - `nameLength: UInt32`, UTF-8 name bytes padded to 4-byte boundary
///   - `boundsMin: Float × 3`, `boundsMax: Float × 3` (24 B)
///   - `vertexCount: UInt32`, `indexCount: UInt32`
///   - `vertices`: `vertexCount × 36 B` (`Float x, y, z; Int16 tx, ty, tz, tw; UInt32 rgba; Float u, v; UInt32 meta`)
///   - `indices`: `indexCount × 4 B` (`UInt32`)
public enum AndroidScene3DPack {
    public static let magic: [UInt8] = [0x4D, 0x33, 0x44, 0x41] // "M3DA"
    public static let version: UInt32 = 2
    public static let vertexStrideBytes = 36

    public struct Entry: Sendable {
        public let name: String
        public let vertices: [Map3DVertex]
        public let indices: [UInt32]
        public let seeds: [UInt8]
        public let defaultSurface: UInt8

        public init(
            name: String,
            vertices: [Map3DVertex],
            indices: [UInt32],
            seeds: [UInt8] = [],
            defaultSurface: UInt8 = 0
        ) {
            self.name = name
            self.vertices = vertices
            self.indices = indices
            self.seeds = seeds
            self.defaultSurface = defaultSurface
        }
    }

    public struct Summary: Equatable, Sendable {
        public let name: String
        public let vertexCount: Int
        public let indexCount: Int
        public let minX: Float, minY: Float, minZ: Float
        public let maxX: Float, maxY: Float, maxZ: Float
    }

    /// Encodes a unit normal into Filament's `TANGENTS` `SHORT4` normalized
    /// quaternion (identical formula to `GameCoreC`'s `encodeTangentQuaternion`).
    static func tangentQuaternion(nx: Float, ny: Float, nz: Float) -> (Int16, Int16, Int16, Int16) {
        let len = (nx * nx + ny * ny + nz * nz).squareRoot()
        let ux: Float, uy: Float, uz: Float
        if len > 1e-6 {
            ux = nx / len; uy = ny / len; uz = nz / len
        } else {
            ux = 0; uy = 1; uz = 0
        }
        let qx: Float, qy: Float, qz: Float, qw: Float
        if uz > -0.9999 {
            let s = 1.0 / (2.0 * (1.0 + uz)).squareRoot()
            qx = -uy * s; qy = ux * s; qz = 0; qw = (1.0 + uz) * s
        } else {
            qx = 1; qy = 0; qz = 0; qw = 0
        }
        func q16(_ v: Float) -> Int16 {
            let scaled = (v * 32767.0).rounded()
            if scaled >= 32767.0 { return 32767 }
            if scaled <= -32767.0 { return -32767 }
            return Int16(scaled)
        }
        return (q16(qx), q16(qy), q16(qz), q16(qw))
    }

    /// Maps `Map3DVertex.layer` values to `RGVertexSurface` raw IDs expected by
    /// `Android/materials/map3d_vertex.mat` (`SURF_*`). Kept numeric so
    /// `GamePresentation` has no dependency edge to `GameCoreC`.
    /// Decision 1702: lit passenger glass (15) is kept apart from a cab's or a
    /// dark window's glass (12), and road paint and ice have their own codes.
    static func surfaceCode(for layer: Float, defaultSurface: UInt8) -> UInt8 {
        switch Int(layer.rounded()) {
        case -21: 16  // roadMarking -> SURF_ROAD_MARKING
        case -20: 3   // nightLit -> SURF_NIGHT_LIT
        case -17: 15  // transparentGlassLit -> SURF_TRAIN_GLASS_LIT
        case -16: 12  // transparentGlass -> SURF_TRAIN_GLASS
        case -15: 15  // trainGlassLit -> SURF_TRAIN_GLASS_LIT
        case -14: 13  // trainSteel -> SURF_TRAIN_BODY
        case -13: 12  // trainGlass -> SURF_TRAIN_GLASS
        case -12: 5   // floodlit -> SURF_FLOODLIT
        case -11: 2   // road -> SURF_ROAD
        case -10: 9   // towerGlass -> SURF_TOWER_GLASS
        case -9:  7   // floorLines -> SURF_FLOOR_LINES
        case -8:  8   // roofTiles -> SURF_ROOF_TILES
        case -5:  6   // curtainGlass -> SURF_CURTAIN_GLASS
        case -4:  17  // ice -> SURF_ICE
        case -3:  1   // water -> SURF_WATER
        case -2:  4   // glowing -> SURF_GLOWING
        case -1:  defaultSurface
        default:  defaultSurface
        }
    }

    /// Decision 1702: the triangles of `model` (a triangle list) that iOS
    /// lights at night as passenger windows, the panes
    /// ``Map3DTrainLights/windowModel(of:)`` copies a little proud of their
    /// glass, in the same order; a cab's windscreen is not among them. The
    /// pack marks them lit glass (`SURF_TRAIN_GLASS_LIT`), the rest of the
    /// glass stays dark (`SURF_TRAIN_GLASS`).
    static func litPaneTriangles(of model: Map3DModelPack.Model) -> Set<Int> {
        guard let windows = Map3DTrainLights.windowModel(of: model) else { return [] }
        let source = model.vertices, panes = windows.vertices
        let proud = Map3DTrainLights.paneProud
        func matches(_ pane: Map3DVertex, _ v: Map3DVertex) -> Bool {
            abs(pane.x - (v.x + v.nx * proud)) <= 1e-4
                && abs(pane.y - (v.y + v.ny * proud)) <= 1e-4
                && abs(pane.z - (v.z + v.nz * proud)) <= 1e-4
        }
        var lit = Set<Int>()
        var triangle = 0
        let triangles = source.count / 3
        for paneStart in stride(from: 0, to: panes.count - 2, by: 3) {
            while triangle < triangles {
                let start = triangle * 3
                triangle += 1
                if (0..<3).allSatisfy({ matches(panes[paneStart + $0], source[start + $0]) }) {
                    lit.insert(triangle - 1)
                    break
                }
            }
        }
        return lit
    }

    /// Converts a train car model (`x` forward, `y` left, `z` up) into
    /// Filament scene axes (`x` forward, `y` up, `z` right) with sequential
    /// triangle indices.
    /// Decision 1716: shared with the regional packs
    /// (``AndroidScene3DRegionalPacks``).
    static func trainEntry(named name: String, model: Map3DModelPack.Model) -> Entry {
        let lit = litPaneTriangles(of: model)
        var verts: [Map3DVertex] = []
        verts.reserveCapacity(model.vertices.count)
        for (index, v) in model.vertices.enumerated() {
            let layer = v.layer == Map3DVertex.trainGlass && lit.contains(index / 3) ? Map3DVertex.trainGlassLit : v.layer
            verts.append(Map3DVertex(
                Map3DPoint(v.x, v.z, -v.y),
                normal: Map3DPoint(v.nx, v.nz, -v.ny),
                color: v.color, u: v.u, v: v.v, layer: layer
            ))
        }
        let inds = (0..<UInt32(verts.count)).map { $0 }
        return Entry(name: name, vertices: verts, indices: inds, defaultSurface: 13)
    }

    /// Builds the Taipei landmarks + studio train models pack positioned in
    /// `world`'s 3D scene coordinates (origin at Station 0, Taipei Main Station).
    public static func encodeTaipeiPack(for world: GameWorld) -> Data {
        taipeiEntries(for: world).map(encode) ?? Data()
    }

    /// A landmark the bundled Taipei pack carries: one of
    /// ``Map3DTaipeiLandmark``'s, near or far model, or a registered one.
    enum BundledLandmark {
        case older(Map3DTaipeiLandmark, full: Bool)
        case registered(Map3DLandmarkRegistration)
    }

    /// All central & eastern Taipei landmarks from Map3DTaipeiLandmark; the
    /// North Gate, third, and the East, the South and the Small South Gate,
    /// tenth to twelfth, are registered ones (decisions 1953, 2010, 2026 and
    /// 2033). Decision 1983:
    /// the northern Taiwan pack (``AndroidScene3DRegionPack/taipeiNorth``)
    /// leaves out what is listed here.
    static let bundledTaipeiLandmarks: [BundledLandmark] = [
        .older(.taipeiMainStation, full: true),
        .older(.shinKongLifeTower, full: true),
        .registered(Map3DTaipeiNorthGate.registration),
        .older(.presidentialOffice, full: false),
        .older(.ximenRedHouse, full: false),
        .older(.chiangKaiShekMemorialHall, full: false),
        .older(.libertySquareGate, full: false),
        .older(.nationalTheater, full: false),
        .older(.nationalConcertHall, full: false),
        .registered(Map3DTaipeiEastGate.registration),
        .registered(Map3DTaipeiSouthGate.registration),
        .registered(Map3DTaipeiSmallSouthGate.registration),
        .older(.taipei101, full: true),
        .older(.sunYatSenMemorialHall, full: false),
    ]

    /// Decision 1716: the Taipei pack's meshes, in its order, before they
    /// are encoded; `nil` when `world` has no real-world frame.
    static func taipeiEntries(for world: GameWorld) -> [Entry]? {
        guard let frame = RealWorldFrame(world: world) else { return nil }
        let originX = Double(world.stations.first?.point.x ?? world.bounds.width / 2)
        let originY = Double(world.stations.first?.point.y ?? world.bounds.height / 2)
        let upm = Double(WorldCoordinate.unitsPerMetre)

        let stood = bundledTaipeiLandmarks.map {
            entry -> (latitude: Double, longitude: Double, rotation: Float, sink: Float, model: LandmarkMesh) in
            switch entry {
            case .older(let landmark, let full):
                (landmark.latitude, landmark.longitude, landmark.rotation, 0, landmark.model(full: full))
            case .registered(let landmark):
                (landmark.latitude, landmark.longitude, 0, landmark.sink, landmark.model(full: true))
            }
        }

        var combinedVerts: [Map3DVertex] = []
        var combinedIndices: [UInt32] = []
        var combinedSeeds: [UInt8] = []
        for (idx, landmark) in stood.enumerated() {
            let place = frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude)
            let sx = Float((place.x - originX) / upm)
            let sz = Float((place.y - originY) / upm)
            let px = Int64(place.x.rounded()), py = Int64(place.y.rounded())
            let groundY: Float
            if px >= 0, py >= 0, let raw = world.ground.height(at: PlanPoint(x: px, y: py)) {
                groundY = Float(Double(raw) / upm)
            } else {
                groundY = 6.0
            }
            let placed = landmark.model.placed(origin: Map3DPoint(sx, 0, sz), ground: groundY - landmark.sink, rotation: landmark.rotation)
            let base = UInt32(combinedVerts.count)
            combinedVerts.append(contentsOf: placed.vertices)
            combinedIndices.append(contentsOf: placed.indices.map { $0 + base })
            let seed = UInt8((idx * 17) & 0xFF)
            combinedSeeds.append(contentsOf: repeatElement(seed, count: placed.vertices.count))
        }

        var entries: [Entry] = [
            Entry(name: "taipei_landmarks", vertices: combinedVerts, indices: combinedIndices, seeds: combinedSeeds),
        ]

        // Real studio Taoyuan Airport MRT 1000 & 2000 + TRA EMU3000 far models
        // (~500-1,200 triangles per car — crisp silhouette, fast instancing).
        if let m = Map3DTaoyuanAirport.model(.cab2000, far: true) {
            entries.append(trainEntry(named: "tymetro_2000_cab", model: m))
        }
        if let m = Map3DTaoyuanAirport.model(.middle2000, far: true) {
            entries.append(trainEntry(named: "tymetro_2000_mid", model: m))
        }
        if let m = Map3DTaoyuanAirport.model(.cab1000, far: true) {
            entries.append(trainEntry(named: "tymetro_1000_cab", model: m))
        }
        if let m = Map3DTaoyuanAirport.model(.middle1000, far: true) {
            entries.append(trainEntry(named: "tymetro_1000_mid", model: m))
        }
        entries.append(trainEntry(named: "emu3000_cab", model: Map3DEMU3000.model(.ed, far: true)))
        entries.append(trainEntry(named: "emu3000_mid", model: Map3DEMU3000.model(.em, far: true)))

        return entries
    }

    public static func encode(_ entries: [Entry]) -> Data {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(512 * 1024)

        func putU32(_ v: UInt32) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { bytes.append(contentsOf: $0) }
        }
        func putI16(_ v: Int16) {
            var le = v.littleEndian
            withUnsafeBytes(of: &le) { bytes.append(contentsOf: $0) }
        }
        func putF32(_ v: Float) {
            putU32(v.bitPattern)
        }

        bytes.append(contentsOf: magic)
        putU32(version)
        putU32(UInt32(entries.count))
        putU32(0)

        for entry in entries {
            let nameBytes = Array(entry.name.utf8)
            putU32(UInt32(nameBytes.count))
            bytes.append(contentsOf: nameBytes)
            let pad = (4 - (nameBytes.count % 4)) % 4
            if pad > 0 { bytes.append(contentsOf: repeatElement(UInt8(0), count: pad)) }

            var minX: Float = .infinity, minY: Float = .infinity, minZ: Float = .infinity
            var maxX: Float = -.infinity, maxY: Float = -.infinity, maxZ: Float = -.infinity
            for v in entry.vertices {
                if v.x < minX { minX = v.x }; if v.y < minY { minY = v.y }; if v.z < minZ { minZ = v.z }
                if v.x > maxX { maxX = v.x }; if v.y > maxY { maxY = v.y }; if v.z > maxZ { maxZ = v.z }
            }
            if entry.vertices.isEmpty {
                minX = 0; minY = 0; minZ = 0; maxX = 0; maxY = 0; maxZ = 0
            }
            putF32(minX); putF32(minY); putF32(minZ)
            putF32(maxX); putF32(maxY); putF32(maxZ)

            putU32(UInt32(entry.vertices.count))
            putU32(UInt32(entry.indices.count))

            for (vIdx, v) in entry.vertices.enumerated() {
                putF32(v.x); putF32(v.y); putF32(v.z)
                let (tx, ty, tz, tw) = tangentQuaternion(nx: v.nx, ny: v.ny, nz: v.nz)
                putI16(tx); putI16(ty); putI16(tz); putI16(tw)
                putU32(v.color)
                putF32(v.u); putF32(v.v)
                let surf = surfaceCode(for: v.layer, defaultSurface: entry.defaultSurface)
                let seed = vIdx < entry.seeds.count ? entry.seeds[vIdx] : 0
                putU32(UInt32(surf) | (UInt32(seed) << 8))
            }
            for idx in entry.indices {
                putU32(idx)
            }
        }
        return Data(bytes)
    }

    /// Parses and validates an encoded `M3DA` binary pack, returning per-mesh summaries.
    public static func inspect(_ data: Data) -> [Summary]? {
        let bytes = [UInt8](data)
        var at = 0
        func readU32() -> UInt32? {
            guard at + 4 <= bytes.count else { return nil }
            let v = UInt32(bytes[at]) | (UInt32(bytes[at + 1]) << 8) | (UInt32(bytes[at + 2]) << 16) | (UInt32(bytes[at + 3]) << 24)
            at += 4
            return v
        }
        func readF32() -> Float? {
            readU32().map { Float(bitPattern: $0) }
        }
        guard bytes.count >= 16, Array(bytes[0..<4]) == magic else { return nil }
        at = 4
        guard readU32() == version, let meshCount = readU32(), readU32() != nil else { return nil }
        var out: [Summary] = []
        for _ in 0..<meshCount {
            guard let nameLen = readU32(), at + Int(nameLen) <= bytes.count else { return nil }
            let name = String(decoding: bytes[at..<(at + Int(nameLen))], as: UTF8.self)
            at += Int(nameLen)
            let pad = (4 - (Int(nameLen) % 4)) % 4
            guard at + pad <= bytes.count else { return nil }
            at += pad

            guard let minX = readF32(), let minY = readF32(), let minZ = readF32(),
                  let maxX = readF32(), let maxY = readF32(), let maxZ = readF32(),
                  let vCount = readU32(), let iCount = readU32() else { return nil }
            let vertBytes = Int(vCount) * vertexStrideBytes
            let idxBytes = Int(iCount) * 4
            guard at + vertBytes + idxBytes <= bytes.count else { return nil }
            at += vertBytes
            for _ in 0..<iCount {
                guard let idx = readU32(), idx < vCount else { return nil }
            }
            out.append(Summary(
                name: name, vertexCount: Int(vCount), indexCount: Int(iCount),
                minX: minX, minY: minY, minZ: minZ, maxX: maxX, maxY: maxY, maxZ: maxZ
            ))
        }
        guard at == bytes.count else { return nil }
        return out
    }
}
