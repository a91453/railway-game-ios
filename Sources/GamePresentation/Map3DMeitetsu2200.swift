import Foundation
import Map3DMeshData

/// Decision 1602: Meitetsu's six-car 2200 series on 1,067 mm gauge, two
/// reserved-seat cars at the front and four commuter cars behind them,
/// 114.135 m over couplers.
public enum Map3DMeitetsu2200 {
    public enum Unit: String, CaseIterable, Sendable {
        case cabSpecial = "meitetsu-2200-cab-special"
        case midSpecial = "meitetsu-2200-mid-special"
        case midGeneral = "meitetsu-2200-mid-general"
        case midGeneralPantograph = "meitetsu-2200-mid-general-panto"
        case cabGeneral = "meitetsu-2200-cab-general"

        public var isCab: Bool { self == .cabSpecial || self == .cabGeneral }
    }

    public static let key = "meitetsu2200"
    public static let cars = 6
    /// Halfway between the back of the crew window and the first lit
    /// pane, measured from each cab's nose: the reserved-seat cab and the
    /// commuter cab differ.
    public static let cabSpecialReach: Float = 2.723
    public static let cabGeneralReach: Float = 2.185

    /// In GLB material order. Cab glass (9) and passenger glass (10) share
    /// a colour. Only the passenger panes receive the night lighting layer.
    static let meshPalette: [UInt32] = [
        Map3DPalette.crates[4], Map3DPalette.mtrRed, Map3DPalette.mtrFrontSilver, Map3DPalette.mtrSilver,
        Map3DPalette.mtrRoofSilver, Map3DPalette.roofSlate, Map3DPalette.steel, Map3DPalette.mtrCharcoal,
        Map3DPalette.dark, Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp,
        Map3DPalette.lantern,
    ]
    static let glassIndex = 10

    static var encoded: [String: String] { Map3DMeshData.Map3DMeitetsu2200Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "meitetsu2200",
        sets: [Map3DTrainSet.meitetsu2200(), .meitetsu2200(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Meitetsu Series 2200", "名鐵 2200 系", .japan,
                                cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_150...4_200, length: 18.60...19.62)
}

extension Map3DTrainSet {
    /// Car 1 the reserved-seat cab, car 2 the reserved-seat trailer, then
    /// commuter cars 3 to 5 with the pantograph on car 4; only car 6, the
    /// commuter cab, turns to face the rear.
    static func meitetsu2200(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DMeitetsu2200.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.fourth, .middle, .pantograph, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DMeitetsu2200.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DMeitetsu2200.Unit) -> Map3DModelPack.Model {
                Map3DMeitetsu2200.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cabSpecial), leading: true), middle: model(.midGeneral),
                        tail: litEnd(model(.cabGeneral).turned, leading: false), single: nil,
                        pantograph: model(.midGeneralPantograph), fourth: model(.midSpecial))
        }
    }
}
