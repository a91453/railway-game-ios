import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1766: the model pack made a few groups of recipes at a time
/// and written to its files as it goes
/// (``Map3DModelPack/batched(styles:in:groupsABatch:)``) is the pack made
/// whole and written as the app wrote it before, to the byte: the same
/// models, the same two files under the same names, the same lamps,
/// signs, rigs, glass, glows and closed models, and a manifest a later
/// launch reads the same from.
final class Map3DModelPackBatchedTests: XCTestCase {
    private func makeCaches() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("map3d-batched-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func modelsDirectory(_ caches: URL) -> URL {
        caches.appendingPathComponent(Map3DModelManifest.modelsDirectory, isDirectory: true)
    }

    private func doorsDirectory(_ caches: URL) -> URL {
        caches.appendingPathComponent(Map3DModelManifest.doorsDirectory, isDirectory: true)
    }

    /// The vertices' own bytes: equal floats that are not the same bits
    /// (0 and −0) do not pass for one another.
    private func bytes(_ vertices: [Map3DVertex]) -> Data {
        vertices.withUnsafeBytes { Data($0) }
    }

    private func json<T: Encodable>(_ value: T) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return try String(decoding: encoder.encode(value), as: UTF8.self)
    }

    /// What the app made of a whole pack before decision 1766
    /// (`Map3DUploadedModels.make(from:)`): the glass, glows and closed
    /// models read from its vertices, the doors' meshes and the models
    /// written to their kept files, the pack then without its vertices.
    private struct Whole {
        let pack: Map3DModelPack
        let file: Map3DModelVertexFile
        let doors: Map3DModelPack.DoorFile?
        let glass: Map3DTransparentGlass.Cache
        let glows: Map3DGlow.Table
        let closedCCW: Set<Int>
    }

    private func whole(_ made: Map3DModelPack, in caches: URL) throws -> Whole {
        var full = made
        let glass = Map3DTransparentGlass.Cache(models: full.models)
        let glows = Map3DGlow.Table(models: full.models)
        let closed = Map3DClosedMeshAudit.closedCCWModelIndices(in: full.models)
        let doors = full.mapDoorVertices(in: caches)
        let file = try XCTUnwrap(Map3DModelVertexFile.kept(full, in: modelsDirectory(caches)))
        return Whole(pack: full.withoutVertices(), file: file, doors: doors, glass: glass, glows: glows, closedCCW: closed)
    }

    /// Every byte of the file `layout` tells of in `directory`.
    private func contents(_ layout: Map3DModelVertexFile.Layout?, in directory: URL) throws -> Data {
        try Data(contentsOf: directory.appendingPathComponent(XCTUnwrap(layout).name), options: .alwaysMapped)
    }

    private func assertSame(_ batched: Map3DModelPack.Batched, in batchedCaches: URL, as whole: Whole, in wholeCaches: URL,
                            _ label: String, file: StaticString = #filePath, line: UInt = #line) throws {
        // The models: names, vertex counts and bounds, in the same order.
        XCTAssertEqual(batched.pack.models.count, whole.pack.models.count, label, file: file, line: line)
        XCTAssertEqual(batched.pack.models.map(\.name), whole.pack.models.map(\.name), label, file: file, line: line)
        XCTAssertEqual(batched.pack.models.map(\.vertexCount), whole.pack.models.map(\.vertexCount), label, file: file, line: line)
        XCTAssertEqual(batched.pack.models.map(\.minimum), whole.pack.models.map(\.minimum), label, file: file, line: line)
        XCTAssertEqual(batched.pack.models.map(\.maximum), whole.pack.models.map(\.maximum), label, file: file, line: line)
        XCTAssertTrue(batched.pack.models.allSatisfy(\.vertices.isEmpty), label, file: file, line: line)

        // The models' file: the same name (every byte's hash), each model
        // at the same place, and the same bytes.
        XCTAssertEqual(batched.file.layout, whole.file.layout, label, file: file, line: line)
        XCTAssertNotNil(batched.file.layout, label, file: file, line: line)
        XCTAssertEqual(batched.file.count, whole.pack.models.count, label, file: file, line: line)
        let ours = try contents(batched.file.layout, in: modelsDirectory(batchedCaches))
        let theirs = try contents(whole.file.layout, in: modelsDirectory(wholeCaches))
        XCTAssertEqual(ours.count, whole.pack.models.reduce(0) { $0 + $1.vertexCount } * MemoryLayout<Map3DPackedVertex>.stride, label, file: file, line: line)
        XCTAssertTrue(ours == theirs, "\(label): the models' files differ", file: file, line: line)
        // And as the mapped files give each model.
        for index in whole.pack.models.indices where index % 97 == 0 || index == whole.pack.models.count - 1 {
            let same = batched.file.withBytes(of: index) { mine in whole.file.withBytes(of: index) { Data(mine) == Data($0) } }
            XCTAssertTrue(same, "\(label): \(whole.pack.models[index].name)", file: file, line: line)
        }

        // The doors' file and where each rig's mesh is in it.
        XCTAssertEqual(batched.doors == nil, whole.doors == nil, label, file: file, line: line)
        XCTAssertEqual(batched.doors?.slots, whole.doors?.slots, label, file: file, line: line)
        XCTAssertEqual(batched.doors?.file.layout, whole.doors?.file.layout, label, file: file, line: line)
        if let mine = batched.doors, let other = whole.doors {
            XCTAssertNotNil(mine.file.layout, label, file: file, line: line)
            let ours = try contents(mine.file.layout, in: doorsDirectory(batchedCaches))
            let theirs = try contents(other.file.layout, in: doorsDirectory(wholeCaches))
            XCTAssertTrue(ours == theirs, "\(label): the doors' files differ", file: file, line: line)
        }

        // What the pack keeps without its vertices.
        XCTAssertEqual(batched.pack.locked, whole.pack.locked, label, file: file, line: line)
        XCTAssertEqual(batched.pack.headSigns, whole.pack.headSigns, label, file: file, line: line)
        XCTAssertEqual(batched.pack.christmas, whole.pack.christmas, label, file: file, line: line)
        XCTAssertEqual(batched.pack.paintFamilies, whole.pack.paintFamilies, label, file: file, line: line)
        XCTAssertEqual(batched.pack.pedestrianModels, whole.pack.pedestrianModels, label, file: file, line: line)
        XCTAssertEqual(Set(batched.pack.lights.keys), Set(whole.pack.lights.keys), label, file: file, line: line)
        for (model, car) in whole.pack.lights {
            let mine = try XCTUnwrap(batched.pack.lights[model], label, file: file, line: line)
            XCTAssertEqual(mine.windows, car.windows, "\(label) \(model)", file: file, line: line)
            for front in [true, false] {
                let a = mine.lamps(atFront: front), b = car.lamps(atFront: front)
                XCTAssertEqual(bytes(a.head), bytes(b.head), "\(label) \(model)", file: file, line: line)
                XCTAssertEqual(bytes(a.tail), bytes(b.tail), "\(label) \(model)", file: file, line: line)
                XCTAssertEqual(a.headGlows, b.headGlows, "\(label) \(model)", file: file, line: line)
                XCTAssertEqual(a.tailGlows, b.tailGlows, "\(label) \(model)", file: file, line: line)
            }
        }
        XCTAssertEqual(Set(batched.pack.doorRigs.keys), Set(whole.pack.doorRigs.keys), label, file: file, line: line)
        for (model, rig) in whole.pack.doorRigs {
            let mine = try XCTUnwrap(batched.pack.doorRigs[model], label, file: file, line: line)
            XCTAssertEqual(mine.mesh.name, rig.mesh.name, label, file: file, line: line)
            XCTAssertEqual(mine.mesh.vertexCount, rig.mesh.vertexCount, rig.mesh.name, file: file, line: line)
            XCTAssertTrue(mine.mesh.vertices.isEmpty, rig.mesh.name, file: file, line: line)
            XCTAssertEqual(mine.mesh.minimum, rig.mesh.minimum, rig.mesh.name, file: file, line: line)
            XCTAssertEqual(mine.mesh.maximum, rig.mesh.maximum, rig.mesh.name, file: file, line: line)
            XCTAssertEqual(mine.body, rig.body, rig.mesh.name, file: file, line: line)
            XCTAssertEqual(mine.windows, rig.windows, rig.mesh.name, file: file, line: line)
            XCTAssertEqual(mine.backings, rig.backings, rig.mesh.name, file: file, line: line)
            XCTAssertEqual(mine.slidesInside, rig.slidesInside, rig.mesh.name, file: file, line: line)
            XCTAssertEqual(mine.sideLeaves, rig.sideLeaves, rig.mesh.name, file: file, line: line)
            XCTAssertEqual(mine.sideWindows, rig.sideWindows, rig.mesh.name, file: file, line: line)
            XCTAssertEqual(try json(mine.leaves), try json(rig.leaves), rig.mesh.name, file: file, line: line)
            XCTAssertEqual(try json(mine.groups), try json(rig.groups), rig.mesh.name, file: file, line: line)
        }

        // What was read from the vertices before they went.
        XCTAssertEqual(Set(batched.glass.triangles.keys), Set(whole.glass.triangles.keys), label, file: file, line: line)
        for (model, triangles) in whole.glass.triangles {
            XCTAssertEqual(batched.glass.triangles[model].map(bytes), bytes(triangles), "\(label) glass \(model)", file: file, line: line)
        }
        XCTAssertEqual(batched.glows.first, whole.glows.first, label, file: file, line: line)
        XCTAssertEqual(batched.glows.count, whole.glows.count, label, file: file, line: line)
        XCTAssertEqual(batched.glows.floats.map(\.bitPattern), whole.glows.floats.map(\.bitPattern), label, file: file, line: line)
        XCTAssertEqual(batched.closedCCW, whole.closedCCW, label, file: file, line: line)

        // The manifest a later launch reads: saved of each, read back the same.
        XCTAssertTrue(Map3DModelManifest.save(build: "1.0 (1766)", pack: batched.pack, file: batched.file, doors: batched.doors, glass: batched.glass,
                                              glows: batched.glows, closedCCW: batched.closedCCW, in: batchedCaches), label, file: file, line: line)
        XCTAssertTrue(Map3DModelManifest.save(build: "1.0 (1766)", pack: whole.pack, file: whole.file, doors: whole.doors, glass: whole.glass,
                                              glows: whole.glows, closedCCW: whole.closedCCW, in: wholeCaches), label, file: file, line: line)
        let decoder = PropertyListDecoder()
        let mine = try decoder.decode(Map3DModelManifest.self, from: Data(contentsOf: Map3DModelManifest.location(in: batchedCaches)))
        let other = try decoder.decode(Map3DModelManifest.self, from: Data(contentsOf: Map3DModelManifest.location(in: wholeCaches)))
        XCTAssertEqual(mine.version, other.version, label, file: file, line: line)
        XCTAssertEqual(mine.models, other.models, label, file: file, line: line)
        XCTAssertEqual(mine.doors, other.doors, label, file: file, line: line)
        XCTAssertEqual(mine.doorSlots, other.doorSlots, label, file: file, line: line)
        XCTAssertEqual(mine.closedCCW, other.closedCCW, label, file: file, line: line)
        XCTAssertEqual(mine.pack.models.map(\.name), other.pack.models.map(\.name), label, file: file, line: line)
        XCTAssertEqual(mine.pack.models.map(\.vertexCount), other.pack.models.map(\.vertexCount), label, file: file, line: line)
        XCTAssertEqual(mine.pack.headSigns, other.pack.headSigns, label, file: file, line: line)
        XCTAssertEqual(mine.pack.christmas, other.pack.christmas, label, file: file, line: line)
        XCTAssertEqual(mine.pack.paintFamilies, other.pack.paintFamilies, label, file: file, line: line)
        XCTAssertEqual(mine.pack.pedestrianModels, other.pack.pedestrianModels, label, file: file, line: line)
        XCTAssertEqual(mine.pack.locked, other.pack.locked, label, file: file, line: line)
        let restored = try XCTUnwrap(Map3DModelManifest.restore(build: "1.0 (1766)", in: batchedCaches), label, file: file, line: line)
        XCTAssertEqual(restored.file.layout, whole.file.layout, label, file: file, line: line)
        XCTAssertEqual(restored.doors?.slots, whole.doors?.slots, label, file: file, line: line)
        XCTAssertEqual(restored.pack.models.map(\.name), whole.pack.models.map(\.name), label, file: file, line: line)
        XCTAssertEqual(restored.closedCCW, whole.closedCCW, label, file: file, line: line)
    }

    // MARK: - The whole pack

    /// The pack the game draws, every group of it: made in batches it is
    /// the standard pack, to the byte, and no batch held more than a
    /// small part of it.
    func testTheStandardPackMadeInBatchesIsTheWholePackToTheByte() throws {
        let wholeCaches = try makeCaches(), batchedCaches = try makeCaches()
        let batched = try XCTUnwrap(Map3DModelPack.batched(in: batchedCaches))
        let whole = try whole(Map3DModelPack.standard, in: wholeCaches)
        XCTAssertGreaterThan(whole.pack.models.count, 1_000)
        XCTAssertFalse(whole.pack.doorRigs.isEmpty)
        XCTAssertFalse(whole.pack.headSigns.isEmpty)
        XCTAssertFalse(whole.glass.isEmpty)
        try assertSame(batched, in: batchedCaches, as: whole, in: wholeCaches, "standard")

        // Each directory holds its one file (and the models' its manifest).
        let modelFile = try XCTUnwrap(batched.file.layout).name
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: modelsDirectory(batchedCaches).path).sorted(),
                       [modelFile, Map3DModelManifest.fileName].sorted())
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: doorsDirectory(batchedCaches).path),
                       [try XCTUnwrap(batched.doors?.file.layout).name])

        // What it held: every vertex went through a batch once, and the
        // largest batch and the windows that waited for the end were each
        // a small part of the pack.
        let groups = Map3DModelPack.recipeGroups(styles: Map3DTrainStyle.all).count
        let tally = batched.tally
        XCTAssertEqual(tally.batches, (groups + Map3DModelPack.groupsABatch - 1) / Map3DModelPack.groupsABatch)
        XCTAssertEqual(tally.vertices, whole.pack.models.reduce(0) { $0 + $1.vertexCount })
        XCTAssertGreaterThan(tally.largestBatch, 0)
        XCTAssertLessThan(tally.largestBatch * 10, tally.vertices, "a batch holds a tenth of the pack: \(tally)")
        XCTAssertLessThan(tally.windows * 10, tally.vertices, "the windows hold a tenth of the pack: \(tally)")
    }

    // MARK: - Any size of batch

    /// Groups from all through the pack: the styles' cars, the street's
    /// furniture, running sets with doors and signs, whole formations and
    /// the kits after them.
    private func someGroups() -> [@Sendable () -> [Map3DModelPack.Model]] {
        let groups = Map3DModelPack.recipeGroups(styles: Map3DTrainStyle.all)
        var picked = Array(groups.prefix(14))
        for at in stride(from: 14, to: groups.count, by: 9) { picked.append(groups[at]) }
        picked += groups.suffix(3)
        return picked
    }

    /// One group at a time, a few, an odd number that leaves a short last
    /// batch, and all at once: each is the pack made whole of the same
    /// recipes.
    func testEverySizeOfBatchGivesTheSamePack() throws {
        let groups = someGroups()
        let recipes = groups.flatMap { $0() }
        let wholeCaches = try makeCaches()
        let whole = try whole(Map3DModelPack(recipes: recipes, baked: true), in: wholeCaches)
        XCTAssertFalse(whole.pack.lights.isEmpty)
        XCTAssertFalse(whole.pack.doorRigs.isEmpty)
        XCTAssertFalse(whole.pack.headSigns.isEmpty)
        XCTAssertNotNil(whole.doors)
        var largest: [Int] = []
        for size in [1, 3, 7, groups.count, groups.count + 5, 0] {
            let caches = try makeCaches()
            let batched = try XCTUnwrap(Map3DModelPack.batched(groups: groups, in: caches, groupsABatch: size), "\(size)")
            try assertSame(batched, in: caches, as: whole, in: wholeCaches, "\(size) a batch")
            XCTAssertEqual(batched.tally.batches, (groups.count + max(1, size) - 1) / max(1, size), "\(size)")
            largest.append(batched.tally.largestBatch)
        }
        // A larger batch holds more; all at once holds everything.
        XCTAssertLessThan(largest[0], largest[1])
        XCTAssertLessThan(largest[1], largest[3])
        XCTAssertEqual(largest[3], whole.pack.models.reduce(0) { $0 + $1.vertexCount })
        XCTAssertEqual(largest[5], largest[0])
    }

    /// A model's sign is the last model of its name's
    /// (``Map3DHeadSign/anchors(in:)``): the same set made in two batches
    /// keeps its signs on the second's cars alone, as the whole pack does.
    func testASetMadeTwiceKeepsItsSignsOnTheLastAsTheWholePackDoes() throws {
        let all = Map3DModelPack.recipeGroups(styles: Map3DTrainStyle.all)
        let signed = try XCTUnwrap(all.first { group in
            !Map3DHeadSign.anchors(in: group()).isEmpty
        })
        let groups = [signed, all[0], signed]
        let recipes = groups.flatMap { $0() }
        let wholeCaches = try makeCaches()
        let whole = try whole(Map3DModelPack(recipes: recipes, baked: true), in: wholeCaches)
        let first = signed().count
        XCTAssertFalse(whole.pack.headSigns.isEmpty)
        XCTAssertTrue(whole.pack.headSigns.keys.allSatisfy { $0 >= first })
        for size in [1, 2, 3] {
            let caches = try makeCaches()
            let batched = try XCTUnwrap(Map3DModelPack.batched(groups: groups, in: caches, groupsABatch: size))
            try assertSame(batched, in: caches, as: whole, in: wholeCaches, "\(size) a batch")
        }
    }

    /// A pack with no doors and no windows writes no doors' file and
    /// leaves the doors' directory alone.
    func testAPackWithNoRunningCarsHasNoDoorsFile() throws {
        let all = Map3DModelPack.recipeGroups(styles: Map3DTrainStyle.all)
        let props = try XCTUnwrap(all.first { $0().allSatisfy { !Map3DTrainLights.isRunning($0.name) } })
        let wholeCaches = try makeCaches(), caches = try makeCaches()
        let whole = try whole(Map3DModelPack(recipes: props(), baked: true), in: wholeCaches)
        let batched = try XCTUnwrap(Map3DModelPack.batched(groups: [props], in: caches, groupsABatch: 4))
        XCTAssertNil(batched.doors)
        XCTAssertEqual(batched.tally.windows, 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: doorsDirectory(caches).path))
        try assertSame(batched, in: caches, as: whole, in: wholeCaches, "props")
        // And no groups at all: an empty file, an empty pack.
        let none = try makeCaches()
        let empty = try XCTUnwrap(Map3DModelPack.batched(groups: [], in: none, groupsABatch: 4))
        XCTAssertEqual(empty.pack.models.count, 0)
        XCTAssertEqual(empty.file.byteCount, 0)
        XCTAssertEqual(empty.file.layout?.name, Map3DModelVertexFile.keptName(of: Map3DModelPack(models: [])))
    }

    // MARK: - The file written a model at a time

    private func someModels() -> [Map3DModelPack.Model] {
        Array(Map3DModelPack.recipeGroups(styles: Map3DTrainStyle.all)[0 ..< 3].flatMap { $0() })
    }

    /// ``Map3DModelVertexFile/Writer`` writes the file ``Map3DModelVertexFile/kept(_:in:)``
    /// writes of the same models: its name, each model's place, its bytes.
    func testTheWriterWritesTheKeptFile() throws {
        let models = someModels() + [Map3DModelPack.Model(name: "empty", vertices: [], minimum: Map3DPoint(0, 0, 0), maximum: Map3DPoint(0, 0, 0))]
        let pack = Map3DModelPack(models: models)
        let a = try makeCaches(), b = try makeCaches()
        let kept = try XCTUnwrap(Map3DModelVertexFile.kept(pack, in: a))
        let writer = try XCTUnwrap(Map3DModelVertexFile.Writer(in: b))
        var name = Map3DModelVertexFile.KeptName()
        for (index, model) in models.enumerated() {
            XCTAssertEqual(writer.count, index)
            XCTAssertTrue(writer.append(model.vertices))
            name.add(model.vertices)
        }
        // Not under its name until it is whole.
        let before = try FileManager.default.contentsOfDirectory(atPath: b.path)
        XCTAssertEqual(before.count, 1)
        XCTAssertTrue(before[0].hasSuffix(".writing"), before[0])
        let written = try XCTUnwrap(writer.finish())
        XCTAssertEqual(written.layout, kept.layout)
        XCTAssertEqual(written.layout?.name, Map3DModelVertexFile.keptName(of: pack))
        XCTAssertEqual(name.name, Map3DModelVertexFile.keptName(of: pack))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: b.path), [Map3DModelVertexFile.keptName(of: pack)])
        XCTAssertTrue(try contents(written.layout, in: b) == contents(kept.layout, in: a))
        for index in models.indices {
            XCTAssertEqual(written.vertices(of: index), kept.vertices(of: index), models[index].name)
        }
        // Finished once: nothing more is written, and no second file.
        XCTAssertFalse(writer.append(models[0].vertices))
        XCTAssertNil(writer.finish())
        // A later launch maps it from its layout, and the whole pack's
        // own keeping finds it there and writes nothing.
        XCTAssertNotNil(Map3DModelVertexFile.kept(layout: try XCTUnwrap(written.layout), in: b))
        XCTAssertEqual(Map3DModelVertexFile.kept(pack, in: b)?.layout, written.layout)
    }

    /// Another pack's file and a file a crash left half written go before
    /// the first byte is written; the manifest beside them stays; a
    /// writer let go of unfinished leaves nothing.
    func testTheWriterClearsOtherFilesAndLeavesNothingUnfinished() throws {
        let directory = try makeCaches()
        let manager = FileManager.default
        try Data([1]).write(to: directory.appendingPathComponent("map3d-models-p32-0123abcd-32.bin"))
        try Data([2]).write(to: directory.appendingPathComponent("map3d-models-p32-\(UUID().uuidString).writing"))
        try Data([3]).write(to: directory.appendingPathComponent("map3d-models-legacy.bin"))
        try Data([4]).write(to: directory.appendingPathComponent(Map3DModelManifest.fileName))
        try Data([5]).write(to: directory.appendingPathComponent("someone-elses.bin"))
        let models = someModels()
        do {
            let writer = try XCTUnwrap(Map3DModelVertexFile.Writer(in: directory))
            XCTAssertTrue(writer.append(models[0].vertices))
            let names = try manager.contentsOfDirectory(atPath: directory.path)
            XCTAssertEqual(names.filter { $0.hasSuffix(".writing") }.count, 1)
            XCTAssertEqual(Set(names.filter { !$0.hasSuffix(".writing") }), [Map3DModelManifest.fileName, "someone-elses.bin"])
        }
        XCTAssertEqual(Set(try manager.contentsOfDirectory(atPath: directory.path)), [Map3DModelManifest.fileName, "someone-elses.bin"])
    }

    /// Where nothing can be written there is no writer and no pack, and
    /// the caller makes the pack whole as before.
    func testNothingIsMadeWhereItCannotBeWritten() throws {
        // Under a file, where no directory can be made.
        let nowhere = URL(fileURLWithPath: "/dev/null/map3d-\(UUID().uuidString)")
        XCTAssertNil(Map3DModelVertexFile.Writer(in: nowhere))
        XCTAssertNil(Map3DModelPack.batched(groups: someGroups(), in: nowhere, groupsABatch: 2))
        // The models' directory can be written but the doors' cannot (a
        // file stands where it would be): no pack, and no models' file
        // left half written.
        let caches = try makeCaches()
        try Data([1]).write(to: doorsDirectory(caches))
        XCTAssertNil(Map3DModelPack.batched(groups: someGroups(), in: caches, groupsABatch: 2))
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: modelsDirectory(caches).path), [])
    }

    // MARK: - The app takes the batched path

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// The app (not built on Linux) makes the pack in batches when it has
    /// no files to map, before it would make it whole, and keeps the
    /// whole making for where the files cannot be written.
    func testTheAppMakesThePackInBatchesBeforeMakingItWhole() throws {
        let text = try source("RailwayGameApp/Views/Map3D/Map3DSceneStreaming.swift")
        let restored = try XCTUnwrap(text.range(of: "Map3DUploadedModels.restored()"))
        let batched = try XCTUnwrap(text.range(of: "Map3DUploadedModels.madeInBatches()"))
        let whole = try XCTUnwrap(text.range(of: "Map3DView.makeModels()"))
        XCTAssertLessThan(restored.lowerBound, batched.lowerBound)
        XCTAssertLessThan(batched.lowerBound, whole.lowerBound)
        XCTAssertTrue(text.contains("Map3DModelPack.batched(in: caches)"))
    }

    // MARK: - How much memory each making takes

    /// Set MODEL_PACK_PEAK=whole or =batched and run this test alone: it
    /// makes the standard pack that way, readies it as the app does, and
    /// prints the process's highest resident memory (Linux).
    func testReportThePeakMemoryOfAMaking() throws {
        guard let way = ProcessInfo.processInfo.environment["MODEL_PACK_PEAK"] else {
            throw XCTSkip("Set MODEL_PACK_PEAK=whole or =batched, alone in its process.")
        }
        let caches = try makeCaches()
        let before = Self.residentMemory()
        let started = Date()
        var note = ""
        if way == "whole" {
            let whole = try whole(Map3DModelPack(styles: Map3DTrainStyle.all), in: caches)
            note = "\(whole.pack.models.count) models, \(whole.file.byteCount) bytes"
        } else {
            let size = Int(ProcessInfo.processInfo.environment["MODEL_PACK_GROUPS"] ?? "") ?? Map3DModelPack.groupsABatch
            let batched = try XCTUnwrap(Map3DModelPack.batched(in: caches, groupsABatch: size))
            note = "\(batched.pack.models.count) models, \(batched.file.byteCount) bytes, \(size) groups a batch, \(batched.tally)"
        }
        let after = Self.residentMemory()
        print("MODEL_PACK_PEAK \(way): \(note); \(String(format: "%.1f", Date().timeIntervalSince(started))) s; "
            + "resident before \(before.now / 1024) MiB, highest \(after.highest / 1024) MiB, after \(after.now / 1024) MiB")
    }

    /// The process's resident memory now and at its highest, in kB
    /// (`/proc/self/status`); zeros where there is no such file.
    private static func residentMemory() -> (now: Int, highest: Int) {
        guard let status = try? String(contentsOfFile: "/proc/self/status", encoding: .utf8) else { return (0, 0) }
        func value(_ key: String) -> Int {
            for line in status.split(separator: "\n") where line.hasPrefix(key) {
                return Int(line.split(whereSeparator: { !$0.isNumber }).first ?? "") ?? 0
            }
            return 0
        }
        return (value("VmRSS:"), value("VmHWM:"))
    }
}
