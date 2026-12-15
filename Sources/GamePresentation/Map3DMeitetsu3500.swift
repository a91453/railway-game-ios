import Foundation
import Map3DMeshData

/// Decision 1600: Meitetsu's 3500 series, a fixed four-car set on 1,067 mm gauge.
/// The cab cars are 18.950 m and the middle cars 18.830 m over the couplers.
public enum Map3DMeitetsu3500 {
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "meitetsu-3500-cab"
        case middlePantograph = "meitetsu-3500-mid-panto"

        public var isCab: Bool { self == .cab }
    }

    public static let key = "meitetsu3500"
    public static let cars = 4
    /// Keeps the cab side window dark and the narrow window behind the crew door lit.
    public static let cabReach: Float = 1.810

    /// In GLB material order. Cab glass (9) and passenger glass (10) share a
    /// colour. Only the passenger panes receive the night lighting layer.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrRed, Map3DPalette.mtrRoofSilver, Map3DPalette.crates[4],
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrSilver, Map3DPalette.roofSlate,
        Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]
    static let glassIndex = 10

    static var encoded: [String: String] { Map3DMeshData.Map3DMeitetsu3500Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "meitetsu3500",
        sets: [Map3DTrainSet.meitetsu3500(), .meitetsu3500(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Meitetsu Series 3500", "名鐵 3500 系", .japan, cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_300...4_000, length: 18.82...18.96)
}

extension Map3DTrainSet {
    /// Ku 3500 – Mo 3550 – Mo 3650 – Ku 3600. Cars 3 and 4 are turned round,
    /// so the two pantographs stand at the outer ends of the middle cars.
    static func meitetsu3500(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DMeitetsu3500.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph, .centre],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DMeitetsu3500.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DMeitetsu3500.Unit) -> Map3DModelPack.Model {
                Map3DMeitetsu3500.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            let panto = model(.middlePantograph)
            return Cars(head: litEnd(cab, leading: true), middle: panto,
                        tail: litEnd(cab.turned, leading: false), single: nil,
                        pantograph: panto, centre: panto.turned)
        }
    }
}
