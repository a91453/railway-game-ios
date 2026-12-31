import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1481: ``SanyoPhase4WiringSpec`` and its checker
/// (``SanyoPhase4WiringChecker``) against the contract
/// (`tools/sanyo-map/sanyo_phase4_spec.json`), row by row and field by field.
final class SanyoPhase4WiringTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static let stationIDs = [
        "shin-kobe", "nishi-akashi", "himeji", "aioi", "okayama", "shin-kurashiki",
        "fukuyama", "shin-onomichi", "mihara", "higashi-hiroshima", "hiroshima", "shin-iwakuni",
    ]

    // MARK: - The contract, as JSON

    private struct Contract: Decodable {
        struct Baseline: Decodable {
            var year: Int
            var date: String
        }

        struct Portals: Decodable {
            var east: String
            var west: String
        }

        struct Shinkansen: Decodable {
            var id: String
            var operatorJA: String
            var nameJA: String
            var nameZH: String
            var nameEN: String
            var kmOrigin: String
            var tractionClass: String
            var maxKmh: Int
        }

        struct OtherCode: Decodable {
            var operatorJA: String
            var line: String
            var code: String
        }

        struct TrackNumber: Decodable {
            var number: Int
            var role: String
        }

        struct Reserved: Decodable {
            var platforms: Int
            var platformTracks: Int
        }

        struct Layout: Decodable {
            var form: String
            var platforms: Int
            var platformTracks: Int
            var passing: String
            var passingTracks: Int?
            var totalTracks: Int?
            var allTrainsStop: Bool
            var trackNumbers: [TrackNumber]
            var platformLengthM: Int?
            var maxCars: Int?
            var reserved: Reserved?
            var note: String
        }

        struct MinMax: Decodable {
            var min: Int
            var max: Int
        }

        struct Municipality: Decodable {
            var code: String
            var ja: String
        }

        struct Plateau: Decodable {
            var fiscalYears: [Int]
            var version: String?
            var lods: [String]
            var lod2: String
            var lod1AreaKm2: Double?
            var lod2AreaKm2: Double?
            var predates: String?
            var note: String
        }

        struct Mesh: Decodable {
            var station: String
            var extra: [String]
            var lat: Double
            var lon: Double
        }

        struct Risks: Decodable {
            var ja: String
            var zh: String
        }

        struct Station: Decodable {
            var id: String
            var ja: String
            var zh: String
            var en: String
            var kana: String
            var kmFromShinOsaka: Double
            var jrCodes: [String]
            var otherCodes: [OtherCode]
            var region: String
            var currentGameMap: String?
            var opened: String?
            var layout: Layout
            var daytimeDownTph: MinMax
            var extraTerminatingDownTph: Int
            var municipality: Municipality
            var plateau: Plateau?
            var mesh: Mesh?
            var tts: Risks
        }

        struct MeshRule: Decodable {
            var mustFetchWithinM: Double
        }

        struct Override: Decodable {
            var station: String
            var lang: String
            var writeAs: String
            var misreadings: [String]
        }

        struct Arrival: Decodable {
            var numbers: [Int]
            var cars: Int
        }

        struct Depot: Decodable {
            var id: String
            var ja: String
            var formerJA: String
            var parentJA: String
            var operatorJA: String
            var station: String
            var side: String
            var locationJA: String
            var inspectionTracks: Int
            var stablingTracks: Int
            var testTracks: Int
            var arrivalTracks: [Arrival]
            var assignsSets: Bool?
            var duties: [String]
            var access: String
        }

        struct Pattern: Decodable {
            var id: String
            var typeJA: String
            var from: String
            var to: String
            var shinOsakaMinute: Int?
            var trainNumber: String?
            var cars: Int
            var entersFromEast: Bool
            var exitsToWest: Bool
            var stops: [String]
            var note: String?
        }

        struct TractionClass: Decodable {
            var id: String
            var gaugeMm: Int?
            var loading: String?
            var current: String
            var volts: Int
            var hz: Int?
            var collection: String
            var guidance: String
        }

        struct Stock: Decodable {
            var series: String
            var nickname: String?
            var operatorJA: String
            var carsMin: Int?
            var carsMax: Int?
            var sharedBodyWith: String?
            var since: String?
        }

        struct Retired: Decodable {
            var series: String
            var date: String
        }

        struct Service: Decodable {
            var section: String
            var dayType: String
            var direction: String
            var tphMin: Int?
            var tphMax: Int?
            var headwayMin: Double?
            var trainsPerDay: Int?
        }

        struct Line: Decodable {
            var id: String
            var operatorJA: String
            var area: String
            var tractionClass: String
            var nameJA: String
            var nameZH: String
            var nameEN: String
            var lineSymbols: [String]
            var termini: [String]
            var lengthKm: Double?
            var stops: Int?
            var singleTrack: Bool
            var formation: MinMax?
            var stock: [Stock]
            var retired: [Retired]
            var service: [Service]
        }

        struct ThroughRun: Decodable {
            var lines: [String]
            var section: String
        }

        struct Forbidden: Decodable {
            var classes: [String]
            var reason: String
        }

        struct Milestone: Decodable {
            var id: String
            var date: String
            var status: String
            var subject: String
            var ja: String
            var zh: String
        }

        struct Pending: Decodable {
            var scope: String
            var field: String
            var resolveWhen: String
        }

        var version: Int
        var decision: Int
        var task: String
        var region: String
        var baseline: Baseline
        var portals: Portals
        var shinkansen: Shinkansen
        var stations: [Station]
        var meshRule: MeshRule
        var ttsOverrides: [Override]
        var depots: [Depot]
        var stoppingPatterns: [Pattern]
        var tractionClasses: [TractionClass]
        var regionalLines: [Line]
        var throughRunning: [ThroughRun]
        var forbiddenSharedTrack: [Forbidden]
        var milestones: [Milestone]
        var pending: [Pending]
    }

    private static func contract() throws -> Contract {
        let url = root.appendingPathComponent("tools/sanyo-map/sanyo_phase4_spec.json")
        return try JSONDecoder().decode(Contract.self, from: Data(contentsOf: url))
    }

    private static var stations: [SanyoPhase4Station] { SanyoPhase4WiringSpec.stations }

    private static func station(_ id: String) -> SanyoPhase4Station? { stations.first { $0.id == id } }

    // MARK: - Header

    func testTheHeaderAndTheShinkansenMatchTheContract() throws {
        let contract = try Self.contract()
        XCTAssertEqual(contract.version, 1)
        XCTAssertEqual(contract.decision, SanyoPhase4WiringSpec.decision)
        XCTAssertEqual(contract.task, "SANYO-PHASE4-WIRING-SPEC")
        XCTAssertEqual(contract.region, SanyoPhase4WiringSpec.region.rawValue)
        XCTAssertEqual(contract.baseline.year, SanyoPhase4WiringSpec.baselineYear)
        XCTAssertEqual(contract.baseline.date, SanyoPhase4WiringSpec.baselineDate)
        XCTAssertEqual(contract.portals.east, SanyoPhase4WiringSpec.eastPortal)
        XCTAssertEqual(contract.portals.west, SanyoPhase4WiringSpec.westPortal)
        XCTAssertEqual(contract.meshRule.mustFetchWithinM, SanyoPhase4WiringSpec.mustFetchWithinM)
        let shinkansen = contract.shinkansen
        XCTAssertEqual(shinkansen.id, SanyoPhase4WiringSpec.shinkansenID)
        XCTAssertEqual(shinkansen.operatorJA, SanyoPhase4WiringSpec.shinkansenOperatorJA)
        XCTAssertEqual(shinkansen.nameJA, SanyoPhase4WiringSpec.shinkansenNames.ja)
        XCTAssertEqual(shinkansen.nameZH, SanyoPhase4WiringSpec.shinkansenNames.zh)
        XCTAssertEqual(shinkansen.nameEN, SanyoPhase4WiringSpec.shinkansenNames.en)
        XCTAssertEqual(shinkansen.kmOrigin, SanyoPhase4WiringSpec.shinkansenKmOrigin)
        XCTAssertEqual(shinkansen.tractionClass, SanyoPhase4WiringSpec.shinkansenTraction.rawValue)
        XCTAssertEqual(shinkansen.maxKmh, SanyoPhase4WiringSpec.shinkansenMaxKmh)
        XCTAssertEqual(TrackGauge.ofRealLine(SanyoPhase4WiringSpec.shinkansenID), .shinkansen)
    }

    /// The two ends of the line are the border portals the game already has.
    func testThePortalsJoinTheRightMaps() throws {
        let east = try XCTUnwrap(BorderPortalCatalog.japan.first { $0.id == SanyoPhase4WiringSpec.eastPortal })
        let west = try XCTUnwrap(BorderPortalCatalog.japan.first { $0.id == SanyoPhase4WiringSpec.westPortal })
        XCTAssertTrue(east.connects(.jpSanyo, .jpKansai))
        XCTAssertTrue(west.connects(.fukuoka, .jpSanyo))
        XCTAssertTrue(east.systemIDs.contains("sanyoshinkansen"))
        XCTAssertTrue(west.systemIDs.contains("sanyoshinkansen"))
        XCTAssertEqual(Self.stations.first?.region, .jpKansai)
        XCTAssertEqual(Self.stations.last?.region, .fukuoka)
        XCTAssertEqual(Set(Self.stations.dropFirst().dropLast().map(\.region)), [.jpSanyo])
    }

    // MARK: - Stations

    func testTheTwelveStationsMatchTheContractRowByRow() throws {
        let contract = try Self.contract()
        XCTAssertEqual(contract.stations.map(\.id), Self.stationIDs)
        XCTAssertEqual(Self.stations.map(\.id), Self.stationIDs)
        for (json, station) in zip(contract.stations, Self.stations) {
            let at = station.id
            XCTAssertEqual(json.ja, station.ja, at)
            XCTAssertEqual(json.zh, station.zh, at)
            XCTAssertEqual(json.en, station.en, at)
            XCTAssertEqual(json.kana, station.kana, at)
            XCTAssertEqual(json.kmFromShinOsaka, station.km, at)
            XCTAssertEqual(json.jrCodes, station.jrCodes, at)
            XCTAssertEqual(json.otherCodes.map { "\($0.operatorJA)|\($0.line)|\($0.code)" }, station.otherCodes, at)
            XCTAssertEqual(json.region, station.region.rawValue, at)
            XCTAssertEqual(json.currentGameMap, station.currentGameMap, at)
            XCTAssertEqual(json.opened, station.opened, at)
            XCTAssertEqual(json.daytimeDownTph.min, station.tphMin, at)
            XCTAssertEqual(json.daytimeDownTph.max, station.tphMax, at)
            XCTAssertEqual(json.extraTerminatingDownTph, station.extraTerminatingTph, at)
            XCTAssertEqual(json.municipality.code, station.municipalityCode, at)
            XCTAssertEqual(json.municipality.ja, station.municipalityJA, at)
            XCTAssertEqual(json.tts.ja, station.ttsJA.rawValue, at)
            XCTAssertEqual(json.tts.zh, station.ttsZH.rawValue, at)

            let layout = station.layout
            XCTAssertEqual(json.layout.form, layout.form.rawValue, at)
            XCTAssertEqual(json.layout.platforms, layout.platforms, at)
            XCTAssertEqual(json.layout.platformTracks, layout.platformTracks, at)
            XCTAssertEqual(json.layout.passing, layout.passing.rawValue, at)
            XCTAssertEqual(json.layout.passingTracks, layout.passingTracks, at)
            XCTAssertEqual(json.layout.totalTracks, layout.totalTracks, at)
            XCTAssertEqual(json.layout.allTrainsStop, layout.allTrainsStop, at)
            XCTAssertEqual(json.layout.trackNumbers.map(\.number), layout.trackNumbers.map(\.number), at)
            XCTAssertEqual(json.layout.trackNumbers.map(\.role), layout.trackNumbers.map(\.role), at)
            XCTAssertEqual(json.layout.platformLengthM, layout.platformLengthM, at)
            XCTAssertEqual(json.layout.maxCars, layout.maxCars, at)
            XCTAssertEqual(json.layout.reserved?.platforms, layout.reservedPlatforms, at)
            XCTAssertEqual(json.layout.reserved?.platformTracks, layout.reservedPlatformTracks, at)

            XCTAssertEqual(json.plateau == nil, station.plateau == nil, at)
            if let plateau = json.plateau, let swift = station.plateau {
                XCTAssertEqual(plateau.fiscalYears, swift.fiscalYears, at)
                XCTAssertEqual(plateau.version, swift.version, at)
                XCTAssertEqual(plateau.lods, swift.lods, at)
                XCTAssertEqual(plateau.lod2 == "present", swift.lod2Confirmed, at)
                XCTAssertEqual(plateau.lod1AreaKm2, swift.lod1AreaKm2, at)
                XCTAssertEqual(plateau.lod2AreaKm2, swift.lod2AreaKm2, at)
                XCTAssertEqual(plateau.predates, swift.predates, at)
            }
            XCTAssertEqual(json.mesh == nil, station.mesh == nil, at)
            if let mesh = json.mesh, let swift = station.mesh {
                XCTAssertEqual(mesh.station, swift.station, at)
                XCTAssertEqual(mesh.extra, swift.extra, at)
                XCTAssertEqual(mesh.lat, swift.lat, at)
                XCTAssertEqual(mesh.lon, swift.lon, at)
            }
        }
    }

    func testKilometresRiseStrictly() {
        let kms = Self.stations.map(\.km)
        XCTAssertEqual(kms.count, 12)
        for (a, b) in zip(kms, kms.dropFirst()) {
            XCTAssertLessThan(a, b)
        }
        XCTAssertEqual(kms.first, 32.6)
        XCTAssertEqual(kms.last, 350.0)
    }

    func testLayoutsAndWhoStopsEverywhere() {
        let allStop = Self.stations.filter(\.layout.allTrainsStop).map(\.id)
        XCTAssertEqual(allStop, ["shin-kobe", "okayama", "hiroshima"])
        for id in allStop {
            XCTAssertEqual(Self.station(id)?.layout.passing, .absent, id)
            XCTAssertEqual(Self.station(id)?.layout.passingTracks, 0, id)
        }
        XCTAssertEqual(Self.station("himeji")?.layout.totalTracks, 5)
        XCTAssertEqual(Self.station("himeji")?.layout.trackNumbers.map(\.number), [11, 12, 13])
        XCTAssertEqual(Self.station("okayama")?.layout.trackNumbers.filter { $0.role == "本線" }.map(\.number), [22, 23])
        XCTAssertEqual(Self.station("hiroshima")?.layout.reservedPlatforms, 4)
        XCTAssertEqual(Self.station("hiroshima")?.layout.reservedPlatformTracks, 6)
        XCTAssertEqual(Self.station("fukuyama")?.layout.platformLengthM, 410)
        XCTAssertEqual(Self.station("shin-iwakuni")?.opened, "1975-03-10")
    }

    /// Mihara's through tracks stay open until someone looks.
    func testMiharaThroughTracksArePending() throws {
        let mihara = try XCTUnwrap(Self.station("mihara"))
        XCTAssertEqual(mihara.layout.passing, .uncertain)
        XCTAssertNil(mihara.layout.passingTracks)
        XCTAssertNil(mihara.layout.totalTracks)
        XCTAssertFalse(mihara.layout.allTrainsStop)
        XCTAssertTrue(SanyoPhase4WiringSpec.pending.contains { $0.scope == "station:mihara" && $0.field == "layout.passing" })
        XCTAssertEqual(Self.stations.filter { $0.layout.passing == .uncertain }.map(\.id), ["mihara"])
    }

    // MARK: - Voice

    func testVoiceOverridesMatchTheContract() throws {
        let contract = try Self.contract()
        let overrides = SanyoPhase4WiringSpec.voiceOverrides
        XCTAssertEqual(contract.ttsOverrides.count, overrides.count)
        for (json, entry) in zip(contract.ttsOverrides, overrides) {
            XCTAssertEqual(json.station, entry.station)
            XCTAssertEqual(json.lang, entry.language.rawValue)
            XCTAssertEqual(json.writeAs, entry.writeAs)
            XCTAssertEqual(json.misreadings, entry.misreadings)
        }
        XCTAssertEqual(Self.stations.filter { $0.ttsJA == .high }.map(\.id), ["aioi", "shin-onomichi"])
        XCTAssertEqual(Self.stations.filter { $0.ttsJA == .medium }.map(\.id), ["shin-kobe", "nishi-akashi", "shin-iwakuni"])
        XCTAssertEqual(Self.stations.filter { $0.ttsZH != .low }.map(\.id), ["aioi"])
        XCTAssertEqual(Self.station("aioi")?.writtenTextJa, "あいおい")
        XCTAssertEqual(Self.station("okayama")?.writtenTextJa, "岡山")
        XCTAssertEqual(Self.station("higashi-hiroshima")?.en, "Higashi-Hiroshima")
    }

    // MARK: - Depots

    func testTheTwoDepotsMatchTheContract() throws {
        let contract = try Self.contract()
        let depots = SanyoPhase4WiringSpec.depots
        XCTAssertEqual(contract.depots.map(\.id), ["okayama", "hiroshima"])
        XCTAssertEqual(depots.map(\.id), ["okayama", "hiroshima"])
        for (json, depot) in zip(contract.depots, depots) {
            let at = depot.id
            XCTAssertEqual(json.ja, depot.ja, at)
            XCTAssertEqual(json.formerJA, depot.formerJA, at)
            XCTAssertEqual(json.parentJA, depot.parentJA, at)
            XCTAssertEqual(json.operatorJA, depot.operatorJA, at)
            XCTAssertEqual(json.station, depot.station, at)
            XCTAssertEqual(json.side, depot.side.rawValue, at)
            XCTAssertEqual(json.locationJA, depot.locationJA, at)
            XCTAssertEqual(json.inspectionTracks, depot.inspectionTracks, at)
            XCTAssertEqual(json.stablingTracks, depot.stablingTracks, at)
            XCTAssertEqual(json.testTracks, depot.testTracks, at)
            XCTAssertEqual(json.arrivalTracks.map(\.numbers), depot.arrivalTracks.map(\.numbers), at)
            XCTAssertEqual(json.arrivalTracks.map(\.cars), depot.arrivalTracks.map(\.cars), at)
            XCTAssertEqual(json.assignsSets, depot.assignsSets, at)
            XCTAssertEqual(json.duties, depot.duties, at)
            XCTAssertEqual(json.access, depot.access, at)
        }
        XCTAssertEqual(depots[0].stablingTracks, 14)
        XCTAssertEqual(depots[0].assignsSets, false)
        XCTAssertEqual(depots[1].arrivalTrackCount, 9)
        XCTAssertEqual(depots[1].arrivalTracks.filter { $0.cars == 16 }.flatMap(\.numbers), [18, 19, 20])
        XCTAssertEqual(depots[1].testTracks, 1)
    }

    // MARK: - Stopping patterns

    func testTheSixPatternsMatchTheContract() throws {
        let contract = try Self.contract()
        let patterns = SanyoPhase4WiringSpec.stoppingPatterns
        let ids = ["nozomiHakataA", "nozomiHakataB", "nozomiHiroshima", "sakura", "hikariOkayama", "kodamaSanyo"]
        XCTAssertEqual(contract.stoppingPatterns.map(\.id), ids)
        XCTAssertEqual(patterns.map(\.id), ids)
        for (json, pattern) in zip(contract.stoppingPatterns, patterns) {
            let at = pattern.id
            XCTAssertEqual(json.typeJA, pattern.typeJA, at)
            XCTAssertEqual(json.from, pattern.from, at)
            XCTAssertEqual(json.to, pattern.to, at)
            XCTAssertEqual(json.shinOsakaMinute, pattern.shinOsakaMinute, at)
            XCTAssertEqual(json.trainNumber, pattern.trainNumber, at)
            XCTAssertEqual(json.cars, pattern.cars, at)
            XCTAssertEqual(json.entersFromEast, pattern.entersFromEast, at)
            XCTAssertEqual(json.exitsToWest, pattern.exitsToWest, at)
            XCTAssertEqual(json.stops, pattern.stops, at)
            XCTAssertEqual(json.note, pattern.note, at)
            XCTAssertTrue(Set(pattern.stops).isSubset(of: Set(Self.stationIDs)), at)
        }
    }

    func testEveryPatternStopsWhereEveryTrainMust() throws {
        let checker = SanyoPhase4WiringChecker()
        for pattern in SanyoPhase4WiringSpec.stoppingPatterns {
            let span = try XCTUnwrap(checker.span(of: pattern), pattern.id)
            for index in span where Self.stations[index].layout.allTrainsStop {
                XCTAssertTrue(pattern.stops.contains(Self.stations[index].id), "\(pattern.id) at \(Self.stations[index].id)")
            }
        }
        let kodama = try XCTUnwrap(SanyoPhase4WiringSpec.stoppingPatterns.first { $0.id == SanyoPhase4WiringSpec.allStationsPattern })
        XCTAssertEqual(kodama.stops, Array(Self.stationIDs[4...]))
        XCTAssertEqual(checker.terminating(at: "hiroshima").map(\.id), ["nozomiHiroshima"])
        XCTAssertEqual(checker.terminating(at: "okayama").map(\.id), ["hikariOkayama"])
        XCTAssertEqual(checker.originating(at: "okayama").map(\.id), ["kodamaSanyo"])
    }

    // MARK: - Traction

    func testTheFiveClassesMatchTheContract() throws {
        let contract = try Self.contract()
        XCTAssertEqual(contract.tractionClasses.map(\.id), SanyoPhase4TractionClass.allCases.map(\.rawValue))
        for (json, traction) in zip(contract.tractionClasses, SanyoPhase4TractionClass.allCases) {
            let at = traction.rawValue
            XCTAssertEqual(json.gaugeMm, traction.gaugeMm, at)
            XCTAssertEqual(json.loading, traction.loading?.rawValue, at)
            XCTAssertEqual(json.current, traction.isAC ? "AC" : "DC", at)
            XCTAssertEqual(json.volts, traction.volts, at)
            XCTAssertEqual(json.hz, traction.hz, at)
            XCTAssertEqual(json.collection, traction.collection.rawValue, at)
            XCTAssertEqual(json.guidance, traction.guidance.rawValue, at)
        }
    }

    /// The three pairs a check of the rail gauge alone would let through.
    func testSharedTrackGuards() throws {
        let contract = try Self.contract()
        // Hiroden's 1,435 mm at 600 V DC against the Shinkansen's 1,435 mm at
        // 25 kV AC: the same rails, never the same track.
        let hiroden = SanyoPhase4TractionClass.standardDC600
        XCTAssertEqual(hiroden.trackGauge?.rails, SanyoPhase4TractionClass.shinkansen.trackGauge?.rails)
        XCTAssertFalse(hiroden.canShareTrack(with: .shinkansen))
        XCTAssertTrue(hiroden.isGaugeOnlyBlindSpot(with: .shinkansen))
        XCTAssertEqual(hiroden.mismatches(with: .shinkansen), [.loading, .current, .voltage, .frequency])
        // Okaden's 1,067 mm at 600 V against JR's 1,067 mm at 1,500 V.
        let okaden = SanyoPhase4TractionClass.capeDC600
        XCTAssertEqual(okaden.trackGauge, SanyoPhase4TractionClass.capeDC1500.trackGauge)
        XCTAssertEqual(okaden.mismatches(with: .capeDC1500), [.voltage])
        XCTAssertTrue(okaden.isGaugeOnlyBlindSpot(with: .capeDC1500))
        // The Astram Line has no rails at all.
        let astram = SanyoPhase4TractionClass.rubberDC750
        XCTAssertNil(astram.trackGauge)
        XCTAssertNil(astram.gaugeMm)
        for steel in SanyoPhase4TractionClass.allCases where steel != astram {
            XCTAssertTrue(astram.mismatches(with: steel).contains(.guidance), steel.rawValue)
            XCTAssertFalse(astram.canShareTrack(with: steel), steel.rawValue)
            XCTAssertTrue(SanyoPhase4WiringSpec.forbiddenSharedTrack.contains { Set([$0.a, $0.b]) == Set([astram, steel]) }, steel.rawValue)
        }
        // Different gauges need no listing; the listed pairs are exactly the
        // blind spots.
        XCTAssertFalse(hiroden.isGaugeOnlyBlindSpot(with: .capeDC600))
        var blind: Set<Set<SanyoPhase4TractionClass>> = []
        for a in SanyoPhase4TractionClass.allCases {
            for b in SanyoPhase4TractionClass.allCases where a.isGaugeOnlyBlindSpot(with: b) {
                blind.insert([a, b])
            }
        }
        XCTAssertEqual(blind, Set(SanyoPhase4WiringSpec.forbiddenSharedTrack.map { Set([$0.a, $0.b]) }))
        XCTAssertEqual(contract.forbiddenSharedTrack.map(\.classes), SanyoPhase4WiringSpec.forbiddenSharedTrack.map { [$0.a.rawValue, $0.b.rawValue] })
        XCTAssertEqual(contract.forbiddenSharedTrack.map(\.reason), SanyoPhase4WiringSpec.forbiddenSharedTrack.map(\.reason))
    }

    // MARK: - Regional lines

    func testTheElevenLinesMatchTheContract() throws {
        let contract = try Self.contract()
        let lines = SanyoPhase4WiringSpec.regionalLines
        XCTAssertEqual(contract.regionalLines.count, 11)
        XCTAssertEqual(contract.regionalLines.map(\.id), lines.map(\.id))
        for (json, line) in zip(contract.regionalLines, lines) {
            let at = line.id
            XCTAssertEqual(json.operatorJA, line.operatorJA, at)
            XCTAssertEqual(json.area, line.area.rawValue, at)
            XCTAssertEqual(json.tractionClass, line.traction.rawValue, at)
            XCTAssertEqual(json.nameJA, line.nameJA, at)
            XCTAssertEqual(json.nameZH, line.nameZH, at)
            XCTAssertEqual(json.nameEN, line.nameEN, at)
            XCTAssertEqual(json.lineSymbols, line.lineSymbols, at)
            XCTAssertEqual(json.termini, line.termini, at)
            XCTAssertEqual(json.lengthKm, line.lengthKm, at)
            XCTAssertEqual(json.stops, line.stops, at)
            XCTAssertEqual(json.singleTrack, line.singleTrack, at)
            XCTAssertEqual(json.formation?.min, line.formationMin, at)
            XCTAssertEqual(json.formation?.max, line.formationMax, at)
            XCTAssertEqual(json.stock.map(\.series), line.stock.map(\.series), at)
            XCTAssertEqual(json.stock.map(\.nickname), line.stock.map(\.nickname), at)
            XCTAssertEqual(json.stock.map(\.operatorJA), line.stock.map(\.operatorJA), at)
            XCTAssertEqual(json.stock.map(\.carsMin), line.stock.map(\.carsMin), at)
            XCTAssertEqual(json.stock.map(\.carsMax), line.stock.map(\.carsMax), at)
            XCTAssertEqual(json.stock.map(\.sharedBodyWith), line.stock.map(\.sharedBodyWith), at)
            XCTAssertEqual(json.stock.map(\.since), line.stock.map(\.since), at)
            XCTAssertEqual(json.retired.map(\.series), line.retired.map(\.series), at)
            XCTAssertEqual(json.retired.map(\.date), line.retired.map(\.date), at)
            XCTAssertEqual(json.service.map(\.section), line.service.map(\.section), at)
            XCTAssertEqual(json.service.map(\.dayType), line.service.map(\.dayType.rawValue), at)
            XCTAssertEqual(json.service.map(\.direction), line.service.map(\.direction.rawValue), at)
            XCTAssertEqual(json.service.map(\.tphMin), line.service.map(\.tphMin), at)
            XCTAssertEqual(json.service.map(\.tphMax), line.service.map(\.tphMax), at)
            XCTAssertEqual(json.service.map(\.headwayMin), line.service.map(\.headwayMin), at)
            XCTAssertEqual(json.service.map(\.trainsPerDay), line.service.map(\.trainsPerDay), at)
        }
        let byClass = Dictionary(grouping: lines, by: \.traction).mapValues { $0.map(\.id) }
        XCTAssertEqual(byClass[.capeDC1500]?.count, 6)
        XCTAssertEqual(byClass[.capeDC600], ["okaden:higashiyama", "okaden:seikibashi"])
        XCTAssertEqual(byClass[.standardDC600], ["hiroden:city", "hiroden:miyajima"])
        XCTAssertEqual(byClass[.rubberDC750], ["astram:1"])
        XCTAssertNil(byClass[.shinkansen])
    }

    func testThroughRunningStaysInOneClass() throws {
        let contract = try Self.contract()
        let runs = SanyoPhase4WiringSpec.throughRunning
        XCTAssertEqual(contract.throughRunning.map(\.lines), runs.map { [$0.lineA, $0.lineB] })
        XCTAssertEqual(contract.throughRunning.map(\.section), runs.map(\.section))
        let byID = Dictionary(uniqueKeysWithValues: SanyoPhase4WiringSpec.regionalLines.map { ($0.id, $0) })
        for run in runs {
            let a = try XCTUnwrap(byID[run.lineA], run.lineA)
            let b = try XCTUnwrap(byID[run.lineB], run.lineB)
            XCTAssertEqual(a.traction, b.traction, "\(a.id)↔\(b.id)")
        }
    }

    /// The game's gauge table: JR West already known, the trams not yet,
    /// the guideway never.
    func testGameGaugeRegistrations() {
        for line in SanyoPhase4WiringSpec.regionalLines {
            switch line.system {
            case "jrwest": XCTAssertEqual(TrackGauge.ofRealLine(line.id), .cape, line.id)
            case "okaden", "hiroden", "astram": XCTAssertNil(TrackGauge.ofRealLine(line.id), line.id)
            default: XCTFail("unexpected system \(line.system)")
            }
        }
        XCTAssertTrue(SanyoPhase4WiringSpec.pending.contains { $0.scope == "game" && $0.field == "TrackGauge.ofRealLine" })
        XCTAssertTrue(SanyoPhase4WiringSpec.pending.contains { $0.scope == "game" && $0.field == "guideway" })
    }

    // MARK: - Milestones

    func testTheFourMilestonesMatchTheContract() throws {
        let contract = try Self.contract()
        let milestones = SanyoPhase4WiringSpec.milestones
        XCTAssertEqual(contract.milestones.map(\.id), milestones.map(\.id))
        for (json, milestone) in zip(contract.milestones, milestones) {
            let at = milestone.id
            XCTAssertEqual(json.date, milestone.date, at)
            XCTAssertEqual(json.status, milestone.status.rawValue, at)
            XCTAssertEqual(json.subject, milestone.subject, at)
            XCTAssertEqual(json.ja, milestone.ja, at)
            XCTAssertEqual(json.zh, milestone.zh, at)
        }
        XCTAssertEqual(milestones.map(\.date), ["2025-03-24", "2025-08-03", "2026-03-28", "2027-03"])
        XCTAssertEqual(milestones.map(\.isInBaseline), [true, true, true, false])
        XCTAssertEqual(milestones.filter { $0.status == .planned }.map(\.id), ["okaden-station-plaza"])
    }

    // MARK: - PLATEAU and grid squares

    func testGridSquares() throws {
        var counts: [String: Int] = [:]
        for station in Self.stations {
            guard let mesh = station.mesh else { continue }
            counts[station.id] = mesh.cells.count
            XCTAssertEqual(SanyoPhase4Mesh.code(lat: mesh.lat, lon: mesh.lon), mesh.station, station.id)
            let required = SanyoPhase4Mesh.required(lat: mesh.lat, lon: mesh.lon, withinM: SanyoPhase4WiringSpec.mustFetchWithinM)
            XCTAssertTrue(Set(required).isSubset(of: Set(mesh.cells)), station.id)
            for cell in mesh.extra {
                XCTAssertTrue(SanyoPhase4Mesh.areNeighbours(cell, mesh.station), "\(station.id) \(cell)")
            }
        }
        XCTAssertEqual(counts, ["shin-kobe": 1, "himeji": 3, "okayama": 2, "fukuyama": 2, "hiroshima": 4])
        XCTAssertEqual(counts.values.reduce(0, +), 12)
        // Okayama is 27 m from its square's north edge, Fukuyama 70 m from
        // its east edge, Hiroshima near its south-west corner.
        XCTAssertLessThan(SanyoPhase4Mesh.edgeDistancesM(lat: 34.66642, lon: 133.91811).north, 30)
        XCTAssertLessThan(SanyoPhase4Mesh.edgeDistancesM(lat: 34.48905, lon: 133.36173).east, 75)
        XCTAssertEqual(
            Set(SanyoPhase4Mesh.required(lat: 34.40021, lon: 132.47557, withinM: 100)), ["51324388", "51324378", "51324387", "51324377"]
        )
        XCTAssertEqual(SanyoPhase4Mesh.required(lat: 34.70463, lon: 135.19577, withinM: 100), ["52350145"])
        let okayama = try XCTUnwrap(SanyoPhase4Mesh.indices(of: "51337793"))
        let north = try XCTUnwrap(SanyoPhase4Mesh.indices(of: "52330703"))
        XCTAssertEqual(north.row, okayama.row + 1)
        XCTAssertEqual(north.column, okayama.column)
        XCTAssertNil(SanyoPhase4Mesh.indices(of: "5133779"))
    }

    func testPlateauFlags() throws {
        let hiroshima = try XCTUnwrap(Self.station("hiroshima")?.plateau)
        XCTAssertEqual(hiroshima.predates, "hiroshima-minamoa")
        XCTAssertEqual(hiroshima.lod2AreaKm2, 1.5)
        XCTAssertTrue(hiroshima.lods.contains("LOD3"))
        XCTAssertEqual(Self.station("himeji")?.plateau?.version, "v4")
        let pendingLOD2 = Self.stations.filter { $0.plateau.map { !$0.lod2Confirmed } ?? false }.map(\.id)
        XCTAssertEqual(pendingLOD2, ["okayama", "shin-kurashiki", "fukuyama"])
        let noPlateau = Self.stations.filter { $0.plateau == nil }.map(\.id)
        XCTAssertEqual(noPlateau, ["shin-kobe", "nishi-akashi", "aioi", "shin-onomichi", "mihara", "higashi-hiroshima", "shin-iwakuni"])
    }

    // MARK: - Pending

    func testPendingMatchesTheContract() throws {
        let contract = try Self.contract()
        let pending = SanyoPhase4WiringSpec.pending
        XCTAssertEqual(contract.pending.map(\.scope), pending.map(\.scope))
        XCTAssertEqual(contract.pending.map(\.field), pending.map(\.field))
        XCTAssertEqual(contract.pending.map(\.resolveWhen), pending.map(\.resolveWhen))
    }

    // MARK: - Checker

    func testTheShippedTablesAreClean() {
        XCTAssertEqual(SanyoPhase4WiringChecker().problems(), [])
    }

    func testTheCheckerCatchesBreakage() {
        func problems(_ change: (inout SanyoPhase4WiringChecker) -> Void) -> [SanyoPhase4WiringProblem] {
            var checker = SanyoPhase4WiringChecker()
            change(&checker)
            return checker.problems()
        }
        // Kilometres out of order.
        XCTAssertTrue(problems { $0.stations[7].km = 200 }.contains(.kilometres("fukuyama→shin-onomichi")))
        // A train passing a station with no through track.
        XCTAssertTrue(problems { $0.patterns[1].stops.removeAll { $0 == "okayama" } }.contains(.allStopSkipped("nozomiHakataB", "okayama")))
        // A stop off the line.
        XCTAssertTrue(problems { $0.patterns[3].stops.append("kokura") }.contains(.pattern("sakura")))
        // Mihara counted before anyone looked.
        XCTAssertTrue(problems { $0.stations[8].layout.passingTracks = 2 }.contains(.layout("mihara")))
        XCTAssertTrue(problems { $0.pending.removeAll { $0.scope == "station:mihara" } }.contains(.pendingMissing("station:mihara|layout.passing")))
        // Hiroden running onto the Shinkansen's track, Okaden onto JR's,
        // the Astram Line onto rails.
        let shared: [(String, String)] = [
            ("hiroden:city", "jrwest:sanyo-hiroshima"), ("okaden:higashiyama", "jrwest:sanyo-okayama"), ("astram:1", "hiroden:city"),
        ]
        for (a, b) in shared {
            XCTAssertTrue(problems { $0.throughRunning.append(.init(lineA: a, lineB: b, section: "x")) }.contains(.throughRun(a, b)), "\(a)↔\(b)")
        }
        // A blind spot no longer listed.
        XCTAssertTrue(problems { $0.forbidden.removeFirst() }.contains(.forbiddenUnlisted("shinkansen-ac25000-60hz-overhead", "standard-dc600-overhead")))
        // A voice override dropped.
        XCTAssertTrue(problems { $0.voiceOverrides.removeAll { $0.language == .zh } }.contains(.voice("zh|aioi")))
        // A depot gone where trains turn.
        XCTAssertTrue(problems { $0.depots.removeLast() }.contains(.depot("none at hiroshima")))
        // A grid square within 100 m left out.
        XCTAssertTrue(problems { $0.stations[4].mesh?.extra = [] }.contains(.mesh("okayama")))
        // A planned milestone in the 2026 map.
        XCTAssertTrue(problems { $0.milestones[3].status = .opened }.contains(.milestone("okaden-station-plaza")))
        // The guideway laid as rails.
        XCTAssertTrue(problems { $0.regionalLines[10].traction = .standardDC600 }.contains(.traction("astram:1")))
        XCTAssertTrue(problems { $0.regionalLines[8].traction = .shinkansen }.contains(.traction("hiroden:city")))
        // A station's English name without its hyphen.
        XCTAssertTrue(problems { $0.stations[9].en = "Higashihiroshima" }.contains(.englishHyphen("higashi-hiroshima")))
    }
}
