import GameCore

// QUAD-EXPRESS-PAIR (decision 2549): a real line's fast trains on a pair of
// tracks of their own outside its double track. The purchase lays the line's
// first and second tracks as it always has; they are the stopping trains'.
// A track outside each is the fast trains', one way each. It leaves the one
// track out of an end station's platforms, short of where the second does,
// and at the other end runs into a platform track of its own, the outermost
// on its side: four tracks between the two ends.
//
// So the trains of one lane are never on the other's: no crossover joins
// them on the way, and a train coming in, which holds its way into an end
// from far off, holds none of what the others turn back over. And by the
// turnouts' order a train that may not leave an end along its own track,
// because another is on the track out, may not leave along the other's
// either (GameCore sends one along any free track to its next stop).
//
// JR West's Kyoto and Kobe Lines are quadruple from Kyoto to Kobe, the
// fast trains outside.

extension QuadTrackSpec {
    /// The JR Kyoto and Kobe Lines' four tracks between their two ends, the
    /// stations' forms those of `tools/kansai-map/quad_jrwest_a.json`
    /// (decision 1358). The real stations of five and six tracks (Takatsuki,
    /// Koshienguchi, Ashiya) have their four.
    static let kyotoKobe = QuadTrackSpec(
        line: "jrwest:A", express: .outer, from: "西大路", to: "元町",
        stations: [
            closed("西大路"), island("桂川"), closed("向日町"), closed("長岡京"), closed("山崎"), island("島本"), open("高槻"), closed("攝津富田"), island("JR總持寺"),
            peak("茨木"), closed("千里丘"), closed("岸邊"), closed("吹田"), closed("東淀川"), open("新大阪"), open("大阪"), closed("塚本"), open("尼崎"), closed("立花"),
            closed("甲子園口"), peak("西宮"), island("櫻夙川"), open("蘆屋"), island("甲南山手"), closed("攝津本山"), closed("住吉"), peak("六甲道"), island("摩耶"),
            closed("灘"), open("三之宮"), closed("元町"),
        ],
        depotLane: .express, lanes: ["新快速": .express]
    )

    /// Two islands, the fast tracks' faces fenced off.
    private static func closed(_ name: String) -> QuadStationSpec { QuadStationSpec(name: name, form: .twinIslands, expressPlatforms: .closed) }
    /// Two islands, every face in use.
    private static func open(_ name: String) -> QuadStationSpec { QuadStationSpec(name: name, form: .twinIslands) }
    /// Two islands, the fast tracks' faces used in the morning only.
    private static func peak(_ name: String) -> QuadStationSpec { QuadStationSpec(name: name, form: .twinIslands, expressPlatforms: .peakOnly) }
    /// One island between the stopping tracks.
    private static func island(_ name: String) -> QuadStationSpec { QuadStationSpec(name: name, form: .localIsland, expressPlatforms: .closed) }

    /// The stations whose two stopping tracks stand an island apart.
    var localIslands: [String] { stations.filter { $0.form == .localIsland }.map(\.name) }

    /// Whether its fast tracks are laid as a pair outside the line's double
    /// track: a directional line's with the fast trains outside, which has a
    /// station at either end beyond them.
    func laysExpressPair(stops: [String]) -> Bool {
        arrangement == .directional && express == .outer && issues(stops: stops).isEmpty && stops.first != from && stops.last != to
    }
}

/// Decision 2549: a stretch a line's four tracks stand to one side of its
/// drawing, which is its double track's: where the two fast tracks outside
/// that come onto another line's real place.
struct QuadAside: Hashable, Sendable {
    /// The middle of it, on the line.
    let latitude: Double
    let longitude: Double
    /// How far to either side of that they stand so, and over how much
    /// further they come back onto the drawing, in metres.
    let half: Double
    let ease: Double
    /// How far off the drawing, in metres: positive on its right going up
    /// the line, as a lane's (``RealLineLane``).
    let offset: Double

    /// By the line's id. Between Nishioji and Katsuragawa the Tokaido
    /// Shinkansen's viaduct stands beside the JR Kyoto Line, its nearer track
    /// 4.8 m from that line's nearest and its middle 7.2 m (OpenStreetMap,
    /// 2026-12-30). On the drawing the fast track ran under it, 1.8 m from
    /// its middle, with its piers on the rails; aside as far as this it is
    /// 4.8 m off too, clear of them, and more than GameCore's 4 m between two
    /// tracks, which on flat ground the two come near one level for.
    static let declared: [String: [QuadAside]] = [
        "jrwest:A": [QuadAside(latitude: 34.97815, longitude: 135.72610, half: 120, ease: 250, offset: 5.5)],
    ]

    /// `way`, the line's, moved aside here; the points it has elsewhere.
    /// `middle` is where on the map the stretch's middle is.
    func moved(_ way: WorldPath, middle: WorldVector) -> WorldPath {
        let metre = RealLineAcquisition.metre, at = way.nearest(middle).along, reach = (half + ease) * metre
        let low = max(0, at - reach), high = min(way.length, at + reach), count = max(2, Int(((high - low) / (5 * metre)).rounded()))
        let aside = (0...count).map { step -> WorldVector in
            let along = low + (high - low) * Double(step) / Double(count)
            let t = min(1, max(0, (reach - abs(along - at)) / (ease * metre)))
            return way.point(at: along) + way.tangent(at: along).normal * (offset * metre * t * t * (3 - 2 * t))
        }
        let ahead = zip(way.points, way.distances)
        return WorldPath(ahead.filter { $0.1 < low }.map(\.0) + aside + ahead.filter { $0.1 > high }.map(\.0))
    }
}

/// Where a line's two fast tracks lie along its way (decision 2549).
struct QuadExpressPair: Sendable {
    /// A stretch a fast track stands further out on, `out` off the stopping
    /// track beside it, and eased over `ramp` either side.
    struct Spread: Hashable, Sendable {
        let low: Double
        let high: Double
        let out: Double
    }

    /// One fast track: where it lies along the way, and where it stands
    /// further out.
    struct Track: Sendable {
        let low: Double
        let high: Double
        let spreads: [Spread]
    }

    /// Where a fast track runs into an end station: the end of its outermost
    /// loop on that side, and how far that stands off the first track.
    struct Arrival: Sendable {
        let at: Double
        let offset: Double
    }

    /// The track of the trains going down the way, into its first stop, and
    /// that of those going up it, into its last.
    let down: Track
    let up: Track
    let ramp: Double
    /// The stops with a platform on each fast track.
    let platformStops: [Int]

    /// How much further on a second track leaves the first where a fast
    /// track leaves before it: that one's turnout.
    static func lead(gap: Double) -> Double { gap }

    /// The fast tracks of `spec` outside a double track laid from `second.a`
    /// to `second.b`, into the ends at `first` and `last`, the stations'
    /// stretches `spans` (by the index in `stops`); `nil` where the stations
    /// stand too close for them.
    init?(
        _ spec: QuadTrackSpec, stops: [String], spans: [ClosedRange<Double>], second: (a: Double, b: Double), first: Arrival, last: Arrival,
        gap: Double, ramp: Double
    ) {
        guard spec.laysExpressPair(stops: stops), spans.count == stops.count, second.b - second.a > 4 * (ramp + gap) else { return nil }
        self.ramp = ramp
        let plain = QuadGeometry.spacing
        var down: [Spread] = [Spread(low: -.infinity, high: first.at + gap, out: first.offset)], up: [Spread] = [], platformStops: [Int] = []
        for station in spec.stations {
            guard let stop = stops.firstIndex(of: station.name) else { return nil }
            let section = station.section(express: spec.express)
            guard let downFast = section.track(lane: .express, up: false), let downLocal = section.track(lane: .local, up: false),
                  let upFast = section.track(lane: .express, up: true), let upLocal = section.track(lane: .local, up: true) else { return nil }
            func spread(_ out: Double) -> [Spread] { out == plain ? [] : [Spread(low: spans[stop].lowerBound, high: spans[stop].upperBound, out: out)] }
            down += spread(downFast.offset - downLocal.offset)
            up += spread(upLocal.offset - upFast.offset)
            if downFast.platform, upFast.platform { platformStops.append(stop) }
        }
        up.append(Spread(low: last.at - gap, high: .infinity, out: -last.offset - HighSpeedDemo.trackOffset))
        guard first.offset > plain, -last.offset > 2 * plain, [down, up].allSatisfy({ spreads in
            zip(spreads, spreads.dropFirst()).allSatisfy { $0.high + 2 * ramp + gap < $1.low }
        }) else { return nil }
        self.down = Track(low: first.at, high: second.b + gap, spreads: down)
        self.up = Track(low: second.a - gap, high: last.at, spreads: up)
        self.platformStops = platformStops
    }

    /// How far off the line's drawing another's track stands clear of its
    /// fast tracks: of the further out of them, 16 m off at a station, by the
    /// least room between two tracks.
    static let room = RealLineAcquisition.islandSpacing + QuadGeometry.spacing + Double(RailwayNetwork.trackSpacing)

    /// How near a node of the line another is the same one: two worked out
    /// by different sums, or two stations' ramps, that come to one point.
    /// Laid as two they round to one place, which no track joins.
    static let sameNode = RealLineAcquisition.metre / 2

    /// Where the line has a node for them.
    var forced: [Double] {
        [down.low, down.high - ramp, down.high, up.low, up.low + ramp, up.high]
            + (down.spreads + up.spreads).flatMap { [$0.low - ramp, $0.low, $0.high, $0.high + ramp] }.filter(\.isFinite)
    }

    /// How far the fast track of the trains going `up` the way (or down it)
    /// stands outside the stopping track beside it at `distance`, past the
    /// ramp it leaves the line by.
    func out(up: Bool, at distance: Double) -> Double {
        let plain = QuadGeometry.spacing
        guard let spread = (up ? self.up : down).spreads.first(where: { distance > $0.low - ramp && distance < $0.high + ramp }) else { return plain }
        let t = min(1, max(0, min((distance - spread.low + ramp) / ramp, (spread.high + ramp - distance) / ramp)))
        return plain + (spread.out - plain) * t * t * (3 - 2 * t)
    }

    /// The nodes of the line's first track, by their `distances`, that the
    /// fast track of the trains going `up` the way (or down it) is laid by:
    /// where it leaves the line, and every one from its ramp's end to the
    /// station it runs into; in the way's order.
    func beside(_ distances: [Double], up: Bool) -> [Int]? {
        let track = up ? self.up : down
        func node(_ at: Double) -> Int? { distances.firstIndex { abs($0 - at) < Self.sameNode } }
        guard let low = node(track.low), let high = node(track.high), let inner = node(up ? track.low + ramp : track.high - ramp), low < inner, inner < high else { return nil }
        return up ? [low] + Array(inner...high) : Array(low...inner) + [high]
    }
}

extension RealWorldDemo.TrackPlan {
    /// Decision 2549: `plan` with an edge more, from `node` to its first node
    /// or, `atEnd`, from its last to `node`; `distance` is where that lies by
    /// the plan's ``distances``.
    init(_ plan: Self, to node: (point: PlanPoint, direction: WorldVector), height: Int64, distance: Double, atEnd: Bool) {
        path = plan.path
        structure = plan.structure
        folds = plan.folds
        shortBridges = plan.shortBridges
        distances = atEnd ? plan.distances + [distance] : [distance] + plan.distances
        nodes = atEnd ? plan.nodes + [node] : [node] + plan.nodes
        heights = atEnd ? plan.heights + [height] : [height] + plan.heights
        let (from, to) = atEnd ? (plan.nodes[plan.nodes.count - 1], node) : (node, plan.nodes[0])
        let handle = (WorldVector(to.point) - WorldVector(from.point)).length / 3
        let edge = TrackCurve.cubic((WorldVector(from.point) + from.direction * handle).plan, (WorldVector(to.point) - to.direction * handle).plan)
        curves = atEnd ? plan.curves + [edge] : [edge] + plan.curves
    }
}

extension RealLineLaying {
    /// Decision 2549: the legs of a bought line's runs on the fast pair of
    /// its tracks, each naming the platform its trains stop at: on the track
    /// of their way (`tracks`, whether its trains run up the way) between
    /// the ends, and at an end the one that track runs into (`ends`). The
    /// line's stops run down the way.
    static func expressLegs(of runs: [LineRun], platformsOf: [Int: [TrackPlatform]], tracks: [TrackEdgeID: Bool], ends: Set<TrackEdgeID>) -> [LineRoutePreference] {
        var legs: [LineRoutePreference] = []
        for run in runs where run.lane == .express {
            let step = run.to >= run.from ? 1 : -1
            let calls = stride(from: run.from, through: run.to, by: step).filter { !run.passes.contains($0) }
            for (from, to) in zip(calls, calls.dropFirst()) where !legs.contains(where: { $0.from == from && $0.to == to }) {
                guard let platform = platformsOf[to]?.first(where: { tracks[$0.edge] == (to < from) || ends.contains($0.edge) }) else { continue }
                legs.append(LineRoutePreference(from: from, to: to, platform: platform, lane: .express))
            }
        }
        return legs
    }

    /// Decision 2549: the stopping trains' legs, those into an end at its
    /// other platforms than the one its fast track runs into (`ends`).
    static func keepingOff(_ ends: Set<TrackEdgeID>, _ preferences: [LineRoutePreference], platformsOf: [Int: [TrackPlatform]]) -> [LineRoutePreference] {
        preferences.map { preference in
            guard let there = platformsOf[preference.to], there.contains(where: { ends.contains($0.edge) }) else { return preference }
            let others = there.filter { !ends.contains($0.edge) }
            guard let platform = others.first(where: { $0 == preference.platform }) ?? others.first else { return preference }
            return LineRoutePreference(
                from: preference.from, to: preference.to, tracks: platform == preference.platform ? preference.tracks : [], platform: platform,
                alternates: Array(others.filter { $0 != platform }.prefix(LineRoutePreference.maximumAlternates)), lane: preference.lane
            )
        }
    }
}
