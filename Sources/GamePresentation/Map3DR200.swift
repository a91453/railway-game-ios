import Foundation
import Map3DMeshData

/// TRA R200 (Stadler), its ordinary white and navy service livery.
/// Decision 1130: the local studio's locomotive
/// (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tra-breezy-blue-r200-2026-12/revision-1`,
/// #985, reviewed twice; decision 1302: its `revision-2`, #1349, the
/// two-part sloped noses, the V-bottomed black mask, framed nose lamps
/// and the flat cab roofs over the doors; lessons in
/// `docs/studio/lessons/tra-breezy-blue-r200.md`), written in with
/// `tools/train-models/glb_to_swift.py` (``encoded``), in place of #1589's
/// drawn recipe. Metres, +X the end with the three radiator fans, +Y left,
/// +Z up, the rail at z 0; 20.010 x 2.852 x 4.080 m, the published size.
/// A cab at each end, a Co-Co bogie under each.
public enum Map3DR200 {
    public static let ids = ["tra-r200-r216-locomotive", "tra-r200-r216-locomotive-far"]
    /// The cabs' white and the body's navy (decision 1130: the studio's
    /// photo-matched colours, both already in the palette).
    public static let white = Map3DPalette.tileWhite
    public static let navy = Map3DPalette.kyushuNavy

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: white, navy, roof, mask,
    /// dark, hardware, glass, headlamp, taillamp.
    static let meshPalette: [UInt32] = [
        white, navy, Map3DPalette.roofSlate, Map3DPalette.dark, Map3DPalette.mtrCharcoal, Map3DPalette.steel,
        Map3DTrainStyle.glass, Map3DPalette.tunnelLamp, Map3DPalette.lantern,
    ]
    static let glassIndex = 6

    /// The locomotive, near or `far` (from 500 m out), its lamps unlit;
    /// a train lights its front ones (``Map3DTRADiesel/litEnds(_:front:back:)``).
    public static func model(far: Bool = false) -> Map3DModelPack.Model {
        let name = ids[far ? 1 : 0], file = "tra-r200-locomotive" + (far ? "-far" : "")
        guard let text = encoded[file], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let model = Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
        else { preconditionFailure("\(file): its mesh does not decode") }
        return model
    }

    /// The locomotive at the head of a train: its front (+x) headlamps lit.
    static func leading(far: Bool) -> Map3DModelPack.Model {
        Map3DTRADiesel.litEnds(model(far: far), front: true, back: false)
    }
}

extension Map3DR200 {
    static var encoded: [String: String] { Map3DMeshData.Map3DR200Mesh.encoded }
}
