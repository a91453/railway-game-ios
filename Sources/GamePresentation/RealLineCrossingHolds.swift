import GameCore

/// Decision 2459: where two real lines cross between their stations, the
/// height one of them keeps there, whichever is bought first.
///
/// The laying holds a line clear of the track the company has, over it where
/// the line runs above it there and under it where it runs below
/// (``RealLineLaying/crossingLevels(of:along:rise:right:ground:work:)``). With
/// neither line held, two on about one level are stacked by the order they
/// are bought in, not as they really are. A station two lines cross at has
/// ``RealTrackLevel/declared``; this is for the rest of the way.
///
/// To add one: the line that leaves the ground there in reality, where the two
/// are laid across each other in the game, and which way it goes, from
/// OpenStreetMap's `bridge`, `tunnel` and `layer`.
struct RealLineCrossingHold: Hashable, Sendable {
    /// The line's height there, in metres over the ground at the crossing.
    enum Height: Hashable, Sendable {
        /// Level on the ground, for the other to pass over.
        case ground
        /// At least so far over the ground, on a viaduct.
        case over(Double)
        /// At least so far under it, in a tunnel.
        case under(Double)
    }

    /// The line held (``RealBranchLine/id``).
    let line: String
    let latitude: Double
    let longitude: Double
    /// How far along the line either way it is held, in metres.
    let reach: Double
    let height: Height
    /// Only where the company has this line.
    var beside: String?

    /// The clearance of two tracks and the margin the laying keeps over it.
    static let clear = 10.0

    static let all: [RealLineCrossingHold] = [
        // Decision 1349: between Izumisano and Hagurazaki JR crosses over
        // Nankai, which stays on the ground so JR can use its viaduct even
        // when it is bought second.
        .init(line: "nankai:NK", latitude: 34.40525, longitude: 135.30717, reach: 60, height: .ground),
        // Decision 1349: west of Fukushima, Hanshin climbs out of its tunnel
        // under Haruka. If Hanshin is already laid, keep the JR viaduct clear
        // across both tracks on the ramp to Noda.
        .init(line: "jrwest:HRK", latitude: 34.69413, longitude: 135.48115, reach: 60, height: .over(12), beside: "hanshin:HS"),
        // Decision 1301: the Tokaido Shinkansen over the Hankyu Kyoto Main
        // Line's Kami-Shinjo viaduct (8.8 to 11.3 m up by the ground and the
        // order bought), 3.35 km north-east of Shin-Osaka.
        .init(line: "tokaidoshinkansen:TK", latitude: 34.74688, longitude: 135.53262, reach: 120, height: .over(21)),
        // Decision 1448: east of Shin-Suizenji the Hohi Line bridges Route 57
        // and the Kumamoto City Tram in it, which could not get 8 m under it
        // between its stops when it was bought second.
        .init(line: "jrkyushu:HH", latitude: 32.79394, longitude: 130.72638, reach: 40, height: .over(clear)),
        // Decision 2459: Haruka's flyover (way 357402885, layer 2) over the
        // JR Kyoto Line on the ground by Senrioka, which it was laid under in
        // a tunnel.
        .init(line: "jrwest:HRK", latitude: 34.80052, longitude: 135.55617, reach: 120, height: .over(12)),
        // Decision 2459: Hankyu's tunnel (ways 134501982 and 605315943, layer
        // -1) under the JR Kyoto Line and Haruka at Oyamazaki, which it was
        // laid over on flat ground when it was bought second. Bought first it
        // keeps to the ground and they go over it, so Oyamazaki, 340 m on,
        // is not drawn down where there is nothing to pass under.
        .init(line: "hankyu:HK", latitude: 34.89430, longitude: 135.68294, reach: 120, height: .under(clear), beside: "jrwest:A"),
        .init(line: "hankyu:HK", latitude: 34.89430, longitude: 135.68294, reach: 120, height: .under(clear), beside: "jrwest:HRK"),
    ]

    /// The level the line keeps there along `path`, `ground` metres and all in
    /// world units.
    func level(along path: WorldPath, ground: (WorldVector) -> Double, frame: RealWorldFrame) -> TrackRise.Level {
        let metre = RealLineAcquisition.metre
        let crossing = WorldVector(frame.worldPosition(latitude: latitude, longitude: longitude))
        let there = path.nearest(crossing).along, base = ground(crossing)
        let range = max(0, there - reach * metre)...min(path.length, there + reach * metre)
        var level: TrackRise.Level
        switch height {
        case .ground:
            return TrackRise.Level(range, at: base)
        case .over(let metres):
            let deck = base + metres * metre
            level = TrackRise.Level(range, from: deck, to: deck + TrackRise.highest)
        case .under(let metres):
            let roof = base - metres * metre
            level = TrackRise.Level(range, from: roof - TrackRise.highest, to: roof)
        }
        level.firm = true
        return level
    }
}
