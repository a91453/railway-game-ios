import Foundation
import GameCore

/// Decision 2315: how to frame a landmark as a postcard does: how far and
/// which way it stands, the lens that fills a comfortable share of the
/// picture with it, whether a train's window can see it, and what stands
/// in the way. Mathematics on values alone: no scene, renderer or network.
///
/// Everything is in the 3D scene's metres and directions
/// (``Map3DPoint``): x east, y up, z south.
public enum PhotoPostcardSightline {
    /// What the picture is of.
    public struct Landmark: Hashable, Sendable {
        public let id: String
        /// The middle of its foot.
        public let foot: Map3DPoint
        public let height: Float
        /// How wide it looks, from the side it is seen from.
        public let width: Float

        /// A size that is no size (0, negative, not a number) is a metre.
        public init(id: String, foot: Map3DPoint, height: Float, width: Float) {
            self.id = id
            self.foot = foot
            self.height = height.isFinite ? max(height, 1) : 1
            self.width = width.isFinite ? max(width, 1) : 1
        }

        /// What the picture is aimed at: halfway up.
        public var middle: Map3DPoint { foot + Map3DPoint(0, height / 2, 0) }
    }

    /// Where the picture is taken from.
    public struct Viewpoint: Hashable, Sendable {
        public enum Place: Hashable, Sendable {
            /// A stretch of railway in the open.
            case track
            /// A stretch of railway underground.
            case undergroundTrack
            /// The free camera, away from any train.
            case free
        }

        public let eye: Map3DPoint
        public let place: Place

        public init(eye: Map3DPoint, place: Place) {
            self.eye = eye
            self.place = place
        }
    }

    /// A box, its sides along the scene's axes, that may stand in the way:
    /// a building or another landmark.
    public struct Occluder: Hashable, Sendable {
        public let id: String
        public let minimum: Map3DPoint
        public let maximum: Map3DPoint

        /// The box between any two opposite corners.
        public init(id: String, _ a: Map3DPoint, _ b: Map3DPoint) {
            self.id = id
            minimum = Map3DPoint(min(a.x, b.x), min(a.y, b.y), min(a.z, b.z))
            maximum = Map3DPoint(max(a.x, b.x), max(a.y, b.y), max(a.z, b.z))
        }
    }

    /// How the picture can be taken.
    public enum Mode: Hashable, Sendable {
        /// From a train's window as it passes.
        case trainWindow
        /// Better with the free camera: too far, underground or off the railway.
        case freeCamera
    }

    /// A step aside that clears the view.
    public struct Sidestep: Hashable, Sendable {
        /// Seen by someone facing the landmark.
        public enum Side: Hashable, Sendable { case left, right }

        public let side: Side
        /// How far round the landmark to go, degrees, as far from it as before.
        public let degrees: Float
        /// Where that is.
        public let eye: Map3DPoint
    }

    public struct Obstruction: Hashable, Sendable {
        /// The nearest box in the way.
        public let occluder: String
        /// The shorter way round everything in the way; `nil` when none is
        /// within ``widestSidestep``.
        public let sidestep: Sidestep?
    }

    public struct Plan: Hashable, Sendable {
        /// Metres on the ground to the landmark's middle.
        public let distance: Float
        /// Which way it stands, degrees from north through east, 0 up to 360.
        public let bearing: Float
        /// The focal length that fills ``comfortableShare`` of the picture,
        /// millimetres, whether or not there is such a lens.
        public let idealFocalLength: Float
        /// The lens nearest it.
        public let lens: PhotoLensPreset
        /// How much of the picture the landmark fills with ``lens``, the
        /// fuller of its height and width; over 1 it is cut off.
        public let share: Float
        public let mode: Mode
        /// `nil` for a clear view.
        public let obstruction: Obstruction?
    }

    /// How much of the picture a landmark comfortably fills.
    public static let comfortableShare: Float = 0.6
    /// The farthest a train's window shows a landmark well, metres.
    public static let windowReach: Float = 1_000
    /// The farthest round the landmark a sidestep goes, degrees.
    public static let widestSidestep: Float = 60
    /// How far past the edge of what is in the way it goes, degrees.
    static let sidestepMargin: Float = 2
    /// How near a landmark's side the camera stands at least, metres.
    static let nearestToSide: Float = 5
    /// Full frame's height, millimetres (``Map3DCamera/fieldOfView(for:)``).
    private static let frameHeight: Float = 24

    // MARK: - The plan

    /// How to take `landmark` from `viewpoint` on a picture `aspect` wide
    /// for 1 tall, with `occluders` standing about.
    public static func plan(of landmark: Landmark, from viewpoint: Viewpoint, aspect: Float = 1.5,
                            occluders: [Occluder] = []) -> Plan {
        let distance = distance(from: viewpoint.eye, to: landmark)
        let ideal = focalLength(filling: comfortableShare, with: landmark, at: distance, aspect: aspect)
        let lens = nearestLens(to: ideal)
        return Plan(distance: distance, bearing: bearing(from: viewpoint.eye, to: landmark), idealFocalLength: ideal, lens: lens,
                    share: Float(lens.focalLength) * extent(of: landmark, aspect: aspect) / (frameHeight * max(distance, 1)),
                    mode: mode(at: distance, place: viewpoint.place),
                    obstruction: obstruction(of: landmark, from: viewpoint.eye, occluders: occluders))
    }

    /// Metres on the ground from `eye` to the landmark's middle.
    public static func distance(from eye: Map3DPoint, to landmark: Landmark) -> Float {
        hypotf(landmark.foot.x - eye.x, landmark.foot.z - eye.z)
    }

    /// Which way the landmark stands from `eye`, degrees from north
    /// through east, 0 up to 360; 0 from right over it.
    public static func bearing(from eye: Map3DPoint, to landmark: Landmark) -> Float {
        let east = landmark.foot.x - eye.x, north = eye.z - landmark.foot.z
        guard east != 0 || north != 0 else { return 0 }
        let degrees = atan2f(east, north) * 180 / .pi
        let turned = degrees < 0 ? degrees + 360 : degrees
        return turned < 360 ? turned : 0 // a hair west of north rounds up to 360
    }

    public static func mode(at distance: Float, place: Viewpoint.Place) -> Mode {
        place == .track && distance <= windowReach ? .trainWindow : .freeCamera
    }

    // MARK: - The lens and the distance

    /// The lens nearest `focalLength`, by ratio as lenses are told apart
    /// (24 to 35 mm is as big a change as 135 to 200); the widest or the
    /// longest beyond them.
    public static func nearestLens(to focalLength: Float) -> PhotoLensPreset {
        let wanted = logf(max(focalLength, 1))
        func gap(_ lens: PhotoLensPreset) -> Float { abs(logf(Float(lens.focalLength)) - wanted) }
        return PhotoLensPreset.allCases.min { gap($0) < gap($1) } ?? .standard
    }

    /// How far off `lens` fills ``comfortableShare`` of the picture with
    /// `landmark`, metres on the ground from its middle; never nearer than
    /// ``nearestToSide`` to its side.
    public static func distance(for lens: PhotoLensPreset, framing landmark: Landmark, aspect: Float = 1.5) -> Float {
        max(Float(lens.focalLength) * extent(of: landmark, aspect: aspect) / (frameHeight * comfortableShare),
            landmark.width / 2 + nearestToSide)
    }

    private static func focalLength(filling share: Float, with landmark: Landmark, at distance: Float, aspect: Float) -> Float {
        share * frameHeight * max(distance, 1) / extent(of: landmark, aspect: aspect)
    }

    /// The height, metres, that fills as much of the picture as the
    /// landmark's height or its width, whichever fills more.
    private static func extent(of landmark: Landmark, aspect: Float) -> Float {
        max(landmark.height, landmark.width / max(aspect, 0.01))
    }

    // MARK: - What stands in the way

    /// What hides the landmark's middle from `eye`, and the way round it;
    /// `nil` for a clear view. A box behind the landmark, one lower than
    /// the line of sight and the landmark's own box hide nothing.
    public static func obstruction(of landmark: Landmark, from eye: Map3DPoint, occluders: [Occluder]) -> Obstruction? {
        let others = occluders.filter { $0.id != landmark.id }
        guard let first = nearestInTheWay(of: landmark, from: eye, among: others) else { return nil }
        let left = sidestep(.left, round: landmark, from: eye, among: others)
        let right = sidestep(.right, round: landmark, from: eye, among: others)
        let shorter = [left, right].compactMap { $0 }.min { $0.degrees < $1.degrees }
        return Obstruction(occluder: first.id, sidestep: shorter)
    }

    /// The box the line of sight meets first (the smaller ID of two met
    /// at once), before it reaches the landmark's side.
    private static func nearestInTheWay(of landmark: Landmark, from eye: Map3DPoint, among occluders: [Occluder]) -> Occluder? {
        let distance = distance(from: eye, to: landmark)
        let reach = 1 - landmark.width / 2 / max(distance, 1)
        let line = landmark.middle - eye
        var nearest: (share: Float, occluder: Occluder)?
        for occluder in occluders {
            guard let share = entry(of: line, from: eye, into: occluder), share < reach else { continue }
            if let known = nearest, (known.share, known.occluder.id) <= (share, occluder.id) { continue }
            nearest = (share, occluder)
        }
        return nearest?.occluder
    }

    /// How far along `line` from `eye` it goes into the box, as a share of
    /// the line; 0 from inside it, `nil` when it misses it.
    private static func entry(of line: Map3DPoint, from eye: Map3DPoint, into box: Occluder) -> Float? {
        var enters: Float = 0, leaves: Float = 1
        for (start, along, low, high) in [(eye.x, line.x, box.minimum.x, box.maximum.x), (eye.y, line.y, box.minimum.y, box.maximum.y),
                                          (eye.z, line.z, box.minimum.z, box.maximum.z)] {
            if along == 0 {
                guard start > low, start < high else { return nil }
                continue
            }
            let a = (low - start) / along, b = (high - start) / along
            enters = max(enters, min(a, b))
            leaves = min(leaves, max(a, b))
        }
        // Along a face or past a corner hides nothing.
        return enters < leaves ? enters : nil
    }

    /// Round the landmark to `side`, past the edge of each box in the way
    /// in turn. Going one way, a box once passed is never in the way
    /// again, so there are at most as many turns as boxes.
    private static func sidestep(_ side: Sidestep.Side, round landmark: Landmark, from eye: Map3DPoint,
                                 among occluders: [Occluder]) -> Sidestep? {
        let sign: Float = side == .right ? 1 : -1
        let foot = landmark.foot
        // From the landmark: back to the eye, and to the right of whoever faces it.
        let back = Map3DPoint(eye.x - foot.x, 0, eye.z - foot.z), right = Map3DPoint(back.z, 0, -back.x)
        func stand(_ degrees: Float) -> Map3DPoint {
            let turn = sign * degrees * .pi / 180
            let from = back * cosf(turn) + right * sinf(turn)
            return Map3DPoint(foot.x + from.x, eye.y, foot.z + from.z)
        }
        var degrees: Float = 0
        for _ in 0...occluders.count {
            let here = stand(degrees)
            guard let box = nearestInTheWay(of: landmark, from: here, among: occluders) else {
                return Sidestep(side: side, degrees: degrees, eye: here)
            }
            // A box round the landmark's middle hides it from every side.
            if box.minimum.x <= foot.x, foot.x <= box.maximum.x, box.minimum.z <= foot.z, foot.z <= box.maximum.z { return nil }
            var edge = degrees
            for x in [box.minimum.x, box.maximum.x] {
                for z in [box.minimum.z, box.maximum.z] {
                    let corner = Map3DPoint(x - foot.x, 0, z - foot.z)
                    edge = max(edge, sign * atan2f(corner.dot(right), corner.dot(back)) * 180 / .pi)
                }
            }
            degrees = edge + sidestepMargin
            guard degrees <= widestSidestep else { return nil }
        }
        return nil
    }
}
