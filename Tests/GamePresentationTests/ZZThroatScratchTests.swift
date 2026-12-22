import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// EXPERIMENT ONLY (not committed).
@MainActor
final class ZZThroatScratchTests: XCTestCase {
    private func say(_ text: String) { FileHandle.standardError.write(Data("SCRATCH \(text)\n".utf8)) }

    func testLay() throws {
        guard let ids = ProcessInfo.processInfo.environment["SCRATCH_LAY"] else { throw XCTSkip("") }
        let m = RealLineAcquisition.metre
        for id in ids.split(separator: ",").map(String.init) {
            for throat in RealLineTerminalThroat.declared where throat.line == id { say("\(id) \(throat.stop) issues \(throat.issues())") }
            for real in [false, true] {
                let round = id.hasPrefix("tra:") ? String(id.dropFirst(4)) : id
                let session = try RealLineAcquisitionTests.game(round: round, balance: Money(1_000_000_000_000), side: 1 << 25, heights: true, rules: .realistic)
                session.depotsOnRealTracks = real
                guard let line = session.buyableRealLines.first(where: { $0.id == id }) else { say("\(id) not on sale"); continue }
                let offer = session.realLineOffer(for: line)
                guard let a = offer.acquisition else { say("\(id) real \(real) REFUSED \(offer.problem ?? "")"); continue }
                let first = a.pieces[0]
                say("\(id) real \(real) laid: pieces \(a.pieces.count) length \(Int((first.distances.last ?? 0) / m)) trains \(a.trains.count)")
                for c in a.pieces where c.crossings == [1] { say("  scissors at \(Int(c.distances[0] / m))..\(Int(c.distances[2] / m))") }
                for stop in [0, a.stops.count - 1] {
                    let p = a.platforms.filter { $0.stop == stop }
                    say("  \(a.stops[stop].name) platforms \(p.map { "\($0.at.piece)@\(Int($0.at.distance / m))+\(Int(Double($0.length) / m))" })")
                    let on = first.distances.last ?? 0
                    let turnouts = Set(a.pieces.dropFirst().flatMap { [$0.start, $0.end] }.compactMap { $0 }.filter { $0.piece == 0 }.map { Int(first.distances[$0.node] / m) }).sorted()
                    say("  turnouts on first near: \(turnouts.filter { stop == 0 ? Double($0) < 2500 : Double($0) > on / m - 2500 })")
                    if a.pieces.count > 1 {
                        let s = a.pieces[1]
                        let t2 = Set(a.pieces.flatMap { [$0.start, $0.end] }.compactMap { $0 }.filter { $0.piece == 1 }.map { Int(s.distances[$0.node] / m) }).sorted()
                        say("  turnouts on piece 1 near: \(t2.filter { stop == 0 ? Double($0) < 2500 : Double($0) > on / m - 2500 })")
                    }
                }
                XCTAssertTrue(session.acquireRealLine(offer), "\(id) \(session.message?.text ?? "")")
            }
        }
    }

    /// Two whole days a minute at a time: the minutes with a deadlock.
    func testDeadlock() throws {
        guard let ids = ProcessInfo.processInfo.environment["SCRATCH_DEADLOCK"] else { throw XCTSkip("") }
        for id in ids.split(separator: ",").map(String.init) {
            var world = try TimetableCheckupWorlds.taiwan(id, rules: ProcessInfo.processInfo.environment["SCRATCH_SIMPLE"] != nil ? .simple : .realistic)
            var minutes = 0, spans: [(Int64, Int64)] = []
            var run: Int64 = 0, longest: Int64 = 0
            while world.clock.now.seconds < 48 * 3_600 {
                try world.advance(ticks: 1)
                if world.deadlockedTrains().isEmpty { run = 0; continue }
                let now = world.clock.now.seconds
                minutes += 1; run += 60; longest = max(longest, run)
                if let last = spans.last, last.1 == now - 60 { spans[spans.count - 1].1 = now } else { spans.append((now, now)) }
            }
            let text = spans.map { String(format: "%02d:%02d-%02d:%02d", $0.0 / 3600, $0.0 % 3600 / 60, $0.1 / 3600, $0.1 % 3600 / 60) }
            var notSent = 0
            for line in world.lines where line.hasRuns { notSent += RunsNotSent.on(0, of: line, at: world.clock.now).count }
            say("DEADLOCK \(id): \(minutes) minutes, longest \(longest) s, not sent day 0 \(notSent), spans \(text)")
        }
    }

    /// `SCRATCH_CHECKUP=<id>[+<id>],...`: the second day's numbers, laid with
    /// (`SCRATCH_PLAIN`) the line's own depots rather than the real ones.
    func testCheckup() throws {
        guard let ids = ProcessInfo.processInfo.environment["SCRATCH_CHECKUP"] else { throw XCTSkip("") }
        let env = ProcessInfo.processInfo.environment
        let rules: NewGameRules = env["SCRATCH_SIMPLE"] != nil ? .simple : .realistic
        for group in ids.split(separator: ",").map(String.init) {
            let list = group.split(separator: "+").map(String.init), id = list[0]
            let side: Int64 = id.hasPrefix("thsr") ? 1 << 25 : id.hasPrefix("tra:") ? 1 << 23 : id == "tymc:A" ? 1 << 22 : 1 << 21
            let round = id.hasPrefix("tra:") ? String(id.dropFirst(4)) : id
            let session = try RealLineAcquisitionTests.game(round: round, balance: Money(1_000_000_000_000), side: side, heights: true, rules: rules)
            for id in list {
                let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, id)
                var laying = session.realLineLaying
                if env["SCRATCH_PLAIN"] != nil { laying.laysRealDepots = false }
                let offer = laying.offer(for: line)
                XCTAssertTrue(session.acquireRealLine(offer), "\(id): \(offer.problem ?? session.message?.text ?? "")")
            }
            var world = session.world
            world.setSpeed(.normal)
            let results = try TimetableCheckup.play(&world, day: 1)
            for r in results {
                say("CHECKUP \(group) \(env["SCRATCH_SIMPLE"] != nil ? "simple" : "realistic") plain \(env["SCRATCH_PLAIN"] != nil): \(r)")
                say("  late \(r.late.map { "\($0)(\(r.lateness[$0]! / 60)m due \((r.starts[$0] ?? 0) % 86400 / 60 / 60):\((r.starts[$0] ?? 0) % 3600 / 60)\(r.outOfDepot.contains($0) ? " depot" : ""))" }) notSent \(r.notSent)")
            }
        }
    }
}
