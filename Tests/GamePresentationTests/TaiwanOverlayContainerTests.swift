#if canImport(CryptoKit)
import CryptoKit
#endif
@testable import GamePresentation
import XCTest

/// Decision 1573: the `TWX1` container, its four layers and the pure-Swift
/// signature check, on made-up boxes and made-up coordinates only.
final class TaiwanOverlayContainerTests: XCTestCase {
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

    private static func hexText(_ bytes: [UInt8]) -> String {
        bytes.map { String(($0 >> 4), radix: 16) + String($0 & 0xF, radix: 16) }.joined()
    }

    /// A 20 × 20 × 30 m box round the origin, in centimetres: walls in
    /// palette 0, the roof in palette 1.
    private static let box: [UInt8] = {
        let corners: [(x: Int16, y: Int16)] = [(-1000, -1000), (1000, -1000), (1000, 1000), (-1000, 1000)]
        let vertices = corners.map { (x: $0.x, y: $0.y, z: UInt16(0)) } + corners.map { (x: $0.x, y: $0.y, z: UInt16(3000)) }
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

    /// The box's far version: a 4-sided pyramid on the same plan.
    private static let pyramid: [UInt8] = TaiwanOverlayWriter.mesh(
        vertices: [(-1000, -1000, 0), (1000, -1000, 0), (1000, 1000, 0), (-1000, 1000, 0), (0, 0, 3000)],
        triangles: [(0, 1, 4, 0), (1, 2, 4, 0), (2, 3, 4, 1), (3, 0, 4, 1)])

    private static let palette = [Map3DPalette.concrete, Map3DPalette.roof]

    private static func boxMesh(id: UInt32, station: UInt32? = nil, far: [UInt8]? = pyramid,
                                latitudeE6: Int32 = 25_000_000, longitudeE6: Int32 = 121_500_000) -> TaiwanOverlayMesh {
        TaiwanOverlayMesh(recordID: id, latitudeE6: latitudeE6, longitudeE6: longitudeE6, stationKey: station,
                          palette: palette, near: box, far: far)
    }

    private static let heightEntries: [(key: UInt64, storeys: UInt8)] = [
        (TaiwanOverlayHeights.key(tileX: 54_000, tileY: 28_000, index: 1), 12),
        (TaiwanOverlayHeights.key(tileX: 54_000, tileY: 28_000, index: 2), 25),
        (TaiwanOverlayHeights.key(tileX: 54_000, tileY: 28_001, index: 0), 7),
    ]

    private static let heightsFile = TaiwanOverlayWriter.container(
        layer: .heights, chunks: [(id: 1, payload: TaiwanOverlayWriter.heightsChunk(heightEntries))])

    // RFC 8032 §7.1, TESTS 1–3 (public test keys).
    private static let rfcVectors: [(key: String, message: String, signature: String)] = [
        ("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a", "",
         "e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b"),
        ("3d4017c3e843895a92b70aa74d1b7ebc9c982ccf2ec4968cc0cd55f12af4660c", "72",
         "92a009a9f0d4cab8720e820b5f642540a2b27b5416503f8fb3762223ebdb69da085ac1e43e15996e458f3613d0f11d8c387b2eaeb4302aeeb00d291612bb0c00"),
        ("fc51cd8e6218a1a38da47ed00230f0580816ed13ba3303ac5deb911548908025", "af82",
         "6291d657deec24024827e69c3abe01a30ce548a284743a445e3680d7db5ac3ac18ff9b538d16f290ae67f760984dc6594a7c15e9716ed28dc027beceea1ec40a"),
    ]

    /// `heightsFile` signed with RFC 8032 TEST 1's (public) secret key,
    /// made once with CryptoKit; checked on Linux too.
    private static let heightsFileSignature = hex(
        "ad559301e887dd87b76d3c5bfa10a0b68a3c7a64155b706f8962514c6ec0d4be06cf39fd7485c84ccc82c0f139915248f173f83d98653cd8243c4cc7b543b80d")

    // MARK: Hashes

    func testSHA256AndSHA512KnownAnswers() {
        XCTAssertEqual(Self.hexText(TaiwanOverlayCrypto.sha256(Array("abc".utf8))),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        XCTAssertEqual(Self.hexText(TaiwanOverlayCrypto.sha256([])),
                       "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
        XCTAssertEqual(Self.hexText(TaiwanOverlayCrypto.sha512(Array("abc".utf8))),
                       "ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f")
        XCTAssertEqual(Self.hexText(TaiwanOverlayCrypto.sha512([])),
                       "cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e")
    }

    // MARK: Ed25519

    func testRFC8032VectorsVerify() {
        for vector in Self.rfcVectors {
            XCTAssertTrue(TaiwanOverlayCrypto.ed25519Verify(signature: Self.hex(vector.signature),
                                                            message: Self.hex(vector.message),
                                                            publicKey: Self.hex(vector.key)), vector.key)
        }
    }

    func testOneFlippedBitOrAnotherKeyFails() {
        let vector = Self.rfcVectors[2]
        let key = Self.hex(vector.key), message = Self.hex(vector.message), signature = Self.hex(vector.signature)
        for bit in [0, 7, 255, 256, 300, 511] {
            var bad = signature
            bad[bit / 8] ^= UInt8(1) << UInt8(bit % 8)
            XCTAssertFalse(TaiwanOverlayCrypto.ed25519Verify(signature: bad, message: message, publicKey: key), "signature bit \(bit)")
        }
        var badMessage = message
        badMessage[0] ^= 1
        XCTAssertFalse(TaiwanOverlayCrypto.ed25519Verify(signature: signature, message: badMessage, publicKey: key))
        XCTAssertFalse(TaiwanOverlayCrypto.ed25519Verify(signature: signature, message: message, publicKey: Self.hex(Self.rfcVectors[0].key)))
        var badKey = key
        badKey[5] ^= 0x10
        XCTAssertFalse(TaiwanOverlayCrypto.ed25519Verify(signature: signature, message: message, publicKey: badKey))
        XCTAssertFalse(TaiwanOverlayCrypto.ed25519Verify(signature: Array(signature.dropLast()), message: message, publicKey: key))
        XCTAssertFalse(TaiwanOverlayCrypto.ed25519Verify(signature: signature, message: message, publicKey: Array(key.dropLast())))
    }

    /// RFC 8032 §5.1.7: S + L is the same point but must be refused.
    func testMalleableSignatureFails() {
        let vector = Self.rfcVectors[0]
        var signature = Self.hex(vector.signature)
        let order: [UInt8] = [0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58, 0xd6, 0x9c, 0xf7, 0xa2, 0xde, 0xf9, 0xde, 0x14]
            + [UInt8](repeating: 0, count: 15) + [0x10]
        var carry = 0
        for i in 0..<32 {
            let sum = Int(signature[32 + i]) + Int(order[i]) + carry
            signature[32 + i] = UInt8(sum & 0xFF)
            carry = sum >> 8
        }
        XCTAssertFalse(TaiwanOverlayCrypto.ed25519Verify(signature: signature, message: [], publicKey: Self.hex(vector.key)))
    }

    #if canImport(CryptoKit)
    func testCryptoKitAgrees() throws {
        // RFC 8032 TEST 1's seed gives its public key in CryptoKit too.
        let seed = Self.hex("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60")
        let rfcKey = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
        XCTAssertEqual(Array(rfcKey.publicKey.rawRepresentation), Self.hex(Self.rfcVectors[0].key))
        XCTAssertTrue(rfcKey.publicKey.isValidSignature(Self.heightsFileSignature, for: Self.heightsFile))

        let key = Curve25519.Signing.PrivateKey()
        let publicKey = Array(key.publicKey.rawRepresentation)
        for length in [0, 1, 55, 56, 63, 64, 111, 112, 127, 128, 129, 1000] {
            let message = (0..<length).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 7) }
            XCTAssertEqual(TaiwanOverlayCrypto.sha256(message), Array(SHA256.hash(data: message)), "sha256 \(length)")
            XCTAssertEqual(TaiwanOverlayCrypto.sha512(message), Array(SHA512.hash(data: message)), "sha512 \(length)")
            let signature = Array(try key.signature(for: message))
            XCTAssertTrue(TaiwanOverlayCrypto.ed25519Verify(signature: signature, message: message, publicKey: publicKey), "\(length)")
            var bad = signature
            bad[length % 64] ^= 0x01
            XCTAssertFalse(TaiwanOverlayCrypto.ed25519Verify(signature: bad, message: message, publicKey: publicKey), "\(length)")
        }

        let packKey = Curve25519.Signing.PrivateKey()
        let city = TaiwanOverlayWriter.container(layer: .cityLandmarks,
                                                 chunks: [(id: 7, payload: TaiwanOverlayWriter.meshChunk([Self.boxMesh(id: 1)]))])
        let packSignature = Array(try packKey.signature(for: city))
        XCTAssertEqual(try TaiwanOverlayReader.read(city, signature: packSignature,
                                                    trustedKeys: [Array(packKey.publicKey.rawRepresentation)]).layer,
                       .cityLandmarks)
    }
    #endif

    // MARK: Signed reading

    func testSignedReadNeedsATrustedKey() throws {
        let rfcKey = Self.hex(Self.rfcVectors[0].key)
        let pack = try TaiwanOverlayReader.read(Self.heightsFile, signature: Self.heightsFileSignature,
                                                trustedKeys: [Self.hex(Self.rfcVectors[1].key), rfcKey], expecting: .heights)
        XCTAssertEqual(pack.layer, .heights)
        // No key shipped yet: nothing loads.
        XCTAssertTrue(TaiwanOverlayReader.trustedKeys.isEmpty)
        XCTAssertThrowsError(try TaiwanOverlayReader.read(Self.heightsFile, signature: Self.heightsFileSignature)) {
            XCTAssertEqual($0 as? TaiwanOverlayError, .badSignature)
        }
        XCTAssertThrowsError(try TaiwanOverlayReader.read(Self.heightsFile, signature: Self.heightsFileSignature,
                                                          trustedKeys: [Self.hex(Self.rfcVectors[2].key)])) {
            XCTAssertEqual($0 as? TaiwanOverlayError, .badSignature)
        }
        var tampered = Self.heightsFile
        tampered[tampered.count - 40] ^= 0x01
        XCTAssertThrowsError(try TaiwanOverlayReader.read(tampered, signature: Self.heightsFileSignature, trustedKeys: [rfcKey])) {
            XCTAssertEqual($0 as? TaiwanOverlayError, .badSignature)
        }
    }

    // MARK: Round trips

    func testHeightsRoundTripAndOfficialHeightsAreKept() throws {
        guard case .heights(let heights) = try TaiwanOverlayReader.read(Self.heightsFile, expecting: .heights) else {
            return XCTFail("not heights")
        }
        XCTAssertEqual(heights.keys, Self.heightEntries.map(\.key))
        XCTAssertEqual(heights.storeys, Self.heightEntries.map(\.storeys))
        let key = Self.heightEntries[1].key
        XCTAssertEqual(heights.storeys(forKey: key), 25)
        XCTAssertNil(heights.storeys(forKey: key + 1_000))
        // Only a guess or a tag gives way.
        XCTAssertEqual(heights.storeys(forKey: key, current: 3, from: .guess), 25)
        XCTAssertEqual(heights.storeys(forKey: key, current: 3, from: .tags), 25)
        for official: Map3DFootprints.StoreysFrom in [.permits, .cityMap, .nlsc, .landsd, .mml] {
            XCTAssertEqual(heights.storeys(forKey: key, current: 3, from: official), 3, "\(official)")
        }
        XCTAssertEqual(heights.storeys(forKey: key + 1_000, current: 3, from: .guess), 3)
    }

    func testRailCorridorRoundTripAndStudioStationsWin() throws {
        let studio = TaiwanOverlaySpec.stationKey(Map3DStudioStation.yuli.rawValue)
        let fresh = TaiwanOverlaySpec.stationKey("station-test-0001")
        let meshes = [Self.boxMesh(id: 10), Self.boxMesh(id: 11, station: studio, far: nil),
                      Self.boxMesh(id: 12, station: fresh)]
        let file = TaiwanOverlayWriter.container(
            layer: .railCorridor, chunks: [(id: 1, payload: TaiwanOverlayWriter.meshChunk(Array(meshes[0...1]))),
                                           (id: 2, payload: TaiwanOverlayWriter.meshChunk([meshes[2]]))])
        guard case .railCorridor(let read) = try TaiwanOverlayReader.read(file, expecting: .railCorridor) else {
            return XCTFail("not a rail corridor")
        }
        XCTAssertEqual(read, meshes)
        XCTAssertTrue(TaiwanOverlayRailCorridor.studioStationKeys.contains(studio))
        let drawn = TaiwanOverlayRailCorridor.drawable(read, studioStations: TaiwanOverlayRailCorridor.studioStationKeys)
        XCTAssertEqual(drawn.map(\.recordID), [10, 12])
        // A station the studio finishes later replaces the pack's too.
        XCTAssertEqual(TaiwanOverlayRailCorridor.drawable(read, studioStations: [studio, fresh]).map(\.recordID), [10])

        // One station, two buildings: refused, so two are never drawn.
        let twice = TaiwanOverlayWriter.container(
            layer: .railCorridor,
            chunks: [(id: 1, payload: TaiwanOverlayWriter.meshChunk([Self.boxMesh(id: 1, station: fresh),
                                                                     Self.boxMesh(id: 2, station: fresh)]))])
        XCTAssertThrowsError(try TaiwanOverlayReader.read(twice)) {
            XCTAssertEqual($0 as? TaiwanOverlayError, .badRecord(chunk: 0, record: 1, .duplicateStation))
        }
    }

    func testCityLandmarksRoundTripDecodeAsLandmarkMeshes() throws {
        var glassy = Self.boxMesh(id: 5)
        glassy.palette = [Map3DPalette.paneSky, Map3DPalette.cityRoofs[0].color]
        glassy.glass = [0]
        let file = TaiwanOverlayWriter.container(
            layer: .cityLandmarks, chunks: [(id: 3, payload: TaiwanOverlayWriter.meshChunk([Self.boxMesh(id: 4), glassy]))])
        guard case .cityLandmarks(let read) = try TaiwanOverlayReader.read(file, expecting: .cityLandmarks) else {
            return XCTFail("not city landmarks")
        }
        XCTAssertEqual(read, [Self.boxMesh(id: 4), glassy])
        for mesh in read {
            XCTAssertNotNil(LandmarkMesh.decodedLandmark(mesh.near, full: true, palette: mesh.palette, glass: mesh.glass))
            XCTAssertNotNil(LandmarkMesh.decodedLandmark(mesh.far ?? [], full: false, palette: mesh.palette, glass: mesh.glass))
        }
        XCTAssertThrowsError(try TaiwanOverlayReader.read(file, expecting: .railCorridor)) {
            XCTAssertEqual($0 as? TaiwanOverlayError, .wrongLayer(.cityLandmarks))
        }
    }

    func testAllOverlayLayersAreEnumerated() {
        XCTAssertEqual(TaiwanOverlayLayer.allCases.map(\.rawValue), [1, 2, 3, 4, 5])
        XCTAssertEqual(TaiwanOverlayLayer(rawValue: 5), .roadLOD)
        XCTAssertNil(TaiwanOverlayLayer(rawValue: 6))
    }

    func testPlaceNamesRoundTripAndLookup() throws {
        let places = [
            TaiwanOverlayPlace(kind: .sight, latitudeE6: 25_000_000, longitudeE6: 121_500_000, name: "合成景點甲"),
            TaiwanOverlayPlace(kind: .temple, latitudeE6: 25_001_000, longitudeE6: 121_500_000, name: "Test Temple B"),
            TaiwanOverlayPlace(kind: .school, latitudeE6: 25_010_000, longitudeE6: 121_510_000, name: "測試學校"),
        ]
        let file = TaiwanOverlayWriter.container(layer: .placeNames,
                                                 chunks: [(id: 1, payload: TaiwanOverlayWriter.placesChunk(places))])
        guard case .placeNames(let read) = try TaiwanOverlayReader.read(file, expecting: .placeNames) else {
            return XCTFail("not place names")
        }
        XCTAssertEqual(read, places)
        XCTAssertEqual(TaiwanOverlayPlaces.nearest(read, latitude: 25.0009, longitude: 121.5, within: 50)?.name, "Test Temple B")
        XCTAssertNil(TaiwanOverlayPlaces.nearest(read, latitude: 24.9, longitude: 121.5, within: 500))
    }

    // MARK: Refusals

    private func assertRefused(_ bytes: [UInt8], _ expected: TaiwanOverlayError,
                               file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertThrowsError(try TaiwanOverlayReader.read(bytes), file: file, line: line) {
            XCTAssertEqual($0 as? TaiwanOverlayError, expected, file: file, line: line)
        }
    }

    func testFramingErrors() {
        let good = Self.heightsFile
        assertRefused(Array(good.dropLast()), .truncated(at: good.count - 1))
        assertRefused(good + [0], .trailingBytes(1))
        assertRefused([], .truncated(at: 0))
        var magic = good
        magic[0] = UInt8(ascii: "X")
        assertRefused(magic, .badMagic)
        assertRefused(TaiwanOverlayWriter.container(layer: .heights, chunks: [], version: 2), .unsupportedVersion(2))
        var layer = good
        layer[6] = 9
        assertRefused(layer, .unknownLayer(9))
        var flags = good
        flags[7] = 1
        assertRefused(flags, .reservedBits(at: 7))
        var compression = good
        compression[24] = 1
        assertRefused(compression, .unsupportedCompression(1))
        var reserved = good
        reserved[25] = 1
        assertRefused(reserved, .reservedBits(at: 25))
        var payload = good
        payload[30] ^= 0x01
        assertRefused(payload, .checksumMismatch)
        var hugeCount = good
        hugeCount[8] = 0xFF
        hugeCount[11] = 0x7F
        assertRefused(hugeCount, .truncated(at: good.count))
        let disordered = TaiwanOverlayWriter.container(layer: .heights, chunks: [(id: 2, payload: [0, 0, 0, 0]),
                                                                                (id: 2, payload: [0, 0, 0, 0])])
        assertRefused(disordered, .chunkOutOfOrder(chunk: 1))
        var gap = TaiwanOverlayWriter.container(layer: .heights, chunks: [(id: 1, payload: [0, 0, 0, 0])])
        gap[16] = 99
        assertRefused(gap, .chunkOutOfOrder(chunk: 0))
        let tooMany = TaiwanOverlayWriter.container(layer: .heights, chunks: [(id: 1, payload: [0xFF, 0xFF, 0xFF, 0x0F])])
        assertRefused(tooMany, .truncated(at: tooMany.count - TaiwanOverlaySpec.checksumBytes))
        let leftOver = TaiwanOverlayWriter.container(layer: .heights, chunks: [(id: 1, payload: [0, 0, 0, 0, 9])])
        assertRefused(leftOver, .trailingBytes(1))
        assertRefused([UInt8](repeating: 0, count: TaiwanOverlaySpec.maximumBytes + 1), .tooLarge(TaiwanOverlaySpec.maximumBytes + 1))
    }

    func testRecordErrors() {
        func city(_ meshes: [TaiwanOverlayMesh]) -> [UInt8] {
            TaiwanOverlayWriter.container(layer: .cityLandmarks, chunks: [(id: 1, payload: TaiwanOverlayWriter.meshChunk(meshes))])
        }
        var outOfRange = Self.boxMesh(id: 1)
        outOfRange.near = TaiwanOverlayWriter.mesh(vertices: [(0, 0, 0), (100, 0, 0), (0, 100, 0)], triangles: [(0, 1, 3, 0)])
        assertRefused(city([outOfRange]), .badRecord(chunk: 0, record: 0, .vertexIndex))
        var badPaint = Self.boxMesh(id: 1)
        badPaint.near = TaiwanOverlayWriter.mesh(vertices: [(0, 0, 0), (100, 0, 0), (0, 100, 0)], triangles: [(0, 1, 2, 2)])
        assertRefused(city([badPaint]), .badRecord(chunk: 0, record: 0, .paletteIndex))
        var shortMesh = Self.boxMesh(id: 1)
        shortMesh.near = Array(Self.box.dropLast())
        assertRefused(city([shortMesh]), .badRecord(chunk: 0, record: 0, .meshLength))
        var colour = Self.boxMesh(id: 1)
        colour.palette = [Map3DPalette.concrete, 0xFF00_FF00]
        assertRefused(city([colour]), .badRecord(chunk: 0, record: 0, .colourNotAllowed(0xFF00_FF00)))
        var tooManyColours = Self.boxMesh(id: 1)
        tooManyColours.palette = [UInt32](repeating: Map3DPalette.concrete, count: 7)
        assertRefused(city([tooManyColours]), .badRecord(chunk: 0, record: 0, .paletteSize))
        assertRefused(city([Self.boxMesh(id: 1, far: nil)]), .badRecord(chunk: 0, record: 0, .missingFar))
        assertRefused(city([Self.boxMesh(id: 1, far: TaiwanOverlayWriter.mesh(
            vertices: [(-2000, 0, 0), (0, 0, 0), (0, 100, 0)], triangles: [(0, 1, 2, 0)]))]),
            .badRecord(chunk: 0, record: 0, .farWiderThanNear))
        var busierFar = Self.box
        // The triangle count follows the 8 vertices: 10 walls and roof, one more.
        busierFar[2 + 8 * 6] = 11
        busierFar += [0, 0, 1, 0, 2, 0, 0]
        assertRefused(city([Self.boxMesh(id: 1, far: busierFar)]), .badRecord(chunk: 0, record: 0, .farNotSimpler))
        assertRefused(city([Self.boxMesh(id: 1), Self.boxMesh(id: 1)]), .badRecord(chunk: 0, record: 1, .duplicateRecordID))
        assertRefused(city([Self.boxMesh(id: 1, latitudeE6: 91_000_000)]), .badRecord(chunk: 0, record: 0, .coordinate))
        // A station building belongs to the rail corridor, never the city.
        assertRefused(city([Self.boxMesh(id: 1, station: 42)]), .badRecord(chunk: 0, record: 0, .flags))

        let unsorted = TaiwanOverlayWriter.container(layer: .heights, chunks: [(id: 1, payload: TaiwanOverlayWriter.heightsChunk(
            [(key: 5, storeys: 3), (key: 5, storeys: 4)]))])
        assertRefused(unsorted, .badRecord(chunk: 0, record: 1, .keyOrder))
        let zeroStoreys = TaiwanOverlayWriter.container(layer: .heights, chunks: [(id: 1, payload: TaiwanOverlayWriter.heightsChunk(
            [(key: 5, storeys: 0)]))])
        assertRefused(zeroStoreys, .badRecord(chunk: 0, record: 0, .storeys))

        var badName = TaiwanOverlayWriter.placesChunk([TaiwanOverlayPlace(kind: .sight, latitudeE6: 0, longitudeE6: 0, name: "ab")])
        badName[badName.count - 1] = 0xFF
        assertRefused(TaiwanOverlayWriter.container(layer: .placeNames, chunks: [(id: 1, payload: badName)]),
                      .badRecord(chunk: 0, record: 0, .name))
        var badKind = TaiwanOverlayWriter.placesChunk([TaiwanOverlayPlace(kind: .sight, latitudeE6: 0, longitudeE6: 0, name: "ab")])
        badKind[12] = 9
        assertRefused(TaiwanOverlayWriter.container(layer: .placeNames, chunks: [(id: 1, payload: badKind)]),
                      .badRecord(chunk: 0, record: 0, .placeKind))
    }

    /// Every cut and every single flipped byte of a good file is refused
    /// cleanly or read; nothing traps.
    func testEveryCutAndFlipIsHandled() {
        let file = TaiwanOverlayWriter.container(layer: .railCorridor, chunks: [
            (id: 1, payload: TaiwanOverlayWriter.meshChunk([Self.boxMesh(id: 1, station: 3)])),
        ])
        XCTAssertNoThrow(try TaiwanOverlayReader.read(file))
        for length in 0..<file.count {
            XCTAssertThrowsError(try TaiwanOverlayReader.read(Array(file[0..<length])), "cut at \(length)")
        }
        for index in file.indices {
            var flipped = file
            flipped[index] ^= 0xA5
            XCTAssertThrowsError(try TaiwanOverlayReader.read(flipped), "flip at \(index)")
        }
    }
}
