import Foundation
import Map3DMeshData

/// Decision 1726: Keio's second 5000 series (the "Keio Liner" cars), a
/// fixed ten-car set on Keio's 1,372 mm gauge under the DC 1,500 V
/// overhead line, 2.800 m wide: a 20.440 m cab car, eight 20.000 m middle
/// cars and the cab car turned round at the back, 200.880 m over couplers,
/// with a single-arm pantograph on cars 2, 3, 6, 8 and 9.
///
/// Stainless body with Keio's red band above the windows sweeping down
/// into the front's red wings, a thin blue band below them across every
/// door leaf, four double doors a side, a black shield on each front and
/// a red skirt.
public enum Map3DKeio5000 {
    /// Each cab faces +x before the tail car is turned round.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 10 (10 turned round).
        case cab = "keio-5000-cab"
        /// Cars 4, 5 and 7.
        case middle = "keio-5000-mid"
        /// Cars 2, 3, 6, 8 and 9.
        case middlePantograph = "keio-5000-mid-panto"

        public var isCab: Bool { self == .cab }
    }

    public static let key = "keio5000"
    public static let cars = 10

    /// From the +10.220 m coupler, the crew door's window ends at 2.280 m
    /// and the first passenger door's glass begins at 2.710 m.
    public static let cabReach: Float = 2.40

    /// In mesh order: bodySilver, roofSilver, keioRed, keioBlue,
    /// doorSilver, pantoSilver, steel, rail, charcoal, dark, cabMask,
    /// cab_glass, glass, headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.oceanParkCrownPink, Map3DPalette.kyushuNavy,
        Map3DPalette.mtrSilver, Map3DPalette.railTop, Map3DPalette.steel, Map3DPalette.rail,
        Map3DPalette.mtrCharcoal, Map3DPalette.dark, Map3DPalette.tymetroMask, Map3DTrainStyle.glass,
        Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// Only passenger glass lights at night. Slot 11 shares its colour
    /// but belongs to the windscreen, destination displays and crew windows.
    static let glassIndex = 12

    static var encoded: [String: String] { Map3DMeshData.Map3DKeio5000Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "keio5000",
        sets: [Map3DTrainSet.keio5000(), .keio5000(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Keio 5000 series", "京王 5000 系", .japan,
                                cars: cars, fixed: true, gauge: 1.372),
        ],
        triangles: 1_200...4_200, length: 19.99...20.45)
}

extension Map3DTrainSet {
    /// Decision 1726: always the ten cars whatever count a service
    /// carries, from the front cab, pantograph, pantograph, middle,
    /// middle, pantograph, middle, pantograph, pantograph to the turned
    /// cab; every pantograph stands over its car's −x bogie. White lamps
    /// only at car 1's front, red tail lamps only at car 10's back.
    static func keio5000(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKeio5000.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.pantograph, .pantograph, .middle, .middle, .pantograph, .middle, .pantograph, .pantograph],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DKeio5000.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKeio5000.Unit) -> Map3DModelPack.Model {
                Map3DKeio5000.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle),
                        tail: litEnd(cab.turned, leading: false), single: nil,
                        pantograph: model(.middlePantograph))
        }
    }
}
