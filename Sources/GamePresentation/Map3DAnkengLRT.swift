import Foundation
import Map3DMeshData

/// Decision 1122: the Ankeng light rail's train, the same CRRC Taiwan
/// five-module car as Danhai's in its own champagne gold, as the local
/// studio modelled it from photographs (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/ntpc-lrt-danhai-ankeng-2026-12/revision-4`,
/// its `tools/build_far.py` over revision-3's `tools/build.py`; lessons in
/// `docs/studio/lessons/ntpc-lrt-danhai-ankeng.md`), written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``). It takes the place of
/// decision 496's drawn modules (#1533's, some 15,000 triangles a half
/// train).
///
/// The real train: 34.45 m over the couplers, 2.65 m wide, 3.40 m to its
/// roof and 4.65 m to its raised pantograph, on the 1,435 mm gauge, a cab
/// at each end, gold all over. One model the whole train, the cut between
/// its two halves at x 0. No company mark, lettering, number or
/// destination text is drawn.
public enum Map3DAnkengLRT {
    /// The key of its sets (``Map3DTrainSet``).
    static let key = "ankengLRT"

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: roof, steel, dark, mask,
    /// glass, headlamp, taillamp, ankengGold. Danhai's but for the white
    /// and the blues, and the new gold.
    static let meshPalette: [UInt32] = [
        Map3DPalette.mtrRoofSilver, Map3DPalette.steel, Map3DPalette.dark, Map3DPalette.mtrCharcoal,
        Map3DTrainStyle.glass, Map3DPalette.tunnelLamp, Map3DPalette.lantern, Map3DPalette.ankengGold,
    ]

    /// The palette index of the studio's glass material.
    static let glassIndex = 4

    /// The whole train, its front cab at +x; `far`, the light version
    /// drawn from 500 m out. `nil` if its mesh does not decode.
    public static func model(far: Bool = false) -> Map3DModelPack.Model? {
        let name = far ? "ntpc-lrt-ankeng-far" : "ntpc-lrt-ankeng"
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }
}

extension Map3DPalette {
    /// Decision 1122: the Ankeng train's champagne gold (#BCB295, the
    /// studio's second round, a little less saturated than its first
    /// #C4B082 against the photographs' roof, pillars and chin).
    public static let ankengGold = Map3DColor.rgb(0xBCB295)
}

extension Map3DAnkengLRT {
    static var encoded: [String: String] { Map3DMeshData.Map3DAnkengLRTMesh.encoded }
}
