import Foundation
import Map3DMeshData

/// Decision 1164: JR Kyushu's KiHa 200 and KiHa 220 diesel railcars, the
/// red local trains of the Hohi Line east of Higo-Ozu and of JR Kyushu's
/// other unwired lines, made new by the local studio from photographs
/// (the private assets repository's
/// `game-art-previews/docs/art/kyushu-kiha200-220-2026-12/revision-1/`,
/// #1062, its `tools/build.py`; reviewed twice; the owner's old catalogue
/// has neither) and written here by `tools/train-models/glb_to_swift.py`
/// (``encoded``, millimetres). Decision 1328: the studio's second round
/// (`revision-2`, reviewed, with the KiHa 220's destination boxes made
/// narrower and lower) in its place: each pair of side windows split by
/// a thin dark mullion, and the cab's five windows a material of their
/// own.
///
/// The real cars' size: 21.3 m each with half the gap to the next, a
/// 20.8 m body, 3.0 m wide, the roof 3.64 m up (3.90 m over the air
/// conditioners, 3.98 m to the aerial), on the 1,067 mm gauge. JR
/// Kyushu's red with a silver roof crown, three pairs of unpainted
/// stainless passenger doors a side, white headlamps inside red tail lamps
/// in a black band low on each face. The KiHa 200 has its cab at one end
/// and runs as two cars coupled back to back; the KiHa 220 (its 200
/// subseries) has a cab at each end, under a red box over the front
/// windows, and runs alone. No company mark, lettering or number is drawn.
public enum Map3DKyushuKiha200 {
    /// The cars the game draws, each with its (or its first) cab at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// The KiHa 200, its cab at +x only.
        case kiha200 = "kyushu-kiha200-cab"
        /// The KiHa 220, a cab at each end.
        case kiha220 = "kyushu-kiha220-single"

        /// Its length with half the gap to the next car, metres.
        public var pitch: Float { 21.3 }
    }

    /// The key of the KiHa 200's set (``Map3DTrainSet``).
    public static let key = "kyushuKiha200"

    /// The key of the KiHa 220's set.
    public static let key220 = "kyushuKiha220"

    /// How many cars a KiHa 200 train has: two cab cars back to back.
    public static let cars = 2

    /// How many cars a KiHa 220 train has: the one car.
    public static let cars220 = 1

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodyRed, door, roofSilver,
    /// grey, glass, dark, headlamp, taillamp, cab_glass (decision 1328: the
    /// trains' glass again for the cab's). The studio matched each to an
    /// existing colour from its photographs (the revision's README §3): the
    /// Airport Express's red (``Map3DPalette/mtrRed``) for the body, the
    /// skirts and the air conditioners' sides, steel for the unpainted
    /// doors and for the grilles and gangway frames, the MTR's roof silver,
    /// the trains' glass, dark and the game's two lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrRed, Map3DPalette.steel, Map3DPalette.mtrRoofSilver, Map3DPalette.steel,
        Map3DTrainStyle.glass, Map3DPalette.dark, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
        Map3DTrainStyle.glass,
    ]

    /// The palette index of the door panels: steel again, kept as its own
    /// index in ``encoded`` so that a door's faces can be told from the
    /// grilles'.
    static let doorIndex = 1

    /// The palette index of the glass: the saloon's windows and the
    /// passenger doors', lit at night.
    static let glassIndex = 4

    /// Decision 1328: the palette index of the cab's own glass (its two
    /// windscreens, the gangway door's window and the crew doors'), glass
    /// by day and dark at night: all of it lies within 1.8 m of a cab's
    /// end, inside how far from a lamp end the lit windows stop
    /// (``Map3DTrainLights/cabReach(for:)``, 2.8 m), and the saloon's
    /// first window begins 3.13 m back.
    static let cabGlassIndex = 8

    /// A door of a car, on one of its side walls (``Map3DCarDoor``).
    public typealias Door = Map3DCarDoor

    /// `unit`'s six passenger doors, near or `far`, the left wall's three
    /// before the right's, each from the car's back to its front, as the
    /// studio's `report.json` gives them (its GLB's nodes `…-door-left-1`
    /// to `…-door-right-3`, and their triangles): 1.30 m wide, centred
    /// 7.00 m behind the car's middle, at it and 7.00 m ahead of it. The
    /// cab's crew doors are part of the body.
    public static func doors(_ unit: Unit, far: Bool = false) -> [Door] {
        // The first triangle of each door node, left 1–3 then right 1–3,
        // and the end of the last.
        let firsts: [Int]
        switch (unit, far) {
        case (.kiha200, false): firsts = [2934, 3081, 3229, 3376, 3523, 3671, 3818]
        case (.kiha200, true): firsts = [1476, 1503, 1530, 1557, 1584, 1611, 1638]
        case (.kiha220, false): firsts = [3594, 3740, 3888, 4035, 4181, 4329, 4476]
        case (.kiha220, true): firsts = [1836, 1864, 1891, 1918, 1946, 1973, 2000]
        }
        let places: [ClosedRange<Float>] = [-7.65 ... -6.35, -0.65...0.65, 6.35...7.65]
        return places.indices.flatMap { i in
            [Door(x: places[i], z: 1.08...3.02, side: 1, wall: 1.35, left: firsts[i]..<firsts[i + 1]),
             Door(x: places[i], z: 1.08...3.02, side: -1, wall: 1.35, right: firsts[i + 3]..<firsts[i + 4])]
        }
    }

    /// `unit`'s car, its cab at +x; `far`, the light version drawn from
    /// 500 m out (decision 420). `nil` if its mesh does not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex,
                                               cabGlass: cabGlassIndex)
    }

    /// `unit`'s car, or a plain car of its length if its mesh does not
    /// decode, rather than nothing.
    static func car(_ unit: Unit, far: Bool) -> Map3DModelPack.Model {
        model(unit, far: far)
            ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: true).model(named: unit.rawValue)
    }

    /// Decision 782: the KiHa 200's set and the KiHa 220's, near and far,
    /// their showcase rows and their cars' triangles (decision 1328: 3,818
    /// and 4,476 near, 1,638 and 2,000 far) and length.
    static let registration = Map3DTrainRegistration(
        id: "kyushuKiha200",
        sets: [Map3DTrainSet.kyushuKiha200(), .kyushuKiha200(far: true),
               Map3DTrainSet.kyushuKiha220(), .kyushuKiha220(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR Kyushu KiHa 200 series", "JR 九州 キハ200 系", .japan, cars: cars, fixed: true,
                                gauge: 1.067),
            Map3DShowcase.Entry(key220, "JR Kyushu KiHa 220", "JR 九州 キハ220 形", .japan, cars: cars220, fixed: true,
                                gauge: 1.067),
        ],
        triangles: 1_600...4_500, length: 21.2...21.4)
}

extension Map3DTrainSet {
    /// Decision 1164: the KiHa 200 (``Map3DKyushuKiha200``), always its two
    /// cars whatever the train's count: the cab car leading and the same
    /// car turned round at the back, coupled back to back. The front's
    /// white lamps and the back's red ones lit (``litEnd(_:leading:)``).
    static func kyushuKiha200(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKyushuKiha200.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: 2, far: far ? nil : key + "Far") {
            let car = Map3DKyushuKiha200.car(.kiha200, far: far)
            return Cars(head: litEnd(car, leading: true), middle: nil, tail: litEnd(car.turned, leading: false), single: nil)
        }
    }

    /// Decision 1164: the KiHa 220 (``Map3DKyushuKiha200``), always the one
    /// car whatever the train's count, a cab at each end: as the trams'
    /// sets, the head only its front's white lamps lit, and the car alone
    /// its front's white lamps and its back's red ones.
    static func kyushuKiha220(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKyushuKiha200.key220
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: 1, far: far ? nil : key + "Far") {
            let car = Map3DKyushuKiha200.car(.kiha220, far: far)
            func lit(back: Bool) -> Map3DModelPack.Model {
                var vertices = car.vertices
                for start in stride(from: 0, to: vertices.count, by: 3) {
                    let x = (vertices[start].x + vertices[start + 1].x + vertices[start + 2].x) / 3
                    let colour = vertices[start].color
                    guard (colour == Map3DTrainStyle.headlamp && x > 0) || (back && colour == Map3DPalette.lantern && x < 0) else { continue }
                    for i in start..<start + 3 { vertices[i].layer = Map3DVertex.glowing }
                }
                return Map3DModelPack.Model(name: car.name, vertices: vertices, minimum: car.minimum, maximum: car.maximum)
            }
            return Cars(head: lit(back: false), middle: nil, tail: nil, single: lit(back: true))
        }
    }
}

extension Map3DKyushuKiha200 {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyushuKiha200Mesh.encoded }
}
