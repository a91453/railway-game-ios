import Foundation
import Map3DMeshData

/// Decision 1469 (OSAKA-METRO-25-INTEGRATE): Osaka Metro's refurbished
/// 25 series as the Sennichimae Line runs it, four fixed third-rail
/// cars (`1 cab (25600) – 2 mid (25000) – 3 mid (25300) – 4 cab (25900
/// turned round)`, 75.200 m over couplers, 2.880 m wide, 1,435 mm
/// gauge, DC 750 V, no pantograph, 32 doors), made new by the local
/// studio from photographs (`jp-train-osaka-metro-25-2026-12` revision 2,
/// two independent review rounds) and written into
/// ``Map3DOsakaMetro25Mesh`` by `tools/train-models/glb_to_swift.py`.
///
/// Silver stainless steel with cherry-pink and white bands (including
/// the three-layer front apron skirt and eight pink blocks with seven
/// exposed stainless gaps on cab pillar 1), two flush air conditioners
/// (`3.940 m`) with flush co-edged steel grilles, and DS-20 bogies with
/// third-rail collector shoes. No brand mark, destination or car number
/// is drawn.
public enum Map3DOsakaMetro25 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 4 (4 turned round).
        case cab = "osaka-metro-25-cab"
        /// Cars 2 and 3.
        case middle = "osaka-metro-25-mid"

        public var isCab: Bool { self == .cab }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "osakaMetro25"

    /// How many cars its trains have: the Sennichimae Line's fixed four.
    public static let cars = 4

    /// Decision 1469: the cab exclusion reach for night windows, metres:
    /// the crew door's rear glass edge sits 1.390 m from the +9.450 m
    /// coupler while the first passenger door's front pane begins 2.320 m
    /// from the coupler, so 2.30 m lights all saloon panes on each cab car
    /// while leaving `cab_glass` and the crew door dark.
    public static let cabReach: Float = 2.3

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: silver, roof, pink,
    /// white, steel, charcoal, mask, cab_glass, glass, headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.oceanParkCrownPink, Map3DPalette.tileWhite,
        Map3DPalette.steel, Map3DPalette.mtrCharcoal, Map3DPalette.dark, Map3DPalette.dark,
        Map3DTrainStyle.glass, Map3DTrainStyle.headlamp, Map3DPalette.lantern,
    ]

    /// The palette index of `glass`: its faces, and only they, light at
    /// night; `cab_glass` (index 7) stays dark.
    static let glassIndex = 8

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (four fixed
    /// cars) and its cars' triangles (1,380 to 4,484) and lengths
    /// (18.70 m and 18.90 m).
    static let registration = Map3DTrainRegistration(
        id: "osakaMetro25",
        sets: [Map3DTrainSet.osakaMetro25(), .osakaMetro25(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Osaka Metro 25 series", "大阪地鐵 25 系", .japan, cars: cars, fixed: true,
                                gauge: 1.435),
        ],
        triangles: 1_350...4_550, length: 18.65...18.95)
}

extension Map3DTrainSet {
    /// Decision 1469: the Osaka Metro 25 series (``Map3DOsakaMetro25``),
    /// always the Sennichimae Line's fixed four cars whatever count a
    /// service carries: car 1 cab (`25600`), two middle cars (`25000`,
    /// `25300`), and car 4 cab turned round (`25900`). White headlamps only
    /// at car 1's front, red tail lamps only at car 4's back.
    static func osakaMetro25(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DOsakaMetro25.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: Map3DOsakaMetro25.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DOsakaMetro25.Unit) -> Map3DModelPack.Model {
                Map3DOsakaMetro25.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle), tail: litEnd(cab.turned, leading: false),
                        single: nil)
        }
    }
}

extension Map3DOsakaMetro25 {
    static var encoded: [String: String] { Map3DMeshData.Map3DOsakaMetro25Mesh.encoded }
}
