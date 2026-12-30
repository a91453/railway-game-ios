import Foundation
import Map3DMeshData

/// Decision 2450: the Alishan Forest Railway's new mountain train, Evi
/// (森里號), beside the classic DL-38 train (``Map3DAlishan``), which stays:
/// a look of its own for the same `ALISHAN` type, no type, save or rule of
/// GameCore's. The studio's three units on 762 mm track
/// (`game-art-previews/docs/art/tw-train-afr-evi-senli-2026-12`; lessons in
/// `docs/studio/lessons/tw-train-afr-evi-senli.md`), written in with
/// `tools/train-models/glb_to_swift.py --pack` in millimetres, no triangle
/// lost.
///
/// Metres, +X the front, +Y left, +Z up, the rail at z 0. Coupled as they
/// are, none turned round: the diesel locomotive (10.400 m) with its short
/// nose ahead, the coaches (13.000 m) and the driving trailer (13.000 m),
/// whose own cab is its -X end; six cars make 75.4 m. The lamps are at those
/// two free ends alone, so a train pushed up the mountain
/// (``Map3DPushPull``) shows white at the driving trailer and red at the
/// locomotive (``Map3DTrainLights``).
public enum Map3DAlishanEvi {
    public enum Unit: String, CaseIterable, Sendable {
        /// The DL-61 to DL-63 diesel-hydraulic locomotive.
        case head = "evi-head"
        /// A coach, one door a side near its back.
        case middle = "evi-middle"
        /// The driving trailer, its cab at the back end.
        case tail = "evi-tail"

        /// Over its couplers, metres.
        public var pitch: Float { self == .head ? 10.4 : 13 }
        /// Its roof above the rail, metres.
        public var height: Float { self == .head ? 3.18 : 3.13 }
    }

    public static let key = "alishanEvi"
    /// The locomotive and five coaches; laid as well with fewer or more.
    public static let cars = 6

    /// In the mesh's order: red, redShade, gold, champagne, roofSilver,
    /// silver, steel, darkSteel, iron, charcoal, roofGrey, glass, cabGlass,
    /// headlamp, taillamp, amber, copper.
    static let meshPalette: [UInt32] = [
        Map3DPalette.eviRed, Map3DPalette.eviRedShade, Map3DPalette.eviGold, Map3DPalette.eviChampagne,
        Map3DPalette.eviRoofSilver, Map3DPalette.eviSilver, Map3DPalette.eviSteel, Map3DPalette.eviDarkSteel,
        Map3DPalette.eviIron, Map3DPalette.eviCharcoal, Map3DPalette.eviRoofGrey,
        Map3DTrainStyle.glass, Map3DTrainStyle.glass, Map3DPalette.tunnelLamp, Map3DPalette.lantern,
        Map3DPalette.eviAmber, Map3DPalette.eviCopper,
    ]
    /// The saloon windows, the only glass lit at night. The cabs' (the next
    /// index) shares the colour and stays dark.
    static let glassIndex = 11

    /// `unit`'s car, its lamps unlit.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let data = Map3DAlishanEviMesh.bytes(name) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    static let registration = Map3DTrainRegistration(
        id: key,
        sets: [Map3DTrainSet.alishanEvi(), .alishanEvi(far: true)],
        showcase: [Map3DShowcase.Entry(key, "Alishan Evi (Senli)", "森里號（Evi）", .other, cars: cars, most: 8, gauge: 0.762)],
        triangles: 1_000...7_000, length: 10.39...13.01)
}

extension Map3DPalette {
    // Decision 2450: Evi's own colours, matched to photographs by the studio.
    static let eviRed = Map3DColor.rgb(0xBA2A2E)
    static let eviRedShade = Map3DColor.rgb(0x861B20)
    static let eviGold = Map3DColor.rgb(0xC2B078)
    static let eviChampagne = Map3DColor.rgb(0xC8B782)
    static let eviRoofSilver = Map3DColor.rgb(0xB5AC9A)
    static let eviSilver = Map3DColor.rgb(0xA9ACAE)
    static let eviSteel = Map3DColor.rgb(0x888C8F)
    static let eviDarkSteel = Map3DColor.rgb(0x404346)
    static let eviIron = Map3DColor.rgb(0x55585B)
    /// The forest railway's black: no shade of the trains' glass
    /// (``Map3DTrainLights/isGlass(_:)``), or it would light at night.
    static let eviCharcoal = Map3DColor.rgb(0x1F2123)
    static let eviRoofGrey = Map3DColor.rgb(0x4C4E51)
    static let eviAmber = Map3DColor.rgb(0xF2A22A)
    static let eviCopper = Map3DColor.rgb(0xB98470)
}

extension Map3DTrainSet {
    /// Decision 2450: Evi, the locomotive ahead with its headlamps lit, the
    /// coaches, and the driving trailer behind with its red lamps lit.
    static func alishanEvi(far: Bool = false) -> Map3DTrainSet {
        let key = Map3DAlishanEvi.key
        return Map3DTrainSet(key: far ? key + "Far" : key, ownLengths: true, far: far ? nil : key + "Far") {
            func car(_ unit: Map3DAlishanEvi.Unit) -> Map3DModelPack.Model {
                Map3DAlishanEvi.model(unit, far: far)
                    ?? Map3DTrainShell(style: Map3DTrainStyle.all[0], cab: unit != .middle).model(named: unit.rawValue + (far ? "-far" : ""))
            }
            return Cars(head: Map3DTRADiesel.litEnds(car(.head), front: true, back: false), middle: car(.middle),
                        tail: Map3DTRADiesel.litEnds(car(.tail), front: false, back: true), single: nil)
        }
    }
}
