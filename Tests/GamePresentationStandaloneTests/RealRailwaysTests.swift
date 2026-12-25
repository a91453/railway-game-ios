import Foundation
import GameCore
import GamePresentation
import XCTest

/// Taiwan's real railways under a real-world map: the `Railway/` site's
/// files as the app bundles them, read and drawn as the site draws them.
final class RealRailwaysTests: XCTestCase {
    /// The files the app bundles (`RailwayGameApp/Resources/RealRailways/`),
    /// read from the repository.
    private static func bundledFile(_ name: String) throws -> Data {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        return try Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/RealRailways/\(name)"))
    }

    private static func bundled() throws -> RealRailways {
        try RealRailways(
            lines: bundledFile("track_lines.geojson"),
            stations: bundledFile("track_stations.geojson"),
            names: bundledFile("station_names.json")
        )
    }

    private let taipei = RealWorldPlace.standard.anchor

    // MARK: - The site's files

    func testTheBundledFilesReadWhole() throws {
        let railways = try Self.bundled()
        XCTAssertEqual(railways.lines.count, 79, "every piece of every line")
        XCTAssertEqual(railways.stationMarks.count, 608, "every station on every line")
        XCTAssertEqual(railways.stations.count, 544, "once for each name in each system")
        XCTAssertEqual(railways.lines.map(\.id), Array(0 ..< 79), "in the file's order")
        XCTAssertEqual(Set(railways.stations.map(\.id)).count, 544)
        XCTAssertEqual(Set(railways.lines.map(\.system)), Set(RealRailways.System.all), "every system has a line")

        let counts = Dictionary(grouping: railways.stations, by: \.system.id).mapValues(\.count)
        XCTAssertEqual(counts, [
            "tra_sched": 242, "thsr_sched": 12, "afr_sched": 21, "mrt": 119, "tymc": 22,
            "ntdlrt": 14, "ntalrt": 9, "sanying": 12, "krtc": 75, "tmrt": 18,
        ])

        // Pingzhen, on the trunk line since the 2026-10-05 snapshot; since
        // decision 151 on the line as OSM has it, some 4 m from the site's
        // point (24.944038, 121.215443).
        let pingzhen = try XCTUnwrap(railways.stations.first { $0.id == "tra_sched|平鎮" })
        XCTAssertEqual(pingzhen.coordinate, RealRailways.Coordinate(latitude: 24.944015, longitude: 121.215479))

        // All of it in Taiwan.
        let points = railways.lines.flatMap(\.points) + railways.stationMarks.map(\.coordinate)
        for point in points {
            XCTAssertTrue((21.8 ... 25.4).contains(point.latitude), "\(point)")
            XCTAssertTrue((119.9 ... 122.1).contains(point.longitude), "\(point)")
        }
        XCTAssertTrue(railways.lines.allSatisfy { $0.points.count >= 2 && $0.sortKey >= 0 })
    }

    /// The lines follow OpenStreetMap's tracks (decision 151,
    /// `tools/real-railways/match_osm.py`): where the site's TDX shapes were
    /// off the track (the three stretches the game first redrew by hand,
    /// up to 78 m), the bundled lines now run within 3 m of OSM's; the
    /// one stretch kept as TDX draws it on purpose (`osm_exceptions.json`:
    /// the Alishan line at Duolin, where OSM has only the collapsed old
    /// line) is the site's own, end to end.
    func testTheLinesFollowOpenStreetMap() throws {
        let railways = try Self.bundled()
        /// How far `point` is from the nearest of a system's lines.
        func distance(_ point: RealRailways.Coordinate, toLinesOf system: String) -> Double {
            var best = Double.infinity
            for line in railways.lines where line.system.id == system {
                for (a, b) in zip(line.points, line.points.dropFirst()) {
                    let ax = 0.0, ay = 0.0
                    let bx = (b.longitude - a.longitude) * 111_320 * cos(a.latitude * .pi / 180), by = (b.latitude - a.latitude) * 110_574
                    let px = (point.longitude - a.longitude) * 111_320 * cos(a.latitude * .pi / 180), py = (point.latitude - a.latitude) * 110_574
                    let length2 = bx * bx + by * by
                    let t = length2 == 0 ? 0 : max(0, min(1, (px * bx + py * by) / length2))
                    let dx = px - (ax + t * bx), dy = py - (ay + t * by)
                    best = min(best, (dx * dx + dy * dy).squareRoot())
                }
            }
            return best
        }
        // Points of OSM's tracks (ways 462002035, 113715493, 229516472).
        let osm: [(String, RealRailways.Coordinate)] = [
            ("krtc", RealRailways.Coordinate(latitude: 22.570516, longitude: 120.338492)),
            ("krtc", RealRailways.Coordinate(latitude: 22.627032, longitude: 120.287872)),
            ("afr_sched", RealRailways.Coordinate(latitude: 23.513688, longitude: 120.821398)),
        ]
        for (system, point) in osm {
            XCTAssertLessThan(distance(point, toLinesOf: system), 3, "\(system) \(point)")
        }

        struct Exceptions: Decodable {
            struct Keep: Decodable {
                let id: String
                let lineKey: String
                let middle: [Double]
            }

            let keep: [Keep]
        }
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let exceptions = try JSONDecoder().decode(
            Exceptions.self,
            from: Data(contentsOf: root.appendingPathComponent("tools/real-railways/osm_exceptions.json"))
        ).keep
        XCTAssertEqual(exceptions.map(\.id), ["afr-main-duolin"])
        XCTAssertEqual(exceptions[0].lineKey, "afr_sched|AFR_MAIN")
        // A vertex of TDX's shape inside the stretch, some 90 m from OSM's
        // collapsed old line: on the bundled line.
        let kept = RealRailways.Coordinate(latitude: exceptions[0].middle[1], longitude: exceptions[0].middle[0])
        XCTAssertLessThan(distance(kept, toLinesOf: "afr_sched"), 1)
    }

    func testTheFirstLineAsTheSiteHasIt() throws {
        let line = try XCTUnwrap(Self.bundled().lines.first)
        XCTAssertEqual(line.system.id, "tra_sched")
        XCTAssertEqual(line.name, "縱貫線北段（基隆–竹南）")
        XCTAssertEqual(line.sortKey, 0)
        // Since decision 151 its shape is OSM's tracks, simplified to 1 m:
        // it starts some 5 m from the site's first point (25.13369,
        // 121.739691), in 245 points where the site had 485.
        XCTAssertEqual(line.points.first, RealRailways.Coordinate(latitude: 25.133717, longitude: 121.739645))
        XCTAssertEqual(line.points.count, 245)
    }

    /// The site's `railMix`, ported: mixing each line's own colour as the
    /// site does gives every colour its files have mixed in advance, for
    /// every line, look and map theme.
    func testColoursMixAsTheSiteMixesThem() throws {
        struct File: Decodable {
            struct Feature: Decodable {
                let properties: [String: AnyValue]
            }

            let features: [Feature]
        }
        enum AnyValue: Decodable {
            case text(String), number(Double)
            init(from decoder: any Decoder) throws {
                let container = try decoder.singleValueContainer()
                if let text = try? container.decode(String.self) { self = .text(text) } else { self = .number(try container.decode(Double.self)) }
            }

            var text: String? {
                if case .text(let text) = self { text } else { nil }
            }
        }
        let features = try JSONDecoder().decode(File.self, from: Self.bundledFile("track_lines.geojson")).features
        XCTAssertEqual(features.count, 79)
        let looks: [(String, RealRailways.TrackStyle, RealRailways.MapTheme)] = [
            ("colorDark", .auto, .dark),
            ("colorFaintLight", .faint, .light), ("colorFaintDark", .faint, .dark), ("colorFaintSat", .faint, .satellite),
            ("colorHiddenLight", .hidden, .light), ("colorHiddenDark", .hidden, .dark), ("colorHiddenSat", .hidden, .satellite),
        ]
        for feature in features {
            let own = try XCTUnwrap(RealRailways.RGB(hex: try XCTUnwrap(feature.properties["color"]?.text)))
            let palette = RealRailways.Palette(color: own)
            XCTAssertEqual(palette.color(.auto, on: .light), own)
            XCTAssertEqual(palette.color(.auto, on: .satellite), own, "the line's own colour on imagery")
            for (key, style, theme) in looks {
                let mixed = try XCTUnwrap(feature.properties[key]?.text)
                XCTAssertEqual(palette.color(style, on: theme), RealRailways.RGB(hex: mixed), "\(key) of \(own)")
            }
        }
        XCTAssertEqual(RealRailways.MapTheme.light.casing, RealRailways.RGB(hex: "#f2ede2"))
        XCTAssertEqual(RealRailways.MapTheme.dark.casing, RealRailways.RGB(hex: "#10141c"))
        XCTAssertEqual(RealRailways.MapTheme.satellite.casing, RealRailways.RGB(hex: "#24382c"))
    }

    /// Every line in its official colour, none made up and none the site's
    /// (2026-10-05, the author's requests): the TRA, High Speed Rail and
    /// Alishan Forest Railway lines in their operator's, every other line in
    /// its own as its operator or TDX has it. A line's pieces and stations
    /// share it.
    func testEachLineHasItsOfficialColour() throws {
        let railways = try Self.bundled()
        let operators = ["tra_sched": "#005792", "thsr_sched": "#DB5009", "afr_sched": "#C41229"]
        let lines = [
            "文湖線": "#C48C31", "淡水信義線": "#E3002C", "新北投支線": "#F3A5A8", "松山新店線": "#008659",
            "小碧潭支線": "#DAE11B", "中和新蘆線（迴龍）": "#F8B61C", "中和新蘆線（蘆洲）": "#F8B61C",
            "板南線": "#0070BD", "環狀線": "#FFDB00", "機場捷運": "#8246AF", "綠山線": "#FF2A00",
            "藍海線": "#FF2A00", "安坑輕軌": "#9E925E", "三鶯線": "#47C1E1", "紅線": "#E30964",
            "橘線": "#FF9500", "環狀輕軌": "#8FC31F", "綠線": "#84BD00",
        ]
        func palette(_ hex: String) throws -> RealRailways.Palette {
            RealRailways.Palette(color: try XCTUnwrap(RealRailways.RGB(hex: hex), hex))
        }
        for system in RealRailways.System.all {
            XCTAssertEqual(system.operatorColor, operators[system.id].flatMap(RealRailways.RGB.init(hex:)), system.id)
        }
        var drawn: Set<String> = []
        for line in railways.lines {
            if let hex = operators[line.system.id] {
                XCTAssertEqual(line.palette, try palette(hex), line.name)
            } else {
                XCTAssertEqual(line.palette, try palette(try XCTUnwrap(lines[line.name], line.name)), line.name)
                drawn.insert(line.name)
            }
        }
        XCTAssertEqual(drawn, Set(lines.keys), "every line listed is drawn")
        XCTAssertNotEqual(railways.lines.first?.palette.color, RealRailways.RGB(hex: "#2E6FB0"), "not the site's colour for the trunk line")

        // Stations are in their line's colour.
        let lineColors = Set(railways.lines.map(\.palette))
        for mark in railways.stationMarks {
            XCTAssertTrue(lineColors.contains(mark.palette))
        }
        XCTAssertEqual(try XCTUnwrap(railways.stations.first).palette, try palette("#005792"), "Keelung")
        XCTAssertEqual(try XCTUnwrap(railways.stations.first { $0.id == "mrt|頂埔" }).palette, try palette("#0070BD"))
        XCTAssertEqual(try XCTUnwrap(railways.stations.first { $0.id == "mrt|新北投" }).palette, try palette("#F3A5A8"))
        XCTAssertEqual(try XCTUnwrap(railways.stations.first { $0.id == "sanying|頂埔" }).palette, try palette("#47C1E1"))

        XCTAssertEqual(RealRailways.Palette.mix(.init(red: 200, green: 0, blue: 100), into: .init(red: 0, green: 100, blue: 0), keeping: 0.5), .init(red: 100, green: 50, blue: 50))
    }

    func testColoursAreSixHexDigits() {
        XCTAssertEqual(RealRailways.RGB(hex: "#2E6FB0"), RealRailways.RGB(red: 0x2E, green: 0x6F, blue: 0xB0))
        XCTAssertEqual(RealRailways.RGB(hex: "#ffffff"), RealRailways.RGB(red: 255, green: 255, blue: 255))
        for bad in ["", "#", "2E6FB0", "#2E6FB", "#2E6FB0F", "#GG0000", "#+1+1+1", "#-10000"] {
            XCTAssertNil(RealRailways.RGB(hex: bad), bad)
        }
    }

    func testAFileOutOfShapeIsRefused() throws {
        let names = try Self.bundledFile("station_names.json")
        let stations = try Self.bundledFile("track_stations.geojson")
        func lines(_ properties: String, _ coordinates: String) -> Data {
            Data(#"{"type":"FeatureCollection","features":[{"type":"Feature","properties":{\#(properties)},"geometry":{"type":"LineString","coordinates":\#(coordinates)}}]}"#.utf8)
        }
        let good = #""sys":"mrt","name":"板南線","sortKey":0,"lineKey":"mrt|BL""#
        XCTAssertEqual(try RealRailways(lines: lines(good, "[[121.5,25.0],[121.6,25.1]]"), stations: stations, names: names).lines.count, 1)

        XCTAssertThrowsError(try RealRailways(lines: lines(good, "[[121.5,25.0]]"), stations: stations, names: names)) {
            XCTAssertEqual($0 as? RealRailways.LoadError, .invalidCoordinate, "a line needs two points")
        }
        XCTAssertThrowsError(try RealRailways(lines: lines(good, "[[121.5,95.0],[121.6,25.1]]"), stations: stations, names: names)) {
            XCTAssertEqual($0 as? RealRailways.LoadError, .invalidCoordinate)
        }
        let unknown = #""sys":"bus","name":"A","sortKey":0,"lineKey":"bus|A""#
        XCTAssertThrowsError(try RealRailways(lines: lines(unknown, "[[121.5,25.0],[121.6,25.1]]"), stations: stations, names: names)) {
            XCTAssertEqual($0 as? RealRailways.LoadError, .unknownSystem("bus"))
        }
        let uncoloured = #""sys":"mrt","name":"A","sortKey":0,"lineKey":"mrt|A""#
        XCTAssertThrowsError(try RealRailways(lines: lines(uncoloured, "[[121.5,25.0],[121.6,25.1]]"), stations: stations, names: names)) {
            XCTAssertEqual($0 as? RealRailways.LoadError, .noOfficialColor(lineKey: "mrt|A"), "no colour is made up for a line")
        }
    }

    // MARK: - Stations

    func testStationsHaveTheSitesNames() throws {
        let railways = try Self.bundled()
        let taipeiMain = try XCTUnwrap(railways.stations.first { $0.id == "mrt|台北車站" })
        XCTAssertEqual(taipeiMain.name(in: .english), "Taipei Main Station")
        XCTAssertEqual(taipeiMain.name(in: .traditionalChinese), "台北車站")
        XCTAssertEqual(taipeiMain.system.name(in: .english), "Taipei Metro")
        XCTAssertEqual(taipeiMain.system.name(in: .traditionalChinese), "台北捷運")

        let first = try XCTUnwrap(railways.stations.first)
        XCTAssertEqual(first.id, "tra_sched|基隆")
        XCTAssertEqual(first.name(in: .english), "Keelung")

        // The site has no English name for this one: the Chinese one
        // (Decision 1707 supplied Zuoying (Jiucheng) and Decision 1771 supplied Xinma below).
        for id in ["tra_sched|平鎮"] {
            let station = try XCTUnwrap(railways.stations.first { $0.id == id }, id)
            XCTAssertEqual(station.name(in: .english), station.name(in: .traditionalChinese), id)
        }
        XCTAssertEqual(railways.stations.filter { $0.name(in: .english) == $0.name(in: .traditionalChinese) }.count, 1)
        // Decision 1360, Decision 1707 & Decision 1771: the TRA's own English names for
        // stations the site lacked.
        for (id, english) in [("tra_sched|枋野", "Fangye"), ("tra_sched|新城 (太魯閣)", "Xincheng (Taroko)"), ("tra_sched|左營(舊城)", "Zuoying (Jiucheng)"), ("tra_sched|新馬", "Xinma")] {
            let station = try XCTUnwrap(railways.stations.first { $0.id == id }, id)
            XCTAssertEqual(station.name(in: .english), english, id)
        }
    }

    /// The TRA's Taipei, an anchor at its point: since decision 151 on the
    /// line under the station as OSM has it, some 12 m north of the place
    /// the picker has (OSM's station node, which the site's point was).
    func testAStationsAnchorIsWhereItIs() throws {
        let station = try XCTUnwrap(Self.bundled().stations.first { $0.id == "tra_sched|臺北" })
        XCTAssertEqual(station.coordinate, RealRailways.Coordinate(latitude: 25.048042, longitude: 121.517027))
        XCTAssertEqual(station.anchor, GeoAnchor(latitude: 250_480_420, longitude: 1_215_170_270))
        let anchor = try XCTUnwrap(station.anchor)
        XCTAssertEqual(abs(anchor.latitude - taipei.latitude), 1_112)
        XCTAssertEqual(abs(anchor.longitude - taipei.longitude), 224)
    }

    /// As the site matches names: 臺 and 台 alike, spaces and case ignored,
    /// in Chinese or English; names it starts first.
    func testStationsMatchAsTheSiteMatchesNames() throws {
        let railways = try Self.bundled()
        XCTAssertEqual(RealRailways.normalized(" 臺北 Main "), "台北main")

        let taipei = railways.stations(matching: "台北").map(\.id)
        XCTAssertEqual(Array(taipei.prefix(4)), ["tra_sched|臺北", "thsr_sched|台北", "mrt|台北101/世貿", "mrt|台北車站"])
        XCTAssertEqual(railways.stations(matching: "臺北").map(\.id), taipei, "臺 is 台")
        XCTAssertEqual(
            Array(taipei.prefix(10)),
            ["tra_sched|臺北", "thsr_sched|台北", "mrt|台北101/世貿", "mrt|台北車站", "mrt|台北小巨蛋", "mrt|台北橋",
             "tymc|台北車站", "ntdlrt|台北海洋大學", "ntalrt|台北小城", "sanying|臺北大學"],
            "the names it starts, in the site's order"
        )
        XCTAssertEqual(taipei.count, 10)
        XCTAssertEqual(railways.stations(matching: "北投").map(\.id), ["mrt|北投", "mrt|新北投"], "then the names it is in")
        XCTAssertEqual(railways.stations(matching: "beitou").map(\.id), ["mrt|北投", "mrt|新北投"])

        XCTAssertEqual(railways.stations(matching: "BANQIAO").map(\.id), ["tra_sched|板橋", "thsr_sched|板橋", "mrt|板橋"])
        XCTAssertEqual(railways.stations(matching: "Taipei Main Station").map(\.id), ["mrt|台北車站", "tymc|台北車站"])
        XCTAssertEqual(railways.stations(matching: "   "), [])
        XCTAssertEqual(railways.stations(matching: "Atlantis"), [])
    }

    // MARK: - Near a map

    /// The lines and stations within a new game's map round Taipei Main
    /// Station: Taipei's metro, the TRA and the High Speed Rail, not
    /// Kaohsiung's metro.
    func testOnlyTheRailwaysNearAMap() throws {
        let railways = try Self.bundled()
        let reach = RealWorldFrame.halfExtent(of: GameWorld.newGameBounds).east
        let lines = railways.lines(near: taipei, within: reach)
        XCTAssertEqual(lines.count, 40)
        XCTAssertEqual(
            Set(lines.map(\.name)),
            ["中和新蘆線（蘆洲）", "中和新蘆線（迴龍）", "安坑輕軌", "小碧潭支線", "文湖線", "松山新店線", "板南線",
             "機場捷運", "淡水信義線", "環狀線", "縱貫線北段（基隆–竹南）", "高鐵"]
        )
        XCTAssertEqual(railways.stationMarks(near: taipei, within: reach).count, 138)
        XCTAssertTrue(railways.stationMarks(near: taipei, within: reach).contains { $0.system.id == "thsr_sched" })

        let newYork = GeoAnchor(latitude: 407_128_000, longitude: -740_060_000)!
        XCTAssertTrue(railways.lines(near: newYork, within: reach).isEmpty, "nothing away from Taiwan")
        XCTAssertTrue(railways.stationMarks(near: newYork, within: reach).isEmpty)
    }

    // MARK: - Settings and credits

    func testTrackStylesAreTheSites() {
        XCTAssertEqual(RealRailways.TrackStyle.allCases.map(\.rawValue), ["auto", "faint", "hidden"], "kept in the settings")
        XCTAssertEqual(RealRailways.TrackStyle.allCases.map { $0.name(in: .english) }, ["Auto", "Faint", "Hide"])
        XCTAssertEqual(RealRailways.TrackStyle.allCases.map { $0.name(in: .traditionalChinese) }, ["自動", "淡化", "隱藏"])
        XCTAssertEqual(RealRailways.System.all.map { $0.name(in: .traditionalChinese) }, [
            "台鐵", "高鐵", "阿里山林鐵", "台北捷運", "桃園機捷", "淡海輕軌", "安坑輕軌", "三鶯線", "高雄捷運", "台中捷運",
        ])
        XCTAssertEqual(RealRailways.Widths.casing, 5.6)
        XCTAssertEqual(RealRailways.Widths.line, 3)
        XCTAssertEqual(RealRailways.Widths.stationsMinimumZoom, 11)
    }

    /// Every source names its licence, in both languages, and links work as
    /// URLs. The words are checked in the two languages written at the
    /// calls; Japanese is the translators' (decision 1034) and has the same
    /// sources and links.
    func testEverySourceIsCredited() throws {
        let japanese = DataSourceCredits.sections(in: .japanese).flatMap(\.credits)
        let english = DataSourceCredits.sections(in: .english).flatMap(\.credits)
        XCTAssertEqual(japanese.map(\.id), english.map(\.id))
        XCTAssertEqual(japanese.map { $0.links.map(\.url) }, english.map { $0.links.map(\.url) })
        XCTAssertTrue(japanese.allSatisfy { !$0.title.isEmpty && ($0.id == "slopNewYork" ? $0.detail.isEmpty : !$0.detail.isEmpty) && !$0.notice.isEmpty })
        for language in [DisplayLanguage.english, .traditionalChinese] {
            let sections = DataSourceCredits.sections(in: language)
            XCTAssertEqual(sections.map(\.id), ["independent", "railways", "railwayData", "population", "map", "map3D", "cityView", "sounds", "hongKongRailways", "rovaniemiRailways", "fukuokaRailways", "kansaiRailways"])
            let credits = sections.flatMap(\.credits)
            XCTAssertEqual(credits.map(\.id), [
                "independent",
                "realRailways", "tra", "thsr", "afr", "taipeiMetro", "newTaipeiMetro", "taoyuanMetro", "taichungMetro", "kaohsiungMetro", "operators",
                "tdx", "realBuses", "realCoaches", "traOpenData", "nlsc", "openStreetMap",
                "taiwanCensus", "landPrice", "ridership", "travelSurvey", "sightVisitors", "airports", "taiwanWeather", "overtureBuildings",
                "appleMaps", "taiwanBaseMap", "openFreeMap", "mapLibre", "moiTerrain", "copernicusDEM", "taiwanStreetLevels", "esaWorldCover", "wikidata", "worldUrbanizationProspects",
                "map3DGround", "temples", "taipeiTempleModels", "buildingStoreys", "noBuildLand", "freewayBridges", "meshy", "kenney", "taipeiGarbageTrucks", "slopNewYork",
                // Decision 882: the platforms' name boards' letters.
                "platformNameBoards",
                "proceduralTokyo", "polyHaven", "music", "runningSound", "dieselSound", "motorSound", "weatherSound",
                // Decision 712: Hong Kong's, open since its third pull request
                // (decision 1463: its footbridges and slopes).
                "hongKongMTR", "hongKongMap", "hongKongTerrain", "hongKongStreetLevels", "hongKongLandUse", "hongKongFootbridges", "hongKongSlopes", "hongKongBuildings", "hongKongPeople", "hongKongWeather", "hongKongAirport", "hongKongPlaceNames",
                // Decision 818: Rovaniemi's, open for the winter event.
                "rovaniemiVR", "rovaniemiMap", "rovaniemiBuildings", "rovaniemiTerrain", "rovaniemiStreetLevels", "rovaniemiPopulation", "rovaniemiWeather", "rovaniemiPlaceNames",
                // Decision 854 (FUKUOKA-OPEN): Fukuoka's.
                "fukuokaSubway", "kyushuShinkansen", "nishiKyushuShinkansen", "relayKamome", "hohiLine", "nippoLine", "sanyoShinkansen", "kumamotoTram", "nagasakiTram", "kagoshimaTram", "kitakyushuMonorail", "fukuokaMap", "fukuokaBuildings", "fukuokaTerrain", "fukuokaStreetLevels", "fukuokaPopulation", "fukuokaWeather", "fukuokaAirport", "kyushuAirports", "fukuokaPlaceNames",
                // Decision 1278 (KANSAI-OPEN), 1280 (KANSAI-ROAD-LEVELS),
                // 1262 (KANSAI-GROUND) & 1292 (ground sources): Kansai's.
                // Decision 1444: Abeno Harukas's model, after the buildings;
                // 1963: Koshien Stadium's; 1975: the Kobe Maritime Museum's
                // and Kyocera Dome Osaka's.
                "kansaiLines", "kansaiMap", "kansaiBuildings", "kansaiAbenoHarukas", "kansaiKoshien", "kansaiMuseumAndDome", "kansaiTerrain", "kansaiStreetLevels", "kansaiPopulation",
                // Decision 1287: its three airports.
                "kansaiAirports",
                "kansaiPlaceNames",
                // Decision 1284: its four hero stations' buildings.
                "kansaiStations",
            ])
            XCTAssertEqual(Set(credits.map(\.id)).count, credits.count, "ids are unique")
            for credit in credits {
                XCTAssertFalse(credit.title.isEmpty || credit.notice.isEmpty, credit.id)
                if credit.id == "slopNewYork" {
                    XCTAssertTrue(credit.detail.isEmpty, credit.id)
                    XCTAssertTrue(credit.notice.contains("MIT"), credit.id)
                } else {
                    XCTAssertFalse(credit.detail.isEmpty, credit.id)
                }
                for link in credit.links {
                    let url = try XCTUnwrap(URL(string: link.url), link.url)
                    XCTAssertEqual(url.scheme, "https", link.url)
                }
            }
            // The author's own models are the game's own work, not a
            // source: none is listed, and nothing says a model is used
            // "with the author's permission" (owner, 2026-12-05).
            XCTAssertFalse(credits.contains { $0.notice.contains(language.text("author’s permission", "作者同意")) })
            let openStreetMap = try XCTUnwrap(credits.first { $0.id == "openStreetMap" })
            XCTAssertTrue(openStreetMap.notice.contains("© OpenStreetMap"))
            XCTAssertTrue(openStreetMap.notice.contains("ODbL"))
            // Only the TRA demo's Yilan and Su'aoxin sidings stand where
            // OpenStreetMap's yards are; its north end's are the demo's own.
            XCTAssertTrue(openStreetMap.detail.contains(language.text("Yilan and Su'aoxin sidings", "宜蘭、蘇澳新側線")), openStreetMap.detail)
            XCTAssertTrue(openStreetMap.links.contains { $0.url == "https://opendatacommons.org/licenses/odbl/1-0/" })
            // Every source under the Open Government Data License links it
            // and gives the provider and the year its annex asks for.
            for id in ["tdx", "realBuses", "realCoaches", "traOpenData", "nlsc"] {
                let credit = try XCTUnwrap(credits.first { $0.id == id })
                XCTAssertTrue(credit.links.contains { $0.url == "https://data.gov.tw/license" }, id)
                XCTAssertTrue(credit.notice.contains("2026"), id)
                XCTAssertTrue(credit.notice.contains(language.text("Open Government Data License, version 1.0", "政府資料開放授權條款（Open Government Data License）第 1 版")), id)
            }
            for id in ["ridership", "travelSurvey", "sightVisitors", "temples"] {
                XCTAssertTrue(credits.first { $0.id == id }?.links.contains { $0.url == "https://data.gov.tw/license" } == true, id)
            }
            // Each railway system in the game is named on the page with
            // where its station order and colours come from.
            for system in RealRailways.System.all {
                XCTAssertTrue(credits.contains { $0.title.contains(system.name(in: language)) || $0.detail.contains(system.name(in: language)) }, system.id)
            }
            let railwaysCredits = try XCTUnwrap(sections.first { $0.id == "railways" }?.credits)
            for credit in railwaysCredits[1 ... 8] {
                XCTAssertTrue(credit.notice.contains(language.text("Colour", "路線色")), credit.id)
                XCTAssertTrue(credit.notice.contains(language.text("Station order", "站序")), credit.id)
            }
            XCTAssertTrue(railwaysCredits[0].notice.contains("© OpenStreetMap"), railwaysCredits[0].notice)
            // Decision 331: the temples' three sources and their licences.
            let temples = try XCTUnwrap(credits.first { $0.id == "temples" })
            for part in [language.text("Ministry of the Interior", "內政部"), language.text("Bureau of Cultural Heritage", "文化資產局"), "© OpenStreetMap",
                         language.text("Open Government Data License, version 1.0", "政府資料開放授權條款第 1 版")] {
                XCTAssertTrue(temples.notice.contains(part), part)
            }
            XCTAssertTrue(temples.links.contains { $0.url == "https://opendatacommons.org/licenses/odbl/1-0/" })
            // Decision 298: the open data under its licence, and the High
            // Speed Rail's statistics credited to the company.
            let ridership = try XCTUnwrap(credits.first { $0.id == "ridership" })
            XCTAssertTrue(ridership.notice.contains(language.text("Open Government Data License, version 1.0", "政府資料開放授權條款第 1 版")), ridership.notice)
            XCTAssertTrue(ridership.notice.contains(language.text("Taiwan High Speed Rail Corporation", "台灣高速鐵路股份有限公司")), ridership.notice)
            XCTAssertTrue(ridership.notice.contains(language.text("New Taipei Metro Corporation", "新北大眾捷運股份有限公司")), ridership.notice)
            XCTAssertTrue(ridership.notice.contains(language.text("Taoyuan Metro Corporation", "桃園大眾捷運股份有限公司")), ridership.notice)
            XCTAssertEqual(ridership.links.map(\.url).filter { $0.hasPrefix("https://data.gov.tw/dataset/") }.count, 4)
            // Decision 1002: Taiwan's people and jobs, the government's own.
            let census = try XCTUnwrap(credits.first { $0.id == "taiwanCensus" })
            XCTAssertTrue(census.notice.contains(language.text("Open Government Data License, version 1.0", "政府資料開放授權條款第 1 版")), census.notice)
            XCTAssertTrue(census.notice.contains("ODbL 1.0"), census.notice)
            XCTAssertEqual(census.links.map(\.url).filter { $0.hasPrefix("https://data.gov.tw/dataset/") }.count, 3)
            // Decision 332: the travel survey, as its dataset asks to be
            // credited, and its licence.
            let survey = try XCTUnwrap(credits.first { $0.id == "travelSurvey" })
            XCTAssertTrue(survey.notice.contains(language.text("National Travel Survey", "交通部統計處民眾日常使用運具狀況調查")), survey.notice)
            XCTAssertTrue(survey.notice.contains(language.text("Open Government Data License, version 1.0", "政府資料開放授權條款第 1 版")), survey.notice)
            XCTAssertTrue(survey.links.contains { $0.url == "https://data.gov.tw/dataset/6248" })
            // Decision 147: Overture's theme (ODbL) and the footprints it
            // takes in Taiwan, OpenStreetMap's and Shi et al.'s (CC BY 4.0).
            let overture = try XCTUnwrap(credits.first { $0.id == "overtureBuildings" })
            for part in ["Overture Maps Foundation", "ODbL", "© OpenStreetMap", "Qian Shi", "CC BY 4.0"] {
                XCTAssertTrue(overture.notice.contains(part), part)
            }
            XCTAssertTrue(overture.links.contains { $0.url == "https://doi.org/10.5281/zenodo.8174931" })
            // Decision 389: the storeys' sources, the two city maps under
            // the Open Government Data License and GHSL under CC BY 4.0;
            // decision 1011: the two cities' usage permits and door numbers.
            let storeys = try XCTUnwrap(credits.first { $0.id == "buildingStoreys" })
            XCTAssertTrue(storeys.links.contains { $0.url == "https://data.gov.tw/dataset/123639" })
            XCTAssertTrue(storeys.links.contains { $0.url == "https://data.gov.tw/dataset/128203" })
            for part in [language.text("Taichung building map", "臺中市建物圖"), language.text("Taipei building permit map", "臺北市建築執照套繪圖"),
                         language.text("New Taipei building permits", "新北市建築執照存查"), "OpenAddresses",
                         language.text("Open Government Data License, version 1.0", "政府資料開放授權條款第 1 版"), "GHS-BUILT-H R2023A", "CC BY 4.0"] {
                XCTAssertTrue(storeys.notice.contains(part), part)
            }
            XCTAssertTrue(storeys.links.contains { $0.url == "https://data.gov.tw/license" })
            // Decision 151: Taiwan's own tiles, the OpenMapTiles schema they
            // follow, and Noto Sans's licence.
            let baseMap = try XCTUnwrap(credits.first { $0.id == "taiwanBaseMap" })
            for part in ["© OpenMapTiles", "© OpenStreetMap", "ODbL", "CC BY 4.0", "SIL Open Font License 1.1"] {
                XCTAssertTrue(baseMap.notice.contains(part), part)
            }
            XCTAssertTrue(baseMap.links.contains { $0.url.hasPrefix("https://openfontlicense.org/") })
            // Decision 234: the ported earcut's ISC notice in full, and
            // puff's origin.
            let ground = try XCTUnwrap(credits.first { $0.id == "map3DGround" })
            for part in ["Copyright (c) 2016, Mapbox", "ISC", "Mark Adler", "zlib", "provided that the above copyright notice and this permission notice appear in all copies"] {
                XCTAssertTrue(ground.notice.contains(part), part)
            }
        }
        XCTAssertEqual(DataSourceCredits.railwaysOnMap(in: .english), "Railways: MOTC TDX, © OpenStreetMap contributors")
        XCTAssertEqual(DataSourceCredits.railwaysOnMap(in: .traditionalChinese), "鐵道：交通部 TDX、© OpenStreetMap 貢獻者")
        // Decision 191: the short credit in the map's corner, which opens
        // the data sources page.
        let taiwan = GeoAnchor(latitudeDegrees: 25.0478, longitudeDegrees: 121.5170)
        XCTAssertEqual(DataSourceCredits.mapCorner(baseMap: true, railways: false, at: taiwan, in: .english), "© OpenMapTiles © OpenStreetMap")
        XCTAssertEqual(DataSourceCredits.mapCorner(baseMap: true, railways: false, at: taiwan, in: .traditionalChinese), "© OpenMapTiles © OpenStreetMap")
        XCTAssertEqual(DataSourceCredits.mapCorner(baseMap: true, railways: true, at: taiwan, in: .english), "© OpenMapTiles © OpenStreetMap · MOTC TDX")
        XCTAssertEqual(DataSourceCredits.mapCorner(baseMap: true, railways: true, at: taiwan, in: .traditionalChinese), "© OpenMapTiles © OpenStreetMap · 交通部 TDX")
        XCTAssertEqual(DataSourceCredits.mapCorner(baseMap: false, railways: true, at: taiwan, in: .english), "Railways: © OpenStreetMap · MOTC TDX")
        XCTAssertEqual(DataSourceCredits.mapCorner(baseMap: false, railways: true, at: taiwan, in: .traditionalChinese), "鐵道：© OpenStreetMap · 交通部 TDX")
        XCTAssertEqual(DataSourceCredits.mapCorner(baseMap: false, railways: false, at: taiwan, in: .english), "")
        // The data sources page names TDX in full and carries the
        // attribution the Open Government Data License's annex asks for:
        // the provider, the year and the datasets.
        let tdx = try XCTUnwrap(DataSourceCredits.sections(in: .traditionalChinese).flatMap(\.credits).first { $0.id == "tdx" })
        XCTAssertEqual(tdx.title, "交通部運輸資料流通服務平臺（TDX）")
        for part in ["2026 年", "路線站序", "車站時刻表", "政府資料開放授權條款"] {
            XCTAssertTrue(tdx.notice.contains(part), part)
        }
        // MapLibre Native's licence and third-party notices come with the
        // app, as its BSD 2-Clause licence asks of a binary.
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let licence = try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/Licenses/MapLibre-iOS-LICENSE.md"), encoding: .utf8)
        XCTAssertTrue(licence.contains("Copyright (c) 2021 MapLibre contributors"))
        XCTAssertTrue(licence.contains("Redistributions in binary form must reproduce the above copyright"))
        // Taiwan Railway's open data carries the licence's attribution
        // too: the provider by its own name, the year and the data.
        let traOpenData = try XCTUnwrap(DataSourceCredits.sections(in: .traditionalChinese).flatMap(\.credits).first { $0.id == "traOpenData" })
        for part in ["國營臺灣鐵路股份有限公司", "2026 年", "列車時刻表", "政府資料開放授權條款"] {
            XCTAssertTrue(traOpenData.notice.contains(part), part)
        }
        // Decision 279: the National Land Surveying and Mapping Center's
        // railway, with the licence's attribution.
        let nlsc = try XCTUnwrap(DataSourceCredits.sections(in: .traditionalChinese).flatMap(\.credits).first { $0.id == "nlsc" })
        for part in ["內政部國土測繪中心", "臺灣鐵路", "高速鐵路", "捷運", "政府資料開放授權條款"] {
            XCTAssertTrue(nlsc.notice.contains(part), part)
        }
        XCTAssertTrue(nlsc.links.contains { $0.url == "https://data.gov.tw/dataset/73220" })
        XCTAssertTrue(nlsc.links.contains { $0.url == "https://data.gov.tw/dataset/73221" })
        XCTAssertTrue(nlsc.links.contains { $0.url == "https://data.gov.tw/dataset/73222" })
    }

    /// New Taipei Metro runs four lines, and the data sources page names
    /// every one of them, not only the Sanying Line.
    func testTheDataSourcesNameNewTaipeiMetrosFourLines() throws {
        // The two languages written at the calls (decision 1034).
        for language in [DisplayLanguage.english, .traditionalChinese] {
            let credit = try XCTUnwrap(DataSourceCredits.sections(in: language).flatMap(\.credits).first { $0.id == "newTaipeiMetro" })
            XCTAssertEqual(credit.title, language.text("New Taipei Metro", "新北捷運"))
            for line in [language.text("Circular Line", "環狀線"), language.text("Danhai Light Rail", "淡海輕軌"),
                         language.text("Ankeng Light Rail", "安坑輕軌"), language.text("Sanying Line", "三鶯線")] {
                XCTAssertTrue(credit.detail.contains(line), line)
            }
        }
    }

    func testTheBundledRealRailwaysWithOperationalData() throws {
        let stationData = try RealStationData(
            classes: Self.bundledFile("tra_station_class.json"),
            infos: Self.bundledFile("tra_station_info.json"),
            codes: Self.bundledFile("trtc_codes.json"),
            platforms: Self.bundledFile("tra_platforms.json"),
            sections: Self.bundledFile("tra_track_sections.json")
        )
        let operations = try RealRailwayOperations(
            systems: [
                "tra": Self.bundledFile("tra.json"),
                "trtc": Self.bundledFile("trtc.json"),
                "krtc": Self.bundledFile("krtc.json"),
                "tymc": Self.bundledFile("tymc.json"),
                "afr": Self.bundledFile("afr.json"),
                "tmrt": Self.bundledFile("tmrt.json"),
                "ntdlrt": Self.bundledFile("ntdlrt.json"),
                "ntalrt": Self.bundledFile("ntalrt.json"),
                "sanying": Self.bundledFile("sanying.json"),
            ]
        )
        let railways = try RealRailways(
            lines: Self.bundledFile("track_lines.geojson"),
            stations: Self.bundledFile("track_stations.geojson"),
            names: Self.bundledFile("station_names.json"),
            stationData: stationData,
            operations: operations
        )

        XCTAssertNotNil(railways.stationData)
        XCTAssertNotNil(railways.operations)
        XCTAssertEqual(railways.stationData?.stationClass(forStation: "台北"), .special)
        XCTAssertEqual(railways.operations?.headway(forLine: "BR", inSystem: "trtc", peak: true), 120)
    }
}
