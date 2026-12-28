import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1338 (QUAD-TRACK-PHASE2B-D0-HARNESS): what one frame of the
/// still scene hands the GPU from a fixed camera, as a ledger two builds
/// can be compared by: which chunks are in view (nearest first, and how
/// much of each the budget lets draw), and every batch drawn, in order,
/// with its index, instance, vertex and triangle counts, the bytes of the
/// buffers it reads and a digest of exactly what it draws.
///
/// It follows the chunk pass of `Map3DMetalView.draw` (decisions 238,
/// 267, 455, 610, 709, 711, 1212, 1244) for the first frame from the
/// camera (nothing drawn before it, so no margins held over), by day,
/// above the ground, with no trains (so nothing is seen through and
/// nothing is fading in), the street fronts allowed and the lower tier's
/// budget. It reads the same GamePresentation answers the Metal view
/// reads (``Map3DCamera/sees(minimum:maximum:through:)``,
/// ``Map3DCamera/wantsDetail(minimum:maximum:wasDetailed:)``,
/// ``Map3DFarDetail/level(distance:was:)``,
/// ``Map3DSceneBudget/shares(of:within:were:)``, ``Map3DPropBatch``), so a
/// change to the scene's meshes shows here; the encoder itself, its other
/// passes (the sun's map, trains, sky, water) and the picture are the
/// Metal capture's, on a Mac or a phone (decision 1338 §3, UNVERIFIED on
/// Linux). Lives in the tests only: nothing of it is in the app.
struct Map3DFrameLedger: Codable, Equatable {
    /// One batch: a draw call, or (props) one merged instanced draw.
    struct Batch: Codable, Equatable {
        /// The pass: `chunks` (ground, track, city, close detail, street
        /// fronts, stand-ins, simplified city), `farBoxes`, `props`,
        /// `signs` or `shadows`.
        var pass: String
        /// The chunk (`column,row`), or `*` for one merged across chunks.
        var chunk: String
        /// What of the chunk: `mesh`, `close`, `facade`, `standIn`, `far`,
        /// `shadows`; `boxes`, `signs`, `model <n>` when merged.
        var batch: String
        /// The far level it is drawn at (``Map3DFarDetail``), or the
        /// height layer a test gives it; -1 where it has none.
        var level: Int
        var indices: Int
        var instances: Int
        /// The vertices of the buffer it reads (a prop's model: its
        /// vertices, drawn without indices).
        var vertices: Int
        var triangles: Int
        /// The bytes of the buffers it reads, as built.
        var bytes: Int
        /// FNV-1a (64-bit words) of what it draws: its drawn indices and
        /// the vertices they read, or its instances.
        var digest: String

        var id: String { "\(pass)/\(chunk)/\(batch)" }
    }

    var scene: String
    var camera: String
    /// The chunks in view, nearest the camera's target first, each with
    /// what the budget lets it draw (`whole`, `simplified`, `ground`,
    /// `nothing`) and whether it draws its city in full.
    var visible: [String]
    var batches: [Batch]

    var drawCalls: Int { batches.count }
    var triangles: Int { batches.reduce(0) { $0 + $1.triangles } }
    var bytes: Int { batches.reduce(0) { $0 + $1.bytes } }

    /// The passes a ledger may have: a new one is a difference itself.
    static let passes = ["chunks", "farBoxes", "props", "signs", "shadows"]

    /// What is wrong with the ledger on its own: a pass not known, or two
    /// batches with one id (the same chunk's same piece twice, at two
    /// levels or heights).
    var problems: [String] {
        var seen: [String: Int] = [:], found: [String] = []
        for batch in batches {
            if !Self.passes.contains(batch.pass) { found.append("\(scene) \(camera): unknown pass \(batch.pass)") }
            if let level = seen[batch.id] {
                found.append("\(scene) \(camera): \(batch.id) twice (levels \(level) and \(batch.level))")
            }
            seen[batch.id] = batch.level
        }
        return found
    }

    /// Each way `after` draws otherwise than `before`, the first first;
    /// empty when they draw the same. Nothing is netted: a batch more in
    /// one pass and one fewer in another are two differences, and one
    /// frame's are never set against another's (each ledger is one
    /// scene's one camera).
    static func differences(_ before: Map3DFrameLedger, _ after: Map3DFrameLedger) -> [String] {
        let name = "\(after.scene) \(after.camera)"
        var found = before.problems.map { "before: \($0)" } + after.problems
        if before.scene != after.scene || before.camera != after.camera {
            found.append("\(name): compared with \(before.scene) \(before.camera)")
        }
        if before.visible != after.visible {
            let gone = before.visible.filter { !after.visible.contains($0) }, added = after.visible.filter { !before.visible.contains($0) }
            found.append("\(name): chunks in view differ (gone \(gone), added \(added)\(gone.isEmpty && added.isEmpty ? ", reordered" : ""))")
        }
        for pass in passes {
            let a = before.batches.filter { $0.pass == pass }.count, b = after.batches.filter { $0.pass == pass }.count
            if a != b { found.append("\(name): \(pass) draws \(a) → \(b) (\(b - a > 0 ? "+" : "")\(b - a))") }
        }
        let earlier = Dictionary(before.batches.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let later = Dictionary(after.batches.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for batch in after.batches {
            guard let was = earlier[batch.id] else {
                found.append("\(name): \(batch.id) added (\(batch.indices) indices × \(batch.instances))")
                continue
            }
            var fields: [String] = []
            if was.level != batch.level { fields.append("level \(was.level) → \(batch.level)") }
            if was.indices != batch.indices { fields.append("indices \(was.indices) → \(batch.indices)") }
            if was.instances != batch.instances { fields.append("instances \(was.instances) → \(batch.instances)") }
            if was.vertices != batch.vertices { fields.append("vertices \(was.vertices) → \(batch.vertices)") }
            if was.triangles != batch.triangles { fields.append("triangles \(was.triangles) → \(batch.triangles)") }
            if was.bytes != batch.bytes { fields.append("bytes \(was.bytes) → \(batch.bytes)") }
            if was.digest != batch.digest { fields.append("content") }
            if !fields.isEmpty { found.append("\(name): \(batch.id): " + fields.joined(separator: ", ")) }
        }
        for batch in before.batches where later[batch.id] == nil {
            found.append("\(name): \(batch.id) gone (\(batch.indices) indices × \(batch.instances))")
        }
        // The order the batches are drawn in, when they are the same ones.
        if found.isEmpty, before.batches.map(\.id) != after.batches.map(\.id) {
            let at = before.batches.indices.first { before.batches[$0].id != after.batches[$0].id } ?? 0
            found.append("\(name): drawn in another order from batch \(at) (\(before.batches[at].id) → \(after.batches[at].id))")
        }
        return found
    }

    // MARK: - Reading a scene

    /// One chunk as the ledger reads it: a copy of what the scene built,
    /// which a test may change (the negative controls) without the scene.
    struct Source {
        var column: Int, row: Int
        var minimum: Map3DPoint, maximum: Map3DPoint
        var coarse: Bool
        var mesh: Map3DMesh
        var baseIndexCount: Int
        var far: Map3DMesh
        var farBoxes: [Map3DBoxInstance]
        var close: Map3DMesh
        var standIn: Map3DMesh
        var shadows: Map3DMesh
        var facade: Map3DMesh
        var props: [Map3DInstance]
        var signs: [Map3DSign]
        var farLevels: [Map3DFarDetail.Counts]
        var farGround: Map3DMesh

        init(_ chunk: Map3DScene.Chunk) {
            (column, row, minimum, maximum, coarse) = (chunk.column, chunk.row, chunk.minimum, chunk.maximum, chunk.coarse)
            (mesh, baseIndexCount, far, farBoxes) = (chunk.mesh, chunk.baseIndexCount, chunk.far, chunk.farBoxes)
            (close, standIn, shadows, facade) = (chunk.close, chunk.standIn, chunk.shadows, chunk.facade)
            (props, signs, farLevels, farGround) = (chunk.props, chunk.signs, chunk.farLevels, chunk.farGround)
        }

        var key: String { "\(column),\(row)" }
    }

    /// The ledger of `chunks` seen from `camera`, `models` the props'
    /// models (their triangles count against the budget).
    init(scene: String, camera name: String, chunks: [Source], camera: Map3DCamera, models: Map3DModelPack?) {
        self.scene = scene
        self.camera = name
        struct Seen {
            let source: Int
            var detailed: Bool, closeUp: Bool, frontsUp: Bool
            let level: Int
            var share = Map3DSceneBudget.Share.whole
        }
        let matrix = camera.viewProjection
        var seen: [Seen] = []
        for (index, chunk) in chunks.enumerated() {
            let detailed = !chunk.coarse && camera.wantsDetail(minimum: chunk.minimum, maximum: chunk.maximum, wasDetailed: false)
            let closeUp = !chunk.close.isEmpty
                && camera.drawsClose(minimum: chunk.minimum, maximum: chunk.maximum, detailed: detailed, coarse: chunk.coarse, wasClose: false)
            let frontsUp = !chunk.facade.isEmpty
                && camera.drawsClose(minimum: chunk.minimum, maximum: chunk.maximum, detailed: detailed, coarse: chunk.coarse, wasClose: false)
            guard Map3DCamera.sees(minimum: chunk.minimum, maximum: chunk.maximum, through: matrix) else { continue }
            let level = Map3DFarDetail.level(distance: Map3DFarDetail.distance(minimum: chunk.minimum, maximum: chunk.maximum, from: camera),
                                             was: 0)
            seen.append(Seen(source: index, detailed: detailed, closeUp: closeUp, frontsUp: frontsUp, level: level))
        }
        // Decision 711: nearest the target first (the chunk's place in the
        // scene breaks a tie, so the ledger is the same each time).
        func distance(_ chunk: Source) -> Float {
            Map3DStreaming.distance(of: Map3DStreaming.Key(column: chunk.column, row: chunk.row), to: camera.target)
        }
        let nearest = seen.indices.sorted { a, b in
            let da = distance(chunks[seen[a].source]), db = distance(chunks[seen[b].source])
            return da != db ? da < db : seen[a].source < seen[b].source
        }
        let costs = nearest.map { Self.cost(chunks[seen[$0].source], detailed: seen[$0].detailed, level: seen[$0].level, distance: camera.distance, models: models) }
        let shares = Map3DSceneBudget.shares(of: costs, within: Map3DSceneBudget.triangles(tier: nil))
        for (place, share) in zip(nearest, shares) where share != .whole {
            seen[place].share = share
            seen[place].detailed = false
            seen[place].closeUp = false
            seen[place].frontsUp = false
        }
        visible = nearest.map { place in
            let s = seen[place]
            return "\(chunks[s.source].key) \(s.share) \(s.detailed ? "full" : "afar \(s.level)")"
        }
        let drawn = nearest.filter { seen[$0].share != .nothing }
        var batches: [Batch] = []
        func add(_ pass: String, _ chunk: String, _ batch: String, level: Int, mesh: Map3DMesh, count: Int, from first: Int = 0) {
            guard count > 0 else { return }
            batches.append(Batch(pass: pass, chunk: chunk, batch: batch, level: level, indices: count, instances: 1,
                                 vertices: mesh.vertices.count, triangles: count / 3, bytes: Self.bytes(mesh),
                                 digest: Digest.of(mesh, indices: first..<(first + count))))
        }
        // The chunks, ground and track first (decision 238), then their
        // close detail (267), street fronts (610), and the city past the
        // ground: the kit buildings' stand-ins, or afar the simplified city.
        for place in drawn {
            let s = seen[place], chunk = chunks[s.source], level = s.detailed ? -1 : s.level
            let afar = Map3DFarDetail.drawn(chunk.farLevels[s.level], distance: camera.distance)
            let range = s.detailed ? 0..<chunk.mesh.indices.count : afar.baseRange
            add("chunks", chunk.key, "mesh", level: level, mesh: chunk.mesh, count: range.count, from: range.lowerBound)
            // Decision 2348: afar, its simple ground in place of the first of them.
            if !s.detailed { add("chunks", chunk.key, "farGround", level: level, mesh: chunk.farGround, count: afar.farGround) }
            if s.closeUp { add("chunks", chunk.key, "close", level: level, mesh: chunk.close, count: chunk.close.indices.count) }
            if s.frontsUp { add("chunks", chunk.key, "facade", level: level, mesh: chunk.facade, count: chunk.facade.indices.count) }
            if s.detailed, !s.closeUp {
                add("chunks", chunk.key, "standIn", level: level, mesh: chunk.standIn, count: chunk.standIn.indices.count)
            }
            if !s.detailed, s.share < .ground {
                add("chunks", chunk.key, "far", level: level, mesh: chunk.far, count: afar.far)
            }
        }
        // Decision 455 + 1212: the far boxes of every chunk drawn afar, as
        // one instanced draw.
        var boxes = Digest(), boxCount = 0, boxTriangles = 0
        for place in drawn where !seen[place].detailed && seen[place].share < .ground {
            let chunk = chunks[seen[place].source], afar = chunk.farLevels[seen[place].level]
            guard afar.boxes > 0 else { continue }
            boxes.add(chunk.farBoxes.prefix(afar.boxes))
            boxCount += afar.boxes
            boxTriangles += afar.boxTriangles
        }
        if boxCount > 0 {
            batches.append(Batch(pass: "farBoxes", chunk: "*", batch: "boxes", level: -1, indices: Map3DBoxInstance.indices.count,
                                 instances: boxCount, vertices: 0, triangles: boxTriangles,
                                 bytes: boxCount * MemoryLayout<Map3DBoxInstance>.stride, digest: boxes.hex))
        }
        // Decision 244 + 1212: the street furniture of the chunks drawn in
        // full, one draw a model (``Map3DPropBatch``), in the scene's
        // chunk order as the Metal view keeps it.
        var runs: [Map3DPropBatch.Run] = [], sources: [[Map3DInstance]] = []
        for place in drawn.sorted(by: { seen[$0].source < seen[$1].source }) where seen[place].detailed {
            let sorted = Map3DPropRuns(chunks[seen[place].source].props)
            let source = sources.count
            var used = false
            for run in sorted.runs where models.map({ run.model < $0.models.count }) ?? true {
                runs.append(Map3DPropBatch.Run(source: source, model: run.model, first: run.first, count: run.count))
                used = true
            }
            if used { sources.append(sorted.instances) }
        }
        let props = Map3DPropBatch(runs)
        var merged: [Map3DInstance] = []
        for piece in props.pieces { merged += sources[piece.source][piece.first..<(piece.first + piece.count)] }
        for draw in props.draws {
            var digest = Digest()
            for instance in merged[draw.first..<(draw.first + draw.count)] {
                digest.add([Float(instance.model)] + instance.floats)
            }
            let model = models.map { $0.models[draw.model] }
            batches.append(Batch(pass: "props", chunk: "*", batch: "model \(draw.model)", level: -1, indices: 0,
                                 instances: draw.count, vertices: model?.vertexCount ?? 0,
                                 triangles: (model?.triangleCount ?? 0) * draw.count,
                                 bytes: draw.count * 20 * MemoryLayout<Float>.stride, digest: digest.hex))
        }
        // Decision 352: the signs of the chunks drawn in full, one
        // instanced strip.
        var signs = Digest(), signCount = 0
        for place in drawn.sorted(by: { seen[$0].source < seen[$1].source }) where seen[place].detailed {
            for sign in chunks[seen[place].source].signs { signs.add(sign.floats) }
            signCount += chunks[seen[place].source].signs.count
        }
        if signCount > 0 {
            batches.append(Batch(pass: "signs", chunk: "*", batch: "signs", level: -1, indices: 4, instances: signCount, vertices: 4,
                                 triangles: 2 * signCount, bytes: signCount * 16 * MemoryLayout<Float>.stride,
                                 digest: signs.hex))
        }
        // Decision 232: by day, the ground's dark shadows (no light
        // pools); afar only the shadows of what is drawn (decision 709).
        for place in drawn {
            let s = seen[place], chunk = chunks[s.source]
            guard Map3DShadowKinds(mesh: chunk.shadows).hasDarkShadow else { continue }
            let count = s.detailed ? chunk.shadows.indices.count : chunk.farLevels[s.level].shadows
            add("shadows", chunk.key, "shadows", level: s.detailed ? -1 : s.level, mesh: chunk.shadows, count: count)
        }
        self.batches = batches
    }

    /// The ledger of `scene` from `camera`.
    init(scene name: String, camera cameraName: String, of scene: Map3DScene, camera: Map3DCamera, models: Map3DModelPack?) {
        self.init(scene: name, camera: cameraName, chunks: scene.chunks.map(Source.init), camera: camera, models: models)
    }

    /// Decision 711's cost of a chunk, as `Map3DMetalView`'s `Chunk.cost`
    /// works it out (an empty mesh is one the app has no buffer for).
    static func cost(_ chunk: Source, detailed: Bool, level: Int, distance: Float, models: Map3DModelPack?) -> Map3DSceneBudget.Cost {
        let afar = Map3DFarDetail.drawn(chunk.farLevels[level], distance: distance)
        let ground = afar.baseTriangles
        let simplified = ground + (chunk.far.isEmpty ? 0 : afar.far / 3) + (chunk.farBoxes.isEmpty ? 0 : afar.boxTriangles)
            + (chunk.shadows.isEmpty ? 0 : afar.shadows / 3)
        guard detailed else { return Map3DSceneBudget.Cost(whole: simplified, simplified: simplified, ground: ground) }
        var whole = chunk.mesh.triangleCount + chunk.standIn.triangleCount + chunk.shadows.triangleCount + 2 * chunk.signs.count
        if let models {
            for run in Map3DPropRuns(chunk.props).runs where run.model < models.models.count {
                whole += models.models[run.model].triangleCount * run.count
            }
        }
        return Map3DSceneBudget.Cost(whole: whole, simplified: simplified, ground: ground)
    }

    /// The bytes of `mesh`'s buffers as built: its vertices, and its
    /// indices 16-bit when they can be (as the app's `makeIndexedMesh`).
    static func bytes(_ mesh: Map3DMesh) -> Int {
        mesh.vertices.count * MemoryLayout<Map3DVertex>.stride + mesh.indices.count * (mesh.vertices.count <= Int(UInt16.max) + 1 ? 2 : 4)
    }

    // MARK: - The scene as a whole

    /// What the scene built, whatever the camera: its chunks, and the
    /// triangles, vertices and bytes of all their buffers.
    struct Totals: Codable, Equatable {
        var chunks: Int
        var triangles: Int
        var vertices: Int
        var bytes: Int
        var boxes: Int
        var props: Int
        var signs: Int
        var digest: String

        init(_ chunks: [Source]) {
            self.chunks = chunks.count
            (triangles, vertices, bytes, boxes, props, signs) = (0, 0, 0, 0, 0, 0)
            var digest = Digest()
            for chunk in chunks {
                digest.add([Float(chunk.column), Float(chunk.row), Float(chunk.baseIndexCount)])
                for mesh in [chunk.mesh, chunk.far, chunk.close, chunk.standIn, chunk.shadows, chunk.facade] {
                    triangles += mesh.triangleCount
                    vertices += mesh.vertices.count
                    bytes += Map3DFrameLedger.bytes(mesh)
                    digest.add(hex: Map3DFrameLedger.Digest.of(mesh, indices: 0..<mesh.indices.count))
                }
                boxes += chunk.farBoxes.count
                props += chunk.props.count
                signs += chunk.signs.count
                bytes += chunk.farBoxes.count * MemoryLayout<Map3DBoxInstance>.stride
                digest.add(chunk.farBoxes[...])
                for instance in chunk.props { digest.add([Float(instance.model)] + instance.floats) }
                for sign in chunk.signs { digest.add(sign.floats) }
            }
            self.digest = digest.hex
        }

        init(_ scene: Map3DScene) { self.init(scene.chunks.map(Source.init)) }

        static func differences(_ before: Totals, _ after: Totals, scene: String) -> [String] {
            var fields: [String] = []
            for (name, a, b) in [("chunks", before.chunks, after.chunks), ("triangles", before.triangles, after.triangles),
                                 ("vertices", before.vertices, after.vertices), ("bytes", before.bytes, after.bytes),
                                 ("boxes", before.boxes, after.boxes), ("props", before.props, after.props),
                                 ("signs", before.signs, after.signs)] where a != b {
                fields.append("\(name) \(a) → \(b)")
            }
            if before.digest != after.digest { fields.append("content") }
            return fields.isEmpty ? [] : ["\(scene) whole: " + fields.joined(separator: ", ")]
        }
    }

    // MARK: - Digest

    /// FNV-1a over 64-bit words (a tail of fewer bytes zero-filled): the
    /// same on every run and machine, unlike Swift's seeded `hashValue`.
    /// Fed only types with no padding (``Map3DVertex``'s 40 bytes, the
    /// indices, ``Map3DBoxInstance``'s 88, floats).
    struct Digest: Equatable {
        private(set) var value: UInt64 = 0xCBF2_9CE4_8422_2325

        var hex: String {
            let digits = String(value, radix: 16)
            return String(repeating: "0", count: 16 - digits.count) + digits
        }

        mutating func add(word: UInt64) {
            value = (value ^ word) &* 0x0000_0100_0000_01B3
        }

        mutating func add(bytes: UnsafeRawBufferPointer) {
            var at = 0
            while at + 8 <= bytes.count {
                add(word: bytes.loadUnaligned(fromByteOffset: at, as: UInt64.self))
                at += 8
            }
            if at < bytes.count {
                var tail: UInt64 = 0
                for (shift, byte) in bytes[at...].enumerated() { tail |= UInt64(byte) << (8 * UInt64(shift)) }
                add(word: tail)
            }
            add(word: UInt64(bytes.count))
        }

        mutating func add<T>(_ values: some Collection<T>) {
            precondition(MemoryLayout<T>.size == MemoryLayout<T>.stride, "no padding between values")
            let array = Array(values)
            array.withUnsafeBytes { add(bytes: $0) }
        }

        mutating func add(hex: String) {
            add(Array(hex.utf8))
        }

        /// What `indices` of `mesh` draw: the indices, and the vertices
        /// of the buffer they read (all of it, as bound).
        static func of(_ mesh: Map3DMesh, indices range: Range<Int>) -> String {
            var digest = Digest()
            mesh.vertices.withUnsafeBytes { digest.add(bytes: $0) }
            mesh.indices[range].withUnsafeBytes { digest.add(bytes: $0) }
            return digest.hex
        }
    }

    // MARK: - Kept between builds

    /// Decision 1338: with `MAP3D_D0_LEDGER_OUT` set to a folder, each
    /// ledger is written there (`<scene>.<camera>.json`), and the scene's
    /// totals (`<scene>.totals.json`); with `MAP3D_D0_LEDGER_BASE` set to
    /// such a folder written by another build (`main`), each is compared
    /// with the one there. So a later PR proves no change against `main`:
    /// run the test on `main` with OUT, then on the branch with BASE.
    static func keep(_ ledger: Map3DFrameLedger) throws -> [String] {
        try keep(ledger, name: "\(ledger.scene).\(ledger.camera)") { differences($0, ledger) }
    }

    static func keep(_ totals: Totals, scene: String) throws -> [String] {
        try keep(totals, name: "\(scene).totals") { Totals.differences($0, totals, scene: scene) }
    }

    private static func keep<T: Codable>(_ value: T, name: String, differing: (T) -> [String]) throws -> [String] {
        let environment = ProcessInfo.processInfo.environment
        let file = name.replacingOccurrences(of: "/", with: "-") + ".json"
        if let out = environment["MAP3D_D0_LEDGER_OUT"], !out.isEmpty {
            let folder = URL(fileURLWithPath: out, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(value).write(to: folder.appendingPathComponent(file))
        }
        guard let base = environment["MAP3D_D0_LEDGER_BASE"], !base.isEmpty else { return [] }
        let kept = URL(fileURLWithPath: base, isDirectory: true).appendingPathComponent(file)
        guard FileManager.default.fileExists(atPath: kept.path) else { return ["\(name): no ledger in the base folder"] }
        return differing(try JSONDecoder().decode(T.self, from: Data(contentsOf: kept)))
    }
}
