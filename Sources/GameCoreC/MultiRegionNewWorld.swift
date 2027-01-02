import GameCore

// Decision 1738 (ANDROID-P34-MULTI-REGION-NEW-WORLD-BRIDGE): a new game on
// each of the five maps the game sells (Taiwan, Hong Kong, Kyushu and
// Yamaguchi, Kansai, Rovaniemi) through the C ABI, and the list of them.
// Only the standard library and GameCore: no Foundation, so no ICU.
//
// Every number is GamePresentation's, written out here because this target
// does not read the map packs: Taiwan's is ``worldCreateTaiwanNew``'s; each
// map outside Taiwan lies where its `pack.json` puts it
// (`MapPack.Layout(manifest:)`: the middle of its extent and the world that
// holds it), and its holidays are the country `CountryLookup` finds there.
// `MultiRegionNewWorldTests` holds every one to GamePresentation's answer.

/// One map a new game can be started on.
public struct NewWorldRegion: Equatable, Sendable {
    /// The region of the game it is.
    public let region: RegionID
    /// The middle of its world, in ten-millionths of a degree.
    public let anchorLatitude: Int64
    public let anchorLongitude: Int64
    /// Its world's size, in world units (1/64 m).
    public let width: Int64
    public let height: Int64
    /// The world's ``GameWorld/keepLeft`` (decision 202): on for all five,
    /// as iOS's `GameWorld.newGame` sets it for every map. Off does not
    /// mean keep right, only no side preferred; Finland's VR lines keep
    /// right by their own ``ServiceLine/keepsRight`` (decision 564) with
    /// it on or off (decision 1743).
    public let keepLeft: Bool
    /// The country whose holidays its passengers keep
    /// (``HolidayCalendar/countries``).
    public let countryCode: String
    /// Whether the map is open from the first day: Taiwan's, and
    /// Rovaniemi's, which the map picker offers from the start; the others
    /// open by an airport's flights.
    public let defaultUnlocked: Bool

    /// The five, in the order the list gives them.
    public static let all: [NewWorldRegion] = [taiwan, hongKong, kyushu, kansai, rovaniemi]

    /// Taiwan's Taipei–Taoyuan map, as ``worldCreateTaiwanNew`` lays it.
    public static let taiwan = NewWorldRegion(
        region: .taiwan, anchorLatitude: 250_414_751, anchorLongitude: 1_213_111_694,
        width: 4_194_304, height: 4_194_304, keepLeft: true, countryCode: "TW", defaultUnlocked: true
    )
    /// `MapPacks/hongkong`.
    public static let hongKong = NewWorldRegion(
        region: .hongKong, anchorLatitude: 223_543_496, anchorLongitude: 1_141_375_000,
        width: 4_008_773, height: 2_909_631, keepLeft: true, countryCode: "HK", defaultUnlocked: false
    )
    /// `MapPacks/fukuoka`: Kyushu with Yamaguchi.
    public static let kyushu = NewWorldRegion(
        region: .fukuoka, anchorLatitude: 328_594_971, anchorLongitude: 1_307_950_000,
        width: 17_415_075, height: 26_505_660, keepLeft: true, countryCode: "JP", defaultUnlocked: false
    )
    /// `MapPacks/kansai`.
    public static let kansai = NewWorldRegion(
        region: .jpKansai, anchorLatitude: 349_791_555, anchorLongitude: 1_357_300_000,
        width: 8_522_739, height: 11_755_547, keepLeft: true, countryCode: "JP", defaultUnlocked: false
    )
    /// `MapPacks/rovaniemi`. Finland's railways run on the right: its VR
    /// lines keep right line by line (decision 564), and the world keeps
    /// left as iOS's does (decision 1743).
    public static let rovaniemi = NewWorldRegion(
        region: .rovaniemi, anchorLatitude: 665_512_574, anchorLongitude: 264_000_000,
        width: 6_804_050, height: 3_562_176, keepLeft: true, countryCode: "FI", defaultUnlocked: true
    )

    /// The map `code` names: ``RegionID``'s raw value or one of its short
    /// names, in any case of ASCII letters; `nil` for any other, the regions
    /// of Japan with no map among them.
    public static func named(_ code: String) -> NewWorldRegion? {
        var folded = ""
        for scalar in code.unicodeScalars {
            let value = scalar.value
            folded.unicodeScalars.append((65...90).contains(value) ? Unicode.Scalar(value + 32)! : scalar)
        }
        switch folded {
        case "taiwan", "tw": return taiwan
        case "hongkong", "hk", "hong-kong": return hongKong
        case "kyushu", "jp-kyushu", "fukuoka": return kyushu
        case "kansai", "jp-kansai", "osaka": return kansai
        case "rovaniemi", "fi-rovaniemi", "finland": return rovaniemi
        default: return nil
        }
    }

    /// The list as JSON, its keys and regions in a fixed order.
    public static var listJSON: String {
        let rows = all.map { each in
            "{\"regionId\":\"\(each.region.rawValue)\",\"anchorLatE7\":\(each.anchorLatitude),"
                + "\"anchorLonE7\":\(each.anchorLongitude),\"widthUnits\":\(each.width),\"heightUnits\":\(each.height),"
                + "\"keepLeft\":\(each.keepLeft),\"countryCode\":\"\(each.countryCode)\","
                + "\"defaultUnlocked\":\(each.defaultUnlocked)}"
        }
        return "{\"schema\":1,\"regions\":[" + rows.joined(separator: ",") + "]}"
    }

    /// A new game on this map in Management mode (`management`) or Free
    /// Play (unlimited funds), at 07:00 on Day 1 at ×10; `nil` when GameCore
    /// refuses a step.
    public func newWorld(management: Bool) -> GameWorld? {
        if region == .taiwan {
            guard let handle = worldCreateTaiwanNew(management ? 1 : 0), let box = WorldBox.from(handle) else { return nil }
            defer { worldFree(handle) }
            return box.world
        }
        // As worldCreateTaiwanNew: its costs and starting cash, so a whole
        // corridor can be bought from the catalog.
        let costs = ConstructionCosts(track: Money(480_000), station: Money(60_000_000), train: Money(45_000_000), car: Money(12_000_000))
        let eventSeed: UInt32 = 1
        guard let bounds = try? WorldBounds(width: width, height: height),
              let anchor = GeoAnchor(latitude: anchorLatitude, longitude: anchorLongitude),
              let disruptions = Disruptions(level: .light, country: countryCode, seed: eventSeed)
        else { return nil }
        var world = GameWorld(bounds: bounds, economy: GameEconomy(balance: Money(15_000_000_000), costs: costs))
        world.setGeoAnchor(anchor)
        world.setEconomyMode(management ? .management : .free)
        world.setUnlimitedFunds(!management)
        do {
            try world.setTrafficControl(true)
            try world.setFareBaseline(FareRules.standardFare)
            try world.mapGround()
        } catch {
            return nil
        }
        world.setPassengerRoutingMode(.network)
        world.setWeeklyDemand(true)
        world.setBusSubsidies(true)
        world.setBusSatisfactionFeedback(true)
        world.setTransitDisruptions(true)
        world.setDemandEvents(seed: eventSeed)
        world.setDisruptions(disruptions)
        world.setTownGrowth(true)
        world.setDistanceDemand(true)
        // GameWorld.newOverseasGame: a city's far stations draw less.
        world.setFarDemand(true)
        // newGame: every map but the whole of Taiwan ends on land or on
        // a neighbour's railway. Decision 2565: but Rovaniemi's, as
        // OverseasMap.hasOutsideConnections, with forest round it.
        world.setOutsideConnections(region != .rovaniemi)
        world.setDoorCrowding(true)
        world.setKeepLeft(keepLeft)
        world.setRealisticOperation(true)
        world.setBlockSections(true)
        world.setCurveSpeedLimits(true)
        world.setRealCarLengths(true)
        world.setRollingStockEconomics(true)
        world.setLineAccounts(true)
        world.setFlexDispatch(true)
        world.enableRoads()
        world.setLandDemand(true)
        world.setTidalDemand(true)
        world.setCityBuildings(true)
        world.setCityDemand(true)
        world.setCityFootprints(true)
        world.setAreaBuyOut(true)
        world.enableBuildingMaterials()
        world.setCityRequests(seed: eventSeed)
        // 42 ticks of ten minutes: 07:00 on Day 1.
        world.setSpeed(.fast)
        do {
            try world.advance(ticks: 42)
        } catch {
            return nil
        }
        world.setSpeed(.x10)
        return world
    }
}

/// A new game on the map `regionCode` names (``NewWorldRegion/named(_:)``),
/// in Management mode (`managementMode != 0`) or Free Play: its handle, or
/// `NULL` for no code, a code of no map the game sells, or a world GameCore
/// refused. Free it with `rg_world_free`.
@c(rg_world_create_region_new)
public func worldCreateRegionNew(_ regionCode: UnsafePointer<CChar>?, _ managementMode: Int32) -> UnsafeMutableRawPointer? {
    guard let regionCode, let region = NewWorldRegion.named(String(cString: regionCode)),
          let world = region.newWorld(management: managementMode != 0) else { return nil }
    return Unmanaged.passRetained(WorldBox(world: world)).toOpaque()
}

/// Writes the maps a new game can be started on as UTF-8 JSON (schema 1)
/// with a closing zero, and gives its length in bytes without the zero.
/// With `NULL` or a capacity of 0 nothing is written; with a buffer too
/// short for the whole of it, an empty string is.
@c(rg_world_supported_regions_json)
public func worldSupportedRegionsJSON(_ out: UnsafeMutablePointer<CChar>?, _ capacity: Int32) -> Int32 {
    let json = NewWorldRegion.listJSON
    let length = json.utf8.count
    guard let out, capacity > 0 else { return Int32(length) }
    guard Int(capacity) > length else {
        out[0] = 0
        return Int32(length)
    }
    _ = write(json, to: out, capacity: Int(capacity))
    return Int32(length)
}
