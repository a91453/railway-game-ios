import Foundation
import Map3DMeshData

/// Decision 1152: JR Kyushu's 815 series, the two-car AC electric units of
/// the Hohi Line's Kumamoto–Higo-Ozu section and the Nippo Main Line's
/// local trains round Oita, the owner's old cars (SwiftRailMac's
/// 535d1e7e, the KuMoHa 815, and 76dc0503, the KuHa 814) rebuilt by the
/// local studio from photographs (`railway-assets-private-2`
/// `game-art-previews/docs/art/kyushu-815-2026-12/revision-1/`, #1044, its
/// `tools/build.py`; reviewed twice) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: 20 m each with half the gap to the next, a
/// 19.5 m body, 2.95 m wide, the roof 3.63 m up, the KuMoHa's single-arm
/// pantograph 4.18 m, on the 1,067 mm gauge. Unpainted aluminium with a
/// red frame round the black-masked front, a red gangway door, red skirts
/// and three pairs of red passenger doors a side; the KuHa's accessible
/// toilet leaves its right wall (+z in the GLB, -y here) without a window
/// at its coupled end. No company mark, lettering or number is drawn.
public enum Map3DKyushu815 {
    /// The cars the game draws: the KuMoHa 815 (its pantograph) and the
    /// KuHa 814, each with its cab at +x.
    public enum Unit: String, CaseIterable, Sendable {
        case motor = "kyushu-815-mc"
        case trailer = "kyushu-815-tc"

        /// Its length with half the gap to the next car, metres.
        public var pitch: Float { 20 }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "kyushu815"

    /// How many cars its trains have: one two-car unit.
    public static let cars = 2

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodySilver, roofSilver,
    /// accentRed, door, grey, glass, dark, headlamp, taillamp. The studio
    /// matched each to an existing colour (the revision's README §色盤):
    /// the MTR trains' aluminium and roof silver
    /// (``Map3DPalette/mtrFrontSilver``, ``Map3DPalette/mtrRoofSilver``),
    /// the Airport Express's red (``Map3DPalette/mtrRed``) for the front
    /// frame, the skirts and the doors, steel, the trains' glass, dark and
    /// the lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.mtrRed, Map3DPalette.mtrRed,
        Map3DPalette.steel, Map3DTrainStyle.glass, Map3DPalette.dark, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of the door panels: the front's red again, kept
    /// as its own index in ``encoded`` so that a door's faces can be told
    /// from the frame's.
    static let doorIndex = 3

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night.
    static let glassIndex = 5

    /// A door of a car, on one of its side walls (``Map3DCarDoor``).
    public typealias Door = Map3DCarDoor

    /// `unit`'s six passenger doors, near or `far`, from its front to its
    /// back, the left wall's before the right's at each place, as the
    /// studio's `report.json` gives them (its GLB's nodes
    /// `…-door-left-1` to `…-door-right-3`, and their triangles): 1.30 m
    /// wide, centred 6.60 m ahead of the car's middle, at it and 6.60 m
    /// behind it. The cab's crew doors are part of the body.
    public static func doors(_ unit: Unit, far: Bool = false) -> [Door] {
        // The first triangle of each door node, left 1–3 then right 1–3,
        // and the end of the last.
        let firsts: [Int]
        switch (unit, far) {
        case (.motor, false): firsts = [3250, 3381, 3510, 3639, 3770, 3899, 4028]
        case (.motor, true): firsts = [1644, 1674, 1702, 1730, 1760, 1788, 1816]
        case (.trailer, false): firsts = [2419, 2550, 2679, 2808, 2939, 3068, 3196]
        case (.trailer, true): firsts = [1413, 1443, 1471, 1499, 1529, 1557, 1584]
        }
        let places: [ClosedRange<Float>] = [5.95...7.25, -0.65...0.65, -7.25 ... -5.95]
        return places.indices.flatMap { i in
            [Door(x: places[i], z: 1.1...3.04, side: 1, wall: 1.3, left: firsts[i]..<firsts[i + 1]),
             Door(x: places[i], z: 1.1...3.04, side: -1, wall: 1.3, right: firsts[i + 3]..<firsts[i + 4])]
        }
    }

    /// `unit`'s car, its cab at +x; `far`, the light version drawn from
    /// 500 m out (decision 420). `nil` if its mesh does not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (two cars)
    /// and its cars' triangles (3,196 and 4,028 near, 1,584 and 1,816 far)
    /// and lengths.
    static let registration = Map3DTrainRegistration(
        id: "kyushu815",
        sets: [Map3DTrainSet.kyushu815(), .kyushu815(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR Kyushu 815 series", "JR 九州 815 系", .japan, cars: cars, fixed: true,
                                gauge: 1.067),
        ],
        triangles: 1_500...4_100, length: 19.9...20.1)
}

extension Map3DTrainSet {
    /// Decision 1152: the 815 series (``Map3DKyushu815``), always its two
    /// cars whatever the train's count: the KuMoHa 815 leading and the
    /// KuHa 814 turned round at the back, coupled end to end. The front's
    /// white lamps and the back's red ones lit (``litEnd(_:leading:)``):
    /// each cab has both, side by side. Before the pack has its models,
    /// plain cars of their length.
    static func kyushu815(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKyushu815.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: 2, far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKyushu815.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DKyushu815.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: true).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.motor), leading: true), middle: nil,
                        tail: litEnd(model(.trailer).turned, leading: false), single: nil)
        }
    }
}

extension Map3DKyushu815 {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyushu815Mesh.encoded }
}
