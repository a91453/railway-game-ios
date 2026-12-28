import GameCore
import Map3DTrackLayout

// Decision 2349: curved track leans in Android's 3D scene as it does on
// iOS, by the one field (``Map3DTrackCantField``) both platforms' rails and
// trains ask. Level track is laid by the code it always was.

/// A line of points on the rails where its track leans, and how it stands at
/// each.
struct Scene3DLeaningLine {
    let points: [QuadSceneVec3]
    let poses: [Map3DTrackCant.Pose]
    /// How far along the line given each point is, as a share of its pieces:
    /// 2.25 is a quarter of the way from its third point to its fourth.
    let places: [Double]

    /// `points` (scene metres), which stand at `world` (world units) on the
    /// ground; `nil` where all of it is level.
    init?(_ points: [QuadSceneVec3], at world: [(x: Double, y: Double, z: Double)], in cant: Map3DTrackCantField) {
        guard points.count == world.count, let found = cant.leaning(along: world) else { return nil }
        self.points = found.places.map { place in
            // Its own points as they are, to the bit.
            if place.share == 0 { return points[place.piece] }
            if place.share == 1 { return points[place.piece + 1] }
            return points[place.piece] + (points[place.piece + 1] - points[place.piece]) * Float(place.share)
        }
        poses = found.poses
        places = found.places.map { Double($0.piece) + $0.share }
    }
}

extension Scene3DMesh {
    /// How far out of the middle a sleeper's end and the foot of the ballast
    /// banked up under it are, metres.
    static let bankTop = 1.3, bankFoot = 1.9

    private typealias Section = Map3DTrackCant.CrossSection

    /// Each point's level way right, halfway between its two pieces'.
    private static func rights(of points: [QuadSceneVec3]) -> [QuadSceneVec3] {
        points.indices.map { index in
            let before = index > 0 ? (points[index] - points[index - 1]).normalizedHorizontal : nil
            let after = index + 1 < points.count ? (points[index + 1] - points[index]).normalizedHorizontal : nil
            let first = before ?? after ?? QuadSceneVec3(1, 0, 0), second = after ?? first
            return ((first + second).normalizedHorizontal ?? second).horizontalRight
        }
    }

    /// A strip along `line`, its top turned as its track stands: what
    /// ``addPolylineRibbon(along:width:offset:topLift:bottomLift:topColor:sideColor:topSurface:sideSurface:topBeat:capStart:capEnd:capColor:)``
    /// lays on the level. A rail is turned whole (`isTurnedWhole`); a bed's
    /// sides go down to where they stood on the level.
    mutating func addLeaningRibbon(
        along line: Scene3DLeaningLine, width: Float, offset: Float = 0, topLift: Float, bottomLift: Float, isTurnedWhole: Bool,
        topColor: UInt32, sideColor: UInt32, topSurface: RGVertexSurface = .plain, sideSurface: RGVertexSurface = .plain,
        topBeat: RGTrackBeat = .none
    ) {
        let points = line.points
        guard points.count > 1 else { return }
        let topMeta = RGVertex3D.packMeta(surface: topSurface, param: topBeat.rawValue)
        let sideMeta = RGVertex3D.packMeta(surface: sideSurface)
        let low = offset - width / 2, high = offset + width / 2
        // At each point: the top's left and right, then the foot's.
        let sections = zip(points, zip(Self.rights(of: points), line.poses)).map { point, stands -> [QuadSceneVec3] in
            [(low, topLift), (high, topLift), (low, bottomLift), (high, bottomLift)].enumerated().map { corner, place in
                let level = Section(lateral: Double(place.0), height: Double(place.1))
                let stood = corner < 2 || isTurnedWhole ? stands.1.placing(level) : level
                return point + stands.0 * Float(stood.lateral) + QuadSceneVec3(0, Float(stood.height), 0)
            }
        }
        var start: Float = 0
        for (index, (a, b)) in zip(sections, sections.dropFirst()).enumerated() {
            let length = (points[index + 1] - points[index]).horizontalLength
            guard length > 1e-4 else { continue }
            let end = start + length
            defer { start = end }
            // Top: al -> ar -> br -> bl, as a level strip's.
            let top = [a[0], a[1], b[1], b[0]]
            addQuad(top, topBeat == .none ? top.map { ($0.x, $0.z) } : [(start, -width / 2), (start, width / 2), (end, width / 2), (end, -width / 2)],
                    color: topColor, meta: topMeta)
            func height(_ section: [QuadSceneVec3], _ side: Int) -> Float { max(0, section[side].y - section[side + 2].y) }
            // Right side: arBot -> brBot -> brTop -> arTop.
            addQuad([a[3], b[3], b[1], a[1]], [(0, 0), (length, 0), (length, height(b, 1)), (0, height(a, 1))], color: sideColor, meta: sideMeta)
            // Left side: blBot -> alBot -> alTop -> blTop.
            addQuad([b[2], a[2], a[0], b[0]], [(0, 0), (length, 0), (length, height(a, 0)), (0, height(b, 0))], color: sideColor, meta: sideMeta)
        }
    }

    /// Ballast banked up on a bed left level, `lift` over the rails' heads:
    /// from the inner rail out, its top turned with the track as far as the
    /// sleepers' ends and falling from there to the bed. `metres` is how far
    /// along the track each point is.
    mutating func addBankedBallast(along line: Scene3DLeaningLine, lift: Float, beat: RGTrackBeat, metres: [Float]) {
        let points = line.points, rights = Self.rights(of: points), poses = line.poses
        let meta = RGVertex3D.packMeta(surface: .nightLit, param: beat.rawValue)
        for index in points.indices.dropLast() {
            // The piece's outer side: its more leaning end's.
            let (a, b) = (poses[index], poses[index + 1])
            let more = abs(a.rollRadians) >= abs(b.rollRadians) ? a : b
            guard more.rollRadians != 0, (points[index + 1] - points[index]).horizontalLength > 1e-4 else { continue }
            let outer: Double = more.rollRadians > 0 ? 1 : -1
            var across = [more.pivotLateral, outer * Self.bankTop, outer * Self.bankFoot]
            if outer < 0 { across.reverse() }
            func place(_ lateral: Double, at point: Int) -> QuadSceneVec3 {
                var stood = Section(lateral: lateral, height: Double(lift))
                if abs(lateral) == Self.bankTop {
                    let turned = poses[point].placing(stood)
                    if turned.height > stood.height { stood = turned }
                }
                return points[point] + rights[point] * Float(stood.lateral) + QuadSceneVec3(0, Float(stood.height), 0)
            }
            for (left, right) in zip(across, across.dropFirst()) {
                addQuad([place(left, at: index), place(right, at: index), place(right, at: index + 1), place(left, at: index + 1)],
                        [(metres[index], Float(left)), (metres[index], Float(right)), (metres[index + 1], Float(right)), (metres[index + 1], Float(left))],
                        color: Scene3DPalette.ballast, meta: meta)
            }
        }
    }

    private mutating func addQuad(_ corners: [QuadSceneVec3], _ texture: [(Float, Float)], color: UInt32, meta: UInt32) {
        let (a, b, c, d) = (corners[0], corners[1], corners[2], corners[3])
        addQuad(a.x, a.y, a.z, b.x, b.y, b.z, c.x, c.y, c.z, d.x, d.y, d.z, color: color,
                u0: texture[0].0, v0: texture[0].1, u1: texture[1].0, v1: texture[1].1,
                u2: texture[2].0, v2: texture[2].1, u3: texture[3].0, v3: texture[3].1, meta: meta)
    }
}

extension RGCarPose3DV1 {
    // Decision 2349: how the track under the car leans, in bits 3 to 15 of
    // `flags`, which no reader before it looks at: what the cant is measured
    // over (0 level, 1 1,120 mm, 2 1,500 mm, 3 1,600 mm) and the cant itself
    // in quarters of a millimetre, positive leaning left along the car.
    public static let cantSpanShift: UInt16 = 3
    public static let cantShift: UInt16 = 5
    static let cantSpans: [Double] = [0, 1_120, 1_500, 1_600]

    static func cantFlags(_ lean: Map3DTrackCantField.Lean?) -> UInt16 {
        guard let lean, let span = cantSpans.firstIndex(of: lean.profile.railCentreMm), span > 0 else { return 0 }
        let quarters = Int(min(max((lean.signedCantMm * 4).rounded(), -1_023), 1_023))
        guard quarters != 0 else { return 0 }
        return UInt16(span) << cantSpanShift | UInt16(truncatingIfNeeded: quarters) << cantShift
    }

    /// The cant under the car, mm, positive leaning left along it.
    public var signedCantMm: Double { Double(Int16(bitPattern: flags) >> 5) / 4 }

    /// What that is measured over, mm; 0 on level track.
    public var cantSpanMm: Double { Self.cantSpans[Int(flags >> Self.cantSpanShift & 3)] }
}
