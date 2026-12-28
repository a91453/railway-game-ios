// Decision 2336: the expansion joints (伸縮縫) of the raised roads. A
// viaduct's spans are cast or launched as continuous units of three or
// four, and between two units the deck is parted by a steel finger or
// rubber joint across the lanes: the dark line a car thumps over. Drawn as
// one flat strip of two triangles each, close up only.

/// Decision 2336: where a raised road's expansion joints are.
enum Map3DRoadExpansionJoints {
    /// How many spans go between two joints: four on a motorway or a trunk
    /// road (152 m with ``Map3DElevatedLook/roadBridge``'s 38 m spans),
    /// three on any other and on a ramp (114 m).
    static func spans(of kind: Map3DBaseMap.RoadKind, isRamp: Bool) -> Int {
        !isRamp && (kind == .motorway || kind == .trunk) ? 4 : 3
    }

    /// How far a joint keeps from the deck's ends, in spans: the abutment
    /// there has its own.
    static let endSpans = 1.5
    /// A joint's strip along the road, metres.
    static let width: Float = 0.4
    /// How high it lies over the ground's level and the deck's rise: 6 mm
    /// over the lane lines (``Map3DScene/Builder/centreLineLift``), 11 mm
    /// and more over every road's own surface.
    static let lift: Float = Map3DScene.Builder.centreLineLift + 0.006
    /// Steel, darkened by the road's dirt: a little off the asphalt's own
    /// grey, not a line painted on it.
    static let colour = Map3DColor.shaded(Map3DPalette.steel, 0.8)

    /// The joints of a deck clear of the ground from `start` to `end`,
    /// metres along its road, with a pier in the middle of each `spacing`
    /// (``Map3DScene/Builder/addRoadBridges(_:look:)``): each over a pier,
    /// `spans` spans apart, none within ``endSpans`` of either end. None on
    /// a deck of fewer spans than one unit.
    static func stations(from start: Double, to end: Double, spacing: Double, spans: Int) -> [Double] {
        guard spacing > 0, spans > 0, end - start >= Double(spans) * spacing else { return [] }
        let margin = endSpans * spacing
        let first = ((start + margin) / spacing - 0.5).rounded(.up)
        return stride(from: (first + 0.5) * spacing, through: end - margin, by: Double(spans) * spacing).map { $0 }
    }
}

extension Map3DScene.Builder {
    /// Decision 2336: one expansion joint across `road`'s deck at `p`, the
    /// road running `along` there, `rise` over the ground. None under
    /// another deck's edge, where the road's surface is cut back, and none
    /// on a deck its cables carry or a landmark bridge's own.
    mutating func addExpansionJoint(at p: Map3DBaseMap.Point, along: (x: Double, z: Double), rise: Float, road: Map3DBaseMap.Road) {
        let x = Float(p.x), z = Float(p.z), half = Double(road.kind.width(ramp: road.isRamp)) / 2
        guard !hangsFromCables(x: x, z: z), !standsOnArchBridge(x: x, z: z) else { return }
        let side = uncovered(p, rise: rise, along: along, half: half)
        guard side.left >= half, side.right >= half else { return }
        // As the road's own strip: at its bed, or each corner on the ground.
        let bed = state.roadBed.level(at: p, along: along, onDeck: true)
        let reach = Double(Map3DRoadExpansionJoints.width) / 2
        let corners = [(-reach, half), (-reach, -half), (reach, -half), (reach, half)].map { forward, left -> Map3DPoint in
            let x = Float(p.x + along.x * forward + along.z * left), z = Float(p.z + along.z * forward - along.x * left)
            return Map3DPoint(x, (bed ?? drawnGround(x: x, z: z)) + Map3DRoadExpansionJoints.lift + rise, z)
        }
        let kept = (target, sizing)
        (target, sizing) = (.near, Map3DFarDetail.roadMarkings)
        defer { (target, sizing) = kept }
        mesh(at: Map3DPoint(x, 0, z)) {
            let start = $0.vertices.count
            $0.addFlat(corners, triangles: [0, 1, 2, 0, 2, 3], color: Map3DRoadExpansionJoints.colour)
            $0.makeRoadMarking(from: start)
        }
        state.elevated.roadJoints.append(corners)
    }
}
