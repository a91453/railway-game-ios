import Foundation
import Map3DMeshData

/// Decision 1132: the Kaohsiung light rail's first fleet, CAF's Urbos 3
/// (the first phase's nine trains), as the local studio modelled it from
/// photographs (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/klrt-caf-citadis-2026-12/revision-2`, its
/// `tools/build.py`; lessons in `docs/studio/lessons/klrt-caf-citadis.md`),
/// written here by `tools/train-models/glb_to_swift.py` (``encoded``). It
/// takes the place of decision 496's drawn modules (#1506's, some 20,600
/// to 21,300 triangles a half train).
///
/// The real train: five modules C1 S1 R S2 C2, 34.166 m over the
/// couplers, 2.65 m wide, its folded charging collector 3.58 m high (it
/// runs without overhead wire), on the 1,435 mm gauge, a cab at each end,
/// the two suspended modules without wheels. White with a deep pine-green
/// ring round its sloping nose and green diagonals along its sides. One
/// model the whole train, the cut between its two halves at x 0 (no
/// triangle crosses it). No company mark, lettering, number or destination
/// text is drawn.
public enum Map3DKaohsiungCAF {
    /// The key of its sets (``Map3DTrainSet``).
    static let key = "klrtCAF"

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: white, roof, steel, dark,
    /// mask, glass, headlamp, taillamp, klrtGreen. The tile white, the
    /// Hong Kong trains' roof silver, the palette's steel and dark, the
    /// charcoal window band, the trains' glass, the lamps and the new
    /// Kaohsiung light rail green.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite, Map3DPalette.mtrRoofSilver, Map3DPalette.steel, Map3DPalette.dark,
        Map3DPalette.mtrCharcoal, Map3DTrainStyle.glass, Map3DPalette.tunnelLamp, Map3DPalette.lantern,
        Map3DPalette.klrtGreen,
    ]

    /// The palette index of the studio's glass material: its faces, and
    /// only they, are the windows the game lights at night.
    static let glassIndex = 5

    /// The whole train, its front cab at +x; `far`, the light version
    /// drawn from 500 m out. `nil` if its mesh does not decode.
    public static func model(far: Bool = false) -> Map3DModelPack.Model? {
        let name = far ? "klrt-caf-urbos3-far" : "klrt-caf-urbos3"
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }
}

extension Map3DPalette {
    /// Decision 1132: the Kaohsiung light rail's deep pine green (#3D6F5E,
    /// the middle of six photographs' lit green, L* 34.5 to 51.7, C* 13.9
    /// to 25.2), which no colour of the palette is near (the nearest, the
    /// gym green, is ΔE 14.1 away); a real train colour, as the owner's rule
    /// of 2026-12-03 has it.
    public static let klrtGreen = Map3DColor.rgb(0x3D6F5E)
}

extension Map3DKaohsiungCAF {
    static var encoded: [String: String] { Map3DMeshData.Map3DKaohsiungCAFMesh.encoded }
}
