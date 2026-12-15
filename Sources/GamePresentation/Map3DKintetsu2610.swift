import Foundation
import Map3DMeshData

/// Decision 1588. Kintetsu 2610 series on the Nagoya Line, four cars of
/// 20.72 m over the couplers: Tc ク2710, M モ2660, T サ2760, Mc モ2610.
public enum Map3DKintetsu2610 {
    public enum Unit: String, CaseIterable, Sendable {
        case tc = "kintetsu-2610-tc"
        case m = "kintetsu-2610-m"
        case t = "kintetsu-2610-t"
        case mc = "kintetsu-2610-mc"

        public var isCab: Bool { self == .tc || self == .mc }
    }

    public static let key = "kintetsu2610"
    public static let cars = 4
    public static let cabReach: Float = 1.40

    /// In the mesh's material order. Slots 8 and 9 share a colour. Only
    /// slot 9 lights up, keeping the windscreen, crew and destination
    /// windows dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.trainRed, Map3DPalette.crates[4], Map3DPalette.mtrRoofSilver, Map3DPalette.tymetroSteel,
        Map3DPalette.mtrFrontSilver, Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]
    static let glassIndex = 9

    static var encoded: [String: String] { Map3DMeshData.Map3DKintetsu2610Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "kintetsu2610",
        sets: [Map3DTrainSet.kintetsu2610(), .kintetsu2610(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Kintetsu Series 2610", "近鐵 2610 系", .japan, cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_300...4_750, length: 20.71...20.73)
}

extension Map3DTrainSet {
    /// Tc ク2710 – M モ2660 (two PT42s) – T サ2760 – Mc モ2610 (one PT42).
    /// Only car 4 turns round, putting its cab and pantograph at the rear.
    static func kintetsu2610(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKintetsu2610.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DKintetsu2610.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKintetsu2610.Unit) -> Map3DModelPack.Model {
                Map3DKintetsu2610.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.tc), leading: true), middle: model(.t),
                        tail: litEnd(model(.mc).turned, leading: false), single: nil, pantograph: model(.m))
        }
    }
}
