@testable import GamePresentation
import XCTest

/// Decision 2066: ``StationPassportJournalSpec`` and
/// ``StationPassportJournalEngine``. Android has the same cases with the same
/// numbers in `StationPassportJournalEngineTest.kt`, and both answer the same
/// 90,000 random questions with the same checksums.
final class StationPassportJournalTests: XCTestCase {
    private typealias Spec = StationPassportJournalSpec
    private typealias Engine = StationPassportJournalEngine

    private func station(_ id: String, _ region: StationPassportRegion = .taiwan, _ kind: StationPassportKind = .ordinary,
                         stops: Int64 = 0, passengers: Int64 = 0, stamped: Bool = false) -> StationPassportInput {
        StationPassportInput(id: id, region: region, kind: kind, stops: stops, passengers: passengers, isStamped: stamped)
    }

    /// `count` stations of `region`, the first `collected` of them visited once.
    private func many(_ count: Int, collected: Int, _ region: StationPassportRegion = .taiwan) -> [StationPassportInput] {
        (0..<count).map { station("s\($0)", region, stops: $0 < collected ? 1 : 0) }
    }

    // MARK: Levels

    func testLevelsAtEachThreshold() {
        let expected: [(Int64, StationPassportLevel)] = [
            (.min, .uncollected), (-1, .uncollected), (0, .uncollected), (1, .ink), (9, .ink), (10, .bronze), (49, .bronze),
            (50, .silver), (199, .silver), (200, .gold), (.max, .gold),
        ]
        for (stops, level) in expected {
            XCTAssertEqual(Engine.level(stops: stops, passengers: 0, isStamped: false), level, "\(stops)")
        }
    }

    func testPassengersReachBronzeAndNoFurther() {
        XCTAssertEqual(Engine.level(stops: 0, passengers: -5, isStamped: false), .uncollected)
        XCTAssertEqual(Engine.level(stops: 0, passengers: 1, isStamped: false), .ink)
        XCTAssertEqual(Engine.level(stops: 0, passengers: 999, isStamped: false), .ink)
        XCTAssertEqual(Engine.level(stops: 0, passengers: 1_000, isStamped: false), .bronze)
        XCTAssertEqual(Engine.level(stops: 49, passengers: .max, isStamped: false), .bronze)
    }

    func testAStampOnceCollectedIsInkAtLeast() {
        XCTAssertEqual(Engine.level(stops: 0, passengers: 0, isStamped: true), .ink)
        XCTAssertEqual(Engine.level(stops: .min, passengers: .min, isStamped: true), .ink)
        XCTAssertEqual(Engine.level(stops: 50, passengers: 0, isStamped: true), .silver)
    }

    func testWhatIsLeftToTheNextLevel() {
        let new = Engine.stamp(station("a", stops: -7, passengers: .min))
        XCTAssertEqual([new.stops, new.passengers, new.stopsToNext, new.progressPermille], [0, 0, 1, 0])
        XCTAssertNil(new.passengersToNext)
        XCTAssertFalse(new.isCollected)
        // Bronze is as near as the nearer of its two ways.
        let byPeople = Engine.stamp(station("a", stops: 3, passengers: 940))
        XCTAssertEqual([byPeople.stopsToNext, byPeople.passengersToNext, byPeople.progressPermille], [7, 60, 940])
        let byStops = Engine.stamp(station("a", stops: 9, passengers: 100))
        XCTAssertEqual([byStops.stopsToNext, byStops.passengersToNext, byStops.progressPermille], [1, 900, 900])
        let silver = Engine.stamp(station("a", stops: 199, passengers: .max))
        XCTAssertEqual([silver.stopsToNext, silver.passengersToNext, silver.progressPermille], [1, nil, 995])
        let gold = Engine.stamp(station("a", stops: .max, passengers: .max))
        XCTAssertEqual([gold.stopsToNext, gold.passengersToNext, gold.progressPermille], [0, nil, 1_000])
        XCTAssertTrue(gold.isCollected)
    }

    // MARK: Designs

    func testHashIsFNV1a() {
        // The published test vectors have no region before them, so the hash
        // is worked out here from its definition.
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in Array("大阪".utf8) + [255] + Array("kansai".utf8) { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
        XCTAssertEqual(Engine.stableHash(id: "大阪", region: .kansai), hash)
    }

    func testDesignsAreFixedForGood() {
        let designs: [(String, StationPassportRegion, StationPassportKind)] = [
            ("台北", .taiwan, .signatureTerminus), ("猴硐", .taiwan, .ordinary), ("金鐘", .hongKong, .interchangeHub),
            ("博多", .kyushuYamaguchi, .signatureTerminus), ("門司港", .kyushuYamaguchi, .culturalLandmark),
            ("大阪", .kansai, .interchangeHub), ("Rovaniemi", .rovaniemi, .signatureTerminus), ("Kemijärvi", .rovaniemi, .ordinary),
        ]
        let lines = designs.map { id, region, kind in
            let design = Engine.design(id: id, region: region, kind: kind)
            return "\(id) \(design.frame.rawValue) \(design.colorSlot) \(design.rays)-\(design.rings)-\(design.glyph) \(design.serialText)"
        }
        XCTAssertEqual(lines, [
            "台北 stationWindow 0 9-2-8 9575",
            "猴硐 circle 2 5-1-14 9350",
            "金鐘 octagon 5 9-4-11 8614",
            "博多 stationWindow 1 3-2-15 8389",
            "門司港 vermilionTorii 7 8-1-6 6951",
            "大阪 stationWindow 3 10-2-9 0818",
            "Rovaniemi snowflakeArctic 1 6-2-5 6664",
            "Kemijärvi circle 6 9-2-14 6559",
        ])
    }

    func testDesignPartsStayInRange() {
        var serials = Set<Int>(), motifs = Set<Int>(), colors = Set<Int>(), shapes = Set<[Int]>()
        for index in 0..<60_000 {
            let design = Engine.design(id: "s\(index)", region: .taiwan, kind: .ordinary)
            serials.insert(design.serial)
            motifs.insert(design.motif)
            colors.insert(design.colorSlot)
            shapes.insert([design.rays, design.rings, design.glyph])
            XCTAssertEqual(design.serialText.count, 4)
        }
        XCTAssertTrue(serials.allSatisfy { (1...9_999).contains($0) })
        XCTAssertEqual(motifs, Set(0..<512))
        XCTAssertEqual(colors, Set(0..<8))
        XCTAssertEqual(Set(shapes.map { $0[0] }), Set(3...10))
        XCTAssertEqual(Set(shapes.map { $0[1] }), Set(1...4))
        XCTAssertEqual(Set(shapes.map { $0[2] }), Set(0..<16))
        XCTAssertEqual(shapes.count, 512, "each motif is a shape of its own")
        XCTAssertEqual(Spec.motifCount, UInt64(Spec.rayCount * Spec.ringCount * Spec.glyphCount))
        let small = StationPassportDesign(frame: .circle, colorSlot: 0, motif: 0, serial: 7)
        XCTAssertEqual(small.serialText, "0007")
    }

    func testKindChangesOnlyTheFrame() {
        for index in 0..<200 {
            let all = StationPassportKind.allCases.map { Engine.design(id: "s\(index)", region: .kansai, kind: $0) }
            XCTAssertEqual(Set(all.map(\.serial)).count, 1)
            XCTAssertEqual(Set(all.map(\.motif)).count, 1)
            XCTAssertEqual(Set(all.map(\.colorSlot)).count, 1)
        }
    }

    func testFramesBelongToTheirPlaces() {
        for region in StationPassportRegion.allCases {
            for kind in StationPassportKind.allCases {
                let frames = Spec.frames(region: region, kind: kind)
                XCTAssertFalse(frames.isEmpty)
                if frames.contains(.vermilionTorii) {
                    XCTAssertTrue(region == .kansai || region == .kyushuYamaguchi)
                    XCTAssertEqual(kind, .culturalLandmark)
                }
                if frames.contains(.snowflakeArctic) { XCTAssertEqual(region, .rovaniemi) }
                // Each frame a kind may have is one some station gets.
                let used = Set((0..<200).map { Engine.design(id: "s\($0)", region: region, kind: kind).frame })
                XCTAssertEqual(used, Set(frames))
            }
        }
        XCTAssertEqual(Spec.frames(region: .rovaniemi, kind: .signatureTerminus), [.snowflakeArctic])
        XCTAssertEqual(Spec.frames(region: .taiwan, kind: .signatureTerminus), [.stationWindow])
    }

    func testTheSameNameInTwoRegionsIsTwoStamps() {
        let here = Engine.design(id: "中央", region: .taiwan, kind: .ordinary)
        let there = Engine.design(id: "中央", region: .hongKong, kind: .ordinary)
        XCTAssertNotEqual(here.serial, there.serial)
        let journal = Engine.journal(of: [station("中央", .hongKong, stops: 1), station("中央", .taiwan)])
        XCTAssertEqual(journal.stamps.map(\.region), [.taiwan, .hongKong])
    }

    // MARK: The passport

    func testAnEmptyPassport() {
        for stations in [[], [station("", stops: 500)]] {
            let journal = Engine.journal(of: stations)
            XCTAssertEqual(journal.stamps, [])
            XCTAssertEqual(journal.regions.map(\.region), StationPassportRegion.allCases)
            for region in journal.regions {
                XCTAssertEqual(region.badge, .locked)
                XCTAssertEqual(region.collectedPermille, 0)
                XCTAssertEqual(region.stationsToNextBadge, 0)
            }
            XCTAssertEqual(journal.collectedPermille, 0)
            XCTAssertEqual(journal.rank, .newcomer)
            XCTAssertEqual(journal.pointsToNextRank, 1)
            XCTAssertEqual(Engine.recommendations(in: journal), [])
        }
    }

    func testBadgesUnlockAtTheirShares() {
        // Of 7 stations: 2 are the first quarter, 4 the half, 6 the 80%.
        let badges = (0...7).map { Engine.journal(of: many(7, collected: $0)).regions[0] }
        XCTAssertEqual(badges.map(\.badge), [.locked, .locked, .quarter, .quarter, .half, .half, .most, .complete])
        XCTAssertEqual(badges.map(\.stationsToNextBadge), [2, 1, 2, 1, 2, 1, 1, 0])
        XCTAssertEqual(badges.map(\.collectedPermille), [0, 142, 285, 428, 571, 714, 857, 1_000])
        // Exactly on each share, and one short of the last.
        for (collected, badge) in [(249, StationPassportBadge.locked), (250, .quarter), (499, .quarter), (500, .half),
                                   (799, .half), (800, .most), (999, .most), (1_000, .complete)] {
            XCTAssertEqual(Engine.journal(of: many(1_000, collected: collected)).regions[0].badge, badge, "\(collected)")
        }
        let almost = Engine.journal(of: many(3_000, collected: 2_999)).regions[0]
        XCTAssertEqual(almost.collectedPermille, 999)
        XCTAssertEqual(almost.badge, .most)
        XCTAssertEqual(almost.stationsToNextBadge, 1)
    }

    func testRanks() {
        XCTAssertEqual((-1...21).map { Engine.rank(points: $0).rawValue },
                       [0, 0, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 3, 3, 4, 4, 4, 4, 4, 4, 5, 5])
        let most = StationPassportRegion.allCases.count * StationPassportBadge.complete.rawValue
        XCTAssertEqual(StationPassportRank.legend.requiredPoints, most)
        let whole = Engine.journal(of: StationPassportRegion.allCases.flatMap { many(2, collected: 2, $0) })
        XCTAssertEqual(whole.points, 20)
        XCTAssertEqual(whole.rank, .legend)
        XCTAssertEqual(whole.pointsToNextRank, 0)
        XCTAssertEqual(whole.collectedPermille, 1_000)
        let one = Engine.journal(of: many(2, collected: 2, .kansai) + many(2, collected: 1, .rovaniemi) + many(2, collected: 0))
        XCTAssertEqual(one.points, 6)
        XCTAssertEqual(one.rank, .regular)
        XCTAssertEqual(one.pointsToNextRank, 2)
        for rank in StationPassportRank.allCases {
            XCTAssertFalse(rank.titleZH.isEmpty || rank.titleEN.isEmpty || rank.titleJA.isEmpty)
        }
    }

    func testCountsByLevel() {
        let journal = Engine.journal(of: [
            station("a"), station("b", stops: 1), station("c", stamped: true), station("d", stops: 10),
            station("e", .hongKong, stops: 50), station("f", .hongKong, stops: 200), station("g", .hongKong, stops: 201),
        ])
        let taiwan = journal.regions[0].counts
        XCTAssertEqual([taiwan.uncollected, taiwan.ink, taiwan.bronze, taiwan.silver, taiwan.gold], [1, 2, 1, 0, 0])
        XCTAssertEqual([taiwan.collected, taiwan.total], [3, 4])
        let hongKong = journal.regions[1].counts
        XCTAssertEqual([hongKong.uncollected, hongKong.ink, hongKong.bronze, hongKong.silver, hongKong.gold], [0, 0, 0, 1, 2])
        XCTAssertEqual([journal.counts.collected, journal.counts.total], [6, 7])
        XCTAssertEqual(journal.collectedPermille, 857)
        XCTAssertEqual([journal.regions[0].stops, journal.regions[1].stops], [11, 451])
    }

    func testAStationGivenTwiceIsOne() {
        let twice = [station("a", stops: 60, passengers: 5), station("a", .taiwan, .interchangeHub, stops: 3, passengers: 9),
                     station("a", stops: -4, stamped: true)]
        for stations in [twice, twice.reversed()] {
            let journal = Engine.journal(of: stations)
            XCTAssertEqual(journal.stamps, [Engine.stamp(station("a", .taiwan, .interchangeHub, stops: 60, passengers: 9))])
            XCTAssertEqual(journal.regions[0].stops, 60)
        }
        XCTAssertEqual(Engine.journal(of: [station("a"), station("a", stamped: true)]).counts.ink, 1)
    }

    func testHugeCountsStopAtTheLargestNumber() {
        let journal = Engine.journal(of: [station("a", stops: .max, passengers: .max), station("b", stops: .max, passengers: 1),
                                          station("c", stops: .min, passengers: .min)])
        XCTAssertEqual(journal.regions[0].stops, .max)
        XCTAssertEqual(journal.regions[0].passengers, .max)
        XCTAssertEqual(journal.counts.gold, 2)
        XCTAssertEqual(journal.counts.uncollected, 1)
        let sum = Engine.journal(of: [station("a", stops: .max - 1), station("b", stops: 1)])
        XCTAssertEqual(sum.regions[0].stops, .max)
    }

    func testOrderIsByBytesWhateverTheInputs() {
        // UTF-16 puts the emoji before U+FF5E; Swift's own order and
        // equality take the two spellings of é for one.
        let ids = ["B", "a", "e\u{301}", "台北", "\u{FF5E}", "\u{1F683}", "\u{1F683}a"]
        let accented = "\u{E9}"
        let sorted = ["B", "a", "e\u{301}", accented, "台北", "\u{FF5E}", "\u{1F683}", "\u{1F683}a"]
        for order in [ids + [accented], [accented] + ids.reversed()] {
            let journal = Engine.journal(of: order.map { station($0, stops: 1) })
            XCTAssertEqual(journal.stamps.map { Array($0.id.utf8) }, sorted.map { Array($0.utf8) })
        }
    }

    // MARK: Recommendations

    func testNearestFirst() {
        let journal = Engine.journal(of: [
            station("gold", stops: 200), station("new"), station("newer", .hongKong), station("one", stops: 1),
            station("silver", stops: 198), station("nine", stops: 9), station("people", stops: 1, passengers: 900),
            station("bronze", .hongKong, stops: 45), station("old", stamped: true),
        ])
        // 990; 900 with 1 stop to go, with 5, with 9; 100; 0 with 1 to go; 0 with 10.
        let all = Engine.recommendations(in: journal, limit: 99).map(\.id)
        XCTAssertEqual(all, ["silver", "nine", "bronze", "people", "one", "new", "newer", "old"])
        XCTAssertEqual(Engine.recommendations(in: journal).map(\.id), Array(all.prefix(5)))
        XCTAssertEqual(Engine.recommendations(in: journal, region: .hongKong).map(\.id), ["bronze", "newer"])
        XCTAssertEqual(Engine.recommendations(in: journal, region: .kansai), [])
        XCTAssertEqual(Engine.recommendations(in: journal, limit: 0), [])
        XCTAssertEqual(Engine.recommendations(in: journal, limit: .min), [])
        XCTAssertEqual(Engine.recommendations(in: journal, limit: .max).count, 8)
    }

    // MARK: Both platforms

    /// The FNV-1a of every 1,000 answers. `StationPassportJournalEngineTest.kt`
    /// has the same numbers: after changing a rule, change both engines and
    /// write what both now say.
    func testNinetyThousandQuestionsAsAndroidAnswersThem() {
        for (kind, expected) in PassportQuestions.answers {
            var random = PassportQuestions.Random(state: 2_066)
            let sums = (0..<PassportQuestions.blocks).map { _ in
                var hash: UInt64 = 14_695_981_039_346_656_037
                for _ in 0..<1_000 {
                    for byte in (PassportQuestions.line(kind, &random) + "\n").utf8 { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
                }
                return String(hash, radix: 16)
            }
            XCTAssertEqual(sums, expected, kind)
        }
    }
}

/// The random questions, the same ones as in `StationPassportJournalEngineTest.kt`.
private enum PassportQuestions {
    static let blocks = 30
    static let answers: KeyValuePairs<String, [String]> = [
        "stamp": [
            "43b8b5bc0b351409", "c4093082337960fb", "cf3aadc6925f44e7", "84b6131b00e050f6", "3e8b4fcd28c35418",
            "e4d32383c2f80db", "c9c5aea64bdb9e32", "f096f4cf04e44813", "8eb22fe7f05aa3c5", "25351da8197645fc",
            "81ce025f285c25a2", "46547052522f10ec", "a112a877aac4fdaa", "374d2262fde07f78", "cc70d08daaf9575a",
            "a01363a35bf299e9", "90e7c6eb4c2c094", "27ec0a98423ffa4c", "5227fc04e92c68c8", "be213207d88cc6b5",
            "7d3345592d3cf3df", "fe9aedd6401eaea0", "a0e153292911ed0a", "259d2bdf83a11285", "386135464b4935",
            "92d611ec419d4865", "1a36f057c66de14b", "ed4939b4a58a3dd", "4a817c714cfb27a1", "2cff79cdfc32e387",
        ],
        "journal": [
            "232a842e75e0d6b", "54db8374457df671", "59330f4c8dd7537c", "c86c4310345a9e47", "782b3e317f6a0505",
            "381b83a8e5a5465f", "bbcc2fed21a34740", "92714d4b3ff5b28e", "b7b57478bef9a2e9", "27d75d30b0b03812",
            "735e56a31711a8ad", "9690a552a7c3ead6", "fd51186347022c74", "c9c3a4f6d51ceafa", "6e5bcd7e5c3683ac",
            "b49a8fdb94b95748", "2123bff6129761e0", "30969b8be99a9e05", "5569b8a1af49da24", "df8e95c00fa38a78",
            "6711745935eb565d", "ba6178ee781ff500", "68425247df0eba8", "53ebf79150aed366", "f5443ae63de81e45",
            "6ca91e21ebf816b", "24aa181b76c14a84", "d8c5a8069e1a24ab", "64e2d29ac52f3561", "8a9128d085a4f203",
        ],
        "nearest": [
            "c4b2f2db9b219dc2", "6e4618215029a8df", "e448265f465829e9", "3400cbf161f94a8c", "a5d2d8bc98704f0",
            "6b9ea018cd3c3ab4", "131fa24adc60d440", "55e74291beae3bd9", "8de833e741f988ac", "d6e707e42e7667ce",
            "6ea9be307093f14", "36b2c1f974e6db2c", "523c07ca4068c6e1", "c5fd2fb815f883c", "343e8062847a6c33",
            "a0885d4c314cf0bf", "68afd0451949a728", "92701e4978ed7e84", "ec2f90e827061035", "c6dea9db3d4bd382",
            "94109bf506a042c4", "610206820516b604", "a4d5a265d12dcc96", "4c53e0e7f7da967b", "179f177287d36d11",
            "b3eee3f31e1ce99b", "a9f8503231fcc5e", "57ed88f48cb266dc", "bff64df4cb3b8cc2", "2095efec06437708",
        ],
    ]

    struct Random {
        var state: UInt64

        mutating func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }

        mutating func pick<T>(_ list: [T]) -> T { list[next(list.count)] }

        mutating func id() -> String {
            if next(25) == 0 { return "" }
            let count = 1 + next(3)
            return (0..<count).map { _ in pick(PassportQuestions.pieces) }.joined()
        }

        /// 0 to `limit`, or one time in five a number at an edge.
        mutating func count(_ limit: Int) -> Int64 {
            next(5) == 0 ? pick(PassportQuestions.edges) : Int64(next(limit + 1))
        }

        mutating func station(_ id: String) -> StationPassportInput {
            let region = pick(StationPassportRegion.allCases)
            let kind = pick(StationPassportKind.allCases)
            let stops = count(next(2) == 0 ? 12 : 260)
            let passengers = count(next(2) == 0 ? 0 : 1_300)
            return StationPassportInput(id: id, region: region, kind: kind, stops: stops, passengers: passengers, isStamped: next(6) == 0)
        }

        mutating func stations() -> [StationPassportInput] {
            let count = next(20) == 0 ? 60 : next(14)
            let few = next(2) == 0
            return (0..<count).map { _ in
                let id = few ? pick(PassportQuestions.pieces) : id()
                return station(id)
            }
        }
    }

    static let pieces = ["台北", "臺北", "左營", "金鐘", "大阪", "博多", "Rovaniemi", "Kemijärvi", "\u{E9}", "e\u{301}", "ō",
                         "\u{E000}", "\u{FF5E}", "\u{1F683}", "站", "1", "2", " ", "a", "B"]
    static let edges: [Int64] = [.min, -1, 0, 1, 9, 10, 11, 49, 50, 51, 199, 200, 201, 999, 1_000, 1_001, .max - 1, .max]

    static func text(_ s: StationPassportStamp) -> String {
        let d = s.design
        let people = s.passengersToNext.map { "\($0)" } ?? "nil"
        return "\(s.region.rawValue)/\(s.id) \(s.kind.rawValue) \(s.stops) \(s.passengers) \(s.level.rawValue) \(s.isCollected) "
            + "\(d.frame.rawValue) \(d.colorSlot) \(d.motif) \(d.rays) \(d.rings) \(d.glyph) \(d.serialText) "
            + "\(s.stopsToNext) \(people) \(s.progressPermille)"
    }

    static func text(_ c: StationPassportLevelCounts) -> String {
        "\(c.uncollected),\(c.ink),\(c.bronze),\(c.silver),\(c.gold),\(c.collected),\(c.total)"
    }

    static func line(_ kind: String, _ r: inout Random) -> String {
        switch kind {
        case "stamp":
            let id = r.id()
            let input = r.station(id)
            return "\(String(StationPassportJournalEngine.stableHash(id: id, region: input.region), radix: 16)) "
                + text(StationPassportJournalEngine.stamp(input))
        case "journal":
            let j = StationPassportJournalEngine.journal(of: r.stations())
            let regions = j.regions.map {
                "\($0.region.rawValue) \(text($0.counts)) \($0.collectedPermille) \($0.badge.rawValue) \($0.stationsToNextBadge) "
                    + "\($0.stops) \($0.passengers)"
            }
            return j.stamps.map(text).joined(separator: ";") + "|" + regions.joined(separator: ";")
                + "|\(text(j.counts)) \(j.collectedPermille) \(j.points) \(j.rank.titleEN) \(j.pointsToNextRank)"
        default:
            let j = StationPassportJournalEngine.journal(of: r.stations())
            let region = r.next(2) == 0 ? nil : r.pick(StationPassportRegion.allCases)
            let limit = r.pick([-1, 0, 1, 3, 5, 100])
            return StationPassportJournalEngine.recommendations(in: j, region: region, limit: limit)
                .map { "\($0.region.rawValue)/\($0.id) \($0.progressPermille) \($0.stopsToNext)" }.joined(separator: ";")
        }
    }
}
