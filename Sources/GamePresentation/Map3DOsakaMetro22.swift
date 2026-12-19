import Foundation
import Map3DMeshData

/// Decision 1464 (updated in decision 1647 to revision-3 DS-20 anti-stilt
/// bogie meshes): Osaka Metro's Shin-20 / 22 series as the Tanimachi Line
/// runs it, six fixed cars on the third rail (`1 cab (22600) – 4 mid
/// (22000..22300) – 1 cab (22900 turned round)`, 112.600 m over the
/// couplers, 2.880 m wide, 1,435 mm gauge, DC 750 V, no pantograph), made
/// new by the local studio from photographs (studio task W3-12, two
/// independent review rounds) and written into ``Map3DOsakaMetro22Mesh`` by
/// `tools/train-models/glb_to_swift.py`.
///
/// Silver stainless steel with Kyomurasaki purple and white bands crossing
/// its four double doors a side, narrow end bands at the gangway faces,
/// two flush low-profile air conditioners (3.940 m high with flush
/// co-edged steel grilles) and DS-20 bogies with third-rail collector
/// shoes. No company mark, destination or fleet number is drawn.
public enum Map3DOsakaMetro22 {
    /// The cars the game draws, each with its cab (if it has one) at +x.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 6 (6 turned round).
        case cab = "osaka-metro-22-cab"
        /// Cars 2 to 5.
        case middle = "osaka-metro-22-mid"

        var isCab: Bool { self == .cab }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "osakaMetro22"

    /// How many cars its trains have: the Tanimachi Line's fixed six.
    public static let cars = 6

    /// Decision 1464: the cab exclusion reach for night windows, metres:
    /// the front pane of passenger door 1 lies 2.320 m from the coupler
    /// (inside the default 2.80 m reach), so 2.30 m keeps all 30 saloon
    /// panes on each cab car lit while leaving `cab_glass` and `mask` dark.
    public static let cabReach: Float = 2.3

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: silver, roof, purple,
    /// white, steel, charcoal, mask, cab_glass, glass, headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrFrontSilver, Map3DPalette.mtrRoofSilver, Map3DPalette.tymetroDeepPurple, Map3DPalette.tileWhite,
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

    /// Decision 782 (updated in decision 1647): its set, near and far, its
    /// showcase row (six fixed cars) and its cars' triangles (1,312 to 4,332)
    /// and lengths (18.70 m and 18.90 m).
    static let registration = Map3DTrainRegistration(
        id: "osakaMetro22",
        sets: [Map3DTrainSet.osakaMetro22(), .osakaMetro22(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "Osaka Metro 22 series", "大阪地鐵 22 系", .japan, cars: cars, fixed: true,
                                gauge: 1.435),
        ],
        triangles: 1_300...4_400, length: 18.65...18.95)
}

extension Map3DTrainSet {
    /// Decision 1464: the Osaka Metro 22 series (``Map3DOsakaMetro22``),
    /// always the Tanimachi Line's fixed six cars whatever count a service
    /// carries: the cab car, four middle cars and the cab car turned round
    /// at the back. White headlamps only at car 1's front, red tail lamps
    /// only at car 6's back.
    static func osakaMetro22(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DOsakaMetro22.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, fixedCars: Map3DOsakaMetro22.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DOsakaMetro22.Unit) -> Map3DModelPack.Model {
                Map3DOsakaMetro22.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle), tail: litEnd(cab.turned, leading: false),
                        single: nil)
        }
    }
}

extension Map3DOsakaMetro22 {
    static var encoded: [String: String] { Map3DMeshData.Map3DOsakaMetro22Mesh.encoded }
}
