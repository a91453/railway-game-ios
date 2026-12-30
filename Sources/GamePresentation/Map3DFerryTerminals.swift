import GameCore

/// Decision 2445: the ferry terminals that have a model of their own on
/// the 3D map, Cijin's and Gushan's, and where a boat berths at each: end
/// on to the terminal's own boarding face, on the way its lanes run.
///
/// Looked for along the drawn shore (``Map3DFerries/shore(from:toward:boat:pier:in:)``),
/// which keeps clear of every building, a boat to Cijin lay 87 m from the
/// terminal's middle past its north-western corner, and one to Gushan at
/// the far bank of its basin.
///
/// Read off the terminals' own meshes; metres east and north of where the
/// model is registered (its footprint's middle).
struct Map3DFerryTerminal: Sendable {
    let landmark: Map3DLandmarkRegistration
    /// The middle of its boarding face, at the water's edge.
    let face: (east: Float, north: Float)
    /// The way the face looks, out over the water: a unit length.
    let out: (east: Float, north: Float)
    /// Whether the model has the boarding deck itself: a boat then lies
    /// against it, with no floating pier (``Map3DFerry/pier(_:far:)``)
    /// drawn over it.
    let hasDeck: Bool

    static let all = [
        // The outer edge of its northern deck, from (1.40, 30.40) to
        // (14.40, 11.50), where its green lanes' middle line meets it: the
        // way the real boats are sailed ends there (OpenStreetMap's way
        // 388956320, 2.6 m away). Its southern deck is left free.
        Map3DFerryTerminal(landmark: Map3DCijinFerry.registration, face: (9.85, 18.12), out: (0.8239, 0.5667), hasDeck: true),
        // The quay's western side, by the gap in its rail (2.5 to 9.1 m
        // south of the middle) that the floating pier lies off
        // (OpenStreetMap's way 388956314).
        Map3DFerryTerminal(landmark: Map3DGushanFerry.registration, face: (-13.45, -5.80), out: (-0.9991, -0.0433), hasDeck: false),
    ]

    /// From the face to the floating pier's origin, out over the water: its
    /// shore landing (its back 16.2 m behind the origin) stands clear of
    /// the quay instead of on it.
    static let pierOffshore: Float = 16.5

    /// The terminal a pier of `route` is at, by the pier's index: that of
    /// the real crossing it was laid as (``RealFerry/matching(_:in:)``), or
    /// for one the player laid, a terminal within
    /// ``RealFerry/stationReach``, as a tap finds it. Each at one pier, the
    /// nearest.
    static func terminals(of route: FerryRoute, in world: GameWorld) -> [Int: (terminal: Map3DFerryTerminal, at: (x: Double, y: Double))] {
        guard let frame = RealWorldFrame(world: world) else { return [:] }
        let real = RealFerry.matching(route, in: world)
        var found: [Int: (terminal: Map3DFerryTerminal, at: (x: Double, y: Double))] = [:]
        for terminal in all {
            let at = frame.worldPosition(latitude: terminal.landmark.latitude, longitude: terminal.landmark.longitude)
            guard at.x.isFinite, at.y.isFinite else { continue }
            var best: (distance: Double, pier: Int)?
            for (index, cell) in route.piers.enumerated() where found[index] == nil {
                var spot = (x: Double(cell.middle.x), y: Double(cell.middle.y))
                if let pier = real?.piers[index], let latitude = pier.terminalLatitude, let longitude = pier.terminalLongitude {
                    spot = frame.worldPosition(latitude: latitude, longitude: longitude)
                }
                let distance = ((spot.x - at.x) * (spot.x - at.x) + (spot.y - at.y) * (spot.y - at.y)).squareRoot()
                if distance <= RealFerry.stationReach, best.map({ distance < $0.distance }) ?? true { best = (distance, index) }
            }
            if let best { found[best.pier] = (terminal, at) }
        }
        return found
    }
}

extension Map3DFerries {
    /// Decision 2445: the pier at `terminal`, whose model stands at
    /// `middle` in the scene, for boats of kind `boat`; `nil` where the
    /// ground is drawn at its berth and is not open water.
    static func pier(at terminal: Map3DFerryTerminal, middle: Map3DPoint, boat: Map3DFerry.Boat, scene: Map3DScene, world: GameWorld) -> Pier? {
        let out = Map3DPoint(terminal.out.east, 0, -terminal.out.north).normalized ?? Map3DPoint(1, 0, 0)
        let face = Map3DPoint(middle.x + terminal.face.east, 0, middle.z - terminal.face.north)
        let kind = Map3DFerry.PierKind.pontoon
        // Against the model's own deck, or off the end of the floating pier.
        var origin = face + out * (terminal.hasDeck ? 1 : Map3DFerryTerminal.pierOffshore)
        origin.y = scene.drawnGround.height(x: origin.x, z: origin.z, world: world) + waterLift
        let end = terminal.hasDeck ? face : origin + out * kind.reach
        var berth = end + out * (berthGap + boat.length / 2)
        berth.y = origin.y
        let drawn = scene.drawnWater(round: berth, radius: 20)
        if drawn.isGround(x: berth.x, z: berth.z), !drawn.isOpenWater(x: berth.x, z: berth.z) { return nil }
        return Pier(origin: origin, out: out, berth: berth, kind: kind, isDrawn: !terminal.hasDeck, isTerminal: true)
    }

    /// How far out of a terminal's berth, straight ahead, its boats' course
    /// is pulled, metres: the least, and the steps more is tried in.
    static let leadStep: Float = 20
    /// How much water a course keeps to each side of a boat's middle line
    /// besides half its beam, metres.
    static let courseRoom: Float = 2

    /// Decision 2445: the two control points of the cubic curve boats sail
    /// from pier `a` to pier `b`, one of them a terminal's: straight out
    /// from a terminal's berth, so that a boat comes in and leaves end on
    /// to its face, and from any other berth toward the crossing. The
    /// shortest found on which the boat's whole outline stays on open water
    /// drawn; else the first.
    static func course(from a: Pier, to b: Pier, boat: Map3DFerry.Boat, in drawn: Map3DScene.DrawnWater) -> (Map3DPoint, Map3DPoint) {
        let length = (b.berth - a.berth).length
        func control(_ pier: Pier, toward other: Pier, lead: Float) -> Map3DPoint {
            let way = pier.isTerminal ? pier.out : (other.berth - pier.berth).normalized ?? pier.out
            return pier.berth + Map3DPoint(way.x, 0, way.z) * lead
        }
        let side = boat.beam / 2 + courseRoom, samples = max(Int(length / 4), 2)
        func isOpen(_ c: (Map3DPoint, Map3DPoint)) -> Bool {
            (0...samples).allSatisfy { i in
                let t = Float(i) / Float(samples), p = cubic(a.berth, c.0, c.1, b.berth, t: t)
                let way = cubicWay(a.berth, c.0, c.1, b.berth, t: t).normalized ?? a.out
                // The boat's own outline there, bow and stern as well.
                return [-boat.length / 2, 0, boat.length / 2].allSatisfy { along in
                    [-side, 0, side].allSatisfy { drawn.isOpenWater(x: p.x + way.x * along - way.z * $0, z: p.z + way.z * along + way.x * $0) }
                }
            }
        }
        let most = max(1, Int(length * mostBend / leadStep))
        for sum in 2...(2 * most) {
            for first in max(1, sum - most)...min(most, sum - 1) {
                let c = (control(a, toward: b, lead: Float(first) * leadStep), control(b, toward: a, lead: Float(sum - first) * leadStep))
                if isOpen(c) { return c }
            }
        }
        return (control(a, toward: b, lead: leadStep), control(b, toward: a, lead: leadStep))
    }

    /// The cubic curve from `a` to `b` with control points `c` and `d`, at
    /// `t` (0–1), and the way it runs there (not a unit length).
    static func cubic(_ a: Map3DPoint, _ c: Map3DPoint, _ d: Map3DPoint, _ b: Map3DPoint, t: Float) -> Map3DPoint {
        let u = 1 - t
        return a * (u * u * u) + c * (3 * u * u * t) + d * (3 * u * t * t) + b * (t * t * t)
    }

    static func cubicWay(_ a: Map3DPoint, _ c: Map3DPoint, _ d: Map3DPoint, _ b: Map3DPoint, t: Float) -> Map3DPoint {
        let u = 1 - t, way = (c - a) * (3 * u * u) + (d - c) * (6 * u * t) + (b - d) * (3 * t * t)
        return Map3DPoint(way.x, 0, way.z)
    }
}
