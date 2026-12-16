import GameCore

/// Decision 1635. Only the selected track and its availability are observations.
/// Occupied and reserved blocks are healthy signals. Decision 1559's faults
/// and dispatcher confirmation are comparisons, never commands or live alarms.
public struct DegradedSignalSingleTrackAdvisor: Equatable, Sendable {
    private typealias Engine = DegradedSignalSingleTrackEngine
    private typealias Rules = DegradedSignalSingleTrackConstants

    enum Target: Hashable, Sendable {
        case edge(TrackEdgeID), station(StationID), node(TrackNodeID), network
    }

    /// A tick can finish a pending closure without changing commandRevision.
    /// Neither the world nor the simulation clock participates in equality.
    public struct Request: Hashable, Sendable {
        let target: Target
        let revision: Int
        let closingCount: Int
        let language: DisplayLanguage
    }

    /// Copy only the map reference and the copy-on-write collections needed
    /// by the advisor. No session, train state or routing cache crosses actors.
    public struct Snapshot: Sendable {
        let network: RailwayNetwork
        let anchor: GeoAnchor?
        let country: String
        let purchases: [LineAcquisition]
        let lines: [ServiceLine]

        public init(world: GameWorld) {
            network = world.network
            anchor = world.geoAnchor
            country = world.disruptions?.country ?? HolidayCalendar.home
            purchases = world.acquisitions
            lines = world.lines
        }
    }

    public struct Estimate: Equatable, Sendable, Identifiable {
        public var id: String { mode.rawValue }
        public let title: String
        public let metrics: String
        let mode: DegradedSignalMode
        let speedKmh: Int
        let traverseSec: Int?
        let pairsPerHour: Int
    }

    public let title: String
    public let section: String
    public let current: Estimate
    public let comparisonTitle: String
    public let comparisons: [Estimate]
    public let token: String
    public let bus: String
    let edge: TrackEdgeID
    let sightKmh: Int
    let activationMin: Int

    @MainActor
    public static func request(for session: GameSession) -> Request? {
        guard !session.world.network.edges.isEmpty else { return nil }
        let target: Target
        switch session.tool {
        case .select:
            guard session.tappedTrainID == nil, session.selectedBuildingID == nil,
                  session.trackUpgrade == nil else { return nil }
            if let station = session.selectedStationID {
                target = .station(station)
            } else if let edge = session.selectedTrackEdge {
                target = .edge(edge)
            } else {
                return nil
            }
        case .network:
            switch session.networkMode {
            case .cableway: return nil
            case .platform, .passingLoop, .remove:
                target = session.networkEdgePoint.map { .edge($0.edge) } ?? .network
            case .depot:
                guard let node = session.networkDepotEnd else { return nil }
                target = .node(node)
            case .build:
                func existing(_ anchor: NetworkAnchor?) -> Target? {
                    switch anchor {
                    case .track(let point): .edge(point.edge)
                    case .node(let node): .node(node)
                    case .point, nil: nil
                    }
                }
                guard let pick = existing(session.networkEnd) ?? existing(session.networkStart) else { return nil }
                target = pick
            }
        case .train, .building, .bus: return nil
        }
        return Request(target: target, revision: session.commandRevision,
                       closingCount: session.world.closingTrack.count, language: session.language)
    }

    /// Run the lookup and the arithmetic in the view task so cancellation propagates.
    @concurrent public static func advisory(_ snapshot: Snapshot, request: Request) async -> Self? {
        guard !Task.isCancelled else { return nil }
        let result = try? make(snapshot, target: request.target, language: request.language)
        return Task.isCancelled ? nil : result
    }

    private static func selectedEdge(_ target: Target, in network: RailwayNetwork) throws -> TrackEdge? {
        func rail(_ id: TrackEdgeID) -> TrackEdge? {
            guard let edge = network.edge(id), !edge.system.isGuideway else { return nil }
            return edge
        }
        let candidates: [TrackEdgeID]
        switch target {
        case .edge(let id): return rail(id)
        case .station(let id): candidates = network.platforms(of: id).map(\.edge)
        case .node(let id): candidates = network.node(id)?.ends.map(\.edge) ?? []
        case .network:
            // A labelled example from this network, never an unrelated edge
            // substituted for an invalid track or a station without rails.
            for ids in [network.closedEdges, network.closingEdges] {
                for id in ids {
                    try Task.checkCancellation()
                    if let edge = rail(id) { return edge }
                }
            }
            for edge in network.edges {
                try Task.checkCancellation()
                if !edge.system.isGuideway { return edge }
            }
            return nil
        }
        var first: TrackEdge?
        for id in candidates {
            try Task.checkCancellation()
            guard let edge = rail(id) else { continue }
            if network.isClosed(id) || network.isClosing(id) { return edge }
            if first == nil { first = edge }
        }
        return first
    }

    /// Recognise a matching second edge laid by the double-track tool in
    /// either direction. A nearby crossing or another gauge is not a pair.
    private static func parallel(to edge: TrackEdge, in network: RailwayNetwork) throws -> TrackEdge? {
        guard let start = network.node(edge.from)?.position, let end = network.node(edge.to)?.position else { return nil }
        func beside(_ a: WorldCoordinate, _ b: WorldCoordinate) -> Bool {
            let dx = a.x - b.x, dy = a.y - b.y
            let reach = DoubleTrack.spacing + DoubleTrack.joinReach
            guard abs(dx) <= reach, abs(dy) <= reach, abs(a.z - b.z) <= DoubleTrack.joinReach else { return false }
            let squared = dx * dx + dy * dy
            return squared >= RailwayNetwork.trackSpacing * RailwayNetwork.trackSpacing && squared <= reach * reach
        }
        // Scan nodes once. Only edges ending beside the selection can match.
        for node in network.nodes {
            try Task.checkCancellation()
            guard beside(start, node.position) else { continue }
            for connection in node.ends {
                guard connection.edge != edge.id, let other = network.edge(connection.edge),
                      other.system == edge.system, other.gauge == edge.gauge,
                      let a = network.node(other.from)?.position, let b = network.node(other.to)?.position,
                      beside(end, other.from == node.id ? b : a),
                      let main = TrackGeometry(from: start, to: end, curve: edge.curve, profile: edge.profile),
                      let second = TrackGeometry(from: a, to: b, curve: other.curve, profile: other.profile),
                      beside(main.location(at: main.length / 2).position, second.location(at: second.length / 2).position)
                else { continue }
                return other
            }
        }
        return nil
    }

    static func make(_ snapshot: Snapshot, target: Target, language: DisplayLanguage) throws -> Self? {
        try Task.checkCancellation()
        let network = snapshot.network
        guard let selected = try selectedEdge(target, in: network) else { return nil }
        let country = snapshot.anchor.map { CountryLookup.country(at: $0) } ?? snapshot.country
        let region: DegradedSignalRegion
        let place: String
        switch country {
        case "TW": (region, place) = (.taiwan, language.text("Taiwan", "台灣"))
        case "HK": (region, place) = (.hongKong, language.text("Hong Kong", "香港"))
        case "JP": (region, place) = (.japan, language.text("Japan", "日本"))
        case "FI": (region, place) = (.finland, language.text("Finland", "芬蘭"))
        default: return nil
        }
        let other = try parallel(to: selected, in: network)
        let tracks = [selected, other].compactMap { $0 }
        let usable = tracks.filter { !network.isClosed($0.id) && !network.isClosing($0.id) }
        let edge = usable.first ?? selected
        var lineClass: DegradedSignalLineClass = region == .hongKong ? .metro : .conventional
        var speed = (region == .hongKong ? TrainPerformance.metro : .standard).topSpeed
        for purchase in snapshot.purchases where purchase.kind == .railway {
            try Task.checkCancellation()
            guard purchase.track?.contains(edge.id) == true, let id = purchase.line,
                  let line = snapshot.lines.first(where: { $0.id == id }) else { continue }
            speed = line.performance.topSpeed
            let system = purchase.realLine.split(separator: ":").first
            if region == .japan, line.isHighSpeed || system?.hasSuffix("shinkansen") == true {
                lineClass = .shinkansen
            }
            break
        }
        let limit = min(speed, edge.speedLimits.map(\.speed).min() ?? speed)
        let metres = Engine.ceilDiv(Int(edge.length), Int(WorldCoordinate.unitsPerMetre))
        let profile = Section(region: region, lineClass: lineClass, lengthM: metres, lineSpeedKmh: Int(limit), usableTracks: usable.count)
        try Task.checkCancellation()
        let current = try profile.estimate(in: language)
        let sight = try Engine.regionalSightCapKmh(region: region, lineClass: lineClass)
        guard let activation = DegradedSignalSingleTrackSpec.busActivations.first(where: { $0.region == region }) else { return nil }
        let comparisons = usable.isEmpty ? [] : try [
            profile.estimate(failed: 1, in: language),
            profile.estimate(failed: Rules.substituteBlockTrackCircuitThreshold, confirmed: true, in: language),
            profile.estimate(closed: true, in: language),
        ]
        var parts = [place, edge.id.displayText(in: language), language.text("\(metres) m", "\(metres) 公尺")]
        if target == .network { parts.insert(language.text("Network example", "路網範例"), at: 0) }
        if tracks.contains(where: { network.isClosing($0.id) }) {
            parts.append(language.text("Closing after trains clear", "列車出清後封閉"))
        }
        if usable.count == 2 {
            parts.append(language.text("Both tracks open", "雙線通車"))
        } else if tracks.count == 2 && usable.count == 1 {
            parts.append(language.text("One track remains open", "僅剩一線通車"))
        } else if usable.count == 1 {
            parts.append(language.text("Single track", "單線"))
        }
        parts.append(language.text("Regional sight limit \(sight) km/h", "區域目視限速 \(sight) km/h"))
        let percent = Rules.speedRestrictionOnlyPermille * 100 / Rules.permilleDenominator
        let minutes = Rules.shortRepairMin
        let batch = Rules.maxConvoyCount
        return Self(
            title: language.text("Single-track and degraded signalling advisor", "單線區間與號誌降級保安顧問"),
            section: parts.joined(separator: " · "), current: current,
            comparisonTitle: language.text("If signalling fails or the section closes", "號誌失效或封閉時的試算"),
            comparisons: comparisons,
            token: language.text(
                "One token allows up to \(batch) trains in one direction. Reverse only after all trains clear and the token returns.",
                "一區間一支路籤，同向最多連發 \(batch) 列。全數出清並交還路籤後才能換向。"),
            bus: language.text(
                "Plan buses on full closure, or below \(percent)% capacity if repairs exceed \(minutes) min and trains cannot turn back. First bus after \(activation.minutes) min.",
                "全線封閉，或運能低於 \(percent)%、搶修超過 \(minutes) 分鐘且無法折返時，建議接駁。首班巴士預計 \(activation.minutes) 分鐘後發車。"),
            edge: edge.id, sightKmh: sight, activationMin: activation.minutes)
    }

    struct Section {
        let region: DegradedSignalRegion
        let lineClass: DegradedSignalLineClass
        let lengthM: Int
        let lineSpeedKmh: Int
        let usableTracks: Int

        /// Compare at short sight distance, with C03's three-train convoys,
        /// following interval and handover. The capacity is for ONE track.
        func estimate(failed: Int = 0, confirmed: Bool = false, closed: Bool = false,
                      in language: DisplayLanguage) throws -> Estimate {
            let result = try Engine.escalate(DegradedSignalFault(
                region: region, lineClass: lineClass, lineSpeedKmh: lineSpeedKmh,
                failedTrackCircuits: failed, expectedFaultMin: 0, usableTracks: closed ? 0 : usableTracks,
                frozenSwitchAlarm: false, dispatcherConfirmed: confirmed, sightDistanceM: 0, sectionLengthM: lengthM))
            let title: String = switch result.mode {
            case .normal: language.text("Normal operation", "正常行車")
            case .restrictiveSight: language.text("Automatic block failure · run on sight", "自動閉塞失效 · 目視行車")
            case .substituteBlock:
                language.text("Confirmed single-track token · visibility under \(Rules.substituteBlockClearSightM) m",
                              "指導通信單線路籤 · 已人工確認，視距不足 \(Rules.substituteBlockClearSightM) 公尺")
            case .fullClosureBusBridge: language.text("Full closure for repairs", "全線封閉搶修")
            }
            let metrics: String
            let pairs: Int
            if let margin = result.marginSec, let seconds = result.traverseSec {
                let cycle = try Engine.singleTrackCycle(SingleTrackWorkingSection(
                    sectionLengthM: lengthM, speedKmh: result.capKmh, marginSec: margin,
                    upBatch: Rules.maxConvoyCount, downBatch: Rules.maxConvoyCount, convoyFollowSec: 180, handoverSec: 240))
                pairs = cycle.pairsPerHour
                metrics = language.text(
                    "\(result.capKmh) km/h · \(seconds) s · single track up to \(pairs) pairs/h",
                    "\(result.capKmh) km/h · 通過 \(seconds) 秒 · 單線每小時最多 \(pairs) 對")
            } else {
                pairs = 0
                metrics = language.text("No through trains · 0 pairs/h", "禁止通行 · 每小時 0 對")
            }
            return Estimate(title: title, metrics: metrics, mode: result.mode, speedKmh: result.capKmh,
                            traverseSec: result.traverseSec, pairsPerHour: pairs)
        }
    }
}
