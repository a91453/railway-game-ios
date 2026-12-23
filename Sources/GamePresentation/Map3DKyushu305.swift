import Foundation
import Map3DMeshData

/// Decision 1843: JR Kyushu's 305 series DC 1,500 V commuter EMU for
/// Chikuhi Line and Fukuoka City Subway Airport (Kuko) Line through service
/// on the 1,067 mm narrow gauge, a fixed six-car formation: car 1 (`cab`,
/// 20.250 m), car 2 (`mid`, 20.000 m), car 3 (`panto`, 20.000 m with twin
/// single-arm pantographs), car 4 (`mid`, 20.000 m), car 5 (`panto`,
/// 20.000 m with twin single-arm pantographs), and car 6 (`cab` turned
/// round 180°, 20.250 m). Total length over couplers is 120.500 m, 2.800 m
/// wide, 4.050 m over the roof air-conditioners and 4.650 m over the raised
/// pantographs.
///
/// Built in aluminium with a bright white body, stark black cab mask around
/// the offset emergency gangway door for underground evacuation, four 1.30 m
/// double-leaf passenger doors per side (all recessed with dark window bands
/// and warm headlamps plus white auxiliary lamps and red tail lamps). No
/// company mark, logo, lettering, destination text, or fleet number is drawn.
public enum Map3DKyushu305 {
    /// The three car types of the six-car formation; car 6 (`cab`) turns round 180°.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 6 (car 6 turned round 180°): 20.250 m cab car with black front mask and emergency door.
        case cab = "jrkyushu-305-cab"
        /// Cars 2 and 4: 20.000 m intermediate trailer car.
        case middle = "jrkyushu-305-mid"
        /// Cars 3 and 5: 20.000 m intermediate motor car with twin single-arm pantographs.
        case pantograph = "jrkyushu-305-panto"

        public var isCab: Bool { self == .cab }
        public var hasPantograph: Bool { self == .pantograph }
        /// Length over couplers, metres.
        public var pitch: Float { isCab ? 20.250 : 20.000 }
        /// Top height above rail, metres: roof air-conditioners or raised twin pantographs.
        public var height: Float { hasPantograph ? 4.650 : 4.050 }
    }

    public static let key = "kyushu305"
    /// Fixed six-car through-running commuter formation (120.500 m over couplers).
    public static let cars = 6
    /// Unit sequence from car 1 to car 6 (pantograph distribution 0/0/2/0/2/0).
    public static let formation: [Unit] = [.cab, .middle, .pantograph, .middle, .pantograph, .cab]

    /// From the +10.125 m coupler face, the cab glazing ends by 0.815 m and
    /// the front passenger door glass begins at 2.420 m (`x = 7.705 m`), so
    /// the default 2.800 m reach would clip the front passenger door window.
    public static let cabReach: Float = 1.60

    /// In mesh order: body_white, face_black, roof, silver, steel, maskBlack,
    /// charcoal, dark, rail, cab_glass, glass, headlamp, aux_lamp, taillamp —
    /// every slot mapped to an existing palette colour (zero custom colours).
    static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite, Map3DPalette.tamatebakoBlack, Map3DPalette.mtrRoofSilver, Map3DPalette.mtrFrontSilver,
        Map3DPalette.steel, Map3DPalette.tymetroMask, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DPalette.rail, Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DPalette.tunnelLamp,
        Map3DPalette.tileWhite, Map3DPalette.lantern,
    ]

    /// Front windshield, emergency-door glass and crew door windows share
    /// ``Map3DTrainStyle/glass`` but stay dark at night.
    static let cabGlassIndex = 9

    /// Only saloon side windows and passenger-door panes light at night
    /// (36 panes on `cab`, 38 on `mid`, 38 on `panto`).
    static let glassIndex = 10

    /// Outer headlamps (slot 11), inner white auxiliary lamps (slot 12) and
    /// lower red tail lamps (slot 13) on both cab cars.
    static let lampIndices: Set<Int> = [11, 12, 13]

    static var encoded: [String: String] { Map3DMeshData.Map3DKyushu305Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette,
                                            glass: glassIndex, lamps: lampIndices)
    }

    static let registration = Map3DTrainRegistration(
        id: "kyushu305",
        sets: [Map3DTrainSet.kyushu305(), .kyushu305(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR Kyushu 305 series", "JR 九州 305 系", .japan,
                                cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_300...4_700, length: 19.90...20.35)
}

extension Map3DTrainSet {
    /// Decision 1843: always the six-car JR Kyushu 305 series commuter
    /// formation whatever count a service carries — car 1 (`cab`) leading,
    /// alternating trailer (`mid`) and twin-pantograph motor (`panto`) cars
    /// in positions 2–5 (`[mid, panto, mid, panto]`), and car 6 (`cab` turned
    /// round 180°) at the tail.
    static func kyushu305(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKyushu305.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.middle, .pantograph], cycleFromFront: true,
                             ownLengths: true, fixedCars: Map3DKyushu305.cars,
                             far: far ? nil : key + "Far") {
            typealias Train = Map3DKyushu305
            func car(_ unit: Train.Unit) -> Map3DModelPack.Model {
                Train.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab)
                        .model(named: unit.rawValue + (far ? "-far" : ""))
            }
            let cab = car(.cab)
            return Cars(head: cab, middle: car(.middle), tail: cab.turned, single: nil,
                        pantograph: car(.pantograph))
        }
    }
}
