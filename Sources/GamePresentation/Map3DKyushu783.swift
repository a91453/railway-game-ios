import Foundation
import Map3DMeshData

/// Decision 1793: JR Kyushu's 783 series "Hyper Saloon" (ハイパーサルーン),
/// the railway's first in-house AC limited express EMU in its standard brushed
/// silver four-colour-block renewal livery: a fixed four-car formation on the
/// 1,067 mm narrow gauge under AC 20 kV 60 Hz overhead wire (KuMoHa 783 cab A,
/// MoHa 783 motor car with raised AC pantograph, SaHa 783 trailer, and
/// KuRoHa 782 half-Green cab B turned round at the tail; 21.050 + 20.000 +
/// 20.000 + 21.050 = 82.100 m over couplers, 2.950 m wide, 3.950 m over the
/// air-conditioner shrouds and 4.330 m over the raised pantograph).
///
/// Each car features a single centre passenger door per side dividing the
/// interior into A and B saloons, crisp black/blue/red/green blocks below the
/// saloon windows, slanted green/red/blue nose stripes, vertical tri-colour
/// gangway-end accents, wrap-around three-pane panoramic front cab glass with
/// thin dark pillars, recessed upper headlamp/taillamp clusters plus twin lower
/// round fog lamps on the silver bumper flange, and narrow-gauge fishbelly
/// bogies. No company mark, lettering, emblem, clover symbol, or destination
/// text is drawn.
public enum Map3DKyushu783 {
    /// The four cars of the formation; both cab cars face +x before cab B turns
    /// round at the tail.
    public enum Unit: String, CaseIterable, Sendable {
        /// Car 1: KuMoHa 783 ordinary-class streamlined cab car (21.050 m).
        case cabA = "jrkyushu-783-cab-a"
        /// Car 2: MoHa 783 motor car with raised 20 kV AC pantograph (20.000 m).
        case middlePantograph = "jrkyushu-783-mid-panto"
        /// Car 3: SaHa 783 intermediate trailer car (20.000 m).
        case middle = "jrkyushu-783-mid"
        /// Car 4: KuRoHa 782 half-Green streamlined cab car (21.050 m, turned round at tail).
        case cabB = "jrkyushu-783-cab-b"

        public var isCab: Bool { self == .cabA || self == .cabB }
        public var hasPantograph: Bool { self == .middlePantograph }
        /// Length over couplers, metres.
        public var pitch: Float { isCab ? 21.050 : 20.000 }
        /// Top height above rail, metres: roof air conditioners or raised AC pantograph.
        public var height: Float { hasPantograph ? 4.330 : 3.950 }
    }

    public static let key = "kyushu783"
    public static let cars = 4

    /// In mesh order: bodySilver, roofSilver, doorSilver, blockGreen, blockRed,
    /// blockBlue, blockBlack, charcoal, dark, steel, rail, cab_glass, glass,
    /// headlamp, taillamp — every slot mapped to an existing palette colour
    /// (zero custom colours).
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.mtrSilver,
        Map3DPalette.kagoshimaGreen, Map3DPalette.mtrRed, Map3DPalette.emu700Blue,
        Map3DPalette.tymetroMask, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DPalette.steel, Map3DPalette.rail, Map3DTrainStyle.glass,
        Map3DTrainStyle.glass, Map3DPalette.tunnelLamp, Map3DPalette.lantern,
    ]

    /// Wrap-around panoramic cab windscreen, corner side glass, and crew door
    /// glass share ``Map3DTrainStyle/glass`` but stay dark at night.
    static let cabGlassIndex = 11

    /// Only A/B saloon landscape windows and centre passenger-door glass light
    /// at night (34 panes per car, near and far).
    static let glassIndex = 12

    static var encoded: [String: String] { Map3DMeshData.Map3DKyushu783Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "kyushu783",
        sets: [Map3DTrainSet.kyushu783(), .kyushu783(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR Kyushu 783 series", "JR 九州 783 系", .japan,
                                cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_400...4_150, length: 19.99...21.06)
}

extension Map3DTrainSet {
    /// Decision 1793: always the four-car 783 series Hyper Saloon formation
    /// whatever count a service carries — KuMoHa 783 leading with warm
    /// headlamps and lower fog lamps lit, MoHa 783 second with its raised
    /// 20 kV AC pantograph, SaHa 783 third, and KuRoHa 782 turned round at
    /// the tail with outer red tail lamps lit.
    static func kyushu783(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKyushu783.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph, .middle], cycleFromFront: true,
                             ownLengths: true, fixedCars: Map3DKyushu783.cars, far: far ? nil : key + "Far") {
            typealias Train = Map3DKyushu783
            func car(_ unit: Train.Unit) -> Map3DModelPack.Model {
                Train.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab)
                        .model(named: unit.rawValue + (far ? "-far" : ""))
            }
            return Cars(head: Map3DTRADiesel.litEnds(car(.cabA), front: true, back: false),
                        middle: car(.middle),
                        tail: Map3DTRADiesel.litEnds(car(.cabB).turned, front: false, back: true),
                        single: nil,
                        pantograph: car(.middlePantograph))
        }
    }
}
