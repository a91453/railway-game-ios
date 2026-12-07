import Foundation
import Map3DMeshData

/// Decision 561: the Taoyuan Airport MRT's cars by their roles; decision
/// 1124: as the local studio modelled them from photographs
/// (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/tymetro-airport-1000-2000-2026-12/revision-2`,
/// its `tools/build.py`; lessons in
/// `docs/studio/lessons/tymetro-airport-1000-2000.md`), written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``). They take the place
/// of #1700's drawn units.
///
/// Five models, each near and far: the commuter 1000's cab car and middle
/// car, the express 2000's cab car and middle car, and the 2000's baggage
/// car (the DMB, its five loading doors solid panels). A cab car is 20.78 m
/// over its couplers, its cab at +x; a middle car 20.25 m; each 3.03 m wide,
/// 3.95 m high over its air conditioning (the DMB 3.91 m), on the rail at 0,
/// with a third-rail shoe and no pantograph. Silver with a grey roof: the
/// 1000 blue with a lilac band over its windows, the 2000 purple with a
/// deep purple band under them. No company mark, lettering, number or
/// destination text is drawn.
public enum Map3DTaoyuanAirport {
    /// Decision 561's roles: the commuter 1000's DMC1 MC1 MC2 DMC2 and the
    /// express 2000's DME1 ME1 ME3 ME4 DMB.
    public enum Role: String, CaseIterable, Sendable {
        case dmc1, mc1, mc2, dmc2, dme1, me1, me3, me4, dmb
        var cab: Bool { [.dmc1, .dmc2, .dme1, .dmb].contains(self) }
        var commuter: Bool { [.dmc1, .mc1, .mc2, .dmc2].contains(self) }
        /// The car's length over its couplers, metres.
        public var pitch: Float { cab ? 20.78 : 20.25 }
        /// The studio's model the role is drawn with: the two middle cars
        /// of the 1000, and the three of the 2000, are one model each.
        public var unit: Unit {
            switch self {
            case .dmc1, .dmc2: .cab1000
            case .mc1, .mc2: .middle1000
            case .dme1: .cab2000
            case .me1, .me3, .me4: .middle2000
            case .dmb: .baggage
            }
        }
    }

    /// The studio's five models.
    public enum Unit: String, CaseIterable, Sendable {
        case cab1000 = "tymetro-1000-cab", middle1000 = "tymetro-1000-mid"
        case cab2000 = "tymetro-2000-cab", middle2000 = "tymetro-2000-mid"
        case baggage = "tymetro-2000-dmb"
    }

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: silver, roof, steel, blue,
    /// lilac, purple, deep_purple, hardware, dark, mask, glass, headlamp,
    /// taillamp.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tymetroSilver, Map3DPalette.tymetroRoof, Map3DPalette.tymetroSteel, Map3DPalette.tankBlue,
        Map3DPalette.tymetroLilac, Map3DPalette.tymetroPurple, Map3DPalette.tymetroDeepPurple, Map3DPalette.tymetroHardware,
        Map3DPalette.tymetroDark, Map3DPalette.tymetroMask, Map3DTrainStyle.glass, Map3DPalette.tunnelLamp, Map3DPalette.lantern,
    ]

    /// The palette index of the studio's glass material: its faces, and
    /// only they, are the windows the game lights at night.
    static let glassIndex = 10

    /// `unit`'s model; `far`, the light version drawn from 500 m out;
    /// `nil` if its mesh does not decode.
    public static func model(_ unit: Unit, far: Bool = false) -> Map3DModelPack.Model? {
        let name = unit.rawValue + (far ? "-far" : "")
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }

    /// `role`'s car (``Role/unit``).
    public static func model(_ role: Role, far: Bool = false) -> Map3DModelPack.Model? {
        model(role.unit, far: far)
    }
}

extension Map3DPalette {
    /// Decision 561's Airport MRT silver walls, the studio's too (decision 1124).
    public static let tymetroSilver = Map3DColor.rgb(0xC4C9CD)
    /// Decision 561's grey roof.
    public static let tymetroRoof = Map3DColor.rgb(0xADB5BC)
    /// Decision 561's steel grey.
    public static let tymetroSteel = Map3DColor.rgb(0x7A858E)
    /// Decision 561's underframe grey (and, decision 1124, the DMB's solid loading doors).
    public static let tymetroHardware = Map3DColor.rgb(0x4B535C)
    /// Decision 561's wheels and frames.
    public static let tymetroDark = Map3DColor.rgb(0x30363D)
    /// Decision 561's rubber seals.
    public static let tymetroMask = Map3DColor.rgb(0x202329)
    /// Decision 1124: the commuter 1000's pale pink-lilac band over its
    /// windows, sampled from photographs.
    public static let tymetroLilac = Map3DColor.rgb(0xD9C4E6)
    /// Decision 1124: the express 2000's purple brow, cab and band over its windows.
    public static let tymetroPurple = Map3DColor.rgb(0xB57BC8)
    /// Decision 1124: the express's and the DMB's magenta-purple band under their windows.
    public static let tymetroDeepPurple = Map3DColor.rgb(0x9A4FB0)
}

extension Map3DTaoyuanAirport {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaoyuanAirportMesh.encoded }
}
