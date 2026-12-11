import Foundation
import Map3DMeshData

/// TRA E500 electric locomotive (Toshiba), a cab at each end, the +X cab
/// leading. Decision 1137: the local studio's locomotive
/// (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tra-e500-chukuang-2026-12/revision-1`,
/// #1007, reviewed by another family; decision 1302: its `revision-3`,
/// #1355, the cab roofs and their air-conditioner hoods lowered, louvres,
/// lamps and bogies redrawn from the photographs; lessons in
/// `docs/studio/lessons/tra-e500-chukuang.md`), written in with
/// `tools/train-models/glb_to_swift.py` (``encoded``), in place of the
/// drawn recipe of `tools/e500-refresh`. Metres, +Y left, +Z up, the rail
/// at z 0; 20.770 x 2.759 x 5.379 m (the real body's width, its
/// pantograph raised), two Co-Co bogies.
public enum Map3DE500 {
    /// Decision 1046: the real E500's orange; the game's teal is a paint
    /// (``TrainPaintTaiwan/tealE500``).
    public static let bodyColor = Map3DPalette.e500Orange
    /// The dark band round the cab's roof.
    public static let maskColor = Map3DPalette.dark
    /// The drawn push-pull coach's glass (``Map3DPPPassenger/glassColor``);
    /// the studio's mesh marks its own panes ``Map3DTrainStyle/glass``, as
    /// the other studio trains do.
    public static let glassColor = Map3DColor.shaded(Map3DPalette.glazing, 0.5)

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: e500_body, cab_band,
    /// roof_panel, dark_charcoal, steel, axlebox, mask, glass, headlamp,
    /// taillamp (decision 1137: the studio's photo-matched colours, an
    /// existing colour where one is within ΔE 4).
    static let meshPalette: [UInt32] = [
        bodyColor, maskColor, Map3DPalette.e500Roof, Map3DPalette.tymetroDark, Map3DPalette.tymetroSteel,
        Map3DPalette.roofSlate, Map3DPalette.tamatebakoBlack, Map3DTrainStyle.glass, Map3DPalette.tunnelLamp, Map3DPalette.lantern,
    ]
    static let glassIndex = 7

    /// The locomotive, near or `far` (from 500 m out), its front (+X)
    /// headlamps lit as the recipe's were; turned round at the back of a
    /// push-pull set, they light its back end.
    public static func model(far: Bool = false) -> Map3DModelPack.Model {
        let file = "tra-e500-locomotive" + (far ? "-far" : "")
        guard let text = encoded[file], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let model = Map3DRedCommuter.decodedMesh([UInt8](data), named: far ? "e500-far" : "e500",
                                                       palette: meshPalette, glass: glassIndex)
        else { preconditionFailure("\(file): its mesh does not decode") }
        return Map3DTRADiesel.litEnds(model, front: true, back: false)
    }
}

extension Map3DE500 {
    static var encoded: [String: String] { Map3DMeshData.Map3DE500Mesh.encoded }
}
