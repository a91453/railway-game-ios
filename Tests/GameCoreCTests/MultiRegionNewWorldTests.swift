import Foundation
import GameCore
import GameCoreC
import GamePresentation
import XCTest

/// Decision 1738 (ANDROID-P34-MULTI-REGION-NEW-WORLD-BRIDGE): a new game on
/// each of the five maps the game sells, through the C ABI, lies where
/// GamePresentation lays it, is its region, and saves, loads and runs.
final class MultiRegionNewWorldTests: XCTestCase {
    private static var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }

    private func create(_ code: String?, _ mode: Int32) -> UnsafeMutableRawPointer? {
        guard let code else { return worldCreateRegionNew(nil, mode) }
        return code.withCString { worldCreateRegionNew($0, mode) }
    }

    private func save(_ handle: UnsafeMutableRawPointer) -> Data {
        let count = Int(worldSave(handle, nil, 0))
        var bytes = [UInt8](repeating: 0, count: count)
        XCTAssertEqual(Int(worldSave(handle, &bytes, Int64(count))), count)
        return Data(bytes)
    }

    private func load(_ data: Data) throws -> UnsafeMutableRawPointer {
        var error = [CChar](repeating: 0, count: 512)
        let handle = data.withUnsafeBytes { bytes in
            worldLoad(bytes.bindMemory(to: UInt8.self).baseAddress, Int64(bytes.count), &error, Int64(error.count))
        }
        return try XCTUnwrap(handle, String(decoding: error.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self))
    }

    private func regionID(_ handle: UnsafeMutableRawPointer) -> String {
        var fields = [Int64](repeating: 0, count: regionInfoStride)
        var id = [CChar](repeating: 0, count: 64)
        _ = worldRegion(handle, &fields, Int32(regionInfoStride), &id, Int32(id.count))
        return String(decoding: id.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    /// Each map outside Taiwan lies where its pack puts it, keeps the
    /// holidays of the country there, and Taiwan's is the Taiwan bridge's.
    func testEveryMapLiesWhereGamePresentationLaysIt() throws {
        XCTAssertEqual(NewWorldRegion.all.map(\.region), [.taiwan, .hongKong, .fukuoka, .jpKansai, .rovaniemi])
        for map in OverseasMap.allCases where OverseasMaps.open.contains(map) {
            let manifest = try Data(contentsOf: Self.root.appendingPathComponent("RailwayGameApp/Resources/MapPacks/\(map.packFolder)/pack.json"))
            let layout = try XCTUnwrap(MapPack.Layout(manifest: manifest), "\(map)")
            let region = try XCTUnwrap(NewWorldRegion.all.first { $0.region == map.regionID }, "\(map)")
            let bounds = layout.anchorBounds ?? layout.bounds
            XCTAssertEqual(region.anchorLatitude, layout.anchor.latitude, "\(map)")
            XCTAssertEqual(region.anchorLongitude, layout.anchor.longitude, "\(map)")
            XCTAssertEqual(region.width, bounds.width, "\(map)")
            XCTAssertEqual(region.height, bounds.height, "\(map)")
            XCTAssertEqual(region.countryCode, CountryLookup.country(at: layout.anchor), "\(map)")
            XCTAssertEqual(region.defaultUnlocked, !map.opensByFlights, "\(map)")
            XCTAssertTrue(OverseasMaps.open.contains(map), "\(map)")
        }
        let taiwan = NewWorldRegion.taiwan
        let anchor = try XCTUnwrap(GeoAnchor(latitude: taiwan.anchorLatitude, longitude: taiwan.anchorLongitude))
        XCTAssertEqual(taiwan.countryCode, CountryLookup.country(at: anchor))
        XCTAssertEqual(taiwan.countryCode, HolidayCalendar.home)
        // Decision 1743: every map keeps left as iOS's newGame sets it;
        // Rovaniemi's VR lines keep right by line (decision 564).
        XCTAssertEqual(NewWorldRegion.all.map(\.keepLeft), [true, true, true, true, true])
    }

    func testEveryCodeAndNoOther() {
        let codes: [String: RegionID] = [
            "taiwan": .taiwan, "tw": .taiwan, "TW": .taiwan,
            "hongKong": .hongKong, "hk": .hongKong, "hong-kong": .hongKong,
            "kyushu": .fukuoka, "jp-kyushu": .fukuoka, "fukuoka": .fukuoka,
            "kansai": .jpKansai, "jp-kansai": .jpKansai, "osaka": .jpKansai,
            "rovaniemi": .rovaniemi, "fi-rovaniemi": .rovaniemi, "finland": .rovaniemi,
        ]
        for (code, region) in codes { XCTAssertEqual(NewWorldRegion.named(code)?.region, region, code) }
        for region in [RegionID.taiwan, .hongKong, .rovaniemi, .fukuoka, .jpKansai] {
            XCTAssertEqual(NewWorldRegion.named(region.rawValue)?.region, region)
        }
        for code in ["", "tokyo", "mars", "jp-tokyo", "jp-nagoya", "jp-sanyo", "jp-hokuriku", "nagoya", " taiwan", "taiwan\u{301}"] {
            XCTAssertNil(NewWorldRegion.named(code), code)
            XCTAssertNil(create(code, 1), code)
        }
        XCTAssertNil(create(nil, 1))
        XCTAssertNil(create(nil, 0))
    }

    func testEveryMapStartsInBothModes() throws {
        for region in NewWorldRegion.all {
            for mode in [Int32(1), 0] {
                let label = "\(region.region.rawValue) mode \(mode)"
                let handle = try XCTUnwrap(create(region.region.rawValue, mode), label)
                defer { worldFree(handle) }
                XCTAssertEqual(regionID(handle), region.region.rawValue, label)

                let data = save(handle)
                let saved = try JSONDecoder().decode(SavedGame.self, from: data)
                let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any], label)
                XCTAssertEqual(object["saveVersion"] as? Int, 131, label)
                XCTAssertEqual(SavedGame.currentVersion, 131)
                let world = saved.world
                XCTAssertEqual(world.geoAnchor, GeoAnchor(latitude: region.anchorLatitude, longitude: region.anchorLongitude), label)
                XCTAssertEqual(world.bounds.width, region.width, label)
                XCTAssertEqual(world.bounds.height, region.height, label)
                XCTAssertEqual(world.keepLeft, region.keepLeft, label)
                XCTAssertEqual(world.disruptions?.country, region.countryCode, label)
                XCTAssertEqual(world.clock.now.seconds, 7 * 3_600, label)
                XCTAssertEqual(world.clock.speed, .x10, label)
                // Decision 2565: Rovaniemi has forest beyond its edge.
                XCTAssertEqual(world.outsideConnections, region.region != .rovaniemi, label)
                XCTAssertTrue(world.realisticOperation, label)
                XCTAssertTrue(world.ground.isMapped, label)
                XCTAssertEqual(world.economy.balance.amount, 15_000_000_000, label)
                XCTAssertEqual(world.economy.unlimitedFunds, mode == 0, label)
                XCTAssertEqual(world.accounts.mode, mode == 0 ? .free : .management, label)

                // Saved and loaded, the same world.
                let loaded = try load(data)
                defer { worldFree(loaded) }
                XCTAssertEqual(try JSONDecoder().decode(SavedGame.self, from: save(loaded)).world, world, label)
                XCTAssertEqual(regionID(loaded), region.region.rawValue, label)

                XCTAssertEqual(worldAdvance(handle, 10), 1, label)
                XCTAssertGreaterThan(worldSeconds(handle), 7 * 3_600, label)
            }
        }
    }

    /// Outside Taiwan every rule is the one the Taiwan bridge turns on, but
    /// the anchor, size, holidays, keeping left and far demand.
    func testOverseasRulesMatchTheTaiwanBridge() throws {
        let taiwan = try XCTUnwrap(NewWorldRegion.taiwan.newWorld(management: true))
        for region in NewWorldRegion.all.dropFirst() {
            let world = try XCTUnwrap(region.newWorld(management: true))
            let label = region.region.rawValue
            XCTAssertTrue(world.farDemand, label)
            XCTAssertEqual(world.economy.costs, taiwan.economy.costs, label)
            XCTAssertEqual(world.accounts.fareBaseline, taiwan.accounts.fareBaseline, label)
            XCTAssertEqual(world.isTrafficControlEnabled, taiwan.isTrafficControlEnabled, label)
            XCTAssertEqual(world.passengerRoutingMode, taiwan.passengerRoutingMode, label)
            XCTAssertEqual(world.blockSections, taiwan.blockSections, label)
            XCTAssertEqual(world.curveSpeedLimits, taiwan.curveSpeedLimits, label)
            XCTAssertEqual(world.realCarLengths, taiwan.realCarLengths, label)
            XCTAssertEqual(world.rollingStockEconomics, taiwan.rollingStockEconomics, label)
            XCTAssertEqual(world.lineAccounts, taiwan.lineAccounts, label)
            XCTAssertEqual(world.flexDispatch, taiwan.flexDispatch, label)
            XCTAssertEqual(world.doorCrowding, taiwan.doorCrowding, label)
            XCTAssertEqual(world.weeklyDemand, taiwan.weeklyDemand, label)
            XCTAssertEqual(world.tidalDemand, taiwan.tidalDemand, label)
            XCTAssertEqual(world.distanceDemand, taiwan.distanceDemand, label)
            XCTAssertEqual(world.busSubsidies, taiwan.busSubsidies, label)
            XCTAssertEqual(world.transitDisruptions, taiwan.transitDisruptions, label)
            XCTAssertEqual(world.townGrowth, taiwan.townGrowth, label)
            XCTAssertEqual(world.landDemand, taiwan.landDemand, label)
            XCTAssertEqual(world.cityBuildings, taiwan.cityBuildings, label)
            XCTAssertEqual(world.cityDemand, taiwan.cityDemand, label)
            XCTAssertEqual(world.roads, taiwan.roads, label)
            XCTAssertEqual(world.landBlocks, taiwan.landBlocks, label)
            XCTAssertEqual(world.mapExpansion, taiwan.mapExpansion, label)
            XCTAssertEqual(world.demandEvents?.seed, taiwan.demandEvents?.seed, label)
            XCTAssertEqual(world.disruptions?.level, taiwan.disruptions?.level, label)
            XCTAssertEqual(world.disruptions?.seed, taiwan.disruptions?.seed, label)
        }
    }

    func testSupportedRegionsJSON() throws {
        let length = Int(worldSupportedRegionsJSON(nil, 0))
        XCTAssertGreaterThan(length, 0)
        var none = [CChar](repeating: 7, count: 4)
        XCTAssertEqual(Int(worldSupportedRegionsJSON(&none, 0)), length)
        XCTAssertEqual(none[0], 7, "a capacity of 0 writes nothing")

        // One byte short of the closing zero: an empty string.
        var short = [CChar](repeating: 7, count: length)
        XCTAssertEqual(Int(worldSupportedRegionsJSON(&short, Int32(length))), length)
        XCTAssertEqual(short[0], 0)

        var full = [CChar](repeating: 7, count: length + 1)
        XCTAssertEqual(Int(worldSupportedRegionsJSON(&full, Int32(length + 1))), length)
        XCTAssertEqual(full[length], 0)
        let bytes = Data(full.prefix(length).map { UInt8(bitPattern: $0) })
        XCTAssertEqual(String(decoding: bytes, as: UTF8.self), NewWorldRegion.listJSON)

        struct List: Decodable {
            struct Row: Decodable {
                let regionId: String
                let anchorLatE7: Int64
                let anchorLonE7: Int64
                let widthUnits: Int64
                let heightUnits: Int64
                let keepLeft: Bool
                let countryCode: String
                let defaultUnlocked: Bool
            }
            let schema: Int
            let regions: [Row]
        }
        let list = try JSONDecoder().decode(List.self, from: bytes)
        XCTAssertEqual(list.schema, 1)
        XCTAssertEqual(list.regions.count, 5)
        for (row, region) in zip(list.regions, NewWorldRegion.all) {
            XCTAssertEqual(row.regionId, region.region.rawValue)
            XCTAssertNotNil(RegionID(rawValue: row.regionId))
            XCTAssertEqual(row.anchorLatE7, region.anchorLatitude)
            XCTAssertEqual(row.anchorLonE7, region.anchorLongitude)
            XCTAssertEqual(row.widthUnits, region.width)
            XCTAssertEqual(row.heightUnits, region.height)
            XCTAssertEqual(row.keepLeft, region.keepLeft)
            XCTAssertEqual(row.countryCode, region.countryCode)
            XCTAssertEqual(row.defaultUnlocked, region.defaultUnlocked)
        }
        XCTAssertEqual(list.regions.map(\.defaultUnlocked), [true, false, false, false, true])
        XCTAssertEqual(NewWorldRegion.listJSON, NewWorldRegion.listJSON, "deterministic")
    }
}
