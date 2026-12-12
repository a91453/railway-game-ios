import Foundation
import Map3DMeshData

/// Decision 1152 (continued): JR Kyushu's KiHa 185 series, the diesel
/// railcars of the Kyushu Odan Limited Express on the Hohi Line between
/// Kumamoto and Oita, the owner's old car (SwiftRailMac's 54f2417e, the
/// 0 番代) rebuilt by the local studio from photographs
/// (`railway-assets-private-2`
/// `game-art-previews/docs/art/kyushu-kiha185-2026-12/revision-1/`,
/// #1047, its `tools/build.py`; reviewed twice) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
/// Decision 1328: the studio's second round (`revision-2`, reviewed) in
/// its place: each side window split in two by a thin dark mullion, the
/// far folding doors with two windows each, and the windscreen, its
/// wrapped corners and the gangway door's window a material of their own.
///
/// The real car's size: 21.3 m with half the gap to the next, 2.912 m
/// wide, the roof 3.65 m up (4.01 m over the air conditioners and the
/// exhaust), on the 1,067 mm gauge. JR Kyushu's red with a dark roof, a
/// black-framed front window and gangway door, white headlamps and red
/// tail lamps in the black brow and round lamps low on the nose, two
/// folding doors a side at the ends and eight windows between. No company
/// mark, lettering or number is drawn.
public enum Map3DKyushuKiha185 {
    /// The name of its one car, a cab car at +x (its GLB's).
    public static let cab = "kyushu-kiha185-cab"

    /// Its length with half the gap to the next car, metres.
    public static let pitch: Float = 21.3

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "kyushuKiha185"

    /// How many cars its trains have: two cab cars coupled back to back.
    public static let cars = 2

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodyRed, grey, glass,
    /// dark, headlamp, taillamp, door, cab_glass (decision 1328: the
    /// trains' glass again for the cab's). The studio matched each to an
    /// existing colour (the revision's README, 色表): the Airport
    /// Express's red (``Map3DPalette/mtrRed``) for the body and the
    /// doors, steel for the air conditioners, the trains' glass, dark for
    /// the roof, the window frames and the running gear, and the lamps:
    /// no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrRed, Map3DPalette.steel, Map3DTrainStyle.glass, Map3DPalette.dark,
        Map3DTrainStyle.headlamp, Map3DPalette.lantern, Map3DPalette.mtrRed, Map3DTrainStyle.glass,
    ]

    /// The palette index of the door panels: the body's red again, kept
    /// as its own index in ``encoded`` so that a door's faces can be told
    /// from the wall's.
    static let doorIndex = 6

    /// The palette index of the glass: the saloon's windows and the
    /// passenger doors', lit at night.
    static let glassIndex = 2

    /// Decision 1328: the palette index of the cab's own glass (its
    /// windscreen, the corners it wraps round and the gangway door's
    /// window), glass by day and dark at night: all of it lies within
    /// 0.4 m of the cab's end, inside the car's 1.5 m reach
    /// (``Map3DTrainLights/cabReach(for:)``), and the front door's
    /// windows begin 1.78 m back.
    static let cabGlassIndex = 7

    /// A door of a car, on one of its side walls (``Map3DCarDoor``).
    public typealias Door = Map3DCarDoor

    /// The car's four doors, near or `far`, from its front to its back,
    /// the left wall's before the right's at each place, as the studio's
    /// `report.json` gives them (its GLB's nodes `door-left-1` to
    /// `door-right-2`, and their triangles): 0.96 m wide, one behind the
    /// cab and one at the coupled end.
    public static func doors(far: Bool = false) -> [Door] {
        // The first triangle of each door node, left 1–2 then right 1–2,
        // and the end of the last.
        let firsts = far ? [1921, 1960, 2002, 2041, 2082] : [3599, 3843, 4011, 4246, 4418]
        let places: [ClosedRange<Float>] = [8.05...9.01, -8.98 ... -8.02]
        return places.indices.flatMap { i in
            [Door(x: places[i], z: 1.11...3.06, side: 1, wall: 1.35, left: firsts[i]..<firsts[i + 1]),
             Door(x: places[i], z: 1.11...3.06, side: -1, wall: 1.35, right: firsts[i + 2]..<firsts[i + 3])]
        }
    }

    /// The car, its cab at +x; `far`, the light version drawn from 500 m
    /// out (decision 420). `nil` if its mesh does not decode.
    public static func model(far: Bool = false) -> Map3DModelPack.Model? {
        let name = cab + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex,
                                               cabGlass: cabGlassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (two cars)
    /// and its car's triangles (decision 1328: 4,418 near, 2,082 far) and
    /// length.
    static let registration = Map3DTrainRegistration(
        id: "kyushuKiha185",
        sets: [Map3DTrainSet.kyushuKiha185(), .kyushuKiha185(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR Kyushu KiHa 185 series", "JR 九州 キハ185 系", .japan, cars: cars, fixed: true,
                                gauge: 1.067),
        ],
        triangles: 2_000...4_600, length: 21.2...21.4)
}

extension Map3DTrainSet {
    /// Decision 1152 (continued): the KiHa 185 series
    /// (``Map3DKyushuKiha185``), always its two cars whatever the train's
    /// count: the cab car leading and the same car turned round at the
    /// back, coupled back to back. The front's white lamps and the back's
    /// red ones lit (``litEnd(_:leading:)``).
    static func kyushuKiha185(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKyushuKiha185.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: 2, far: far ? nil : key + "Far") {
            // A car that fails to decode draws as a plain car of its
            // length rather than nothing.
            let car = Map3DKyushuKiha185.model(far: far)
                ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: true).model(named: Map3DKyushuKiha185.cab)
            return Cars(head: litEnd(car, leading: true), middle: nil, tail: litEnd(car.turned, leading: false), single: nil)
        }
    }
}

extension Map3DKyushuKiha185 {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyushuKiha185Mesh.encoded }
}
