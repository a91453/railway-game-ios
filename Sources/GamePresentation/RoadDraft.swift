import GameCore

// Decision 438 (the screens): the bus tool's roads mode. A finger dragged
// over the map draws a road through the cells it passes, each beside the
// last; the tool shows what GameCore's quote (`roadQuote(along:)`) makes
// of it, and the action button lays it (`buildRoad(along:)`). A tap on one
// of the player's roads picks the stretch it belongs to, to take up
// (`removeRoads(_:)`); the city's roads cannot be taken up. Nothing here
// is a game rule: GameCore prices the road and refuses what cannot be
// laid or taken up, and a refused edit changes nothing.
//
// After the island city's road tool (`Railway/island_city_reference_clean`,
// `g11.js`, `paving`): a road painted cell by cell under the finger. Here
// the cells the finger skipped between two moves are filled in, and the
// road is laid only on the action button, as the bus tool's routes are.

/// What the bus tool draws (decision 438).
public enum BusToolMode: Hashable, Sendable, CaseIterable {
    /// Bus routes: from a station, or between stops on the roads.
    case routes
    /// The player's own roads.
    case roads
    /// Decision 585: ferry routes between piers by the water.
    case ferries

    /// The mode picker's name: 公車, 道路, 渡輪.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .routes: language.text("Buses", "公車")
        case .roads: language.text("Roads", "道路")
        case .ferries: language.text("Ferries", "渡輪")
        }
    }
}

/// The road the bus tool's roads mode draws (presentation state only): the
/// cells the finger went over, in order, each beside the last.
public struct RoadDraft: Hashable, Sendable {
    public private(set) var cells: [CellPosition] = []

    public init() {}

    public var isEmpty: Bool { cells.isEmpty }

    /// Goes on to `cell` from the last cell, corner to corner and then
    /// straight on, so that no cell is skipped; a step back onto the cell
    /// before the last takes the last back. At most
    /// ``RoadGrid/longestBuiltRoad`` cells.
    mutating func extend(to cell: CellPosition) {
        guard var at = cells.last else {
            cells = [cell]
            return
        }
        while at != cell {
            let next = CellPosition(row: at.row + (cell.row - at.row).signum(), column: at.column + (cell.column - at.column).signum())
            if cells.count >= 2, cells[cells.count - 2] == next {
                cells.removeLast()
            } else {
                guard cells.count < RoadGrid.longestBuiltRoad else { return }
                cells.append(next)
            }
            at = next
        }
    }

    /// Goes on along the finger's way from `from` to `to` (decision 821):
    /// through each cell the line crosses, in turn, side by side, and
    /// corner to corner only where it passes within
    /// ``RoadCentreLines/cornerReach`` of the corner, so the road is drawn
    /// straight along the finger and inside its own cells. From the last
    /// cell's middle when `from` is not in it.
    mutating func extend(from: PlanPoint, to: PlanPoint) {
        guard let last = cells.last else {
            extend(to: CellPosition(containing: to))
            return
        }
        let start = CellPosition(containing: from) == last ? from : last.middle
        let side = Double(Land.cellLength)
        let ax = Double(start.x), ay = Double(start.y), dx = Double(to.x) - ax, dy = Double(to.y) - ay
        let target = CellPosition(containing: to)
        var row = last.row, column = last.column
        let stepColumn = dx > 0 ? 1 : -1, stepRow = dy > 0 ? 1 : -1
        // Where the line crosses the next column line and row line, as a
        // share of the way.
        func crossing(_ index: Int, _ step: Int, _ origin: Double, _ delta: Double) -> Double {
            guard delta != 0 else { return .infinity }
            return ((Double(index + (step > 0 ? 1 : 0)) * side) - origin) / delta
        }
        let length = (dx * dx + dy * dy).squareRoot()
        while row != target.row || column != target.column {
            let columnsLeft = target.column != column, rowsLeft = target.row != row
            let atColumn = columnsLeft ? crossing(column, stepColumn, ax, dx) : .infinity
            let atRow = rowsLeft ? crossing(row, stepRow, ay, dy) : .infinity
            var next = CellPosition(row: row, column: column)
            if columnsLeft, rowsLeft, length > 0 {
                let cornerX = Double(column + (stepColumn > 0 ? 1 : 0)) * side, cornerY = Double(row + (stepRow > 0 ? 1 : 0)) * side
                let offLine = abs(dx * (cornerY - ay) - dy * (cornerX - ax)) / length
                if offLine <= RoadCentreLines.cornerReach {
                    next = CellPosition(row: row + stepRow, column: column + stepColumn)
                }
            }
            if next.row == row, next.column == column {
                next = atColumn <= atRow ? CellPosition(row: row, column: column + stepColumn) : CellPosition(row: row + stepRow, column: column)
                // A side step at right angles to the one before, round a
                // corner the line passes as near (a move ended between
                // the two): corner to corner instead.
                if cells.count >= 2, length > 0 {
                    let before = cells[cells.count - 2]
                    if abs(next.row - before.row) == 1, abs(next.column - before.column) == 1 {
                        let cornerX = Double(max(before.column, next.column)) * side, cornerY = Double(max(before.row, next.row)) * side
                        if abs(dx * (cornerY - ay) - dy * (cornerX - ax)) / length <= RoadCentreLines.cornerReach {
                            cells.removeLast()
                        }
                    }
                }
            }
            let before = cells.count
            extend(to: next)
            if cells.count == before, cells.last != next { return }
            row = next.row
            column = next.column
        }
    }

    /// ROAD-FORK-CELL (decision 821's next step): a road drawn off a road
    /// already there at a slant takes side steps beside it first, and with
    /// the road cells beside them they make blocks of 2 × 2, drawn as small
    /// triangles and paid for a cell too many. A new cell of the road drawn
    /// in such a block (with cells that have a road, `roads`, the city's or
    /// the player's, or are drawn) goes instead through a road cell beside
    /// the cells before and after it, side by side where it can, or is left
    /// out where those two are beside each other: the road drawn keeps on
    /// along the road until it leaves it, and the fork is a plain T, its
    /// cells not laid. The same where it comes onto a road. The first and
    /// last cells (under the finger), and a cell the road drawn goes
    /// through twice, are left.
    mutating func join(_ roads: RoadGrid) {
        func beside(_ a: CellPosition, _ b: CellPosition) -> Bool {
            a != b && abs(a.row - b.row) <= 1 && abs(a.column - b.column) <= 1
        }
        var passes = 0
        changing: while passes < 2 * RoadGrid.longestBuiltRoad {
            passes += 1
            let drawn = Set(cells)
            func paved(_ cell: CellPosition) -> Bool { drawn.contains(cell) || roads.contains(cell) }
            for index in cells.indices.dropFirst().dropLast() {
                let at = cells[index]
                guard !roads.contains(at), cells.lazy.filter({ $0 == at }).count == 1 else { continue }
                let block = [(-1, -1), (-1, 0), (0, -1), (0, 0)].contains { dr, dc in
                    let row = at.row + dr, column = at.column + dc
                    return [(0, 0), (0, 1), (1, 0), (1, 1)].allSatisfy { paved(CellPosition(row: row + $0, column: column + $1)) }
                }
                guard block else { continue }
                let before = cells[index - 1], after = cells[index + 1]
                // The road cells round it beside both, those beside it
                // side by side first.
                let round = [(-1, 0), (0, -1), (0, 1), (1, 0), (-1, -1), (-1, 1), (1, -1), (1, 1)]
                    .map { CellPosition(row: at.row + $0, column: at.column + $1) }
                if let road = round.first(where: { roads.contains($0) && beside($0, before) && beside($0, after) }) {
                    cells[index] = road
                } else if beside(before, after) {
                    cells.remove(at: index)
                } else {
                    continue
                }
                // A way there and back is one cell.
                var back = 1
                while back < cells.count - 1 {
                    if cells[back - 1] == cells[back + 1] { cells.removeSubrange(back...back + 1) } else { back += 1 }
                }
                continue changing
            }
            return
        }
    }
}

/// What the drawn road would be, as GameCore quotes it.
public struct RoadPreview: Hashable, Sendable {
    /// The cells with no road yet, which it lays.
    public let laid: [CellPosition]
    /// Their metres and price.
    public let metres: Int64
    public let price: Money
    /// Why it cannot be laid, as the player reads it; `nil` when it can.
    public let problem: String?
    /// The cell on water or too steep, when that is why.
    public let refused: CellPosition?
    /// The metres of the drawn road on road already there (the city's
    /// streets or the player's own), which it joins and does not lay again
    /// (decision 476's sequel).
    public var joined: Int64 = 0
    /// On a real-world map, the cells of the city's road it takes as the
    /// player's, for nothing (decision 487): the base map draws its own
    /// streets, not those cells, so the road is laid as drawn.
    public var taken: [CellPosition] = []

    /// Whether the action button lays it: no problem, and a cell to lay or
    /// take.
    public var canBuild: Bool {
        problem == nil && !(laid.isEmpty && taken.isEmpty)
    }

    /// `draft` quoted in `world`; `nil` with no cell.
    static func make(_ draft: RoadDraft, in world: GameWorld, language: DisplayLanguage) -> RoadPreview? {
        guard !draft.isEmpty else { return nil }
        do throws(GameError) {
            let quote = try world.roadQuote(along: draft.cells)
            var problem: String?
            if quote.price > .zero, !world.economy.canAfford(quote.price) {
                problem = GameError.insufficientFunds(required: quote.price, available: world.economy.balance).playerMessage(in: language)
            }
            var joined: Int64 = 0
            if let roads = world.roads {
                var seen = Set<CellPosition>()
                for (index, cell) in draft.cells.enumerated() where roads.contains(cell) && seen.insert(cell).inserted {
                    joined += index == 0 ? RoadGrid.straightMetres : RoadGrid.metres(from: draft.cells[index - 1], to: cell)
                }
            }
            return RoadPreview(
                laid: quote.cells, metres: quote.metres, price: quote.price, problem: problem, refused: nil, joined: joined, taken: quote.taken
            )
        } catch {
            var refused: CellPosition?
            var problem = error.playerMessage(in: language)
            switch error {
            case .onWater(let row, let column), .roadTooSteep(let row, let column):
                refused = CellPosition(row: row, column: column)
                problem = language.text("A road can't go here: water or a slope too steep.", "這裡不能鋪路：是水面或太陡的坡。")
            default:
                break
            }
            return RoadPreview(laid: [], metres: 0, price: .zero, problem: problem, refused: refused)
        }
    }

    /// The line the bus tool shows: how much new road, and what is road
    /// already (joined, free).
    public func line(in language: DisplayLanguage) -> String? {
        guard problem == nil else { return nil }
        guard !laid.isEmpty else {
            guard !taken.isEmpty else { return language.text("There's a road here already.", "這裡已經有路了。") }
            return language.text(
                "Along \(BusRouteText.distance(joined, in: language)) of road already there, free",
                "沿現有的路 \(BusRouteText.distance(joined, in: language))，不用錢"
            )
        }
        let new = language.text("\(BusRouteText.distance(metres, in: language)) of new road", "新鋪 \(BusRouteText.distance(metres, in: language))")
        guard joined > 0 else { return new }
        return language.text(
            "\(new); joins \(BusRouteText.distance(joined, in: language)) of road already there, free",
            "\(new)，接上現有的路 \(BusRouteText.distance(joined, in: language))，這段不用錢"
        )
    }
}

/// One of the player's roads picked to take up (decision 438): the stretch
/// of their cells joined to the cell tapped.
public struct RoadRemoval: Hashable, Sendable {
    public let cells: [CellPosition]
    /// Why it cannot be taken up (a bus route goes along it); `nil` when it
    /// can.
    public let problem: String?

    public var canRemove: Bool { problem == nil }
}

/// The player's roads and the road drawn, for the 2D map (decision 438;
/// decision 476: drawn as the base map's lanes are, each road one line
/// through its cells' middles, ``RoadCentreLines``).
public struct RoadMapOverlay: Hashable, Sendable {
    /// On a real-world map, whose base map does not have them, the player's
    /// roads as streets.
    public var streets: [[PlanPoint]] = []
    /// While the roads mode is open, the player's roads, marked along their
    /// middle so that the roads that can be taken up show.
    public var own: [[PlanPoint]] = []
    /// The road drawn, as it would be laid (with its joins to the roads
    /// beside it), drawn faint.
    public var draft: [[PlanPoint]] = []
    /// The cell a road can't go on, ringed dashed red.
    public var refused: CellPosition?
    public var isBuildable = false
    /// The stretch picked to take up.
    public var removal: [[PlanPoint]] = []
}

extension GameSession {
    /// Whether the bus tool draws routes or roads (decision 438). Lets go
    /// of what was drawn in the other.
    public func setBusMode(_ mode: BusToolMode) {
        lastFeederMode = FeederMode(mode)
        guard mode != busMode else { return }
        busMode = mode
        map3DDraws = false
        clearBusDraft()
        clearRoadDraft()
        message = nil
    }

    /// The finger at `end` of a drag in the roads mode that began at
    /// `start`: the road drawn goes on through the cells it passes. A drag
    /// that begins on the last cell of the road drawn carries it on; any
    /// other begins a new road.
    public func dragRoad(from start: PlanPoint, to end: PlanPoint) {
        guard busMode == .roads, world.roads != nil else { return }
        if roadDragStart != start {
            roadDragStart = start
            roadDragFinger = start
            roadRemoval = nil
            if roadDraft.cells.last != CellPosition(containing: start) { roadDraft = RoadDraft() }
            roadDraft.extend(to: CellPosition(containing: start))
        }
        guard world.bounds.contains(end) else { return }
        let before = roadDraft
        roadDraft.extend(from: roadDragFinger ?? start, to: end)
        if roadDraft != before {
            // The land under it first, so a real-world map's streets there
            // are known.
            readLandUnderRoadDraft()
            if let roads = world.roads { roadDraft.join(roads) }
        }
        roadDragFinger = end
        if roadDraft != before || roadPreview == nil { refreshRoadPreview() }
    }

    /// The finger lifted: the road drawn stays, to lay with the action
    /// button.
    public func endRoadDrag(from start: PlanPoint, to end: PlanPoint) {
        dragRoad(from: start, to: end)
        roadDragStart = nil
        roadDragFinger = nil
    }

    /// The drag was taken over (a second finger): the road drawn goes.
    public func cancelRoadDrag() {
        roadDragStart = nil
        roadDragFinger = nil
        clearRoadDraft()
    }

    /// A tap in the roads mode: on one of the player's roads picks its
    /// stretch to take up, a tap on it again lets go; on the city's road
    /// says it cannot be taken up.
    func tapRoadTool(at point: PlanPoint) {
        guard let roads = world.roads else { return }
        let cell = CellPosition(containing: point)
        roadDraft = RoadDraft()
        roadPreview = nil
        if roadRemoval?.cells.contains(cell) == true {
            roadRemoval = nil
            return
        }
        roadRemoval = nil
        guard roads.contains(cell) else {
            message = StatusMessage(kind: .failure, text: language.text(
                "Drag across the map to lay a road. Tap one of your roads to take it up.",
                "在地圖上拖過要鋪路的地方。點自己鋪的路可以拆掉。"
            ))
            return
        }
        // Decision 487: a real-world map does not draw the city's road
        // cells (the base map draws its streets), so a tap on one is told
        // how to draw a road, not that it is the city's.
        let real = world.geoAnchor != nil
        guard roads.built.contains(cell) else {
            if real {
                message = StatusMessage(kind: .failure, text: language.text(
                    "Drag across the map to lay a road. Tap one of your roads to take it up.",
                    "在地圖上拖過要鋪路的地方。點自己鋪的路可以拆掉。"
                ))
                return
            }
            message = StatusMessage(kind: .failure, text: language.text(
                "This is the city's road; it can't be taken up.", "這是城市的路，不能拆。"
            ))
            return
        }
        let stretch = Self.ownStretch(at: cell, in: roads, real: real)
        var problem: String?
        var copy = world
        do throws(GameError) {
            try copy.removeRoads(stretch)
        } catch {
            if case .roadInUse(let id) = error {
                let name = BusRouteText.name(id, city: world.busRoute(id: id)?.station == nil, in: language)
                problem = language.text(
                    "\(name) runs on this road. Change the route first.", "\(name)走這段路，要先改路線。"
                )
            } else {
                problem = error.playerMessage(in: language)
            }
        }
        if problem == nil, real, let route = routeBroken(byTakingUp: stretch, from: roads) {
            let name = BusRouteText.name(route.id, city: route.station == nil, in: language)
            problem = language.text(
                "\(name) runs on this road. Change the route first.", "\(name)走這段路，要先改路線。"
            )
        }
        roadRemoval = RoadRemoval(cells: stretch, problem: problem)
    }

    /// BUGHUNT_BUILD P2-1: on a real-world map the buses go along the base
    /// map's roads and the player's own (``busRoads``), while GameCore
    /// measures them along the road cells, which a stretch over the city's
    /// cells leaves as they were when it is taken up. The first route whose
    /// way on the map joins now and would break without `stretch`, or
    /// `nil`.
    ///
    /// Review L1-1: working out every route's way twice, the bus roads'
    /// networks let go each time, held a tap 2 s with 19 city routes (Linux
    /// debug). A way that comes nowhere near the stretch has a way without
    /// it (taking roads up leaves the rest as they were), so only the
    /// routes whose way as the map draws it (``busPathMemo``) passes it are
    /// worked out again, on a copy of the bus roads without the stretch;
    /// the bus roads themselves, and the ways the map keeps, are left as
    /// they are.
    func routeBroken(byTakingUp stretch: [CellPosition], from roads: RoadGrid) -> BusRoute? {
        guard let onRoads = busRoads else { return nil }
        let taken = Set(stretch), version = onRoads.ownVersion
        let passing = world.busRoutes.compactMap { route -> (BusRoute, PlanPoint?)? in
            let at: PlanPoint?
            if let id = route.station {
                guard let station = world.station(id: id) else { return nil }
                at = station.location
            } else {
                at = nil
            }
            let points: [PlanPoint]
            if let known = busPathMemo[route.id], known.stops == route.stops, known.station == at, known.onRoads, known.ownRoads == version {
                guard known.broken.isEmpty else { return nil }
                points = known.points
            } else {
                let way = onRoads.way(ofSaved: route.stops, station: at)
                guard way.firstBroken == nil else { return nil }
                points = way.points
            }
            return Self.way(points, passes: taken) ? (route, at) : nil
        }
        guard !passing.isEmpty else { return nil }
        let without = onRoads.trying(ownRoads: roads.built.subtracting(stretch))
        return passing.first { without.way(ofSaved: $0.0.stops, station: $0.1).firstBroken != nil }?.0
    }

    /// Review L1-1: whether a way drawn through `points` may go along the
    /// player's road on `cells`: whether a point of it lies within two
    /// cells of one. A road's line runs through its cells' middles and is
    /// joined to the base map's roads within a cell of them, so the pieces
    /// a stretch's taking up removes end within about a cell and a half of
    /// its cells (the rounded corners move a point 8 m more).
    static func way(_ points: [PlanPoint], passes cells: Set<CellPosition>) -> Bool {
        guard !cells.isEmpty else { return false }
        return points.contains { point in
            let cell = CellPosition(containing: point)
            return (-2...2).contains { dr in
                (-2...2).contains { dc in cells.contains(CellPosition(row: cell.row + dr, column: cell.column + dc)) }
            }
        }
    }

    /// The stretch of the player's road cells joined to `cell` (side by
    /// side or corner to corner), the nearest first, at most
    /// ``RoadGrid/longestBuiltRoad``: it goes on through the player's cells
    /// the city has no road in, so a stretch ends where it meets the city's
    /// roads; on a real-world map (`real`), whose city road cells are not
    /// drawn, through all the player's cells (decision 487).
    static func ownStretch(at cell: CellPosition, in roads: RoadGrid, real: Bool = false) -> [CellPosition] {
        var found = [cell], seen: Set<CellPosition> = [cell], next = 0
        let city = real ? [] : roads.cells
        while next < found.count, found.count < RoadGrid.longestBuiltRoad {
            let at = found[next]
            next += 1
            guard at == cell || !city.contains(at) else { continue }
            for dr in -1...1 {
                for dc in -1...1 where dr != 0 || dc != 0 {
                    let near = CellPosition(row: at.row + dr, column: at.column + dc)
                    guard roads.built.contains(near), !city.contains(near), seen.insert(near).inserted,
                          found.count < RoadGrid.longestBuiltRoad else { continue }
                    found.append(near)
                }
            }
        }
        return found
    }

    /// Lays the road drawn, or takes up the stretch picked, and pays for
    /// it. Returns whether it did.
    @discardableResult
    public func confirmRoad() -> Bool {
        if let removal = roadRemoval {
            guard removal.canRemove else { return false }
            let done = perform(.removeRoads(removal.cells.map(PlayerCommand.Edit.BusStop.init))) { _, _, _ in
                language.text("The road is taken up.", "這段路拆掉了。")
            }
            guard done != nil else { return false }
            clearRoadDraft()
            playSound?(.dismantled)
            return true
        }
        guard let shown = roadPreview, shown.canBuild else { return false }
        // The road drawn is worked out again for the world as it is now: an
        // undo, or time running on, may have changed what it costs since the
        // button showed its price. A price the player has not seen is shown
        // first rather than paid.
        guard let preview = RoadPreview.make(roadDraft, in: world, language: language) else { return false }
        guard preview == shown else {
            roadPreview = preview
            message = StatusMessage(kind: .failure, text: preview.canBuild
                ? language.text(
                    "The road now costs \(preview.price.moneyText). Tap again to lay it.",
                    "這段路現在造價 \(preview.price.moneyText)，再按一次就鋪。"
                )
                : preview.problem ?? language.text("There's a road here already.", "這裡已經有路了。"))
            return false
        }
        let done = perform(.buildRoad(along: roadDraft.cells.map(PlayerCommand.Edit.BusStop.init))) { _, _, after in
            // Decision 476: the price the button showed, also with
            // unlimited funds, where the cash does not go down.
            preview.price == .zero
                ? language.text("The road is built, along road already there: free.", "路鋪好了，沿現有的路，不用錢。")
                : after.economy.unlimitedFunds
                ? language.text(
                    "The road is built. It cost \(preview.price.moneyText); with unlimited funds nothing is paid.",
                    "路鋪好了。造價 \(preview.price.moneyText)，資金無限不扣錢。"
                )
                : language.text("The road is built, for \(preview.price.moneyText).", "路鋪好了，花費 \(preview.price.moneyText)。")
        }
        guard done != nil else { return false }
        clearRoadDraft()
        playSound?(.heavyWorks)
        return true
    }

    /// Lets go of the road drawn and the stretch picked.
    public func clearRoadDraft() {
        roadDraft = RoadDraft()
        roadPreview = nil
        roadRemoval = nil
        roadDragStart = nil
        roadDragFinger = nil
    }

    /// Takes back the road drawn's last cell.
    public func removeLastRoadCell() {
        guard !roadDraft.isEmpty else { return }
        var cells = roadDraft.cells
        cells.removeLast()
        roadDraft = RoadDraft()
        for cell in cells { roadDraft.extend(to: cell) }
        refreshRoadPreview()
    }

    func refreshRoadPreview() {
        readLandUnderRoadDraft()
        roadPreview = RoadPreview.make(roadDraft, in: world, language: language)
    }

    /// Review BUGHUNT_BUILD P3-7: on a map whose land is read in as it is
    /// needed, the land of each block the road drawn crosses, and with it
    /// the base map's roads there, so a road along a real street far from
    /// the stations is priced (and laid) as along road already there, as
    /// it is near them. Not an edit, as for the building tool.
    private func readLandUnderRoadDraft() {
        guard let read = world.landBlocks else { return }
        var asked = Set<LandBlock>()
        for cell in roadDraft.cells {
            let block = LandBlock(cellRow: cell.row, column: cell.column)
            guard !read.contains(block), asked.insert(block).inserted else { continue }
            readLand(within: 1, of: cell.middle)
        }
    }

    /// The player's roads and the road drawn, for the 2D map: `nil` outside
    /// the roads mode on a map with no base map (whose streets draw the
    /// player's roads with the city's), and with nothing to draw.
    public var roadMapOverlay: RoadMapOverlay? {
        guard let roads = world.roads else { return nil }
        let inMode = tool == .bus && busMode == .roads
        let real = world.geoAnchor != nil
        guard inMode || (real && !roads.built.isEmpty) else { return nil }
        var overlay = RoadMapOverlay()
        let own = RoadCentreLines.lines(of: roads.built)
        // ROAD-JOIN-DRAW: with the pieces the buses take from a road's end
        // to the street beside it, so the road is seen to meet it.
        let onRoads = real ? busRoads : nil
        if real { overlay.streets = own + (onRoads?.ownJoins ?? []) }
        if inMode {
            overlay.own = own
            let drawn = Set(roadDraft.cells)
            if !drawn.isEmpty {
                // Decision 821: with the player's roads it joins, whole, so
                // each line through the cells drawn is drawn as it will be
                // laid (only those lines are walked); on a map with no base
                // map, with the city's road cells beside it too.
                var near = roads.built.union(drawn)
                if !real {
                    for cell in drawn {
                        for dr in -1...1 {
                            for dc in -1...1 {
                                let beside = CellPosition(row: cell.row + dr, column: cell.column + dc)
                                if roads.contains(beside) { near.insert(beside) }
                            }
                        }
                    }
                }
                overlay.draft = RoadCentreLines.lines(of: near, touching: drawn)
                if let onRoads {
                    // The joins it would have where it ends beside a street.
                    let ends = RoadCentreLines.ends(of: roads.built.union(drawn)).filter { drawn.contains(CellPosition(containing: $0)) }
                    overlay.draft += onRoads.joins(ofEnds: ends)
                }
            }
            overlay.refused = roadPreview?.refused
            overlay.isBuildable = roadPreview?.canBuild ?? false
            if let removal = roadRemoval?.cells { overlay.removal = RoadCentreLines.lines(of: Set(removal)) }
        }
        return overlay
    }
}
