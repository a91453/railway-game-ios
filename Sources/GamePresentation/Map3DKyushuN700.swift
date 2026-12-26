import Foundation
import Map3DMeshData

/// Decision 2276: the Kyushu Shinkansen's N700 series 7000 and 8000 (the
/// through trains "Mizuho" and "Sakura"), the author's studio's cars,
/// shaped after photographs of the real train and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``). They take the place
/// of the owner's old cars (decision 977) and keep their measures: the cab
/// car 27.35 m and the others 25 m from joint to joint, 3.36 m wide, 3.60 m
/// to the roof, on the 1,435 mm gauge; fourteen windows a side on the cab
/// car and twenty on the others, some 1.04 m apart as the seats are; the
/// bogies 17.5 m apart, each in the middle of its opening in the skirts;
/// between two cars a full-width gangway hood in the real train's beige,
/// its mouth a shallow V so that two cars on a curve do not touch.
///
/// The nose is one curved surface with a hollow between its middle and its
/// shoulders, the windscreen wraps round it, and the lamps lie in slots cut
/// into it; the windows are cut 84 mm into the wall; the second and the
/// seventh car have a low-noise pantograph between two screens; and a
/// lighter far set is drawn from 500 m out (``farKey``). The colours are
/// decision 977's: a pale white-blue body to the skirts' foot, and under
/// the windows a navy line with a thin gold line along each edge. No
/// company mark, lettering or number is drawn.
public enum Map3DKyushuN700 {
    /// The cars the game draws: the cab car, the middle car and the middle
    /// car under the pantograph.
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "kyushu-n700-cab"
        case middle = "kyushu-n700-middle"
        case pantograph = "kyushu-n700-pantograph"

        public var isCab: Bool { self == .cab }
        public var pitch: Float { isCab ? 27.35 : 25 }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "kyushuN700"

    /// The key of its far set, the lighter cars drawn from 500 m out.
    static let farKey = key + "Far"

    /// How many cars its trains have.
    public static let cars = 8

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: paleBlue, navy, gold, glass,
    /// cab_glass, headlamp, taillamp, hood, steel, tankSteel, rail, slate,
    /// darkSteel, dark, ground. The first three are the real train's
    /// (``Map3DPalette/kyushuWhiteBlue``); the windscreen is the glass
    /// again, kept apart because it is not lit at night; the hoods are the
    /// real train's beige (the palette's nearest, the MTR's cream); steel
    /// draws the doors' seams, and the rest are the bogies, the floor and
    /// what stands on the roof. No new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.kyushuWhiteBlue, Map3DPalette.kyushuNavy, Map3DPalette.kyushuGold,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
        Map3DPalette.mtrCream, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.rail,
        Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.dark, Map3DPalette.ground,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night and mirrors the sky in.
    static let glassIndex = 3

    /// The palette index of the windscreen: glass by day, never lit.
    static let cabGlassIndex = 4

    /// How far from a lamp end the night's lit windows stop
    /// (``Map3DTrainLights/cabReach(for:)``): between the crew door's
    /// window, which stays dark, and the front passenger door's, which is lit.
    static let cabReach: Float = 8.95

    /// SPLIT-HOTSPOTS-2: the doors every ported car shares (``Map3DCarDoor``).
    public typealias Door = Map3DCarDoor

    /// `unit`'s doors, each a node of its own in the mesh, on one wall
    /// (``Map3DTrainDoorTable``): the right wall's from the back to the
    /// front, then the left's.
    public static func doors(_ unit: Unit) -> [Door] {
        Map3DTrainDoorTable.doors[unit.rawValue] ?? []
    }

    /// `unit`'s car, its cab (if it has one) at +x; `far`, its lighter
    /// model. `nil` if its mesh does not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex, cabGlass: cabGlassIndex)
    }
}

extension Map3DPalette {
    /// Decision 977: the Kyushu Shinkansen N700's livery, measured on a
    /// photograph of the real car in soft light (the body, the line and
    /// its gold edges on the same picture, scaled together so the body is
    /// a bright white-blue): the body's 白藍, far paler than the colour
    /// of that name in a colour chart (#C1E4E9), the line's 濃藍 and its
    /// gold. Registered by the owner's word (2026-11-25).
    public static let kyushuWhiteBlue = Map3DColor.rgb(0xD8E5EB)
    public static let kyushuNavy = Map3DColor.rgb(0x214168)
    public static let kyushuGold = Map3DColor.rgb(0x897455)
}

extension Map3DKyushuN700 {
    /// Decision 782: its sets, near and far, its showcase row (eight cars)
    /// and its cars' triangles (6,174 the cab car, 3,648 the middle car,
    /// 3,986 the car under the pantograph; the far ones 2,738, 1,496 and
    /// 1,660) and lengths.
    static let registration = Map3DTrainRegistration(
        id: "kyushuN700",
        sets: [Map3DTrainSet.kyushuN700(), Map3DTrainSet.kyushuN700(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Kyushu Shinkansen N700 series", "九州新幹線 N700 系", .japan, cars: cars, fixed: true,
                                gauge: 1.435),
        ],
        triangles: 1_490...6_200, length: 24.9...27.4)
}

extension Map3DTrainSet {
    /// The N700 (``Map3DKyushuN700``), each car its own length: the cab
    /// car, the car under the pantograph, four middle cars, the pantograph
    /// car and the cab car again, the back four turned round, so that the
    /// two pantographs mirror each other. The ends' lamp lenses lit.
    static func kyushuN700(far: Bool = false) -> Map3DTrainSet {
        Map3DTrainSet(key: far ? Map3DKyushuN700.farKey : Map3DKyushuN700.key, pantographCars: [1, 6], ownLengths: true,
                      fixedCars: Map3DKyushuN700.cars, far: far ? nil : Map3DKyushuN700.farKey) {
            func model(_ unit: Map3DKyushuN700.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DKyushuN700.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab), middle = model(.middle), pantograph = model(.pantograph)
            return Cars(head: litLenses(cab, front: true), middle: middle, tail: litLenses(cab.turned, front: false), single: nil,
                        pantograph: pantograph, middleBack: middle.turned, pantographBack: pantograph.turned)
        }
    }
}

extension Map3DKyushuN700 {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyushuN700Mesh.encoded }
}
