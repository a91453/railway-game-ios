import Foundation
import Map3DMeshData

/// Decision 1470. Kintetsu 9020 series (Series 21 two-car commuter unit),
/// 20.72 m per car over the couplers.
public enum Map3DKintetsu9020 {
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "kintetsu-9020-cab"
        case cabPantograph = "kintetsu-9020-cab-panto"

        public var isCab: Bool { true }
    }

    public static let key = "kintetsu9020"
    public static let cars = 2
    /// Cab windows end at 1.655 m; first saloon door pane begins at 3.080 m.
    public static let cabReach: Float = 2.5

    /// In the mesh's material order. Slots 8 (`cab_glass`) and 9 (`glass`) share a colour;
    /// only slot 9 (`glass`) lights up at night so cab, destination, gangway, crew and divider glass stays dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.plant, Map3DPalette.crates[4], Map3DPalette.warningYellow,
        Map3DPalette.mtrRoofSilver, Map3DPalette.mtrFrontSilver, Map3DPalette.steel,
        Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]
    static let glassIndex = 9

    static var encoded: [String: String] { Map3DMeshData.Map3DKintetsu9020Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "kintetsu9020",
        sets: [Map3DTrainSet.kintetsu9020(), .kintetsu9020(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Kintetsu Series 9020", "近鐵 9020 系", .japan, cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_700...4_800, length: 20.71...20.73)
}

extension Map3DTrainSet {
    /// Car 1 (`Mc 9020`) leads with two forward-elbow single-arm pantographs;
    /// Car 2 (`Tc 9120`) has no pantograph and turns round at the tail.
    static func kintetsu9020(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKintetsu9020.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DKintetsu9020.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKintetsu9020.Unit) -> Map3DModelPack.Model {
                Map3DKintetsu9020.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cabPantograph), leading: true),
                        middle: nil,
                        tail: litEnd(model(.cab).turned, leading: false),
                        single: nil, pantograph: nil)
        }
    }
}
