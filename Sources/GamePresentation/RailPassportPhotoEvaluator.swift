import Foundation
import GameCore

/// Decision 2322: what the photo mode's camera shows of the postcards'
/// landmarks (``PostcardCatalogue``): where each stands on the map, what to
/// do for a picture of it that counts, and which postcards a picture just
/// taken is. The rules are ``RailPassportEngine/verdict(on:)``'s; this
/// measures the camera's own picture for them, and brings them the
/// buildings and the ground in the way.
public enum RailPassportPhotoEvaluator {
    typealias Sight = PhotoPostcardSightline

    // MARK: - Where the landmarks stand

    /// A postcard's landmark on the globe, as the 3D map draws it, metres.
    struct Place: Sendable {
        let id: String
        let latitude: Double
        let longitude: Double
        /// The middle of what is drawn, east and north of that.
        let middle: (x: Float, y: Float)
        let baseHeight: Float
        let sink: Float
        /// Over the ground it is set on, and the longer of its two sides.
        let height: Float
        let width: Float
    }

    /// Every postcard's, in the catalogue's order.
    static let places: [Place] = PostcardCatalogue.spots.compactMap { place(landmarkID: $0.id) }

    /// `nil` for a landmark the 3D map does not have.
    static func place(landmarkID id: String) -> Place? {
        if let landmark = Map3DLandmarkRegistry.registration(id) {
            return Place(id: id, latitude: landmark.latitude, longitude: landmark.longitude, middle: landmark.station?.middle ?? (0, 0),
                         baseHeight: landmark.baseHeight, sink: landmark.sink, height: landmark.size.z - landmark.sink,
                         width: max(landmark.size.x, landmark.size.y))
        }
        // From before the registry (decision 2318 §1).
        let old: [String: Map3DTaipeiLandmark] = ["taipei-101": .taipei101, "kaohsiung-85-sky-tower": .kaohsiung85SkyTower]
        guard let landmark = old[id], let height = landmark.model(full: false).vertices.map(\.z).max() else { return nil }
        return Place(id: id, latitude: landmark.latitude, longitude: landmark.longitude, middle: (0, 0), baseHeight: 0, sink: 0,
                     height: height, width: max(landmark.body.x, landmark.body.y) * 2)
    }

    /// The postcards' landmarks on `world`'s map, in the scene whose origin
    /// is `origin` (``Map3DScene/originX``), on its `ground`.
    static func landmarks(in world: GameWorld, origin: (x: Double, y: Double), ground: Map3DPick.Ground) -> [Sight.Landmark] {
        guard let frame = RealWorldFrame(world: world) else { return [] }
        let region = WorldRegion(bounds: world.bounds), metre = Double(WorldCoordinate.unitsPerMetre)
        return places.compactMap { place in
            let at = frame.worldPosition(latitude: place.latitude, longitude: place.longitude)
            guard (region.minX...region.maxX).contains(at.x), (region.minY...region.maxY).contains(at.y) else { return nil }
            let x = Float((at.x - origin.x) / metre) + place.middle.x, z = Float((at.y - origin.y) / metre) - place.middle.y
            return Sight.Landmark(id: place.id, foot: Map3DPoint(x, max(ground(x, z), place.baseHeight), z), height: place.height, width: place.width)
        }
    }

    // MARK: - What the camera looks at

    /// The landmarks and what stands between them and the camera.
    public struct Surroundings: Sendable {
        /// The boxes that may hide a landmark from an eye.
        typealias Occluders = @Sendable (_ eye: Map3DPoint, _ landmark: Sight.Landmark) -> [Sight.Occluder]

        let landmarks: [Sight.Landmark]
        let occluders: Occluders

        init(landmarks: [Sight.Landmark], occluders: @escaping Occluders = { _, _ in [] }) {
            self.landmarks = landmarks
            self.occluders = occluders
        }

        public init(world: GameWorld, scene: Map3DScene) {
            let ground = Map3DPick.ground(of: scene, world: world)
            self.init(landmarks: RailPassportPhotoEvaluator.landmarks(in: world, origin: (scene.originX, scene.originY), ground: ground)) { eye, landmark in
                RailPassportPhotoEvaluator.occluders(between: eye, and: landmark, in: world, scene: scene, ground: ground)
            }
        }
    }

    /// Where the camera is: with `train` when it follows one, in a tunnel
    /// or in the open, or else free.
    public static func place(following train: TrainID?, in world: GameWorld, scene: Map3DScene) -> PhotoPostcardSightline.Viewpoint.Place {
        guard let train = train.flatMap(world.train(id:)), let head = TrainTrackReach.front(of: train, in: world, ahead: 0).first else { return .free }
        let point = TrainMotion.Point(head)
        let rail = scene.point(worldX: point.x, worldY: point.y, height: point.z ?? 0)
        return scene.trackCover.isInTunnel(rail) ? .undergroundTrack : .track
    }

    // MARK: - What the picture shows

    /// The steepest a postcard looks down, degrees below level: from
    /// farther over a landmark the picture is a map of its roof.
    static let steepest: Float = 60

    /// `landmark` in `camera`'s picture.
    static func framing(of landmark: Sight.Landmark, by camera: Map3DCamera) -> PostcardShot.Framing {
        let eye = camera.eye, matrix = camera.viewProjection, tall = tanf(camera.fieldOfViewTall / 2)
        let aspect = aspect(of: camera), away = Sight.distance(from: eye, to: landmark)
        let middle = matrix.project(landmark.middle)
        let isDrawn = middle.map { abs($0.x) <= 1 && abs($0.y) <= 1 } ?? false
        let isInPicture = -elevation(from: eye, of: landmark.middle, away: away) <= steepest && (isDrawn || isFacing(landmark, camera))
        // Its foot and its top where the picture has them; from so near
        // that they are behind the camera, as from in front of it.
        let sight = (camera.target - eye).normalized ?? Map3DPoint(0, -1, 0)
        let depth = max((landmark.middle - eye).dot(sight), 1)
        let top = matrix.project(landmark.foot + Map3DPoint(0, landmark.height, 0)), foot = matrix.project(landmark.foot)
        let height = if let top, let foot { hypotf((top.x - foot.x) * aspect, top.y - foot.y) / 2 } else { landmark.height / (2 * tall * max(away, 1)) }
        return PostcardShot.Framing(isInPicture: isInPicture, share: max(height, landmark.width / (2 * tall * aspect * depth)))
    }

    /// From right beside a landmark, whose middle is over the picture:
    /// whether the camera looks at some part of it.
    private static func isFacing(_ landmark: Sight.Landmark, _ camera: Map3DCamera) -> Bool {
        let eye = camera.eye, away = Sight.distance(from: eye, to: landmark), look = elevation(of: camera)
        let halfWidth = landmark.width / 2, beside: Float = away > halfWidth ? asinf(halfWidth / away) * 180 / .pi : 180
        guard abs(turn(from: camera, to: landmark)) <= beside else { return false }
        return look >= elevation(from: eye, of: landmark.foot, away: away)
            && look <= elevation(from: eye, of: landmark.foot + Map3DPoint(0, landmark.height, 0), away: away)
    }

    private static func aspect(of camera: Map3DCamera) -> Float { max(camera.viewport.width, 1) / max(camera.viewport.height, 1) }

    /// How far up `point` is seen from `eye`, `away` metres off on the
    /// ground, degrees.
    private static func elevation(from eye: Map3DPoint, of point: Map3DPoint, away: Float) -> Float {
        atan2f(point.y - eye.y, max(away, 0.01)) * 180 / .pi
    }

    /// How far up `camera` looks, degrees.
    private static func elevation(of camera: Map3DCamera) -> Float { camera.tilt * 180 / .pi - 90 }

    /// How far to turn `camera` to the right to face `landmark`, degrees,
    /// −180 to 180.
    private static func turn(from camera: Map3DCamera, to landmark: Sight.Landmark) -> Float {
        (Sight.bearing(from: camera.eye, to: landmark) - camera.heading * 180 / .pi).remainder(dividingBy: 360)
    }

    static func shot(of landmark: Sight.Landmark, by camera: Map3DCamera, place: Sight.Viewpoint.Place, occluders: [Sight.Occluder] = []) -> PostcardShot {
        PostcardShot(of: landmark, from: .init(eye: camera.eye, place: place), heading: camera.heading * 180 / .pi,
                     lens: Sight.nearestLens(to: 12 / tanf(camera.fieldOfViewTall / 2)), aspect: aspect(of: camera), occluders: occluders,
                     framing: framing(of: landmark, by: camera))
    }

    /// The engine's verdict, asking what stands in the way only of a
    /// picture that is a postcard but for that.
    static func verdict(on landmark: Sight.Landmark, by camera: Map3DCamera, place: Sight.Viewpoint.Place, in surroundings: Surroundings) -> PostcardVerdict {
        let clear = RailPassportEngine.verdict(on: shot(of: landmark, by: camera, place: place))
        guard clear == .accepted else { return clear }
        var boxes = surroundings.occluders(camera.eye, landmark)
        var verdict = RailPassportEngine.verdict(on: shot(of: landmark, by: camera, place: place, occluders: boxes))
        // The way round is reckoned from the buildings on this line alone:
        // look along the new one too, until nothing new is in its way.
        for _ in 0..<sidestepLooks {
            guard case .hidden(let obstruction) = verdict, let way = obstruction.sidestep else { return verdict }
            boxes += surroundings.occluders(way.eye, landmark)
            let again = RailPassportEngine.verdict(on: shot(of: landmark, by: camera, place: place, occluders: boxes))
            if again == verdict { return verdict }
            verdict = again
        }
        guard case .hidden(let obstruction) = verdict else { return verdict }
        return .hidden(.init(occluder: obstruction.occluder, sidestep: nil))
    }

    private static let sidestepLooks = 5

    // MARK: - While framing

    /// What to do next for a postcard.
    public enum Step: Hashable, Sendable {
        /// Press the shutter.
        case ready
        case underground
        /// Metres to go nearer, at least.
        case tooFar(Float)
        case tooSmall
        case cutOff
        /// The landmark is to a side.
        case turn(Side, degrees: Int)
        case tiltUp
        case tiltDown
        /// The camera is all but over it.
        case lookFromLower
        /// Go round the landmark to `side`; from a train there is no
        /// going round, nor where all is built up.
        case blocked(Side?, degrees: Int)

        public typealias Side = PhotoPostcardSightline.Sidestep.Side
    }

    public struct Guidance: Hashable, Sendable {
        public let spot: PostcardSpot
        public let isCollected: Bool
        public let step: Step
        /// Whether the camera rides with a train.
        public let isOnTrain: Bool
    }

    /// How far off a landmark is still said to be near, metres: past
    /// ``RailPassportEngine/farthest``, where it is too far for a picture.
    static let guidanceReach: Float = 6_000

    /// The postcard the camera is nearest to taking, and the next step to
    /// it: one in the picture first, then one not collected, then the
    /// nearest. `nil` with none about.
    public static func nearestGuidance(camera: Map3DCamera, place: PhotoPostcardSightline.Viewpoint.Place, in surroundings: Surroundings,
                                       progress: RailPassportProgress) -> Guidance? {
        let eye = camera.eye
        var best: (landmark: Sight.Landmark, spot: PostcardSpot, rank: (Int, Int, Float))?
        for landmark in surroundings.landmarks {
            let away = Sight.distance(from: eye, to: landmark)
            guard away <= guidanceReach, let spot = PostcardCatalogue.spot(landmarkID: landmark.id) else { continue }
            let isNear = away <= RailPassportEngine.farthest
            let isShown = isNear && framing(of: landmark, by: camera).isInPicture
            let rank = (isShown ? 0 : isNear ? 1 : 2, progress.postcards.contains(spot.id) ? 1 : 0, away)
            if let best, best.rank <= rank { continue }
            best = (landmark, spot, rank)
        }
        guard let best else { return nil }
        let verdict = verdict(on: best.landmark, by: camera, place: place, in: surroundings)
        return Guidance(spot: best.spot, isCollected: progress.postcards.contains(best.spot.id),
                        step: step(after: verdict, to: best.landmark, by: camera, place: place), isOnTrain: place != .free)
    }

    private static func step(after verdict: PostcardVerdict, to landmark: Sight.Landmark, by camera: Map3DCamera,
                             place: Sight.Viewpoint.Place) -> Step {
        switch verdict {
        case .accepted, .noPostcard: return .ready
        case .underground: return .underground
        case .tooFar:
            let over = Sight.distance(from: camera.eye, to: landmark) - RailPassportEngine.farthest
            return .tooFar(max(100, (over / 100).rounded(.up) * 100))
        case .tooSmall: return .tooSmall
        case .cutOff: return .cutOff
        case .hidden(let obstruction):
            guard place == .free, let way = obstruction.sidestep else { return .blocked(nil, degrees: 0) }
            return .blocked(way.side, degrees: rounded(way.degrees, .up))
        case .notInPicture:
            let away = Sight.distance(from: camera.eye, to: landmark)
            let up = elevation(from: camera.eye, of: landmark.middle, away: away)
            if -up > steepest { return .lookFromLower }
            let turn = turn(from: camera, to: landmark)
            let halfPicture = atanf(tanf(camera.fieldOfViewTall / 2) * aspect(of: camera)) * 180 / .pi
            if abs(turn) > halfPicture * 0.9 { return .turn(turn > 0 ? .right : .left, degrees: rounded(abs(turn))) }
            return up > elevation(of: camera) ? .tiltUp : .tiltDown
        }
    }

    /// To 5°, as a hand turns a map; never none.
    private static func rounded(_ degrees: Float, _ rule: FloatingPointRoundingRule = .toNearestOrAwayFromZero) -> Int {
        max(5, Int((degrees / 5).rounded(rule)) * 5)
    }

    // MARK: - The shutter

    public struct Capture: Hashable, Sendable {
        /// The postcards the picture is, collected before or not, in the
        /// catalogue's order.
        public let postcards: [PostcardSpot]
        public let progress: RailPassportProgress
        /// What is new, in the order to celebrate it; empty for none.
        public let events: [RailPassportEvent]
    }

    /// Every postcard a picture taken by `camera` is, and the passport with
    /// them in it.
    public static func evaluateCapture(camera: Map3DCamera, place: PhotoPostcardSightline.Viewpoint.Place, in surroundings: Surroundings,
                                       progress: RailPassportProgress) -> Capture {
        let taken = Set(surroundings.landmarks.filter { verdict(on: $0, by: camera, place: place, in: surroundings) == .accepted }.map(\.id))
        let postcards = PostcardCatalogue.spots.filter { taken.contains($0.id) }
        var after = progress
        for spot in postcards { after.record(postcard: spot.id) }
        return Capture(postcards: postcards, progress: after, events: RailPassportEngine.events(from: progress, to: after))
    }

    // MARK: - For the screen

    /// ``nearestGuidance(camera:place:in:progress:)`` of a drawn scene, away
    /// from the main thread.
    @concurrent public static func guidance(camera: Map3DCamera, following train: TrainID?, in world: GameWorld, scene: Map3DScene,
                                            progress: RailPassportProgress) async -> Guidance? {
        nearestGuidance(camera: camera, place: place(following: train, in: world, scene: scene), in: Surroundings(world: world, scene: scene),
                        progress: progress)
    }

    /// ``evaluateCapture(camera:place:in:progress:)`` the same way.
    @concurrent public static func capture(camera: Map3DCamera, following train: TrainID?, in world: GameWorld, scene: Map3DScene,
                                           progress: RailPassportProgress) async -> Capture {
        evaluateCapture(camera: camera, place: place(following: train, in: world, scene: scene), in: Surroundings(world: world, scene: scene),
                        progress: progress)
    }
}
