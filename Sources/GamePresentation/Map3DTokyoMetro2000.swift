import Foundation
import Map3DMeshData

/// Decision 1718: Tokyo Metro's 2000 series, the Marunouchi Line's fixed
/// six-car set on 1,435 mm gauge and the DC 600 V third rail (no
/// pantograph), 18.000 m a car and 108.000 m over couplers, 2.780 m wide:
/// a cab car, four middle cars and the cab car turned round at the back.
///
/// Scarlet body with the white sine-wave band above the windows, the
/// white diagonal stripe past the cab's first wide window, three double
/// doors a side, a round window at each car end and a black half-round
/// mask on each cab.
public enum Map3DTokyoMetro2000 {
    /// Each cab faces +x before the tail car is turned round.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 6 (6 turned round).
        case cab = "tokyometro-2000-cab"
        /// Cars 2 to 5.
        case middle = "tokyometro-2000-mid"

        public var isCab: Bool { self == .cab }
    }

    public static let key = "tokyoMetro2000"
    public static let cars = 6

    /// From the +9.000 m coupler, the crew door's dark window ends at
    /// 1.670 m; the first passenger window begins 2.940 m from it.
    public static let cabReach: Float = 2.80

    /// In mesh order: bodyRed, stripeWhite, sineSilver, roofSilver,
    /// bumperSilver, steel, charcoal, dark, cabMask, cab_glass, glass,
    /// headlamp, taillamp, shoeOrange.
    static let meshPalette: [UInt32] = [
        Map3DPalette.pushPullRed, Map3DPalette.tileWhite, Map3DPalette.mtrSilver, Map3DPalette.mtrRoofSilver,
        Map3DPalette.mtrFrontSilver, Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DPalette.tymetroMask, Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp,
        Map3DPalette.lantern, Map3DPalette.temu1000Orange,
    ]

    /// Only passenger glass lights at night. Slot 9 shares its colour
    /// but belongs to the windscreen, destination displays and crew windows.
    static let glassIndex = 10

    static var encoded: [String: String] { Map3DMeshData.Map3DTokyoMetro2000Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "tokyoMetro2000",
        sets: [Map3DTrainSet.tokyoMetro2000(), .tokyoMetro2000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Tokyo Metro 2000 series", "東京地下鐵 2000 系", .japan,
                                cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_000...4_800, length: 17.99...18.01)
}

extension Map3DTrainSet {
    /// Decision 1718: always the Marunouchi Line's fixed six cars whatever
    /// count a service carries; no car carries a pantograph. White
    /// headlamps only at car 1's front, red tail lamps only at car 6's back.
    static func tokyoMetro2000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DTokyoMetro2000.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.middle, .middle, .middle, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DTokyoMetro2000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DTokyoMetro2000.Unit) -> Map3DModelPack.Model {
                Map3DTokyoMetro2000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle),
                        tail: litEnd(cab.turned, leading: false), single: nil, pantograph: nil)
        }
    }
}
