// Decision 428: a game that started without roads (a save from before
// decision 400, or a map whose new games had none) can turn them on, from
// the bus tool, so its buses can run. Never by itself as a save is read:
// the player's old game does not grow roads unasked.

import GameCore

/// What the bus tool offers in a game without roads (decision 428).
public enum RoadsOffer: Hashable, Sendable {
    /// The roads can be turned on: a blank map's grow from its towns, a
    /// real-world map's are read from the base map with its land.
    case available
    /// A real-world map outside Taiwan whose land came all at once (or not
    /// at all): the base map is Taiwan's alone, so no roads would come.
    /// Decision 438: they can still be turned on, with none of the city's,
    /// for the player to lay their own.
    case ownRoadsOnly

    /// What the bus tool says about it.
    public func text(in language: DisplayLanguage) -> String {
        switch self {
        case .available:
            language.text(
                "This game has no roads yet. Turn them on and the towns' roads grow toward your stations, and buses can run on them.",
                "這個存檔還沒有道路。打開後，城鎮的路會慢慢長向車站，就能開公車。"
            )
        case .ownRoadsOnly:
            language.text(
                "This map has no roads of its own. Turn roads on, then lay your own in the Transit tool and run buses on them.",
                "這張地圖沒有現成的道路。打開後，可以在「接駁」工具自己鋪路，再開公車。"
            )
        }
    }

    /// Whether Taiwan's bundled base map covers `anchor` (decision 440):
    /// Taiwan, Penghu, Kinmen and Matsu, within the box round them (the
    /// country lookup takes a point far out at sea for Taiwan).
    static func isTaiwanBaseMap(at anchor: GeoAnchor) -> Bool {
        (218_000_000...265_000_000).contains(anchor.latitude) && (1_180_000_000...1_222_000_000).contains(anchor.longitude)
            && CountryLookup.country(at: anchor) == HolidayCalendar.home
    }

    /// Whether `baseMap` (Taiwan's plus any loaded overseas city packs) has
    /// roads round `anchor`; falls back to ``isTaiwanBaseMap(at:)`` when no
    /// base map is loaded yet.
    static func baseMapHasRoads(at anchor: GeoAnchor, in baseMap: BaseMapTiles? = nil) -> Bool {
        baseMap?.hasRoads(at: anchor) ?? isTaiwanBaseMap(at: anchor)
    }

    /// Whether `baseMap` has roads for `world` (checking Taiwan at the
    /// anchor, or any loaded overseas city's base map intersecting the
    /// world's geographic bounds).
    static func baseMapHasRoads(for world: GameWorld, in baseMap: BaseMapTiles?) -> Bool {
        guard let anchor = world.geoAnchor else { return false }
        if let baseMap, let frame = RealWorldFrame(world: world) {
            return baseMap.hasRoads(for: world, frame: frame)
        }
        return baseMapHasRoads(at: anchor, in: baseMap)
    }

    /// The button that turns them on, and the title of its confirmation.
    public static func buttonTitle(in language: DisplayLanguage) -> String {
        language.text("Turn On Roads and Buses", "打開道路與公車")
    }

    /// What the confirmation says before they are turned on.
    public static func confirmation(in language: DisplayLanguage) -> String {
        language.text(
            "Once on, roads can't be turned off. They grow a little each month. It's free.",
            "打開後不能關閉，路會每個月長一點。不用花錢。"
        )
    }
}

extension GameWorld {
    /// The middles of the towns a blank map began with (decision 428),
    /// whose roads turning them on starts from, as a new game's
    /// (``Land/townCentres(seed:in:)``). A new game draws its towns, demand
    /// events, weather and the city's requests from one seed, and buying
    /// the map keeps it: the first of these the world still holds whose
    /// towns other than the first (always the world's middle) have land
    /// at their middles is taken. With none, only the world's middle.
    func startingTowns() -> [PlanPoint] {
        let seeds = [mapExpansion?.townSeed, demandEvents?.seed, disruptions?.seed, cityRequests?.seed].compactMap { $0 }
        for seed in seeds {
            let towns = Land.townCentres(seed: seed, in: bounds)
            let peopled = towns.dropFirst().allSatisfy {
                land.cell(row: Int($0.y / Land.cellLength), column: Int($0.x / Land.cellLength)) != nil
            }
            if peopled { return towns }
        }
        return [PlanPoint(x: bounds.width / 2, y: bounds.height / 2)]
    }
}

extension GameSession {
    /// Whether the bus tool is in the toolbar (decision 428): in every
    /// game but the tutorial and the lessons. Without roads it offers to
    /// turn them on (``roadsOffer``); with them it draws routes
    /// (``allowsBusTool``).
    public var offersBusTool: Bool {
        tutorial == nil && lesson == nil
    }

    /// What the bus tool offers in a game without roads, or `nil` when the
    /// game has them or is the tutorial or a lesson (decision 428).
    /// Decision 440: a real-world map whose base map holds its roads
    /// (Taiwan or any loaded overseas city pack) reads them round its
    /// stations (``readRoads(in:baseMap:ahead:)``); only a map outside
    /// every loaded base map gets only the player's own (decision 438).
    public var roadsOffer: RoadsOffer? {
        guard world.roads == nil, offersBusTool else { return nil }
        guard world.geoAnchor != nil, world.landBlocks == nil else { return .available }
        return RoadsOffer.baseMapHasRoads(for: world, in: baseMap) ? .available : .ownRoadsOnly
    }

    /// Turns the roads on (decision 428): a blank map's from the towns it
    /// began with (``GameWorld/startingTowns()``), a real-world map's read
    /// from the base map with its land, in the same edit. Free, and they
    /// stay on. Refused in the tutorial and the lessons; GameCore refuses a
    /// game that has them. Decision 438: a map whose roads cannot be read
    /// gets none of the city's, for the player to lay their own.
    public func turnOnRoads() {
        guard offersBusTool else {
            message = StatusMessage(kind: .failure, text: language.text(
                "Roads can't be turned on in the tutorial or a lesson.", "教學與課程中不能打開道路。"
            ))
            return
        }
        let ownOnly = roadsOffer == .ownRoadsOnly
        perform(.turnOnRoads(towns: world.geoAnchor == nil ? world.startingTowns() : [])) { _, _, _ in
            ownOnly
                ? language.text(
                    "Roads and buses are on. Switch the Transit tool to Roads to lay your own.",
                    "道路與公車打開了。把「接駁」工具切到「道路」就能自己鋪路。"
                )
                : language.text(
                    "Roads and buses are on. The roads grow toward your stations each month.",
                    "道路與公車打開了。路每個月會往車站長一點。"
                )
        }
    }
}
