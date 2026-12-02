import Foundation
@testable import GameCore
import GamePresentation
import XCTest

/// Freight in the session and its text (decision 155): the commands go
/// through GameCore's, and the text is derived from the world.
@MainActor
final class FreightSessionTests: XCTestCase {
    private static let line = TestLine(tiles: 9, row: 1)
    private static let alpha = StationID(rawValue: 1)
    private static let beta = StationID(rawValue: 2)

    private static func world() throws -> GameWorld {
        var world = try GameWorld(
            bounds: WorldBounds(width: 9_216, height: 2_048), economy: GameEconomy(balance: 100_000_000, costs: testCosts)
        )
        try Self.line.build(in: &world)
        for (name, x) in [("Alpha", 1), ("Beta", 3)] {
            try Self.line.buildStation(named: name, beside: x, at: 0, in: &world)
        }
        try world.setLand([LandCell(row: 0, column: 0, use: .industrial, residents: 0, jobs: 100)])
        return world
    }

    func testANewGameHasFreightAndAnOldWorldDoesNot() throws {
        XCTAssertTrue(GameWorld.newGame().hasFreight)
        XCTAssertFalse(try Self.world().hasFreight)
        XCTAssertNil(try Self.world().freightYardText(at: Self.alpha, in: .english))
        XCTAssertNil(try Self.world().freightTotalsText(in: .english))
    }

    func testTheSessionBuildsAndRemovesAYardAndMakesALineFreight() throws {
        var world = try Self.world()
        world.enableFreight()
        try world.createLine(named: "Goods", stops: [Self.alpha, Self.beta])
        let session = GameSession(world: world)
        session.selectStation(Self.alpha)
        session.buildFreightYardAtSelectedStation()
        XCTAssertEqual(session.message?.kind, .success)
        XCTAssertNotNil(session.world.freightFacility(at: Self.alpha))
        XCTAssertEqual(session.world.freightYardText(at: Self.alpha, in: .english),
                       "0 t waiting (up to 2000 t)\nThe industry round it makes about 50 t a day.")
        XCTAssertEqual(session.world.freightYardText(at: Self.alpha, in: .traditionalChinese),
                       "待運 0 噸（最多 2000 噸）\n周圍的工業每天約產出 50 噸。")
        // The same command twice is refused, and says so.
        session.buildFreightYardAtSelectedStation()
        XCTAssertEqual(session.message?.kind, .failure)

        session.selectLine(LineID(rawValue: 1))
        session.setSelectedLineFreight(true)
        XCTAssertEqual(session.world.line(id: LineID(rawValue: 1))?.isFreight, true)
        XCTAssertEqual(session.world.freightLineText(LineID(rawValue: 1), in: .english), "Carrying 0 t of 0 t on 0 trains.")
        session.setSelectedLineFreight(false)
        XCTAssertNil(session.world.freightLineText(LineID(rawValue: 1), in: .english))

        session.removeFreightYardAtSelectedStation()
        XCTAssertNil(session.world.freightFacility(at: Self.alpha))
    }

    func testFreightIsRefusedInAGameWithoutIt() throws {
        let session = GameSession(world: try Self.world())
        session.selectStation(Self.alpha)
        session.buildFreightYardAtSelectedStation()
        XCTAssertEqual(session.message?.kind, .failure)
        XCTAssertEqual(session.message?.text, GameError.freightNotEnabled.playerMessage(in: session.language))
    }

    func testTheFreightRevenueIsInTheStatementsAndTheFeedback() throws {
        func summary(freight: Int64) throws -> FinanceSummary {
            let json = """
            {"index": 0, "fareRevenue": 1000, "operatingCost": 100, "maintenanceCost": 0, "energyCost": 0, "staffCost": 0,
             "interestCost": 0, "depreciationCost": 0, "writeOffCost": 0, "capitalSpending": 0, "loanBorrowed": 0, "loanRepaid": 0,
             "freightRevenue": \(freight)}
            """
            return try JSONDecoder().decode(FinanceSummary.self, from: Data(json.utf8))
        }
        let without = try summary(freight: 0).incomeStatementRows(previous: nil, in: .english).map(\.title)
        XCTAssertFalse(without.contains("Freight"))
        let rows = try summary(freight: 400).incomeStatementRows(previous: nil, in: .english)
        XCTAssertEqual(Array(rows.map(\.title).prefix(3)), ["Fares", "Of which business tax", "Freight"])
        XCTAssertEqual(rows.first { $0.title == "Operating profit" }?.current, Money(1_300))
        XCTAssertTrue(CompanyAccounts.incomeItems.contains(.freightRevenue))
    }

    /// A freight train's load is its tons over its cars' tons, and it is
    /// left out of the passenger fleet's load; a yard's stock is on the
    /// station's tag.
    func testFreightLoadsAndTags() throws {
        var world = try Self.world()
        world.enableFreight()
        try world.createLine(named: "Goods", stops: [Self.alpha, Self.beta])
        try world.setLineFreight(LineID(rawValue: 1), to: true)
        let train = try world.purchaseTrain(named: "Freight").id
        try world.setTrainCars(train, to: 3)
        try world.assignTrain(train, to: LineID(rawValue: 1))
        XCTAssertTrue(world.isFreightTrain(train))
        XCTAssertEqual(world.trainLoadInfo(of: train)?.capacity, 120, "three cars of 40 t")
        // The train card and the fleet list say tons, not riders.
        let load = try XCTUnwrap(world.trainLoadInfo(of: train))
        XCTAssertTrue(load.isFreight)
        XCTAssertEqual(load.titleText(in: .english), "Cargo Load")
        XCTAssertEqual(load.titleText(in: .traditionalChinese), "載貨率")
        XCTAssertEqual(load.detailText(in: .english), "Current cargo 0 t · Rated load 120 t")
        XCTAssertEqual(load.detailText(in: .traditionalChinese), "當前載貨 0 噸 · 額定載重 120 噸")
        let full = TrainLoadInfo(passengerCount: 160, capacity: 160, isFreight: true)
        XCTAssertEqual(full.percentage, 100)
        XCTAssertEqual(full.detailText(in: .traditionalChinese), "當前載貨 160 噸 · 額定載重 160 噸")
        XCTAssertNil(world.loadText(of: train, in: .english), "nothing aboard yet")
        XCTAssertNil(world.fleetLoadInfo(), "the only train is not on the track")

        let tag = StationTag(station: Self.alpha, name: "Alpha", location: PlanPoint(x: 0, y: 0), waiting: 12, lines: [], freight: 1_200)
        XCTAssertEqual(tag.waitingText(in: .english), "12 waiting · 1,200 t of freight")
        XCTAssertEqual(tag.waitingText(in: .traditionalChinese), "候車 12 人 · 待運 1,200 噸")
        let empty = StationTag(station: Self.alpha, name: "Alpha", location: PlanPoint(x: 0, y: 0), waiting: 0, lines: [], freight: 0)
        XCTAssertNil(empty.waitingText(in: .english))
    }

    /// Handoff §7.1 (PR319_400 §4-7): a freight train taken off its line
    /// keeps its cargo until the next whole hour, and for that hour its
    /// load read "riding 0" against a passenger capacity. While it has
    /// cargo on board its load is tons.
    func testAFreightTrainTakenOffItsLineWithCargoStillSaysTons() throws {
        let track = TestLine(tiles: 7)
        let alpha = StationID(rawValue: 1), gamma = StationID(rawValue: 2), main = LineID(rawValue: 1)
        var world = try GameWorld(
            bounds: WorldBounds(width: 8_192, height: 4_096), economy: GameEconomy(balance: 100_000_000, costs: testCosts)
        )
        try track.build(in: &world)
        try track.buildStation(named: "Alpha", beside: 1, at: 0, in: &world)
        try track.buildStation(named: "Gamma", beside: 5, at: 0, in: &world)
        try world.setLand([LandCell(row: 0, column: 0, use: .industrial, residents: 0, jobs: 40_000)])
        world.setEconomyMode(.management)
        world.enableFreight()
        try world.buildFreightFacility(at: alpha)
        try world.buildFreightFacility(at: gamma)
        try world.createLine(named: "Goods", stops: [alpha, gamma])
        try world.setLinePerformance(main, to: TrainPerformance(acceleration: 125, braking: 100, topSpeed: 1))
        try world.setLineServiceWindow(main, to: .allDay)
        try world.setLineFreight(main, to: true)
        try world.setLineTrainsInService(main, to: TrainsInService(peak: 1, offPeak: 1, low: 1))
        let train = try world.purchaseTrain(named: "T").id
        try world.placeTrain(train, at: track.at(1, facingEast: true))
        try world.setTrainMovementRate(train, to: 1_024)
        try world.assignTrain(train, to: main)
        world.setSpeed(.normal)
        for _ in 0..<(12 * 60) where world.cargoOnBoard(of: train) == 0 {
            try world.advance(ticks: 1)
        }
        let tons = world.cargoOnBoard(of: train)
        XCTAssertGreaterThan(tons, 0, "loaded at Alpha")

        try world.unassignTrain(train)
        XCTAssertFalse(world.isFreightTrain(train), "on no line")
        XCTAssertEqual(world.cargoOnBoard(of: train), tons, "the cargo is still on board")
        let load = try XCTUnwrap(world.trainLoadInfo(of: train))
        XCTAssertTrue(load.isFreight)
        XCTAssertEqual(load.passengerCount, tons)
        XCTAssertEqual(world.loadText(of: train, in: .english), "\(tons) t aboard · \(load.percentage)%")
    }

    /// Building materials (decision 156): a new game has them; the station
    /// panel's text and the session's command to send them.
    func testBuildingMaterialsText() throws {
        XCTAssertTrue(GameWorld.newGame().hasBuildingMaterials)
        var world = try Self.world()
        world.enableFreight()
        XCTAssertNil(world.materialsText(at: Self.alpha, in: .english))
        world.enableBuildingMaterials()
        XCTAssertEqual(world.materialsText(at: Self.alpha, in: .english),
                       "Building materials: 0 t (up to 5000 t); 60 t a day arrive by road.")
        XCTAssertEqual(world.materialsText(at: Self.alpha, in: .traditionalChinese),
                       "建材置場：0 噸（最多 5000 噸）；每天由公路運來 60 噸。")
        try world.buildFreightFacility(at: Self.alpha)
        let session = GameSession(world: world)
        session.selectStation(Self.alpha)
        session.setFreightProductAtSelectedStation(.materials)
        XCTAssertEqual(session.world.freightFacility(at: Self.alpha)?.product, .materials)
        XCTAssertEqual(session.message?.text, "Alpha's yard sends building materials.")
        XCTAssertEqual(CargoKind.materials.title(in: .traditionalChinese), "建材")
    }

    /// A town short of building materials (decisions 157, 158): the line
    /// between the first two towns of a new game, with only what comes by
    /// road, runs short within days; the map shows a bubble over the
    /// station and its panel says so.
    func testAStationShortOfMaterialsShowsOnTheMap() throws {
        let towns = Land.townCentres(seed: 1, in: GameWorld.newGameBounds)
        var world = try newGameLine(through: [towns[0], towns[1]])
        try world.advance(ticks: 1 + 3 * 1_440)
        let short = try XCTUnwrap(world.freight?.lastShort.first, "a growing town runs short without a freight line")
        XCTAssertTrue(world.isShortOfMaterials(short))
        let alerts = world.mapAlerts().filter { $0.kind == .materialsShort }
        XCTAssertEqual(alerts.compactMap(\.station), world.freight?.lastShort)
        XCTAssertEqual(alerts.first?.text(in: .traditionalChinese), "缺建材")
        XCTAssertEqual(try XCTUnwrap(world.materialsText(at: short, in: .english)).components(separatedBy: "\n")[1],
                       "Short last night: the town grew at a quarter. A raise takes 31 to 169 t, a new block 16 t.")
        // Decision 519: and the next step, read from what is built.
        func nextStep(_ language: DisplayLanguage = .english) throws -> String? {
            try XCTUnwrap(world.materialsText(at: short, in: language)).components(separatedBy: "\n").last
        }
        XCTAssertEqual(try nextStep(), "Next: build a freight yard here (the button below); trains let materials off only at a yard.")
        try world.buildFreightFacility(at: short)
        XCTAssertEqual(try nextStep(), "Next: have another station's freight yard send building materials (in its Freight section).")
        let other = try XCTUnwrap(world.stations.first { $0.id != short }).id
        try world.buildFreightFacility(at: other)
        try world.setFreightProduct(at: other, to: .materials)
        let shortName = try XCTUnwrap(world.station(id: short)?.name)
        XCTAssertEqual(
            try nextStep(.traditionalChinese),
            "下一步：到「路線」把停靠這站和出建材那站的路線設成貨運路線。自己拉的貨運軌道要有「\(shortName)」的月台：用路網工具的「車站」點那條軌道，車站選「\(shortName)」。"
        )
        let goods = try world.createLine(named: "Materials", stops: [other, short])
        try world.setLineFreight(goods.id, to: true)
        XCTAssertEqual(try nextStep(), "A freight line already brings materials here; more trains on it bring more.")
        let name = try XCTUnwrap(world.station(id: short)?.name)
        XCTAssertTrue(StationMasterAdvice.materialsShort(station: short, name: name).isWorry)
        XCTAssertTrue(StationMasterAdvice.materialsShort(station: short, name: name).text(in: .traditionalChinese).contains("缺建材"))
        XCTAssertTrue(StationMasterAdvice.materialsShort(station: short, name: name).text(in: .traditionalChinese).contains("在車站面板的「貨運」"))
        XCTAssertTrue(StationMasterAdvice.materialsShort(station: short, name: name).text(in: .english).contains("station panel's Freight section"))

        // Without building materials no station is ever short.
        var off = try newGameLine(through: [towns[0], towns[1]])
        off.setBuildingMaterials(false)
        try off.advance(ticks: 1 + 3 * 1_440)
        XCTAssertTrue(off.mapAlerts().allSatisfy { $0.kind != .materialsShort })
    }
}

extension FreightSessionTests {
    func testAFreightLineOfOneTrainSaysTrain() throws {
        var world = try Self.world()
        world.enableFreight()
        let line = try world.createLine(named: "Goods", stops: [Self.alpha, Self.beta]).id
        try world.setLineFreight(line, to: true)
        let train = try world.purchaseTrain(named: "F1").id
        try world.assignTrain(train, to: line, pattern: nil)
        let text = try XCTUnwrap(world.freightLineText(line, in: .english))
        XCTAssertTrue(text.hasSuffix(" on 1 train."), text)
    }
}

extension FreightSessionTests {
    /// The freight toggle is greyed out while a line has trains; the text
    /// under it says why, on a freight line as on a passenger line.
    func testALineWithTrainsSaysToTakeThemOffFirst() throws {
        var world = try Self.world()
        world.enableFreight()
        try world.buildFreightFacility(at: Self.alpha)
        let line = try world.createLine(named: "Goods", stops: [Self.alpha, Self.beta]).id
        XCTAssertEqual(world.freightLineFooter(line, in: .english), world.freightLineHelp(in: .english))
        try world.setLineFreight(line, to: true)
        XCTAssertEqual(world.freightLineFooter(line, in: .english), "Carrying 0 t of 0 t on 0 trains.")
        let train = try world.purchaseTrain(named: "F1").id
        try world.assignTrain(train, to: line, pattern: nil)
        XCTAssertEqual(world.freightLineFooter(line, in: .english),
                       "Carrying 0 t of 40 t on 1 train.\nTake this line's trains off first to change it back to passengers.")
        XCTAssertEqual(world.freightLineFooter(line, in: .traditionalChinese),
                       "1 列列車載運中：0 噸／40 噸。\n要改回客運，先把這條線的列車拿下來。")
    }

    /// Before the first freight yard the toggle is not offered; the line
    /// panel says what to build first, in a game with freight only.
    func testBeforeAYardTheLinePanelSaysToBuildOne() throws {
        var world = try Self.world()
        XCTAssertNil(world.freightYardFirstText(in: .english))
        world.enableFreight()
        XCTAssertEqual(world.freightYardFirstText(in: .english),
                       "To make a line carry freight, build a freight yard at one of its stations first.")
        XCTAssertEqual(world.freightYardFirstText(in: .traditionalChinese), "先在車站蓋貨運場，才能把路線改成貨運。")
        try world.buildFreightFacility(at: Self.alpha)
        XCTAssertNil(world.freightYardFirstText(in: .english))
    }

    /// Decision 1090: when a station holds at least `Freight.ampleMaterialsThreshold`
    /// tons of building materials, its materials text announces the growth bonus
    /// in English, Traditional Chinese and Japanese. Decision 1105: only tons
    /// that came by train count, and a station with a yard says how many more.
    func testAmpleMaterialsTextShowsGrowthBonusInAllLanguages() throws {
        var world = try Self.world()
        world.enableBuildingMaterials()
        world.setSpeed(.normal)
        // Nine midnights = 540 t by road (REVIEW-L42 P3-5): no bonus.
        try world.advance(ticks: 1 + 8 * 1_440)
        XCTAssertEqual(world.materialsStock(at: Self.alpha), 540)
        XCTAssertEqual(world.materialsByTrain(at: Self.alpha), 0)
        XCTAssertFalse(world.hasAmpleMaterials(at: Self.alpha))
        XCTAssertEqual(
            world.materialsText(at: Self.alpha, in: .english),
            "Building materials: 540 t (up to 5000 t); 60 t a day arrive by road."
        )
        // With a yard, how far it is.
        try world.buildFreightFacility(at: Self.alpha)
        func last(_ language: DisplayLanguage) throws -> String? {
            try XCTUnwrap(world.materialsText(at: Self.alpha, in: language)).components(separatedBy: "\n").last
        }
        XCTAssertEqual(try last(.english), "Bring 500 t more by train and the town round this station grows 25% faster.")
        XCTAssertEqual(try last(.traditionalChinese), "火車再運來 500 噸建材，這站周邊城市成長加快 25%。")
        XCTAssertEqual(try last(.japanese), "列車であと500 t運ぶと、この駅周辺の町の成長が25%速くなります。")
        _ = world.freight?.storeMaterials(Freight.ampleMaterialsThreshold - 1, at: Self.alpha, byTrain: true)
        XCTAssertEqual(try last(.english), "Bring 1 t more by train and the town round this station grows 25% faster.")
        _ = world.freight?.storeMaterials(1, at: Self.alpha, byTrain: true)
        XCTAssertEqual(world.materialsByTrain(at: Self.alpha), 500)
        XCTAssertTrue(world.hasAmpleMaterials(at: Self.alpha))
        XCTAssertEqual(try last(.english), "Ample materials (500 t+ by train): the town round this station grows 25% faster.")
        XCTAssertEqual(try last(.traditionalChinese), "建材充足（火車運來達 500 噸）：這站周邊城市成長加快 25%。")
        XCTAssertEqual(try last(.japanese), "建材が十分です（列車で500 t以上）：この駅周辺の町の成長が25%速くなります。")
    }
}
