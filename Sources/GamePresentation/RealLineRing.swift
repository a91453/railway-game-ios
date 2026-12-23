import GameCore

// Decision 535 (continued, KLRT): buying a ring, the Kaohsiung Circular
// Light Rail. Its runs go round it both ways (decision 535's ring runs,
// ``LineRun/way``), so it is laid with no ends: a double track all the way
// round, each station with a platform each way and no loop, the track
// closing on itself where it began (the seam, as the reference's
// `close_metro_loops.mjs` closes a metro loop), and its depot beside the
// line, where every train stands overnight.
//
// The pieces: the first track round from the seam to just short of it
// (piece 0), the second beside it (piece 1, the side the depot's wye
// leaves, ``RealLineDepotLayout``), the two short stretches closing each
// track at the seam, the depot's crossovers and the depot.

extension RealLineLaying {
    /// How long the stretch is that closes each track at the seam.
    static let ringSeam = 80 * RealLineAcquisition.metre
    /// The depot's crossovers on a ring: a light rail's short turnouts,
    /// 40 m (the ring's stations lie 300 to 1,000 m apart, and the wye and
    /// its crossovers must fit between two of them).
    static let ringCrossover = 40 * RealLineAcquisition.metre
    /// Decision 612: how far the ring's first track lies off the real
    /// line's drawing, to its right going round: the drawing follows one
    /// of the light rail's two real tracks, the other some 4 m to its
    /// right (OSM, `rail_tracks.json`, the median 4.0 m), and the second
    /// track goes ``HighSpeedDemo/trackOffset`` (5 m) to the first's
    /// left. So each track lies about half a metre off a real one, not
    /// the second 5 m outside both.
    static let ringShift = 4.5 * RealLineAcquisition.metre
    /// Decision 1385: a ring's station whose two tracks stand either side
    /// of one real island platform, on the real tracks: how far its first
    /// track lies off the drawing there (to its right going round, as
    /// ``ringShift``), and how far apart its two tracks stand. The Osaka
    /// Loop Line's at Osaka: its drawing follows the inner track, track 1
    /// on the south side of the island of platforms 1 and 2, and the
    /// outer track, track 2, is on the island's north side, the two
    /// 16.8 m apart across the 13.3 m island (``Map3DOsakaStation``).
    /// Laid as everywhere else round the ring, both stood on the island's
    /// south side: the second about where track 1 is, and the first 5 m
    /// south of it, beside no platform, toward the building south of the
    /// station.
    static func ringIsland(line id: String, station: String) -> (shift: Double, apart: Double)? {
        id == "jrwest:O" && station == "大阪" ? (0.5 * RealLineAcquisition.metre, 16.8 * RealLineAcquisition.metre) : nil
    }
    /// Decision 1385: how far a ring's tracks take to move out to a
    /// station's real island (``ringIsland(line:station:)``) and back, past
    /// its platforms' margin either side: 150 m, the second track's
    /// 15.8 m in all as a third-level loop's 18 m.
    static let ringIslandRamp = 150 * RealLineAcquisition.metre
    /// Decision 612: how high a ring's station on a real bridge stands
    /// over the ground at least: one level, the least clearance over a
    /// crossing (8 m), where the real light rail's Love River bridge at
    /// Zhen'ai Pier is about 7 m (`rail_tracks.json`); not a metro
    /// viaduct's 10 m (``RealLineAcquisition/viaductStation``, 16 m before
    /// decision 1023).
    static let ringRaisedStation = Double(TrackStructure.clearance)

    /// The main track's nodes of a ring's depot (as
    /// ``RealLineDepotLayout/marks(at:ramp:)``, with ``ringCrossover``).
    static func ringDepotMarks(at j: Double) -> [Double] {
        let gap = RealLineDepotLayout.gap, arms = 2 * RealLineDepotLayout.armReach
        return [j - gap - ringCrossover, j - gap, j, j + arms, j + arms + gap, j + arms + gap + ringCrossover]
    }

    /// `runs` with its stops the other way round the ring, from the same
    /// first stop: each run's way turned, its calls as they were.
    static func turned(_ runs: RealLineRuns) -> RealLineRuns {
        guard let first = runs.stops.first else { return runs }
        var turned = runs
        turned.stops = [first] + runs.stops.dropFirst().reversed()
        turned.runs = runs.runs.map { run in
            var run = run
            run.way = run.way.map { $0 == .inner ? .outer : .inner }
            return run
        }
        turned.ring = true
        return turned
    }

    /// The offer of the ring `line`, its stations at `points` (in the
    /// order of its stops): laid round with its depot, or why it cannot be.
    /// Decision 1850: with every depot it has (`depots`, its own where
    /// `nil`): the first one's yard sets which way round it is laid, and
    /// each other may lie on either side. One that finds no room is left
    /// out while the others hold the trains.
    func ringOffer(
        for line: RealBranchLine, runs dataRuns: RealLineRuns, points dataPoints: [WorldVector], raising: StationRaising, depot: Bool,
        depots: [RealLineDepotSite]? = nil, clearingTrack: Bool = false, railways: RealRailways, frame: RealWorldFrame
    ) -> (offer: RealLineOffer, crossesTrack: Bool, laid: RealLineAcquisition?) {
        func refused(_ english: String, _ chinese: String) -> (offer: RealLineOffer, crossesTrack: Bool, laid: RealLineAcquisition?) {
            (RealLineOffer(line: line, acquisition: nil, price: nil, problem: language.text(english, chinese)), false, nil)
        }
        let metre = RealLineAcquisition.metre
        let followRefusal = refused("The real line's track could not be followed here.", "這裡沒辦法沿著真實鐵路鋪軌。")
        // The real line's drawing, closed round.
        guard let drawn = railways.lines.first(where: { $0.lineKey == "\(line.system)|\(line.network)" }), drawn.points.count > 2 else {
            return followRefusal
        }
        var shape = drawn.points.map { WorldVector(frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude)) }
        if let first = shape.first, let last = shape.last, (first - last).length > metre { shape.append(first) }
        // Along the stops' order.
        func along(_ path: WorldPath, _ point: WorldVector) -> Double { path.nearest(point).along }
        var round = WorldPath(shape)
        func forward(_ path: WorldPath, _ a: WorldVector, _ b: WorldVector) -> Bool {
            let difference = along(path, b) - along(path, a)
            let step = difference < 0 ? difference + path.length : difference
            return step < path.length / 2
        }
        guard dataPoints.count > 2 else { return followRefusal }
        if !forward(round, dataPoints[0], dataPoints[1]) { round = WorldPath(shape.reversed()) }
        // The depot's wye leaves the second track, on the left going up
        // the line (``RealLineDepotLayout/lay(_:points:along:at:second:marks:first:length:ground:water:in:)``):
        // where the real depot is on the right, the stops go the other way
        // round. Decision 1798: honour `depotsOnRealTracks` / `laysRealDepots`
        // so ring depots on their real OSM tracks can be laid behind the switch.
        let depotSites = depots ?? (laysRealDepots
            ? RealLineDepotSite.bought(with: line.id, onRealTracks: depotsOnRealTracks, blockSections: world.blockSections)
            : RealLineDepotSite.sites(of: line.id))
        let sites = depot ? depotSites.filter { $0.beyond == nil } : []
        guard !sites.isEmpty else {
            return refused("The line's trains have no room to stand overnight.", "這條線的列車晚上沒有地方停。")
        }
        let sitePoints = sites.map { site in
            [site.junction, site.yard.start, site.yard.end].map {
                WorldVector(frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude))
            }
        }
        // Decision 1798: a traced depot's real tracks.
        let tracedReal: [[WorldVector]?] = sites.map { site in
            site.traced.map { trace in
                trace.nodes.map { WorldVector(frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude)) }
            }
        }
        var runs = dataRuns, points = dataPoints
        do {
            let j = along(round, sitePoints[0][0])
            if (sitePoints[0][1] - round.point(at: j)).dot(round.tangent(at: j).normal) > 0 {
                runs = Self.turned(dataRuns)
                points = [dataPoints[0]] + dataPoints.dropFirst().reversed()
                round = WorldPath(round.points.reversed())
            }
        }
        let count = runs.stops.count
        let stopsAlong = points.map { along(round, $0) }
        // The seam: the middle of the longest stretch between two stops
        // with no depot in it. Decision 1850: none of them, nor the turnout
        // of one's second lead.
        let depotsAlong = sitePoints.map { along(round, $0[0]) } + zip(sites, tracedReal).compactMap { site, real in
            guard let second = site.traced?.secondLeadNodes.first else { return nil }
            return real.map { along(round, $0[second]) }
        }
        func gap(_ index: Int) -> (from: Double, length: Double) {
            let from = stopsAlong[index], to = stopsAlong[(index + 1) % count]
            return (from, to > from ? to - from : to + round.length - from)
        }
        func holdsDepot(_ index: Int) -> Bool {
            let stretch = gap(index)
            return depotsAlong.contains { depotAt in
                let offset = depotAt >= stretch.from ? depotAt - stretch.from : depotAt + round.length - stretch.from
                return offset < stretch.length
            }
        }
        guard let longest = (0..<count).filter({ !holdsDepot($0) }).max(by: { gap($0).length < gap($1).length }) else { return followRefusal }
        let seamMiddle = (gap(longest).from + gap(longest).length / 2).truncatingRemainder(dividingBy: round.length)
        // The line's stops from the first past the seam, in the same order
        // round: its runs keep their stations and their way.
        let firstPast = (longest + 1) % count
        runs.stops = Array(runs.stops[firstPast...] + runs.stops[..<firstPast])
        points = Array(points[firstPast...] + points[..<firstPast])
        let start = seamMiddle + Self.ringSeam / 2
        let rotated = round.points(from: start, to: round.length) + round.points(from: 0, to: start)
        let smoothPath = WorldPath(rotated).smoothed(), smooth = smoothPath.points
        // Decision 612: onto the real tracks, the drawing to its right
        // (``ringShift``); the path closes on itself, so its ends turn
        // with their neighbours across the seam.
        // Decision 1385: nearer the drawing at a station on a real island
        // (``ringIsland(line:station:)``), over its platforms and their
        // margin, and back out over ``ringIslandRamp`` either side.
        let platformLength = line.platformLength(real: world.realCarLengths)
        let heldHalf = Double(platformLength) / 2 + RealWorldDemo.platformMargin
        let held: [(stop: Int, along: Double, shift: Double)] = runs.stops.indices.compactMap { index in
            guard let island = Self.ringIsland(line: line.id, station: runs.stops[index]) else { return nil }
            let at = smoothPath.nearest(points[index]).along, reach = heldHalf + Self.ringIslandRamp
            // Not across the seam, where the path's ends meet.
            guard at > reach, at < smoothPath.length - Self.ringSeam - reach else { return nil }
            return (index, at, island.shift)
        }
        func shift(at along: Double) -> Double {
            for station in held {
                let t = min(1, max(0, (abs(along - station.along) - heldHalf) / Self.ringIslandRamp))
                if t < 1 { return station.shift + (Self.ringShift - station.shift) * t * t * (3 - 2 * t) }
            }
            return Self.ringShift
        }
        let ring = WorldPath(smooth.indices.map { index in
            let before = smooth[index == 0 ? max(0, smooth.count - 2) : index - 1]
            let after = smooth[index == smooth.count - 1 ? min(1, smooth.count - 1) : index + 1]
            return smooth[index] + (after - before).unit.normal * shift(at: smoothPath.distances[index])
        })
        guard ring.length > 4 * Self.ringSeam else { return followRefusal }
        let mainLength = ring.length - Self.ringSeam
        let path = WorldPath(ring.points(from: 0, to: mainLength))
        let seamPath = WorldPath(ring.points(from: mainLength, to: ring.length))
        let pointsAt = points.map { path.nearest($0) }
        guard pointsAt.allSatisfy({ $0.away <= RealLineAcquisition.stationReach }), zip(pointsAt, pointsAt.dropFirst()).allSatisfy({ $0.along < $1.along }) else {
            return refused("The real line's stations are not along its track here.", "真實車站不在這段鐵路上。")
        }
        // STATION-ALIGN-APPLY (decision 1022): each station's platforms
        // along the real ones where OpenStreetMap has them, as a line's
        // (``RealLineAcquisition/alignedStations(_:realEnds:half:length:endReach:gap:)``);
        // round the seam no loop, so an end needs only its platform's room.
        let ringHalf = Double(platformLength) / 2
        let stationsAt = RealLineAcquisition.alignedStations(
            pointsAt,
            realEnds: runs.stops.map { stop in
                guard alignsPlatforms, let ends = railways.platformEnds?.ends(line: line.id, station: stop) else { return nil }
                let first = path.nearest(WorldVector(frame.worldPosition(latitude: ends.first.latitude, longitude: ends.first.longitude)))
                let last = path.nearest(WorldVector(frame.worldPosition(latitude: ends.last.latitude, longitude: ends.last.longitude)))
                guard max(first.away, last.away) <= RealLineAcquisition.realPlatformReach else { return nil }
                return (min(first.along, last.along), max(first.along, last.along))
            },
            half: ringHalf, length: path.length,
            endReach: ringHalf + RealWorldDemo.platformMargin + RealWorldDemo.shortestEdge + metre,
            gap: 2 * (ringHalf + RealWorldDemo.platformMargin)
        )

        // The ground under the way and the depot's, read in on a copy;
        // decision 401, the tiles under it bought with it.
        var draft = world.pricingCopy()
        let step = 32 * metre, side = 16 * metre
        let samples = ([ring] + sitePoints.map { WorldPath($0) }).flatMap { way in
            (0...Int(way.length / step)).flatMap { index -> [PlanPoint] in
                let point = way.point(at: Double(index) * step)
                return [(-side, -side), (-side, side), (side, -side), (side, side)].map { dx, dy in WorldVector(x: point.x + dx, y: point.y + dy).plan }
            }
        }
        let cars = line.cars
        // Decision 621: a strip yard's ground, along the line from its wye.
        // Decision 1798: a traced depot's ground, along every real berth way.
        let yardSamples = sites.indices.flatMap { index -> [PlanPoint] in
            let site = sites[index], sitePoints = sitePoints[index]
            if let trace = site.traced, let real = tracedReal[index] {
                return RealLineDepotLayout.Traced.groundSamples(of: trace, real: real, step: step)
            }
            if site.strip != nil {
                let leads = path.nearest(sitePoints[0]).along
                return RealLineDepotLayout.Strip.groundSamples(
                    along: path, at: leads, side: (sitePoints[1] - path.point(at: leads)).dot(path.tangent(at: leads).normal) >= 0 ? 1 : -1,
                    site: site, length: platformLength, back: 50 * metre, step: step
                )
            }
            return RealLineDepotLayout.groundSamples(of: sitePoints, site: site, length: platformLength, back: 50 * metre, step: step)
        }
        var tiles: [MapTile] = []
        if let expansion = world.mapExpansion {
            let wanted = Set((samples + yardSamples).map { MapExpansion.tile(at: $0) }).filter { world.isOnMap($0) && !expansion.owns($0) }
            guard let order = RealLineAcquisition.buyingOrder(of: wanted, owned: expansion.owned) else {
                return refused(
                    "The land this line crosses does not touch yours. Use Expand Map to buy up to the line first, then buy it.",
                    "這條線經過的地和你的地不相連。先用「擴建地圖」買到這條線旁邊，再收購。"
                )
            }
            if landCheckOnly { return (RealLineOffer(line: line, acquisition: nil, price: nil, problem: nil), false, nil) }
            tiles = order
            for tile in tiles {
                try? draft.buyMapTile(tile, passingMilestone: true)
            }
            if !tiles.isEmpty {
                GameSession.readLand(roundStationsOf: &draft, population: population, places: places, water: self.water, coverage: coverage)
            }
        }
        try? draft.readGround(under: samples + yardSamples, from: heights)
        let mapped = draft.ground.isMapped
        let planning = draft
        func ground(_ point: WorldVector) -> Double {
            Double(planning.groundHeight(at: point.plan) ?? 0)
        }
        func water(_ point: WorldVector) -> Bool {
            guard mapped else { return false }
            let plan = point.plan
            return planning.terrain.isWater(row: Int(plan.y / Land.cellLength), column: Int(plan.x / Land.cellLength))
        }

        // Each station level, a platform each way, no loop.
        let half = Double(platformLength) / 2
        var forced = [0, path.length]
        var zones: [ClosedRange<Double>] = []
        var spans: [ClosedRange<Double>] = []
        var levels: [TrackRise.Level] = []
        var storeyLevels: [TrackRise.Level] = []
        // Decision 1385: the stations on a real island, each with its
        // platforms' span and how far apart its tracks stand there.
        var wantedIslands: [(stop: Int, span: ClosedRange<Double>, apart: Double)] = []
        let carried = railways.structures?.stretches(along: path, frame: frame, system: line.system) ?? []
        func sameName(_ index: Int) -> StationID? {
            let real = railways.stations.first { $0.id == "\(line.system)|\(runs.stops[index])" }
            let names = Set([runs.stops[index], real?.name(in: language)].compactMap { $0 })
            return world.stations
                .filter { !$0.isDepot && names.contains($0.name) && (WorldVector($0.location) - points[index]).length <= RealLineAcquisition.junctionReach }
                .min { (WorldVector($0.location) - points[index]).length < (WorldVector($1.location) - points[index]).length }?.id
        }
        for index in 0..<count {
            let at = stationsAt[index].along
            let zone = (at - half)...(at + half)
            zones.append(zone)
            let span = (zone.lowerBound - RealWorldDemo.platformMargin)...(zone.upperBound + RealWorldDemo.platformMargin)
            spans.append(span)
            forced += [span.lowerBound, span.upperBound]
            if let island = Self.ringIsland(line: line.id, station: runs.stops[index]), held.contains(where: { $0.stop == index }) {
                wantedIslands.append((index, span, island.apart))
            }
            let height = ground(path.point(at: at))
            if line.id == "jrwest:O", let traces,
               let storey = storey(of: line, at: runs.stops[index], railways: railways, frame: frame, traces: traces),
               storey.level == .elevated {
                let level = storey.levelTrack(span, along: path, ground: ground, fallback: height)
                levels.append(level)
                storeyLevels.append(level)
                continue
            }
            let raised = switch raising {
            case .none: false
            case .viaducts, .viaductsAndShared:
                (raising == .viaductsAndShared && sameName(index) != nil) || RealLineAcquisition.isRaised(
                    at: at, before: index > 0 ? stationsAt[index - 1].along : nil,
                    after: index < count - 1 ? stationsAt[index + 1].along : nil, carried: carried
                )
            }
            let raisedHeight = line.tier == .metro ? RealLineAcquisition.viaductStation : Self.ringRaisedStation
            let low = raised ? height + raisedHeight : height - RealWorldDemo.stationReach
            levels.append(TrackRise.Level(span, from: low, to: low + 2 * RealWorldDemo.stationReach))
        }
        guard let firstSpan = spans.first, let lastSpan = spans.last,
              firstSpan.lowerBound > RealWorldDemo.shortestEdge, lastSpan.upperBound < path.length - RealWorldDemo.shortestEdge else {
            return refused("The real line's stations are not along its track here.", "真實車站不在這段鐵路上。")
        }
        // Each depot's turnout / wye and crossovers, clear of the stations
        // and (decision 1850) of the depots before it: its place, its nodes
        // on the main track, the stretches they take, whether it leaves the
        // first track (its yard on that side), and where its second lead
        // leaves.
        var placed: [(site: Int, j: Double, marks: [Double], reaches: [ClosedRange<Double>], onFirst: Bool, second: RealLineDepotLayout.SecondTurnout?)] = []
        func isFree(_ reach: ClosedRange<Double>) -> Bool {
            reach.lowerBound > RealWorldDemo.shortestEdge && reach.upperBound < path.length - RealWorldDemo.shortestEdge
                && !spans.contains { $0.overlaps(reach) } && !placed.contains { $0.reaches.contains { $0.overlaps(reach) } }
        }
        for (index, site) in sites.enumerated() {
            if let trace = site.traced, let real = tracedReal[index], let root = trace.berths.first?.nodes.first {
                // Decision 1798: a traced ring depot uses one real turnout at `j`
                // off the second track plus two `ringCrossover` crossovers. Where
                // the station right beside the real turnout leaves less than
                // `gap + ringCrossover` on one side, slide that crossover just
                // past that station's span while keeping the turnout at the real
                // OSM node.
                let gap = RealLineDepotLayout.gap
                let ramp = site.crossoverRamp ?? Self.ringCrossover
                let j = path.nearest(real[root]).along
                guard j > RealWorldDemo.shortestEdge, j < path.length - RealWorldDemo.shortestEdge,
                      !spans.contains(where: { ($0.lowerBound - gap)...($0.upperBound + gap) ~= j }),
                      let bearing = RealLineDepotLayout.Traced.bearing(of: trace.berths[0].nodes.map { real[$0] }, along: path) else { continue }
                var before = (j - gap - ramp)...(j - gap)
                for _ in 0..<4 {
                    guard let hit = spans.first(where: { $0.overlaps(before) }) else { break }
                    before = (hit.lowerBound - gap - ramp)...(hit.lowerBound - gap)
                }
                var after = (j + gap)...(j + gap + ramp)
                for _ in 0..<4 {
                    guard let hit = spans.first(where: { $0.overlaps(after) }) else { break }
                    after = (hit.upperBound + gap)...(hit.upperBound + gap + ramp)
                }
                let reaches = [before, (j - gap)...(j + gap), after]
                guard isFree(before), isFree(after), isFree(reaches[1]) else { continue }
                let second = !laysSecondLeads ? nil : RealLineDepotLayout.secondTurnout(
                    of: trace, real: real, along: path, first: (j, bearing.side > 0), ramp: ramp, stations: spans, isDouble: { _ in true },
                    isClear: { reach in isFree(reach) && !reaches.contains { $0.overlaps(reach) } }
                )
                placed.append((
                    index, j, [before.lowerBound, before.upperBound, j, after.lowerBound, after.upperBound], reaches + (second.map { [$0.reach] } ?? []),
                    bearing.side > 0, second
                ))
            } else {
                let at = path.nearest(sitePoints[index][0]).along
                let ringMarks = Self.ringDepotMarks(at: at)
                let reach = ringMarks[0]...ringMarks[ringMarks.count - 1]
                let onFirst = (sitePoints[index][1] - path.point(at: at)).dot(path.tangent(at: at).normal) >= 0
                // A strip yard is laid beside the second track only.
                guard isFree(reach), !onFirst || site.strip == nil && index > 0 else { continue }
                placed.append((index, at, ringMarks, [reach], onFirst, nil))
            }
        }
        guard !placed.isEmpty else {
            return refused("The line's depot does not fit here.", "這條線的機廠放不下。")
        }
        let depotReaches = placed.flatMap(\.reaches)
        forced += placed.flatMap { $0.marks + ($0.second?.marks ?? []) }
        // Decision 1385: the second track out round each real island and
        // back, where the way out and back is clear of the next stations
        // and of the depot's crossovers; a node of the first track where
        // it leaves its 5 m and where it is back.
        let islands: [(a: Double, low: Double, high: Double, b: Double, apart: Double)] = wantedIslands.compactMap { island in
            let a = island.span.lowerBound - Self.ringIslandRamp, b = island.span.upperBound + Self.ringIslandRamp
            guard a > RealWorldDemo.shortestEdge, b < path.length - RealWorldDemo.shortestEdge,
                  !depotReaches.contains(where: { (a...b).overlaps($0) }),
                  !spans.indices.contains(where: { $0 != island.stop && spans[$0].overlaps(a...b) }) else { return nil }
            return (a, island.span.lowerBound, island.span.upperBound, b, island.apart)
        }
        forced += islands.flatMap { [$0.a, $0.b] }
        let climbRefusal = refused(
            "The track cannot climb along this line within the steepest grade.",
            "沿這條線的高低差超過遊戲的坡度上限，鋪不上去。"
        )
        func solveSeam(for rise: TrackRise) -> TrackRise? {
            TrackRise(
                path: seamPath, ground: ground, water: water,
                levels: [TrackRise.Level(0...0, at: Double(rise.node(at: path.length))), TrackRise.Level(seamPath.length...seamPath.length, at: Double(rise.node(at: 0)))],
                grade: line.rulingGrade
            )
        }
        func solveClosed(levels: [TrackRise.Level]) -> (rise: TrackRise, seam: TrackRise)? {
            guard let open = TrackRise(
                path: path, ground: ground, water: water, levels: levels, grade: line.rulingGrade, carried: carried, slack: line.stationSlack
            ) else { return nil }
            if let seam = solveSeam(for: open) { return (open, seam) }
            // Decision 1300: `path` is solved open, so a viaduct transition across
            // the seam can leave its two ends further apart in height than the
            // 80 m seam can climb at `rulingGrade`. Tie both ends of `path` to
            // one height (trying the higher first so water/viaduct clearance holds)
            // and re-solve when the open solution does not close across the seam.
            let startHeight = Double(open.node(at: 0)), endHeight = Double(open.node(at: path.length))
            for height in [max(startHeight, endHeight), (startHeight + endHeight) / 2, min(startHeight, endHeight)] {
                let tied = levels + [
                    TrackRise.Level(0...0, at: height),
                    TrackRise.Level(path.length...path.length, at: height),
                ]
                if let closed = TrackRise(
                    path: path, ground: ground, water: water, levels: tied, grade: line.rulingGrade, carried: carried, slack: line.stationSlack
                ), let seam = solveSeam(for: closed) {
                    return (closed, seam)
                }
            }
            return nil
        }
        guard var (rise, seamRise) = solveClosed(levels: levels) else { return climbRefusal }
        // Decision 1300: as non-ring lines do (decision 552), when a ring
        // crosses an existing track of the company's (e.g. Hankyu's run-on or
        // JR West near Osaka), clear over or under it on the retry pass.
        if clearingTrack {
            // At a declared interchange the levels already provide the
            // required clearance. Only other crossings need extra margin.
            let crossings = RealLineLaying.crossingLevels(
                of: world.network, along: path, rise: rise, ground: grades(line) ? ground : nil
            ).filter { crossing in
                !storeyLevels.contains {
                    $0.range.contains(crossing.range.lowerBound)
                        && $0.low >= crossing.low - Self.crossingMargin && $0.high <= crossing.high + Self.crossingMargin
                }
            }
            guard !crossings.isEmpty, let clear = solveClosed(levels: levels + crossings) else { return climbRefusal }
            (rise, seamRise) = clear
        }
        let main = RealWorldDemo.TrackPlan(path, forced: forced, avoiding: zones, rise: rise, structure: .automatic)
        // The second track beside the first all the way round, on its
        // left going up the line.
        let offset = -HighSpeedDemo.trackOffset
        // Decision 1385: out to the far side of a real island's platform
        // round its station, eased as a line's second track is round an
        // island station (decision 748).
        func beside(_ distance: Double) -> Double {
            for island in islands where distance > island.a && distance < island.b {
                let t = min(1, max(0, min(distance - island.a, island.b - distance) / (island.low - island.a)))
                return offset - (island.apart - HighSpeedDemo.trackOffset) * t * t * (3 - 2 * t)
            }
            return offset
        }
        let second = RealWorldDemo.TrackPlan(beside: main, at: Array(main.nodes.indices), offsets: main.distances.map(beside), following: true)
        let lastNode = main.nodes.count - 1
        let seam = RealWorldDemo.TrackPlan(
            seamPath, forced: [0, seamPath.length], avoiding: [], close: [0...seamPath.length], start: main.nodes[lastNode], end: main.nodes[0],
            rise: seamRise, structure: .automatic
        )
        let seamBeside = RealWorldDemo.TrackPlan(beside: seam, at: Array(seam.nodes.indices), offsets: seam.nodes.map { _ in offset }, following: true)
        var plans: [(plan: RealWorldDemo.TrackPlan, start: RealLineAcquisition.NodeAt?, end: RealLineAcquisition.NodeAt?, together: Bool)] = [
            (main, nil, nil, false),
            (second, nil, nil, true),
            (seam, RealLineAcquisition.NodeAt(piece: 0, node: lastNode), RealLineAcquisition.NodeAt(piece: 0, node: 0), true),
            (seamBeside, RealLineAcquisition.NodeAt(piece: 1, node: lastNode), RealLineAcquisition.NodeAt(piece: 1, node: 0), true),
        ]
        // The crossovers either side of the wye / traced turnout, as on a line
        // with ends (decision 479): onto the second track before it, off it after.
        let node = { (distance: Double) in main.distances.firstIndex { abs($0 - distance) < 1 } }
        let depotNodes = placed.map { $0.marks.compactMap(node) }
        guard zip(placed, depotNodes).allSatisfy({ $0.marks.count == $1.count }) else {
            return refused("The line's depot does not fit here.", "這條線的機廠放不下。")
        }
        for (depot, nodes) in zip(placed, depotNodes) {
            let afterIndex = sites[depot.site].traced != nil ? 3 : 4
            // Decision 1850: off the first track, the crossovers take a
            // train on the second over to it before the turnout and back
            // after (decision 829's).
            let own = depot.onFirst ? 0 : 1, offsets = depot.onFirst ? [offset, 0] : [0, offset]
            plans.append((
                RealWorldDemo.TrackPlan(beside: main, at: [nodes[0], nodes[1]], offsets: offsets),
                RealLineAcquisition.NodeAt(piece: 1 - own, node: nodes[0]), RealLineAcquisition.NodeAt(piece: own, node: nodes[1]), true
            ))
            plans.append((
                RealWorldDemo.TrackPlan(beside: main, at: [nodes[afterIndex], nodes[afterIndex + 1]], offsets: offsets.reversed()),
                RealLineAcquisition.NodeAt(piece: own, node: nodes[afterIndex]), RealLineAcquisition.NodeAt(piece: 1 - own, node: nodes[afterIndex + 1]), true
            ))
        }
        var pieces = plans.map { entry in
            let plan = entry.plan
            let nodes = plan.nodes.indices.map { WorldCoordinate(x: plan.nodes[$0].point.x, y: plan.nodes[$0].point.y, z: plan.heights[$0]) }
            let ground = plan.curves.indices.flatMap { index -> [PlanPoint] in
                let surveyed = TrackGeometry(from: nodes[index], to: nodes[index + 1], curve: plan.curves[index]).map(NetworkBuilding.groundCover(of:)) ?? []
                return [nodes[index].plan, nodes[index + 1].plan] + surveyed
            }
            return RealLineAcquisition.Piece(
                nodes: nodes, start: entry.start, end: entry.end, curves: plan.curves, distances: plan.distances, structure: plan.structure,
                together: entry.together, ground: ground
            )
        }
        func lineHeight(_ along: Double) -> Double {
            guard let next = main.distances.firstIndex(where: { $0 > along }), next > 0 else {
                return Double(main.heights[along <= 0 ? 0 : main.heights.count - 1])
            }
            let a = main.distances[next - 1], b = main.distances[next]
            return Double(main.heights[next - 1]) + Double(main.heights[next] - main.heights[next - 1]) * (along - a) / (b - a)
        }
        // The second track has a node beside each of the first's.
        func lineNode(_ node: Int, onFirst: Bool) -> RealLineDepotLayout.LineNode {
            let plan = onFirst ? main : second
            return (
                RealLineAcquisition.NodeAt(piece: onFirst ? 0 : 1, node: node), WorldVector(plan.nodes[node].point), plan.heights[node],
                plan.nodes[node].direction.unit
            )
        }
        var depotsLaid: [(depot: RealLineAcquisition.Depot, j: Double)] = []
        for (at, nodes) in zip(placed, depotNodes) {
            let site = sites[at.site], marks = nodes.map { (main: $0, second: $0) }
            let laid: (pieces: [RealLineAcquisition.Piece], depot: RealLineAcquisition.Depot)?
            if let trace = site.traced, let real = tracedReal[at.site] {
                laid = RealLineDepotLayout.lay(
                    site, traced: trace, real: real, along: path, at: at.j, from: lineNode(nodes[2], onFirst: at.onFirst), lineHeight: lineHeight,
                    grade: line.depotLeadGrade, first: pieces.count, length: platformLength, tandem: site.tandem,
                    second: at.second?.track { along, onFirst in node(along).map { lineNode($0, onFirst: onFirst) } },
                    others: RealLineDepotLayout.OtherTracks(of: world.network, round: real, besides: Set(world.trackLeft(by: line.id))),
                    ground: ground, in: language
                )
            } else if site.strip != nil {
                laid = RealLineDepotLayout.strip(
                    site, along: path, at: at.j, second: second, marks: marks, first: pieces.count, length: platformLength, ground: ground, in: language
                )
            } else {
                laid = RealLineDepotLayout.lay(
                    site, points: sitePoints[at.site], along: path, at: at.j, second: at.onFirst ? main : second, onFirst: at.onFirst, marks: marks,
                    first: pieces.count, length: platformLength, ground: ground, water: water, in: language
                )
            }
            guard let laid else { continue }
            pieces += laid.pieces
            depotsLaid.append((laid.depot, at.j))
        }
        guard let firstDepot = depotsLaid.first?.depot else {
            return refused("The line's depot does not fit here.", "這條線的機廠放不下。")
        }

        let stops = runs.stops.enumerated().map { index, name in
            let at = path.point(at: stationsAt[index].along).plan
            let real = railways.stations.first { $0.id == "\(line.system)|\(name)" }
            return RealLineAcquisition.Stop(
                name: real?.name(in: language) ?? name, at: at, existing: sameName(index),
                demand: GameSession.newStationDemand(at: at, in: world, population: population, places: places)
            )
        }
        // Each stop's platforms, the first track's first.
        let platforms = zones.indices.flatMap { stop in
            [0, 1].map { piece in
                RealLineAcquisition.Platform(stop: stop, at: RealLineAcquisition.PieceAt(piece: piece, distance: zones[stop].lowerBound), length: platformLength)
            }
        }
        // Every train in the depot overnight (supporting tandem slots on traced depots).
        let trainLength = Int64(max(0, cars - 1)) * Train.carPitch(of: line.trainType, real: world.realCarLengths)
        // Decision 1850: with more than one, each where the real timetable
        // leaves it for the night, in the depot nearest that station round
        // the ring, the next nearest once that is full.
        var depotRooms = depotsLaid.map { $0.depot.berths(train: trainLength) }
        var berths: [(at: RealLineAcquisition.PieceAt, slot: Int?)] = []
        for (name, overnight) in runs.overnight.sorted(by: { $0.key < $1.key }) {
            let at = runs.stops.firstIndex(of: name).map { stationsAt[$0].along }
            func away(_ depot: Int) -> Double {
                guard let at else { return 0 }
                let along = abs(depotsLaid[depot].j - at)
                return min(along, ring.length - along)
            }
            let nearest = depotsLaid.indices.sorted { (away($0), $0) < (away($1), $1) }
            for _ in 0..<overnight {
                guard let depot = nearest.first(where: { !depotRooms[$0].isEmpty }) else {
                    return refused("The line's trains have no room to stand overnight.", "這條線的列車晚上沒有地方停。")
                }
                let berth = depotRooms[depot].removeFirst()
                berths.append((berth.at, berth.slot))
            }
        }
        let lineName = line.name(in: language)
        var rawStarts = berths.map { berth -> RealLineAcquisition.Start in
            var start = RealLineAcquisition.Start(name: "", at: berth.at, forward: true)
            start.slot = berth.slot
            return start
        }
        let inTandem = rawStarts.indices.filter { rawStarts[$0].slot != nil }
        for (index, start) in zip(inTandem, inTandem.map { rawStarts[$0] }.enumerated().sorted {
            ($0.element.slot ?? 0, -$0.offset) > ($1.element.slot ?? 0, -$1.offset)
        }.map(\.element)) {
            rawStarts[index] = start
        }
        let starts = rawStarts.enumerated().map { number, start -> RealLineAcquisition.Start in
            var named = RealLineAcquisition.Start(name: RealWorldDemo.trainName(line: lineName, number: number + 1, in: language), at: start.at, forward: start.forward)
            named.slot = start.slot
            return named
        }
        let lineRuns = runs.runs.map { run in
            LineRun(
                from: runs.stops.firstIndex(of: run.calls[0].station) ?? 0,
                to: runs.stops.firstIndex(of: run.calls[run.calls.count - 1].station) ?? 0,
                times: run.calls.map { LineRunTime(arrival: $0.arrival, departure: $0.departure) },
                days: run.days.reduce(0) { $0 | 1 << $1 }, way: run.way
            )
        }
        // Kaohsiung publishes only the whole line's riders a day, not each
        // stop's: each stop counts as a light rail stop with no figure of
        // its own does (``GameSession/transferPoints(of:data:ridership:)``,
        // one point), not as the metro station of the same name beside it
        // (Hamasen's); some 38,000 a day, near the line's real 40,000.
        let riders = Int64(count * GameSession.transferRidersPerPoint)
        let color = railways.lines.first { $0.lineKey == "\(line.system)|\(line.network)" }
            .flatMap { LineColor(rgb: Int($0.palette.color.red) << 16 | Int($0.palette.color.green) << 8 | Int($0.palette.color.blue)) }
        func acquisition(buying tiles: [MapTile]) -> RealLineAcquisition {
            RealLineAcquisition(
                realLine: line.id, pieces: pieces, stops: stops, platforms: platforms, lineName: lineName, color: color, runs: lineRuns,
                trains: starts, cars: cars, trainType: line.trainType, dailyRiders: min(riders, LineAcquisition.maximumDailyRiders),
                tiles: tiles.isEmpty ? nil : tiles, tier: line.tier, depot: firstDepot,
                moreDepots: depotsLaid.count > 1 ? depotsLaid.dropFirst().map(\.depot) : nil, ring: true
            )
        }
        // GameCore's answer and the price, on a funded copy.
        while true {
            let bought = acquisition(buying: tiles)
            var probe = world.pricingCopy()
            do throws(GameError) {
                let price = try build(bought, in: &probe)
                return (RealLineOffer(line: line, acquisition: bought, price: price, problem: nil), false, nil)
            } catch {
                if case .mapTileNotOwned(let tile) = error, let owned = world.mapExpansion?.owned, !tiles.contains(tile) {
                    guard let order = RealLineAcquisition.buyingOrder(of: Set(tiles + [tile]), owned: owned) else {
                        return refused(
                            "The land this line crosses does not touch yours. Use Expand Map to buy up to the line first, then buy it.",
                            "這條線經過的地和你的地不相連。先用「擴建地圖」買到這條線旁邊，再收購。"
                        )
                    }
                    tiles = order
                    continue
                }
                // Decision 1385: too close beside a track the ring also
                // reaches across is cleared over or under it as a crossing
                // is (the run-on past Hankyu's Osaka-Umeda ends between the
                // Osaka Loop Line's two tracks, 3 m from the first).
                let crosses = switch error {
                case .trackConflict: true
                case .trackTooClose: !clearingTrack && !RealLineLaying.crossingLevels(of: world.network, along: path, rise: rise).isEmpty
                default: false
                }
                return (RealLineOffer(line: line, acquisition: nil, price: nil, problem: error.playerMessage(in: language)), crosses, bought)
            }
        }
    }

    /// Decision 535 (continued, KLRT): where a ring's trains stop at each
    /// station, by the line's stops (``build(_:in:recording:)`` lists them
    /// the other way round from the ring as laid, each with its first
    /// track's platform and then its second's): when `keepingRight` is
    /// true (Taiwan's light rail), those going the way the ring was laid
    /// (down the line's stops) stop on the first track and those going the
    /// other way on the second; when false (decision 1300, Japan's Osaka
    /// Loop Line keeping left), the two swap. The leg round from the last
    /// stop to the first, and back, too.
    static func ringRoutePreferences(_ platformsOf: [Int: [TrackPlatform]], stops: Int, keepingRight: Bool = true) -> [LineRoutePreference] {
        var routes: [LineRoutePreference] = []
        let (up, down) = keepingRight ? (1, 0) : (0, 1)
        for (stop, platforms) in platformsOf.sorted(by: { $0.key < $1.key }) where platforms.count > 1 {
            routes.append(LineRoutePreference(from: (stop + stops - 1) % stops, to: stop, platform: platforms[up]))
            routes.append(LineRoutePreference(from: (stop + 1) % stops, to: stop, platform: platforms[down]))
        }
        return routes
    }
}
