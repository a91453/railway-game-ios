import Foundation
import Map3DMeshData

/// Decision 1474 (OSAKA-METRO-30000A): Osaka Metro's 30000A series
/// (Chuo Line sparkle-dot livery) as a fixed six-car third-rail set
/// (`1 cab (32650) – 4 mid – 1 cab (32950 turned round)`, 112.600 m over
/// couplers, 2.880 m wide, 1,435 mm gauge, DC 750 V, no pantograph), made
/// new by the local studio from photographs (studio task W3-21, two
/// independent review rounds) and written into
/// ``Map3DOsakaMetro30000AMesh`` by `tools/train-models/glb_to_swift.py`.
///
/// Charcoal body wrap with champagne gold horizontal band rising into a
/// slight arc at the black cab mask, white arches and sparkle-dot pattern
/// across four double doors a side, flush roof air conditioners (3.940 m
/// high) and WS-300 bogies with third-rail collector shoes.
public enum Map3DOsakaMetro30000A {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 6 (6 turned round).
        case cab = "osaka-metro-30000a-cab"
        /// Cars 2 to 5.
        case middle = "osaka-metro-30000a-mid"

        var isCab: Bool { self == .cab }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "osakaMetro30000A"

    /// How many cars its trains have: the Chuo Line's fixed six.
    public static let cars = 6

    /// Decision 1474: the cab exclusion reach for night windows, metres:
    /// the crew door's rear edge sits 1.470 m from the +9.450 m coupler
    /// while the first saloon door window begins at 2.320 m from it, so
    /// 2.30 m keeps all saloon windows lit while leaving the windscreen,
    /// front displays and crew doors dark.
    public static let cabReach: Float = 2.3

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: silver, roof, charcoal,
    /// dark, gold, greenDot, mintDot, whiteDot, steel, cab_glass, glass,
    /// headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DPalette.gold, Map3DPalette.kagoshimaGreen, Map3DPalette.crown, Map3DPalette.crates[4],
        Map3DPalette.steel, Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp,
        Map3DPalette.lantern,
    ]

    /// The palette index of `glass`: its faces, and only they, light at
    /// night; `cab_glass` (index 9) stays dark.
    static let glassIndex = 10

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (six fixed
    /// cars) and its cars' triangles (1,500 to 4,624) and lengths
    /// (18.70 m and 18.90 m).
    static let registration = Map3DTrainRegistration(
        id: "osakaMetro30000A",
        sets: [Map3DTrainSet.osakaMetro30000A(), .osakaMetro30000A(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Osaka Metro 30000A series", "大阪地鐵 30000A 系", .japan, cars: cars, fixed: true,
                                gauge: 1.435),
        ],
        triangles: 1_450...4_700, length: 18.65...18.95)
}

extension Map3DTrainSet {
    /// Decision 1474: the Osaka Metro 30000A series (``Map3DOsakaMetro30000A``),
    /// always the Chuo Line's fixed six cars whatever count a service
    /// carries: the cab car, four middle cars and the cab car turned round
    /// at the back. White headlamps only at car 1's front, red tail lamps
    /// only at car 6's back.
    static func osakaMetro30000A(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DOsakaMetro30000A.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: Map3DOsakaMetro30000A.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DOsakaMetro30000A.Unit) -> Map3DModelPack.Model {
                Map3DOsakaMetro30000A.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle), tail: litEnd(cab.turned, leading: false),
                        single: nil)
        }
    }
}

extension Map3DOsakaMetro30000A {
    static var encoded: [String: String] { Map3DMeshData.Map3DOsakaMetro30000AMesh.encoded }
}
