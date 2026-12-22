import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1480: ``ShinkansenCorridorSpec`` and its checker
/// (``ShinkansenCorridorChecker``) against the corridor JSON
/// (`tools/japan-corridor/shinkansen_corridor_spec.json`), GameCore's
/// ``BorderPortalCatalog`` and decision 1405's PLATEAU stations
/// (`tools/nagoya-map/nagoya_wave1_spec.json`), field by field.
final class ShinkansenCorridorTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    // MARK: - The JSON

    private struct Corridor: Decodable {
        struct Totals: Decodable {
            var regions: [String]
            var sharedStation: String
            var operatingKm: Double
            var actualKm: Double
        }

        struct Line: Decodable {
            var id: String
            var ja: String
            var en: String
            var from: String
            var to: String
            var stations: Int
            var operatingKm: Double
            var actualKm: Double
            var maxSpeedKmh: Int64
            var gaugeMm: Int
            var electrification: String
        }

        struct LineStop: Decodable {
            var code: String
            var operatingKm: Double
            var actualKm: Double
        }

        struct CorridorKm: Decodable {
            var operating: Double
            var actual: Double
        }

        struct Layout: Decodable {
            var faces: Int
            var platformTracks: Int
            var passTracks: Int
            var trackNumbers: String?
        }

        struct Station: Decodable {
            var id: String
            var ja: String
            var kana: String
            var zh: String
            var en: String
            var regionID: String
            var lines: [String: LineStop]
            var corridorKm: CorridorKm
            var kmGrade: String
            var layout: Layout?
            var layoutClass: String?
            var layoutCertainty: String
            var building: String
        }

        struct LayoutClass: Decodable {
            var faces: Int
            var platformTracks: Int
            var passTracks: Int
        }

        struct Speeds: Decodable {
            var eastbound: Int64
            var westbound: Int64
        }

        struct Portal: Decodable {
            var id: String
            var line: String
            var eastStation: String
            var westStation: String
            var fromRegion: String
            var toRegion: String
            var latitude: Int64
            var longitude: Int64
            var headingDegrees: Int
            var eastboundHeadingDegrees: Int
            var westboundHeadingDegrees: Int
            var tunnelSectionID: String?
            var tunnelJa: String?
            var handoverSpeedLimitKmh: Speeds
        }

        struct Formation: Decodable {
            var model: String
            var cars: Int
        }

        struct Segment: Decodable {
            var line: String
            var from: String
            var to: String
            var formations: [Formation]
        }

        struct Continuation: Decodable {
            var system: String
            var realLineID: String
            var terminusJa: String
        }

        struct Service: Decodable {
            var id: String
            var ja: String
            var kana: String
            var zh: String
            var en: String
            var through: Bool
            var range: [String]
            var segments: [Segment]
            var requiredStops: [String]
            var optionalStops: [String]
            var continuesOnto: Continuation?
        }

        struct Plateau: Decodable {
            var id: String
            var latitude: Double
            var longitude: Double
            var railHeightM: Double
            var level: String
            var tracks: String?
            var layoutJa: String
        }

        struct Pending: Decodable {
            var scope: String
            var field: String
            var resolveWhen: String
        }

        var decision: Int
        var version: Int
        var corridor: Totals
        var lines: [Line]
        var stations: [Station]
        var layoutClasses: [String: LayoutClass]
        var templateStations: [String]
        var portals: [Portal]
        var services: [Service]
        var plateau: [Plateau]
        var pending: [Pending]
    }

    /// Decision 1405's PLATEAU stations, as much as the corridor reads.
    private struct NagoyaContract: Decodable {
        struct Point: Decodable {
            var lat: Double
            var lon: Double
        }

        struct Level: Decodable {
            var tracks: String
            var real: String
            var modelRailHeightM: Double?
        }

        struct Station: Decodable {
            var id: String
            var region: String
            var registration: Point
            var levels: [Level]
        }

        var plateauStations: [Station]

        private enum CodingKeys: String, CodingKey {
            case plateauStations = "plateau_stations"
        }
    }

    private static func data(_ path: String) throws -> Data {
        try Data(contentsOf: root.appendingPathComponent(path))
    }

    private static func corridor() throws -> Corridor {
        try JSONDecoder().decode(Corridor.self, from: data("tools/japan-corridor/shinkansen_corridor_spec.json"))
    }

    private static func nagoya() throws -> NagoyaContract {
        try JSONDecoder().decode(NagoyaContract.self, from: data("tools/nagoya-map/nagoya_wave1_spec.json"))
    }

    private static func tenths(_ km: Double) -> Int { Int((km * 10).rounded()) }
    private static func tenMillionths(_ degrees: Double) -> Int64 { Int64((degrees * 10_000_000).rounded()) }
    private static func centimetres(_ metres: Double) -> Int { Int((metres * 100).rounded()) }

    private static func stationIndex(_ id: String, in checker: ShinkansenCorridorChecker) -> Int {
        guard let index = checker.stations.firstIndex(where: { $0.id == id }) else {
            XCTFail(id)
            return 0
        }
        return index
    }

    private static func ruleIndex(_ type: ShinkansenServiceType, in checker: ShinkansenCorridorChecker) -> Int {
        guard let index = checker.rules.firstIndex(where: { $0.type == type }) else {
            XCTFail(type.rawValue)
            return 0
        }
        return index
    }

    // MARK: - Stations and lines

    func testTheStationsMatchTheJSONFieldByField() throws {
        let json = try Self.corridor()
        XCTAssertEqual(json.decision, 1480)
        XCTAssertEqual(json.version, 1)
        let stations = ShinkansenCorridorSpec.stations
        XCTAssertEqual(json.stations.map(\.id), stations.map(\.id))
        XCTAssertEqual(stations.count, ShinkansenCorridorSpec.expectedStations)
        for (row, station) in zip(json.stations, stations) {
            XCTAssertEqual(row.ja, station.jaName, station.id)
            XCTAssertEqual(row.kana, station.kana, station.id)
            XCTAssertEqual(row.zh, station.zhName, station.id)
            XCTAssertEqual(row.en, station.enName, station.id)
            XCTAssertEqual(row.regionID, station.region.rawValue, station.id)
            XCTAssertEqual(Set(row.lines.keys), Set(station.lines.map(\.rawValue)), station.id)
            for line in ShinkansenCorridorLine.allCases {
                let jsonStop = row.lines[line.rawValue]
                let stop = station.stop(on: line)
                XCTAssertEqual(jsonStop?.code, stop?.code, station.id)
                XCTAssertEqual(jsonStop.map { Self.tenths($0.operatingKm) }, stop?.operatingKmTenths, station.id)
                XCTAssertEqual(jsonStop.map { Self.tenths($0.actualKm) }, stop?.actualKmTenths, station.id)
            }
            XCTAssertEqual(Self.tenths(row.corridorKm.operating), station.corridorOperatingKmTenths, station.id)
            XCTAssertEqual(Self.tenths(row.corridorKm.actual), station.corridorActualKmTenths, station.id)
            XCTAssertEqual(row.kmGrade, station.kmCertainty.rawValue, station.id)
            XCTAssertEqual(row.layout?.faces, station.layout?.faces, station.id)
            XCTAssertEqual(row.layout?.platformTracks, station.layout?.platformTracks, station.id)
            XCTAssertEqual(row.layout?.passTracks, station.layout?.passTracks, station.id)
            XCTAssertEqual(row.layout?.trackNumbers, station.layout?.trackNumbers, station.id)
            XCTAssertEqual(row.layoutClass, station.layoutClass?.rawValue, station.id)
            XCTAssertEqual(row.layoutCertainty, station.layoutCertainty.rawValue, station.id)
            XCTAssertEqual(row.building, station.building.rawValue, station.id)
        }
    }

    func testTheLinesAndTheCorridorMatchTheJSON() throws {
        let json = try Self.corridor()
        XCTAssertEqual(json.lines.map(\.id), ShinkansenCorridorLine.allCases.map(\.rawValue))
        for (row, line) in zip(json.lines, ShinkansenCorridorLine.allCases) {
            let members = ShinkansenCorridorSpec.stations(on: line)
            XCTAssertEqual(row.ja, line.jaName)
            XCTAssertEqual(row.en, line.enName)
            XCTAssertEqual(row.from, members.first?.id)
            XCTAssertEqual(row.to, members.last?.id)
            XCTAssertEqual(row.stations, line.stationCount)
            XCTAssertEqual(members.count, line.stationCount)
            XCTAssertEqual(Self.tenths(row.operatingKm), line.operatingKmTenths)
            XCTAssertEqual(Self.tenths(row.actualKm), line.actualKmTenths)
            XCTAssertEqual(row.maxSpeedKmh, line.maxSpeedKmh)
            XCTAssertEqual(row.gaugeMm, line.gaugeMm)
            XCTAssertEqual(row.electrification, line.electrification)
        }
        XCTAssertEqual(json.corridor.regions, ShinkansenCorridorSpec.regions.map(\.rawValue))
        XCTAssertEqual(json.corridor.sharedStation, ShinkansenCorridorSpec.sharedStationID)
        XCTAssertEqual(Self.tenths(json.corridor.operatingKm), ShinkansenCorridorSpec.operatingKmTenths)
        XCTAssertEqual(Self.tenths(json.corridor.actualKm), ShinkansenCorridorSpec.actualKmTenths)
        // 552.6 + 622.3 and 515.4 + 553.7.
        XCTAssertEqual(ShinkansenCorridorSpec.operatingKmTenths, 11_749)
        XCTAssertEqual(ShinkansenCorridorSpec.actualKmTenths, 10_691)
    }

    func testRegionsFollowTheRepositorysPortals() {
        let counts = ShinkansenCorridorSpec.regions.map { ShinkansenCorridorSpec.stations(in: $0).count }
        XCTAssertEqual(counts, [5, 9, 4, 10, 7])
        XCTAssertEqual(ShinkansenCorridorSpec.stations(in: .jpKansai).map(\.id), ["maibara", "kyoto", "shin-osaka", "shin-kobe"])
        // Decision 1245: Shin-Kobe is Kansai's, and Yamaguchi stays in
        // Kyushu's map, so Shin-Iwakuni is fukuoka's.
        XCTAssertEqual(ShinkansenCorridorSpec.station(id: "shin-kobe")?.region, .jpKansai)
        XCTAssertEqual(ShinkansenCorridorSpec.station(id: "shin-iwakuni")?.region, .fukuoka)
        XCTAssertTrue(ShinkansenCorridorSpec.regions.allSatisfy(\.isJapanRegion))
        XCTAssertEqual(ShinkansenCorridorSpec.regions.filter(\.isOpenForGameplay), [.fukuoka])
        XCTAssertEqual(ShinkansenCorridorSpec.stations(in: .jpHokuriku), [])
        let shinOsaka = ShinkansenCorridorSpec.station(id: "shin-osaka")
        XCTAssertEqual(shinOsaka?.tokaido?.code, "TK17")
        XCTAssertEqual(shinOsaka?.sanyo?.code, "SY19")
        XCTAssertEqual(ShinkansenCorridorSpec.stations.first?.id, "tokyo")
        XCTAssertEqual(ShinkansenCorridorSpec.stations.last?.id, "hakata")
    }

    // MARK: - Portals

    func testThePortalsMatchTheJSONAndGameCore() throws {
        let json = try Self.corridor()
        let portals = ShinkansenCorridorPortal.corridor
        XCTAssertEqual(json.portals.map(\.id), portals.map(\.id))
        for (row, portal) in zip(json.portals, portals) {
            XCTAssertEqual(row.line, portal.line.rawValue, portal.id)
            XCTAssertEqual(row.eastStation, portal.eastStation, portal.id)
            XCTAssertEqual(row.westStation, portal.westStation, portal.id)
            XCTAssertEqual(row.tunnelJa, portal.tunnelJa, portal.id)
            XCTAssertEqual(row.handoverSpeedLimitKmh.eastbound, portal.eastboundSpeedLimitKmh, portal.id)
            XCTAssertEqual(row.handoverSpeedLimitKmh.westbound, portal.westboundSpeedLimitKmh, portal.id)
            XCTAssertEqual(row.eastboundHeadingDegrees, portal.heading(.eastbound), portal.id)
            XCTAssertEqual(row.westboundHeadingDegrees, portal.heading(.westbound), portal.id)
            let spec = try XCTUnwrap(BorderPortalCatalog.portal(id: row.id), row.id)
            XCTAssertEqual(portal.catalogEntry(), spec)
            XCTAssertEqual(row.fromRegion, spec.fromRegion.rawValue, portal.id)
            XCTAssertEqual(row.toRegion, spec.toRegion.rawValue, portal.id)
            XCTAssertEqual(row.latitude, spec.position.latitude, portal.id)
            XCTAssertEqual(row.longitude, spec.position.longitude, portal.id)
            XCTAssertEqual(row.headingDegrees, spec.headingDegrees, portal.id)
            XCTAssertEqual(row.tunnelSectionID, spec.tunnelSectionID, portal.id)
            XCTAssertTrue(spec.systemIDs.contains(portal.line.rawValue), portal.id)
            XCTAssertEqual(portal.eastboundSpeedLimitKmh, spec.handoverSpeedLimitKmh, portal.id)
            XCTAssertEqual(portal.westboundSpeedLimitKmh, spec.handoverSpeedLimitKmh, portal.id)
            XCTAssertLessThanOrEqual(spec.handoverSpeedLimitKmh, portal.line.maxSpeedKmh, portal.id)
            // GameCore's `fromRegion` is the Hakata side, `toRegion` Tokyo's.
            XCTAssertEqual(ShinkansenCorridorSpec.station(id: portal.westStation)?.region, spec.fromRegion, portal.id)
            XCTAssertEqual(ShinkansenCorridorSpec.station(id: portal.eastStation)?.region, spec.toRegion, portal.id)
        }
        let corridorSystems = Set(ShinkansenCorridorLine.allCases.map(\.rawValue))
        let catalogIDs = BorderPortalCatalog.all.filter { !corridorSystems.isDisjoint(with: $0.systemIDs) }.map(\.id)
        XCTAssertEqual(Set(catalogIDs), Set(portals.map(\.id)))
        XCTAssertFalse(portals.contains { $0.id == "portal-hokuriku-south" })
    }

    func testPortalsCrossedAlongTheCorridor() {
        XCTAssertEqual(
            ShinkansenCorridorSpec.portalsCrossed(from: "tokyo", to: "hakata").map(\.id),
            ["portal-tokaido-east", "portal-tokaido-central", "portal-sanyo-kansai", "portal-kanmon"]
        )
        XCTAssertEqual(
            ShinkansenCorridorSpec.portalsCrossed(from: "hakata", to: "nagoya").map(\.id),
            ["portal-kanmon", "portal-sanyo-kansai", "portal-tokaido-central"]
        )
        XCTAssertEqual(ShinkansenCorridorSpec.portalsCrossed(from: "shin-osaka", to: "shin-kobe"), [])
        XCTAssertEqual(ShinkansenCorridorSpec.portalsCrossed(from: "kumamoto", to: "hakata"), [])
        XCTAssertEqual(ShinkansenCorridorSpec.regionsCrossed(from: "tokyo", to: "hakata"), ShinkansenCorridorSpec.regions)
        XCTAssertEqual(ShinkansenCorridorSpec.regionsCrossed(from: "hakata", to: "okayama"), [.fukuoka, .jpSanyo])
        XCTAssertEqual(ShinkansenCorridorSpec.span(from: "kokura", to: "hakata").map(\.id), ["kokura", "hakata"])
        XCTAssertEqual(ShinkansenCorridorSpec.span(from: "hakata", to: "kokura").map(\.id), ["hakata", "kokura"])
    }

    // MARK: - Train types

    func testTheServicesMatchTheJSON() throws {
        let json = try Self.corridor()
        let rules = ShinkansenServiceRule.corridor
        XCTAssertEqual(json.services.map(\.id), ShinkansenServiceType.allCases.map(\.rawValue))
        XCTAssertEqual(rules.map(\.type), ShinkansenServiceType.allCases)
        for (row, rule) in zip(json.services, rules) {
            let name = rule.type.rawValue
            XCTAssertEqual(row.ja, rule.type.jaName, name)
            XCTAssertEqual(row.kana, rule.type.kana, name)
            XCTAssertEqual(row.zh, rule.type.zhName, name)
            XCTAssertEqual(row.en, rule.type.enName, name)
            XCTAssertEqual(row.through, rule.isThrough, name)
            XCTAssertEqual(row.range, [rule.rangeStart, rule.rangeEnd], name)
            XCTAssertEqual(row.requiredStops, rule.requiredStops, name)
            XCTAssertEqual(row.optionalStops, rule.optionalStops, name)
            XCTAssertEqual(row.segments.count, rule.segments.count, name)
            for (jsonSegment, segment) in zip(row.segments, rule.segments) {
                XCTAssertEqual(jsonSegment.line, segment.line.rawValue, name)
                XCTAssertEqual(jsonSegment.from, segment.from, name)
                XCTAssertEqual(jsonSegment.to, segment.to, name)
                XCTAssertEqual(jsonSegment.formations.map(\.model), segment.formations.map(\.modelKey), name)
                XCTAssertEqual(jsonSegment.formations.map(\.cars), segment.formations.map(\.cars), name)
            }
            XCTAssertEqual(row.continuesOnto?.system, rule.continuesOnto?.system, name)
            XCTAssertEqual(row.continuesOnto?.realLineID, rule.continuesOnto?.realLineID, name)
            XCTAssertEqual(row.continuesOnto?.terminusJa, rule.continuesOnto?.terminusJa, name)
        }
    }

    func testFormationsAreTheGamesTrains() throws {
        let nozomi = try XCTUnwrap(ShinkansenCorridorSpec.rule(.nozomi))
        XCTAssertEqual(nozomi.formations(on: .tokaido), [ShinkansenFormation(Map3DN700S.key, cars: 16)])
        XCTAssertEqual(nozomi.formations(on: .sanyo), [ShinkansenFormation(Map3DN700S.key, cars: 16)])
        let hikari = try XCTUnwrap(ShinkansenCorridorSpec.rule(.hikari))
        XCTAssertEqual(Set(hikari.segments.flatMap(\.formations)), [ShinkansenFormation(Map3DN700S.key, cars: 16)])
        let kodama = try XCTUnwrap(ShinkansenCorridorSpec.rule(.kodama))
        XCTAssertEqual(kodama.formations(on: .tokaido), [ShinkansenFormation(Map3DN700S.key, cars: 16)])
        XCTAssertEqual(kodama.formations(on: .sanyo), [
            ShinkansenFormation(Map3DShinkansen500.key, cars: 8), ShinkansenFormation(Map3DKyushuN700.key, cars: 8),
        ])
        for type in [ShinkansenServiceType.mizuho, .sakura] {
            let rule = try XCTUnwrap(ShinkansenCorridorSpec.rule(type))
            XCTAssertEqual(rule.formations(on: .tokaido), [], type.rawValue)
            XCTAssertEqual(rule.formations(on: .sanyo), [ShinkansenFormation(Map3DKyushuN700.key, cars: 8)], type.rawValue)
            XCTAssertEqual(rule.continuesOnto?.realLineID, ShinkansenThroughRuns.realLineID, type.rawValue)
        }
        // Decision 1301: the game's own Tokaido and Sanyo trains are these models.
        XCTAssertEqual(Map3DKyushuN700.cars, 8)
        XCTAssertEqual(Map3DShinkansen500.cars, 8)
        XCTAssertEqual(
            ShinkansenFormation.knownModelKeys, [Map3DN700S.key, Map3DN700A.key, Map3DKyushuN700.key, Map3DShinkansen500.key, Map3DSeries700.key]
        )
        for rule in ShinkansenServiceRule.corridor {
            for formation in rule.segments.flatMap(\.formations) {
                XCTAssertTrue(ShinkansenFormation.knownModelKeys.contains(formation.modelKey), rule.type.rawValue)
            }
        }
    }

    func testStopsAndThroughRunning() {
        let ids = Set(ShinkansenCorridorSpec.stations.map(\.id))
        for rule in ShinkansenServiceRule.corridor {
            XCTAssertTrue(rule.stops.isSubset(of: ids), rule.type.rawValue)
            XCTAssertTrue(Set(rule.requiredStops).isDisjoint(with: rule.optionalStops), rule.type.rawValue)
        }
        XCTAssertTrue(ShinkansenCorridorSpec.runsThrough(.nozomi, from: "tokyo", to: "hakata"))
        XCTAssertTrue(ShinkansenCorridorSpec.runsThrough(.nozomi, from: "hakata", to: "shin-yokohama"))
        XCTAssertFalse(ShinkansenCorridorSpec.runsThrough(.nozomi, from: "tokyo", to: "atami"))
        XCTAssertTrue(ShinkansenCorridorSpec.runsThrough(.hikari, from: "tokyo", to: "okayama"))
        XCTAssertFalse(ShinkansenCorridorSpec.runsThrough(.hikari, from: "tokyo", to: "hiroshima"))
        // Kodama change at Shin-Osaka.
        XCTAssertTrue(ShinkansenCorridorSpec.runsThrough(.kodama, from: "atami", to: "shin-osaka"))
        XCTAssertTrue(ShinkansenCorridorSpec.runsThrough(.kodama, from: "shin-osaka", to: "asa"))
        XCTAssertFalse(ShinkansenCorridorSpec.runsThrough(.kodama, from: "kyoto", to: "shin-kobe"))
        XCTAssertTrue(ShinkansenCorridorSpec.runsThrough(.mizuho, from: "shin-osaka", to: "hakata"))
        XCTAssertFalse(ShinkansenCorridorSpec.runsThrough(.mizuho, from: "kyoto", to: "hakata"))
        XCTAssertFalse(ShinkansenCorridorSpec.runsThrough(.mizuho, from: "shin-osaka", to: "fukuyama"))
        XCTAssertTrue(ShinkansenCorridorSpec.runsThrough(.sakura, from: "shin-kobe", to: "fukuyama"))
        XCTAssertFalse(ShinkansenCorridorSpec.runsThrough(.sakura, from: "hakata", to: "hakata"))
        XCTAssertEqual(ShinkansenCorridorSpec.services(callingAt: "atami"), [.hikari, .kodama])
        XCTAssertEqual(ShinkansenCorridorSpec.services(callingAt: "hakata"), [.nozomi, .kodama, .mizuho, .sakura])
        XCTAssertEqual(ShinkansenCorridorSpec.services(callingAt: "himeji"), [.nozomi, .hikari, .kodama, .mizuho, .sakura])
        XCTAssertEqual(ShinkansenCorridorSpec.services(callingAt: "kumamoto"), [])
    }

    // MARK: - Layouts and PLATEAU stations

    func testLayoutClassesAndTemplatesMatchTheJSON() throws {
        let json = try Self.corridor()
        XCTAssertEqual(Set(json.layoutClasses.keys), Set(ShinkansenStationLayoutClass.templates.map(\.rawValue)))
        for layoutClass in ShinkansenStationLayoutClass.templates {
            let row = try XCTUnwrap(json.layoutClasses[layoutClass.rawValue])
            let shape = try XCTUnwrap(layoutClass.shape)
            XCTAssertEqual([row.faces, row.platformTracks, row.passTracks], [shape.faces, shape.platformTracks, shape.passTracks])
        }
        XCTAssertNil(ShinkansenStationLayoutClass.bespoke.shape)
        XCTAssertEqual(json.templateStations, ShinkansenCorridorSpec.templateStations.map(\.id))
        XCTAssertEqual(json.templateStations, [
            "odawara", "atami", "mishima", "shin-fuji", "kakegawa", "mikawa-anjo", "gifu-hashima", "maibara", "nishi-akashi", "aioi",
            "shin-kurashiki", "shin-onomichi", "mihara", "higashi-hiroshima", "shin-iwakuni",
        ])
        for station in ShinkansenCorridorSpec.templateStations {
            XCTAssertEqual(station.layoutClass?.isTemplate, true, station.id)
        }
    }

    func testPlateauStationsMatchTheJSONAndDecision1405() throws {
        let json = try Self.corridor()
        let plateau = ShinkansenCorridorPlateauStation.corridor
        XCTAssertEqual(json.plateau.map(\.id), plateau.map(\.id))
        XCTAssertEqual(plateau.map(\.id), ["tokyo", "shinagawa", "shin-yokohama", "hamamatsu", "toyohashi", "nagoya"])
        let source = Dictionary(uniqueKeysWithValues: try Self.nagoya().plateauStations.map { ($0.id, $0) })
        for (row, entry) in zip(json.plateau, plateau) {
            XCTAssertEqual(Self.tenMillionths(row.latitude), entry.latitude, entry.id)
            XCTAssertEqual(Self.tenMillionths(row.longitude), entry.longitude, entry.id)
            XCTAssertEqual(Self.centimetres(row.railHeightM), entry.railHeightCm, entry.id)
            XCTAssertEqual(row.level == "elevated", entry.isElevated, entry.id)
            XCTAssertEqual(row.tracks, entry.trackNumbers, entry.id)
            XCTAssertEqual(row.layoutJa, entry.layoutJa, entry.id)
            XCTAssertNotNil(entry.anchor, entry.id)
            let origin = try XCTUnwrap(source[entry.id], entry.id)
            XCTAssertEqual(Self.tenMillionths(origin.registration.lat), entry.latitude, entry.id)
            XCTAssertEqual(Self.tenMillionths(origin.registration.lon), entry.longitude, entry.id)
            XCTAssertEqual(origin.region, ShinkansenCorridorSpec.station(id: entry.id)?.region.rawValue, entry.id)
            let shinkansen = origin.levels.filter { $0.tracks.contains("新幹線") }
            XCTAssertEqual(shinkansen.count, 1, entry.id)
            XCTAssertEqual(shinkansen.first?.modelRailHeightM.map(Self.centimetres), entry.railHeightCm, entry.id)
            XCTAssertEqual(shinkansen.first?.real, row.level, entry.id)
        }
    }

    // MARK: - Pending

    func testPendingMatchesTheJSON() throws {
        let json = try Self.corridor()
        XCTAssertEqual(json.pending.map { "\($0.scope)|\($0.field)" }, ShinkansenCorridorPending.corridor.map { "\($0.scope)|\($0.field)" })
        XCTAssertTrue(json.pending.allSatisfy { !$0.resolveWhen.isEmpty })
        let pending = Set(ShinkansenCorridorPending.corridor)
        XCTAssertTrue(pending.contains(ShinkansenCorridorPending("portal-tokaido-central", "tunnelSectionID")))
        XCTAssertTrue(pending.contains(ShinkansenCorridorPending("hakata", "layout")))
        XCTAssertFalse(pending.contains(ShinkansenCorridorPending("tokyo", "layout")))
        // Every km was read from the operator-sourced table (decision 1480 §2).
        XCTAssertTrue(ShinkansenCorridorSpec.stations.allSatisfy { $0.kmCertainty == .verified })
        XCTAssertEqual(pending.count, 29)
        let sanyoOnly = ShinkansenCorridorPending.corridor.filter { item in
            ShinkansenCorridorSpec.station(id: item.scope).map { $0.tokaido == nil } ?? false
        }
        XCTAssertEqual(sanyoOnly.count, 15)
    }

    // MARK: - Checker

    func testTheCheckerFindsNothingInTheSpec() {
        XCTAssertEqual(ShinkansenCorridorChecker().problems(), [])
    }

    func testTheCheckerCatchesBrokenStations() {
        var checker = ShinkansenCorridorChecker()
        checker.stations[Self.stationIndex("shinagawa", in: checker)].tokaido?.code = "TK01"
        var problems = checker.problems()
        XCTAssertTrue(problems.contains(.duplicateCode("TK01")))
        XCTAssertTrue(problems.contains(.codeOutOfOrder("shinagawa")))

        checker = ShinkansenCorridorChecker()
        checker.stations[Self.stationIndex("kyoto", in: checker)].kana = "キョウト"
        XCTAssertTrue(checker.problems().contains(.notHiragana("kyoto")))

        checker = ShinkansenCorridorChecker()
        checker.stations[Self.stationIndex("mihara", in: checker)].zhName = " "
        XCTAssertTrue(checker.problems().contains(.emptyField("mihara")))

        checker = ShinkansenCorridorChecker()
        checker.stations.remove(at: Self.stationIndex("shin-fuji", in: checker))
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.countMismatch("stations 34")))
        XCTAssertTrue(problems.contains(.countMismatch("tokaidoshinkansen 16")))

        checker = ShinkansenCorridorChecker()
        checker.stations[Self.stationIndex("kakegawa", in: checker)].tokaido?.actualKmTenths = 1_600
        XCTAssertTrue(checker.problems().contains(.kmNotIncreasing("tokaidoshinkansen TK09")))

        checker = ShinkansenCorridorChecker()
        checker.stations[Self.stationIndex("hakata", in: checker)].sanyo?.actualKmTenths = 5_530
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.lineTotal("sanyoshinkansen")))
        XCTAssertTrue(problems.contains(.lineTotal("corridor")))

        checker = ShinkansenCorridorChecker()
        checker.stations[Self.stationIndex("kakegawa", in: checker)].region = .jpTokyo
        XCTAssertFalse(checker.problems().filter { if case .regionOrder = $0 { true } else { false } }.isEmpty)

        checker = ShinkansenCorridorChecker()
        checker.stations[Self.stationIndex("shin-kobe", in: checker)].tokaido = ShinkansenCorridorLineStop("TK18", operatingKmTenths: 6_000, actualKmTenths: 5_600)
        XCTAssertTrue(checker.problems().contains(.sharedStation("shin-osaka,shin-kobe")))
    }

    func testTheCheckerCatchesBrokenPortals() {
        // Shin-Kobe moved to jp-sanyo: Kansai's boundary is then Shin-Osaka
        // to Shin-Kobe, where no portal is, and the portal's sides disagree.
        var checker = ShinkansenCorridorChecker()
        checker.stations[Self.stationIndex("shin-kobe", in: checker)].region = .jpSanyo
        var problems = checker.problems()
        XCTAssertTrue(problems.contains(.portalMissing("shin-osaka|shin-kobe")))
        XCTAssertTrue(problems.contains(.portalBroken("portal-sanyo-kansai")))
        XCTAssertTrue(problems.contains(.portalCatalogMismatch("portal-sanyo-kansai")))

        // Shin-Iwakuni moved to jp-sanyo, as the brief had it.
        checker = ShinkansenCorridorChecker()
        checker.stations[Self.stationIndex("shin-iwakuni", in: checker)].region = .jpSanyo
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.portalMissing("shin-iwakuni|tokuyama")))
        XCTAssertTrue(problems.contains(.portalCatalogMismatch("portal-kanmon")))

        checker = ShinkansenCorridorChecker()
        checker.portals[2].westboundSpeedLimitKmh = 300
        XCTAssertTrue(checker.problems().contains(.portalCatalogMismatch("portal-sanyo-kansai")))

        checker = ShinkansenCorridorChecker()
        checker.portals[0].eastboundSpeedLimitKmh = 300
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.portalBroken("portal-tokaido-east")))
        XCTAssertTrue(problems.contains(.portalCatalogMismatch("portal-tokaido-east")))

        checker = ShinkansenCorridorChecker()
        checker.portals[1].line = .sanyo
        XCTAssertTrue(checker.problems().contains(.portalBroken("portal-tokaido-central")))

        checker = ShinkansenCorridorChecker()
        checker.portals.removeLast()
        problems = checker.problems()
        XCTAssertTrue(problems.contains(.portalMissing("hiroshima|shin-iwakuni")))
        XCTAssertFalse(problems.filter { if case .portalCatalogMismatch = $0 { true } else { false } }.isEmpty)

        // GameCore's catalog without the Kanmon portal.
        checker = ShinkansenCorridorChecker()
        checker.catalog.removeAll { $0.id == "portal-kanmon" }
        XCTAssertTrue(checker.problems().contains(.portalCatalogMismatch("portal-kanmon")))

        checker = ShinkansenCorridorChecker()
        checker.portals[1].tunnelJa = "米原トンネル"
        XCTAssertTrue(checker.problems().contains(.portalCatalogMismatch("portal-tokaido-central")))
    }

    func testTheCheckerCatchesBrokenLayouts() {
        var checker = ShinkansenCorridorChecker()
        checker.stations[Self.stationIndex("atami", in: checker)].layoutClass = .bespoke
        XCTAssertTrue(checker.problems().contains(.templateBroken("atami")))

        checker = ShinkansenCorridorChecker()
        checker.stations[Self.stationIndex("mihara", in: checker)].layout?.passTracks = 0
        XCTAssertTrue(checker.problems().contains(.layoutBroken("mihara")))

        checker = ShinkansenCorridorChecker()
        checker.stations[Self.stationIndex("hakata", in: checker)].layoutCertainty = .verified
        let found = checker.problems()
        XCTAssertTrue(found.contains(.layoutBroken("hakata")))
        XCTAssertTrue(found.contains(.pendingSettled("hakata|layout")))

        checker = ShinkansenCorridorChecker()
        checker.stations[Self.stationIndex("kyoto", in: checker)].layoutClass = nil
        XCTAssertTrue(checker.problems().contains(.layoutBroken("kyoto")))
    }

    func testTheCheckerCatchesBrokenServices() {
        var checker = ShinkansenCorridorChecker()
        checker.rules[Self.ruleIndex(.nozomi, in: checker)].optionalStops.append("kumamoto")
        XCTAssertTrue(checker.problems().contains(.serviceBroken("nozomi kumamoto")))

        checker = ShinkansenCorridorChecker()
        checker.rules[Self.ruleIndex(.mizuho, in: checker)].optionalStops.append("nagoya")
        XCTAssertTrue(checker.problems().contains(.serviceBroken("mizuho nagoya")))

        checker = ShinkansenCorridorChecker()
        checker.rules[Self.ruleIndex(.sakura, in: checker)].optionalStops.append("okayama")
        XCTAssertTrue(checker.problems().contains(.serviceBroken("sakura stops twice")))

        checker = ShinkansenCorridorChecker()
        checker.rules[Self.ruleIndex(.kodama, in: checker)].segments[0].formations = [.kyushuN700]
        XCTAssertTrue(checker.problems().contains(.formationBroken("kodama tokaido 8")))

        checker = ShinkansenCorridorChecker()
        checker.rules[Self.ruleIndex(.nozomi, in: checker)].segments[1].formations = [.kyushuN700]
        XCTAssertTrue(checker.problems().contains(.formationBroken("nozomi through")))

        checker = ShinkansenCorridorChecker()
        checker.rules[Self.ruleIndex(.hikari, in: checker)].segments[1].formations = [ShinkansenFormation("n700-8000", cars: 16)]
        XCTAssertTrue(checker.problems().contains(.formationBroken("hikari n700-8000")))

        checker = ShinkansenCorridorChecker()
        checker.rules[Self.ruleIndex(.kodama, in: checker)].requiredStops.removeAll { $0 == "atami" }
        XCTAssertTrue(checker.problems().contains(.serviceBroken("kodama all stops")))

        // Mizuho run from Nagoya over the Tokaido.
        checker = ShinkansenCorridorChecker()
        let mizuho = Self.ruleIndex(.mizuho, in: checker)
        checker.rules[mizuho].rangeStart = "nagoya"
        checker.rules[mizuho].requiredStops.insert("nagoya", at: 0)
        checker.rules[mizuho].segments.insert(
            ShinkansenServiceSegment(line: .tokaido, from: "nagoya", to: "shin-osaka", formations: [ShinkansenFormation(Map3DKyushuN700.key, cars: 16)]),
            at: 0
        )
        XCTAssertTrue(checker.problems().contains(.serviceBroken("mizuho kyushu")))

        checker = ShinkansenCorridorChecker()
        checker.rules[Self.ruleIndex(.nozomi, in: checker)].segments[1].from = "kyoto"
        XCTAssertTrue(checker.problems().contains(.serviceBroken("nozomi segments")))

        checker = ShinkansenCorridorChecker()
        checker.rules[Self.ruleIndex(.hikari, in: checker)].optionalStops.removeAll { $0 == "okayama" }
        XCTAssertTrue(checker.problems().contains(.serviceBroken("hikari ends")))

        checker = ShinkansenCorridorChecker()
        checker.rules[Self.ruleIndex(.nozomi, in: checker)].requiredStops.swapAt(1, 2)
        XCTAssertTrue(checker.problems().contains(.serviceBroken("nozomi order")))

        checker = ShinkansenCorridorChecker()
        checker.rules.reverse()
        XCTAssertFalse(checker.problems().filter { if case .countMismatch = $0 { true } else { false } }.isEmpty)
    }

    func testTheCheckerCatchesBrokenPlateauAndPending() {
        var checker = ShinkansenCorridorChecker()
        checker.plateau[1].railHeightCm = 700
        checker.plateau[1].isElevated = false
        XCTAssertTrue(checker.problems().contains(.plateauBroken("shinagawa")))

        checker = ShinkansenCorridorChecker()
        checker.plateau[5].trackNumbers = "13–17"
        XCTAssertTrue(checker.problems().contains(.plateauBroken("nagoya")))

        checker = ShinkansenCorridorChecker()
        checker.plateau[0].latitude = 1_000_000_000
        XCTAssertTrue(checker.problems().contains(.plateauBroken("tokyo")))

        checker = ShinkansenCorridorChecker()
        checker.stations[Self.stationIndex("kyoto", in: checker)].building = .plateau
        XCTAssertFalse(checker.problems().filter { if case .plateauBroken = $0 { true } else { false } }.isEmpty)

        checker = ShinkansenCorridorChecker()
        checker.pending.removeAll { $0 == ShinkansenCorridorPending("hakata", "layout") }
        XCTAssertTrue(checker.problems().contains(.pendingMissing("hakata|layout")))

        checker = ShinkansenCorridorChecker()
        checker.stations[Self.stationIndex("okayama", in: checker)].kmCertainty = .pendingVerification
        XCTAssertTrue(checker.problems().contains(.pendingMissing("okayama|km")))

        checker = ShinkansenCorridorChecker()
        checker.pending.removeAll { $0.scope == "portal-tokaido-central" }
        XCTAssertTrue(checker.problems().contains(.pendingMissing("portal-tokaido-central|tunnelSectionID")))

        checker = ShinkansenCorridorChecker()
        checker.pending.append(ShinkansenCorridorPending("tokyo", "layout"))
        XCTAssertTrue(checker.problems().contains(.pendingSettled("tokyo|layout")))
    }
}
