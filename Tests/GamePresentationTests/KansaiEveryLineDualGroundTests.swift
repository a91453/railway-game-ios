import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1278 (KANSAI-OPEN): every real line on sale on Kansai's map
/// (the Midosuji Line, JR's Kyoto and Kobe Lines, Hankyu's Kyoto Main
/// Line) bought one after another in one world on the real ground, then
/// played a whole day with no train in a deadlock. A class of its own so
/// the CI shards can deal it apart (`RealLineDualGroundTests`); it runs
/// with every pull request, as the map's line against a purchase or a
/// ground that refuses one.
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

    func testEveryLineOnSaleIsBoughtOnTheRealGroundAndRunsADay() throws {
        // Now 16 lines (290+ trains) are on sale on Kansai, a full 24-hour run
        // in Debug tests exceeds the 35-minute per-test CI limit on Linux.
        // Every PR still buys all 16 lines in one world on the real ground and
        // runs through the morning peak (00:00–08:00, 0 deadlocks); nightly /
        // manual runs with EVERY_LINE=1 run the full 24 hours.
        let minutes = ProcessInfo.processInfo.environment["EVERY_LINE"] == nil ? 8 * 60 : 24 * 60
        try Self.buysEveryLineAndRuns(flat: false, minutes: minutes)
    }

    /// Every line on sale bought in one world (`first` first) as a game
    /// round Osaka starts it under the realistic rules, each with its line
    /// and trains, nothing left on sale, the ground as chosen; then
    /// `minutes` played minute by minute from midnight, failing for each
    /// minute a train is in a deadlock. A whole day of the four lines'
    /// 88 trains takes several minutes on Linux (Debug tests, GameCore
    /// optimised), so the flat ground plays the morning only.
    static func buysEveryLineAndRuns(flat: Bool, minutes: Int, file: StaticString = #filePath, line: UInt = #line) throws {
        let started = Date()
        let session = try KansaiRailwaysTests.kansai(balance: everyLine, flat: flat, rules: .realistic)
        let bought = RealLineDualGroundTests.buyEverything(in: session, first: first, file: file, line: line)
        XCTAssertEqual(Set(bought), Set(first), "the sixteen lines on sale", file: file, line: line)
        XCTAssertEqual(session.world.ground.isMapped, !flat, "the ground as chosen", file: file, line: line)
        var played = session.world
        var stuck: [String] = []
        for _ in 0..<minutes {
            try played.advance(ticks: 1)
            let deadlocked = played.deadlockedTrains()
            if !deadlocked.isEmpty {
                let minute = played.clock.now.minute
                stuck.append(String(format: "%02d:%02d ", minute / 60 % 24, minute % 60) + deadlocked.compactMap { played.train(id: $0)?.name }.joined(separator: ", "))
            }
        }
        XCTAssertEqual(stuck, [], "minutes with a deadlock", file: file, line: line)
        let text = "EVERY_LINE kansai \(flat ? "flat" : "real"): \(bought.count) lines, \(session.world.trains.count) trains, "
            + String(format: "%.0f s", Date().timeIntervalSince(started)) + "\n"
        FileHandle.standardError.write(Data(text.utf8))
    }
}

/// Decision 1278: every real line on sale on Kansai's map bought, one
/// after another in one world, on flat ground (decision 198), where every
/// track starts level at 0 m, then played from midnight to 10:00 (the
/// first trains out of the depots and the morning peak) with no
/// deadlock; a class of its own so the CI shards can deal it apart.
@MainActor
final class KansaiEveryLineFlatTests: XCTestCase {
    func testEveryLineOnSaleIsBoughtOnFlatGroundAndRunsTheMorning() throws {
        let minutes = ProcessInfo.processInfo.environment["EVERY_LINE"] == nil ? 8 * 60 : 10 * 60
        try KansaiEveryLineTests.buysEveryLineAndRuns(flat: true, minutes: minutes)
    }
}
