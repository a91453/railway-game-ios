import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1851: the Taiwan pack is read within fixed limits (a file too
/// large, grown, cut short or claiming more than it holds is refused with
/// its clue), and a train's appearance is found in tables made once with
/// the same answers as a search of the whole catalog. Made-up packs only.
final class OverlayMemoryAndAppearanceCacheTests: XCTestCase {
    private typealias Engine = TrainAppearanceOverrideEngine
    private typealias Registry = TrainAppearanceOverrideRegistry

    override func tearDown() {
        TaiwanOverlayPackStore.configure(enabled: false, pack: nil)
        super.tearDown()
    }

    // MARK: Packs

    private static let heights = TaiwanOverlayWriter.container(
        layer: .heights, chunks: [(id: 1, payload: TaiwanOverlayWriter.heightsChunk([(key: 7, storeys: 12), (key: 9, storeys: 3)]))])
    private static let names = TaiwanOverlayWriter.container(
        layer: .placeNames, chunks: [(id: 1, payload: TaiwanOverlayWriter.placesChunk([
            TaiwanOverlayPlace(kind: .sight, latitudeE6: 25_000_000, longitudeE6: 121_500_000, name: "合成景點"),
        ]))])

    private func folder(_ files: [String: [UInt8]]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("overlay-limits-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        for (name, bytes) in files { try Data(bytes).write(to: root.appendingPathComponent(name)) }
        return root
    }

    private func manifest(_ files: [String: [UInt8]], sizes: [String: Int64] = [:], roadLOD: String? = nil) throws -> [UInt8] {
        var hashes = files.mapValues { bytes in PrivateMapPack.hex(TaiwanOverlayCrypto.sha256(bytes)) }
        for name in sizes.keys where hashes[name] == nil { hashes[name] = String(repeating: "0", count: 64) }
        return Array(try JSONEncoder().encode(PrivateMapPackManifest(
            id: "taiwan-plus", formatVersion: 1, built: "2026-12-22",
            bytes: files.mapValues { bytes in Int64(bytes.count) }.merging(sizes) { _, new in new }, sha256: hashes, roadLOD: roadLOD)))
    }

    /// The pack in a fresh folder of `files`, its manifest (of `listing`,
    /// all of `files` when `nil`) as if signed.
    private func load(_ files: [String: [UInt8]], listing: [String: [UInt8]]? = nil, sizes: [String: Int64] = [:],
                      roadLOD: String? = nil) throws -> PrivateMapPack {
        PrivateMapPack.load(signedManifest: try manifest(listing ?? files, sizes: sizes, roadLOD: roadLOD),
                            from: try folder(files), trustedKeys: [])
    }

    private func assertRefused(_ pack: PrivateMapPack, _ clue: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(pack.clue, clue, file: file, line: line)
        XCTAssertNil(pack.manifest, file: file, line: line)
        XCTAssertEqual(pack.overlay, TaiwanOverlayPackStore.LoadedOverlay(clue: pack.clue), "nothing half read", file: file, line: line)
    }

    /// An empty file that says it is `size` bytes long (sparse: no disk).
    private func sparse(_ url: URL, size: Int) throws {
        XCTAssertTrue(FileManager.default.createFile(atPath: url.path, contents: nil))
        let handle = try FileHandle(forWritingTo: url)
        try handle.truncate(atOffset: UInt64(size))
        try handle.close()
    }

    func testAFileIsReadOnlyWithinItsLimit() throws {
        // Longer than one piece, and not a whole number of them.
        let bytes = (0..<200_001).map { index in UInt8(truncatingIfNeeded: index &* 31) }
        let root = try folder(["a": bytes, "empty": []])
        let url = root.appendingPathComponent("a")
        XCTAssertEqual(try PrivateMapPack.bytes(of: url, limit: bytes.count).get(), bytes)
        XCTAssertEqual(try PrivateMapPack.bytes(of: url, limit: .max).get(), bytes)
        XCTAssertEqual(PrivateMapPack.bytes(of: url, limit: bytes.count - 1), .failure(.tooLarge))
        XCTAssertEqual(PrivateMapPack.bytes(of: root.appendingPathComponent("empty"), limit: 0), .success([]))
        XCTAssertEqual(PrivateMapPack.bytes(of: root.appendingPathComponent("none"), limit: 10), .failure(.missing))
        XCTAssertEqual(PrivateMapPack.bytes(of: root, limit: 10), .failure(.missing), "a folder is no file")

        // A link's own size is small; what it leads to is held to the limit
        // as it is read, as a file that grows after its size is asked.
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url)
        XCTAssertEqual(PrivateMapPack.bytes(of: link, limit: 100_000), .failure(.tooLarge))
    }

    func testAHugeFileIsRefusedUnread() throws {
        // 8 GB each, but only on paper: reading one would take the memory.
        let huge = 8 * 1024 * 1024 * 1024
        for name in ["pack.json", "pack.sig"] {
            let root = try folder(name == "pack.sig" ? ["pack.json": try manifest([:])] : [:])
            try sparse(root.appendingPathComponent(name), size: huge)
            assertRefused(PrivateMapPack.load(from: root, trustedKeys: [[UInt8](repeating: 1, count: 32)]),
                          name == "pack.json" ? "pack.json: too large" : "pack.json: bad signature")
        }
        XCTAssertEqual(PrivateMapPack.load(from: try folder(["pack.json": try manifest([:])]),
                                           signature: Data(count: PrivateMapPack.maximumSignatureBytes + 1),
                                           trustedKeys: [[UInt8](repeating: 1, count: 32)]).clue, "pack.json: bad signature")

        // A listed layer: by its listed size, then by its size on disk.
        let root = try folder([:])
        try sparse(root.appendingPathComponent("names.twx"), size: huge)
        func listed(_ size: Int64) throws -> PrivateMapPack {
            PrivateMapPack.load(signedManifest: try manifest([:], sizes: ["names.twx": size]), from: root, trustedKeys: [])
        }
        assertRefused(try listed(Int64(huge)), "names.twx: too large")
        assertRefused(try listed(.max), "names.twx: too large")
        assertRefused(try listed(-1), "names.twx: too large")
        assertRefused(try listed(100), "names.twx: \(huge) bytes, not 100")

        // An unlisted layer with a signature of its own.
        try Data(count: 64).write(to: root.appendingPathComponent("names.twx.sig"))
        assertRefused(PrivateMapPack.load(signedManifest: try manifest([:]), from: root, trustedKeys: []), "names.twx: too large")
    }

    func testTheWholePackHasALimit() throws {
        let most = Int64(TaiwanOverlaySpec.maximumBytes)
        XCTAssertLessThanOrEqual(PrivateMapPack.layerFiles.count * TaiwanOverlaySpec.maximumBytes, PrivateMapPack.maximumPackBytes,
                                 "every layer at its most still fits")
        let layers = Dictionary(uniqueKeysWithValues: PrivateMapPack.layerFiles.map { file in (file.name, most) })
        // Within the limit: only then is the first file looked for.
        assertRefused(try load([:], sizes: layers), "heights.twx: missing")
        assertRefused(try load([:], sizes: layers.merging(["extra.bin": most]) { _, new in new }), "pack.json: files too large in all")
        let many = Dictionary(uniqueKeysWithValues: (0..<2_000).map { index in ("f\(index)", most) })
        assertRefused(try load([:], sizes: many), "pack.json: files too large in all")
    }

    func testAGoodPackReadsAsItsContainers() throws {
        let files = ["heights.twx": Self.heights, "names.twx": Self.names, "notes.bin": [1, 2, 3]]
        let pack = try load(files)
        XCTAssertNil(pack.clue)
        guard case .heights(let heights) = try TaiwanOverlayReader.read(Self.heights),
              case .placeNames(let names) = try TaiwanOverlayReader.read(Self.names) else { return XCTFail("fixtures") }
        XCTAssertEqual(pack.overlay, TaiwanOverlayPackStore.LoadedOverlay(heights: heights, placeNames: names))
        // A file nothing vouches for is left alone.
        XCTAssertEqual(try load(files, listing: ["names.twx": Self.names]).overlay,
                       TaiwanOverlayPackStore.LoadedOverlay(placeNames: names))
    }

    /// Layers are read as they are checked, but the clue is still the one
    /// of a whole check first: a file that is not as listed comes before a
    /// layer that does not read, and layers go in their own order.
    func testTheCluesKeepTheirOrder() throws {
        let junk = [UInt8](repeating: 7, count: 100)
        assertRefused(try load(["heights.twx": junk, "names.twx": Self.names]), "heights.twx: badMagic")
        assertRefused(try load(["heights.twx": junk], listing: ["heights.twx": junk, "names.twx": Self.names]), "names.twx: missing")
        assertRefused(try load(["heights.twx": junk, "zz.bin": [1]], listing: ["heights.twx": junk, "zz.bin": [2]]), "zz.bin: bad sha256")
        // By name the city sorts before the railway; by layer after it.
        assertRefused(try load(["meshes-city.twx": junk, "meshes-rail-corridor.twx": junk]), "meshes-rail-corridor.twx: badMagic")
        assertRefused(try load(["heights.twx": junk], roadLOD: PrivateMapPack.roadLODFile), "roads-lod.twx: missing")
    }

    /// A signature of a layer's own that is there but no good never passes
    /// for none.
    func testABadOwnSignatureIsNotSwallowed() throws {
        let listing = ["heights.twx": Self.heights]
        XCTAssertNil(try load(listing).clue)
        for length in [0, 64, PrivateMapPack.maximumSignatureBytes + 1] {
            let signature = [UInt8](repeating: 0, count: length)
            let files = listing.merging(["heights.twx.sig": signature]) { _, new in new }
            assertRefused(try load(files, listing: listing), "heights.twx: badSignature")
            assertRefused(try load(files), "heights.twx: badSignature")
        }
        let root = try folder(listing)
        try sparse(root.appendingPathComponent("heights.twx.sig"), size: TaiwanOverlaySpec.maximumBytes + 1)
        assertRefused(PrivateMapPack.load(signedManifest: try manifest(listing), from: root, trustedKeys: []), "heights.twx: badSignature")
        // A listed signature not as listed is told by its own name.
        let files = listing.merging(["heights.twx.sig": [1]]) { _, new in new }
        assertRefused(try load(files, listing: listing.merging(["heights.twx.sig": [2]]) { _, new in new }), "heights.twx.sig: bad sha256")
        // Signed on its own, but the layer itself is not there.
        assertRefused(try load(["names.twx.sig": [UInt8](repeating: 0, count: 64)], listing: [:]), "names.twx: missing")
    }

    /// A container whose counts claim far more than its bytes hold is
    /// refused before room is made for them.
    func testClaimedCountsAreHeldToTheBytes() throws {
        let claim = [UInt8](repeating: 0xFF, count: 4)
        for layer in TaiwanOverlayLayer.allCases {
            for body in [0, 1, 40, 200] {
                let file = TaiwanOverlayWriter.container(layer: layer, chunks: [(id: 1, payload: claim + [UInt8](repeating: 0, count: body))])
                XCTAssertThrowsError(try TaiwanOverlayReader.read(file), "\(layer) \(body)") { error in
                    XCTAssertEqual(error as? TaiwanOverlayError, .truncated(at: file.count - TaiwanOverlaySpec.checksumBytes))
                }
            }
            // The claim in a later chunk: the first chunk's fault comes first.
            let first = TaiwanOverlayWriter.container(layer: layer, chunks: [(id: 1, payload: [0, 0, 0, 0, 9]), (id: 2, payload: claim)])
            XCTAssertThrowsError(try TaiwanOverlayReader.read(first)) { error in
                XCTAssertEqual(error as? TaiwanOverlayError, .trailingBytes(1), "\(layer)")
            }
            // A chunk too short for its count.
            let short = TaiwanOverlayWriter.container(layer: layer, chunks: [(id: 1, payload: [0, 0])])
            XCTAssertThrowsError(try TaiwanOverlayReader.read(short), "\(layer)")
        }
        var index = Self.heights
        index.replaceSubrange(8..<12, with: claim)
        XCTAssertThrowsError(try TaiwanOverlayReader.read(index)) { error in
            XCTAssertEqual(error as? TaiwanOverlayError, .truncated(at: index.count))
        }
        XCTAssertThrowsError(try TaiwanOverlayReader.read([UInt8](repeating: 0, count: TaiwanOverlaySpec.maximumBytes + 1))) { error in
            XCTAssertEqual(error as? TaiwanOverlayError, .tooLarge(TaiwanOverlaySpec.maximumBytes + 1))
        }
    }

    // MARK: Road index

    private typealias RoadIndex = TaiwanOverlayPackStore.RoadLODIndex

    /// Roads of every tier and class, short ones and ones across many cells.
    private static func roads(_ count: Int, spanE6: Int32) -> [TaiwanOverlayRoadSegment] {
        var state: UInt64 = 0x1851
        func next(_ below: Int32) -> Int32 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int32(truncatingIfNeeded: (state >> 33) % UInt64(below))
        }
        return (0..<count).map { index in
            let latitude = 22_000_000 + next(2_000_000), longitude = 120_000_000 + next(1_000_000)
            return TaiwanOverlayRoadSegment(
                recordID: UInt32(index), lodTier: TaiwanOverlayRoadLODTier.allCases[index % 4],
                roadClass: TaiwanOverlayRoadClass.allCases[Int(next(12))],
                points: [TaiwanOverlayRoadPoint(latitudeE6: latitude, longitudeE6: longitude),
                         TaiwanOverlayRoadPoint(latitudeE6: latitude + next(spanE6), longitudeE6: longitude + next(spanE6))])
        }
    }

    func testTheRoadIndexIsBoundedAndAnswersTheSame() {
        let roads = Self.roads(1_200, spanE6: 700_000)
        let whole = RoadIndex(roads, maximumCellReferences: .max)
        XCTAssertGreaterThan(whole.cellReferences, 20_000)
        let boxes = [
            TaiwanOverlayGeoBounds(minLatitude: 22.5, maxLatitude: 22.52, minLongitude: 120.4, maxLongitude: 120.42),
            TaiwanOverlayGeoBounds(minLatitude: 23, maxLatitude: 23.3, minLongitude: 120.2, maxLongitude: 120.5),
            TaiwanOverlayGeoBounds(minLatitude: 21, maxLatitude: 26, minLongitude: 119, maxLongitude: 122),
            TaiwanOverlayGeoBounds(minLatitude: 25.9, maxLatitude: 26, minLongitude: 118, maxLongitude: 118.1),
        ]
        for limit in [0, 1, 500, 20_000] {
            let bounded = RoadIndex(roads, maximumCellReferences: limit)
            XCTAssertLessThanOrEqual(bounded.cellReferences, limit)
            for box in boxes {
                for tiers in [Set(TaiwanOverlayRoadLODTier.allCases), [.detail], [.island, .urban]] {
                    for budget in [3, 400, 60_000] {
                        XCTAssertEqual(bounded.query(in: box, tiers: tiers, triangleBudget: budget),
                                       whole.query(in: box, tiers: tiers, triangleBudget: budget), "\(limit) \(box) \(budget)")
                    }
                }
            }
        }
        // An everyday pack's short roads are all indexed.
        let short = RoadIndex(Self.roads(4_000, spanE6: 3_000))
        XCTAssertLessThan(short.cellReferences, 8_000)
        XCTAssertTrue(short.buckets.values.allSatisfy { bucket in bucket.overflow.isEmpty })
    }

    func testRoadsAcrossManyCellsStayWithinTheIndexLimit() {
        // 16 × 16 cells each: 2.56 million entries if every one were kept.
        let long = (0..<10_000).map { index in
            TaiwanOverlayRoadSegment(recordID: UInt32(index), lodTier: .island, roadClass: .freeway, points: [
                TaiwanOverlayRoadPoint(latitudeE6: 23_000_001, longitudeE6: 120_000_001),
                TaiwanOverlayRoadPoint(latitudeE6: 23_799_999, longitudeE6: 120_799_999),
            ])
        }
        let index = RoadIndex(long)
        XCTAssertLessThanOrEqual(index.cellReferences, RoadIndex.maximumCellReferences)
        XCTAssertGreaterThan(index.cellReferences, RoadIndex.maximumCellReferences - 256)
        let box = TaiwanOverlayGeoBounds(minLatitude: 23.4, maxLatitude: 23.41, minLongitude: 120.4, maxLongitude: 120.41)
        XCTAssertEqual(index.query(in: box, tiers: [.island], triangleBudget: .max).map(\.recordID), long.map(\.recordID))
    }

    // MARK: Appearances

    /// Before decision 1851: every line's descriptor, then a search.
    private func searchedKey(for line: LineID, in world: GameWorld, region: IAPRegion?, preferences: TrainAppearancePreferenceSnapshot,
                             entitlement: TrainAppearanceEntitlementContext) -> String? {
        guard let target = Engine.lineTargets(in: world, region: region)[line],
              let stored = preferences.overrideID(for: line),
              let option = Registry.catalog.first(where: { option in option.id == stored }) else { return nil }
        let verdict = Engine.evaluateOption(option, for: target, entitlement: entitlement,
                                            acquiredRealLineIDs: Engine.acquiredRealLineIDs(in: world))
        return verdict.isAllowed ? option.trainSetKey : nil
    }

    /// The catalog in storage of its own, so nothing prebuilt is used.
    private static let copiedCatalog: [TrainAppearanceOption] = Registry.catalog.map { option in option }

    private func sampleWorld() throws -> (world: GameWorld, custom: [LineID], bought: LineID, trainless: LineID) {
        var world = try makeWorld(width: 8_192, height: 4_096, balance: 1_000_000_000, speed: .normal)
        let track = TestLine(tiles: 7, row: 1)
        try track.build(in: &world)
        let alpha = try track.buildStation(named: "Alpha", beside: 1, at: 0, in: &world)
        let beta = try track.buildStation(named: "Beta", beside: 3, at: 0, in: &world)
        let bought = try world.createLine(named: "Bought", stops: [alpha, beta]).id
        let acquired = Registry.catalog.enumerated().filter { $0.offset % 2 == 0 }.map(\.element.sourceRealLineID)
        for realLine in Set(acquired).sorted() {
            world.acquisitions.append(LineAcquisition(realLine: realLine, line: bought, day: 0, value: .zero))
        }
        var custom: [LineID] = []
        // The standard car, then every type, whatever track it would need:
        // set once all are assigned, as such a train could not be.
        let types = [nil] + TrainType.allCases.map(Optional.some)
        for index in types.indices {
            let line = try world.createLine(named: "Custom \(index)", stops: [alpha, beta]).id
            try world.assignTrain(try world.purchaseTrain(named: "T\(index)").id, to: line)
            custom.append(line)
        }
        let trainless = try world.createLine(named: "Trainless", stops: [alpha, beta]).id
        for (line, type) in zip(custom, types) {
            let train = try XCTUnwrap(world.line(id: line)?.assignedTrains.first)
            let at = try XCTUnwrap(world.trains.firstIndex { $0.id == train })
            world.trains[at].type = type
        }
        return (world, custom, bought, trainless)
    }

    func testEveryAppearanceResolvesAsASearchOfTheCatalogDoes() throws {
        let (world, custom, bought, trainless) = try sampleWorld()
        XCTAssertEqual(custom.count, TrainType.allCases.count + 1)
        let lines = custom + [bought, trainless, LineID(rawValue: 9_999)]
        let regions: [IAPRegion?] = [nil] + IAPRegion.allCases
        let entitlements = [TrainAppearanceEntitlementContext.allRegionsUnlocked(), .unselectedFirstLaunch]
            + IAPRegion.allCases.map { region in .freeStarter(region, hasRevocation: region == .taiwan) }
        let ids = Registry.catalog.map(\.id)
        XCTAssertGreaterThanOrEqual(ids.count, 55)
        // Ids at the edges: none, blank, another case, padded, a part of
        // one, one and more, retired, a set key and a display key.
        let first = try XCTUnwrap(Registry.catalog.first)
        let edges = ["", " ", first.id.uppercased(), " \(first.id) ", String(first.id.dropLast()), first.id + ".x", "tw.retired.none",
                     first.trainSetKey, first.displayKey]
        var drawn: Set<String> = []
        for id in ids + edges {
            let preferences = TrainAppearancePreferenceSnapshot(
                overridesByLineKey: Dictionary(uniqueKeysWithValues: lines.map { line in (String(line.rawValue), id) }))
            for region in regions {
                for entitlement in entitlements {
                    for line in lines {
                        let key = Engine.resolvedTrainSetKey(for: line, in: world, region: region, preferences: preferences, entitlement: entitlement)
                        XCTAssertEqual(key, searchedKey(for: line, in: world, region: region, preferences: preferences, entitlement: entitlement),
                                       "\(id) on \(line)")
                        if let key { drawn.insert(key) }
                    }
                }
            }
        }
        XCTAssertEqual(drawn, Set(Registry.catalog.map(\.trainSetKey)), "every appearance is drawn somewhere")
        XCTAssertNil(Engine.resolvedTrainSetKey(for: custom[0], in: world, region: .taiwan, preferences: .empty, entitlement: .allRegionsUnlocked()))
    }

    func testThePrebuiltTablesAnswerAsACopyOfTheCatalog() throws {
        let copy = Self.copiedCatalog
        XCTAssertEqual(copy, Registry.catalog)
        XCTAssertEqual(Registry.catalogByID.count, Registry.catalog.count, "no id twice")
        for option in Registry.catalog { XCTAssertEqual(Registry.catalogByID[option.id], option) }
        let (world, custom, bought, _) = try sampleWorld()
        let acquired = Engine.acquiredRealLineIDs(in: world)
        for region in [nil] + IAPRegion.allCases.map(Optional.some) {
            let targets = Engine.lineTargets(in: world, region: region)
            for entitlement in [TrainAppearanceEntitlementContext.allRegionsUnlocked(), .freeStarter(.taiwan), .freeStarter(.hongKong, hasRevocation: true)] {
                for (index, line) in (custom + [bought]).enumerated() {
                    let target = try XCTUnwrap(targets[line])
                    XCTAssertEqual(Engine.lineTarget(for: line, in: world, region: region), target)
                    let chosen = TrainAppearancePreferenceSnapshot(overrides: [line: copy[(index * 7) % copy.count].id])
                    XCTAssertEqual(
                        Engine.menuSnapshot(for: target, preferences: chosen, entitlement: entitlement, acquiredRealLineIDs: acquired),
                        Engine.menuSnapshot(for: target, preferences: chosen, entitlement: entitlement, acquiredRealLineIDs: acquired, catalog: copy))
                    XCTAssertEqual(
                        Engine.sanitizedPreferences(chosen, currentRegion: region, entitlement: entitlement, acquiredRealLineIDs: acquired),
                        Engine.sanitizedPreferences(chosen, currentRegion: region, entitlement: entitlement, acquiredRealLineIDs: acquired, catalog: copy))
                    XCTAssertEqual(
                        Engine.applyOverride(appearanceID: copy[(index * 3) % copy.count].id, to: target, in: chosen, entitlement: entitlement, acquiredRealLineIDs: acquired),
                        Engine.applyOverride(appearanceID: copy[(index * 3) % copy.count].id, to: target, in: chosen, entitlement: entitlement, acquiredRealLineIDs: acquired,
                                             catalog: copy))
                }
            }
        }
        // A catalog of the caller's own is still the one asked.
        let last = try XCTUnwrap(copy.last)
        let preferences = TrainAppearancePreferenceSnapshot(overrides: [custom[0]: last.id])
        XCTAssertNil(Engine.resolvedTrainSetKey(for: custom[0], in: world, region: last.region, preferences: preferences,
                                                entitlement: .allRegionsUnlocked(), catalog: Array(copy.dropLast())))
        XCTAssertNil(Engine.resolvedTrainSetKey(for: custom[0], in: world, region: last.region, preferences: preferences,
                                                entitlement: .allRegionsUnlocked(), catalog: []))
    }
}
