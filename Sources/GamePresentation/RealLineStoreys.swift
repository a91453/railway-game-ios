import GameCore

// Decision 1273 (KANSAI-SHINOSAKA-UMEDA-WIRING): decision 1264's rules for
// lines that cross at a station and for stations beside each other, asked
// by the purchase.
//
// Shin-Osaka is three levels: JR's Kyoto Line on the ground, the Midosuji
// Line on its viaduct a block west of it, and the Shinkansen's viaduct
// across both. Decision 848 stands the lines of one station side by side
// at one height, which lines that cross cannot be: bought together, the
// Shinkansen's platforms were moved over JR's, the Midosuji Line's were
// at another height than the Shinkansen's with the two meeting, and the
// Tokaido Shinkansen was refused (decision 1262 §5).
//
// A stop whose line and station ``RealTrackLevel/declared`` names, at a
// station where the lines it names cross (``VerticalInterchangeRule``),
// is a storey of that station (``RealLineLaying/Storey``):
//
// - it stands at the height the rule gives it over the highest ground
//   under the station's lines' stations (the same whichever line is
//   bought first): one on the ground as any station on the ground, a
//   viaduct's at the rule's height;
// - it follows no platform of the station on another storey
//   (``RealLineLaying/sharedPlatformHeight(of:onViaduct:)``), is not stood
//   up to clear them (decision 809), and is moved beside only the track
//   that runs along it (``RealLineLaying/sharedEnds``), not the track
//   that crosses it at the rule's angle: the two Shinkansen beside each
//   other, neither beside JR's track under them;
// - its track is level at that height as far as where the lines it
//   crosses cross it (``RealLineLaying/Storey/crossings``);
// - where the purchase holds its track clear of the company's (decision
//   552), the track of another storey under or over its station is clear
//   already, by the rule's clearance.
//
// And the first stop of a line no longer takes whatever station of the
// company's is nearest within 450 m as its own (decision 400's junction)
// when that station is another real station (``RealStationIdentity``):
// Hankyu's Osaka-umeda, bought after the Midosuji Line, was laid as
// platforms of its Umeda. Only where both stations are declared: every
// other map's lines join as they did.
//
// Decision 1849: and a stop whose station's lines run along each other on
// viaducts of different tiers (``VerticalInterchangeRule/Relation/decked``)
// is a storey of it too, one deck over the other: its track is level as far
// as the two lie over each other (``RealLineLaying/Storey/deckEnds``),
// and it is not moved beside the track of the other deck
// (``RealLineLaying/standsOnAnotherDeck(_:than:)``).
//
// Neither reference stacks two bought lines at a station (decision 809's
// table): native.

extension RealBranchLine {
    /// These lines cross the Loop Line after leaving their host's track.
    /// The host owns the junction platforms alone (decision 1333).
    var laysStationsPastJoin: Bool { id == "hanshin:HSN" || id == "kintetsu:A" }
}

extension RealTrackLevel {
    /// The lines ``declared`` names at the station `station`, in order.
    static func declaredLines(at station: String) -> [String] {
        lines(at: station, among: declared)
    }

    /// The lines `levels` (as ``declared``) names at the station `station`,
    /// in order.
    static func lines(at station: String, among levels: [String: (level: RealTrackLevel, tier: Int)]) -> [String] {
        levels.keys.compactMap { key -> String? in
            guard let bar = key.lastIndex(of: "|"), key[key.index(after: bar)...] == station else { return nil }
            return String(key[..<bar])
        }.sorted()
    }
}

extension RealLineLaying {
    /// A line's stop that is a storey of its station (decision 1273).
    struct Storey: Sendable {
        /// Where its real track is there.
        let level: RealTrackLevel
        /// How far over the station's ground its platforms stand
        /// (``VerticalInterchangeRule/heights(of:ground:)``).
        let over: Double
        /// Where each of the station's lines has its station: the ground
        /// under the highest of them is the station's.
        let stations: [WorldVector]
        /// Where the ways of the lines it crosses cross its own: its
        /// track is level at its height as far as each
        /// (``storeyReach`` past it), so the two are the rule's clearance
        /// apart where they meet, not where its platforms end (the
        /// Midosuji Line passes under the Shinkansen 246 m from the
        /// middle of the Shinkansen's platforms, 30 m past their end).
        let crossings: [WorldVector]
        /// Decision 1722: where `over` is by the graded rule
        /// (``VerticalInterchangeRule/graded``) and that differs from the
        /// whole clearance's, the whole clearance's; `nil` elsewhere.
        var whole: Double?
        /// Decision 1722: where a tunnel of the station crosses over
        /// another (the same for each of its lines): `over` stands only
        /// where the highest tunnel is a tunnel at every one of them
        /// (``isGraded(ground:datum:)``).
        var tunnelCrossings: [WorldVector] = []
        /// Decision 1849: how far each line on another deck runs under or
        /// over it, both ways: to the end of that line's station, and on
        /// as far as the two ways lie over each other
        /// (``RealLineLaying/deckSpacing``). Its track is level at its
        /// height as far as each, so the two decks are the rule's
        /// clearance apart wherever one is over the other.
        var deckEnds: [WorldVector] = []

        /// Decision 1722: whether the station's tunnels stand the two
        /// tunnels' clearance apart, its ground at `datum`: where the
        /// ground at each place a tunnel crosses over another, and 32 m
        /// each way of it, is no more than a metre under `datum`. The
        /// highest tunnel is ``VerticalInterchangeRule/underground`` (13 m)
        /// under `datum`, and GameCore's ground makes a tunnel of track
        /// more than 11 m under it (``TrackSectionRules/deepestCutting``):
        /// in a dip the upper track is in a cutting, which GameCore asks
        /// the whole clearance over, and the storeys stand that apart, as
        /// before the decision. The same whichever line asks.
        func isGraded(ground: (WorldVector) -> Double, datum: Double) -> Bool {
            let dip = TrackRise.carriedDepth - Double(TrackSectionRules.deepestCutting) - RealLineAcquisition.metre
            let around = 32 * RealLineAcquisition.metre
            return tunnelCrossings.allSatisfy { crossing in
                [(0.0, 0.0), (around, 0), (-around, 0), (0, around), (0, -around)].allSatisfy { dx, dy in
                    ground(WorldVector(x: crossing.x + dx, y: crossing.y + dy)) >= datum - dip
                }
            }
        }

        /// Use the same ground datum and clearance on both sides of a
        /// crossing, including the closed path of the Osaka Loop Line.
        func levelTrack(_ span: ClosedRange<Double>, along path: WorldPath, ground: (WorldVector) -> Double, fallback: Double) -> TrackRise.Level {
            var range = span
            for crossing in crossings {
                let there = path.nearest(crossing).along
                range = max(0, min(range.lowerBound, there - RealLineLaying.storeyReach))...min(path.length, max(range.upperBound, there + RealLineLaying.storeyReach))
            }
            for end in deckEnds {
                let there = path.nearest(end).along
                range = min(range.lowerBound, there)...max(range.upperBound, there)
            }
            let datum = stations.map(ground).max() ?? fallback
            if let whole, !isGraded(ground: ground, datum: datum) { return TrackRise.Level(range, at: datum + whole) }
            return TrackRise.Level(range, at: datum + over)
        }
    }

    /// How far past where a line it crosses crosses its way a storey's
    /// track is level: half the other line's station's width along this
    /// one's way (JR's Shin-Osaka, four tracks across at 54°), and what
    /// the two ways' straight lines are off the tracks laid.
    static let storeyReach = 60 * RealLineAcquisition.metre

    /// Decision 1849: how near each other two lines' ways count as lying
    /// one over the other: a second track's offset (5 m), an island loop's
    /// (11 m) and the 4 m GameCore keeps between tracks side by side.
    static let deckSpacing = 20 * RealLineAcquisition.metre
    /// How far past the end of the other's station two decks are followed.
    static let deckRun = 300 * RealLineAcquisition.metre

    /// How far either way from its station a line's level track is taken
    /// to reach where lines cross at a station: half its platforms or its
    /// loops' reach, whichever is longer, and what a line runs on past
    /// them (``RealLineAcquisition/runOn``'s 60 m): 260 m, the Shinkansen's
    /// at Shin-Osaka, which the Midosuji Line passes under 240 m from the
    /// middle of its platforms.
    static func storeyExtent(of line: RealBranchLine, real: Bool) -> Double {
        max(Double(line.platformLength(real: real)) / 2, RealWorldDemo.loopReach) + 60 * RealLineAcquisition.metre
    }

    /// Decision 1823: how far the Orange Line's rails are under the Red
    /// Line's at Minquan West Road: a crossing's clearance and margin
    /// (10 m) and 2 m more, for the transfer hall between the two.
    static let minquanWestRise = Double(TrackStructure.clearance) + crossingMargin + 2 * RealLineAcquisition.metre

    /// Decision 1823: the storey Minquan West Road is of the Red Line
    /// (`trtc:R`, B1) or of either branch of the Orange Line (B3); `nil`
    /// for any other line or station. Both are measured from the ground
    /// where the two cross, so they are ``minquanWestRise`` apart whichever
    /// is laid first. The lines are not for sale: the demo's real lines ask
    /// it (``DemoRealLines/islandSpacings``).
    static func minquanWestStorey(line: String, at name: String, frame: RealWorldFrame) -> Storey? {
        guard name == "民權西路", let real = RealTrackLevel.declared(line: line, station: name) else { return nil }
        let crossing = WorldVector(frame.worldPosition(latitude: 25.062977, longitude: 121.519401))
        let depth = TrackRise.carriedDepth + (real.tier > 0 ? 0 : minquanWestRise)
        return Storey(level: real.level, over: -depth, stations: [crossing], crossings: [crossing])
    }

    /// The storey `line`'s stop `name` is of its station; `nil` where
    /// ``RealTrackLevel/declared`` does not name it, or names no line that
    /// crosses another there.
    func storey(of line: RealBranchLine, at name: String, railways: RealRailways, frame: RealWorldFrame, traces: RealRailwayTraces) -> Storey? {
        // Decision 1643: on flat ground keep Banqiao in its tunnel
        // through the crossing east of the platforms. The elevated
        // Circular Line also has a station named Banqiao.
        if line.isTaiwanHighSpeedRail, name == "板橋", !world.ground.isMapped {
            let crossing = WorldVector(frame.worldPosition(latitude: 25.015940, longitude: 121.467538))
            return Storey(level: .underground, over: -TrackRise.carriedDepth, stations: [crossing], crossings: [crossing])
        }
        // Decision 1643: the Red Line passes below TRA at Kaohsiung.
        // The two networks use different station names for the crossing.
        if (line.isPingtungLine && name == "高雄") || (line.id == "krtc:KR" && name == "高雄車站") {
            let crossing = WorldVector(frame.worldPosition(latitude: 22.639532, longitude: 120.302559))
            let gap = Double(TrackStructure.clearance) + Self.crossingMargin
            let depth = TrackRise.carriedDepth + (line.isPingtungLine ? 0 : gap)
            return Storey(level: .underground, over: -depth, stations: [crossing], crossings: [crossing])
        }
        // Decision 1806: THSR Zuoying stands on the surface over KRT Red
        // Line's underground Zuoying station crossing north of the platforms
        // (22.6885, 120.3085). Keep each on its own level regardless of buy
        // order so KRT Red never pulls surface THSR Zuoying underground.
        if name == "左營", line.isTaiwanHighSpeedRail || line.id == "krtc:KR" {
            let station = WorldVector(frame.worldPosition(latitude: 22.687391, longitude: 120.307487))
            let crossing = WorldVector(frame.worldPosition(latitude: 22.688500, longitude: 120.308500))
            if line.isTaiwanHighSpeedRail {
                return Storey(level: .ground, over: 0, stations: [station], crossings: [crossing])
            }
            return Storey(level: .underground, over: -TrackRise.carriedDepth, stations: [station], crossings: [crossing])
        }
        // Decision 1640: the Red Line's station point is nearer the Orange
        // track than its own. Snapping both by system would give them
        // the same direction. Use the intersection of the two traces.
        if name == "美麗島", line.id == "krtc:KR" || line.id == "krtc:KO" {
            let crossing = WorldVector(frame.worldPosition(latitude: 22.631353, longitude: 120.301809))
            let gap = Double(TrackStructure.clearance) + Self.crossingMargin
            let depth = TrackRise.carriedDepth + (line.id == "krtc:KO" ? gap : 0)
            return Storey(level: .underground, over: -depth, stations: [crossing], crossings: [crossing])
        }
        // Decision 1640: the run-on beyond the Circular Line's terminus
        // crosses the Airport MRT. Their data uses two different names.
        if (line.id == "trtc:Y" && name == "新北產業園區") || (line.id == "tymc:A" && name == "新北產業園區站") {
            let crossing = WorldVector(frame.worldPosition(latitude: 25.061776, longitude: 121.459824))
            let gap = Double(TrackStructure.clearance) + Self.crossingMargin
            let deck = TrackRise.carriedHeight + (line.id == "trtc:Y" ? gap : 0)
            return Storey(level: .elevated, over: deck, stations: [crossing], crossings: [crossing])
        }
        if let storey = Self.minquanWestStorey(line: line.id, at: name, frame: frame) { return storey }
        guard trackLevels["\(line.id)|\(name)"] != nil else { return nil }
        // Decision 1333: Hanshin crosses below Midosuji at both ends,
        // under different station names. Do not merge the stations or
        // let the second purchase choose the upper tunnel by accident.
        if (line.id == "hanshin:HS" && name == "大阪梅田") || (line.id == "hanshin:HSN" && name == "大阪難波"),
           let point = Self.realPoint(of: name, system: line.system, railways: railways, frame: frame) {
            let depth = TrackRise.carriedDepth + Double(TrackStructure.clearance) + Self.crossingMargin + 2 * RealLineAcquisition.metre
            return Storey(level: .underground, over: -depth, stations: [point], crossings: [])
        }
        // Decision 1349: Keihan's Nakanoshima Line passes under the
        // Midosuji Line 123 m east of Oebashi, between that line's
        // Yodoyabashi and Umeda: its tunnel a crossing's clearance under
        // the other's, level from the station to past where they cross,
        // whichever is bought first.
        if line.id == "keihan:KHN", name == "大江橋",
           let point = Self.realPoint(of: name, system: line.system, railways: railways, frame: frame) {
            let depth = TrackRise.carriedDepth + Double(TrackStructure.clearance) + Self.crossingMargin + 2 * RealLineAcquisition.metre
            let crossing = WorldVector(frame.worldPosition(latitude: 34.69433, longitude: 135.50111))
            return Storey(level: .underground, over: -depth, stations: [point], crossings: [crossing])
        }
        // Decision 1303: JR Hanwa Line (`jrwest:R`) terminates on Tennoji's
        // 5.00 m upper deck above the cutting carrying JR Loop (`jrwest:O`)
        // and Haruka (`jrwest:HRK`); the ways are nearly parallel (`~6°`),
        // so VerticalInterchangeRule does not stack them automatically.
        if (line.id == "jrwest:R" || line.id == "jrwest:HRK"), name == "天王寺" {
            let landmark = Map3DTennojiStation.registration
            let center = WorldVector(frame.worldPosition(latitude: landmark.latitude, longitude: landmark.longitude))
            let halfEast = Double(landmark.size.x) / 2 * RealLineAcquisition.metre
            let halfNorth = Double(landmark.size.y) / 2 * RealLineAcquisition.metre
            let stations = [
                center,
                center + WorldVector(x: -halfEast, y: -halfNorth),
                center + WorldVector(x: halfEast, y: -halfNorth),
                center + WorldVector(x: halfEast, y: halfNorth),
                center + WorldVector(x: -halfEast, y: halfNorth),
            ]
            if line.id == "jrwest:R" {
                // On mapped real terrain Tennoji's terrace (~17 m) sits ~5 m
                // over the Loop Line cutting (~12 m), so the landmark's 5.0 m
                // rail deck clears the Loop Line crossing 350 m east by ~10 m.
                // On flat ground (0 m everywhere) there is no cutting and the
                // Loop Line climbs onto its Teradacho viaduct right past the
                // crossing (up to 10 m), so hold Hanwa at 20 m across the
                // crossing to keep >= 8 m vertical clearance.
                if world.ground.isMapped {
                    let over = Double(landmark.station?.railHeight ?? 5) * RealLineAcquisition.metre
                    return Storey(level: .elevated, over: over, stations: stations, crossings: [])
                }
                let loopCrossing = WorldVector(frame.worldPosition(latitude: 34.64595, longitude: 135.51932))
                return Storey(level: .elevated, over: 20 * RealLineAcquisition.metre, stations: stations, crossings: [loopCrossing])
            }
            return Storey(level: .ground, over: 0, stations: stations, crossings: [])
        }
        let rule = VerticalInterchangeRule.standard
        let reach = 100 * RealLineAcquisition.metre
        // Each line's own track there, and how far along it the station is.
        var ways: [String: (path: WorldPath, along: Double)] = [:]
        let lines = RealTrackLevel.lines(at: name, among: trackLevels).compactMap { id -> VerticalInterchangeRule.Line? in
            let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let real = trackLevels["\(id)|\(name)"] else { return nil }
            let other = RealBranchLine(network: parts[1], english: "", chinese: "", stops: [], system: parts[0])
            let own = railways.stops["\(parts[0])|\(parts[1])"]?.first { $0.chinese == name }
            guard let at = own.map({ WorldVector(frame.worldPosition(latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)) })
                    ?? Self.realPoint(of: name, system: parts[0], railways: railways, frame: frame),
                  let snap = traces.snap(at, within: RealLineAcquisition.stationReach, system: parts[0]) else { return nil }
            // Its way through the station: its track 100 m either side of
            // it, to the track's end where the line ends there.
            let path = traces.lines[snap.place.line].path
            let way = path.point(at: min(path.length, snap.place.along + reach)) - path.point(at: max(0, snap.place.along - reach))
            guard way.length > 0 else { return nil }
            ways[id] = (path, snap.place.along)
            return VerticalInterchangeRule.Line(
                id: id, at: at, way: way, level: real.level, tier: real.tier, extent: Self.storeyExtent(of: other, real: world.realCarLengths)
            )
        }
        guard let own = lines.first(where: { $0.id == line.id }),
              lines.contains(where: { $0.id != own.id && [.stacked, .decked].contains(rule.relation(own, $0)) }) else { return nil }
        let arrangement = rule.heights(of: lines)
        guard arrangement.issues.isEmpty, let over = arrangement.height(of: line.id) else { return nil }
        func crossing(of a: VerticalInterchangeRule.Line, with b: VerticalInterchangeRule.Line) -> WorldVector {
            let way = a.way.unit, across = b.way.unit.normal
            return a.at + way * ((b.at - a.at).dot(across) / way.dot(across))
        }
        let crossings = lines.compactMap { other -> WorldVector? in
            guard other.id != own.id, rule.relation(own, other) == .stacked else { return nil }
            return crossing(of: own, with: other)
        }
        // Decision 1849: how far each other deck runs under or over this.
        let deckEnds = lines.filter { $0.id != own.id && rule.relation(own, $0) == .decked }.flatMap { other in
            [-1.0, 1].map { side in deckEnd(of: other, toward: side, way: ways[other.id], over: ways[own.id]?.path) }
        }
        // Decision 1722: a station whose tunnels are all of systems that
        // grade their clearance has them the two tunnels' clearance
        // apart, where the highest is a tunnel over each of the others
        // (``Storey/isGraded(ground:datum:)``); the same for every line of
        // the station, whichever is bought first.
        let tunnels = lines.filter { $0.level == .underground }
        if grades(line), tunnels.allSatisfy({ gradedSystems.contains(String($0.id.prefix { $0 != ":" })) }) {
            let graded = VerticalInterchangeRule.graded.heights(of: lines)
            if graded.issues.isEmpty, let close = graded.height(of: line.id), close != over {
                var tunnelCrossings: [WorldVector] = []
                for (index, a) in tunnels.enumerated() {
                    for b in tunnels.dropFirst(index + 1) where rule.relation(a, b) == .stacked {
                        tunnelCrossings.append(crossing(of: a, with: b))
                    }
                }
                return Storey(level: own.level, over: close, stations: lines.map(\.at), crossings: crossings, whole: over, tunnelCrossings: tunnelCrossings)
            }
        }
        // Haruka passes through Nishikujo without calling. Its approach
        // beside the Loop Line climbs another 3 m before the crossing.
        // Leave room for it whichever line the player buys first.
        let extra = line.id == "hanshin:HSN" && name == "西九條" ? 5 * RealLineAcquisition.metre : 0
        return Storey(level: own.level, over: over + extra, stations: lines.map(\.at), crossings: crossings, deckEnds: deckEnds)
    }

    /// Decision 1849: where `other`, a line on another deck of a station,
    /// is last under or over the line whose track is `own`, `side` (-1 or
    /// 1) along its `way`: the end of its station, or further on, up to
    /// ``deckRun``, where the two ways part (``deckSpacing``).
    private func deckEnd(of other: VerticalInterchangeRule.Line, toward side: Double, way: (path: WorldPath, along: Double)?, over own: WorldPath?) -> WorldVector {
        let stationEnd = other.at + other.way.unit * (side * other.extent)
        guard let way, let own else { return stationEnd }
        var end = stationEnd, on = other.extent
        while on <= other.extent + Self.deckRun, (0...way.path.length).contains(way.along + side * on) {
            let point = way.path.point(at: way.along + side * on)
            guard own.nearest(point).away < Self.deckSpacing else { break }
            end = point
            on += 10 * RealLineAcquisition.metre
        }
        return end
    }

    /// Decision 1849: whether every platform the company has at `station`
    /// is on another deck than `storey`, a stop's there: half a crossing's
    /// clearance or more over or under it. Such a stop is laid on its own
    /// way, over or under the company's, not moved beside it. Never for a
    /// stop with no other deck, as every one sold is.
    func standsOnAnotherDeck(_ station: StationID, than storey: Storey) -> Bool {
        guard !storey.deckEnds.isEmpty, let datum = storey.stations.compactMap({ world.groundHeight(at: $0.plan) }).max() else { return false }
        let own = Double(datum) + storey.over
        let heights = world.network.platforms(of: station).compactMap { platform in
            world.trackGeometry(of: platform.edge).map { Double($0.location(at: (platform.start + platform.end) / 2).position.z) }
        }
        return !heights.isEmpty && heights.allSatisfy { abs($0 - own) >= Double(TrackStructure.clearance) / 2 }
    }

    /// Whether `station`, a station of the company's, is another real
    /// station than `line`'s stop `name` (decision 1273): both declared
    /// (``RealTrackLevel/declared``), with no name the same
    /// (``RealStationIdentity``). Decision 1297: `station` is identified
    /// first from any acquired real line (or left track) serving it, then
    /// by its real station name, then by its standing coordinate against
    /// declared real stations within ``RealLineAcquisition/stationReach``,
    /// so renaming a station in game keeps its separation intact.
    /// Decision 1399 (review L51 P3-8): every station
    /// ``RealTrackLevel/declared`` names that the railways place, in the
    /// order of its keys, with where it is and its real names; built once
    /// for all the stations one purchase asks ``isAnotherRealStation``
    /// about, the stations found by id, not by a search of all of them.
    struct DeclaredStations: Sendable {
        struct Entry: Sendable {
            let realLine: String
            let system: String
            let level: RealTrackLevel
            let at: WorldVector
            let realNames: Set<String>
        }

        let entries: [Entry]

        init(railways: RealRailways, frame: RealWorldFrame, language: DisplayLanguage) {
            entries = RealTrackLevel.declared.keys.sorted().compactMap { key -> Entry? in
                guard let declared = RealTrackLevel.declared[key], let bar = key.lastIndex(of: "|") else { return nil }
                let realLine = String(key[..<bar])
                let chinese = String(key[key.index(after: bar)...])
                let parts = realLine.split(separator: ":", maxSplits: 1).map(String.init)
                guard parts.count == 2 else { return nil }
                let system = parts[0], network = parts[1]
                let stop = railways.stops["\(system)|\(network)"]?.first { $0.chinese == chinese }
                let real = railways.station(id: "\(system)|\(chinese)")
                guard let coordinate = stop?.coordinate ?? real?.coordinate else { return nil }
                let at = WorldVector(frame.worldPosition(latitude: coordinate.latitude, longitude: coordinate.longitude))
                return Entry(realLine: realLine, system: system, level: declared.level, at: at,
                             realNames: real.map { RealLineLaying.realNames(of: $0, in: language) } ?? [chinese])
            }
        }
    }

    /// A real station's names in every language, and as `language` shows it.
    static func realNames(of real: RealRailways.Station, in language: DisplayLanguage) -> Set<String> {
        Set([real.chinese, real.english, real.japanese, real.name(in: language)].compactMap { $0 })
    }

    /// `declaredStations`: the purchase's ``DeclaredStations``, built here
    /// when not given.
    func isAnotherRealStation(_ station: Station, than name: String, of line: RealBranchLine, at point: WorldVector, railways: RealRailways, frame: RealWorldFrame,
                              declaredStations: DeclaredStations? = nil) -> Bool {
        guard let level = RealTrackLevel.declared(line: line.id, station: name)?.level else { return false }
        func names(_ real: RealRailways.Station) -> Set<String> { Self.realNames(of: real, in: language) }
        let own = RealStationIdentity.Face(
            system: line.system, realNames: railways.station(id: "\(line.system)|\(name)").map(names) ?? [name], level: level, at: point
        )
        let stood = WorldVector(station.location)
        let declaredEntries = (declaredStations ?? DeclaredStations(railways: railways, frame: frame, language: language)).entries.map { entry in
            (realLine: entry.realLine, at: entry.at,
             face: RealStationIdentity.Face(system: entry.system, realNames: entry.realNames, level: entry.level, at: stood))
        }
        // 1. Stable identity from acquired real lines (and left track) serving `station`.
        let platformEdges = Set(world.network.platforms(of: station.id).map(\.edge))
        var ownedRealLines: Set<String> = []
        for bought in world.acquisitions where bought.kind == .railway {
            let stopsHere = bought.line.flatMap { world.line(id: $0) }?.stops.contains(station.id) == true
            let trackHere = bought.track.map { !platformEdges.isDisjoint(with: $0) } ?? false
            if stopsHere || trackHere {
                ownedRealLines.insert(bought.realLine)
            }
        }
        for left in world.leftTrack where !platformEdges.isDisjoint(with: left.edges) {
            ownedRealLines.insert(left.realLine)
        }
        var theirs: [RealStationIdentity.Face] = ownedRealLines.sorted().compactMap { realLine in
            declaredEntries
                .filter { $0.realLine == realLine && ($0.at - stood).length <= RealLineAcquisition.junctionReach }
                .min { ($0.at - stood).length < ($1.at - stood).length }?
                .face
        }
        // 2. Real-station name match within junction reach (for stations without an acquisition record).
        if theirs.isEmpty {
            theirs = railways.stations.compactMap { real -> RealStationIdentity.Face? in
                guard names(real).contains(station.name) else { return nil }
                let at = WorldVector(frame.worldPosition(latitude: real.coordinate.latitude, longitude: real.coordinate.longitude))
                guard (at - stood).length <= RealLineAcquisition.junctionReach,
                      let declared = RealTrackLevel.declaredLines(at: real.chinese).first(where: { $0.hasPrefix("\(real.system.id):") }),
                      let level = RealTrackLevel.declared(line: declared, station: real.chinese)?.level else { return nil }
                return RealStationIdentity.Face(system: real.system.id, realNames: names(real), level: level, at: stood)
            }
        }
        // 3. Stable coordinate fallback within station reach (for renamed stations without an acquisition record).
        if theirs.isEmpty {
            theirs = declaredEntries
                .filter { ($0.at - stood).length <= RealLineAcquisition.stationReach }
                .map(\.face)
        }
        return !theirs.isEmpty && theirs.allSatisfy { RealStationIdentity.relation(own, $0) == .separate }
    }
}
