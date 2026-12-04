import GameCore

// Decision 1139 (ROUTE-BLOCK-REASON): on a line's page, under decision
// 1050's "No way for trains on …", each leg no train can drive, why
// (``GameWorld/lineBlocks(_:pattern:)``) and what to do, in a sentence a
// player reads without knowing how the game finds a way; and "Show me",
// which closes the page and frames the place on the map.

/// A leg of a line no train can drive, as its page lists it (decision 1139).
public struct LineBlockRow: Hashable, Sendable, Identifiable {
    /// Its place in the list.
    public let id: Int
    /// "保安 → 臺南".
    public let title: String
    /// Why, and what to do.
    public let reason: String
    /// The part of the map "Show me" frames: the leg's two stations, the
    /// closed track or the depot in the way, or the station without a
    /// platform.
    public let region: WorldRegion?
}

extension GameWorld {
    /// The most legs a line's page lists (as decision 1050's sentence).
    static let lineBlockRowLimit = 3

    /// Line `id`'s legs no train can drive, the first three, each with why
    /// (decision 1139); empty when every leg can be driven or the line does
    /// not exist.
    public func lineBlockRows(_ id: LineID, in language: DisplayLanguage) -> [LineBlockRow] {
        lineBrokenLegs(id, in: language)?.rows ?? []
    }

    /// The rows of `blocks`, `line`'s broken legs (``lineBlocks(_:pattern:)``).
    func blockRows(of line: ServiceLine, blocks: [LineBlock], in language: DisplayLanguage) -> [LineBlockRow] {
        blocks.prefix(Self.lineBlockRowLimit).enumerated().map { index, block in
            let first = line.stops.indices.contains(block.leg.from) ? line.stops[block.leg.from] : nil
            let last = line.stops.indices.contains(block.leg.to) ? line.stops[block.leg.to] : nil
            let a = first.map(stationName) ?? "?", b = last.map(stationName) ?? "?"
            return LineBlockRow(
                id: index,
                title: "\(a) → \(b)",
                reason: Self.blockReasonText(block.reason, from: a, to: b, in: language) { self.stationName($0) },
                region: blockRegion(block.reason, stations: [first, last].compactMap(\.self))
            )
        }
    }

    /// Why a leg from `a` to `b` cannot be driven, and what to do.
    static func blockReasonText(
        _ reason: LineBlockReason, from a: String, to b: String, in language: DisplayLanguage, name: (StationID) -> String
    ) -> String {
        switch reason {
        case .noPlatform(let station):
            let name = name(station)
            return language.text(
                "\(name) has no platform yet: add one on the track with the network tool's Station.",
                "\(name) 還沒有月台：用路網工具的「車站」在軌道上設一座。"
            )
        case .notJoined:
            return language.text(
                "No track joins \(a) and \(b): lay track between them.",
                "\(a) 和 \(b) 之間沒有軌道相連：在兩站之間鋪上軌道。"
            )
        case .closedTrack:
            return language.text(
                "The only track between \(a) and \(b) is closed: select it and open it again.",
                "\(a) 到 \(b) 只有封閉的軌道接得通：選取那段軌道，重新開放。"
            )
        case .throughDepot(let depot):
            let depot = name(depot)
            return language.text(
                "The only track between \(a) and \(b) runs through the sidings of \(depot), which trains keep off: lay track around the depot.",
                "\(a) 到 \(b) 只能穿過 \(depot) 的機廠股道，載客列車不走機廠：繞過機廠另鋪一條軌道。"
            )
        case .platformDoesNotLeadOn:
            return language.text(
                "Trains stop at \(a) on a platform track that does not lead to \(b), though another platform does: join the two tracks (select the track, then Add X crossover).",
                "列車在 \(a) 停的那股月台接不到往 \(b) 的軌道（別股月台接得到）：選取軌道按「加 X 渡線」把兩股接起來。"
            )
        case .turnsRoundWithoutTrafficControl:
            return language.text(
                "Trains would have to turn back at \(a) to reach \(b), which they do at a stop only with traffic control on: turn on Traffic control under Whole network in the lines list, or lay track that goes on without turning back.",
                "列車要在 \(a) 折返才開得到 \(b)，但行車控制關著時列車不在中途站折返：在路線列表的「整個路網」打開「行車控制」，或鋪一條不用折返的軌道。"
            )
        case .facesTheOtherWay:
            return language.text(
                "Track joins \(a) and \(b), but trains would have to reverse on the way: a junction faces the other way. Lay a connecting curve that faces this way.",
                "\(a) 和 \(b) 之間的軌道有接上，但列車得在半路倒車才過得去：岔路的方向反了。在分岔的地方補一條朝這個方向的連絡線。"
            )
        case .other:
            return language.text(
                "Trains cannot run from \(a) to \(b): check the track between them.",
                "列車開不過 \(a) 到 \(b)：請檢查兩站之間的軌道。"
            )
        }
    }

    /// The part of the map "Show me" frames for `reason` on a leg between
    /// `stations`, with a margin, as the network report's sections
    /// (``NetworkFlowReport/region(from:to:in:)``).
    func blockRegion(_ reason: LineBlockReason, stations: [StationID]) -> WorldRegion? {
        var points: [(x: Int64, y: Int64)] = []
        func add(_ id: StationID) {
            if let p = station(id: id)?.location { points.append((p.x, p.y)) }
        }
        switch reason {
        case .noPlatform(let station):
            add(station)
        case .closedTrack(let edge):
            stations.first.map(add)
            if let edge = network.edge(edge) {
                for node in [edge.from, edge.to] {
                    if let p = network.node(node)?.position { points.append((p.x, p.y)) }
                }
            }
        case .throughDepot(let depot):
            stations.forEach(add)
            add(depot)
        case .platformDoesNotLeadOn, .turnsRoundWithoutTrafficControl:
            stations.first.map(add)
        case .notJoined, .facesTheOtherWay, .other:
            stations.forEach(add)
        }
        guard let first = points.first else { return nil }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points.dropFirst() {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        let margin = max(Double(max(maxX - minX, maxY - minY)) * 0.2, Double(500 * WorldCoordinate.unitsPerMetre))
        return WorldRegion(minX: Double(minX) - margin, minY: Double(minY) - margin, maxX: Double(maxX) + margin, maxY: Double(maxY) + margin)
    }
}

extension GameSession {
    /// "Show me" (decision 1139): the line's page closes and the map frames
    /// where `row`'s leg is stuck. Changes nothing in the world.
    public func showLineBlock(_ row: LineBlockRow) {
        guard let region = row.region else { return }
        closeLineDetails()
        if isFollowingVehicle { stopFollowingTrain() }
        lookOver(region)
    }

    /// "Show me", the button under each leg of ``GameWorld/lineBlockRows(_:in:)``.
    public var lineBlockShowTitle: String {
        language.text("Show me", "帶我去看")
    }
}
