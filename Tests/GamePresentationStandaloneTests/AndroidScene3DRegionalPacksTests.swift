import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1716: every live region's `M3DA` v2 pack for Android's Play
/// Asset Delivery (``AndroidScene3DRegionalPacks``) is valid, the same on
/// every call, Taipei's the bundled pack's bytes, and within its budget.
///
/// Decision 1977: write the six packs (five until decision 1983) the APK does not carry, each with its
/// landmarks' anchors, into a folder outside the repository with
/// `ANDROID_SCENE3D_REGIONAL_WRITE=<folder> swift test --filter AndroidScene3DRegionalPacksTests`.
/// The packs are never committed.
final class AndroidScene3DRegionalPacksTests: XCTestCase {
    /// The demo save the bundled Taipei pack is made for (`AndroidScene3DPackTests`).
    private static let world: GameWorld = {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let saveURL = root.appendingPathComponent("SaveFixtures/v107-terminal-platform-wait.json")
        // swiftlint:disable:next force_try
        return try! JSONDecoder().decode(SavedGame.self, from: Data(contentsOf: saveURL)).world
    }()

    /// Each region's pack, made once.
    private static let packs: [AndroidScene3DRegionPack: Data] = Dictionary(uniqueKeysWithValues:
        AndroidScene3DRegionPack.allCases.map { ($0, AndroidScene3DRegionalPacks.encode($0, world: world)) })

    /// Each pack well under the 50 MB a Play Asset Delivery pack is kept to here.
    private static let budgetBytes = 50 * 1024 * 1024

    func testOnlyTheLiveRegionsHavePacks() {
        XCTAssertEqual(AndroidScene3DRegionPack.allCases.map(\.rawValue),
                       ["taipei", "taipeiNorth", "taiwanSouth", "kansai", "kyushu", "hongKong", "rovaniemi"])
        let names = AndroidScene3DRegionPack.allCases.map { $0.rawValue.lowercased() }
        for other in ["tokyo", "nagoya", "hokuriku"] {
            XCTAssertFalse(names.contains { $0.contains(other) }, "\(other) is not a live region")
        }
        XCTAssertEqual(Set(AndroidScene3DRegionPack.allCases.map(\.fileName)).count, AndroidScene3DRegionPack.allCases.count)
    }

    func testTaipeiIsTheBundledPackByteForByte() {
        let bundled = AndroidScene3DPack.encodeTaipeiPack(for: Self.world)
        XCTAssertFalse(bundled.isEmpty)
        XCTAssertEqual(Self.packs[.taipei], bundled)
        XCTAssertEqual(AndroidScene3DPack.encode(AndroidScene3DRegionalPacks.entries(for: .taipei, world: Self.world)), bundled)
        // Without its world there is nothing to lay it out in.
        XCTAssertTrue(AndroidScene3DRegionalPacks.encode(.taipei).isEmpty)
        XCTAssertTrue(AndroidScene3DRegionPack.taipei.needsWorld)
        XCTAssertFalse(AndroidScene3DRegionPack.allCases.filter { $0 != .taipei }.contains(where: \.needsWorld))
    }

    func testEveryPackIsValidM3DAWithinBudget() throws {
        for region in AndroidScene3DRegionPack.allCases {
            let data = try XCTUnwrap(Self.packs[region])
            XCTAssertFalse(data.isEmpty, "\(region)")
            XCTAssertEqual(Array(data.prefix(4)), AndroidScene3DPack.magic, "\(region)")
            let summaries = try XCTUnwrap(AndroidScene3DPack.inspect(data), "\(region) failed binary validation")
            XCTAssertFalse(summaries.isEmpty, "\(region)")
            XCTAssertEqual(Set(summaries.map(\.name)).count, summaries.count, "\(region) repeats a mesh name")
            for mesh in summaries {
                XCTAssertGreaterThan(mesh.vertexCount, 0, "\(region) \(mesh.name) is empty")
                XCTAssertGreaterThan(mesh.indexCount, 0, "\(region) \(mesh.name) has no triangles")
                XCTAssertEqual(mesh.indexCount % 3, 0, "\(region) \(mesh.name)")
                let bounds = [mesh.minX, mesh.minY, mesh.minZ, mesh.maxX, mesh.maxY, mesh.maxZ]
                XCTAssertTrue(bounds.allSatisfy(\.isFinite), "\(region) \(mesh.name) bounds \(bounds)")
                XCTAssertLessThan(mesh.minX, mesh.maxX, "\(region) \(mesh.name)")
                XCTAssertLessThan(mesh.minY, mesh.maxY, "\(region) \(mesh.name)")
                XCTAssertLessThan(mesh.minZ, mesh.maxZ, "\(region) \(mesh.name)")
            }
            XCTAssertLessThan(data.count, Self.budgetBytes, "\(region) pack is \(data.count) bytes")
            let surfaces = try XCTUnwrap(Self.surfaceCounts(data))
            XCTAssertTrue(surfaces.keys.allSatisfy { $0 <= 17 }, "\(region) unknown surface code in \(surfaces.keys.sorted())")
        }
    }

    func testEveryPackHasLandmarksAndTrainsAndAMatchingManifest() throws {
        for region in AndroidScene3DRegionPack.allCases {
            let manifest = AndroidScene3DRegionalPacks.manifest(for: region, world: Self.world)
            let data = try XCTUnwrap(Self.packs[region])
            let summaries = try XCTUnwrap(AndroidScene3DPack.inspect(data))
            XCTAssertEqual(manifest.region, region)
            XCTAssertEqual(manifest.fileName, "\(region.rawValue)_pack.m3da")
            XCTAssertFalse(manifest.landmarkMeshNames.isEmpty, "\(region) has no landmarks")
            XCTAssertFalse(manifest.trainMeshNames.isEmpty, "\(region) has no trains")
            XCTAssertEqual(manifest.landmarkMeshNames + manifest.trainMeshNames, summaries.map(\.name), "\(region)")
            XCTAssertEqual(manifest.totalVertices, summaries.reduce(0) { $0 + $1.vertexCount }, "\(region)")
            XCTAssertEqual(manifest.totalTriangles * 3, summaries.reduce(0) { $0 + $1.indexCount }, "\(region)")
            XCTAssertEqual(manifest.byteCount, data.count, "\(region)")
            if region == .taipei {
                XCTAssertTrue(manifest.anchors.isEmpty)
            } else {
                XCTAssertEqual(manifest.anchors.map(\.name), manifest.landmarkMeshNames, "\(region)")
                for anchor in manifest.anchors {
                    XCTAssertTrue(anchor.latitude.isFinite && anchor.longitude.isFinite && anchor.baseHeight.isFinite, anchor.name)
                }
                // Each region's own trains: one key of each drawn.
                for key in AndroidScene3DRegionalPacks.trainKeys(of: region) {
                    XCTAssertTrue(manifest.trainMeshNames.contains { $0.hasPrefix("set-\(key)") }, "\(region) lacks \(key)")
                }
            }
            print("AndroidScene3DRegionalPacks \(region.rawValue): \(manifest.landmarkMeshNames.count) landmarks, "
                  + "\(manifest.trainMeshNames.count) cars, \(manifest.totalVertices) vertices, "
                  + "\(manifest.totalTriangles) triangles, \(manifest.byteCount) bytes")
        }
    }

    func testTaiwanSouthLeavesNorthernTaiwanOut() {
        let manifest = AndroidScene3DRegionalPacks.manifest(for: .taiwanSouth)
        XCTAssertTrue(manifest.anchors.allSatisfy { $0.latitude < AndroidScene3DRegionalPacks.taiwanSouthNorthEdge })
        for name in ["kaohsiungMainStation", "kaohsiung85SkyTower", "tw-taichung-opera", "tw-weiwuying", "tw-chihkan-tower"] {
            XCTAssertTrue(manifest.landmarkMeshNames.contains(name), name)
        }
        for name in ["taipei101", "tw-guandu-bridge", "yehliu-queens-head"] {
            XCTAssertFalse(manifest.landmarkMeshNames.contains(name), name)
        }
    }

    /// Decision 1983: northern Taiwan's own pack holds what the bundled
    /// Taipei pack and southern Taiwan's leave out, and nothing they have.
    func testTaipeiNorthHoldsWhatTheBundledPackLeavesOut() throws {
        let edge = AndroidScene3DRegionalPacks.taiwanSouthNorthEdge
        let north = try XCTUnwrap(Self.manifests[.taipeiNorth]), south = try XCTUnwrap(Self.manifests[.taiwanSouth])
        let names = Set(north.landmarkMeshNames)
        for name in ["tw-landmark-taipei-music-center", "tw-landmark-taoyuan-main-library", "tw-fort-san-domingo",
                     "tw-landmark-national-taiwan-museum", "tw-landmark-hsinchu-city-god-temple", "grandHotel",
                     "tw-guandu-bridge", "yehliu-queens-head"] {
            XCTAssertTrue(names.contains(name), name)
        }
        XCTAssertTrue(north.anchors.allSatisfy { $0.latitude >= edge })
        XCTAssertTrue(names.isDisjoint(with: south.landmarkMeshNames))

        // Nothing the bundled pack carries, by name or by place.
        var bundledNames = Set<String>()
        for landmark in AndroidScene3DPack.bundledTaipeiLandmarks {
            let place: (name: String, latitude: Double, longitude: Double) = switch landmark {
            case .older(let older, _): ("\(older)", older.latitude, older.longitude)
            case .registered(let registered): (registered.id, registered.latitude, registered.longitude)
            }
            bundledNames.insert(place.name)
            for anchor in north.anchors {
                let up = (anchor.latitude - place.latitude) * 111_000, across = (anchor.longitude - place.longitude) * 101_000
                XCTAssertGreaterThan((up * up + across * across).squareRoot(), 20, "\(anchor.name) stands on \(place.name)")
            }
        }
        XCTAssertEqual(bundledNames.count, 14)
        XCTAssertTrue(bundledNames.contains("tw-landmark-taipei-north-gate"))
        XCTAssertTrue(names.isDisjoint(with: bundledNames))

        // The three packs together hold every Taiwan landmark, once each.
        let every = Map3DLandmarkRegistry.landmarks.filter { $0.map == "taiwan" }.map(\.id)
            + Map3DTaipeiLandmark.allCases.map { "\($0)" }
        XCTAssertEqual((north.landmarkMeshNames + south.landmarkMeshNames + bundledNames).sorted(), every.sorted())

        XCTAssertEqual(AndroidScene3DRegionalPacks.trainKeys(of: .taipeiNorth), [Map3DTHSR700T.key, "puyuma", "emu3000", "emu900"])
        XCTAssertLessThan(north.byteCount, Self.budgetBytes)
    }

    func testEveryPackIsTheSameOnEveryCall() {
        for region in AndroidScene3DRegionPack.allCases {
            XCTAssertEqual(AndroidScene3DRegionalPacks.encode(region, world: Self.world), Self.packs[region], "\(region)")
        }
    }

    // MARK: The files (decision 1977)

    /// The regions whose pack is a download; Taipei's is in the APK.
    private static let downloads = AndroidScene3DRegionPack.allCases.filter { $0 != .taipei }

    /// What each of their packs holds, made once.
    private static let manifests = Dictionary(uniqueKeysWithValues:
        downloads.map { ($0, AndroidScene3DRegionalPacks.manifest(for: $0)) })

    /// A landmark of `<regionKey>_anchors.json`: its mesh's name in the pack beside it, and where it stands.
    private struct AnchorRecord: Codable, Equatable {
        let name: String
        let latitude: Double
        let longitude: Double
        let baseHeight: Float
    }

    /// The region's anchors as its file holds them, by name.
    private static func anchorRecords(of region: AndroidScene3DRegionPack) throws -> [AnchorRecord] {
        try XCTUnwrap(manifests[region]).anchors
            .map { AnchorRecord(name: $0.name, latitude: $0.latitude, longitude: $0.longitude, baseHeight: $0.baseHeight) }
            .sorted { $0.name < $1.name }
    }

    private static func anchorsFileName(of region: AndroidScene3DRegionPack) -> String { "\(region.rawValue)_anchors.json" }

    /// Writes the six packs and their anchors into `folder`, made if it is not there.
    private static func writeDownloads(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        for region in downloads {
            try XCTUnwrap(packs[region]).write(to: folder.appendingPathComponent(region.fileName), options: .atomic)
            let json = try encoder.encode(anchorRecords(of: region)) + Data("\n".utf8)
            try json.write(to: folder.appendingPathComponent(anchorsFileName(of: region)), options: .atomic)
        }
    }

    func testTheWrittenPacksAndAnchorsReadBackAndMatchOneToOne() throws {
        let folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("AndroidScene3DRegionalPacks-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Self.writeDownloads(to: folder)

        XCTAssertEqual(Self.downloads.map(\.rawValue), ["taipeiNorth", "taiwanSouth", "kansai", "kyushu", "hongKong", "rovaniemi"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: folder.path).count, 12)
        XCTAssertEqual(
            try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(),
            Self.downloads.flatMap { ["\($0.rawValue)_anchors.json", "\($0.rawValue)_pack.m3da"] }.sorted())
        for region in Self.downloads {
            let pack = try Data(contentsOf: folder.appendingPathComponent(region.fileName))
            XCTAssertEqual(pack, Self.packs[region], "\(region)")
            let json = try Data(contentsOf: folder.appendingPathComponent(Self.anchorsFileName(of: region)))
            let anchors = try JSONDecoder().decode([AnchorRecord].self, from: json)
            XCTAssertEqual(anchors, try Self.anchorRecords(of: region), "\(region)")
            for anchor in anchors {
                XCTAssertTrue((-90...90).contains(anchor.latitude) && (-180...180).contains(anchor.longitude), anchor.name)
            }

            // Every mesh of the pack that is no train's car has one anchor, and every anchor its mesh.
            let trains = Set(try XCTUnwrap(Self.manifests[region]).trainMeshNames)
            let landmarks = try XCTUnwrap(AndroidScene3DPack.inspect(pack), "\(region)").map(\.name).filter { !trains.contains($0) }
            XCTAssertFalse(landmarks.isEmpty, "\(region)")
            XCTAssertEqual(anchors.map(\.name), landmarks.sorted(), "\(region)")
            XCTAssertEqual(Set(landmarks).count, landmarks.count, "\(region) repeats a landmark")
        }
    }

    /// Writes nothing unless `ANDROID_SCENE3D_REGIONAL_WRITE` names a folder.
    func testWritesTheDownloadsWhenAsked() throws {
        guard let path = ProcessInfo.processInfo.environment["ANDROID_SCENE3D_REGIONAL_WRITE"], !path.isEmpty else { return }
        try Self.writeDownloads(to: URL(fileURLWithPath: path, isDirectory: true))
    }

    /// How many vertices of each surface code (meta byte 0) an `M3DA` pack holds.
    private static func surfaceCounts(_ data: Data) -> [UInt8: Int]? {
        let bytes = [UInt8](data)
        func u32(_ at: Int) -> Int {
            Int(bytes[at]) | (Int(bytes[at + 1]) << 8) | (Int(bytes[at + 2]) << 16) | (Int(bytes[at + 3]) << 24)
        }
        guard bytes.count >= 16, AndroidScene3DPack.inspect(data) != nil else { return nil }
        var counts: [UInt8: Int] = [:]
        var at = 16
        for _ in 0..<u32(8) {
            let nameLength = u32(at)
            at += 4 + nameLength + (4 - nameLength % 4) % 4 + 24
            let vertexCount = u32(at), indexCount = u32(at + 4)
            at += 8
            for v in 0..<vertexCount {
                counts[bytes[at + v * AndroidScene3DPack.vertexStrideBytes + 32], default: 0] += 1
            }
            at += vertexCount * AndroidScene3DPack.vertexStrideBytes + indexCount * 4
        }
        return counts
    }
}
