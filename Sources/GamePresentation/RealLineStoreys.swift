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
// Neither reference stacks two bought lines at a station (decision 809's
// table): native.

extension RealTrackLevel {
    /// The lines ``declared`` names at the station `station`, in order.
    static func declaredLines(at station: String) -> [String] {
        declared.keys.compactMap { key -> String? in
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
    }

    /// How far past where a line it crosses crosses its way a storey's
    /// track is level: half the other line's station's width along this
    /// one's way (JR's Shin-Osaka, four tracks across at 54°), and what
    /// the two ways' straight lines are off the tracks laid.
    static let storeyReach = 60 * RealLineAcquisition.metre

    /// How far either way from its station a line's level track is taken
    /// to reach where lines cross at a station: half its platforms or its
    /// loops' reach, whichever is longer, and what a line runs on past
    /// them (``RealLineAcquisition/runOn``'s 60 m): 260 m, the Shinkansen's
    /// at Shin-Osaka, which the Midosuji Line passes under 240 m from the
    /// middle of its platforms.
    static func storeyExtent(of line: RealBranchLine, real: Bool) -> Double {
        max(Double(line.platformLength(real: real)) / 2, RealWorldDemo.loopReach) + 60 * RealLineAcquisition.metre
    }

    /// The storey `line`'s stop `name` is of its station; `nil` where
    /// ``RealTrackLevel/declared`` does not name it, or names no line that
    /// crosses another there.
    func storey(of line: RealBranchLine, at name: String, railways: RealRailways, frame: RealWorldFrame, traces: RealRailwayTraces) -> Storey? {
        guard RealTrackLevel.declared(line: line.id, station: name) != nil else { return nil }
        let rule = VerticalInterchangeRule.standard
        let reach = 100 * RealLineAcquisition.metre
        let lines = RealTrackLevel.declaredLines(at: name).compactMap { id -> VerticalInterchangeRule.Line? in
            let parts = id.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let real = RealTrackLevel.declared(line: id, station: name) else { return nil }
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
            return VerticalInterchangeRule.Line(
                id: id, at: at, way: way, level: real.level, tier: real.tier, extent: Self.storeyExtent(of: other, real: world.realCarLengths)
            )
        }
        guard let own = lines.first(where: { $0.id == line.id }),
              lines.contains(where: { $0.id != own.id && rule.relation(own, $0) == .stacked }) else { return nil }
        let arrangement = rule.heights(of: lines)
        guard arrangement.issues.isEmpty, let over = arrangement.height(of: line.id) else { return nil }
        let crossings = lines.compactMap { other -> WorldVector? in
            guard other.id != own.id, rule.relation(own, other) == .stacked else { return nil }
            let way = own.way.unit, across = other.way.unit.normal
            return own.at + way * ((other.at - own.at).dot(across) / way.dot(across))
        }
        return Storey(level: own.level, over: over, stations: lines.map(\.at), crossings: crossings)
    }

    /// Whether `station`, a station of the company's, is another real
    /// station than `line`'s stop `name` (decision 1273): both declared
    /// (``RealTrackLevel/declared``), with no name the same
    /// (``RealStationIdentity``). `station` is the real station of its
    /// name within the reach a station joins at.
    func isAnotherRealStation(_ station: Station, than name: String, of line: RealBranchLine, at point: WorldVector, railways: RealRailways, frame: RealWorldFrame) -> Bool {
        guard let level = RealTrackLevel.declared(line: line.id, station: name)?.level else { return false }
        func names(_ real: RealRailways.Station) -> Set<String> {
            Set([real.chinese, real.english, real.japanese, real.name(in: language)].compactMap { $0 })
        }
        let own = RealStationIdentity.Face(
            system: line.system, realNames: railways.stations.first { $0.id == "\(line.system)|\(name)" }.map(names) ?? [name], level: level, at: point
        )
        let stood = WorldVector(station.location)
        // The real stations it is: of its name, where it stands, each
        // declared on a line of its system.
        let theirs = railways.stations.compactMap { real -> RealStationIdentity.Face? in
            guard names(real).contains(station.name) else { return nil }
            let at = WorldVector(frame.worldPosition(latitude: real.coordinate.latitude, longitude: real.coordinate.longitude))
            guard (at - stood).length <= RealLineAcquisition.junctionReach,
                  let declared = RealTrackLevel.declaredLines(at: real.chinese).first(where: { $0.hasPrefix("\(real.system.id):") }),
                  let level = RealTrackLevel.declared(line: declared, station: real.chinese)?.level else { return nil }
            return RealStationIdentity.Face(system: real.system.id, realNames: names(real), level: level, at: stood)
        }
        return !theirs.isEmpty && theirs.allSatisfy { RealStationIdentity.relation(own, $0) == .separate }
    }
}
