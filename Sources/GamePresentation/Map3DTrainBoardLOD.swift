import GameCore

// Decision 2368: which of the trains' lit signs are drawn and how, by how far
// off they are. Android's `Map3DTrainBoardEngine.kt` is the same line by line.

public enum Map3DTrainBoardLOD {
    /// To here a sign's letters are drawn, in metres from the eye: at the
    /// map's 35° a dot of theirs is less than a pixel past some 22 m.
    public static let letters = 30.0
    /// From here on it fades,
    public static let fade = 120.0
    /// and past here there is none.
    public static let reach = 180.0
    /// The letters give way to the plain face over this many metres, half of
    /// them each side of ``letters``.
    public static let crossfade = 10.0
    /// The most signs drawn at once.
    public static let most = 24

    /// How strongly a sign shows its letters and its plain face (as bright as
    /// its letters are on average), each 0 to 1.
    public struct Blend: Equatable, Sendable {
        public let letters: Double
        public let face: Double
        public static let none = Blend(letters: 0, face: 0)
    }

    public static func blend(at distance: Double) -> Blend {
        guard distance >= 0, distance < reach else { return .none }
        let near = min(1, max(0, (letters + crossfade / 2 - distance) / crossfade))
        let far = min(1, max(0, (reach - distance) / (reach - fade)))
        return Blend(letters: near, face: (1 - near) * far)
    }

    /// A sign that might be drawn, in the scene's metres (x east, y up, z
    /// south).
    public struct Candidate: Equatable, Sendable {
        public let centre: Map3DPoint
        /// The way it faces.
        public let normal: Map3DPoint
        /// Whether it is on an end of the train the camera follows.
        public let isOwnEnd: Bool

        public init(centre: Map3DPoint, normal: Map3DPoint, isOwnEnd: Bool = false) {
            self.centre = centre
            self.normal = normal
            self.isOwnEnd = isOwnEnd
        }
    }

    public struct Pick: Equatable, Sendable {
        /// Its place among the candidates.
        public let index: Int
        public let distance: Double
        public let blend: Blend
    }

    /// Whether the followed train's own end signs are left out: from its cab
    /// they would be read through the glass from behind, back to front.
    public static func hidesOwnEnds(in view: Map3DFollow.View?) -> Bool { view == .cab }

    /// The signs of `candidates` to draw for an eye at `eye`, nearest first,
    /// at most ``most``: those that face it within ``reach``. Of two equally
    /// far the earlier candidate comes first, so none flickers with another.
    public static func picks(_ candidates: [Candidate], eye: Map3DPoint, hidesOwnEnds: Bool = false) -> [Pick] {
        var picks: [Pick] = []
        for (index, sign) in candidates.enumerated() where !(hidesOwnEnds && sign.isOwnEnd) {
            let x = Double(eye.x) - Double(sign.centre.x), y = Double(eye.y) - Double(sign.centre.y), z = Double(eye.z) - Double(sign.centre.z)
            guard x * Double(sign.normal.x) + y * Double(sign.normal.y) + z * Double(sign.normal.z) > 0 else { continue }
            let distance = (x * x + y * y + z * z).squareRoot()
            let blend = blend(at: distance)
            guard blend != .none else { continue }
            picks.append(Pick(index: index, distance: distance, blend: blend))
        }
        picks.sort { $0.distance != $1.distance ? $0.distance < $1.distance : $0.index < $1.index }
        return Array(picks.prefix(most))
    }
}
