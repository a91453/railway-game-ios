import Foundation
import Map3DMeshData

/// Decision 1697: JR East's E233 series 3000 subseries, the Tokaido Line
/// and Ueno-Tokyo Line's fixed fifteen-car `10 + 5` on 1,067 mm gauge,
/// 301.000 m over couplers: a ten-car basic set (two 20.500 m double-deck
/// Green Cars as cars 4 and 5) and a five-car add-on set, coupled cab to
/// cab between cars 10 and 11.
public enum Map3DJREastE2333000 {
    /// Each car faces +x before cars 5, 10 and 15 are turned round.
    public enum Unit: String, CaseIterable, Sendable {
        case cab = "jreast-e233-3000-cab"
        case middle = "jreast-e233-3000-mid"
        case middlePantograph = "jreast-e233-3000-mid-panto"
        case green = "jreast-e233-3000-green"

        public var isCab: Bool { self == .cab }
    }

    public static let key = "jreastE233_3000"
    public static let cars = 15

    /// From the +10.000 m coupler, the crew door's window ends before
    /// 2.300 m and the first passenger door's glass begins after it.
    public static let cabReach: Float = 2.30

    /// In mesh order: shonanGreen, shonanOrange, bodySilver, doorSilver,
    /// roofSilver, cabWhite, steel, charcoal, dark, cabMask, cab_glass,
    /// glass, headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.wenhuGreen, Map3DPalette.temu1000Orange, Map3DPalette.mtrFrontSilver, Map3DPalette.mtrSilver,
        Map3DPalette.mtrRoofSilver, Map3DPalette.crates[4], Map3DPalette.steel, Map3DPalette.mtrCharcoal,
        Map3DPalette.dark, Map3DPalette.tymetroMask, Map3DTrainStyle.glass, Map3DTrainStyle.glass,
        Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// Only passenger glass lights at night. Slot 10 shares its colour
    /// but belongs to the windscreen, destination displays and crew windows.
    static let glassIndex = 11

    static var encoded: [String: String] { Map3DMeshData.Map3DJREastE2333000Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "jreastE233_3000",
        sets: [Map3DTrainSet.jreastE2333000(), .jreastE2333000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR East E233-3000 series", "JR 東日本 E233 系 3000 番台", .japan,
                                cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_350...4_800, length: 19.99...20.51)
}

extension Map3DTrainSet {
    /// Cars 3, 8 and 13 each carry one single-arm pantograph; the
    /// double-deck Green Cars 4 and 5 face each other (car 5 turned).
    /// Cars 10 and 11, the two sets' inner cabs, meet nose to nose with
    /// their lamps off; car 10 and car 15 are turned round.
    static func jreastE2333000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DJREastE2333000.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.middle, .pantograph, .centre, .fourth, .middle, .middle, .pantograph,
                                     .middle, .fifth, .sixth, .middle, .pantograph, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DJREastE2333000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DJREastE2333000.Unit) -> Map3DModelPack.Model {
                Map3DJREastE2333000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            return Cars(head: litEnd(model(.cab), leading: true),
                        middle: model(.middle),
                        tail: litEnd(model(.cab).turned, leading: false),
                        single: nil,
                        pantograph: model(.middlePantograph),
                        centre: model(.green),
                        fourth: model(.green).turned,
                        fifth: model(.cab).turned,
                        sixth: model(.cab))
        }
    }
}
