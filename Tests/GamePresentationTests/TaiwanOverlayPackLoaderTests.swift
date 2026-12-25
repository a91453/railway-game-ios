#if canImport(CryptoKit)
import CryptoKit
#endif
import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1785: the Taiwan extra pack at run time: the `.twx` file
/// check, the signed `pack.json`, the four layers, the switch (off by
/// default) and where the layers reach the map. Made-up boxes, made-up
/// names and round made-up coordinates only; the signatures are RFC 8032
/// TEST 1's public test key's, made once with CryptoKit, so Linux checks
/// them too.
final class TaiwanOverlayPackLoaderTests: XCTestCase {
    override func tearDown() {
        TaiwanOverlayPackStore.configure(enabled: false, pack: nil)
        super.tearDown()
    }

    // MARK: Fixtures (all synthetic)

    private static func hex(_ text: String) -> [UInt8] {
        var out: [UInt8] = []
        var index = text.startIndex
        while index < text.endIndex {
            let next = text.index(index, offsetBy: 2)
            out.append(UInt8(text[index..<next], radix: 16) ?? 0)
            index = next
        }
        return out
    }

    /// RFC 8032 §7.1 TEST 1's public key, and TEST 2's (another key).
    private static let testKey = hex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
    private static let otherKey = hex("3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c")

    /// A 20 × 20 × 30 m box round the origin: walls palette 0, roof 1.
    private static let box: [UInt8] = {
        let corners: [(x: Int16, y: Int16)] = [(-1000, -1000), (1000, -1000), (1000, 1000), (-1000, 1000)]
        let vertices = corners.map { corner in (x: corner.x, y: corner.y, z: UInt16(0)) }
            + corners.map { corner in (x: corner.x, y: corner.y, z: UInt16(3000)) }
        var triangles: [(a: UInt16, b: UInt16, c: UInt16, paint: UInt8)] = []
        for side in 0..<4 {
            let a = UInt16(side), b = UInt16((side + 1) % 4)
            triangles.append((a, b, b + 4, 0))
            triangles.append((a, b + 4, a + 4, 0))
        }
        triangles.append((4, 5, 6, 1))
        triangles.append((4, 6, 7, 1))
        return TaiwanOverlayWriter.mesh(vertices: vertices, triangles: triangles)
    }()

    /// The box's far version: a pyramid on the same plan.
    private static let pyramid: [UInt8] = TaiwanOverlayWriter.mesh(
        vertices: [(-1000, -1000, 0), (1000, -1000, 0), (1000, 1000, 0), (-1000, 1000, 0), (0, 0, 3000)],
        triangles: [(0, 1, 4, 0), (1, 2, 4, 0), (2, 3, 4, 1), (3, 0, 4, 1)])

    private static func boxMesh(id: UInt32, station: UInt32? = nil, far: [UInt8]? = pyramid) -> TaiwanOverlayMesh {
        TaiwanOverlayMesh(recordID: id, latitudeE6: 25_000_000, longitudeE6: 121_500_000, stationKey: station,
                          palette: [Map3DPalette.concrete, Map3DPalette.roof], near: box, far: far)
    }

    private static let studioStation = TaiwanOverlaySpec.stationKey(Map3DStudioStation.yuli.rawValue)
    private static let freshStation = TaiwanOverlaySpec.stationKey("station-test-0001")

    private static let heightEntries: [(key: UInt64, storeys: UInt8)] = [
        (TaiwanOverlayHeights.key(tileX: 54_000, tileY: 28_000, index: 1), 12),
        (TaiwanOverlayHeights.key(tileX: 54_000, tileY: 28_000, index: 2), 25),
        (TaiwanOverlayHeights.key(tileX: 54_000, tileY: 28_001, index: 0), 7),
    ]

    private static let railMeshes = [boxMesh(id: 10, far: nil), boxMesh(id: 11, station: studioStation, far: nil),
                                     boxMesh(id: 12, station: freshStation)]

    private static let cityMeshes: [TaiwanOverlayMesh] = {
        var glassy = boxMesh(id: 5)
        glassy.palette = [Map3DPalette.paneSky, Map3DPalette.cityRoofs[0].color]
        glassy.glass = [0]
        return [boxMesh(id: 4), glassy]
    }()

    private static let places = [
        TaiwanOverlayPlace(kind: .sight, latitudeE6: 25_000_000, longitudeE6: 121_500_000, name: "合成景點甲"),
        TaiwanOverlayPlace(kind: .temple, latitudeE6: 25_001_000, longitudeE6: 121_500_000, name: "Test Temple B"),
        TaiwanOverlayPlace(kind: .school, latitudeE6: 25_010_000, longitudeE6: 121_510_000, name: "測試學校"),
    ]

    /// The four layers' files, by name.
    private static let layerFiles: [String: [UInt8]] = [
        "heights.twx": TaiwanOverlayWriter.container(
            layer: .heights, chunks: [(id: 1, payload: TaiwanOverlayWriter.heightsChunk(heightEntries))]),
        "meshes-rail-corridor.twx": TaiwanOverlayWriter.container(
            layer: .railCorridor, chunks: [(id: 1, payload: TaiwanOverlayWriter.meshChunk(railMeshes))]),
        "meshes-city.twx": TaiwanOverlayWriter.container(
            layer: .cityLandmarks, chunks: [(id: 1, payload: TaiwanOverlayWriter.meshChunk(cityMeshes))]),
        "names.twx": TaiwanOverlayWriter.container(
            layer: .placeNames, chunks: [(id: 1, payload: TaiwanOverlayWriter.placesChunk(places))]),
    ]

    private static let records = ["heights.twx": 3, "meshes-city.twx": 2, "meshes-rail-corridor.twx": 3, "names.twx": 3]

    /// `pack.json` as the builder writes it: keys sorted, no spaces.
    private static func manifestText(id: String = "taiwan-plus", sizes: [String: Int], hashes: [String: String],
                                     records: [String: Int]) -> String {
        func object<V>(_ values: [String: V], _ text: (V) -> String) -> String {
            "{" + values.keys.sorted().map { name in "\"\(name)\":" + text(values[name]!) }.joined(separator: ",") + "}"
        }
        return "{\"built\":\"2026-12-15\",\"bytes\":" + object(sizes) { size in String(size) }
            + ",\"formatVersion\":1,\"id\":\"\(id)\",\"records\":" + object(records) { count in String(count) }
            + ",\"sha256\":" + object(hashes) { hash in "\"\(hash)\"" } + "}"
    }

    private static let goodManifest = Array(manifestText(
        sizes: layerFiles.mapValues { file in file.count },
        hashes: layerFiles.mapValues { file in PrivateMapPack.hex(TaiwanOverlayCrypto.sha256(file)) },
        records: records).utf8)
    /// Lists no file: each layer then needs a signature of its own.
    private static let emptyManifest = Array(manifestText(sizes: [:], hashes: [:], records: [:]).utf8)
    private static let wrongIDManifest = Array(manifestText(id: "taiwan-minus", sizes: [:], hashes: [:], records: [:]).utf8)
    private static let oversizeManifest = Array(manifestText(
        sizes: ["meshes-city.twx": TaiwanOverlaySpec.maximumBytes + 1],
        hashes: ["meshes-city.twx": String(repeating: "0", count: 64)], records: [:]).utf8)

    /// The SHA-256 of `goodManifest`: when a fixture above changes, this
    /// and its signature are made again (`testPinnedManifestsAreAsSigned`).
    private static let goodManifestHash = "c23a3321f72f4f3c0c4187d6610db2d1b815d167346251f2deb7411fd332b360"

    // Each manifest signed with TEST 1's secret key (CryptoKit, once).
    private static let goodSignature = hex(
        "2458db7de54e11042c647b6e4894b8962f0637683b114ddd58f82a166ab685de2ac7aaf6753fcf9bc6161556453a8dee24db6dfe7387ae419b89ee8513d08704")
    private static let emptySignature = hex(
        "596c4e0cec2d9e99bb33660283a782d261f030c46171ff30ba618aeeaeb5c3d8996223bcc564d313973b4df77c04a8cc203849bd8808b2f04b134f3799d6a606")
    private static let wrongIDSignature = hex(
        "1ebcd6877c1cbfe1535ad3c322273290e01189c7e9dbdc0efa0410a9ec0acda6a5c5a094a60905dafe7b55f761b2d70580b1609ca4ec12a1a46388dfa2580b08")
    private static let oversizeSignature = hex(
        "04d6647c15e031997269421b5bfc81ef756fddbe3b4d35da39134af5f8a2ba93af9074599a4c6e28f68d1b88e41a3b3c57eb810b6276fd7aea6e74bc70006804")
    /// The heights file signed with the same key (decision 1573's tests').
    private static let heightsSignature = hex(
        "ad559301e887dd87b76d3c5bfa10a0b68a3c7a64155b706f8962514c6ec0d4be06cf39fd7485c84ccc82c0f139915248f173f83d98653cd8243c4cc7b543b80d")

    /// A fresh folder with `files`, removed after the test.
    private func folder(_ files: [String: [UInt8]]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tw-plus-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        for (name, bytes) in files { try Data(bytes).write(to: root.appendingPathComponent(name)) }
        return root
    }

    private func goodPack(extra: [String: [UInt8]] = [:]) throws -> URL {
        var files = Self.layerFiles
        files["pack.json"] = Self.goodManifest
        files["pack.sig"] = Self.goodSignature
        files.merge(extra) { _, new in new }
        return try folder(files)
    }

    private func assertRefused(_ pack: PrivateMapPack, _ clue: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertNil(pack.manifest, file: file, line: line)
        XCTAssertTrue(pack.overlay.isEmpty, file: file, line: line)
        XCTAssertNil(pack.overlay.heights, file: file, line: line)
        XCTAssertTrue(pack.clue?.contains(clue) ?? false, "\(pack.clue ?? "no clue"), not \(clue)", file: file, line: line)
    }

    // MARK: The file check

    func testATwxFileIsCheckedWhole() {
        let good = Data(Self.layerFiles["heights.twx"]!)
        for name in ["heights.twx", "meshes-rail-corridor.twx", "meshes-city.twx", "names.twx"] {
            XCTAssertNil(MapPackFileCheck.problem(name: name, data: Data(Self.layerFiles[name]!)), name)
        }
        XCTAssertNil(MapPackFileCheck.problem(name: "HEIGHTS.TWX", data: good))
        func refused(_ data: Data, _ why: String, file: StaticString = #filePath, line: UInt = #line) {
            let problem = MapPackFileCheck.problem(name: "heights.twx", data: data)
            XCTAssertEqual(problem.map { found in found.hasPrefix("bad twx") }, true, problem ?? "none", file: file, line: line)
            XCTAssertTrue(problem?.contains(why) ?? false, problem ?? "none", file: file, line: line)
        }
        for length in [1, 12, 43] { refused(good.prefix(length), "header") }
        refused(good.dropLast(), "checksum")
        refused(good + Data([0]), "checksum")
        for index in [12, 20, 30, good.count - 33, good.count - 1] {
            var flipped = good
            flipped[index] ^= 0x01
            refused(flipped, "checksum")
        }
        var magic = good
        magic[0] = UInt8(ascii: "X")
        refused(magic, "header")
        var version = good
        version[4] = 2
        refused(version, "header")
        for layer: UInt8 in [0, 6, 0xFF] {
            var bad = good
            bad[6] = layer
            refused(bad, "header")
        }
        var flags = good
        flags[7] = 1
        refused(flags, "header")
        var index = good
        index[11] = 0x7F
        refused(index, "header")
        refused(Data(count: TaiwanOverlaySpec.maximumBytes + 1), "size")
        XCTAssertEqual(MapPackFileCheck.problem(name: "heights.twx", data: Data()), "empty")
    }

    // MARK: Loading

    func testPinnedManifestsAreAsSigned() {
        XCTAssertEqual(PrivateMapPack.hex(TaiwanOverlayCrypto.sha256(Self.goodManifest)), Self.goodManifestHash,
                       "a fixture changed: make goodManifest's signature again")
        for (manifest, signature) in [(Self.goodManifest, Self.goodSignature), (Self.emptyManifest, Self.emptySignature),
                                      (Self.wrongIDManifest, Self.wrongIDSignature), (Self.oversizeManifest, Self.oversizeSignature)] {
            XCTAssertTrue(TaiwanOverlayCrypto.ed25519Verify(signature: signature, message: manifest, publicKey: Self.testKey),
                          String(decoding: manifest, as: UTF8.self))
        }
    }

    func testASignedPackLoadsItsFourLayers() throws {
        let root = try goodPack()
        let pack = PrivateMapPack.load(from: root, trustedKeys: [Self.otherKey, Self.testKey])
        XCTAssertNil(pack.clue)
        XCTAssertEqual(pack.manifest?.id, ExtraMapPack.taiwanPlus.rawValue)
        XCTAssertEqual(pack.manifest?.records, Self.records)
        XCTAssertEqual(pack.overlay.heights?.keys, Self.heightEntries.map(\.key))
        XCTAssertEqual(pack.overlay.heights?.storeys, Self.heightEntries.map(\.storeys))
        XCTAssertEqual(pack.overlay.railCorridor, Self.railMeshes)
        XCTAssertEqual(pack.overlay.cityLandmarks, Self.cityMeshes)
        XCTAssertEqual(pack.overlay.placeNames, Self.places)
        // The signature given rather than read beside it.
        let given = try folder(Self.layerFiles.merging(["pack.json": Self.goodManifest]) { _, new in new })
        XCTAssertEqual(PrivateMapPack.load(from: given, signature: Data(Self.goodSignature), trustedKeys: [Self.testKey]), pack)

        XCTAssertEqual(ExtraMapPack.taiwanPlus.assetPackID, "mappack-taiwan-plus")
        XCTAssertEqual(ExtraMapPack.taiwanPlus.folder, "taiwan-plus")
    }

    func testALayerThePackLacksIsEmpty() throws {
        // Signed on its own, a layer pack.json does not list is read; a
        // file nothing vouches for is not.
        let root = try folder(["pack.json": Self.emptyManifest, "pack.sig": Self.emptySignature,
                               "heights.twx": Self.layerFiles["heights.twx"]!, "heights.twx.sig": Self.heightsSignature,
                               "names.twx": Self.layerFiles["names.twx"]!])
        let pack = PrivateMapPack.load(from: root, trustedKeys: [Self.testKey])
        XCTAssertNil(pack.clue)
        XCTAssertEqual(pack.overlay.heights?.keys, Self.heightEntries.map(\.key))
        XCTAssertEqual(pack.overlay.placeNames, [])
        XCTAssertEqual(pack.overlay.railCorridor, [])
        XCTAssertEqual(pack.overlay.cityLandmarks, [])
        // A layer's own signature by a key not trusted: the whole pack is refused.
        let otherSigned = try folder(["pack.json": Self.emptyManifest, "pack.sig": Self.emptySignature,
                                      "heights.twx": Array(Self.layerFiles["heights.twx"]!.dropLast()) + [0],
                                      "heights.twx.sig": Self.heightsSignature])
        assertRefused(PrivateMapPack.load(from: otherSigned, trustedKeys: [Self.testKey]), "heights.twx")
    }

    func testEveryFailureLeavesThePackEmpty() throws {
        let root = try goodPack()
        // No key shipped yet: nothing loads.
        XCTAssertTrue(TaiwanOverlayReader.trustedKeys.isEmpty)
        assertRefused(PrivateMapPack.load(from: root), "no trusted key")
        assertRefused(PrivateMapPack.load(from: root, trustedKeys: []), "no trusted key")
        assertRefused(PrivateMapPack.load(from: root, trustedKeys: [Self.otherKey]), "bad signature")
        var badSignature = Self.goodSignature
        badSignature[3] ^= 0x10
        assertRefused(PrivateMapPack.load(from: root, signature: Data(badSignature), trustedKeys: [Self.testKey]), "bad signature")
        assertRefused(PrivateMapPack.load(from: root, signature: Data(Self.goodSignature.dropLast()), trustedKeys: [Self.testKey]),
                      "bad signature")
        assertRefused(PrivateMapPack.load(from: root, trustedKeys: [Self.testKey], expectedFormatVersion: 2), "format")

        // pack.json changed by one byte.
        var tampered = Self.goodManifest
        tampered[tampered.count - 3] ^= 0x01
        assertRefused(PrivateMapPack.load(from: try goodPack(extra: ["pack.json": tampered]), trustedKeys: [Self.testKey]),
                      "bad signature")
        // No pack.json, no pack.sig, or oversized pack.sig.
        let bare = try folder(Self.layerFiles)
        assertRefused(PrivateMapPack.load(from: bare, trustedKeys: [Self.testKey]), "pack.json: missing")
        let unsigned = try folder(Self.layerFiles.merging(["pack.json": Self.goodManifest]) { _, new in new })
        assertRefused(PrivateMapPack.load(from: unsigned, trustedKeys: [Self.testKey]), "pack.sig: missing")
        let hugeSig = try goodPack(extra: ["pack.sig": [UInt8](repeating: 0, count: PrivateMapPack.maximumSignatureBytes + 1)])
        assertRefused(PrivateMapPack.load(from: hugeSig, trustedKeys: [Self.testKey]), "bad signature")
        // Another pack's id.
        let other = try folder(["pack.json": Self.wrongIDManifest, "pack.sig": Self.wrongIDSignature])
        assertRefused(PrivateMapPack.load(from: other, trustedKeys: [Self.testKey]), "id taiwan-minus")

        // A file of the right size but other bytes.
        var city = Self.layerFiles["meshes-city.twx"]!
        city[40] ^= 0x01
        assertRefused(PrivateMapPack.load(from: try goodPack(extra: ["meshes-city.twx": city]), trustedKeys: [Self.testKey]),
                      "meshes-city.twx: bad sha256")
        // A file cut short or grown.
        assertRefused(PrivateMapPack.load(from: try goodPack(extra: ["names.twx": Array(Self.layerFiles["names.twx"]!.dropLast())]),
                                          trustedKeys: [Self.testKey]), "names.twx: ")
        assertRefused(PrivateMapPack.load(from: try goodPack(extra: ["names.twx": Self.layerFiles["names.twx"]! + [0]]),
                                          trustedKeys: [Self.testKey]), "names.twx: ")
        // A file it lists missing.
        let missing = try goodPack()
        try FileManager.default.removeItem(at: missing.appendingPathComponent("meshes-rail-corridor.twx"))
        assertRefused(PrivateMapPack.load(from: missing, trustedKeys: [Self.testKey]), "meshes-rail-corridor.twx: missing")

        // Listed over 12 MiB: refused before it is read.
        let large = try folder(["pack.json": Self.oversizeManifest, "pack.sig": Self.oversizeSignature])
        let handle = try FileHandle(forWritingTo: {
            let url = large.appendingPathComponent("meshes-city.twx")
            _ = FileManager.default.createFile(atPath: url.path, contents: nil)
            return url
        }())
        try handle.truncate(atOffset: UInt64(TaiwanOverlaySpec.maximumBytes + 1))
        try handle.close()
        assertRefused(PrivateMapPack.load(from: large, trustedKeys: [Self.testKey]), "meshes-city.twx: too large")
    }

    #if canImport(CryptoKit)
    /// Packs signed with a fresh key: names outside the folder and a
    /// broken layer vouched for by its hash are refused too.
    func testCryptoKitSignedPacks() throws {
        let key = Curve25519.Signing.PrivateKey()
        let publicKey = Array(key.publicKey.rawRepresentation)
        func pack(_ files: [String: [UInt8]], listing: [String: [UInt8]]) throws -> PrivateMapPack {
            let manifest = Array(Self.manifestText(sizes: listing.mapValues { bytes in bytes.count },
                                                   hashes: listing.mapValues { bytes in PrivateMapPack.hex(TaiwanOverlayCrypto.sha256(bytes)) },
                                                   records: [:]).utf8)
            var all = files
            all["pack.json"] = manifest
            all["pack.sig"] = Array(try key.signature(for: manifest))
            return PrivateMapPack.load(from: try folder(all), trustedKeys: [publicKey])
        }
        let names = ["names.twx": Self.layerFiles["names.twx"]!]
        XCTAssertEqual(try pack(names, listing: names).overlay.placeNames, Self.places)
        assertRefused(try pack(names, listing: ["../names.twx": Self.layerFiles["names.twx"]!]), "not a pack file name")
        // Whole and as listed, but no container of its layer: refused.
        let wrongLayer = ["names.twx": Self.layerFiles["heights.twx"]!]
        assertRefused(try pack(wrongLayer, listing: wrongLayer), "names.twx: wrongLayer")
        let junk = ["meshes-city.twx": [UInt8](repeating: 7, count: 100)]
        assertRefused(try pack(junk, listing: junk), "meshes-city.twx: badMagic")

        // Each fixture signature above, made again: run with
        // TW_PLUS_PRINT_SIGNATURES=1 when a fixture changes.
        guard ProcessInfo.processInfo.environment["TW_PLUS_PRINT_SIGNATURES"] == "1" else { return }
        let testSecret = try Curve25519.Signing.PrivateKey(
            rawRepresentation: Self.hex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60"))
        XCTAssertEqual(Array(testSecret.publicKey.rawRepresentation), Self.testKey)
        print("goodManifestHash", PrivateMapPack.hex(TaiwanOverlayCrypto.sha256(Self.goodManifest)))
        for (name, manifest) in [("good", Self.goodManifest), ("empty", Self.emptyManifest),
                                 ("wrongID", Self.wrongIDManifest), ("oversize", Self.oversizeManifest)] {
            print(name + "Signature", PrivateMapPack.hex(Array(try testSecret.signature(for: manifest))))
        }
    }
    #endif

    // MARK: The switch

    func testOffByDefaultAndOffAnswersNothing() throws {
        XCTAssertFalse(TaiwanOverlayPackStore.isEnabled)
        XCTAssertNil(TaiwanOverlayPackStore.activeHeights)
        XCTAssertEqual(TaiwanOverlayPackStore.activePlaces, [])
        XCTAssertEqual(TaiwanOverlayPackStore.activeLandmarks, [])
        XCTAssertTrue(TaiwanOverlayPackStore.activeLandmarkRegistrations().isEmpty)

        let loaded = PrivateMapPack.load(from: try goodPack(), trustedKeys: [Self.testKey]).overlay
        let before = TaiwanOverlayPackStore.changes
        TaiwanOverlayPackStore.configure(enabled: false, pack: loaded)
        XCTAssertEqual(TaiwanOverlayPackStore.loadedPack, loaded)
        XCTAssertEqual(TaiwanOverlayPackStore.changes, before, "a pack kept off changes nothing drawn")
        XCTAssertNil(TaiwanOverlayPackStore.activeHeights)
        XCTAssertEqual(TaiwanOverlayPackStore.activePlaces, [])
        XCTAssertEqual(TaiwanOverlayPackStore.activeLandmarks, [])
        XCTAssertTrue(TaiwanOverlayPackStore.activeLandmarkRegistrations().isEmpty)

        TaiwanOverlayPackStore.configure(enabled: true, pack: loaded)
        XCTAssertEqual(TaiwanOverlayPackStore.changes, before + 1)
        XCTAssertEqual(TaiwanOverlayPackStore.activeHeights, loaded.heights)
        XCTAssertEqual(TaiwanOverlayPackStore.activePlaces, Self.places)
        TaiwanOverlayPackStore.configure(enabled: true, pack: nil)
        XCTAssertNil(TaiwanOverlayPackStore.activeHeights)
        XCTAssertTrue(TaiwanOverlayPackStore.activeLandmarkRegistrations().isEmpty)
    }

    func testOnTheMeshesAreLandmarksAndStudioStationsWin() throws {
        let loaded = PrivateMapPack.load(from: try goodPack(), trustedKeys: [Self.testKey]).overlay
        TaiwanOverlayPackStore.configure(enabled: true, pack: loaded)
        XCTAssertEqual(TaiwanOverlayPackStore.activeLandmarks.map(\.recordID), [10, 12, 4, 5])
        let landmarks = TaiwanOverlayPackStore.activeLandmarkRegistrations()
        XCTAssertEqual(landmarks.map(\.id), ["taiwan-plus-rail-10", "taiwan-plus-rail-12", "taiwan-plus-city-4", "taiwan-plus-city-5"])
        for landmark in landmarks {
            XCTAssertEqual(landmark.map, "taiwan")
            XCTAssertEqual(landmark.latitude, 25, accuracy: 1e-9)
            XCTAssertEqual(landmark.longitude, 121.5, accuracy: 1e-9)
            XCTAssertTrue(landmark.encoded.isEmpty, "bytes, not base64")
            XCTAssertEqual(landmark.size.x, 20, accuracy: 0.01)
            XCTAssertEqual(landmark.size.y, 20, accuracy: 0.01)
            XCTAssertEqual(landmark.size.z, 30, accuracy: 0.01)
            let near = landmark.model(full: true), far = landmark.model(full: false)
            XCTAssertEqual(near.indices.count, 10 * 3, landmark.id)
            XCTAssertTrue(near.full)
            XCTAssertFalse(far.full)
            XCTAssertTrue(TaiwanOverlaySpec.allowedColours.isSuperset(of: Set(near.vertices.map(\.color))), landmark.id)
        }
        // No far model: the near one far away too; else the pyramid.
        XCTAssertEqual(landmarks[0].model(full: false).indices.count, 10 * 3)
        XCTAssertEqual(landmarks[1].model(full: false).indices.count, 4 * 3)
        XCTAssertEqual(landmarks[3].glass, [0])
        // The same mesh as the registry's own encoding reads.
        let encoded = Map3DLandmarkRegistration(
            id: "x", map: "taiwan", latitude: 25, longitude: 121.5, palette: [Map3DPalette.concrete, Map3DPalette.roof],
            encoded: ["x": Data(Self.box).base64EncodedString(), "x-far": Data(Self.pyramid).base64EncodedString()],
            size: (20, 20, 30))
        XCTAssertEqual(encoded.model(full: true).vertices.map(\.x), landmarks[2].model(full: true).vertices.map(\.x))
        XCTAssertEqual(encoded.model(full: false).indices, landmarks[2].model(full: false).indices)
        // A broken mesh draws nothing rather than trapping.
        let broken = Map3DLandmarkRegistration(id: "y", map: "taiwan", latitude: 25, longitude: 121.5,
                                               palette: [Map3DPalette.concrete], source: .bytes(near: Data([1, 2, 3]), far: nil),
                                               size: (1, 1, 1))
        XCTAssertTrue(broken.model(full: true).vertices.isEmpty)
    }

    func testNewerStudioStationsAlsoWinOverPackRailStations() {
        let stations: [Map3DStudioStation] = [.changhua, .yuanlin, .douliu, .xinying, .fengyuan, .miaoli]
        let meshes = stations.enumerated().map { index, station in
            Self.boxMesh(id: UInt32(100 + index), station: TaiwanOverlaySpec.stationKey(station.rawValue), far: nil)
        } + [Self.boxMesh(id: 200, station: Self.freshStation, far: nil)]
        TaiwanOverlayPackStore.configure(enabled: true, pack: TaiwanOverlayPackStore.LoadedOverlay(railCorridor: meshes))
        XCTAssertEqual(TaiwanOverlayPackStore.activeLandmarkRegistrations().map(\.id), ["taiwan-plus-rail-200"])
    }

    func testSceneBuilderPlacesPackLandmarksOnlyWhileOn() throws {
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0, longitudeDegrees: 121.5))
        let world = GameWorld.newGame(anchor: anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let at = frame.worldPosition(latitude: 25.0, longitude: 121.5)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: at.x - 200 * metre, minY: at.y - 200 * metre, maxX: at.x + 200 * metre, maxY: at.y + 200 * metre)
        func built() -> Set<String> {
            var builder = Map3DScene.Builder(originX: at.x, originY: at.y, region: region, world: world, heights: nil)
            return builder.addHongKongLandmarks(frame: frame)
        }
        let loaded = PrivateMapPack.load(from: try goodPack(), trustedKeys: [Self.testKey]).overlay
        TaiwanOverlayPackStore.configure(enabled: false, pack: loaded)
        let off = built()
        XCTAssertFalse(off.contains("taiwan-plus-rail-10"))
        XCTAssertFalse(off.contains("taiwan-plus-city-4"))
        TaiwanOverlayPackStore.configure(enabled: true, pack: loaded)
        let on = built()
        XCTAssertTrue(on.contains("taiwan-plus-rail-10"))
        XCTAssertFalse(on.contains("taiwan-plus-rail-11"), "studio station wins")
        XCTAssertTrue(on.contains("taiwan-plus-rail-12"))
        XCTAssertTrue(on.contains("taiwan-plus-city-4"))
        XCTAssertTrue(on.contains("taiwan-plus-city-5"))
    }

    func testTheBudgetBoundsWhatIsTaken() {
        let many = (0..<UInt32(TaiwanOverlayPackStore.maximumLandmarks + 5)).map { id in Self.boxMesh(id: id) }
        let taken = TaiwanOverlayPackStore.registrations(TaiwanOverlayPackStore.LoadedOverlay(cityLandmarks: many))
        XCTAssertEqual(taken.count, TaiwanOverlayPackStore.maximumLandmarks)
        var foreign = Self.boxMesh(id: 1)
        foreign.palette = [Map3DPalette.concrete, 0xFF00_FF00]
        XCTAssertTrue(TaiwanOverlayPackStore.registrations(TaiwanOverlayPackStore.LoadedOverlay(cityLandmarks: [foreign])).isEmpty)
    }

    // MARK: Where the layers reach the map

    func testPackHeightsReplaceOnlyGuessesAndTags() throws {
        func box(_ x: Int) -> [[(x: Int, y: Int)]] { [[(x, 0), (x, 100), (x + 100, 100), (x + 100, 0)]] }
        var decoded: [(storeys: Int, storeysFrom: Map3DFootprints.StoreysFrom, use: Int, rings: [[(x: Int, y: Int)]])] = [
            (3, .guess, 1, box(0)), (4, .tags, 1, box(200)), (5, .permits, 1, box(400)), (6, .guess, 1, box(600)),
        ]
        let rings = decoded.map { building in building.rings.flatMap { ring in ring.map { point in [point.x, point.y] } } }
        let heights = TaiwanOverlayHeights(keys: (0..<UInt32(3)).map { index in TaiwanOverlayHeights.key(tileX: 54_000, tileY: 28_000, index: index) },
                                           storeys: [30, 40, 50])
        Map3DFootprints.applyPackHeights(heights, to: &decoded, column: 54_000, row: 28_000)
        XCTAssertEqual(decoded.map(\.storeys), [30, 40, 5, 6])
        XCTAssertEqual(decoded.map { building in building.rings.flatMap { ring in ring.map { point in [point.x, point.y] } } }, rings)
        // Another tile's keys reach none of them, and out-of-range tiles do not wrap.
        Map3DFootprints.applyPackHeights(TaiwanOverlayHeights(keys: [TaiwanOverlayHeights.key(tileX: 54_001, tileY: 28_000, index: 3)],
                                                              storeys: [99]), to: &decoded, column: 54_000, row: 28_000)
        Map3DFootprints.applyPackHeights(heights, to: &decoded, column: -1, row: 28_000)
        Map3DFootprints.applyPackHeights(heights, to: &decoded, column: 54_000 + 65_536, row: 28_000)
        XCTAssertEqual(decoded.map(\.storeys), [30, 40, 5, 6])
    }

    func testFootprintsTakePackHeightsOnlyWhileOn() throws {
        let tiles = try FootprintTiles(data: Data(contentsOf: HongKongBuildingsTests.taiwan, options: .alwaysMapped))
        let frame = RealWorldFrame(anchor: WholeTaiwan.anchor, bounds: WholeTaiwan.bounds)
        let latitude = 25.05, longitude = 121.52
        let zoom = Double(1 << FootprintTiles.zoom)
        let column = Int(((longitude + 180) / 360 * zoom).rounded(.down))
        let radians = latitude * .pi / 180
        let row = Int(((1 - log(tan(radians) + 1 / cos(radians)) / .pi) / 2 * zoom).rounded(.down))
        let decoded = try Map3DFootprints.decode(try XCTUnwrap(tiles.tile(x: column, y: row)))
        let overridable = decoded.indices.filter { index in TaiwanOverlayHeights.overrides(decoded[index].storeysFrom) }
        XCTAssertFalse(overridable.isEmpty)
        let heights = TaiwanOverlayHeights(
            keys: decoded.indices.map { index in TaiwanOverlayHeights.key(tileX: UInt16(column), tileY: UInt16(row), index: UInt32(index)) },
            storeys: decoded.indices.map { _ in 199 })
        let place = frame.worldPosition(latitude: latitude, longitude: longitude)
        let metre = Double(WorldCoordinate.unitsPerMetre), reach = 40 * metre
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
        func summary(_ footprints: Map3DFootprints) -> (storeys: [Int], rings: [[Double]]) {
            (footprints.buildings.map(\.storeys), footprints.buildings.map { building in
                building.rings.flatMap { ring in ring.flatMap { point in [point.x, point.y] } } })
        }
        let off = summary(Map3DFootprints(tiles: tiles, frame: frame, region: region))
        XCTAssertFalse(off.storeys.contains(199))
        TaiwanOverlayPackStore.configure(enabled: false, pack: TaiwanOverlayPackStore.LoadedOverlay(heights: heights))
        let kept = summary(Map3DFootprints(tiles: tiles, frame: frame, region: region))
        XCTAssertEqual(kept.storeys, off.storeys)
        XCTAssertEqual(kept.rings, off.rings)
        TaiwanOverlayPackStore.configure(enabled: true, pack: TaiwanOverlayPackStore.LoadedOverlay(heights: heights))
        let on = summary(Map3DFootprints(tiles: tiles, frame: frame, region: region))
        XCTAssertTrue(on.storeys.contains(199))
        // Every building with a measured or official height keeps it.
        let official = decoded.filter { building in !TaiwanOverlayHeights.overrides(building.storeysFrom) }.count
        XCTAssertLessThanOrEqual(on.storeys.filter { storeys in storeys == 199 }.count, decoded.count - official)
        // No building added or lost.
        XCTAssertEqual(on.rings.count, off.rings.count)
    }

    func testPlaceNamesTakePackPlacesOnlyWhileOn() {
        let coordinate = RealRailways.Coordinate(latitude: 25.0009, longitude: 121.5)
        func resolve() -> CurrentPlaceName? {
            var hint: Int?
            return CurrentPlaceName.resolve(coordinate: coordinate, railways: nil, placeNames: nil, language: .english,
                                            granularity: .detailed, townshipHintIndex: &hint)
        }
        XCTAssertNil(resolve())
        let pack = TaiwanOverlayPackStore.LoadedOverlay(placeNames: Self.places)
        TaiwanOverlayPackStore.configure(enabled: false, pack: pack)
        XCTAssertNil(resolve())
        TaiwanOverlayPackStore.configure(enabled: true, pack: pack)
        XCTAssertEqual(resolve(), CurrentPlaceName(primary: "Test Temple B", kind: .place))
        // Coarse, as the maps show it: no sights.
        var hint: Int?
        XCTAssertNil(CurrentPlaceName.resolve(coordinate: coordinate, railways: nil, placeNames: nil, language: .english,
                                              granularity: .coarse, townshipHintIndex: &hint))
        // Beyond reach: none.
        var far: Int?
        XCTAssertNil(CurrentPlaceName.resolve(coordinate: RealRailways.Coordinate(latitude: 24.9, longitude: 121.5), railways: nil,
                                              placeNames: nil, language: .english, granularity: .detailed, townshipHintIndex: &far))
    }

    // MARK: The preference

    func testOldPreferencesReadAsOff() throws {
        // Written before the switch: no such key.
        let written = try JSONEncoder().encode(LauncherPreferences())
        XCTAssertFalse(String(decoding: written, as: UTF8.self).contains("taiwanPlusEnabled"))
        let old = try JSONDecoder().decode(LauncherPreferences.self, from: written)
        XCTAssertNil(old.taiwanPlusEnabled)
        XCTAssertFalse(old.isTaiwanPlusEnabled)
        XCTAssertFalse(LauncherPreferences().isTaiwanPlusEnabled)
        var on = LauncherPreferences()
        on.taiwanPlusEnabled = true
        let again = try JSONDecoder().decode(LauncherPreferences.self, from: JSONEncoder().encode(on))
        XCTAssertTrue(again.isTaiwanPlusEnabled)
        XCTAssertEqual(again, on)
    }

    // MARK: Decision 2074: the app's wiring

    private static func sceneKey(_ world: GameWorld) -> Map3DSceneKey {
        Map3DSceneKey(world: world, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "",
                      taiwanOverlayChanges: TaiwanOverlayPackStore.changes)
    }

    private static func taiwanWorld() throws -> GameWorld {
        GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.05, longitudeDegrees: 121.52)))
    }

    /// Turning the switch, or a pack coming while it is on, builds the
    /// whole scene again; a made-up map has nothing of the pack.
    func testSceneKeyFollowsTheStoresChanges() throws {
        let world = try Self.taiwanWorld()
        let madeUp = GameWorld(bounds: GameWorld.newGameBounds, economy: GameEconomy(balance: 100_000_000, costs: testCosts))
        let pack = TaiwanOverlayPackStore.LoadedOverlay(placeNames: Self.places)
        TaiwanOverlayPackStore.configure(enabled: true, pack: nil)
        let waiting = Self.sceneKey(world), blank = Self.sceneKey(madeUp)

        TaiwanOverlayPackStore.configure(enabled: true, pack: pack)
        let on = Self.sceneKey(world)
        XCTAssertEqual(on.taiwanOverlayChanges, waiting.taiwanOverlayChanges + 1)
        XCTAssertNotEqual(waiting, on)
        XCTAssertFalse(waiting.differsOnlyInTrack(from: on))
        XCTAssertFalse(waiting.differsOnlyInTrackOrWeek(from: on))
        XCTAssertFalse(waiting.hasIncrementalChange(comparedTo: on))

        // The same again: nothing to build.
        TaiwanOverlayPackStore.configure(enabled: true, pack: pack)
        XCTAssertEqual(Self.sceneKey(world), on)

        TaiwanOverlayPackStore.configure(enabled: false, pack: pack)
        let off = Self.sceneKey(world)
        XCTAssertNotEqual(on, off)
        XCTAssertFalse(on.differsOnlyInTrackOrWeek(from: off))

        // Nor does a week that goes by with it hide it.
        var later = world
        later.clock = GameClock(now: GameTime(seconds: world.clock.now.seconds + 7 * GameTime.secondsPerDay))
        XCTAssertFalse(on.differsOnlyInWeek(from: Self.sceneKey(later)))
        XCTAssertTrue(off.differsOnlyInWeek(from: Self.sceneKey(later)))

        XCTAssertEqual(blank.taiwanOverlayChanges, 0)
        XCTAssertEqual(Self.sceneKey(madeUp), blank)
    }

    /// Without a pack, or with one kept off, the key and the buildings are
    /// what they were before there was a switch, to the last bit.
    func testWithoutAPackOrOffTheKeyAndTheBuildingsAreAsBefore() throws {
        let world = try Self.taiwanWorld()
        let tiles = try FootprintTiles(data: Data(contentsOf: HongKongBuildingsTests.taiwan, options: .alwaysMapped))
        let frame = RealWorldFrame(anchor: WholeTaiwan.anchor, bounds: WholeTaiwan.bounds)
        let place = frame.worldPosition(latitude: 25.05, longitude: 121.52)
        let reach = 40 * Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: place.x - reach, minY: place.y - reach, maxX: place.x + reach, maxY: place.y + reach)
        /// Every building's storeys, source, use and corners, bit for bit.
        func bits() -> [[UInt64]] {
            Map3DFootprints(tiles: tiles, frame: frame, region: region).buildings.map { building in
                [UInt64(building.storeys), UInt64(building.storeysFrom.rawValue), UInt64(building.use)]
                    + building.rings.flatMap { ring in [UInt64(ring.count)] + ring.flatMap { point in [point.x.bitPattern, point.y.bitPattern] } }
            }
        }
        // A caller that says nothing of the pack has the same key as one
        // that never had a pack.
        let untold = Map3DSceneKey(world: world, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "")
        XCTAssertEqual(untold.taiwanOverlayChanges, 0)
        XCTAssertEqual(untold, Map3DSceneKey(world: world, hasHeights: true, hasRailways: true, palette: .standard, playerDoorsChosen: "",
                                             taiwanOverlayChanges: 0))
        TaiwanOverlayPackStore.configure(enabled: LauncherPreferences().isTaiwanPlusEnabled, pack: nil)
        let key = Self.sceneKey(world), buildings = bits()
        XCTAssertFalse(buildings.isEmpty)

        // Turned on with no pack; a refused pack is none to the app.
        TaiwanOverlayPackStore.configure(enabled: true, pack: nil)
        XCTAssertEqual(Self.sceneKey(world), key)
        XCTAssertEqual(bits(), buildings)

        // A pack loaded with the switch as it comes: off.
        let loaded = PrivateMapPack.load(from: try goodPack(), trustedKeys: [Self.testKey]).overlay
        TaiwanOverlayPackStore.configure(enabled: LauncherPreferences().isTaiwanPlusEnabled, pack: loaded)
        XCTAssertNotNil(TaiwanOverlayPackStore.loadedPack)
        XCTAssertEqual(Self.sceneKey(world), key)
        XCTAssertEqual(bits(), buildings)
    }

    /// The settings' switch: off at first, kept between launches, and it
    /// turns the pack that is loaded.
    @MainActor
    func testTheSettingsSwitchIsKeptAndTurnsTheLoadedPack() throws {
        let directory = try folder([:])
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        XCTAssertFalse(launcher.preferences.isTaiwanPlusEnabled)
        // No pack: the settings show no switch.
        XCTAssertNil(TaiwanOverlayPackStore.loadedPack)

        let pack = TaiwanOverlayPackStore.LoadedOverlay(placeNames: Self.places)
        let news = expectation(forNotification: TaiwanOverlayPackStore.changed, object: nil)
        news.expectedFulfillmentCount = 3
        news.assertForOverFulfill = true
        // One loaded while off changes nothing drawn, yet the settings hear.
        TaiwanOverlayPackStore.configure(enabled: launcher.preferences.isTaiwanPlusEnabled, pack: pack)
        let before = TaiwanOverlayPackStore.changes
        launcher.setTaiwanPlusEnabled(true)
        XCTAssertEqual(TaiwanOverlayPackStore.changes, before + 1)
        XCTAssertEqual(TaiwanOverlayPackStore.activePlaces, Self.places)
        XCTAssertTrue(GameLauncher(library: SaveLibrary(directory: directory), language: .english).preferences.isTaiwanPlusEnabled)

        launcher.setTaiwanPlusEnabled(false)
        XCTAssertEqual(TaiwanOverlayPackStore.changes, before + 2)
        XCTAssertEqual(TaiwanOverlayPackStore.activePlaces, [])
        XCTAssertEqual(TaiwanOverlayPackStore.loadedPack, pack, "still there to turn on again")
        XCTAssertFalse(GameLauncher(library: SaveLibrary(directory: directory), language: .english).preferences.isTaiwanPlusEnabled)
        launcher.setTaiwanPlusEnabled(false)
        wait(for: [news], timeout: 1)
    }

    func testTheSwitchIsNamedInThreeLanguages() {
        XCTAssertEqual(TaiwanOverlayPackStore.settingTitle(in: .traditionalChinese), "台灣進階建物高度圖層")
        for text in [TaiwanOverlayPackStore.settingTitle, TaiwanOverlayPackStore.settingNote] {
            XCTAssertEqual(Set([DisplayLanguage.english, .traditionalChinese, .japanese].map(text)).count, 3)
        }
        XCTAssertEqual(ExtraMapPack.taiwanPlus.assetPackFolderPath, "MapPacks/taiwan-plus")
    }
}
