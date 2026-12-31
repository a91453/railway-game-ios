import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1678: a game week builds again only the chunks round the lots
/// the city changed; the model pack's mapped files are found again from a
/// manifest without making the pack; and the smaller leaks and shader
/// guards of the same review stay fixed.
final class Map3DMemoryAndVertexManifestTests: XCTestCase {
    private typealias Key = Map3DStreaming.Key

    // MARK: - A week's growth

    private let cell = Double(Land.cellLength)
    private let metre = Double(WorldCoordinate.unitsPerMetre)

    /// A scene of four chunks by four at the map's corner, with no chunk
    /// of its own yet (open ground).
    private var grid: Map3DStreaming {
        Map3DStreaming(originX: 0, originY: 0, map: WorldRegion(minX: 0, minY: 0, maxX: 32_768 * metre, maxY: 32_768 * metre))
    }

    private var region: WorldRegion {
        let side = Double(Map3DScene.chunkSize) * metre
        return WorldRegion(minX: 0, minY: 0, maxX: 4 * side, maxY: 4 * side)
    }

    private func lot(row: Int, column: Int, density: Int = 2, fill: Double = 1) -> CitySkyline.Lot {
        CitySkyline.Lot(row: row, column: column, use: .residential, density: density, fill: fill)
    }

    private func town(_ extra: [CitySkyline.Lot] = [], week: Int64 = 0) -> CitySkyline {
        var lots: [CitySkyline.Lot] = []
        for row in 0..<32 {
            for column in 0..<32 where (row + column) % 3 == 0 && !(row == 20 && column == 20) { lots.append(lot(row: row, column: column)) }
        }
        return CitySkyline(lots: lots + extra, time: GameTime(seconds: week * 7 * GameTime.secondsPerDay))
    }

    func testAnUnchangedSkylineRebuildsNoChunk() {
        // A week later, the same lots: only the time differs.
        let before = town(week: 3), after = town(week: 4)
        XCTAssertNotEqual(before.time, after.time)
        XCTAssertTrue(Map3DWeeklyRebuild.changedPoints(from: before, to: after).isEmpty)
        XCTAssertEqual(Map3DWeeklyRebuild.keys(from: before, to: after, grid: grid, region: region, own: []), [])
        XCTAssertFalse(Map3DWeeklyRebuild.rebuildsWhole(0, of: 16))
    }

    func testAChangedLotRebuildsOnlyTheChunksRoundIt() {
        // The lot at row 20, column 20 grows from D2 to D4: its middle is
        // 1,312 m from the origin each way, in chunk (2, 2), 224 m from
        // the chunks east and south of it and 316 m from the one beyond
        // both, with the rebuild's reach at 256 m.
        let before = town([lot(row: 20, column: 20, density: 2)]), after = town([lot(row: 20, column: 20, density: 4)], week: 1)
        let points = Map3DWeeklyRebuild.changedPoints(from: before, to: after)
        XCTAssertEqual(points.count, 1)
        XCTAssertEqual(points.first?.x, 20.5 * cell)
        XCTAssertEqual(points.first?.y, 20.5 * cell)
        let keys = Map3DWeeklyRebuild.keys(from: before, to: after, grid: grid, region: region, own: [])
        XCTAssertEqual(keys, [Key(column: 2, row: 2), Key(column: 3, row: 2), Key(column: 2, row: 3)])
        // Three chunks of sixteen: the rest of the scene is kept.
        XCTAssertFalse(Map3DWeeklyRebuild.rebuildsWhole(keys.count, of: 16))
        XCTAssertFalse(keys.contains(Key(column: 0, row: 0)))
    }

    func testALotAddedTakenAwayOrLessFullCounts() {
        let empty = town(), built = town([lot(row: 20, column: 20)])
        let added = Map3DWeeklyRebuild.changedPoints(from: empty, to: built)
        let removed = Map3DWeeklyRebuild.changedPoints(from: built, to: empty)
        XCTAssertEqual(added.count, 1)
        XCTAssertEqual(removed.count, 1)
        XCTAssertEqual(added.first?.x, removed.first?.x)
        XCTAssertEqual(added.first?.y, removed.first?.y)
        // Decision 1006: fewer people on a D1 lot draws fewer houses.
        let full = town([lot(row: 20, column: 20, density: 1, fill: 1)]), half = town([lot(row: 20, column: 20, density: 1, fill: 0.5)])
        XCTAssertEqual(Map3DWeeklyRebuild.changedPoints(from: full, to: half).count, 1)
        // A lot outside the scene's region names none of its chunks: the
        // streaming window builds that one again, from the same points.
        let far = town([lot(row: 400, column: 400)])
        XCTAssertEqual(Map3DWeeklyRebuild.changedPoints(from: empty, to: far).count, 1)
        XCTAssertEqual(Map3DWeeklyRebuild.keys(from: empty, to: far, grid: grid, region: region, own: []), [])
        // But a chunk the scene has there is built again.
        let own: Set<Key> = [Key(column: 50, row: 50)]
        XCTAssertEqual(Map3DWeeklyRebuild.keys(from: empty, to: far, grid: grid, region: region, own: own), own)
    }

    func testMostOfASceneChangedIsBuiltWhole() {
        XCTAssertFalse(Map3DWeeklyRebuild.rebuildsWhole(300, of: 600))
        XCTAssertTrue(Map3DWeeklyRebuild.rebuildsWhole(301, of: 600))
        // Every lot changed: every chunk of the region is named.
        let before = town(), after = CitySkyline(lots: before.lots.map { lot(row: $0.row, column: $0.column, density: 3) }, time: before.time)
        let keys = Map3DWeeklyRebuild.keys(from: before, to: after, grid: grid, region: region, own: [])
        XCTAssertEqual(keys.count, 16)
        XCTAssertTrue(Map3DWeeklyRebuild.rebuildsWhole(keys.count, of: 16))
    }

    func testTheFarTreesKeepTheirColourOnlyWhileTheSeasonHolds() {
        // High summer: every kind of tree between two days of one colour.
        XCTAssertTrue(Map3DWeeklyRebuild.keepsCanopy(from: Map3DSeason(yearDay: 200), to: Map3DSeason(yearDay: 207), region: .japan, snow: false))
        // Autumn turning: a week moves the broadleaf's share.
        XCTAssertFalse(Map3DWeeklyRebuild.keepsCanopy(from: Map3DSeason(yearDay: 300), to: Map3DSeason(yearDay: 307), region: .japan, snow: false))
        // Under snow nothing turns, and the same week is the same.
        XCTAssertTrue(Map3DWeeklyRebuild.keepsCanopy(from: Map3DSeason(yearDay: 300), to: Map3DSeason(yearDay: 307), region: .japan, snow: true))
        XCTAssertTrue(Map3DWeeklyRebuild.keepsCanopy(from: Map3DSeason(yearDay: 300), to: Map3DSeason(yearDay: 300), region: .japan, snow: false))
    }

    func testAWeekAloneIsToldFromAnEdit() {
        let world = GameWorld(bounds: GameWorld.newGameBounds, economy: GameEconomy(balance: 100_000_000, costs: testCosts))
        var later = world
        later.clock = GameClock(now: GameTime(seconds: world.clock.now.seconds + 8 * GameTime.secondsPerDay))
        let before = Map3DSceneKey(world: world, hasHeights: false, playerDoorsChosen: "")
        let after = Map3DSceneKey(world: later, hasHeights: false, playerDoorsChosen: "")
        XCTAssertTrue(before.differsOnlyInWeek(from: after))
        XCTAssertFalse(before.differsOnlyInTrack(from: after))
        XCTAssertFalse(before.hasIncrementalChange(comparedTo: after))
        XCTAssertEqual(after.pinningWeek(to: before), before)
    }

    func testBuffersAreNotMadeAheadBesideAShownSceneWithMemoryShort() {
        // A real city's scene on a 4 GB phone, in place of the one shown.
        XCTAssertFalse(Map3DWeeklyRebuild.uploadsAhead(chunks: 600, replacing: true, tier: .tight, pressure: .normal))
        XCTAssertFalse(Map3DWeeklyRebuild.uploadsAhead(chunks: 600, replacing: true, tier: .roomy, pressure: .warning))
        XCTAssertFalse(Map3DWeeklyRebuild.uploadsAhead(chunks: 600, replacing: true, tier: .roomy, pressure: .critical))
        // Decision 2454: nor, on any device, many chunks beside those shown:
        // a line bought builds the whole scene again.
        for tier in [DeviceMemoryTier.roomy, .ample] {
            XCTAssertFalse(Map3DWeeklyRebuild.uploadsAhead(chunks: 600, replacing: true, tier: tier, pressure: .normal))
            XCTAssertFalse(Map3DWeeklyRebuild.uploadsAhead(chunks: Map3DWeeklyRebuild.mostBesideShown + 1, replacing: true, tier: tier, pressure: .normal))
            XCTAssertTrue(Map3DWeeklyRebuild.uploadsAhead(chunks: Map3DWeeklyRebuild.mostBesideShown, replacing: true, tier: tier, pressure: .normal))
        }
        // The first scene replaces nothing, but on a 4 GB phone its meshes
        // stand beside its buffers (decision 1863); an edit's handful is small.
        XCTAssertFalse(Map3DWeeklyRebuild.uploadsAhead(chunks: 600, replacing: false, tier: .tight, pressure: .critical))
        XCTAssertTrue(Map3DWeeklyRebuild.uploadsAhead(chunks: 600, replacing: false, tier: .roomy, pressure: .critical))
        XCTAssertTrue(Map3DWeeklyRebuild.uploadsAhead(chunks: Map3DWeeklyRebuild.smallUpload, replacing: true, tier: .tight, pressure: .critical))
        XCTAssertFalse(Map3DWeeklyRebuild.uploadsAhead(chunks: Map3DWeeklyRebuild.smallUpload + 1, replacing: true, tier: .tight, pressure: .normal))
        XCTAssertGreaterThan(Map3DWeeklyRebuild.stagedBatch, 0)
    }

    // MARK: - The models' manifest

    /// A closed box of twelve triangles, `size` metres a side.
    private func box(_ name: String, size: Float) -> Map3DModelPack.Model {
        let s = size
        let corners = [Map3DPoint(0, 0, 0), Map3DPoint(s, 0, 0), Map3DPoint(s, s, 0), Map3DPoint(0, s, 0),
                       Map3DPoint(0, 0, s), Map3DPoint(s, 0, s), Map3DPoint(s, s, s), Map3DPoint(0, s, s)]
        let faces: [(indices: [Int], normal: Map3DPoint)] = [
            ([0, 2, 1, 0, 3, 2], Map3DPoint(0, 0, -1)), ([4, 5, 6, 4, 6, 7], Map3DPoint(0, 0, 1)),
            ([0, 1, 5, 0, 5, 4], Map3DPoint(0, -1, 0)), ([2, 3, 7, 2, 7, 6], Map3DPoint(0, 1, 0)),
            ([1, 2, 6, 1, 6, 5], Map3DPoint(1, 0, 0)), ([3, 0, 4, 3, 4, 7], Map3DPoint(-1, 0, 0)),
        ]
        var vertices: [Map3DVertex] = []
        for face in faces {
            for index in face.indices { vertices.append(Map3DVertex(corners[index], normal: face.normal, color: 0xFF80_6040)) }
        }
        return Map3DModelPack.Model(name: name, vertices: vertices, minimum: Map3DPoint(0, 0, 0), maximum: Map3DPoint(s, s, s))
    }

    private func makeCaches() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("map3d-manifest-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    /// A small pack readied as the app readies the whole one: its
    /// vertices in the kept file, its manifest beside it.
    private func kept(in caches: URL, build: String = "1.0 (7)") throws -> (pack: Map3DModelPack, file: Map3DModelVertexFile) {
        let pack = Map3DModelPack(models: [box("test-car", size: 3), box("prop-crate", size: 1), box("test-cab", size: 2)])
        let directory = caches.appendingPathComponent(Map3DModelManifest.modelsDirectory, isDirectory: true)
        let file = try XCTUnwrap(Map3DModelVertexFile.kept(pack, in: directory))
        XCTAssertTrue(Map3DModelManifest.save(build: build, pack: pack.withoutVertices(), file: file, doors: nil,
                                              glass: Map3DTransparentGlass.Cache(models: pack.models),
                                              glows: Map3DGlow.Table(models: pack.models), closedCCW: [0, 2], in: caches))
        return (pack, file)
    }

    func testTheManifestGivesThePackAndItsFileBackWithoutMakingThePack() throws {
        let caches = try makeCaches()
        let (pack, file) = try kept(in: caches)
        // Nothing of the pack is handed over: the build's name alone.
        let restored = try XCTUnwrap(Map3DModelManifest.restore(build: "1.0 (7)", in: caches))
        XCTAssertEqual(restored.pack.models.map(\.name), pack.models.map(\.name))
        XCTAssertEqual(restored.pack.models.map(\.vertexCount), [36, 36, 36])
        XCTAssertEqual(restored.pack.models.map(\.minimum), pack.models.map(\.minimum))
        XCTAssertEqual(restored.pack.models.map(\.maximum), pack.models.map(\.maximum))
        XCTAssertTrue(restored.pack.models.allSatisfy(\.vertices.isEmpty))
        XCTAssertEqual(restored.pack.index(of: "test-cab"), 2)
        XCTAssertEqual(restored.pack.paintFamilies, pack.paintFamilies)
        XCTAssertEqual(restored.pack.pedestrianModels, pack.pedestrianModels)
        XCTAssertEqual(restored.pack.locked, pack.locked)
        XCTAssertNil(restored.doors)
        XCTAssertEqual(restored.closedCCW, [0, 2])
        XCTAssertEqual(restored.glows.floats, Map3DGlow.Table(models: pack.models).floats)
        XCTAssertEqual(restored.glows.count, Map3DGlow.Table(models: pack.models).count)
        // The same bytes, model by model, as the file the pack wrote.
        XCTAssertEqual(restored.file.count, 3)
        XCTAssertEqual(restored.file.byteCount, file.byteCount)
        XCTAssertEqual(restored.file.layout, file.layout)
        for index in 0..<3 {
            XCTAssertEqual(restored.file.vertices(of: index), file.vertices(of: index))
            XCTAssertEqual(restored.file.vertices(of: index).count, 36)
        }
        // Asked again, it is there again, and so is its file.
        XCTAssertNotNil(Map3DModelManifest.restore(build: "1.0 (7)", in: caches))
    }

    func testTheManifestOutlivesTheNextWritingOfTheSameFile() throws {
        let caches = try makeCaches()
        let (pack, file) = try kept(in: caches)
        let directory = caches.appendingPathComponent(Map3DModelManifest.modelsDirectory, isDirectory: true)
        // A launch that does make the pack finds the same file and takes
        // away only other packs' files, not the manifest.
        let again = try XCTUnwrap(Map3DModelVertexFile.kept(pack, in: directory))
        XCTAssertEqual(again.layout, file.layout)
        let names = try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted()
        let fileName = try XCTUnwrap(file.layout).name
        XCTAssertEqual(names, [fileName, Map3DModelManifest.fileName].sorted())
        XCTAssertNotNil(Map3DModelManifest.restore(build: "1.0 (7)", in: caches))
        // A file removed once mapped has no name to keep.
        let passing = try XCTUnwrap(Map3DModelVertexFile.write(pack, in: caches))
        XCTAssertNil(passing.layout)
        XCTAssertFalse(Map3DModelManifest.save(build: "1.0 (7)", pack: pack.withoutVertices(), file: passing, doors: nil,
                                               glass: Map3DTransparentGlass.Cache(models: pack.models),
                                               glows: Map3DGlow.Table(models: pack.models), closedCCW: [], in: caches))
    }

    func testAnotherBuildIsNotTrustedAndItsManifestGoes() throws {
        let caches = try makeCaches()
        _ = try kept(in: caches)
        XCTAssertNil(Map3DModelManifest.restore(build: "1.0 (8)", in: caches))
        XCTAssertFalse(FileManager.default.fileExists(atPath: Map3DModelManifest.location(in: caches).path))
        // Gone, so the first build finds none either: it makes the pack.
        XCTAssertNil(Map3DModelManifest.restore(build: "1.0 (7)", in: caches))
    }

    func testAnotherManifestVersionIsNotTrusted() throws {
        let caches = try makeCaches()
        _ = try kept(in: caches)
        let url = Map3DModelManifest.location(in: caches)
        var manifest = try PropertyListDecoder().decode(Map3DModelManifest.self, from: Data(contentsOf: url))
        XCTAssertEqual(manifest.version, Map3DModelManifest.currentVersion)
        XCTAssertEqual(manifest.build, "1.0 (7)")
        manifest.version += 1
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        try encoder.encode(manifest).write(to: url)
        XCTAssertNil(Map3DModelManifest.restore(build: "1.0 (7)", in: caches))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
    }

    /// Decision 2352: a manifest from before the cab cars' signs went
    /// (version 1, its pack with a list of them) is thrown away, not read
    /// and not a crash: the launch makes the pack anew.
    func testAManifestWithTheOldCabSignsIsMadeAnew() throws {
        let caches = try makeCaches()
        _ = try kept(in: caches)
        let url = Map3DModelManifest.location(in: caches)
        var root = try XCTUnwrap(PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        var pack = try XCTUnwrap(root["pack"] as? [String: Any])
        XCTAssertNil(pack["headSigns"])
        pack["headSigns"] = [String: Any]()
        root["pack"] = pack
        root["version"] = 1
        try PropertyListSerialization.data(fromPropertyList: root, format: .binary, options: 0).write(to: url)
        XCTAssertNil(Map3DModelManifest.restore(build: "1.0 (7)", in: caches))
        XCTAssertFalse(FileManager.default.fileExists(atPath: url.path))
        // Kept again, it is read again.
        _ = try kept(in: caches)
        XCTAssertNotNil(Map3DModelManifest.restore(build: "1.0 (7)", in: caches))
    }

    func testAFileOfAnotherLengthOrAMissingFileIsNotTrusted() throws {
        let caches = try makeCaches()
        let (_, file) = try kept(in: caches)
        let directory = caches.appendingPathComponent(Map3DModelManifest.modelsDirectory, isDirectory: true)
        let fileName = try XCTUnwrap(file.layout).name
        let url = directory.appendingPathComponent(fileName)
        // Longer than the manifest says (never shortened here: `file`
        // still maps it).
        let handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(repeating: 0, count: MemoryLayout<Map3DPackedVertex>.stride))
        try handle.close()
        XCTAssertNil(Map3DModelManifest.restore(build: "1.0 (7)", in: caches))
        // And with no file at all (the system cleared the caches).
        let other = try makeCaches()
        let (_, gone) = try kept(in: other)
        let goneName = try XCTUnwrap(gone.layout).name
        try FileManager.default.removeItem(at: other.appendingPathComponent(Map3DModelManifest.modelsDirectory, isDirectory: true)
            .appendingPathComponent(goneName))
        XCTAssertNil(Map3DModelManifest.restore(build: "1.0 (7)", in: other))
    }

    func testAManifestThatDoesNotFitItsPackIsNotTrusted() throws {
        let caches = try makeCaches()
        _ = try kept(in: caches)
        let url = Map3DModelManifest.location(in: caches)
        let saved = try PropertyListDecoder().decode(Map3DModelManifest.self, from: Data(contentsOf: url))
        // One model's vertices moved to its neighbour: the same file
        // length, but no longer each model's vertex count.
        var shifted = saved
        var offsets = saved.models.offsets
        offsets[1] += MemoryLayout<Map3DPackedVertex>.stride
        shifted.models = Map3DModelVertexFile.Layout(name: saved.models.name, offsets: offsets)
        XCTAssertNil(shifted.restored(build: "1.0 (7)", in: caches))
        // Door slots with no doors' file.
        var doors = saved
        doors.doorSlots = [0: 0]
        XCTAssertNil(doors.restored(build: "1.0 (7)", in: caches))
        XCTAssertNotNil(saved.restored(build: "1.0 (7)", in: caches))
    }

    func testALayoutOpensOnlyAFileOfItsOwnInItsDirectory() throws {
        let caches = try makeCaches()
        let (_, file) = try kept(in: caches)
        let directory = caches.appendingPathComponent(Map3DModelManifest.modelsDirectory, isDirectory: true)
        let layout = try XCTUnwrap(file.layout)
        XCTAssertEqual(layout.count, 3)
        XCTAssertEqual(layout.byteCount, file.byteCount)
        XCTAssertNotNil(Map3DModelVertexFile.kept(layout: layout, in: directory))
        let stride = MemoryLayout<Map3DPackedVertex>.stride
        for bad in [Map3DModelVertexFile.Layout(name: "../" + layout.name, offsets: layout.offsets),
                    Map3DModelVertexFile.Layout(name: Map3DModelManifest.fileName, offsets: layout.offsets),
                    Map3DModelVertexFile.Layout(name: layout.name, offsets: []),
                    Map3DModelVertexFile.Layout(name: layout.name, offsets: Array(layout.offsets.dropFirst())),
                    Map3DModelVertexFile.Layout(name: layout.name, offsets: [0, stride + 1, layout.byteCount]),
                    Map3DModelVertexFile.Layout(name: layout.name, offsets: [0, 2 * stride, stride, layout.byteCount]),
                    Map3DModelVertexFile.Layout(name: layout.name, offsets: layout.offsets + [layout.byteCount + stride])] {
            XCTAssertNil(Map3DModelVertexFile.kept(layout: bad, in: directory), "\(bad)")
        }
    }

    // MARK: - The smaller fixes

    func testTheShadeIsBakedTheSameTogetherAndApart() {
        // Three alike and one of another size, baked on every core at
        // once, many times over: each time the same as one by one.
        let models = [box("test-car", size: 3), box("test-cab", size: 2), box("test-car", size: 3), box("prop-crate", size: 1)]
        let apart = models.map { Map3DTrainOcclusion.baked($0).vertices }
        for _ in 0..<20 {
            XCTAssertEqual(Map3DTrainOcclusion.baked(models).map(\.vertices), apart)
        }
        XCTAssertEqual(Map3DTrainOcclusion.baked([]).count, 0)
    }

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testTheBakedShadesAreLetGoOfBeforeTheirBuffer() throws {
        let text = try source("Sources/GamePresentation/Map3DTrainOcclusion.swift")
        let allocated = try XCTUnwrap(text.range(of: "UnsafeMutableBufferPointer<[Float]>.allocate"))
        let after = text[allocated.upperBound...]
        let deinitialized = try XCTUnwrap(after.range(of: "results.deinitialize()"))
        let deallocated = try XCTUnwrap(after.range(of: "results.deallocate()"))
        XCTAssertLessThan(deinitialized.lowerBound, deallocated.lowerBound)
        XCTAssertFalse(text.contains("defer { results.deallocate() }"))
    }

    func testTheInkOutlineGuardsItsNormalAndTakesItsDerivativesBeforeDiscarding() throws {
        let text = try source("RailwayGameApp/Views/Map3D/Map3DShaders.metal")
        // No normalize() of a normal that may have no length.
        let ink = try XCTUnwrap(text.range(of: "map3dApplyIsometricInk(half3 finalColour"))
        let end = try XCTUnwrap(text.range(of: "\n}\n", range: ink.upperBound..<text.endIndex))
        let body = text[ink.upperBound..<end.lowerBound]
        XCTAssertFalse(body.contains("normalize(normal)"))
        XCTAssertTrue(body.contains("float normalLength = length(normal);"))
        XCTAssertTrue(body.contains("normalLength > 1e-5 ? normal / normalLength"))
        XCTAssertTrue(body.contains("dfdx(unitNormal)"))
        // Every discard is either held back while the ink look is on, or
        // comes after the fragment was shaded (its derivatives taken).
        XCTAssertTrue(text.contains("static inline bool map3dDiscardsBeforeShading(constant Map3DUniforms &uniforms)"))
        var early = 0, late = 0
        for line in text.split(separator: "\n") where line.contains("discard_fragment();") {
            let code = line.trimmingCharacters(in: .whitespaces)
            if code == "if (gone && map3dDiscardsBeforeShading(uniforms)) { discard_fragment(); }" {
                early += 1
            } else if code == "if (gone) { discard_fragment(); }" {
                late += 1
            } else {
                XCTFail("a discard before the outline's derivatives: \(code)")
            }
        }
        XCTAssertEqual(early, 5)
        XCTAssertEqual(late, 5)
    }

    func testBothMemoryWarningsLetGoOfTheSame() throws {
        let text = try source("RailwayGameApp/Views/Map3D/Map3DMetalView.swift")
        let helper = try XCTUnwrap(text.range(of: "private func relieveMemory() {"))
        let end = try XCTUnwrap(text.range(of: "\n    }\n", range: helper.upperBound..<text.endIndex))
        let body = text[helper.upperBound..<end.lowerBound]
        for released in ["load.relieve()", "releaseFacades(keepingDrawn: true)", "frameBuffers.release()", "propBatchCache.release()",
                         "cityKitBatchCache.release()", "Map3DSceneCache.shared.memoryRunsShort()", "onMemoryShort?()"] {
            XCTAssertTrue(body.contains(released), released)
        }
        // The system's warning and the view's own early one both go there,
        // and nothing else lets go of the per-frame buffers on its own.
        XCTAssertEqual(text.components(separatedBy: "relieveMemory()").count - 1, 3)
        XCTAssertEqual(text.components(separatedBy: "frameBuffers.release()").count - 1, 1)
    }

    func testAWeekOnlyBuildIsCancelledWhenMemoryRunsShort() throws {
        let text = try source("RailwayGameApp/Views/Map3D/Map3DSceneStreaming.swift")
        XCTAssertTrue(text.contains("if buildingWeeklyOnly, !buildingDone { building?.cancel() }"))
        XCTAssertTrue(text.contains("Map3DWeeklyRebuild.changedPoints(from: old.source.skyline, to: source.skyline)"))
        XCTAssertTrue(text.contains("Map3DWeeklyRebuild.uploadsAhead("))
        // The models are readied as soon as they are made, and a later
        // launch asks the manifest first.
        XCTAssertTrue(text.contains("if let restored = Map3DUploadedModels.restored() {"))
        XCTAssertTrue(text.contains("Map3DModelManifest.restore(build: cacheBuild, in: caches)"))
        XCTAssertTrue(text.contains("Map3DModelManifest.save(build: cacheBuild"))
        XCTAssertFalse(text.contains("private var pack: Map3DModelPack?\n    private var uploading"))
    }
}
