import Foundation
import Map3DMeshData

/// Decision 1475 (OSAKA-METRO-20): Osaka Metro's 20 series (1984 aluminium
/// commuter car) as the Chuo Line runs it, six fixed cars on the third rail
/// (`1 cab (Tec1 2600) – 4 mid – 1 cab (Tec2 2900 turned round)`, 112.600 m
/// over couplers, 2.890 m cab / 2.880 m mid wide, 1,435 mm gauge, DC 750 V,
/// no pantograph), made new by the local studio from photographs (studio
/// task W3-22, two independent review rounds) and written into
/// ``Map3DOsakaMetro20Mesh`` by `tools/train-models/glb_to_swift.py`.
///
/// Pearl-white aluminium body with Chuo Line dual green bands divided by a
/// thin white stripe across four double doors a side, flush roof air
/// conditioners (3.940 m high with co-edged steel grilles) and DS-20 bogies
/// with third-rail collector shoes.
public enum Map3DOsakaMetro20 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 6 (6 turned round).
        case cab = "osaka-metro-20-cab"
        /// Cars 2 to 5.
        case middle = "osaka-metro-20-mid"

        var isCab: Bool { self == .cab }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "osakaMetro20"

    /// How many cars its trains have: the Chuo Line's fixed six.
    public static let cars = 6

    /// Decision 1475: the cab exclusion reach for night windows, metres:
    /// the crew door's rear window edge sits 1.670 m from the +9.450 m
    /// coupler while the nearest saloon window begins at 2.350 m from it, so
    /// 2.30 m keeps all saloon windows lit while leaving the windscreen,
    /// destination frame and crew doors dark.
    public static let cabReach: Float = 2.3

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: pearl, silver, roof,
    /// whiteStripe, green, steel, charcoal, dark, cab_glass, glass,
    /// headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrPearl, Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.crates[4],
        Map3DPalette.kagoshimaGreen, Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of `glass`: its faces, and only they, light at
    /// night; `cab_glass` (index 8) stays dark.
    static let glassIndex = 9

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782 / Decision 1613: its set, near and far, its showcase
    /// row (six fixed cars) and its cars' triangles (1,456 to 4,064; R3
    /// DS-20 bogie refresh in `railway-assets-private-2` PR #1616) and
    /// lengths (18.70 m and 18.90 m).
    static let registration = Map3DTrainRegistration(
        id: "osakaMetro20",
        sets: [Map3DTrainSet.osakaMetro20(), .osakaMetro20(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Osaka Metro 20 series", "大阪地鐵 20 系", .japan, cars: cars, fixed: true,
                                gauge: 1.435),
        ],
        triangles: 1_400...4_100, length: 18.65...18.95)
}

extension Map3DTrainSet {
    /// Decision 1475: the Osaka Metro 20 series (``Map3DOsakaMetro20``),
    /// always the Chuo Line's fixed six cars whatever count a service
    /// carries: the cab car, four middle cars and the cab car turned round
    /// at the back. White headlamps only at car 1's front, red tail lamps
    /// only at car 6's back.
    static func osakaMetro20(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DOsakaMetro20.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: Map3DOsakaMetro20.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DOsakaMetro20.Unit) -> Map3DModelPack.Model {
                Map3DOsakaMetro20.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle), tail: litEnd(cab.turned, leading: false),
                        single: nil)
        }
    }
}

extension Map3DOsakaMetro20 {
    static var encoded: [String: String] { Map3DMeshData.Map3DOsakaMetro20Mesh.encoded }
}
