import Foundation
import Map3DMeshData

/// Decision 1733: Keikyu's 2100 series (京急 2100 形), the cross-seat
/// express of the Keikyu Main Line, a fixed eight-car set on the 1,435 mm
/// gauge under the DC 1,500 V overhead line, 2.830 m wide: an 18.170 m cab
/// car, six 18.000 m middle cars and the cab car turned round at the back,
/// 144.340 m over couplers, with two single-arm pantographs on each of
/// cars 3 and 7.
///
/// Keikyu red body with an ivory window band carried across every door
/// leaf, two double doors a side, a black-framed windscreen with white
/// lamps in its upper corners, and a lamp box on each side of the red
/// lower face, white marker lamps outside and red tail lamps inside.
/// Not the New 1000 (``Map3DKeikyuNew1000``), its own key and meshes.
public enum Map3DKeikyu2100 {
    /// Each cab faces +x before the tail car is turned round.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 8 (8 turned round).
        case cab = "keikyu-2100-cab"
        /// Cars 2, 4, 5 and 6.
        case middle = "keikyu-2100-mid"
        /// Cars 3 and 7.
        case middlePantograph = "keikyu-2100-mid-panto"

        public var isCab: Bool { self == .cab }
    }

    public static let key = "keikyu2100"
    public static let cars = 8

    /// From the +9.085 m coupler, the crew door's window ends at 1.585 m
    /// and the first passenger window's glass begins at 1.820 m.
    public static let cabReach: Float = 1.70

    /// In mesh order: bodyRed, ivory, roofSilver, skirtSilver,
    /// pantoSilver, steel, rail, charcoal, dark, cabMask, cab_glass,
    /// glass, headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrRed, Map3DPalette.awningCream, Map3DPalette.mtrRoofSilver, Map3DPalette.mtrFrontSilver,
        Map3DPalette.railTop, Map3DPalette.steel, Map3DPalette.rail, Map3DPalette.mtrCharcoal,
        Map3DPalette.dark, Map3DPalette.tymetroMask, Map3DTrainStyle.glass, Map3DTrainStyle.glass,
        Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// Only passenger glass lights at night. Slot 10 shares its colour
    /// but belongs to the windscreen, gangway door window and crew windows.
    static let glassIndex = 11

    static var encoded: [String: String] { Map3DMeshData.Map3DKeikyu2100Mesh.encoded }

    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: "keikyu2100",
        sets: [Map3DTrainSet.keikyu2100(), .keikyu2100(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Keikyu 2100 series", "京急 2100 形", .japan,
                                cars: cars, fixed: true, gauge: 1.435),
        ],
        triangles: 1_000...4_000, length: 17.99...18.18)
}

extension Map3DTrainSet {
    /// Decision 1733: always the eight cars whatever count a service
    /// carries, from the front cab, middle, pantograph, middle, middle,
    /// middle, pantograph to the turned cab. White lamps only at car 1's
    /// front, red tail lamps only at car 8's back.
    static func keikyu2100(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DKeikyu2100.key
        return Map3DTrainSet(key: far ? key + "Far" : key,
                             cycle: [.middle, .pantograph, .middle, .middle, .middle, .pantograph],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DKeikyu2100.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DKeikyu2100.Unit) -> Map3DModelPack.Model {
                Map3DKeikyu2100.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle),
                        tail: litEnd(cab.turned, leading: false), single: nil,
                        pantograph: model(.middlePantograph))
        }
    }
}
