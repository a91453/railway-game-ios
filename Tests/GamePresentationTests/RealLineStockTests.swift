import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 536, the author's question of 2026-11-01: a real line bought
/// kept none of its own trains: the TRA branch lines' were drawn as a
/// three-car urban EMU, the Danhai light rail's as the green tram. Now
/// they are drawn, and named, as the line's own stock, as before they were
/// bought, and so is a train put on the line later.
@MainActor
final class RealLineStockTests: XCTestCase {
    /// Each line on sale, the set its trains are drawn as: the one its
    /// trains are drawn as before it is bought.
    func testEachLineOnSaleKeepsItsOwnStock() {
        let expected: [String: String] = [
            "tra:PINGXI": "dieselRailcar", "tra:JIJI": "dieselRailcar", "tra:NEIWAN": "dieselRailcar", "tra:SHENAO": "dieselRailcar",
            "tra:LIUJIA": "emu800", "tra:SHALUN": "emu800",
            "ntdlrt:V": "danhaiLRT", "ntdlrt:VB": "danhaiLRT", "ntalrt:K": "ankengLRT",
            "trtc:R_XBT": "metroC371", "trtc:G_XBT": "metroC371", "trtc:BR": "wenhu370", "sanying:LB": Map3DTrainSet.sanyingKey,
        ]
        for (line, key) in expected {
            XCTAssertEqual(RealLineStock.setKey(ofRealLine: line), key, line)
            XCTAssertNotNil(Map3DTrainSet.named(key), "\(line): \(key) has a set")
            XCTAssertNotNil(RealLineStock.lineName(ofSet: key, in: .traditionalChinese), "\(line): \(key) has a name")
        }
        XCTAssertNil(RealLineStock.setKey(ofRealLine: "bus"))
    }

    /// The Neiwan Line bought: its three-car trains are DR1000s, three
    /// cars and all, not the urban EMU nor the DR3100; and so is a train
    /// put on it afterwards. Its cards say so.
    func testTheNeiwanLineRunsItsDR1000s() throws {
        let world = try bought("tra:NEIWAN", round: "NEIWAN")
        try check(world, line: "tra:NEIWAN", key: "dieselRailcar", set: "dieselRailcar", train: "DR1000 柴油客車", row: "DR1000 柴油客車")
    }

    /// The Danhai light rail's Green Mountain Line bought: its own trains,
    /// not the green tram.
    func testTheDanhaiLineRunsItsOwnTrains() throws {
        let world = try bought("ntdlrt:V", round: "ntdlrt:V")
        try check(world, line: "ntdlrt:V", key: "danhaiLRT", set: "danhaiLRT", train: "淡海輕軌列車", row: "淡海輕軌列車")
    }

    private func bought(_ id: String, round: String) throws -> GameWorld {
        let session = try RealLineAcquisitionTests.game(round: round, side: 1 << 21)
        let line = try XCTUnwrap(session.buyableRealLines.first { $0.id == id }, "\(id) on sale")
        XCTAssertTrue(session.acquireRealLine(session.realLineOffer(for: line)), session.message?.text ?? "")
        // A train bought later and put on the line, standing where its
        // first train does.
        var world = session.world
        let lineID = try XCTUnwrap(world.acquisition(of: id)?.line)
        let first = try XCTUnwrap(world.line(id: lineID)?.assignedTrains.first)
        let cars = try XCTUnwrap(world.train(id: first)).cars
        let later = try world.purchaseTrain(named: "Later").id
        try world.setTrainCars(later, to: cars)
        try world.assignTrain(later, to: lineID)
        return world
    }

    private func check(_ world: GameWorld, line id: String, key: String, set: String, train: String, row: String) throws {
        let lineID = try XCTUnwrap(world.acquisition(of: id)?.line)
        let trains = try XCTUnwrap(world.line(id: lineID)?.assignedTrains)
        XCTAssertGreaterThan(trains.count, 1)
        let keys = RealLineStock.setKeys(in: world)
        let heights = Map3DTrains.Heights(world: world)
        for train in trains {
            XCTAssertEqual(keys[train], key, "\(id): train \(train.rawValue)")
            let cars = try XCTUnwrap(world.train(id: train)).cars
            let drawn = Map3DTrainSet.set(forKey: Map3DTrainSet.variant(of: keys[train] ?? "", number: train.rawValue), count: cars)
            XCTAssertEqual(drawn?.key, set, "\(id): train \(train.rawValue), \(cars) cars")
            if world.train(id: train)?.position != nil { XCTAssertEqual(heights.type(of: train), key) }
        }
        XCTAssertEqual(world.boughtStockText(of: trains[0], in: .traditionalChinese), train)
        XCTAssertTrue(world.lineTrainsRowText(lineID, in: .traditionalChinese).contains(row), world.lineTrainsRowText(lineID, in: .traditionalChinese))
        // A train of no line bought is not named.
        let own = world.trains.first { !trains.contains($0.id) }
        if let own { XCTAssertNil(world.boughtStockText(of: own.id, in: .traditionalChinese)) }
    }

    /// Dual-fleet real lines (Kyushu Shinkansen, Sanyo Shinkansen, Relay Kamome,
    /// Songshan-Xindian Line) split between primary and alternate stock by train
    /// number after acquisition, matching unbought ``Map3DRealTrains``, with
    /// matching names and the 800 series' fixed six-car formation.
    func testDualFleetBoughtLinesSplitBetweenPrimaryAndAlternateStock() throws {
        struct Case {
            let realLine: String
            let evenKey: String
            let oddKey: String
            let evenNameZh: String
            let oddNameZh: String
            let lineNameZh: String
            let lineNameEn: String
            let lineNameJa: String
        }
        let cases: [Case] = [
            Case(realLine: "kyushushinkansen:KS",
                 evenKey: Map3DKyushuN700.key, oddKey: Map3DKyushu800.key,
                 evenNameZh: "N700", oddNameZh: "800 系",
                 lineNameZh: "N700／800 系", lineNameEn: "N700 / Series 800", lineNameJa: "N700／800系"),
            Case(realLine: "sanyoshinkansen:SY",
                 evenKey: Map3DN700S.key, oddKey: Map3DSeries700.key,
                 evenNameZh: "N700S", oddNameZh: "700 系",
                 lineNameZh: "N700S／700 系", lineNameEn: "N700S / Series 700", lineNameJa: "N700S／700系"),
            Case(realLine: "jrkyushu:RK",
                 evenKey: Map3DKyushu885.key, oddKey: Map3DKyushu787.key,
                 evenNameZh: "885 系", oddNameZh: "787 系",
                 lineNameZh: "885／787 系", lineNameEn: "Series 885 / 787", lineNameJa: "885／787系"),
        ]

        let track = TestLine(tiles: 7, row: 1)
        for entry in cases {
            var world = try makeWorld(width: 8_192, height: 4_096, balance: 10_000_000, speed: .normal)
            try track.build(in: &world)
            let alpha = try track.buildStation(named: "Alpha", beside: 1, at: 0, in: &world)
            let beta = try track.buildStation(named: "Beta", beside: 3, at: 0, in: &world)
            let line = try world.createLine(named: entry.realLine, stops: [alpha, beta])
            let t1 = try world.purchaseTrain(named: "T1").id
            let t2 = try world.purchaseTrain(named: "T2").id
            try world.assignTrain(t1, to: line.id)
            try world.assignTrain(t2, to: line.id)
            world.acquisitions.append(LineAcquisition(realLine: entry.realLine, line: line.id, day: 0, value: .zero))

            let odd = t1.rawValue % 2 != 0 ? t1 : t2
            let even = t1.rawValue % 2 == 0 ? t1 : t2
            XCTAssertNotEqual(odd, even, entry.realLine)

            let keys = RealLineStock.setKeys(in: world)
            XCTAssertEqual(keys[even], entry.evenKey, "\(entry.realLine) even")
            XCTAssertEqual(keys[odd], entry.oddKey, "\(entry.realLine) odd")
            XCTAssertEqual(RealLineStock.setKey(ofRealLine: entry.realLine, number: even.rawValue), entry.evenKey)
            XCTAssertEqual(RealLineStock.setKey(ofRealLine: entry.realLine, number: odd.rawValue), entry.oddKey)

            XCTAssertEqual(world.boughtStockText(of: even, in: .traditionalChinese), entry.evenNameZh, entry.realLine)
            XCTAssertEqual(world.boughtStockText(of: odd, in: .traditionalChinese), entry.oddNameZh, entry.realLine)
            XCTAssertEqual(world.boughtStockText(ofLine: line.id, in: .traditionalChinese), entry.lineNameZh, entry.realLine)
            XCTAssertEqual(world.boughtStockText(ofLine: line.id, in: .english), entry.lineNameEn, entry.realLine)
            XCTAssertEqual(world.boughtStockText(ofLine: line.id, in: .japanese), entry.lineNameJa, entry.realLine)
        }

        // Songshan-Xindian Line: C381 (even) and C371 (odd).
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "trtc:G", number: 2), "metroC381")
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "trtc:G", number: 1), "metroC371")

        // Kyushu Shinkansen 800 series draws six cars even when the line's
        // bought trains are eight-car sets in GameCore; the N700 draws eight.
        let pack = Map3DModelPack.standard
        XCTAssertEqual(pack.layout(forType: Map3DKyushu800.key, count: 8)?.count, Map3DKyushu800.cars)
        XCTAssertEqual(pack.layout(forType: Map3DKyushuN700.key, count: 8)?.count, Map3DKyushuN700.cars)
    }
}

/// Decision 536's screenshot scene builds: its two bought lines' trains
/// on the track, drawn as their real lines' stock.
@MainActor
final class RealLineStockSceneTests: XCTestCase {
    func testTheAcquiredSceneDrawsTheRealStock() throws {
        let world = ScreenshotScene.acquired.make(in: .traditionalChinese)
        let keys = RealLineStock.setKeys(in: world)
        for (real, key) in zip(ScreenshotScene.acquiredLines, ["dieselRailcar", "danhaiLRT"]) {
            let line = try XCTUnwrap(world.acquisition(of: real)?.line, real)
            let trains = try XCTUnwrap(world.line(id: line)?.assignedTrains)
            XCTAssertFalse(trains.isEmpty, real)
            XCTAssertTrue(trains.contains { world.train(id: $0)?.position != nil }, "\(real): a train on the track")
            for train in trains { XCTAssertEqual(keys[train], key, real) }
        }
    }
}
