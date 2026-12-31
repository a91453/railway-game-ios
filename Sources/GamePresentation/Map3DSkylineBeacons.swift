import Foundation
import GameCore

/// Decision 2357: the tallest landmarks seen past the built ground. The
/// city stays built 3 km round what the camera looks at
/// (``Map3DStreaming/around``); from 3 to 12 km only the landmarks of
/// ``catalog`` are drawn, each by its own far model, standing in the haze.
///
/// How clearly one shows is ``fog(land:distance:rayY:visibility:)``, the
/// same sum whichever draws it, its chunk or this layer, so nothing changes
/// at the line between the two. `map3dSkylineFog` in `Map3DShaders.metal`
/// and Android's `Map3DSkylineBeaconsEngine.kt` work out the same; change
/// the three together.
public enum Map3DSkylineBeacons {
    // MARK: - The landmarks

    /// How high over its floor a landmark must reach, in metres.
    public static let leastHeight: Float = 120
    /// The most of them, and of their far models' triangles, on one map and
    /// in one frame. Decision 2390: 16,000 triangles, from 15,000: Hong
    /// Kong's eight have 15,462 with the new Central Plaza.
    public static let mostOnAMap = 18
    public static let mostTriangles = 16_000

    /// A landmark of the layer: its name (its near model's in Android's
    /// packs), its map's folder, its middle, its top over its floor and,
    /// for where no ground is at hand (Android past its land), its floor over
    /// the map's datum, metres: the map's own ground there
    /// (`Map3DSkylineBeaconsGroundTests`), 0 for a map not open yet.
    public struct Beacon: Equatable, Sendable {
        public let id: String
        public let map: String
        public let latitude: Double
        public let longitude: Double
        public let height: Float
        public let floor: Float

        init(_ id: String, _ map: String, _ latitude: Double, _ longitude: Double, height: Float, floor: Float) {
            self.id = id
            self.map = map
            self.latitude = latitude
            self.longitude = longitude
            self.height = height
            self.floor = floor
        }
    }

    /// Every landmark the game has that reaches ``leastHeight`` and stands
    /// by itself: a station and a bridge are set by the track or the road
    /// through them, which only the built ground has
    /// (`Map3DSkylineBeaconsTests` holds this list to the landmarks').
    public static let catalog: [Beacon] = [
        Beacon("taipei101", "taiwan", 25.033946307135494, 121.56455513294843, height: 508, floor: 9),
        Beacon("kaohsiung85SkyTower", "taiwan", 22.611616109117193, 120.3001601108381, height: 378, floor: 2),
        Beacon("shinKongLifeTower", "taiwan", 25.04598631427511, 121.51531117744537, height: 244.15, floor: 4),
        Beacon("tw-landmark-chung-tai-chan-monastery", "taiwan", 24.00931769, 120.94442356, height: 137.16, floor: 482),
        Beacon("tw-landmark-heping-power-plant", "taiwan", 24.30619654, 121.7658898, height: 250, floor: 10),
        Beacon("tw-landmark-taichung-diamond-tower", "taiwan", 24.16128813895535, 120.63614550493072, height: 225, floor: 74.3),
        Beacon("international-commerce-centre", "hongkong", 22.303338, 114.1602056, height: 463.17, floor: 29),
        Beacon("hk-landmark-central-plaza", "hongkong", 22.2801147, 114.1735806, height: 374.5, floor: 5),
        Beacon("cheung-kong-center", "hongkong", 22.279541, 114.1605384, height: 284.94, floor: 15.3),
        Beacon("hsbc-main-building", "hongkong", 22.2802842, 114.1595382, height: 185.09, floor: 10.1),
        Beacon("hk-landmark-two-ifc", "hongkong", 22.2852974845, 114.1592803037, height: 415.55, floor: 4.3),
        Beacon("hk-landmark-the-center", "hongkong", 22.284675523607383, 114.15471804141286, height: 343.7, floor: 6.6),
        Beacon("hk-landmark-bank-of-china-tower", "hongkong", 22.2792528079, 114.1615687373, height: 364.12, floor: 11.7),
        Beacon("hk-landmark-nina-tower", "hongkong", 22.3683971475, 114.1127543035, height: 320.4, floor: 5),
        Beacon("fukuoka-tower", "fukuoka", 33.5933009, 130.351582, height: 234, floor: 4.7),
        Beacon("yamaguchi-kaikyo-yume-tower", "fukuoka", 33.9498014, 130.9297391, height: 153, floor: 3),
        Beacon("kansai-kyoto-tower", "kansai", 34.9875208, 135.7593251, height: 131, floor: 28),
        Beacon("kansai-abeno-harukas", "kansai", 34.6457438, 135.5144182, height: 300, floor: 15.9),
        Beacon("kansai-umeda-sky", "kansai", 34.705295, 135.4901388, height: 173, floor: 0),
        Beacon("jp-landmark-rinku-gate-tower", "kansai", 34.4112745, 135.2998453, height: 256.1, floor: 4),
        Beacon("jp-landmark-tokyo-skytree", "tokyo", 35.7100822, 139.8107342, height: 634, floor: 0),
        Beacon("jp-landmark-tokyo-tower", "tokyo", 35.65858846, 139.74546589, height: 330.9, floor: 0),
    ]

    private static let ids = Set(catalog.map(\.id))

    /// Whether the landmark called `id` is one of the layer's.
    static func holds(_ id: String) -> Bool { ids.contains(id) }

    // MARK: - How clearly one shows

    /// To this far from the eye the air takes nothing away, in metres; and
    /// how much farther leaves 1/e of it.
    public static let clearTo: Float = 1_500
    public static let airScale: Float = 7_250
    /// Between these it fades out whole, in metres.
    public static let fadesFrom: Float = 11_000
    public static let farthest: Float = 12_000
    /// Up to the first it is in the haze as all round it is, from the second
    /// on in the layer's own air, between them something of both, in metres:
    /// before the first block it could leave (``Map3DStreaming/around``).
    public static let ownAir: (from: Float, whole: Float) = (1_000, 2_500)
    /// Past this none is looked at, whatever the weather, in metres from the
    /// eye: the last of ``farthest`` and a landmark's own width.
    public static let looksTo: Float = 12_500
    /// How steeply down a ray may look before the ground's haze has all of
    /// it (`-ray.y`): the foot of a far one, under the horizon, melts into
    /// the haze, as no ground is drawn round it.
    public static let mistSlope: Float = 0.03
    /// The far plane while any is drawn, in metres.
    public static let drawsTo: Float = 15_000

    /// How far one sees in the day's weather, as a share of a clear day's:
    /// the square of how near the weather brings the fog's end
    /// (``Map3DLighting/fogScale``), 0.58 in rain.
    public static func visibility(fogFar: Float) -> Float {
        guard fogFar.isFinite else { return 1 }
        let share = min(max(fogFar, 0.1), 1)
        return share * share
    }

    /// How much of a landmark `distance` metres from the eye the air leaves
    /// (1 whole, 0 none). 0 for a distance or a visibility that is none.
    public static func clarity(distance: Float, visibility: Float = 1) -> Float {
        guard distance.isFinite, visibility.isFinite, visibility > 0 else { return 0 }
        let seen = max(distance, 0) / visibility
        return expf(-max(seen - clearTo, 0) / airScale) * (1 - Map3DSeeThrough.smoothstep(fadesFrom, farthest, seen))
    }

    /// How much of that a ray of slope `rayY` keeps over the ground's haze.
    public static func overMist(rayY: Float) -> Float {
        guard rayY.isFinite else { return 0 }
        return 1 - Map3DSeeThrough.smoothstep(0, mistSlope, -rayY)
    }

    /// The fog on a point of a landmark of the layer (0–1): `land`, what
    /// anything else there has (``Map3DGrade/combinedFog(distance:fogNear:fogFar:eyeHeight:way:hazeDensity:hazeHeight:edge:)``),
    /// or the air's alone where that is less (``ownAir``). Near the eye it
    /// is `land`, to the bit.
    public static func fog(land: Float, distance: Float, rayY: Float, visibility: Float = 1) -> Float {
        let air = 1 - clarity(distance: distance, visibility: visibility) * overMist(rayY: rayY)
        return land - max(land - air, 0) * Map3DSeeThrough.smoothstep(ownAir.from, ownAir.whole, distance)
    }

    /// Whether any of a landmark `height` metres tall on `floor` may show
    /// from an eye `eyeHeight` metres up and `away` metres off, seen from
    /// above.
    public static func shows(away: Float, eyeHeight: Float, floor: Float, height: Float, visibility: Float = 1) -> Bool {
        guard away.isFinite, eyeHeight.isFinite, floor.isFinite, height.isFinite, away <= looksTo else { return false }
        let up = floor + height - eyeHeight, distance = max((away * away + up * up).squareRoot(), 1)
        return clarity(distance: distance, visibility: visibility) * overMist(rayY: up / distance) > 0.002
    }

    // MARK: - Where one stands

    /// The Earth's radius in ``RealWorldFrame``, metres.
    static let earthRadius = 6_378_137.0

    /// How far `to` is from `from` on a map whose scale is `from`'s: metres
    /// east and south (a scene's x and z: z grows to the south).
    public static func offset(from: (latitude: Double, longitude: Double), to: (latitude: Double, longitude: Double)) -> (x: Double, z: Double) {
        func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }
        func mercator(_ latitude: Double) -> Double { atanh(sin(radians(min(max(latitude, -85), 85)))) }
        let scale = earthRadius * cos(radians(min(max(from.latitude, -85), 85)))
        return (radians(to.longitude - from.longitude) * scale, (mercator(from.latitude) - mercator(to.latitude)) * scale)
    }

    /// The compass bearing of an ``offset(from:to:)``, degrees from north,
    /// 0 up to 360; 0 for no way at all.
    public static func bearing(x: Double, z: Double) -> Double {
        guard x.isFinite, z.isFinite, x != 0 || z != 0 else { return 0 }
        let degrees = atan2(x, -z) * 180 / .pi
        return degrees < 0 ? degrees + 360 : degrees
    }

    // MARK: - Ready to draw

    /// One standing in a scene: its far model with its base where it has
    /// one, in the scene's metres, as its chunk holds it.
    public struct Placed: Sendable {
        public let id: String
        /// The chunk its middle is in, which draws it once built.
        public let key: Map3DStreaming.Key
        /// Empty once it is on the GPU (``withoutMesh``).
        public private(set) var mesh: Map3DMesh
        public let triangles: Int
        public let floor: Float
        public let minimum: Map3DPoint
        public let maximum: Map3DPoint
        /// Decision 2365: the colour of its walls, 0–1, each as much as it
        /// is large: the mountains behind it stand off from it.
        public let colour: SIMD3<Float>

        /// The same with its mesh let go.
        public var withoutMesh: Placed {
            var one = self
            one.mesh = Map3DMesh()
            return one
        }

        public var middle: Map3DPoint { Map3DPoint((minimum.x + maximum.x) / 2, floor, (minimum.z + maximum.z) / 2) }

        init?(id: String, key: Map3DStreaming.Key, mesh: Map3DMesh, floor: Float) {
            guard let first = mesh.vertices.first else { return nil }
            var low = SIMD3(first.x, first.y, first.z), high = low
            for v in mesh.vertices {
                low = pointwiseMin(low, SIMD3(v.x, v.y, v.z))
                high = pointwiseMax(high, SIMD3(v.x, v.y, v.z))
            }
            self.id = id
            self.key = key
            self.mesh = mesh
            triangles = mesh.triangleCount
            self.floor = floor
            minimum = Map3DPoint(low.x, low.y, low.z)
            maximum = Map3DPoint(high.x, high.y, high.z)
            colour = Self.wallColour(of: mesh)
        }

        /// Seen from the side, a face counts as large as it is upright.
        static func wallColour(of mesh: Map3DMesh) -> SIMD3<Float> {
            var sum = SIMD3<Float>.zero, whole: Float = 0
            for first in stride(from: 0, to: mesh.indices.count - 2, by: 3) {
                let corners = (0..<3).map { mesh.vertices[Int(mesh.indices[first + $0])] }
                let a = SIMD3(corners[0].x, corners[0].y, corners[0].z)
                let u = SIMD3(corners[1].x, corners[1].y, corners[1].z) - a, v = SIMD3(corners[2].x, corners[2].y, corners[2].z) - a
                let east = u.y * v.z - u.z * v.y, south = u.x * v.y - u.y * v.x
                let size = (east * east + south * south).squareRoot()
                guard size.isFinite else { continue }
                let c = corners[0].color
                sum += SIMD3(Float(c & 0xFF), Float(c >> 8 & 0xFF), Float(c >> 16 & 0xFF)) * (size / 255)
                whole += size
            }
            return whole > 0 ? sum / whole : SIMD3(repeating: 0.5)
        }
    }

    /// The landmarks of ``catalog`` on `world`'s map, where `scene` would
    /// stand them; none for a map with none, or a made-up one.
    /// Decodes models: not on the main thread.
    public static func placed(in world: GameWorld, scene: Map3DScene) -> [Placed] {
        guard let frame = RealWorldFrame(world: world) else { return [] }
        let region = WorldRegion(bounds: world.bounds)
        let streaming = Map3DStreaming(scene: scene, map: region)
        let ground = scene.drawnGround
        return catalog.compactMap { beacon in
            let place = frame.worldPosition(latitude: beacon.latitude, longitude: beacon.longitude)
            guard region.minX <= place.x, place.x < region.maxX, region.minY <= place.y, place.y < region.maxY else { return nil }
            let middle = scene.point(worldX: place.x, worldY: place.y, height: 0)
            return stood(beacon, middle: middle, key: streaming.key(of: middle)) { ground.height(x: $0, z: $1, world: world) }
        }
    }

    /// The far model of the landmark called `id`, its middle on the origin and
    /// its floor at 0: Android's packs' (``AndroidScene3DRegionalPacks``).
    static func farMesh(_ id: String) -> Map3DMesh? {
        let origin = Map3DPoint(0, 0, 0)
        if let landmark = Map3DTaipeiLandmark.allCases.first(where: { "\($0)" == id }) {
            return landmark.model(full: false).placed(origin: origin, ground: 0, rotation: landmark.rotation)
        }
        if let registration = Map3DLandmarkRegistry.registration(id) {
            return registration.model(full: false).placed(origin: origin, ground: -registration.sink, rotation: 0)
        }
        return Map3DHongKongLandmark(rawValue: id)?.model(full: false).placed(origin: origin, ground: 0, rotation: 0)
    }

    /// `beacon` with its middle on `middle` over the ground `ground` gives.
    static func stood(_ beacon: Beacon, middle: Map3DPoint, key: Map3DStreaming.Key, ground: (Float, Float) -> Float) -> Placed? {
        var model: LandmarkMesh, floor: Float, rotation: Float = 0
        if let landmark = Map3DTaipeiLandmark.allCases.first(where: { "\($0)" == beacon.id }) {
            let footing = Map3DScene.Builder.taipeiFooting(landmark, centre: middle, ground: ground)
            model = landmark.model(full: false)
            for base in footing.bases { model.addPlinth(base.ring, top: base.top, bottom: base.bottom, colour: base.colour) }
            floor = footing.ground
            rotation = landmark.rotation
        } else {
            let registration = Map3DLandmarkRegistry.registration(beacon.id)
            let older = Map3DHongKongLandmark(rawValue: beacon.id)
            guard let near = registration?.model(full: true) ?? older?.model(full: true),
                  let far = registration?.model(full: false) ?? older?.model(full: false) else { return nil }
            let body = registration?.body.map { $0.map { Map3DPoint(middle.x + $0.x, 0, middle.z - $0.y) } }
                ?? LandmarkMesh.corners(Map3DHongKongLandmark.body(of: near), origin: middle, rotation: 0)
            let footing = Map3DScene.Builder.standing(of: near, body: body, centre: middle,
                                                      baseHeight: registration?.baseHeight ?? older?.baseHeight ?? 0,
                                                      sink: registration?.sink ?? 0, registration: registration, ground: ground)
            model = far
            if let plinth = footing.plinth { model.addPlinth(plinth.ring, top: plinth.top, bottom: plinth.bottom, colour: plinth.colour) }
            floor = footing.ground
        }
        var mesh = model.placed(origin: middle, ground: floor, rotation: rotation)
        // Its colours are kept out of the look, as in its chunk
        // (``Map3DScene/Builder/keepLandmarkColours(_:at:)``).
        Map3DLook.restyle(&mesh, keeping: Set(mesh.vertices.map(\.color)))
        return Placed(id: beacon.id, key: key, mesh: marked(mesh), floor: floor)
    }

    /// Which of `placed` this layer draws, as places in it, the nearest
    /// first: those `matrix` may see and the weather lets show from `eye`,
    /// that their chunk does not draw (`isDrawn`), within ``mostOnAMap`` and
    /// ``mostTriangles``.
    public static func drawn(of placed: [Placed], eye: Map3DPoint, visibility: Float, through matrix: Map3DMatrix,
                             isDrawn: (Placed) -> Bool) -> [Int] {
        guard !placed.isEmpty, visibility > 0 else { return [] }
        var near: [(index: Int, away: Float)] = []
        for (index, one) in placed.enumerated() {
            let middle = one.middle
            let x = middle.x - eye.x, z = middle.z - eye.z, away = (x * x + z * z).squareRoot()
            guard shows(away: away, eyeHeight: eye.y, floor: one.floor, height: one.maximum.y - one.floor, visibility: visibility),
                  Map3DCamera.sees(minimum: one.minimum, maximum: one.maximum, through: matrix), !isDrawn(one) else { continue }
            near.append((index, away))
        }
        near.sort { ($0.away, $0.index) < ($1.away, $1.index) }
        var left = mostTriangles
        return near.prefix(mostOnAMap).compactMap { entry in
            let triangles = placed[entry.index].triangles
            guard triangles <= left else { return nil }
            left -= triangles
            return entry.index
        }
    }

    // MARK: - The mark on their vertices

    /// The alpha of a vertex of a landmark of the layer, in its chunk's
    /// mesh and in its own: `map3dCompactVertex` reads by it whose fog
    /// ``fog(land:distance:rayY:visibility:)`` is. Every other vertex of a
    /// chunk is opaque (255), and none is drawn see-through for it.
    static let mark: UInt32 = 254

    static func marked(_ mesh: Map3DMesh) -> Map3DMesh {
        Map3DMesh(vertices: mesh.vertices.map { vertex in
            var vertex = vertex
            vertex.color = vertex.color & 0x00FF_FFFF | mark << 24
            return vertex
        }, indices: mesh.indices)
    }

    /// Whether `mesh` holds a landmark of the layer.
    public static func isMarked(_ mesh: Map3DMesh) -> Bool { mesh.vertices.contains { $0.color >> 24 == mark } }
}
