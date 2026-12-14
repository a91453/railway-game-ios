import Foundation
import Map3DMeshData

/// Decision 1457 (HANSHIN-5700-INTEGRATE): Hanshin's 5700 series, the
/// "Jet Silver 5700", the Hanshin Main Line's local trains, four fixed
/// cars, made new by the local studio from photographs (revision 1) and
/// written here by `tools/train-models/glb_to_swift.py` (``encoded``,
/// millimetres).
///
/// The real cars' size: the cab cars 18.98 m and the middle cars 18.88 m
/// over their couplers, 2.75 m wide, on the 1,435 mm gauge, three doors a
/// side; two air conditioners on each roof (4.04 m). Car 2 (5800 M1) has a
/// single-arm pantograph at each end and car 3 (5800 M2) one at the end
/// facing car 2, raised to 4.65 m, their elbows towards the car's middle.
/// Unpainted stainless with full-height blue doors, a blue crown and
/// cheeks. No company mark, destination, lettering or number is drawn.
public enum Map3DHanshin5700 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 4, the 5700 Mc1 and Mc2 (4 turned round).
        case cab = "hanshin-5700-cab"
        /// Car 2, the 5800 M1, two pantographs.
        case middleTwoPantograph = "hanshin-5700-mid-2panto"
        /// Car 3, the 5800 M2, one pantograph at its +x end.
        case middleOnePantograph = "hanshin-5700-mid-1panto"

        public var isCab: Bool { self == .cab }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "hanshin5700"

    /// How many cars its trains have: the Main Line local's four.
    public static let cars = 4

    /// How far from each end its cab's windows are, metres
    /// (``Map3DTrainLights/cabReach(for:)``): the crew door's window ends
    /// 1.50 m from the coupler, and the single saloon window behind it
    /// begins 1.99 m from it, inside the 2.8 m every other train keeps
    /// dark; 1.75 m lights that window and keeps the cab's dark.
    public static let cabReach: Float = 1.75

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: silver, roof, steel, blue,
    /// mask, cab_glass, glass, charcoal, headlamp, taillamp. The studio
    /// matched each to an existing colour from its photographs (revision
    /// 1's README): the MTR trains' front and roof silver, steel, the
    /// tanks' blue for the doors and crown, dark for the mask and the
    /// cab's glass (not lit), the trains' glass, the MTR's charcoal and the
    /// game's two lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.steel, Map3DPalette.tankBlue,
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

    /// Decision 782: its set, near and far, its showcase row (four cars)
    /// and its cars' triangles (1,476 to 4,478) and lengths (18.88 and
    /// 18.98 m).
    static let registration = Map3DTrainRegistration(
        id: "hanshin5700",
        sets: [Map3DTrainSet.hanshin5700(), .hanshin5700(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Hanshin 5700 series", "阪神 5700 系", .japan, cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_400...4_600, length: 18.80...19.05)
}

extension Map3DTrainSet {
    /// Decision 1457: the 5700 series (``Map3DHanshin5700``), always its
    /// four cars whatever the train's count: the cab car leading, the
    /// two-pantograph M1 second, the one-pantograph M2 third (decision
    /// 541's ``cycleFromFront``) and the cab car turned round at the back.
    /// The front's white lamps and the back's red ones lit
    /// (``litEnd(_:leading:)``). Its three doors a side stand evenly about
    /// each car's middle, so the turned car 4's doors fall where car 1's
    /// do.
    static func hanshin5700(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DHanshin5700.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DHanshin5700.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DHanshin5700.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DHanshin5700.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middleOnePantograph),
                        tail: litEnd(cab.turned, leading: false), single: nil, pantograph: model(.middleTwoPantograph))
        }
    }
}

extension Map3DHanshin5700 {
    static var encoded: [String: String] { Map3DMeshData.Map3DHanshin5700Mesh.encoded }
}
