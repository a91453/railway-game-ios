import Foundation
import Map3DMeshData

/// Decision 1554. Kintetsu 5200 series on the Nagoya Line, 20.72 m per car over the couplers.
/// Decision 1604: revision 3 replaces only the bogies (fish-belly side frames whose
/// bolsters reach 20-40 mm into the underframe); body, livery, glass and door
/// triangles are unchanged.
public enum Map3DKintetsu5200 {
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "kintetsu-5200-cab"
        case middlePantograph = "kintetsu-5200-mid-panto"

        public var isCab: Bool { self == .cab }
    }

    public static let key = "kintetsu5200"
    public static let cars = 4
    public static let cabReach: Float = 2.20

    /// Slots 7 and 8 share a colour. Only slot 8 lights up, keeping the cab,
    /// crew doors and outer 55 mm of the end windows dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.trainRed, Map3DPalette.crates[4],
        Map3DPalette.mtrRoofSilver, Map3DPalette.mtrFrontSilver, Map3DPalette.steel,
        Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]
    static let glassIndex = 8

    static var encoded: [String: String] { Map3DMeshData.Map3DKintetsu5200Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "kintetsu5200",
        sets: [Map3DTrainSet.kintetsu5200(), .kintetsu5200(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Kintetsu Series 5200", "近鐵 5200 系", .japan, cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_750...4_550, length: 20.71...20.73)
}

extension Map3DTrainSet {
    /// Tc1 5100 – M1 5200 – M2 5250 – Tc2 5150. Both PT48 cars face
    /// forward. Only the trailing cab turns around.
    static func kintetsu5200(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKintetsu5200.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DKintetsu5200.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKintetsu5200.Unit) -> Map3DModelPack.Model {
                Map3DKintetsu5200.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            let panto = model(.middlePantograph)
            return Cars(head: litEnd(cab, leading: true), middle: panto,
                        tail: litEnd(cab.turned, leading: false), single: nil, pantograph: panto)
        }
    }
}
