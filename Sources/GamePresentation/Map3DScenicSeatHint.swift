import GameCore

/// Decision 2583: what a famous Japanese train is known for seeing, and from
/// which side as it runs now, for the seat picker. Which side is decision
/// 2085's (`Map3DScenicWindowCatalogEngine`), unchanged; here is where its
/// trains run on the game's own maps: only a train of a real line the company
/// bought, drawn as that train, on the line its entry tells of. The N700S
/// says nothing of Mount Fuji on the Sanyo Shinkansen, nor the 885 of Beppu
/// Bay on its way to Nagasaki.
public struct Map3DScenicSeatHint: Hashable, Sendable {
    /// Where one of decision 2085's trains runs in the game.
    struct Route: Sendable {
        /// ``LineAcquisition/realLine``.
        let realLine: String
        let trainKey: String
        /// What is seen, in the three languages.
        let view: RailPassportText
        /// The end its `outbound` runs to (``Map3DScenicTravelDirection``).
        let end: (latitude: Double, longitude: Double)
        /// Whether all of it lies past the junction its trains turn back at
        /// on their way out.
        var isPastJunction = false
    }

    static let routes: [Route] = {
        let oita = (latitude: 33.2331, longitude: 131.6067), beppuBay = RailPassportText("Beppu Bay", "別府灣", "別府湾")
        return [
            Route(realLine: "jrkyushu:NP", trainKey: "kyushu885", view: beppuBay, end: oita, isPastJunction: true),
            Route(realLine: "jrkyushu:NP", trainKey: "kyushu883", view: beppuBay, end: oita, isPastJunction: true),
            Route(realLine: "jrkyushu:NS", trainKey: "kyushu787", view: .init("the Hyuga coast", "日向灘海岸", "日向灘の海岸"), end: (31.9157, 131.4321)),
            Route(realLine: RealLineStock.hohiLine, trainKey: "kyushuAsoboy", view: .init("the rim of Aso's crater", "阿蘇外輪山", "阿蘇の外輪山"), end: oita),
            Route(realLine: RealLineStock.hohiLine, trainKey: "kyushuKawasemiYamasemi", view: .init("Aso's hills and valleys", "阿蘇的山林與溪谷", "阿蘇の山と渓谷"), end: oita),
            Route(realLine: RealLineStock.hohiLine, trainKey: "kyushuKiha185", view: .init("the five peaks of Aso", "阿蘇五岳", "阿蘇五岳"), end: oita),
            Route(realLine: "kyushushinkansen:KS", trainKey: "kyushu800", view: .init("the Yatsushiro Sea", "八代海", "八代海"), end: (31.5838, 130.5413)),
            Route(realLine: "kyushushinkansen:NK", trainKey: "n700sKamome", view: .init("Omura Bay", "大村灣", "大村湾"), end: (32.7521, 129.8699)),
            Route(realLine: "keihan:KH", trainKey: "keihan8000", view: .init("Fushimi and Higashiyama", "伏見與東山", "伏見と東山"), end: (35.0301, 135.7727)),
            Route(realLine: "jrwest:HRK", trainKey: "jrWest281", view: .init("Osaka Bay", "大阪灣", "大阪湾"), end: (34.4361, 135.2440)),
        ]
    }()

    public enum Side: Hashable, Sendable { case left, right, both }

    public let view: RailPassportText
    /// As the train runs now.
    public let side: Side

    init(view: RailPassportText, side: Side) {
        self.view = view
        self.side = side
    }

    /// `nil` for any other train.
    public init?(train: Train, in world: GameWorld) {
        guard let acquisition = world.acquisitions.first(where: { bought in
            bought.kind == .railway && bought.line.flatMap { world.line(id: $0) }?.assignedTrains.contains(train.id) ?? false
        }), let key = RealLineStock.setKeys(in: world)[train.id],
            let route = Self.routes.first(where: { $0.realLine == acquisition.realLine && $0.trainKey == key }),
            let isOutbound = Self.isOutbound(train, to: route.end, in: world)
        else { return nil }
        self.init(route: route, isOutbound: isOutbound)
    }

    init(route: Route, isOutbound: Bool) {
        let found = Map3DScenicWindowCatalogEngine.recommend(.init(
            trainKey: route.trainKey, travelDirection: isOutbound ? .outbound : .inbound, carIndex: 0,
            // On the way back it has yet to come to the junction.
            isReversedAfterJunction: route.isPastJunction && isOutbound))
        self.init(view: route.view, side: found.isBothSidesPanoramic ? .both : found.recommendedWindowSide == .left ? .left : .right)
    }

    /// Whether `train` faces `end` as it stands or runs now: the picker lays
    /// its seats that way, until it has turned back and left.
    static func isOutbound(_ train: Train, to end: (latitude: Double, longitude: Double), in world: GameWorld) -> Bool? {
        let stops = train.timetable
        guard let execution = train.execution, stops.indices.contains(execution.stop), stops.count > 1,
              let frame = RealWorldFrame(world: world) else { return nil }
        let goal = frame.worldPosition(latitude: end.latitude, longitude: end.longitude)
        func away(_ stop: Int) -> Double? {
            world.station(id: stops[stop].station).map { ((Double($0.point.x) - goal.x) * (Double($0.point.x) - goal.x)
                + (Double($0.point.y) - goal.y) * (Double($0.point.y) - goal.y)).squareRoot() }
        }
        let from: Int, turns: Bool
        switch execution {
        case .waitingAtStop(let stop, _): (from, turns) = (stop, stops[stop].reverses)
        case .travellingToStop(let stop, _): (from, turns) = (stop == 0 ? stops.count - 1 : stop - 1, false)
        }
        // The next stop at another station.
        guard let here = away(from), let next = (1..<stops.count).lazy.map({ (from + $0) % stops.count })
            .first(where: { stops[$0].station != stops[from].station }).flatMap(away) else { return nil }
        return (next < here) != turns
    }

    public func text(in language: DisplayLanguage) -> String {
        let name = view.text(in: language)
        return switch (language, side) {
        case (.english, .both): "Known for its views of \(name), on both sides."
        case (.english, .left): "Known for its views of \(name), on the left."
        case (.english, .right): "Known for its views of \(name), on the right."
        case (.traditionalChinese, .both): "這班車的名景是\(name)，兩側都看得到。"
        case (.traditionalChinese, .left): "這班車的名景是\(name)，看左側車窗。"
        case (.traditionalChinese, .right): "這班車的名景是\(name)，看右側車窗。"
        case (.japanese, .both): "この列車の見どころは\(name)。両側の窓から見えます。"
        case (.japanese, .left): "この列車の見どころは\(name)。左側の窓へ。"
        case (.japanese, .right): "この列車の見どころは\(name)。右側の窓へ。"
        }
    }
}
