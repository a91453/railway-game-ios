import Foundation
import Map3DMeshData

/// TRA E1000 single-cab power car of the push-pull Tze-Chiang, its cab at
/// +X. Decision 1131: the local studio's car
/// (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tra-e1000-r100-2026-12/revision-1`, #999,
/// reviewed three rounds; decision 1302: its `revision-2`, #1339, the
/// round nose's lamp recesses, two separate windscreens on a silver
/// pillar, the bogies redrawn; lessons in `docs/studio/lessons/tra-e1000-r100.md`),
/// written in with `tools/train-models/glb_to_swift.py` (``encoded``), in
/// place of the drawn recipe of `docs/art/e1000-pp-2026-10-26`. Metres,
/// +Y left, +Z up, the rail at z 0; 17.211 m between the couplers, its
/// rear pantograph raised.
public enum Map3DE1000 {
    public static let couplingHalfLength: Float = 8.6055
    public static let bodyHalfLength: Float = 8.25
    /// The cab's and the gangway's glass, marked face by face.
    public static let glassColor = Map3DTrainStyle.glass

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: power_silver, pp_orange,
    /// red_stripe, grille, glass, steel, dark, warning_yellow, headlamp,
    /// taillamp (decision 1131: the studio's photo-matched colours).
    static let meshPalette: [UInt32] = [
        Map3DPalette.emu3000Shoulder, Map3DPalette.pushPullOrange, Map3DPalette.pushPullRed, Map3DPalette.tamatebakoBlack,
        Map3DTrainStyle.glass, Map3DPalette.steel, Map3DPalette.tymetroDark, Map3DPalette.warningYellow,
        Map3DPalette.tunnelLamp, Map3DPalette.lantern,
    ]
    static let glassIndex = 4

    /// The power car, near or `far` (from 500 m out).
    public static func model(far: Bool = false) -> Map3DModelPack.Model {
        let file = "tra-e1000-power-car" + (far ? "-far" : "")
        guard let text = encoded[file], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let model = Map3DRedCommuter.decodedMesh([UInt8](data), named: far ? "e1000-far" : "e1000",
                                                       palette: meshPalette, glass: glassIndex)
        else { preconditionFailure("\(file): its mesh does not decode") }
        return model
    }
}

extension Map3DPalette {
    /// Decision 1131: the push-pull Tze-Chiang's red lines under the
    /// orange (the studio's #CF162A, from the photographs' #E6022C, a
    /// little less saturated to sit in the trains' gamut; no palette red
    /// was within ΔE 9).
    public static let pushPullRed = Map3DColor.rgb(0xCF162A)
    /// Decision 1131: the yellow of the E1000's skirt ends and the R100's
    /// pilot stripes (the studio's, from the photographs' #FFB002 in
    /// shade).
    public static let warningYellow = Map3DColor.rgb(0xE8BC35)
}

extension Map3DE1000 {
    static var encoded: [String: String] { Map3DMeshData.Map3DE1000Mesh.encoded }
}
