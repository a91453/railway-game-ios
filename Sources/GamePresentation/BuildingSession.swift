import GameCore

// City building P0-A (ARCHITECTURE decision 92): the building tool places
// the chosen building where the player taps, through GameCore; since P0-C1
// (decision 94) a managed company pays for it, and the tool can demolish the
// company's buildings too. Since P0-C2 (decision 95) a tap only chooses the
// site: the map shows the building there, what it costs and the city's
// buildings it would buy out, and the action button builds it. Since P0-B
// (decision 98) a mode zones cells (ZoningSession.swift), and since P0-D
// (decision 130) one sells the company's buildings to the city: a tap
// chooses the building, the card shows what it would bring in and the gain
// or loss, and the action button sells it.

/// What a tap with the building tool does (decision 94).
public enum BuildingToolMode: CaseIterable, Hashable, Sendable {
    case build
    case demolish
    /// Chooses the company's building to sell to the city (decision 130).
    case sell
    /// Zones the cell tapped, or the rectangle dragged (decision 98).
    case zone

    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .build: language.text("Put up", "建造")
        case .demolish: language.text("Demolish", "拆除")
        case .sell: language.text("Sell", "出售")
        case .zone: language.text("Zone", "分區")
        }
    }
}

extension PlacedBuildingKind {
    /// Its name in the building tool.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .house: language.text("House", "小住宅")
        case .shop: language.text("Shop", "商店")
        case .office: language.text("Office block", "辦公大樓")
        case .wharf: language.text("Wharf", "漁人碼頭")
        case .marina: language.text("Marina", "遊艇港")
        case .departmentStore: language.text("Department store", "百貨公司")
        case .hotel: language.text("Hotel", "飯店")
        case .amusementPark: language.text("Amusement park", "遊樂園")
        case .park: language.text("Park", "公園")
        case .temple: language.text("Temple", "廟")
        case .school: language.text("School", "學校")
        case .hospital: language.text("Hospital", "醫院")
        case .nightMarket: language.text("Night market", "夜市")
        case .railwayMuseum: language.text("Railway museum", "鐵道博物館")
        case .morningMarket: language.text("Morning market", "早市")
        case .officeTower: language.text("Office tower", "玻璃商辦")
        case .leisureFarm: language.text("Leisure farm", "休閒農場")
        case .theatre: language.text("Theatre", "劇場")
        case .sportsArena: language.text("Sports arena", "體育館")
        }
    }

    /// What it does for the player beyond rent (decision 361), or `nil`.
    public func effectText(in language: DisplayLanguage) -> String? {
        switch self {
        case .park:
            language.text("Land nearby is worth more, so your buildings around it earn and sell for more.",
                          "附近的地價變高，周圍你的建物租金和賣價都跟著漲。")
        case .temple:
            language.text("Draws visitors who ride your trains to it and leave offerings.",
                          "吸引香客搭你的車來參拜，香油錢是它的收入。")
        case .school:
            language.text("Students ride your trains to it on school days. Families move in nearby, and land around it is worth more.",
                          "上學日有學生搭你的車來上課。附近的住家長得快，周圍的地價也變高。")
        case .hospital:
            language.text("Patients and visitors ride your trains to it by day. People settle nearby, and land around it is worth more.",
                          "白天有看病、探病的人搭你的車來。附近的人口長得快，周圍的地價也變高。")
        case .nightMarket:
            language.text("Draws evening crowds who ride your trains to it and spend at its stalls.",
                          "吸引人搭你的車來逛夜市，攤位的生意是它的收入。")
        case .railwayMuseum:
            language.text("Shows every type of train your company has owned. The more types, the more visitors ride your trains to it and buy tickets. One per map.",
                          "展示你的公司擁有過的每一種列車。車種越多，搭你的車來參觀、買門票的人越多。一張地圖只能蓋一座。")
        case .morningMarket:
            language.text("Shoppers ride your trains to it at dawn and home before ten; its stall rents are its income. Closed on Mondays.",
                          "清晨有人搭你的車來買菜，十點前回家，攤位租金是它的收入。週一休市。")
        case .officeTower:
            language.text("Office workers ride your trains to it in the morning and home late in the evening; its desk rents are its income. Weekdays only.",
                          "上班族早上搭你的車來，傍晚晚一點才下班回家，出租辦公桌位是它的收入。只有平日有人。")
        case .leisureFarm:
            language.text("Families ride your trains to it in the day, most at weekends and fewer in the rain; its tickets and lunches are its income.",
                          "白天有親子遊客搭你的車來，週末最多、下雨變少，門票和餐點是它的收入。")
        case .theatre:
            language.text("Audiences ride your trains to the evening show and home after ten; its tickets are its income. Dark on Mondays.",
                          "觀眾搭你的車來看晚場演出，十點後散場回家，票房是它的收入。週一不演出。")
        case .sportsArena:
            language.text("Crowds ride your trains to games on Fridays, weekends and holidays, and all leave at once when the game ends; tickets and food are its income.",
                          "週五、週末和假日有比賽，球迷搭你的車來，散場時一起湧進車站，門票和餐飲是它的收入。")
        default: nil
        }
    }

    /// The name of its look `look` (decision 361), or `nil` for a kind of
    /// one look.
    public func lookTitle(_ look: Int, in language: DisplayLanguage) -> String? {
        switch (self, look) {
        case (.park, 0): language.text("Garden", "社區花園")
        case (.park, 1): language.text("Playground", "兒童遊戲場")
        case (.park, 2): language.text("Pond garden", "池畔涼亭")
        case (.temple, 0): language.text("Temple square", "廟埕")
        case (.temple, 1): language.text("Grand temple", "大廟")
        case (.hotel, 0): language.text("Tower", "高塔飯店")
        case (.hotel, 1): language.text("Resort", "度假飯店")
        case (.hotel, 2): language.text("Hot spring", "溫泉旅館")
        case (.departmentStore, 0): language.text("Mall", "購物中心")
        case (.departmentStore, 1): language.text("Halls", "展覽宴會館")
        case (.school, 0): language.text("Primary school", "國小")
        case (.school, 1): language.text("Kindergarten", "幼兒園")
        case (.hospital, 0): language.text("Hospital", "綜合醫院")
        case (.hospital, 1): language.text("Care centre", "醫療照護中心")
        case (.nightMarket, 0): language.text("Stall alley", "夜市街")
        case (.nightMarket, 1): language.text("Market square", "市場小吃廣場")
        default: nil
        }
    }
}

extension GameSession {
    /// The kinds the building tool lists, in their order (decision 689):
    /// every kind, but in a world with no tourism not the company's sights
    /// (a temple, a night market, a railway museum), which no tourist
    /// would come to and ``GameWorld/placeBuilding(_:at:look:)`` refuses.
    public var buildingKindsOffered: [PlacedBuildingKind] {
        let hasTourism = world.tourism != nil
        return PlacedBuildingKind.allCases.filter { hasTourism || !$0.isSight }
    }

    /// A tap with the building tool at `point`: in ``BuildingToolMode/build``
    /// it makes `point` the ``buildingSite`` (decision 95), reading in the
    /// land there on a map whose land is read as it is needed, so the
    /// preview counts the city's buildings in the way; in
    /// ``BuildingToolMode/demolish`` it demolishes the company's building
    /// there or within `reach` of it, the one whose centre is nearest; in
    /// ``BuildingToolMode/sell`` it makes that building the
    /// ``saleCandidate`` (decision 130); in ``BuildingToolMode/zone`` it
    /// zones the cell tapped (decision 98).
    @discardableResult
    public func tapBuildingTool(at point: PlanPoint, reach: Int64) -> Bool {
        switch buildingMode {
        case .build:
            // Decision 103: a tap on the building shown, where it can
            // stand, builds it; with building on tap, every tap builds.
            if let preview = buildingPreview, preview.problem == nil, isOnBuildingSite(point) {
                return confirmBuilding()
            }
            // Not an edit: as for a game's stations, reading land in is not
            // something to undo.
            readLand(within: Self.buildingLandReach, of: point)
            buildingSite = snappedBuildingSite(point)
            message = nil
            if buildingBuildsOnTap {
                return confirmBuilding()
            }
            return true
        case .demolish:
            guard let building = placedBuilding(near: point, reach: reach) else {
                message = StatusMessage(kind: .failure, text: language.text("Tap one of your buildings to demolish it.", "請點選要拆除的建物。"))
                return false
            }
            return demolishBuilding(building.id)
        case .sell:
            guard let building = placedBuilding(near: point, reach: reach) else {
                saleCandidate = nil
                message = StatusMessage(kind: .failure, text: language.text("Tap one of your buildings to sell it.", "請點選要出售的建物。"))
                return false
            }
            saleCandidate = building.id
            message = nil
            return true
        case .zone:
            guard let cell = zoneRectangle(from: point, to: point) else { return false }
            return zone(cell)
        }
    }

    /// The company's building at `point` or within `reach` of it, the one
    /// whose centre is nearest, or `nil`.
    private func placedBuilding(near point: PlanPoint, reach: Int64) -> PlacedBuilding? {
        world.placedBuildings.filter { building in
            point.x >= building.minX - reach && point.x < building.maxX + reach
                && point.y >= building.minY - reach && point.y < building.maxY + reach
        }.min { distance($0, point) < distance($1, point) }
    }

    /// The look the building tool puts up ``buildingKind`` in (decision
    /// 361): the one picked for it, or its first.
    public var buildingLook: Int {
        get { min(max(0, buildingLooks[buildingKind] ?? 0), buildingKind.looks - 1) }
        set { buildingLooks[buildingKind] = min(max(0, newValue), buildingKind.looks - 1) }
    }

    /// Whether `point` lies on the building shown at ``buildingSite``.
    func isOnBuildingSite(_ point: PlanPoint) -> Bool {
        guard let site = buildingSite else { return false }
        let half = buildingKind.side / 2
        return point.x >= site.x - half && point.x <= site.x + half && point.y >= site.y - half && point.y <= site.y + half
    }

    /// Whether a one-finger drag that starts at `point` moves the building
    /// shown (decision 103) rather than the map: it starts on it.
    public func buildingDragMoves(from point: PlanPoint) -> Bool {
        tool == .building && buildingMode == .build && isOnBuildingSite(point)
    }

    /// The finger that went down on the building shown at `start` is at
    /// `end`: the building moves with it, and the preview follows.
    /// Changes nothing in the world.
    public func dragBuildingSite(from start: PlanPoint, to end: PlanPoint) {
        guard buildingMode == .build else { return }
        if buildingDragSiteBefore == nil {
            guard let site = buildingSite else { return }
            buildingDragSiteBefore = site
        }
        guard let before = buildingDragSiteBefore else { return }
        let moved = PlanPoint(x: before.x + end.x - start.x, y: before.y + end.y - start.y)
        guard world.bounds.contains(moved) else { return }
        buildingSite = moved
    }

    /// The finger lifted: the building stays shown where it was left, to
    /// build with the action button or another tap on it.
    public func endBuildingDrag(from start: PlanPoint, to end: PlanPoint) {
        dragBuildingSite(from: start, to: end)
        if let site = buildingSite {
            readLand(within: Self.buildingLandReach, of: site)
            buildingSite = snappedBuildingSite(site)
        }
        buildingDragSiteBefore = nil
    }

    /// How far a site is moved to stand clear of the city's buildings
    /// (decision 144): 12 m, less than half a D1's square and the gap
    /// beside it, so a building put on top of a city building stays there
    /// and buys it out, and one put at its edge moves into the gap.
    public static let buildingSnapReach: Int64 = 768
    /// The points within ``buildingSnapReach`` of a site, half a metre
    /// apart, nearest first (then by row and column).
    private static let buildingSnapOffsets: [(x: Int64, y: Int64)] = {
        let step = 32, reach = buildingSnapReach
        var offsets: [(x: Int64, y: Int64)] = []
        for y in stride(from: -reach, through: reach, by: step) {
            for x in stride(from: -reach, through: reach, by: step) where x * x + y * y <= reach * reach && (x, y) != (0, 0) {
                offsets.append((x, y))
            }
        }
        return offsets.sorted { ($0.x * $0.x + $0.y * $0.y, $0.y, $0.x) < ($1.x * $1.x + $1.y * $1.y, $1.y, $1.x) }
    }()

    /// `point`, or when ``buildingKind`` there would buy out some of the
    /// city's buildings, the nearest point within ``buildingSnapReach``
    /// where it buys out none and GameCore would put it up (decision 144):
    /// the player taps near a gap between the city's buildings and the
    /// building lands in it. With none, `point`, whose preview shows what
    /// buying out costs. Buying out by area (decision 146), always `point`:
    /// there are no squares to fit between.
    func snappedBuildingSite(_ point: PlanPoint) -> PlanPoint {
        guard !world.areaBuyOut else { return point }
        let kind = buildingKind
        func clears(_ centre: PlanPoint) -> Bool {
            world.cityCells(claimedBy: PlacedBuilding(id: PlacedBuildingID(rawValue: 1), kind: kind, centre: centre)).isEmpty
        }
        guard world.bounds.contains(point), !clears(point) else { return point }
        // GameCore has the last word on each candidate (water, track, the
        // company's other buildings); a few tries are enough, as the
        // nearest clear points lie side by side.
        var tries = 0
        for offset in Self.buildingSnapOffsets {
            let candidate = PlanPoint(x: point.x + offset.x, y: point.y + offset.y)
            guard world.bounds.contains(candidate), clears(candidate) else { continue }
            if (try? world.buildingPlacement(kind, at: candidate)) != nil { return candidate }
            tries += 1
            if tries == 8 { break }
        }
        return point
    }

    /// The drag was cancelled: the building goes back where it was.
    public func cancelBuildingDrag() {
        guard let before = buildingDragSiteBefore else { return }
        buildingSite = before
        buildingDragSiteBefore = nil
    }

    /// What building `kind` costs before its land (a managed company's
    /// building cost; its land depends on where it stands): `nil` in free
    /// play, where building is free.
    public func buildingStartingCost(_ kind: PlacedBuildingKind) -> Money? {
        guard world.accounts.mode == .management else { return nil }
        return Money(kind.floorArea * PlacedBuildingRules.floorCost.amount)
    }

    /// How far round a building's site the land is read in: 64 m, more
    /// than any building and its clearance reach.
    static let buildingLandReach: Int64 = Land.cellLength

    /// Builds ``buildingKind`` on the ``buildingSite`` (``placeBuilding(at:)``)
    /// and, once it stands, clears the site.
    @discardableResult
    public func confirmBuilding() -> Bool {
        guard let site = buildingSite else {
            message = StatusMessage(kind: .failure, text: language.text("Tap the map where it goes first.", "請先在地圖上點選位置。"))
            return false
        }
        guard placeBuilding(at: site) else { return false }
        buildingSite = nil
        return true
    }

    /// Drops the building shown, without building it: the map's cancel
    /// button beside it (ARCHITECTURE decision 107).
    public func clearBuildingSite() {
        buildingSite = nil
        buildingDragSiteBefore = nil
    }

    /// Places a building of ``buildingKind`` centred on `point` with
    /// ``GameWorld/placeBuilding(_:at:)``, as one edit that undo takes
    /// back, and reports the outcome, with what it cost a managed company
    /// and the city's buildings it bought out, in ``message``. Returns
    /// whether it was placed.
    @discardableResult
    public func placeBuilding(at point: PlanPoint) -> Bool {
        let kind = buildingKind, look = buildingLook
        let placed = perform(.placeBuilding(kind, at: point, look: look == 0 ? nil : look)) { outcome, _, world in
            guard let building = outcome.building else { return "" }
            let cleared = outcome.number
            let shown = kind.title(in: language).lowercased(), chinese = kind.title(in: .traditionalChinese)
            var bought = cleared == 0 ? "" : language.text(
                ", pulling down \(cleared) city building\(cleared == 1 ? "" : "s")" as DisplayTextTemplate,
                "，拆除城市建物 \(cleared) 棟"
            )
            // Decision 146: buying out by area, who moved in.
            if world.areaBuyOut {
                if language == .japanese {
                    if building.residents > 0 {
                        bought += language.text(", \(building.residents) residents moving in", "，搬進居民 \(building.residents) 人")
                    }
                    if building.jobs > 0 {
                        bought += language.text(", \(building.jobs) jobs moving in", "，搬進工作 \(building.jobs) 個")
                    }
                } else if let movingIn = Self.movingInText(residents: building.residents, jobs: building.jobs, moving: true) {
                    bought += language.text(", \(movingIn.english)", "，\(movingIn.chinese)")
                }
            }
            // A finished string loses the boundary between adjacent arguments.
            guard building.cost > .zero else {
                return language.text("Built \(shown)\(bought)." as DisplayTextTemplate, "蓋好\(chinese)\(bought)。")
            }
            return language.text(
                "Built \(shown) for \(building.cost.moneyText)\(bought)." as DisplayTextTemplate,
                "蓋好\(chinese)，花費 \(building.cost.moneyText)\(bought)。"
            )
        }
        if placed != nil {
            notePutUp(at: point)
        }
        return placed != nil
    }

    /// Demolishes the company's building `id` with
    /// ``GameWorld/removePlacedBuilding(_:)``, as one edit that undo takes
    /// back, and reports the outcome in ``message``.
    @discardableResult
    public func demolishBuilding(_ id: PlacedBuildingID) -> Bool {
        guard let building = world.placedBuilding(id: id) else {
            message = StatusMessage(kind: .failure, text: GameError.unknownPlacedBuilding(id).playerMessage(in: language))
            return false
        }
        let fee = world.demolitionCost(of: building)
        let name = { (language: DisplayLanguage) in building.kind.title(in: language) }
        let demolished = perform(.demolishBuilding(id)) { _, before, after in
            guard fee > .zero else {
                return language.text(
                    "Demolished \(name(.english).lowercased()).", "拆除\(name(.traditionalChinese))。"
                ) + after.misbuildRefundText(since: before, in: language)
            }
            return language.text(
                "Demolished \(name(.english).lowercased()) for \(fee.moneyText).",
                "拆除\(name(.traditionalChinese))，花費 \(fee.moneyText)。"
            )
        } != nil
        if demolished {
            playSound?(.demolished)
        }
        return demolished
    }

    /// How many buildings the player has placed, and who lives and works in
    /// them once anyone does, for the building tool.
    public var placedBuildingsText: String {
        let count = world.placedBuildings.count
        let placed = count == 1
            ? language.text("1 building placed", "已蓋 1 棟")
            : language.text("\(count) buildings placed", "已蓋 \(count) 棟")
        let residents = world.placedBuildings.reduce(Int64(0)) { $0 + $1.residents }
        let jobs = world.placedBuildings.reduce(Int64(0)) { $0 + $1.jobs }
        guard residents + jobs > 0 else { return placed }
        return placed + language.text(" · \(residents) residents, \(jobs) jobs", " · 居民 \(residents) 人、就業 \(jobs) 個")
    }

    /// What a managed company's buildings earn and cost a day as things
    /// stand, to the cent (a day's upkeep is a few dollars), or `nil`
    /// without any (or in free play).
    public var buildingEconomyText: String? {
        guard world.accounts.mode == .management, !world.placedBuildings.isEmpty else { return nil }
        var rent = Money.zero, costs = Money.zero
        for building in world.placedBuildings {
            rent = rent + world.dailyRent(of: building)
            let upkeep = world.dailyUpkeep(of: building)
            costs = costs + upkeep.upkeep + upkeep.tax
        }
        return language.text(
            "Rent \(rent.centsText) a day · upkeep and land tax \(costs.centsText)",
            "每日租金 \(rent.centsText) · 維護與土地資產稅 \(costs.centsText)"
        )
    }

    /// What building on the ``buildingSite`` would do (decision 95): GameCore
    /// works out placing ``buildingKind`` there without changing the world
    /// (``GameWorld/buildingPlacement(_:at:look:)``); `nil` without a site,
    /// or in another mode or tool. Decision 488: the map, the build card
    /// and its button each read it several times a frame, and a drag
    /// moves the site at every frame, so it is kept for the world, the
    /// site, the kind and the look it was worked out for.
    public var buildingPreview: BuildingPreview? {
        guard tool == .building, buildingMode == .build, let site = buildingSite else { return nil }
        let key = BuildingPreviewKey(revision: worldRevision, site: site, kind: buildingKind, look: buildingLook)
        if let memo = buildingPreviewMemo, memo.key == key { return memo.preview }
        buildingPreviewWorkedOut += 1
        let preview = FrameCostMeter.shared.measure(.buildingPreview) { workOutBuildingPreview(at: site) }
        buildingPreviewMemo = (key, preview)
        return preview
    }

    /// ``buildingPreview`` worked out afresh at `site`.
    func workOutBuildingPreview(at site: PlanPoint) -> BuildingPreview {
        let kind = buildingKind, look = buildingLook
        // Decision 245: its whole price, weighed against the cash.
        let draft = world.pricingCopy()
        let cost: Money?, problem: String?
        var movingIn: (residents: Int64, jobs: Int64) = (0, 0)
        do throws(GameError) {
            let placed = try draft.buildingPlacement(kind, at: site, look: look)
            cost = placed.cost
            movingIn = (placed.residents, placed.jobs)
            problem = shortfallText(placed.cost, doing: .edit(.placeBuilding(kind, at: site, look: look == 0 ? nil : look)))
        } catch {
            cost = nil
            problem = error.playerMessage(in: language)
        }
        let quote = world.placedBuildingQuote(kind, at: site) ?? PlacedBuildingQuote(building: .zero, land: .zero)
        // Decision 660: short of cash because of the city's buildings it
        // buys out, the refusal names the nearest site the cash covers.
        var cheaperSite: (centre: PlanPoint, cost: Money)?
        var shown = problem
        if let problem, let cost, quote.buyOut > .zero, !world.economy.canAfford(cost),
           let cheaper = cheaperBuildingSite(than: site, in: draft) {
            cheaperSite = cheaper
            shown = problem + language.text(" ", "") + Self.cheaperSiteText(from: site, to: cheaper.centre, cost: cheaper.cost, in: language)
        }
        return BuildingPreview(
            kind: kind, centre: site, cost: cost, problem: shown,
            quote: quote,
            residentsMovingIn: movingIn.residents, jobsMovingIn: movingIn.jobs,
            cheaperSite: cheaperSite.map { CheaperBuildingSite(centre: $0.centre, cost: $0.cost) }
        )
    }

    /// How far a cheaper site is looked for round a site the cash does not
    /// cover (decision 660): 8 cells, 512 m, each of the 8 ways round.
    static let cheaperSiteReach = 8

    /// The nearest site, one cell (64 m) at a time along the 8 compass
    /// ways round `site`, where ``buildingKind`` stands and costs a tenth
    /// of the cash or less, so the first line stays affordable; failing
    /// that, the nearest the cash covers at all. Of sites as near, the
    /// cheaper, then the first way from north round clockwise. Only on
    /// land read in, so a price is never quoted for land not yet known.
    /// `nil` when none within ``cheaperSiteReach`` (decision 660).
    func cheaperBuildingSite(than site: PlanPoint, in draft: GameWorld) -> (centre: PlanPoint, cost: Money)? {
        let kind = buildingKind, look = buildingLook
        let balance = world.economy.balance
        let modest = Money(balance.amount / 10)
        var affordable: (centre: PlanPoint, cost: Money)?
        for ring in 1...Self.cheaperSiteReach {
            var cheapest: (centre: PlanPoint, cost: Money)?
            for way in Self.compassWays {
                let centre = PlanPoint(x: site.x + way.x * Int64(ring) * Land.cellLength, y: site.y + way.y * Int64(ring) * Land.cellLength)
                guard world.bounds.contains(centre), isLandRead(at: centre),
                      let placed = try? draft.buildingPlacement(kind, at: centre, look: look),
                      world.economy.canAfford(placed.cost) else { continue }
                if affordable == nil { affordable = (centre, placed.cost) }
                if placed.cost <= modest, cheapest.map({ placed.cost < $0.cost }) ?? true {
                    cheapest = (centre, placed.cost)
                }
            }
            if let cheapest { return cheapest }
        }
        return affordable
    }

    /// The 8 compass ways, from north round clockwise, in world units
    /// (`y` grows southward).
    private static let compassWays: [(x: Int64, y: Int64)] = [(0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1)]

    /// Whether the land at `point` is known: always, unless it is read in
    /// as it is needed (decision 88) and its block has not been.
    private func isLandRead(at point: PlanPoint) -> Bool {
        guard let blocks = world.landBlocks else { return true }
        guard point.x >= 0, point.y >= 0 else { return false }
        let block = LandBlock(cellRow: Int(point.y / Land.cellLength), column: Int(point.x / Land.cellLength))
        return blocks.contains(block)
    }

    /// "About 270 m north-west it costs NT$ 101,184.": where the cheaper site is
    /// from `site`, to the nearest 10 m, and its price (decision 660).
    static func cheaperSiteText(from site: PlanPoint, to centre: PlanPoint, cost: Money, in language: DisplayLanguage) -> String {
        let dx = centre.x - site.x, dy = centre.y - site.y
        let units = Double(dx * dx + dy * dy).squareRoot()
        let metres = Int64((units / Double(WorldCoordinate.unitsPerMetre) / 10).rounded()) * 10
        let way: (english: String, chinese: String)
        switch (dx.signum(), dy.signum()) {
        case (0, -1): way = ("north", "北")
        case (1, -1): way = ("north-east", "東北")
        case (1, 0): way = ("east", "東")
        case (1, 1): way = ("south-east", "東南")
        case (0, 1): way = ("south", "南")
        case (-1, 1): way = ("south-west", "西南")
        case (-1, 0): way = ("west", "西")
        default: way = ("north-west", "西北")
        }
        return language.text(
            "About \(metres) m \(way.english) it costs \(cost.moneyText).",
            "往\(way.chinese)約 \(metres) 公尺只要 \(cost.moneyText)。"
        )
    }

    /// What the preview says under the building tool: why it cannot be
    /// built, or what a managed company pays for what, and the city's
    /// buildings it pulls down; buying out by area (decision 146), in
    /// free play too, who moves in.
    public var buildingPreviewText: String? {
        guard let preview = buildingPreview else { return nil }
        if let problem = preview.problem { return problem }
        let quote = preview.quote
        let count = quote.cleared.count
        var english: [String] = [], chinese: [String] = []
        let movingIn = world.areaBuyOut
            ? Self.movingInText(residents: preview.residentsMovingIn, jobs: preview.jobsMovingIn, moving: false)
            : nil
        if world.accounts.mode == .management {
            english.append("Building \(quote.building.moneyText) + land \(quote.land.moneyText)")
            chinese.append("建物 \(quote.building.moneyText) + 土地 \(quote.land.moneyText)")
            if count > 0 {
                english.append("buying out \(count == 1 ? "1 city building" : "\(count) city buildings") \(quote.buyOut.moneyText)")
                chinese.append("收購城市建物 \(count) 棟 \(quote.buyOut.moneyText)")
            } else if quote.buyOut > .zero {
                // Decision 146: the share of the city's floor under it.
                english.append("buying out the city's floor under it \(quote.buyOut.moneyText)")
                chinese.append("收購用地上的城市建物 \(quote.buyOut.moneyText)")
            }
        } else if count > 0 {
            english.append(count == 1 ? "Pulls down 1 city building" : "Pulls down \(count) city buildings")
            chinese.append("拆除城市建物 \(count) 棟")
        } else if movingIn == nil {
            return nil
        }
        if let movingIn {
            english.append(movingIn.english)
            chinese.append(movingIn.chinese)
        }
        return language.text(english.joined(separator: ", "), chinese.joined(separator: "，"))
    }

    /// Who moves into a building buying out by area (decision 146): the
    /// share of each covered cell's residents and jobs, as the preview
    /// (`moving` false: "move in") or the message once it stands (`moving`
    /// true: "moving in") says it; `nil` when no one does.
    static func movingInText(residents: Int64, jobs: Int64, moving: Bool) -> (english: String, chinese: String)? {
        guard residents > 0 || jobs > 0 else { return nil }
        var english: [String] = [], chinese: [String] = []
        if residents > 0 {
            english.append(residents == 1 ? "1 resident" : "\(residents) residents")
            chinese.append("居民 \(residents) 人")
        }
        if jobs > 0 {
            english.append(jobs == 1 ? "1 job" : "\(jobs) jobs")
            chinese.append("工作 \(jobs) 個")
        }
        return (english.joined(separator: " and ") + (moving ? " moving in" : " move in"), "搬進" + chinese.joined(separator: "、"))
    }

    /// What the map draws for the building tool; `nil` with another tool.
    public var buildingOverlay: BuildingOverlay? {
        guard tool == .building else { return nil }
        var overlay = BuildingOverlay()
        // Decision 146: buying out by area, the city's squares stand in no
        // one's way, so they are not drawn.
        overlay.showsCityBuildingSites = buildingMode == .build && !world.areaBuyOut
        if buildingMode == .zone, let drag = zoneDrag {
            overlay.zoneDrag = drag.planRect
            overlay.zoneDragColor = zoningZone.map(CityMap.zoneColor)
            // Decision 522: zoning for a use, the cells no station reaches
            // are greyed while the finger is down.
            if zoningZone?.use != nil {
                overlay.zoneDragOutOfReach = cellsOutOfReach(in: drag).map(\.planRect)
            }
        }
        if buildingMode == .sell, let sale = salePreview {
            // Decision 130: the building to sell, marked as the one chosen.
            overlay.site = PlanRect(sale.building)
            overlay.siteIsBuildable = true
        }
        if let preview = buildingPreview {
            let half = preview.kind.side / 2
            overlay.site = PlanRect(minX: preview.centre.x - half, minY: preview.centre.y - half,
                                    maxX: preview.centre.x - half + preview.kind.side, maxY: preview.centre.y - half + preview.kind.side)
            overlay.siteIsBuildable = preview.problem == nil
            overlay.boughtOut = preview.quote.cleared.map { PlanRect.cityBuilding(row: $0.row, column: $0.column, in: world) }
        }
        // Decision 140: a real-world map has a city building on nearly every
        // cell, and their squares over the whole view hid its streets; there
        // only those round the chosen site are drawn, enough to see where a
        // building fits between them, and none before a site is chosen.
        if world.geoAnchor != nil, overlay.showsCityBuildingSites {
            if let site = overlay.site {
                let reach = Self.citySitesReach
                overlay.citySitesArea = PlanRect(minX: site.minX - reach, minY: site.minY - reach, maxX: site.maxX + reach, maxY: site.maxY + reach)
            } else {
                overlay.showsCityBuildingSites = false
            }
        }
        return overlay
    }

    /// How far round a real-world map's chosen site its city buildings are
    /// drawn (decision 140): two cells.
    public static let citySitesReach = 2 * Land.cellLength

    /// What ``buildingKind`` costs a managed company: its building, and the
    /// land under it at that land's value; `nil` in free play, where it is
    /// free.
    public var buildingQuoteText: String? {
        guard world.accounts.mode == .management else { return nil }
        let kind = buildingKind
        let building = Money(kind.floorArea * PlacedBuildingRules.floorCost.amount)
        return language.text(
            "\(kind.title(in: language)): \(building.moneyText) to build, plus the land's value for \(kind.footprintArea) m²",
            "\(kind.title(in: .traditionalChinese))：建造費 \(building.moneyText)，另加 \(kind.footprintArea) m² 的土地使用權（依地價）"
        )
    }

    private func distance(_ building: PlacedBuilding, _ point: PlanPoint) -> Int64 {
        let dx = building.centre.x - point.x, dy = building.centre.y - point.y
        return dx * dx + dy * dy
    }
}

/// What building ``GameSession/buildingKind`` on the
/// ``GameSession/buildingSite`` would do (decision 95), as GameCore
/// worked it out on a copy of the world.
/// What ``GameSession/buildingPreview`` was worked out for (decision 488).
struct BuildingPreviewKey: Hashable {
    let revision: Int
    let site: PlanPoint
    let kind: PlacedBuildingKind
    let look: Int
}

public struct BuildingPreview: Hashable, Sendable {
    public let kind: PlacedBuildingKind
    public let centre: PlanPoint
    /// What it would cost, or `nil` when GameCore refused it.
    public let cost: Money?
    /// Why GameCore refused it, as the player reads it; `nil` when it
    /// would stand.
    public let problem: String?
    /// The parts of what it costs, and the cells whose city buildings it
    /// would buy out.
    public let quote: PlacedBuildingQuote
    /// The residents and jobs that would move in from the cells it buys
    /// out (decision 146: a share of each, by area); 0 when it is refused.
    public var residentsMovingIn: Int64 = 0
    public var jobsMovingIn: Int64 = 0
    /// Decision 660: when the cash does not cover it for the city's
    /// buildings it buys out, the nearest site the cash covers
    /// (``GameSession/cheaperBuildingSite(than:in:)``), which ``problem``
    /// names; `nil` otherwise.
    public var cheaperSite: CheaperBuildingSite?
}

/// A site near a building's that the cash covers, and its price (decision
/// 660).
public struct CheaperBuildingSite: Hashable, Sendable {
    public let centre: PlanPoint
    public let cost: Money
}

/// A rectangle of the plan, in world units: `minX ..< maxX` by `minY ..< maxY`.
public struct PlanRect: Hashable, Sendable {
    public let minX: Int64
    public let minY: Int64
    public let maxX: Int64
    public let maxY: Int64

    public init(minX: Int64, minY: Int64, maxX: Int64, maxY: Int64) {
        self.minX = minX
        self.minY = minY
        self.maxX = maxX
        self.maxY = maxY
    }

    /// The square the city's building on the cell at `row`, `column`
    /// stands on in `world` (decision 95): ``GameWorld/cityBuildingSide(row:column:)``
    /// across (decision 142), in the middle of the cell.
    public static func cityBuilding(row: Int, column: Int, in world: GameWorld) -> PlanRect {
        let side = world.cityBuildingSide(row: row, column: column)
        let inset = (Land.cellLength - side) / 2
        let minX = Int64(column) * Land.cellLength + inset, minY = Int64(row) * Land.cellLength + inset
        return PlanRect(minX: minX, minY: minY, maxX: minX + side, maxY: minY + side)
    }

    /// The square `building` stands on.
    public init(_ building: PlacedBuilding) {
        self.init(minX: building.minX, minY: building.minY, maxX: building.maxX, maxY: building.maxY)
    }
}

/// What the map draws for the building tool (decision 95).
public struct BuildingOverlay: Hashable, Sendable {
    /// Whether to draw where the city's buildings stand, so the player sees
    /// where a building would buy one out, and where: everywhere in view
    /// when `citySitesArea` is `nil`, otherwise only those it reaches (a
    /// real-world map's, round the chosen site, decision 140).
    public var showsCityBuildingSites = false
    public var citySitesArea: PlanRect?
    /// The building on the site, and whether GameCore would build it.
    public var site: PlanRect?
    public var siteIsBuildable = false
    /// The squares of the city's buildings it would buy out.
    public var boughtOut: [PlanRect] = []
    /// The cells a zoning drag would zone (decision 98), and the zone's
    /// colour (`nil` when it clears them).
    public var zoneDrag: PlanRect?
    public var zoneDragColor: PopTravel.RGB?
    /// Decision 522's sequel: how opaque the zone's colour fills the drag,
    /// near the legend's colour. At 0.35 over the dark map homes read as
    /// shops, shops as offices and sights as public buildings; from 0.65
    /// each reads as its own, and 0.75 leaves a margin while the map still
    /// shows faintly through.
    public static let zoneDragFillOpacity = 0.75
    /// Decision 522: the cells of ``zoneDrag`` no station's catchment
    /// reaches, which the city would never build on, as runs along rows.
    public var zoneDragOutOfReach: [PlanRect] = []

    public init() {}
}

extension GameWorld {
    /// The company's buildings that stand here but not in `after`, this
    /// world once a command ran on it: those it pulled down.
    func placedBuildings(clearedIn after: GameWorld) -> [PlacedBuilding] {
        let standing = Set(after.placedBuildings.map(\.id))
        return placedBuildings.filter { !standing.contains($0.id) }
    }
}
