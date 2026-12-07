import Foundation
import Map3DMeshData

/// Decision 1122: the Danhai light rail's train, CRRC Taiwan's five-module
/// low-floor car (the line's "Wuxingzhe"), as the local studio modelled it
/// from photographs (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/ntpc-lrt-danhai-ankeng-2026-12/revision-4`,
/// its `tools/build_far.py` over revision-3's `tools/build.py`; lessons in
/// `docs/studio/lessons/ntpc-lrt-danhai-ankeng.md`), written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``). It takes the place of
/// decision 496's drawn modules (#1533's, some 25,000 triangles a half
/// train).
///
/// The real train: five modules 34.45 m over the couplers, 2.65 m wide,
/// 3.40 m to its roof and 4.65 m to its raised pantograph, on the 1,435 mm
/// gauge, a cab at each end. White with sea-blue cab ends and a wave band
/// along its skirt. One model the whole train, the cut between its two
/// halves at x 0 (no triangle crosses it). No company mark, lettering,
/// number or destination text is drawn.
public enum Map3DDanhaiLRT {
    /// The key of its sets (``Map3DTrainSet``).
    static let key = "danhaiLRT"

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: white, roof, steel, dark,
    /// mask, glass, headlamp, taillamp, danhaiBlue, danhaiWave. The tile
    /// white, the Hong Kong trains' roof silver, the palette's steel and
    /// dark, the charcoal window band, the trains' glass, the lamps, the
    /// water's sea blue and the new wave blue of its skirt.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite, Map3DPalette.mtrRoofSilver, Map3DPalette.steel, Map3DPalette.dark,
        Map3DPalette.mtrCharcoal, Map3DTrainStyle.glass, Map3DPalette.tunnelLamp, Map3DPalette.lantern,
        Map3DPalette.water, Map3DPalette.danhaiWave,
    ]

    /// The palette index of the studio's glass material: its faces, and
    /// only they, are the windows the game lights at night.
    static let glassIndex = 5

    /// The whole train, its front cab at +x; `far`, the light version
    /// drawn from 500 m out. `nil` if its mesh does not decode.
    public static func model(far: Bool = false) -> Map3DModelPack.Model? {
        let name = far ? "ntpc-lrt-danhai-far" : "ntpc-lrt-danhai"
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }
}

extension Map3DPalette {
    /// Decision 1122: the Danhai train's deep sea-blue wave band (the
    /// photographs' shaded waves, #54B6D6), which no colour of the palette
    /// is near; a real train colour, as the owner's rule of 2026-12-03 has it.
    public static let danhaiWave = Map3DColor.rgb(0x54B6D6)
}

extension Map3DDanhaiLRT {
    static var encoded: [String: String] { Map3DMeshData.Map3DDanhaiLRTMesh.encoded }
}
