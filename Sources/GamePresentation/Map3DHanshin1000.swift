import Foundation
import Map3DMeshData

/// Decision 1291 (KANSAI-6-TRAINS-INTEGRATE): Hanshin's 1000 series in
/// its 2025 "Re Vermilion" livery, the Hanshin Main Line's stainless
/// cars, the owner's old cars rebuilt to the real car's size and
/// repainted from photographs by the local studio (the private assets
/// repository's
/// `game-art-previews/docs/art/jp-train-hanshin-1000-2026-12/revision-3`,
/// its `tools/build.py`; reviewed twice after the owner sent the second
/// round back, decision 1282) and written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``, millimetres).
///
/// The real cars' size: the cab cars 18.98 m and the others 18.88 m over
/// their couplers, 2.80 m wide, on the 1,435 mm gauge, single-arm
/// pantographs on the motor cars (two on the two-car set's Mc). Unpainted
/// stainless with vermilion doors, door headers and cab frame, five thin
/// white stripes; a black mask with white headlamps above and dark red
/// tail lamps below. No company mark, lettering or number is drawn.
///
/// The vermilion is the tail lamps' red of every other train
/// (``Map3DPalette/lantern``), so its own tail lamps are a darker red
/// (``Map3DPalette/nagasakiRed``) and its lamps are lit by their material
/// (``lampIndices``), and the game takes this train's lit faces alone for
/// its lamps (``Map3DTrainLights/marksOwnLamps(_:)``): the doors and the
/// cab frame never light at night (decision 1282's note).
public enum Map3DHanshin1000 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// The Tc 1201 and 1251, the six-car set's cab cars, and the
        /// two-car set's other cab car.
        case cab = "hanshin-1000-cab"
        /// The Mc 1600, the two-car set's cab car, its two pantographs.
        case cabPantograph = "hanshin-1000-cab-panto"
        /// The T 1301.
        case middle = "hanshin-1000-mid"
        /// The M 1001, 1101 and 1051, a pantograph each.
        case middlePantograph = "hanshin-1000-mid-panto"

        public var isCab: Bool { self == .cab || self == .cabPantograph }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "hanshin1000"

    /// How many cars its trains have: a six-car set and a two-car set
    /// coupled, as its rapid expresses run.
    public static let cars = 8

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: vermilion, door,
    /// bodySteel, roofSilver, stripeWhite, steel, dark, glass, headlamp,
    /// taillamp. The studio matched each to an existing colour from its
    /// photographs (revision 3's README): the lamps' red for the vermilion
    /// and the doors, the tanks' pale steel for the stainless, the MTR's
    /// roof silver, white tile, steel, dark, the trains' glass, the
    /// headlamp's white and the Nagasaki tram's darker red for the tail
    /// lamps: no new colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.lantern, Map3DPalette.lantern, Map3DPalette.tankSteel, Map3DPalette.mtrRoofSilver,
        Map3DPalette.tileWhite, Map3DPalette.steel, Map3DPalette.dark, Map3DTrainStyle.glass,
        Map3DTrainStyle.headlamp, Map3DPalette.nagasakiRed,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night.
    static let glassIndex = 7
    /// The palette indices of the vermilion (``vermilionIndices``: its
    /// frames and its doors) and of the lamp lenses, headlamp and tail lamp
    /// (``lampIndices``), lit face by face.
    static let vermilionIndices: Set<Int> = [0, 1]
    static let lampIndices: Set<Int> = [8, 9]

    /// `unit`'s car, its cab (if it has one) at +x, its lamp lenses lit;
    /// `far`, the light version drawn from 500 m out (decision 420). `nil`
    /// if its mesh does not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex, lamps: lampIndices)
    }

    /// Decision 782: its set, near and far, its showcase row (eight cars)
    /// and its cars' triangles (1,412 to 4,466) and lengths (18.88 and
    /// 18.98 m).
    static let registration = Map3DTrainRegistration(
        id: "hanshin1000",
        sets: [Map3DTrainSet.hanshin1000(), .hanshin1000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Hanshin 1000 series", "阪神 1000 系", .japan, cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_400...4_500, length: 18.85...19.0)
}

extension Map3DTrainSet {
    /// Decision 1291: the 1000 series (``Map3DHanshin1000``), always a
    /// two-car set coupled to a six-car set whatever the train's count:
    /// the two-car set's cab car leading, its Mc turned round behind it
    /// (``Cars/centre``), nose to nose with the six-car set's cab car
    /// (``Cars/fourth``), then the six-car set's M, T, M, M and its other
    /// cab car turned round at the back (decision 541's
    /// ``cycleFromFront``). Its lamps lit by material, not by colour (the
    /// vermilion is the other trains' tail lamps' red).
    static func hanshin1000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DHanshin1000.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.centre, .fourth, .pantograph, .middle, .pantograph, .pantograph],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DHanshin1000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DHanshin1000.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DHanshin1000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: model(.cab), middle: model(.middle), tail: model(.cab).turned, single: nil,
                        pantograph: model(.middlePantograph), centre: model(.cabPantograph).turned, fourth: model(.cab))
        }
    }
}

extension Map3DHanshin1000 {
    static var encoded: [String: String] { Map3DMeshData.Map3DHanshin1000Mesh.encoded }
}
