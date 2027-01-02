import Foundation
import GameCore
import GamePresentation
import XCTest

/// Decision 332: a real-world map's realistic rule stops at the share of
/// trips by scooter and car of the county or city it starts in (MOTC 2024
/// travel survey, table 4).
final class ModeShiftCountiesTests: XCTestCase {
    private static let bundled: PlaceNames? = {
        let url = BundledRealData.directory
            .deletingLastPathComponent()
            .appendingPathComponent("RealWorld/taiwan_place_names.json")
        return (try? Data(contentsOf: url)).flatMap { try? PlaceNames(data: $0) }
    }()

    private func names() throws -> PlaceNames {
        try XCTUnwrap(Self.bundled, "The app's place names file reads")
    }

    private func anchor(_ latitude: Double, _ longitude: Double) throws -> GeoAnchor {
        try XCTUnwrap(GeoAnchor(latitude: Int64((latitude * 10_000_000).rounded()), longitude: Int64((longitude * 10_000_000).rounded())))
    }

    func testTheTableHasEveryCountyOfTaiwan() {
        XCTAssertEqual(ModeShiftCounties.shares.count, 22)
        XCTAssertTrue(ModeShiftCounties.shares.values.allSatisfy { (0...1_000).contains($0) })
        XCTAssertEqual(ModeShiftCounties.shares["臺北市"], 370)
        XCTAssertEqual(ModeShiftCounties.shares["彰化縣"], 891)
    }

    /// Every township in the bundled file names one of the table's
    /// counties, and the main stations stand in theirs.
    func testTheTownshipsKnowTheirCounties() throws {
        let names = try names()
        for (latitude, longitude, county) in [
            (25.04780, 121.51700, "臺北市"), // Taipei
            (25.01390, 121.46410, "新北市"), // Banqiao
            (24.08160, 120.53850, "彰化縣"), // Changhua
            (22.63940, 120.30250, "高雄市"), // Kaohsiung
            (24.43740, 118.31930, "金門縣"), // Kinmen
        ] {
            XCTAssertEqual(names.county(containing: RealRailways.Coordinate(latitude: latitude, longitude: longitude)), county)
        }
        XCTAssertNil(names.county(containing: RealRailways.Coordinate(latitude: 24.0, longitude: 119.9)), "the strait")
    }

    func testANewGameTakesItsCountysShare() throws {
        let names = try names()
        XCTAssertEqual(ModeShiftCounties.cap(at: try anchor(25.04780, 121.51700), in: names), 370)
        XCTAssertEqual(ModeShiftCounties.cap(at: try anchor(24.08160, 120.53850), in: names), 891)
        // A blank map, abroad, or without the names: the national share.
        XCTAssertEqual(ModeShiftCounties.cap(at: nil, in: names), ModeShift.nationalShare)
        XCTAssertEqual(ModeShiftCounties.cap(at: try anchor(35.68120, 139.76710), in: names), ModeShift.nationalShare)
        XCTAssertEqual(ModeShiftCounties.cap(at: try anchor(25.04780, 121.51700), in: nil), ModeShift.nationalShare)

        var world = GameWorld.newGame()
        var options = NewGameOptions()
        options.rules = .realistic
        options.apply(to: &world, modeShiftCap: 370)
        XCTAssertEqual(world.modeShift, ModeShift(rule: .realistic, cap: 370))
        options.rules = .simple
        options.apply(to: &world, modeShiftCap: 370)
        XCTAssertEqual(world.modeShift, .simple)
    }

    /// Decision 2599: whole-Taiwan starts use Taipei City's cap (`370`,
    /// matching a Taipei real-world start) instead of the rural-weighted
    /// national average (`720`), while overseas maps explicitly resolve
    /// through `ModeShiftCounties.cap(for:)` and stay on `nationalShare`
    /// until official regional travel surveys are bundled and credited.
    func testWholeTaiwanAndOverseasCaps() throws {
        let names = try names()
        let taipei = try anchor(25.04780, 121.51700)
        XCTAssertEqual(ModeShiftCounties.wholeTaiwanCap, 370)
        XCTAssertEqual(ModeShiftCounties.wholeTaiwanCap, ModeShiftCounties.cap(at: taipei, in: names))
        XCTAssertNotEqual(ModeShiftCounties.wholeTaiwanCap, ModeShift.nationalShare)
        for city in OverseasMap.allCases {
            XCTAssertEqual(ModeShiftCounties.cap(for: city), ModeShift.nationalShare, city.rawValue)
        }
    }

    @MainActor
    func testStartWholeTaiwanUsesTaipeiCapUnderRealisticRules() throws {
        let names = try names()
        let taipei = try anchor(25.04780, 121.51700)
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ModeShiftWholeTaiwan-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let launcher = GameLauncher(library: SaveLibrary(directory: directory), language: .english)
        var options = NewGameOptions()
        options.rules = .realistic
        launcher.newGameOptions = options

        // Works even before `placeNames` is loaded.
        launcher.startWholeTaiwan()
        let wholeWorld = try XCTUnwrap(launcher.session?.world)
        XCTAssertEqual(wholeWorld.modeShift, ModeShift(rule: .realistic, cap: 370))
        XCTAssertNotEqual(wholeWorld.modeShift?.cap, ModeShift.nationalShare)

        // Matches a real-world Taipei start under the same realistic options.
        launcher.placeNames = names
        launcher.startNewGame(at: taipei)
        let taipeiWorld = try XCTUnwrap(launcher.session?.world)
        XCTAssertEqual(taipeiWorld.modeShift, wholeWorld.modeShift)

        // Simple rules still keep the simple cap (200).
        options.rules = .simple
        launcher.newGameOptions = options
        launcher.startWholeTaiwan()
        XCTAssertEqual(launcher.session?.world.modeShift, .simple)
    }

    @MainActor
    func testStartOverseasMapAppliesExplicitOverseasCap() throws {
        let extents: [OverseasMap: (north: Double, south: Double, west: Double, east: Double)] = [
            .hongKong: (22.56, 22.15, 113.83, 114.44),
            .rovaniemi: (66.75, 66.35, 25.30, 27.50),
            .fukuoka: (33.70, 33.50, 130.25, 130.55),
            .kansai: (34.80, 34.60, 135.40, 135.60),
        ]
        for city in OverseasMaps.open.sorted(by: { $0.rawValue < $1.rawValue }) {
            let box = try XCTUnwrap(extents[city], city.rawValue)
            let base = FileManager.default.temporaryDirectory
                .appendingPathComponent("ModeShiftOverseas-\(city.rawValue)-\(UUID().uuidString)", isDirectory: true)
            defer { try? FileManager.default.removeItem(at: base) }
            let packDir = base.appendingPathComponent("pack", isDirectory: true)
            try FileManager.default.createDirectory(at: packDir, withIntermediateDirectories: true)
            let manifest = """
            {"extent":{"north":\(box.north),"south":\(box.south),"west":\(box.west),"east":\(box.east)},"files":{}}
            """
            try Data(manifest.utf8).write(to: packDir.appendingPathComponent("pack.json"))
            let ground = try OverseasGround(city: city, pack: MapPack(root: packDir))

            let launcher = GameLauncher(library: SaveLibrary(directory: base.appendingPathComponent("saves", isDirectory: true)), language: .english)
            launcher.overseasGrounds = [ground]

            var options = NewGameOptions()
            options.rules = .realistic
            launcher.newGameOptions = options
            XCTAssertTrue(launcher.startOverseasMap(city), "\(city.rawValue): \(launcher.message?.text ?? "")")
            XCTAssertEqual(
                launcher.session?.world.modeShift,
                ModeShift(rule: .realistic, cap: ModeShiftCounties.cap(for: city)),
                city.rawValue
            )

            XCTAssertTrue(launcher.startOverseasMap(city, wholeMap: true), "\(city.rawValue) whole: \(launcher.message?.text ?? "")")
            XCTAssertEqual(
                launcher.session?.world.modeShift,
                ModeShift(rule: .realistic, cap: ModeShiftCounties.cap(for: city)),
                "\(city.rawValue) wholeMap"
            )

            options.rules = .simple
            launcher.newGameOptions = options
            XCTAssertTrue(launcher.startOverseasMap(city), "\(city.rawValue) simple: \(launcher.message?.text ?? "")")
            XCTAssertEqual(launcher.session?.world.modeShift, .simple, "\(city.rawValue) simple")
        }
    }
}
