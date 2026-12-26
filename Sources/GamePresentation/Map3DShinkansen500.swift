import Foundation
import Map3DMeshData

/// Decision 1291 (KANSAI-6-TRAINS-INTEGRATE): JR West's 500 series 7000
/// subseries, the Sanyo Shinkansen's eight-car V sets (the "Kodama").
/// Decision 2169: all five cars made again by the local studio, near and
/// far, in the same size, doors and formation: a smooth nose and body
/// measured from photographs, the canopy, its lamps and a solid pilot down
/// to the rail, and the studio's standard Shinkansen bogies and low-noise
/// pantograph. Decision 2272: the nose's back and the eight roofs in the
/// real train's grey blue, no shape changed. Written here by `tools/train-models/glb_to_swift.py`
/// (``encoded``, millimetres).
///
/// The real cars' size: the cab cars 27 m and the others 25 m (204 m the
/// eight), 3.38 m wide and 3.69 m high, on the 1,435 mm gauge, a WPS208
/// single-arm pantograph (raised to 4.74 m) in its streamlined shield on cars 2 and 7, both
/// towards the middle of the set. Pale grey with a blue stripe and a
/// dark grey window band; the long nose's back and all eight roofs in
/// one grey blue (``Map3DPalette/shinkansen500RoofBlue``). No company mark,
/// lettering or number is drawn.
public enum Map3DShinkansen500 {
    /// The cars the game draws, each with its cab (if it has one) at +x;
    /// a middle car's +x end the end towards car 1.
    public enum Unit: String, CaseIterable, Sendable {
        /// Cars 1 and 8 (8 turned round).
        case cab = "shinkansen-500-cab"
        /// Cars 3, 4 and 5.
        case middle = "shinkansen-500-mid"
        /// Car 2, its pantograph at the car 3 end.
        case middlePantograph = "shinkansen-500-mid-panto"
        /// Car 6, one door at the car 5 end.
        case car6 = "shinkansen-500-mid-car6"
        /// Car 7 (turned round), its pantograph at the car 6 end.
        case car7 = "shinkansen-500-mid-panto-car7"

        public var isCab: Bool { self == .cab }
    }

    /// The key of its set (``Map3DTrainSet``).
    public static let key = "shinkansen500"

    /// How many cars its trains have: a V set's eight.
    public static let cars = 8

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: bodySilver, door,
    /// blueBand, windowBand, shieldGrey, steel, dark, glass, headlamp,
    /// taillamp, rail, insulator, cab_glass, roofBlue. The studio matched
    /// each but the last to an existing colour from its photographs: the
    /// tanks' pale steel for the
    /// body and the doors, the canopies' blue, the slate roof tile's dark
    /// grey for the window band, the MTR's roof silver for the gangways'
    /// rims, steel for the pantograph shields and the bogies, dark, the
    /// trains' glass and the game's two lamps; decision 2169: the rails'
    /// steel for the wheels' webs, concrete for the pantograph's
    /// insulators and the trains' glass again for the cab's; decision 2272:
    /// the grey blue of the nose's back and the roofs, the one new colour
    /// (``Map3DPalette/shinkansen500RoofBlue``).
    static let meshPalette: [UInt32] = [
        Map3DPalette.tankSteel, Map3DPalette.tankSteel, Map3DPalette.canopy, Map3DPalette.slateRoofTile,
        Map3DPalette.mtrRoofSilver, Map3DPalette.steel, Map3DPalette.dark, Map3DTrainStyle.glass,
        Map3DTrainStyle.headlamp, Map3DPalette.lantern, Map3DPalette.rail, Map3DPalette.concrete, Map3DTrainStyle.glass,
        Map3DPalette.shinkansen500RoofBlue,
    ]

    /// The palette index of the glass: its faces, and only they, are the
    /// windows the game lights at night.
    static let glassIndex = 7

    /// Decision 2169: the palette index of the cab's glass and the crew
    /// doors' windows: glass by day, dark at night (``cabReach``).
    static let cabGlassIndex = 12

    /// How far from a lamp end the night's lit windows stop
    /// (``Map3DTrainLights/cabReach(for:)``): the crew doors are behind the
    /// 10.5 m nose, their windows from 1.58 m ahead of the car's middle on,
    /// the saloon's first window ending 0.55 m ahead of it. The line falls
    /// between them, 1 m ahead (decision 2169).
    static let cabReach: Float = 12.5

    /// `unit`'s car, its cab (if it has one) at +x; `far`, the light
    /// version drawn from 500 m out (decision 420). `nil` if its mesh does
    /// not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex,
                                               cabGlass: cabGlassIndex)
    }

    /// Decision 782: its set, near and far, its showcase row (eight cars)
    /// and its cars' triangles (1,240 to 10,282, decision 2169) and
    /// lengths (24.96 and 26.98 m).
    static let registration = Map3DTrainRegistration(
        id: "shinkansen500",
        sets: [Map3DTrainSet.shinkansen500(), .shinkansen500(far: true)],
        showcase: [
            Map3DShowcase.Entry(key, "JR West 500 series 7000", "JR 西日本 500 系 7000 番台", .japan, cars: cars, fixed: true,
                                gauge: 1.435),
        ],
        triangles: 1_200...10_400, length: 24.9...27.0)
}

/// Decision 2272: the 500 series' grey blue (グレイッシュブルー), from behind
/// the nose's silver lip, round the canopy and along the roofs of all eight
/// cars. Lighter and greyer than the waist line's ``canopy``; its hue is
/// that of photographs in daylight. Not in ``Map3DLook``'s kept colours:
/// the trains are never passed through it.
extension Map3DPalette {
    public static let shinkansen500RoofBlue = Map3DColor.rgb(0x84A1D6)
}

extension Map3DTrainSet {
    /// Decision 1291: the 500 series 7000 (``Map3DShinkansen500``), always
    /// a V set's eight cars whatever the train's count: car 1 leading, car
    /// 2 with its pantograph (``Cars/pantograph``), cars 3 to 5, car 6
    /// (``Cars/centre``), car 7 turned round so that its pantograph faces
    /// the middle as car 2's does (``Cars/fourth``), and car 8 turned round
    /// at the back (decision 541's ``cycleFromFront``). The front's white
    /// lamps and the back's red ones lit (``litEnd(_:leading:)``). Not yet
    /// on a line: the Sanyo Shinkansen keeps its N700S and 700 series.
    static func shinkansen500(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DShinkansen500.key
        return Map3DTrainSet(key: far ? key + "Far" : key, cycle: [.pantograph, .middle, .middle, .middle, .centre, .fourth],
                             cycleFromFront: true, ownLengths: true, fixedCars: Map3DShinkansen500.cars,
                             far: far ? nil : key + "Far") {
            func model(_ unit: Map3DShinkansen500.Unit) -> Map3DModelPack.Model {
                // A unit that fails to decode draws as a plain car of its
                // length rather than nothing.
                Map3DShinkansen500.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit.isCab).model(named: unit.rawValue)
            }
            let cab = model(.cab)
            return Cars(head: litEnd(cab, leading: true), middle: model(.middle), tail: litEnd(cab.turned, leading: false),
                        single: nil, pantograph: model(.middlePantograph), centre: model(.car6), fourth: model(.car7).turned)
        }
    }
}

extension Map3DShinkansen500 {
    static var encoded: [String: String] { Map3DMeshData.Map3DShinkansen500Mesh.encoded }
}
