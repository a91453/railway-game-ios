/// Decision 1951: the back pantograph of the Finnish locomotives raised to
/// the 6.1 m wire (decision 1937, ``Map3DOverheadLook/finland``). The local
/// studio modelled both of a locomotive's lowered; a locomotive runs with
/// one up, the one behind. So the Sr2's and the Sr3's (``Map3DFinlandSr2``,
/// ``Map3DFinlandSr3``) back one is taken off its base plate and a raised
/// one, in the model's own colours, stands there instead: one lower arm,
/// an upper arm of two rods spread under the head, and the head's two
/// contact strips across the track. The front one stays down.
struct Map3DFinlandPantograph {
    /// A joint in the car's side view: how far behind the middle and how
    /// high over the rails, metres.
    struct Joint {
        var back: Float, up: Float
    }

    /// The lower arm's foot, the knee, and the head's middle under its
    /// strips, read off photographs of each class with a pantograph up.
    let foot: Joint, knee: Joint, head: Joint
    /// Where the thin rod beside the lower arm stands on the base plate.
    let rodFoot: Float
    /// The strips' length across the track, the studio's head's.
    let strip: Float
    /// The lower arm's colour, and the rest's.
    let arm: UInt32, frame: UInt32
    /// The base plate's top, which stays; the lowered pantograph's own
    /// faces are the ones of its colours over `lowest`, this far behind.
    let plateTop: Float, lowest: Float, reach: ClosedRange<Float>

    /// The strips' top: on the wire.
    static let top = Map3DOverheadLook.finland.contact

    /// The Sr2's: its knee towards the middle of the locomotive.
    static let sr2 = Map3DFinlandPantograph(
        foot: Joint(back: 5.85, up: 4.07), knee: Joint(back: 4.55, up: 5.07), head: Joint(back: 6.00, up: 6.02),
        rodFoot: 5.05, strip: 1.56, arm: Map3DFinlandSr2.meshPalette[5], frame: Map3DFinlandSr2.meshPalette[5],
        plateTop: 4.04, lowest: 4.025, reach: 4.5...6.2)

    /// The Sr3's: its knee towards the cab, its lower arm red.
    static let sr3 = Map3DFinlandPantograph(
        foot: Joint(back: 5.75, up: 4.03), knee: Joint(back: 7.06, up: 5.05), head: Joint(back: 5.37, up: 6.02),
        rodFoot: 6.60, strip: 1.70, arm: Map3DFinlandSr3.meshPalette[9], frame: Map3DFinlandSr3.meshPalette[6],
        plateTop: 3.99, lowest: 3.97, reach: 4.9...7.25)

    /// `model` with its back pantograph up; `far`, without its rod and its
    /// head's horns, its strips one bar.
    func raised(on model: Map3DModelPack.Model, far: Bool) -> Map3DModelPack.Model {
        var vertices: [Map3DVertex] = []
        vertices.reserveCapacity(model.vertices.count + 300)
        for start in stride(from: 0, to: model.vertices.count, by: 3) {
            let corners = model.vertices[start..<start + 3]
            if !isLowered(corners) { vertices += corners }
        }
        vertices += parts(far: far)
        var maximum = model.maximum
        maximum.z = max(maximum.z, Self.top)
        return Map3DModelPack.Model(name: model.name, vertices: vertices, minimum: model.minimum, maximum: maximum)
    }

    /// Whether a triangle is the lowered back pantograph's: not its base
    /// plate's top, nor the roof beside it.
    func isLowered(_ corners: ArraySlice<Map3DVertex>) -> Bool {
        corners.allSatisfy { ($0.color == arm || $0.color == frame) && reach.contains(-$0.x) && $0.z > lowest }
            && !corners.allSatisfy { abs($0.z - plateTop) < 0.002 }
    }

    /// The raised pantograph's triangles, each part a closed box.
    func parts(far: Bool) -> [Map3DVertex] {
        var parts: [Map3DVertex] = []
        func point(_ joint: Joint, _ y: Float) -> Map3DPoint { Map3DPoint(-joint.back, y, joint.up) }
        /// A bar between two points, `wide` level and `thick` across that.
        func bar(_ a: Map3DPoint, _ b: Map3DPoint, _ wide: Float, _ thick: Float, _ color: UInt32) {
            let along = (b - a).normalized ?? Map3DPoint(1, 0, 0)
            let side = Map3DPoint(0, 0, 1).cross(along).normalized ?? Map3DPoint(0, 1, 0)
            let over = along.cross(side)
            let s = side * (wide / 2), o = over * (thick / 2)
            let rim = [(s + o) * -1, s - o, s + o, o - s]
            func quad(_ p: Map3DPoint, _ q: Map3DPoint, _ r: Map3DPoint, _ t: Map3DPoint, _ normal: Map3DPoint) {
                for corner in [p, q, r, p, r, t] { parts.append(Map3DVertex(corner, normal: normal, color: color, layer: Map3DVertex.plain)) }
            }
            for (index, normal) in [over * -1, side, over, side * -1].enumerated() {
                let p = rim[index], q = rim[(index + 1) % 4]
                quad(a + p, a + q, b + q, b + p, normal)
            }
            quad(a + rim[0], a + rim[3], a + rim[2], a + rim[1], along * -1)
            quad(b + rim[0], b + rim[1], b + rim[2], b + rim[3], along)
        }
        /// A bar across the track.
        func across(_ joint: Joint, _ half: Float, _ wide: Float, _ thick: Float) {
            bar(point(joint, -half), point(joint, half), wide, thick, frame)
        }
        across(foot, 0.38, 0.12, 0.12)
        bar(point(foot, 0), point(knee, 0), 0.11, 0.10, arm)
        across(knee, 0.13, 0.13, 0.13)
        for side in [Float(-1), 1] {
            bar(point(knee, side * 0.08), point(head, side * 0.34), 0.055, 0.055, frame)
        }
        if far {
            across(Joint(back: head.back, up: Self.top - 0.03), strip / 2, 0.36, 0.06)
            return parts
        }
        // The rod, from the base plate to the knee's under side.
        bar(point(Joint(back: rodFoot, up: plateTop - 0.01), 0.16), point(Joint(back: knee.back, up: knee.up - 0.04), 0.10), 0.035, 0.035, frame)
        for side in [Float(-1), 1] {
            let y = side * 0.34
            bar(Map3DPoint(-head.back - 0.17, y, head.up), Map3DPoint(-head.back + 0.17, y, head.up), 0.05, 0.06, frame)
            let strips = Joint(back: head.back + side * 0.15, up: Self.top - 0.025)
            across(strips, strip / 2, 0.06, 0.05)
            // The horns, sloping down past the strips' ends.
            for end in [Float(-1), 1] {
                bar(point(Joint(back: strips.back, up: strips.up - 0.005), end * (strip / 2 - 0.03)),
                    point(Joint(back: strips.back, up: strips.up - 0.17), end * (strip / 2 + 0.17)), 0.05, 0.035, frame)
            }
        }
        return parts
    }
}
