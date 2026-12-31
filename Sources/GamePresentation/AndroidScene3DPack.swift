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
///
/// Decision 2481: vertices whose 36 bytes are the same are in it once
/// (``PackedMesh``); its triangles are as many as before and in the same order.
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

    /// Decision 2481: `model` (its glass marked) with the soft shade iOS bakes
    /// into its cars (``Map3DTrainOcclusion``), all but its lamps and what has
    /// its glass's colour. iOS takes those from the car before it is shaded
    /// (``Map3DTrainLights/split(_:recipes:)``, ``Map3DTrainBoardAnchors``);
    /// Android has this one mesh, and finds a lamp and a windscreen in it by
    /// their very colours (`TrainBoardAnchors.kt`), so no shaded paint may
    /// turn into one of them either.
    static func shaded(_ model: Map3DModelPack.Model) -> Map3DModelPack.Model {
        guard Map3DTrainOcclusion.isTrain(model.name), !model.vertices.isEmpty else { return model }
        let glass = Set(model.vertices.lazy.filter {
            $0.layer == Map3DVertex.trainGlass || $0.layer == Map3DVertex.trainGlassLit
        }.map(\.color))
        let ownLamps = Map3DTrainLights.marksOwnLamps(model.name)
        func isKept(_ colour: UInt32) -> Bool {
            glass.contains(colour) || (!ownLamps && Map3DTrainLights.lensColours.contains(colour))
        }
        let shade = Map3DTrainOcclusion.shades(of: model)
        var vertices = model.vertices
        for index in vertices.indices where shade[index] > 0 && !vertices[index].glows && !isKept(vertices[index].color) {
            let colour = Map3DColor.shaded(vertices[index].color, 1 - Map3DTrainOcclusion.strength * shade[index])
            if !isKept(colour) { vertices[index].color = colour }
        }
        return Map3DModelPack.Model(name: model.name, vertices: vertices, minimum: model.minimum, maximum: model.maximum)
    }

    /// Converts a train car model (`x` forward, `y` left, `z` up) into
    /// Filament scene axes (`x` forward, `y` up, `z` right) with sequential
    /// triangle indices.
    /// Decision 1716: shared with the regional packs
    /// (``AndroidScene3DRegionalPacks``).
    /// Decision 2481: its glass marked and its shade baked in, in iOS's order
    /// (``Map3DModelPack``); the lit panes from the model as it came, as iOS's.
    static func trainEntry(named name: String, model: Map3DModelPack.Model) -> Entry {
        let lit = litPaneTriangles(of: model)
        let drawn = shaded(Map3DTrainMaterial.marked(model))
        var verts: [Map3DVertex] = []
        verts.reserveCapacity(drawn.vertices.count)
        for (index, v) in drawn.vertices.enumerated() {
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
        taipeiEntries(for: world).map { encode($0) } ?? Data()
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

    /// Decision 2481: a vertex as it is in the pack: its 36 bytes, in their
    /// order, as nine little-endian words.
    struct PackedVertex: Equatable, Sendable {
        let x, y, z, tangentXY, tangentZW, color, u, v, meta: UInt32

        init(_ vertex: Map3DVertex, seed: UInt8, defaultSurface: UInt8) {
            func pair(_ low: Int16, _ high: Int16) -> UInt32 {
                (UInt32(UInt16(bitPattern: low)) | UInt32(UInt16(bitPattern: high)) << 16).littleEndian
            }
            let tangent = tangentQuaternion(nx: vertex.nx, ny: vertex.ny, nz: vertex.nz)
            x = vertex.x.bitPattern.littleEndian
            y = vertex.y.bitPattern.littleEndian
            z = vertex.z.bitPattern.littleEndian
            tangentXY = pair(tangent.0, tangent.1)
            tangentZW = pair(tangent.2, tangent.3)
            color = vertex.color.littleEndian
            u = vertex.u.bitPattern.littleEndian
            v = vertex.v.bitPattern.littleEndian
            meta = (UInt32(surfaceCode(for: vertex.layer, defaultSurface: defaultSurface)) | UInt32(seed) << 8).littleEndian
        }

        /// A number out of all its bits, not negative.
        fileprivate var bitHash: Int {
            var hash: UInt64 = 0x9e37_79b9_7f4a_7c15
            func mix(_ low: UInt32, _ high: UInt32) {
                hash = (hash ^ (UInt64(low) | UInt64(high) << 32)) &* 0xff51_afd7_ed55_8ccd
                hash ^= hash >> 32
            }
            mix(x, y); mix(z, tangentXY); mix(tangentZW, color); mix(u, v); mix(meta, 0)
            return Int(truncatingIfNeeded: hash >> 1)
        }
    }

    /// Decision 2481: a mesh as it is in the pack, vertices whose 36 bytes
    /// are the same kept once, as iOS's ``Map3DPackedMesh`` does (decision
    /// 2267). The last step: what reads a mesh three vertices a face
    /// (``litPaneTriangles(of:)``) has done so by then. The bytes are
    /// compared, so two paints, two normals of a crease, two texture places,
    /// two surfaces or two landmarks' seeds stay two vertices.
    struct PackedMesh: Sendable {
        let name: String
        let low: (x: Float, y: Float, z: Float)
        let high: (x: Float, y: Float, z: Float)
        /// Each once, in the order the mesh first has them.
        let vertices: [PackedVertex]
        /// Three to a triangle, in the mesh's order.
        let indices: [UInt32]

        /// `welding: false` keeps every vertex, as before decision 2481.
        init(_ entry: Entry, welding: Bool = true) {
            name = entry.name
            var low: (x: Float, y: Float, z: Float) = (.infinity, .infinity, .infinity)
            var high: (x: Float, y: Float, z: Float) = (-.infinity, -.infinity, -.infinity)
            var kept: [PackedVertex] = [], places: [UInt32] = []
            kept.reserveCapacity(entry.vertices.count)
            places.reserveCapacity(entry.vertices.count)
            // Open addressing, at most half full: places in `kept`.
            var size = 4
            while size < entry.vertices.count * 2 { size *= 2 }
            let mask = size - 1, empty = UInt32.max
            var table = [UInt32](repeating: empty, count: welding ? size : 0)
            for (index, v) in entry.vertices.enumerated() {
                if v.x < low.x { low.x = v.x }; if v.y < low.y { low.y = v.y }; if v.z < low.z { low.z = v.z }
                if v.x > high.x { high.x = v.x }; if v.y > high.y { high.y = v.y }; if v.z > high.z { high.z = v.z }
                let vertex = PackedVertex(v, seed: index < entry.seeds.count ? entry.seeds[index] : 0, defaultSurface: entry.defaultSurface)
                var place = UInt32(kept.count)
                if welding {
                    var slot = vertex.bitHash & mask
                    while table[slot] != empty, kept[Int(table[slot])] != vertex { slot = (slot + 1) & mask }
                    if table[slot] == empty { table[slot] = place } else { place = table[slot] }
                }
                if place == UInt32(kept.count) { kept.append(vertex) }
                places.append(place)
            }
            let isEmpty = entry.vertices.isEmpty
            self.low = isEmpty ? (0, 0, 0) : low
            self.high = isEmpty ? (0, 0, 0) : high
            vertices = kept
            indices = entry.indices.map { places[Int($0)] }
        }
    }

    /// `entries` as the pack holds them.
    static func packed(_ entries: [Entry]) -> [PackedMesh] {
        Map3DParallel.map(entries.count) { PackedMesh(entries[$0]) }
    }

    public static func encode(_ entries: [Entry]) -> Data {
        encode(meshes: packed(entries))
    }

    static func encode(meshes: [PackedMesh]) -> Data {
        var data = Data()
        data.reserveCapacity(16 + meshes.reduce(0) { $0 + 64 + $1.name.utf8.count + $1.vertices.count * vertexStrideBytes + $1.indices.count * 4 })
        func put(_ words: [UInt32]) {
            words.map(\.littleEndian).withUnsafeBytes { data.append(contentsOf: $0) }
        }

        data.append(contentsOf: magic)
        put([version, UInt32(meshes.count), 0])
        for mesh in meshes {
            let nameBytes = Array(mesh.name.utf8)
            put([UInt32(nameBytes.count)])
            data.append(contentsOf: nameBytes)
            data.append(contentsOf: repeatElement(UInt8(0), count: (4 - nameBytes.count % 4) % 4))
            put([mesh.low.x, mesh.low.y, mesh.low.z, mesh.high.x, mesh.high.y, mesh.high.z].map(\.bitPattern))
            put([UInt32(mesh.vertices.count), UInt32(mesh.indices.count)])
            mesh.vertices.withUnsafeBytes { data.append(contentsOf: $0) }
            put(mesh.indices)
        }
        return data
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
