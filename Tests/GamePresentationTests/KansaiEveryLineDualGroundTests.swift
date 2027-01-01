import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1278 (KANSAI-OPEN): every real line on sale on Kansai's map
/// bought one after another in one world on the real ground, nothing
/// refused and nothing left on sale. A class of its own so the CI shards
/// can deal it apart (`RealLineDualGroundTests`); it runs with every pull
/// request, as the map's line against a purchase or a ground that refuses
/// one.
///
/// Decision 1881: this is the first part. The second,
/// `KansaiEveryLinePart2Tests`, plays the morning with the same sixteen
/// lines, half of them at a time. The halves share no track, which this
/// part checks in the world with all sixteen, so no train of one can hold
/// a train of the other up. With `EVERY_LINE=1` (ci.yml's nightly every-line
/// jobs) all sixteen play the morning in one world.
@MainActor
final class KansaiEveryLineTests: XCTestCase {
    // Decision 1349: fund all sixteen lines, including Nankai bought last.
    static let everyLine = Money(600_000_000_000)

    /// Shin-Osaka's two lines first, the Midosuji Line before JR, as
    /// decision 1273 found the order that once refused the subway (its
    /// grade under the Yodo River), then the Osaka Loop Line (decision
    /// 1300), Hankyu, the Sanyo + Tokaido Shinkansen bundle (decision
    /// 1301), the Hanwa + Kansai Airport + Haruka bundle (decision 1303),
    /// Hanshin and Kintetsu (decision 1333), and Keihan's and Nankai's
    /// lines (decision 1349), each company's two as they are sold.
    static let first = ["osakametro:M", "jrwest:A", "jrwest:O", "hankyu:HK", "sanyoshinkansen:SYK", "tokaidoshinkansen:TK", "jrwest:R", "jrwest:S", "jrwest:HRK", "hanshin:HS", "hanshin:HSN", "kintetsu:A",
                        "keihan:KH", "keihan:KHN", "nankai:NK", "nankai:NKA"]

    /// Decision 1881: the same sixteen lines in two halves that share no
    /// track. Decision 2386: JR, the Shinkansen and Nankai, whose airport
    /// line bought last of the sixteen now comes onto the Kansai Airport
    /// Line's track over Sky Gate Bridge; the subway, Hankyu, Hanshin,
    /// Kintetsu and Keihan. The Hanwa Line's bundle comes first in its half:
    /// after the others its offer takes some eight times as long to work
    /// out (that order is this part's, `first`).
    static let halves = [
        ["jrwest:R", "jrwest:S", "jrwest:HRK", "jrwest:A", "jrwest:O", "sanyoshinkansen:SYK", "tokaidoshinkansen:TK", "nankai:NK", "nankai:NKA"],
        ["osakametro:M", "hankyu:HK", "hanshin:HS", "hanshin:HSN", "kintetsu:A", "keihan:KH", "keihan:KHN"],
    ]

    func testEveryLineOnSaleIsBoughtOnTheRealGround() throws {
        try Self.buysEveryLine(flat: false)
    }

    /// Every line on sale bought in one world (`first` first) as a game
    /// round Osaka starts it under the realistic rules, each with its line
    /// and trains, nothing left on sale, the ground as chosen, and the
    /// `halves` on track apart. With `EVERY_LINE=1` (nightly) all sixteen
    /// then run the morning in that world: too long for a pull request, as
    /// the passengers' routes over the whole network alone take minutes.
    static func buysEveryLine(flat: Bool, file: StaticString = #filePath, line: UInt = #line) throws {
        let started = Date()
        let session = try KansaiRailwaysTests.kansai(balance: everyLine, flat: flat, rules: .realistic)
        let bought = RealLineDualGroundTests.buyEverything(in: session, first: first, file: file, line: line)
        XCTAssertEqual(Set(bought), Set(first), "the sixteen lines on sale", file: file, line: line)
        XCTAssertEqual(session.world.ground.isMapped, !flat, "the ground as chosen", file: file, line: line)
        XCTAssertEqual(halves.flatMap { $0 }.sorted(), first.sorted(), "each line is in one half", file: file, line: line)
        XCTAssertEqual(try linesOnSharedTrack(of: halves, in: session.world), [], "the halves share no track", file: file, line: line)
        try OverseasLineCrossingTests.checkCrossings(in: session.world, file: file, line: line)
        if ProcessInfo.processInfo.environment["EVERY_LINE"] != nil {
            try checkTheMorning(morning(of: session.world), file: file, line: line)
        }
        report("bought", flat: flat, lines: bought.count, in: session.world, since: started)
    }

    /// One half of the lines as it was asked of ``Halves``: bought in one
    /// world, each with its line and trains, only the other half left on
    /// sale, then the morning run.
    static func checkHalf(_ half: Int, of halves: Halves, file: StaticString = #filePath, line: UInt = #line) throws {
        let flat = halves.flat, lines = Self.halves[half]
        let (game, morning) = try halves.half(half)
        let session = game.session, bought = game.purchases.flatMap { $0.offer.bundle.lines.map(\.id) }
        for purchase in game.purchases {
            let id = purchase.offer.bundle.first.id
            XCTAssertTrue(purchase.isBought, "\(id) not bought: \(purchase.offer.problemText(in: .traditionalChinese) ?? purchase.message)", file: file, line: line)
        }
        XCTAssertEqual(bought.sorted(), lines.sorted(), "the half's lines and no other", file: file, line: line)
        XCTAssertEqual(session.buyableRealLines.map(\.id).sorted(), Set(first).subtracting(lines).sorted(), "the other half left on sale", file: file, line: line)
        for id in bought {
            let ran = session.world.acquisition(of: id).flatMap(\.line).flatMap { session.world.line(id: $0) }
            XCTAssertFalse(ran?.assignedTrains.isEmpty ?? true, "\(id) has its line and trains", file: file, line: line)
        }
        XCTAssertEqual(session.world.ground.isMapped, !flat, "the ground as chosen", file: file, line: line)
        try checkTheMorning(morning, file: file, line: line)
        report("half \(half + 1)", flat: flat, lines: bought.count, in: session.world, since: halves.started)
    }

    /// Decision 2531: the two halves of ``halves`` side by side: the offers
    /// of both laid out at once, and each half's morning begun when its
    /// last line is bought. The mornings are most of the time, and one
    /// world's minutes can only be played one after another.
    @MainActor
    final class Halves {
        let flat: Bool, started = Date()
        private let plans: [KansaiBoughtGames.Plan], games: KansaiBoughtGames
        private var begun: [Int: Result<(game: KansaiBoughtGames.Game, morning: PlayedApart<String?>), any Error>] = [:]

        init(flat: Bool) {
            self.flat = flat
            plans = halves.map { .sold($0, .init(balance: everyLine, flat: flat)) }
            games = KansaiBoughtGames(plans)
        }

        /// The half's game and its morning, begun as soon as its last line
        /// is bought; so is the other half's.
        func half(_ half: Int) throws -> (game: KansaiBoughtGames.Game, morning: PlayedApart<String?>) {
            if begun.isEmpty { games.begin(plans) }
            while begun.count < plans.count {
                for other in plans.indices where begun[other] == nil && games.hasMade(plans[other]) {
                    begun[other] = Result {
                        let game = try games.game(plans[other])
                        return (game, morning(of: game.session.world))
                    }
                }
                if begun.count < plans.count { games.buyNext() }
            }
            return try begun[half]!.get()
        }

        func end() {
            for half in begun.values { try? half.get().morning.callOff() }
            begun = [:]
            games.end()
        }
    }

    /// `world` played minute by minute from midnight to 08:00 (the first
    /// trains out of the depots and the morning peak): for each minute, the
    /// trains in a deadlock then, if any.
    private static func morning(of world: GameWorld) -> PlayedApart<String?> {
        PlayedApart(world, until: world.clock.now.seconds + 8 * GameTime.secondsPerHour) { played, _ in
            let deadlocked = played.deadlockedTrains()
            guard !deadlocked.isEmpty else { return nil }
            let minute = played.clock.now.minute
            return String(format: "%02d:%02d ", minute / 60 % 24, minute % 60) + deadlocked.compactMap { played.train(id: $0)?.name }.joined(separator: ", ")
        }
    }

    /// Fails for each minute of `morning` a train is in a deadlock.
    private static func checkTheMorning(_ morning: PlayedApart<String?>, file: StaticString, line: UInt) throws {
        let minutes = try morning.all().minutes
        XCTAssertEqual(minutes.count, 8 * 60, "every minute played", file: file, line: line)
        XCTAssertEqual(minutes.compactMap(\.look), [], "minutes with a deadlock", file: file, line: line)
    }

    /// The lines of `groups` whose track a train could reach, or stand too
    /// close to, from the track of a line of another group: track joined at
    /// its nodes, and track that fouls (`TrackFouling`), is one piece.
    private static func linesOnSharedTrack(of groups: [[String]], in world: GameWorld) throws -> [String] {
        var above: [TrackEdgeID: TrackEdgeID] = [:]
        func top(_ edge: TrackEdgeID) -> TrackEdgeID {
            var edge = edge
            while let next = above[edge] { edge = next }
            return edge
        }
        func join(_ a: TrackEdgeID, _ b: TrackEdgeID) {
            let (a, b) = (top(a), top(b))
            if a != b { above[a] = b }
        }
        var atNode: [TrackNodeID: TrackEdgeID] = [:]
        for edge in world.network.edges {
            for node in [edge.from, edge.to] {
                if let other = atNode[node] { join(edge.id, other) } else { atNode[node] = edge.id }
            }
        }
        for (span, others) in world.network.foulingSpans {
            for other in others { join(span.edge, other.edge) }
        }
        var groupsOnPiece: [TrackEdgeID: Set<Int>] = [:]
        var piecesOfLine: [String: Set<TrackEdgeID>] = [:]
        for (index, group) in groups.enumerated() {
            for id in group {
                let track = try XCTUnwrap(world.acquisition(of: id)?.track, "\(id) laid its track")
                XCTAssertFalse(track.isEmpty, "\(id) laid its track")
                let pieces = Set(track.map(top))
                piecesOfLine[id] = pieces
                for piece in pieces { groupsOnPiece[piece, default: []].insert(index) }
            }
        }
        return piecesOfLine.filter { $0.value.contains { groupsOnPiece[$0]!.count > 1 } }.keys.sorted()
    }

    private static func report(_ what: String, flat: Bool, lines: Int, in world: GameWorld, since started: Date) {
        let text = "EVERY_LINE kansai \(flat ? "flat" : "real") \(what): \(lines) lines, \(world.trains.count) trains, "
            + String(format: "%.0f s", Date().timeIntervalSince(started)) + "\n"
        FileHandle.standardError.write(Data(text.utf8))
    }
}

/// Decision 1881: the second part of `KansaiEveryLineTests`, each half of
/// the sixteen lines played through the morning on the real ground; a class
/// of its own so the CI shards can deal it apart.
@MainActor
final class KansaiEveryLinePart2Tests: XCTestCase {
    private static var halves: KansaiEveryLineTests.Halves?

    private static func bothHalves() -> KansaiEveryLineTests.Halves {
        let both = halves ?? KansaiEveryLineTests.Halves(flat: false)
        halves = both
        return both
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            halves?.end()
            halves = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    func testJRTheShinkansenAndNankaiRunTheMorning() throws {
        try KansaiEveryLineTests.checkHalf(0, of: Self.bothHalves())
    }

    func testTheSubwayHankyuHanshinKintetsuAndKeihanRunTheMorning() throws {
        try KansaiEveryLineTests.checkHalf(1, of: Self.bothHalves())
    }
}

/// Decision 1278: every real line on sale on Kansai's map bought, one
/// after another in one world, on flat ground (decision 198), where every
/// track starts level at 0 m; a class of its own so the CI shards can deal
/// it apart. Its second part plays the morning (decision 1881).
@MainActor
final class KansaiEveryLineFlatTests: XCTestCase {
    func testEveryLineOnSaleIsBoughtOnFlatGround() throws {
        try KansaiEveryLineTests.buysEveryLine(flat: true)
    }
}

/// Decision 1881: the second part of `KansaiEveryLineFlatTests`, each half
/// of the sixteen lines played through the morning on flat ground.
@MainActor
final class KansaiEveryLineFlatPart2Tests: XCTestCase {
    private static var halves: KansaiEveryLineTests.Halves?

    private static func bothHalves() -> KansaiEveryLineTests.Halves {
        let both = halves ?? KansaiEveryLineTests.Halves(flat: true)
        halves = both
        return both
    }

    override class func tearDown() {
        MainActor.assumeIsolated {
            halves?.end()
            halves = nil
            GameSession.letWaitingRunsAheadEnd()
        }
        super.tearDown()
    }

    func testJRTheShinkansenAndNankaiRunTheMorning() throws {
        try KansaiEveryLineTests.checkHalf(0, of: Self.bothHalves())
    }

    func testTheSubwayHankyuHanshinKintetsuAndKeihanRunTheMorning() throws {
        try KansaiEveryLineTests.checkHalf(1, of: Self.bothHalves())
    }
}
