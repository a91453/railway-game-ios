import Foundation
import Map3DMeshData

/// Decision 1843: Tokaido and Sanyo Shinkansen N700A (N700-1000/4000 series),
/// a fixed 16-car high-speed formation on the 1,435 mm standard gauge under
/// AC 25 kV 60 Hz overhead wire: car 1 (`n700a-cab`, 27.350 m Aero
/// Double-Wing nose with one rear passenger door per side and 13 saloon
/// windows), intermediate saloon cars (`n700a-mid`, 25.000 m, two doors per
/// side and 19 saloon windows), and pantograph cars 5 and 12
/// (`n700a-mid-panto`, 25.000 m, 4.520 m over the single-arm pantograph with
/// insulator shields and roof acoustic shrouds, cars 9–16 turned round 180°).
/// Total formation length over couplers is 27.350 + 14 × 25.000 + 27.350 =
/// 404.700 m, 3.360 m wide and 3.670 m over the roof.
///
/// The warm white body wears the wider upper and narrower lower Shinkansen
/// blue stripes beneath the window belt, metallic grey underbody skirts,
/// full-width inter-car diaphragms, curved cockpit canopy glazing that stays
/// dark at night (`cab_glass`), and twin nose headlamp/taillamp clusters. No
/// company mark, logo, lettering, destination text, or car number is drawn.
public enum Map3DN700A {
    /// The three car types of the 16-car formation; cars 9–16 turn round 180°.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 16 (car 16 turned round 180°): 27.350 m streamlined Aero Double-Wing cab car.
        case cab = "n700a-cab"
        /// Cars 2–4, 6–11 and 13–15 (cars 9–11 and 13–15 turned round 180°): 25.000 m intermediate saloon car.
        case middle = "n700a-mid"
        /// Cars 5 and 12 (car 12 turned round 180°): 25.000 m pantograph car with acoustic shields.
        case pantograph = "n700a-mid-panto"

        public var isCab: Bool { self == .cab }
        public var hasPantograph: Bool { self == .pantograph }
        /// Length over couplers, metres.
        public var pitch: Float { isCab ? 27.350 : 25.000 }
        /// Top height above rail, metres: roof or raised single-arm pantograph.
        public var height: Float { hasPantograph ? 4.520 : 3.670 }
    }

    /// The key of its set (``Map3DTrainSet``), matching ``ShinkansenFleetDepotSpec``.
    public static let key = "n700a"
    /// Fixed 16-car Tokaido / Sanyo Shinkansen formation (404.700 m over couplers).
    public static let cars = 16
    /// Zero-based indices of the two pantograph cars (cars 5 and 12 of 16).
    public static let pantographCars: Set<Int> = [4, 11]

    /// In mesh order: bodyWhite, shinkansenBlue, skirtGrey, roofSilver,
    /// doorSilver, maskBlack, charcoal, dark, rail, cab_glass, glass,
    /// headlamp, taillamp — every slot mapped to an existing palette colour
    /// (zero custom colours).
    static let meshPalette: [UInt32] = [
        Map3DTrainShapeRefresh.highSpeedBodyColor, Map3DPalette.shinkansenBlue, Map3DPalette.steel,
        Map3DPalette.mtrRoofSilver, Map3DPalette.mtrSilver, Map3DPalette.tymetroMask, Map3DPalette.mtrCharcoal,
        Map3DPalette.dark, Map3DPalette.rail, Map3DTrainStyle.glass, Map3DTrainStyle.glass,
        Map3DPalette.tunnelLamp, Map3DPalette.lantern,
    ]

    /// Curved cockpit windshield glass shares ``Map3DTrainStyle/glass`` but
    /// stays dark at night.
    static let cabGlassIndex = 9

    /// Only saloon side windows and passenger-door glass light at night (56
    /// panes on `cab`, 80 on `mid`, 80 on `mid-panto`).
    static let glassIndex = 10

    /// Nose headlamps (slot 11) and red tail lamps (slot 12) on the cab cars.
    static let lampIndices: Set<Int> = [11, 12]

    static var encoded: [String: String] { Map3DMeshData.Map3DN700AMesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette,
                                            glass: glassIndex, lamps: lampIndices)
    }

    static let registration = Map3DTrainRegistration(
        id: "n700a",
        sets: [Map3DTrainSet.n700a(), .n700a(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "N700A", "N700A", .highSpeed,
                                cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_300...4_200, length: 24.90...27.45)
}

extension Map3DTrainSet {
    /// Decision 1843: always the 16-car N700A Tokaido / Sanyo Shinkansen
    /// formation (404.700 m) whatever count a service carries — cab car 1
    /// leading, pantograph cars at positions 5 and 12 (`[4, 11]`), and the
    /// rear half (cars 9–16) turned round 180° so the two pantograph shields
    /// face symmetrically.
    static func n700a(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DN700A.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             pantographCars: Map3DN700A.pantographCars, ownLengths: true,
                             fixedCars: Map3DN700A.cars, far: far ? nil : key + "Far") {
            typealias Train = Map3DN700A
            func car(_ unit: Train.Unit) -> Map3DModelPack.Model {
                Train.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab)
                        .model(named: unit.rawValue + (far ? "-far" : ""))
            }
            let cab = car(.cab), middle = car(.middle), pantograph = car(.pantograph)
            return Cars(head: cab, middle: middle, tail: cab.turned, single: nil,
                        pantograph: pantograph, middleBack: middle.turned, pantographBack: pantograph.turned)
        }
    }
}
