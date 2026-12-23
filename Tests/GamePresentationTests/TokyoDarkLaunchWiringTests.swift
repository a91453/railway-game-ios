import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1855 (TOKYO-DARK-LAUNCH): Tokyo's map is in the code and
/// nowhere the player can see: JR East's gauge and its 20.0 m cars, the four
/// packs as `tools/tokyo-map/tokyo_packs.json` cuts them, and every list,
/// menu and shop without it.
final class TokyoDarkLaunchWiringTests: XCTestCase {
    private static let repository = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: - The gauge and the cars

    func testEveryJREastLineOfTheContractIsCapeGauge() {
        let lines = TokyoWave12WiringSpec.lines.filter { $0.system == "jreast" }
        XCTAssertEqual(lines.map(\.id), ["jreast:JY", "jreast:JK", "jreast:JC", "jreast:JT", "jreast:JO"])
        for line in lines {
            XCTAssertEqual(TrackGauge.ofRealLine(line.id), .cape, line.id)
            XCTAssertEqual(TrackGauge.ofRealLine(line.id), TokyoWave12Traction.expectedGauge(ofRealLine: line.id), line.id)
        }
        XCTAssertEqual(TrackGauge.cape.sortedRails.map(\.millimetres), [1_067])
        for shinkansen in ["thsr", "kyushushinkansen", "sanyoshinkansen", "tokaidoshinkansen", "hokurikushinkansen"] {
            XCTAssertEqual(TrackGauge.ofRealLine(shinkansen), .shinkansen, shinkansen)
        }
    }

    /// Each line's trains are the longest its contract row lists, of 20.0 m
    /// cars, and stand wholly at its platforms.
    func testJREastsPlatformsHoldItsTrains() throws {
        let metre = WorldCoordinate.unitsPerMetre
        let expected: [String: Int64] = ["JY": 220, "JK": 200, "JC": 240, "JT": 300, "JO": 300]
        for row in TokyoWave12WiringSpec.lines where row.system == "jreast" {
            let network = String(row.id.dropFirst("jreast:".count))
            let line = RealBranchLine(network: network, english: network, chinese: network, stops: ["A", "B"], system: "jreast", tier: .metro)
            XCTAssertEqual(line.id, row.id)
            XCTAssertEqual(line.trainType, .jrEastCommuter, row.id)
            XCTAssertEqual(line.cars, row.rollingStock.flatMap(\.cars).max(), row.id)
            XCTAssertEqual(line.platformLength(real: true), try XCTUnwrap(expected[network]) * metre, row.id)
            XCTAssertEqual(line.platformLength(at: "A", real: true), line.platformLength(real: true), row.id)
            XCTAssertGreaterThanOrEqual(line.platformLength(real: true), Int64(line.cars) * Train.carPitch(of: line.trainType, real: true), row.id)
            XCTAssertEqual(line.platformLength(real: false), Int64(line.cars + 1) * Train.carLength, "a world without real lengths is as it was: \(row.id)")
        }
    }

    /// What the B type left short: fifteen cars at 19.5 m, 292.5 m.
    func testFifteenCarsAreSevenAndAHalfMetresLongerThanTheBTypes() {
        let half = WorldCoordinate.unitsPerMetre / 2
        XCTAssertEqual(TrainType.jrEastCommuter.carLength, 40 * half)
        XCTAssertEqual(TrainType.b.carLength, 39 * half)
        let jrEast = RealBranchLine.platformLength(cars: 15, of: .jrEastCommuter, real: true)
        let before = RealBranchLine.platformLength(cars: 15, of: .b, real: true)
        XCTAssertEqual(jrEast, 600 * half)
        XCTAssertEqual(before, 585 * half)
        XCTAssertEqual(jrEast - before, 15 * half)
    }

    /// The lines that took the B type still do: no other map's trains or
    /// platforms moved.
    func testNoOtherSystemTakesJREastsCars() {
        for system in RealRailways.System.all + RealRailways.System.everyOverseas where system.id != "jreast" {
            for network in ["A", "K", "O", "JT"] {
                XCTAssertNotEqual(DemoRealLines.trainType(ofLine: "\(system.id)|\(network)", system: system.id), .jrEastCommuter, system.id)
            }
        }
        for (system, network) in [("jrwest", "O"), ("hankyu", "HK"), ("osakametro", "M"), ("fksubway", "K"), ("hkmtr", "TCL")] {
            let line = RealBranchLine(network: network, english: network, chinese: network, stops: ["A", "B"], system: system, tier: .metro)
            XCTAssertEqual(line.trainType, .b, line.id)
        }
    }

    /// The type is in the catalogue for the lines' sake: no menu offers it.
    func testNoMenuOffersTheType() {
        XCTAssertFalse(TrainType.offered.contains(.jrEastCommuter))
        XCTAssertFalse(TrainType.main.contains(.jrEastCommuter) || TrainType.reference.contains(.jrEastCommuter))
        XCTAssertFalse(GameWorld.newGame().offeredTrainTypes.contains(.jrEastCommuter))
        for language in DisplayLanguage.allCases {
            XCTAssertFalse(TrainType.jrEastCommuter.title(in: language).isEmpty)
        }
    }

    // MARK: - The four packs

    private struct Packs: Decodable {
        struct Box: Decodable { let north, south, west, east: Double }
        struct Pack: Decodable {
            let folder: String
            let assetPackID: String
            let prefecture: String
            let chinese: String
            let english: String
            let start: Int
            let box: Box
        }
        let system: String
        let english: String
        let chinese: String
        let base: Pack
        let parts: [Pack]
        let partFiles: [String]
        let sharedFiles: [String]
    }

    private static func packs() throws -> Packs {
        try JSONDecoder().decode(Packs.self, from: Data(contentsOf: repository.appendingPathComponent("tools/tokyo-map/tokyo_packs.json")))
    }

    func testTheFourPacksAreTheOnesTheToolsCut() throws {
        let packs = try Self.packs(), tokyo = OverseasMap.tokyo
        XCTAssertEqual(tokyo.system, packs.system)
        XCTAssertEqual(tokyo.name(in: .english), packs.english)
        XCTAssertEqual(tokyo.name(in: .traditionalChinese), packs.chinese)
        XCTAssertEqual(tokyo.packFolder, packs.base.folder)
        XCTAssertEqual(tokyo.assetPackID, packs.base.assetPackID)
        XCTAssertEqual(tokyo.partFolders, packs.parts.map(\.folder))
        XCTAssertEqual(tokyo.assetPackIDs, [packs.base.assetPackID] + packs.parts.map(\.assetPackID))
        XCTAssertEqual(tokyo.assetPackIDs, ["mappack-tokyo", "mappack-tokyo-kanagawa", "mappack-tokyo-saitama", "mappack-tokyo-chiba"])
        XCTAssertTrue(tokyo.supportsPartDownloads && tokyo.downloadsOnDemand)
        // Each start is in the pack the tools say, and each pack is called
        // by its prefecture (千葉 for 千葉縣).
        XCTAssertNil(tokyo.partFolder(forStartIndex: packs.base.start))
        for part in packs.parts {
            XCTAssertEqual(tokyo.partFolder(forStartIndex: part.start), part.folder)
            for file in packs.partFiles {
                XCTAssertEqual(tokyo.assetPackPath(of: "\(part.folder)/\(file)"), "MapPacks/\(part.folder)/\(file)")
            }
        }
        XCTAssertNil(tokyo.partFolder(forStartIndex: packs.parts.count + 1))
        for pack in [packs.base] + packs.parts {
            let place = try XCTUnwrap(OverseasMap.packPlaces.first { $0.folder == pack.folder }, pack.folder)
            XCTAssertEqual(place.prefecture.english, pack.english)
            XCTAssertTrue(pack.chinese.hasPrefix(place.prefecture.chinese), pack.chinese)
            XCTAssertTrue(pack.prefecture.hasPrefix(place.prefecture.japanese), pack.prefecture)
        }
        // Every system named has its files among the shared ones.
        for system in tokyo.systems {
            XCTAssertTrue(packs.sharedFiles.contains("\(system).json"), system)
            XCTAssertTrue(packs.sharedFiles.contains("\(system)_times.json"), system)
            XCTAssertNotNil(TrackGauge.ofRealLine(system), "\(system) has no gauge to be laid at")
        }
        let box = packs.base.box
        XCTAssertTrue(box.south...box.north ~= tokyo.arrival.latitude && box.west...box.east ~= tokyo.arrival.longitude)
    }

    /// No file of the packs is in the app, nor an asset pack's manifest,
    /// so nothing of Tokyo is uploaded with a release.
    func testNoPackOfTokyoIsInTheApp() {
        let tokyo = OverseasMap.tokyo
        for folder in [tokyo.packFolder] + tokyo.partFolders {
            for path in ["RailwayGameApp/Resources/MapPacks/\(folder)", "RailwayGameApp/AssetPacks/\(folder).json"] {
                XCTAssertFalse(FileManager.default.fileExists(atPath: Self.repository.appendingPathComponent(path).path), path)
            }
        }
        XCTAssertFalse(tokyo.isCarried)
        XCTAssertFalse(OverseasMaps.openForDebug.contains(tokyo), "a Debug build does not wait for a pack that does not exist")
    }

    // MARK: - Dark

    func testTokyoIsOnNoListOfOpenMaps() {
        XCTAssertEqual(OverseasMaps.open, [.hongKong, .rovaniemi, .fukuoka, .kansai])
        XCTAssertFalse(RegionID.jpTokyo.isOpenForGameplay)
        XCTAssertFalse(MapPack.currentOpen().contains { $0.root.lastPathComponent.hasPrefix("tokyo") })
        XCTAssertFalse(AirRoutes(cities: OverseasMaps.open).maps.contains { $0.id == OverseasMap.tokyo.rawValue })
        XCTAssertNil(OverseasScreenshotLaunch.map(named: "tokyo"))
        XCTAssertNil(Map3DScenicMapID(OverseasMap.tokyo))
        for language in DisplayLanguage.allCases {
            XCTAssertFalse(DataSourceCredits.sections(in: language).contains { $0.id == "tokyoRailways" })
        }
        // No line of JR East's is on sale.
        XCTAssertFalse(RealBranchLine.overseasLines.contains { $0.system == "jreast" })
    }

    func testTokyoIsNothingTheShopSells() {
        XCTAssertEqual(IAPRegion.allCases, [.taiwan, .hongKong, .kyushuYamaguchi, .kansai])
        XCTAssertNil(IAPRegion(rawValue: OverseasMap.tokyo.rawValue))
        XCTAssertNil(AppStoreStarterRegionInferenceEngine.region(forMapID: OverseasMap.tokyo.rawValue))
        for language in DisplayLanguage.allCases {
            let texts = [MapUnlockCopy.regionList(in: language), MapUnlockCopy.paywallLead(in: language), MapUnlockCopy.paywallList(in: language)]
            for text in texts { XCTAssertFalse(text.contains("Tokyo") || text.contains("東京"), text) }
        }
    }

    /// The new game screens read with the maps open have no row of Tokyo's,
    /// and asking for its map starts nothing.
    @MainActor
    func testTheLauncherNeitherListsNorStartsTokyo() async {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tokyo-dark-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .traditionalChinese)
        await launcher.loadRealWorldData {
            RealWorldData.load(overseas: OverseasMaps.open, pack: HongKongRailwaysTests.pack, file: RealWorldDataLoadTests.file)
        }.value
        XCTAssertFalse(launcher.overseasGrounds.isEmpty)
        XCTAssertFalse(launcher.overseasGrounds.contains { $0.city == .tokyo } || launcher.overseasAwaited.contains { $0.city == .tokyo })
        XCTAssertFalse(launcher.overseasMapRows(in: .traditionalChinese).contains { $0.city == .tokyo })
        XCTAssertNil(launcher.firstMapConfirmation(for: OverseasMap.tokyo.rawValue))
        XCTAssertFalse(launcher.startOverseasMap(.tokyo))
        XCTAssertNil(launcher.session)
        XCTAssertFalse(launcher.askForMapPack(of: .tokyo))
    }

    /// A flight to Haneda from Taiwan ends as it did: its window does not
    /// say Tokyo is a map to open, as Hong Kong's does.
    @MainActor
    func testAFlightToTokyoDoesNotSayTokyoIsAMap() throws {
        var world = GameWorld.newGame(anchor: WholeTaiwan.anchor, bounds: WholeTaiwan.bounds, balance: Money(10_000_000_000_000), land: [], rules: .simple)
        world.setEconomyMode(.management)
        let session = GameSession(world: world, language: .traditionalChinese)
        let haneda = try XCTUnwrap(session.airRouteListings.first { $0.destination.name == OverseasMap.tokyo.destinationName })
        XCTAssertTrue(session.buyAirRoute(haneda, size: .wideBody, frequency: .real))
        let route = try XCTUnwrap(session.world.airRoutes.first)
        let airport = try XCTUnwrap(session.world.airports.firstIndex { $0.id == route.airport })
        let now = session.world.clock.now.seconds / 60
        let leg = Map3DAircraft.Leg(route: route.id, departure: now - route.flightMinutes - 1, outbound: true, airport: airport)
        session.setMap3DOpen(true)
        session.followAircraft(.init(flight: .init(leg: leg, landing: false), kind: .wideJet, phase: .climb, airport: airport))
        session.noteFollowedAircraft(nil, of: .init(leg: leg, landing: false))
        let window = try XCTUnwrap(session.airFlightWindow)
        XCTAssertTrue(window.arrived)
        XCTAssertNil(window.noteText)
    }
}
