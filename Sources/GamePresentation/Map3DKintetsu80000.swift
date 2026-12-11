import Foundation
import Map3DMeshData

/// Decision 1294 (KANSAI-4-FLAGSHIP-TRAINS-INTEGRATE): Kintetsu's 80000
/// series "Hinotori", the Osaka Namba to Kintetsu Nagoya limited express
/// in its six-car sets, the owner's old cars rebuilt to the real car's
/// size and repainted from photographs by the local studio (the private
/// assets repository's
/// `game-art-previews/docs/art/jp-train-kintetsu-80000-2026-12/revision-1`,
/// its `tools/build.py`; reviewed twice) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: the cab cars 21.60 m and the others 20.50 m over
/// their couplers, 2.80 m wide, on the 1,435 mm gauge, the cab cars'
/// raised premium floor, single-arm pantographs on cars 2, 4 and 5 (car
/// 5's facing car 4's). Metallic red with a gold line under the windows
/// and the fine maroon stripes. No company mark, bird emblem, lettering,
/// destination or number is drawn.
public enum Map3DKintetsu80000 {
    /// The cars the game draws, each with its cab (if it has one) at +x;
    /// a middle car's +x end the end towards car 1.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 6 (car 6 turned round at the back), the premium cars.
        case cab = "kintetsu-80000-cab"
        /// Car 3.
        case middle = "kintetsu-80000-mid"
        /// Cars 2 and 4, the pantograph at the end away from car 1.
        case middlePantograph = "kintetsu-80000-mid-panto"
        /// Car 5, its pantograph at the end towards car 1.
        case middlePantographFront = "kintetsu-80000-mid-panto-front"

        public var isCab: Bool { self == .cab }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "kintetsu80000"

    /// How many cars its trains have: the six-car set.
    public static let cars = 6

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodyRed, fadeMaroon,
    /// goldStripe, roofDark, bogieGrey, insulator, steel, dark, glass,
    /// headlamp, taillamp. The studio matched each to an existing colour
    /// from its photographs (its README): the trains' red, Hankyu's
    /// maroon, gold, the commercial kit's dark roof, the roof slate, white
    /// tile for the insulators, steel, dark, the trains' glass and the
    /// game's two lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.trainRed, Map3DPalette.hankyuMaroon, Map3DPalette.gold, Map3DPalette.commDarkRoof,
        Map3DPalette.roofSlate, Map3DPalette.tileWhite, Map3DPalette.steel, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night.
    static let glassIndex = 8

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (six cars)
    /// and its cars' triangles (1,008 to 3,900) and lengths (20.50 and
    /// 21.60 m).
    static let registration = Map3DTrainRegistration(
        id: "kintetsu80000",
        sets: [Map3DTrainSet.kintetsu80000(), .kintetsu80000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Kintetsu 80000 series Hinotori", "近鐵 80000 系「火之鳥」", .japan, cars: cars, fixed: true,
                                gauge: 1.435),
        ],
        triangles: 950...3_950, length: 20.45...21.65)
}

extension Map3DTrainSet {
    /// Decision 1294: the 80000 series (``Map3DKintetsu80000``), always
    /// its six cars whatever the train's count: car 1 leading, car 2 with
    /// its pantograph, car 3, car 4 with its pantograph, car 5 with its
    /// pantograph facing car 4's (``Cars/centre``), and car 6 turned round
    /// at the back (decision 541's ``cycleFromFront``). The front's white
    /// lamps and the back's red ones lit (``litEnd(_:leading:)``). Not yet
    /// on a line: Kintetsu's lines are not on sale.
    static func kintetsu80000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKintetsu80000.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph, .middle, .pantograph, .centre],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DKintetsu80000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKintetsu80000.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DKintetsu80000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle), tail: litEnd(cab.turned, leading: false),
                        single: nil, pantograph: model(.middlePantograph), centre: model(.middlePantographFront))
        }
    }
}

extension Map3DKintetsu80000 {
    static var encoded: [String: String] { Map3DMeshData.Map3DKintetsu80000Mesh.encoded }
}
