import Foundation
import GameCore

/// What stands still on the native 3D map (ARCHITECTURE decision 229): the
/// ground, the track and what carries it, the platforms, the city and the
/// player's buildings, merged into one mesh per ``chunkSize`` square so the
/// app draws each square in one call and skips the squares out of view.
///
/// Derived from the world and never kept as a second copy of it: the app
/// makes a new one when the network or the city changes, off the main
/// thread. The trains move, so they are not here (``Map3DTrains``).
///
/// Sizes are real (the art direction "F 台灣版＋", `docs/art/3d-style-2026-10-13/`):
/// the track's bed, viaduct and piers are `Railway/` rail-3d's
/// (`integration/rail-structures.js`, `map3d.js`), at Taiwan Railway's
/// 1,067 mm gauge; the row houses follow `Railway/city_world_reference/`'s
/// lot rules (`world-DCb11kLR.js`: widths, floors, floor heights, the wall
/// colours). Decoration is chosen by ``map3DRandom(_:_:salt:)`` from where
/// it stands, never at random.
public struct Map3DScene: Sendable {
    /// One square of the map: its meshes and the box holding them.
    public struct Chunk: Sendable {
        public let column: Int
        public let row: Int
        /// Everything in the chunk at its full detail: its ground, track
        /// and roads (the first ``baseIndexCount`` indices), then its city.
        @Map3DHeldMesh public internal(set) var mesh: Map3DMesh
        /// Decision 238: how many of ``mesh``'s indices are its ground,
        /// track, roads and the player's buildings, drawn at every
        /// distance; the city's buildings follow them.
        public let baseIndexCount: Int
        /// Decision 238: the city's buildings simplified, drawn instead of
        /// the rest of ``mesh`` when the chunk is far from the camera
        /// (``Map3DCamera/wantsDetail(minimum:maximum:)``).
        @Map3DHeldMesh public internal(set) var far: Map3DMesh
        /// Decision 455: the simplified city's boxes, drawn with ``far``
        /// as instances of one box (``Map3DBoxInstance``).
        public let farBoxes: [Map3DBoxInstance]
        /// Decision 267: the city's smallest things, drawn only close up
        /// (``Map3DCamera/wantsClose(minimum:maximum:wasClose:)``) on top
        /// of the full mesh.
        @Map3DHeldMesh public internal(set) var close: Map3DMesh
        /// What stands in for some of ``close``'s models (the player's kit
        /// buildings' boxes): drawn with the full mesh, but not when
        /// ``close`` is, which they would hide.
        @Map3DHeldMesh public internal(set) var standIn: Map3DMesh
        /// Decision 1437: the city lots' kit layouts drawn close up, as
        /// ``close`` is, each an instance of its shared prototype
        /// (``Map3DCityKitPrototypes``) rather than a copy in ``close``.
        public var cityKits: [Map3DCityKitInstance] = []
        /// Decision 1989: its landmarks made of one model many times over,
        /// each an instance of its shared mesh (``Map3DLandmarkPrototypes``)
        /// rather than a copy in ``mesh`` (after ``baseIndexCount``) and
        /// ``far``: drawn in full with the one and from afar with the other.
        public var landmarks: [Map3DLandmarkInstance] = []
        /// Decision 232: the soft shadows on its ground, drawn after
        /// everything else.
        @Map3DHeldMesh public internal(set) var shadows: Map3DMesh
        /// Decision 244: its street furniture, drawn as instances of
        /// ``Map3DModelPack/standard``'s models when the chunk is drawn in
        /// full.
        public let props: [Map3DInstance]
        public let minimum: Map3DPoint
        public let maximum: Map3DPoint
        /// Decision 342: the top of its city (the rest of ``mesh`` and
        /// ``far``) in each of its ``Map3DSeeThrough/cells`` by
        /// ``Map3DSeeThrough/cells`` squares, row by row from the north
        /// west; `-infinity` where none stands.
        public let cityTops: [Float]
        /// Decision 352: its signs, billboards and screens, drawn when it
        /// is drawn in full.
        public let signs: [Map3DSign]
        /// Decision 368: built without its city in full and its closest
        /// detail (more than ``Map3DScene/detailRadius`` from where the
        /// camera looked), so drawn simplified, as from afar, until it is
        /// built again in full (``Map3DStreaming/Window``).
        public let coarse: Bool
        /// Decision 610: what stands out of the real buildings' street
        /// fronts (arcade pillars, window grilles, air conditioners, blade
        /// signs, rooftop rooms): drawn as ``close`` is, but left out on
        /// Battery Saver and when memory runs short
        /// (``Map3DRealFacade/draws(quality:lowPower:heat:tier:)``).
        @Map3DHeldMesh public var facade = Map3DMesh()
        /// Decision 709: how much of its ground, track and roads (the
        /// first ``baseIndexCount`` of ``mesh``'s indices), of ``far``, of
        /// ``farBoxes`` and of ``shadows`` each level draws from afar
        /// (``Map3DFarDetail``): each is kept the largest things first.
        public var baseSteps = Map3DFarDetail.Steps()
        public var farSteps = Map3DFarDetail.Steps()
        public var farBoxSteps = Map3DFarDetail.Steps()
        public var shadowSteps = Map3DFarDetail.Steps()
        /// Decision 2348: its ground from afar, the 64 m squares whole,
        /// drawn from ``Map3DFarDetail/groundSwapLevel`` out instead of the
        /// ground cut round the roads: the first ``groundIndexCount`` of
        /// ``mesh``'s indices. Empty, and that 0, where its ground is drawn
        /// as it is from everywhere.
        @Map3DHeldMesh public internal(set) var farGround = Map3DMesh()
        public internal(set) var groundIndexCount = 0
        /// Decision 1400: whether a raised deck crosses it (a viaduct, a
        /// track's bridge, a quad-track deck or a road bridge clear of the
        /// ground), so the clear night's street-light pools have something
        /// overhead to be dimmed under here
        /// (``Map3DRoadPresentation/wantsNightOverhead(lights:sunStrength:raisedDeckInView:)``).
        public var raisedDeck = false
        /// Decision 1325: the platform guides whose middle stands in this
        /// chunk, set only on chunks streamed in (`Map3DScene.chunks(_:of:…)`),
        /// so a train stopping beyond the scene's own region opens its
        /// doors (``Map3DTrainDoors/StreamedPlatforms``).
        var platformGuides: [PlatformGuide] = []
        /// Decision 1418: its trees as one low box a 64 m cell, drawn with
        /// ``farBoxes`` but casting no shadow (``Map3DFarCanopy``), the
        /// largest first, and how many of them each far level draws.
        public var farCanopy: [Map3DBoxInstance] = []
        public var farCanopySteps = Map3DFarDetail.Steps()
        /// Decision 1651 (`YEO-4`): contiguous index ranges of station
        /// buildings (`ownColourNear` in ``mesh``, `ownColourFar` in ``far``)
        /// so Clay Overview Mode keeps station exteriors vivid with zero extra
        /// draw calls when Clay Mode is off.
        public var stationNearRange: Range<Int> = 0..<0
        public var stationFarRange: Range<Int> = 0..<0
        /// Decision 1863: what of its meshes is still asked for once they
        /// are let go (``letGoOfMeshes(keeping:)``); `nil` while it has them.
        private(set) var letGo: LetGo?

        /// Decision 1863: a chunk's faces the ferries and the coach stops
        /// ask about (``Map3DScene/drawnWater(round:radius:)``), and how
        /// many triangles its ``mesh`` had.
        struct LetGo: Sendable {
            let faces: DrawnWater.Faces
            let triangles: Int
        }

        /// Decision 1863: whether its meshes were let go: they are on the
        /// GPU, or wait for it in ``Map3DScene/meshes``.
        public var hasLetGo: Bool { letGo != nil }

        /// Decision 1863: ``mesh``'s triangles, also once it is let go;
        /// decision 1989: and those of its landmarks drawn with it as
        /// instances (a coarse chunk shows none in full).
        public var triangleCount: Int {
            (letGo?.triangles ?? mesh.triangleCount) + (coarse ? 0 : Map3DLandmarkPrototypes.triangles(of: landmarks, full: true))
        }

        /// Decision 2454: the bytes of the meshes it holds; 0 once let go.
        var meshBytes: Int {
            guard letGo == nil else { return 0 }
            return [mesh, far, farGround, close, standIn, shadows, facade].reduce(0) {
                $0 + $1.vertices.count * MemoryLayout<Map3DVertex>.stride + $1.indices.count * MemoryLayout<UInt32>.stride
            }
        }

        /// Decision 1863: the one place a chunk's meshes are let go of.
        /// What is read after they are on the GPU stays: its box,
        /// ``cityTops``, ``props``, ``signs``, ``cityKits``, ``landmarks``,
        /// ``farBoxes`` (what the trackside camera looks past), and the `faces`
        /// the ferries and coach stops ask about. (The view keeps the street
        /// fronts of the chunks it draws itself: it makes and drops their
        /// buffers as the camera nears and leaves, decision 610.) Reading a
        /// mesh let go stops a Debug build (``Map3DHeldMesh``).
        mutating func letGoOfMeshes(keeping faces: DrawnWater.Faces) {
            guard letGo == nil else { return }
            letGo = LetGo(faces: faces, triangles: mesh.triangleCount)
            _mesh.letGo()
            _far.letGo()
            _farGround.letGo()
            _close.letGo()
            _standIn.letGo()
            _shadows.letGo()
            _facade.letGo()
        }

        /// Decision 455: ``far`` and ``farBoxes`` as one mesh, the boxes as
        /// the app's shader draws them.
        public var farWithBoxes: Map3DMesh {
            var mesh = far
            mesh.append(Map3DBoxInstance.mesh(farBoxes))
            return mesh
        }

        /// The triangles of ``far``, ``farBoxes`` and ``landmarks`` from afar.
        public var farTriangleCount: Int {
            far.triangleCount + farBoxes.reduce(0) { $0 + $1.triangleCount } + Map3DLandmarkPrototypes.triangles(of: landmarks, full: false)
        }

        /// Whether it has no simplified city.
        public var farIsEmpty: Bool { far.isEmpty && farBoxes.isEmpty && landmarks.isEmpty }
    }

    /// The side of a chunk, in metres.
    public static let chunkSize: Float = 512
    /// The most of the world a scene covers each way from the middle of
    /// what is built, in metres: a whole island's map would not fit a
    /// phone's memory as one scene (decision 89).
    public static let reach: Double = 6_000
    /// Decision 2608: how far each way the first scene is built on a map the
    /// camera builds ahead on (``Map3DStreaming/streams(_:)``), in metres:
    /// five chunks each side, past ``detailRadius``; the window builds on
    /// from there once it shows. Whole chunks, so none is cut at its edge.
    public static let streamingInitialReach: Double = 2_560
    /// Decision 2608: and on a device of little memory: four.
    public static let tightStreamingInitialReach: Double = 2_048
    /// Decision 2608: how far round that the first scene is built and not
    /// kept, in metres: without it the strips of road over its edge were cut
    /// off there, some 20 m short of where the chunk built next takes them
    /// up; with it, its outer chunks are those the window would build (with
    /// 64 m, all but a few triangles of them).
    static let initialApron: Double = 128

    /// Decision 2608: the one of the two for a device of `tier`.
    public static func streamingInitialReach(for tier: DeviceMemoryTier) -> Double {
        tier == .tight ? tightStreamingInitialReach : streamingInitialReach
    }

    /// What is shown round what is built, in metres.
    public static let margin: Double = 1_500
    /// Decision 368: how far from where the camera looks a real-world
    /// map's chunks are built with the city in full and its closest
    /// detail, in metres; further out only the simplified city. Following
    /// a train (at most 4 times its usual distance) draws the city in full
    /// some 1.4 km round it (``Map3DCamera/wantsDetail(minimum:maximum:wasDetailed:)``).
    /// The whole 12 km scene in full was 41 million vertices round Taipei
    /// on the high-speed demo, 1.9 GB, twice that once on the GPU too: over
    /// the 3.4 GB an iPhone 17 Pro lets the app have.
    public static let detailRadius: Float = 2_000
    /// How far above the track's height the rails' tops are drawn, in
    /// metres, the trains with them (decision 231). The game lays track on
    /// the ground at the ground's height; drawn there, the bed 0.35 m below
    /// the rails was under the ground and the plazas, and only the rails'
    /// tops showed. Lifted, the bed's top stands 0.5 m over the ground,
    /// over the real map's cover, roads and the shadows (up to
    /// ``Map3DShadow/lift``, 0.4 m), which would otherwise paint over the
    /// ballast where track crosses a road or a park.
    public static let railLift: Float = 0.85

    /// The world point (in world units) at the scene's origin.
    public let originX: Double
    public let originY: Double
    /// The part of the world the scene covers, in world units.
    public let region: WorldRegion
    public internal(set) var chunks: [Chunk]
    /// Decision 2388: whose words its signs are in, and so which atlas they
    /// are drawn from; `nil` when it hangs none.
    public let signSheet: Map3DSignSheet?
    /// Decision 1863: the meshes its ``chunks`` let go of that are not on
    /// the GPU yet (``setMeshesAside()``); `nil` while its chunks have them.
    var meshes: Map3DSceneMeshes?
    /// Decision 259: where its people walk and its vehicles drive.
    public let streetLife: Map3DStreetLife
    /// Decision 1210: street-life spots captured before track-clearance
    /// clipping (preserving pre-lift `ground` on lifted sidewalks) so
    /// incremental rebuilds can re-lift and re-clip cleanly when tracks or
    /// crossings are added or taken up.
    let unclippedStreetLifeSpots: [Map3DStreetLife.Spot]
    /// Decision 2489: unlifted road street-life segments captured on streaming
    /// maps so incremental rebuilds re-evaluate only the roads entering
    /// rebuilt chunks whenever ground heights, road beds, bridges or trenches
    /// change around edited track.
    let streetLifeRoadBatches: [Map3DStreetLife.RoadBatch]
    /// Decision 1325: rail centrelines and signed offsets, including stops
    /// whose visible platform belongs to a station landmark.
    struct PlatformGuide: Equatable, Sendable {
        let station: StationID
        let edge: TrackEdgeID
        let line: [Map3DPoint]
        let offset: Float

        var middle: Map3DPoint { line[line.count / 2] }
    }

    let platformGuides: [StationID: [PlatformGuide]]
    /// Decision 263: where its seeded streets cross the track.
    let levelCrossings: [Map3DLevelCrossing]
    /// Decision 270: its seeded streets, for the 2D map to draw the same.
    public let seededStreets: SeededStreetPlan
    /// Decision 339: on a real-world map, the real timetables' trains.
    public let realTrains: Map3DRealTrains?
    /// Decision 359: the player's track, where it runs in a tunnel and
    /// the ground drawn over it.
    public let trackCover: Map3DTrackCover
    /// Decision 625: the real stations' exterior studies stood in the scene.
    let stationExteriors: [Map3DStationExterior]
    /// Decision 794: the winter event's trees and lights, drawn only while
    /// it shows its decorations (``Map3DWinterLights/add(to:pack:eye:reach:)``).
    public let winterLights: Map3DWinterLights
    /// Decision 840: the Santa Claus village's reindeer, drawn all year
    /// (``Map3DReindeerHerd/add(to:pack:eye:reach:)``).
    public let reindeerHerd: Map3DReindeerHerd
    /// Decision 1109: Ocean Park's cable car, its towers, rope and
    /// cabins (``Map3DOceanParkCableway/add(to:pack:eye:second:reach:)``).
    public let oceanParkCableway: Map3DOceanParkCableway
    /// Decision 1110: the parts that turn of the landmarks it stands
    /// (``Map3DTurningRides/add(to:pack:eye:second:still:reach:)``).
    public let turningRides: Map3DTurningRides
    /// Decision 837: where its freight yards stand (``Map3DFreightYard``).
    public let freightYards: [Map3DFreightYard.Place]
    /// Decision 1615: the cutaway buildings beside its depots (decision
    /// 1589's control centre, signal and power room and workshop), drawn
    /// each frame near the camera and opened in the photo mode.
    public let cutawayFacilities: [Map3DCutawayPlacement]
    /// Decision 847: which of its platforms have screen doors, for the
    /// underground ones drawn through the ground (``Map3DXRay``).
    public let screenDoors: Map3DScreenDoors.Plan
    /// Decision 517 續 (BUILD3D-3): the ground as drawn, for taps
    /// (``Map3DPick/ground(of:world:)``).
    public let drawnGround: Map3DGroundGrid
    /// Decision 575 續 (CABLEWAY-FOOT-CLEARANCE): the footprints its real
    /// buildings were drawn from, for the cable cars laid in it to clear
    /// their roofs (``Map3DCableways``); `nil` with none.
    public let footprintTiles: FootprintTiles?

    /// Decision 1356: what the field-edge pass laid and where it stopped
    /// (``Map3DFieldEdges``); `nil` when none was asked for.
    var fieldEdges: FieldEdgeDeduplicator.Result?

    public var triangleCount: Int { chunks.reduce(0) { $0 + $1.triangleCount } }

    /// Decision 2454: the bytes of the meshes its chunks hold
    /// (``Map3DWeeklyRebuild/letsGoOfMeshes(tier:meshBytes:)``).
    public var meshBytes: Int { chunks.reduce(0) { $0 + $1.meshBytes } }

    /// Decision 709: the triangles one layer of the scene added as it was
    /// built, by where they are drawn: with the ground at every distance
    /// (`base`), with the city in full (`near`), simplified (`far`, and
    /// its `boxes`), close up (`close`) and blended over the ground
    /// (`shadows`).
    struct LayerTriangles: Equatable, Sendable {
        var layer: String
        var base = 0, near = 0, far = 0, boxes = 0, close = 0, shadows = 0
    }

    /// Decision 709: what each layer added, in the order they were built,
    /// for the far view's report (`Map3DFarViewTests`).
    let layers: [LayerTriangles]

    /// Decision 1463: what Hong Kong's footbridges and slopes drew and
    /// left out, for `HKFootbridgesAndSlopesTests`. Not part of what is
    /// drawn.
    var hongKongWalkways = Builder.HongKongWalkwayState()

    /// Decision 820: how long each step of building the scene took, in
    /// seconds, in the order they ran, for the build-time report
    /// (`Map3DSceneBuildTimeReportTests`). Not part of what is drawn.
    /// Decision 1063: with how long the building thread worked in each.
    let steps: [(step: String, seconds: Double, working: Double)]

    /// Decision 820: the `count` steps of building it that took longest,
    /// each step's times summed, the longest first, for the problem
    /// report's line (``Map3DSceneBuildTime/slowest``).
    public func slowestSteps(_ count: Int) -> [Map3DSceneBuildTime.Step] {
        var summed: [(step: String, seconds: Double, working: Double)] = []
        for (step, seconds, working) in steps {
            if let at = summed.firstIndex(where: { $0.step == step }) {
                summed[at].seconds += seconds
                summed[at].working += working
            } else {
                summed.append((step, seconds, working))
            }
        }
        return summed.sorted { $0.seconds > $1.seconds }.prefix(count).map {
            Map3DSceneBuildTime.Step(name: $0.step, seconds: $0.seconds, workingSeconds: $0.working)
        }
    }

    /// Decision 585 PR-3: the water as drawn within `radius` metres of
    /// `centre`, for the ferry piers to stand at its shore. The ground's
    /// faces (the first ``Chunk/baseIndexCount`` indices) no more than 4 m
    /// over `centre`'s, the top one at a point deciding: the base map's
    /// water areas, waterways and cover over them, or the ground's own
    /// water cells, as the player sees them (the base map's water areas
    /// alone missed a Gushan basin's further 70 m). And the city's
    /// buildings over it (the faces after them more than
    /// ``DrawnWater/buildingRise`` over `centre` and not upright: roofs
    /// and floors), which stand on the water drawn where the real ones
    /// stand on a quay or over the water (Gushan's ferry terminal,
    /// screenshot run 41927167376).
    ///
    /// Decision 1863: of a chunk whose meshes were let go, from the faces
    /// kept of it (``DrawnWater/Faces``), which answer the same.
    func drawnWater(round centre: Map3DPoint, radius: Float) -> DrawnWater {
        var water = DrawnWater()
        let top = centre.y + 4, rise = centre.y + DrawnWater.buildingRise
        func isNear(_ outline: DrawnWater.Outline) -> Bool {
            let low = outline.low, high = outline.high
            return high.x >= centre.x - radius && low.x <= centre.x + radius && high.z >= centre.z - radius && low.z <= centre.z + radius
        }
        func add(_ face: DrawnWater.Face) {
            if face.top <= top, isNear(face.outline) { water.add(face) }
        }
        func add(_ roof: DrawnWater.Roof) {
            if roof.top > rise, isNear(roof.outline) { water.add(roof) }
        }
        for chunk in chunks {
            if let kept = chunk.letGo?.faces {
                for face in kept.ground { add(face) }
                for roof in kept.roofs { add(roof) }
            } else {
                DrawnWater.read(chunk, ground: { add($0) }, roof: { add($0) })
            }
        }
        return water
    }

    /// Decision 585 PR-3: ground faces by the 8 m square, to ask of a point
    /// whether its top face is water (``drawnWater(round:radius:)``).
    struct DrawnWater {
        /// A triangle seen from above.
        struct Outline: Hashable, Sendable {
            let ax: Float, az: Float, bx: Float, bz: Float, cx: Float, cz: Float

            var low: (x: Float, z: Float) { (min(ax, bx, cx), min(az, bz, cz)) }
            var high: (x: Float, z: Float) { (max(ax, bx, cx), max(az, bz, cz)) }

            func covers(x: Float, z: Float) -> Bool {
                func side(_ px: Float, _ pz: Float, _ qx: Float, _ qz: Float) -> Float { (qx - px) * (z - pz) - (qz - pz) * (x - px) }
                let d1 = side(ax, az, bx, bz), d2 = side(bx, bz, cx, cz), d3 = side(cx, cz, ax, az)
                return !((d1 < 0 || d2 < 0 || d3 < 0) && (d1 > 0 || d2 > 0 || d3 > 0))
            }
        }

        /// A face of the ground: how high its middle and its top corner
        /// are, and whether it is water.
        struct Face: Hashable, Sendable {
            let outline: Outline
            let height: Float
            let top: Float
            let isWater: Bool
        }

        /// A face of the city's that is not upright, and its top corner.
        struct Roof: Hashable, Sendable {
            let outline: Outline
            let top: Float
        }

        /// Decision 1863: a chunk's faces kept once its meshes are let go:
        /// the ground's only where water is drawn (elsewhere the answer is
        /// "no water" without them), and the city's roofs and floors, in
        /// the mesh's order.
        struct Faces: Hashable, Sendable {
            var ground: [Face] = []
            var roofs: [Roof] = []

            var bytes: Int { ground.count * MemoryLayout<Face>.stride + roofs.count * MemoryLayout<Roof>.stride }
        }

        static let square: Float = 8
        /// A face of the city this far over the centre's height, metres,
        /// is a building's (a quay's paving and the street's small things
        /// lie lower).
        static let buildingRise: Float = 2
        private var squares: [Int64: [Face]] = [:]
        private var buildings: [Int64: [Roof]] = [:]

        private static func key(_ column: Int, _ row: Int) -> Int64 { Int64(column) << 32 | Int64(UInt32(bitPattern: Int32(row))) }

        private static func key(x: Float, z: Float) -> Int64 {
            key(Int((x / square).rounded(.down)), Int((z / square).rounded(.down)))
        }

        /// The squares `outline`'s box touches.
        static func span(_ outline: Outline) -> (columns: ClosedRange<Int>, rows: ClosedRange<Int>) {
            let s = square, low = outline.low, high = outline.high
            return (Int((low.x / s).rounded(.down))...Int((high.x / s).rounded(.down)),
                    Int((low.z / s).rounded(.down))...Int((high.z / s).rounded(.down)))
        }

        private static func forEachSquare(of outline: Outline, _ body: (Int64) -> Void) {
            let (columns, rows) = span(outline)
            for column in columns {
                for row in rows { body(key(column, row)) }
            }
        }

        mutating func add(_ face: Face) {
            Self.forEachSquare(of: face.outline) { squares[$0, default: []].append(face) }
        }

        mutating func add(_ roof: Roof) {
            Self.forEachSquare(of: roof.outline) { buildings[$0, default: []].append(roof) }
        }

        /// `chunk`'s ground faces (the first ``Chunk/baseIndexCount``
        /// indices) and the city's that are not upright, in order; after
        /// them those of its landmarks drawn in full as instances
        /// (decision 1989).
        static func read(_ chunk: Chunk, ground: (Face) -> Void, roof: (Roof) -> Void) {
            read(chunk.mesh, groundIndexCount: chunk.baseIndexCount, ground: ground, roof: roof)
            guard !chunk.landmarks.isEmpty, !chunk.coarse else { return }
            read(Map3DLandmarkPrototypes.copies(of: chunk.landmarks, full: true), groundIndexCount: 0, ground: ground, roof: roof)
        }

        private static func read(_ mesh: Map3DMesh, groundIndexCount: Int, ground: (Face) -> Void, roof: (Roof) -> Void) {
            let vertices = mesh.vertices, indices = mesh.indices
            var k = 0
            while k + 2 < indices.count {
                let a = vertices[Int(indices[k])], b = vertices[Int(indices[k + 1])], c = vertices[Int(indices[k + 2])]
                let isGround = k < groundIndexCount
                k += 3
                let outline = Outline(ax: a.x, az: a.z, bx: b.x, bz: b.z, cx: c.x, cz: c.z)
                let top = max(a.y, b.y, c.y)
                if isGround {
                    ground(Face(outline: outline, height: (a.y + b.y + c.y) / 3, top: top,
                                isWater: abs(a.layer - Map3DVertex.water) < 0.01 || abs(a.layer - Map3DVertex.ice) < 0.01))
                } else {
                    let area = abs((b.x - a.x) * (c.z - a.z) - (b.z - a.z) * (c.x - a.x)) / 2
                    if area > 0.5 { roof(Roof(outline: outline, top: top)) }
                }
            }
        }

        /// Whether the top face over (`x`, `z`) is water; `false` with none.
        func isWater(x: Float, z: Float) -> Bool {
            guard let faces = squares[Self.key(x: x, z: z)] else { return false }
            var best: (y: Float, water: Bool)?
            for face in faces where face.outline.covers(x: x, z: z) {
                if best.map({ face.height > $0.y + 0.001 }) ?? true { best = (face.height, face.isWater) }
            }
            return best?.water ?? false
        }

        /// Decision 2445: whether any ground was read over (`x`, `z`).
        func isGround(x: Float, z: Float) -> Bool {
            squares[Self.key(x: x, z: z)]?.contains { $0.outline.covers(x: x, z: z) } ?? false
        }

        /// Whether a building of the city stands over (`x`, `z`).
        func isBuilt(x: Float, z: Float) -> Bool {
            buildings[Self.key(x: x, z: z)]?.contains { $0.outline.covers(x: x, z: z) } ?? false
        }

        /// Water a boat can take: drawn as water, no building over it.
        func isOpenWater(x: Float, z: Float) -> Bool {
            isWater(x: x, z: z) && !isBuilt(x: x, z: z)
        }
    }

    /// Decision 1863: the 8 m squares (``DrawnWater/square``) water is
    /// drawn in, a bit each, by the chunk.
    struct WaterSquares {
        private static let side = Int(chunkSize / DrawnWater.square)
        /// A chunk's rows, north to south, a bit a square.
        private var rows: [Map3DStreaming.Key: [UInt64]] = [:]

        /// The part of `columns` in the chunk column `chunk`, as bits.
        private static func bits(_ columns: ClosedRange<Int>, in chunk: Int) -> UInt64 {
            let first = max(columns.lowerBound - chunk * side, 0), last = min(columns.upperBound - chunk * side, side - 1)
            return (UInt64.max >> UInt64(63 - (last - first))) << UInt64(first)
        }

        private static func chunk(of square: Int) -> Int { Int((Double(square) / Double(side)).rounded(.down)) }

        mutating func add(_ outline: DrawnWater.Outline) {
            let span = DrawnWater.span(outline)
            for column in Self.chunk(of: span.columns.lowerBound)...Self.chunk(of: span.columns.upperBound) {
                let bits = Self.bits(span.columns, in: column)
                for row in Self.chunk(of: span.rows.lowerBound)...Self.chunk(of: span.rows.upperBound) {
                    let first = max(span.rows.lowerBound - row * Self.side, 0), last = min(span.rows.upperBound - row * Self.side, Self.side - 1)
                    let key = Map3DStreaming.Key(column: column, row: row)
                    var lines = rows.removeValue(forKey: key) ?? Array(repeating: 0, count: Self.side)
                    for line in first...last { lines[line] |= bits }
                    rows[key] = lines
                }
            }
        }

        /// Whether water is drawn in any square `outline`'s box touches.
        func touches(_ outline: DrawnWater.Outline) -> Bool {
            let span = DrawnWater.span(outline)
            for column in Self.chunk(of: span.columns.lowerBound)...Self.chunk(of: span.columns.upperBound) {
                let bits = Self.bits(span.columns, in: column)
                for row in Self.chunk(of: span.rows.lowerBound)...Self.chunk(of: span.rows.upperBound) {
                    guard let lines = rows[Map3DStreaming.Key(column: column, row: row)] else { continue }
                    let first = max(span.rows.lowerBound - row * Self.side, 0), last = min(span.rows.upperBound - row * Self.side, Self.side - 1)
                    if lines[first...last].contains(where: { $0 & bits != 0 }) { return true }
                }
            }
            return false
        }
    }

    // MARK: - Letting go of the meshes (decision 1863)

    /// Decision 1863: every chunk lets go of its meshes, which wait for
    /// the GPU in ``meshes`` instead: one place, that every copy of the
    /// scene shares, so once the view has them there
    /// (``letGoOfMeshesOnTheGPU()``) no copy keeps them. Worked out first:
    /// what the ferries and the coach stops ask of the meshes
    /// (``DrawnWater/Faces``). Chunks that had let go stay as they are.
    public mutating func setMeshesAside() {
        guard chunks.contains(where: { !$0.hasLetGo }) else { return }
        // The whole scene's water first: a face may reach over its chunk's edge.
        var water = WaterSquares()
        for chunk in chunks {
            func add(_ face: DrawnWater.Face) { if face.isWater { water.add(face.outline) } }
            if let kept = chunk.letGo?.faces {
                for face in kept.ground { add(face) }
            } else {
                DrawnWater.read(chunk, ground: add, roof: { _ in })
            }
        }
        var waiting = meshes?.waiting ?? [:]
        for index in chunks.indices where !chunks[index].hasLetGo {
            waiting[Map3DStreaming.Key(column: chunks[index].column, row: chunks[index].row)] = chunks[index]
            var faces = DrawnWater.Faces()
            DrawnWater.read(chunks[index], ground: { if water.touches($0.outline) { faces.ground.append($0) } }, roof: { faces.roofs.append($0) })
            faces.ground = Map3DMesh.trimmed(faces.ground)
            faces.roofs = Map3DMesh.trimmed(faces.roofs)
            chunks[index].letGoOfMeshes(keeping: faces)
        }
        meshes = Map3DSceneMeshes(waiting)
    }

    /// Whether its meshes were set aside (``setMeshesAside()``).
    public var hasMeshesAside: Bool { meshes != nil }

    /// Decision 1863: its chunks (at `keys`, or all) with their meshes, in
    /// its order, for the GPU; those whose meshes are gone left out
    /// (``chunksWithoutMeshes(at:)``).
    public func chunksWithMeshes(at keys: Set<Map3DStreaming.Key>? = nil) -> [Chunk] {
        let waiting = meshes?.waiting ?? [:]
        return chunks.compactMap { chunk in
            let key = Map3DStreaming.Key(column: chunk.column, row: chunk.row)
            guard keys?.contains(key) ?? true else { return nil }
            return chunk.hasLetGo ? waiting[key] : chunk
        }
    }

    /// Decision 1863: its chunks (at `keys`, or all) whose meshes are gone:
    /// a view that does not draw them already has to have them built again.
    public func chunksWithoutMeshes(at keys: Set<Map3DStreaming.Key>? = nil) -> Set<Map3DStreaming.Key> {
        let waiting = meshes?.waiting ?? [:]
        var gone = Set<Map3DStreaming.Key>()
        for chunk in chunks where chunk.hasLetGo {
            let key = Map3DStreaming.Key(column: chunk.column, row: chunk.row)
            if waiting[key] == nil, keys?.contains(key) ?? true { gone.insert(key) }
        }
        return gone
    }

    /// Decision 1863: the view draws every chunk of it from the GPU (or
    /// holds those still to go there itself): the meshes set aside go, in
    /// every copy of the scene.
    public func letGoOfMeshesOnTheGPU() {
        meshes?.letGo()
    }

    // MARK: - Space

    /// Where world point (`x`, `y`, height `z`), in world units, is in the
    /// scene, in metres.
    public func point(worldX x: Double, worldY y: Double, height z: Double) -> Map3DPoint {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        return Map3DPoint(Float((x - originX) / metre), Float(z / metre), Float((y - originY) / metre))
    }

    public func point(_ coordinate: WorldCoordinate) -> Map3DPoint {
        point(worldX: Double(coordinate.x), worldY: Double(coordinate.y), height: Double(coordinate.z))
    }

    /// The world point (in world units, seen from above) at scene point
    /// `point`.
    public func worldPosition(of point: Map3DPoint) -> (x: Double, y: Double) {
        let metre = Double(WorldCoordinate.unitsPerMetre)
        return (originX + Double(point.x) * metre, originY + Double(point.z) * metre)
    }
}

/// Decision 1863: a chunk's mesh, which can be let go of once it is on the
/// GPU (``Map3DScene/Chunk/letGoOfMeshes(keeping:)``). Read after that it
/// is empty, and a Debug build stops there, so a reader missed is found by
/// the tests rather than as a hole in the map.
@propertyWrapper
public struct Map3DHeldMesh: Sendable {
    private var mesh: Map3DMesh
    private var isGone = false

    public init(wrappedValue: Map3DMesh) { mesh = wrappedValue }

    public var wrappedValue: Map3DMesh {
        get {
            #if DEBUG
            precondition(!isGone, "a chunk's mesh read after it was let go (decision 1863)")
            #endif
            return mesh
        }
        set {
            mesh = newValue
            isGone = false
        }
    }

    mutating func letGo() {
        mesh = Map3DMesh()
        isGone = true
    }
}

/// Decision 1863: a scene's chunks with their meshes, waiting to go to the
/// GPU. A scene is copied (the cache, the screen, the trains' and the
/// street life's closures); this is one object the copies share, emptied
/// when the view has the meshes.
final class Map3DSceneMeshes: @unchecked Sendable {
    private let lock = NSLock()
    private var chunks: [Map3DStreaming.Key: Map3DScene.Chunk]

    init(_ chunks: [Map3DStreaming.Key: Map3DScene.Chunk]) {
        self.chunks = chunks
    }

    var waiting: [Map3DStreaming.Key: Map3DScene.Chunk] { lock.withLock { chunks } }

    func letGo() {
        // Freed outside the lock.
        _ = lock.withLock { () -> [Map3DStreaming.Key: Map3DScene.Chunk] in
            defer { chunks = [:] }
            return chunks
        }
    }
}
