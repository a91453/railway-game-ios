import Foundation
import Map3DMeshData

/// Decision 1152: JR Kyushu's 883 series, the Sonic limited express's
/// older fleet between Hakata and Oita in its renewal blue, the owner's
/// old cars rebuilt by the local studio from photographs and written here
/// by `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
/// Decision 1324: the studio's second round (reviewed) in its place: the
/// nose's arched cover rising from behind the brow with its flared lips,
/// the shield in the nose's blue, the equipment boxes dark, and the cab's
/// glass its own material. A train of its own beside the 885 series
/// (``Map3DKyushu885``), which the game's Sonic already runs; it replaces
/// nothing.
///
/// The real cars' size: the cab car 21.25 m, the middle cars 20.50 m,
/// 2.90 m wide, the roof 3.68 m up (4.923 m over the raised pantograph),
/// on the 1,067 mm gauge. A deep blue body with a navy skirt band and
/// bumper lip, silver door frames and roof covers, the cab's white
/// headlamps and red tail lamps and two amber lamps low on the nose. No
/// company mark, lettering or number is drawn.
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
    /// roofSilver, grey, glass, dark, headlamp, taillamp, door, auxLamp,
    /// cab_glass. The studio matched each to an existing colour: the
    /// Airport Express's blue
    /// (``Map3DPalette/mtrAirportBlue``) for the body and the doors, the
    /// Kyushu Shinkansen's navy (``Map3DPalette/kyushuNavy``), the MTR
    /// trains' roof silver, steel, the trains' glass, dark, the lamps, and
    /// the platform edge's yellow (``Map3DPalette/platformEdge``) for the
    /// amber lamps, and the trains' glass again for the cab's (decision
    /// 1324): no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrAirportBlue, Map3DPalette.kyushuNavy, Map3DPalette.mtrRoofSilver, Map3DPalette.steel,
        Map3DTrainStyle.glass, Map3DPalette.dark, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
        Map3DPalette.mtrAirportBlue, Map3DPalette.platformEdge, Map3DTrainStyle.glass,
    ]

    /// The palette index of the door panels: the body's blue again, kept
    /// as its own index in ``encoded`` so that a door's faces can be told
    /// from the wall's.
    static let doorIndex = 8

    /// The palette index of the glass: the saloon's windows and its
    /// passenger doors' windows, lit at night.
    static let glassIndex = 4

    /// Decision 1324: the palette index of the cab's own glass: its
    /// windscreen, the driver's side windows and the crew doors' windows,
    /// glass by day and dark at night (``cabReach``).
    static let cabGlassIndex = 10

    /// Decision 1324: the cab car's glass from 7.0 m before its middle on
    /// is the cab's (the crew door's window starts 7.265 m out); the
    /// saloon's last window ends 6.475 m out.
    static let cabGlassFrom: Float = 7.0
    /// How far from a lamp end the night's lit windows stop
    /// (``Map3DTrainLights/cabReach(for:)``): the cab car's half length
    /// less ``cabGlassFrom``, 3.625 m, past the default 2.8 m, which
    /// would light the crew doors' windows.
    static let cabReach: Float = Unit.cab.pitch / 2 - cabGlassFrom

    /// A door of a car, on one of its side walls (``Map3DCarDoor``).
    public typealias Door = Map3DCarDoor

    /// `unit`'s doors, near or `far`, from its front to its back, the left
    /// wall's before the right's at each place, as the studio's
    /// report gives them (its GLB's nodes `…-door-left-1` to
    /// `…-door-right-2`, and their triangles): the cab car's crew door and
    /// its passenger door behind the cab, a middle car's door at each end.
    public static func doors(_ unit: Unit, far: Bool = false) -> [Door] {
        // The first triangle of each door node, left 1–2 then right 1–2,
        // and the end of the last.
        let firsts: [Int]
        switch (unit, far) {
        case (.cab, false): firsts = [5384, 5410, 5436, 5462, 5488]
        case (.cab, true): firsts = [2128, 2146, 2164, 2182, 2200]
        case (.middle, false): firsts = [3060, 3086, 3112, 3138, 3164]
        case (.middle, true): firsts = [1116, 1134, 1152, 1170, 1188]
        case (.pantograph, false): firsts = [3880, 3906, 3932, 3958, 3984]
        case (.pantograph, true): firsts = [1368, 1386, 1404, 1422, 1440]
        }
        let places: [ClosedRange<Float>] = unit.isCab ? [7.03...7.746, -3.681 ... -2.733] : [8.576...9.537, -7.547 ... -6.573]
        return places.indices.flatMap { i in
            [Door(x: places[i], z: 1.12...3.0, crew: unit.isCab && i == 0, side: 1, wall: 1.2,
                  left: firsts[i]..<firsts[i + 1]),
             Door(x: places[i], z: 1.12...3.0, crew: unit.isCab && i == 0, side: -1, wall: 1.2,
                  right: firsts[i + 2]..<firsts[i + 3])]
        }
    }

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex,
                                               cabGlass: cabGlassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (seven cars)
    /// and its cars' triangles (decision 1324: 1,188 to 5,488) and lengths.
    static let registration = Map3DTrainRegistration(
        id: "kyushu883",
        sets: [Map3DTrainSet.kyushu883(), .kyushu883(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR Kyushu 883 series", "JR 九州 883 系", .japan, cars: cars, fixed: true,
                                gauge: 1.067),
        ],
        triangles: 1_150...5_500, length: 20.4...21.3)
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
