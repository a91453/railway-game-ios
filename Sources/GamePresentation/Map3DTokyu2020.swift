import Foundation
import Map3DMeshData

/// Decision 1757: Tokyu's 2020 series (東急 2020 系) of the Den-en-toshi
/// Line, a fixed ten-car set on the 1,067 mm gauge under the DC 1,500 V
/// overhead line, 2.788 m wide with straight sides: a 20.470 m cab car,
/// eight 20.000 m middle cars and the cab car turned round at the back,
/// 200.940 m over couplers, with five single-arm pantographs: two on each
/// of cars 9 and 3, one at each end, and one on car 6 over its Shibuya
/// (−x) end.
///
/// Stainless body with no waist band, a green band over the doors and
/// windows under a white shoulder, four double doors a side, and a round
/// white nose round a black U-shaped mask, the green band turning down
/// behind the crew door into the green line of the chin.
public enum Map3DTokyu2020 {
    /// Each cab faces +x before the tail car is turned round.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 10 and 1 (1 turned round).
        case cab = "tokyu-2020-cab"
        /// Cars 8, 7, 5, 4 and 2.
        case middle = "tokyu-2020-mid"
        /// Car 6, its pantograph at the −x end.
        case middlePantograph = "tokyu-2020-mid-panto"
        /// Cars 9 and 3, a pantograph at each end.
        case middleTwoPantographs = "tokyu-2020-mid-panto2"

        public var isCab: Bool { self == .cab }
    }

    public static let key = "tokyu2020"
    public static let cars = 10

    /// From the +10.235 m coupler, the crew door's window ends at 1.735 m
    /// and the first passenger window's glass begins at 2.665 m.
    public static let cabReach: Float = 2.00

    /// In mesh order: whiteNose, lineGreen, bodySilver, doorSilver,
    /// roofSilver, pantoSilver, steel, rail, charcoal, dark, cabMask,
    /// cab_glass, glass, headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite, Map3DPalette.templeTeal, Map3DPalette.tymetroSilver, Map3DPalette.mtrSilver,
        Map3DPalette.mtrRoofSilver, Map3DPalette.railTop, Map3DPalette.steel, Map3DPalette.rail,
        Map3DPalette.mtrCharcoal, Map3DPalette.dark, Map3DPalette.tymetroMask, Map3DTrainStyle.glass,
        Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// Only passenger glass lights at night. Slot 11 shares its colour
    /// but belongs to the windscreen, destination window and crew windows.
    static let glassIndex = 12

    static var encoded: [String: String] { Map3DMeshData.Map3DTokyu2020Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "tokyu2020",
        sets: [Map3DTrainSet.tokyu2020(), .tokyu2020(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Tokyu 2020 series", "東急電鐵 2020 系", .japan,
                                cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_000...4_700, length: 19.99...20.48)
}

extension Map3DTrainSet {
    /// Decision 1757: always the ten cars whatever count a service
    /// carries, from the front cab (car 10), two-pantograph, middle,
    /// middle, pantograph (``Cars/centre``), middle, middle,
    /// two-pantograph, middle to the turned cab (car 1); no middle car is
    /// turned. White lamps only at the front cab's front, red tail lamps
    /// only at the turned cab's back.
    static func tokyu2020(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DTokyu2020.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.pantograph, .middle, .middle, .centre, .middle, .middle, .pantograph, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DTokyu2020.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DTokyu2020.Unit) -> Map3DModelPack.Model {
                Map3DTokyu2020.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle),
                        tail: litEnd(cab.turned, leading: false), single: nil,
                        pantograph: model(.middleTwoPantographs), centre: model(.middlePantograph))
        }
    }
}
