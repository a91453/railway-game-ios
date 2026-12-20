import Foundation
import Map3DMeshData

/// Decision 1695: JR East's E233 series 1000 subseries, the Keihin-Tohoku
/// and Negishi Lines' fixed ten-car set on 1,067 mm gauge, 200.000 m over
/// couplers, with a single-arm pantograph on cars 8, 6 and 3 (counted
/// from Ofuna; car 10 leads).
public enum Map3DJREastE2331000 {
    /// Each cab faces +x before the tail car is turned round.
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "jreast-e233-1000-cab"
        case middle = "jreast-e233-1000-mid"
        case middlePantograph = "jreast-e233-1000-mid-panto"

        public var isCab: Bool { self == .cab }
    }

    /// Set apart from the series' other subseries (0, 3000) by its own key.
    public static let key = "jreastE233_1000"
    public static let cars = 10

    /// From the +10.000 m coupler, the dark cab glass ends at 2.300 m;
    /// solid wall follows until the first passenger door's glass at 3.320 m.
    public static let cabReach: Float = 2.30

    /// In mesh order: keihinSky, cabWhite, bodySilver, doorSilver,
    /// roofSilver, steel, charcoal, dark, cabMask, cab_glass, glass,
    /// headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.danhaiWave, Map3DPalette.crates[4], Map3DPalette.mtrFrontSilver, Map3DPalette.mtrSilver,
        Map3DPalette.mtrRoofSilver, Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DPalette.tymetroMask, Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp,
        Map3DPalette.lantern,
    ]

    /// Only passenger glass lights at night. Slot 9 shares its colour
    /// but belongs to the windscreen, destination displays and crew windows.
    static let glassIndex = 10

    static var encoded: [String: String] { Map3DMeshData.Map3DJREastE2331000Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "jreastE233_1000",
        sets: [Map3DTrainSet.jreastE233_1000(), .jreastE233_1000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR East E233-1000 series", "JR 東日本 E233 系 1000 番台", .japan,
                                cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_350...4_400, length: 19.99...20.01)
}

extension Map3DTrainSet {
    /// Cars 3, 5 and 8 from the front (8, 6 and 3 from Ofuna) each carry
    /// one single-arm pantograph; only car 10, the second cab, turns to
    /// face the rear.
    static func jreastE233_1000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DJREastE2331000.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.middle, .pantograph, .middle, .pantograph, .middle, .middle, .pantograph, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DJREastE2331000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DJREastE2331000.Unit) -> Map3DModelPack.Model {
                Map3DJREastE2331000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cab), leading: true), middle: model(.middle),
                        tail: litEnd(model(.cab).turned, leading: false), single: nil,
                        pantograph: model(.middlePantograph))
        }
    }
}
