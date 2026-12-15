import Foundation
import Map3DMeshData

/// Decision 1461 (NANKAI-8300-INTEGRATE): Nankai's 8300 series, the
/// Nankai Main Line's commuter trains, four fixed cars, made new by the
/// local studio from photographs (revision 2) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: the cab cars 20.765 m and the middle cars 20.665 m
/// over their couplers (20.10 m and 20.00 m bodies), 2.83 m wide, on the
/// 1,067 mm gauge, four doors a side; two air conditioners on each roof
/// (4.05 m). The cab cars (8300 Mc1, 8400 Mc2) each have one single-arm
/// pantograph at the end away from the cab, raised to 4.65 m, its elbow
/// towards the cab; the middle cars (8600 T1, 8650 T2) have none.
/// Unpainted stainless with the blue and orange bands above the windows,
/// below them and down the cheeks. No company mark, destination,
/// lettering or number is drawn.
public enum Map3DNankai8300 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 4, the 8300 Mc1 and the 8400 Mc2 (4 turned round),
        /// each with its pantograph at the end away from the cab.
        case cab = "nankai-8300-cab"
        /// Cars 2 and 3, the 8600 T1 and the 8650 T2.
        case middle = "nankai-8300-mid"

        public var isCab: Bool { self == .cab }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "nankai8300"

    /// How many cars its trains have: the Main Line local's four.
    public static let cars = 4

    /// How far from each end its cab's windows are, metres
    /// (``Map3DTrainLights/cabReach(for:)``): the crew door's window ends
    /// 1.55 m from the coupler, and the first passenger door's glass
    /// begins 2.66 m from it, inside the 2.8 m every other train keeps
    /// dark; 2.3 m lights that door as the others while the cab's glass
    /// (its own dark material) stays dark.
    public static let cabReach: Float = 2.3

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: silver, roof, steel,
    /// nankai_blue, nankai_orange, mask, cab_glass, glass, charcoal,
    /// headlamp, taillamp. The studio matched each to an existing colour
    /// from its photographs (revision 2's README): the MTR trains' front
    /// and roof silver, steel, the EMU800's navy for the blue bands, the
    /// TEMU1000's orange for the orange bands (not a lamp's colour, so the
    /// bands never light), dark for the mask and the cab's glass (not
    /// lit), the trains' glass, the MTR's charcoal and the game's two
    /// lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.steel, Map3DPalette.emu800Navy,
        Map3DPalette.temu1000Orange, Map3DPalette.dark, Map3DPalette.dark, Map3DTrainStyle.glass,
        Map3DPalette.mtrCharcoal, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night (the cab's glass, index 6, stays
    /// dark).
    static let glassIndex = 7

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (four cars)
    /// and its cars' triangles (1,316 to 4,668) and lengths (20.665 and
    /// 20.765 m).
    static let registration = Map3DTrainRegistration(
        id: "nankai8300",
        sets: [Map3DTrainSet.nankai8300(), .nankai8300(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Nankai 8300 series", "南海 8300 系", .japan, cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_300...4_700, length: 20.60...20.80)
}

extension Map3DTrainSet {
    /// Decision 1461: the 8300 series (``Map3DNankai8300``), always its
    /// four cars whatever the train's count: the cab car leading, the two
    /// middle cars and the cab car turned round at the back, 82.86 m; the
    /// cab cars' pantographs stand at their inner ends, next to cars 2 and
    /// 3. The front's white lamps and the back's red ones lit
    /// (``litEnd(_:leading:)``). Its four doors a side stand evenly about
    /// each car's middle, so the turned car 4's doors fall where car 1's
    /// do.
    static func nankai8300(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DNankai8300.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true,
                             fixedCars: Map3DNankai8300.cars, far: far ? nil : key + "Far") {
            func model(_ unit: Map3DNankai8300.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DNankai8300.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle), tail: litEnd(cab.turned, leading: false),
                        single: nil)
        }
    }
}

extension Map3DNankai8300 {
    static var encoded: [String: String] { Map3DMeshData.Map3DNankai8300Mesh.encoded }
}
