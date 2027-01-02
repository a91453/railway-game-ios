import Foundation
import GameCore

// Decision 2594: what the real-world map picker lists, region by region. The
// picker used to be one list of every region's starts and whole maps, with
// the whole of Taiwan, which counts no achievements, first. Now each region
// is a tab: its starts that count come first, and its whole map, which does
// not count, always stands last, in a section of its own. Typing in the
// search lists the matches of every region at once.

/// One region of the picker: Taiwan, or a map outside it.
public enum RealWorldPickerTab: Hashable, Identifiable, Sendable {
    case taiwan
    case overseas(OverseasMap)

    /// The tab the picker opens at.
    public static let standard = RealWorldPickerTab.taiwan

    /// The maps whose tabs come first, in this order. Any other map follows
    /// them in ``OverseasMap``'s order, so a new one needs no change here.
    static let leadingMaps: [OverseasMap] = [.hongKong, .kansai, .fukuoka, .rovaniemi]

    /// The tabs of a build that offers `maps`: Taiwan's, then a tab a map.
    public static func all(offering maps: [OverseasMap]) -> [RealWorldPickerTab] {
        let ordered = leadingMaps + OverseasMap.allCases.filter { !leadingMaps.contains($0) }
        return [.taiwan] + ordered.filter(maps.contains).map(RealWorldPickerTab.overseas)
    }

    public var id: String {
        switch self {
        case .taiwan: AirMap.taiwan.id
        case .overseas(let map): map.rawValue
        }
    }

    public var accessibilityIdentifier: String { "realWorld.tab.\(id)" }

    /// The region's name, as the first map's hint and its confirmation call
    /// it, but for Kansai's, which needs no "Japan" before it here.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .taiwan: AirMap.taiwan.regionName(in: language)
        case .overseas(.fukuoka): AirMap(.fukuoka).regionName(in: language)
        case .overseas(let map): map.name(in: language)
        }
    }

    /// Whether a game starts where the player puts the square on the map
    /// (Build Here). Elsewhere the map only shows the region, and its games
    /// start from the list.
    public var placesSquare: Bool { self == .taiwan }

    /// Where the map flies when the tab is chosen.
    public var focus: RealWorldPickerFocus {
        switch self {
        case .taiwan:
            let anchor = RealWorldPlace.standard.anchor
            return RealWorldPickerFocus(latitude: anchor.latitudeDegrees, longitude: anchor.longitudeDegrees, spanMetres: 23_000)
        // Victoria Harbour, between Kowloon and Hong Kong Island.
        case .overseas(.hongKong):
            return RealWorldPickerFocus(latitude: 22.2950, longitude: 114.1720, spanMetres: 40_000)
        // Between Osaka and Kyoto, both in view.
        case .overseas(.kansai):
            return RealWorldPickerFocus(latitude: 34.8500, longitude: 135.6200, spanMetres: 90_000)
        // Fukuoka, with the north of Kyushu and Shimonoseki round it.
        case .overseas(.fukuoka):
            return RealWorldPickerFocus(latitude: 33.5902, longitude: 130.4207, spanMetres: 160_000)
        case .overseas(.rovaniemi):
            return RealWorldPickerFocus(latitude: 66.5030, longitude: 25.7290, spanMetres: 50_000)
        case .overseas(let map):
            return RealWorldPickerFocus(latitude: map.arrival.latitude, longitude: map.arrival.longitude, spanMetres: 60_000)
        }
    }
}

/// A place for the picker's map to look at: its middle, in degrees, and how
/// much of the Earth is in view round it.
public struct RealWorldPickerFocus: Hashable, Sendable {
    public let latitude: Double
    public let longitude: Double
    public let spanMetres: Double
}

/// A map outside Taiwan as the picker lists it: how it stands, and its
/// starts (``GameLauncher/realWorldPickerRegions(in:)``).
public struct RealWorldPickerRegion: Equatable, Sendable {
    public let row: OverseasMapRow
    public let starts: [OverseasStartRow]

    public var tab: RealWorldPickerTab { .overseas(row.city) }
}

extension GameLauncher {
    /// Every map outside Taiwan the picker offers now, with its starts.
    public func realWorldPickerRegions(in language: DisplayLanguage) -> [RealWorldPickerRegion] {
        overseasMapRows(in: language).map { RealWorldPickerRegion(row: $0, starts: overseasStartRows(for: $0, in: language)) }
    }
}

/// What a tab shows beside its name while its region cannot be started.
public enum RealWorldPickerBadge: Hashable, Sendable {
    case locked
    case notDownloaded

    public init?(_ row: OverseasMapRow) {
        guard row.closed != nil else { return nil }
        self = row.waitsForDownload ? .notDownloaded : .locked
    }

    public var symbol: String {
        switch self {
        case .locked: "lock.fill"
        case .notDownloaded: "arrow.down.circle"
        }
    }

    public func text(in language: DisplayLanguage) -> String {
        switch self {
        case .locked: language.text("Locked", "未解鎖")
        case .notDownloaded: language.text("Not downloaded", "尚未下載")
        }
    }
}

/// One row, or one group of rows, of the picker's list.
public enum RealWorldPickerItem: Equatable, Identifiable, Sendable {
    /// A place a game was started at before, by its place in that list.
    case recent(Int, GeoAnchor)
    /// A group of places that move the map: Taiwan's, or another country's.
    case placeGroup(RealWorldPlaceGroup)
    /// A place whose name is what the player typed.
    case match(RealWorldPlace)
    /// A start on a map outside Taiwan.
    case start(OverseasStartRow, OverseasMapRow)
    /// The whole of Taiwan.
    case wholeTaiwan
    /// The whole of a map outside Taiwan.
    case wholeOverseas(OverseasMapRow)

    /// Its row's accessibility identifier; a group's is its label's.
    public var id: String {
        switch self {
        case .recent(let index, _): "recent.\(index)"
        case .placeGroup(let group): "placeGroup.\(group.id)"
        case .match(let place): "match.\(place.id)"
        case .start(let start, _): start.id
        case .wholeTaiwan: "realWorld.wholeTaiwan"
        case .wholeOverseas(let row): "realWorld.overseas.\(row.city.rawValue).whole"
        }
    }

    /// Whether it opens a whole map, which achievements and rankings do not
    /// count.
    public var isWholeMap: Bool {
        switch self {
        case .wholeTaiwan, .wholeOverseas: true
        case .recent, .placeGroup, .match, .start: false
        }
    }
}

/// A section of the picker's list, in the order the list shows them.
public struct RealWorldPickerSection: Equatable, Identifiable, Sendable {
    public enum Kind: Hashable, Sendable {
        /// The places a game was started at before.
        case recent
        /// The region's starts that count towards achievements and rankings.
        case standardStarts
        /// The real railways' stations, by railway or as they match what is
        /// typed. The view lists them, from the launcher's railways.
        case railwayStations
        /// Places of other countries, folded.
        case elsewhere
        /// The listed cities that match what is typed.
        case cities
        /// What the map's own search found. The view lists them.
        case mapResults
        /// The whole maps, which achievements and rankings do not count:
        /// always the last section.
        case unrankedWholeMap
    }

    public let kind: Kind
    public let items: [RealWorldPickerItem]

    public var id: Kind { kind }

    init(_ kind: Kind, _ items: [RealWorldPickerItem] = []) {
        self.kind = kind
        self.items = items
    }

    /// The heading over the starts that count and over the whole maps, which
    /// say which is which; `nil` for a section that names itself otherwise.
    /// `countsFeats` is false for a new game whose money rules count no
    /// achievements wherever it starts.
    public func title(countsFeats: Bool, in language: DisplayLanguage) -> String? {
        switch kind {
        case .standardStarts:
            countsFeats ? language.text("Standard start (ranked)", "標準開局（計成就與排名）")
                : language.text("Standard start", "標準開局")
        case .unrankedWholeMap: language.text("Whole map (unranked)", "自由全開（不計成就與排名）")
        case .elsewhere: language.text("Cities elsewhere", "世界其他城市")
        case .cities: language.text("Cities", "城市")
        case .recent: language.text("Recent", "最近用過")
        case .railwayStations, .mapResults: nil
        }
    }
}

extension RealWorldPickerSection {
    /// Its heading's accessibility identifier. The maps outside Taiwan keep
    /// the one their fold had at the largest text sizes.
    public var titleIdentifier: String {
        if case .start = items.first { return "realWorld.overseasMaps" }
        return "realWorld.section.\(kind)"
    }
}

/// The picker's list: a tab's sections, or the matches of every region.
public enum RealWorldPickerSections {
    /// Whether the list shows matches instead of a tab.
    public static func isSearching(_ query: String) -> Bool {
        !query.allSatisfy(\.isWhitespace)
    }

    /// The sections while nothing is typed: `tab`'s own.
    public static func browsing(
        _ tab: RealWorldPickerTab, regions: [RealWorldPickerRegion], recent: [GeoAnchor] = []
    ) -> [RealWorldPickerSection] {
        switch tab {
        case .taiwan:
            let groups = RealWorldPlace.groups
            return filled([
                RealWorldPickerSection(.recent, recent.enumerated().map { .recent($0.offset, $0.element) }),
                RealWorldPickerSection(.standardStarts, groups.filter(\.isTaiwan).map { .placeGroup($0) }),
                RealWorldPickerSection(.railwayStations),
                RealWorldPickerSection(.elsewhere, groups.filter { !$0.isTaiwan }.map { .placeGroup($0) }),
                RealWorldPickerSection(.unrankedWholeMap, [.wholeTaiwan]),
            ])
        case .overseas:
            guard let region = regions.first(where: { $0.tab == tab }) else { return [] }
            return filled([
                RealWorldPickerSection(.standardStarts, region.starts.map { .start($0, region.row) }),
                RealWorldPickerSection(.unrankedWholeMap, offersWholeMap(region.row.city) ? [.wholeOverseas(region.row)] : []),
            ])
        }
    }

    /// The sections while the player types `query`: every region's matches,
    /// whichever tab is chosen.
    public static func searching(_ query: String, regions: [RealWorldPickerRegion]) -> [RealWorldPickerSection] {
        let key = RealWorldPlace.searchKey(query)
        func named(_ names: [String]) -> Bool {
            !key.isEmpty && names.contains { RealWorldPlace.searchKey($0).contains(key) }
        }
        let languages = DisplayLanguage.allCases
        let starts = regions.flatMap { region in
            region.starts.filter { start in
                named([start.name] + languages.map { region.tab.title(in: $0) })
            }.map { RealWorldPickerItem.start($0, region.row) }
        }
        let wholeTaiwan = named(languages.flatMap { [AirMap.taiwan.rowName(in: $0), AirMap.taiwan.regionName(in: $0)] })
        let wholeOverseas = regions.filter { region in
            offersWholeMap(region.row.city)
                && named(languages.flatMap { [region.tab.title(in: $0), region.row.city.wholeMapName(in: $0)] })
        }
        return filled([
            RealWorldPickerSection(.cities, RealWorldPlace.matching(query).prefix(matchLimit).map { .match($0) }),
            RealWorldPickerSection(.railwayStations),
            RealWorldPickerSection(.standardStarts, starts),
            RealWorldPickerSection(.mapResults),
            RealWorldPickerSection(.unrankedWholeMap, (wholeTaiwan ? [.wholeTaiwan] : []) + wholeOverseas.map { .wholeOverseas($0.row) }),
        ])
    }

    /// The most matches a section lists.
    public static let matchLimit = 50

    /// Whether the map has a row that opens it whole (decision 992).
    static func offersWholeMap(_ map: OverseasMap) -> Bool {
        map.wholeMapSummary(in: .english) != nil
    }

    /// `sections` without the empty ones, but for those the view fills.
    private static func filled(_ sections: [RealWorldPickerSection]) -> [RealWorldPickerSection] {
        sections.filter { !$0.items.isEmpty || $0.kind == .railwayStations || $0.kind == .mapResults }
    }
}

extension RealWorldPlaceGroup {
    /// Whether these are Taiwan's own places.
    public var isTaiwan: Bool { kind == .country("TW") }
}

extension NewGameOptions {
    /// Whether a new game with these options counts achievements and
    /// rankings, where its map does (``GameWorld/moneyRulesCountNoFeats``).
    public var countsFeats: Bool { funds != .unlimited && !worldRules.easesTheGame }
}
