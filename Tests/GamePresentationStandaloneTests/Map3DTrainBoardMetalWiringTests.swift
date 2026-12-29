import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest
#if canImport(Metal)
import Metal
#endif

/// Decision 2375: the trains' lit destination signs on the 3D map: whose
/// signs show and what they say, the few bytes the renderer takes for them,
/// and the shader that draws them.
final class Map3DTrainBoardMetalWiringTests: XCTestCase {
    private typealias Drawing = Map3DTrainBoardDrawing
    private typealias Instance = Map3DTrainBoardInstance
    private typealias Text = Map3DTrainBoardText
    private typealias Slots = Map3DTrainBoardSlots

    private static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    private static func source(_ name: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent("RailwayGameApp/Views/Map3D/\(name)"), encoding: .utf8)
    }

    // MARK: - Signs by hand

    private static let still: [Float] = [1, 0, 0, 0, 0, 0, -1, 0, 0, 1, 0, 0, 0, 0, 0, 1]
    private let player = Map3DFollow.Subject.train(TrainID(rawValue: 1))

    /// A sign that says `texts`, one or two of them, in turn; none for one
    /// with nothing to say.
    private func words(_ texts: [String], service: Map3DTrainDestination.Service? = nil) -> Map3DTrainDestination {
        let names = texts.first.map { Map3DTrainDestination.Names(own: $0, chinese: $0, latin: texts.last) }
        return Map3DTrainDestination(service: service, names: names, region: texts.count > 1 || service != nil ? .taiwan : nil)
    }

    /// An upright sign facing east with its middle at `at` in the scene.
    private func board(_ says: Map3DTrainDestination, at: Map3DPoint = .zero, place: Map3DTrainBoardAnchor.Place = .front, colour: Map3DTrainBoardRule.Colour = .amber,
                       subject: Map3DFollow.Subject? = nil, tunnel: Float = 0, width: Float = 1.2, height: Float = 0.22) -> Map3DTrainBoard {
        // On a car along x with y to its left and z up: in the scene it
        // heads east and its left is north.
        let anchor = Map3DTrainBoardAnchor(place: place, centre: Map3DPoint(at.x, -at.z, at.y), right: Map3DPoint(0, 1, 0), up: Map3DPoint(0, 0, 1),
                                           normal: Map3DPoint(1, 0, 0), width: width, height: height, depth: 0.006)
        return Map3DTrainBoard(anchor: anchor, transform: Self.still, destination: says, colour: colour, subject: subject ?? player, tunnel: tunnel)
    }

    private func frame(_ drawing: inout Drawing, _ boards: [Map3DTrainBoard], eye: Map3DPoint = Map3DPoint(10, 0, 0), view: Map3DFollow.View? = nil,
                       following: Map3DFollow.Subject? = nil, seconds: Double = 0, lights: Float = 0, reduceMotion: Bool = false) -> Drawing.Frame {
        drawing.frame(boards, eye: eye, view: view, following: following, seconds: seconds, lights: lights, reduceMotion: reduceMotion)
    }

    func testASignIs64Bytes() {
        XCTAssertEqual(MemoryLayout<Instance>.stride, 64)
        XCTAssertEqual(MemoryLayout<Instance>.size, 64)
        let offsets: [(PartialKeyPath<Instance>, Int)] = [(\.x, 0), (\.slots, 12), (\.rightX, 16), (\.letters, 28), (\.upX, 32), (\.service, 44), (\.first, 48),
                                                          (\.count, 50), (\.scroll, 52), (\.round, 54), (\.wordFrom, 56), (\.wordTo, 58), (\.dots, 60), (\.face, 61),
                                                          (\.lit, 62), (\.light, 63)]
        for (field, offset) in offsets { XCTAssertEqual(MemoryLayout<Instance>.offset(of: field), offset, "\(field)") }
        // Passed with the commands, which takes 4 KB at the most.
        XCTAssertLessThanOrEqual(Map3DTrainBoardLOD.most * 64, 4_096)
        XCTAssertEqual(Slots.width, 1_024)
        XCTAssertEqual(Slots.height, 512)
        XCTAssertEqual(Slots.count, 128)
        // Every place's number fits its byte, and no frame can take a place
        // one of the frames before it, still being drawn, reads.
        XCTAssertLessThanOrEqual(Slots.count, 256)
        XCTAssertLessThan(Map3DTrainBoardLOD.most * Drawing.mostPlaces, Slots.count)
    }

    /// No train, none near, or none whose place can be told: nothing drawn
    /// and nothing written.
    func testNoneNearIsNothingAtAll() {
        var drawing = Drawing()
        XCTAssertEqual(frame(&drawing, []), Drawing.Frame())
        let one = board(words(["East"]))
        XCTAssertEqual(frame(&drawing, [one], eye: Map3DPoint(181, 0, 0)), Drawing.Frame(), "too far")
        XCTAssertEqual(frame(&drawing, [one], eye: Map3DPoint(-10, 0, 0)), Drawing.Frame(), "from behind")
        XCTAssertEqual(frame(&drawing, [one], eye: Map3DPoint(.nan, 0, 0)), Drawing.Frame())
        let lost = Map3DTrainBoard(anchor: one.anchor, transform: [], destination: one.destination, subject: player)
        XCTAssertEqual(frame(&drawing, [lost]), Drawing.Frame())
        XCTAssertEqual(frame(&drawing, [board(words([]))]), Drawing.Frame(), "says nothing")
        XCTAssertEqual(drawing.uploadCount, 0)
    }

    func testTheNearest24FarthestFirst() {
        var drawing = Drawing()
        let boards = (0..<40).map { board(words(["East"]), at: Map3DPoint(Float(-$0), 0, 0)) }
        let drawn = frame(&drawing, boards)
        XCTAssertEqual(drawn.signs.count, 24)
        XCTAssertEqual(drawn.signs.map(\.x), (0..<24).reversed().map { Float(-$0) })
        XCTAssertEqual(drawn.uploads.count, 1, "one text, one place")
    }

    /// The letters near, the plain face farther off, and no dots written for
    /// a sign whose letters do not show.
    func testHowASignShowsByDistance() throws {
        var drawing = Drawing()
        let one = [board(words(["East"]))]
        func at(_ metres: Float) throws -> Instance { try XCTUnwrap(frame(&drawing, one, eye: Map3DPoint(metres, 0, 0)).signs.first) }
        XCTAssertEqual([try at(150).dots, try at(150).face], [0, 128])
        XCTAssertEqual([try at(80).dots, try at(80).face], [0, 255])
        XCTAssertEqual(drawing.uploadCount, 0)
        XCTAssertEqual([try at(30).dots, try at(30).face], [128, 128])
        XCTAssertEqual(drawing.uploadCount, 1)
        XCTAssertEqual([try at(10).dots, try at(10).face], [255, 0])
        XCTAssertEqual(drawing.uploadCount, 1)
        // As bright afar as its dots are on average.
        let bitmap = Text.bitmap("East"), sign = try at(10)
        XCTAssertEqual(Float(sign.lit) / 255, Float(Text.litShare(bitmap, count: Int(sign.count))), accuracy: 0.003)
    }

    // MARK: - What is written

    /// Dots are written the first time a text shows and never again while it
    /// keeps its place: not the next frame, not while it runs along.
    func testDotsAreWrittenOnceOnly() throws {
        var drawing = Drawing()
        let long = "Limited Express Kansai Airport via Tennoji and Hineno", width = Text.width(of: long)
        XCTAssertTrue(Text.runs(width: width))
        let both = [board(words(["East"])), board(words([long]), at: Map3DPoint(0, 2, 0))]
        let first = frame(&drawing, both)
        let places = (width + Text.gap + 255) / 256
        XCTAssertGreaterThan(places, 1)
        XCTAssertEqual(first.uploads.count, 1 + places)
        XCTAssertEqual(Set(first.uploads.map { [$0.x, $0.y] }).count, 1 + places)
        for upload in first.uploads {
            XCTAssertEqual(upload.bytes.count, 256 * 16)
            XCTAssertTrue(upload.x % 256 == 0 && upload.x + 256 <= 1_024 && upload.y % 16 == 0 && upload.y + 16 <= 512)
        }
        var scrolls = Set<UInt16>()
        for step in 1...600 {
            let next = frame(&drawing, both, seconds: Double(step) / 30)
            XCTAssertEqual(next.uploads, [], "\(step)")
            for sign in next.signs where sign.round > 0 {
                scrolls.insert(sign.scroll)
                XCTAssertEqual(Int(sign.round), width + Text.gap)
                XCTAssertLessThan(sign.scroll, sign.round)
            }
        }
        XCTAssertGreaterThan(scrolls.count, 200, "it runs along")
        XCTAssertEqual(drawing.uploadCount, 1 + places)
        // What is read from the picture is the text as it runs, column by
        // column.
        let sign = try XCTUnwrap(frame(&drawing, both, seconds: 4).signs.first { $0.round > 0 }), expected = Text.bitmap(long, offset: Int(sign.scroll))
        XCTAssertGreaterThan(sign.scroll, 0)
        var picture = [UInt8](repeating: 0, count: 1_024 * 512)
        for upload in first.uploads {
            for row in 0..<16 { for column in 0..<256 { picture[(upload.y + row) * 1_024 + upload.x + column] = upload.bytes[row * 256 + column] } }
        }
        for column in 0..<256 {
            let at = (column + Int(sign.scroll)) % Int(sign.round), place = Int(sign.slots >> UInt32(8 * (at / 256))) & 0xFF
            for row in 0..<16 { XCTAssertEqual(picture[(place / 4 * 16 + row) * 1_024 + place % 4 * 256 + at % 256], expected[row * 256 + column], "\(column), \(row)") }
        }
    }

    /// The 129th text takes the place of the one unseen longest, and only it
    /// is written.
    func testAFullPictureGivesUpTheTextUnseenLongest() {
        var drawing = Drawing()
        for number in 0..<128 { XCTAssertEqual(frame(&drawing, [board(words(["N\(number)"]))]).uploads.count, 1) }
        XCTAssertEqual(frame(&drawing, [board(words(["N0"]))]).uploads, [])
        let new = frame(&drawing, [board(words(["N128"]))]).uploads
        XCTAssertEqual(new.map { [$0.x, $0.y] }, [[256, 0]], "N1's")
        XCTAssertEqual(frame(&drawing, [board(words(["N0"]))]).uploads, [])
        XCTAssertEqual(frame(&drawing, [board(words(["N1"]))]).uploads.count, 1)
        XCTAssertEqual(drawing.uploadCount, 130)
    }

    /// A text too long for four places is cut, and nothing is read past them.
    func testATextPastAllItsPlaces() throws {
        var drawing = Drawing()
        let endless = String(repeating: "Shin-Osaka ", count: 60)
        XCTAssertGreaterThan(Text.width(of: endless), 1_024)
        for seconds in [0.0, 5, 26, 27, 60, 1e9] {
            let sign = try XCTUnwrap(frame(&drawing, [board(words([endless]))], seconds: seconds).signs.first)
            XCTAssertEqual(sign.round, 1_024)
            XCTAssertLessThan(sign.scroll, 1_024)
        }
        XCTAssertEqual(drawing.uploadCount, 4)
    }

    // MARK: - Languages, colours, light

    func testReduceMotionShowsTheFirstLanguageAndNothingRuns() throws {
        var drawing = Drawing()
        let long = "Limited Express Kansai Airport via Tennoji and Hineno"
        let boards = [board(words([long, "West"]))]
        for seconds in stride(from: 0.0, to: 60, by: 0.7) {
            let sign = try XCTUnwrap(frame(&drawing, boards, seconds: seconds, reduceMotion: true).signs.first)
            XCTAssertEqual(sign.scroll, 0)
            XCTAssertGreaterThan(sign.round, 0, "the first")
        }
        var both = Set<Bool>()
        for seconds in stride(from: 0.0, to: 60, by: 0.7) { both.insert(try XCTUnwrap(frame(&drawing, boards, seconds: seconds).signs.first).round > 0) }
        XCTAssertEqual(both, [true, false], "in turn otherwise")
    }

    func testTheServicesColourIsBehindItsWordAlone() throws {
        var drawing = Drawing()
        let says = words(["East"], service: .tzeChiang), text = says.texts[0], named = try XCTUnwrap(text.components(separatedBy: " ").first), word = Text.width(of: named)
        XCTAssertEqual(text, named + " East")
        let sign = try XCTUnwrap(frame(&drawing, [board(says)]).signs.first)
        let start = (256 - Text.width(of: text)) / 2
        XCTAssertEqual(sign.service, Drawing.colour(of: .tzeChiang))
        XCTAssertEqual([Int(sign.wordFrom), Int(sign.wordTo)], [start - 1, start + word + 1])
        XCTAssertLessThan(Int(sign.wordTo), start + Text.width(of: text) - Text.width(of: "East"), "clear of the name")
        let plain = try XCTUnwrap(frame(&drawing, [board(words(["East"]))]).signs.first)
        XCTAssertEqual([plain.wordFrom, plain.wordTo], [0, 0])
        XCTAssertEqual(plain.letters, Map3DColor.rgb(0xFFA000), "amber")
        XCTAssertNotEqual(try XCTUnwrap(frame(&drawing, [board(words(["East"]), colour: .fullColour)]).signs.first).letters, plain.letters)
        // Neither of the colours of the strips decision 2352 took away.
        for service in Map3DTrainDestination.Service.allCases {
            XCTAssertFalse([Map3DColor.rgb(0x2E6FB0), Map3DColor.rgb(0xC0392B)].contains(Drawing.colour(of: service)), "\(service)")
        }
    }

    func testBrighterAfterDarkAndInATunnel() throws {
        XCTAssertEqual(Drawing.light(lights: 0), 0.6)
        XCTAssertEqual(Drawing.light(lights: 1), 1)
        XCTAssertEqual(Drawing.light(lights: 0, tunnel: 1), 1)
        XCTAssertEqual(Drawing.light(lights: Map3DNight.fall.from), 0.6)
        XCTAssertEqual(Drawing.light(lights: Map3DNight.fall.to), 1)
        XCTAssertEqual(Drawing.light(lights: (Map3DNight.fall.from + Map3DNight.fall.to) / 2), 0.8, accuracy: 1e-5)
        var last: Float = 0
        for step in 0...100 {
            let now = Drawing.light(lights: Float(step) / 100)
            XCTAssertGreaterThanOrEqual(now, last)
            last = now
        }
        var drawing = Drawing()
        XCTAssertEqual(try XCTUnwrap(frame(&drawing, [board(words(["East"]))]).signs.first).light, 153)
        XCTAssertEqual(try XCTUnwrap(frame(&drawing, [board(words(["East"]))], lights: 1).signs.first).light, 255)
        XCTAssertEqual(try XCTUnwrap(frame(&drawing, [board(words(["East"]), tunnel: 1)]).signs.first).light, 255)
    }

    /// From a train's cab its own end signs are left out; its side signs, the
    /// other trains' and every other view's are not.
    func testACabHidesItsOwnEndSigns() {
        let real = Map3DFollow.Subject.realTrain(RealTrainID(system: "tra", line: "L", place: "1#101"))
        for own in [player, real] {
            let other = own == player ? real : player
            let boards = [board(words(["East"]), at: Map3DPoint(0, 0, 0), subject: own), board(words(["East"]), at: Map3DPoint(-1, 0, 0), place: .back, subject: own),
                          board(words(["East"]), at: Map3DPoint(-2, 0, 0), place: .left, subject: own), board(words(["East"]), at: Map3DPoint(-3, 0, 0), subject: other)]
            var drawing = Drawing()
            XCTAssertEqual(frame(&drawing, boards, view: .cab, following: own).signs.map(\.x), [-3, -2])
            for view in Map3DFollow.View.allCases where view != .cab { XCTAssertEqual(frame(&drawing, boards, view: view, following: own).signs.count, 4, view.rawValue) }
            XCTAssertEqual(frame(&drawing, boards).signs.count, 4)
        }
    }

    // MARK: - On the trains

    /// A world of `types`' trains, each on a line of its own from West to
    /// East, on its way.
    private func world(_ types: [TrainType]) throws -> GameWorld {
        var world = try makeWorld(width: 262_144, height: 65_536, balance: 1_000_000_000, speed: .normal), trains: [TrainID] = []
        for (row, type) in types.enumerated() {
            let y = Int64(8_192 + row * 12_288)
            let from = try world.buildTrackNode(at: WorldCoordinate(x: 4_096, y: y)), to = try world.buildTrackNode(at: WorldCoordinate(x: 253_952, y: y))
            let edge = try world.buildTrackEdge(from: from, to: to, gauge: type == .highSpeed ? .shinkansen : nil), length = try XCTUnwrap(world.trackEdge(edge)?.length)
            let west = try world.buildStation(named: "West\(row)", at: PlanPoint(x: 36_864, y: y + 3_072)).id
            let east = try world.buildStation(named: "East\(row)", at: PlanPoint(x: 221_184, y: y + 3_072)).id
            try world.addTrackPlatform(west, on: edge, from: 1_024, to: 66_560)
            try world.addTrackPlatform(east, on: edge, from: length - 66_560, to: length - 1_024)
            let line = try world.createLine(named: "L\(row)", stops: [west, east]).id
            try world.setLineServiceWindow(line, to: .allDay)
            try world.setLineTrainsInService(line, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
            let train = try world.purchaseTrain(named: "Train \(row)", as: type).id
            try world.setTrainCars(train, to: type == .emu3000 || type == .highSpeed ? 12 : 8)
            try world.placeTrain(train, at: .onEdge(TrackTraversal(edge: edge, direction: .forward), offset: 66_560))
            try world.setTrainContinuation(train, along: [], stoppingAt: 66_560)
            try world.setTrainMovementRate(train, to: 1_024)
            try world.assignTrain(train, to: line)
            trains.append(train)
        }
        for _ in 0..<2_400 {
            if trains.allSatisfy({ world.train(id: $0)?.currentTrip != nil }) { return world }
            try world.advance(ticks: 1)
        }
        XCTFail("a train that never sets out")
        return world
    }

    /// `keeper` with every set asked for measured.
    private func measure(_ keeper: inout Map3DTrainBoardKeeper) -> [String] {
        var sets: [String] = []
        while let set = keeper.nextToMeasure() {
            sets.append(set)
            keeper.take(Map3DTrainBoardAnchors.anchors(ofSet: set))
        }
        return sets
    }

    /// The EMU3000, the TEMU1000, the 700T and the EMU900 close by: their
    /// signs on them where they are measured to be; the EMU900's in front
    /// clear of its lamps, and the other three's by their doors alone
    /// (decision 2387).
    func testTheTrainsSigns() throws {
        let world = try world([.emu3000, .taroko, .highSpeed, .highSpeed, .emu800])
        let pack = Map3DModelPack.standard, scene = Map3DScene(world: world), motion = TrainMotion(world: world, time: 0), heights = Map3DTrains.Heights(world: world)
        let plain = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: nil, eye: nil)
        XCTAssertEqual(plain.boardCars, [], "boxes have none")
        XCTAssertEqual(plain.heads.count, 5)
        var keeper = Map3DTrainBoardKeeper(), fronts: [String: Int] = [:], sides: [String: Int] = [:]
        // Before the nose, and beside the train further back.
        let eyes = try plain.heads.flatMap { head -> [Map3DPoint] in
            let ahead = try XCTUnwrap(head.forward.normalized), left = Map3DPoint(ahead.z, 0, -ahead.x)
            return [head.point + ahead * 12 + Map3DPoint(0, 4, 0), head.point - ahead * 30 + left * 14 + Map3DPoint(0, 4, 0)]
        }
        for eye in eyes {
            let frame = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: eye)
            XCTAssertFalse(frame.boardCars.isEmpty)
            for car in frame.boardCars {
                let at = frame.instances[car.instance].transform
                XCTAssertLessThan((Map3DPoint(at[12], at[13], at[14]) - eye).length, Map3DTrainBoardCar.reach + 5)
            }
            let sources = Map3DTrainBoardKeeper.Sources(world: world, railways: nil)
            _ = keeper.boards(of: frame, pack: pack, sources: sources)
            _ = measure(&keeper)
            let boards = keeper.boards(of: frame, pack: pack, sources: sources)
            XCTAssertNil(keeper.nextToMeasure(), "each set asked for once")
            XCTAssertFalse(boards.isEmpty)
            for board in boards {
                XCTAssertTrue(board.destination.texts.contains { $0.contains("East") || $0.contains("West") }, "\(board.destination.texts)")
                XCTAssertEqual(board.tunnel, 0)
            }
            var drawing = Drawing()
            let drawn = drawing.frame(boards, eye: eye, seconds: 0, lights: 0, reduceMotion: false)
            for sign in drawn.signs {
                // On one of the train's cars, and drawn as large as measured.
                let middle = Map3DPoint(sign.x, sign.y, sign.z)
                let own = boards.filter { board in board.anchor.placed(by: board.transform).map { ($0.centre - middle).length < 1e-3 } ?? false }
                let found = try XCTUnwrap(own.first), rail = found.transform[13], name = try XCTUnwrap(frame.instances.first { $0.transform == found.transform }.map { pack.models[$0.model].name })
                let set = try XCTUnwrap(Map3DTrainBoardKeeper.set(ofModel: name))
                XCTAssertEqual(Map3DPoint(sign.rightX, sign.rightY, sign.rightZ).length * 2, try XCTUnwrap(found.anchor.placed(by: found.transform)).width, accuracy: 0.001)
                XCTAssertGreaterThan(sign.upY, 0, "the right way up")
                XCTAssertTrue((1.8...4).contains(middle.y - rail), "\(name): \(middle.y - rail) m up")
                if found.anchor.place == .front || found.anchor.place == .back {
                    // Read from ahead, its right is the train's left.
                    let normal = Map3DPoint(sign.rightX, sign.rightY, sign.rightZ).cross(Map3DPoint(sign.upX, sign.upY, sign.upZ))
                    XCTAssertGreaterThan(normal.dot(eye - middle), 0)
                    fronts[set, default: 0] += 1
                } else {
                    sides[set, default: 0] += 1
                }
            }
        }
        // Decision 2387: the streamlined expresses and the High Speed Rail's
        // trains have none in front; the local train has.
        let local = Set(fronts.keys)
        XCTAssertEqual(local.count, 1)
        XCTAssertTrue(local.isSubset(of: ["emu900", "emu800", "emu700", "emu500"]), "\(local)")
        // Every other High Speed Rail train is the N700ST.
        XCTAssertEqual(Set(sides.keys), Set(["emu3000", "taroko", "highSpeed", "n700st"]).union(local))
        XCTAssertEqual(Set(fronts.values), [1], "the end that faces the eye")
        // Clear of the lamps, as seen from straight ahead.
        for set in local {
            for unit in ["head", "tail"] {
                let name = "set-\(set)-\(unit)", index = try XCTUnwrap(pack.models.firstIndex { $0.name == name }), lamps = try XCTUnwrap(pack.lights[index])
                let sign = try XCTUnwrap(Map3DTrainBoardAnchors.anchors(ofSet: set)[name]?.first { $0.place == .front || $0.place == .back }, name)
                let lit = lamps.lamps(atFront: sign.place == .front), all = lit.head + lit.tail
                XCTAssertFalse(all.isEmpty, name)
                let across = sign.corners.map(\.y).min()!...sign.corners.map(\.y).max()!, up = sign.corners.map(\.z).min()!...sign.corners.map(\.z).max()!
                for start in stride(from: 0, to: all.count - 2, by: 3) {
                    let lamp = all[start..<start + 3]
                    let covers = across.overlaps(lamp.map(\.y).min()!...lamp.map(\.y).max()!) && up.overlaps(lamp.map(\.z).min()!...lamp.map(\.z).max()!)
                    XCTAssertFalse(covers, "\(name): over a lamp")
                }
            }
        }
    }

    /// A set's signs wait for its cars to be measured; a train's words are
    /// looked at again once the world moves on; a freight train has none.
    func testTheKeeper() throws {
        var world = try world([.puyuma])
        let pack = Map3DModelPack.standard, scene = Map3DScene(world: world), motion = TrainMotion(world: world, time: 0), heights = Map3DTrains.Heights(world: world)
        let head = try XCTUnwrap(Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: nil, eye: nil).heads.first)
        let frame = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: head.point + Map3DPoint(0, 20, 0))
        let far = Map3DTrains.frame(motion, progress: 1, heights: heights, in: scene, models: pack, eye: head.point + Map3DPoint(0, 400, 0))
        XCTAssertEqual(far.boardCars, [], "none far off")
        var keeper = Map3DTrainBoardKeeper()
        func boards() -> [Map3DTrainBoard] { keeper.boards(of: frame, pack: pack, sources: .init(world: world, railways: nil)) }
        XCTAssertEqual(boards().count, 0)
        XCTAssertEqual(boards().count, 0)
        XCTAssertEqual(measure(&keeper), ["puyuma"])
        let count = boards().count
        XCTAssertEqual(count, 16, "eight cars, two a side, none in front (decision 2387)")
        world.enableFreight()
        world.lines[0].isFreight = true
        XCTAssertEqual(boards().count, count, "as at the last tick")
        keeper.worldChanged()
        XCTAssertEqual(boards().count, 0)
        world.lines[0].isFreight = false
        keeper.worldChanged()
        XCTAssertEqual(boards().count, count)
        XCTAssertEqual(keeper.boards(of: frame, pack: pack, sources: .init(world: nil, railways: nil)).count, count, "until the next tick")
        keeper.worldChanged()
        XCTAssertEqual(keeper.boards(of: frame, pack: pack, sources: .init(world: nil, railways: nil)).count, 0)
        XCTAssertEqual(keeper.boards(of: .init(), pack: pack, sources: .init(world: world, railways: nil)).count, 0)
        for (name, set) in [("set-emu900-head", "emu900"), ("set-emu900Far-tail", "emu900Far"), ("rapid-cab", nil), ("set-nothing-head", nil), ("set-", nil), ("set--", nil), ("", nil)] {
            XCTAssertEqual(Map3DTrainBoardKeeper.set(ofModel: name), set, name)
        }
    }

    /// The real timetables' trains round Taichung's High Speed Rail station:
    /// each near car's train says where it goes, and is the train the follow
    /// camera names.
    func testTheRealTrains() throws {
        let folder = Self.root.appendingPathComponent("RailwayGameApp/Resources")
        let railways = try XCTUnwrap(RealRailways.load { name, ext in
            try Data(contentsOf: folder.appendingPathComponent("RealRailways/\(name).\(ext)"), options: .alwaysMapped)
        }.railways)
        let latitude = 24.1121, longitude = 120.6157
        let start = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
        let at = try XCTUnwrap(RealWorldFrame(world: start)).worldPosition(latitude: latitude, longitude: longitude)
        let across = Int64(5_000 * WorldCoordinate.unitsPerMetre), middle = (x: Int64(at.x), y: Int64(at.y))
        let world = try LineBuilder.line(through: [PlanPoint(x: middle.x - across, y: middle.y + across / 2), PlanPoint(x: middle.x + across, y: middle.y + across / 2)], in: start)
        let real = try XCTUnwrap(Map3DScene(world: world, focus: (at.x, at.y), railways: railways).realTrains)
        let pack = Map3DModelPack.standard, day = RealServiceDay(weekday: 3), before = RealServiceDay(weekday: 2)
        var keeper = Map3DTrainBoardKeeper(), systems = Set<String>(), sets = Set<String>()
        for minute in stride(from: 480, to: 540, by: 6) {
            let second = Double(minute * 60)
            var far = Map3DTrains.Frame()
            real.add(to: &far, second: second, day: day, dayBefore: before, models: pack, eye: nil)
            XCTAssertEqual(far.boardCars, [])
            // Beside each train in turn: its box's first corner.
            for corner in stride(from: 0, to: far.boxes.vertices.count, by: 900).map({ far.boxes.vertices[$0] }) {
                var near = Map3DTrains.Frame()
                real.add(to: &near, second: second, day: day, dayBefore: before, models: pack, eye: Map3DPoint(corner.x, corner.y + 10, corner.z))
                guard !near.boardCars.isEmpty else { continue }
                let sources = Map3DTrainBoardKeeper.Sources(world: world, railways: railways, real: real, day: day, dayBefore: before)
                _ = keeper.boards(of: near, pack: pack, sources: sources)
                sets.formUnion(measure(&keeper))
                for board in keeper.boards(of: near, pack: pack, sources: sources) {
                    guard case .realTrain(let id) = board.subject else { XCTFail("the player's?"); continue }
                    systems.insert(id.system)
                    XCTAssertTrue(real.traffic.lines.contains { $0.system == id.system && $0.line.id == id.line })
                    XCTAssertFalse(board.destination.texts.isEmpty)
                }
            }
        }
        XCTAssertTrue(systems.contains("thsr"), "\(systems) \(sets)")
        XCTAssertGreaterThan(systems.count, 1, "\(systems) \(sets)")
    }

    // MARK: - The view and the shader's text

    func testTheViewDrawsThemAtOnce() throws {
        let view = try Self.source("Map3DMetalView.swift")
        let start = try XCTUnwrap(view.range(of: "if let trainBoardPipeline, let boardDots, !boards.signs.isEmpty {"))
        let pass = view[start.lowerBound...].components(separatedBy: "\n        }\n")[0]
        XCTAssertEqual(pass.components(separatedBy: "drawPrimitives(").count - 1, 1)
        XCTAssertTrue(pass.contains("encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: boards.signs.count)"))
        XCTAssertEqual(pass.components(separatedBy: "drawCalls += 1").count - 1, 1)
        XCTAssertEqual(view.components(separatedBy: "setRenderPipelineState(trainBoardPipeline)").count - 1, 1, "in no other pass: no shadow, no reflection")
        // Tested against the depth, not written; brought nearer, and what is
        // drawn after not.
        XCTAssertTrue(pass.contains("encoder.setDepthStencilState(shadowDepthState)"))
        let on = try XCTUnwrap(pass.range(of: "encoder.setDepthBias(bias.constant, slopeScale: bias.slope, clamp: bias.clamp)"))
        let draw = try XCTUnwrap(pass.range(of: "encoder.drawPrimitives(")), off = try XCTUnwrap(pass.range(of: "encoder.setDepthBias(0, slopeScale: 0, clamp: 0)"))
        XCTAssertTrue(on.lowerBound < draw.lowerBound && draw.lowerBound < off.lowerBound)
        // The dots are written before the frame may end undrawn.
        let written = try XCTUnwrap(view.range(of: "boardDots = trainBoardPicture(writing: boards.uploads)"))
        let drawable = try XCTUnwrap(view.range(of: "currentDrawable", range: written.upperBound..<view.endIndex))
        XCTAssertLessThan(written.lowerBound, drawable.lowerBound)
        XCTAssertEqual(view.components(separatedBy: "trainBoardDots.replace(region:").count - 1, 1)
        XCTAssertTrue(view.contains("pixelFormat: .r8Unorm, width: Map3DTrainBoardSlots.width"))
        XCTAssertTrue(try Self.source("Map3DViewRepresentable.swift").contains("view.trainBoards = "))
        let feed = try Self.source("Map3DTrainFeed.swift")
        XCTAssertTrue(feed.contains("boards.worldChanged()"))
        XCTAssertTrue(feed.contains("Task.detached(priority: .utility)"), "measured off the main actor")
    }

    func testTheShaderHasTheSameNumbersAndNoLookChangesASign() throws {
        let source = try Self.source("Map3DShaders.metal")
        XCTAssertTrue(source.contains("constant float boardRows = \(Text.rows).0;"))
        XCTAssertTrue(source.contains("(place % \(Slots.across)u) * \(Text.columns)u + (column & \(Text.columns - 1)u), (place / \(Slots.across)u) * \(Text.rows)u + uint(at.y)"))
        XCTAssertTrue(source.contains("min(column >> 8u, \(Drawing.mostPlaces - 1)u)"))
        let start = try XCTUnwrap(source.range(of: "fragment half4 map3dTrainBoardFragment("))
        let body = source[start.lowerBound...].components(separatedBy: "\n}\n")[0]
        // The ink, the clay and the sun's shadows are in the uniforms and the
        // other pictures: it reads neither.
        for word in ["uniforms", "Ink", "clay", "shadow"] { XCTAssertFalse(body.contains(word), word) }
    }

    // MARK: - The shader itself

    #if canImport(Metal)
    /// Signs drawn by the shader as the view draws them, over panes that
    /// leave their depth alone.
    private struct Renderer {
        let device: MTLDevice, queue: MTLCommandQueue, pane: MTLRenderPipelineState, signs: MTLRenderPipelineState
        let written: MTLDepthStencilState, tested: MTLDepthStencilState, reflection: MTLRenderPipelineReflection
        let side = 640

        init(source: String) throws {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw XCTSkip("no Metal device here") }
            self.device = device
            self.queue = queue
            let library = try device.makeLibrary(source: source, options: nil)
            func function(_ name: String) throws -> MTLFunction { try library.makeFunction(name: name, constantValues: MTLFunctionConstantValues()) }
            let layout = MTLVertexDescriptor()
            for (index, format, offset) in [(0, MTLVertexFormat.float3, 0), (1, .float3, 12), (2, .uchar4Normalized, 24), (3, .float3, 28)] {
                layout.attributes[index].format = format
                layout.attributes[index].offset = offset
                layout.attributes[index].bufferIndex = 0
            }
            layout.layouts[0].stride = MemoryLayout<Map3DVertex>.stride
            let glass = MTLRenderPipelineDescriptor()
            glass.vertexDescriptor = layout
            glass.vertexFunction = try function("map3dVertex")
            glass.colorAttachments[0].pixelFormat = .rgba32Float
            glass.colorAttachments[0].writeMask = []
            glass.depthAttachmentPixelFormat = .depth32Float
            pane = try device.makeRenderPipelineState(descriptor: glass)
            let boards = MTLRenderPipelineDescriptor()
            boards.vertexFunction = try function("map3dTrainBoardVertex")
            boards.fragmentFunction = try function("map3dTrainBoardFragment")
            boards.colorAttachments[0].pixelFormat = .rgba32Float
            boards.colorAttachments[0].isBlendingEnabled = true
            boards.colorAttachments[0].sourceRGBBlendFactor = .one
            boards.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
            boards.depthAttachmentPixelFormat = .depth32Float
            var made: MTLRenderPipelineReflection?
            signs = try device.makeRenderPipelineState(descriptor: boards, options: [.bindingInfo, .bufferTypeInfo], reflection: &made)
            reflection = try XCTUnwrap(made)
            func depth(writes: Bool) throws -> MTLDepthStencilState {
                let descriptor = MTLDepthStencilDescriptor()
                descriptor.depthCompareFunction = .greaterEqual
                descriptor.isDepthWriteEnabled = writes
                return try XCTUnwrap(device.makeDepthStencilState(descriptor: descriptor))
            }
            written = try depth(writes: true)
            tested = try depth(writes: false)
        }

        func draw(_ frame: Map3DTrainBoardDrawing.Frame, behind: [Map3DVertex] = [], _ uniforms: [Float]) throws -> [SIMD4<Float>] {
            func target(_ format: MTLPixelFormat, _ mode: MTLStorageMode) throws -> MTLTexture {
                let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: side, height: side, mipmapped: false)
                descriptor.usage = .renderTarget
                descriptor.storageMode = mode
                return try XCTUnwrap(device.makeTexture(descriptor: descriptor))
            }
            let sheet = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Unorm, width: Map3DTrainBoardSlots.width, height: Map3DTrainBoardSlots.height, mipmapped: false)
            let dots = try XCTUnwrap(device.makeTexture(descriptor: sheet)), picture = try target(.rgba32Float, .shared)
            for upload in frame.uploads {
                dots.replace(region: MTLRegionMake2D(upload.x, upload.y, Map3DTrainBoardText.columns, Map3DTrainBoardText.rows), mipmapLevel: 0, withBytes: upload.bytes,
                             bytesPerRow: Map3DTrainBoardText.columns)
            }
            let pass = MTLRenderPassDescriptor()
            pass.colorAttachments[0].texture = picture
            pass.colorAttachments[0].loadAction = .clear
            pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
            pass.colorAttachments[0].storeAction = .store
            pass.depthAttachment.texture = try target(.depth32Float, .private)
            pass.depthAttachment.loadAction = .clear
            pass.depthAttachment.clearDepth = 0
            let commands = try XCTUnwrap(queue.makeCommandBuffer()), encoder = try XCTUnwrap(commands.makeRenderCommandEncoder(descriptor: pass))
            encoder.setCullMode(.none)
            uniforms.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 1) }
            if !behind.isEmpty {
                encoder.setRenderPipelineState(pane)
                encoder.setDepthStencilState(written)
                behind.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 0) }
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: behind.count)
            }
            encoder.setRenderPipelineState(signs)
            encoder.setDepthStencilState(tested)
            let bias = Map3DTrainBoardDrawing.depthBias
            encoder.setDepthBias(bias.constant, slopeScale: bias.slope, clamp: bias.clamp)
            encoder.setFragmentTexture(dots, index: 2)
            frame.signs.withUnsafeBytes { encoder.setVertexBytes($0.baseAddress!, length: $0.count, index: 2) }
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: frame.signs.count)
            encoder.endEncoding()
            commands.commit()
            commands.waitUntilCompleted()
            if let error = commands.error { throw error }
            var pixels = [SIMD4<Float>](repeating: .zero, count: side * side)
            pixels.withUnsafeMutableBytes { picture.getBytes($0.baseAddress!, bytesPerRow: side * 16, from: MTLRegionMake2D(0, 0, side, side), mipmapLevel: 0) }
            return pixels
        }
    }

    /// The shader takes a while to build: once for all the tests.
    private static let renderer = Result { try Renderer(source: source("Map3DShaders.metal")) }

    /// The frame's uniforms as `Map3DMetalView.uniformValues` writes them.
    private func uniforms(_ camera: Map3DCamera) -> [Float] {
        let lighting = Map3DLighting(minute: 12 * 60), eye = camera.eye, relative = camera.relative(depthScale: nil), grade = Map3DNightGlow.grade(for: lighting)
        func padded(_ v: SIMD3<Float>) -> [Float] { [v.x, v.y, v.z, 0] }
        var made = relative.viewProjection.columns
        made += [lighting.sunDirection.x, lighting.sunDirection.y, lighting.sunDirection.z, 0] + padded(lighting.sunLight) + padded(lighting.skyLight) + padded(lighting.groundLight) + padded(lighting.fogColour)
        made += [eye.x, eye.y, eye.z, 1, 5_000, 10_000, 0, 100, 0, lighting.lights, 0, 0]
        made += Map3DLighting.nightWindowRows
        made += Map3DReflection.rows(sky: Map3DSky(lighting), sunLight: lighting.sunLight, quality: .automatic, seconds: 0, reduceMotion: false)
        made += Map3DSunShadow.rows(nil, lighting: lighting)
        made += [Float](repeating: 0, count: 4 + Map3DFoliage.uniformFloats)
        made += grade.floats
        made += [relative.origin.x, relative.origin.y, relative.origin.z, 0, relative.wrapped.x, relative.wrapped.z, 0, 0]
        made += [Float](repeating: 0, count: 16 + 4)
        made += Map3DCamera.nearTreeRow(height: nil)
        return made
    }

    /// A camera `metres` off, `pitch` degrees down, and a sign in the middle
    /// of its picture that leans back `tilt` degrees and is turned `turn`
    /// from facing it.
    private func view(_ metres: Float, pitch: Float = 20, tilt: Float = 0, turn: Float = 0, says: Map3DTrainDestination, side: Float = 640)
        -> (camera: Map3DCamera, board: Map3DTrainBoard) {
        // Far from the scene's middle, where a float is coarse.
        let target = Map3DPoint(9_000, 12, -7_000)
        var camera = Map3DCamera(target: target, distance: metres, viewport: (side, side))
        // Closer than the map's own zoom goes, as following a train does.
        camera.distance = metres
        camera.pitch = (90 - pitch) * .pi / 180
        let flat = Map3DPoint(camera.eye.x - target.x, 0, camera.eye.z - target.z).normalized ?? Map3DPoint(1, 0, 0)
        let angle = turn * .pi / 180, lean = tilt * .pi / 180
        let way = Map3DPoint(flat.x * cosf(angle) - flat.z * sinf(angle), 0, flat.x * sinf(angle) + flat.z * cosf(angle))
        let normal = way * cosf(lean) + Map3DPoint(0, sinf(lean), 0), right = Map3DPoint.up.cross(way), up = normal.cross(right)
        func model(_ p: Map3DPoint) -> Map3DPoint { Map3DPoint(p.x, -p.z, p.y) }
        let anchor = Map3DTrainBoardAnchor(place: .front, centre: model(target), right: model(right), up: model(up), normal: model(normal), width: 1.2, height: 0.22, depth: 0.006)
        return (camera, Map3DTrainBoard(anchor: anchor, transform: Self.still, destination: says, subject: player))
    }

    /// A pane 4 m across as the sign lies, `back` metres behind its face.
    private func pane(_ board: Map3DTrainBoard, back: Float) throws -> [Map3DVertex] {
        let sign = try XCTUnwrap(board.anchor.placed(by: board.transform)), middle = sign.centre - sign.normal * back
        return [(-2, -2), (2, -2), (2, 2), (-2, -2), (2, 2), (-2, 2)].map { (x: Float, y: Float) in Map3DVertex(middle + sign.right * x + sign.up * y, normal: sign.normal, color: 0) }
    }

    func testTheShaderReadsASignsBytesWhereTheyAre() throws {
        let renderer = try Self.renderer.get()
        let buffer = try XCTUnwrap(renderer.reflection.vertexBindings.first { $0.name == "boards" } as? MTLBufferBinding)
        XCTAssertEqual(buffer.index, 2)
        XCTAssertEqual(buffer.bufferDataSize, MemoryLayout<Instance>.stride)
        let fields = try XCTUnwrap(buffer.bufferStructType)
        for (name, field) in [("middle", \Instance.x), ("slots", \.slots), ("right", \.rightX), ("letters", \.letters), ("up", \.upX), ("service", \.service), ("first", \.first),
                              ("count", \.count), ("scroll", \.scroll), ("round", \.round), ("wordFrom", \.wordFrom), ("wordTo", \.wordTo), ("shares", \.dots)] as [(String, PartialKeyPath<Instance>)] {
            XCTAssertEqual(fields.memberByName(name)?.offset, MemoryLayout<Instance>.offset(of: field), name)
        }
        XCTAssertEqual(renderer.reflection.fragmentBindings.first { $0.name == "dots" }?.index, 2)
        XCTAssertNil(renderer.reflection.fragmentBindings.first { $0.type == .buffer })
    }

    /// Every dot of a short text, one behind a service's colour, and a long
    /// one part way along its run is where the reader looks for it: lit ones
    /// bright, the rest not, none in a mirror or upside down.
    func testEveryDotIsWhereItIsRead() throws {
        let renderer = try Self.renderer.get()
        let long = "Limited Express Kansai Airport via Tennoji and Hineno"
        for (says, seconds, metres, tilt) in [(words(["Fuji 7"]), 0.0, Float(2.2), Float(0)), (words(["Fuji 7"]), 0, 2.2, 55), (words([long]), 7.3, 2.2, 0)] {
            let (camera, board) = view(metres, tilt: tilt, says: says)
            var drawing = Drawing()
            // Texts before it, so it is not at the picture's corner.
            _ = frame(&drawing, (0..<5).map { self.board(words(["N\($0)"])) })
            var drawn = drawing.frame([board], eye: camera.eye, seconds: seconds, lights: 1, reduceMotion: false)
            XCTAssertEqual(drawn.signs.count, 1)
            drawn.signs[0].dots = 255
            drawn.signs[0].face = 0
            let pixels = try renderer.draw(drawn, uniforms(camera)), sign = drawn.signs[0], text = says.texts[0]
            let bitmap = Text.bitmap(text, offset: Int(sign.scroll)), matrix = camera.relative(depthScale: nil)
            XCTAssertEqual(sign.scroll > 0, seconds > 0)
            let count = Int(sign.count), placed = try XCTUnwrap(board.anchor.placed(by: board.transform))
            var lit: [Float] = [], unlit: [Float] = []
            for row in 0..<16 {
                for column in 0..<count {
                    let along = (Float(column) + 0.5) / Float(count) - 0.5, rise = 0.5 - (Float(row) + 0.5) / 16
                    let at = placed.centre + placed.right * (along * placed.width) + placed.up * (rise * placed.height)
                    let c = matrix.viewProjection.columns, p = at - Map3DPoint(matrix.origin.x, matrix.origin.y, matrix.origin.z)
                    let w = c[3] * p.x + c[7] * p.y + c[11] * p.z + c[15]
                    let x = (c[0] * p.x + c[4] * p.y + c[8] * p.z + c[12]) / w, y = (c[1] * p.x + c[5] * p.y + c[9] * p.z + c[13]) / w
                    let px = Int((x + 1) / 2 * Float(renderer.side)), py = Int((1 - y) / 2 * Float(renderer.side))
                    guard (0..<renderer.side).contains(px), (0..<renderer.side).contains(py) else { XCTFail("off the picture"); return }
                    let red = pixels[py * renderer.side + px].x
                    if bitmap[row * 256 + Int(sign.first) + column] > 0 { lit.append(red) } else { unlit.append(red) }
                }
            }
            XCTAssertGreaterThan(lit.count, 50)
            let dim = lit.sorted()[lit.count / 50], bright = unlit.sorted()[unlit.count - 1 - unlit.count / 50]
            print("Decision 2375: \(text) \(tilt)°, \(count) dots: lit \(lit.min()!)–\(lit.max()!), not \(unlit.min()!)–\(unlit.max()!)")
            XCTAssertGreaterThan(dim, bright, text)
        }
    }

    /// Over the glass it lies on, 6 mm off it, from near to far, however far
    /// back it leans and from the side: as whole as with no glass there. What
    /// stands before it hides it.
    func testTheGlassBehindNeverShowsThrough() throws {
        let renderer = try Self.renderer.get()
        for metres: Float in [4, 12, 30, 60, 110, 170] {
            for (pitch, tilt, turn) in [(Float(5), Float(0), Float(0)), (35, 0, 0), (20, 55, 0), (5, 65, 0), (35, 0, 75), (10, 60, 60)] {
                let (camera, board) = view(metres, pitch: pitch, tilt: tilt, turn: turn, says: words(["East"]))
                var drawing = Drawing()
                let drawn = drawing.frame([board], eye: camera.eye, seconds: 0, lights: 1, reduceMotion: false)
                let here = "\(metres) m, \(pitch)° down, leaning \(tilt)°, turned \(turn)°"
                XCTAssertEqual(drawn.signs.count, 1, here)
                let values = uniforms(camera), alone = try renderer.draw(drawn, values), onGlass = try renderer.draw(drawn, behind: try pane(board, back: 0.006), values)
                let shows = alone.count { $0.x > 0 }
                // Farther off a sign so low may fall between the pixels.
                if metres < 100 { XCTAssertGreaterThan(shows, 0, here) }
                XCTAssertEqual(zip(alone, onGlass).count { $0 != $1 }, 0, "\(here): of \(shows)")
                let hidden = try renderer.draw(drawn, behind: try pane(board, back: -0.3), values)
                XCTAssertEqual(hidden.count { $0.x > 0 }, 0, "\(here): what stands 30 cm before it hides it")
            }
        }
    }

    /// The letters and the plain face they give way to are as bright, and
    /// both keep the lamps' amber.
    func testThePlainFaceIsAsBrightAsTheLetters() throws {
        let renderer = try Self.renderer.get()
        let (camera, board) = view(6, says: words(["East 77"]))
        var drawing = Drawing(), drawn = drawing.frame([board], eye: camera.eye, seconds: 0, lights: 1, reduceMotion: false)
        func light(dots: UInt8, face: UInt8, light: UInt8 = 255) throws -> SIMD3<Float> {
            drawn.signs[0].dots = dots
            drawn.signs[0].face = face
            drawn.signs[0].light = light
            let sum = try renderer.draw(drawn, uniforms(camera)).reduce(SIMD4<Float>.zero, +)
            return SIMD3(sum.x, sum.y, sum.z)
        }
        let letters = try light(dots: 255, face: 0), face = try light(dots: 0, face: 255), half = try light(dots: 128, face: 127), day = try light(dots: 255, face: 0, light: 153)
        print("Decision 2375: letters \(letters), face \(face), half \(half), by day \(day)")
        XCTAssertEqual(face.x / letters.x, 1, accuracy: 0.35)
        XCTAssertEqual(half.x / letters.x, 1, accuracy: 0.35)
        XCTAssertLessThan(day.x, letters.x * 0.9)
        XCTAssertGreaterThan(day.x, letters.x * 0.45)
        for colour in [letters, face, day] {
            XCTAssertGreaterThan(colour.x, colour.y)
            XCTAssertGreaterThan(colour.y, colour.z * 1.5, "amber")
        }
    }
    #endif
}
