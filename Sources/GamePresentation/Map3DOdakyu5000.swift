import Foundation
import Map3DMeshData

/// Decision 1742: Odakyu's second 5000 series (小田急 5000 形), a fixed
/// ten-car set on the 1,067 mm gauge under the DC 1,500 V overhead line,
/// 2.900 m wide: a 20.400 m cab car, eight 20.000 m middle cars and the cab
/// car turned round at the back, 200.800 m over couplers, with a
/// single-arm pantograph on cars 9, 8, 5 and 4, each over its car's
/// Shinjuku (+x) end.
///
/// Stainless body flared below the windows, Odakyu's two blue bands (royal
/// over sky blue) carried across every door leaf, four double doors a
/// side, and a black shield on each front in a bright silver frame with a
/// two-tone blue block on one side, a white lamp line and a red tail-lamp
/// strip below it.
public enum Map3DOdakyu5000 {
    /// Each cab faces +x before the tail car is turned round.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 10 and 1 (1 turned round).
        case cab = "odakyu-5000-cab"
        /// Cars 7, 6, 3 and 2.
        case middle = "odakyu-5000-mid"
        /// Cars 9, 8, 5 and 4.
        case middlePantograph = "odakyu-5000-mid-panto"

        public var isCab: Bool { self == .cab }
    }

    public static let key = "odakyu5000"
    public static let cars = 10

    /// From the +10.200 m coupler, the crew door's window ends at 1.680 m
    /// and the first passenger window's glass begins at 2.650 m.
    public static let cabReach: Float = 2.00

    /// In mesh order: noseSilver, bodySilver, doorSilver, roofSilver,
    /// skirtSilver, pantoSilver, imperialBlue, azureBlue, steel, rail,
    /// charcoal, dark, cabMask, cab_glass, glass, headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.concreteWalls[2], Map3DPalette.tymetroSilver, Map3DPalette.mtrSilver, Map3DPalette.mtrRoofSilver,
        Map3DPalette.mtrFrontSilver, Map3DPalette.railTop, Map3DPalette.mtrAirportBlue, Map3DPalette.danhaiWave,
        Map3DPalette.steel, Map3DPalette.rail, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DPalette.tymetroMask, Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp,
        Map3DPalette.lantern,
    ]

    /// Only passenger glass lights at night. Slot 13 shares its colour
    /// but belongs to the windscreen and crew windows.
    static let glassIndex = 14

    static var encoded: [String: String] { Map3DMeshData.Map3DOdakyu5000Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "odakyu5000",
        sets: [Map3DTrainSet.odakyu5000(), .odakyu5000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Odakyu 5000 series", "小田急 5000 形", .japan,
                                cars: cars, fixed: true, gauge: 1.067),
        ],
        triangles: 1_200...4_400, length: 19.99...20.41)
}

extension Map3DTrainSet {
    /// Decision 1742: always the ten cars whatever count a service
    /// carries, from the front cab (car 10), pantograph, pantograph,
    /// middle, middle, pantograph, pantograph, middle, middle to the
    /// turned cab (car 1); every pantograph stands over its car's +x
    /// bogie. White lamps only at the front cab's front, red tail lamps
    /// only at the turned cab's back.
    static func odakyu5000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DOdakyu5000.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.pantograph, .pantograph, .middle, .middle, .pantograph, .pantograph, .middle, .middle],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DOdakyu5000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DOdakyu5000.Unit) -> Map3DModelPack.Model {
                Map3DOdakyu5000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle),
                        tail: litEnd(cab.turned, leading: false), single: nil,
                        pantograph: model(.middlePantograph))
        }
    }
}
