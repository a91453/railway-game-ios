import Foundation
import Map3DMeshData

/// Decision 1810: Keihan Electric Railway's 3000 series (2nd-gen, "Comfort
/// Saloon"), a fixed eight-car formation on the 1,435 mm standard gauge under
/// DC 1,500 V overhead wire in its post-October 2025 double Premium Car layout:
/// Mc1 3000 cab leading, T 3500, T 3600, M 3100 motor car with raised
/// single-arm pantograph, T 3950 Premium Car, T 3850 Premium Car turned round
/// so the two gold-framed doors face each other, T 3550, and Mc2 3050 cab
/// turned round at the tail (18.900 + 6 × 18.700 + 18.900 = 150.000 m over
/// couplers, 2.782 m wide, 4.030 m over the roof air-conditioner shrouds and
/// 4.500 m over the raised single-arm pantographs on cars 1, 4 and 8).
///
/// Ordinary cars wear the railway's blue-over-white livery separated by a
/// silver waist belt with three 1.30 m double doors a side; the twin Premium
/// Cars wear full blue with upper and lower gold lines and one offset 1.24 m
/// gold-framed double door a side. Each cab front carries a curved blue crown,
/// three horizontal round LED headlamps, black central gangway mask, curved
/// corner windscreen, twin slanted amber crescent strips ("Dynamic Slash
/// Moon"), and a full-width grey skirt. No company mark, dove emblem,
/// lettering, destination text, or car number is drawn.
public enum Map3DKeihan3000 {
    /// The four car types of the eight-car formation; cab faces +x and the
    /// Premium Car's gold-framed door sits toward -x before cars 6 and 8 turn
    /// round 180 degrees.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 (Mc1 3000) and 8 (Mc2 3050, turned round): 18.900 m cab with rear pantograph.
        case cab = "keihan-3000-cab"
        /// Cars 2 (T 3500), 3 (T 3600) and 7 (T 3550): 18.700 m ordinary trailer.
        case middle = "keihan-3000-mid"
        /// Car 4 (M 3100): 18.700 m intermediate motor car with raised single-arm pantograph.
        case middlePantograph = "keihan-3000-mid-panto"
        /// Cars 5 (T 3950) and 6 (T 3850, turned round): 18.700 m Premium Car.
        case premium = "keihan-3000-prem"

        public var isCab: Bool { self == .cab }
        public var hasPantograph: Bool { self == .cab || self == .middlePantograph }
        /// Length over couplers, metres.
        public var pitch: Float { isCab ? 18.900 : 18.700 }
        /// Top height above rail, metres: streamlined roof shroud or raised pantograph.
        public var height: Float { hasPantograph ? 4.500 : 4.030 }
    }

    public static let key = "keihan3000"
    public static let cars = 8

    /// From the +9.450 m coupler, the crew door window rear edge ends at
    /// 1.550 m and the first passenger saloon window begins at 2.407 m.
    public static let cabReach: Float = 1.95

    /// In mesh order: elegantBlue, bodyWhite, silverBelt, doorSilver,
    /// skirtGrey, premGold, maskBlack, charcoal, dark, rail, cab_glass, glass,
    /// headlamp, slashAmber, taillamp — every slot mapped to an existing
    /// palette colour (zero custom colours).
    static let meshPalette: [UInt32] = [
        Map3DPalette.emu800Navy, Map3DPalette.tileWhite, Map3DPalette.mtrRoofSilver, Map3DPalette.mtrSilver,
        Map3DPalette.steel, Map3DPalette.slatGold, Map3DPalette.tymetroMask, Map3DPalette.mtrCharcoal,
        Map3DPalette.dark, Map3DPalette.rail, Map3DTrainStyle.glass, Map3DTrainStyle.glass,
        Map3DPalette.tunnelLamp, Map3DPalette.amberHeadlightPool, Map3DPalette.lantern,
    ]

    /// Curved front windscreen, gangway window, upper display recesses and crew
    /// door glass share ``Map3DTrainStyle/glass`` but stay dark at night.
    static let cabGlassIndex = 10

    /// Only saloon side windows and passenger-door glass light at night
    /// (34 panes on cab cars, 36 on ordinary middle cars, 40 on Premium Cars).
    static let glassIndex = 11

    /// Front headlamps (slot 12), twin amber crescent strips (slot 13) and red
    /// tail lamps (slot 14), marked as lamp lenses on both cab cars so forward
    /// and reversed runs light symmetrically at night.
    static let lampIndices: Set<Int> = [12, 13, 14]

    static var encoded: [String: String] { Map3DMeshData.Map3DKeihan3000Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette,
                                            glass: glassIndex, lamps: lampIndices)
    }

    static let registration = Map3DTrainRegistration(
        id: "keihan3000",
        sets: [Map3DTrainSet.keihan3000(), .keihan3000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Keihan 3000 series", "京阪 3000 系", .japan,
                                cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_300...5_100, length: 18.65...18.95)
}

extension Map3DTrainSet {
    /// Decision 1810: always the eight-car 3000 series double Premium Car
    /// formation whatever count a service carries — car 1 cab with rear
    /// pantograph leading, cars 2 and 3 ordinary middle cars, car 4 with
    /// raised single-arm pantograph, car 5 Premium Car (``Cars/centre``) and
    /// car 6 Premium Car turned round (``Cars/fourth``) so their gold doors
    /// face each other, car 7 ordinary middle car, and car 8 cab turned round
    /// at the tail.
    static func keihan3000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKeihan3000.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.middle, .middle, .pantograph, .centre, .fourth, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DKeihan3000.cars,
                             far: far ? nil : key + "Far") {
            typealias Train = Map3DKeihan3000
            func car(_ unit: Train.Unit) -> Map3DModelPack.Model {
                Train.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab)
                        .model(named: unit.rawValue + (far ? "-far" : ""))
            }
            let cab = car(.cab), prem = car(.premium)
            return Cars(head: cab, middle: car(.middle), tail: cab.turned, single: nil,
                        pantograph: car(.middlePantograph), centre: prem, fourth: prem.turned)
        }
    }
}
