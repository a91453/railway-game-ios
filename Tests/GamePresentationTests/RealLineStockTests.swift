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
            "tmrt:TG": "taichungGreen", "krtc:KO": "kaohsiung", "krtc:KR": "kaohsiung", "trtc:Y": "circular610",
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

    /// Dual-fleet real lines (Kyushu Shinkansen, Relay Kamome,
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
            Case(realLine: "jrkyushu:RK",
                 evenKey: Map3DKyushu885.key, oddKey: Map3DKyushu787.key,
                 evenNameZh: "885 系", oddNameZh: "787 系",
                 lineNameZh: "885／787 系", lineNameEn: "Series 885 / 787", lineNameJa: "885／787系"),
            Case(realLine: "jrkyushu:NS",
                 evenKey: Map3DKyushu787.key, oddKey: Map3DKyushu783.key,
                 evenNameZh: "787 系", oddNameZh: "783 系",
                 lineNameZh: "787／783 系", lineNameEn: "Series 787 / 783", lineNameJa: "787／783系"),
            Case(realLine: "keihan:KHN",
                 evenKey: Map3DKeihan3000.key, oddKey: Map3DKeihan13000.key,
                 evenNameZh: "京阪 3000 系", oddNameZh: "京阪 13000 系",
                 lineNameZh: "京阪 3000 系／13000 系", lineNameEn: "Keihan Series 3000 / 13000", lineNameJa: "京阪3000系・13000系"),
            Case(realLine: "nankai:NK",
                 evenKey: Map3DNankai8300.key, oddKey: Map3DNankai12000.key,
                 evenNameZh: "南海 8300 系", oddNameZh: "南海 12000 系",
                 lineNameZh: "南海 8300 系／12000 系", lineNameEn: "Nankai Series 8300 / 12000", lineNameJa: "南海8300系・12000系"),
            Case(realLine: "tokaidoshinkansen:TK",
                 evenKey: Map3DN700S.key, oddKey: Map3DN700A.key,
                 evenNameZh: "N700S", oddNameZh: "N700A",
                 lineNameZh: "N700S／N700A", lineNameEn: "N700S / N700A", lineNameJa: "N700S・N700A"),
            Case(realLine: "fksubway:K",
                 evenKey: Map3DFukuokaAirportLine.key, oddKey: Map3DKyushu305.key,
                 evenNameZh: "福岡市地鐵空港線列車", oddNameZh: "JR 九州 305 系",
                 lineNameZh: "福岡市地鐵空港線／JR 九州 305 系", lineNameEn: "Fukuoka subway Airport line / JR Kyushu 305 series", lineNameJa: "福岡市地下鉄空港線・JR九州305系"),
            Case(realLine: "kumamotocity:A",
                 evenKey: Map3DKumamotoTram.key, oddKey: Map3DKumamotoTram1200.key,
                 evenNameZh: "熊本市電低地板電車", oddNameZh: "熊本市電 1200／1350 形",
                 lineNameZh: "熊本市電", lineNameEn: "Kumamoto City Tram", lineNameJa: "熊本市電"),
            // Decision 2450: the forest railway's classic train and Evi.
            Case(realLine: "afr:AFR_ALISHAN",
                 evenKey: "ALISHAN", oddKey: Map3DAlishanEvi.key,
                 evenNameZh: "阿里山林鐵登山列車", oddNameZh: "森里號（Evi）",
                 lineNameZh: "阿里山號 DL-38／森里號（Evi）", lineNameEn: "Alishan DL-38 / Evi (Senli)", lineNameJa: "阿里山号 DL-38／森里号（Evi）"),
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

    /// Decision 1596 (REVIEW-L55 P2-1): a bought line's trains look up its
    /// ``Map3DRealTrains/Formation/runs`` by their own number only on the
    /// Kansai lines whose every fourth train runs a third fleet. The Hohi
    /// Line's runs and the Sanyo Shinkansen's are the runs of the line's
    /// day: a bought Hohi Line train 4 off the ASO BOY!'s runs stays a
    /// KiHa 185, and bought Sanyo Shinkansen trains 2 and 6 stay sixteen-car
    /// N700S, not Kyushu's eight-car N700 or the 500 series.
    func testRunsFollowTheTrainNumberOnlyOnKansaisThirdFleetLines() throws {
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "jrkyushu:HH", number: 4), Map3DKyushuKiha185.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "jrkyushu:HH", number: 0), Map3DKyushuKiha185.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "jrkyushu:HH", number: 12), Map3DKyushuKiha185.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "sanyoshinkansen:SYK", number: 2), Map3DN700S.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "sanyoshinkansen:SYK", number: 6), Map3DN700S.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "sanyoshinkansen:SYK", number: 3), Map3DN700A.key)
        // Decision 1755 & decision 1843: the Hakata side's runs are its day's
        // too, and bought trains alternate sixteen-car N700S (even) and N700A (odd).
        for number in 0..<8 {
            let expectedShinkansen = number % 2 != 0 ? Map3DN700A.key : Map3DN700S.key
            XCTAssertEqual(RealLineStock.setKey(ofRealLine: "sanyoshinkansen:SY", number: number), expectedShinkansen, "\(number)")
            XCTAssertEqual(RealLineStock.setKey(ofRealLine: "tokaidoshinkansen:TK", number: number), expectedShinkansen, "\(number)")
        }
        // The Kansai lines' third fleets by train number, as before.
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "hanshin:HS", number: 2), Map3DHanshin8000.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "hanshin:HS", number: 4), Map3DHanshin1000.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "hanshin:HS", number: 1), Map3DHanshin5700.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "osakametro:C", number: 6), Map3DOsakaMetro30000A.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "osakametro:C", number: 4), Map3DOsakaMetro400.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "osakametro:C", number: 5), Map3DOsakaMetro20.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "kitaosaka:NB", number: 2), Map3DKitaOsaka8000.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "kitaosaka:NB", number: 4), Map3DKitaOsaka9000.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "keihan:KH", number: 2), Map3DKeihan3000.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "keihan:KH", number: 4), Map3DKeihan8000.key)
        XCTAssertEqual(RealLineStock.setKey(ofRealLine: "keihan:KH", number: 1), Map3DKeihan13000.key)

        // The same through ``RealLineStock/setKeys(in:)``, each line bought
        // with trains numbered past 6.
        let expected: [String: (Int) -> String] = [
            "jrkyushu:HH": { _ in Map3DKyushuKiha185.key },
            "sanyoshinkansen:SYK": { $0 % 2 != 0 ? Map3DN700A.key : Map3DN700S.key },
            "hanshin:HS": { $0 % 4 == 2 ? Map3DHanshin8000.key : $0 % 2 != 0 ? Map3DHanshin5700.key : Map3DHanshin1000.key },
            "osakametro:C": { $0 % 4 == 2 ? Map3DOsakaMetro30000A.key : $0 % 2 != 0 ? Map3DOsakaMetro20.key : Map3DOsakaMetro400.key },
            "kitaosaka:NB": { $0 % 4 == 2 ? Map3DKitaOsaka8000.key : $0 % 2 != 0 ? Map3DOsakaMetro30000.key : Map3DKitaOsaka9000.key },
            "keihan:KH": { $0 % 4 == 2 ? Map3DKeihan3000.key : $0 % 2 != 0 ? Map3DKeihan13000.key : Map3DKeihan8000.key },
        ]
        let track = TestLine(tiles: 7, row: 1)
        for (realLine, key) in expected {
            var world = try makeWorld(width: 8_192, height: 4_096, balance: 10_000_000, speed: .normal)
            try track.build(in: &world)
            let alpha = try track.buildStation(named: "Alpha", beside: 1, at: 0, in: &world)
            let beta = try track.buildStation(named: "Beta", beside: 3, at: 0, in: &world)
            let line = try world.createLine(named: realLine, stops: [alpha, beta])
            var trains: [TrainID] = []
            while trains.count < 10 {
                let train = try world.purchaseTrain(named: "T\(trains.count)").id
                try world.assignTrain(train, to: line.id)
                trains.append(train)
            }
            XCTAssertTrue(trains.contains { $0.rawValue == 4 } && trains.contains { $0.rawValue == 6 }, realLine)
            world.acquisitions.append(LineAcquisition(realLine: realLine, line: line.id, day: 0, value: .zero))
            let keys = RealLineStock.setKeys(in: world)
            for train in trains {
                XCTAssertEqual(keys[train], key(train.rawValue), "\(realLine): train \(train.rawValue)")
            }
        }
    }

    /// Decision 1596 (REVIEW-L55 P3-5): a bought line's stock names every
    /// fleet it is drawn as: the Chuo Line's 30000A, the Kita-Osaka
    /// Kyuko's 8000, the Hanshin Main Line's 5700 and 8000 and the Hankyu
    /// Kyoto Main Line's 1300, in all three languages.
    func testBoughtLinesNameEachFleetTheyRun() {
        let names: [(String, String, String, String)] = [
            ("osakametro:C", "Series 400 / 20 / 30000A", "400 系／20 系／30000A 系", "400系／20系／30000A系"),
            ("kitaosaka:NB", "Kita-Osaka 9000 / 8000, Osaka Metro 30000", "北大阪急行 9000 形／8000 形、大阪 Metro 30000 系", "北大阪急行9000形・8000形、Osaka Metro 30000系"),
            ("hanshin:HS", "Hanshin Series 1000 / 5700 / 8000", "阪神 1000 系／5700 系／8000 系", "阪神1000系／5700系／8000系"),
            ("hankyu:HK", "Hankyu Series 2300 / 1300", "阪急 2300 系／1300 系", "阪急2300系／1300系"),
            // Decision 1765: the fleets decision 1755 gave the Hanshin
            // Namba, Kintetsu and Sanyo Shinkansen lines; the Tokaido
            // Shinkansen the N700S only, the 700 series retired.
            ("hanshin:HSN", "Hanshin Series 1000, Kintetsu 5820 / 9020", "阪神 1000 系、近鐵 5820 系／9020 系", "阪神1000系、近鉄5820系・9020系"),
            ("kintetsu:A", "Kintetsu Series 5820 / 9020 / 8A", "近鐵 5820 系／9020 系／8A 系", "近鉄5820系・9020系・8A系"),
            ("sanyoshinkansen:SY", "N700S / N700A / N700 / Series 500", "N700S／N700A／N700／500 系", "N700S・N700A・N700・500系"),
            ("sanyoshinkansen:SYK", "N700S / N700A / N700 / Series 500", "N700S／N700A／N700／500 系", "N700S・N700A・N700・500系"),
            ("tokaidoshinkansen:TK", "N700S / N700A", "N700S／N700A", "N700S・N700A"),
            ("fksubway:K", "Fukuoka subway Airport line / JR Kyushu 305 series", "福岡市地鐵空港線／JR 九州 305 系", "福岡市地下鉄空港線・JR九州305系"),
            ("nagasakitram:1", "Nagasaki Tram 200 / 300 / 3000 / 5000 / 6000 types", "長崎電氣軌道 200／300／3000／5000／6000 形", "長崎電気軌道 200・300・3000・5000・6000形"),
            ("kagoshimatram:1", "Kagoshima City Tram 1000 / 7000 / 7500 / 9500 types", "鹿兒島市電 1000／7000／7500／9500 形", "鹿児島市電 1000・7000・7500・9500形"),
            ("keihan:KH", "Keihan Series 8000 / 3000 / 13000", "京阪 8000 系／3000 系／13000 系", "京阪8000系・3000系・13000系"),
            ("keihan:KHN", "Keihan Series 3000 / 13000", "京阪 3000 系／13000 系", "京阪3000系・13000系"),
            ("nankai:NK", "Nankai Series 8300 / 12000", "南海 8300 系／12000 系", "南海8300系・12000系"),
        ]
        for (line, english, chinese, japanese) in names {
            XCTAssertEqual(RealLineStock.lineName(ofRealLine: line, in: .english), english, line)
            XCTAssertEqual(RealLineStock.lineName(ofRealLine: line, in: .traditionalChinese), chinese, line)
            XCTAssertEqual(RealLineStock.lineName(ofRealLine: line, in: .japanese), japanese, line)
        }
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
