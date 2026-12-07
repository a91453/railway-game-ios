import Foundation
import Map3DMeshData

/// Decision 1152: JR Kyushu's 883 series, the Sonic limited express's
/// older fleet between Hakata and Oita in its renewal blue, the owner's
/// old cars (SwiftRailMac's 885b7f09, the cab car, and 88e86834, the
/// middle car) rebuilt by the local studio from photographs
/// (`railway-assets-private-2`
/// `game-art-previews/docs/art/kyushu-883-sonic-2026-12/revision-1/`,
/// #1045, its `tools/build.py`; reviewed) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres). A
/// train of its own beside the 885 series (``Map3DKyushu885``), which the
/// game's Sonic already runs; it replaces nothing.
///
/// The real cars' size: the cab car 21.25 m, the middle cars 20.50 m,
/// 2.90 m wide, the roof 3.68 m up (4.923 m over the raised pantograph),
/// on the 1,067 mm gauge. A deep blue body with a navy mask and skirt
/// band, silver door frames and roof covers, the cab's white headlamps
/// and red tail lamps in teardrop housings and two amber lamps low on the
/// nose. No company mark, lettering or number is drawn.
public enum Map3DKyushu883 {
    /// The cars the game draws: the cab car, the middle car and the
    /// middle car with a pantograph (the studio's, from the middle car).
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "kyushu-883-cab"
        case middle = "kyushu-883-middle"
        case pantograph = "kyushu-883-panto"

        public var isCab: Bool { self == .cab }
        /// Its length with half the gap to the next car, metres.
        public var pitch: Float { isCab ? 21.25 : 20.5 }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "kyushu883"

    /// How many cars its trains have: the AO sets' seven.
    public static let cars = 7

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: sonicBlue, navyAccent,
    /// roofSilver, grey, glass, dark, headlamp, taillamp, door, auxLamp.
    /// The studio matched each to an existing colour (the revision's
    /// README, 零件顏色對照): the Airport Express's blue
    /// (``Map3DPalette/mtrAirportBlue``) for the body and the doors, the
    /// Kyushu Shinkansen's navy (``Map3DPalette/kyushuNavy``), the MTR
    /// trains' roof silver, steel, the trains' glass, dark, the lamps, and
    /// the platform edge's yellow (``Map3DPalette/platformEdge``) for the
    /// amber lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrAirportBlue, Map3DPalette.kyushuNavy, Map3DPalette.mtrRoofSilver, Map3DPalette.steel,
        Map3DTrainStyle.glass, Map3DPalette.dark, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
        Map3DPalette.mtrAirportBlue, Map3DPalette.platformEdge,
    ]

    /// The palette index of the door panels: the body's blue again, kept
    /// as its own index in ``encoded`` so that a door's faces can be told
    /// from the wall's.
    static let doorIndex = 8

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night.
    static let glassIndex = 4

    /// A door of a car, on one of its side walls (``Map3DCarDoor``).
    public typealias Door = Map3DCarDoor

    /// `unit`'s doors, near or `far`, from its front to its back, the left
    /// wall's before the right's at each place, as the studio's
    /// `report.json` gives them (its GLB's nodes `…-door-left-1` to
    /// `…-door-right-2`, and their triangles): the cab car's crew door and
    /// its passenger door behind the cab, a middle car's door at each end.
    public static func doors(_ unit: Unit, far: Bool = false) -> [Door] {
        // The first triangle of each door node, left 1–2 then right 1–2,
        // and the end of the last.
        let firsts: [Int]
        switch (unit, far) {
        case (.cab, false): firsts = [3350, 3428, 3496, 3574, 3640]
        case (.cab, true): firsts = [1430, 1478, 1524, 1572, 1614]
        case (.middle, false): firsts = [1728, 1804, 1874, 1950, 2026]
        case (.middle, true): firsts = [750, 800, 844, 894, 944]
        case (.pantograph, false): firsts = [2228, 2304, 2374, 2450, 2526]
        case (.pantograph, true): firsts = [1018, 1068, 1112, 1162, 1212]
        }
        let places: [ClosedRange<Float>] = unit.isCab ? [7.03...7.746, -3.681 ... -2.733] : [8.576...9.537, -7.547 ... -6.573]
        return places.indices.flatMap { i in
            [Door(x: places[i], z: 1.102...2.981, crew: unit.isCab && i == 0, side: 1, wall: 1.2,
                  left: firsts[i]..<firsts[i + 1]),
             Door(x: places[i], z: 1.102...2.981, crew: unit.isCab && i == 0, side: -1, wall: 1.2,
                  right: firsts[i + 2]..<firsts[i + 3])]
        }
    }

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (seven cars)
    /// and its cars' triangles (944 to 3,640) and lengths.
    static let registration = Map3DTrainRegistration(
        id: "kyushu883",
        sets: [Map3DTrainSet.kyushu883(), .kyushu883(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR Kyushu 883 series", "JR 九州 883 系", .japan, cars: cars, fixed: true,
                                gauge: 1.067),
        ],
        triangles: 900...3_700, length: 20.4...21.3)
}

extension Map3DTrainSet {
    /// Decision 1152: the 883 series (``Map3DKyushu883``), each car its own
    /// length, always the AO sets' seven: the cab car, the pantograph
    /// cars second, fourth and sixth (one single-arm pantograph each), the
    /// middle cars between, the back half's cars turned round, and the cab
    /// car turned round at the back. The front's white lamps and the
    /// back's red ones lit (``litEnd(_:leading:)``); the amber lamps stay
    /// unlit lenses.
    static func kyushu883(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKyushu883.key
        return Map3DTrainSet(key: far ? key + "Far" : key, pantographCars: [1, 3, 5], ownLengths: true,
                             fixedCars: Map3DKyushu883.cars, far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKyushu883.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DKyushu883.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab), middle = model(.middle), pantograph = model(.pantograph)
            return Cars(head: litEnd(cab, leading: true), middle: middle, tail: litEnd(cab.turned, leading: false), single: nil,
                        pantograph: pantograph, middleBack: middle.turned, pantographBack: pantograph.turned)
        }
    }
}

extension Map3DKyushu883 {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyushu883Mesh.encoded }
}
