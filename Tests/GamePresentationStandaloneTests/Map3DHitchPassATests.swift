import Foundation
@testable import GamePresentation
import XCTest

/// Decision 2361: meshes decoded one at a time and let go of when memory
/// runs short, the models' file written without a second copy of a model's
/// bytes, and the 3D map's screen not worked out again at each tick.
final class Map3DHitchPassATests: XCTestCase {
    /// The vertices' own bytes: 0 and −0 do not pass for one another.
    private func bytes(_ vertices: [Map3DVertex]) -> Data { vertices.withUnsafeBytes { Data($0) } }

    private func bytes(_ mesh: Map3DMesh) -> Data { bytes(mesh.vertices) + mesh.indices.withUnsafeBytes { Data($0) } }

    private final class Tally: @unchecked Sendable {
        private let lock = NSLock()
        private var counts: [Int: Int] = [:]
        func add(_ index: Int) { lock.withLock { counts[index, default: 0] += 1 } }
        var all: [Int: Int] { lock.withLock { counts } }
    }

    // MARK: - The cache

    func testAValueIsMadeOnceUntilItIsLetGoOfAndItsFactsStay() {
        let made = Tally()
        let cache = Map3DEvictableCache<[Int], Int>(count: 4, make: { made.add($0); return Array(0 ... $0) }, facts: \.count)
        XCTAssertEqual(made.all, [:], "nothing is made before it is asked for")
        XCTAssertEqual(cache.value(2), [0, 1, 2])
        XCTAssertEqual(cache.value(2), [0, 1, 2])
        XCTAssertEqual(cache.facts(2), 3)
        XCTAssertEqual(made.all, [2: 1])
        XCTAssertEqual(cache.held, [2])
        cache.evict()
        XCTAssertEqual(cache.held, [])
        XCTAssertEqual(cache.facts(2), 3)
        XCTAssertEqual(made.all, [2: 1], "what is known of it does not make it again")
        XCTAssertEqual(cache.value(2), [0, 1, 2])
        XCTAssertEqual(made.all, [2: 2])
        let list = Map3DPrototypeList(cache)
        XCTAssertEqual(list.indices, 0 ..< 4)
        XCTAssertEqual(list[0], [0])
        XCTAssertEqual(cache.held, [0, 2], "one read makes one")
        XCTAssertEqual(list.map(\.count), [1, 2, 3, 4])
        XCTAssertEqual(cache.held, [0, 1, 2, 3])
    }

    func testManyThreadsMakeAValueOnce() {
        let made = Tally()
        let cache = Map3DEvictableCache<Int, Int>(count: 8, make: { made.add($0); usleep(2_000); return $0 * 10 }, facts: { $0 })
        DispatchQueue.concurrentPerform(iterations: 400) { round in
            let index = round % 8
            if round % 3 == 0 { XCTAssertEqual(cache.facts(index), index * 10) } else { XCTAssertEqual(cache.value(index), index * 10) }
        }
        XCTAssertEqual(made.all, Dictionary(uniqueKeysWithValues: (0 ..< 8).map { ($0, 1) }))
    }

    // MARK: - The cabs

    func testOneCabDecodesAlone() throws {
        Map3DCabModels.evictCachedModels()
        XCTAssertEqual(Map3DCabModels.cachedVariants, [])
        XCTAssertNotNil(Map3DCabModels.model(for: .slim))
        XCTAssertEqual(Map3DCabModels.cachedVariants, [.slim])
        XCTAssertNotNil(Map3DCabModels.model(for: .steam))
        XCTAssertEqual(Map3DCabModels.cachedVariants, [.slim, .steam])
    }

    func testACabLetGoOfIsReadAgainToTheByte() throws {
        for variant in Map3DCabVariant.allCases {
            let fresh = try XCTUnwrap(Map3DCabModels.decodeModel(variant)), before = try XCTUnwrap(Map3DCabModels.model(for: variant))
            Map3DCabModels.evictCachedModels()
            XCTAssertEqual(Map3DCabModels.cachedVariants, [])
            let after = try XCTUnwrap(Map3DCabModels.model(for: variant))
            for model in [before, after] {
                XCTAssertEqual(model.name, variant.rawValue)
                XCTAssertEqual(bytes(model.vertices), bytes(fresh.vertices), variant.rawValue)
                XCTAssertEqual(model.minimum, fresh.minimum)
                XCTAssertEqual(model.maximum, fresh.maximum)
            }
        }
        XCTAssertEqual(Set(Map3DCabModels.all.keys), Set(Map3DCabVariant.allCases))
    }

    func testCabsAreReadFromManyThreadsWhileTheyAreLetGoOf() {
        let counts = Map3DCabModels.all.mapValues(\.vertices.count), variants = Map3DCabVariant.allCases
        DispatchQueue.concurrentPerform(iterations: 120) { round in
            if round % 20 == 19 { Map3DCabModels.evictCachedModels() }
            let variant = variants[round % variants.count]
            XCTAssertEqual(Map3DCabModels.model(for: variant)?.vertices.count, counts[variant])
        }
    }

    // MARK: - The shared landmarks and the kit layouts

    func testOneLandmarkDecodesAlone() throws {
        Map3DLandmarkPrototypes.evictCachedPrototypes()
        let pagoda = try XCTUnwrap(Map3DLandmarkPrototypes.index(of: "fgs-pagoda"))
        XCTAssertNil(Map3DLandmarkPrototypes.index(of: "no such landmark"))
        XCTAssertTrue(Map3DLandmarkPrototypes.all.indices.contains(pagoda))
        XCTAssertEqual(Map3DLandmarkPrototypes.cachedNames, [], "a name decodes nothing")
        XCTAssertEqual(Map3DLandmarkPrototypes.all[pagoda].name, "fgs-pagoda")
        XCTAssertEqual(Map3DLandmarkPrototypes.cachedNames, ["fgs-pagoda"])
    }

    func testLandmarksLetGoOfAreReadAgainToTheByte() {
        let before = Array(Map3DLandmarkPrototypes.all)
        XCTAssertEqual(before.map(\.name), ["tw-xiluo-span", "tw-xiluo-end", "tw-xiluo-pier", "tw-dashu-span", "tw-dashu-pier", "fgs-pagoda",
                                             "jp-skygate-truss-span"])
        Map3DLandmarkPrototypes.evictCachedPrototypes()
        // Laying and counting them asks for no mesh.
        for (index, prototype) in before.enumerated() {
            let instance = Map3DLandmarkInstance(prototype: index, foot: .zero, turn: 0)
            XCTAssertEqual(Map3DLandmarkPrototypes.triangles(of: [instance, instance], full: true), 2 * prototype.near.triangleCount)
            XCTAssertEqual(Map3DLandmarkPrototypes.triangles(of: [instance], full: false), prototype.far.triangleCount)
            XCTAssertEqual(Map3DLandmarkPrototypes.facts(index).instanceable, prototype.instanceable)
        }
        XCTAssertEqual(Map3DLandmarkPrototypes.cachedNames, [])
        for (old, new) in zip(before, Map3DLandmarkPrototypes.all) {
            XCTAssertEqual(old.name, new.name)
            XCTAssertEqual(old.instanceable, new.instanceable)
            XCTAssertFalse(new.near.isEmpty || new.far.isEmpty, new.name)
            XCTAssertEqual(bytes(old.near), bytes(new.near), new.name)
            XCTAssertEqual(bytes(old.far), bytes(new.far), new.name)
        }
    }

    func testAKitLayoutIsMadeAloneAndAgainToTheByte() {
        let before = Array(Map3DCityKitPrototypes.all)
        Map3DCityKitPrototypes.evictCachedPrototypes()
        for (index, prototype) in before.enumerated() {
            let instance = Map3DCityKitInstance(prototype: index, base: Map3DPoint(3, 2, 1), forward: Map3DPoint(0.6, 0, 0.8))
            XCTAssertEqual(Map3DCityKitPrototypes.instanceable(index), prototype.instanceable)
            XCTAssertEqual(Map3DCityKitPrototypes.triangles(of: [instance]), prototype.mesh.triangleCount)
            XCTAssertNotNil(Map3DCityKitPrototypes.bounds(of: instance))
        }
        XCTAssertEqual(Map3DCityKitPrototypes.cachedIndices, [], "laying a lot asks for no mesh")
        XCTAssertEqual(bytes(Map3DCityKitPrototypes.all[1].mesh), bytes(before[1].mesh))
        XCTAssertEqual(Map3DCityKitPrototypes.cachedIndices, [1])
        for (old, new) in zip(before, Map3DCityKitPrototypes.all) {
            XCTAssertEqual(bytes(old.mesh), bytes(new.mesh))
            XCTAssertEqual(old.colours, new.colours)
        }
    }

    // MARK: - The models' file

    private func directory() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("map3d-pass-a-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    /// `count` vertices, no two alike.
    private func vertices(_ count: Int) -> [Map3DVertex] {
        (0 ..< count).map { index in
            let t = Float(index)
            return Map3DVertex(Map3DPoint(t, -t / 3, t * 0.25), normal: Map3DPoint(sin(t), cos(t), 0.5).normalized ?? .up,
                               color: UInt32(truncatingIfNeeded: index &* 2_654_435_761), u: t / 7, v: -0.0, layer: Float(index % 30))
        }
    }

    /// What was written before: a model packed whole.
    private func packedWhole(_ vertices: [Map3DVertex]) -> Data { Map3DPackedVertex.pack(vertices).withUnsafeBytes { Data($0) } }

    func testTheFileIsTheSameToTheByteWhateverTheModelsSizes() throws {
        let most = Map3DModelVertexFile.PackedPieces.most
        XCTAssertLessThan(most * MemoryLayout<Map3DPackedVertex>.stride, 256 * 1_024)
        // None, one, about a piece, and one far larger than any model.
        let models = [0, 1, most - 1, most, most + 1, 0, 3 * most, 300_001].map(vertices)
        let writer = try XCTUnwrap(Map3DModelVertexFile.Writer(in: try directory()))
        for model in models { XCTAssertTrue(writer.append(model)) }
        let file = try XCTUnwrap(writer.finish())

        var whole = Data(), offsets = [0], name = Map3DModelVertexFile.KeptName()
        for model in models {
            whole += packedWhole(model)
            offsets.append(whole.count)
            name.add(model)
        }
        XCTAssertEqual(file.layout, Map3DModelVertexFile.Layout(name: name.name, offsets: offsets))
        XCTAssertEqual(file.byteCount, whole.count)
        for (index, model) in models.enumerated() {
            XCTAssertEqual(file.withBytes(of: index) { Data($0) }, packedWhole(model), "model \(index)")
        }
        // The other way to the same file: a pack kept whole.
        let pack = Map3DModelPack(models: models.map { Map3DModelPack.Model(name: "m", vertices: $0, minimum: .zero, maximum: .zero) })
        let folder = try directory()
        let kept = try XCTUnwrap(Map3DModelVertexFile.kept(pack, in: folder))
        XCTAssertEqual(kept.layout, file.layout)
        XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(name.name)), whole)
    }

    func testNoPieceIsLargerThanTheMost() {
        let most = Map3DModelVertexFile.PackedPieces.most, stride = MemoryLayout<Map3DPackedVertex>.stride
        var pieces = Map3DModelVertexFile.PackedPieces(), sizes: [Int] = []
        XCTAssertEqual(pieces.write(vertices(2 * most + 5)) { sizes.append($0.count) }, (2 * most + 5) * stride)
        XCTAssertEqual(sizes, [most * stride, most * stride, 5 * stride])
    }

    // MARK: - The app's side, read as text (it is not built on Linux)

    private func source(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/Map3D/\(name)"), encoding: .utf8)
    }

    private func block(_ start: String, in text: String) throws -> String {
        let from = try XCTUnwrap(text.range(of: start), start)
        let to = try XCTUnwrap(text.range(of: "\n    }\n", range: from.upperBound ..< text.endIndex), start)
        return String(text[from.lowerBound ..< to.lowerBound])
    }

    func testAMemoryWarningLetsGoOfTheMeshes() throws {
        let warning = try block("func memoryRunsShort() {", in: try source("Map3DSceneStreaming.swift"))
        for call in ["Map3DLandmarkPrototypes.evictCachedPrototypes()", "Map3DCityKitPrototypes.evictCachedPrototypes()",
                     "Map3DCabModels.evictCachedModels()"] {
            XCTAssertTrue(warning.contains(call), call)
        }
    }

    /// ``GameSession/map3DWorld`` tells its readers of every tick: what all
    /// the screen's layers are made from does not read it, but for a tool.
    func testATickDoesNotRunTheWholeScreen() throws {
        let screen = try source("Map3DPreviewScreen.swift")
        let body = try block("    var body: some View {\n        let now = moment", in: screen)
        XCTAssertFalse(body.contains("map3DWorld"))
        let moment = try block("private var moment: Moment {", in: screen)
        XCTAssertEqual(moment.components(separatedBy: "map3DWorld").count, 2)
        XCTAssertTrue(moment.contains("if quickBuildTool != nil || showsLineDraft { _ = session.map3DWorld.clock }"))
        XCTAssertFalse(moment.contains("driver:") || moment.contains("self.driver"), "the bars' own")
        XCTAssertFalse(moment.contains("activeBuildPreview("), "the scene's own")
        XCTAssertTrue(try block("private func sceneView(_ now: Moment)", in: screen).contains("activeBuildPreview(ambient: ambient)"))
        XCTAssertTrue(try block("private func barsLayer(_ now: Moment)", in: screen).contains("now.driver = now.driving == nil ? driver : nil"))
    }
}
