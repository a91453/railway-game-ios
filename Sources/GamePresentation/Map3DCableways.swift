import Foundation
import GameCore

// Decision 575 續 (CABLEMAP): the player's cable cars in the 3D map. Each
// stop's hall stands on the ground at its cell's middle (a real cable
// car's where its station is), on a plinth where the ground falls away;
// towers stand along each span (no farther apart than ``towerSpacing``),
// as tall as the ground and the roofs under them need (CABLEWAY-FOOT-
// CLEARANCE, `Map3DCablewayClearance.swift`); the two
// ropes hang between them a little sagged, and the cabins of
// ``CablewayCabins`` ride them: outbound on the rope to the right of the
// way to the last stop, back on the other. Decision 358's rule for what is
// far: whole near the eye, the far model farther, nothing beyond; the
// cabins in front of the camera and nearest first, at most
// ``mostNearCabins`` near and ``mostFarCabins`` far (Maokong's 184 cabins
// all near would be some 590,000 triangles).
//
// Laid once for a world's cable cars and a scene (``init(world:scene:)``),
// then asked each frame (``instances(second:eye:target:reach:)``): no
// state kept between frames.

/// Decision 583 (CABLEFOLLOW): one cabin of a player's cable car: the
/// same cabin from one moment to the next (``CablewayCabins/Cabin/number``).
public struct CabinID: Hashable, Sendable {
    public let cableway: CablewayID
    public let number: Int

    public init(cableway: CablewayID, number: Int) {
        self.cableway = cableway
        self.number = number
    }
}

/// The player's cable cars laid in a 3D scene.
public struct Map3DCableways: Sendable {
    /// One stop's hall: where its foot is, the way its +x points, its kind.
    struct Hall: Sendable {
        let foot: Map3DPoint
        let along: Map3DPoint
        let kind: Map3DCableCar.Station
        /// CABLEWAY-FOOT-CLEARANCE: the lowest ground under it, which its
        /// plinth reaches down to; its foot's own height with none.
        var low: Float? = nil
    }

    /// One span: its supports' rope points (the middle line between the
    /// two ropes, the first and last in the halls) and how far along the
    /// span each is (0–1); the towers' feet between and their heights; the
    /// way along it and its left.
    struct Span: Sendable {
        let supports: [Map3DPoint]
        let shares: [Float]
        let towers: [Map3DPoint]
        let towerHeights: [Float]
        let along: Map3DPoint
        let left: Map3DPoint
    }

    struct Line: Sendable {
        let id: CablewayID
        let cableway: Cableway
        let halls: [Hall]
        let spans: [Span]
        /// Decision 615: whose cabins it runs.
        let look: CabinLook
        /// Decision 1040: a funicular's track on the ground, its two cars
        /// riding it; `nil` for a gondola, whose cabins ride ``spans``.
        var track: Track? = nil
    }

    /// Decision 1040: a funicular's track laid on the drawn ground: the
    /// real one's line (``RealCableway/track``) where the cable car was
    /// laid as one, else straight from stop to stop; a point every
    /// ``trackStep`` at most, so it follows the slope.
    struct Track: Sendable {
        /// The rails' middle line on the ground, and each point's metres
        /// along it from the first stop.
        let points: [Map3DPoint]
        let along: [Float]
        /// Each stop's metres along it.
        let stops: [Float]
        /// The passing loop's metres along it, where the two cars pass.
        let loop: ClosedRange<Float>?

        var length: Float { along.last ?? 0 }

        /// The point `metres` along it and the way up it there (with the
        /// slope).
        func point(at metres: Float) -> (point: Map3DPoint, forward: Map3DPoint) {
            let m = min(max(metres, 0), length)
            var i = 0
            while i + 2 < along.count, along[i + 1] < m { i += 1 }
            let a = points[i], b = points[i + 1]
            let piece = max(along[i + 1] - along[i], 0.001)
            let t = min(max((m - along[i]) / piece, 0), 1)
            return (a + (b - a) * t, (b - a).normalized ?? Map3DPoint(1, 0, 0))
        }

        /// How far car `side` (−1 or 1) stands from the middle line at
        /// `metres`: the passing loop's half width inside it, easing in and
        /// out over ``loopEase``; 0 elsewhere, the cars on one track.
        func offset(at metres: Float, side: Float) -> Float {
            guard let loop else { return 0 }
            let into = min(metres - loop.lowerBound, loop.upperBound - metres)
            guard into > 0 else { return 0 }
            let t = min(into / Map3DCableways.loopEase, 1)
            return side * Map3DCableways.loopHalfWidth * t * t * (3 - 2 * t)
        }

        /// The metres along it of a car at `glide`'s place.
        func metres(at place: CablewayCabins.Place) -> Float {
            switch place {
            case .station(let stop, _): return stops[stop]
            case .span(let leg, let permille, _): return stops[leg] + (stops[leg + 1] - stops[leg]) * Float(permille) / 1_000
            }
        }
    }

    /// Decision 1040: the longest piece of a funicular's track drawn
    /// straight, metres.
    public static let trackStep: Float = 8
    /// Decision 1040: how far apart the two tracks of a funicular's passing
    /// loop lie, half of it, metres (the Peak Tram's 1,524 mm gauge and
    /// 2.86 m cars), and the metres the loop's tracks take to part.
    public static let loopHalfWidth: Float = 1.8
    public static let loopEase: Float = 30
    /// Decision 1040: the track bed's width and height, and the rails'
    /// distance apart (the Peak Tram's gauge), metres.
    public static let bedWidth: Float = 2.8
    public static let bedHeight: Float = 0.25
    public static let gauge: Float = 1.524
    /// Decision 1040 續: how far the bed's sides reach under the ground,
    /// the length of one sleepers-and-rails piece and the sleepers' pitch
    /// (``Map3DCableCar/funicularTrack()``), and the rails' top over the
    /// ground, where a car's wheels stand (the Peak Tram's origin is on the
    /// rail top), metres.
    public static let bedFooting: Float = 0.6
    public static let sleeperPiece: Float = 4
    public static let sleeperSpacing: Float = 0.8
    public static let railTop: Float = 0.42
    /// Decision 1040 續: the Peak Tram car's length, height over its rails
    /// and width (decision 930's model, 28 m and 2.86 m wide), for the
    /// follow camera.
    public static let peakTramLength: Float = 28
    public static let peakTramHeight: Float = 3.6
    /// Decision 1040 續: the window view's seat in a Peak Tram car (a
    /// seated eye some 2 m over the rails, 0.8 m in from the middle towards
    /// the left side), looking a little down the hill.
    public static let peakTramSeatHeight: Float = 2
    public static let peakTramSeatAcross: Float = 0.8
    /// Decision 1040 續: the driver's eye over the rails at the car's end.
    public static let peakTramCabEye: Float = 2.3

    /// Decision 615: the cabins a cable car runs, picked by where it is,
    /// not by the player: the Sun Moon Lake Ropeway's near it, Maokong's
    /// everywhere else; decision 897: the Ngong Ping cable car's near it.
    /// Decision 930: Wulai's two large cabins near it.
    public enum CabinLook: Sendable {
        case maokong, sunMoonLake, ngongPing, wulai
        /// Decision 1040: a funicular's two Peak Tram cars.
        case peakTram

        /// Decision 930: whether a line of it runs two cabins, one going
        /// up as the other comes down (``CablewayCabins/numbers(of:pair:)``),
        /// not a loop of many.
        public var isPair: Bool { self == .wulai || self == .peakTram }
    }

    /// Decision 930: within this of either of the Wulai cable car's
    /// stations (``RealCableway/wulai``), a stop puts its cable car at
    /// Wulai: the two stations are 381 m apart in a gorge, the village
    /// some 1.5 km down the river; the Maokong Gondola some 16 km away.
    public static let wulaiReach: Double = 2_000

    /// Decision 615: within this of either of the Sun Moon Lake Ropeway's
    /// stations (``RealCableway/sunMoonLake``), a stop puts its cable car
    /// at Sun Moon Lake: the lake's shore (OpenStreetMap's water) is at
    /// most 3,677 m from the nearer station; Puli, the next town, 11,988 m;
    /// Maokong some 130 km.
    public static let sunMoonLakeReach: Double = 5_000

    /// Decision 897: within this of any of the Ngong Ping cable car's
    /// stations (``RealCableway/ngongPing``), a stop puts its cable car on
    /// Lantau, as ``sunMoonLakeReach`` does at the lake: Tung Chung's
    /// station to Ngong Ping's is some 5.7 km in a line, so every stop of a
    /// line between them is within this of one of its four; Central, on
    /// Hong Kong Island, is some 25 km away.
    public static let ngongPingReach: Double = 4_000

    /// Decision 615: the cabins `cableway` runs on `world`'s map: Sun Moon
    /// Lake's when any of its stops lies within ``sunMoonLakeReach`` of a
    /// Sun Moon Lake Ropeway station, Maokong's otherwise (and on a map
    /// not on the Earth).
    /// Decision 1040: a funicular runs the Peak Tram's cars wherever it is.
    public static func look(of cableway: Cableway, in world: GameWorld) -> CabinLook {
        cableway.kind == .funicular ? .peakTram : look(ofStops: cableway.stops, in: world)
    }

    /// Decision 615: the cabins a cable car of `stops` runs (as ``look(of:in:)``).
    public static func look(ofStops stops: [CablewayStop], in world: GameWorld) -> CabinLook {
        guard let frame = RealWorldFrame(world: world) else { return .maokong }
        let units = Double(WorldCoordinate.unitsPerMetre)
        for (real, reach, look) in [(RealCableway.sunMoonLake, sunMoonLakeReach, CabinLook.sunMoonLake),
                                    (RealCableway.ngongPing, ngongPingReach, CabinLook.ngongPing),
                                    (RealCableway.wulai, wulaiReach, CabinLook.wulai)] {
            let stations = real.stops.map { frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude) }
            for stop in stops {
                let middle = stop.cell.middle
                for station in stations {
                    let east = (Double(middle.x) - station.x) / units, south = (Double(middle.y) - station.y) / units
                    if (east * east + south * south).squareRoot() <= reach { return look }
                }
            }
        }
        return .maokong
    }

    let lines: [Line]
    let world: GameWorld
    /// The cable cars it was laid from, to know when to lay them again.
    public let cableways: [Cableway]

    /// The farthest apart two towers stand: Maokong's 47 towers over some
    /// 4 km are about 85 m apart.
    public static let towerSpacing: Float = 90
    /// How far the rope sags between two supports, of their distance.
    public static let sagShare: Float = 0.012
    /// Within this of the eye a cabin, tower or hall is drawn whole
    /// (decision 417's far models come nearer on a weak device: `reach`).
    public static let nearReach: Float = 350
    /// Within this the far models, and the ropes; beyond, nothing.
    public static let farReach: Float = 1_600
    /// The most cabins drawn whole and far in a frame: 24 × 3,268 and
    /// 60 × 1,632 triangles at most, about 176,000.
    public static let mostNearCabins = 24
    public static let mostFarCabins = 60
    /// Decision 615: as many triangles for the heavier Sun Moon Lake
    /// cabins (5,788 near, 2,808 far): at most 13 whole and 34 far,
    /// about 171,000.
    public static let mostNearSunMoonCabins = 13
    public static let mostFarSunMoonCabins = 34
    /// The most cabins drawn in a station's side at once, a cabin length
    /// and a gap apart (while the cable car stands still, half its cabins
    /// wait in each end hall).
    public static let mostInHall = 5
    /// How many pieces a rope between two supports is drawn in.
    public static let ropePieces = 6

    /// The cable cars of `world` laid in `scene`, clear of the roofs of
    /// the real buildings it was built from (``Map3DScene/footprintTiles``).
    public init(world: GameWorld, scene: Map3DScene) {
        self.init(world: world, scene: scene, footprints: scene.footprintTiles)
    }

    /// The cable cars of `world` laid in `scene`, clear of the roofs of
    /// `footprints`' buildings.
    init(world: GameWorld, scene: Map3DScene, footprints: FootprintTiles?) {
        self.world = world
        cableways = world.cableways
        func ground(_ x: Float, _ z: Float) -> Float { scene.drawnGround.height(x: x, z: z, world: world) }
        // CABLEWAY-FOOT-CLEARANCE: every gondola's halls, then the roofs
        // under their spans but those the halls stand on.
        let gondolas = world.cableways.filter { $0.kind == .aerial && $0.stops.count >= 2 }
        var places: [CablewayID: [HallPlace]] = [:]
        var legs: [(Map3DPoint, Map3DPoint)] = []
        for cableway in gondolas {
            let halls = Self.hallPlaces(of: cableway, in: world)
            places[cableway.id] = halls
            let flat = halls.map { scene.point(worldX: $0.x, worldY: $0.y, height: 0) }
            legs += zip(flat, flat.dropFirst()).map { ($0, $1) }
        }
        var roofs = Map3DCableRoofs()
        if let footprints, !legs.isEmpty {
            let squares = Self.hallSquares(world, region: WorldRegion(bounds: world.bounds), originX: scene.originX, originY: scene.originY)
            roofs = Map3DCableRoofs(tiles: footprints, world: world, scene: scene, legs: legs, squares: squares)
        }
        lines = world.cableways.compactMap { cableway in
            guard cableway.stops.count >= 2 else { return nil }
            if cableway.kind == .funicular { return Self.funicular(cableway, world: world, scene: scene) }
            let halls = (places[cableway.id] ?? []).map { place -> Hall in
                let flat = scene.point(worldX: place.x, worldY: place.y, height: 0)
                let along = Map3DPoint(place.along.x, 0, place.along.z)
                let floor = Self.hallFloor(at: flat, along: along, kind: place.kind, ground: ground)
                return Hall(foot: Map3DPoint(flat.x, floor.floor, flat.z), along: along, kind: place.kind, low: floor.low)
            }
            guard halls.count == cableway.stops.count else { return nil }
            let spans = (0..<(halls.count - 1)).map { Self.span(from: halls[$0].foot, to: halls[$0 + 1].foot, ground: ground, roofs: roofs) }
            return Line(id: cableway.id, cableway: cableway, halls: halls, spans: spans, look: Self.look(of: cableway, in: world))
        }
    }

    /// Whether there is anything to draw.
    public var isEmpty: Bool { lines.isEmpty }

    /// Decision 1040: funicular `cableway` laid in `scene`: its track (the
    /// real one's line when it was laid as one, ``RealCableway/matching``,
    /// else straight between its stops' cells), a terminal hall past each
    /// end (the gondola's, for now), and no towers or ropes.
    static func funicular(_ cableway: Cableway, world: GameWorld, scene: Map3DScene) -> Line {
        func onGround(_ flat: Map3DPoint) -> Map3DPoint {
            Map3DPoint(flat.x, scene.drawnGround.height(x: flat.x, z: flat.z, world: world), flat.z)
        }
        var corners: [Map3DPoint] = [], stopCorners: [Int] = [], loopCorners: ClosedRange<Int>?
        if let real = RealCableway.matching(cableway, in: world), real.track.count >= 2,
           real.trackStops.count == cableway.stops.count, let frame = RealWorldFrame(world: world) {
            corners = real.track.map {
                let (x, y) = frame.worldPosition(latitude: $0.latitude, longitude: $0.longitude)
                return scene.point(worldX: x, worldY: y, height: 0)
            }
            stopCorners = real.trackStops
            loopCorners = real.passingLoop
        } else {
            corners = cableway.stops.map { scene.point(worldX: Double($0.cell.middle.x), worldY: Double($0.cell.middle.y), height: 0) }
            stopCorners = Array(corners.indices)
        }
        // Each straight piece cut into pieces of ``trackStep`` at most, on
        // the ground; the metres along kept for every corner.
        var points: [Map3DPoint] = [onGround(corners[0])], along: [Float] = [0], cornerMetres: [Float] = [0]
        for (a, b) in zip(corners, corners.dropFirst()) {
            let flat = Map3DPoint(b.x - a.x, 0, b.z - a.z).length
            let pieces = max(1, Int((flat / trackStep).rounded(.up)))
            for i in 1...pieces {
                let p = onGround(a + (b - a) * (Float(i) / Float(pieces)))
                along.append(along[along.count - 1] + (p - points[points.count - 1]).length)
                points.append(p)
            }
            cornerMetres.append(along[along.count - 1])
        }
        let stops = stopCorners.map { cornerMetres[min($0, cornerMetres.count - 1)] }
        let loop = loopCorners.map { cornerMetres[$0.lowerBound]...cornerMetres[min($0.upperBound, cornerMetres.count - 1)] }
        let track = Track(points: points, along: along, stops: stops, loop: loop)
        // The halls past the ends, the cars' front ends inside them.
        let first = track.point(at: 0), last = track.point(at: track.length)
        func level(_ p: Map3DPoint) -> Map3DPoint { Map3DPoint(p.x, 0, p.z).normalized ?? Map3DPoint(1, 0, 0) }
        let down = level(first.forward) * -1, up = level(last.forward)
        let halls = [
            Hall(foot: onGround(first.point + down * hallPast), along: down, kind: .terminal),
            Hall(foot: onGround(last.point + up * hallPast), along: up, kind: .terminal),
        ]
        return Line(id: cableway.id, cableway: cableway, halls: halls, spans: [], look: .peakTram, track: track)
    }

    /// Decision 1040: how far past a funicular's end stop its terminal hall
    /// stands, metres: the 22 m hall over the 28 m car's front end, the
    /// wheel beyond it.
    public static let hallPast: Float = 8

    /// The rope's middle line `share` (0–1) along `span`, sagging between
    /// supports.
    static func ropePoint(_ span: Span, share: Float) -> Map3DPoint {
        let at = min(max(share, 0), 1)
        var i = 0
        while i + 2 < span.shares.count, span.shares[i + 1] <= at { i += 1 }
        let s = min(max((at - span.shares[i]) / max(span.shares[i + 1] - span.shares[i], 0.000_001), 0), 1)
        let a = span.supports[i], b = span.supports[i + 1]
        let sag = Map3DPoint(b.x - a.x, 0, b.z - a.z).length * sagShare
        return a + (b - a) * s + Map3DPoint(0, -4 * sag * s * (1 - s), 0)
    }

    /// Model `index` at `point` facing `along` (horizontal), as a prop.
    static func placed(_ index: Int, at point: Map3DPoint, along: Map3DPoint) -> Map3DInstance {
        .prop(index, at: point, forward: along, scale: 1, tint: 0xFFFFFF)
    }

    /// A rope from `a` to `b`: the metre of rope stretched.
    static func rope(_ index: Int, from a: Map3DPoint, to b: Map3DPoint, left: Map3DPoint) -> Map3DInstance {
        let x = b - a
        let z = (x.cross(left)).normalized ?? Map3DPoint(0, 1, 0)
        return Map3DInstance(model: index, transform: [x.x, x.y, x.z, 0, left.x, left.y, left.z, 0, z.x, z.y, z.z, 0, a.x, a.y, a.z, 1],
                             stripe: (1, 1, 1))
    }

    /// CABLEWAY-FOOT-CLEARANCE: `hall`'s plinth: the metre cube `index`
    /// stretched to its plan, from its floor down to ``plinthFooting``
    /// under `low`.
    static func plinth(_ index: Int, under hall: Hall, low: Float) -> Map3DInstance {
        let plan = Map3DCableCar.plinthPlan(hall.kind), left = Map3DPoint(hall.along.z, 0, -hall.along.x)
        let at = hall.foot + hall.along * ((plan.along.lowerBound + plan.along.upperBound) / 2)
            + left * ((plan.left.lowerBound + plan.left.upperBound) / 2)
        let x = hall.along * (plan.along.upperBound - plan.along.lowerBound), y = left * (plan.left.upperBound - plan.left.lowerBound)
        let depth = hall.foot.y - low + plinthFooting
        return Map3DInstance(model: index, transform: [x.x, x.y, x.z, 0, y.x, y.y, y.z, 0, 0, depth, 0, 0, at.x, at.y, at.z, 1],
                             stripe: (1, 1, 1))
    }

    /// The models' indices in `pack`, or `nil` when it lacks any.
    struct Models {
        let cabin: [Map3DCableCar.Cabin: (near: Int, far: Int)]
        let tower: (near: Int, far: Int)
        let hall: [Map3DCableCar.Station: (near: Int, far: Int)]
        let rope: Int
        /// Decision 615: the Sun Moon Lake cabins; empty in a pack without
        /// them, which then runs Maokong's there too.
        let sunMoon: [Map3DCableCar.SunMoonCabin: (near: Int, far: Int)]
        /// Decision 897: the Ngong Ping cabins; empty in a pack without
        /// them, which then runs Maokong's there.
        let ngongPing: [Map3DNgongPingCabin.Kind: (near: Int, far: Int)]
        /// Decision 930: Wulai's two cabins; empty in a pack without them,
        /// which then runs Maokong's there.
        let wulai: [Map3DWulaiCabin.Kind: (near: Int, far: Int)]
        /// Decision 1040: the Peak Tram's two cars (decision 930's set), and
        /// a rope's metre for its track; `nil` in a pack without them.
        let peakTram: (near: Int, far: Int)?
        /// Decision 1040 續: a funicular's bed and its sleepers and rails
        /// (``Map3DCableCar/funicularBed()``, ``Map3DCableCar/funicularTrack()``);
        /// `nil` in a pack without them, which then draws no track.
        let funicularBed: Int?
        let funicularTrack: Int?
        /// CABLEWAY-FOOT-CLEARANCE: the taller towers by their heights
        /// (``Map3DCableCar/towerHeights``) and a hall's plinth; none in a
        /// pack without them, which then draws ``tower`` and no plinth.
        let towers: [(height: Float, near: Int, far: Int)]
        let plinth: Int?

        /// The tower of `height`: the shortest that tall, else ``tower``.
        func tower(height: Float) -> (near: Int, far: Int) {
            guard height > Map3DCableCar.towerHeight, let taller = towers.first(where: { $0.height >= height - 0.01 }) else { return tower }
            return (taller.near, taller.far)
        }

        init?(_ pack: Map3DModelPack) {
            func pair(_ name: String) -> (near: Int, far: Int)? {
                guard let near = pack.index(of: name), let far = pack.index(of: name + "-far") else { return nil }
                return (near, far)
            }
            var cabin: [Map3DCableCar.Cabin: (near: Int, far: Int)] = [:]
            for kind in Map3DCableCar.Cabin.allCases {
                guard let p = pair("cablecar-cabin-" + kind.rawValue) else { return nil }
                cabin[kind] = p
            }
            var hall: [Map3DCableCar.Station: (near: Int, far: Int)] = [:]
            for kind in Map3DCableCar.Station.allCases {
                guard let p = pair("cablecar-station-" + kind.rawValue) else { return nil }
                hall[kind] = p
            }
            guard let tower = pair("cablecar-tower"), let rope = pack.index(of: "cablecar-rope") else { return nil }
            var sunMoon: [Map3DCableCar.SunMoonCabin: (near: Int, far: Int)] = [:]
            for kind in Map3DCableCar.SunMoonCabin.allCases {
                guard let p = pair("cablecar-cabin-sunmoon-" + kind.rawValue) else { sunMoon = [:]; break }
                sunMoon[kind] = p
            }
            self.sunMoon = sunMoon
            var ngongPing: [Map3DNgongPingCabin.Kind: (near: Int, far: Int)] = [:]
            for kind in Map3DNgongPingCabin.Kind.allCases {
                guard let p = pair("cablecar-cabin-ngongping-" + kind.rawValue) else { ngongPing = [:]; break }
                ngongPing[kind] = p
            }
            self.ngongPing = ngongPing
            var wulai: [Map3DWulaiCabin.Kind: (near: Int, far: Int)] = [:]
            for kind in Map3DWulaiCabin.Kind.allCases {
                guard let p = pair(Map3DWulaiCabin.name(kind)) else { wulai = [:]; break }
                wulai[kind] = p
            }
            self.wulai = wulai
            let key = Map3DHKPeakTram.key
            if let near = pack.index(of: "set-\(key)-single"), let far = pack.index(of: "set-\(key)Far-single") {
                peakTram = (near, far)
            } else {
                peakTram = nil
            }
            funicularBed = pack.index(of: Map3DCableCar.funicularBedName)
            funicularTrack = pack.index(of: Map3DCableCar.funicularTrackName)
            towers = Map3DCableCar.towerHeights.dropFirst().compactMap { height in
                pair(Map3DCableCar.towerName(height: height)).map { (height, $0.near, $0.far) }
            }
            plinth = pack.index(of: Map3DCableCar.plinthName)
            self.cabin = cabin
            self.tower = tower
            self.hall = hall
            self.rope = rope
        }

        /// Decision 615: cabin `number`'s models on a line of `look`.
        func cabin(_ number: Int, look: CabinLook) -> (near: Int, far: Int)? {
            if look == .sunMoonLake, let pair = sunMoon[Map3DCableCar.sunMoonCabin(number)] { return pair }
            if look == .ngongPing, let pair = ngongPing[Map3DNgongPingCabin.kind(number)] { return pair }
            if look == .wulai, let pair = wulai[Map3DWulaiCabin.kind(number)] { return pair }
            return cabin[CablewayCabins.isCrystal(number) ? .crystal : .standard]
        }
    }

    /// One frame's cable cars.
    public struct Frame: Sendable {
        public var instances: [Map3DInstance] = []
        /// The cabins drawn whole, and far.
        public var nearCabins = 0
        public var farCabins = 0
    }

    /// Everything seen from `eye` looking at `target` at game second
    /// `second` (since the game began), with `pack`'s models; `reach`
    /// brings the near models nearer (``Map3DModelReach/farModel``).
    ///
    /// Decision 583 (CABLEFOLLOW): the cabin `following` is drawn whole
    /// wherever it is, first, at its ``pose(of:second:)``; and with
    /// `ahead` (the way the followed cabin runs, level), what counts as
    /// behind is behind it on its way, not behind the camera, so the
    /// cabins it runs towards come first even while the window view looks
    /// out at the side.
    public func frame(second: Double, eye: Map3DPoint, target: Map3DPoint, pack: Map3DModelPack, reach: Float = 1,
                      following: CabinID? = nil, ahead: Map3DPoint? = nil) -> Frame {
        var frame = Frame()
        guard !lines.isEmpty, let models = Models(pack) else { return frame }
        let near = Self.nearReach * reach, far = Self.farReach
        let look = ahead.flatMap { Map3DPoint($0.x, 0, $0.z).normalized } ?? Map3DPoint(target.x - eye.x, 0, target.z - eye.z).normalized
        var followed: CabinID?
        if let following, let pose = pose(of: following, second: second),
           let line = lines.first(where: { $0.id == following.cableway }), line.track == nil,
           let pair = models.cabin(following.number, look: line.look) {
            frame.instances.append(Self.placed(pair.near, at: pose.rail, along: pose.forward))
            frame.nearCabins += 1
            followed = following
        }
        /// How far `p` counts as: its distance, three times it behind the
        /// camera.
        func weight(_ p: Map3DPoint) -> Float {
            let d = (p - eye).length
            guard let look, Map3DPoint(p.x - eye.x, 0, p.z - eye.z).dot(look) < 0 else { return d }
            return d * 3
        }
        let whole = Int64(second.rounded(.down))
        var cabins: [(weight: Float, distance: Float, point: Map3DPoint, along: Map3DPoint, pair: (near: Int, far: Int), heavy: Bool)] = []
        for line in lines {
            // Decision 1040: a funicular's track and its two cars.
            for hall in line.halls {
                let d = (hall.foot - eye).length
                guard d < far, let pair = models.hall[hall.kind] else { continue }
                frame.instances.append(Self.placed(d < near ? pair.near : pair.far, at: hall.foot, along: hall.along))
                // CABLEWAY-FOOT-CLEARANCE: its plinth, down to the lowest
                // ground under it.
                if let low = hall.low, hall.foot.y - low > 0.1, let plinth = models.plinth {
                    frame.instances.append(Self.plinth(plinth, under: hall, low: low))
                }
            }
            if let track = line.track {
                funicular(line, track: track, models: models, second: second, eye: eye, near: near, far: far, into: &frame)
                continue
            }
            for span in line.spans {
                for (tower, height) in zip(span.towers, span.towerHeights) {
                    let d = (tower - eye).length
                    guard d < far else { continue }
                    let pair = models.tower(height: height)
                    frame.instances.append(Self.placed(d < near ? pair.near : pair.far, at: tower, along: span.along))
                }
                for side: Float in [-1, 1] {
                    let offset = span.left * (side * Map3DCableCar.ropeSpacing / 2)
                    for support in 0..<(span.supports.count - 1) {
                        let first = span.shares[support]
                        let share = span.shares[support + 1] - first
                        let middle = Self.ropePoint(span, share: first + share / 2)
                        guard (middle - eye).length < far else { continue }
                        var from = Self.ropePoint(span, share: first)
                        for piece in 1...Self.ropePieces {
                            let to = Self.ropePoint(span, share: first + share * Float(piece) / Float(Self.ropePieces))
                            frame.instances.append(Self.rope(models.rope, from: from + offset, to: to + offset, left: span.left))
                            from = to
                        }
                    }
                }
            }
            let open = CablewayCabins.runs(line.id, in: world, at: GameTime(seconds: whole))
            var inHall: [Int: Int] = [:]
            // Decision 930: a line of two cabins draws those two only.
            let numbers = line.look.isPair ? Set(CablewayCabins.numbers(of: line.cableway, pair: true)) : nil
            for cabin in CablewayCabins.cabins(of: line.cableway, atSecond: whole, open: open)
                where followed != CabinID(cableway: line.id, number: cabin.number) && numbers?.contains(cabin.number) != false {
                let point: Map3DPoint, along: Map3DPoint
                switch cabin.place {
                case .span(let leg, let permille, let outbound):
                    let span = line.spans[leg]
                    // Within the permille, the fraction of a second the
                    // clock has gone on, so cabins glide.
                    let seconds = Float(CablewayCabins.spanSeconds(line.cableway.legMetres[leg]))
                    let glide = Float(second - Double(whole)) / max(seconds, 1) * (outbound ? 1 : -1)
                    let share = Float(permille) / 1_000 + glide
                    along = outbound ? span.along : -span.along
                    point = Self.ropePoint(span, share: share) + span.left * ((outbound ? -1 : 1) * Map3DCableCar.ropeSpacing / 2)
                case .station(let stop, let outbound):
                    let key = stop * 2 + (outbound ? 1 : 0)
                    let slot = inHall[key, default: 0]
                    inHall[key] = slot + 1
                    guard slot < Self.mostInHall else { continue }
                    let hall = line.halls[stop]
                    // On the rope to the right of the way it goes on; in
                    // an end hall facing the line it turns back to.
                    let left = Map3DPoint(hall.along.z, 0, -hall.along.x)
                    let side: Float = (stop == 0) == outbound ? 1 : -1
                    along = hall.kind == .terminal || !outbound ? -hall.along : hall.along
                    let step = (Float(slot) - Float(Self.mostInHall - 1) / 2) * (Map3DCableCar.cabinLength + 1.4)
                    point = hall.foot + Map3DPoint(0, Map3DCableCar.stationRopeHeight, 0) + left * (side * Map3DCableCar.ropeSpacing / 2)
                        + hall.along * (step - (hall.kind == .terminal ? 3.4 : 0))
                }
                let d = (point - eye).length
                guard d < far, let pair = models.cabin(cabin.number, look: line.look) else { continue }
                let heavy = (line.look == .sunMoonLake && !models.sunMoon.isEmpty) || (line.look == .ngongPing && !models.ngongPing.isEmpty)
                    || (line.look == .wulai && !models.wulai.isEmpty)
                cabins.append((weight(point), d, point, along, pair, heavy))
            }
        }
        cabins.sort { $0.weight < $1.weight }
        for cabin in cabins {
            let pair = cabin.pair
            let mostNear = cabin.heavy ? Self.mostNearSunMoonCabins : Self.mostNearCabins
            let mostFar = cabin.heavy ? Self.mostFarSunMoonCabins : Self.mostFarCabins
            if cabin.distance < near, frame.nearCabins < mostNear {
                frame.instances.append(Self.placed(pair.near, at: cabin.point, along: cabin.along))
                frame.nearCabins += 1
            } else if frame.farCabins < mostFar {
                frame.instances.append(Self.placed(pair.far, at: cabin.point, along: cabin.along))
                frame.farCabins += 1
            }
        }
        return frame
    }

    /// Decision 1040: funicular `line`'s track within `far` of `eye` (its
    /// bed and two rails, the passing loop's two tracks) and its two cars
    /// on it, tilted with the slope, whole within `near`.
    func funicular(_ line: Line, track: Track, models: Models, second: Double, eye: Map3DPoint, near: Float, far: Float,
                   into frame: inout Frame) {
        func level(_ p: Map3DPoint) -> Map3DPoint { Map3DPoint(p.x, 0, p.z).normalized ?? Map3DPoint(1, 0, 0) }
        /// Model `model`, `length` metres long along +x, stretched from `a`
        /// to `b`, its left level and its up square to the slope.
        func piece(_ model: Int, from a: Map3DPoint, to b: Map3DPoint, length: Float) {
            let x = (b - a) * (1 / length)
            let left = Map3DPoint(x.z, 0, -x.x).normalized ?? Map3DPoint(0, 0, 1)
            let up = (x.cross(left)).normalized ?? Map3DPoint(0, 1, 0)
            frame.instances.append(Map3DInstance(model: model, transform: [x.x, x.y, x.z, 0, left.x, left.y, left.z, 0, up.x, up.y, up.z, 0, a.x, a.y, a.z, 1],
                                                 stripe: (1, 1, 1)))
        }
        guard let bed = models.funicularBed else { return }
        for i in 0..<(track.points.count - 1) {
            let middle = (track.points[i] + track.points[i + 1]) * 0.5
            guard (middle - eye).length < far else { continue }
            let metres = (track.along[i] + track.along[i + 1]) / 2
            let left = Map3DPoint(level(track.points[i + 1] - track.points[i]).z, 0, -level(track.points[i + 1] - track.points[i]).x)
            // One track, or the loop's two either side of the middle line.
            let sides: [Float] = track.offset(at: metres, side: 1) > 0.01 ? [-1, 1] : [0]
            for side in sides {
                let a = track.points[i] + left * track.offset(at: track.along[i], side: side)
                let b = track.points[i + 1] + left * track.offset(at: track.along[i + 1], side: side)
                piece(bed, from: a, to: b, length: 1)
                // Near, the sleepers and rails over it, in pieces of about
                // ``sleeperPiece``.
                guard (middle - eye).length < near, let rails = models.funicularTrack else { continue }
                let pieces = max(1, Int(((b - a).length / Self.sleeperPiece).rounded()))
                for k in 0..<pieces {
                    let from = a + (b - a) * (Float(k) / Float(pieces)), to = a + (b - a) * (Float(k + 1) / Float(pieces))
                    piece(rails, from: from, to: to, length: Self.sleeperPiece)
                }
            }
        }
        guard let pair = models.peakTram else { return }
        for number in CablewayCabins.numbers(of: line.cableway, pair: true) {
            let car = funicularCar(number, on: line, track: track, second: second)
            let d = (car.foot - eye).length
            guard d < far else { continue }
            // The uphill end at +x (``Map3DHKPeakTram``): along the track
            // towards the last stop, tilted with it.
            let x = car.uphill, left = car.left, z = car.up
            frame.instances.append(Map3DInstance(model: d < near ? pair.near : pair.far,
                                                 transform: [x.x, x.y, x.z, 0, left.x, left.y, left.z, 0, z.x, z.y, z.z, 0,
                                                             car.foot.x, car.foot.y, car.foot.z, 1],
                                                 stripe: (1, 1, 1)))
            if d < near { frame.nearCabins += 1 } else { frame.farCabins += 1 }
        }
    }

    /// Decision 1040 續: where funicular car `number` of `line` stands at
    /// game second `second` (with its fraction, so it glides): its foot on
    /// the rails' top (the first car on the passing loop's left track, the
    /// other on its right), the way up the track there (with the slope),
    /// its level left and its up, the way it runs (level), and whether it
    /// runs. While the funicular is shut the cars stand at the ends
    /// (``CablewayCabins/cabins(of:atSecond:open:)``). The map draws the
    /// cars here and the follow camera reads the same.
    func funicularCar(_ number: Int, on line: Line, track: Track, second: Double)
        -> (foot: Map3DPoint, uphill: Map3DPoint, left: Map3DPoint, up: Map3DPoint, heading: Map3DPoint, open: Bool) {
        let whole = Int64(second.rounded(.down))
        let open = CablewayCabins.runs(line.id, in: world, at: GameTime(seconds: whole))
        let numbers = CablewayCabins.numbers(of: line.cableway, pair: true)
        let metres: Float, goesUp: Bool
        if open {
            switch CablewayCabins.glide(of: number, on: line.cableway, atSecond: second) {
            case .span(let leg, let share, let outbound):
                metres = track.stops[leg] + (track.stops[leg + 1] - track.stops[leg]) * Float(share)
                goesUp = outbound
            case .station(let stop, let share, let arrived, let leaves):
                // Standing at the stop; at an end it comes in one way and
                // leaves the other, the driver changing ends halfway.
                metres = track.stops[stop]
                goesUp = share < 0.5 ? arrived : leaves
            }
        } else {
            let place = CablewayCabins.cabins(of: line.cableway, atSecond: whole, open: false).first { $0.number == number }?.place
            metres = place.map { track.metres(at: $0) } ?? 0
            goesUp = true
        }
        let side: Float = number == numbers.first ? -1 : 1
        let at = track.point(at: metres)
        let flat = Map3DPoint(at.forward.x, 0, at.forward.z).normalized ?? Map3DPoint(1, 0, 0)
        let left = Map3DPoint(flat.z, 0, -flat.x)
        let foot = at.point + left * track.offset(at: metres, side: side) + Map3DPoint(0, Self.railTop, 0)
        let up = (at.forward.cross(left)).normalized ?? Map3DPoint(0, 1, 0)
        return (foot, at.forward, left, up, goesUp ? flat : flat * -1, open)
    }

    // MARK: - Following a cabin (decision 583)

    static func isCrystal(_ number: Int) -> Bool { CablewayCabins.isCrystal(number) }

    /// Decision 583: a cabin body's height over its floor, for the view
    /// beside it (the cabin of #1791, about 2 m).
    public static let cabinHeight: Float = 2
    /// Decision 583: the window view's seat in a cabin: a seated eye
    /// 1.15 m over the floor, 0.45 m in from the middle towards the left
    /// side, so the walls, the floor and the hanger by it stand within the
    /// near plane (1.2 m, ``Map3DCamera/depthRange``) and are not drawn
    /// over the view. Looking a little down from the rope's height; from a
    /// crystal cabin a little more, through its glass floor, with the
    /// horizon still a third of the way down the view (the window's lens
    /// is 68° tall: tan 13° is a third of tan 34°).
    public static let cabinSeatHeight: Float = 1.15
    public static let cabinSeatAcross: Float = 0.45
    public static let cabinLookDown: Float = 10 * .pi / 180
    public static let crystalLookDown: Float = 13 * .pi / 180

    /// The cabins' rope point and level way on `line` at `glide`.
    func place(_ glide: CablewayCabins.Glide, on line: Line) -> (point: Map3DPoint, along: Map3DPoint) {
        func onRope(leg: Int, share: Float, outbound: Bool) -> (point: Map3DPoint, along: Map3DPoint) {
            let span = line.spans[leg]
            let point = Self.ropePoint(span, share: share) + span.left * ((outbound ? -1 : 1) * Map3DCableCar.ropeSpacing / 2)
            return (point, outbound ? span.along : -span.along)
        }
        switch glide {
        case .span(let leg, let share, let outbound):
            return onRope(leg: leg, share: Float(share), outbound: outbound)
        case .station(let stop, let share, let arrived, let leaves):
            // Where it came in and where it goes on: the ends of the two
            // ropes in this hall.
            let a = arrived ? onRope(leg: stop - 1, share: 1, outbound: true) : onRope(leg: stop, share: 0, outbound: false)
            let b = leaves ? onRope(leg: stop, share: 0, outbound: true) : onRope(leg: stop - 1, share: 1, outbound: false)
            let s = Float(min(max(share, 0), 1))
            guard arrived != leaves else {
                // Through the hall from one rope's end to the next.
                let along = (a.along * (1 - s) + b.along * s).normalized ?? b.along
                return (a.point + (b.point - a.point) * s, along)
            }
            // Turning round at an end: half a circle round the wheel, from
            // the one rope to the other.
            let middle = (a.point + b.point) * 0.5
            let out = a.point - middle
            let angle = Float.pi * s
            let radius = out.length
            let point = middle + out * cosf(angle) + a.along * (radius * sinf(angle))
            let along = (a.along * cosf(angle) - (out.normalized ?? .zero) * sinf(angle)).normalized ?? a.along
            return (point, along)
        }
    }

    /// Decision 583: what the follow camera needs of cabin `id` at game
    /// second `second` (with its fraction): its grip on the rope
    /// (``Map3DFollow/Pose/rail``), its floor's middle, the way it runs,
    /// and its seat for the window view. `nil` when its cable car is gone
    /// or stands still then (``CablewayCabins/runs(_:in:at:)``), or there
    /// is no such cabin. Its place moves on without a jump, through the
    /// stops too (``CablewayCabins/glide(of:on:atSecond:)``).
    /// Decision 1040 續 (154, the owner: the Peak Tram could not be
    /// followed): a funicular's car too, as the map draws it
    /// (``funicularCar(_:on:track:second:)``).
    public func pose(of id: CabinID, second: Double) -> Map3DFollow.Pose? {
        guard let line = lines.first(where: { $0.id == id.cableway }),
              CablewayCabins.numbers(of: line.cableway, pair: line.look.isPair).contains(id.number),
              CablewayCabins.runs(id.cableway, in: world, at: GameTime(seconds: Int64(second.rounded(.down)))) else { return nil }
        if let track = line.track {
            let car = funicularCar(id.number, on: line, track: track, second: second)
            // The front end the way it runs, along the slope.
            let ahead = car.uphill * (car.heading.dot(car.uphill) >= 0 ? 1 : -1)
            return Map3DFollow.Pose(forward: car.heading, nose: car.foot + ahead * (Self.peakTramLength / 2), rail: car.foot, middle: car.foot,
                                    length: Self.peakTramLength, ground: nil, inTunnel: false, eyeHeight: Self.peakTramCabEye,
                                    bodyHeight: Self.peakTramHeight,
                                    window: .init(across: Self.peakTramSeatAcross, height: Self.peakTramSeatHeight, lookDown: Self.cabinLookDown))
        }
        let at = place(CablewayCabins.glide(of: id.number, on: line.cableway, atSecond: second), on: line)
        let floor = at.point - Map3DPoint(0, Map3DCableCar.cabinDrop, 0)
        let crystal = CablewayCabins.isCrystal(id.number, pair: line.look.isPair)
        return Map3DFollow.Pose(forward: at.along, nose: floor + at.along * (Map3DCableCar.cabinLength / 2), rail: at.point, middle: floor,
                                length: Map3DCableCar.cabinLength, ground: nil, inTunnel: false, eyeHeight: Self.cabinSeatHeight,
                                bodyHeight: Self.cabinHeight,
                                window: .init(across: Self.cabinSeatAcross, height: Self.cabinSeatHeight,
                                              lookDown: crystal ? Self.crystalLookDown : Self.cabinLookDown))
    }

    /// Decision 583: the hall's foot of the stop cabin `id` comes to next
    /// at `second`, for the 3D map to build round before it is there
    /// (decision 578's stops ahead); `nil` as ``pose(of:second:)``.
    public func stopAhead(of id: CabinID, second: Double) -> Map3DPoint? {
        guard pose(of: id, second: second) != nil, let line = lines.first(where: { $0.id == id.cableway }) else { return nil }
        let next = CablewayCabins.stops(of: CablewayCabins.glide(of: id.number, on: line.cableway, atSecond: second), on: line.cableway).next
        // Decision 1040 續: a funicular has halls at its ends only; its
        // stops are on its track.
        if let track = line.track { return track.point(at: track.stops[next]).point }
        return line.halls[next].foot
    }

    /// Decision 583: the running cabin drawn nearest the finger at (`x`,
    /// `y`) in `camera`'s view, within `reach` points, at `second`, for a
    /// tap on the 3D map; only those within ``nearReach`` of the eye,
    /// drawn whole.
    public func cabin(atX x: Float, y: Float, camera: Map3DCamera, second: Double, within reach: Float) -> CabinID? {
        var best: (away: Float, id: CabinID)?
        let eye = camera.eye
        for line in lines {
            guard CablewayCabins.runs(line.id, in: world, at: GameTime(seconds: Int64(second.rounded(.down)))) else { continue }
            for number in CablewayCabins.numbers(of: line.cableway, pair: line.look.isPair) {
                let body: Map3DPoint
                if let track = line.track {
                    // Decision 1040 續: a funicular's car, halfway up its body.
                    let car = funicularCar(number, on: line, track: track, second: second)
                    body = car.foot + car.up * (Self.peakTramHeight / 2)
                } else {
                    let at = place(CablewayCabins.glide(of: number, on: line.cableway, atSecond: second), on: line)
                    body = at.point - Map3DPoint(0, Map3DCableCar.cabinDrop - Self.cabinHeight / 2, 0)
                }
                guard (body - eye).length < Self.nearReach, let screen = camera.screenPoint(of: body) else { continue }
                let away = ((screen.x - x) * (screen.x - x) + (screen.y - y) * (screen.y - y)).squareRoot()
                if away <= reach, best.map({ away < $0.away }) ?? true { best = (away, CabinID(cableway: line.id, number: number)) }
            }
        }
        return best?.id
    }
}
