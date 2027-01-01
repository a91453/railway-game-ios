import Foundation

// Decision 2523: the terraced houses of a Taiwanese town stand wall to
// wall, and from where the camera looks straight down a wall between two
// of them shows only as far as it rises over its neighbour's roof.

/// The buildings drawn from the footprints, found by where they stand, so
/// a wall can ask how high the house against it reaches.
struct Map3DPartyWalls: Sendable {
    /// A building as it is drawn: its outline and holes, the height its
    /// roof is at, and how large its roof is.
    struct House: Sendable {
        let rings: [[Map3DPoint]]
        let roof: Float
        /// The side of a square as large as its outline, m: it is no wider
        /// thing than its roof is from afar, so while a level draws things
        /// this large it draws the roof.
        let size: Float
        fileprivate let low: (x: Float, z: Float)
        fileprivate let high: (x: Float, z: Float)

        init(rings: [[Map3DPoint]], roof: Float) {
            let outline = rings.first ?? []
            self.rings = rings
            self.roof = roof
            size = abs(Map3DScene.Builder.signedArea(outline)).squareRoot()
            low = (outline.map(\.x).min() ?? 0, outline.map(\.z).min() ?? 0)
            high = (outline.map(\.x).max() ?? 0, outline.map(\.z).max() ?? 0)
        }
    }

    /// How far out from a wall the house against it is looked for, m: over
    /// the slit two outlines traced apart leave between them, which is
    /// under a point across from ``Map3DFarDetail/from`` out.
    static let reach: Float = 0.7
    /// Decision 2526: and how far out one across an alley is, m: no more of
    /// a wall shows between two roofs than the alley is wide. Each as wide
    /// as a size class of ``Map3DFarDetail`` ends.
    static let alleys: [Float] = [reach] + Map3DFarDetail.sizes[1...7].map { $0 * 0.99 }
    /// The most between two of the places along a wall looked at, m, and
    /// the fewest of them.
    static let step: Float = 2
    static let fewest = 5
    /// The side of a cell of the grid the houses are found by, m.
    static let cell: Float = 32

    private struct Cell: Hashable {
        let x: Int32, z: Int32
    }

    private let houses: [House]
    private var cells: [Cell: [Int32]] = [:]

    init(_ houses: [House]) {
        self.houses = houses
        for (index, house) in houses.enumerated() {
            let low = Self.cell(house.low.x, house.low.z), high = Self.cell(house.high.x, house.high.z)
            for x in low.x...high.x {
                for z in low.z...high.z { cells[Cell(x: x, z: z), default: []].append(Int32(index)) }
            }
        }
    }

    private static func cell(_ x: Float, _ z: Float) -> Cell {
        Cell(x: Int32((x / cell).rounded(.down)), z: Int32((z / cell).rounded(.down)))
    }

    /// How much is ever seen, looking straight down from afar, of the wall
    /// from `a` to `b` (of a ring running counter-clockwise in x and z, so
    /// its outside is on the right) of house `own`, whose roof is at `top`,
    /// m: how far it rises over the houses it stands against, of those at
    /// least `size` large, as far as that leans, and the alley between;
    /// `nil` where that is no less than the whole of it, `lean`.
    func shown(of a: Map3DPoint, _ b: Map3DPoint, top: Float, lean: Float, own: Int, atLeast size: Float) -> Float? {
        guard let out = Map3DPoint(b.z - a.z, 0, a.x - b.x).normalized else { return nil }
        let places = max(Self.fewest, Int(((b - a).length / Self.step).rounded(.up)))
        var most: Float = 0
        for place in 0..<places {
            let spot = a + (b - a) * ((Float(place) + 0.5) / Float(places))
            var found: Float?
            for alley in Self.alleys where found == nil && alley < lean {
                found = roof(over: spot + out * alley, but: own, atLeast: size).map {
                    (alley > Self.reach ? alley : 0) + max(0, top - $0) * Map3DFarDetail.heightSeen
                }
            }
            guard let found, found < lean else { return nil }
            most = max(most, found)
        }
        return most
    }

    /// Decision 2526: the largest piece open to the sky, m along and m
    /// across, of the strip of ground between `inner`, two corners, and
    /// `outer`, the same two pushed out, the houses at least `size` large
    /// over the rest of it.
    func open(_ inner: (Map3DPoint, Map3DPoint), _ outer: (Map3DPoint, Map3DPoint), atLeast size: Float) -> (along: Float, across: Float) {
        let wide = (outer.0 - inner.0 + outer.1 - inner.1).dot(Map3DPoint(inner.1.z - inner.0.z, 0, inner.0.x - inner.1.x).normalized ?? .zero) / 2
        let places = max(Self.fewest, Int(((inner.1 - inner.0).length / Self.step).rounded(.up))), across = 3
        let length = (inner.1 - inner.0).length
        var most = 0, run = 0, longest = 0
        for place in 0..<places {
            let along = (Float(place) + 0.5) / Float(places)
            let from = inner.0 + (inner.1 - inner.0) * along, to = outer.0 + (outer.1 - outer.0) * along
            let open = (0..<across).filter { roof(over: from + (to - from) * ((Float($0) + 0.5) / Float(across)), but: nil, atLeast: size) == nil }.count
            most = max(most, open)
            run = open > 0 ? run + 1 : 0
            longest = max(longest, run)
        }
        return (length * Float(longest) / Float(places), abs(wide) * Float(most) / Float(across))
    }

    /// The highest roof over `spot`, but house `own`'s.
    private func roof(over spot: Map3DPoint, but own: Int?, atLeast size: Float) -> Float? {
        var highest: Float?
        for index in cells[Self.cell(spot.x, spot.z)] ?? [] where Int(index) != own {
            let house = houses[Int(index)]
            guard house.size >= size, house.roof > highest ?? -.infinity,
                  spot.x >= house.low.x, spot.x <= house.high.x, spot.z >= house.low.z, spot.z <= house.high.z,
                  Map3DScene.Builder.inside(spot, house.rings) else { continue }
            highest = house.roof
        }
        return highest
    }
}
