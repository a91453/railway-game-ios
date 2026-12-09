import Foundation
import GameCore

// Decision 1149 (ZIGZAG-REVERSE): buying a line that climbs by zigzags,
// the Alishan Forest Railway, Chiayi to Alishan. Its trains run up into a
// dead-end tail at each zigzag (Diyi Fendao, Dier Fendao, Shenmu), stop at
// the station there, and come back out over the turnout onto the next leg,
// as the real ones do; GameCore already turns a train back at a station
// where no way leads on (decision 63).
//
// The pieces: each leg along the real line's drawing, the first from the
// run-on before Chiayi, every other from its zigzag's turnout on the leg
// before (a node of that piece), each but the last running on past its
// zigzag's corner into the tail; then each station's passing loop. All of
// it mountain track (decision 515).

extension RealBranchLine {
    /// Decision 1149: the real lines a line is laid along, end to end,
    /// where it is laid along more than one, and its stops where its
    /// trains turn back at a zigzag.
    struct Zigzags: Sendable {
        /// The real lines it is laid along, end to end, as mountain track
        /// (``RealLineLaying/zigzagOffer(for:zigzags:runs:points:railways:frame:)``);
        /// none (decision 1161) for a line laid as every other is, its way
        /// only folded at its switchbacks (``RealLineLaying/folded(_:at:offset:ramp:)``).
        let lines: [String]
        let stops: Set<String>
        /// Decision 1153: those of ``stops`` that are signal stations, where
        /// the trains turn back and nobody boards (Tateno's upper tail).
        var signals: Set<String> = []
        /// Decision 1159: the end of the line its trains' locomotives stand
        /// toward on the first leg, each turn back swapping which end of
        /// the train leads (``Map3DPushPull``); `nil` for trains drawn
        /// first car first whichever way they run.
        var foot: String? = nil
    }

    /// Decision 1149: the lines laid with zigzags, by ``id``.
    static let zigzags: [String: Zigzags] = [
        // Decision 1153: Diyi Fendao and Dier Fendao are no stations for
        // passengers, only the points where the trains turn back (every
        // timetable passes them, `afr_schedule_dense.json`'s `"stop": false`);
        // Shenmu is the Shenmu line's station.
        "afr:AFR_ALISHAN": Zigzags(lines: ["AFR_MAIN", "AFR_SHENMU"], stops: ["第一分道", "第二分道", "神木"], signals: ["第一分道", "第二分道"],
                                  // Decision 1159: the locomotive at the Chiayi end, pushing up the
                                  // first leg (`afr-push-pull-0913.md`).
                                  foot: "嘉義"),
        // Decision 1161 (TATENO-ZIGZAG): the Hohi Line's switchback at
        // Tateno, its trains reversing at Tateno's platforms and again in
        // the dead end above them, which is no station.
        "jrkyushu:HH": Zigzags(lines: [], stops: ["立野", "立野折返線"], signals: ["立野折返線"]),
    ]

    /// Decision 1149: its zigzags, if it is laid with them.
    var zigzags: Zigzags? { Self.zigzags[id] }
}

extension RealLineLaying {
    /// Decision 1149: the radius of the curve the next leg leaves a
    /// zigzag's turnout on, back the way the train came: the real line's
    /// tightest curves are 40 m.
    static let zigzagRadius = 60 * RealLineAcquisition.metre
    /// Decision 1149: how far a zigzag's turnout stands from its corner
    /// at least, either way.
    static let zigzagLeastLead = 15 * RealLineAcquisition.metre
    /// Decision 1149: how far a zigzag's tail runs on from its turnout
    /// before its station's track begins.
    static let zigzagClear = RealWorldDemo.shortestEdge
    /// Decision 1149: how far a tail, and the line past either end, runs
    /// on past its station's track.
    static let zigzagRunOn = 40 * RealLineAcquisition.metre
    /// Decision 1149: how far either way of a point the drawing's turn
    /// there is measured, and the least turn that is a zigzag (the real
    /// line turns 166° and 134° at its two, a spiral's tightest curve at
    /// most some 60° over 60 m).
    static let zigzagReach = 30 * RealLineAcquisition.metre
    static let zigzagTurn = 2 * Double.pi / 3
    /// Decision 1149: how far either way of a zigzag's station its corner
    /// is looked for along the drawing.
    static let zigzagSearch = 200 * RealLineAcquisition.metre
    /// Decision 1149: how far under the ground the map reads a station
    /// may stand.
    static let zigzagStationDepth = 3 * RealWorldDemo.stationReach
    /// How deep under the highest ground along its platform a station
    /// may stand: a metre short of the deepest cutting (decision 124),
    /// past which its track is in a tunnel; the ground read along it
    /// every ``zigzagGroundStep``.
    static let zigzagDeepestCutting = Double(TrackSectionRules.deepestCutting) - RealLineAcquisition.metre
    static let zigzagGroundStep = 8 * RealLineAcquisition.metre
    /// How much further from the ground than they ask the line's stations
    /// may stand, tried in turn: ``TrackRise/slack`` and one step more.
    /// A leg that climbs at the line's grade all the way from its turnout
    /// to a station already as far down as the last of those has nothing
    /// left to be laid gentler with (Alishan's last, 神木 to 阿里山, on the
    /// whole-Taiwan map: 83.8 m in 1,269 m, the station 0.3 m above the
    /// last step, the gentler laying half a metre under it), and its edges
    /// across the drawing's corners stayed steeper than the grade.
    static let zigzagSlack = TrackRise.slack + [16 * RealWorldDemo.metre]
    /// Decision 1149: how far past the other track a passage where the
    /// line crosses itself may go: no nearer bound than the ground's.
    static let zigzagOpen = 1_000 * RealLineAcquisition.metre

    /// Decision 1149: where `path` crosses `other` in plan (or itself,
    /// `other` nil), by the distance along each: the Alishan line's figure
    /// of eight at Dulishan passes over itself.
    static func zigzagCrossings(of path: WorldPath, with other: WorldPath? = nil) -> [(along: Double, other: Double)] {
        let second = other ?? path
        struct Cell: Hashable { let x: Int; let y: Int }
        let size = 64 * RealLineAcquisition.metre
        func cells(_ a: WorldVector, _ b: WorldVector) -> [Cell] {
            let x0 = Int((min(a.x, b.x) / size).rounded(.down)), x1 = Int((max(a.x, b.x) / size).rounded(.down))
            let y0 = Int((min(a.y, b.y) / size).rounded(.down)), y1 = Int((max(a.y, b.y) / size).rounded(.down))
            return (x0...x1).flatMap { x in (y0...y1).map { Cell(x: x, y: $0) } }
        }
        var grid: [Cell: [Int]] = [:]
        for index in 0..<max(0, second.points.count - 1) {
            for cell in cells(second.points[index], second.points[index + 1]) { grid[cell, default: []].append(index) }
        }
        var found: [(along: Double, other: Double)] = []
        for index in 0..<max(0, path.points.count - 1) {
            let a = path.points[index], b = path.points[index + 1]
            var seen = Set<Int>()
            for cell in cells(a, b) {
                for j in grid[cell] ?? [] where seen.insert(j).inserted {
                    // Itself: only once a pair, and not where it runs on.
                    if other == nil, j <= index + 1 { continue }
                    let c = second.points[j], e = second.points[j + 1]
                    let r = b - a, q = e - c
                    let cross = r.x * q.y - r.y * q.x
                    guard abs(cross) > 1e-9 else { continue }
                    let w = c - a
                    let u = (w.x * q.y - w.y * q.x) / cross, v = (w.x * r.y - w.y * r.x) / cross
                    guard (0..<1).contains(u), (0..<1).contains(v) else { continue }
                    let along = path.distances[index] + u * (path.distances[index + 1] - path.distances[index])
                    let there = second.distances[j] + v * (second.distances[j + 1] - second.distances[j])
                    if other == nil, there - along < 2 * Self.zigzagRunOn { continue }
                    found.append((along, there))
                }
            }
        }
        return found
    }

    /// Decision 1268: the heights a leg is laid at where it crosses
    /// itself (`self`, by the distances along it of the earlier passage
    /// and the later) or a leg laid before it (`legs`, the distance along
    /// this one and the other's height there), when `rise` leaves any of
    /// those passages less than `keep` over or under the other; `nil`
    /// when it leaves none (on the real ground, as a rule).
    ///
    /// Where the leg climbs through its crossings (`rise` higher at the
    /// later passages, or as high: flat ground), it is put in tiers going
    /// up: each later passage at least `keep` over the earlier one, no
    /// passage lower than one before it, and none so much lower than one
    /// after it that the line cannot climb between them within three
    /// quarters of `grade` (the rest for the bends): until nothing
    /// changes. Where it falls, the same going down. A passage over a
    /// leg laid before it is held at least `keep` over it, one under it
    /// at least `keep` under. Each level is exact, its `around` either
    /// way, so no station's slack lets go of it.
    static func zigzagTiers(
        self crossings: [(along: Double, other: Double)], legs: [(along: Double, height: Double)], rise: TrackRise,
        keep: Double, around: Double, grade: Double, length: Double
    ) -> [TrackRise.Level]? {
        let short = keep - RealLineAcquisition.metre / 8
        let clear = crossings.allSatisfy { abs(rise.height(at: $0.other) - rise.height(at: $0.along)) >= short }
            && legs.allSatisfy { abs(rise.height(at: $0.along) - $0.height) >= short }
        guard !clear else { return nil }
        let points = Array(Set(crossings.flatMap { [$0.along, $0.other] } + legs.map(\.along))).sorted()
        var index: [Double: Int] = [:]
        for (number, point) in points.enumerated() { index[point] = number }
        // Worked out going up: heights times `sign`.
        let climbing = crossings.filter { rise.height(at: $0.other) >= rise.height(at: $0.along) }.count * 2 >= crossings.count
        let sign = climbing ? 1.0 : -1.0
        var height = points.map { sign * rise.height(at: $0) }
        let legBounds = legs.map { crossing -> (at: Int, low: Double?, high: Double?) in
            let other = sign * crossing.height, at = index[crossing.along] ?? 0
            return height[at] >= other ? (at, other + keep, nil) : (at, nil, other - keep)
        }
        let climb = grade * 0.75
        for _ in 0..<(2 * points.count + 8) {
            let before = height
            for crossing in crossings {
                guard let a = index[crossing.along], let b = index[crossing.other] else { continue }
                height[b] = max(height[b], height[a] + keep)
            }
            for bound in legBounds {
                if let low = bound.low { height[bound.at] = max(height[bound.at], low) }
            }
            for i in points.indices.dropFirst() {
                height[i] = max(height[i], height[i - 1])
            }
            for i in points.indices {
                for j in points.indices where j > i {
                    height[i] = max(height[i], height[j] - climb * max(0, points[j] - points[i] - 2 * around))
                }
            }
            for bound in legBounds {
                if let high = bound.high { height[bound.at] = min(height[bound.at], high) }
            }
            if height == before { break }
        }
        return points.indices.map { i in
            TrackRise.Level(max(0, points[i] - around)...min(length, points[i] + around), at: sign * height[i])
        }
    }

    /// Decision 1149: the offer of `line`, laid with its zigzags, its
    /// stations at `points` (in the order of its stops): or why it cannot be.
    func zigzagOffer(
        for line: RealBranchLine, zigzags: RealBranchLine.Zigzags, runs: RealLineRuns, points: [WorldVector], railways: RealRailways,
        frame: RealWorldFrame
    ) -> (offer: RealLineOffer, crossesTrack: Bool, laid: RealLineAcquisition?) {
        func refused(_ english: String, _ chinese: String) -> (offer: RealLineOffer, crossesTrack: Bool, laid: RealLineAcquisition?) {
            (RealLineOffer(line: line, acquisition: nil, price: nil, problem: language.text(english, chinese)), false, nil)
        }
        let metre = RealLineAcquisition.metre
        let followRefusal = refused("The real line's track could not be followed here.", "這裡沒辦法沿著真實鐵路鋪軌。")
        let stationRefusal = refused("The real line's stations are not along its track here.", "真實車站不在這段鐵路上。")
        let count = runs.stops.count
        guard count > 1, points.count == count else { return stationRefusal }

        // The real way, its lines end to end from the first stop.
        var drawnPoints: [WorldVector] = []
        // The operator's file's shape where it has one: finer than the
        // map's (the Alishan main line's 6,067 points to 1,580), and the
        // one its stations' distances are measured along.
        let fileKey = RealRailwayOperations.siteSystems.first { $0.value == line.system }?.key
        for name in zigzags.lines {
            let surveyed = fileKey.flatMap { railways.operations?.systems[$0]?.lines.first { $0.id == name }?.shape } ?? []
            let mapped = railways.lines.first { $0.lineKey == "\(line.system)|\(name)" }?.points ?? []
            let coordinates = surveyed.count > 1 ? surveyed : mapped
            guard coordinates.count > 1 else { return followRefusal }
            var shape = coordinates.map { WorldVector(frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude)) }
            let from = drawnPoints.last ?? points[0]
            if let first = shape.first, let last = shape.last, (last - from).length < (first - from).length { shape.reverse() }
            drawnPoints += shape
        }
        let drawn = WorldPath(drawnPoints)
        guard drawn.length > 4 * Self.zigzagRunOn else { return followRefusal }

        // Each stop along it in turn, and each zigzag's corner: where the
        // drawing turns most near its station.
        func nearest(_ point: WorldVector, from start: Double) -> (along: Double, away: Double) {
            var best = (along: start, away: Double.infinity)
            for index in drawn.points.indices.dropLast() where drawn.distances[index + 1] >= start {
                let a = drawn.points[index], b = drawn.points[index + 1], step = b - a
                let squared = step.dot(step)
                var t = squared > 0 ? max(0, min(1, (point - a).dot(step) / squared)) : 0
                let along = drawn.distances[index] + t * (drawn.distances[index + 1] - drawn.distances[index])
                if along < start { t = 0 }
                let away = (a + step * t - point).length
                if away < best.away { best = (max(along, start), away) }
            }
            return best
        }
        func turn(at distance: Double) -> Double {
            let here = drawn.point(at: distance)
            return (here - drawn.point(at: distance - Self.zigzagReach)).angle(to: drawn.point(at: distance + Self.zigzagReach) - here)
        }
        var corners: [Double] = []
        var reversals: [Int] = []
        var stopsAlong: [Double] = []
        var from = 0.0
        for index in 0..<count {
            let near = nearest(points[index], from: from)
            guard near.away <= RealLineAcquisition.stationReach else { return stationRefusal }
            stopsAlong.append(near.along)
            from = near.along
            guard zigzags.stops.contains(runs.stops[index]), index > 0, index < count - 1 else { continue }
            let step = 2 * metre
            let low = max(Self.zigzagReach, near.along - Self.zigzagSearch), high = min(drawn.length - Self.zigzagReach, near.along + Self.zigzagSearch)
            var best = (along: low, turn: 0.0)
            var at = low
            while at <= high {
                let turned = turn(at: at)
                if turned > best.turn { best = (at, turned) }
                at += step
            }
            guard best.turn >= Self.zigzagTurn, best.along > (corners.last ?? 0) + 2 * Self.zigzagSearch else { return followRefusal }
            corners.append(best.along)
            reversals.append(index)
            from = best.along
        }
        let legCount = corners.count + 1

        // How far each station's track reaches either way of it: a light
        // rail's short loops (its trains four short cars).
        let platformLength = line.platformLength(real: world.realCarLengths)
        let half = Double(platformLength) / 2
        let layout = RealLineLayout.lightRail.holding(half: half)
        let loopsAt = runs.stops.map { max(0, (runs.tracks[$0] ?? 1) - 1) }
        guard loopsAt.allSatisfy({ $0 <= 1 }) else {
            return refused("A station of the line has no room for its tracks here.", "這條線有一站放不下它要的股道。")
        }
        let reaches = loopsAt.map { $0 > 0 ? layout.reach(level: 1) : half + RealWorldDemo.platformMargin }

        // Each zigzag: the way in and out of its corner, how sharply the
        // next leg leaves its turnout, and how far the turnout stands from
        // the corner (a curve of ``zigzagRadius`` meeting both).
        struct Zigzag {
            let corner: WorldVector
            let wayIn: WorldVector
            let lead: Double
            let tail: Double
        }
        let zigzagsLaid: [Zigzag] = zip(corners, reversals).map { along, stop in
            let corner = drawn.point(at: along)
            let wayIn = (corner - drawn.point(at: along - Self.zigzagReach)).unit
            let wayOut = (drawn.point(at: along + Self.zigzagReach) - corner).unit
            let angle = wayIn.reversed.angle(to: wayOut)
            let lead = max(Self.zigzagLeastLead, Self.zigzagRadius * tan(angle / 2))
            return Zigzag(corner: corner, wayIn: wayIn, lead: lead, tail: lead + Self.zigzagClear + 2 * reaches[stop] + Self.zigzagRunOn)
        }

        // Each leg's way: along the drawing from its turnout (the first,
        // from the run-on before the first stop) to its zigzag's corner and
        // on into the tail (the last, to the run-on past the last stop).
        let bounds = [0.0] + corners + [drawn.length]
        var paths: [WorldPath] = []
        var turnouts: [Double] = []
        for leg in 0..<legCount {
            var raw = drawn.points(from: bounds[leg], to: bounds[leg + 1])
            if leg == 0 {
                let start = drawn.point(at: 0), way = drawn.tangent(at: 0)
                // As far before the drawing's start as the first stop
                // stands before it too.
                let before = max(0, (start - points[0]).dot(way))
                raw.insert(start - way * (before + reaches[0] + Self.zigzagRunOn + RealWorldDemo.shortestEdge), at: 0)
            }
            if leg < legCount - 1 {
                let zigzag = zigzagsLaid[leg]
                raw.append(zigzag.corner + zigzag.wayIn * zigzag.tail)
            } else {
                let end = drawn.point(at: drawn.length), way = drawn.tangent(at: drawn.length)
                // As far past the drawing's end as the last stop stands
                // past it too (Alishan, on along the yard past the end of
                // the Shenmu line's drawing).
                let beyond = max(0, (points[count - 1] - end).dot(way))
                raw.append(end + way * (beyond + reaches[count - 1] + Self.zigzagRunOn + RealWorldDemo.shortestEdge))
            }
            var path = WorldPath(raw).smoothed()
            if leg > 0 {
                // From the turnout on the leg before, back the way the
                // train came, round onto this leg.
                let before = paths[leg - 1], zigzag = zigzagsLaid[leg - 1]
                let j = turnouts[leg - 1]
                let start = before.point(at: j), way = before.tangent(at: j).reversed
                let end = path.point(at: zigzag.lead), onward = path.tangent(at: zigzag.lead)
                let handle = (end - start).length * 0.4
                let joint = (0...16).map { step -> WorldVector in
                    let t = Double(step) / 16, u = 1 - t
                    let b = start + way * handle, c = end - onward * handle
                    return start * (u * u * u) + b * (3 * u * u * t) + c * (3 * u * t * t) + end * (t * t * t)
                }
                path = WorldPath(joint + path.points(from: zigzag.lead, to: path.length).dropFirst())
            }
            paths.append(path)
            if leg < legCount - 1 {
                turnouts.append(path.nearest(zigzagsLaid[leg].corner).along + zigzagsLaid[leg].lead)
            }
        }

        // Each stop's leg and where along it its station stands: a zigzag's
        // on its tail, past the turnout.
        var legOf: [Int] = []
        var stationsAt: [Double] = []
        do {
            var leg = 0
            for index in 0..<count {
                legOf.append(leg)
                if let zigzag = reversals.firstIndex(of: index) {
                    stationsAt.append(turnouts[zigzag] + Self.zigzagClear + reaches[index])
                    leg += 1
                } else {
                    stationsAt.append(paths[leg].nearest(points[index]).along)
                }
            }
        }
        for index in 0..<count {
            let at = stationsAt[index], path = paths[legOf[index]]
            guard at - reaches[index] > RealWorldDemo.shortestEdge, at + reaches[index] < path.length - RealWorldDemo.shortestEdge else {
                return stationRefusal
            }
        }
        for (index, next) in zip(0..<count, 1..<count) where legOf[index] == legOf[next] {
            guard stationsAt[index] + reaches[index] + RealWorldDemo.shortestEdge < stationsAt[next] - reaches[next] else {
                return refused("A station of the line has no room for its tracks here.", "這條線有一站放不下它要的股道。")
            }
        }

        // The ground under the ways, read in on a copy; decision 401, the
        // tiles under it bought with it.
        var draft = world.pricingCopy()
        let step = 32 * metre, side = 16 * metre
        let samples = paths.flatMap { way in
            (0...Int(way.length / step)).flatMap { index -> [PlanPoint] in
                let point = way.point(at: Double(index) * step)
                return [(-side, -side), (-side, side), (side, -side), (side, side)].map { dx, dy in WorldVector(x: point.x + dx, y: point.y + dy).plan }
            }
        }
        var tiles: [MapTile] = []
        if let expansion = world.mapExpansion {
            let wanted = Set(samples.map { MapExpansion.tile(at: $0) }).filter { world.isOnMap($0) && !expansion.owns($0) }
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
        try? draft.readGround(under: samples, from: heights)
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

        // Each leg laid in turn: its stations level, the first from its
        // turnout's height, every edge no steeper than mountain track may
        // be.
        let climbRefusal = refused(
            "The track cannot climb along this line within the steepest grade.",
            "沿這條線的高低差超過遊戲的坡度上限，鋪不上去。"
        )
        let steepest = Double(TrackProfile.maximumMountainGrade.rise) / Double(TrackProfile.maximumMountainGrade.run)
        var plans: [(plan: RealWorldDemo.TrackPlan, start: RealLineAcquisition.NodeAt?, end: RealLineAcquisition.NodeAt?, together: Bool)] = []
        var zones: [ClosedRange<Double>] = Array(repeating: 0...0, count: count)
        var turnoutNodes: [Int] = []
        var rises: [TrackRise] = []
        for leg in 0..<legCount {
            let path = paths[leg]
            let stops = (0..<count).filter { legOf[$0] == leg && (leg == 0 || $0 != reversals[leg - 1]) }
            var forced = [0, path.length]
            var avoiding: [ClosedRange<Double>] = []
            var close: [ClosedRange<Double>] = []
            var levels: [TrackRise.Level] = []
            if leg > 0, let previous = plans.last?.plan, let node = turnoutNodes.last {
                levels.append(TrackRise.Level(0...0, at: Double(previous.heights[node])))
            }
            for stop in stops {
                let at = stationsAt[stop], reach = reaches[stop]
                zones[stop] = (at - half)...(at + half)
                avoiding.append(zones[stop])
                let isZigzag = reversals.contains(stop)
                let span = isZigzag ? turnouts[leg]...(at + reach) : (at - reach)...(at + reach)
                forced += [span.lowerBound, span.upperBound, at - reach, at + reach]
                if loopsAt[stop] > 0 { close.append((at - reach)...(at + reach)) }
                // Down in a cutting as much as three times as far as a
                // station stands off the ground elsewhere: the ground is
                // read every 64 m, and on a mountainside a station's 64 m
                // stands well above the track's (Alishan's 12 m above).
                let height = ground(path.point(at: at))
                // But no deeper under the highest ground along its platform
                // than a cutting goes (decision 124), where the line can
                // stand as near the ground as any other line's station:
                // deeper, the platform's end is in a tunnel, the ground
                // over it (屏遮那's upper 27 m, 19 m under the hillside).
                let highest = stride(from: zones[stop].lowerBound, through: zones[stop].upperBound, by: Self.zigzagGroundStep)
                    .map { ground(path.point(at: $0)) }.max() ?? height
                let low = max(height - Self.zigzagStationDepth, min(highest - Self.zigzagDeepestCutting, height - RealWorldDemo.stationReach))
                levels.append(TrackRise.Level(span, from: low, to: height + RealWorldDemo.stationReach))
            }
            if leg < legCount - 1 { forced.append(turnouts[leg]) }
            // Where it crosses itself or a leg below, a level clear of the
            // other track (as `crossingLevels` for the world's): over it
            // or under it, whichever the first rise is nearer.
            let selfCrossings = Self.zigzagCrossings(of: path)
            // Not where it leaves the leg before, at the turnout.
            let legCrossings = (0..<leg).flatMap { earlier in
                Self.zigzagCrossings(of: path, with: paths[earlier]).map { (along: $0.along, other: $0.other, leg: earlier) }
            }.filter { $0.leg != leg - 1 || $0.along > 2 * Self.zigzagRunOn }
            let keep = Double(TrackStructure.clearance) + Self.crossingMargin, around = Self.crossingReach
            let legLevels = levels
            func layLeg(_ given: [TrackRise.Level], splitting: Bool) -> (plan: RealWorldDemo.TrackPlan, rise: TrackRise)? {
                var levels = given
                var crossed = !splitting
                var gentler: [(range: ClosedRange<Double>, share: Double)] = []
                var laid: RealWorldDemo.TrackPlan?
                var laidRise: TrackRise?
                for _ in 0...(RealLineAcquisition.gradeRelays + 1) {
                    guard let rise = TrackRise(path: path, ground: ground, water: water, levels: levels, grade: line.rulingGrade, slack: Self.zigzagSlack, gentler: gentler) else {
                        break
                    }
                    if !crossed {
                        crossed = true
                        func clear(_ along: Double, of other: Double, over: Bool) -> TrackRise.Level {
                            let range = max(0, along - around)...min(path.length, along + around)
                            // Open the far way: a passage held within a few
                            // tens of metres of the other would hold the line
                            // up out of the station before it (Zhangnaoliao's).
                            return over
                                ? TrackRise.Level(range, from: other + keep, to: other + keep + Self.zigzagOpen)
                                : TrackRise.Level(range, from: other - keep - Self.zigzagOpen, to: other - keep)
                        }
                        for crossing in selfCrossings {
                            // The later passage over the earlier one where the
                            // line climbs, under it where it falls, the two
                            // split about the middle of their heights.
                            let low = rise.height(at: crossing.along), high = rise.height(at: crossing.other)
                            let middle = (low + high) / 2, climbs = high >= low
                            levels.append(clear(crossing.along, of: middle + (climbs ? keep / 2 : -keep / 2) , over: !climbs))
                            levels.append(clear(crossing.other, of: middle - (climbs ? keep / 2 : -keep / 2), over: climbs))
                        }
                        for crossing in legCrossings {
                            let other = rises[crossing.leg].height(at: crossing.other)
                            levels.append(clear(crossing.along, of: other, over: rise.height(at: crossing.along) >= other))
                        }
                        continue
                    }
                    let start: (point: PlanPoint, direction: WorldVector)? = leg > 0
                        ? plans[leg - 1].plan.node(at: turnouts[leg - 1]).map { ($0.point, $0.direction.reversed) } : nil
                    let plan = RealWorldDemo.TrackPlan(path, forced: forced, avoiding: avoiding, close: close, start: start, rise: rise, structure: .automatic)
                    // Mountain track's cap refuses the line; its own ruling
                    // grade is kept to as TRACK-GRADE-CAP does for every other
                    // line (decision 1045): an edge cuts across the drawing's
                    // corners and is steeper than the path it was risen along
                    // (Alishan's 194 edges at 66.1–66.7 in 1000 on its 66), so
                    // the stretch is laid again gentler, and where that no
                    // longer fits, the last laying within the cap stands.
                    if RealLineAcquisition.steeperThan(steepest - 0.002, plan).isEmpty {
                        laid = plan
                        laidRise = rise
                    }
                    let steep = RealLineAcquisition.steeperThan(min(steepest - 0.002, line.rulingGrade), plan)
                    guard !steep.isEmpty else { break }
                    gentler += steep
                }
                return laid.flatMap { plan in laidRise.map { (plan, $0) } }
            }
            var result = layLeg(legLevels, splitting: !(selfCrossings.isEmpty && legCrossings.isEmpty))
            // Decision 1268: on flat ground every track starts level at
            // 0 m, so the split above, about the middle of two passages'
            // heights, asks a spiral's three tiers (Dulishan's, which
            // crosses itself ten times) for heights a few metres apart,
            // which the stations' slack lets go of: the line was laid
            // level through its own crossings and refused. Where a
            // passage is not yet clear of the one it crosses, the
            // passages are put in tiers instead, each at least `keep`
            // over (or under) the one it crosses, the others near them
            // within the grade, and laid at those heights exactly.
            if let rise = result?.rise,
               let tiers = Self.zigzagTiers(
                   self: selfCrossings, legs: legCrossings.map { ($0.along, rises[$0.leg].height(at: $0.other)) }, rise: rise,
                   keep: keep, around: around, grade: line.rulingGrade, length: path.length
               ) {
                result = layLeg(legLevels + tiers, splitting: false) ?? result
            }
            let laid = result?.plan, laidRise = result?.rise
            guard let plan = laid else { return climbRefusal }
            if leg < legCount - 1 {
                guard let node = plan.distances.firstIndex(where: { abs($0 - turnouts[leg]) < 1 }) else { return followRefusal }
                turnoutNodes.append(node)
            }
            let start = leg > 0 ? RealLineAcquisition.NodeAt(piece: leg - 1, node: turnoutNodes[leg - 1]) : nil
            plans.append((plan, start, nil, false))
            if let laidRise { rises.append(laidRise) }
        }

        // Each station's passing loop, on the right going up the line.
        var platformsAt: [(stop: Int, piece: Int, zone: ClosedRange<Double>)] = (0..<count).map { ($0, legOf[$0], zones[$0]) }
        for stop in 0..<count where loopsAt[stop] > 0 {
            let leg = legOf[stop], main = plans[leg].plan, at = stationsAt[stop], reach = reaches[stop]
            let loopPath = paths[leg].offset(from: at - reach, to: at + reach, by: layout.loopOffset, ramp: layout.ramp(level: 1))
            let height = Double(main.heights[main.distances.firstIndex { abs($0 - (at - reach)) < 1 } ?? 0])
            guard let loopRise = TrackRise(path: loopPath, ground: ground, water: water, levels: [TrackRise.Level(0...loopPath.length, at: height)]),
                  let startNode = main.node(at: at - reach), let endNode = main.node(at: at + reach),
                  let a = main.distances.firstIndex(where: { abs($0 - (at - reach)) < 1 }),
                  let b = main.distances.firstIndex(where: { abs($0 - (at + reach)) < 1 })
            else {
                return refused("A passing loop does not fit here.", "這裡放不下待避線。")
            }
            let middle = loopPath.length / 2
            let zone = (middle - half)...(middle + half)
            plans.append((
                RealWorldDemo.TrackPlan(
                    loopPath, forced: [0, loopPath.length], avoiding: [zone], close: [0...loopPath.length], start: startNode, end: endNode,
                    rise: loopRise, structure: .automatic
                ),
                RealLineAcquisition.NodeAt(piece: leg, node: a), RealLineAcquisition.NodeAt(piece: leg, node: b), true
            ))
            platformsAt.append((stop, plans.count - 1, zone))
        }
        let pieces = plans.map { entry in
            let plan = entry.plan
            let nodes = plan.nodes.indices.map { WorldCoordinate(x: plan.nodes[$0].point.x, y: plan.nodes[$0].point.y, z: plan.heights[$0]) }
            let ground = plan.curves.indices.flatMap { index -> [PlanPoint] in
                let surveyed = TrackGeometry(from: nodes[index], to: nodes[index + 1], curve: plan.curves[index]).map(NetworkBuilding.groundCover(of:)) ?? []
                return [nodes[index].plan, nodes[index + 1].plan] + surveyed
            }
            var piece = RealLineAcquisition.Piece(
                nodes: nodes, start: entry.start, end: entry.end, curves: plan.curves, distances: plan.distances, structure: plan.structure,
                together: entry.together, ground: ground
            )
            piece.mountain = true
            return piece
        }

        // The stations, the company's own where it has one by the name.
        func sameName(_ index: Int) -> StationID? {
            let real = railways.stations.first { $0.id == "\(line.system)|\(runs.stops[index])" }
            let names = Set([runs.stops[index], real?.name(in: language)].compactMap { $0 })
            return world.stations
                .filter { !$0.isDepot && names.contains($0.name) && (WorldVector($0.location) - points[index]).length <= RealLineAcquisition.junctionReach }
                .min { (WorldVector($0.location) - points[index]).length < (WorldVector($1.location) - points[index]).length }?.id
        }
        let stops = runs.stops.enumerated().map { index, name in
            let at = paths[legOf[index]].point(at: stationsAt[index]).plan
            let real = railways.stations.first { $0.id == "\(line.system)|\(name)" }
            // Decision 1153: a signal station is always the line's own.
            let signal = zigzags.signals.contains(name)
            return RealLineAcquisition.Stop(
                name: real?.name(in: language) ?? name, at: at, existing: signal ? nil : sameName(index),
                demand: GameSession.newStationDemand(at: at, in: world, population: population, places: places), signal: signal ? true : nil
            )
        }
        let platforms = platformsAt.map {
            RealLineAcquisition.Platform(stop: $0.stop, at: RealLineAcquisition.PieceAt(piece: $0.piece, distance: $0.zone.lowerBound), length: platformLength)
        }

        // The trains where the real ones stand at midnight, one to a track,
        // each facing up the line but at the terminal.
        var starts: [RealLineAcquisition.Start] = []
        let lineName = line.name(in: language)
        for (name, overnight) in runs.overnight.sorted(by: { $0.key < $1.key }) {
            guard let stop = runs.stops.firstIndex(of: name) else { continue }
            let tracks = platformsAt.filter { $0.stop == stop }
            guard overnight <= tracks.count else {
                return refused("The line's trains have no room to stand overnight.", "這條線的列車晚上沒有地方停。")
            }
            for track in tracks.prefix(overnight) {
                starts.append(RealLineAcquisition.Start(
                    name: RealWorldDemo.trainName(line: lineName, number: starts.count + 1, in: language),
                    at: RealLineAcquisition.PieceAt(piece: track.piece, distance: track.zone.lowerBound), forward: stop < count - 1
                ))
            }
        }
        let lineRuns = runs.runs.map { $0.lineRun(stops: runs.stops) }
        let riders = (line.paysForFirstStop ? runs.stops[...] : runs.stops.dropFirst()).reduce(Int64(0)) { total, name in
            guard !zigzags.signals.contains(name), let real = railways.stations.first(where: { $0.id == "\(line.system)|\(name)" }) else { return total }
            return total + Int64(railways.ridership?.riders(of: real, data: railways.stationData) ?? 0)
        }
        let color = zigzags.lines.first.flatMap { name in railways.lines.first { $0.lineKey == "\(line.system)|\(name)" } }
            .flatMap { LineColor(rgb: Int($0.palette.color.red) << 16 | Int($0.palette.color.green) << 8 | Int($0.palette.color.blue)) }
        func acquisition(buying tiles: [MapTile]) -> RealLineAcquisition {
            RealLineAcquisition(
                realLine: line.id, pieces: pieces, stops: stops, platforms: platforms, lineName: lineName, color: color, runs: lineRuns,
                trains: starts, cars: line.cars, trainType: line.trainType, dailyRiders: min(riders, LineAcquisition.maximumDailyRiders),
                tiles: tiles.isEmpty ? nil : tiles, tier: line.tier == .branch ? nil : line.tier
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
                let crosses = if case .trackConflict = error { true } else { false }
                return (RealLineOffer(line: line, acquisition: nil, price: nil, problem: error.playerMessage(in: language)), crosses, bought)
            }
        }
    }
}

// Decision 1161 (TATENO-ZIGZAG): a line laid as every other real line is
// (``RealLineLaying/offer(for:raising:depot:clearingTrack:besideThrough:whereItStood:joining:)``:
// its real short bridges, its taut heights, its stations' loops, its
// depot), whose trains reverse at a switchback on the way: the Hohi Line
// at Tateno. Its way stays one path, measured along from end to end, so
// everything the purchase works out along it stands as it did; at each
// switchback the path is folded: on from the turnout into a straight
// dead-end tail with the stop's station, back to the turnout over a
// stretch no track is laid on (``RealWorldDemo/TrackPlan/Fold``), and out
// again the way the train came, moving off the leg it came in on as a
// passing loop does until the real line's own next leg is clear of it.

extension RealLineLaying {
    /// Decision 1161: how far short of the drawing's corner a switchback's
    /// turnout stands: past where smoothing rounds the corner off.
    static let foldLead = 20 * RealLineAcquisition.metre
    /// Decision 1161: how far back from a switchback's turnout the next
    /// leg may run beside the one before, until the real line's two legs
    /// are a track's spacing apart: Tateno's lower two part at under a
    /// degree and are 5 m apart some 340 m on.
    static let foldBeside = 600 * RealLineAcquisition.metre
    /// Decision 1161: how much further off the leg before than a passing
    /// loop lies the next leg runs beside it: a loop is beside its track
    /// for a platform's length, these two for some 250 m at Tateno, each
    /// fitted to its own path (``RealWorldDemo/closeTolerance``).
    static let foldSpacing = 2 * RealLineAcquisition.metre
    /// Decision 1161: how far on past where the legs part both are still
    /// fitted as closely as beside each other.
    static let foldClose = 100 * RealLineAcquisition.metre

    /// A way folded at its switchbacks: the path, its folds, and where
    /// along it each switchback's stop stands, on its tail.
    struct FoldedWay {
        let path: WorldPath
        let folds: [RealWorldDemo.TrackPlan.Fold]
        let stops: [Double]
        /// The stretches either side of each turnout where the two legs
        /// run beside each other, to be fitted closely.
        let beside: [ClosedRange<Double>]
    }

    /// Decision 1161: `path`, which turns back on itself at each of
    /// `stops` (a switchback where the stop at `point` stands, the drawing
    /// turning ``zigzagTurn`` or more within ``zigzagSearch`` of it),
    /// folded there. Each tail runs straight on from its turnout far
    /// enough for the stop's tracks (`reach` either side of its middle,
    /// ``zigzagClear`` past the turnout) and ``zigzagRunOn`` beyond; the
    /// leg out leaves the turnout back along the leg in, `offset` to the
    /// side the real one lies on over `ramp`, and follows the real one
    /// from where that is `offset` away. `nil` where the drawing does not
    /// turn back at a stop, or its legs never part.
    static func folded(_ path: WorldPath, at stops: [(point: WorldVector, reach: Double)], offset: Double, ramp: Double) -> FoldedWay? {
        let metre = RealLineAcquisition.metre, step = 5 * metre
        func turn(at distance: Double) -> Double {
            let here = path.point(at: distance)
            return (here - path.point(at: distance - zigzagReach)).angle(to: path.point(at: distance + zigzagReach) - here)
        }
        var points: [WorldVector] = []
        var tails: [(tail: WorldVector, length: Double, reach: Double, beside: Double)] = []
        var from = 0.0
        for stop in stops {
            // The corner: where the drawing turns most near the stop.
            let near = path.nearest(stop.point).along
            let low = max(from + zigzagReach, zigzagReach, near - zigzagSearch), high = min(path.length - zigzagReach, near + zigzagSearch)
            guard low < high else { return nil }
            // Where a way turns straight back, every point within the
            // chord of the tip turns as much: the middle of those.
            var turns: [(along: Double, turn: Double)] = []
            var at = low
            while at <= high {
                turns.append((at, turn(at: at)))
                at += 2 * metre
            }
            let sharpest = turns.map(\.turn).max() ?? 0
            let tips = turns.filter { $0.turn >= sharpest - 0.02 }
            guard sharpest >= zigzagTurn, let first = tips.first, let last = tips.last else { return nil }
            let corner = (along: (first.along + last.along) / 2, turn: sharpest)
            let turnoutAt = corner.along - foldLead
            guard turnoutAt - zigzagReach > from else { return nil }
            let turnout = path.point(at: turnoutAt)
            let wayIn = (turnout - path.point(at: turnoutAt - zigzagReach)).unit
            let length = zigzagClear + 2 * stop.reach + zigzagRunOn
            let tail = turnout + wayIn * length

            // The leg out, from the turnout back beside the leg in: which
            // side of it the real one lies on, and how far off.
            let out = WorldPath(path.points(from: corner.along, to: min(path.length, corner.along + foldLead + foldBeside + 200 * metre)))
            func across(_ back: Double) -> (base: WorldVector, normal: WorldVector, off: Double, along: Double) {
                let base = path.point(at: turnoutAt - back), normal = path.tangent(at: turnoutAt - back).normal
                let nearest = out.nearest(base)
                return (base, normal, (out.point(at: nearest.along) - base).dot(normal), nearest.along)
            }
            let reachBack = min(foldBeside, turnoutAt - from - zigzagReach)
            guard reachBack > ramp else { return nil }
            var side = 1.0
            var back = 2 * WorldPath.tangentReach
            while back <= reachBack {
                let off = across(back).off
                if abs(off) > metre {
                    side = off > 0 ? 1 : -1
                    break
                }
                back += step
            }
            var leg: [WorldVector] = []
            var joins: Double?
            var beside = 0.0
            back = step
            while back <= reachBack {
                let here = across(back), off = max(0, here.off * side)
                if back >= ramp, off >= offset {
                    joins = corner.along + here.along
                    beside = back
                    break
                }
                let t = min(1, back / ramp), eased = t * t * (3 - 2 * t)
                leg.append(here.base + here.normal * (side * eased * max(offset, off)))
                back += step
            }
            guard let joins else { return nil }
            points += path.points(from: from, to: turnoutAt) + [tail, turnout] + leg
            tails.append((tail, length, stop.reach, beside + foldClose))
            from = joins
        }
        points += path.points(from: from, to: path.length)
        let folded = WorldPath(points)
        var folds: [RealWorldDemo.TrackPlan.Fold] = []
        var stations: [Double] = []
        var beside: [ClosedRange<Double>] = []
        for (tail, length, reach, close) in tails {
            guard let index = folded.points.firstIndex(of: tail), index > 0, index < folded.points.count - 1 else { return nil }
            let at = folded.distances[index]
            folds.append(RealWorldDemo.TrackPlan.Fold(turnout: at - length, tail: at, onward: folded.distances[index + 1]))
            stations.append(at - length + zigzagClear + reach)
            beside += [max(0, at - length - close)...(at - length), folded.distances[index + 1]...min(folded.length, folded.distances[index + 1] + close)]
        }
        return FoldedWay(path: folded, folds: folds, stops: stations, beside: beside)
    }
}

