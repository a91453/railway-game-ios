import Foundation
import GameCore
import Map3DMeshData

// Decision 441: a depot is seen as one in 3D. Beside each depot station
// (`Station.isDepot`) stands a three-track maintenance shed in place of a
// passenger building, and at the Changhua Roundhouse (attraction t071) a
// turntable, the only one: a modern depot has none.
//
// Decision 785 (continued, 2026-11-30): four studio depot parts from
// `a91453/railway-assets-private-2`
// `game-art-previews/docs/art/depot-parts-2026-11/revision-2` (#808
// `a7848491`; lessons in `docs/studio/lessons/depot-parts.md`) join the
// depot yard: a through-track train wash (`depot-train-wash`), a
// single-track inspection shed (`depot-inspection-shed`), a crew
// dormitory (`depot-crew-dorm`), and a track maintenance base
// (`depot-track-base`), each with a near and `-far` LOD mesh encoded by
// `tools/train-models/glb_to_swift.py` in `Map3DDepotPartsMesh.swift`.
//
// Both earlier recipes are the private reference's Railway Facilities Pack 01
// (`Railway/railway-asset-pipeline-2026-10-22/tools/railway-asset-pipeline/railway_facilities_pack01.py`,
// `build_shed` and `build_turntable`), its boxes and sizes laid again here
// as native recipes in the station kit's builder; no mesh, texture or file
// of the pack is read. The pack's axes are x front, y left, z up from the
// box's middle; the kit's x front, y up from the box's foot, z right.

/// Decision 785 (continued): the four studio depot facility parts
/// (`depot-parts-2026-11/revision-2`), each encoded in native model space
/// (`+x` along track, `+y` left, `+z` up, ground at `z = 0`, origin at the
/// main body's plan centre) in `Map3DDepotPartsMesh.swift`.
public enum Map3DDepotParts {
    public enum Part: String, CaseIterable, Sendable {
        case trainWash = "depot-train-wash"
        case inspectionShed = "depot-inspection-shed"
        case crewDorm = "depot-crew-dorm"
        case trackBase = "depot-track-base"

        /// Horizontal bounds `(minX, maxX, minY, maxY)` in model space (metres).
        public var planBounds: (minX: Float, maxX: Float, minY: Float, maxY: Float) {
            switch self {
            case .trainWash: (-8.0, 8.0, -3.4, 4.2)
            case .inspectionShed: (-13.35, 13.35, -4.15, 4.15)
            case .crewDorm: (-9.0, 9.0, -7.0, 5.12)
            case .trackBase: (-9.3, 9.3, -5.3, 8.7)
            }
        }
    }

    /// Palette in the exact order given to `tools/train-models/glb_to_swift.py`:
    /// wallConcrete, claddingLight, roofSilver, concrete, steel, canopyBlue,
    /// safetyYellow, glazingDark, dark, timber, railTop. Every slot comes
    /// directly from ``Map3DPalette``.
    public static let meshPalette: [UInt32] = [
        Map3DPalette.concreteWalls[0],
        Map3DPalette.hallWalls[0],
        Map3DPalette.hallRoofs[2],
        Map3DPalette.concrete,
        Map3DPalette.steel,
        Map3DPalette.canopy,
        Map3DPalette.platformEdge,
        Map3DPalette.shadedGlass,
        Map3DPalette.dark,
        Map3DPalette.timber,
        Map3DPalette.railTop,
    ]

    /// Through-track clear envelope of `depot-train-wash` (metres in model space).
    public static let trainWashClearHalfWidth: Float = 2.1
    public static let trainWashClearHeight: Float = 4.8

    /// Through-track clear envelope and interior floor/pit heights of
    /// `depot-inspection-shed` (ruling `d75575c68069`: origin `z = 0` is
    /// ground; doorways clear `4.6 × 5.2 m`; interior concrete floor top
    /// `z = 0.15 m`, inspection pit band top `z = 0.17 m`).
    public static let inspectionShedClearHalfWidth: Float = 2.3
    public static let inspectionShedClearHeight: Float = 5.2
    public static let inspectionShedFloorTop: Float = 0.15
    public static let inspectionShedPitTop: Float = 0.17

    /// Vertical origin (`y` in scene space) for a through-track depot part
    /// straddling a track whose rail top sits at `railTop`.
    ///
    /// Placing the model's `z = 0` datum at `railTop - bedDrop` (the foot of
    /// the ballast/track bed, 0.35 m under the rail head) keeps the
    /// inspection shed's concrete floor (`+0.15 m`) and pit band (`+0.17 m`)
    /// cleanly below rail top (0.20 m and 0.18 m below, never covering rails)
    /// while giving 4.85 m of doorway/interior clearance above rail top for
    /// `inspectionShed` and 4.45 m for `trainWash` — clearing both generic
    /// (`3.65 m`) and studio (`≤ 4.2 m`) trains.
    public static func trackAlignedOriginY(railTop: Float, bedDrop: Float? = nil) -> Float {
        railTop - (bedDrop ?? Map3DScene.Builder.bedDrop)
    }

    /// Decoded near or `far` model for `part`.
    public static func model(_ part: Part, far: Bool = false) -> Map3DModelPack.Model? {
        let name = part.rawValue + (far ? "-far" : "")
        guard let text = encoded[name],
              let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette)
    }

    /// World-space 4-corner footprint of `part` placed at `origin` facing `forward`.
    public static func footprint(for part: Part, at origin: Map3DPoint, forward: Map3DPoint) -> [Map3DPoint] {
        let b = part.planBounds
        let left = Map3DPoint.up.cross(forward)
        return [
            origin + forward * b.maxX - left * (-b.minY),
            origin + forward * b.maxX + left * b.maxY,
            origin + forward * b.minX + left * b.maxY,
            origin + forward * b.minX - left * (-b.minY),
        ]
    }
}

/// The depot's maintenance shed and the roundhouse's turntable.
public enum Map3DDepotFacilities {
    /// The pack's colours not in ``Map3DPalette``: its steel, dark and
    /// glass, and its wall (the first of the concrete walls, #C9CCD5;
    /// the yard kit's shed's dado).
    static let steel = Map3DPalette.steel
    static let dark = Map3DPalette.dark
    static let glass = Map3DColor.rgb(0x26313D)
    static let wall = Map3DPalette.concreteWalls[0]
    /// MODEL_PALETTE_REVIEW §3 #2 (decision 785, later): the yard kit's
    /// shed's walls are concrete (``wall``) to 2.4 m over the ground and
    /// sheet steel above, in one of the big halls' wall colours
    /// (``Map3DPalette/hallWalls``) each depot picks: white #DADCDD,
    /// warm grey #BBB2A9, silver grey #A9B0B8 or cream #EBD099. Not the
    /// halls' brick #B0624A, which is masonry, not cladding.
    static let dado: Float = 2.4
    public static let claddings: [UInt32] = [0, 1, 2, 4].map { Map3DPalette.hallWalls[$0] }

    /// The cladding of the depot `station`'s shed: by its number, so a
    /// depot keeps its colour through saves and rebuilds and depots made
    /// one after another differ.
    public static func cladding(for station: StationID) -> UInt32 {
        let count = claddings.count
        return claddings[((station.rawValue % count) + count) % count]
    }
    /// The shed's and the parking canopy's sheet-steel roof: the big
    /// halls' silver-grey sheet steel (``Map3DPalette/hallRoofs``), not
    /// the city's pale flat roof, which from above ran into the ground.
    static let roof = Map3DPalette.hallRoofs[2]

    /// The shed's size: 36 m long (its open bays at +x), 16 m wide, its
    /// walls 6.4 m and its ridge 9 m high (`build_shed`).
    public static let shedLength: Float = 36
    public static let shedWidth: Float = 16
    static let shedWall: Float = 6.4
    static let shedRidge: Float = 9
    /// Track to track inside it, as the pack lays them.
    static let shedTracks: [Float] = [-5.1, 0, 5.1]

    /// `depot-maintenance-shed-a`: the floor, the back and side walls, the
    /// piers and lintel of the three open bays at the front (+x), a gabled
    /// roof with a vent along its ridge, five windows a side, and a track
    /// in each bay with its inspection pit between the rails. Its middle
    /// on the ground at the origin.
    public static let shed: Map3DMesh = {
        var kit = StationKitBuilder()
        let half = shedWidth / 2
        kit.box(0, 0, 0, shedLength, shedWidth, 0.2, Map3DPalette.concrete)
        kit.box(-shedLength / 2 + 0.18, 0, 0, 0.36, shedWidth, shedWall, wall)
        for z in [-half + 0.18, half - 0.18] { kit.box(0, 0, z, shedLength, 0.36, shedWall, wall) }
        for z in [-half + 0.22, -shedWidth / 6, shedWidth / 6, half - 0.22] {
            kit.box(shedLength / 2 - 0.18, 0, z, 0.36, 0.42, shedWall, steel)
        }
        kit.box(shedLength / 2 - 0.18, shedWall - 0.625, 0, 0.36, shedWidth, 0.55, Map3DPalette.canopy)
        // The roof's two sides, each a slab 0.22 m thick from the eaves to
        // the ridge.
        let rise = shedRidge - shedWall, slope = (half * half + rise * rise).squareRoot()
        for side: Float in [-1, 1] {
            kit.slab(centre: Map3DPoint(0, (shedWall + shedRidge) / 2, side * half / 2),
                     up: Map3DPoint(0, rise / slope, -side * half / slope), length: shedLength + 0.7, wide: slope, thickness: 0.22,
                     color: roof)
        }
        for z in shedTracks {
            kit.box(0, 0.2, z, shedLength - 1, 1.9, 0.14, dark)
            for rail: Float in [-0.5335, 0.5335] { kit.box(0, 0.35, z + rail, shedLength - 1, 0.075, 0.1, Map3DPalette.railTop) }
            // The pack's pit marker lies inside the bed, where it does not
            // show: here on its top between the rails.
            kit.box(-2, 0.34, z, 22, 0.72, 0.02, steel)
        }
        for x: Float in [-13, -7, -1, 5, 11] {
            for z in [-half + 0.02, half - 0.02] { kit.box(x, 3.425, z, 2.2, 0.05, 1.25, glass) }
        }
        kit.box(-2, shedRidge + 0.04, 0, 18, 0.28, 0.24, steel)
        return kit.mesh
    }()

    /// The shed far off: a box as long and wide, between its eaves and
    /// ridge high, its roof's colour on top.
    public static let shedFar: Map3DMesh = {
        var mesh = Map3DMesh()
        mesh.addBox(base: .zero, forward: Map3DPoint(1, 0, 0), length: shedLength, width: shedWidth, height: (shedWall + shedRidge) / 2,
                    top: roof, side: wall)
        return mesh
    }()

    /// The turntable's pit, to the outside of its rim, and its bridge.
    public static let pitRadius: Float = 13
    public static let bridgeLength: Float = 24

    /// `depot-turntable-a`: a pit with a concrete rim, a pivot, a 24 m
    /// bridge (+x along it) with sleepers, rails, a railing each side and
    /// a yellow plate at each end, and a small operator's cabin on it. Its
    /// middle on the ground at the origin.
    public static let turntable: Map3DMesh = {
        var kit = StationKitBuilder()
        kit.disk(y: 0.03, radius: 12.35, color: dark, sides: 32)
        kit.ring(from: 0, to: 0.38, inner: 12.35, outer: pitRadius, color: Map3DPalette.concrete, sides: 32)
        kit.cylinder(0, 0.08, 0, radius: 0.62, height: 0.64, color: steel, sides: 16)
        kit.box(0, 0.43, 0, bridgeLength, 2.8, 0.38, steel)
        kit.box(0, 0.79, 0, 23.6, 2.45, 0.08, dark)
        for index in -10...10 { kit.box(Float(index) * 1.08, 0.865, 0, 0.16, 2.35, 0.11, Map3DPalette.ballast) }
        for z: Float in [-0.5335, 0.5335] { kit.box(0, 0.97, z, 23.6, 0.075, 0.1, Map3DPalette.railTop) }
        for z: Float in [-1.27, 1.27] {
            kit.box(0, 1.6925, z, 23, 0.055, 0.055, steel)
            kit.box(0, 1.2275, z, 23, 0.045, 0.045, steel)
            for x: Float in [-11.2, -8, -4, 0, 4, 8, 11.2] { kit.box(x, 0.725, z, 0.055, 0.055, 1.25, steel) }
        }
        for x: Float in [-11.9, 11.9] { kit.box(x, 0.975, 0, 0.12, 2.7, 0.55, Map3DPalette.platformEdge) }
        kit.box(3.8, 0.625, 1.72, 2.2, 1.35, 1.75, wall)
        kit.box(3.8, 2.36, 1.72, 2.45, 1.55, 0.12, Map3DPalette.roof)
        kit.box(4.91, 1.21, 1.72, 0.06, 0.78, 0.82, glass)
        return kit.mesh
    }()

    /// The turntable far off: its pit and its bridge as a box.
    public static let turntableFar: Map3DMesh = {
        var kit = StationKitBuilder()
        kit.disk(y: 0.03, radius: pitRadius, color: dark, sides: 12)
        kit.mesh.addBox(base: .zero, forward: Map3DPoint(1, 0, 0), length: bridgeLength, width: 2.8, height: 1.2,
                        top: steel, side: steel)
        return kit.mesh
    }()

    /// Where the Changhua Roundhouse's turntable stands, and the middle of
    /// the roundhouse it serves (``Map3DTaipeiLandmark/changhuaRoundhouse``'s
    /// origin, the middle of OpenStreetMap's box round way 220285047).
    /// Decision 1154: the pit stands on OpenStreetMap's turntable (way
    /// 220285048, ODbL), 6.64 m east and 32.91 m south of that middle, the
    /// focus the stalls and their tracks radiate from
    /// (``LandmarkMesh/roundhouseFocus``); decision 441 had found it 22.3 m
    /// south, as the largest clear disc in the outline's hull. Its bridge
    /// lies towards that middle, along stall 6's track.
    public static let roundhouse = (latitude: 24.0858608, longitude: 120.5401168)
    public static let turntablePlace = (latitude: 24.0858608 - 32.91 / 110_759.58, longitude: 120.5401168 + 6.64 / 101_712.67)

    /// Decision 785: which of the depot yard kit's systems a depot's shed
    /// is built for, from the types of the trains its lines keep there:
    /// tall enough for every one of them. A railway, high-speed or other
    /// set (or a train of no type) needs Taiwan Railway's height; a metro
    /// set the steel-wheel metro's; the light metro (``TrainType/c``, the
    /// real light rails') the light rail's; the people mover
    /// (``TrainType/apm``, the Wenhu line's) Wenhu's. A depot no line
    /// keeps a train at is Taiwan Railway's.
    public static func system(for types: [TrainType?]) -> Map3DDepotYardKit.System {
        func need(_ type: TrainType?) -> Map3DDepotYardKit.System {
            guard let type else { return .taiwanRail }
            if type == .apm { return .wenhu }
            if type == .c { return .lightRail }
            return type.spec.family == .metro ? .metro : .taiwanRail
        }
        return types.map(need).max { $0.clearHeight < $1.clearHeight } ?? .taiwanRail
    }

    /// Height-placement audit 2 (2026-11-29): the height of a depot
    /// shed's floor, from its sidings' `track` height and the `low`est and
    /// `high`est drawn ground under it: level with the track where that
    /// is raised, so the shed stands with the yard on its viaduct, but
    /// never sunk into the ground, which is drawn over whatever stands
    /// under it (a yard in a trench, Hashimoto's 8 m deep, has its shed on
    /// the ground beside it); on its highest, as a landmark on a base
    /// stands (LANDMARK-PLINTH).
    public static func shedFloor(track: Float, low: Float, high: Float) -> Float {
        max(track, high)
    }

    /// The foot of the concrete base under a shed whose floor is at
    /// `floor`, the lowest ground under it `low`: ``baseTuck`` under that
    /// ground, so its foot does not show where the ground between the
    /// samples dips; `nil` (no base) when the floor is less than
    /// ``baseFrom`` over the ground.
    public static func baseFoot(floor: Float, low: Float) -> Float? {
        floor - low < baseFrom ? nil : low - baseTuck
    }
    static let baseFrom: Float = 0.1
    static let baseTuck: Float = 0.3

    /// The points the ground under the four `corners` (in order round
    /// them) is read at: the corners and a grid `step` metres apart
    /// inside.
    static func samples(_ corners: [Map3DPoint], step: Float = 4) -> [Map3DPoint] {
        guard corners.count == 4 else { return corners }
        let u = corners[1] - corners[0], v = corners[3] - corners[0]
        let nu = max(1, Int((u.length / step).rounded(.up))), nv = max(1, Int((v.length / step).rounded(.up)))
        var points: [Map3DPoint] = []
        for i in 0...nu {
            for j in 0...nv { points.append(corners[0] + u * (Float(i) / Float(nu)) + v * (Float(j) / Float(nv))) }
        }
        return points
    }

    /// Which way the bays of a depot's shed open, along its platforms'
    /// line (`along`), from the counts of track points beyond each end
    /// of them: towards the end more track runs on from (the yard's
    /// throat, where its sidings meet), the end the line starts at when
    /// neither has more.
    public static func baysFacing(beyondStart: Int, beyondEnd: Int) -> Float {
        beyondEnd > beyondStart ? 1 : -1
    }
}

extension StationKitBuilder {
    /// A slab `length` along x, `wide` along `up` (a direction across x),
    /// `thickness` thick, its middle at `centre`: a roof's side.
    mutating func slab(centre: Map3DPoint, up: Map3DPoint, length: Float, wide: Float, thickness: Float, color: UInt32) {
        let x = Map3DPoint(length / 2, 0, 0), v = up * (wide / 2)
        let w = (Map3DPoint(1, 0, 0).cross(up).normalized ?? Map3DPoint(0, 1, 0)) * (thickness / 2)
        let p = [centre - x - v - w, centre + x - v - w, centre + x + v - w, centre - x + v - w,
                 centre - x - v + w, centre + x - v + w, centre + x + v + w, centre - x + v + w]
        for f in [[0, 3, 2, 1], [4, 5, 6, 7], [0, 1, 5, 4], [1, 2, 6, 5], [2, 3, 7, 6], [3, 0, 4, 7]] {
            face(f.map { p[$0] }, inside: centre, color: color)
        }
    }

    /// A flat disc facing up, `y` over the origin.
    mutating func disk(y: Float, radius: Float, color: UInt32, sides: Int) {
        let centre = Map3DPoint(0, y, 0)
        for i in 0..<sides {
            let a0 = Float(i) * 2 * Float.pi / Float(sides), a1 = Float(i + 1) * 2 * Float.pi / Float(sides)
            face([centre, Map3DPoint(cosf(a0) * radius, y, sinf(a0) * radius), Map3DPoint(cosf(a1) * radius, y, sinf(a1) * radius)],
                 inside: centre - Map3DPoint(0, 1, 0), color: color)
        }
    }

    /// A ring round the origin from height `from` to `to`, `inner` to
    /// `outer` metres out: its top and its two sides.
    mutating func ring(from: Float, to: Float, inner: Float, outer: Float, color: UInt32, sides: Int) {
        let middle = (inner + outer) / 2
        for i in 0..<sides {
            let a0 = Float(i) * 2 * Float.pi / Float(sides), a1 = Float(i + 1) * 2 * Float.pi / Float(sides)
            func at(_ r: Float, _ a: Float, _ y: Float) -> Map3DPoint { Map3DPoint(cosf(a) * r, y, sinf(a) * r) }
            let mid = (a0 + a1) / 2
            face([at(inner, a0, to), at(inner, a1, to), at(outer, a1, to), at(outer, a0, to)],
                 inside: at(middle, mid, from), color: color)
            face([at(outer, a0, from), at(outer, a1, from), at(outer, a1, to), at(outer, a0, to)],
                 inside: at(middle, mid, (from + to) / 2), color: color)
            face([at(inner, a1, from), at(inner, a0, from), at(inner, a0, to), at(inner, a1, to)],
                 inside: at(middle, mid, (from + to) / 2), color: color)
        }
    }
}

// MARK: - Building

extension Map3DScene.Builder {
    /// Decision 441: a depot's maintenance shed beside its platforms (as
    /// a station's building stands, ``besidePlatforms(depth:wide:platforms:middle:)``),
    /// its length along them and its bays open towards the yard's throat.
    /// Close up the pack's shed with its shadow, far off a box. The cells
    /// it stands on.
    ///
    /// Decision 785: the shed is the depot yard kit's (``Map3DDepotYardKit``),
    /// its head, middles and tail laid along the sidings as many 12 m bays
    /// as fit them, as many tracks as the depot has sidings (2 to 4), as
    /// tall as its lines' trains need (``Map3DDepotFacilities/system(for:)``).
    ///
    /// Height-placement audit 2 (2026-11-29): its floor at its sidings'
    /// `track` height, or the highest ground under it where that is
    /// higher (``Map3DDepotFacilities/shedFloor(track:low:high:)``), on a
    /// concrete base down to the lowest ground; before, on the drawn
    /// ground at its middle, it stood up to 16 m under the sidings of a
    /// yard on a viaduct, its downhill side over the ground on a slope.
    mutating func addDepotShed(_ id: StationID, platforms: [LaidPlatform], path: Map3DStreetLife.Path,
                               middle: (point: Map3DPoint, along: Map3DPoint, right: Map3DPoint),
                               track: Float? = nil) -> Set<Map3DScene.ChunkKey> {
        let types = world.lines.filter { $0.depots.contains(id) }.flatMap(\.trains).map { world.train(id: $0)?.type }
        let system = Map3DDepotFacilities.system(for: types)
        let tracks = min(4, max(2, platforms.count)), bays = Map3DDepotYardKit.bays(forSiding: path.length)
        let depth = Map3DDepotYardKit.part(.shedHead, system: system, tracks: tracks).width, wide = Float(bays) * 12
        let (out, back) = besidePlatforms(depth: depth, wide: wide, platforms: platforms, middle: middle)
        // Track points within 60 m beyond each end of the platforms,
        // within 15 m of their line.
        let half = path.length / 2
        func beyond(_ sign: Float) -> Int {
            state.track.trackLines.reduce(0) { count, line in
                count + line.points.filter { p in
                    let d = p - middle.point, along = d.dot(middle.along) * sign
                    return along > half && along < half + 60 && abs(d.dot(middle.right)) < 15
                }.count
            }
        }
        let facing = middle.along * Map3DDepotFacilities.baysFacing(beyondStart: beyond(-1), beyondEnd: beyond(1))
        // Decision 1820: a real depot with the depot kit's sheds over its
        // stabling tracks has those in place of this one, and the rest of
        // its buildings where they stand beside this one.
        if let stood = addRealDepotKit(id, system: system) {
            return stood.union(addDepotParts(
                path: path, middle: middle,
                shedBack: back, shedOut: out, shedFacing: facing, shedWide: wide, shedDepth: depth,
                track: track
            ))
        }
        let centre0 = back + out * (depth / 2)
        let ground = drawnGround(x: centre0.x, z: centre0.z)
        // The ground under its footprint, its corners and every 4 m inside.
        let outline = Map3DMesh.footprint(centre: centre0, forward: facing, length: wide, width: depth)
        let heights = Map3DDepotFacilities.samples(outline).map { drawnGround(x: $0.x, z: $0.z) }
        let low = heights.min() ?? ground, high = heights.max() ?? ground
        let floor = Map3DDepotFacilities.shedFloor(track: track ?? ground, low: low, high: high)
        let foot = Map3DPoint(centre0.x, floor, centre0.z)
        let base = Map3DDepotFacilities.baseFoot(floor: floor, low: low)
        let saved = target
        defer { target = saved }
        let cladding = Map3DDepotFacilities.cladding(for: id)
        for (level, far) in [(Target.near, false), (.far, true)] {
            target = level
            let shed = far ? Map3DDepotYardKit.shedFarMesh(system: system, tracks: tracks, bays: bays, cladding: cladding)
                : Map3DDepotYardKit.shedMesh(system: system, tracks: tracks, bays: bays, cladding: cladding)
            mesh(at: foot) { mesh in
                mesh.append(shed, at: foot, forward: facing)
                // Its base: concrete walls round its footprint from under
                // the ground up to its floor, no top (the floor covers it).
                if let base {
                    mesh.addBox(base: Map3DPoint(foot.x, base, foot.z), forward: facing, length: wide, width: depth, height: floor - base,
                                top: Map3DPalette.concrete, side: Map3DPalette.concrete, capped: false)
                }
            }
            if !far { addShadow(centre: foot, forward: facing, length: wide, width: depth, spread: 3, darkness: 0.3) }
        }
        // The cells under its footprint.
        let corners = Map3DMesh.footprint(centre: foot, forward: facing, length: wide, width: depth)
        state.stations.houseFootprints.append(corners)
        state.stations.depotSheds[id] = (corners, base ?? floor)
        var used = cells(under: corners)
        used.formUnion(addDepotParts(
            path: path, middle: middle,
            shedBack: back, shedOut: out, shedFacing: facing, shedWide: wide, shedDepth: depth,
            track: track
        ))
        return used
    }

    /// Decision 785 (continued): places the four studio depot facility parts
    /// (`depot-parts-2026-11/revision-2`) around a depot yard:
    /// - `trainWash` and `inspectionShed` straddle straight, clear depot lead
    ///   tracks aligned at ``Map3DDepotParts/trackAlignedOriginY(railTop:bedDrop:)``
    ///   so trains pass through without clipping walls or covering rails
    ///   (ruling `d75575c68069`); `inspectionShed` falls back to the depot lot
    ///   when no clear single-track span is available.
    /// - `crewDorm` and `trackBase` stand on the depot lot beside the main shed,
    ///   clear of tracks, roads, and existing footprints.
    private mutating func addDepotParts(
        path: Map3DStreetLife.Path,
        middle: (point: Map3DPoint, along: Map3DPoint, right: Map3DPoint),
        shedBack: Map3DPoint, shedOut: Map3DPoint, shedFacing: Map3DPoint,
        shedWide: Float, shedDepth: Float, track: Float?
    ) -> Set<Map3DScene.ChunkKey> {
        var used = Set<Map3DScene.ChunkKey>()
        var occupied = state.stations.houseFootprints

        func emit(_ part: Map3DDepotParts.Part, at origin: Map3DPoint, forward: Map3DPoint,
                  floor: Float, low: Float, shadow: Bool) {
            let foot = Map3DPoint(origin.x, floor, origin.z)
            let base = Map3DDepotFacilities.baseFoot(floor: floor, low: low)
            let b = part.planBounds
            let left = Map3DPoint.up.cross(forward)
            let midX = (b.minX + b.maxX) / 2, midY = (b.minY + b.maxY) / 2
            let len = b.maxX - b.minX, wid = b.maxY - b.minY
            let boxCentre = foot + forward * midX + left * midY
            let saved = target
            defer { target = saved }
            for (level, far) in [(Target.near, false), (.far, true)] {
                target = level
                guard let model = Map3DDepotParts.model(part, far: far) else { continue }
                mesh(at: foot) { mesh in
                    Map3DStationFootbridge.add(model, to: &mesh, at: foot, forward: forward)
                    if let base {
                        if part == .trainWash {
                            // Two side plinths under the wash frames only,
                            // leaving the central |Y| < 2.1 m track corridor open.
                            for (y0, y1) in [(-3.4 as Float, -2.1 as Float), (2.1 as Float, 4.2 as Float)] {
                                let c = foot + left * ((y0 + y1) / 2)
                                mesh.addBox(base: Map3DPoint(c.x, base, c.z), forward: forward,
                                            length: len, width: y1 - y0, height: floor - base,
                                            top: Map3DPalette.concrete, side: Map3DPalette.concrete, capped: false)
                            }
                        } else {
                            mesh.addBox(base: Map3DPoint(boxCentre.x, base, boxCentre.z), forward: forward,
                                        length: len, width: wid, height: floor - base,
                                        top: Map3DPalette.concrete, side: Map3DPalette.concrete, capped: false)
                        }
                    }
                }
                if !far, shadow {
                    addShadow(centre: boxCentre, forward: forward, length: len, width: wid, spread: 2, darkness: 0.28)
                }
            }
            let fp = Map3DDepotParts.footprint(for: part, at: foot, forward: forward)
            occupied.append(fp)
            used.formUnion(cells(under: fp))
        }

        func placeSideLot(_ part: Map3DDepotParts.Part, candidates: [(origin: Map3DPoint, forward: Map3DPoint)]) -> Bool {
            for c in candidates {
                let fp = Map3DDepotParts.footprint(for: part, at: c.origin, forward: c.forward)
                guard isClearOfTrack(fp), isClearOfRoads(fp), !Self.overlaps(fp, occupied) else { continue }
                let ground = drawnGround(x: c.origin.x, z: c.origin.z)
                let heights = Map3DDepotFacilities.samples(fp).map { drawnGround(x: $0.x, z: $0.z) }
                let low = heights.min() ?? ground, high = heights.max() ?? ground
                let floor = Map3DDepotFacilities.shedFloor(track: track ?? ground, low: low, high: high)
                emit(part, at: c.origin, forward: c.forward, floor: floor, low: low, shadow: true)
                return true
            }
            return false
        }

        // 1. Side-lot crew dormitory (-Y entrance canopy faces toward the yard).
        let dormForward = shedOut.cross(.up).normalized ?? shedFacing
        _ = placeSideLot(.crewDorm, candidates: [
            (shedBack + shedOut * 8.0 + shedFacing * (shedWide / 2 + 4 + 9.0), dormForward),
            (shedBack + shedOut * 8.0 - shedFacing * (shedWide / 2 + 4 + 9.0), dormForward),
            (shedBack + shedOut * (shedDepth + 4 + 7.0), dormForward),
        ])

        // 2. Side-lot track maintenance base (+X roller shutters face the throat).
        let tbLeft = Map3DPoint.up.cross(shedFacing)
        let tbOutOffset: Float = tbLeft.dot(shedOut) >= 0 ? 6.3 : 9.7
        let tbBehindOffset: Float = shedDepth + 4 + (tbLeft.dot(shedOut) >= 0 ? 5.3 : 8.7)
        _ = placeSideLot(.trackBase, candidates: [
            (shedBack + shedOut * tbOutOffset - shedFacing * (shedWide / 2 + 4 + 9.3), shedFacing),
            (shedBack + shedOut * tbOutOffset + shedFacing * (shedWide / 2 + 4 + 9.3), shedFacing),
            (shedBack + shedOut * tbBehindOffset, shedFacing),
        ])

        // 3. Through-track train wash on a straight, clear depot lead track.
        if let spot = findDepotTrackSpot(
            part: .trainWash, sidingHalf: path.length / 2, middle: middle.point,
            facing: shedFacing, out: shedOut, occupied: occupied
        ) {
            let fp = Map3DDepotParts.footprint(for: .trainWash, at: spot.origin, forward: spot.forward)
            let heights = Map3DDepotFacilities.samples(fp).map { drawnGround(x: $0.x, z: $0.z) }
            let low = heights.min() ?? drawnGround(x: spot.origin.x, z: spot.origin.z)
            let floor = Map3DDepotParts.trackAlignedOriginY(railTop: spot.origin.y)
            emit(.trainWash, at: spot.origin, forward: spot.forward, floor: floor, low: low, shadow: false)
        }

        // 4. Through-track single-bay inspection shed on a straight, clear lead track
        //    (falling back to the depot lot beside the main shed when no clear span fits).
        if let spot = findDepotTrackSpot(
            part: .inspectionShed, sidingHalf: path.length / 2, middle: middle.point,
            facing: shedFacing, out: shedOut, occupied: occupied
        ) {
            let fp = Map3DDepotParts.footprint(for: .inspectionShed, at: spot.origin, forward: spot.forward)
            let heights = Map3DDepotFacilities.samples(fp).map { drawnGround(x: $0.x, z: $0.z) }
            let low = heights.min() ?? drawnGround(x: spot.origin.x, z: spot.origin.z)
            let floor = Map3DDepotParts.trackAlignedOriginY(railTop: spot.origin.y)
            emit(.inspectionShed, at: spot.origin, forward: spot.forward, floor: floor, low: low, shadow: false)
        } else {
            _ = placeSideLot(.inspectionShed, candidates: [
                (shedBack + shedOut * (shedDepth + 4 + 4.15) + shedFacing * (shedWide / 2 - 13.35), shedFacing),
                (shedBack + shedOut * (shedDepth + 4 + 4.15) - shedFacing * (shedWide / 2 - 13.35), shedFacing),
            ])
        }

        // 5. Decision 1615: decision 1589's three cutaway buildings on the lot.
        placeCutaways(shedBack: shedBack, shedOut: shedOut, shedFacing: shedFacing, shedWide: shedWide,
                      shedDepth: shedDepth, track: track, occupied: occupied)

        return used
    }

    /// Decision 1615: stands decision 1589's cutaway buildings (the
    /// control centre, the signal and power room, the workshop, in that
    /// order) on the depot's lot, each at the first of its spots behind
    /// the shed or beyond its ends that is clear as the depot's side-lot
    /// parts are (``Map3DScene/Builder/isClearOfTrack(_:)``,
    /// ``Map3DScene/Builder/isClearOfRoads(_:)``, no other building's
    /// footprint, nor another cutaway's), its floor where
    /// ``Map3DDepotFacilities/shedFloor(track:low:high:)`` puts it and its
    /// base down to the lowest ground (``Map3DDepotFacilities/baseFoot(floor:low:)``).
    /// They are drawn by the frame, near the camera, not into the chunks:
    /// only ``Map3DScene/cutawayFacilities`` records them, so nothing the
    /// chunks draw moves; one with no clear spot is left out.
    private mutating func placeCutaways(shedBack: Map3DPoint, shedOut: Map3DPoint, shedFacing: Map3DPoint,
                                        shedWide: Float, shedDepth: Float, track: Float?, occupied: [[Map3DPoint]]) {
        var taken = occupied + state.stations.cutawayFacilities.map(\.footprint)
        let gap: Float = 5
        for facility in [Map3DCutawayFacilityKind.operationsControlCenter, .signalAndPowerRoom, .depotWorkshop] {
            let box = Map3DCutawayPlacement.bounds(of: facility)
            let halfLength = box.size.x / 2, halfWidth = box.size.z / 2
            // Plan middles: two rows behind the shed, along it and past
            // its ends; then beyond each end, beside the shed.
            var middles: [Map3DPoint] = []
            for row in [shedDepth + gap + halfWidth, shedDepth + 2 * gap + 3 * halfWidth] {
                for step: Float in [0, -1, 1, -2, 2] {
                    middles.append(shedBack + shedOut * row + shedFacing * (step * (2 * halfLength + gap)))
                }
            }
            for sign: Float in [1, -1] {
                middles.append(shedBack + shedOut * (shedDepth / 2) + shedFacing * (sign * (shedWide / 2 + gap + halfLength)))
            }
            for middle in middles {
                // The building's origin is its own (0, 0, 0), not its box's middle.
                let probe = Map3DCutawayPlacement(facility: facility, origin: Map3DPoint(middle.x, 0, middle.z), forward: shedFacing)
                let shift = probe.worldPoint(fromLocal: Map3DPoint(box.centre.x, 0, box.centre.z)) - probe.origin
                let at = Map3DPoint(middle.x - shift.x, 0, middle.z - shift.z)
                let fp = Map3DCutawayPlacement(facility: facility, origin: at, forward: shedFacing).footprint
                guard !Self.overlaps(fp, taken), isClearOfRoads(fp), isClearOfTrack(fp), isClearOfTrackSpans(fp) else { continue }
                let ground = drawnGround(x: at.x, z: at.z)
                let heights = Map3DDepotFacilities.samples(fp).map { drawnGround(x: $0.x, z: $0.z) }
                let low = heights.min() ?? ground, high = heights.max() ?? ground
                let floor = Map3DDepotFacilities.shedFloor(track: track ?? ground, low: low, high: high)
                let base = Map3DDepotFacilities.baseFoot(floor: floor, low: low) ?? floor
                let placement = Map3DCutawayPlacement(facility: facility, origin: Map3DPoint(at.x, floor, at.z),
                                                      forward: shedFacing, baseY: base)
                state.stations.cutawayFacilities.append(placement)
                taken.append(placement.footprint)
                break
            }
        }
    }

    /// Decision 1615: whether no piece of track out of a tunnel passes
    /// within `margin` metres of the rectangle `footprint` (its corners in
    /// ``Map3DMesh/footprint(centre:forward:length:width:)``'s order),
    /// read along each piece every metre: ``isClearOfTrack(_:)`` reads
    /// only the points a line is drawn through, which a long straight
    /// piece has few of.
    func isClearOfTrackSpans(_ footprint: [Map3DPoint], margin: Float = 4) -> Bool {
        guard footprint.count == 4 else { return false }
        let middle = footprint.reduce(Map3DPoint.zero) { $0 + $1 } * 0.25
        guard let along = (footprint[0] - footprint[3]).normalized, let across = (footprint[1] - footprint[0]).normalized else { return false }
        let halfAlong = (footprint[0] - footprint[3]).length / 2 + margin, halfAcross = (footprint[1] - footprint[0]).length / 2 + margin
        let reach = halfAlong + halfAcross
        func near(_ p: Map3DPoint) -> Bool {
            let d = p - middle
            return abs(d.dot(along)) < halfAlong && abs(d.dot(across)) < halfAcross
        }
        for line in state.track.trackLines where line.kind != .tunnel {
            for (a, b) in zip(line.points, line.points.dropFirst()) {
                let span = Map3DPoint(b.x - a.x, 0, b.z - a.z), length = span.length
                // The piece's nearest point to the middle, seen from above.
                let t = length > 0 ? min(max((middle - a).dot(span) / (length * length), 0), 1) : 0
                let nearest = a + span * t
                guard Map3DPoint(nearest.x - middle.x, 0, nearest.z - middle.z).length < reach else { continue }
                let steps = max(1, Int(length.rounded(.up)))
                for step in 0...steps where near(a + span * (Float(step) / Float(steps))) { return false }
            }
        }
        return true
    }

    /// Finds the closest straight, non-tunnel track span on the depot's throat/lead
    /// where `part` can straddle the rails without colliding with adjacent tracks,
    /// platforms, roads, or `occupied` footprints.
    private func findDepotTrackSpot(
        part: Map3DDepotParts.Part, sidingHalf: Float, middle: Map3DPoint,
        facing: Map3DPoint, out: Map3DPoint, occupied: [[Map3DPoint]]
    ) -> (origin: Map3DPoint, forward: Map3DPoint)? {
        let b = part.planBounds
        let length = b.maxX - b.minX, halfLength = length / 2
        let halfLeft = b.maxY, halfRight = -b.minY
        let maxSide = max(halfLeft, halfRight)
        var best: (along: Float, origin: Map3DPoint, forward: Map3DPoint)?

        for line in state.track.trackLines where line.kind != .tunnel {
            guard let trackPath = Map3DStreetLife.Path(line.points), trackPath.length >= length + 4 else { continue }
            var s = halfLength + 2
            while s <= trackPath.length - halfLength - 2 {
                defer { s += 10 }
                let at = trackPath.at(s), p = at.point
                let d = p - middle
                let along = d.dot(facing), across = abs(d.dot(out))
                guard along > sidingHalf + 8, along < sidingHalf + 160, across < 40 else { continue }
                if let best, along >= best.along { continue }
                // Orient +Y (left) toward the depot's outer side so the wash's
                // control box faces outward.
                let flatAlong = Map3DPoint(at.along.x, 0, at.along.z).normalized ?? facing
                let left0 = Map3DPoint.up.cross(flatAlong)
                let dir = left0.dot(out) >= 0 ? flatAlong : -flatAlong
                let left = Map3DPoint.up.cross(dir)

                // Straightness & level check over the part's full length.
                var straight = true
                for dt in [-halfLength, -halfLength / 2, halfLength / 2, halfLength] {
                    let q = trackPath.at(s + dt).point
                    if abs((q - p).dot(left)) > 0.35 || abs(q.y - p.y) > 0.35 {
                        straight = false
                        break
                    }
                }
                guard straight else { continue }

                // Must not overlap any non-tunnel platform slab.
                let hitsPlatform = state.platforms.laidPlatforms.contains { laid in
                    laid.structure != .tunnel && laid.line.contains { q in
                        let dq = q - p
                        return abs(dq.dot(dir)) < halfLength + 2
                            && abs(dq.dot(left)) < maxSide + abs(laid.offset) + laid.width / 2 + 1
                    }
                }
                guard !hitsPlatform else { continue }

                // Must clear all adjacent tracks (points outside the host centerline).
                let hitsOtherTrack = state.track.trackLines.contains { other in
                    other.kind != .tunnel && other.points.contains { q in
                        let dq = q - p
                        guard abs(dq.dot(dir)) < halfLength + 2 else { return false }
                        let ly = dq.dot(left)
                        if abs(ly) < 1.0 { return false }
                        return ly > 0 ? ly < halfLeft + 1.5 : -ly < halfRight + 1.5
                    }
                }
                guard !hitsOtherTrack else { continue }

                let fp = Map3DDepotParts.footprint(for: part, at: p, forward: dir)
                guard isClearOfRoads(fp), !Self.overlaps(fp, occupied) else { continue }
                best = (along, p, dir)
            }
        }
        return best.map { ($0.origin, $0.forward) }
    }

    /// Decision 441: on a real-world map, the Changhua Roundhouse's
    /// turntable where it stands, its bridge towards the roundhouse; none
    /// where the player's track or platforms come. Close up the pack's
    /// turntable, far off its pit and a box for its bridge. The cells it
    /// stands on, none when it is not in the scene.
    mutating func addRoundhouseTurntable(frame: RealWorldFrame) -> Set<Map3DScene.ChunkKey> {
        let place = Map3DDepotFacilities.turntablePlace, house = Map3DDepotFacilities.roundhouse
        let at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
        guard contains(x: at.x, y: at.y) else { return [] }
        let toward = frame.worldPosition(latitude: house.latitude, longitude: house.longitude)
        let centre = point(x: at.x, y: at.y, height: 0), middle = point(x: toward.x, y: toward.y, height: 0)
        let forward = Map3DPoint(middle.x - centre.x, 0, middle.z - centre.z).normalized ?? Map3DPoint(1, 0, 0)
        let size = 2 * Map3DDepotFacilities.pitRadius
        let outline = Map3DMesh.footprint(centre: centre, forward: forward, length: size, width: size)
        guard isClearOfTrack(outline) else { return [] }
        // Decision 1162: on the highest ground under its pit, as the
        // roundhouse's yard (``Map3DTaipeiLandmark/yard``), on a gravel
        // pad capped just under its rim down past the lowest: on the
        // lowest, the pit's floor 3 cm over it was under the ground on its
        // uphill side.
        let heights = Map3DDepotFacilities.samples(outline, step: 2).map { drawnGround(x: $0.x, z: $0.z) }
        let high = heights.max() ?? 0, low = heights.min() ?? 0
        let foot = Map3DPoint(centre.x, high, centre.z)
        let pad = Map3DPoint(centre.x, low - LandmarkMesh.plinthTuck, centre.z)
        let saved = target
        defer { target = saved }
        for (level, model) in [(Target.near, Map3DDepotFacilities.turntable), (.far, Map3DDepotFacilities.turntableFar)] {
            target = level
            mesh(at: foot) { mesh in
                mesh.append(model, at: foot, forward: forward)
                mesh.addBox(base: pad, forward: forward, length: size, width: size,
                            height: high - Map3DTaipeiLandmark.yardUnder - pad.y, top: Map3DPalette.ballast, side: Map3DPalette.ballast)
            }
        }
        return cells(under: outline)
    }
}

extension Map3DDepotParts {
    static var encoded: [String: String] { Map3DMeshData.Map3DDepotPartsMesh.encoded }
}
