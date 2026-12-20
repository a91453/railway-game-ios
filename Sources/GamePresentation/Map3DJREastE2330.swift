import Foundation
import Map3DMeshData

/// Decision 1696: JR East's E233 series 0 subseries, the Chuo Line Rapid's
/// fixed twelve-car set on 1,067 mm gauge, with its two double-deck Green
/// cars as cars 4 and 5, 240.000 m over couplers.
public enum Map3DJREastE2330 {
    /// Each cab faces +x before the tail car is turned round; the Green
    /// car's mesh is car 4, turned round for car 5.
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "jreast-e233-0-cab"
        case middle = "jreast-e233-0-mid"
        case middlePantograph = "jreast-e233-0-mid-panto"
        case green = "jreast-e233-0-green"

        public var isCab: Bool { self == .cab }
    }

    /// With its subseries, so `set-jreastE233_0-…` never shares a prefix
    /// with another E233 subseries' set.
    public static let key = "jreastE233_0"
    public static let cars = 12

    /// From the coupler, the crew door's window ends at 2.20 m and the
    /// first passenger door's glass begins at 3.32 m.
    public static let cabReach: Float = 2.30

    /// In mesh order: chuoOrange, bodySilver, doorSilver, roofSilver,
    /// cabWhite, steel, charcoal, dark, cabMask, cab_glass, glass,
    /// headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.chuKuangOrange, Map3DPalette.mtrFrontSilver, Map3DPalette.mtrSilver, Map3DPalette.mtrRoofSilver,
        Map3DPalette.crates[4], Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DPalette.tymetroMask, Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp,
        Map3DPalette.lantern,
    ]

    /// Only passenger glass lights at night. Slot 9 shares its colour
    /// but belongs to the windscreen, crew windows and destination boxes.
    static let glassIndex = 10

    static var encoded: [String: String] { Map3DMeshData.Map3DJREastE2330Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "jreastE233_0",
        sets: [Map3DTrainSet.jreastE233_0(), .jreastE233_0(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR East E233-0 series", "JR 東日本 E233 系 0 番台", .japan,
                                cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_250...4_600, length: 19.99...20.01)
}

extension Map3DTrainSet {
    /// Car 1 at the Tokyo end, car 12 at the Takao end: pantographs on
    /// cars 2, 7 and 10, the Green cars 4 and 5 coupled back to back (car
    /// 5 turned round), and car 12's cab turned to face the rear.
    static func jreastE233_0(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DJREastE2330.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.pantograph, .middle, .centre, .fourth, .middle,
                                     .pantograph, .middle, .middle, .pantograph, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DJREastE2330.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DJREastE2330.Unit) -> Map3DModelPack.Model {
                Map3DJREastE2330.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cab), leading: true),
                        middle: model(.middle),
                        tail: litEnd(model(.cab).turned, leading: false),
                        single: nil,
                        pantograph: model(.middlePantograph),
                        centre: model(.green),
                        fourth: model(.green).turned)
        }
    }
}
