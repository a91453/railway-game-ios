import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2322: ``RailPassportStationMapper``, on every real station the
/// app has, against the townships' outlines of its own map packs.
final class RailPassportStationMapperTests: XCTestCase {
    private typealias Mapper = RailPassportStationMapper
    private typealias Stamps = RailPassportStampCatalogue

    private struct Map {
        let region: StationPassportRegion
        let railways: RealRailways
        let places: PlaceNames
    }

    private static let maps: [Map] = {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("RailwayGameApp/Resources")
        func map(_ region: StationPassportRegion, _ folder: String, places: String) -> Map? {
            let folder = root.appendingPathComponent(folder)
            guard let lines = try? Data(contentsOf: folder.appendingPathComponent("track_lines.geojson")),
                  let stations = try? Data(contentsOf: folder.appendingPathComponent("track_stations.geojson")),
                  let names = try? Data(contentsOf: folder.appendingPathComponent("station_names.json")),
                  let railways = try? RealRailways(lines: lines, stations: stations, names: names),
                  let towns = try? Data(contentsOf: root.appendingPathComponent(places)), let place = try? PlaceNames(data: towns) else { return nil }
            return Map(region: region, railways: railways, places: place)
        }
        return [
            map(.taiwan, "RealRailways", places: "RealWorld/taiwan_place_names.json"),
            map(.hongKong, "MapPacks/hongkong", places: "MapPacks/hongkong/place_names.json"),
            map(.kyushuYamaguchi, "MapPacks/fukuoka", places: "MapPacks/fukuoka/place_names.json"),
            map(.kansai, "MapPacks/kansai", places: "MapPacks/kansai/place_names.json"),
            map(.rovaniemi, "MapPacks/rovaniemi", places: "MapPacks/rovaniemi/place_names.json"),
        ].compactMap(\.self)
    }()

    override func setUpWithError() throws {
        XCTAssertEqual(Self.maps.map(\.region).count, 5, "a map's files did not read")
    }

    /// The stamp of the place the pack says a station is in.
    private func expected(_ station: RealRailways.Station, on map: Map) -> String? {
        let county = map.places.county(containing: station.coordinate), town = map.places.township(containing: station.coordinate)?.chinese
        switch map.region {
        case .taiwan:
            return switch county {
            case "宜蘭縣", "花蓮縣", "臺東縣": "tw:city:east"
            case "苗栗縣", "臺中市", "彰化縣", "南投縣", "雲林縣": "tw:city:central"
            case "嘉義市", "嘉義縣", "臺南市", "高雄市", "屏東縣": "tw:city:south"
            case "基隆市", "臺北市", "新北市", "桃園市", "新竹市", "新竹縣": "tw:city:north"
            // The pack could not read one outline's shore: in the north.
            default: town == nil ? "tw:city:north" : nil
            }
        case .hongKong:
            let urban: Set = ["中西區", "灣仔區", "東區", "南區", "油尖旺區", "深水埗區", "九龍城區", "黃大仙區", "觀塘區"]
            return town.map(urban.contains) == true ? "hk:city:island-kowloon" : "hk:city:nt-lantau"
        case .kyushuYamaguchi:
            if town == "下關市" { return "jp-kyushu:city:fukuoka" }
            return ["福岡縣": "fukuoka", "長崎縣": "nagasaki", "鹿兒島縣": "kagoshima", "大分縣": "beppu-oita", "熊本縣": "kumamoto"][county ?? ""]
                .map { "jp-kyushu:city:\($0)" }
        case .kansai:
            if town?.hasPrefix("神戶市") == true { return "jp-kansai:city:kobe" }
            return ["大阪府": "osaka", "京都府": "kyoto"][county ?? ""].map { "jp-kansai:city:\($0)" }
        case .rovaniemi:
            return "fi-rovaniemi:city:rovaniemi"
        }
    }

    func testEveryRealStationCountsForThePlaceItStandsIn() {
        for map in Self.maps {
            var wrong: [String] = []
            for station in map.railways.stations {
                XCTAssertEqual(Mapper.region(ofSystem: station.system.id, station: station.chinese), map.region, station.chinese)
                let stamp = Mapper.stampID(of: station)
                if let stamp { XCTAssertEqual(Stamps.stamp(id: stamp)?.region, map.region) }
                if stamp != expected(station, on: map) { wrong.append("\(station.system.id) \(station.chinese) \(stamp ?? "none")") }
            }
            XCTAssertEqual(wrong, [], "\(map.region)")
        }
    }

    func testEveryStampHasStationsToSpare() {
        var stations: [String: Set<String>] = [:]
        for station in Self.maps.flatMap(\.railways.stations) {
            guard let stamp = Mapper.stampID(of: station) else { continue }
            stations[stamp, default: []].insert(RealRailways.stationKey(station.chinese))
        }
        XCTAssertEqual(Set(stations.keys), Set(Stamps.stamps.map(\.id)))
        for stamp in Stamps.stamps {
            XCTAssertGreaterThanOrEqual(stations[stamp.id]?.count ?? 0, stamp.requiredStationStops, stamp.id)
        }
        XCTAssertGreaterThanOrEqual(stations["tw:city:east"]?.count ?? 0, 3)
    }

    /// On a grid of some 1 km over each map: no place is in two cities.
    func testNoTwoCitiesOverlap() {
        for (region, cities) in Mapper.areas {
            let points = cities.flatMap(\.outline)
            guard let south = points.map(\.latitude).min(), let north = points.map(\.latitude).max(),
                  let west = points.map(\.longitude).min(), let east = points.map(\.longitude).max() else { return XCTFail("\(region)") }
            for city in cities { XCTAssertEqual(Stamps.stamp(id: city.stampID)?.region, region) }
            var inTwo = 0
            for latitude in stride(from: south + 0.0013, to: north, by: 0.01) {
                for longitude in stride(from: west + 0.0017, to: east, by: 0.01) {
                    let at = RealRailways.Coordinate(latitude: latitude, longitude: longitude)
                    if cities.count(where: { Mapper.holds($0.outline, at) }) > 1 { inTwo += 1 }
                }
            }
            XCTAssertEqual(inTwo, 0, "\(region)")
        }
    }

    func testStationsOfOneNameInTwoCitiesAreTwo() throws {
        // Every name that stands for stations of two stamps, with its own in each.
        var stamps: [String: Set<String>] = [:]
        for station in Self.maps.flatMap(\.railways.stations) {
            guard let stamp = Mapper.stampID(of: station) else { continue }
            stamps[RealRailways.stationKey(station.chinese), default: []].insert(stamp)
        }
        let shared = stamps.filter { $0.value.count > 1 }
        XCTAssertFalse(shared.isEmpty)
        let key = try XCTUnwrap(shared.keys.sorted().first)
        let both = Mapper.progress(of: Self.maps.flatMap(\.railways.stations).filter { RealRailways.stationKey($0.chinese) == key })
        XCTAssertEqual(Set(both.stations.keys), shared[key])
        XCTAssertTrue(both.stations.values.allSatisfy { $0 == [key] })
    }

    func testPlacesOutsideTheCities() {
        func stamp(_ latitude: Double, _ longitude: Double, _ region: StationPassportRegion) -> String? {
            Mapper.stampID(at: .init(latitude: latitude, longitude: longitude), in: region)
        }
        XCTAssertNil(stamp(34.6810, 135.8197, .kansai), "Nara")
        XCTAssertNil(stamp(34.2325, 135.1910, .kansai), "Wakayama")
        XCTAssertNil(stamp(33.2643, 130.2976, .kyushuYamaguchi), "Saga")
        XCTAssertNil(stamp(0, 0, .taiwan))
        XCTAssertNil(stamp(.nan, .nan, .taiwan))
        XCTAssertEqual(stamp(25.0478, 121.5170, .taiwan), "tw:city:north")
        XCTAssertEqual(stamp(23.9930, 121.6010, .taiwan), "tw:city:east")
        // One railway on two maps: each station's own.
        XCTAssertEqual(Mapper.region(ofSystem: "sanyoshinkansen", station: "博多"), .kyushuYamaguchi)
        XCTAssertEqual(Mapper.region(ofSystem: "sanyoshinkansen", station: "新大阪"), .kansai)
    }

    /// A game's stations by where they stand, and the station stamps of
    /// before there was a passport.
    func testWhatWasServedCountsWhereItStands() throws {
        let taiwan = try XCTUnwrap(Self.maps.first)
        let taipei = try XCTUnwrap(taiwan.railways.stations(named: "台北", near: nil).first)
        let stamp = StationStamp(key: RealRailways.stationKey(taipei.chinese), chinese: taipei.chinese, english: taipei.english,
                                 system: taipei.system.id, earned: Date(timeIntervalSince1970: 0))
        let old = Mapper.progress(of: [stamp], railways: taiwan.railways)
        XCTAssertEqual(old.stations, ["tw:city:north": [stamp.key]])
        XCTAssertEqual(old.postcards, [])
        let gone = StationStamp(key: "x", chinese: "沒有這一站", english: nil, system: taipei.system.id, earned: Date(timeIntervalSince1970: 0))
        XCTAssertEqual(Mapper.progress(of: [gone], railways: taiwan.railways), RailPassportProgress())
        // A map with no place on the globe has no real station.
        XCTAssertEqual(Mapper.progress(callingAt: [], in: try makeWorld(), railways: taiwan.railways), RailPassportProgress())
    }
}
