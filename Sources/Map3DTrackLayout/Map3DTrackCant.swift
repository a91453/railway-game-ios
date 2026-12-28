#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// Decision 2344: how far a curve's track leans into the curve (cant, or
// superelevation), for the five regions' railways. Pure arithmetic on
// `Double`: nothing here draws. ``Map3DTrackCantField`` (decision 2349)
// lays it along the player's track, for the 3D map's rails and trains.
//
// `Map3DTrackCantEngine.kt` is the same rules for Android, operation for
// operation in the same order. A cant uses only + − × ÷, √ and rounding
// down, which IEEE 754 fixes to the bit, so both give the same bits; the
// angles go through arcsine, which each platform's library rounds its own
// way, so they agree within 1e-9. Change both files together: each one's
// tests hold the same table.
//
// Conventions:
// - Points are the game's own, seen from above: metres, x east, **y south**
//   (`WorldCoordinate`).
// - A left-hand curve, as the way along the points goes, has a positive
//   radius, cant and roll; a right-hand one, negative.
// - Across the track, `lateral` is metres to the right of the centre line
//   and `height` metres above the level rail heads.

/// The cant of curved track (decision 2344).
public enum Map3DTrackCant {
    // MARK: The systems

    /// What a railway builds its curves to.
    public struct CantProfile: Hashable, Sendable {
        /// Between the rails' inner faces, mm: a `RailGauge`.
        public let gaugeMm: Double
        /// Between the centres of the two rail heads, mm (Gc): what the
        /// cant is measured over.
        public let railCentreMm: Double
        /// The most cant laid, mm (Cmax).
        public let maxCantMm: Double
        /// The most cant a train may go short of, mm (Cd).
        public let deficiencyMm: Double
        /// A ramp's length over the cant it gains (n): 1 mm in n mm.
        public let rampFactor: Double
        /// Less than this is not laid, mm.
        public let minCantMm: Double
        /// Whether a curve tighter than ``tightRadiusMetres`` is held to
        /// (R − 50) × 0.7 mm as well.
        public let tightRadiusCap: Bool

        public init(gaugeMm: Double, railCentreMm: Double, maxCantMm: Double, deficiencyMm: Double,
                    rampFactor: Double, minCantMm: Double = 20, tightRadiusCap: Bool = false) {
            self.gaugeMm = gaugeMm
            self.railCentreMm = railCentreMm
            self.maxCantMm = maxCantMm
            self.deficiencyMm = deficiencyMm
            self.rampFactor = rampFactor
            self.minCantMm = minCantMm
            self.tightRadiusCap = tightRadiusCap
        }

        /// The Taiwan Railway.
        public static let tra = CantProfile(gaugeMm: 1_067, railCentreMm: 1_120, maxCantMm: 105, deficiencyMm: 60, rampFactor: 400)
        /// Taiwan's high-speed railway.
        public static let thsr = CantProfile(gaugeMm: 1_435, railCentreMm: 1_500, maxCantMm: 180, deficiencyMm: 65, rampFactor: 450)
        /// Taiwan's metros and Hong Kong's MTR.
        public static let metro = CantProfile(gaugeMm: 1_435, railCentreMm: 1_500, maxCantMm: 150, deficiencyMm: 25, rampFactor: 400)
        /// Hong Kong's MTR: ``metro``.
        public static let mtr = metro
        /// Japan's conventional and private lines of 1,067 mm.
        public static let japanConventional = CantProfile(gaugeMm: 1_067, railCentreMm: 1_120, maxCantMm: 105, deficiencyMm: 60, rampFactor: 400)
        /// Japan's private lines of 1,435 mm: ``japanConventional`` over
        /// standard gauge's rail heads.
        public static let japanStandardGauge = CantProfile(gaugeMm: 1_435, railCentreMm: 1_500, maxCantMm: 105, deficiencyMm: 60, rampFactor: 400)
        /// The Shinkansen.
        public static let shinkansen = CantProfile(gaugeMm: 1_435, railCentreMm: 1_500, maxCantMm: 160, deficiencyMm: 90, rampFactor: 450)
        /// Finland's VR.
        public static let finlandVR = CantProfile(gaugeMm: 1_524, railCentreMm: 1_600, maxCantMm: 150, deficiencyMm: 105, rampFactor: 400, tightRadiusCap: true)
    }

    // MARK: Constants

    /// A curve gentler than this is straight, metres.
    public static let straightRadiusMetres = 10_000.0
    /// How far before and after a place its radius is read, metres (Ls).
    public static let sampleMetres = 50.0
    /// How far apart a layout's stations are, metres.
    public static let stepMetres = 5.0
    /// Cant is laid in steps of this, rounded down, mm.
    public static let quantumMm = 5.0
    /// 3.6² × g, rounded as railways do: C = Gc × V² ÷ (127 × R).
    public static let balance = 127.0
    /// The radius ``CantProfile/tightRadiusCap`` begins below, metres.
    public static let tightRadiusMetres = 320.0
    /// The most the track may be drawn leaning, degrees.
    public static let maxRollDegrees = 8.0
    /// ``maxRollDegrees`` in radians.
    public static let maxRollRadians = maxRollDegrees * Double.pi / 180

    // MARK: Radius

    /// A place seen from above: metres, x east, y south.
    public struct Point: Hashable, Sendable {
        public let x: Double
        public let y: Double

        public init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// The radius in metres of the circle through three points in the order
    /// a train meets them: positive for a left-hand curve, negative for a
    /// right-hand one, `nil` for a straight (in line, two of them the same,
    /// or gentler than ``straightRadiusMetres``).
    public static func signedRadius(_ p0: Point, _ p1: Point, _ p2: Point) -> Double? {
        let ax = p1.x - p0.x, ay = p1.y - p0.y
        let bx = p2.x - p1.x, by = p2.y - p1.y
        let cx = p2.x - p0.x, cy = p2.y - p0.y
        // Twice the triangle's area; y runs south, so a left turn is positive.
        let turn = ay * bx - ax * by
        let sides = (ax * ax + ay * ay).squareRoot() * (bx * bx + by * by).squareRoot() * (cx * cx + cy * cy).squareRoot()
        guard sides.isFinite, sides > 0, turn != 0 else { return nil }
        let radius = sides / (2 * turn)
        return abs(radius) <= straightRadiusMetres ? radius : nil
    }

    // MARK: Cant

    /// The speed in km/h a curve of `radius` metres allows at the most cant
    /// and deficiency: √(127 × (Cmax + Cd) ÷ Gc) × √R.
    public static func curveSpeedKmh(radius: Double, profile: CantProfile) -> Double {
        let k = (balance * (profile.maxCantMm + profile.deficiencyMm) / profile.railCentreMm).squareRoot()
        return k * abs(radius).squareRoot()
    }

    /// The cant in mm, never negative, a curve is laid with on a line of
    /// `lineSpeedKmh`: what balances a train at the line's speed (or the
    /// curve's, if lower), rounded down to 5 mm, at most the system's; 0
    /// for a straight and where it would be less than the least laid.
    ///
    /// The tight curve's cap is applied last and is not rounded, so
    /// Finland's R = 260 m has 147 mm.
    public static func designCantMm(signedRadius: Double?, lineSpeedKmh: Double, profile: CantProfile) -> Double {
        guard let signedRadius, signedRadius != 0, abs(signedRadius) <= straightRadiusMetres,
              lineSpeedKmh.isFinite, lineSpeedKmh > 0 else { return 0 }
        let radius = abs(signedRadius)
        let speed = min(lineSpeedKmh, curveSpeedKmh(radius: radius, profile: profile))
        let equilibrium = profile.railCentreMm * speed * speed / (balance * radius)
        var cant = min(profile.maxCantMm, (equilibrium / quantumMm).rounded(.down) * quantumMm)
        if profile.tightRadiusCap, radius < tightRadiusMetres {
            cant = min(cant, (radius - 50) * 0.7)
        }
        return cant < profile.minCantMm ? 0 : cant
    }

    // MARK: Roll

    /// How far the track leans, radians: positive to the left. `signedCantMm`
    /// is positive on a left-hand curve; `exaggeration` multiplies the
    /// angle, and the result is never past ``maxRollDegrees``.
    public static func rollRadians(signedCantMm: Double, profile: CantProfile, exaggeration: Double = 1) -> Double {
        guard signedCantMm.isFinite, signedCantMm != 0, exaggeration.isFinite, exaggeration > 0 else { return 0 }
        let angle = min(maxRollRadians, asin(min(1, abs(signedCantMm) / profile.railCentreMm)) * exaggeration)
        return signedCantMm > 0 ? angle : -angle
    }

    /// A place, or a direction, across the track.
    public struct CrossSection: Hashable, Sendable {
        /// Metres to the right of the centre line.
        public let lateral: Double
        /// Metres above the level rail heads.
        public let height: Double

        public init(lateral: Double, height: Double) {
            self.lateral = lateral
            self.height = height
        }
    }

    /// Track leaning about the head of its inner rail, which stays where it
    /// is while the outer one rises. The rails and the train on them turn as
    /// one, so a car never comes nearer the rails than on the level.
    public struct Pose: Hashable, Sendable {
        /// Positive to the left.
        public let rollRadians: Double
        /// The rail head it turns about: metres to the right of the centre
        /// line, so negative on a left-hand curve; 0 on the level.
        public let pivotLateral: Double
        /// What was straight up: the way a car's roof points.
        public let up: CrossSection
        /// How far the centre line at rail level moves right, metres
        /// (towards the inner rail, so negative on a left-hand curve).
        public let lateralOffset: Double
        /// How far the centre line at rail level rises, metres.
        public let centreLiftMetres: Double
        /// How far the outer rail's head rises, metres: the cant, unless
        /// exaggerated or held to the limit.
        public let outerRailLiftMetres: Double

        /// Where a place on level track goes.
        public func placing(_ place: CrossSection) -> CrossSection {
            let arm = place.lateral - pivotLateral
            return CrossSection(lateral: pivotLateral + arm * up.height + place.height * up.lateral,
                                height: place.height * up.height - arm * up.lateral)
        }

        /// The same track, looking the other way along it.
        public var reversed: Pose {
            Pose(rollRadians: -rollRadians, pivotLateral: -pivotLateral, up: CrossSection(lateral: -up.lateral, height: up.height),
                 lateralOffset: -lateralOffset, centreLiftMetres: centreLiftMetres, outerRailLiftMetres: outerRailLiftMetres)
        }
    }

    public static func pose(signedCantMm: Double, profile: CantProfile, exaggeration: Double = 1) -> Pose {
        let roll = rollRadians(signedCantMm: signedCantMm, profile: profile, exaggeration: exaggeration)
        guard roll != 0 else {
            return Pose(rollRadians: 0, pivotLateral: 0, up: CrossSection(lateral: 0, height: 1),
                        lateralOffset: 0, centreLiftMetres: 0, outerRailLiftMetres: 0)
        }
        let half = profile.railCentreMm / 2_000
        let pivot = roll > 0 ? -half : half
        let sine = sin(roll), cosine = cos(roll)
        return Pose(rollRadians: roll, pivotLateral: pivot, up: CrossSection(lateral: -sine, height: cosine),
                    lateralOffset: pivot * (1 - cosine), centreLiftMetres: -pivot * sine,
                    outerRailLiftMetres: -2 * pivot * sine)
    }

    // MARK: Along a track

    /// A stretch where the track must be level: a platform, a turnout or a
    /// diamond crossing. Metres along the points; either end may come first,
    /// and it may reach past the track's ends.
    public struct ZeroZone: Hashable, Sendable {
        public let start: Double
        public let end: Double

        public init(start: Double, end: Double) {
            self.start = min(start, end)
            self.end = max(start, end)
        }

        /// How far outside it a place is, metres; 0 in it and at its ends.
        func gap(to distance: Double) -> Double {
            max(0, max(start - distance, distance - end))
        }
    }

    /// The cant at one place along a track. Both cants are positive on a
    /// left-hand curve.
    public struct Station: Hashable, Sendable {
        /// Metres along the points.
        public let distance: Double
        /// What the curve there is due by itself, mm.
        public let designCantMm: Double
        /// What is laid once zones and ramps are kept, mm.
        public let cantMm: Double
    }

    /// The cant along a track.
    public struct Layout: Hashable, Sendable {
        public let profile: CantProfile
        /// In order; empty for a track with no length.
        public let stations: [Station]

        /// The cant `distance` metres along, mm: straight between stations,
        /// and past either end what that end has.
        public func signedCantMm(at distance: Double) -> Double {
            guard let first = stations.first, let last = stations.last, !distance.isNaN else { return 0 }
            if distance <= first.distance { return first.cantMm }
            if distance >= last.distance { return last.cantMm }
            var low = 0, high = stations.count - 1
            while high - low > 1 {
                let middle = (low + high) / 2
                if stations[middle].distance <= distance { low = middle } else { high = middle }
            }
            let a = stations[low], b = stations[high]
            return a.cantMm + (b.cantMm - a.cantMm) * ((distance - a.distance) / (b.distance - a.distance))
        }

        /// How the track leans `distance` metres along.
        public func pose(at distance: Double, exaggeration: Double = 1) -> Pose {
            Map3DTrackCant.pose(signedCantMm: signedCantMm(at: distance), profile: profile, exaggeration: exaggeration)
        }
    }

    /// The cant along a track through `points`, on a line of `lineSpeedKmh`.
    ///
    /// It is 0 all through every one of `zeroZones`, changes by no more than
    /// 1 mm in `rampFactor` mm anywhere, through the change of hand of an S
    /// curve too, and is never more than the curve is due: a ramp lies in
    /// the curve, never on the straight before it.
    public static func layout(along points: [Point], lineSpeedKmh: Double, profile: CantProfile, zeroZones: [ZeroZone] = [],
                              sample: Double = sampleMetres, step: Double = stepMetres) -> Layout {
        let path = Path(points)
        let length = path.length
        guard length > 0, length.isFinite, step > 0, step.isFinite else { return Layout(profile: profile, stations: []) }
        // Every `step`, and the end.
        var places = (0...Int((length / step).rounded(.down))).map { Double($0) * step }
        places.append(length)
        return layout(along: path, places: places, profile: profile, zeroZones: zeroZones, sample: sample) { _ in lineSpeedKmh }
    }

    /// The same along a `path` whose line speed changes on the way
    /// (`speedKmh`, by metres along it), with stations at `places`
    /// (decision 2349).
    static func layout(along path: Path, places: [Double], profile: CantProfile, zeroZones: [ZeroZone], sample: Double = sampleMetres,
                       speedKmh: (Double) -> Double) -> Layout {
        let length = path.length
        guard length > 0, length.isFinite, sample > 0 else { return Layout(profile: profile, stations: []) }
        let zones = zeroZones.filter { !$0.start.isNaN && !$0.end.isNaN }

        // The ends of the zones too, so that a zone shorter than a step is
        // not stepped over.
        var places = places
        for zone in zones {
            places.append(zone.start)
            places.append(zone.end)
        }
        places = places.filter { $0 >= 0 && $0 <= length }.sorted()
        var distances: [Double] = []
        for place in places where distances.last != place { distances.append(place) }

        // What each place is due, and no more than a ramp from the nearest
        // zone has reached.
        let gradient = 1_000 / profile.rampFactor
        var due: [Double] = [], cant: [Double] = []
        for distance in distances {
            let radius = path.signedRadius(at: distance, sample: sample)
            let design = designCantMm(signedRadius: radius, lineSpeedKmh: speedKmh(distance), profile: profile)
            due.append((radius ?? 0) < 0 && design > 0 ? -design : design)
            var most = design
            for zone in zones { most = min(most, zone.gap(to: distance) * gradient) }
            cant.append(most)
        }
        // Where the hand changes between two places, level is half-way.
        for i in distances.indices.dropFirst() where due[i - 1] * due[i] < 0 {
            let most = (distances[i] - distances[i - 1]) / 2 * gradient
            cant[i - 1] = min(cant[i - 1], most)
            cant[i] = min(cant[i], most)
        }
        // The ramps, each way.
        for i in distances.indices.dropFirst() {
            cant[i] = min(cant[i], cant[i - 1] + (distances[i] - distances[i - 1]) * gradient)
        }
        for i in distances.indices.dropLast().reversed() {
            cant[i] = min(cant[i], cant[i + 1] + (distances[i + 1] - distances[i]) * gradient)
        }
        return Layout(profile: profile, stations: distances.indices.map { i in
            Station(distance: distances[i], designCantMm: due[i], cantMm: due[i] < 0 && cant[i] > 0 ? -cant[i] : cant[i])
        })
    }

    /// Points joined by straight lines, and how far along each is.
    public struct Path: Sendable {
        private var points: [Point] = []
        private var reached: [Double] = []

        public var length: Double { reached.last ?? 0 }

        /// A point that repeats the one before it, or is no number, is left out.
        public init(_ all: [Point]) {
            for point in all where point.x.isFinite && point.y.isFinite {
                guard let last = points.last, let far = reached.last else {
                    points.append(point)
                    reached.append(0)
                    continue
                }
                let dx = point.x - last.x, dy = point.y - last.y
                let piece = (dx * dx + dy * dy).squareRoot()
                guard piece > 0 else { continue }
                points.append(point)
                reached.append(far + piece)
            }
        }

        /// The point `distance` metres along, held to the ends. Needs two
        /// points or more.
        func point(at distance: Double) -> Point {
            if distance <= 0 { return points[0] }
            if distance >= length { return points[points.count - 1] }
            var low = 0, high = points.count - 1
            while high - low > 1 {
                let middle = (low + high) / 2
                if reached[middle] <= distance { low = middle } else { high = middle }
            }
            let share = (distance - reached[low]) / (reached[high] - reached[low])
            let a = points[low], b = points[high]
            return Point(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share)
        }

        /// The radius `distance` metres along, from the points `sample`
        /// before and after it. Nearer an end than that, it is the radius of
        /// the last place with both; a track shorter than two samples has
        /// one radius, from its ends and middle.
        func signedRadius(at distance: Double, sample: Double) -> Double? {
            guard points.count > 1 else { return nil }
            let reach = min(sample, length / 2)
            let centre = max(reach, min(length - reach, distance))
            return Map3DTrackCant.signedRadius(point(at: centre - reach), point(at: centre), point(at: centre + reach))
        }
    }
}
