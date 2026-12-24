import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1387: the South-Link Line's fourteen points, its single and
/// double stretches, the 枋野 signal station, the meet rules of its single
/// track, its platforms and its two junctions (``TaiwanSouthLinkSpec``,
/// ``SouthLinkPassingValidator``). The runs named by train number carry the
/// times of decision 1367's weekday timetable (2026-10-19). The platform
/// lengths and the EMU3000 verdicts are decision 1402's.
final class TaiwanSouthLinkSpecTests: XCTestCase {
    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    /// 411 calls at 金崙 with twelve cars: decision 1402's 240 m is 4 m short.
    private static let jinlun411 = SouthLinkIssue.platformTooShort(
        train: "411", station: "金崙", requiredMetres: 244, plannedMetres: 240)

    private func call(_ name: String, _ arrSec: Int, _ depSec: Int, _ stop: Bool) -> SouthLinkStopTime {
        SouthLinkStopTime(name: name, arrSec: arrSec, depSec: depSec, stop: stop)
    }

    /// 162 次, EMU3000, 臺東 05:52 → 枋寮.
    private var train162: SouthLinkRun {
        SouthLinkRun(train: "162", stops: [
            call("臺東", 21_120, 21_120, true), call("康樂", 21_329, 21_329, false),
            call("知本", 21_660, 21_720, true), call("太麻里", 22_260, 22_320, true),
            call("金崙", 22_742, 22_742, false), call("瀧溪", 23_067, 23_067, false),
            call("大武", 23_520, 23_580, true), call("枋野", 24_569, 24_569, false),
            call("枋山", 24_862, 24_862, false), call("內獅", 25_066, 25_066, false),
            call("加祿", 25_215, 25_215, false), call("枋寮", 25_440, 25_500, true),
        ], consist: .emu3000)
    }

    /// 411 次, EMU3000, 枋寮 → 臺東.
    private var train411: SouthLinkRun {
        SouthLinkRun(train: "411", stops: [
            call("枋寮", 22_980, 23_040, true), call("加祿", 23_251, 23_251, false),
            call("內獅", 23_390, 23_390, false), call("枋山", 23_580, 23_580, false),
            call("枋野", 23_854, 23_854, false), call("大武", 24_780, 24_840, true),
            call("瀧溪", 25_311, 25_311, false), call("金崙", 25_650, 25_710, true),
            call("太麻里", 26_220, 26_280, true), call("知本", 26_880, 26_940, true),
            call("康樂", 27_344, 27_344, false), call("臺東", 27_600, 27_780, true),
        ], consist: .emu3000)
    }

    /// 3303 次, 區間車, 枋寮 → 加祿 (a short turn).
    private var train3303: SouthLinkRun {
        SouthLinkRun(train: "3303", stops: [call("枋寮", 24_180, 24_330, true), call("加祿", 24_720, 24_720, true)])
    }

    /// 402 次, 普悠瑪, 臺東 → 知本 (a short turn).
    private var train402: SouthLinkRun {
        SouthLinkRun(train: "402", stops: [
            call("臺東", 36_600, 37_080, true), call("康樂", 37_380, 37_440, true), call("知本", 37_800, 37_800, true),
        ])
    }

    func testFourteenPointsInOrderWithThreeSignalPoints() {
        XCTAssertEqual(TaiwanSouthLinkSpec.locations.map(\.name), [
            "枋寮", "加祿", "內獅", "枋山", "枋野", "中央號誌", "古莊號誌",
            "大武", "瀧溪", "金崙", "太麻里", "知本", "康樂", "臺東",
        ])
        XCTAssertEqual(Set(TaiwanSouthLinkSpec.locations.map(\.name)).count, 14)
        XCTAssertEqual(TaiwanSouthLinkSpec.timetableStations, [
            "枋寮", "加祿", "內獅", "枋山", "枋野", "大武", "瀧溪", "金崙", "太麻里", "知本", "康樂", "臺東",
        ])
        XCTAssertEqual(TaiwanSouthLinkSpec.passengerStations.count, 11)
        XCTAssertFalse(TaiwanSouthLinkSpec.passengerStations.contains("枋野"))
        XCTAssertEqual(TaiwanSouthLinkSpec.locations.filter(\.isSignalOnly).map(\.name), ["枋野", "中央號誌", "古莊號誌"])
        XCTAssertEqual(TaiwanSouthLinkSpec.location(named: "枋野")?.allowsPassengerStop, false)
        XCTAssertEqual(TaiwanSouthLinkSpec.location(named: "枋野")?.code, "5170")
        XCTAssertEqual(TaiwanSouthLinkSpec.location(named: "臺東")?.code, "6000")

        let metres = TaiwanSouthLinkSpec.locations.compactMap(\.metresFromFangliao)
        XCTAssertEqual(metres.count, 12)
        XCTAssertEqual(metres.first, 0)
        XCTAssertEqual(metres.last, 98_080)
        XCTAssertEqual(metres, metres.sorted())
        XCTAssertEqual(Set(metres).count, metres.count)
    }

    func testStretchesChainElectrifiedWithOneDoubleStretch() {
        let segments = TaiwanSouthLinkSpec.segments
        XCTAssertEqual(segments.count, 13)
        XCTAssertEqual(segments.first?.from, "枋寮")
        XCTAssertEqual(segments.last?.to, "臺東")
        for (west, east) in zip(segments, segments.dropFirst()) {
            XCTAssertEqual(west.to, east.from)
        }
        XCTAssertTrue(segments.allSatisfy(\.electrified))
        XCTAssertTrue(segments.allSatisfy { $0.tracks == 1 || $0.tracks == 2 })
        let double = segments.filter(\.isDoubleTrack)
        XCTAssertEqual(double.map(\.from), ["中央號誌"])
        XCTAssertEqual(double.map(\.to), ["古莊號誌"])
    }

    func testLoopsAndBlocks() {
        XCTAssertEqual(TaiwanSouthLinkSpec.passingLoopStations, [
            "枋寮", "加祿", "枋山", "枋野", "大武", "瀧溪", "金崙", "太麻里", "知本", "康樂", "臺東",
        ])
        for place in TaiwanSouthLinkSpec.locations where place.hasPassingLoop {
            XCTAssertTrue((place.passingTracks ?? 2) >= 2, place.name)
        }
        XCTAssertEqual(TaiwanSouthLinkSpec.location(named: "內獅")?.passingTracks, 1)
        XCTAssertEqual(TaiwanSouthLinkSpec.location(named: "內獅")?.hasPassingLoop, false)

        let blocks = TaiwanSouthLinkSpec.blocks
        XCTAssertEqual(blocks.count, 10)
        XCTAssertEqual(blocks.first { $0.from == "加祿" }?.via, ["內獅"])
        XCTAssertEqual(blocks.first { $0.from == "加祿" }?.to, "枋山")
        let double = blocks.filter(\.containsDoubleTrack)
        XCTAssertEqual(double, [
            SouthLinkBlock(from: "枋野", to: "大武", via: ["中央號誌", "古莊號誌"], containsDoubleTrack: true),
        ])
    }

    func testFangyeRefusesPassengerStops() {
        XCTAssertEqual(SouthLinkPassingValidator.validate(run: train411), [])
        var stops = train411.stops
        stops[4] = call("枋野", 23_854, 23_914, true)
        let calling = SouthLinkRun(train: "411", stops: stops)
        XCTAssertEqual(
            SouthLinkPassingValidator.validate(run: calling),
            [.passengerStopAtSignalStation(train: "411", station: "枋野")])
        XCTAssertFalse(SouthLinkPassingValidator.validate(runs: [calling]).isValid)
        XCTAssertEqual(SouthLinkPassingValidator.platformVerdict(for: .localExpress, at: "枋野"), .noPassengerPlatform)
    }

    func testMeetsOnlyAtLoopsOrTheDoubleStretch() {
        XCTAssertFalse(TaiwanSouthLinkSpec.allowsMeet(at: "內獅"))
        for name in ["枋寮", "加祿", "枋山", "枋野", "中央號誌", "古莊號誌", "大武", "康樂", "臺東"] {
            XCTAssertTrue(TaiwanSouthLinkSpec.allowsMeet(at: name), name)
        }
        let meets = [
            SouthLinkMeet(station: "內獅", eastbound: "1", westbound: "2"),
            SouthLinkMeet(station: "枋野", eastbound: "3", westbound: "4"),
            SouthLinkMeet(station: "潮州", eastbound: "5", westbound: "6"),
        ]
        XCTAssertEqual(SouthLinkPassingValidator.validate(meets: meets), [
            .meetWithoutPassingLoop(station: "內獅", eastbound: "1", westbound: "2"),
            .unknownMeetLocation(station: "潮州"),
        ])
    }

    func testTimedMeetAtNeishiIsASingleTrackConflict() {
        let east = SouthLinkRun(train: "E", stops: [
            call("加祿", 1_000, 1_000, true), call("內獅", 1_200, 1_260, true), call("枋山", 1_500, 1_500, true),
        ])
        let west = SouthLinkRun(train: "W", stops: [
            call("枋山", 1_000, 1_000, true), call("內獅", 1_180, 1_300, true), call("加祿", 1_500, 1_500, true),
        ])
        let report = SouthLinkPassingValidator.validate(
            runs: [east, west], meets: [SouthLinkMeet(station: "內獅", eastbound: "E", westbound: "W")])
        XCTAssertEqual(report.issues, [
            .singleTrackConflict(from: "加祿", to: "枋山", eastbound: "E", westbound: "W", overlapSeconds: 500),
            .meetWithoutPassingLoop(station: "內獅", eastbound: "E", westbound: "W"),
        ])
        XCTAssertFalse(report.isValid)
    }

    func testMeetAtFangshanLoopIsClean() {
        let east = SouthLinkRun(train: "E", stops: [
            call("加祿", 1_000, 1_000, true), call("內獅", 1_200, 1_200, false), call("枋山", 1_500, 1_620, true),
        ])
        let west = SouthLinkRun(train: "W", stops: [
            call("枋野", 1_200, 1_200, false), call("枋山", 1_480, 1_560, true),
            call("內獅", 1_700, 1_700, false), call("加祿", 1_900, 1_900, true),
        ])
        let report = SouthLinkPassingValidator.validate(
            runs: [east, west], meets: [SouthLinkMeet(station: "枋山", eastbound: "E", westbound: "W")])
        XCTAssertEqual(report, SouthLinkReport(issues: [], advisories: []))
    }

    func testRealMorningPairMeetsOnTheDoubleStretch() {
        let report = SouthLinkPassingValidator.validate(runs: [train162, train411])
        // No block conflict; the one issue is 411's EMU3000 at 金崙's
        // conservative platform (decision 1402).
        XCTAssertEqual(report.issues, [Self.jinlun411])
        XCTAssertEqual(report.advisories, [
            .meetInsideDoubleSection(from: "枋野", to: "大武", eastbound: "411", westbound: "162"),
        ])
        XCTAssertEqual(SouthLinkPassingValidator.direction(of: train162), .westbound)
        XCTAssertEqual(SouthLinkPassingValidator.direction(of: train411), .eastbound)
    }

    func testInterpolatedOverlapIsOnlyAnAdvisory() {
        let east = SouthLinkRun(train: "E", stops: [
            call("瀧溪", 1_000, 1_000, false), call("金崙", 1_300, 1_300, true),
        ])
        let west = SouthLinkRun(train: "W", stops: [
            call("金崙", 1_290, 1_290, false), call("瀧溪", 1_600, 1_600, true),
        ])
        let report = SouthLinkPassingValidator.validate(runs: [east, west])
        XCTAssertTrue(report.isValid)
        XCTAssertEqual(report.advisories, [
            .interpolatedOverlap(from: "瀧溪", to: "金崙", eastbound: "E", westbound: "W", overlapSeconds: 10),
        ])
    }

    func testRunShapeErrors() {
        XCTAssertEqual(
            SouthLinkPassingValidator.validate(run: SouthLinkRun(train: "A", stops: [call("枋寮", 0, 0, true)])),
            [.tooFewStops(train: "A")])
        let skipsFangye = SouthLinkRun(train: "B", stops: [call("枋山", 0, 0, true), call("大武", 900, 900, true)])
        XCTAssertEqual(
            SouthLinkPassingValidator.validate(run: skipsFangye),
            [.notConsecutive(train: "B", after: "枋山", station: "大武")])
        let signalPost = SouthLinkRun(train: "C", stops: [call("枋野", 0, 0, false), call("中央號誌", 300, 300, false)])
        XCTAssertEqual(
            SouthLinkPassingValidator.validate(run: signalPost),
            [.unknownStation(train: "C", station: "中央號誌")])
        let backwards = SouthLinkRun(train: "D", stops: [call("知本", 500, 500, true), call("康樂", 400, 450, true)])
        XCTAssertEqual(
            SouthLinkPassingValidator.validate(run: backwards),
            [.timeRunsBackwards(train: "D", station: "康樂")])
    }

    func testConsistPlatformLengths() {
        XCTAssertEqual(SouthLinkConsist.emu3000.requiredPlatformMetres, 244)
        XCTAssertEqual(SouthLinkConsist.pushPull.requiredPlatformMetres, 285)
        XCTAssertEqual(SouthLinkConsist.localExpress.requiredPlatformMetres, 163)
        XCTAssertEqual(SouthLinkPassingValidator.platformVerdict(for: .pushPull, at: "大武"), .fits(spareMetres: 15))
        XCTAssertEqual(SouthLinkPassingValidator.platformVerdict(for: .emu3000, at: "臺東"), .fits(spareMetres: 56))
        XCTAssertEqual(SouthLinkPassingValidator.platformVerdict(for: .localExpress, at: "加祿"), .unmeasured)
        XCTAssertEqual(SouthLinkPassingValidator.platformVerdict(for: .localExpress, at: "潮州"), .unknownStation)
        XCTAssertEqual(SouthLinkPassingValidator.compare(requiredMetres: 286, plannedMetres: 285), .tooShort(shortMetres: 1))
        // Decision 1402: 300 m holds every consist; 康樂 and 瀧溪 (200 m)
        // and 金崙 (240 m) hold the eight-car 區間快 but neither long one.
        for name in ["枋寮", "大武", "太麻里", "知本", "臺東"] {
            for consist in SouthLinkConsist.allCases {
                guard case .fits = SouthLinkPassingValidator.platformVerdict(for: consist, at: name) else {
                    return XCTFail("\(consist) at \(name)")
                }
            }
        }
        for (name, emu, pushPull, local) in [("瀧溪", 44, 85, 37), ("金崙", 4, 45, 77), ("康樂", 44, 85, 37)] {
            XCTAssertEqual(SouthLinkPassingValidator.platformVerdict(for: .emu3000, at: name), .tooShort(shortMetres: emu), name)
            XCTAssertEqual(SouthLinkPassingValidator.platformVerdict(for: .pushPull, at: name), .tooShort(shortMetres: pushPull), name)
            XCTAssertEqual(SouthLinkPassingValidator.platformVerdict(for: .localExpress, at: name), .fits(spareMetres: local), name)
        }

        let local = SouthLinkRun(
            train: "3001",
            stops: [call("知本", 0, 60, true), call("康樂", 400, 430, true), call("臺東", 700, 700, true)],
            consist: .localExpress)
        XCTAssertEqual(SouthLinkPassingValidator.validate(runs: [local]), SouthLinkReport(issues: [], advisories: []))
        let shortTurn = SouthLinkRun(
            train: "3303", stops: [call("枋寮", 0, 60, true), call("加祿", 400, 400, true)], consist: .localExpress)
        let report = SouthLinkPassingValidator.validate(runs: [shortTurn])
        XCTAssertTrue(report.isValid)
        XCTAssertEqual(report.advisories, [.platformUnmeasured(train: "3303", station: "加祿")])
    }

    /// The stations where EMU3000s call but cannot stand whole are
    /// decision 1402's three conservative ones, and each has real calls.
    func testEMU3000ShortStationsMatchDecision1402() {
        let short = TaiwanSouthLinkSpec.locations.filter { place in
            if case .tooShort = SouthLinkPassingValidator.platformVerdict(for: .emu3000, at: place.name) { return true }
            return false
        }.map(\.name)
        XCTAssertEqual(short, TaiwanSouthLinkSpec.emu3000ShortStations)
        XCTAssertEqual(Set(TaiwanSouthLinkSpec.emu3000Calls.keys),
                       Set(TaiwanSouthLinkSpec.locations.filter { $0.plannedPlatformMetres != nil }.map(\.name)))
        for name in short {
            XCTAssertGreaterThan(TaiwanSouthLinkSpec.emu3000Calls[name] ?? 0, 0, name)
        }
    }

    private struct BranchThroughFile: Decodable {
        struct Platforms: Decodable {
            struct Station: Decodable {
                let name: String
                let plannedMetres: Int
            }
            let decision: Int
            let stations: [Station]
        }
        let platforms: Platforms
    }

    private struct CorridorFile: Decodable {
        struct Platforms: Decodable {
            let south_emu3000_calls: [String: Int]
            let south_emu3000_short: [String]
        }
        let platforms: Platforms
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ file: String) throws -> T {
        let url = root.appendingPathComponent("tools/taiwan-map").appendingPathComponent(file)
        return try JSONDecoder().decode(type, from: Data(contentsOf: url))
    }

    /// Zero drift against decision 1402's two contracts: every South-Link
    /// station they measure has the same platform here, and the EMU3000
    /// calls and short stations are theirs.
    func testPlatformsMatchDecision1402Contracts() throws {
        let branch = try Self.decode(BranchThroughFile.self, "taiwan_branch_through_spec.json").platforms
        XCTAssertEqual(branch.decision, 1402)
        let measured = Dictionary(uniqueKeysWithValues: branch.stations.map { ($0.name, $0.plannedMetres) })
        for place in TaiwanSouthLinkSpec.locations where place.allowsPassengerStop {
            XCTAssertEqual(place.plannedPlatformMetres, measured[place.name], place.name)
        }
        let corridor = try Self.decode(CorridorFile.self, "taiwan_east_south_corridor_spec.json").platforms
        XCTAssertEqual(TaiwanSouthLinkSpec.emu3000Calls, corridor.south_emu3000_calls)
        XCTAssertEqual(Set(TaiwanSouthLinkSpec.emu3000ShortStations), Set(corridor.south_emu3000_short))
    }

    func testJunctionsAtFangliaoAndTaitung() throws {
        XCTAssertEqual(TaiwanSouthLinkSpec.junctions.map(\.station), ["枋寮", "臺東"])
        let fangliao = try XCTUnwrap(TaiwanSouthLinkSpec.junctions.first)
        let taitung = try XCTUnwrap(TaiwanSouthLinkSpec.junctions.last)
        XCTAssertEqual(fangliao.otherLine, "屏東線")
        XCTAssertEqual(taitung.otherLine, "臺東線")

        let near = SouthLinkCoordinate(
            latitudeMicrodegrees: fangliao.coordinate.latitudeMicrodegrees + 200,
            longitudeMicrodegrees: fangliao.coordinate.longitudeMicrodegrees - 200)
        XCTAssertEqual(SouthLinkPassingValidator.validate(
            junction: fangliao, otherLineStations: ["林邊", "佳冬", "東海", "枋寮"], otherCoordinate: near), [])
        XCTAssertEqual(SouthLinkPassingValidator.validate(
            junction: taitung, otherLineStations: ["臺東", "山里", "鹿野"], otherCoordinate: taitung.coordinate), [])

        XCTAssertEqual(SouthLinkPassingValidator.validate(
            junction: fangliao, otherLineStations: ["佳冬", "枋寮"], otherCoordinate: near),
            [.junctionNeighbourMismatch(station: "枋寮", line: "屏東線", expected: "東海", found: "佳冬")])
        XCTAssertEqual(SouthLinkPassingValidator.validate(
            junction: taitung, otherLineStations: ["山里", "臺東", "康樂"], otherCoordinate: taitung.coordinate), [
            .junctionMissingOnOtherLine(station: "臺東", line: "臺東線"),
            .junctionOverlap(line: "臺東線", station: "康樂"),
        ])
        let far = SouthLinkCoordinate(
            latitudeMicrodegrees: taitung.coordinate.latitudeMicrodegrees + 10_000,
            longitudeMicrodegrees: taitung.coordinate.longitudeMicrodegrees)
        XCTAssertEqual(SouthLinkPassingValidator.validate(
            junction: taitung, otherLineStations: ["臺東", "山里"], otherCoordinate: far),
            [.junctionCoordinateMismatch(station: "臺東", line: "臺東線")])
        let inland = SouthLinkJunction(
            station: "大武", otherLine: "X", otherNeighbour: "Y", southLinkNeighbour: "瀧溪",
            coordinate: taitung.coordinate)
        XCTAssertEqual(SouthLinkPassingValidator.validate(
            junction: inland, otherLineStations: ["Y", "大武"], otherCoordinate: taitung.coordinate),
            [.junctionNotTerminal(station: "大武")])
    }

    func testTimetableContract() {
        let contract = TaiwanSouthLinkSpec.timetableContract
        XCTAssertEqual(TaiwanSouthLinkSpec.timetableDate, "20261019")
        XCTAssertEqual(contract.trains, 44)
        XCTAssertEqual(contract.eastbound + contract.westbound, contract.trains)
        XCTAssertEqual(contract.throughFangye + TaiwanSouthLinkSpec.shortTurnTrains.count, contract.trains)
        XCTAssertEqual(contract.fangyeStops, 0)
        XCTAssertEqual(contract.firstDepartureSec, 5 * 3_600 + 52 * 60)
        XCTAssertEqual(contract.lastArrivalSec, 23 * 3_600 + 47 * 60)

        let sample = [train162, train411, train3303, train402]
        XCTAssertEqual(SouthLinkPassingValidator.summarize(sample), SouthLinkTimetableSummary(
            trains: 4, eastbound: 2, westbound: 2, throughFangye: 2, fangyeStops: 0,
            firstDepartureSec: 21_120, lastArrivalSec: 37_800))
        XCTAssertEqual(SouthLinkPassingValidator.validate(runs: sample).issues, [Self.jinlun411])
    }
}
