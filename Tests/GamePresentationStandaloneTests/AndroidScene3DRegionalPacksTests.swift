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

    /// Each pack well under Play Asset Delivery's 512 MB per-pack cap
    /// (raised from 50 → 80 MiB in decision 2227 and to 100 MiB in decision 2395
    /// as regional packs carry every live real-line train set alongside full-campus
    /// heritage & station landmarks).
    private static let budgetBytes = 100 * 1024 * 1024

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
            let manifest = Self.manifests[region] ?? AndroidScene3DRegionalPacks.manifest(for: region, world: Self.world)
            let data = try XCTUnwrap(Self.packs[region])
            let summaries = try XCTUnwrap(AndroidScene3DPack.inspect(data))
            XCTAssertEqual(manifest.region, region)
            XCTAssertEqual(manifest.fileName, "\(region.rawValue)_pack.m3da")
            XCTAssertFalse(manifest.landmarkMeshNames.isEmpty, "\(region) has no landmarks")
            XCTAssertFalse(manifest.trainMeshNames.isEmpty, "\(region) has no trains")
            XCTAssertEqual(manifest.landmarkMeshNames + manifest.skylineMeshNames + manifest.trainMeshNames, summaries.map(\.name), "\(region)")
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

    func testTaiwanSouthLeavesNorthernTaiwanOut() throws {
        let manifest = try XCTUnwrap(Self.manifests[.taiwanSouth])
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

        let northTrainKeys = AndroidScene3DRegionalPacks.trainKeys(of: .taipeiNorth)
        for key in [Map3DTHSR700T.key, "puyuma", "emu3000", "emu900",
                    Map3DTrainSet.taoyuanAirport1000Key, Map3DTrainSet.taoyuanAirport2000Key,
                    "metroC341", "metroC371", "metroC381", "danhaiLRT", "ankengLRT", Map3DTrainSet.sanyingKey] {
            XCTAssertTrue(northTrainKeys.contains(key), "taipeiNorth lacks \(key)")
        }
        for southOnly in ["kaohsiung", "taichungGreen", Map3DKaohsiungCAF.key, "klrtCitadis", "ALISHAN", Map3DAlishanEvi.key, "BLUE"] {
            XCTAssertFalse(northTrainKeys.contains(southOnly), "taipeiNorth should not include southern-only \(southOnly)")
        }
        XCTAssertLessThan(north.byteCount, Self.budgetBytes)
    }

    /// Decision 2227: `trainKeys(of:)` is automatically derived from each
    /// region's live real lines, deterministically sorted and deduplicated,
    /// includes newly wired regional models (Series 500 on both Kansai and
    /// Kyushu Sanyo Shinkansen sections, Nankai 50000 Rapi:t on Kansai,
    /// Kyushu 787/783/305, Kintetsu/Keihan/Hanshin, Taiwan, Hong Kong, Finland),
    /// keeps Taipei's bundled pack empty, preserves every decision 1716 / 1983
    /// key, and excludes unreleased Tokyo and Nagoya stock.
    func testAutoDerivedRegionalTrainsCoverEveryLiveLineWithoutDuplicatesOrUnreleasedRegions() throws {
        XCTAssertTrue(AndroidScene3DRegionalPacks.trainKeys(of: .taipei).isEmpty)

        // Decision 1716 / 1983 legacy keys that must remain present in each pack.
        let requiredKeysByRegion: [AndroidScene3DRegionPack: [String]] = [
            .taipeiNorth: [
                Map3DTHSR700T.key, "puyuma", "emu3000", "emu900", "emu800", "emu700", "emu500",
                "taroko", "pushPull", "pushPullE1000", "dieselRailcar", "dieselExpress", "E200CK",
                "metroC341", "metroC371", "metroC381", "circular610",
                Map3DTrainSet.wenhu370Key, Map3DTrainSet.wenhuVAL256Key, Map3DTrainSet.sanyingKey,
                Map3DTrainSet.taoyuanAirport1000Key, Map3DTrainSet.taoyuanAirport2000Key,
                "danhaiLRT", "ankengLRT",
            ],
            .taiwanSouth: [
                Map3DTHSR700T.key, "puyuma", "emu3000", "emu900", "emu800", "emu700", "emu500",
                "taroko", "pushPull", "pushPullE1000", "dieselRailcar", "dieselExpress", "E200CK", "BLUE",
                "kaohsiung", "taichungGreen", Map3DKaohsiungCAF.key, "klrtCitadis", "ALISHAN", Map3DAlishanEvi.key,
            ],
            .kansai: [
                Map3DJRWest323.key, Map3DOsakaMetro30000.key, Map3DN700S.key, Map3DHankyu2300.key,
                Map3DShinkansen500.key, Map3DNankai50000.key,
                Map3DN700A.key, Map3DKyushuN700.key,
                Map3DJRWest223.key, Map3DJRWest225.key, Map3DJRWest281.key, Map3DJRWest271.key,
                Map3DHankyu1300.key, Map3DHanshin1000.key, Map3DHanshin5700.key, Map3DHanshin8000.key,
                Map3DKintetsu5820.key, Map3DKintetsu9020.key, Map3DKintetsu8A.key,
                Map3DKeihan8000.key, Map3DKeihan3000.key, Map3DKeihan13000.key,
                Map3DNankai8300.key, Map3DNankai12000.key, Map3DKitaOsaka9000.key,
            ],
            .kyushu: [
                Map3DN700SKamome.key, Map3DKyushu883.key, Map3DKyushu885.key, Map3DKyushu787.key,
                Map3DFukuokaKaizukaLine.key, Map3DShinkansen500.key,
                Map3DN700S.key, Map3DN700A.key, Map3DKyushuN700.key, Map3DKyushu800.key,
                Map3DKyushu783.key, Map3DKyushu305.key,
                Map3DFukuokaAirportLine.key, Map3DFukuokaNanakumaLine.key,
                Map3DKyushuKiha185.key, Map3DKyushuAsoboy.key, Map3DKyushuKawasemiYamasemi.key,
                Map3DKyushuKiha200.key, Map3DKyushuKiha200.key220,
                Map3DKumamotoTram.key, Map3DKumamotoTram1200.key,
                Map3DNagasakiTram.Unit.type3000.key, Map3DNagasakiTram.Unit.type5000.key,
                Map3DNagasakiTram.Unit.type6000.key, Map3DNagasakiTram300.key,
                Map3DKagoshimaTram.Unit.type1000.key, Map3DKagoshimaTram.Unit.type7000.key,
                Map3DKagoshimaTram.Unit.type7500.key, Map3DKagoshimaTram9500.key,
                Map3DGuidedMonorail.key,
            ],
            .hongKong: [
                Map3DMTRUrbanLine.key, Map3DMTRAirportLine.expressKey, Map3DMTRAirportLine.tungChungKey,
                Map3DMTREastRailLine.key, Map3DMTRTuenMaLine.key,
                Map3DMTRSouthIslandLine.key, Map3DMTRDisneylandLine.key, Map3DHKPeakTram.key,
            ],
            .rovaniemi: [
                Map3DFinlandSr2.key, Map3DFinlandSr3.key, Map3DFinlandSleeper.key, Map3DFinlandSleeper.sr3Key,
            ],
        ]

        let unreleasedKeys: Set<String> = [
            Map3DJREastE235.key, Map3DJREastE2330.key, Map3DJREastE2331000.key, Map3DJREastE2333000.key,
            Map3DTokyoMetro1000.key, Map3DTokyoMetro2000.key, Map3DKeio5000.key, Map3DKeikyu2100.key,
            Map3DOdakyu5000.key, Map3DTokyu2020.key,
            Map3DJRCentral313.key, Map3DJRCentral315.key, Map3DMeitetsu2000.key, Map3DMeitetsu2200.key,
            Map3DMeitetsu3500.key, Map3DAonami1000.key, Map3DNagoya2000.key, Map3DNagoyaN1000.key,
            Map3DNagoya5050.key, Map3DKintetsu5200.key, Map3DKintetsu2610.key,
        ]

        for region in Self.downloads {
            let keys = AndroidScene3DRegionalPacks.trainKeys(of: region)
            XCTAssertFalse(keys.isEmpty, "\(region) has no trains")
            XCTAssertEqual(keys, keys.sorted(), "\(region) trainKeys must be sorted deterministically")
            XCTAssertEqual(Set(keys).count, keys.count, "\(region) trainKeys must have no duplicates")
            XCTAssertTrue(Set(keys).isDisjoint(with: unreleasedKeys),
                          "\(region) leaked unreleased stock: \(Set(keys).intersection(unreleasedKeys).sorted())")
            for required in requiredKeysByRegion[region] ?? [] {
                XCTAssertTrue(keys.contains(required), "\(region) missing expected train key \(required)")
            }

            let manifest = try XCTUnwrap(Self.manifests[region])
            // Far models are preferred wherever a Far set exists in Map3DTrainSet.byKey.
            for key in keys {
                let expectedPrefix = Map3DTrainSet.byKey[key + "Far"] != nil ? "set-\(key)Far-" : "set-\(key)-"
                XCTAssertTrue(manifest.trainMeshNames.contains { $0.hasPrefix(expectedPrefix) },
                              "\(region) missing encoded mesh with prefix \(expectedPrefix)")
            }
        }

        // Explicitly confirm Series 500 (decisions 2169) and Nankai 50000 Rapi:t (decision 2190) far meshes.
        let kansaiMeshes = Set(try XCTUnwrap(Self.manifests[.kansai]).trainMeshNames)
        XCTAssertTrue(kansaiMeshes.contains("set-shinkansen500Far-head"))
        XCTAssertTrue(kansaiMeshes.contains("set-shinkansen500Far-car"))
        XCTAssertTrue(kansaiMeshes.contains("set-nankai50000Far-head"))
        XCTAssertTrue(kansaiMeshes.contains("set-nankai50000Far-car"))

        let kyushuMeshes = Set(try XCTUnwrap(Self.manifests[.kyushu]).trainMeshNames)
        XCTAssertTrue(kyushuMeshes.contains("set-shinkansen500Far-head"))
        XCTAssertTrue(kyushuMeshes.contains("set-shinkansen500Far-car"))
        XCTAssertFalse(kyushuMeshes.contains("set-nankai50000Far-head"), "Nankai 50000 belongs to Kansai, not Kyushu")
    }

    func testEveryPackIsTheSameOnEveryCall() {
        for region in AndroidScene3DRegionPack.allCases {
            XCTAssertEqual(AndroidScene3DRegionalPacks.encode(region, world: Self.world), Self.packs[region], "\(region)")
        }
    }

    /// Decision 2481: in every download each triangle of each mesh is what it
    /// was before its vertices were merged, corner by corner to the bit, and
    /// the pack is a fifth smaller or more. And no train is without glass
    /// but the Finnish night trains' car carriers, which have no window.
    func testMergingLeavesEveryTriangleOfEveryDownloadAsItWas() {
        var bare = Set<String>()
        for region in Self.downloads {
            let entries = AndroidScene3DRegionalPacks.entries(for: region)
            let differences = Map3DParallel.map(entries.count) { AndroidScene3DPackTests.difference(entries[$0]) }
            for (entry, difference) in zip(entries, differences) { XCTAssertNil(difference, "\(region) \(entry.name)") }
            let before = entries.reduce(0) { $0 + $1.vertices.count * AndroidScene3DPack.vertexStrideBytes + $1.indices.count * 4 }
            let after = Self.packs[region]?.count ?? .max
            XCTAssertLessThan(Double(after), Double(before) * 0.8, "\(region)")
            print("AndroidScene3DRegionalPacks \(region.rawValue): \(before) bytes of vertices and indices merged into a pack of \(after)")
            for entry in entries where entry.defaultSurface == AndroidScene3DRegionalPacks.trainSurface
                && !entry.vertices.contains(where: { $0.layer == Map3DVertex.trainGlass || $0.layer == Map3DVertex.trainGlassLit }) {
                bare.insert(entry.name)
            }
        }
        XCTAssertEqual(bare.sorted(), ["set-finlandNightFar-centre", "set-finlandNightFar-tail",
                                       "set-finlandNightSr3Far-centre", "set-finlandNightSr3Far-tail"])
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
        /// Decision 2289: only a station's landmark has it.
        let stationSuppression: AndroidScene3DRegionalPacks.StationSuppression?
    }

    /// The region's anchors as its file holds them, by name.
    private static func anchorRecords(of region: AndroidScene3DRegionPack) throws -> [AnchorRecord] {
        try XCTUnwrap(manifests[region]).anchors
            .map { AnchorRecord(name: $0.name, latitude: $0.latitude, longitude: $0.longitude, baseHeight: $0.baseHeight,
                                stationSuppression: $0.stationSuppression) }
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
            // The skyline's far models (decision 2357) go by their landmark's.
            let manifest = try XCTUnwrap(Self.manifests[region]), others = Set(manifest.trainMeshNames + manifest.skylineMeshNames)
            let landmarks = try XCTUnwrap(AndroidScene3DPack.inspect(pack), "\(region)").map(\.name).filter { !others.contains($0) }
            XCTAssertFalse(landmarks.isEmpty, "\(region)")
            XCTAssertEqual(anchors.map(\.name), landmarks.sorted(), "\(region)")
            XCTAssertEqual(Set(landmarks).count, landmarks.count, "\(region) repeats a landmark")
        }
    }

    /// Decision 2357: each pack has the far model of every tall landmark it
    /// holds, as high as its near one and lighter, all of a pack's within
    /// what one frame may draw of them.
    func testEveryTallLandmarkHasItsFarModel() throws {
        var all: [String] = []
        for region in Self.downloads {
            let manifest = try XCTUnwrap(Self.manifests[region])
            let meshes = Dictionary(uniqueKeysWithValues: try XCTUnwrap(AndroidScene3DPack.inspect(XCTUnwrap(Self.packs[region]))).map { ($0.name, $0) })
            var triangles = 0
            for name in manifest.skylineMeshNames {
                let id = String(name.dropFirst(AndroidScene3DRegionalPacks.skylinePrefix.count))
                let far = try XCTUnwrap(meshes[name]), near = try XCTUnwrap(meshes[id], id)
                let beacon = try XCTUnwrap(Map3DSkylineBeacons.catalog.first { $0.id == id })
                XCTAssertEqual(far.maxY, beacon.height, accuracy: 1, id)
                XCTAssertEqual(far.maxY, near.maxY, accuracy: 6, id)
                XCTAssertEqual(far.minY, near.minY, accuracy: 1, id)
                XCTAssertLessThan(far.indexCount, near.indexCount, id)
                triangles += far.indexCount / 3
                all.append(id)
            }
            XCTAssertLessThan(triangles, Map3DSkylineBeacons.mostTriangles, "\(region)")
        }
        // Taipei's two are in the bundled pack, and Tokyo has no pack yet.
        let elsewhere: Set = ["taipei101", "shinKongLifeTower"]
        XCTAssertEqual(all.sorted(), Map3DSkylineBeacons.catalog.filter { $0.map != "tokyo" && !elsewhere.contains($0.id) }.map(\.id).sorted())
    }

    /// Decision 2289: every station's landmark of the live maps, and no other,
    /// tells Android what its registration says of the generic stations under it.
    func testStationLandmarksTellWhatTheyTakeThePlaceOf() throws {
        var told: [String: AndroidScene3DRegionalPacks.StationSuppression] = [:]
        for region in Self.downloads {
            for anchor in try XCTUnwrap(Self.manifests[region]).anchors { told[anchor.name] = anchor.stationSuppression }
        }
        let maps = Set(["taiwan"] + [OverseasMap.kansai, .fukuoka, .hongKong, .rovaniemi].map(\.packFolder))
        let stations = Map3DLandmarkRegistry.landmarks.filter { $0.station != nil && maps.contains($0.map) }
        XCTAssertEqual(Set(told.keys), Set(stations.map(\.id)))
        print("ANDROID-STATION-LANDMARKS \(told.count): \(Dictionary(grouping: told.values, by: \.suppressesPlatforms).mapValues(\.count))")
        for registration in stations {
            let station = try XCTUnwrap(registration.station), own = try XCTUnwrap(told[registration.id])
            XCTAssertEqual(own.suppressesPlatforms, "\(station.suppressesPlatforms)", registration.id)
            XCTAssertEqual(own.railHeight, station.railHeight, registration.id)
            XCTAssertEqual(own.keepsBelow, station.keepsBelow, registration.id)
            XCTAssertEqual(own.maxRailAboveGround, station.maxRailAboveGround, registration.id)
            XCTAssertEqual(own.platformReach, station.platformReach, registration.id)
            XCTAssertEqual(own.sink, registration.sink, registration.id)
            // An outline GameCoreC takes, all of the far model in it.
            XCTAssertTrue((3...256).contains(own.footprint.count), "\(registration.id): \(own.footprint.count) corners")
            let ring = own.footprint.map { (x: $0[0], y: $0[1]) }
            let box = Map3DHongKongLandmark.body(of: registration.model(full: false))
            XCTAssertEqual((ring.map(\.x).max()! - ring.map(\.x).min()!) / 2, box.x, accuracy: 0.11, registration.id)
            XCTAssertEqual((ring.map(\.y).max()! - ring.map(\.y).min()!) / 2, box.y, accuracy: 0.11, registration.id)
        }
        // The ones a player told of, by what they are.
        XCTAssertEqual(told["hakata-station"]?.railHeight, 11.1)
        XCTAssertEqual(told["hakata-station"]?.suppressesPlatforms, "none")
        // An entry without it reads as it did, and is written as it was.
        let before = #"{"baseHeight":0,"latitude":25,"longitude":121.5,"name":"a"}"#
        let read = try JSONDecoder().decode(AnchorRecord.self, from: Data(before.utf8))
        XCTAssertNil(read.stationSuppression)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        XCTAssertEqual(String(decoding: try encoder.encode(read), as: UTF8.self), before)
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
