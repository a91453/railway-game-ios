import GameCore

// The network tool (Stage C1): building the track network at any angle from
// taps on the map, its platforms, and removing it. Every change is one or
// more GameWorld commands applied to a copy of the world that replaces the
// session's world only when all of them succeed, so a refused step leaves the
// world exactly as it was. The session never decides whether track can be
// built: GameCore does, and the preview shows its answer by running the same
// commands on a copy that is thrown away.

extension GameSession {
    // MARK: - Mode and taps

    /// Switches what a tap does with the network tool and forgets what the
    /// previous mode picked. Never changes the world.
    public func setNetworkMode(_ mode: NetworkToolMode) {
        if mode == .cableway { lastFeederMode = .cableways }
        guard mode != networkMode else { return }
        networkMode = mode
        clearNetworkDraft()
    }

    /// Forgets the ends picked for the next stretch of track and the place
    /// picked on an edge. Never changes the world.
    public func clearNetworkDraft() {
        networkStart = nil
        networkEnd = nil
        networkEdgePoint = nil
        networkDepotEnd = nil
        cablewayDraft = []
        cablewayDraftLegs = nil
        cablewayDraftMeets = nil
        cablewayDraftKind = nil
        message = nil
    }

    /// A tap on the map at `point` with the network tool, reaching
    /// `reach` world units to an existing node or edge (see
    /// ``NetworkBuilding/touchRadius``). Never changes the world.
    ///
    /// Building, the first tap picks where the track starts and later taps
    /// where it ends: the nearest node within reach; else the nearest place
    /// on the track within reach, for a turnout there (a place closer than
    /// ``NetworkBuilding/minimumSpacing`` to an end of its edge is that end's
    /// node); else a new point there, at ``networkHeight``. With
    /// ``networkSnapsToTrack`` off every tap is a new point. Tapping the start again forgets both. Placing a platform or
    /// removing, a tap picks the nearest place on an edge within reach.
    /// Taps outside the world's bounds are ignored.
    public func tapNetwork(at point: PlanPoint, reach: Int64) {
        guard world.bounds.contains(point) else { return }
        message = nil
        switch networkMode {
        case .build:
            // With snapping off a tap is always a new point at the height
            // being built, beside or over the track; on, track within reach
            // is joined whatever its height (a ramp starts there).
            let anchor = networkAnchor(at: point, reach: reach)
            if networkStart == nil {
                networkStart = anchor
            } else if anchor == networkStart {
                networkStart = nil
                networkEnd = nil
            } else {
                networkEnd = anchor
            }
        case .platform:
            pickPlatformPlace(world.trackEdgePoint(near: point, within: reach))
        case .remove, .passingLoop:
            networkEdgePoint = world.trackEdgePoint(near: point, within: reach)
        case .depot:
            // The nearest end of a track within reach: a node only one
            // edge ends at.
            networkDepotEnd = world.network.nodes
                .filter { $0.ends.count == 1 && Self.squaredDistance($0.position.plan, point) <= reach * reach }
                .min { (Self.squaredDistance($0.position.plan, point), $0.id.number) < (Self.squaredDistance($1.position.plan, point), $1.id.number) }?.id
            if networkDepotEnd == nil {
                message = StatusMessage(kind: .failure, text: DepotYardProblem.notAnEnd.text(in: language))
            }
        case .cableway:
            tapCableway(at: point)
        }
    }

    /// Picks `place` on the track for the next platform: the station within
    /// ``platformStationReach`` it joins, or else a name for a new one,
    /// `name` where given (a real station's pin, decision 295), otherwise
    /// a suggestion that leaves a name the player typed as it is; then the
    /// platform's length.
    func pickPlatformPlace(_ place: NetworkEdgePoint?, named name: String? = nil) {
        networkEdgePoint = place
        // The land a station there would reach, so the site's count
        // (decision 108) has it; not an edit, as for the building tool.
        if let site = place.flatMap({ planPoint(of: .track($0)) }) {
            readLand(within: WholeTaiwan.landReach, of: site)
        }
        platformStationID = place.flatMap { nearestStation(to: $0) }
        if platformStationID == nil, let stretch = networkPlatformStretch, let geometry = world.trackGeometry(of: stretch.edge) {
            if let name {
                stationName = name
                automaticStationName = name
                stationNameChoices = Self.stationNameChoices(
                    for: world, at: geometry.location(at: (stretch.start + stretch.end) / 2).position.plan, in: language,
                    railways: railways, placeNames: placeNames, realBuses: realBuses
                )
            } else {
                suggestStationName(at: geometry.location(at: (stretch.start + stretch.end) / 2).position.plan)
            }
        }
        suggestPlatformCars()
    }

    /// Where a tap or a drag at `point` picks an end of the next stretch
    /// of track (see ``tapNetwork(at:reach:)``).
    /// Tracing the real railway (decision 213), a new point near a real
    /// line is on it.
    func networkAnchor(at point: PlanPoint, reach: Int64) -> NetworkAnchor {
        let free = NetworkAnchor.point(tracedPoint(near: point, reach: reach) ?? point)
        return networkSnapsToTrack
            ? world.trackNode(near: point, within: reach).map { NetworkAnchor.node($0.id) }
                ?? world.trackEdgePoint(near: point, within: reach).map(trackAnchor)
                ?? free
            : free
    }

    // MARK: - Building

    /// A turnout at `point`, or the node at the end of its edge when it is
    /// closer than ``NetworkBuilding/minimumSpacing`` to it.
    private func trackAnchor(_ point: NetworkEdgePoint) -> NetworkAnchor {
        guard let edge = world.network.edge(point.edge) else { return .track(point) }
        if point.distance < NetworkBuilding.minimumSpacing { return .node(edge.from) }
        if edge.length - point.distance < NetworkBuilding.minimumSpacing { return .node(edge.to) }
        return .track(point)
    }

    /// The stretch of track the picked ends would make, and whether
    /// GameCore would build it and for how much; `nil` until both ends are
    /// picked (or in another mode).
    /// In the app, `nil` until the main actor's next turn has worked it
    /// out (decision 590, ``networkDraftPreview(now:)``).
    public var networkPreview: NetworkPreview? {
        networkDraftPreview?.preview
    }

    /// ``networkPreview``; `now` works it out at once, even in the app
    /// (for an action, which runs from a shallow stack).
    func networkPreview(now: Bool) -> NetworkPreview? {
        networkDraftPreview(now: now)?.preview
    }

    /// ``networkPreview``, with the middle of an X crossover (empty for one
    /// stretch). Building it on a copy of the world takes milliseconds, and
    /// the map, its build button and the panels read it many times a frame
    /// while a finger draws; so it is worked out once for each draft (the
    /// ends and the tool's options) and command, and kept until one changes.
    /// Not for each tick: a player who presses play with a draft open had
    /// it worked out again at every one (PLAYER_FEEDBACK 80.1 #1); ✓ plans
    /// the build again on the world it builds in.
    ///
    /// Decision 590: building it on copies of the world takes some 200 KB
    /// of stack, so in the app a view's body that asks for it before it
    /// is worked out gets `nil`, and it is worked out on the main actor's
    /// next turn (``waits(for:workOut:)``).
    var networkDraftPreview: (preview: NetworkPreview, crossing: [WorldCoordinate])? {
        networkDraftPreview(now: false)
    }

    /// ``networkDraftPreview``; `now` works it out at once, even in the app.
    func networkDraftPreview(now: Bool) -> (preview: NetworkPreview, crossing: [WorldCoordinate])? {
        guard networkMode == .build, let start = networkStart, let end = networkEnd else { return nil }
        // Read so that what shows the preview is redrawn when the world
        // changes; the revision below says whether it did.
        _ = world
        let key = NetworkPreviewMemo.Key(
            start: start, end: end, structure: networkStructure, system: networkSystem, gauge: networkGauge, height: networkHeight,
            startRaise: networkStartRaise, endRaise: networkEndRaise, followsTrack: networkFollowsTrack,
            buildsScissors: networkBuildsScissors, easesGrade: networkEasesGrade,
            buildsDouble: networkBuildsDouble, doubleChosen: networkDoubleChosen, doubleSide: networkDoubleSide, traces: tracesRealRailway, commandRevision: commandRevision
        )
        if let memo = networkPreviewMemo, memo.key == key, memo.affordable == affords(memo.preview?.preview.cost) { return memo.preview }
        if !now, waits(for: .networkDraft, workOut: { _ = $0.networkDraftPreview(now: true) }) { return nil }
        return workOutNetworkDraftPreview(from: start, to: end, key: key)
    }

    /// ``networkDraftPreview`` worked out and kept. Never inlined
    /// (decision 590): only working it out takes its stack.
    @inline(never)
    private func workOutNetworkDraftPreview(
        from start: NetworkAnchor, to end: NetworkAnchor, key: NetworkPreviewMemo.Key
    ) -> (preview: NetworkPreview, crossing: [WorldCoordinate])? {
        var found: (preview: NetworkPreview, crossing: [WorldCoordinate])? = if let scissors = scissorsPreview() {
            scissors
        } else if let traced = tracePreview(from: start, to: end) {
            // Decision 213: along the real line, when both ends are on one;
            // decision 247: its second track drawn as a double track's.
            traced
        } else {
            // The double track's parallel is drawn as the crossover's
            // middle is: a second line.
            preview(from: start, to: end)
        }
        // Decision 826: worked out once with the preview, not each frame.
        if let preview = found?.preview { found?.preview.marks = TrackPreviewMarks(preview, curveSpeedLimits: world.curveSpeedLimits) }
        networkPreviewMemo = NetworkPreviewMemo(key: key, preview: found, affordable: affords(found?.preview.cost))
        buildPreviewsWorkedOut += 1
        return found
    }

    /// Builds the stretch of track between the picked ends through
    /// `GameWorld.buildTrackNode(at:)` for each new end and
    /// `GameWorld.buildTrackEdge(from:to:curve:profile:structure:mountain:)`, all or
    /// nothing. The end then becomes the start of the next stretch, so taps
    /// lay a line piece by piece, each continuing the last.
    public func buildNetworkTrack() {
        // Decision 1024: track built can join two stations just built.
        let edges = world.network.edges.count
        defer { if world.network.edges.count != edges { refreshLineFromBuiltTrack() } }
        if scissorsPlan() != nil {
            buildNetworkScissors()
            return
        }
        // Decision 213: along the real line, when both ends are on one.
        if let start = networkStart, let end = networkEnd, buildTracedTrack(from: start, to: end) {
            return
        }
        guard let start = networkStart, let end = networkEnd else {
            message = StatusMessage(kind: .failure, text: language.text(
                "Tap where the track starts, then where it ends.",
                "請先點軌道的起點，再點終點。"
            ))
            return
        }
        // Decision 124: the ground at both ends first, so a new point stands
        // on it.
        var prepared = world
        try? prepared.readGround(under: [start, end].compactMap(planPoint(of:)), from: heights)
        var plan: EdgePlan
        switch edgePlan(from: start, to: end, in: prepared) {
        case .success(let found): plan = found
        case .failure(let problem):
            message = StatusMessage(kind: .failure, text: stretchProblemText(problem, from: start, to: end))
            return
        }
        var command = PlayerCommand.buildTrack(plan.stretch(structure: networkStructure, system: networkSystem, gauge: networkGauge))
        var crossovers = DoubleTrack.CrossoverOutcome.none
        if networkBuildsDouble {
            let pair = doublePlans(plan, in: prepared)
            plan = pair.main
            command = .buildTrack(plan.stretch(structure: networkStructure, system: networkSystem, gauge: networkGauge))
            guard let parallel = pair.parallel else {
                message = StatusMessage(kind: .failure, text: Self.noParallelText(in: language))
                return
            }
            // The crossovers where it joins the track there, planned on a
            // copy with both built; one cash never stops (decision 245), so
            // they are the preview's, and a refusal prices them all.
            var draft = prepared.pricingCopy()
            var stretches: [PlayerCommand.TrackStretch] = []
            // REVIEW-L35 P2-1: the second track at the gauge the first is
            // laid at, written into the command.
            var besideGauge = networkGauge
            if let main = try? plan.build(in: &draft, structure: networkStructure, system: networkSystem, gauge: networkGauge, heights: heights) {
                besideGauge = networkGauge ?? draft.gaugeBeside(main.edge)
                if let beside = try? parallel.build(in: &draft, structure: networkStructure, system: networkSystem, gauge: besideGauge, heights: heights) {
                    (stretches, crossovers) = doubleTrackCrossovers(
                        main: plan, parallel: parallel, mainEdge: main.edge, parallelEdge: beside.edge, before: prepared, in: &draft
                    )
                }
            }
            command = .buildDoubleTrack(
                plan.stretch(structure: networkStructure, system: networkSystem, gauge: networkGauge), parallel: parallel.stretch(structure: networkStructure, system: networkSystem, gauge: besideGauge), crossovers: stretches
            )
        }
        // Decision 887: across the company's track at one level, laid as a
        // chain crossing it at a diamond where it may be.
        var diamonds = 0
        if !networkBuildsDouble {
            var draft = prepared.pricingCopy()
            if let chain = NetworkDiamond.chain(for: plan.stretch(structure: networkStructure, system: networkSystem, gauge: networkGauge), in: &draft, heights: heights) {
                command = .buildTrackChain(chain.pieces)
                diamonds = chain.nodes.count
            }
        }
        let built = perform(command) { outcome, before, world in
            guard let result = outcome.track else { return "" }
            let cleared = before.placedBuildings(clearedIn: world).count
            let cost = Money(before.economy.balance.amount - world.economy.balance.amount)
            let length = NetworkBuilding.lengthText(plan.length, in: language)
            let structure = world.network.edge(result.edge)?.structureText(in: language) ?? networkStructure.name(in: language)
            // Decision 95: the company's buildings in the way come down.
            let demolished = cleared == 0 ? ("", "") : (
                cleared == 1 ? ", pulling down 1 of your buildings" : ", pulling down \(cleared) of your buildings",
                "，拆除自己的建物 \(cleared) 棟"
            )
            return language.text(
                "Built \(result.edge.displayText(in: language)): \(length), \(structure.lowercased()), for \(cost.moneyText)\(demolished.0).",
                "已建造\(result.edge.displayText(in: language))：\(length)，\(structure)，花費 \(cost.moneyText)\(demolished.1)。"
            ) + Self.crossoverText(crossovers, in: language) + (diamonds == 0 ? "" : " " + Self.diamondText(diamonds, in: language))
        }
        if let built = built?.track {
            networkStart = .node(built.to)
            networkEnd = nil
            playSound?(.track)
        }
    }

    /// `raises` and `structure` in place of the player's (decision 629's
    /// fixes try them).
    func preview(
        from start: NetworkAnchor, to end: NetworkAnchor, raises: NetworkRaises? = nil, structure: TrackStructure? = nil
    ) -> (NetworkPreview, [WorldCoordinate])? {
        let networkStructure = structure ?? self.networkStructure
        // Decision 124: on a copy, the ground at both ends first, so a new
        // point stands on it; the rest of the way as it is built.
        var draft = world
        try? draft.readGround(under: [start, end].compactMap(planPoint(of:)), from: heights)
        var plan: EdgePlan
        switch edgePlan(from: start, to: end, in: draft, raises: raises) {
        case .success(let found): plan = found
        case .failure(let problem):
            // No curve: the straight line between the ends, drawn as one
            // that cannot be built, and the reason. Without the ends (a node
            // was removed) there is nothing to show.
            guard let (from, to) = endPositions(from: start, to: end, in: draft, raises: raises) else {
                return nil
            }
            let dx = Double(to.x - from.x), dy = Double(to.y - from.y)
            return (NetworkPreview(
                curve: .straight, profile: .uniform, points: [from, to], length: Int64((dx * dx + dy * dy).squareRoot().rounded()),
                startHeight: from.z, endHeight: to.z, joinsStart: false, joinsEnd: false, cost: nil,
                problem: stretchProblemText(problem, from: start, to: end), problemBrief: problem.brief(in: language)
            ), [])
        }
        var parallel: EdgePlan?
        if networkBuildsDouble { (plan, parallel) = doublePlans(plan, in: draft) }
        let cost: Money?
        let problem: String?
        let brief: String?
        var refusal: GameError?
        var longSection: TrackLongSection?
        var crossovers: [[WorldCoordinate]] = []
        var crossoverOutcome = DoubleTrack.CrossoverOutcome.none
        // Decision 245: built where cash never stops it, so the cost is
        // all of it, and the cash in hand is weighed against that.
        draft = draft.trackPreviewCopy()
        let unbuilt = draft
        do throws(GameError) {
            let built = try plan.build(in: &draft, structure: networkStructure, system: networkSystem, gauge: networkGauge, heights: heights)
            longSection = draft.longSection(of: built.edge)
            if networkBuildsDouble {
                guard let parallel else { throw .invalidTrackGeometry }
                // REVIEW-L35 P2-1: at the first track's gauge.
                let besideGauge = networkGauge ?? draft.gaugeBeside(built.edge)
                let beside = try parallel.build(in: &draft, structure: networkStructure, system: networkSystem, gauge: besideGauge, heights: heights)
                // The crossovers where it joins the track there.
                let found = doubleTrackCrossovers(
                    main: plan, parallel: parallel, mainEdge: built.edge, parallelEdge: beside.edge, before: unbuilt, in: &draft
                )
                crossovers = found.stretches.map { $0.geometryPoints }
                crossoverOutcome = found.outcome
                if case .refused(let error) = found.outcome { throw error }
            }
            let total = Money(GameWorld.pricingBalance.amount - draft.economy.balance.amount)
            cost = total
            problem = shortfallText(total, doing: .buildTrack(plan.stretch(structure: networkStructure, system: networkSystem, gauge: networkGauge)))
            brief = problem == nil ? nil : GameError.shortOfCashBrief(in: language)
        } catch {
            // Decision 955: a guideway and other track never cross on the
            // level (a diamond would join them at a node).
            if case .trackConflict(let crossed) = error,
               let crossing = levelCrossingProblem(across: crossed, system: networkSystem, in: unbuilt) {
                return (NetworkPreview(
                    curve: plan.curve, profile: plan.profile, points: plan.geometry?.points ?? [plan.from, plan.to],
                    length: plan.length, startHeight: plan.from.z, endHeight: plan.to.z,
                    joinsStart: plan.joinsStart, joinsEnd: plan.joinsEnd, cost: nil, problem: crossing.text, problemBrief: crossing.brief,
                    refusal: error
                ), [])
            }
            // Decision 887: across the company's track at one level, a
            // diamond where it may be one.
            if case .trackConflict = error, !networkBuildsDouble,
               let diamond = diamondPreview(plan, structure: networkStructure, on: unbuilt) {
                return (diamond, [])
            }
            cost = nil
            refusal = error
            problem = networkBuildsDouble && parallel == nil
                ? Self.noParallelText(in: language)
                // Decision 513: which check, where GameCore's error covers several.
                : error.playerMessage(building: plan.stretch(structure: networkStructure, system: networkSystem, gauge: networkGauge), in: unbuilt, heights: heights, language: language)
            brief = networkBuildsDouble && parallel == nil
                ? Self.noParallelBrief(in: language)
                : error.trackBrief(building: plan.stretch(structure: networkStructure, system: networkSystem, gauge: networkGauge), in: unbuilt, heights: heights, language: language)
        }
        let cleared = problem == nil ? world.placedBuildings(clearedIn: draft) : []
        let besides = parallel.map { $0.geometry?.points ?? [$0.from, $0.to] } ?? []
        return (NetworkPreview(
            curve: plan.curve, profile: plan.profile, points: plan.geometry?.points ?? [plan.from, plan.to],
            length: plan.length, startHeight: plan.from.z, endHeight: plan.to.z,
            joinsStart: plan.joinsStart, joinsEnd: plan.joinsEnd, cost: cost, problem: problem, problemBrief: brief,
            cleared: cleared,
            // Decision 124, H3: what it costs, part by part.
            costParts: longSection.map { NetworkCostParts(track: $0.cost, demolition: world.clearingCost(of: cleared)) },
            longSection: longSection,
            crossovers: crossovers,
            crossoverNote: problem == nil && crossoverOutcome != .none
                ? String(Self.crossoverText(crossoverOutcome, in: language).drop { $0 == " " }) : nil,
            refusal: refusal
        ), besides)
    }

    /// Decision 887: `plan`, refused for crossing the company's track at
    /// one level, as a chain crossing it at diamonds
    /// (``NetworkDiamond/chain(for:in:heights:)``) on a copy of `unbuilt`;
    /// `nil` where it may not cross so.
    func diamondPreview(_ plan: EdgePlan, structure: TrackStructure, on unbuilt: GameWorld) -> NetworkPreview? {
        var draft = unbuilt
        guard let chain = NetworkDiamond.chain(for: plan.stretch(structure: structure, system: networkSystem, gauge: networkGauge), in: &draft, heights: heights) else { return nil }
        let total = Money(GameWorld.pricingBalance.amount - draft.economy.balance.amount)
        let problem = shortfallText(total, doing: .buildTrackChain(chain.pieces))
        return NetworkPreview(
            curve: plan.curve, profile: plan.profile, points: plan.geometry?.points ?? [plan.from, plan.to],
            length: plan.length, startHeight: plan.from.z, endHeight: plan.to.z,
            joinsStart: plan.joinsStart, joinsEnd: plan.joinsEnd, cost: total, problem: problem,
            problemBrief: problem == nil ? nil : GameError.shortOfCashBrief(in: language),
            cleared: problem == nil ? world.placedBuildings(clearedIn: draft) : [],
            crossoverNote: Self.diamondText(chain.nodes.count, in: language)
        )
    }

    /// Decision 887: what a stretch crossing `count` tracks on the flat
    /// does, as the build card and the message say it.
    static func diamondText(_ count: Int, in language: DisplayLanguage) -> String {
        count == 1
            ? language.text("Crosses a track on the flat: trains go straight across.", "與 1 條軌道平面交叉：列車只能直行通過。")
            : language.text("Crosses \(count) tracks on the flat: trains go straight across.", "與 \(count) 條軌道平面交叉：列車只能直行通過。")
    }

    /// ``NetworkProblem/text(in:)``, and for a stretch that makes no edge
    /// beside a real railway, the way to a map with none to work round
    /// (PLAYER_FEEDBACK 97.1).
    func stretchProblemText(_ problem: NetworkProblem, from start: NetworkAnchor, to end: NetworkAnchor) -> String {
        let text = problem.text(in: language)
        guard case .geometry = problem, canTraceRealRailway,
              [start, end].contains(where: { planPoint(of: $0).flatMap { tracedPoint(near: $0, reach: 0) } != nil })
        else { return text }
        return text + language.text(
            " To lay a whole line yourself, start a new game on a Blank Map.",
            "想自己鋪整條線，可以開新局選「空白地圖」。"
        )
    }

    /// Why a double track's parallel cannot be laid beside the stretch.
    static func noParallelText(in language: DisplayLanguage) -> String {
        language.text(
            "There is no room for the second track 5 m beside this stretch. Try the other side, or turn double track off.",
            "這段旁邊 5 公尺放不下第二條軌道。請換另一側，或關掉複線。"
        )
    }

    /// The edge the picked ends make: where they are, the curve that
    /// continues the track at each end that has some (when
    /// ``networkFollowsTrack`` is on), and the vertical profile.
    func edgePlan(
        from start: NetworkAnchor, to end: NetworkAnchor, in world: GameWorld, raises: NetworkRaises? = nil
    ) -> Result<EdgePlan, NetworkProblem> {
        guard let (from, to) = endPositions(from: start, to: end, in: world, raises: raises) else {
            return .failure(.missingNode)
        }
        // A turnout splits the track, and GameCore splits it only on a
        // steady grade no steeper than a turnout may stand on (decision
        // 233): say which, rather than its general refusal (decision 190).
        for anchor in [start, end] {
            if case .track(let point) = anchor, let edge = world.network.edge(point.edge), let geometry = world.trackGeometry(of: point.edge) {
                guard geometry.steepestGrade.isNoSteeper(than: TrackProfile.maximumTurnoutGrade) else { return .failure(.steepTurnout) }
                guard point.distance >= edge.profile.startTransition, point.distance <= geometry.length - edge.profile.endTransition else {
                    return .failure(.turnoutOnVerticalCurve)
                }
            }
        }
        let isNewPoint: (NetworkAnchor) -> Bool = { if case .node = $0 { false } else { true } }
        if isNewPoint(start) || isNewPoint(end) {
            let dx = to.x - from.x, dy = to.y - from.y
            guard dx * dx + dy * dy >= NetworkBuilding.minimumSpacing * NetworkBuilding.minimumSpacing else { return .failure(.tooClose) }
        }
        var startTangent: PlanVector?
        var endTangent: PlanVector?
        if networkFollowsTrack {
            if case .node(let id) = start, !world.joiningDirections(at: id).isEmpty {
                guard let direction = world.joiningDirection(at: id, toward: to.plan) else { return .failure(.tooSharp) }
                startTangent = direction
            }
            if case .track(let point) = start {
                guard let direction = world.joiningDirection(at: point, toward: to.plan) else { return .failure(.tooSharp) }
                startTangent = direction
            }
            if case .node(let id) = end, !world.joiningDirections(at: id).isEmpty {
                guard let direction = world.joiningDirection(at: id, toward: from.plan) else { return .failure(.tooSharp) }
                endTangent = direction
            }
            if case .track(let point) = end {
                guard let direction = world.joiningDirection(at: point, toward: from.plan) else { return .failure(.tooSharp) }
                endTangent = direction
            }
        }
        guard let curve = NetworkBuilding.curve(from: from.plan, leaving: startTangent, to: to.plan, leaving: endTangent) else {
            return .failure(.tooSharp)
        }
        var profile = TrackProfile.uniform
        var geometry = TrackGeometry(from: from, to: to, curve: curve)
        if geometry == nil {
            return .failure(.geometry(NetworkBuilding.geometryProblem(from: from, to: to, curve: curve, bounds: world.bounds)))
        }
        if networkEasesGrade, from.z != to.z, let length = geometry?.length {
            // A quarter of the length at each end eases into and out of
            // the grade; the middle half is steady. Decision 164: easing
            // steepens the middle by a third, so a stretch that would then
            // be too steep keeps its steady grade.
            let eased = TrackProfile(startTransition: length / 4, endTransition: length / 4)
            if let easedGeometry = TrackGeometry(from: from, to: to, curve: curve, profile: eased),
               easedGeometry.steepestGrade.isNoSteeper(than: TrackProfile.maximumGrade) {
                profile = eased
                geometry = easedGeometry
            }
        }
        return .success(EdgePlan(
            start: start, end: end, from: from, to: to, curve: curve, profile: profile, geometry: geometry,
            joinsStart: startTangent != nil, joinsEnd: endTangent != nil
        ))
    }

    /// Where the stretch from `start` to `end` would begin and end
    /// (decision 164). On a map with ground a new point stands at the
    /// ground there plus ``networkHeight`` (decision 124), so two taps are
    /// almost never at the same height and every stretch would climb or
    /// fall a little, too much for a platform, which must be level. So a
    /// new point within ``TrackSectionRules/level`` (2 m, the track's
    /// surface band, which pays no earthwork) of the other end's height
    /// takes that height: track on flat ground is laid level, and only
    /// ground that rises or falls more makes a grade. Two new points level
    /// with the first; a blank map, which has no ground, is unchanged.
    ///
    /// Decision 629: then a new point is raised (or lowered) by what the
    /// player set for that end (``networkStartRaise``,
    /// ``networkEndRaise``), or by `raises` in their place.
    func endPositions(
        from start: NetworkAnchor, to end: NetworkAnchor, in world: GameWorld, raises: NetworkRaises? = nil
    ) -> (WorldCoordinate, WorldCoordinate)? {
        guard var from = world.position(of: start, height: networkHeight), var to = world.position(of: end, height: networkHeight) else {
            return nil
        }
        if world.ground.isMapped {
            if case .point = end {
                to = NetworkBuilding.levelled(to, with: from)
            } else if case .point = start {
                from = NetworkBuilding.levelled(from, with: to)
            }
        }
        let raises = raises ?? NetworkRaises(start: networkStartRaise, end: networkEndRaise)
        if case .point = start, raises.start != 0 { from = WorldCoordinate(x: from.x, y: from.y, z: from.z + raises.start) }
        if case .point = end, raises.end != 0 { to = WorldCoordinate(x: to.x, y: to.y, z: to.z + raises.end) }
        return (from, to)
    }

    // MARK: - Platforms

    /// The stretch of its edge the next platform would take: centred on
    /// the picked place, ``platformCars`` cars long (one car is
    /// ``GameWorld/platformCarLength``), moved along to stay on the edge, or
    /// the whole edge if it is shorter.
    public var networkPlatformStretch: (edge: TrackEdgeID, start: Int64, end: Int64)? {
        guard networkMode == .platform, let point = networkEdgePoint, let edge = world.network.edge(point.edge) else { return nil }
        let length = min(Int64(max(1, platformCars)) * world.platformCarLength, edge.length)
        let start = min(max(0, point.distance - length / 2), edge.length - length)
        return (point.edge, start, start + length)
    }

    /// How steeply the stretch ``networkPlatformStretch`` climbs or falls,
    /// in whole per mille, at least 1; `nil` where it is level, as a
    /// platform must be (decision 164), or nothing is picked.
    public var networkPlatformGrade: Int64? {
        networkPlatformStretch.flatMap(platformGrade(of:))
    }

    /// The crossovers ``addNetworkPlatform()`` would lay past the ends of
    /// the platform picked (decision 571), planned on `probe`, the world
    /// with its platforms built; kept for the pick and command, as the
    /// preview asks every frame.
    ///
    /// Decision 572: from the platform beside instead (`beside`, when it
    /// was not levelled) where its track meets another station's own
    /// crossover nearer that station's platform than the tapped track
    /// does (``nearTurnoutDistance(from:station:in:)``), so that the near
    /// turnouts at both ends of a line lie on the same track: tapping one
    /// track at one end and the other at the other left three trains of a
    /// line deadlocked all day under simple rules.
    func networkStationCrossovers(
        of stretch: (edge: TrackEdgeID, start: Int64, end: Int64), beside: PlayerCommand.BesidePlatform? = nil, on probe: GameWorld
    ) -> [PlayerCommand.TrackStretch] {
        let key = PlatformBesideMemo.Key(edge: stretch.edge, start: stretch.start, end: stretch.end, commandRevision: commandRevision)
        if let memo = stationCrossoverMemo, memo.key == key { return memo.crossovers }
        var crossovers = stationCrossovers(of: stretch, in: probe, ends: stationTemplateCrossovers)
        if let beside, beside.levelling == nil,
           let tapped = probe.network.platforms(on: stretch.edge).first(where: { $0.start < stretch.end && stretch.start < $0.end }),
           let other = probe.network.platforms(on: beside.edge).first(where: { $0.station == tapped.station && $0.start < beside.end && beside.start < $0.end }),
           let near = nearTurnoutDistance(from: other, station: tapped.station, in: probe),
           near < nearTurnoutDistance(from: tapped, station: tapped.station, in: probe) ?? .max {
            let flipped = stationCrossovers(of: (other.edge, other.start, other.end), in: probe, lookingIn: probe, ends: stationTemplateCrossovers)
            if flipped.count >= crossovers.count { crossovers = flipped }
        }
        stationCrossoverMemo = (key, crossovers)
        return crossovers
    }

    /// The crossovers the platform picked would get (decision 571), for
    /// the preview: none with an island layout, which lays its own track.
    /// Planned once for the pick and command.
    /// In the app, none until the main actor's next turn has planned them
    /// (decision 590: planning them tries the platform on a copy of the
    /// world).
    var networkPlatformCrossovers: [PlayerCommand.TrackStretch] {
        networkPlatformCrossovers(now: false)
    }

    /// ``networkPlatformCrossovers``; `now` plans them at once, even in the app.
    func networkPlatformCrossovers(now: Bool) -> [PlayerCommand.TrackStretch] {
        guard !networkStationLayout.isLaidByLayout, let stretch = networkPlatformStretch, networkPlatformBeside != nil else { return [] }
        let key = PlatformBesideMemo.Key(edge: stretch.edge, start: stretch.start, end: stretch.end, commandRevision: commandRevision)
        if let memo = stationCrossoverMemo, memo.key == key { return memo.crossovers }
        if !now, waits(for: .platformCrossovers, workOut: { _ = $0.networkPlatformCrossovers(now: true) }) { return [] }
        return workOutNetworkPlatformCrossovers(key: key)
    }

    /// ``networkPlatformCrossovers`` planned and kept. Never inlined
    /// (decision 590).
    @inline(never)
    private func workOutNetworkPlatformCrossovers(key: PlatformBesideMemo.Key) -> [PlayerCommand.TrackStretch] {
        let crossovers = (try? networkPlatformDraft().get().addition.crossovers) ?? []
        stationCrossoverMemo = (key, crossovers)
        return crossovers
    }

    /// How many crossovers the platform picked would get (decision 571).
    public var networkPlatformCrossoverCount: Int { networkPlatformCrossovers.count }

    /// The stretch of the track beside ``networkPlatformStretch`` that gets
    /// a platform with it (decision 285, ``besidePlatformStretch(of:)``).
    /// The map's body asks it several times a frame (the layout menu, the
    /// layout ✓ builds), and each looked along every edge (L3-11), so it is
    /// kept for the stretch and command it was looked for at.
    public var networkPlatformBeside: (edge: TrackEdgeID, start: Int64, end: Int64)? {
        guard let stretch = networkPlatformStretch else { return nil }
        _ = world
        let key = PlatformBesideMemo.Key(edge: stretch.edge, start: stretch.start, end: stretch.end, commandRevision: commandRevision)
        if let memo = platformBesideMemo, memo.key == key { return memo.beside }
        let beside = besidePlatformStretch(of: stretch)
        platformBesideMemo = PlatformBesideMemo(key: key, beside: beside)
        trackSearchesWorkedOut += 1
        return beside
    }


    /// Decision 510 (the author's iPhone held sideways: the long refusal
    /// stood in the middle of the map under the ✓ pill and over the
    /// layer's key, and said again what the tool's panel says): the
    /// banner's word when ✓ is tapped on a stretch that cannot be
    /// levelled, short and without "cannot be levelled", which the ✓ pill
    /// and the panel already say; why and what to do are in the panel
    /// (``networkDraftText()``).
    ///
    /// Decision 752: with the reason after it, `reason`, the same words
    /// the panel and the ✓ pill give: the banner alone left the author
    /// not knowing why Qiyan could not be built.
    func platformGradeRefusalText(_ reason: String) -> String {
        language.text("No platform built: ", "月台沒有蓋：") + reason
    }

    /// The ridership a managed company gives a new station at `point`: on
    /// a real-world map the population grid covers, from the people living
    /// around it (``StationDemand/realWorld(residents:kind:)``), of the
    /// kind the places around it make it (homes without the places grid);
    /// anywhere else the city's (``StationDemand/cityDefault``).
    public func newStationDemand(at point: PlanPoint) -> StationDemand {
        Self.newStationDemand(at: point, in: world, population: population, places: places)
    }

    /// ``newStationDemand(at:)`` in `world`, with the grids given.
    nonisolated static func newStationDemand(at point: PlanPoint, in world: GameWorld, population: PopulationGrid?, places: PlaceGrid?) -> StationDemand {
        guard let population, let frame = RealWorldFrame(world: world) else { return .cityDefault }
        let place = frame.coordinate(worldX: Double(point.x), worldY: Double(point.y))
        let radius = StationDemand.catchmentRadius
        guard let residents = population.people(within: radius, ofLatitude: place.latitude, longitude: place.longitude) else {
            return .cityDefault
        }
        guard let places else { return .realWorld(residents: residents) }
        let kind = StationDemandKind.realWorld(
            residents: residents,
            places: places.places(within: radius, ofLatitude: place.latitude, longitude: place.longitude),
            totals: Dictionary(uniqueKeysWithValues: PlaceGrid.Kind.allCases.map { ($0, places.total(of: $0)) }),
            population: population.total
        )
        return .realWorld(residents: residents, kind: kind)
    }

    /// Adds a platform along ``networkPlatformStretch`` through
    /// `GameWorld.addTrackPlatform(_:on:from:to:)` for the station
    /// ``platformStationID``, or for a new station built first through
    /// `GameWorld.buildStation(named:at:)` at the middle of the platform
    /// (Stage F1); a managed company gives the new station its ridership
    /// (``newStationDemand(at:)``), unless the land does (Phase 6b). All or
    /// nothing. A new station then serves the next platform, so a second
    /// track beside it joins the same station. Once built, the place picked
    /// is forgotten (as removing forgets the edge), so the map's ✓ pill
    /// (decision 107) goes and a second ✓ cannot ask for the same stretch
    /// again; the next platform starts with a tap on the track.
    /// Decision 128: who a new station reaches, said when it opens, where
    /// the land sets ridership: " Within 800 m: …" (decision 108's count),
    /// or that no one lives or works there yet. Empty elsewhere.
    func openingReach(of station: Station, in world: GameWorld) -> String {
        guard !world.land.isEmpty else { return "" }
        let totals = world.land.totals(within: Land.catchmentRadius, of: station.location)
        // Decision 137: by the map's edge the outside rides from it whoever
        // lives round it.
        if world.isOutsideConnection(station.id) {
            return language.text(" ", "") + outsideConnectionText
        }
        guard totals.residents + totals.jobs > 0 else {
            return language.text(
                " No one lives or works within 800 m yet: it will see few passengers.",
                "800 公尺內還沒有人住或工作，搭車的人會很少。"
            )
        }
        return language.text(" ", "") + catchmentText(totals) + language.text(
            ". Serve it well and the town round it grows.",
            "。服務好，附近的城市就會長大。"
        )
    }

    /// The platform ``addNetworkPlatform()`` would add along
    /// ``networkPlatformStretch``, levelled first on a grade (decision 190),
    /// with the same station's platform on the track beside where
    /// `beside` asks for it (decision 285); or what to say where it cannot
    /// be. `chosen` is the station it joins, `nil` for a new one.
    func networkPlatformDraft(beside wantsBeside: Bool = true)
        -> Result<(addition: PlayerCommand.PlatformAddition, middle: PlanPoint, chosen: Station?, grade: Int64?), PlatformRefusal>
    {
        guard let stretch = networkPlatformStretch, let geometry = world.trackGeometry(of: stretch.edge) else {
            return .failure(PlatformRefusal(text: language.text("Tap the track where the station goes.", "請點選要蓋車站的軌道。")))
        }
        // Decision 190: on a grade, the stretch is levelled first, in the
        // same edit; where it cannot be, say why (decision 164).
        var levelling: PlatformLevelling?
        let grade = networkPlatformGrade
        if grade != nil {
            switch platformLevelling(of: stretch.edge, from: stretch.start, to: stretch.end, in: world) {
            case .success(let found): levelling = found
            case .failure(let problem):
                // Decision 510: short; decision 752: with why.
                return .failure(PlatformRefusal(text: platformGradeRefusalText(problem.text(in: language))))
            }
        }
        var middle = geometry.location(at: (stretch.start + stretch.end) / 2).position.plan
        if let levelling, let level = Self.platformMiddle(levelling) {
            middle = level
        }
        let chosen = platformStationID.flatMap { world.station(id: $0) }
        let station: PlayerCommand.PlatformStation = chosen.map { .existing($0.id) }
            ?? .new(name: stationName, at: middle, demand: newStationDemand(at: middle))
        // Decision 285: the same station's platform on the track beside,
        // where no track joins the two; left out where GameCore would
        // refuse it (a platform there already, a train on it), so the one
        // tapped is built as before. Want of cash refuses both.
        var beside = wantsBeside ? besidePlatform(of: stretch) : nil
        var crossovers: [PlayerCommand.TrackStretch] = []
        if let found = beside {
            // Decision 614: a preview copy, which leaves the passengers
            // alone (decision 521): whether GameCore refuses the pair and
            // the track the crossovers are planned on never depend on
            // them, and going through every waiting group was most of what
            // pressing the button cost on a big network.
            var probe = world.trackPreviewCopy()
            let both = PlayerCommand.PlatformAddition(
                edge: stretch.edge, start: stretch.start, end: stretch.end, station: station, levelling: levelling, beside: found
            )
            do throws(GameError) { _ = try apply(.addPlatform(both), to: &probe) } catch { beside = nil }
            // Decision 571: and the crossovers past its ends, planned on
            // the world with both platforms built (not for an island
            // layout, which lays its own track). Want of cash refuses them
            // all with the platforms, as the double track's.
            if beside != nil, !networkStationLayout.isLaidByLayout { crossovers = networkStationCrossovers(of: stretch, beside: beside, on: probe) }
        }
        let addition = PlayerCommand.PlatformAddition(
            edge: stretch.edge, start: stretch.start, end: stretch.end, station: station, levelling: levelling, beside: beside,
            crossovers: crossovers
        )
        return .success((addition, middle, chosen, grade))
    }

    public func addNetworkPlatform() {
        let layout = networkStationLayout
        // Decision 507: the island layouts keep the platform beside off
        // the track beside where they move it (``stationLayoutPlan``).
        let draft: (addition: PlayerCommand.PlatformAddition, middle: PlanPoint, chosen: Station?, grade: Int64?)
        switch networkPlatformDraft(beside: layout != .doubleIsland) {
        case .success(let found): draft = found
        case .failure(let refusal):
            message = StatusMessage(kind: .failure, text: refusal.text)
            return
        }
        guard let stretch = networkPlatformStretch else { return }
        let (addition, middle, chosen, grade) = draft
        var built: StationID?
        let alsoBeside = addition.beside == nil || layout.isLaidByLayout
            ? "" : besidePlatformText(otherGauge: addition.beside.map { !world.sharesRailGauge(addition.edge, $0.edge) } ?? false)
                + stationCrossoverText(addition.crossovers.count, built: true)
        /// What the tool says it did.
        func text(_ station: Station, on stretch: (edge: TrackEdgeID, start: Int64, end: Int64), in world: GameWorld) -> String {
            let length = NetworkBuilding.lengthText(stretch.end - stretch.start, in: language)
            let laid = layout.isLaidByLayout ? stationLayoutText(layout) : ""
            return chosen == nil
                ? language.text(
                    "Built station “\(station.name)” with a \(length) platform on \(stretch.edge.displayText(in: language).lowercased()).",
                    "已建造車站「\(station.name)」，月台 \(length)，位於\(stretch.edge.displayText(in: language))。"
                ) + laid + alsoBeside + openingReach(of: station, in: world)
                : language.text(
                    "Added a \(length) platform to \(station.name) on \(stretch.edge.displayText(in: language).lowercased()).",
                    "已在\(stretch.edge.displayText(in: language))為 \(station.name) 加上 \(length) 的月台。"
                ) + laid + alsoBeside
        }
        // Decision 193: a command the log keeps, levelling and all.
        // Decision 507: with the tracks the layout lays round it, as one.
        // Decision 1206: with any template crossovers toggled on.
        let command: PlayerCommand
        var layoutCrossoverCount = 0
        if layout.isLaidByLayout {
            switch stationLayoutPlan(layout, platform: addition, crossovers: stationTemplateCrossovers) {
            case .success(let plan):
                command = .buildStationLayout(plan)
                layoutCrossoverCount = plan.crossovers.count
            case .failure(let problem):
                message = StatusMessage(kind: .failure, text: problem.text(in: language))
                return
            }
        } else {
            command = .addPlatform(addition)
        }
        let layoutCrossoversText = layoutCrossoverCount == 0 ? "" : stationCrossoverText(layoutCrossoverCount, built: true)
        let added: Bool
        do throws(GameError) {
            let outcome = try performCommand(command)
            let done = outcome.stretch ?? stretch
            // Decision 747: levelling is not reported (decision 190 said
            // how much was levelled, for what); the ✓ showed the whole price.
            message = StatusMessage(kind: .success, text: outcome.station.map { text($0, on: done, in: world) + layoutCrossoversText } ?? "")
            endFollowIfGone()
            added = true
            if chosen == nil { built = outcome.station?.id }
        } catch {
            message = refusal(error, doing: command)
            // GameCore refused the levelling: said short, as above; want
            // of cash is said as above, for the levelling and the station
            // together.
            if message?.fundsNeeded == nil, let levelling = addition.levelling, grade != nil {
                var probe = world
                // Decision 510: short; the panel's preview, built on a copy
                // the same way, says why and what to do.
                do throws(GameError) { _ = try build(levelling, in: &probe) } catch {
                    message = StatusMessage(kind: .failure, text: platformGradeRefusalText(error.playerMessage(in: language)))
                }
            }
            added = false
        }
        if added {
            notePutUp(at: middle)
            networkEdgePoint = nil
        }
        if let built {
            // The typed name went to the new station: suggest the next.
            stationName = automaticStationName
            suggestStationName(at: middle)
            platformStationID = built
            // Decision 1024: the build card offers a line once two are joined.
            noteStationBuiltWithTrackTools(built)
        }
    }

    /// Why ``networkPlatformDraft(beside:)`` has no platform to add.
    struct PlatformRefusal: Error {
        let text: String
    }

    /// Removes `platform` through
    /// `GameWorld.removeTrackPlatform(_:on:from:)`.
    public func removeNetworkPlatform(_ platform: TrackPlatform) {
        let name = platformStationName(platform)
        let removed = perform(.removePlatform(platform)) { _, _, _ in
            language.text("Removed a platform of \(name).", "已拆除 \(name) 的一座月台。")
        }
        if removed != nil {
            playSound?(.dismantled)
        }
    }

    /// How far from a new platform's middle a station may stand to be the
    /// one it belongs to by default: 2048 units, 32 m (Stage C1).
    public static let platformStationReach: Int64 = 2_048

    /// Decision 519: how far beside one of a station's platforms (along
    /// its length, not out past its ends) a new platform's place may be to
    /// belong to it by default, 100 m: a big station's tracks spread that
    /// wide (Taipei Main's TRA and HSR tracks side by side), and a
    /// player's track drawn beside them joins it.
    public static let platformBesideReach: Int64 = 100 * WorldCoordinate.unitsPerMetre

    /// The station nearest the place `point` on the network, by where it
    /// stands (``Station/location``) within ``platformStationReach``, or
    /// by a platform the place lies beside, within ``platformBesideReach``
    /// (decision 519); the lowest ID of equally near ones.
    private func nearestStation(to point: NetworkEdgePoint) -> StationID? {
        guard let position = world.trackGeometry(of: point.edge)?.location(at: point.distance).position else { return nil }
        let reach = Self.platformStationReach
        var best: (id: StationID, distance: Int64)?
        func consider(_ id: StationID, _ squared: Int64) {
            guard best == nil || squared < best!.distance || (squared == best!.distance && id.rawValue < best!.id.rawValue) else { return }
            best = (id, squared)
        }
        for station in world.stations {
            let centre = station.location
            let dx = centre.x - position.x, dy = centre.y - position.y
            let squared = dx * dx + dy * dy
            if squared <= reach * reach { consider(station.id, squared) }
        }
        let beside = Double(Self.platformBesideReach)
        for platform in world.network.platforms {
            guard let distance = Self.besideDistance(from: position.plan, to: platform, in: world), distance <= beside else { continue }
            consider(platform.station, Int64((distance * distance).rounded()))
        }
        return best?.id
    }

    /// How far `point` lies on the plan beside `platform`: from the
    /// nearest place of its stretch of track, when that place is not one
    /// of its ends, so a point out past an end (the next station along
    /// the line) is not beside it; `nil` then, or when its edge is gone.
    static func besideDistance(from point: PlanPoint, to platform: TrackPlatform, in world: GameWorld) -> Double? {
        guard let geometry = world.trackGeometry(of: platform.edge) else { return nil }
        let px = Double(point.x), py = Double(point.y)
        var best: (squared: Double, along: Double)?
        for index in geometry.points.indices.dropLast() {
            let from = geometry.distances[index], to = geometry.distances[index + 1]
            guard to > from, to >= platform.start, from <= platform.end else { continue }
            let a = geometry.points[index], b = geometry.points[index + 1]
            let ax = Double(a.x), ay = Double(a.y), dx = Double(b.x) - ax, dy = Double(b.y) - ay
            // The part of this piece the platform covers, as fractions of it.
            let low = max(0, Double(platform.start - from) / Double(to - from))
            let high = min(1, Double(platform.end - from) / Double(to - from))
            let span = dx * dx + dy * dy
            let t = span > 0 ? min(high, max(low, ((px - ax) * dx + (py - ay) * dy) / span)) : low
            let ex = ax + t * dx - px, ey = ay + t * dy - py
            let squared = ex * ex + ey * ey
            if best == nil || squared < best!.squared { best = (squared, Double(from) + t * Double(to - from)) }
        }
        guard let best, best.along > Double(platform.start), best.along < Double(platform.end) else { return nil }
        return best.squared.squareRoot()
    }

    /// Decision 519: the stations for the Station mode's menu, nearest the
    /// picked place first, each with how far it stands; in the world's
    /// order, without distances, while no place is picked. A real-world
    /// map has hundreds, and the one wanted is the one beside the track.
    public var platformStationMenuChoices: [MenuChoice<StationID>] {
        guard let place = networkEdgePoint, let position = world.trackGeometry(of: place.edge)?.location(at: place.distance).position else {
            return stationMenuChoices
        }
        return world.stations
            .map { station -> (station: Station, squared: Int64) in
                let dx = station.location.x - position.x, dy = station.location.y - position.y
                return (station, dx * dx + dy * dy)
            }
            .sorted { ($0.squared, $0.station.id.rawValue) < ($1.squared, $1.station.id.rawValue) }
            .map { entry in
                let units = Int64(Double(entry.squared).squareRoot().rounded())
                return MenuChoice(id: entry.station.id, title: "\(entry.station.name) · \(NetworkBuilding.lengthText(units, in: language))")
            }
    }

    /// Decision 519: how a track the player drew themselves gets a
    /// platform of `station`, for the station panel's platforms.
    public func ownTrackPlatformHelp(for station: Station) -> String {
        language.text(
            "For a track of your own to call here, tap it with the network tool's Station mode and choose \(station.name).",
            "要讓自己拉的軌道停這站：用路網工具的「車站」點那條軌道，車站選「\(station.name)」。"
        )
    }

    // MARK: - Trains

    /// Puts `train` on a platform of `station` on the track network: the
    /// first, along the track, as long as the train, or else the longest;
    /// if GameCore refuses it there (another train holds that track), the
    /// next one in that order.
    /// It faces the way along the platform nearer ``placementHeading`` and
    /// stands with its head at the platform's far end, through
    /// `GameWorld.placeTrain(_:at:)` and, to stand there rather than run on
    /// to the end of the edge, `GameWorld.setTrainContinuation(_:along:stoppingAt:)`
    /// with no traversals. All or nothing; GameCore decides whether the
    /// track behind the platform takes the rest of the train.
    ///
    /// Decision 584: at a station of two or more platforms, on the one the
    /// player picked, or else the first of those picked for them GameCore
    /// takes (``placementPlatformToUse(for:at:)``), and the message names it.
    func place(_ train: Train, atPlatformOf station: Station) {
        guard !Self.platforms(for: train, at: station.id, in: world).isEmpty else { return }
        if let platform = placementPlatformToUse(for: train, at: station) {
            let number = (world.trackPlatforms(of: station.id).firstIndex(of: platform) ?? 0) + 1
            perform(.placeTrainOnPlatform(train.id, platform, heading: placementHeading)) { outcome, _, _ in
                guard let placed = outcome.placed else { return "" }
                return language.text(
                    "Placed \(train.name) at \(station.name), platform \(number), on \(placed.edge.displayText(in: language).lowercased()) going \(placed.forward ? "forward" : "backward").",
                    "已將 \(train.name) 放在 \(station.name) 第 \(number) 月台，位於\(placed.edge.displayText(in: language))\(placed.forward ? "正向" : "反向")。"
                )
            }
            return
        }
        perform(.placeTrain(train.id, at: station.id, heading: placementHeading)) { outcome, _, _ in
            guard let placed = outcome.placed else { return "" }
            return language.text(
                "Placed \(train.name) at \(station.name), on \(placed.edge.displayText(in: language).lowercased()) going \(placed.forward ? "forward" : "backward").",
                "已將 \(train.name) 放在 \(station.name)，位於\(placed.edge.displayText(in: language))\(placed.forward ? "正向" : "反向")。"
            )
        }
    }

    /// The platforms of `station` in the order a train is tried on them:
    /// those as long as it in track order, then the rest, longest first.
    nonisolated static func platforms(for train: Train, at station: StationID, in world: GameWorld) -> [TrackPlatform] {
        let platforms = world.trackPlatforms(of: station)
        return platforms.filter { $0.length >= train.length }
            + platforms.filter { $0.length < train.length }.sorted { $0.length > $1.length }
    }

    /// Places train `id` on the first of ``platforms(for:at:in:)`` GameCore
    /// takes it on, facing the way nearer `heading` (decision 193: the
    /// command ``PlayerCommand/Edit/placeTrain(_:at:heading:)``). Returns
    /// the edge and whether it faces along it; throws the first refusal.
    nonisolated static func place(
        _ id: TrainID, atPlatformOf station: StationID, heading: CompassHeading, in world: inout GameWorld
    ) throws(GameError) -> (edge: TrackEdgeID, forward: Bool) {
        guard let train = world.train(id: id) else { throw .unknownTrain(id) }
        var refusal: GameError?
        for platform in platforms(for: train, at: station, in: world)
        where world.network.edge(platform.edge) != nil && world.trackGeometry(of: platform.edge) != nil {
            do throws(GameError) {
                return try place(id, on: platform, heading: heading, in: &world)
            } catch {
                refusal = refusal ?? error
            }
        }
        throw refusal ?? .unknownStation(station)
    }

    /// Places train `id` on `platform` alone, facing the way along it
    /// nearer `heading`, with its head at the platform's far end (decision
    /// 584: the platform the player picked, the command
    /// ``PlayerCommand/Edit/placeTrainOnPlatform(_:_:heading:)``). All or
    /// nothing; throws GameCore's refusal, or `unknownStation` for a
    /// platform the track no longer has.
    nonisolated static func place(
        _ id: TrainID, on platform: TrackPlatform, heading: CompassHeading, in world: inout GameWorld
    ) throws(GameError) -> (edge: TrackEdgeID, forward: Bool) {
        guard world.train(id: id) != nil else { throw .unknownTrain(id) }
        guard world.trackPlatforms(of: platform.station).contains(platform),
              let edge = world.network.edge(platform.edge),
              let geometry = world.trackGeometry(of: platform.edge) else { throw .unknownStation(platform.station) }
        let way = geometry.location(at: (platform.start + platform.end) / 2).direction
        let forward: Bool
        switch heading {
        case .north: forward = way.dy <= 0
        case .east: forward = way.dx >= 0
        case .south: forward = way.dy >= 0
        case .west: forward = way.dx <= 0
        }
        let traversal = TrackTraversal(edge: platform.edge, direction: forward ? .forward : .backward)
        // The offset is measured the way the train faces.
        let offset = forward ? platform.end : edge.length - platform.start
        var draft = world
        try draft.placeTrain(id, at: .onEdge(traversal, offset: offset))
        if offset < edge.length {
            try draft.setTrainContinuation(id, along: [], stoppingAt: offset)
        }
        try draft.useTrainPerformanceForMovement(id)
        world = draft
        return (platform.edge, forward)
    }

    // MARK: - Removing

    /// Removes the edge picked in remove mode through
    /// `GameWorld.removeTrackEdge(_:)`, and then each of its end nodes no
    /// other edge ends at through `GameWorld.removeTrackNode(_:)`, all or
    /// nothing.
    public func removeNetworkEdge() {
        guard let id = networkEdgePoint?.edge, world.network.edge(id) != nil else {
            message = StatusMessage(kind: .failure, text: language.text("Tap the track to remove.", "請點選要拆除的軌道。"))
            return
        }
        let removed = perform(.removeTrack(id)) { _, before, after in
            language.text("Removed \(id.displayText(in: language).lowercased()).", "已拆除\(id.displayText(in: language))。")
                + after.misbuildRefundText(since: before, in: language)
        }
        if removed != nil {
            networkEdgePoint = nil
            playSound?(.dismantled)
        } else if message?.text == GameError.trackEdgeHasPlatform(id).playerMessage(in: language) {
            // 56.1: say whose platform it is and where to remove it.
            message = StatusMessage(kind: .failure, text: platformsBlockRemovalText(of: id))
        }
    }

    /// Why the track `edge` cannot be removed while platforms stand on it,
    /// naming their stations and where to remove them: "Track #94 has a
    /// platform of Chitukei station. Tap “Remove platform” below, or
    /// remove the whole station in its station panel."
    public func platformsBlockRemovalText(of edge: TrackEdgeID) -> String {
        var names: [String] = []
        for platform in world.network.platforms(on: edge) {
            let name = platformStationName(platform)
            if !names.contains(name) { names.append(name) }
        }
        let track = edge.displayText(in: language)
        let english = names.map { "\($0) station" }.joined(separator: " and ")
        let chinese = names.map { $0.hasSuffix("站") ? $0 : "\($0)站" }.joined(separator: "、")
        return language.text(
            "\(track) has a platform of \(english). Tap “Remove platform” below, or remove the whole station in its station panel.",
            "\(track) 上有\(chinese)的月台。請先在下方按「拆除月台」，或在車站面板拆除整個車站。"
        )
    }
}

/// Why the network tool will not ask GameCore to build the picked stretch:
/// the reference's own build checks, before any game rule.
enum NetworkProblem: Error {
    /// A node the stretch starts or ends at is gone.
    case missingNode
    /// A new node within ``NetworkBuilding/minimumSpacing`` of the other end.
    case tooClose
    /// A turn of more than 90° from the track joined to the other end.
    case tooSharp
    /// A turnout on track steeper than
    /// ``TrackProfile/maximumTurnoutGrade`` (decision 233).
    case steepTurnout
    /// A turnout on a vertical curve, where GameCore does not split the
    /// track (decision 233).
    case turnoutOnVerticalCurve
    /// The ends and curve make no edge, for the one reason named.
    case geometry(NetworkBuilding.GeometryProblem)

    func text(in language: DisplayLanguage) -> String {
        switch self {
        case .geometry(let problem):
            problem.text(in: language)
        case .missingNode:
            language.text("That end of the track is gone. Tap the track again.", "那個軌道端點已經不在了。請重新點選軌道。")
        case .tooClose:
            language.text(
                "That point is too close to the other end: keep at least 22 m between them.",
                "該位置與另一端太近：兩者至少要相距 22 公尺。"
            )
        case .tooSharp:
            language.text(
                "That turns too sharply: from the track it continues, new track may turn at most 90° toward the other end.",
                "小於最小轉彎半徑：從相接的軌道朝另一端，新的軌道最多只能轉 90 度。"
            )
        case .steepTurnout:
            GameError.turnoutTooSteep.playerMessage(in: language)
        case .turnoutOnVerticalCurve:
            language.text(
                "A turnout can't stand where the track's grade is changing, near this end of the slope. Pick a point farther along, or start from its end.",
                "軌道坡度正在變化的地方不能設轉轍器，這裡靠近坡道的端點。請選遠一點的位置，或從端點接出。"
            )
        }
    }
}

/// One stretch of track the network tool would build, worked out from the
/// world and the tool's settings.
struct EdgePlan {
    let start: NetworkAnchor
    let end: NetworkAnchor
    let from: WorldCoordinate
    let to: WorldCoordinate
    let curve: TrackCurve
    let profile: TrackProfile
    /// `nil` when the ends and curve make no edge; GameCore then refuses.
    let geometry: TrackGeometry?
    let joinsStart: Bool
    let joinsEnd: Bool

    var length: Int64 { geometry?.length ?? 0 }

    /// Builds it in `world`: a node for each new end, then the edge, with
    /// the ground under its way read in first from `heights` (decision 124).
    func build(
        in world: inout GameWorld, structure: TrackStructure, system: TrackSystem? = nil, gauge: TrackGauge? = nil, heights: HeightGrid?
    ) throws(GameError) -> (edge: TrackEdgeID, to: TrackNodeID) {
        try stretch(structure: structure, system: system, gauge: gauge).build(in: &world, heights: heights)
    }

    /// It as a command's value (decision 193), built with `structure`;
    /// decision 955: of `system`, or following the track it joins;
    /// decision 970: of `gauge`, or that of the ordinary track it joins.
    func stretch(structure: TrackStructure, system: TrackSystem? = nil, gauge: TrackGauge? = nil) -> PlayerCommand.TrackStretch {
        PlayerCommand.TrackStretch(
            start: start, end: end, from: from, to: to, curve: curve, profile: profile, structure: structure,
            ground: [from.plan, to.plan] + surveyedPoints, system: system, gauge: gauge
        )
    }

    /// Where GameCore surveys the ground under the edge (see
    /// ``NetworkBuilding/surveyedPoints(of:)``).
    private var surveyedPoints: [PlanPoint] {
        geometry.map(NetworkBuilding.surveyedPoints(of:)) ?? []
    }

}

extension NetworkBuilding {
    /// A length or height in world units as metres, such as "75 m" (64
    /// units to a metre, rounded to the nearest).
    public static func lengthText(_ units: Int64, in language: DisplayLanguage) -> String {
        let unitsPerMetre = WorldCoordinate.unitsPerMetre
        let metres = (units + (units >= 0 ? 1 : -1) * unitsPerMetre / 2) / unitsPerMetre
        return language.text("\(metres) m", "\(metres) 公尺")
    }
}

extension TrackStructure {
    /// What carries the track, for the network tool and the edge summary.
    public func name(in language: DisplayLanguage) -> String {
        switch self {
        case .surface: language.text("Surface", "地面")
        case .elevated: language.text("Elevated", "高架")
        case .bridge: language.text("Bridge", "橋樑")
        case .tunnel: language.text("Tunnel", "隧道")
        case .automatic: language.text("Automatic", "自動")
        }
    }

    /// The structures in the order the network tool offers them: the
    /// automatic one first (decision 124), then the ones it forces.
    public static let offered: [TrackStructure] = [.automatic, .surface, .elevated, .bridge, .tunnel]
}

extension TrackSectionKind {
    /// What carries a stretch of track, for the edge summary (decision 124).
    public func name(in language: DisplayLanguage) -> String {
        switch self {
        case .surface: language.text("surface", "地面")
        case .embankment: language.text("embankment", "路堤")
        case .cutting: language.text("cutting", "路塹")
        case .viaduct: language.text("viaduct", "高架")
        case .bridge: language.text("bridge", "橋")
        case .tunnel: language.text("tunnel", "隧道")
        }
    }
}

// MARK: - Text

extension GameSession {
    /// What the network tool has picked so far and what to tap next.
    /// The ground's height at `anchors` on a real-world map (decision
    /// 124), from the app's heights file, to the metre: "ground 20 m → 35 m";
    /// `nil` on a blank map or without the file, and on a map without
    /// ground (flat ground, decision 198), whose track is level whatever
    /// the real heights.
    func groundText(at anchors: [NetworkAnchor]) -> String? {
        guard world.ground.isMapped, let heights, let frame = RealWorldFrame(world: world) else { return nil }
        let metres = anchors.compactMap { planPoint(of: $0) }.map { Int(heights.height(at: $0, frame: frame).rounded()) }
        guard metres.count == anchors.count, !metres.isEmpty else { return nil }
        let joined = metres.map(String.init).joined(separator: " → ")
        return language.text("ground \(joined) m", "地面海拔 \(joined) 公尺")
    }

    /// Whether the network tool's one line of what to tap first
    /// (``networkDraftText()``) stands among the mode's options rather than
    /// in the details card's pinned head: before a track's start is picked
    /// (NETWORK-PANEL-SIMPLE), and before a station's track is (report of
    /// 2026-12-03: pinned there on a phone held sideways, it covered the
    /// offer to build a line from the new track and its button). Only the
    /// head stays put while the options scroll, so a hint pinned there
    /// took the room the card's choices need.
    public var networkHintStandsInOptions: Bool {
        guard tool == .network else { return false }
        switch networkMode {
        case .build: return networkStart == nil
        case .platform: return networkEdgePoint == nil
        case .remove, .passingLoop, .depot, .cableway: return false
        }
    }

    public func networkDraftText() -> String {
        switch networkMode {
        case .build:
            guard let start = networkStart else {
                // NETWORK-PANEL-SIMPLE: one line. Its four, on a phone held
                // sideways, left no room in the card for the options
                // under it; what was picked says the rest (a turnout, an end).
                return language.text("Tap the map where the track starts.", "點地圖選軌道的起點。")
            }
            guard let end = networkEnd else {
                let ground: String = groundText(at: [start]).map { language.text(" (\($0))", "（\($0)）") } ?? ""
                return language.text(
                    "From \(start.text(in: language))\(ground). Tap where it ends, or drag there from the start.",
                    "從\(start.text(in: language))\(ground)開始。請點終點，或從起點拖曳過去。"
                )
            }
            // Two new nodes say nothing an arrow between them would add.
            let ends: String
            if case .point = start, case .point = end {
                ends = language.text("A new stretch of track", "一段新的軌道")
            } else {
                ends = "\(start.text(in: language)) → \(end.text(in: language))"
            }
            let parts = [ends, realTrackSectionText(from: start, to: end), groundText(at: [start, end])].compactMap(\.self)
            return parts.joined(separator: " · ")
        case .platform:
            guard let stretch = networkPlatformStretch else {
                return language.text("Tap the track where the station goes.", "請點選要蓋車站的軌道。")
            }
            let length = NetworkBuilding.lengthText(stretch.end - stretch.start, in: language)
            // Author's report, 2026-10-14: no track numbers or units.
            // Decision 285: and on the track beside, where no track joins them.
            let place = networkPlatformBeside == nil
                ? language.text("\(length) platform here", "在這裡設 \(length) 的月台")
                : language.text("\(length) platform here, on both tracks", "在這裡設 \(length) 的月台（兩條軌道）")
                    + stationCrossoverText(networkPlatformCrossoverCount, built: false)
            // Decision 747: a stretch that can be levelled is levelled
            // without a word (decision 190), its price in the ✓'s; where
            // it cannot be, what to do, in one sentence and never the
            // grade (decision 510: here only, the banner says only that it
            // cannot).
            guard let problem = networkPlatformLevelling?.problem else { return place }
            return place + " · " + problem
        case .remove:
            guard let edge = networkEdgePoint?.edge else {
                return language.text("Tap the track to remove.", "請點選要拆除的軌道。")
            }
            return world.trackEdgeSummary(edge, in: language) ?? edge.displayText(in: language)
        case .depot:
            guard networkDepotEnd != nil else {
                return language.text(
                    "Tap the end of a track: \(networkDepotSidings) sidings for the longest train run on from it, with a depot.",
                    "請點選軌道的盡頭：從那裡鋪出 \(networkDepotSidings) 股放得下最長列車的停車線與機廠。"
                )
            }
            return networkDepotPreview?.problem ?? language.text(
                "\(networkDepotSidings) sidings and a depot here. Choose it as a line's depot on the line panel.",
                "在這裡鋪 \(networkDepotSidings) 股停車線與機廠。之後到路線面板替路線選這個機廠。"
            )
        case .passingLoop:
            guard networkEdgePoint != nil else {
                return language.text(
                    "Tap a single track: a loop \(NetworkBuilding.lengthText(passingLoopLength, in: language)) long goes beside it, with a signal station.",
                    "請點選單線軌道：旁邊會加上 \(NetworkBuilding.lengthText(passingLoopLength, in: language)) 的待避線與號誌站。"
                )
            }
            return networkLoopPreview?.problem ?? language.text(
                "A passing loop and a signal station here. Lines that stop there can pass each other.",
                "在這裡加待避線與號誌站。停靠這裡的路線，列車可以在這裡交會。"
            )
        case .cableway:
            return cablewayDraftText()
        }
    }
}

extension NetworkAnchor {
    /// "the end of a track", or "a new point" (no internal numbers or
    /// words for the player, the PR #526–#626 review).
    public func text(in language: DisplayLanguage) -> String {
        switch self {
        case .node: language.text("the end of a track", "既有軌道的端點")
        case .point: language.text("a new point", "新的一點")
        case .track(let point): language.text("a turnout on \(point.edge.displayText(in: language).lowercased())", "\(point.edge.displayText(in: language)) 上的新轉轍器")
        }
    }
}

extension NetworkPreview {
    /// Decision 41: a stretch with no track at either end is straight; the
    /// next one, laid from its end, bends to follow it. Said once the
    /// stretch could be built, so the player is not left thinking the
    /// first line is stuck straight. `nil` for any stretch that joins
    /// track, bends, or is refused.
    public func freeFirstHint(in language: DisplayLanguage) -> String? {
        guard problem == nil, traced == nil, !joinsStart, !joinsEnd, curve == .straight else { return nil }
        return language.text(
            "The first stretch is straight. Lay the next one from its end and it bends along.",
            "第一段是直線；從它的尾端接著鋪，就會順著彎過去。"
        )
    }

    /// What the stretch is: "75 m · 0 m → 8 m · continues the track ·
    /// $ 1,500"; the cost is left out when GameCore refuses it.
    public func text(in language: DisplayLanguage) -> String {
        var parts = [NetworkBuilding.lengthText(length, in: language)]
        if startHeight != endHeight {
            parts.append("\(NetworkBuilding.lengthText(startHeight, in: language)) → \(NetworkBuilding.lengthText(endHeight, in: language))")
        }
        switch (joinsStart, joinsEnd) {
        case (true, true): parts.append(language.text("joins the track at both ends", "兩端都與軌道相接"))
        case (true, false): parts.append(language.text("continues the track", "延續既有軌道"))
        case (false, true): parts.append(language.text("joins the track at its end", "終點與軌道相接"))
        case (false, false): break
        }
        if let cost {
            parts.append(cost.moneyText)
        }
        return parts.joined(separator: " · ")
    }
}

extension TrackEdge {
    /// The edge's structure: "Elevated", or for an automatic edge what the
    /// ground made of it, stretch by stretch (decision 124): "Automatic:
    /// Surface 16 m, Viaduct 48 m".
    func structureText(in language: DisplayLanguage) -> String {
        guard structure == .automatic else { return structure.name(in: language) }
        let stretches = sectionSpans.map { "\($0.kind.name(in: language)) \(NetworkBuilding.lengthText($0.end - $0.start, in: language))" }
        return language.text("Automatic: \(stretches.joined(separator: ", "))", "自動：\(stretches.joined(separator: "、"))")
    }
}

extension GameWorld {
    /// What edge `id` of the track network is: "Track #3 · 75 m · Elevated
    /// · 8 m" when level, "Track #3 · 300 m · Surface · 0 m → 8 m, 27‰ at
    /// its steepest" when not, then its platforms' stations, if any.
    /// `nil` for an edge the network does not have.
    public func trackEdgeSummary(_ id: TrackEdgeID, in language: DisplayLanguage) -> String? {
        guard let edge = network.edge(id), let geometry = trackGeometry(of: id) else { return nil }
        var parts = [id.displayText(in: language), NetworkBuilding.lengthText(edge.length, in: language), edge.structureText(in: language)]
        let start = NetworkBuilding.lengthText(geometry.startHeight, in: language)
        if geometry.startHeight == geometry.endHeight {
            parts.append(start)
        } else {
            let grade = geometry.steepestGrade
            let perMille = (abs(grade.rise) * 1_000 + grade.run / 2) / grade.run
            let end = NetworkBuilding.lengthText(geometry.endHeight, in: language)
            parts.append(language.text("\(start) → \(end), \(perMille)‰ at its steepest", "\(start) → \(end)，最陡 \(perMille)‰"))
        }
        let names = network.platforms(on: id).map { station(id: $0.station)?.name ?? "#\($0.station.rawValue)" }
        if !names.isEmpty {
            parts.append(language.text("platforms: \(names.joined(separator: ", "))", "月台：\(names.joined(separator: "、"))"))
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - The map

/// What the map draws over the track network for the network tool (Stage
/// C1), in world coordinates: the picked ends, the stretch they would make,
/// and the edge or platform stretch picked on the track. Derived from the
/// session each time the map is drawn, never kept.
public struct NetworkOverlay: Hashable, Sendable {
    public enum Highlight: Hashable, Sendable {
        /// The edge the remove mode would remove.
        case removal
        /// The stretch the next platform would take.
        case platform
    }

    /// The start, then the end, of the next stretch.
    public var anchors: [WorldCoordinate] = []
    /// The centre line of the next stretch.
    public var preview: [WorldCoordinate] = []
    /// The mirrored diagonal of an X crossover (see
    /// ``GameSession/networkBuildsScissors``), drawn like ``preview``.
    public var crossing: [WorldCoordinate] = []
    /// A double track's crossovers where it joins the track there
    /// (decision 204), drawn like ``preview``.
    public var crossovers: [[WorldCoordinate]] = []
    /// Whether GameCore would build it.
    public var previewIsBuildable = false
    /// The rest of a traced stretch after it stops (decision 213), drawn
    /// as a stretch that cannot be built.
    public var unbuilt: [WorldCoordinate] = []
    /// Decision 468: the track already laid that a traced stretch joins
    /// (``NetworkPreview/existing``), and the new track's pieces between
    /// it (``NetworkPreview/newPieces``).
    public var existing: [[WorldCoordinate]] = []
    public var newPieces: [[WorldCoordinate]] = []
    /// The real lines the tool can trace, and the stretch of them it
    /// would trace now (decision 213), drawn under the track.
    public var traceable: [[WorldCoordinate]] = []
    public var tracedWay: [WorldCoordinate] = []
    /// The centre line of what the platform or remove mode picked.
    public var highlight: [WorldCoordinate] = []
    public var highlightKind: Highlight = .removal
    /// The stretch of the track beside it that gets a platform too
    /// (decision 285), drawn as ``highlight``.
    public var besideHighlight: [WorldCoordinate] = []
    /// The company's buildings the next stretch would pull down (decision
    /// 95).
    public var cleared: [PlanRect] = []
    /// Decision 826: the stretches of the next stretch its curves slow a
    /// train, drawn over its centre line in their band's colour.
    public var slowStretches: [TrackPreviewMarks.Stretch] = []
    /// Decision 826: its tightest curve and steepest grade, labelled.
    public var marks: [Mark] = []
    /// Decision 826: the dashed lines the stretch a finger draws lines up
    /// along (``TrackDrawGuide``).
    public var guides: [[WorldCoordinate]] = []

    /// A labelled point of the next stretch (decision 826).
    public struct Mark: Hashable, Sendable {
        public enum Kind: Hashable, Sendable {
            /// The tightest curve, coloured as its band.
            case curve(TrackSpeedBand?)
            /// The steepest grade; `tooSteep` past what track may climb.
            case grade(tooSteep: Bool)
        }

        public let position: WorldCoordinate
        public let kind: Kind
        public let text: String
    }

    public init() {}

    /// The lines under the next stretch's soft glow (decision 521's third
    /// sequel): its centre line, a double track's second track and its
    /// crossovers; nothing when it cannot be built. The map strokes them
    /// as one path, so where the two tracks' glows meet, 5 m apart, they
    /// do not lie twice over each other and darken into a third line.
    public var previewGlow: [[WorldCoordinate]] {
        guard previewIsBuildable else { return [] }
        return ([preview, crossing] + crossovers).filter { $0.count > 1 }
    }

    /// The lines drawn solid over ``previewGlow``: each track once. A trace
    /// that joins track already laid (decision 468) draws its new pieces
    /// solid and the track already laid dashed (``existing``), not its
    /// whole way over them again.
    public var previewTracks: [[WorldCoordinate]] {
        guard previewIsBuildable else { return [] }
        let centre = existing.isEmpty ? [preview] : newPieces
        return (centre + [crossing] + crossovers).filter { $0.count > 1 }
    }
}

extension GameSession {
    /// What the map draws for the network tool; `nil` with another tool.
    public var networkOverlay: NetworkOverlay? {
        // Decision 247: the track card's drafted upgrade, drawn as the
        // network tool's preview.
        if tool == .select, let draft = trackUpgradePreview {
            var overlay = NetworkOverlay()
            overlay.preview = draft.track.first ?? []
            overlay.crossovers = Array(draft.track.dropFirst())
            overlay.previewIsBuildable = draft.problem == nil
            return overlay
        }
        guard tool == .network else { return nil }
        var overlay = NetworkOverlay()
        switch networkMode {
        case .build:
            overlay.traceable = traceableRealLines
            // Decision 521's third sequel: a traced stretch's preview is
            // the way itself; the real line lit under it as well, a little
            // beside it, read as a second track.
            if !overlay.traceable.isEmpty, networkDraftPreview?.preview.traced == nil { overlay.tracedWay = networkTracedWay }
            if let start = networkStart, let end = networkEnd, let (from, to) = endPositions(from: start, to: end, in: world) {
                overlay.anchors = [from, to]
            } else {
                overlay.anchors = [networkStart, networkEnd].compactMap { $0.flatMap { world.position(of: $0, height: networkHeight) } }
            }
            if let draft = networkDraftPreview {
                overlay.preview = draft.preview.points
                overlay.crossing = draft.crossing
                overlay.crossovers = draft.preview.crossovers
                overlay.previewIsBuildable = draft.preview.problem == nil
                overlay.unbuilt = draft.preview.unbuilt
                overlay.existing = draft.preview.existing
                overlay.newPieces = draft.preview.newPieces
                overlay.cleared = draft.preview.cleared.map(PlanRect.init)
                if let marks = draft.preview.marks {
                    // Coloured only where it would be built: a refused
                    // stretch is drawn grey, whatever its curves.
                    if overlay.previewIsBuildable { overlay.slowStretches = marks.stretches }
                    overlay.marks = [
                        marks.tightest.map { NetworkOverlay.Mark(position: $0.position, kind: .curve($0.band), text: $0.text(in: language)) },
                        marks.steepest.map { NetworkOverlay.Mark(position: $0.position, kind: .grade(tooSteep: $0.tooSteep), text: $0.text(in: language)) },
                    ].compactMap { $0 }
                }
            }
            if networkDragFinger != nil, let guide = networkDragGuide {
                overlay.guides = guide.lines.map { $0.map { WorldCoordinate(x: $0.x, y: $0.y, z: 0) } }
            }
        case .platform:
            if let stretch = networkPlatformStretch, let geometry = world.trackGeometry(of: stretch.edge), stretch.start < stretch.end {
                overlay.highlight = geometry.points(from: stretch.start, to: stretch.end)
                overlay.highlightKind = .platform
                if let beside = networkPlatformBeside, let other = world.trackGeometry(of: beside.edge) {
                    overlay.besideHighlight = other.points(from: beside.start, to: beside.end)
                    // Decision 571: and the crossovers past its ends.
                    overlay.crossovers = networkPlatformCrossovers.map(\.geometryPoints)
                    overlay.previewIsBuildable = !overlay.crossovers.isEmpty
                }
            }
        case .remove:
            if let edge = networkEdgePoint?.edge, let geometry = world.trackGeometry(of: edge) {
                overlay.highlight = geometry.points
            }
        case .passingLoop:
            if let loop = networkLoopPreview {
                overlay.preview = loop.points
                overlay.previewIsBuildable = loop.problem == nil
            }
        case .depot:
            if let end = networkDepotEnd, let node = world.network.node(end) {
                overlay.anchors = [node.position]
            }
            if let yard = networkDepotPreview, let first = yard.tracks.first {
                overlay.preview = first
                overlay.crossovers = Array(yard.tracks.dropFirst())
                overlay.previewIsBuildable = yard.problem == nil
            }
        case .cableway:
            // Decision 574: the draft is drawn with the cable cars
            // (``cablewayMapOverlay``).
            break
        }
        return overlay
    }

    /// How high new nodes go: "New nodes on the ground", or "New nodes
    /// 8 m above the ground".
    public func networkHeightText() -> String {
        let height = NetworkBuilding.lengthText(abs(networkHeight), in: language)
        if networkHeight > 0 {
            return language.text("New track \(height) above the ground", "新軌道：地面以上 \(height)")
        } else if networkHeight < 0 {
            return language.text("New track \(height) below the ground", "新軌道：地面以下 \(height)")
        }
        return language.text("New track on the ground", "新軌道：地面")
    }

    /// When the picked track edge is shorter than ``platformCars`` cars,
    /// returns how many whole cars and world units actually fit on that edge;
    /// `nil` when no track is picked or the full requested length fits.
    public var networkPlatformFittedSpan: (cars: Int, length: Int64)? {
        guard let stretch = networkPlatformStretch else { return nil }
        let wanted = Int64(max(1, platformCars)) * world.platformCarLength
        let actual = stretch.end - stretch.start
        guard actual < wanted else { return nil }
        return (cars: Int(actual / world.platformCarLength), length: actual)
    }

    /// How long the next platform is: "Platform for 4 cars · 64 m" (80 m
    /// with real car lengths, decision 227), or the fitted length when the
    /// picked track section is shorter than requested.
    public func platformLengthText() -> String {
        if let fitted = networkPlatformFittedSpan {
            let actual = NetworkBuilding.lengthText(fitted.length, in: language)
            if fitted.cars >= 1 {
                return language.text(
                    "Fits \(Train.carsText(fitted.cars, in: language)) · \(actual) here (set: \(platformCars))",
                    "此段僅 \(Train.carsText(fitted.cars, in: language)) · \(actual)（設為 \(platformCars) 節）"
                )
            }
            return language.text(
                "Fits \(actual) here (< 1 car; set: \(platformCars))",
                "此段僅 \(actual)（不足 1 節，設為 \(platformCars) 節）"
            )
        }
        let length = NetworkBuilding.lengthText(Int64(platformCars) * world.platformCarLength, in: language)
        return language.text(
            "Platform for \(Train.carsText(platformCars, in: language)) · \(length)",
            "月台長 \(Train.carsText(platformCars, in: language)) · \(length)"
        )
    }

    /// Short-track notice for the on-map confirmation card when the picked
    /// track section cannot hold ``platformCars`` cars; `nil` otherwise.
    public func shortPlatformNotice() -> String? {
        guard let fitted = networkPlatformFittedSpan else { return nil }
        let actual = NetworkBuilding.lengthText(fitted.length, in: language)
        if fitted.cars >= 1 {
            return language.text(
                "Short track: fits \(Train.carsText(fitted.cars, in: language)) · \(actual)",
                "軌道較短：僅能蓋 \(Train.carsText(fitted.cars, in: language)) · \(actual)"
            )
        }
        return language.text(
            "Short track: fits \(actual) (< 1 car)",
            "軌道較短：僅 \(actual)（不足 1 節）"
        )
    }

    /// The platforms on the edge the platform or remove mode picked, to
    /// remove (56.1: track with a platform on it cannot be removed, so the
    /// remove mode lists them too).
    ///
    /// Decision 643 (the iPad playtest's §6.4): not at the tutorial's
    /// steps that build a station, where the second station's card listed
    /// the first's platform and its red Remove under the new station's
    /// name, which read as the station being built. Decision 656 (the L15
    /// review's L15-7): only at those steps, so at a lesson's other steps
    /// the platform mode lists them as it does outside one.
    public var platformsOnPickedEdge: [TrackPlatform] {
        guard networkMode == .platform || networkMode == .remove, let edge = networkEdgePoint?.edge else { return [] }
        if networkMode == .platform, tutorial?.step.goal.buildsAStation == true { return [] }
        return world.network.platforms(on: edge)
    }

    /// "Already on this track: Station 1's platform, 15–79 m along" for one
    /// of ``platformsOnPickedEdge``: said to be on the track, so in the
    /// platform mode it does not read as the station being built (decision
    /// 643).
    public func platformText(_ platform: TrackPlatform) -> String {
        let name = platformStationName(platform)
        let span = Self.metresSpanText(platform.start, platform.end)
        return language.text("Already on this track: \(name)’s platform, \(span) m along", "這段軌道上已有：\(name)的月台，距起點 \(span) 公尺")
    }

    /// Two distances along an edge in whole metres, "15–79", for a
    /// platform's place (author's report, 2026-10-14: no "units").
    nonisolated static func metresSpanText(_ start: Int64, _ end: Int64) -> String {
        let unitsPerMetre = WorldCoordinate.unitsPerMetre
        func metres(_ units: Int64) -> Int64 { (units + unitsPerMetre / 2) / unitsPerMetre }
        return "\(metres(start))–\(metres(end))"
    }

    /// The title of the button that removes `platform`: "Remove platform
    /// (Station 1)".
    public func removePlatformTitle(_ platform: TrackPlatform) -> String {
        let name = platformStationName(platform)
        return language.text("Remove platform (\(name))", "拆除月台（\(name)）")
    }

    /// The name of the station `platform` belongs to, or "#3".
    private func platformStationName(_ platform: TrackPlatform) -> String {
        world.station(id: platform.station)?.name ?? "#\(platform.station.rawValue)"
    }
}

extension MapScale {
    /// The world point under a point in map coordinates (see
    /// ``center(of:referenceSize:)-(WorldCoordinate,_)``), rounded to whole
    /// units.
    public static func worldPoint(atX x: Double, y: Double, referenceSize: Double) -> PlanPoint {
        precondition(referenceSize > 0, "worldPoint(atX:y:referenceSize:) requires a positive size")
        let scale = Double(referenceLength) / referenceSize
        return PlanPoint(x: Int64((x * scale).rounded()), y: Int64((y * scale).rounded()))
    }

    /// `points` of the screen in world units at `referenceSize`, rounded.
    public static func worldDistance(_ points: Double, referenceSize: Double) -> Int64 {
        precondition(referenceSize > 0, "worldDistance(_:referenceSize:) requires a positive size")
        return Int64((points * Double(referenceLength) / referenceSize).rounded())
    }
}

/// The track preview of the picked ends, and what it was worked out for:
/// the draft (the ends and the network tool's options) and the session's
/// ``GameSession/commandRevision`` (``GameSession/networkDraftPreview``).
struct NetworkPreviewMemo {
    struct Key: Equatable {
        let start: NetworkAnchor
        let end: NetworkAnchor
        let structure: TrackStructure
        /// Decision 955.
        let system: TrackSystem
        /// Decision 970.
        let gauge: TrackGauge?
        let height: Int64
        let startRaise: Int64
        let endRaise: Int64
        let followsTrack: Bool
        let buildsScissors: Bool
        let easesGrade: Bool
        let buildsDouble: Bool
        let doubleChosen: Bool
        let doubleSide: PlatformTrackSide
        let traces: Bool
        let commandRevision: Int
    }

    let key: Key
    let preview: (preview: NetworkPreview, crossing: [WorldCoordinate])?
    /// Whether the cash paid for it then (``GameSession/affords(_:)``).
    let affordable: Bool?
}

extension GameWorld {
    /// How long a car the platform tool counts in is (decision 227): a
    /// standard car's 20 m with real car lengths, otherwise 16 m.
    public var platformCarLength: Int64 {
        realCarLengths ? Train.realStandardCarLength : Train.carLength
    }
}
