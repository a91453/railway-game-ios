import Foundation
import Map3DMeshData

/// Decision 1453 (KYOTO-SUBWAY-20-INTEGRATE): the Kyoto Municipal
/// Subway's 20 series, the Karasuma Line's six fixed cars (4M2T), made new
/// by the local studio from photographs (revision 2, reviewed twice by
/// other AI families) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: 20.50 m over their couplers (a 20.00 m body),
/// 2.78 m wide, on the 1,435 mm gauge, four doors a side; two low air
/// conditioners on each roof (4.04 m); two single-arm pantographs on each
/// of cars 2 and 5, raised to 4.65 m, their elbows towards the car's
/// middle. Aluminium silver with green doors, eaves and cheeks. No company
/// mark, destination, lettering or number is drawn.
public enum Map3DKyotoSubway20 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 6 (6 turned round).
        case cab = "kyoto-subway-20-cab"
        /// Cars 3 and 4.
        case middle = "kyoto-subway-20-mid"
        /// Cars 2 and 5, two pantographs each.
        case middlePantograph = "kyoto-subway-20-mid-panto"

        public var isCab: Bool { self == .cab }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "kyotoSubway20"

    /// How many cars its trains have: the Karasuma Line's six.
    public static let cars = 6

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: silver, roof, steel,
    /// green, mask, cab_glass, glass, charcoal, headlamp, taillamp. The
    /// studio matched each to an existing colour from its photographs
    /// (revision 2's README): the MTR trains' front and roof silver,
    /// steel, the temples' teal for the green, dark for the mask and the
    /// cab's glass (not lit), the trains' glass, the MTR's charcoal and the
    /// game's two lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.steel, Map3DPalette.templeTeal,
        Map3DPalette.dark, Map3DPalette.dark, Map3DTrainStyle.glass, Map3DPalette.mtrCharcoal,
        Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night (the cab's glass, index 5, stays
    /// dark).
    static let glassIndex = 6

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (six cars)
    /// and its cars' triangles (1,488 to 4,214) and length (20.50 m).
    static let registration = Map3DTrainRegistration(
        id: "kyotoSubway20",
        sets: [Map3DTrainSet.kyotoSubway20(), .kyotoSubway20(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Kyoto Municipal Subway 20 series", "京都市營地下鐵 20 系", .japan, cars: cars, fixed: true,
                                gauge: 1.435),
        ],
        triangles: 1_450...4_300, length: 20.45...20.55)
}

extension Map3DTrainSet {
    /// Decision 1453: the 20 series (``Map3DKyotoSubway20``), always the
    /// Karasuma Line's six cars whatever the train's count: the cab car,
    /// the pantograph cars second and fifth, two middle cars between and
    /// the cab car turned round at the back. The front's white lamps and
    /// the back's red ones lit (``litEnd(_:leading:)``). Its four doors a
    /// side stand evenly about each car's middle, so the turned car 6's
    /// doors fall where car 1's do.
    static func kyotoSubway20(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKyotoSubway20.key
        return Map3DTrainSet(key: far ? key + "Far" : key, pantographCars: [1, 4], ownLengths: true,
                             fixedCars: Map3DKyotoSubway20.cars, far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKyotoSubway20.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DKyotoSubway20.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle), tail: litEnd(cab.turned, leading: false),
                        single: nil, pantograph: model(.middlePantograph))
        }
    }
}

extension Map3DKyotoSubway20 {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyotoSubway20Mesh.encoded }
}
