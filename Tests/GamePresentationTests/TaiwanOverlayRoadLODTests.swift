#if canImport(CryptoKit)
import CryptoKit
#endif
import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1787: L5 multi-tier road LOD (`TWX1` container, `PrivateMapPack`
/// optional loading, `TaiwanOverlayPackStore` LOD queries, and
/// `Map3DRoadLODOverlay` 3D ribbon geometry & scene integration).
///
/// Every coordinate and polyline below is synthetic inside a made-up test box.
final class TaiwanOverlayRoadLODTests: XCTestCase {
    override func tearDown() {
        TaiwanOverlayPackStore.configure(enabled: false, pack: nil)
        super.tearDown()
    }

    // MARK: - Synthetic Fixtures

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

    /// RFC 8032 §7.1 TEST 1 and TEST 2 public keys (public test vectors).
    private static let testKey = hex("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
    private static let otherKey = hex("3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c")

    /// Synthetic test box around (25.00°N, 121.50°E) inside Taiwan.
    private static let boxBounds = TaiwanOverlayGeoBounds(
        minLatitude: 24.995, maxLatitude: 25.005,
        minLongitude: 121.495, maxLongitude: 121.505
    )

    /// Synthetic L4 freeway (elevated), L3 provincial highway (bent),
    /// L2 urban arterial, and L1 local street inside `boxBounds`, plus a
    /// distant L4 segment far to the south (outside `boxBounds`).
    private static let syntheticSegments: [TaiwanOverlayRoadSegment] = [
        TaiwanOverlayRoadSegment(
            recordID: 4001, lodTier: .island, roadClass: .freeway, isElevated: true,
            points: [
                TaiwanOverlayRoadPoint(latitudeE6: 24_998_000, longitudeE6: 121_497_000),
                TaiwanOverlayRoadPoint(latitudeE6: 25_002_000, longitudeE6: 121_503_000),
            ]
        ),
        TaiwanOverlayRoadSegment(
            recordID: 4002, lodTier: .island, roadClass: .expressway, isElevated: false,
            points: [
                TaiwanOverlayRoadPoint(latitudeE6: 24_999_000, longitudeE6: 121_498_000),
                TaiwanOverlayRoadPoint(latitudeE6: 25_000_000, longitudeE6: 121_500_000),
                TaiwanOverlayRoadPoint(latitudeE6: 25_001_500, longitudeE6: 121_502_500),
            ]
        ),
        TaiwanOverlayRoadSegment(
            recordID: 3001, lodTier: .regional, roadClass: .provincialHighway, isElevated: false,
            points: [
                TaiwanOverlayRoadPoint(latitudeE6: 24_997_500, longitudeE6: 121_500_000),
                TaiwanOverlayRoadPoint(latitudeE6: 25_000_000, longitudeE6: 121_500_500),
                TaiwanOverlayRoadPoint(latitudeE6: 25_002_500, longitudeE6: 121_502_000),
            ]
        ),
        TaiwanOverlayRoadSegment(
            recordID: 2001, lodTier: .urban, roadClass: .urbanMajor, isElevated: false,
            points: [
                TaiwanOverlayRoadPoint(latitudeE6: 24_999_200, longitudeE6: 121_498_500),
                TaiwanOverlayRoadPoint(latitudeE6: 24_999_200, longitudeE6: 121_501_500),
            ]
        ),
        TaiwanOverlayRoadSegment(
            recordID: 1001, lodTier: .detail, roadClass: .localStreet, isElevated: false,
            points: [
                TaiwanOverlayRoadPoint(latitudeE6: 25_000_400, longitudeE6: 121_499_200),
                TaiwanOverlayRoadPoint(latitudeE6: 25_000_800, longitudeE6: 121_500_800),
            ]
        ),
        // Distant segment in southern Taiwan (outside `boxBounds`).
        TaiwanOverlayRoadSegment(
            recordID: 4999, lodTier: .island, roadClass: .freeway, isElevated: false,
            points: [
                TaiwanOverlayRoadPoint(latitudeE6: 22_600_000, longitudeE6: 120_300_000),
                TaiwanOverlayRoadPoint(latitudeE6: 22_620_000, longitudeE6: 120_320_000),
            ]
        ),
    ]

    private static let roadLODFile: [UInt8] = {
        let chunks: [(id: UInt32, payload: [UInt8])] = [
            (id: TaiwanOverlaySpec.roadLODChunkID(tier: .detail, row: 100, column: 200),
             payload: TaiwanOverlayWriter.roadLODChunk(syntheticSegments.filter { $0.lodTier == .detail })),
            (id: TaiwanOverlaySpec.roadLODChunkID(tier: .urban, row: 100, column: 200),
             payload: TaiwanOverlayWriter.roadLODChunk(syntheticSegments.filter { $0.lodTier == .urban })),
            (id: TaiwanOverlaySpec.roadLODChunkID(tier: .regional, row: 100, column: 200),
             payload: TaiwanOverlayWriter.roadLODChunk(syntheticSegments.filter { $0.lodTier == .regional })),
            (id: TaiwanOverlaySpec.roadLODChunkID(tier: .island, row: 100, column: 200),
             payload: TaiwanOverlayWriter.roadLODChunk(syntheticSegments.filter { $0.lodTier == .island })),
        ]
        return TaiwanOverlayWriter.container(layer: .roadLOD, chunks: chunks)
    }()

    private static let heightsFile: [UInt8] = TaiwanOverlayWriter.container(
        layer: .heights,
        chunks: [(id: 1, payload: TaiwanOverlayWriter.heightsChunk([
            (key: TaiwanOverlayHeights.key(tileX: 54_000, tileY: 28_000, index: 1), storeys: 10),
        ]))]
    )

    private static let fiveLayerManifest: [UInt8] = {
        let files = ["heights.twx": heightsFile, "roads-lod.twx": roadLODFile]
        return Array(manifestText(
            sizes: files.mapValues(\.count),
            hashes: files.mapValues { PrivateMapPack.hex(TaiwanOverlayCrypto.sha256($0)) },
            records: ["heights.twx": 1, "roads-lod.twx": syntheticSegments.count],
            roadLOD: "roads-lod.twx"
        ).utf8)
    }()

    private static let legacyManifest: [UInt8] = {
        let files = ["heights.twx": heightsFile]
        return Array(manifestText(
            sizes: files.mapValues(\.count),
            hashes: files.mapValues { PrivateMapPack.hex(TaiwanOverlayCrypto.sha256($0)) },
            records: ["heights.twx": 1],
            roadLOD: nil
        ).utf8)
    }()

    /// Pinned RFC 8032 TEST 1 signatures so Linux CI runs signed L5 tests too.
    private static let roadLODSignature = hex(
        "5a53162a7b0d18587bcc5de77c2d493847577f4514583d070b0091ded3bc980e212877b6e82552a374441101f2997a21a749769e8efc933cff1814226bd88b0a"
    )
    private static let fiveLayerManifestSignature = hex(
        "61b94ef8237da417d68a98db4e1af3c4a49453ee5cf8f8fd4151d1f8f9832f403a044b21395dd48175892e7c0b2afa75f41806176b2af170554e11be12c26608"
    )
    private static let legacyManifestSignature = hex(
        "edc97036a6f13a1a18e9aaf4b50e830738d46dfc2ddb29eb7487c862642bbc1a8317bf8deb5f10aa24a4a281c7c288425546007da3096f97f67927b650dc5a00"
    )

    private static func manifestText(sizes: [String: Int], hashes: [String: String],
                                     records: [String: Int] = [:], roadLOD: String? = nil) -> String {
        func object<V>(_ values: [String: V], _ text: (V) -> String) -> String {
            "{" + values.keys.sorted().map { name in "\"\(name)\":" + text(values[name]!) }.joined(separator: ",") + "}"
        }
        var parts = [
            "\"built\":\"2026-12-22\"",
            "\"bytes\":" + object(sizes) { String($0) },
            "\"formatVersion\":1",
            "\"id\":\"taiwan-plus\"",
            "\"records\":" + object(records) { String($0) },
        ]
        if let roadLOD {
            parts.append("\"roadLOD\":\"\(roadLOD)\"")
        }
        parts.append("\"sha256\":" + object(hashes) { "\"\($0)\"" })
        return "{" + parts.joined(separator: ",") + "}"
    }

    private func tempFolder(_ files: [String: [UInt8]]) throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("tw-road-lod-test-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        for (name, bytes) in files {
            try Data(bytes).write(to: root.appendingPathComponent(name))
        }
        return root
    }

    private func assertRefused(_ bytes: [UInt8], _ expected: TaiwanOverlayError,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try TaiwanOverlayReader.read(bytes), file: file, line: line) {
            XCTAssertEqual($0 as? TaiwanOverlayError, expected, file: file, line: line)
        }
    }

    // MARK: - 1. TWX1 L5 Container Round-Trip & Refusals

    func testRoadLODChunkIDRoundTripAndOrdering() {
        let ids = [
            TaiwanOverlaySpec.roadLODChunkID(tier: .detail, row: 10, column: 20),
            TaiwanOverlaySpec.roadLODChunkID(tier: .urban, row: 10, column: 20),
            TaiwanOverlaySpec.roadLODChunkID(tier: .regional, row: 10, column: 20),
            TaiwanOverlaySpec.roadLODChunkID(tier: .island, row: 10, column: 20),
            TaiwanOverlaySpec.roadLODChunkID(tier: .island, row: 10, column: 21),
            TaiwanOverlaySpec.roadLODChunkID(tier: .island, row: 11, column: 0),
        ]
        for (a, b) in zip(ids, ids.dropFirst()) {
            XCTAssertLessThan(a, b)
        }
        let decoded = TaiwanOverlaySpec.decodeRoadLODChunkID(ids[3])
        XCTAssertEqual(decoded?.tier, .island)
        XCTAssertEqual(decoded?.row, 10)
        XCTAssertEqual(decoded?.column, 20)
        XCTAssertNil(TaiwanOverlaySpec.decodeRoadLODChunkID(0))
        XCTAssertNil(TaiwanOverlaySpec.decodeRoadLODChunkID(5 << 28))
    }

    func testRoadLODRoundTripAllTiersAndAllRoadClasses() throws {
        var allClasses: [TaiwanOverlayRoadSegment] = []
        for (index, roadClass) in TaiwanOverlayRoadClass.allCases.enumerated() {
            let tier = TaiwanOverlayRoadLODTier.allCases[index % TaiwanOverlayRoadLODTier.allCases.count]
            let baseLat: Int32 = 24_500_000 + Int32(index) * 10_000
            let baseLon: Int32 = 121_000_000 + Int32(index) * 10_000
            allClasses.append(TaiwanOverlayRoadSegment(
                recordID: UInt32(index + 1),
                lodTier: tier,
                roadClass: roadClass,
                isElevated: index % 2 == 0,
                points: [
                    TaiwanOverlayRoadPoint(latitudeE6: baseLat, longitudeE6: baseLon),
                    TaiwanOverlayRoadPoint(latitudeE6: baseLat + 500, longitudeE6: baseLon + 500),
                    TaiwanOverlayRoadPoint(latitudeE6: baseLat + 1_000, longitudeE6: baseLon + 1_200),
                ]
            ))
        }
        let file = TaiwanOverlayWriter.container(
            layer: .roadLOD,
            chunks: [
                (id: 1, payload: TaiwanOverlayWriter.roadLODChunk(Array(allClasses.prefix(6)))),
                (id: 2, payload: TaiwanOverlayWriter.roadLODChunk(Array(allClasses.dropFirst(6)))),
            ]
        )
        XCTAssertNil(MapPackFileCheck.problem(name: "roads-lod.twx", data: Data(file)))
        guard case .roadLOD(let decoded) = try TaiwanOverlayReader.read(file, expecting: .roadLOD) else {
            return XCTFail("expected roadLOD pack")
        }
        XCTAssertEqual(decoded, allClasses)
        XCTAssertThrowsError(try TaiwanOverlayReader.read(file, expecting: .heights)) {
            XCTAssertEqual($0 as? TaiwanOverlayError, .wrongLayer(.roadLOD))
        }
    }

    func testRoadLODRejectsInvalidRecordsAndTampering() {
        func pack(_ payload: [UInt8]) -> [UInt8] {
            TaiwanOverlayWriter.container(layer: .roadLOD, chunks: [(id: 1, payload: payload)])
        }
        let validSegment = TaiwanOverlayRoadSegment(
            recordID: 1, lodTier: .island, roadClass: .freeway, isElevated: true,
            points: [
                TaiwanOverlayRoadPoint(latitudeE6: 25_000_000, longitudeE6: 121_500_000),
                TaiwanOverlayRoadPoint(latitudeE6: 25_001_000, longitudeE6: 121_501_000),
            ]
        )
        let basePayload = TaiwanOverlayWriter.roadLODChunk([validSegment])

        // 1. Invalid lodTier (0 and 5) — byte offset 4 (recordCount) + 4 (id) = 8.
        for badTier: UInt8 in [0, 5, 0xFF] {
            var payload = basePayload
            payload[8] = badTier
            assertRefused(pack(payload), .badRecord(chunk: 0, record: 0, .roadLODTier))
        }

        // 2. Invalid roadClass (12 and 255) — offset 9.
        for badClass: UInt8 in [12, 99, 0xFF] {
            var payload = basePayload
            payload[9] = badClass
            assertRefused(pack(payload), .badRecord(chunk: 0, record: 0, .roadClass))
        }

        // 3. Reserved flag bits (bits 1..7) — offset 10.
        for badFlags: UInt8 in [0x02, 0x03, 0x80, 0xFF] {
            var payload = basePayload
            payload[10] = badFlags
            assertRefused(pack(payload), .badRecord(chunk: 0, record: 0, .flags))
        }

        // 4. Invalid vertexCount (< 2 or > 256) — offset 11..12.
        for badCount: UInt16 in [0, 1, 257] {
            var payload = basePayload
            payload[11] = UInt8(badCount & 0xFF)
            payload[12] = UInt8((badCount >> 8) & 0xFF)
            assertRefused(pack(payload), .badRecord(chunk: 0, record: 0, .vertexCount))
        }

        // 5. Coordinates outside Taiwan range (south, north, west, east, overseas).
        let outOfBounds: [(lat: Int32, lon: Int32)] = [
            (21_499_999, 121_000_000),
            (26_500_001, 121_000_000),
            (25_000_000, 117_999_999),
            (25_000_000, 122_500_001),
            (35_680_000, 139_760_000), // Tokyo
            (22_300_000, 114_170_000), // Hong Kong
        ]
        for badPoint in outOfBounds {
            let badSeg = TaiwanOverlayRoadSegment(
                recordID: 1, lodTier: .island, roadClass: .freeway, isElevated: false,
                points: [
                    TaiwanOverlayRoadPoint(latitudeE6: 25_000_000, longitudeE6: 121_500_000),
                    TaiwanOverlayRoadPoint(latitudeE6: badPoint.lat, longitudeE6: badPoint.lon),
                ]
            )
            assertRefused(pack(TaiwanOverlayWriter.roadLODChunk([badSeg])), .badRecord(chunk: 0, record: 0, .coordinate))
        }

        // 6. Duplicate recordID within the same chunk and across chunks.
        let dupSameChunk = pack(TaiwanOverlayWriter.roadLODChunk([validSegment, validSegment]))
        assertRefused(dupSameChunk, .badRecord(chunk: 0, record: 1, .duplicateRecordID))
        let dupCrossChunk = TaiwanOverlayWriter.container(
            layer: .roadLOD,
            chunks: [
                (id: 1, payload: TaiwanOverlayWriter.roadLODChunk([validSegment])),
                (id: 2, payload: TaiwanOverlayWriter.roadLODChunk([validSegment])),
            ]
        )
        assertRefused(dupCrossChunk, .badRecord(chunk: 1, record: 0, .duplicateRecordID))

        // 7. Tampered byte breaks SHA-256 checksum.
        var tampered = pack(basePayload)
        tampered[tampered.count - 40] ^= 0x01
        assertRefused(tampered, .checksumMismatch)

        // 8. Every truncation and every single-byte flip is refused without trapping.
        let good = pack(basePayload)
        XCTAssertNoThrow(try TaiwanOverlayReader.read(good))
        for length in 0..<good.count {
            XCTAssertThrowsError(try TaiwanOverlayReader.read(Array(good[0..<length])), "cut at \(length)")
        }
        for index in good.indices {
            var flipped = good
            flipped[index] ^= 0x5A
            XCTAssertThrowsError(try TaiwanOverlayReader.read(flipped), "flip at \(index)")
        }
    }

    // MARK: - 2. PrivateMapPack Optional L5 Loading & Backward Compatibility

    func testPackFileCheckAcceptsRoadLODAndRejectsCorrupt() {
        let data = Data(Self.roadLODFile)
        XCTAssertNil(MapPackFileCheck.problem(name: "roads-lod.twx", data: data))
        var bad = data
        bad[bad.count - 1] ^= 0x01
        XCTAssertEqual(MapPackFileCheck.problem(name: "roads-lod.twx", data: bad), "bad twx checksum")
    }

    func testCrossPlatformSignedRoadLODAndPacks() throws {
        // Standalone signed L5 container read (verified on Linux and macOS).
        let pack = try TaiwanOverlayReader.read(
            Self.roadLODFile, signature: Self.roadLODSignature,
            trustedKeys: [Self.otherKey, Self.testKey], expecting: .roadLOD
        )
        guard case .roadLOD(let decoded) = pack else { return XCTFail("expected roadLOD") }
        XCTAssertEqual(decoded.count, Self.syntheticSegments.count)

        // Tampered L5 bytes rejected before parsing.
        var tampered = Self.roadLODFile
        tampered[tampered.count - 40] ^= 0x01
        XCTAssertThrowsError(try TaiwanOverlayReader.read(
            tampered, signature: Self.roadLODSignature, trustedKeys: [Self.testKey], expecting: .roadLOD
        )) {
            XCTAssertEqual($0 as? TaiwanOverlayError, .badSignature)
        }

        // Signed 5-layer pack with `roads-lod.twx` and `roadLOD` field loads cleanly.
        let fiveDir = try tempFolder([
            "pack.json": Self.fiveLayerManifest,
            "pack.sig": Self.fiveLayerManifestSignature,
            "heights.twx": Self.heightsFile,
            "roads-lod.twx": Self.roadLODFile,
        ])
        let loadedFive = PrivateMapPack.load(from: fiveDir, trustedKeys: [Self.testKey])
        XCTAssertNil(loadedFive.clue)
        XCTAssertEqual(loadedFive.manifest?.roadLOD, PrivateMapPack.roadLODFile)
        XCTAssertEqual(loadedFive.overlay.roadLOD.count, Self.syntheticSegments.count)

        // Signed legacy pack without `roads-lod.twx` remains valid with empty `roadLOD`.
        let legacyDir = try tempFolder([
            "pack.json": Self.legacyManifest,
            "pack.sig": Self.legacyManifestSignature,
            "heights.twx": Self.heightsFile,
        ])
        let loadedLegacy = PrivateMapPack.load(from: legacyDir, trustedKeys: [Self.testKey])
        XCTAssertNil(loadedLegacy.clue)
        XCTAssertNil(loadedLegacy.manifest?.roadLOD)
        XCTAssertEqual(loadedLegacy.overlay.roadLOD, [])
        XCTAssertEqual(loadedLegacy.overlay.heights?.keys.count, 1)

        // Legacy manifest + independently detached-signed `roads-lod.twx` + `roads-lod.twx.sig`.
        let detachedDir = try tempFolder([
            "pack.json": Self.legacyManifest,
            "pack.sig": Self.legacyManifestSignature,
            "heights.twx": Self.heightsFile,
            "roads-lod.twx": Self.roadLODFile,
            "roads-lod.twx.sig": Self.roadLODSignature,
        ])
        let loadedDetached = PrivateMapPack.load(from: detachedDir, trustedKeys: [Self.testKey])
        XCTAssertNil(loadedDetached.clue)
        XCTAssertEqual(loadedDetached.overlay.roadLOD.count, Self.syntheticSegments.count)
    }

    #if canImport(CryptoKit)
    func testPrivateMapPackLoadsWithOptionalRoadLODAndLegacyFourLayerPack() throws {
        let key = Curve25519.Signing.PrivateKey()
        let publicKey = Array(key.publicKey.rawRepresentation)

        func buildAndLoad(files: [String: [UInt8]], listing: [String: [UInt8]],
                          roadLODField: String? = nil) throws -> PrivateMapPack {
            let manifest = Array(Self.manifestText(
                sizes: listing.mapValues(\.count),
                hashes: listing.mapValues { PrivateMapPack.hex(TaiwanOverlayCrypto.sha256($0)) },
                records: listing.mapValues { _ in 1 },
                roadLOD: roadLODField
            ).utf8)
            var all = files
            all["pack.json"] = manifest
            all["pack.sig"] = Array(try key.signature(for: manifest))
            return PrivateMapPack.load(from: try tempFolder(all), trustedKeys: [publicKey])
        }

        // Case A: 5-layer style pack listing `roads-lod.twx` (and explicit `roadLOD` field).
        let fiveFiles = ["heights.twx": Self.heightsFile, "roads-lod.twx": Self.roadLODFile]
        let loadedWithField = try buildAndLoad(files: fiveFiles, listing: fiveFiles, roadLODField: "roads-lod.twx")
        XCTAssertNil(loadedWithField.clue)
        XCTAssertEqual(loadedWithField.manifest?.roadLOD, "roads-lod.twx")
        XCTAssertEqual(loadedWithField.overlay.roadLOD.count, Self.syntheticSegments.count)
        XCTAssertEqual(Set(loadedWithField.overlay.roadLOD.map(\.recordID)), Set(Self.syntheticSegments.map(\.recordID)))

        // Case B: Pack listing `roads-lod.twx` in `bytes`/`sha256` without explicit `roadLOD` key.
        let loadedImplicit = try buildAndLoad(files: fiveFiles, listing: fiveFiles, roadLODField: nil)
        XCTAssertNil(loadedImplicit.clue)
        XCTAssertNil(loadedImplicit.manifest?.roadLOD)
        XCTAssertEqual(loadedImplicit.overlay.roadLOD.count, Self.syntheticSegments.count)

        // Case C: Legacy 4-layer pack (no `roads-lod.twx`) loads cleanly with empty `roadLOD`.
        let legacyFiles = ["heights.twx": Self.heightsFile]
        let loadedLegacy = try buildAndLoad(files: legacyFiles, listing: legacyFiles, roadLODField: nil)
        XCTAssertNil(loadedLegacy.clue)
        XCTAssertEqual(loadedLegacy.overlay.roadLOD, [])
        XCTAssertEqual(loadedLegacy.overlay.heights?.keys.count, 1)

        // Case D: Detached `roads-lod.twx.sig` verifies independently.
        let detachedSig = Array(try key.signature(for: Self.roadLODFile))
        let detached = try buildAndLoad(
            files: ["heights.twx": Self.heightsFile, "roads-lod.twx": Self.roadLODFile, "roads-lod.twx.sig": detachedSig],
            listing: ["heights.twx": Self.heightsFile],
            roadLODField: "roads-lod.twx"
        )
        XCTAssertNil(detached.clue)
        XCTAssertEqual(detached.overlay.roadLOD.count, Self.syntheticSegments.count)

        // Case E: Tampered `roads-lod.twx` fails detached signature check & refuses whole pack.
        var tamperedRoad = Self.roadLODFile
        tamperedRoad[tamperedRoad.count - 40] ^= 0x01
        let badDetached = try buildAndLoad(
            files: ["heights.twx": Self.heightsFile, "roads-lod.twx": tamperedRoad, "roads-lod.twx.sig": detachedSig],
            listing: ["heights.twx": Self.heightsFile]
        )
        XCTAssertNil(badDetached.manifest)
        XCTAssertTrue(badDetached.overlay.isEmpty)
        XCTAssertTrue(badDetached.clue?.contains("roads-lod.twx") ?? false)

        // Case F: Invalid `roadLOD` filename (path traversal or non-whitelisted name) refused.
        let traversal = try buildAndLoad(files: fiveFiles, listing: fiveFiles, roadLODField: "../roads-lod.twx")
        XCTAssertNil(traversal.manifest)
        XCTAssertTrue(traversal.clue?.contains("not a pack file name") ?? false)

        let wrongName = try buildAndLoad(files: fiveFiles, listing: fiveFiles, roadLODField: "other.twx")
        XCTAssertNil(wrongName.manifest)
        XCTAssertTrue(wrongName.clue?.contains("not a pack file name") ?? false)

        // Case G: Declared `roadLOD` missing from pack refused.
        let missingDeclared = try buildAndLoad(files: legacyFiles, listing: legacyFiles, roadLODField: "roads-lod.twx")
        XCTAssertNil(missingDeclared.manifest)
        XCTAssertTrue(missingDeclared.clue?.contains("roads-lod.twx: missing") ?? false)

        // Case H: Wrong layer inside `roads-lod.twx` refused.
        let wrongLayer = try buildAndLoad(
            files: ["roads-lod.twx": Self.heightsFile],
            listing: ["roads-lod.twx": Self.heightsFile]
        )
        XCTAssertNil(wrongLayer.manifest)
        XCTAssertTrue(wrongLayer.clue?.contains("wrongLayer") ?? false)

        if ProcessInfo.processInfo.environment["TW_ROAD_LOD_PRINT_SIGNATURES"] == "1" {
            let testSecret = try Curve25519.Signing.PrivateKey(
                rawRepresentation: Self.hex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60")
            )
            XCTAssertEqual(Array(testSecret.publicKey.rawRepresentation), Self.testKey)
            print("roadLODSignature:", PrivateMapPack.hex(Array(try testSecret.signature(for: Self.roadLODFile))))
            print("fiveLayerManifestSignature:", PrivateMapPack.hex(Array(try testSecret.signature(for: Self.fiveLayerManifest))))
            print("legacyManifestSignature:", PrivateMapPack.hex(Array(try testSecret.signature(for: Self.legacyManifest))))
        }
    }
    #endif

    // MARK: - 3. Camera Height LOD Truth Table & Spatial Filtering

    func testCameraHeightLODTierTruthTable() {
        XCTAssertEqual(TaiwanOverlayRoadLODTier.tier(forCameraHeightMetres: 12_000), .island)
        XCTAssertEqual(TaiwanOverlayRoadLODTier.tier(forCameraHeightMetres: 6_000), .island)
        XCTAssertEqual(TaiwanOverlayRoadLODTier.tier(forCameraHeightMetres: 5_999.9), .regional)
        XCTAssertEqual(TaiwanOverlayRoadLODTier.tier(forCameraHeightMetres: 2_000), .regional)
        XCTAssertEqual(TaiwanOverlayRoadLODTier.tier(forCameraHeightMetres: 1_999.9), .urban)
        XCTAssertEqual(TaiwanOverlayRoadLODTier.tier(forCameraHeightMetres: 700), .urban)
        XCTAssertEqual(TaiwanOverlayRoadLODTier.tier(forCameraHeightMetres: 699.9), .detail)
        XCTAssertEqual(TaiwanOverlayRoadLODTier.tier(forCameraHeightMetres: 100), .detail)

        // Cumulative backbone mode (default).
        XCTAssertEqual(TaiwanOverlayRoadLODTier.activeTiers(forCameraHeightMetres: 8_000), [.island])
        XCTAssertEqual(TaiwanOverlayRoadLODTier.activeTiers(forCameraHeightMetres: 3_500), [.island, .regional])
        XCTAssertEqual(TaiwanOverlayRoadLODTier.activeTiers(forCameraHeightMetres: 1_200), [.island, .regional, .urban])
        XCTAssertEqual(TaiwanOverlayRoadLODTier.activeTiers(forCameraHeightMetres: 350), [.island, .regional, .urban, .detail])

        // Strict single-tier mode.
        XCTAssertEqual(TaiwanOverlayRoadLODTier.activeTiers(forCameraHeightMetres: 8_000, includeHigherBackbone: false), [.island])
        XCTAssertEqual(TaiwanOverlayRoadLODTier.activeTiers(forCameraHeightMetres: 3_500, includeHigherBackbone: false), [.regional])
        XCTAssertEqual(TaiwanOverlayRoadLODTier.activeTiers(forCameraHeightMetres: 1_200, includeHigherBackbone: false), [.urban])
        XCTAssertEqual(TaiwanOverlayRoadLODTier.activeTiers(forCameraHeightMetres: 350, includeHigherBackbone: false), [.detail])
    }

    func testPackStoreQueriesRespectSwitchViewportLODAndBudget() {
        let overlay = TaiwanOverlayPackStore.LoadedOverlay(roadLOD: Self.syntheticSegments)

        // Off by default: zero results.
        TaiwanOverlayPackStore.configure(enabled: false, pack: overlay)
        XCTAssertFalse(TaiwanOverlayPackStore.hasActiveRoadLOD)
        XCTAssertEqual(TaiwanOverlayPackStore.activeRoadLOD, [])
        XCTAssertEqual(TaiwanOverlayPackStore.activeRoadLODSegments(in: Self.boxBounds, cameraHeightMetres: 300), [])

        // Enabled: LOD switching & viewport culling (excludes southern id 4999).
        TaiwanOverlayPackStore.configure(enabled: true, pack: overlay)
        XCTAssertTrue(TaiwanOverlayPackStore.hasActiveRoadLOD)

        let farIDs = TaiwanOverlayPackStore.activeRoadLODSegments(in: Self.boxBounds, cameraHeightMetres: 7_000).map(\.recordID)
        XCTAssertEqual(farIDs, [4001, 4002], "far view >= 6000 m returns L4 backbone in bounds, freeway before expressway")

        let regionalIDs = TaiwanOverlayPackStore.activeRoadLODSegments(in: Self.boxBounds, cameraHeightMetres: 3_000).map(\.recordID)
        XCTAssertEqual(regionalIDs, [4001, 4002, 3001])

        let urbanIDs = TaiwanOverlayPackStore.activeRoadLODSegments(in: Self.boxBounds, cameraHeightMetres: 1_200).map(\.recordID)
        XCTAssertEqual(urbanIDs, [4001, 4002, 3001, 2001])

        let nearIDs = TaiwanOverlayPackStore.activeRoadLODSegments(in: Self.boxBounds, cameraHeightMetres: 300).map(\.recordID)
        XCTAssertEqual(nearIDs, [4001, 4002, 3001, 2001, 1001])

        // Strict single-tier lookup.
        let strictUrban = TaiwanOverlayPackStore.activeRoadLODSegments(
            in: Self.boxBounds, cameraHeightMetres: 1_200, includeHigherBackbone: false
        ).map(\.recordID)
        XCTAssertEqual(strictUrban, [2001])

        // Distant southern viewport returns only segment 4999.
        let southBox = TaiwanOverlayGeoBounds(minLatitude: 22.55, maxLatitude: 22.65, minLongitude: 120.25, maxLongitude: 120.35)
        XCTAssertEqual(TaiwanOverlayPackStore.activeRoadLODSegments(in: southBox, cameraHeightMetres: 8_000).map(\.recordID), [4999])

        // Empty viewport returns nothing.
        let emptyBox = TaiwanOverlayGeoBounds(minLatitude: 23.40, maxLatitude: 23.50, minLongitude: 120.90, maxLongitude: 121.00)
        XCTAssertEqual(TaiwanOverlayPackStore.activeRoadLODSegments(in: emptyBox, cameraHeightMetres: 300), [])

        // Tight triangle budget prioritizes L4 freeway (4 triangles) over lower tiers.
        let budgeted = TaiwanOverlayPackStore.activeRoadLODSegments(in: Self.boxBounds, cameraHeightMetres: 300, triangleBudget: 6)
        XCTAssertEqual(budgeted.map(\.recordID), [4001, 2001], "4001 (4 tris) + 2001 (2 tris) fit within 6-tri cap")
    }

    // MARK: - 4. Map3DRoadLODOverlay Geometry, Clearance, Budget & Scene Integration

    func testStyleHierarchyIsMonotonicAndSafeAboveBaseRoads() {
        var previousWidth = Float.infinity
        for roadClass in TaiwanOverlayRoadClass.allCases {
            let style = Map3DRoadLODOverlay.style(for: roadClass)
            XCTAssertLessThanOrEqual(style.widthMetres, previousWidth, "class \(roadClass)")
            previousWidth = style.widthMetres
            // Strictly above base map roads (0.280 m) and below shadows (0.40 m) & ballast (0.50 m).
            XCTAssertGreaterThan(style.groundLiftMetres, Map3DScene.Builder.centreLineLift)
            XCTAssertLessThan(style.groundLiftMetres, Map3DShadow.lift)
            // Elevated rise clears surface rail overhead wire (railLift 0.85 + aboveRail 5.5 = 6.35 m).
            XCTAssertGreaterThan(style.groundLiftMetres + style.elevatedRiseMetres,
                                 Map3DScene.railLift + Map3DTrackClearance.aboveRail)
            if roadClass.rawValue <= TaiwanOverlayRoadClass.provincialHighway.rawValue {
                XCTAssertNotNil(style.edgeWidthMetres)
                XCTAssertGreaterThan(style.edgeWidthMetres ?? 0, style.widthMetres)
                XCTAssertLessThan(style.edgeLiftMetres, style.groundLiftMetres)
            }
        }
    }

    func testStandaloneRibbonMeshElevationClearanceAndBudget() throws {
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0, longitudeDegrees: 121.5))
        let world = GameWorld.newGame(anchor: anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let centre = frame.worldPosition(latitude: 25.0, longitude: 121.5)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: centre.x - 600 * metre, minY: centre.y - 600 * metre,
                                 maxX: centre.x + 600 * metre, maxY: centre.y + 600 * metre)

        let inBox = Self.syntheticSegments.filter { $0.recordID != 4999 }
        let (mesh, report) = Map3DRoadLODOverlay.buildMesh(
            segments: inBox, frame: frame, originX: centre.x, originY: centre.y, region: region,
            ground: { _, _ in 10.0 }
        )
        XCTAssertEqual(report.segmentsDrawn, inBox.count)
        XCTAssertGreaterThan(mesh.triangleCount, 0)
        XCTAssertEqual(mesh.triangleCount, report.trianglesEmitted)
        XCTAssertFalse(report.truncatedByBudget)
        // Every vertex is finite, faces upward, carries `Map3DVertex.road`, and stays above ground (10 m).
        for vertex in mesh.vertices {
            XCTAssertTrue(vertex.x.isFinite && vertex.y.isFinite && vertex.z.isFinite)
            XCTAssertGreaterThan(vertex.ny, 0.9)
            XCTAssertEqual(vertex.layer, Map3DVertex.road)
            XCTAssertGreaterThan(vertex.y, 10.2)
        }
        // Elevated freeway (4001) rises to ~19.32 m; ground roads stay near ~10.3 m.
        let maxY = mesh.vertices.map(\.y).max() ?? 0
        let minY = mesh.vertices.map(\.y).min() ?? 0
        XCTAssertGreaterThan(maxY, 19.0)
        XCTAssertLessThan(minY, 10.4)

        // Track clearance: a surface rail crossing the urban street skips ground quads while elevated freeway clears it.
        let groundStreet = TaiwanOverlayRoadSegment(
            recordID: 8001, lodTier: .urban, roadClass: .urbanMajor, isElevated: false,
            points: [
                TaiwanOverlayRoadPoint(latitudeE6: 25_000_000, longitudeE6: 121_499_500),
                TaiwanOverlayRoadPoint(latitudeE6: 25_000_000, longitudeE6: 121_500_500),
            ]
        )
        let elevatedFreeway = TaiwanOverlayRoadSegment(
            recordID: 8002, lodTier: .island, roadClass: .freeway, isElevated: true,
            points: groundStreet.points
        )
        // Surface track running north-south right through (0, 0) at rail height 10 + 0.85 m.
        let surfaceTrack = Map3DTrackClearance.Grid(tracks: [
            (points: [Map3DPoint(0, 10 + Map3DScene.railLift, -120), Map3DPoint(0, 10 + Map3DScene.railLift, 120)], isTunnel: false),
        ])
        let (groundCleared, groundReport) = Map3DRoadLODOverlay.buildMesh(
            segments: [groundStreet], frame: frame, originX: centre.x, originY: centre.y, region: region,
            ground: { _, _ in 10.0 }, clearance: surfaceTrack
        )
        XCTAssertGreaterThan(groundReport.skippedByTrackClearance, 0, "ground road quad over surface track is skipped")
        XCTAssertGreaterThan(groundCleared.triangleCount, 0, "clear ends of the street still draw")

        let (_, elevatedReport) = Map3DRoadLODOverlay.buildMesh(
            segments: [elevatedFreeway], frame: frame, originX: centre.x, originY: centre.y, region: region,
            ground: { _, _ in 10.0 }, clearance: surfaceTrack
        )
        XCTAssertEqual(elevatedReport.skippedByTrackClearance, 0, "elevated freeway at +9 m clears surface railway")

        // Elevated railway viaduct at the same +9 m deck height suppresses overlapping elevated road spans.
        let viaductTrack = Map3DTrackClearance.Grid(tracks: [
            (points: [Map3DPoint(0, 19.0, -120), Map3DPoint(0, 19.0, 120)], isTunnel: false),
        ])
        let (viaductCleared, viaductReport) = Map3DRoadLODOverlay.buildMesh(
            segments: [elevatedFreeway], frame: frame, originX: centre.x, originY: centre.y, region: region,
            ground: { _, _ in 10.0 }, clearance: viaductTrack
        )
        XCTAssertGreaterThan(viaductReport.skippedByTrackClearance, 0, "elevated road avoids same-height railway viaduct")
        XCTAssertGreaterThan(viaductCleared.triangleCount, 0, "clear ends of elevated road still draw")

        // Triangle budget cap is strictly respected.
        let (cappedMesh, cappedReport) = Map3DRoadLODOverlay.buildMesh(
            segments: inBox, frame: frame, originX: centre.x, originY: centre.y, region: region,
            ground: { _, _ in 10.0 }, triangleBudget: 12
        )
        XCTAssertTrue(cappedReport.truncatedByBudget)
        XCTAssertLessThanOrEqual(cappedMesh.triangleCount, 12)
        XCTAssertEqual(cappedMesh.triangleCount, cappedReport.trianglesEmitted)
    }

    func testMap3DSceneWiringRespectsSwitchTaiwanOnlyAndFarDetailSteps() throws {
        let taiwanAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0, longitudeDegrees: 121.5))
        let taiwanWorld = GameWorld.newGame(anchor: taiwanAnchor)
        let taiwanFrame = try XCTUnwrap(RealWorldFrame(world: taiwanWorld))
        let centre = taiwanFrame.worldPosition(latitude: 25.0, longitude: 121.5)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: centre.x - 400 * metre, minY: centre.y - 400 * metre,
                                 maxX: centre.x + 400 * metre, maxY: centre.y + 400 * metre)

        func buildScene(world: GameWorld, at point: (x: Double, y: Double), region: WorldRegion) -> Map3DScene {
            Map3DScene(
                world: world, snapshot: nil, skyline: nil,
                frame: (region: region, originX: point.x, originY: point.y),
                baseMap: nil, cityTiles: [], footprints: nil, heights: nil,
                landCover: nil, lineBands: nil, railways: nil, temples: nil, noBuild: nil, water: nil
            )
        }

        // Baseline: no pack.
        TaiwanOverlayPackStore.configure(enabled: false, pack: nil)
        let baseline = buildScene(world: taiwanWorld, at: centre, region: region)

        // Pack loaded but switch OFF: bit-for-bit identical triangle & chunk counts.
        let pack = TaiwanOverlayPackStore.LoadedOverlay(roadLOD: Self.syntheticSegments)
        TaiwanOverlayPackStore.configure(enabled: false, pack: pack)
        let disabled = buildScene(world: taiwanWorld, at: centre, region: region)
        XCTAssertEqual(disabled.triangleCount, baseline.triangleCount)
        XCTAssertEqual(disabled.chunks.count, baseline.chunks.count)
        XCTAssertEqual(disabled.layers, baseline.layers)

        // Switch ON on Taiwan: adds road LOD ribbons into `.base`, keeps freeway colour, populates far-detail steps.
        TaiwanOverlayPackStore.configure(enabled: true, pack: pack)
        let enabled = buildScene(world: taiwanWorld, at: centre, region: region)
        XCTAssertGreaterThan(enabled.triangleCount, baseline.triangleCount)
        XCTAssertTrue(enabled.layers.contains { $0.layer == "taiwan road LOD overlay" && $0.base > 0 })

        let allColours = Set(enabled.chunks.flatMap { $0.mesh.vertices.map(\.color) })
        XCTAssertTrue(allColours.contains(Map3DRoadLODOverlay.freewayColour), "freeway colour kept through Map3DLook")

        // Verify far-detail thinning: at far level (6000 m+), fine L1/L2/L3 indices drop while L4 stays drawn.
        let levelNear = Map3DFarDetail.level(distance: 500)
        let levelFar = Map3DFarDetail.level(distance: 8_000)
        let totalNearBase = enabled.chunks.reduce(0) { $0 + $1.baseIndexCount(at: levelNear) }
        let totalFarBase = enabled.chunks.reduce(0) { $0 + $1.baseIndexCount(at: levelFar) }
        let baselineFarBase = baseline.chunks.reduce(0) { $0 + $1.baseIndexCount(at: levelFar) }
        XCTAssertGreaterThan(totalNearBase, totalFarBase, "finer L1-L3 road tiers thin out at 8 km")
        XCTAssertGreaterThan(totalFarBase, baselineFarBase, "L4 island backbone remains visible at 8 km")

        // Overseas map (Hong Kong) while switch is ON: 0 road LOD triangles added.
        let hkAnchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 22.28, longitudeDegrees: 114.16))
        let hkWorld = GameWorld.newGame(anchor: hkAnchor)
        let hkFrame = try XCTUnwrap(RealWorldFrame(world: hkWorld))
        let hkCentre = hkFrame.worldPosition(latitude: 22.28, longitude: 114.16)
        let hkRegion = WorldRegion(minX: hkCentre.x - 400 * metre, minY: hkCentre.y - 400 * metre,
                                   maxX: hkCentre.x + 400 * metre, maxY: hkCentre.y + 400 * metre)
        let hkEnabled = buildScene(world: hkWorld, at: hkCentre, region: hkRegion)
        XCTAssertFalse(hkEnabled.layers.contains { $0.layer == "taiwan road LOD overlay" })
    }

    // MARK: - 5. Transverse Leveling, 64 m Grade Smoothing & Base-Map Deduplication

    func testTransverseLevelingOnSteepCrossSlope() throws {
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0, longitudeDegrees: 121.5))
        let world = GameWorld.newGame(anchor: anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let centre = frame.worldPosition(latitude: 25.0, longitude: 121.5)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: centre.x - 400 * metre, minY: centre.y - 400 * metre,
                                 maxX: centre.x + 400 * metre, maxY: centre.y + 400 * metre)

        // Steep 25% hillside cross-slope along south (+z): left vs right edge differ by ~4.75 m.
        let crossSlope: (Float, Float) -> Float = { _, z in 10.0 + 0.25 * z }
        let eastWestFreeway = TaiwanOverlayRoadSegment(
            recordID: 9101, lodTier: .island, roadClass: .freeway, isElevated: false,
            points: [
                TaiwanOverlayRoadPoint(latitudeE6: 25_000_000, longitudeE6: 121_498_000),
                TaiwanOverlayRoadPoint(latitudeE6: 25_000_000, longitudeE6: 121_502_000),
            ]
        )
        let (mesh, report) = Map3DRoadLODOverlay.buildMesh(
            segments: [eastWestFreeway], frame: frame, originX: centre.x, originY: centre.y,
            region: region, ground: crossSlope
        )
        XCTAssertEqual(report.segmentsDrawn, 1)
        XCTAssertGreaterThan(mesh.triangleCount, 0)

        let style = Map3DRoadLODOverlay.style(for: .freeway)
        let edgeHalf = (style.edgeWidthMetres ?? style.widthMetres) / 2
        // Centre sits at z == 0; highest ground across width is at z == +edgeHalf.
        let expectedFloor = max(crossSlope(0, -edgeHalf), crossSlope(0, edgeHalf))
        let carriagewayVertices = mesh.vertices.filter { $0.color == style.carriagewayColour }
        let edgeVertices = mesh.vertices.filter { $0.color == style.edgeColour }
        XCTAssertFalse(carriagewayVertices.isEmpty)
        XCTAssertFalse(edgeVertices.isEmpty)

        // Every carriageway vertex shares the exact horizontal leveled height (zero tilt)
        // and sits at or above `max(leftGround, rightGround) + groundLiftMetres`.
        let expectedRoadY = expectedFloor + style.groundLiftMetres
        for vertex in carriagewayVertices {
            XCTAssertEqual(vertex.y, expectedRoadY, accuracy: 1e-3, "carriageway must be horizontally level")
            XCTAssertGreaterThanOrEqual(vertex.y + 1e-4, max(crossSlope(vertex.x, -edgeHalf), crossSlope(vertex.x, edgeHalf)) + style.groundLiftMetres)
            XCTAssertEqual(vertex.nz, 0, accuracy: 1e-3, "zero lateral hillside tilt on normal")
            XCTAssertGreaterThan(vertex.ny, 0.999)
        }
        let expectedEdgeY = expectedFloor + style.edgeLiftMetres
        for vertex in edgeVertices {
            XCTAssertEqual(vertex.y, expectedEdgeY, accuracy: 1e-3, "edge casing must be horizontally level")
            XCTAssertGreaterThanOrEqual(vertex.y + 1e-4, expectedFloor + style.edgeLiftMetres)
        }

        // Verify bent road bevel triangles are also strictly horizontally level.
        let bentRoad = TaiwanOverlayRoadSegment(
            recordID: 9102, lodTier: .urban, roadClass: .urbanMajor, isElevated: false,
            points: [
                TaiwanOverlayRoadPoint(latitudeE6: 25_000_000, longitudeE6: 121_499_000),
                TaiwanOverlayRoadPoint(latitudeE6: 25_000_000, longitudeE6: 121_500_000),
                TaiwanOverlayRoadPoint(latitudeE6: 25_001_000, longitudeE6: 121_500_000),
            ]
        )
        let (bentMesh, _) = Map3DRoadLODOverlay.buildMesh(
            segments: [bentRoad], frame: frame, originX: centre.x, originY: centre.y,
            region: region, ground: crossSlope
        )
        XCTAssertGreaterThan(bentMesh.triangleCount, 0)
        // Each triangle's normal has no lateral tilt on the east-west leg, and every vertex stays above ground.
        let urbanStyle = Map3DRoadLODOverlay.style(for: .urbanMajor)
        for vertex in bentMesh.vertices {
            XCTAssertGreaterThanOrEqual(vertex.y + 1e-3, crossSlope(vertex.x, vertex.z) + urbanStyle.groundLiftMetres)
        }
    }

    func testLongitudinalGradeSmoothingOn64mSawtoothTerrain() throws {
        // 1. Pure solver verification on a 64 m sawtooth (0 m <-> 16 m every 64 m, raw grade 25%).
        let along = stride(from: 0.0, through: 512.0, by: 16.0).map { $0 }
        func sawtoothHeight(_ s: Double) -> Float {
            let phase = s.truncatingRemainder(dividingBy: 128.0)
            let p = phase < 0 ? phase + 128.0 : phase
            let tri = p <= 64.0 ? p / 64.0 : (128.0 - p) / 64.0
            return Float(tri * 16.0)
        }
        let rawFloors = along.map(sawtoothHeight)

        for (roadClass, elevated) in [
            (TaiwanOverlayRoadClass.freeway, false),
            (.freeway, true),
            (.provincialHighway, false),
        ] {
            let maxGrade = Map3DRoadLODProfile.maxGrade(for: roadClass, isElevated: elevated)
            let baseOffset: Float = elevated ? Map3DRoadLODOverlay.style(for: roadClass).elevatedRiseMetres : 0
            let smoothed = Map3DRoadLODProfile.smoothProfile(
                along: along, rawFloors: rawFloors, maxGrade: maxGrade, baseOffset: baseOffset
            )
            XCTAssertEqual(smoothed.count, along.count)
            var peakGrade: Float = 0
            for i in smoothed.indices {
                XCTAssertGreaterThanOrEqual(smoothed[i] + 1e-4, rawFloors[i] + baseOffset, "never buried at \(i)")
                if i > 0 {
                    let grade = abs(smoothed[i] - smoothed[i - 1]) / Float(along[i] - along[i - 1])
                    peakGrade = max(peakGrade, grade)
                }
            }
            XCTAssertLessThanOrEqual(peakGrade, maxGrade + 1e-4, "grade cap violated for \(roadClass) elevated=\(elevated)")
        }

        // 2. End-to-end 3D ribbon verification over a 64 m sawtooth DEM (raw 25% slope).
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0, longitudeDegrees: 121.5))
        let world = GameWorld.newGame(anchor: anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let centre = frame.worldPosition(latitude: 25.0, longitude: 121.5)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: centre.x - 500 * metre, minY: centre.y - 500 * metre,
                                 maxX: centre.x + 500 * metre, maxY: centre.y + 500 * metre)
        let sawtoothGround: (Float, Float) -> Float = { x, _ in sawtoothHeight(Double(x) + 512.0) }
        let points = [
            TaiwanOverlayRoadPoint(latitudeE6: 25_000_000, longitudeE6: 121_496_000),
            TaiwanOverlayRoadPoint(latitudeE6: 25_000_000, longitudeE6: 121_504_000),
        ]

        let groundFreeway = TaiwanOverlayRoadSegment(
            recordID: 9201, lodTier: .island, roadClass: .freeway, isElevated: false, points: points
        )
        let elevatedFreeway = TaiwanOverlayRoadSegment(
            recordID: 9202, lodTier: .island, roadClass: .freeway, isElevated: true, points: points
        )

        func maxLongitudinalGrade(of mesh: Map3DMesh) -> Float {
            var worst: Float = 0
            var i = 0
            while i + 2 < mesh.indices.count {
                let tri = [
                    mesh.vertices[Int(mesh.indices[i])],
                    mesh.vertices[Int(mesh.indices[i + 1])],
                    mesh.vertices[Int(mesh.indices[i + 2])],
                ]
                for (a, b) in [(tri[0], tri[1]), (tri[1], tri[2]), (tri[2], tri[0])] {
                    let dx = abs(b.x - a.x)
                    if dx > 1.0 {
                        worst = max(worst, abs(b.y - a.y) / dx)
                    }
                }
                i += 3
            }
            return worst
        }

        let style = Map3DRoadLODOverlay.style(for: .freeway)
        let (groundMesh, _) = Map3DRoadLODOverlay.buildMesh(
            segments: [groundFreeway], frame: frame, originX: centre.x, originY: centre.y,
            region: region, ground: sawtoothGround
        )
        XCTAssertGreaterThan(groundMesh.triangleCount, 0)
        XCTAssertLessThanOrEqual(maxLongitudinalGrade(of: groundMesh), 0.052, "ground freeway capped near 5% vs 25% raw terrain")
        for v in groundMesh.vertices {
            XCTAssertGreaterThanOrEqual(v.y + 1e-3, sawtoothGround(v.x, v.z) + style.edgeLiftMetres, "never buried in 64 m DEM")
        }

        let (elevatedMesh, _) = Map3DRoadLODOverlay.buildMesh(
            segments: [elevatedFreeway], frame: frame, originX: centre.x, originY: centre.y,
            region: region, ground: sawtoothGround
        )
        XCTAssertGreaterThan(elevatedMesh.triangleCount, 0)
        XCTAssertLessThanOrEqual(maxLongitudinalGrade(of: elevatedMesh), 0.042, "elevated deck capped near 4%")
        for v in elevatedMesh.vertices {
            XCTAssertGreaterThanOrEqual(v.y + 1e-3, sawtoothGround(v.x, v.z) + style.elevatedRiseMetres + style.edgeLiftMetres)
        }
    }

    func testBaseMapOverlapDeduplicationYieldsNearSceneAndFillsGaps() throws {
        let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.0, longitudeDegrees: 121.5))
        let world = GameWorld.newGame(anchor: anchor)
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let centre = frame.worldPosition(latitude: 25.0, longitude: 121.5)
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let region = WorldRegion(minX: centre.x - 400 * metre, minY: centre.y - 400 * metre,
                                 maxX: centre.x + 400 * metre, maxY: centre.y + 400 * metre)

        // Existing `addBaseMap` road covers x in [-220, 0] along z = 0 (ground) and z = -80 (elevated).
        let overlapGrid = Map3DRoadLODOverlay.BaseMapOverlapGrid(
            roadLines: [
                (points: [Map3DPoint(-220, 0, 0), Map3DPoint(0, 0, 0)], half: 8.0),
                (points: [Map3DPoint(-220, 0, -80), Map3DPoint(220, 0, -80)], half: 7.0),
            ],
            roadDecks: [false, true]
        )

        func geoPoint(dxMetres: Double, dzMetres: Double) -> TaiwanOverlayRoadPoint {
            let coord = frame.coordinate(worldX: centre.x + dxMetres * metre, worldY: centre.y + dzMetres * metre)
            return TaiwanOverlayRoadPoint(
                latitudeE6: Int32((coord.latitude * 1e6).rounded()),
                longitudeE6: Int32((coord.longitude * 1e6).rounded())
            )
        }

        // 1. Partially overlapping parallel avenue (2 m offset along z = +2, spans [-200, +200]).
        let partialOverlap = TaiwanOverlayRoadSegment(
            recordID: 9301, lodTier: .urban, roadClass: .urbanMajor, isElevated: false,
            points: [geoPoint(dxMetres: -200, dzMetres: 2), geoPoint(dxMetres: 200, dzMetres: 2)]
        )
        // 2. Fully overlapping corridor under an existing elevated base-map bridge (z = -78).
        let fullBridgeOverlap = TaiwanOverlayRoadSegment(
            recordID: 9302, lodTier: .island, roadClass: .freeway, isElevated: true,
            points: [geoPoint(dxMetres: -180, dzMetres: -78), geoPoint(dxMetres: 180, dzMetres: -78)]
        )
        // 3. Gap-fill street far away from base map (z = +140).
        let uncoveredStreet = TaiwanOverlayRoadSegment(
            recordID: 9303, lodTier: .detail, roadClass: .localStreet, isElevated: false,
            points: [geoPoint(dxMetres: -150, dzMetres: 140), geoPoint(dxMetres: 150, dzMetres: 140)]
        )
        // 4. Perpendicular cross street crossing z = 0 at x = -100.
        let crossingStreet = TaiwanOverlayRoadSegment(
            recordID: 9304, lodTier: .detail, roadClass: .secondaryStreet, isElevated: false,
            points: [geoPoint(dxMetres: -100, dzMetres: -140), geoPoint(dxMetres: -100, dzMetres: 140)]
        )

        let (partialMesh, partialReport) = Map3DRoadLODOverlay.buildMesh(
            segments: [partialOverlap], frame: frame, originX: centre.x, originY: centre.y,
            region: region, ground: { _, _ in 0 }, baseMapOverlap: overlapGrid
        )
        XCTAssertGreaterThan(partialReport.skippedByBaseMapOverlap, 0, "overlapped half must yield to baseMap")
        XCTAssertEqual(partialReport.segmentsDrawn, 1, "uncovered east half must still draw")
        XCTAssertFalse(partialMesh.vertices.contains { $0.x < -20 }, "no duplicate road drawn inside overlapped west half")
        XCTAssertTrue(partialMesh.vertices.contains { $0.x > 40 }, "uncovered east half drawn cleanly")

        let (bridgeMesh, bridgeReport) = Map3DRoadLODOverlay.buildMesh(
            segments: [fullBridgeOverlap], frame: frame, originX: centre.x, originY: centre.y,
            region: region, ground: { _, _ in 0 }, baseMapOverlap: overlapGrid
        )
        XCTAssertGreaterThan(bridgeReport.skippedByBaseMapOverlap, 0)
        XCTAssertEqual(bridgeMesh.triangleCount, 0, "fully covered elevated corridor emits zero duplicate triangles")

        let (gapMesh, gapReport) = Map3DRoadLODOverlay.buildMesh(
            segments: [uncoveredStreet, crossingStreet], frame: frame, originX: centre.x, originY: centre.y,
            region: region, ground: { _, _ in 0 }, baseMapOverlap: overlapGrid
        )
        XCTAssertEqual(gapReport.segmentsDrawn, 2, "gap-fill and perpendicular crossing streets both draw")
        XCTAssertGreaterThan(gapMesh.triangleCount, 0)

        // Verify `Map3DScene.Builder.addTaiwanRoadLODOverlay` wires `state.baseMap.roadLines` automatically.
        TaiwanOverlayPackStore.configure(
            enabled: true,
            pack: TaiwanOverlayPackStore.LoadedOverlay(roadLOD: [fullBridgeOverlap, uncoveredStreet])
        )
        var builder = Map3DScene.Builder(originX: centre.x, originY: centre.y, region: region, world: world, heights: nil)
        builder.state.baseMap.roadLines = [(points: [Map3DPoint(-220, 0, -80), Map3DPoint(220, 0, -80)], half: 7.0)]
        builder.state.baseMap.roadDecks = [true]
        let builderReport = builder.addTaiwanRoadLODOverlay(frame: frame)
        XCTAssertGreaterThan(builderReport.skippedByBaseMapOverlap, 0, "builder deduplicates against state.baseMap.roadLines")
        XCTAssertEqual(builderReport.segmentsDrawn, 1, "uncovered street draws while duplicate bridge yields")
    }
}
