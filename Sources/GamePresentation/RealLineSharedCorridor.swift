import Foundation
import GameCore

// SHARED-CORRIDOR (decision 1264): a real line that runs part of its way
// on another line's track, crosses another on the flat, is joined to
// another by a curve between stations, or meets others at a station too
// square to stand beside them.
//
// Until now a line bought was laid on a way of its own from end to end.
// Where the real one is not, it was laid apart (Hong Kong's Airport
// Express 25 m beside the Tung Chung Line all the way across the Tsing Ma
// Bridge, decision 753), sold only in part (the Nagasaki Electric
// Tramway's Route 5, which runs on Route 3's track, then Route 1's, and
// crosses Route 1 on the flat, decision 1102), given a depot it does not
// have (the Kagoshima City Tram, whose real trams reach the Taniyama line
// over a curve at Korimoto, decision 1119), or refused (Shin-Osaka, where
// the Shinkansen crosses over the lines below it, decision 1262). Two
// rules answered single cases: a line leaving another's track past a
// station (decision 885, ``RealLineLaying/leavingNode(at:toward:in:)``)
// and one beginning on another's (decision 1032).
//
// This file says each of these as data and works out its geometry in the
// plan, from the lines' ways as they are drawn:
//
// - ``SharedCorridorSpec`` and ``SharedCorridor``: where a line comes onto
//   another's track and where it leaves it, the stations it shares, and a
//   station with two tracks more where one line's trains pass the
//   other's;
// - ``FlatCrossing`` and ``FlatDoubleJunction``: where two tracks cross on
//   the flat, at what angle, how far either way a train on one is in the
//   way of the other, and which crossing a junction of two double tracks
//   has;
// - ``LinkCurve``: a curve joining two tracks between stations, and the
//   two of a triangle;
// - ``VerticalInterchangeRule``: lines that cross at a station at more
//   than half a right angle stand on levels of their own, the track's
//   crossing clearance apart, not side by side as decision 848 lays lines
//   that run along each other;
// - ``RealStationIdentity``: two real stations with different names are
//   two stations however near they are.
//
// Rules and geometry only: nothing here lays track or changes a world,
// and no purchase asks it yet.
//
// Neither reference lays a bought line onto another's track or stacks
// two at a station (decision 809's table): native.

/// Where a real line's track is at a place: under the ground, on it, or
/// over it on a viaduct.
enum RealTrackLevel: Int, Hashable, Sendable, Comparable {
    case underground = -1
    case ground = 0
    case elevated = 1

    static func < (a: RealTrackLevel, b: RealTrackLevel) -> Bool { a.rawValue < b.rawValue }

    /// The real level of a line's station where a map's structure data
    /// does not say it, and which of two lines on one level stands
    /// higher (`tier`), by `<line>|<station>`: Shin-Osaka, where the
    /// Shinkansen's viaduct crosses over the Midosuji Line's and JR's
    /// lines on the ground, and Umeda, where the Midosuji Line is under
    /// the ground and Hankyu's and JR's stations beside it are up on
    /// viaducts.
    ///
    /// Decision 1849: two lines up on viaducts that run along each other
    /// at a station stand side by side where their `tier` is the same,
    /// and one over the other where it is not, the larger above
    /// (``VerticalInterchangeRule/Relation/decked``): a Tokyo Station whose
    /// Chuo Line is (.elevated, 1) and whose Yamanote Line is (.elevated,
    /// 0) stands on two decks. No station here asks for it yet: the Tokyo
    /// lines are declared when their map goes on sale.
    static let declared: [String: (level: RealTrackLevel, tier: Int)] = [
        "jrwest:A|新大阪": (.ground, 0),
        "osakametro:M|新大阪": (.elevated, 0),
        "sanyoshinkansen:SYK|新大阪": (.elevated, 1),
        "tokaidoshinkansen:TK|新大阪": (.elevated, 1),
        "osakametro:M|梅田": (.underground, 0),
        "hankyu:HK|大阪梅田": (.elevated, 0),
        "jrwest:A|大阪": (.elevated, 0),
        "jrwest:O|大阪": (.elevated, 0),
        // Decision 1301: Kyoto Station, where JR Kyoto Line (tracks 0–10)
        // stands on the ground parallel 66 m north of the Tokaido Shinkansen's
        // elevated viaduct (tracks 11–14). Parallel (not crossing), so not a
        // storey, but keeps JR on the ground whichever line is bought first.
        "jrwest:A|京都": (.ground, 0),
        "tokaidoshinkansen:TK|京都": (.elevated, 0),
        // Decision 1303: Haruka stops on Kyoto Track 30 (ground), Shin-Osaka
        // west ground tracks, Umekita Underground at Osaka, and Tennoji's
        // ground cutting beside Loop Line, while Hanwa Line terminates on
        // Tennoji's 5 m upper deck (`Map3DTennojiStation`).
        "jrwest:HRK|京都": (.ground, 0),
        "jrwest:HRK|新大阪": (.ground, 0),
        "jrwest:HRK|大阪": (.underground, 0),
        "osakametro:M|天王寺": (.underground, 0),
        "jrwest:O|天王寺": (.ground, 0),
        "jrwest:HRK|天王寺": (.ground, 0),
        "jrwest:R|天王寺": (.elevated, 0),
        "jrwest:R|日根野": (.ground, 0),
        "jrwest:S|日根野": (.ground, 0),
        "jrwest:HRK|日根野": (.ground, 0),
        // Decision 1333: the Loop Line passes below Hanshin at
        // Nishikujo and above Kintetsu at Tsuruhashi.
        "jrwest:O|西九條": (.elevated, 0),
        "hanshin:HSN|西九條": (.elevated, 1),
        "kintetsu:A|鶴橋": (.elevated, 0),
        "jrwest:O|鶴橋": (.elevated, 1),
        "hanshin:HS|大阪梅田": (.underground, 0),
        "osakametro:M|難波": (.underground, 0),
        "hanshin:HSN|大阪難波": (.underground, 0),
        "kintetsu:A|大阪難波": (.underground, 0),
        // Decision 1349: Keihan's viaduct crosses over the Loop Line's at
        // Kyobashi, and Nankai's over it at Shin-Imamiya. Keihan's
        // Yodoyabashi and its Nakanoshima Line's Naniwabashi and Oebashi,
        // each within 450 m of another, are stations of their own; the
        // Nakanoshima Line passes under the Midosuji Line beside Oebashi.
        "jrwest:O|京橋": (.elevated, 0),
        "keihan:KH|京橋": (.elevated, 1),
        "jrwest:O|新今宮": (.elevated, 0),
        "nankai:NK|新今宮": (.elevated, 1),
        "keihan:KH|淀屋橋": (.underground, 0),
        "keihan:KHN|浪花橋": (.underground, 0),
        "keihan:KHN|大江橋": (.underground, 0),
        // Decision 1823: Minquan West Road, where the Red Line's island
        // (B1) crosses over the Orange Line's (B3), the transfer hall
        // between them. The Orange Line's two branches are one track there
        // (``SharedCorridorSpec/xinzhuangOnLuzhou``).
        "trtc:R|民權西路": (.underground, 1),
        "trtc:O_LUZHOU|民權西路": (.underground, 0),
        "trtc:O_XINZHUANG|民權西路": (.underground, 0),
    ]

    /// ``declared`` for the station `station` of line `line`.
    static func declared(line: String, station: String) -> (level: RealTrackLevel, tier: Int)? {
        declared["\(line)|\(station)"]
    }
}

// MARK: - A line on another's track

/// A stretch of a real line that runs on another line's track: where it
/// comes onto it, where it leaves it, and what it shares on the way.
struct SharedCorridorSpec: Hashable, Sendable {
    /// Where the line comes onto the other's track, or leaves it.
    enum Junction: Hashable, Sendable {
        /// The line begins on the other's track, at its own first station.
        case lineStart
        /// The line ends on it.
        case lineEnd
        /// Just past this station, where each line has platforms of its
        /// own and their ways already run side by side.
        case past(String)
        /// Just before this station, likewise.
        case before(String)
        /// Where their drawn ways come together or part, between these
        /// two stations (the line's or the other's).
        case tracesMeet(after: String, before: String)
        /// Decision 2612: so many metres past this station, the line's or
        /// the other's, where the two are still drawn side by side.
        case beyond(String, metres: Double)
    }

    /// A station on the shared track with two tracks more, where one
    /// line's trains run through the middle without stopping while the
    /// other's stand at the platforms outside them.
    struct Overtaking: Hashable, Sendable {
        let station: String
        /// The line whose trains run through.
        let through: String
        /// The line whose trains stop.
        let stopping: String

        /// Where the four tracks stand across the way from the first
        /// track: the two main tracks (`second` off it, negative on the
        /// left) in the middle for the trains running through, and a
        /// loop `loop` outside each for those that stop, as decision
        /// 605's overtaking station is laid.
        func trackOffsets(second: Double, loop: Double) -> (through: [Double], stopping: [Double]) {
            let outward: Double = second < 0 ? -1 : 1
            return ([0, second], [-outward * abs(loop), second + outward * abs(loop)])
        }
    }

    /// The line that runs on the other's track (``RealBranchLine/id``).
    let line: String
    /// The line whose track it is.
    let host: String
    /// Where the line comes onto it, going up the line's own stops.
    let merge: Junction
    /// Where it leaves it.
    let diverge: Junction
    /// The shared track's main tracks.
    let tracks: Int
    /// The stations on the shared track the line's trains call at, at
    /// the other line's platforms.
    let calls: [String]
    let overtaking: [Overtaking]
    /// Decision 2305: whether the four tracks of the two lines stand at both
    /// ends of the stretch with one line's two outside the other's
    /// (``RealLineLane/Shared``), so each of the line's tracks comes onto
    /// the other's of its own way by a turnout and none crosses another:
    /// ``RealLineLaying/corridorTurnouts(first:second:way:tracks:)``, not
    /// the flying junction.
    let joinsByTurnouts: Bool
    /// Decision 2305: whether it is laid so under the simple rules too: two
    /// lines whose real track is one, laid on one drawing, have no other
    /// ground to lie on.
    let sharesUnderSimpleRules: Bool
    /// Decision 2305: the lane the line is laid in where it cannot be laid on
    /// the other's track, which stands on its own real way (bought first).
    /// `nil` for a line whose way is clear of the other's.
    let besideHost: RealLineLane?
    /// Decision 2386: the lane the line comes up to the other's track in: one
    /// more of the line's (``RealLineLaying/lanesBesideHosts(of:)``), as
    /// ``besideHost`` is where the other is not bought.
    let approach: RealLineLane?
    /// Decision 2386: whether it comes onto the other's track from under its
    /// viaduct (``RealLineLaying/corridorJunction(first:second:way:tracks:isBelow:)``).
    let mergesFromBelow: Bool
    /// Decision 2612: whether it runs on the fast pair of a line of four
    /// tracks (``QuadTrackSpec/laysExpressPair(stops:)``), the outer two, each
    /// of its tracks onto the one of its own way; only where that line has
    /// them.
    let onExpressPair: Bool
    /// Decision 2612: how far apart, in metres, the two drawn ways still count
    /// as one track; `nil` for ``RealLineLaying/corridorTogether``.
    let together: Double?

    init(
        line: String, host: String, merge: Junction, diverge: Junction, tracks: Int = 2, calls: [String] = [], overtaking: [Overtaking] = [],
        joinsByTurnouts: Bool = false, sharesUnderSimpleRules: Bool = false, mergesFromBelow: Bool = false, besideHost: RealLineLane? = nil, approach: RealLineLane? = nil,
        onExpressPair: Bool = false, together: Double? = nil
    ) {
        self.line = line
        self.host = host
        self.merge = merge
        self.diverge = diverge
        self.tracks = tracks
        self.calls = calls
        self.overtaking = overtaking
        self.joinsByTurnouts = joinsByTurnouts
        self.sharesUnderSimpleRules = sharesUnderSimpleRules
        self.besideHost = besideHost
        self.approach = approach
        self.mergesFromBelow = mergesFromBelow
        self.onExpressPair = onExpressPair
        self.together = together
    }
}

extension SharedCorridorSpec {
    /// Hong Kong's Airport Express on the Tung Chung Line's track: four
    /// tracks side by side from Kowloon to Tsing Yi, each line its own
    /// pair and its own platforms, then one pair for both from west of
    /// Tsing Yi, over the Lantau Link (the Tsing Ma Bridge, the Ma Wan
    /// viaduct and the Kap Shui Mun Bridge: two tracks on the lower
    /// deck), to where the Airport Express turns off for the airport
    /// between Siu Ho Wan and Tung Chung. At Sunny Bay the Airport
    /// Express runs through the middle while the Tung Chung Line's
    /// trains stand at the platforms outside.
    static let airportExpressOnTungChung = SharedCorridorSpec(
        line: "hkmtr:AEL", host: "hkmtr:TCL", merge: .past("青衣"), diverge: .tracesMeet(after: "欣澳", before: "東涌"),
        overtaking: [Overtaking(station: "欣澳", through: "hkmtr:AEL", stopping: "hkmtr:TCL")]
    )

    /// The Nagasaki Electric Tramway's Route 5 on Route 3's track, from
    /// Hotarujaya to where Route 3 turns off for Sakuramachi before
    /// Shiyakusho (City Hall), where each has a stop of its own.
    static let nagasakiRoute5OnRoute3 = SharedCorridorSpec(
        line: "nagasakitram:5", host: "nagasakitram:3", merge: .lineStart, diverge: .tracesMeet(after: "諏訪神社", before: "市役所"),
        calls: ["螢茶屋", "新中川町", "新大工町", "諏訪神社"]
    )

    /// Route 5 on Route 1's track: from the triangle at Nishihamanomachi,
    /// where Route 5 has a stop of its own on its branch just before it
    /// comes onto Route 1's, through Shinchi Chinatown, whose stop the two
    /// share, to the junction past it where Route 1 turns right for
    /// Dejima and Route 5 runs straight on to Ishibashi.
    static let nagasakiRoute5OnRoute1 = SharedCorridorSpec(
        line: "nagasakitram:5", host: "nagasakitram:1",
        merge: .past("西濱町"), diverge: .tracesMeet(after: "新地中華街", before: "醫療中心"),
        calls: ["新地中華街"]
    )

    /// Decision 2612: Limited Express Haruka on the JR Kyoto Line's fast
    /// pair, the outer two of its four tracks, from past Kyoto, where it has
    /// Track 30, to past Suita, where the Umeda Freight Line turns off for
    /// Shin-Osaka's west side and Osaka's underground platforms, its own two
    /// tracks from there. It calls nowhere between. Its drawing, the freight
    /// line's, swings 40 m out at the Katsura River. Beside a Kyoto Line of
    /// two tracks it keeps its own (``RealBranchLine/overseasCorridors``).
    static let harukaOnKyoto = SharedCorridorSpec(
        line: "jrwest:HRK", host: "jrwest:A", merge: .past("京都"), diverge: .beyond("吹田", metres: 1_700),
        onExpressPair: true, together: 42
    )

    /// Decision 2386: Limited Express Haruka on the Hanwa Line's track, from
    /// where the two are drawn together past Tennoji through Hineno, whose
    /// platforms it calls at, and on over the junction the Kansai Airport
    /// Line leaves there, as the real one runs. Out of the cutting at Tennoji
    /// it comes up from under the Hanwa Line's viaduct. Decision 2416: the
    /// Hanwa Line's trains stand aside for it on the loops of
    /// ``RealBranchLine/hanwaPassingStations``; without the Hanwa Line it
    /// keeps its own two tracks 35 m beside (`besideHost`, decision 1781).
    static let harukaOnHanwa = SharedCorridorSpec(
        line: "jrwest:HRK", host: "jrwest:R", merge: .tracesMeet(after: "天王寺", before: "美章園"), diverge: .past("日根野"),
        calls: ["日根野"], mergesFromBelow: true, besideHost: RealLineLane(beside: "jrwest:R", offset: 35, turnCosine: 0.92),
        approach: RealLineLane(beside: "jrwest:R", offset: 15, turnCosine: 0.92)
    )

    /// Decision 1303: Limited Express Haruka running on the Kansai Airport
    /// Line's track from past Hineno across Sky Gate Bridge into Kansai
    /// Airport Tracks 3–4, passing Rinku Town without calling.
    static let harukaOnKanku = SharedCorridorSpec(
        line: "jrwest:HRK", host: "jrwest:S", merge: .past("日根野"), diverge: .lineEnd
    )

    /// Decision 2305: Nankai's Airport Line and JR's Kansai Airport Line on
    /// the one pair of tracks of Sky Gate Bridge R's lower deck, from past
    /// Rinku Town to short of Kansai Airport, each its own platforms at both
    /// stations: whichever is bought second runs on the track of the first
    /// (Haruka on JR's, as before).
    static let nankaiOnKanku = SharedCorridorSpec(
        line: "nankai:NKA", host: "jrwest:S", merge: .past("臨空城"), diverge: .before("關西機場"),
        joinsByTurnouts: true, sharesUnderSimpleRules: true
    )
    static let kankuOnNankai = SharedCorridorSpec(
        line: "jrwest:S", host: "nankai:NKA", merge: .past("臨空城"), diverge: .before("關西機場"),
        joinsByTurnouts: true, sharesUnderSimpleRules: true, besideHost: RealLineLane(beside: "nankai:NKA", offset: -25, turnCosine: 0.5)
    )

    /// Decision 1823: the Zhonghe–Xinlu Line's Xinzhuang branch on the
    /// Luzhou branch's track, from the line's south end to past Daqiaotou,
    /// where the two part. Neither is for sale, so it is not one of
    /// ``declared``, which the purchase reads: the demo's real lines ask it.
    static let xinzhuangOnLuzhou = SharedCorridorSpec(
        line: "trtc:O_XINZHUANG", host: "trtc:O_LUZHOU", merge: .lineStart, diverge: .tracesMeet(after: "大橋頭", before: "台北橋")
    )

    /// The real stretches of shared track.
    static let declared = [airportExpressOnTungChung, nagasakiRoute5OnRoute3, nagasakiRoute5OnRoute1, harukaOnKyoto, harukaOnHanwa, harukaOnKanku, nankaiOnKanku, kankuOnNankai]

    /// The stretches line `line` runs on another's track, in its order.
    static func declared(of line: String) -> [SharedCorridorSpec] {
        declared.filter { $0.line == line }
    }

    /// Decision 2386: where it ends past a station the line calls at on the
    /// other's platforms, the same stretch ending before that station, where
    /// the line then has platforms of its own; `nil` for any other.
    var leavingBeforeItsLastCall: SharedCorridorSpec? {
        guard case .past(let name) = diverge, calls.last == name else { return nil }
        return SharedCorridorSpec(
            line: line, host: host, merge: merge, diverge: .before(name), tracks: tracks, calls: calls.dropLast(), overtaking: overtaking,
            joinsByTurnouts: joinsByTurnouts, sharesUnderSimpleRules: sharesUnderSimpleRules, mergesFromBelow: mergesFromBelow, besideHost: besideHost, approach: approach,
            onExpressPair: onExpressPair, together: together
        )
    }

    /// The stations its junctions are named by: the shared track begins
    /// or ends beside them.
    var junctionStops: [String] {
        [merge, diverge].flatMap { junction -> [String] in
            switch junction {
            case .lineStart, .lineEnd: []
            case .past(let name), .before(let name), .beyond(let name, _): [name]
            case .tracesMeet(let after, let before): [after, before]
            }
        }
    }
}

/// A line as it is drawn in the plan: its way and where its stations are.
struct DrawnLine: Sendable {
    let path: WorldPath
    let stops: [(name: String, point: WorldVector)]

    init(path: WorldPath, stops: [(name: String, point: WorldVector)]) {
        self.path = path
        self.stops = stops
    }

    func point(of name: String) -> WorldVector? {
        stops.first { $0.name == name }?.point
    }
}

/// Where a line comes onto another's track and leaves it, worked out from
/// the two lines' drawn ways (decision 1264).
enum SharedCorridor {
    /// A junction of the two lines.
    struct Place: Hashable, Sendable {
        /// How far along the line's own way it is, and along the other's.
        let lineAlong: Double
        let hostAlong: Double
        /// Its place in the plan, on the other line's way.
        let point: WorldVector
        /// The way the line's trains run on the other's track there,
        /// going up the line's stops.
        let way: WorldVector
        /// How far apart the two drawn ways are there.
        let gap: Double

        /// Its node, at height `z`.
        func node(z: Int64 = 0) -> WorldCoordinate { point.coordinate(z: z) }
    }

    enum Issue: Hashable, Sendable {
        /// A junction names a station neither line has.
        case unknownStation(String)
        /// The drawn ways are not together at the station the junction
        /// says they share.
        case tracesNeverMeet(after: String, before: String)
        /// The line leaves the track before it comes onto it.
        case backwards
        /// Inside the stretch the drawn ways are further apart than the
        /// reach: `by`, at `lineAlong` along the line's.
        case apart(lineAlong: Double, by: Double)
        /// The line is said to call at a station outside the stretch.
        case callOutside(String)
    }

    struct Solution: Sendable {
        let spec: SharedCorridorSpec
        /// Where it comes onto the track; `nil` where it begins on it.
        let merge: Place?
        /// Where it leaves it; `nil` where it ends on it.
        let diverge: Place?
        /// The stretch along the line's own way.
        let from: Double
        let to: Double
        /// The other line's stations on the stretch, in the line's order.
        let sharedStops: [String]
        /// The most the two drawn ways stand apart inside it.
        let widest: Double
        let issues: [Issue]

        var length: Double { to - from }
    }

    /// The stretch `spec` says, between `line` and `host` as drawn. Their
    /// ways count as together within `reach` of each other; a junction is
    /// no nearer a station of the shared track than `clear` (half its
    /// platform and the room kept between a platform and a node), and the
    /// ways are compared every `step`.
    static func solve(
        _ spec: SharedCorridorSpec, line: DrawnLine, host: DrawnLine, reach: Double, clear: Double,
        step: Double = 10 * RealLineAcquisition.metre
    ) -> Solution {
        var issues: [Issue] = []
        let near = WorldPath.Near(host.path, reach: reach)
        func gap(at along: Double) -> Double? { near.nearest(line.path.point(at: along))?.away }
        func along(of name: String) -> Double? {
            guard let point = line.point(of: name) ?? host.point(of: name) else {
                issues.append(.unknownStation(name))
                return nil
            }
            return line.path.nearest(point).along
        }
        // Between a sample where the ways are together and one where they
        // are not, where they part to within half a metre.
        func edge(together: Double, apart: Double) -> Double {
            var low = together, high = apart
            while abs(high - low) > RealLineAcquisition.metre / 2 {
                let middle = (low + high) / 2
                if gap(at: middle) != nil { low = middle } else { high = middle }
            }
            return low
        }
        // How far the ways stay together from `start` toward `limit`.
        func together(from start: Double, toward limit: Double) -> Double? {
            guard gap(at: start) != nil else { return nil }
            let direction: Double = limit >= start ? 1 : -1
            var last = start
            while abs(limit - last) > 0 {
                let next = abs(limit - last) <= step ? limit : last + direction * step
                guard gap(at: next) != nil else { return edge(together: last, apart: next) }
                last = next
            }
            return limit
        }
        // Each junction: where along the line it is, and from where on the
        // ways must be together.
        func place(_ junction: SharedCorridorSpec.Junction, merging: Bool) -> (at: Double, together: Double, isEnd: Bool)? {
            switch junction {
            case .lineStart: return (0, 0, true)
            case .lineEnd:
                // Drawn paths extend ~100 m past a line's last stop as a
                // tangent overrun; check closeness up to the terminal stop
                // itself rather than past the buffer stops.
                let end = line.stops.last.map { line.path.nearest($0.point).along } ?? line.path.length
                return (line.path.length, end, true)
            case .past(let name):
                return along(of: name).map { (min($0 + clear, line.path.length), min($0 + clear, line.path.length), false) }
            case .before(let name):
                return along(of: name).map { (max($0 - clear, 0), max($0 - clear, 0), false) }
            case .beyond(let name, let metres):
                return along(of: name).map {
                    let at = min($0 + metres * RealLineAcquisition.metre, line.path.length)
                    return (at, at, false)
                }
            case .tracesMeet(let after, let before):
                guard let low = along(of: after), let high = along(of: before) else { return nil }
                // Coming onto the track, the ways are together at the later
                // station and back to where they met; leaving it, from
                // the earlier one on to where they part.
                guard let met = merging ? together(from: high, toward: low) : together(from: low, toward: high) else {
                    issues.append(.tracesNeverMeet(after: after, before: before))
                    return nil
                }
                let at = merging ? max(min(met, high - clear), min(low + clear, high)) : min(max(met, low + clear), max(high - clear, low))
                return (at, met, false)
            }
        }
        let merge = place(spec.merge, merging: true), diverge = place(spec.diverge, merging: false)
        guard let merge, let diverge else {
            return Solution(spec: spec, merge: nil, diverge: nil, from: 0, to: 0, sharedStops: [], widest: 0, issues: issues)
        }
        if diverge.at <= merge.at { issues.append(.backwards) }
        func found(_ place: (at: Double, together: Double, isEnd: Bool)) -> Place? {
            guard !place.isEnd else { return nil }
            let point = line.path.point(at: place.at)
            let onHost = host.path.nearest(point)
            let hostWay = host.path.tangent(at: onHost.along)
            let way = hostWay.dot(line.path.tangent(at: place.at)) >= 0 ? hostWay : hostWay.reversed
            return Place(lineAlong: place.at, hostAlong: onHost.along, point: host.path.point(at: onHost.along), way: way, gap: onHost.away)
        }
        // Together all the way between where they met and where they part.
        var widest = 0.0
        let low = max(merge.at, merge.together), high = min(diverge.at, diverge.together)
        var sample = low
        while sample <= high {
            if let away = gap(at: sample) {
                widest = max(widest, away)
            } else {
                issues.append(.apart(lineAlong: sample, by: host.path.nearest(line.path.point(at: sample)).away))
                break
            }
            sample += step
        }
        let shared = host.stops.compactMap { stop -> (name: String, along: Double)? in
            let on = line.path.nearest(stop.point)
            return on.away <= reach && on.along >= merge.at && on.along <= diverge.at ? (stop.name, on.along) : nil
        }.sorted { $0.along < $1.along }.map(\.name)
        for name in spec.calls where !shared.contains(name) { issues.append(.callOutside(name)) }
        return Solution(
            spec: spec, merge: found(merge), diverge: found(diverge), from: merge.at, to: diverge.at,
            sharedStops: shared, widest: widest, issues: issues
        )
    }
}

// MARK: - Crossing on the flat

/// Where two tracks cross at one level (a diamond, decision 887).
enum FlatCrossing {
    struct Crossing: Hashable, Sendable {
        /// How far along each way it is.
        let alongA: Double
        let alongB: Double
        let point: WorldVector
        /// The sine of the angle they cross at.
        let sine: Double

        /// The angle they cross at, 0 to a right angle.
        var angle: Double { asin(min(1, max(0, sine))) }

        /// Whether the game lays a diamond there: no flatter than
        /// ``NetworkDiamond/minimumSine`` (1 in 4).
        var canBeLaid: Bool { sine >= NetworkDiamond.minimumSine }

        /// Its node, at height `z`.
        func node(z: Int64 = 0) -> WorldCoordinate { point.coordinate(z: z) }

        /// How far from the crossing along either track a train is still
        /// in the way of one on the other, each `halfWidth` to either side
        /// of its track: the two strips overlap out to
        /// `halfWidth / tan(angle / 2)`, a train's half width where they
        /// cross square and further the flatter they cross.
        func foulingReach(halfWidth: Double) -> Double {
            halfWidth / tan(max(angle, 0.001) / 2)
        }

        /// Whether the crossing stands clear of each way's other nodes
        /// (turnouts and platform ends, `nodesA` and `nodesB` along each):
        /// `spacing` from every one, as the game's tool keeps a diamond
        /// from a track's ends (``NetworkBuilding/minimumSpacing``).
        func isClear(ofA nodesA: [Double], ofB nodesB: [Double], spacing: Double = Double(NetworkBuilding.minimumSpacing)) -> Bool {
            nodesA.allSatisfy { abs($0 - alongA) >= spacing } && nodesB.allSatisfy { abs($0 - alongB) >= spacing }
        }
    }

    /// Every place way `a` crosses way `b`, in `a`'s order; ways that only
    /// run along each other cross nowhere.
    static func crossings(of a: WorldPath, with b: WorldPath) -> [Crossing] {
        var found: [Crossing] = []
        for i in a.points.indices.dropLast() {
            let p = a.points[i], r = a.points[i + 1] - p
            for j in b.points.indices.dropLast() {
                let q = b.points[j], s = b.points[j + 1] - q
                let denominator = r.x * s.y - r.y * s.x
                let lengths = r.length * s.length
                guard lengths > 0, denominator != 0 else { continue }
                let u = ((q.x - p.x) * s.y - (q.y - p.y) * s.x) / denominator
                let v = ((q.x - p.x) * r.y - (q.y - p.y) * r.x) / denominator
                guard (0...1).contains(u), (0...1).contains(v) else { continue }
                let crossing = Crossing(
                    alongA: a.distances[i] + u * r.length, alongB: b.distances[j] + v * s.length,
                    point: p + r * u, sine: abs(denominator) / lengths
                )
                // A crossing at a point two segments share is found once.
                if let last = found.last, abs(last.alongA - crossing.alongA) < 1, abs(last.alongB - crossing.alongB) < 1 { continue }
                found.append(crossing)
            }
        }
        return found.sorted { $0.alongA < $1.alongA }
    }
}

/// The diamond of a junction of two double tracks on the flat: where two
/// lines that share a pair of tracks part, the turning line's track on
/// the outside of the turn crosses the other line's track on the inside.
enum FlatDoubleJunction {
    /// Which trains meet at the diamond.
    enum Conflict: Hashable, Sendable {
        /// Trains turning off, away from the junction, cross those of the
        /// straight line coming toward it.
        case turningOutAcrossStraightIn
        /// Trains coming off the turning line cross those of the straight
        /// line running away from the junction.
        case turningInAcrossStraightOut
    }

    struct Diamond: Hashable, Sendable {
        let point: WorldVector
        /// The sine of the angle the two tracks cross at.
        let sine: Double
        /// Whether the turning line turns to the right of the other.
        let turnsRight: Bool
        let conflict: Conflict
        /// How far along the turning line's track from the junction.
        let alongTurning: Double

        var canBeLaid: Bool { sine >= NetworkDiamond.minimumSine }

        /// Its node, at height `z`.
        func node(z: Int64 = 0) -> WorldCoordinate { point.coordinate(z: z) }
    }

    /// The diamond of the junction at `vertex`, where the two lines' centre
    /// lines part: one runs on along `straight`, the other along `turning`
    /// (both away from the shared track), each line's two tracks `spacing`
    /// apart. `keepsLeft` says which track a train takes. `nil` where the
    /// two run on the same way, or straight back.
    static func diamond(at vertex: WorldVector, straight: WorldVector, turning: WorldVector, spacing: Double, keepsLeft: Bool) -> Diamond? {
        let h = straight.unit, b = turning.unit
        let cross = h.normal.dot(b), cosine = h.dot(b)
        let sine = abs(cross)
        guard sine > 0.01 else { return nil }
        let side: Double = cross > 0 ? 1 : -1
        // The turning line's outside track, `spacing / 2` off its centre
        // line away from the turn, meets the other's inside track this
        // far from the junction: half the spacing over tan(turn / 2).
        let along = spacing / 2 * (1 + cosine) / sine
        let point = vertex - b.normal * (side * spacing / 2) + b * along
        // A train keeping left takes the left track going away from the
        // junction: the outside one where the line turns right.
        let runsOut = (side > 0) == keepsLeft
        return Diamond(
            point: point, sine: sine, turnsRight: side > 0,
            conflict: runsOut ? .turningOutAcrossStraightIn : .turningInAcrossStraightOut, alongTurning: along
        )
    }
}

/// A junction of two double tracks on the flat, as data.
struct FlatDoubleJunctionSpec: Hashable, Sendable {
    /// The line that runs straight on, and the one that turns off.
    let straight: String
    let turning: String
    /// The last station they share before they part.
    let past: String
    let keepsLeft: Bool

    /// The Nagasaki Electric Tramway's junction past Shinchi Chinatown
    /// (the old Tsukimachi): Route 5 runs straight on to Ishibashi and
    /// Route 1 turns right for Dejima and Nagasaki Station; trams keep
    /// left, so Route 1's trams toward Nagasaki Station cross the track
    /// of Route 5's coming from Ishibashi.
    static let nagasakiTsukimachi = FlatDoubleJunctionSpec(straight: "nagasakitram:5", turning: "nagasakitram:1", past: "新地中華街", keepsLeft: true)

    static let declared = [nagasakiTsukimachi]
}

// MARK: - A curve joining two lines

/// A curve joining two lines between stations, as data.
struct LinkCurveSpec: Hashable, Sendable {
    /// The name its runs are found by.
    let id: String
    /// The line it leaves, past this station of it.
    let from: String
    let after: String
    /// The line it joins, and the station of that line its trams reach
    /// first.
    let onto: String
    let toward: String
    /// The stations by the junction its trams do not pass.
    let skips: [String]

    /// The Kagoshima City Tram's curve at Korimoto from the Toso line
    /// (Route 2, from Nakagori) onto the Taniyama line (Route 1) toward
    /// Taniyama: with the curve Route 2 takes to Korimoto's platforms and
    /// the Taniyama line itself, the third side of a triangle. The
    /// operator runs it as a route of its own, 21 trams south and 11
    /// north on a weekday: trams out of the depot by Kanda in the early
    /// morning, back to it at night, and a few through between
    /// Kagoshima-eki-mae and Taniyama. They call at Korimoto-minami and
    /// do not pass Korimoto's platforms.
    static let kagoshimaKorimotoSouth = LinkCurveSpec(
        id: "kagoshimatram:1860", from: "kagoshimatram:2", after: "中郡", onto: "kagoshimatram:1", toward: "郡元南側", skips: ["郡元"]
    )

    static let declared = [kagoshimaKorimotoSouth]
}

/// A curve from one track onto another (decision 1264).
enum LinkCurve {
    /// An arc touching two straight ways.
    struct Fillet: Hashable, Sendable {
        /// Where the two ways meet.
        let vertex: WorldVector
        /// Where it leaves the first way and where it comes onto the
        /// second.
        let start: WorldVector
        let end: WorldVector
        let centre: WorldVector
        let radius: Double
        /// How far it turns, in radians.
        let turn: Double
        let turnsRight: Bool

        /// How far before and past the vertex it leaves and joins.
        var tangentLength: Double { radius * tan(turn / 2) }
        var length: Double { radius * turn }

        /// Its way, a point every `spacing` or so.
        func path(spacing: Double = 2 * RealLineAcquisition.metre) -> WorldPath {
            let count = max(2, Int((length / max(spacing, 1)).rounded(.up)))
            let arm = start - centre
            return WorldPath((0...count).map { index in
                let angle = (turnsRight ? 1 : -1) * turn * Double(index) / Double(count)
                let c = cos(angle), s = sin(angle)
                return centre + WorldVector(x: arm.x * c - arm.y * s, y: arm.x * s + arm.y * c)
            })
        }
    }

    /// The arc of `radius` from a track through `point` running along
    /// `heading` onto one through `other` running along `onward`. `nil`
    /// where the two run the same way or straight back, or the arc would
    /// begin before `point`.
    static func fillet(from point: WorldVector, heading: WorldVector, onto other: WorldVector, onward: WorldVector, radius: Double) -> Fillet? {
        let d1 = heading.unit, d2 = onward.unit
        let cross = d1.normal.dot(d2)
        guard abs(cross) > 0.01, radius > 0 else { return nil }
        // Where the first way meets the second.
        let toOther = other - point
        let t = toOther.dot(d2.normal) / d1.dot(d2.normal)
        let vertex = point + d1 * t
        let turn = d1.angle(to: d2)
        let tangent = radius * tan(turn / 2)
        guard t >= tangent else { return nil }
        let right = cross > 0
        let start = vertex - d1 * tangent
        return Fillet(
            vertex: vertex, start: start, end: vertex + d2 * tangent, centre: start + d1.normal * (right ? radius : -radius),
            radius: radius, turn: turn, turnsRight: right
        )
    }

    /// The largest radius of a curve turning `turn` radians that leaves
    /// and joins within `room` of the vertex.
    static func largestRadius(turn: Double, room: Double) -> Double {
        room / tan(turn / 2)
    }

    /// The two curves of a triangle: a track coming to another line's way
    /// and joining it both ways.
    struct Wye: Sendable {
        /// Where the track's way meets the line's, and how far along the
        /// line that is.
        let vertex: WorldVector
        let vertexAlong: Double
        /// The curve toward the line's end, and the one toward its start.
        let toward: Fillet
        let back: Fillet

        /// How far along the line each curve joins it.
        var towardAlong: Double { vertexAlong + toward.tangentLength }
        var backAlong: Double { vertexAlong - back.tangentLength }
    }

    /// The triangle of a track through `point` running along `heading`
    /// that meets the line `through` within `reach`, each curve of
    /// `radius`. `nil` where it does not reach the line or a curve does
    /// not fit.
    static func wye(
        from point: WorldVector, heading: WorldVector, onto through: WorldPath, radius: Double,
        reach: Double = 1_000 * RealLineAcquisition.metre
    ) -> Wye? {
        let ray = WorldPath([point, point + heading.unit * reach])
        guard let crossing = FlatCrossing.crossings(of: ray, with: through).first else { return nil }
        let way = through.tangent(at: crossing.alongB)
        guard let toward = fillet(from: point, heading: heading, onto: crossing.point, onward: way, radius: radius),
              let back = fillet(from: point, heading: heading, onto: crossing.point, onward: way.reversed, radius: radius) else { return nil }
        return Wye(vertex: crossing.point, vertexAlong: crossing.alongB, toward: toward, back: back)
    }
}

// MARK: - Lines crossing at a station

/// How lines that meet at one station stand (decision 1264): those that
/// run along each other side by side at one height (decision 848), those
/// that cross it at more than ``crossingAngle`` on levels of their own,
/// the track's crossing clearance apart; and, since decision 1849, those
/// that run along each other on viaducts of different tiers one over the
/// other, as far apart.
struct VerticalInterchangeRule: Hashable, Sendable {
    /// A line at the station.
    struct Line: Hashable, Sendable {
        let id: String
        /// Its station's point and the way it runs there.
        let at: WorldVector
        let way: WorldVector
        /// Where its real track is there.
        let level: RealTrackLevel
        /// Of two lines on one level, the one with the larger stands
        /// higher (``RealTrackLevel/declared``).
        let tier: Int
        /// How far either way from its point its station's level track
        /// reaches (half its platform and its loops).
        let extent: Double

        init(id: String, at: WorldVector, way: WorldVector, level: RealTrackLevel, tier: Int = 0, extent: Double) {
            self.id = id
            self.at = at
            self.way = way
            self.level = level
            self.tier = tier
            self.extent = extent
        }
    }

    enum Relation: Hashable, Sendable {
        /// They run along each other within reach: side by side at one
        /// height, an island between them (decision 848).
        case sideBySide
        /// Decision 1849: they run along each other within reach, both up
        /// on viaducts and their tiers not the same: one deck over the
        /// other, the larger tier above.
        case decked
        /// One crosses the other within their stations: on levels of
        /// their own.
        case stacked
        /// Neither: each as its own line is.
        case apart
    }

    enum Issue: Hashable, Sendable {
        /// Two lines that cross are both said to be on the ground.
        case sameLevelCrossing(String, String)
        /// A line's height is outside what track may stand at.
        case outOfRange(String)
    }

    struct Assignment: Hashable, Sendable {
        let id: String
        /// Its platforms' height over the ground there, in world units.
        let height: Double
        let level: RealTrackLevel
        /// Which of the station's levels it is on, the lowest 0.
        let storey: Int
    }

    struct Arrangement: Sendable {
        let assignments: [Assignment]
        let issues: [Issue]

        func height(of id: String) -> Double? { assignments.first { $0.id == id }?.height }
        var storeys: Int { Set(assignments.map(\.storey)).count }
    }

    /// Steeper than this two lines cross: half a right angle. Shin-Osaka's
    /// Shinkansen crosses JR's lines at 54° and the Midosuji Line at 67°.
    var crossingAngle = Double.pi / 4
    /// No steeper than this they run along each other: the angle whose
    /// cosine is 0.9, as the purchase counts another line's track as
    /// along a line's way.
    var alongAngle = acos(0.9)
    /// The least height between two levels: the track's crossing
    /// clearance (``TrackStructure/clearance``, 8 m).
    var clearance = Double(TrackStructure.clearance)
    /// The least height between a tunnel and a tunnel it crosses under
    /// (decision 1722): ``clearance`` in ``standard``, and GameCore's
    /// clearance of two tunnels (decision 1709,
    /// ``TrackStructure/requiredClearance(between:and:)``, 6 m) in
    /// ``graded``.
    var tunnelClearance = Double(TrackStructure.clearance)
    /// How near a line's way another's station must be to stand beside it
    /// (``RealLineLaying/sharedEndReach``).
    var besideReach = RealLineLaying.sharedEndReach
    /// How high a station on its line's real viaduct stands
    /// (``RealLineAcquisition/viaductStation``), and how deep one in its
    /// real tunnel (``TrackRise/carriedDepth``).
    var elevated = RealLineAcquisition.viaductStation
    var underground = TrackRise.carriedDepth

    static let standard = VerticalInterchangeRule()

    /// Decision 1722: ``standard`` with a tunnel under a tunnel the two
    /// tunnels' clearance apart: the storeys of a station whose lines
    /// grade their clearance (``RealLineLaying/gradedSystems``), as the
    /// Tokyo subways' stations under each other are.
    static let graded: VerticalInterchangeRule = {
        var rule = VerticalInterchangeRule()
        rule.tunnelClearance = Double(TrackStructure.requiredClearance(between: TrackSectionKind.tunnel, and: .tunnel))
        return rule
    }()

    /// The angle between two lines' ways, 0 to a right angle.
    func angle(_ a: Line, _ b: Line) -> Double {
        let angle = a.way.angle(to: b.way)
        return min(angle, Double.pi - angle)
    }

    func relation(_ a: Line, _ b: Line) -> Relation {
        let angle = angle(a, b)
        let between = b.at - a.at
        if angle <= alongAngle {
            let aside = max(abs(between.dot(a.way.unit.normal)), abs(between.dot(b.way.unit.normal)))
            guard aside <= besideReach, abs(between.dot(a.way.unit)) <= max(a.extent, b.extent) else { return .apart }
            return a.level == .elevated && b.level == .elevated && a.tier != b.tier ? .decked : .sideBySide
        }
        guard angle > crossingAngle else { return .apart }
        // Where their ways cross, within both stations.
        let da = a.way.unit, db = b.way.unit
        let t = between.dot(db.normal) / da.dot(db.normal)
        let crossing = a.at + da * t
        return abs(t) <= a.extent && (crossing - b.at).length <= b.extent ? .stacked : .apart
    }

    /// The height of each of `lines` at the station, the ground there at
    /// `ground`: a line on the ground at it, one on a viaduct at least
    /// ``elevated`` over it and ``clearance`` over every line it crosses
    /// or decks over (decision 1849) below it, one in a tunnel at least
    /// ``underground`` under it and ``clearance`` under every line it
    /// crosses above it (``tunnelClearance`` under one in a tunnel,
    /// decision 1722); lines side by side at one height.
    func heights(of lines: [Line], ground: Double = 0) -> Arrangement {
        var issues: [Issue] = []
        // Lines side by side on one level are one group.
        var group = Array(lines.indices)
        func root(_ index: Int) -> Int {
            var index = index
            while group[index] != index { index = group[index] }
            return index
        }
        for i in lines.indices {
            for j in lines.indices where j > i && lines[i].level == lines[j].level && relation(lines[i], lines[j]) == .sideBySide {
                group[root(j)] = root(i)
            }
        }
        let roots = Set(lines.indices.map(root))
        func members(_ r: Int) -> [Int] { lines.indices.filter { root($0) == r } }
        func crosses(_ r: Int, _ s: Int) -> Bool {
            members(r).contains { i in
                members(s).contains { j in
                    let relation = relation(lines[i], lines[j])
                    return relation == .stacked || relation == .decked
                }
            }
        }
        func tier(_ r: Int) -> Int { members(r).map { lines[$0].tier }.max() ?? 0 }
        func name(_ r: Int) -> String { members(r).map { lines[$0].id }.min() ?? "" }
        func ordered(_ level: RealTrackLevel) -> [Int] {
            roots.filter { lines[$0].level == level }.sorted { (tier($0), name($0)) < (tier($1), name($1)) }
        }
        var height: [Int: Double] = [:]
        let grounded = ordered(.ground)
        for r in grounded { height[r] = ground }
        for (index, r) in grounded.enumerated() {
            for s in grounded.dropFirst(index + 1) where crosses(r, s) { issues.append(.sameLevelCrossing(name(r), name(s))) }
        }
        // Viaducts from the lowest up, each over what it crosses and the
        // decks under it.
        for r in ordered(.elevated) {
            let below = roots.filter { height[$0] != nil && crosses(r, $0) }.compactMap { height[$0] }.max()
            height[r] = max(ground + elevated, below.map { $0 + clearance } ?? -.infinity)
        }
        // Tunnels from the highest down, each under what it crosses.
        for r in ordered(.underground).reversed() {
            let above = roots.filter { height[$0] != nil && crosses(r, $0) }.compactMap { s in
                height[s].map { $0 - (lines[s].level == .underground ? tunnelClearance : clearance) }
            }.min()
            height[r] = min(ground - underground, above ?? .infinity)
        }
        let range = RailwayNetwork.heightRange
        let levels = Set(height.values).sorted()
        let assignments = lines.indices.map { index -> Assignment in
            let at = height[root(index)] ?? ground
            if at < Double(range.lowerBound) || at > Double(range.upperBound) { issues.append(.outOfRange(lines[index].id)) }
            return Assignment(id: lines[index].id, height: at, level: lines[index].level, storey: levels.firstIndex(of: at) ?? 0)
        }
        return Arrangement(assignments: assignments, issues: issues)
    }
}

// MARK: - Stations beside each other

/// Whether two real stations near each other are one station (decision
/// 1264). A line's station joins a station of the company's within
/// ``RealLineAcquisition/junctionReach`` (decision 400); two real
/// stations with different names that near (the Midosuji Line's Umeda
/// and Hankyu's Osaka-umeda, 300 m apart) are not one station.
enum RealStationIdentity {
    /// A station as one line has it.
    struct Face: Hashable, Sendable {
        let system: String
        /// Its real names (in each language the game shows): empty for a
        /// station the player built, which has no real name to differ by.
        let realNames: Set<String>
        let level: RealTrackLevel
        let at: WorldVector

        init(system: String, realNames: Set<String>, level: RealTrackLevel, at: WorldVector) {
            self.system = system
            self.realNames = realNames
            self.level = level
            self.at = at
        }
    }

    enum Relation: Hashable, Sendable {
        /// One station: the second line's platforms join the first's.
        case same
        /// One station by name, a viaduct's platforms over a tunnel's:
        /// each on its own level (decision 975: Hakata).
        case ownLevels
        /// Two stations.
        case separate
    }

    /// How two stations stand to each other. Names are compared whole: a
    /// name that is part of the other (梅田, 大阪梅田) is another name.
    static func relation(_ a: Face, _ b: Face, reach: Double = RealLineAcquisition.junctionReach) -> Relation {
        guard (a.at - b.at).length <= reach else { return .separate }
        if !a.realNames.isEmpty, !b.realNames.isEmpty, a.realNames.isDisjoint(with: b.realNames) { return .separate }
        return Set([a.level, b.level]) == [.elevated, .underground] ? .ownLevels : .same
    }

    /// Whether a line's station may take station `b`'s platforms' place
    /// as its own.
    static func joins(_ a: Face, _ b: Face, reach: Double = RealLineAcquisition.junctionReach) -> Bool {
        relation(a, b, reach: reach) == .same
    }
}
