// Decision 1109: Ocean Park (香港海洋公園) on the Hong Kong map, its five
// landmarks seen from afar: the Ocean Park Tower, the Grand Aquarium, the
// headland coaster (Hair Raiser), the Ferris wheel and the cable car's two
// stations. Modelled by the local studio from photographs
// (the private assets repository's
// `game-art-previews/docs/art/hk-ocean-park-landmarks-2026-11/revision-1`;
// lessons in `docs/studio/lessons/hk-ocean-park-landmarks.md`), placed where
// OpenStreetMap maps them and written here by `tools/landmarks/glb_to_swift.py`
// (``encoded``). The cable car's towers, rope and moving cabins are drawn by
// ``Map3DOceanParkCableway``; the wheel's ring turns (``Map3DOceanParkWheelRotor``).

import Map3DMeshData

/// The studio's materials as ``Map3DPalette`` slots (the round's README
/// table): wallWhite tileWhite, roofRed lantern, roofTeal templeTeal, blue
/// canopy, trimBlue trimBlue, yellow platformEdge, silver mtrRoofSilver,
/// steel, dark, cream wallCream, timber, slate roofSlate, stone, and pink
/// ``Map3DPalette/oceanParkCrownPink``.
extension Map3DPalette {
    /// Decision 1109: the Ocean Park Tower's pink lantern crown
    /// (`ref/tower-front-2009.jpg`), the TEMU2000's red (``Map3DTEMU2000/red``).
    static let oceanParkCrownPink = Map3DColor.rgb(0xE64053)
    /// Decision 1113: the pale blue of the park's own walls (the shows'
    /// and restaurants' round the Ocean Theatre, Wikimedia Commons
    /// "HK Ocean Park Tower view Ocean Theatre … Sep-2012.JPG").
    static let oceanParkWallBlue = Map3DColor.rgb(0x9CC9EA)
}

/// Decision 1113: how Ocean Park's own buildings (the footprints inside
/// ``Map3DOceanParkRides/grounds``) are drawn.
extension Map3DOceanParkRides {
    /// White, pale blue (twice as often) and cream walls.
    static let walls: [UInt32] = [
        Map3DPalette.tileWhite, Map3DPalette.oceanParkWallBlue, Map3DPalette.oceanParkWallBlue, Map3DPalette.wallCream,
    ]
    /// Blue (twice as often), sea blue, teal and red sheet roofs.
    static let roofs: [UInt32] = [
        Map3DPalette.canopy, Map3DPalette.canopy, Map3DPalette.tankBlue, Map3DPalette.templeTeal, Map3DPalette.lantern,
    ]
    /// A great hall (Water World's, the Polar hall) wider than this, in
    /// square metres, keeps a pale silver roof: a whole hillside of red
    /// or blue sheet reads as a slab from above.
    static let hallArea: Float = 2500
    static let hallRoof = Map3DPalette.mtrRoofSilver
    /// The park's own are this low (Water World's hall on its hillside
    /// counts 10); a taller one keeps the city's look.
    static let highestStoreys = 12

    /// Whether world point (`x`, `y`) is inside `ring`.
    static func contains(_ ring: [(x: Double, y: Double)], x: Double, y: Double) -> Bool {
        var inside = false
        var j = ring.count - 1
        for i in ring.indices {
            let a = ring[i], b = ring[j]
            if (a.y > y) != (b.y > y), x < (b.x - a.x) * (y - a.y) / (b.y - a.y) + a.x { inside.toggle() }
            j = i
        }
        return inside
    }
}

/// The Ocean Park Tower (海洋摩天塔, 1981): a 72 m column with a revolving
/// cabin (drawn at the top) under a pink crown.
enum Map3DOceanParkTower {
    /// roofRed, roofTeal, wallWhite, dark, steel, blue, pink.
    static let palette: [UInt32] = [
        Map3DPalette.lantern, Map3DPalette.templeTeal, Map3DPalette.tileWhite, Map3DPalette.dark,
        Map3DPalette.steel, Map3DPalette.canopy, Map3DPalette.oceanParkCrownPink,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-ocean-park-tower", map: "hongkong",
        // OSM way 92241278 (the tower's round base station).
        latitude: 22.2336703, longitude: 114.1703929,
        palette: palette,
        glass: [3], floodlit: [6], glowing: [1], encoded: encoded,
        // The 15.6 m round base, 72 m to the antenna's tip.
        size: (15.60, 15.60, 72.00))
}

/// The Grand Aquarium (海洋奇觀, 2011): the blue egg wrapped in seven yellow
/// fins, with its low hall.
enum Map3DOceanParkAquarium {
    /// stone, blue, yellow, timber, slate, dark.
    static let palette: [UInt32] = [
        Map3DPalette.stone, Map3DPalette.canopy, Map3DPalette.platformEdge,
        Map3DPalette.timber, Map3DPalette.roofSlate, Map3DPalette.dark,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-ocean-park-aquarium", map: "hongkong",
        // OSM way 96936293's middle, an 87 m by 64 m outline turned 126°
        // (`--turn 126`).
        latitude: 22.2458626, longitude: 114.1746654,
        palette: palette,
        floodlit: [2], encoded: encoded,
        // 70 m by 50 m turned 126°, 30 m to the egg's top.
        size: (81.60, 86.02, 30.00))
}

/// The headland coaster (Hair Raiser, 動感快車): yellow track on red
/// columns with one vertical loop.
enum Map3DOceanParkCoaster {
    /// yellow, stone, wallWhite, slate, roofRed.
    static let palette: [UInt32] = [
        Map3DPalette.platformEdge, Map3DPalette.stone, Map3DPalette.tileWhite,
        Map3DPalette.roofSlate, Map3DPalette.lantern,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-ocean-park-coaster", map: "hongkong",
        // The middle of OSM ways 250708265, 250708266, 250708268 and
        // 250708275 (the track), whose long axis runs 88.6° south of east
        // (`--turn 91`); `--centre` shift is (-0.22 m, -0.02 m).
        latitude: 22.2354409, longitude: 114.1723748,
        // Built on level ground, laid on the headland's slope (a plane
        // fitted to the map's ground under it: 16 m down to the east
        // across it, 27 m up to the north along it) by `--slope=-0.253,0.168 --feet-deeper 4`:
        // its model's 0 is its lowest foot, this far under the ground at
        // its middle (decision 913's sink).
        sink: 21.94,
        palette: palette,
        floodlit: [0], encoded: encoded,
        // 160.23 m by 65.12 m turned 91°, 34 m to the top of the track
        // on level ground; 60.73 m from its lowest foot on the slope.
        size: (64.74, 160.15, 60.73))
}

/// The Ferris wheel (摩天巨輪) on the headland: its yellow A-frame stands
/// here, and its ring and cabins turn (``Map3DOceanParkWheelRotor``).
enum Map3DOceanParkWheel {
    /// stone, steel, yellow.
    static let palette: [UInt32] = [Map3DPalette.stone, Map3DPalette.steel, Map3DPalette.platformEdge]
    /// The ring's axle above the stand's foot (metres), its model's origin.
    static let axleHeight: Float = 17
    /// The way the axle points, degrees anticlockwise from east: across
    /// the wheel, whose plane lies along OSM way 92241291's outline,
    /// turned 19° (`--turn 19`).
    static let facing: Float = 109

    static let registration = Map3DLandmarkRegistration(
        id: "hk-ocean-park-wheel", map: "hongkong",
        // OSM way 92241291 (a 20 m by 7.4 m outline turned 19°).
        latitude: 22.2318906, longitude: 114.1721272,
        // The far model: the near one's base and bearings, its legs as
        // bars (`tools/landmarks/ocean_park_wheel_far.py`), the studio's
        // far stand keeping 108 of the near one's 132 triangles.
        palette: palette,
        floodlit: [2], encoded: encoded.merging(["hk-ocean-park-wheel-far": farStand]) { $1 },
        // The A-frame and its base (`--only-node stand`), turned 19°, to
        // the axle's bearing.
        size: (18.38, 14.66, 18.48),
        turning: turning)

    /// How long the ring takes to go round once, seconds.
    static let secondsPerTurn: Float = 300

    /// Decision 1110: the ring turning about the axle over the stand's
    /// middle (the studio's `wheel` node's origin, 17 m over the stand's
    /// foot), and its 20 cabins, each carried round by it (part 0) and
    /// turning back as much about its own middle, so it hangs upright.
    static let turning: [Map3DTurningPart] = {
        let axis = Map3DTurningPart.Axis.horizontal(facing: facing)
        let rotor = Map3DOceanParkWheelRotor.self
        let ring = Map3DTurningPart(name: "hk-ocean-park-wheel-ring", palette: rotor.palette, encoded: rotor.encoded,
                                    pivot: (0, 0, axleHeight), axis: axis, secondsPerTurn: secondsPerTurn)
        return [ring] + rotor.cabins.map { cabin in
            Map3DTurningPart(name: "hk-ocean-park-wheel-cabin-" + cabin.colour, palette: rotor.palette, encoded: rotor.encoded,
                             pivot: (cabin.east, cabin.north, axleHeight + cabin.up), axis: axis, secondsPerTurn: -secondsPerTurn,
                             carrier: 0)
        }
    }()
}

/// The cable car's two stations (纜車站), one model at both ends, each
/// turned to face the other: the rope comes in at 8 m round a 10 m wheel
/// at its middle (``Map3DOceanParkCableway``).
enum Map3DOceanParkCableStationLower {
    /// stone, wallWhite, dark, cream, trimBlue, steel, slate.
    static let palette: [UInt32] = [
        Map3DPalette.stone, Map3DPalette.tileWhite, Map3DPalette.dark, Map3DPalette.wallCream,
        Map3DPalette.trimBlue, Map3DPalette.steel, Map3DPalette.roofSlate,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-ocean-park-cable-station-lower", map: "hongkong",
        // The Waterfront (海濱樂園) station: the middle between OSM's two
        // cable lines' lower ends; the line runs 106.1° clockwise from
        // east up the hill (`--turn -16`).
        latitude: 22.2464683, longitude: 114.1764632,
        palette: palette,
        glass: [2], floodlit: [4], encoded: encoded,
        // 40 m by 20 m turned 16° clockwise, 12 m to the plant rooms.
        size: (43.96, 30.26, 12.00))
}

/// The Summit (高峰樂園) station: ``Map3DOceanParkCableStationLower``'s
/// model turned round (`--turn 164`).
enum Map3DOceanParkCableStationUpper {
    static let registration = Map3DLandmarkRegistration(
        id: "hk-ocean-park-cable-station-upper", map: "hongkong",
        // The middle between OSM's two cable lines' upper ends.
        latitude: 22.2336701, longitude: 114.1724903,
        palette: Map3DOceanParkCableStationLower.palette,
        glass: [2], floodlit: [4], encoded: encoded,
        size: (43.96, 30.26, 12.00))
}

/// The cable car's cabin and tower (the studio's `hk-ocean-park-gondola`
/// and `hk-ocean-park-cable-tower`), written by
/// `tools/train-models/glb_to_swift.py` (``encoded``): drawn each frame by
/// ``Map3DOceanParkCableway``.
enum Map3DOceanParkCableCar {}

/// The Ferris wheel's ring and its cabins (the studio's `wheel` node, about
/// its axle, split by `tools/landmarks/ocean_park_wheel_parts.py`:
/// ``encoded``, ``cabins``), turned 19° as the stand is.
enum Map3DOceanParkWheelRotor {
    /// steel, yellow, silver, dark, blue, roofTeal, wallWhite.
    static let palette: [UInt32] = [
        Map3DPalette.steel, Map3DPalette.platformEdge, Map3DPalette.mtrRoofSilver, Map3DPalette.dark,
        Map3DPalette.canopy, Map3DPalette.templeTeal, Map3DPalette.tileWhite,
    ]
}

extension Map3DOceanParkAquarium {
    static var encoded: [String: String] { Map3DMeshData.Map3DOceanParkAquariumMesh.encoded }
}

extension Map3DOceanParkCableCar {
    static var encoded: [String: String] { Map3DMeshData.Map3DOceanParkCableCarMesh.encoded }
}

extension Map3DOceanParkCableStationLower {
    static var encoded: [String: String] { Map3DMeshData.Map3DOceanParkCableStationLowerMesh.encoded }
}

extension Map3DOceanParkCableStationUpper {
    static var encoded: [String: String] { Map3DMeshData.Map3DOceanParkCableStationUpperMesh.encoded }
}

extension Map3DOceanParkCoaster {
    static var encoded: [String: String] { Map3DMeshData.Map3DOceanParkCoasterMesh.encoded }
}

extension Map3DOceanParkTower {
    static var encoded: [String: String] { Map3DMeshData.Map3DOceanParkTowerMesh.encoded }
}

extension Map3DOceanParkWheel {
    static var farStand: String { Map3DMeshData.Map3DOceanParkWheelFarMesh.farStand }
    static var encoded: [String: String] { Map3DMeshData.Map3DOceanParkWheelMesh.encoded }
}

extension Map3DOceanParkWheelRotor {
    static var encoded: [String: String] { Map3DMeshData.Map3DOceanParkWheelRotorMesh.encoded }
    static var cabins: [(colour: String, east: Float, north: Float, up: Float)] { Map3DMeshData.Map3DOceanParkWheelRotorMesh.cabins }
}
