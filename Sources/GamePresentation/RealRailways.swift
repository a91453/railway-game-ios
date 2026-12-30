import Foundation
import GameCore

// Taiwan's real railways under a real-world map (after Stage E2, ARCHITECTURE
// decision 50): the lines and stations the owner's `Railway/` site draws
// under its map, ported with its data as it is. The app bundles the site's
// own files and draws them on Apple's map, under the map's labels as the
// site draws them under MapLibre's; the real-world picker lists the
// stations as places to start at. The site is no longer maintained, so
// where its line shapes are off the real track the game redraws them from
// OpenStreetMap (`tools/real-railways/`, three stretches since 2026-10-05).
//
// None of it is the game's: the rules never see a real railway, a save
// keeps nothing of it, and the player builds their own railway over it.
//
// Sources (`Railway/site_archive_clean/`):
// - `data/track_lines.geojson` and `data/track_stations.geojson`: every
//   line's shape and stations. The colours the site draws them in are not
//   read: each line has its official colour (``System``), checked against
//   the operators and TDX (2026-10-05, the author's requests), mixed for
//   each look as the site mixes its own (`index.html` `railMix`);
// - `data/track_style_layers.json`: the casing, line and station widths and
//   the casing colour of each map theme;
// - `i18n/stations.json`: the stations' English names;
// - `index.html`: the systems and their labels, and the track display
//   setting (`trackStyle`: auto, faint, hidden);
// - `rail-discovery.js` `norm`: how a station's name is matched.
//
// The data comes from the Ministry of Transportation and Communications'
// TDX and from OpenStreetMap (``DataSourceCredits``).

/// Taiwan's railways as the owner's `Railway/` site has them: its lines,
/// the stations along them and the systems they belong to.
public struct RealRailways: Sendable {
    /// A point on the Earth in degrees (WGS-84), as the site's GeoJSON has
    /// it.
    public struct Coordinate: Hashable, Sendable {
        public let latitude: Double
        public let longitude: Double

        public init(latitude: Double, longitude: Double) {
            self.latitude = latitude
            self.longitude = longitude
        }

        /// Distance to another coordinate in metres (Haversine formula).
        public func distance(to other: Coordinate) -> Double {
            let earthRadius = 6_378_137.0
            let lat1 = latitude * .pi / 180
            let lat2 = other.latitude * .pi / 180
            let deltaLat = (other.latitude - latitude) * .pi / 180
            let deltaLon = (other.longitude - longitude) * .pi / 180
            let a = sin(deltaLat / 2) * sin(deltaLat / 2) + cos(lat1) * cos(lat2) * sin(deltaLon / 2) * sin(deltaLon / 2)
            let c = 2 * atan2(sqrt(a), sqrt(max(0, 1 - a)))
            return earthRadius * c
        }
    }

    /// A colour as the site writes it, `#RRGGBB`.
    public struct RGB: Hashable, Sendable {
        public let red: UInt8
        public let green: UInt8
        public let blue: UInt8

        public init(red: UInt8, green: UInt8, blue: UInt8) {
            self.red = red
            self.green = green
            self.blue = blue
        }

        /// The colour `#RRGGBB`, or `nil` for anything else.
        public init?(hex: String) {
            let digits = Array(hex.utf8)
            guard digits.count == 7, digits[0] == UInt8(ascii: "#") else { return nil }
            var values: [UInt8] = []
            for digit in digits.dropFirst() {
                switch digit {
                case UInt8(ascii: "0") ... UInt8(ascii: "9"): values.append(digit - UInt8(ascii: "0"))
                case UInt8(ascii: "a") ... UInt8(ascii: "f"): values.append(digit - UInt8(ascii: "a") + 10)
                case UInt8(ascii: "A") ... UInt8(ascii: "F"): values.append(digit - UInt8(ascii: "A") + 10)
                default: return nil
                }
            }
            self.init(red: values[0] << 4 | values[1], green: values[2] << 4 | values[3], blue: values[4] << 4 | values[5])
        }

        /// The colour `0xRRGGBB`.
        init(_ value: UInt32) {
            self.init(red: UInt8(truncatingIfNeeded: value >> 16), green: UInt8(truncatingIfNeeded: value >> 8), blue: UInt8(truncatingIfNeeded: value))
        }
    }

    /// A railway operator's network, in the site's order (`index.html`'s
    /// systems).
    public struct System: Hashable, Sendable, Identifiable {
        /// The site's key, such as `tra_sched` or `mrt`.
        public let id: String
        let english: String
        let chinese: String
        /// The colour all its lines are drawn in, where they have no line
        /// colours of their own: its operator's. `nil` where each line has
        /// its own (``lineColors``).
        public let operatorColor: RGB?
        /// Each line's official colour, by the site's line key (`lineKey`).
        let lineColors: [String: RGB]

        init(id: String, english: String, chinese: String, operatorColor: RGB? = nil, lineColors: [String: RGB] = [:]) {
            self.id = id
            self.english = english
            self.chinese = chinese
            self.operatorColor = operatorColor
            self.lineColors = lineColors
        }

        /// The site's label, and its English translation
        /// (`i18n/translations.js`).
        public func name(in language: DisplayLanguage) -> String {
            switch id {
            case "hanshin": language.text("Hanshin Electric Railway", "阪神電鐵")
            case "kintetsu": language.text("Kintetsu Railway", "近畿日本鐵道")
            case "keihan": language.text("Keihan Electric Railway", "京阪電鐵")
            case "nankai": language.text("Nankai Electric Railway", "南海電鐵")
            default: language.text(english, chinese)
            }
        }

        /// The official colour of its line with the key `lineKey`, or `nil`
        /// where there is none.
        public func color(ofLine lineKey: String) -> RGB? {
            operatorColor ?? lineColors[lineKey]
        }

        // Every colour is an official one, checked on 2026-10-05; none is
        // made up (the author's request). Where an operator's own sources
        // differ by a unit or two, the value the site already had is kept.
        public static let all: [System] = [
            // The operators' colours, for the systems with no line colours:
            // Taiwan Railway's blue as the author gave it (the logo at
            // www.railway.gov.tw is about #00529D), Taiwan High Speed Rail's
            // orange (www.thsrc.com.tw's logo.svg) and the Alishan Forest
            // Railway's red (afrch.forest.gov.tw's logo_ch.svg and favicon,
            // near PANTONE 200 C).
            System(id: "tra_sched", english: "TRA", chinese: "台鐵", operatorColor: RGB(0x005792)),
            System(id: "thsr_sched", english: "High Speed Rail", chinese: "高鐵", operatorColor: RGB(0xDB5009)),
            System(id: "afr_sched", english: "Alishan Forest Railway", chinese: "阿里山林鐵", operatorColor: RGB(0xC41229)),
            // Taipei Metro's own stylesheets: the lines' classes in
            // web.metro.taipei's route widget, and for the two branches the
            // route planner's (`webrouteplan.css` `.BX`, `.QX`) with their
            // station labels.
            System(id: "mrt", english: "Taipei Metro", chinese: "台北捷運", lineColors: [
                "mrt|BR": RGB(0xC48C31), "mrt|R": RGB(0xE3002C), "mrt|R_XBT": RGB(0xF3A5A8),
                "mrt|G": RGB(0x008659), "mrt|G_XBT": RGB(0xDAE11B),
                "mrt|O_XINZHUANG": RGB(0xF8B61C), "mrt|O_LUZHOU": RGB(0xF8B61C),
                "mrt|BL": RGB(0x0070BD), "mrt|Y": RGB(0xFFDB00),
            ]),
            // TDX's `Rail/Metro/Line` `LineColor`, where the operator's own
            // site declares no line colour. The Danhai Light Rail's two
            // services share the one line's.
            System(id: "tymc", english: "Taoyuan Airport MRT", chinese: "桃園機捷", lineColors: ["tymc|A": RGB(0x8246AF)]),
            System(id: "ntdlrt", english: "Danhai Light Rail", chinese: "淡海輕軌", lineColors: ["ntdlrt|V": RGB(0xFF2A00), "ntdlrt|VB": RGB(0xFF2A00)]),
            System(id: "ntalrt", english: "Ankeng Light Rail", chinese: "安坑輕軌", lineColors: ["ntalrt|K": RGB(0x9E925E)]),
            System(id: "sanying", english: "Sanying Line", chinese: "三鶯線", lineColors: ["sanying|LB": RGB(0x47C1E1)]),
            // Kaohsiung Metro's own stylesheets (www.krtc.com.tw `.lineRed`,
            // `.lineOrange`, `.lineLRT`); TDX has no colours for it.
            System(id: "krtc", english: "Kaohsiung Metro", chinese: "高雄捷運", lineColors: [
                "krtc|KR": RGB(0xE30964), "krtc|KO": RGB(0xFF9500), "krtc|C": RGB(0x8FC31F),
            ]),
            // TDX.
            System(id: "tmrt", english: "Taichung Metro", chinese: "台中捷運", lineColors: ["tmrt|TG": RGB(0x84BD00)]),
        ]
    }

    /// How strongly the real railways show (the site's track display,
    /// `trackStyle`): in their colours, faint, or very faint. A view
    /// preference, kept with the app's settings rather than the game.
    public enum TrackStyle: String, CaseIterable, Identifiable, Sendable {
        /// The lines' own colours (the site's default), muted on a dark map.
        case auto
        case faint
        /// Hidden as the site hides them: all but invisible, not gone.
        case hidden

        public var id: Self { self }

        public func name(in language: DisplayLanguage) -> String {
            switch self {
            case .auto: language.text("Auto", "自動")
            case .faint: language.text("Faint", "淡化")
            case .hidden: language.text("Hide", "隱藏")
            }
        }
    }

    /// The map the railways are drawn on: each has its own colours
    /// (`track_style_layers.json`'s themes).
    public enum MapTheme: Hashable, Sendable {
        case light
        case dark
        /// Satellite imagery, with or without labels.
        case satellite

        /// The casing round each line and the middle of each station.
        public var casing: RGB {
            switch self {
            case .light: RGB(red: 0xF2, green: 0xED, blue: 0xE2)
            case .dark: RGB(red: 0x10, green: 0x14, blue: 0x1C)
            case .satellite: RGB(red: 0x24, green: 0x38, blue: 0x2C)
            }
        }
    }

    /// The colours one line and its stations are drawn in, one for each
    /// track display and map theme.
    ///
    /// The line's official colour (``System/color(ofLine:)``), not the
    /// site's (2026-10-05, the author's requests). The dark, faint and hidden
    /// looks are mixed from it toward the map theme's casing as the site
    /// mixes its own (`index.html` `railMix`, with `RAIL_DIM`,
    /// `FAINT_LIGHT`, `FAINT_GLOW`, `GHOST_LIGHT` and `GHOST_GLOW`).
    public struct Palette: Hashable, Sendable {
        /// The line's own colour: how it looks in the auto display on a
        /// light map and on imagery.
        public let color: RGB

        public init(color: RGB) {
            self.color = color
        }

        /// The colour for `style` on `theme` (the site's `trackLineColor`
        /// and `railDimColor`, as its files have them mixed in advance).
        public func color(_ style: TrackStyle, on theme: MapTheme) -> RGB {
            let keep: Double? = switch (style, theme) {
            case (.auto, .light), (.auto, .satellite): nil
            case (.auto, .dark): 0.40
            case (.faint, .light): 0.35
            case (.faint, .dark), (.faint, .satellite): 0.22
            case (.hidden, .light): 0.18
            case (.hidden, .dark), (.hidden, .satellite): 0.12
            }
            guard let keep else { return color }
            return Self.mix(color, into: theme.casing, keeping: keep)
        }

        /// The site's `railMix`: each channel `round(c · keep + base · (1 −
        /// keep))`.
        public static func mix(_ color: RGB, into base: RGB, keeping keep: Double) -> RGB {
            func channel(_ c: UInt8, _ b: UInt8) -> UInt8 {
                UInt8((Double(c) * keep + Double(b) * (1 - keep)).rounded())
            }
            return RGB(red: channel(color.red, base.red), green: channel(color.green, base.green), blue: channel(color.blue, base.blue))
        }
    }

    /// The widths the site draws with (`track_style_layers.json`), in
    /// points.
    public enum Widths {
        /// The casing under each line.
        public static let casing = 5.6
        public static let line = 3.0
        /// A station is a circle in the casing's colour with a ring in its
        /// line's.
        public static let stationRadius = 2.4
        public static let stationRing = 1.5
        public static let stationRingOpacity = 0.9
        /// Stations show from this zoom level on (MapLibre's, 512-point
        /// tiles: the whole Earth is 512 · 2^z points wide).
        public static let stationsMinimumZoom = 11.0
    }

    /// One piece of a line, as the site's file has it: a line can be in
    /// several pieces.
    public struct Line: Identifiable, Sendable {
        /// Where it is in the site's file.
        public let id: Int
        public let system: System
        /// The site's name, in Chinese.
        public let name: String
        /// Lines with a larger key are drawn over those with a smaller one
        /// where they cross on different levels (the site's `sortKey`).
        public let sortKey: Int
        public let palette: Palette
        public let points: [Coordinate]
        /// The system and the line it is a piece of (`mrt|BL`), as its
        /// stations name it (``stops``).
        public let lineKey: String
        let box: Box
    }

    /// A station as the site draws it: a station on several lines is drawn
    /// once for each, in each line's colour.
    public struct StationMark: Sendable {
        public let system: System
        public let coordinate: Coordinate
        public let palette: Palette
    }

    /// A station a real-world game can start at: the first of each name in
    /// each system, in the site's order.
    public struct Station: Identifiable, Hashable, Sendable {
        public let system: System
        public let chinese: String
        public let english: String?
        /// Its Japanese name, for a station in Japan (`station_names.json`'s
        /// `ja`, from MLIT's railway data; decision 1034), or `nil`.
        public let japanese: String?
        public let coordinate: Coordinate
        public let palette: Palette

        init(system: System, chinese: String, english: String?, japanese: String? = nil, coordinate: Coordinate, palette: Palette) {
            self.system = system
            self.chinese = chinese
            self.english = english
            self.japanese = japanese
            self.coordinate = coordinate
            self.palette = palette
        }

        /// The system and the name: unique.
        public var id: String { "\(system.id)|\(chinese)" }

        /// Its English name from the site's `i18n/stations.json`; the
        /// Chinese one where the site has none. Two names the data tells
        /// apart by a suffix (中壢 "Zhongli_Taoyuan", 中里 "Zhongli_Yilan")
        /// show it in brackets: "Zhongli (Yilan)". In Japanese, a station
        /// in Japan has its Japanese name (decision 1034); any other its
        /// English one, as in English.
        public func name(in language: DisplayLanguage) -> String {
            if language == .japanese, let japanese { return japanese }
            return language.base == .english ? english.map(Self.shown) ?? chinese : chinese
        }

        static func shown(_ english: String) -> String {
            guard let cut = english.firstIndex(of: "_") else { return english }
            return "\(english[..<cut]) (\(english[english.index(after: cut)...].replacingOccurrences(of: "_", with: " ")))"
        }

        /// Where a game's map starting at it lies.
        public var anchor: GeoAnchor? {
            GeoAnchor(latitudeDegrees: coordinate.latitude, longitudeDegrees: coordinate.longitude)
        }

        /// Whether `query`, already ``RealRailways/normalized(_:)``, is in
        /// its name, and at the start of it.
        func match(_ query: String) -> (found: Bool, atStart: Bool, exact: Bool) {
            var found = false, atStart = false
            for name in [chinese, english].compactMap({ $0 }).map(RealRailways.normalized) {
                if name == query { return (true, true, true) }
                atStart = atStart || name.hasPrefix(query)
                found = found || name.contains(query)
            }
            return (found, atStart, false)
        }
    }

    /// Why the files cannot be read.
    public enum LoadError: Error, Hashable {
        case invalidCoordinate
        case unknownSystem(String)
        /// A line with no official colour: none is made up for it.
        case noOfficialColor(lineKey: String)
    }

    public let lines: [Line]
    /// Every station the site draws.
    public let stationMarks: [StationMark]
    /// Every station once in each system, in the site's order.
    public let stations: [Station]
    /// Each line's stations in the site's order, end to end, by line key
    /// (``Line/lineKey``): each a station's Chinese name and where the site
    /// draws it on that line.
    public let stops: [String: [(chinese: String, coordinate: Coordinate)]]
    /// Real station operational metadata (classes, IDs, addresses, platforms, TRTC codes, track sections).
    public let stationData: RealStationData?
    /// STATION-ALIGN-APPLY (decision 1022): where OpenStreetMap has the
    /// platforms of each station on sale (`real_platforms.json`), every
    /// map's; `nil` where the file is not there, the platforms laid round
    /// the stations' points as before.
    public var platformEnds: RealPlatformEnds?
    /// Real system and line operational parameters (headways, dwell times, station sequences, timetables).
    public let operations: RealRailwayOperations?
    /// The transfers between the railways (`station_transfers.json`).
    public let transfers: RealStationTransfers?
    /// The Pingxi Line's real trains for the real-world demo
    /// (`tra_pingxi_runs.json`, decision 133).
    public let pingxiRuns: RealLineRuns?
    /// The real trains of the branch lines a player can buy
    /// (`tra_branch_runs.json`, decision 315), by their `tra.json` id
    /// (`PINGXI`); empty without the file.
    public let branchRuns: [String: RealLineRuns]
    /// Decision 400 (10j-2): the real trips of the light rails a player
    /// can buy (`metro_runs.json`), by the purchase's name (`ntdlrt:VB`,
    /// ``RealLineRuns/metroLines(data:)``); empty without the file.
    public internal(set) var metroRuns: [String: RealLineRuns]
    /// Where the real TRA lines are on bridges and in tunnels
    /// (`rail_structures.json`, decision 279).
    public let structures: RealRailStructures?
    /// Every running track of the real railways, at its height
    /// (`rail_tracks.json`, decision 402).
    public let tracks: RealRailTracks?
    /// How many people use each real station a day (decision 298); `nil`
    /// without any of its files.
    public let ridership: RealRidership?
    /// The files of the optional data above that could not be read, and
    /// why; empty when all could. Listed for debugging (the data sources
    /// screen), never dropped silently.
    public let loadIssues: [RealDataLoadIssue]
    /// ``stations`` by ``stationKey(_:)`` of their Chinese, English (the
    /// data's and the one shown) and Japanese names: indices in the site's
    /// order.
    private let stationIndicesByKey: [String: [Int]]
    /// Decision 1399: ``stations`` by ``Station/id``, each id once.
    private let stationIndexByID: [String: Int]

    /// The railways in the site's `track_lines.geojson`,
    /// `track_stations.geojson` and `i18n/stations.json`.
    public init(
        lines linesFile: Data,
        stations stationsFile: Data,
        names namesFile: Data,
        stationData: RealStationData? = nil,
        operations: RealRailwayOperations? = nil,
        transfers: RealStationTransfers? = nil,
        pingxiRuns: RealLineRuns? = nil,
        branchRuns: [String: RealLineRuns] = [:],
        metroRuns: [String: RealLineRuns] = [:],
        structures: RealRailStructures? = nil,
        tracks: RealRailTracks? = nil,
        ridership: RealRidership? = nil,
        loadIssues: [RealDataLoadIssue] = [],
        overseas: [OverseasFiles] = []
    ) throws {
        let decoder = JSONDecoder()
        var lineFeatures = try decoder.decode(FeatureCollection<LineProperties, LineGeometry>.self, from: linesFile).features
        var stationFeatures = try decoder.decode(FeatureCollection<StationProperties, PointGeometry>.self, from: stationsFile).features
        var names = try decoder.decode(NameFile.self, from: namesFile).systems
        // Decision 697: an open overseas city's lines and stations after
        // Taiwan's, which keep their places in the lists.
        for city in overseas {
            lineFeatures += try decoder.decode(FeatureCollection<LineProperties, LineGeometry>.self, from: city.lines).features
            stationFeatures += try decoder.decode(FeatureCollection<StationProperties, PointGeometry>.self, from: city.stations).features
            // Decision 1262: a system two maps hold a section of each (the
            // Sanyo Shinkansen) keeps both maps' names, the first's where
            // both name a station.
            names.merge(try decoder.decode(NameFile.self, from: city.names).systems) { first, second in
                first.merging(second) { own, _ in own }
            }
        }

        lines = try lineFeatures.enumerated().map { index, feature in
            let points = try feature.geometry.coordinates.map(Self.coordinate)
            guard points.count >= 2 else { throw LoadError.invalidCoordinate }
            let system = try Self.system(feature.properties.sys)
            return Line(
                id: index,
                system: system,
                name: feature.properties.name,
                sortKey: feature.properties.sortKey,
                palette: try Self.palette(feature.properties.lineKey, in: system),
                points: points,
                lineKey: feature.properties.lineKey,
                box: Box(points)
            )
        }
        stationMarks = try stationFeatures.map { feature in
            let system = try Self.system(feature.properties.sys)
            return StationMark(
                system: system,
                coordinate: try Self.coordinate(feature.geometry.coordinates),
                palette: try Self.palette(feature.properties.lineKey, in: system)
            )
        }
        var stops: [String: [(chinese: String, coordinate: Coordinate)]] = [:]
        for (feature, mark) in zip(stationFeatures, stationMarks) {
            stops[feature.properties.lineKey, default: []].append((feature.properties.name, mark.coordinate))
        }
        self.stops = stops
        var seen: Set<String> = []
        var stations: [Station] = []
        for (feature, mark) in zip(stationFeatures, stationMarks) {
            let name = feature.properties.name
            guard seen.insert("\(mark.system.id)|\(name)").inserted else { continue }
            stations.append(Station(
                system: mark.system,
                chinese: name,
                english: names[mark.system.id]?[name]?.en,
                japanese: names[mark.system.id]?[name]?.ja,
                coordinate: mark.coordinate,
                palette: mark.palette
            ))
        }
        self.stations = stations
        self.stationData = stationData
        self.operations = operations
        self.transfers = transfers
        self.pingxiRuns = pingxiRuns
        self.branchRuns = branchRuns
        self.metroRuns = metroRuns
        self.structures = structures
        self.tracks = tracks
        self.ridership = ridership
        self.loadIssues = loadIssues + (operations?.loadIssues ?? [])
        var byKey: [String: [Int]] = [:]
        for (index, station) in stations.enumerated() {
            for key in Set([station.chinese, station.english, station.english.map(Station.shown), station.japanese].compactMap { $0 }.map(Self.stationKey)).sorted() where !key.isEmpty {
                byKey[key, default: []].append(index)
            }
        }
        stationIndicesByKey = byKey
        stationIndexByID = Dictionary(stations.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// Decision 1399: the station whose ``Station/id`` is `id`, as
    /// `stations.first { $0.id == id }` finds it, without the search.
    func station(id: String) -> Station? {
        stationIndexByID[id].map { stations[$0] }
    }

    /// The lines that come within `metres` of `anchor`.
    public func lines(near anchor: GeoAnchor, within metres: Double) -> [Line] {
        let around = Box(around: anchor, metres: metres)
        return lines.filter { $0.box.overlaps(around) }
    }

    /// The stations the site draws within `metres` of `anchor`.
    public func stationMarks(near anchor: GeoAnchor, within metres: Double) -> [StationMark] {
        let around = Box(around: anchor, metres: metres)
        return stationMarks.filter { around.contains($0.coordinate) }
    }

    /// The stations whose name, in Chinese or English, has `query` in it:
    /// those named it first (2026-11-27), then those it starts, then the
    /// rest, each in the site's order. Nothing for an empty query.
    public func stations(matching query: String) -> [Station] {
        let query = Self.normalized(query)
        guard !query.isEmpty else { return [] }
        var named: [Station] = [], first: [Station] = [], then: [Station] = []
        for station in stations {
            let match = station.match(query)
            if match.exact {
                named.append(station)
            } else if match.atStart {
                first.append(station)
            } else if match.found {
                then.append(station)
            }
        }
        return named + first + then
    }

    /// What makes two names one station's, in any language and any
    /// system's spelling: the site's transfer name
    /// (``RealStationTransfers/transferStationName(_:)``: 臺北車站, 台北
    /// and 台北火車站 are all 台北) compared as the site compares names
    /// (``normalized(_:)``: "Taipei Main Station" as "taipeimainstation").
    public static func stationKey(_ name: String) -> String {
        normalized(RealStationTransfers.transferStationName(name))
    }

    /// The real stations a station named `name` is, in any system: those
    /// whose Chinese or English name has the same ``stationKey(_:)``, and,
    /// where `coordinate` is known (a real-world map), that lie closer to
    /// it than the site's transfer distance
    /// (``RealStationTransfers/maximumDistanceMetres``, 450 m; the same
    /// name far away is another place). In the site's order.
    public func stations(named name: String, near coordinate: Coordinate?) -> [Station] {
        let key = Self.stationKey(name)
        guard !key.isEmpty, let indices = stationIndicesByKey[key] else { return [] }
        let found = indices.map { stations[$0] }
        guard let coordinate else { return found }
        let reach = transfers?.maximumDistanceMetres ?? 450
        return found.filter { RealStationTransfers.distanceMetres(coordinate, $0.coordinate) < reach }
    }

    /// A name as the site compares names (`rail-discovery.js` `norm`): 臺
    /// read as 台, without spaces, in lower case.
    public static func normalized(_ name: String) -> String {
        String(name.replacingOccurrences(of: "臺", with: "台").filter { !$0.isWhitespace }).lowercased()
    }

    private static func system(_ id: String) throws -> System {
        // Taiwan's, or an overseas city's (decision 697), whose features
        // only an open city's files hold.
        guard let system = System.all.first(where: { $0.id == id }) ?? System.everyOverseas.first(where: { $0.id == id }) else {
            throw LoadError.unknownSystem(id)
        }
        return system
    }

    private static func palette(_ lineKey: String, in system: System) throws -> Palette {
        guard let color = system.color(ofLine: lineKey) else { throw LoadError.noOfficialColor(lineKey: lineKey) }
        return Palette(color: color)
    }

    /// GeoJSON's `[longitude, latitude]`.
    private static func coordinate(_ pair: [Double]) throws -> Coordinate {
        guard pair.count == 2, abs(pair[1]) <= 90, abs(pair[0]) <= 180 else { throw LoadError.invalidCoordinate }
        return Coordinate(latitude: pair[1], longitude: pair[0])
    }
}

extension RealRailways {
    /// A latitude and longitude box.
    struct Box: Sendable {
        let south: Double
        let north: Double
        let west: Double
        let east: Double

        init(_ points: [Coordinate]) {
            south = points.map(\.latitude).min() ?? 0
            north = points.map(\.latitude).max() ?? 0
            west = points.map(\.longitude).min() ?? 0
            east = points.map(\.longitude).max() ?? 0
        }

        /// The box reaching `metres` each way from `anchor`: a degree of
        /// latitude is 111,320 m, a degree of longitude that times the
        /// cosine of the latitude. Not across 180°: Taiwan is far from it.
        init(around anchor: GeoAnchor, metres: Double) {
            let metresPerDegree = 111_320.0
            let latitude = anchor.latitudeDegrees, longitude = anchor.longitudeDegrees
            let across = metres / metresPerDegree
            let along = metres / (metresPerDegree * max(cos(latitude * .pi / 180), 0.01))
            south = latitude - across
            north = latitude + across
            west = longitude - along
            east = longitude + along
        }

        func overlaps(_ other: Box) -> Bool {
            south <= other.north && other.south <= north && west <= other.east && other.west <= east
        }

        func contains(_ point: Coordinate) -> Bool {
            (south ... north).contains(point.latitude) && (west ... east).contains(point.longitude)
        }
    }

    // MARK: - The site's files

    private struct FeatureCollection<Properties: Decodable, Geometry: Decodable>: Decodable {
        struct Feature: Decodable {
            let properties: Properties
            let geometry: Geometry
        }

        let features: [Feature]
    }

    private struct LineGeometry: Decodable {
        let coordinates: [[Double]]
    }

    private struct PointGeometry: Decodable {
        let coordinates: [Double]
    }

    /// A line's piece: its system, name, drawing order and key (the system
    /// and the line, shared by its pieces and its stations).
    private struct LineProperties: Decodable {
        let sys: String
        let name: String
        let sortKey: Int
        let lineKey: String
    }

    /// A station on a line.
    private struct StationProperties: Decodable {
        let sys: String
        let name: String
        let lineKey: String
    }

    /// `i18n/stations.json`: each system's stations by their Chinese name.
    private struct NameFile: Decodable {
        struct Name: Decodable {
            let en: String?
            let ja: String?
        }

        let systems: [String: [String: Name]]
    }
}

extension RealRailways {
    /// The station nearest to `coordinate`, if one lies within `maximumDistanceMetres`.
    public func nearestStation(to coordinate: Coordinate, maximumDistanceMetres: Double? = nil) -> (station: Station, distanceMetres: Double)? {
        var best: (station: Station, distanceMetres: Double)?
        for s in stations {
            let dist = coordinate.distance(to: s.coordinate)
            if let maxDist = maximumDistanceMetres, dist > maxDist { continue }
            if best == nil || dist < best!.distanceMetres {
                best = (s, dist)
            }
        }
        return best
    }

    /// The stations near `coordinate`, sorted from nearest to furthest.
    public func nearbyStations(to coordinate: Coordinate, maximumDistanceMetres: Double? = nil) -> [(station: Station, distanceMetres: Double)] {
        var result: [(station: Station, distanceMetres: Double)] = []
        for s in stations {
            let dist = coordinate.distance(to: s.coordinate)
            if let maxDist = maximumDistanceMetres, dist > maxDist { continue }
            result.append((s, dist))
        }
        result.sort { $0.distanceMetres < $1.distanceMetres }
        return result
    }
}

extension RealRailways {
    /// Decision 1643: the app already carries every Monday call and pass
    /// in the weekly service. Expand it lazily into the same daily file,
    /// without shipping a second copy of all those calls and coordinates.
    private static func pingtungMonday(runs: Data, network: Data) throws -> Data {
        let tra = RealRailwayOperations(systems: ["tra": network])
        var stations: [String: RealOperationStation] = [:]
        for line in tra.lines(inSystem: "tra") where line.id == "縱貫線南段" || line.id == RealBranchLine.pingtungNetwork {
            for station in line.stations { stations[station.name] = station }
        }
        guard let service = try RealLineRuns.branchLines(data: runs)[RealBranchLine.pingtungNetwork] else {
            throw ResourceError.missing(RealBranchLine.pingtungNetwork)
        }
        let monday = service.runs.filter { !$0.positioning && $0.days.contains(1) }
        let trains = try monday.map { run -> [String: Any] in
            let stops = try run.calls.map { call -> [String: Any] in
                guard let station = stations[call.station] else { throw ResourceError.missing(call.station) }
                return ["name": call.station, "lat": station.latitude, "lon": station.longitude,
                        "arrSec": call.arrival, "depSec": call.departure, "stop": !run.passes.contains(call.station)]
            }
            return ["train": run.train, "carName": run.model ?? run.kind ?? "", "stops": stops]
        }
        return try JSONSerialization.data(withJSONObject: ["system": "臺鐵屏東線時刻表", "date": "20261019", "trains": trains])
    }

    /// The result of reading the bundled files: the railways (`nil` when
    /// the three map files cannot be read) and every file that could not
    /// be, and why.
    public struct Loaded: Sendable {
        public let railways: RealRailways?
        public let issues: [RealDataLoadIssue]
    }

    /// An overseas city's three map files (decision 697), in the formats of
    /// `track_lines.geojson`, `track_stations.geojson` and
    /// `station_names.json`.
    public struct OverseasFiles: Sendable {
        public let lines: Data
        public let stations: Data
        public let names: Data

        public init(lines: Data, stations: Data, names: Data) {
            self.lines = lines
            self.stations = stations
            self.names = names
        }
    }

    /// A bundled file could not be found.
    public enum ResourceError: Error, Hashable {
        case missing(String)
    }

    /// The systems the app bundles a `<key>.json` of, and a
    /// `<key>_times.json` of.
    public static let bundledSystems = ["tra", "thsr", "trtc", "krtc", "tymc", "afr", "tmrt", "ntdlrt", "ntalrt", "sanying"]
    public static let bundledTimetables = ["trtc", "krtc", "tymc", "ntdlrt", "ntalrt", "sanying", "tmrt"]

    /// Reads the app's copy of the `Railway/` site's files through `file`
    /// (a name and extension to its contents). The map files are read now;
    /// the timetables only when first asked for. Each optional file that
    /// cannot be read is left out and listed in ``Loaded/issues`` (and the
    /// railways' ``loadIssues``) rather than dropped silently.
    ///
    /// Decision 697: for each city of `overseas` its map pack is read too
    /// (`pack`: one folder with `track_lines.geojson`, `hkmtr.json`, … of
    /// its own, in the app's bundle today, a downloaded one later): its
    /// lines and stations after Taiwan's, its timetable, its runs and its
    /// bridges and tunnels. A city whose pack or three map files cannot
    /// be read is left out and listed, Taiwan's railways as they are.
    public static func load(
        overseas: Set<OverseasMap> = OverseasMaps.open,
        pack: (OverseasMap) -> MapPack? = MapPack.current,
        file: @escaping @Sendable (_ name: String, _ ext: String) throws -> Data
    ) -> Loaded {
        var issues: [RealDataLoadIssue] = []
        func read(_ name: String, _ ext: String) -> Data? {
            do {
                return try file(name, ext)
            } catch {
                issues.append(RealDataLoadIssue(file: "\(name).\(ext)", error: error))
                return nil
            }
        }
        func parse<Value>(_ name: String, _ make: () throws -> Value) -> Value? {
            do {
                return try make()
            } catch {
                issues.append(RealDataLoadIssue(file: name, error: error))
                return nil
            }
        }

        let lines = read("track_lines", "geojson")
        let stations = read("track_stations", "geojson")
        let names = read("station_names", "json")

        var stationData: RealStationData?
        if let classes = read("tra_station_class", "json"),
           let infos = read("tra_station_info", "json"),
           let codes = read("trtc_codes", "json"),
           let platforms = read("tra_platforms", "json"),
           let sections = read("tra_track_sections", "json") {
            // Optional: one that does not decode is listed and left out,
            // keeping the station data it would otherwise take with it.
            let overtake = read("tra_overtake_tracks", "json").flatMap { data in
                parse("tra_overtake_tracks.json") { _ = try TRAOvertakeTracks(data: data); return data }
            }
            stationData = parse("tra_*.json, trtc_codes.json") {
                try RealStationData(classes: classes, infos: infos, codes: codes, platforms: platforms, sections: sections, overtakeTracks: overtake)
            }
        }

        var systems: [String: Data] = [:]
        for key in bundledSystems {
            // The High Speed Rail's file is `thsr_track.json`.
            systems[key] = read(key == "thsr" ? "thsr_track" : key, "json")
        }
        var timetables: [String: @Sendable () throws -> Data] = [:]
        for key in bundledTimetables {
            timetables[key] = { try file("\(key)_times", "json") }
        }
        // Decision 697: the open overseas cities, in a fixed order, each
        // from its own map pack (one folder, the names Taiwan's files
        // have).
        let cities = OverseasMap.allCases.filter(overseas.contains)
        var overseasFiles: [OverseasFiles] = []
        var overseasRuns: [String: RealLineRuns] = [:]
        var overseasStructures: [RealRailStructures.Structure] = []
        for city in cities {
            let folder = city.packFolder
            guard let pack = pack(city) else {
                issues.append(RealDataLoadIssue(file: "MapPacks/\(folder)", error: ResourceError.missing("MapPacks/\(folder)")))
                continue
            }
            func packed(_ name: String, _ ext: String) -> Data? {
                do {
                    return try pack.file(name, ext)
                } catch {
                    issues.append(RealDataLoadIssue(file: "MapPacks/\(folder)/\(name).\(ext)", error: error))
                    return nil
                }
            }
            guard let lines = packed("track_lines", "geojson"),
                  let stations = packed("track_stations", "geojson"),
                  let names = packed("station_names", "json") else { continue }
            overseasFiles.append(OverseasFiles(lines: lines, stations: stations, names: names))
            // SHINKANSEN-SALE (decision 975): each of its systems' files.
            // Decision 1262: a system an earlier city's pack has a
            // section of too keeps both (``joinedLines(_:_:)``).
            for key in city.systems {
                let own: @Sendable () throws -> Data = { try pack.file("\(key)_times", "json") }
                guard let earlier = systems[key] else {
                    systems[key] = packed(key, "json")
                    timetables[key] = own
                    continue
                }
                if let data = packed(key, "json") {
                    systems[key] = parse("MapPacks/\(folder)/\(key).json") { try joinedLines(earlier, data) } ?? earlier
                }
                if let before = timetables[key] {
                    timetables[key] = { try RealRailways.joinedLines(try before(), try own()) }
                } else {
                    timetables[key] = own
                }
            }
            if let data = packed("metro_runs", "json"),
               let runs = parse("MapPacks/\(folder)/metro_runs.json", { try RealLineRuns.metroLines(data: data) }) {
                overseasRuns.merge(runs) { first, _ in first }
            }
            if let data = packed("rail_structures", "json"),
               let found = parse("MapPacks/\(folder)/rail_structures.json", { try RealRailStructures(data: data) }) {
                overseasStructures += found.structures
            }
        }
        let operations = RealRailwayOperations(
            systems: systems,
            timetables: timetables,
            schedules: [
                "thsr": { try file("thsr-schedule", "json") },
                // Decision 2463: the Alishan Forest Railway's.
                RealForestRailway.system: { try file("\(RealForestRailway.system)-schedule", "json") },
                // Decision 240: a weekday of the Yilan Line, Toucheng to
                // Su'aoxin, for the TRA demo.
                TRADemo.schedule: { try file("\(TRADemo.schedule)-schedule", "json") },
                // Decision 1360: a weekday of the North-Link Line, Su'aoxin
                // to Hualien, as the Yilan Line's.
                "tra-north-link": { try file("tra-north-link-schedule", "json") },
                // Decision 1363: a weekday of the Taitung Line, Taitung to
                // Hualien, as the North-Link Line's.
                "tra-taitung": { try file("tra-taitung-schedule", "json") },
                // Decision 1601: a weekday of the South-Link Line, Fangliao
                // to Taitung (decision 1367's file), as the Taitung Line's.
                "tra-south-link": { try file("tra-south-link-schedule", "json") },
                "tra-pingtung": {
                    do { return try file("tra-pingtung-schedule", "json") }
                    catch ResourceError.missing {
                        return try pingtungMonday(runs: file("tra_branch_runs", "json"), network: file("tra", "json"))
                    }
                },
            ],
            // Decision 532: Taiwan Railway's every train of a week, on the
            // real lines (the DR3100's of decision 511 among them).
            weekSchedules: [RealTrainTraffic.traSchedule: { try file("\(RealTrainTraffic.traSchedule)-schedule", "json") }]
        )
        let transfers = read("station_transfers", "json").flatMap { data in
            parse("station_transfers.json") { try RealStationTransfers(data: data) }
        }
        let pingxiRuns = read("tra_pingxi_runs", "json").flatMap { data in
            parse("tra_pingxi_runs.json") { try RealLineRuns(data: data) }
        }
        let branchRuns = read("tra_branch_runs", "json").flatMap { data in
            parse("tra_branch_runs.json") { try RealLineRuns.branchLines(data: data) }
        }
        let metroRuns = read("metro_runs", "json").flatMap { data in
            parse("metro_runs.json") { try RealLineRuns.metroLines(data: data) }
        }
        var structures = read("rail_structures", "json").flatMap { data in
            parse("rail_structures.json") { try RealRailStructures(data: data) }
        }
        if !overseasStructures.isEmpty {
            structures = RealRailStructures(structures: (structures?.structures ?? []) + overseasStructures)
        }
        var tracks = read("rail_tracks", "json").flatMap { data in
            parse("rail_tracks.json") { try RealRailTracks(data: data) }
        }
        // Decision 600: the trains' track assignment; one that cannot be
        // read leaves the tracks, the trains keeping to their side.
        if let laid = tracks, let data = read("rail_dispatch", "json") {
            tracks?.dispatch = parse("rail_dispatch.json") { try RealRailDispatch(data: data, tracks: laid) }
        }
        // Decision 298: each system's ridership on its own; one that cannot
        // be read leaves the others.
        func ridershipTable(_ name: String, byName: Bool) -> RealRidership.Table? {
            read(name, "json").flatMap { data in parse("\(name).json") { try RealRidership.Table(data: data, byName: byName) } }
        }
        let tra = ridershipTable("tra_ridership", byName: false)
        let thsr = ridershipTable("thsr_ridership", byName: true)
        let trtc = ridershipTable("trtc_ridership", byName: true)
        let krtc = ridershipTable("krtc_ridership", byName: true)
        let tmrt = ridershipTable("tmrt_ridership", byName: true)
        let tymc = ridershipTable("tymc_ridership", byName: true)
        let ntdlrt = ridershipTable("ntdlrt_ridership", byName: true)
        let ntalrt = ridershipTable("ntalrt_ridership", byName: true)
        let circular = ridershipTable("ntmc_circular_ridership", byName: true)
        let sanying = ridershipTable("sanying_ridership", byName: true)
        let tables = [tra, thsr, trtc, krtc, tmrt, tymc, ntdlrt, ntalrt, circular, sanying]
        let ridership = tables.allSatisfy { $0 == nil }
            ? nil : RealRidership(tra: tra, thsr: thsr, trtc: trtc, krtc: krtc, tmrt: tmrt, tymc: tymc, ntdlrt: ntdlrt, ntalrt: ntalrt, circular: circular, sanying: sanying)

        // STATION-ALIGN-APPLY (decision 1022): optional, read after the
        // others so one that cannot be read is listed with them.
        let platformEnds = read("real_platforms", "json").flatMap { data in
            parse("real_platforms.json") { try RealPlatformEnds(data: data) }
        }
        guard let lines, let stations, let names else { return Loaded(railways: nil, issues: issues + operations.loadIssues) }
        do {
            var railways = try RealRailways(
                lines: lines,
                stations: stations,
                names: names,
                stationData: stationData,
                operations: operations,
                transfers: transfers,
                pingxiRuns: pingxiRuns,
                branchRuns: branchRuns ?? [:],
                metroRuns: (metroRuns ?? [:]).merging(overseasRuns) { taiwan, _ in taiwan },
                structures: structures,
                tracks: tracks,
                ridership: ridership,
                loadIssues: issues,
                overseas: overseasFiles
            )
            railways.platformEnds = platformEnds
            return Loaded(railways: railways, issues: railways.loadIssues)
        } catch {
            issues.append(RealDataLoadIssue(file: "track_lines.geojson, track_stations.geojson, station_names.json", error: error))
            return Loaded(railways: nil, issues: issues + operations.loadIssues)
        }
    }
}
