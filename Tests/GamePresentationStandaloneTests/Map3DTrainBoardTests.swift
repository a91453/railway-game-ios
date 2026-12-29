import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2368: what the trains' lit destination signs say, dot by dot,
/// and which of them are drawn.
final class Map3DTrainBoardTests: XCTestCase {
    private typealias Text = Map3DTrainBoardText
    private typealias Slots = Map3DTrainBoardSlots
    private typealias LOD = Map3DTrainBoardLOD
    private typealias Destination = Map3DTrainDestination

    // MARK: - The real railways

    private struct Real {
        let region: RailDiscoveryRegion, railways: RealRailways, traffic: RealTrainTraffic
    }

    private static let resources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("RailwayGameApp/Resources")

    /// All the maps' railways as the app loads them.
    private static let railways: RealRailways? = {
        let folder = resources
        return RealRailways.load(overseas: OverseasMaps.open, pack: { MapPack(root: folder.appendingPathComponent("MapPacks").appendingPathComponent($0.packFolder)) }) { name, ext in
            try Data(contentsOf: folder.appendingPathComponent("RealRailways/\(name).\(ext)"), options: .alwaysMapped)
        }.railways
    }()

    /// Every line of every map, by the map it is on.
    private static let lines: [(region: RailDiscoveryRegion, line: RealTrainTraffic.Line)] = {
        guard let operations = railways?.operations else { return [] }
        return RealTrainTraffic(operations: operations) { _ in true }.lines.compactMap { line in
            guard let first = line.line.stations.first else { return nil }
            let region = RailDiscoveryRegion.allCases.first { region in
                let bounds = region.coordinateBounds
                return (bounds.minLatitude...bounds.maxLatitude).contains(first.latitude) && (bounds.minLongitude...bounds.maxLongitude).contains(first.longitude)
            }
            return region.map { ($0, line) }
        }
    }()

    private static func names(of station: RealOperationStation) -> Destination.Names {
        let at = RealRailways.Coordinate(latitude: station.latitude, longitude: station.longitude)
        return Destination.Names(own: station.name, real: railways?.stations(named: station.name, near: at) ?? [])
    }

    /// The characters of `text` with no dots of their own.
    private static func missing(_ text: String) -> [Character] { text.filter { !$0.isWhitespace && Map3DBoardGlyphs.glyphs[$0] == nil } }

    /// Every station of every line of every map, with every kind of service,
    /// in each language its map's trains use: no character is without its
    /// dots.
    func testEveryNameAndWordHasItsLetters() throws {
        let lines = Self.lines
        XCTAssertEqual(Set(lines.map(\.region)), Set(RailDiscoveryRegion.allCases), "every map's")
        XCTAssertEqual(lines.count, RealTrainTraffic(operations: try XCTUnwrap(Self.railways?.operations)) { _ in true }.lines.count, "every line")
        var gone: [String: Set<String>] = [:], stations = 0, texts = Set<String>()
        for (region, line) in lines {
            let services = Set(Destination.Service.allCases)
            for station in line.line.stations {
                stations += 1
                let names = Self.names(of: station)
                for text in [names.own] + Destination.Language.allCases.map(names.name) {
                    for character in Self.missing(text) { gone[String(character), default: []].insert("\(line.system) \(text)") }
                }
                for text in Destination(service: nil, names: names, region: region).texts { texts.insert(text) }
                XCTAssertFalse(Destination(service: nil, names: names, region: region).texts.isEmpty, station.name)
            }
            for service in services {
                for language in Destination.Language.allCases {
                    XCTAssertEqual(Self.missing(service.word(in: language)), [], "\(service) \(language)")
                    XCTAssertFalse(service.word(in: language).isEmpty)
                }
            }
        }
        XCTAssertEqual(gone, [:])
        let longest = try XCTUnwrap(texts.max { Text.width(of: $0) < Text.width(of: $1) })
        print("Decision 2368: \(stations) stations on \(lines.count) lines, \(texts.count) texts, the longest \(Text.width(of: longest)) dots: \(longest)")
        // The words the signs were asked to have.
        for word in ["區間", "自強", "莒光", "太魯閣", "普悠瑪", "高鐵", "普通", "快速", "新快速", "特急", "新幹線", "各停", "東鐵", "荃灣", "港島", "機場",
                     "Local", "Express", "Rapid", "Limited", "IC", "Pendolino", "々児姫", "０９ＡＺａｚ（）［］【】〔〕「」・"] {
            XCTAssertEqual(Self.missing(word), [], word)
        }
    }

    /// The font's box for a character it has not is no glyph: some 140 of
    /// the names' characters (桜, 薬, 呉) had it before this decision, on the
    /// platforms' boards too.
    func testNoGlyphIsABox() {
        var same: [String: [Character]] = [:]
        for (character, glyph) in Map3DBoardGlyphs.glyphs {
            same[glyph.rectangles.map { "\($0.x),\($0.y),\($0.width),\($0.height)" }.joined(separator: ";"), default: []].append(character)
        }
        let shared = same.values.filter { $0.count > 4 }
        XCTAssertEqual(shared.map { String($0.sorted()) }, [], "one picture for that many characters")
        let once = "桜薬呉帰対区横数"
        XCTAssertEqual(Set(once.compactMap { Map3DBoardGlyphs.glyphs[$0].map { "\($0)" } }).count, once.count)
    }

    // MARK: - Dots

    func testATextInDots() {
        let text = "區間 新竹", dots = Text.bitmap(text), width = Text.width(of: text)
        XCTAssertEqual(dots.count, 256 * 16)
        XCTAssertEqual(Set(dots), [0, 255])
        let columns = (0..<256).filter { x in (0..<16).contains { dots[$0 * 256 + x] > 0 } }
        XCTAssertGreaterThanOrEqual(columns.first!, (256 - width) / 2, "in the middle")
        XCTAssertLessThan(columns.last!, (256 - width) / 2 + width)
        // Row by row from the top: a glyph's own cells, not in a mirror.
        let glyph = Map3DBoardGlyphs.glyphs["L"]!, left = (256 - glyph.width) / 2, one = Text.bitmap("L")
        for y in 0..<16 {
            for x in 0..<glyph.width {
                let isInk = glyph.rectangles.contains { x >= $0.x && x < $0.x + $0.width && y >= $0.y && y < $0.y + $0.height }
                XCTAssertEqual(one[y * 256 + left + x], isInk ? 255 : 0)
            }
        }
        XCTAssertEqual(Text.bitmap("Kemija\u{308}rvi"), Text.bitmap("Kemijärvi"), "the same letter written in two")
        XCTAssertEqual(Text.bitmap("").reduce(0) { $0 + Int($1) }, 0)
        XCTAssertEqual(Text.bitmap("\u{E000}").reduce(0) { $0 + Int($1) }, 0, "a character with no letters")
        XCTAssertEqual(Text.litShare(Text.bitmap("")), 0)
        XCTAssertEqual(Text.litShare([UInt8](repeating: 255, count: 4_096)), 1)
        XCTAssertEqual(Text.litShare(dots, count: 0), 0)
    }

    private static let long = "Limited Express Shin-Yatsushiro via Kumamoto and Shin-Tosu"

    func testALongTextRunsAlong() {
        let width = Text.width(of: Self.long), round = width + Text.gap
        XCTAssertGreaterThan(width, 256)
        XCTAssertFalse(Text.runs(width: 256))
        XCTAssertTrue(Text.runs(width: 257))
        XCTAssertEqual(Text.offset(width: 256, seconds: 100), 0)
        XCTAssertEqual(Text.offset(width: width, seconds: 1), 0, "still at first")
        XCTAssertEqual(Text.offset(width: width, seconds: 1.5), 20)
        XCTAssertEqual(Text.offset(width: width, seconds: 100, reduceMotion: true), 0)
        let turn = Text.showing(width: width, least: 3)
        XCTAssertEqual(turn, 1 + Double(round) / 40, accuracy: 1e-12)
        XCTAssertEqual(Text.offset(width: width, seconds: turn + 1.5), 20, "round again")
        for seconds in [.nan, .infinity, -.infinity, -5, 1e300] { XCTAssertTrue((0..<round).contains(Text.offset(width: width, seconds: seconds))) }
        for step in 0..<2_000 { XCTAssertTrue((0..<round).contains(Text.offset(width: width, seconds: Double(step) * 0.037))) }
        // A dot on, every dot is one to the left; once round, as at first.
        let first = Text.bitmap(Self.long), next = Text.bitmap(Self.long, offset: 1)
        for y in 0..<16 { XCTAssertEqual(Array(first[(y * 256 + 1)..<(y * 256 + 256)]), Array(next[(y * 256)..<(y * 256 + 255)])) }
        XCTAssertEqual(Text.bitmap(Self.long, offset: round), first)
        XCTAssertEqual(Text.bitmap(Self.long, offset: -1), Text.bitmap(Self.long, offset: round - 1))
    }

    func testTheDotsASignShows() {
        // Square dots on both signs' faces, and all of a longer text.
        XCTAssertEqual(Text.shown(textWidth: 40, width: 1.40, height: 0.22).count, 102)
        XCTAssertEqual(Text.shown(textWidth: 40, width: 0.90, height: 0.18).count, 80)
        XCTAssertEqual(Text.shown(textWidth: 200, width: 0.90, height: 0.18).count, 200)
        XCTAssertEqual(Text.shown(textWidth: 900, width: 0.90, height: 0.18).count, 256)
        for text in 0...300 {
            let part = Text.shown(textWidth: text, width: 1, height: 0.22)
            XCTAssertEqual(part.first * 2 + part.count, 256)
            XCTAssertLessThanOrEqual(part.first, max(0, (256 - text) / 2), "none of the text is cut")
        }
        for (width, height) in [(Float(0), Float(1)), (1, 0), (.nan, 1), (1, .infinity), (-1, 1)] {
            XCTAssertEqual(Text.shown(textWidth: 10, width: width, height: height).count, 256)
        }
        XCTAssertEqual(Text.shown(textWidth: 10, width: .greatestFiniteMagnitude, height: .leastNormalMagnitude).count, 256)
    }

    // MARK: - The one picture

    func testThe129thTextTakesThePlaceOfTheOneUnseenLongest() {
        XCTAssertEqual(Slots.count, 128)
        var slots = Slots(), corners = Set<[Int]>()
        for index in 0..<128 {
            let place = slots.place("text \(index)")
            XCTAssertEqual(place, Slots.Place(slot: index, isStale: true, evicted: nil))
            XCTAssertTrue(place.x + 256 <= 1_024 && place.y + 16 <= 512)
            corners.insert([place.x, place.y])
        }
        XCTAssertEqual(corners.count, 128, "no two on one place")
        // The first is seen again; the second is then the one unseen longest.
        XCTAssertEqual(slots.place("text 0"), Slots.Place(slot: 0, isStale: false, evicted: nil))
        XCTAssertEqual(slots.place("text 128"), Slots.Place(slot: 1, isStale: true, evicted: "text 1"))
        XCTAssertEqual(slots.texts.count, 128)
        XCTAssertFalse(slots.texts.contains("text 1"))
        XCTAssertEqual(slots.place("text 1"), Slots.Place(slot: 2, isStale: true, evicted: "text 2"))
        // The same text further along is written again where it is.
        XCTAssertEqual(slots.place("text 0", offset: 7), Slots.Place(slot: 0, isStale: true, evicted: nil))
        XCTAssertEqual(slots.place("text 0", offset: 7), Slots.Place(slot: 0, isStale: false, evicted: nil))
        // 129 texts in turn, over and over: each gives up only the oldest.
        slots = Slots()
        for index in 0..<1_000 {
            XCTAssertEqual(slots.place("\(index % 129)").evicted, index < 128 ? nil : "\((index - 128) % 129)")
        }
    }

    // MARK: - How far off

    func testHowASignFadesWithDistance() {
        func blend(_ distance: Double) -> [Double] { [LOD.blend(at: distance).letters, LOD.blend(at: distance).face] }
        func same(_ distance: Double, _ letters: Double, _ face: Double, line: UInt = #line) {
            XCTAssertEqual(blend(distance)[0], letters, accuracy: 1e-12, line: line)
            XCTAssertEqual(blend(distance)[1], face, accuracy: 1e-12, line: line)
        }
        same(0, 1, 0)
        same(25, 1, 0)
        same(29.9, 0.51, 0.49)
        same(30, 0.5, 0.5)
        same(35, 0, 1)
        same(119.9, 0, 1)
        same(120, 0, 1)
        same(150, 0, 0.5)
        same(179.9, 0, 0.1 / 60)
        for distance in [180, 180.1, 1e9, .infinity, .nan, -1] { XCTAssertEqual(LOD.blend(at: distance), .none) }
        // Nothing jumps, and up to where it fades the two make a whole.
        for step in 0..<18_100 {
            let here = blend(Double(step) / 100), next = blend(Double(step + 1) / 100)
            XCTAssertLessThan(abs(here[0] - next[0]) + abs(here[1] - next[1]), 0.0021)
            if step <= 12_000 { XCTAssertEqual(here[0] + here[1], 1, accuracy: 1e-12) }
        }
    }

    func testTheNearest24ThatFaceTheEye() {
        func sign(_ x: Float, z: Float = 0, facing: Float = -1, own: Bool = false) -> LOD.Candidate {
            LOD.Candidate(centre: Map3DPoint(x, 0, z), normal: Map3DPoint(facing, 0, 0), isOwnEnd: own)
        }
        let many = (0..<60).map { sign(Float(60 - $0)) }
        let picks = LOD.picks(many, eye: .zero)
        XCTAssertEqual(picks.count, 24)
        XCTAssertEqual(picks.map(\.index), (36..<60).reversed())
        XCTAssertEqual(picks.map(\.distance), (1...24).map(Double.init))
        XCTAssertEqual(picks.map(\.blend), (1...24).map { LOD.blend(at: Double($0)) })
        // Behind, edge on, too far or nowhere.
        XCTAssertEqual(LOD.picks([sign(5, facing: 1), sign(0, z: 9), sign(181), sign(.nan), sign(.infinity)], eye: .zero), [])
        // As far as each other: the first of them stays first.
        XCTAssertEqual(LOD.picks([sign(9, z: 1), sign(9, z: -1), sign(9, z: 1)], eye: .zero).map(\.index), [0, 1, 2])
        // In the cab, the train's own ends are not drawn.
        let own = [sign(3, own: true), sign(4)]
        XCTAssertEqual(LOD.picks(own, eye: .zero).map(\.index), [0, 1])
        XCTAssertEqual(LOD.picks(own, eye: .zero, hidesOwnEnds: true).map(\.index), [1])
        XCTAssertTrue(LOD.hidesOwnEnds(in: .cab))
        XCTAssertFalse(LOD.hidesOwnEnds(in: nil))
        XCTAssertEqual(LOD.picks([], eye: .zero), [])
    }

    // MARK: - What they say

    func testTheLanguagesInTurn() throws {
        let hsinchu = Destination.Names(own: "新竹", chinese: "新竹", japanese: "新竹", latin: "Hsinchu")
        let local = Destination(service: .local, names: hsinchu, region: .taiwan)
        XCTAssertEqual(local.texts, ["區間 新竹", "Local Hsinchu"])
        for (seconds, index, since) in [(0.0, 0, 0.0), (2.9, 0, 2.9), (3, 1, 0), (5.5, 1, 2.5), (6, 0, 0), (-1, 1, 2), (3_600_003, 1, 0)] {
            let shown = try XCTUnwrap(local.shown(at: seconds))
            XCTAssertEqual(shown.index, index, "\(seconds)")
            XCTAssertEqual(shown.since, since, accuracy: 1e-9, "\(seconds)")
        }
        for seconds in [0.0, 4, 1e6, .nan, .infinity] {
            let still = try XCTUnwrap(local.shown(at: seconds, reduceMotion: true))
            XCTAssertEqual(still.index, 0)
            XCTAssertEqual(still.since, 0)
        }
        XCTAssertNotNil(local.shown(at: .nan))
        let hakata = Destination.Names(own: "博多", chinese: "博多", japanese: "博多", latin: "Hakata")
        XCTAssertEqual(Destination(service: .limitedExpress, names: hakata, region: .kyushu).texts, ["特急 博多", "Limited Express Hakata"])
        XCTAssertEqual(Destination(service: nil, names: .init(own: "荃灣", chinese: "荃灣", latin: "Tsuen Wan"), region: .hongKong).texts, ["荃灣", "Tsuen Wan"])
        XCTAssertEqual(Destination(service: .interCity, names: .init(own: "Kemijärvi", latin: "Kemijärvi"), region: .rovaniemi).texts, ["IC Kemijärvi"], "none twice")
        XCTAssertEqual(Destination(service: .empty, names: nil, region: .rovaniemi).texts, ["Ei matkustajille", "Ej i trafik", "Not in Service"])
        // On a map of no real place, what the player called it.
        XCTAssertEqual(Destination(service: .local, names: .init(own: "My Stop"), region: nil).texts, ["My Stop"])
        XCTAssertEqual(Destination(service: nil, names: .init(own: "臺中"), region: .taiwan).texts, ["台中"])
        // Nothing to say, or nothing it can.
        for names in [nil, Destination.Names(own: ""), .init(own: "  \n"), .init(own: "\u{E000}")] {
            let none = Destination(service: nil, names: names, region: .taiwan)
            XCTAssertEqual(none.texts, [])
            XCTAssertNil(none.shown(at: 1))
        }
        // A long one runs along to its end before the next language's turn.
        let long = Destination(service: nil, names: .init(own: "終點", latin: Self.long), region: .taiwan)
        let turn = 1 + Double(Text.width(of: Self.long) + 48) / 40
        XCTAssertGreaterThan(turn, 3)
        XCTAssertEqual(long.shown(at: 3 + turn - 0.01)?.index, 1)
        XCTAssertEqual(long.shown(at: 3 + turn + 0.01)?.index, 0)
    }

    func testAPlayersTrain() throws {
        var world = try GameWorld(bounds: WorldBounds(width: 36_864, height: 8_192), economy: GameEconomy(balance: 1_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        for x in [Int64(1_024), 17_408, 33_792] { _ = try world.buildTrackNode(at: WorldCoordinate(x: x, y: 4_096)) }
        _ = try world.buildTrackEdge(from: .node(1), to: .node(2))
        _ = try world.buildTrackEdge(from: .node(2), to: .node(3))
        for (name, x) in [("West", Int64(3_072)), ("Middle", 17_408), ("East", 31_744)] { _ = try world.buildStation(named: name, at: PlanPoint(x: x, y: 6_144)) }
        let west = StationID(rawValue: 1), middle = StationID(rawValue: 2), east = StationID(rawValue: 3)
        let length = try XCTUnwrap(world.trackEdge(.edge(1))?.length)
        try world.addTrackPlatform(west, on: .edge(1), from: 1_024, to: 3_072)
        try world.addTrackPlatform(middle, on: .edge(1), from: length - 3_072, to: length - 1_024)
        try world.addTrackPlatform(east, on: .edge(2), from: length - 3_072, to: length - 1_024)
        let line = try world.createLine(named: "L", stops: [west, middle, east]).id
        try world.setLineServiceWindow(line, to: .allDay)
        try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        let id = try world.purchaseTrain(named: "T", as: .emu800).id
        try world.setTrainCars(id, to: 2)
        try world.placeTrain(id, at: .onEdge(TrackTraversal(edge: .edge(1), direction: .forward), offset: 3_072))
        try world.setTrainContinuation(id, along: [], stoppingAt: 3_072)
        try world.setTrainMovementRate(id, to: 1_024)
        func texts(_ train: Train, _ region: RailDiscoveryRegion? = .taiwan) -> [String]? {
            Destination(train: train, in: world, region: region, railways: nil)?.texts
        }
        XCTAssertNil(texts(try XCTUnwrap(world.train(id: id))), "no line, nowhere to go")
        try world.assignTrain(id, to: line)
        var said: [String] = []
        for _ in 0..<240 {
            try world.advance(ticks: 1)
            guard let text = texts(try XCTUnwrap(world.train(id: id)))?.first else { continue }
            if said.last != text { said.append(text) }
        }
        XCTAssertGreaterThanOrEqual(said.count, 3)
        XCTAssertEqual(Set(said), ["區間 East", "區間 West"], "there and back, never the stop between")
        // Its sign at an end is for the way it will go, not the end it is at.
        var train = try XCTUnwrap(world.train(id: id))
        for _ in 0..<240 {
            try world.advance(ticks: 1)
            train = try XCTUnwrap(world.train(id: id))
            guard case .waitingAtStop(let stop, _) = train.execution, train.timetable[stop].station != middle else { continue }
            XCTAssertEqual(texts(train)?.first, train.timetable[stop].station == west ? "區間 East" : "區間 West")
        }
        XCTAssertEqual(texts(train, nil)?.count, 1)
        train.isDeadheading = true
        XCTAssertEqual(texts(train), ["回送", "Not in Service"])
        train.isDeadheading = false
        XCTAssertNotNil(texts(train))
        world.enableFreight()
        world.lines[0].isFreight = true
        XCTAssertNil(texts(train), "a freight train has no sign")
        world.lines[0].isFreight = false
        world.lines[0].isRing = true
        XCTAssertEqual(texts(train), ["環狀", "Loop"], "a ring's train ends nowhere")
    }

    func testAPlayersServices() {
        func service(_ type: TrainType?, _ calls: [Int]? = nil, _ region: RailDiscoveryRegion? = .taiwan) -> Destination.Service? {
            Destination.service(of: type, calls: calls, region: region)
        }
        XCTAssertEqual(service(.highSpeed), .highSpeed)
        XCTAssertEqual(service(.highSpeed, nil, .kansai), .shinkansen)
        XCTAssertEqual(service(.taroko), .taroko)
        XCTAssertEqual(service(.puyuma), .puyuma)
        XCTAssertEqual(service(.emu3000), .tzeChiang)
        XCTAssertEqual(service(.emu3000, nil, .kyushu), .limitedExpress)
        XCTAssertEqual(service(.e200ChuKuang), .chuKuang)
        XCTAssertEqual(service(.emu800), .local)
        XCTAssertEqual(service(.emu800, [0, 1, 2]), .local)
        XCTAssertEqual(service(.emu800, [0, 2]), .fastLocal)
        XCTAssertEqual(service(.jrEastCommuter, [0, 2], .kansai), .rapid)
        XCTAssertEqual(service(.emu800, []), .local, "no calls told")
        XCTAssertEqual(service(.emu800, [3]), .local)
        XCTAssertNil(service(nil))
        XCTAssertEqual(service(nil, [0, 5]), .direct)
    }

    /// The real timetables' trains, on a weekday and a Sunday through the
    /// day: each says where it ends, a station of its line (or, on Taiwan
    /// Railway, of the line it goes on to), with every letter.
    func testTheRealTrains() throws {
        let railways = try XCTUnwrap(Self.railways), operations = try XCTUnwrap(railways.operations)
        let traffic = RealTrainTraffic(operations: operations) { _ in true }
        let ends = try XCTUnwrap(operations.weekSchedule(forSystem: "tra").map(Destination.ends(of:)))
        XCTAssertGreaterThan(ends.count, 900)
        let day = RealServiceDay(weekday: 3), before = RealServiceDay(weekday: 2)
        var trains = 0, silent: [String: Int] = [:], services: [String: Set<Destination.Service>] = [:], farther = 0, loops = Set<String>()
        for (region, line) in Self.lines {
            let own = Set(line.line.stations.map(\.name))
            for hour in [7, 12, 18, 22] {
                for place in traffic.places(of: line, at: Double(hour * 3_600), on: day, dayBefore: before) {
                    trains += 1
                    guard let destination = Destination(line: line, place: place, on: day, dayBefore: before, ends: ends, region: region, railways: railways) else {
                        silent[line.system, default: 0] += 1
                        continue
                    }
                    let run = line.run(ofPlace: place.key, on: day, dayBefore: before)
                    if let service = Destination.service(of: line, key: place.key, run: run, region: region) { services[line.system, default: []].insert(service) }
                    for text in destination.texts { XCTAssertEqual(Self.missing(text), [], text) }
                    if destination.texts.first == Destination.Service.loop.word(in: Destination.languages(of: region)[0]) { loops.insert("\(line.system):\(line.line.id)") }
                    if let run, line.ringKm == nil {
                        let last = try XCTUnwrap(run.stops.last), end = try XCTUnwrap(Destination.station(atKm: last.km, of: line), "\(line.system) \(place.key)")
                        XCTAssertTrue(own.contains(end.name))
                        // It is going there.
                        if abs(last.km - place.km) > 0.01, line.system != "tra" { XCTAssertEqual(last.km > place.km, place.towardKm > place.km, "\(line.system) \(place.key)") }
                        if line.system == "tra", let number = place.key.split(separator: "#").last, ends[String(number)] != end.name { farther += 1 }
                    }
                }
            }
        }
        print("Decision 2368: \(trains) real trains, silent \(silent), Taiwan Railway's bound past their line \(farther), rings \(loops.sorted())")
        XCTAssertGreaterThan(trains, 3_000)
        XCTAssertEqual(silent, [:])
        XCTAssertGreaterThan(farther, 0)
        XCTAssertEqual(services["thsr"], [.highSpeed])
        XCTAssertTrue(try XCTUnwrap(services["tra"]).isSuperset(of: [.local, .tzeChiang, .taroko, .puyuma]))
        XCTAssertNil(services["trtc"], "a metro's sign gives only the station")
        XCTAssertTrue(loops.contains { $0.contains("jrwest") }, "the Osaka Loop Line")
    }

    // MARK: - The same as Android's

    private static let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Android/app/src/test/resources/train_board_ios.txt")

    /// Numbers that come the same on both platforms: `state × 6364136223846793005 + 1442695040888963407`.
    private struct Seeded {
        var state: UInt64
        mutating func next(_ count: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(count))
        }
    }

    /// FNV-1a over a picture's bytes.
    private static func digest(_ bytes: [UInt8]) -> String {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in bytes { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01B3 }
        return String(format: "%016llx", hash)
    }

    /// What both platforms have to come to, a line each, in columns between
    /// tabs. `Map3DTrainBoardEngineTest.kt` works out the same.
    private static func golden() -> [String] {
        var rows: [String] = []
        func row(_ parts: Any...) { rows.append(parts.map { "\($0)" }.joined(separator: "\t")) }
        let regions: [(String, RailDiscoveryRegion?)] = [("taiwan", .taiwan), ("hongKong", .hongKong), ("kyushu", .kyushu), ("kansai", .kansai), ("rovaniemi", .rovaniemi), ("none", nil)]
        // Words and what is made of them.
        for service in Destination.Service.allCases { row("W", service.rawValue, service.word(in: .chinese), service.word(in: .japanese), service.word(in: .english), service.word(in: .finnish), service.word(in: .swedish)) }
        let names: [(Destination.Service?, Destination.Names, String)] = [
            (.local, .init(own: "臺中", chinese: "臺中", japanese: "台中", latin: "Taichung"), "taiwan"),
            (.taroko, .init(own: "樹林", chinese: "樹林", latin: "Shulin"), "taiwan"),
            (.highSpeed, .init(own: "左營", chinese: "左營", latin: "Zuoying"), "taiwan"),
            (nil, .init(own: "荃灣", chinese: "荃灣", latin: "Tsuen Wan"), "hongKong"),
            (nil, .init(own: "桜坂", chinese: "櫻坂", japanese: "桜坂", latin: "Sakurazaka"), "kyushu"),
            (.shinkansen, .init(own: "鹿児島中央", chinese: "鹿兒島中央", japanese: "鹿児島中央", latin: "Kagoshima-Chūō"), "kyushu"),
            (.rapid, .init(own: "姫路", chinese: "姬路", japanese: "姫路", latin: "Himeji"), "kansai"),
            (.limitedExpress, .init(own: "佐々木", japanese: "佐々木", latin: long), "kansai"),
            (.loop, .init(own: ""), "kansai"),
            (.empty, .init(own: ""), "rovaniemi"),
            (.interCity, .init(own: "Kemijärvi", latin: "Kemijärvi"), "rovaniemi"),
            (.pendolino, .init(own: "Rovaniemi", latin: "Rovaniemi"), "rovaniemi"),
            (.local, .init(own: "My Stop 9"), "none"),
        ]
        var texts: [String] = []
        for (service, name, region) in names {
            let destination = Destination(service: service, names: name, region: regions.first { $0.0 == region }?.1)
            texts += destination.texts
            row("D", service?.rawValue ?? "", name.own, name.chinese ?? "", name.japanese ?? "", name.latin ?? "", region, destination.texts.joined(separator: "|"))
            for quarter in [0, 11, 12, 23, 24, 40, 57, 75, 90, -3, 14_400_013] {
                let shown = destination.shown(at: Double(quarter) / 4), still = destination.shown(at: Double(quarter) / 4, reduceMotion: true)
                row("U", Double(quarter) / 4, shown?.index ?? -1, shown?.since ?? -1, still?.index ?? -1)
            }
        }
        // Dots.
        for text in texts + ["", "０９ＡＺ（々）【児】「姫」", "a b  c", "Kemija\u{308}rvi か\u{3099}", "新\u{FE0F}竹", long] {
            let bitmap = Text.bitmap(text), width = Text.width(of: text)
            let front = Text.shown(textWidth: width, width: 1.40, height: 0.22), side = Text.shown(textWidth: width, width: 0.90, height: 0.18)
            row("T", text, width, digest(bitmap), bitmap.reduce(0) { $0 + ($1 > 0 ? 1 : 0) }, front.first, front.count, side.first, side.count, Text.litShare(bitmap, count: front.count))
        }
        let width = Text.width(of: long)
        for eighth in [0, 8, 9, 12, 33, 64, 100, 111, 128, 200, 1_000, 80_001] {
            let offset = Text.offset(width: width, seconds: Double(eighth) / 8)
            row("O", Double(eighth) / 8, offset, digest(Text.bitmap(long, offset: offset)))
        }
        // How far off.
        for distance in [0, 1, 24.9, 25, 25.1, 27.5, 29.9, 30, 30.1, 34.9, 35, 35.1, 60, 119.9, 120, 120.1, 150, 179.9, 180, 180.1, 500, -1] {
            let blend = LOD.blend(at: distance)
            row("B", distance, blend.letters, blend.face)
        }
        // 129 texts one after another, then any of them as they come.
        var slots = Slots(), random = Seeded(state: 2_368)
        for step in 0..<600 {
            let text = step < 129 ? step : random.next(170), offset = step < 129 ? 0 : random.next(3)
            let place = slots.place("t\(text)", offset: offset)
            row("S", "t\(text)", offset, place.slot, place.isStale ? 1 : 0, place.evicted ?? "", place.x, place.y)
        }
        // Signs strewn round an eye, some as far off as each other.
        for scene in 0..<8 {
            func point(_ reach: Int, over: Float) -> Map3DPoint { Map3DPoint(Float(random.next(2 * reach) - reach) / over, Float(random.next(2 * reach) - reach) / over / 4, Float(random.next(2 * reach) - reach) / over) }
            let reach = [40, 80, 160, 320, 640, 1_280, 1_600, 2_000][scene]
            let eye = point(100, over: 8)
            let signs = (0..<80).map { _ in LOD.Candidate(centre: point(reach, over: 8), normal: point(8, over: 8), isOwnEnd: random.next(8) == 0) }
            for (index, pick) in LOD.picks(signs, eye: eye, hidesOwnEnds: scene % 2 == 1).enumerated() {
                row("P", scene, index, pick.index, pick.distance, pick.blend.letters, pick.blend.face)
            }
        }
        return rows
    }

    /// To write the file anew after a change of the rules, run with
    /// `TRAIN_BOARD_WRITE=1`.
    func testTheSameAsAndroids() throws {
        let made = Self.golden()
        if ProcessInfo.processInfo.environment["TRAIN_BOARD_WRITE"] != nil {
            try (made.joined(separator: "\n") + "\n").write(to: Self.fixture, atomically: true, encoding: .utf8)
        }
        let told = try String(contentsOf: Self.fixture, encoding: .utf8).split(separator: "\n").map(String.init)
        XCTAssertEqual(made.count, told.count)
        for (a, b) in zip(made, told) where a != b {
            let a = a.split(separator: "\t", omittingEmptySubsequences: false), b = b.split(separator: "\t", omittingEmptySubsequences: false)
            XCTAssertTrue(a.count == b.count && zip(a, b).allSatisfy { x, y in
                x == y || (Double(x).flatMap { x in Double(y).map { abs(x - $0) < 1e-6 } } ?? false)
            }, "\(b)")
        }
    }
}
