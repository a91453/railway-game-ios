import Foundation
import GameCore

// Decision 2365: the mountains of ``Map3DHorizonRings`` on the native 3D
// map: whose heights they are, when they are worked out again, and what
// the map's light and landmarks say of their colour. The Metal view asks
// once a frame (``Map3DHorizonKeeper/job(for:at:look:)``), does the work it
// is handed off the main thread and gives back what came out; nothing here
// runs while the eye, the light and the weather stand still.

// MARK: - Whose mountains

/// Decision 2365: the heights file of the map shown and how the scene lies
/// on it.
public struct Map3DHorizonLand: Sendable {
    public let grid: HeightGrid
    public let projection: Map3DHorizonProjection
    public let region: Map3DHorizonRings.Region

    public init(grid: HeightGrid, projection: Map3DHorizonProjection) {
        self.grid = grid
        self.projection = projection
        region = Map3DHorizonRings.Region(latitude: projection.anchorLatitude, longitude: projection.anchorLongitude)
    }

    /// `nil` for a made-up map and for one without its heights file.
    /// `originX` and `originY` are the scene's (``Map3DScene/originX``).
    public init?(world: GameWorld, heights: HeightGrid?, originX: Double, originY: Double) {
        guard let heights, let frame = RealWorldFrame(world: world) else { return nil }
        self.init(grid: heights, projection: Map3DHorizonProjection(frame: frame, originX: originX, originY: originY))
    }

    /// The same file laid the same way, so what was read of it holds. Told
    /// by its corner, its size and its length, not by its bytes.
    func isSame(as other: Map3DHorizonLand) -> Bool {
        projection == other.projection && grid.north == other.grid.north && grid.west == other.grid.west
            && grid.cellDegrees == other.grid.cellDegrees && grid.rows == other.grid.rows && grid.columns == other.grid.columns
            && grid.version == other.grid.version && grid.storage.count == other.grid.storage.count
    }
}

// MARK: - From where

/// Decision 2365: what of a frame's camera the mountains depend on.
public struct Map3DHorizonView: Equatable, Sendable {
    public var eyeX: Double
    public var eyeY: Double
    public var eyeZ: Double
    /// The nearest a curtain may stand (``Map3DHorizonRings/placeMinimum(eyeToTarget:edgeReach:)``).
    public var placeMinimum: Double
    /// The land built ahead of what is followed.
    public var strip: Map3DHorizonRings.BuiltStrip?
    /// ``Map3DCamera/topRayElevation``.
    public var topRayElevation: Double

    /// `forward`: the way what the camera follows runs, east and south;
    /// `nil` following nothing.
    public init(camera: Map3DCamera, forward: SIMD2<Float>? = nil) {
        let eye = camera.eye
        eyeX = Double(eye.x)
        eyeY = Double(eye.y)
        eyeZ = Double(eye.z)
        let east = Double(camera.target.x) - eyeX, south = Double(camera.target.z) - eyeZ
        let toTarget = (east * east + south * south).squareRoot()
        placeMinimum = Map3DHorizonRings.placeMinimum(eyeToTarget: toTarget, edgeReach: Double(Map3DGrade.edgeReach(of: camera)))
        topRayElevation = camera.topRayElevation
        if let forward, forward.x.isFinite, forward.y.isFinite, forward != .zero {
            // The strip starts at the target; as wide again as the eye may
            // stand aside of it.
            strip = Map3DHorizonRings.BuiltStrip(azimuth: atan2(Double(forward.x), -Double(forward.y)),
                                                 reach: toTarget + Double(Map3DStreaming.ahead),
                                                 halfWidth: Double(Map3DStreaming.aheadWidth) + toTarget)
        }
    }

    /// ``Map3DHorizonRings/shouldDraw(topRayElevation:)``.
    public var showsMountains: Bool {
        eyeX.isFinite && eyeY.isFinite && eyeZ.isFinite && placeMinimum.isFinite && Map3DHorizonRings.shouldDraw(topRayElevation: topRayElevation)
    }
}

// MARK: - In what light

/// Decision 2365: what the mountains' colours are worked out from.
public struct Map3DHorizonLook: Equatable, Sendable {
    public var air: Map3DHorizonAir
    public var beacons: [Map3DHorizonBeacon]

    public init(air: Map3DHorizonAir, beacons: [Map3DHorizonBeacon] = []) {
        self.air = air
        self.beacons = beacons
    }

    /// `lighting` as the map is drawn in it, over `region`, with the tall
    /// landmarks of the skyline (decision 2357) as `camera` sees them.
    public init(lighting: Map3DLighting, region: Map3DHorizonRings.Region, landmarks: [Map3DSkylineBeacons.Placed] = [], camera: Map3DCamera) {
        func double(_ v: SIMD3<Float>) -> SIMD3<Double> { SIMD3(Double(v.x), Double(v.y), Double(v.z)) }
        let fog = double(lighting.fogColour), sky = Map3DSky(lighting)
        // Under cloud the sun's colour goes into the fog's as its disc goes.
        let sun = sky.sunShown > 0 ? Map3DHorizonAir.Sun(
            direction: double(SIMD3(sky.sun.x, sky.sun.y, sky.sun.z)),
            colour: Map3DHorizonRings.mix(fog, double(Map3DLighting.rgb(lighting.sun)), Double(min(sky.sunShown, 1)))) : nil
        air = Map3DHorizonAir(fogColour: fog, fogFar: Double(lighting.fogScale.far),
                              ridgeColour: Map3DHorizonRings.ridgeColour(region, night: Double(lighting.night)), sun: sun)
        beacons = landmarks.compactMap { Self.beacon($0, lighting: lighting, camera: camera) }
    }

    /// `landmark` as the mountains behind it must stand off from it, `nil`
    /// where it does not show. Its brightness is that of its walls toward
    /// the eye half way up, lit and in the air as `map3dLit` has them, before
    /// the picture's finish, as the mountains' is; its lit windows are left
    /// out.
    static func beacon(_ landmark: Map3DSkylineBeacons.Placed, lighting: Map3DLighting, camera: Map3DCamera) -> Map3DHorizonBeacon? {
        let eye = camera.eye, middle = landmark.middle, fog = lighting.fogScale
        let visibility = Map3DSkylineBeacons.visibility(fogFar: fog.far)
        let east = middle.x - eye.x, south = middle.z - eye.z, away = (east * east + south * south).squareRoot()
        guard away > 1, Map3DSkylineBeacons.shows(away: away, eyeHeight: eye.y, floor: landmark.floor,
                                                  height: landmark.maximum.y - landmark.floor, visibility: visibility) else { return nil }
        let up = (landmark.floor + landmark.maximum.y) / 2 - eye.y, distance = (away * away + up * up).squareRoot()
        let way = Map3DPoint(east / distance, up / distance, south / distance)
        let land = Map3DGrade.combinedFog(distance: distance, fogNear: camera.distance * 1.6 * fog.near,
                                          fogFar: camera.depthRange.far * 0.9 * fog.far, eyeHeight: eye.y, way: way)
        let fogged = Map3DSkylineBeacons.fog(land: land, distance: distance, rayY: way.y, visibility: visibility)
        let sun = max(-(east * lighting.sunDirection.x + south * lighting.sunDirection.z) / away, 0)
        var light = Map3DLighting.mix(SIMD3<Float>(0.94, 0.96, 1), SIMD3<Float>(1, 0.99, 0.97), sun) * (0.85 - 0.05 * lighting.lights + 0.15 * sun)
        light *= (lighting.skyLight + lighting.sunLight * 0.5) / SIMD3<Float>(0.925, 0.871, 0.806)
        light *= Map3DLighting.mix(1, Map3DNight.dim, Map3DSeeThrough.smoothstep(Map3DNight.fall.from, Map3DNight.fall.to, lighting.lights))
        light *= Map3DNightGlow.grade(for: lighting).rgb
        let seen = Map3DLighting.mix(landmark.colour * light, lighting.fogColour, min(max(fogged, 0), 1))
        return Map3DHorizonBeacon(azimuth: atan2(Double(east), -Double(south)), distance: Double(distance), luma: Double(Map3DGrade.luminance(seen)))
    }

    /// One step of a colour's eight bits: less is not worth a new coat.
    static let colourStep = 1.0 / 255

    /// Whether the mountains painted in this look would show another in
    /// `next`.
    func differs(from next: Map3DHorizonLook) -> Bool {
        func apart(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Bool {
            !(max(abs(a.x - b.x), abs(a.y - b.y), abs(a.z - b.z)) < Self.colourStep)
        }
        if apart(air.fogColour, next.air.fogColour) || apart(air.ridgeColour, next.air.ridgeColour) || !(abs(air.fogFar - next.air.fogFar) < 0.005) {
            return true
        }
        switch (air.sun, next.air.sun) {
        case (nil, nil): break
        case let (was?, now?):
            // Within a degree.
            let dot = was.direction.x * now.direction.x + was.direction.y * now.direction.y + was.direction.z * now.direction.z
            if apart(was.colour, now.colour) || !(dot > 0.99985) { return true }
        default: return true
        }
        guard beacons.count == next.beacons.count else { return true }
        // Half a segment aside, or far enough on for another ring's.
        let aside = Double.pi / Double(Map3DHorizonRings.segments)
        return zip(beacons, next.beacons).contains { was, now in
            !(abs((was.azimuth - now.azimuth).remainder(dividingBy: 2 * .pi)) < aside)
                || !(abs(was.distance - now.distance) < was.distance * 0.1) || !(abs(was.luma - now.luma) < 2 * Self.colourStep)
        }
    }
}

// MARK: - When

/// Decision 2365: what is held of the mountains between frames, and what
/// of it is out of date.
public struct Map3DHorizonKeeper: Sendable {
    /// Goes up with every map shown and every time what was held is let
    /// go: work begun before then is not taken (``finished(_:)``).
    public private(set) var generation = 0
    public private(set) var land: Map3DHorizonLand?
    private var isWorking = false
    private var window: Map3DHorizonWindow?
    /// Where the window was read round, though there was none there.
    private var windowRead: SIMD2<Double>?
    private var rings: Map3DHorizonRings?
    private var placed: (minimum: Double, strip: Map3DHorizonRings.BuiltStrip?) = (0, nil)
    private var look: Map3DHorizonLook?
    private var lookedAt = -Double.infinity

    /// How often the light is looked at, in seconds: as the days race by it
    /// is another every frame.
    static let looksEvery = 0.1
    /// How far what is followed turns before the strip ahead of it is
    /// another, in radians (10°).
    static let stripTurn = Double.pi / 18

    public init() {}

    /// Whether anything read or worked out is held.
    public var holdsAny: Bool { window != nil || rings != nil }

    /// `land`'s mountains from now on; `nil` for none. True where that is
    /// another map: what is drawn of the last must go.
    public mutating func show(_ next: Map3DHorizonLand?) -> Bool {
        if let land, let next, land.isSame(as: next) { return false }
        if land == nil, next == nil { return false }
        land = next
        letGo()
        return true
    }

    /// Lets go of all but which map it is: read and worked out again the
    /// next time the mountains are looked for.
    public mutating func letGo() {
        generation += 1
        isWorking = false
        window = nil
        windowRead = nil
        rings = nil
        look = nil
        lookedAt = -.infinity
    }

    /// What `view` finds out of date at `seconds`, to be done off the main
    /// thread (``Job/run()``) and handed to ``finished(_:)``; `nil` when all
    /// is well or something is being done already. `look` is only asked when
    /// it may matter.
    public mutating func job(for view: Map3DHorizonView, at seconds: Double, look now: () -> Map3DHorizonLook) -> Job? {
        guard let land, !isWorking, view.showsMountains else { return nil }
        let reads = windowRead.map {
            Map3DHorizonRings.shouldRebuildWindow(distanceFromWindowCentre: hypot(view.eyeX - $0.x, view.eyeZ - $0.y))
        } ?? true
        // Off the file: nothing until the eye has gone on.
        guard reads || window != nil else { return nil }
        let places = reads || !stands(for: view)
        if !places {
            guard rings?.hasLand == true, !(abs(seconds - lookedAt) < Self.looksEvery) else { return nil }
        }
        lookedAt = seconds
        let next = now()
        guard places || look?.differs(from: next) ?? true else { return nil }
        isWorking = true
        return Job(generation: generation, land: land, view: view, look: next, window: reads ? nil : window, rings: places ? nil : rings)
    }

    /// Whether the rings held do for `view`: the eye near where they were
    /// worked out, and nothing built since reaching past them.
    private func stands(for view: Map3DHorizonView) -> Bool {
        guard let rings else { return false }
        let move = hypot(view.eyeX - rings.eyeX, view.eyeZ - rings.eyeZ)
        guard !Map3DHorizonRings.shouldRebuildRing(eyeMove: move, eyeYDelta: view.eyeY - rings.eyeY),
              view.placeMinimum + move <= placed.minimum else { return false }
        guard let strip = view.strip else { return true }
        guard let was = placed.strip else { return false }
        return abs((strip.azimuth - was.azimuth).remainder(dividingBy: 2 * .pi)) <= Self.stripTurn
            && strip.reach <= was.reach + Map3DHorizonRings.ringSlack
    }

    /// Takes in what a job made. Its vertices to draw from now on, none for
    /// no mountains; `nil` for work of another map or from before
    /// ``letGo()``, which changes nothing.
    public mutating func finished(_ made: Made) -> [Map3DCompactVertex]? {
        guard made.generation == generation else { return nil }
        isWorking = false
        if made.readsWindow { windowRead = SIMD2(made.view.eyeX, made.view.eyeZ) }
        window = made.window
        rings = made.rings
        if made.placesRings { placed = (Self.placeMinimum(for: made.view), made.view.strip) }
        look = made.look
        return made.vertices
    }

    /// The rings stand this much further out than `view` needs, so that they
    /// still clear the built land once the eye has gone the whole way it may
    /// before they are worked out again.
    static func placeMinimum(for view: Map3DHorizonView) -> Double { view.placeMinimum + Map3DHorizonRings.ringSlack }

    /// Work for another thread: everything it reads is its own.
    public struct Job: Sendable {
        let generation: Int
        let land: Map3DHorizonLand
        let view: Map3DHorizonView
        let look: Map3DHorizonLook
        /// `nil`: to be read, and to be worked out.
        let window: Map3DHorizonWindow?
        let rings: Map3DHorizonRings?

        /// Whether only the colours are made again.
        public var onlyPaints: Bool { rings != nil }

        public func run() -> Made {
            let window = window ?? Map3DHorizonWindow(grid: land.grid, projection: land.projection, centreX: view.eyeX, centreZ: view.eyeZ)
            let rings = rings ?? window.flatMap {
                Map3DHorizonRings(window: $0, eyeX: view.eyeX, eyeY: view.eyeY, eyeZ: view.eyeZ,
                                  placeMinimum: Map3DHorizonKeeper.placeMinimum(for: view), strip: view.strip)
            }
            let vertices = rings.flatMap { $0.hasLand ? $0.sceneVertices(look: look) : nil } ?? []
            return Made(generation: generation, view: view, look: look, readsWindow: self.window == nil, placesRings: self.rings == nil,
                        window: window, rings: rings, vertices: vertices)
        }
    }

    /// What a job made.
    public struct Made: Sendable {
        let generation: Int
        let view: Map3DHorizonView
        let look: Map3DHorizonLook
        let readsWindow: Bool
        let placesRings: Bool
        let window: Map3DHorizonWindow?
        let rings: Map3DHorizonRings?
        let vertices: [Map3DCompactVertex]
    }
}

extension Map3DHorizonRings {
    /// ``vertices(air:beacons:)`` where the scene has them, for a buffer
    /// that is drawn as a chunk's: a float is 3 cm out 300 km from the
    /// origin, a hundredth of a pixel on a curtain 3 km off.
    ///
    /// A curtain's foot melts into the fog as far as it is seen under the
    /// horizon, by the same slope as a skyline landmark's
    /// (``Map3DSkylineBeacons/overMist(rayY:)``): seen from high up there is
    /// nothing before it, and it ended in a line; and a tower's foot, gone
    /// into the fog, stood pale before a dark one.
    func sceneVertices(look: Map3DHorizonLook) -> [Map3DCompactVertex] {
        var out = vertices(air: look.air, beacons: look.beacons)
        for index in out.indices {
            out[index].x = Float(Double(out[index].x) + eyeX)
            out[index].z = Float(Double(out[index].z) + eyeZ)
        }
        for ring in Self.bands.indices {
            for segment in 0...Self.segments {
                let column = columns[ring * Self.segments + segment % Self.segments]
                let mist = 1 - Map3DSkylineBeacons.overMist(rayY: Float((column.foot - eyeY) / column.place))
                guard mist > 0 else { continue }
                let index = (ring * (Self.segments + 1) + segment) * Self.rowsPerColumn + 2
                let colour = Self.mix(Self.unpacked(out[index].color), look.air.fogColour, Double(mist))
                out[index].color = Self.packed(colour, push: [])
            }
        }
        return out
    }

    /// The colour ``packed(_:push:)`` holds, 0–1.
    static func unpacked(_ colour: UInt32) -> SIMD3<Double> {
        SIMD3(Double(colour & 0xFF), Double(colour >> 8 & 0xFF), Double(colour >> 16 & 0xFF)) / 255
    }
}
