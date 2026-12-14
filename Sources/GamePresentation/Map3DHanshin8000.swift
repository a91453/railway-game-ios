import Foundation
import Map3DMeshData

/// Decision 1473 (HANSHIN-8000-INTEGRATE): Hanshin Electric Railway's 8000 series
/// refurbished Type IV six-car express formation (`1 Tc1 – 2 M'1 – 3 M1 – 4 M2 – 5 M'2 – 6 Tc2`),
/// 18.98 m cab cars and 18.88 m pantograph middle cars over couplers (113.480 m total).
public enum Map3DHanshin8000 {
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "hanshin-8000-cab"
        case middlePantograph = "hanshin-8000-mid-panto"

        public var isCab: Bool { self == .cab }
    }

    public static let key = "hanshin8000"
    public static let cars = 6
    /// Cab crew-door dark glass ends at 1.588 m; first narrow saloon pane begins at 2.024 m.
    public static let cabReach: Float = 1.75

    /// In the mesh's material order: prestoOrange, silkyBeige, roofSilver, skirtSilver,
    /// steel, charcoal, dark, cab_glass, glass, headlamp, taillamp.
    /// Only slot 8 (`glass`) lights at night; slot 7 (`cab_glass`) stays dark.
    static let meshPalette: [UInt32] = [
        Map3DPalette.chuKuangOrange, Map3DPalette.limestoneWarm,
        Map3DPalette.mtrRoofSilver, Map3DPalette.mtrFrontSilver, Map3DPalette.steel,
        Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]
    static let glassIndex = 8

    static var encoded: [String: String] { Map3DMeshData.Map3DHanshin8000Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "hanshin8000",
        sets: [Map3DTrainSet.hanshin8000(), .hanshin8000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Hanshin 8000 series", "阪神 8000 系", .japan, cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_300...4_300, length: 18.85...19.00)
}

extension Map3DTrainSet {
    /// Cars 2 and 3 carry forward (+x) diamond pantographs; cars 4 and 5 use the same
    /// middle car turned round (`pantoBack`) so their pantographs face backward (-x),
    /// and car 6 turns the cab car round at the tail.
    static func hanshin8000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DHanshin8000.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph],
                             ownLengths: true, fixedCars: Map3DHanshin8000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DHanshin8000.Unit) -> Map3DModelPack.Model {
                Map3DHanshin8000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab), mid = model(.middlePantograph)
            return Cars(head: litEnd(cab, leading: true),
                        middle: nil,
                        tail: litEnd(cab.turned, leading: false),
                        single: nil,
                        pantograph: mid,
                        pantographBack: mid.turned)
        }
    }
}
