import Foundation
import Map3DMeshData

/// Decision 1441. Kintetsu 8A series, 20.72 m per car over the couplers.
public enum Map3DKintetsu8A {
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "kintetsu-8a-cab"
        case cabPantograph = "kintetsu-8a-cab-panto"
        case middle = "kintetsu-8a-mid"
        case middlePantograph = "kintetsu-8a-mid-panto"

        public var isCab: Bool { self == .cab || self == .cabPantograph }
    }

    public static let key = "kintetsu8A"
    public static let cars = 4

    /// In the mesh's material order. The two glass slots share a colour.
    /// Only passenger glass lights up, leaving the destination panels dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.trainRed, Map3DPalette.crates[4], Map3DPalette.mtrRoofSilver,
        Map3DPalette.mtrFrontSilver, Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]
    static let glassIndex = 8

    static var encoded: [String: String] { Map3DMeshData.Map3DKintetsu8AMesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "kintetsu8A",
        sets: [Map3DTrainSet.kintetsu8A(), .kintetsu8A(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Kintetsu Series 8A", "近鐵 8A 系", .japan, cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_100...4_650, length: 20.71...20.73)
}

extension Map3DTrainSet {
    /// Car 4 has its own cab with a gangway and a pantograph.
    /// Turning the whole car puts both the cab and the pan at the rear.
    static func kintetsu8A(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKintetsu8A.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DKintetsu8A.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKintetsu8A.Unit) -> Map3DModelPack.Model {
                Map3DKintetsu8A.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cab), leading: true), middle: model(.middle),
                        tail: litEnd(model(.cabPantograph).turned, leading: false), single: nil, pantograph: model(.middlePantograph))
        }
    }
}
