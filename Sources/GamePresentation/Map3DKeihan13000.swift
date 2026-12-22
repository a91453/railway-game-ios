import Foundation
import Map3DMeshData

/// Decision 1813: Keihan Electric Railway's 13000 series (20-bandai commuter
/// train), a fixed seven-car 3M4T formation on the 1,435 mm standard gauge
/// under DC 1,500 V overhead wire: Mc1 13000 cab leading (rear raised
/// PT-4805-A crossed-arm pantograph), T 13500, T 13700, M 13150 motor car
/// with raised PT-4805-A crossed-arm pantograph, T 13550, T 13750, and Mc2
/// 13050 cab turned round at the tail (18.900 + 5 × 18.700 + 18.900 =
/// 131.300 m over couplers, 2.792 m wide, 4.030 m over the two-section roof
/// air-conditioner shrouds and 4.550 m over the raised pantographs on cars 1,
/// 4 and 7). The same three car types also compose the 4-car branch-line
/// consist (`18.900 + 2 × 18.700 + 18.900 = 75.200 m`).
///
/// Every car wears the railway's commuter livery — deep green above, ivory
/// white below, separated by a bright lime waist belt that wraps around the
/// cab corners — with three 1.30 m double doors a side and twin vertical
/// saloon windows between doors. Each cab front carries curved green
/// shoulders framing a black dome and three-pane upper light box with two
/// horizontal LED headlamps, wrap-around corner windscreens, a U-shaped
/// smiling black mask with twin slanted amber/red half-moon marker strips,
/// a bowed full-width grey skirt, and a detailed tight-lock coupler. No
/// company mark, lettering, destination text, headmark, or car number is drawn.
public enum Map3DKeihan13000 {
    /// The three car types of the seven-car mainline formation (and four-car
    /// branch formation); cab faces +x before the tail cab turns round 180°.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 (Mc1 13000) and 7 (Mc2 13050, turned round): 18.900 m cab with rear pantograph.
        case cab = "keihan-13000-cab"
        /// Cars 2 (T 13500), 3 (T 13700), 5 (T 13550) and 6 (T 13750): 18.700 m ordinary trailer.
        case middle = "keihan-13000-mid"
        /// Car 4 (M 13150): 18.700 m intermediate motor car with raised PT-4805-A pantograph.
        case middlePantograph = "keihan-13000-mid-panto"

        public var isCab: Bool { self == .cab }
        public var hasPantograph: Bool { self == .cab || self == .middlePantograph }
        /// Length over couplers, metres.
        public var pitch: Float { isCab ? 18.900 : 18.700 }
        /// Top height above rail, metres: roof air-conditioner shroud or raised pantograph.
        public var height: Float { hasPantograph ? 4.550 : 4.030 }
    }

    public static let key = "keihan13000"
    /// Mainline 20-bandai 3M4T formation (131.300 m over couplers).
    public static let cars = 7
    /// Uji / Katano branch-line 3M1T formation built from the same three units (75.200 m).
    public static let branchCars = 4
    /// Unit sequence of the 7-car mainline formation (car 7 cab turns 180°).
    public static let formation7: [Unit] = [.cab, .middle, .middle, .middlePantograph, .middle, .middle, .cab]
    /// Unit sequence of the 4-car branch formation (car 4 cab turns 180°).
    public static let formation4: [Unit] = [.cab, .middlePantograph, .middle, .cab]

    /// From the +9.450 m coupler, the crew door window rear edge ends at
    /// 1.630 m (`x = 7.820 m`) and the first passenger saloon window begins at
    /// 2.250 m (`x = 7.200 m`).
    public static let cabReach: Float = 1.95

    /// In mesh order: keihanGreen, limeBelt, bodyWhite, acWhite, roofSilver,
    /// skirtGrey, maskBlack, charcoal, dark, rail, cab_glass, glass, headlamp,
    /// slashAmber, taillamp — every slot mapped to an existing palette colour
    /// (zero custom colours).
    static let meshPalette: [UInt32] = [
        Map3DPalette.bracketGreen, Map3DPalette.lime, Map3DPalette.shopAwnings[3], Map3DPalette.tileWhite,
        Map3DPalette.mtrRoofSilver, Map3DPalette.steel, Map3DPalette.tymetroMask, Map3DPalette.mtrCharcoal,
        Map3DPalette.dark, Map3DPalette.rail, Map3DTrainStyle.glass, Map3DTrainStyle.glass,
        Map3DPalette.tunnelLamp, Map3DPalette.amberHeadlightPool, Map3DPalette.lantern,
    ]

    /// Wrap-around corner windscreen, gangway window, upper light-box panes
    /// and crew door glass share ``Map3DTrainStyle/glass`` but stay dark at night.
    static let cabGlassIndex = 10

    /// Only saloon side windows and passenger-door glass light at night
    /// (40 panes on cab cars, 44 on intermediate cars; 300 across the 7-car set).
    static let glassIndex = 11

    /// Two upper headlamps (slot 12), twin amber marker arcs (slot 13) and red
    /// tail lamp arcs (slot 14), marked as lamp lenses on both cab cars so
    /// forward and reversed runs light symmetrically at night.
    static let lampIndices: Set<Int> = [12, 13, 14]

    static var encoded: [String: String] { Map3DMeshData.Map3DKeihan13000Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette,
                                            glass: glassIndex, lamps: lampIndices)
    }

    static let registration = Map3DTrainRegistration(
        id: "keihan13000",
        sets: [Map3DTrainSet.keihan13000(), .keihan13000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Keihan 13000 series", "京阪 13000 系", .japan,
                                cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_450...4_800, length: 18.65...18.95)
}

extension Map3DTrainSet {
    /// Decision 1813: always the seven-car 13000 series (20-bandai) commuter
    /// formation whatever count a service carries — car 1 cab with rear
    /// crossed-arm pantograph leading, cars 2 and 3 trailer middle cars, car 4
    /// motor car with raised pantograph, cars 5 and 6 trailer middle cars, and
    /// car 7 cab turned round at the tail.
    static func keihan13000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKeihan13000.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.middle, .middle, .pantograph, .middle, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DKeihan13000.cars,
                             far: far ? nil : key + "Far") {
            typealias Train = Map3DKeihan13000
            func car(_ unit: Train.Unit) -> Map3DModelPack.Model {
                Train.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab)
                        .model(named: unit.rawValue + (far ? "-far" : ""))
            }
            let cab = car(.cab)
            return Cars(head: cab, middle: car(.middle), tail: cab.turned, single: nil,
                        pantograph: car(.middlePantograph))
        }
    }
}
