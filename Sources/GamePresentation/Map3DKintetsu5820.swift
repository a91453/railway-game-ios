import Foundation
import Map3DMeshData

/// Decision 1441. Kintetsu 5820 series (Series 21), 20.72 m per car over the couplers.
public enum Map3DKintetsu5820 {
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "kintetsu-5820-cab"
        case middle = "kintetsu-5820-mid"
        case middlePantograph = "kintetsu-5820-mid-panto"

        public var isCab: Bool { self == .cab }
    }

    public static let key = "kintetsu5820"
    public static let cars = 6

    /// In the mesh's material order. The two glass slots share a colour.
    /// Only passenger glass lights up, leaving the thin window dividers dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.plant, Map3DPalette.crates[4], Map3DPalette.warningYellow,
        Map3DPalette.mtrRoofSilver, Map3DPalette.mtrFrontSilver, Map3DPalette.steel,
        Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]
    static let glassIndex = 9

    static var encoded: [String: String] { Map3DMeshData.Map3DKintetsu5820Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "kintetsu5820",
        sets: [Map3DTrainSet.kintetsu5820(), .kintetsu5820(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Kintetsu Series 5820", "近鐵 5820 系", .japan, cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_400...4_100, length: 20.71...20.73)
}

extension Map3DTrainSet {
    /// Cars 2, 3 and 5 all use the same forward-facing pantograph.
    /// Only the cab on car 6 turns around.
    static func kintetsu5820(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKintetsu5820.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph, .pantograph, .middle, .pantograph],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DKintetsu5820.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKintetsu5820.Unit) -> Map3DModelPack.Model {
                Map3DKintetsu5820.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle),
                        tail: litEnd(cab.turned, leading: false), single: nil, pantograph: model(.middlePantograph))
        }
    }
}
