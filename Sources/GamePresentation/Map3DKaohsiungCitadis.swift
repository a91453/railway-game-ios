import Foundation
import Map3DMeshData

/// Decision 1132: the Kaohsiung light rail's second fleet, Alstom's
/// Citadis 305 (the second phase's fifteen trains), as the local studio
/// modelled it from photographs (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/klrt-caf-citadis-2026-12/revision-3`, whose
/// far version is cut down so each half train's far is under half its near
/// one; see ``Map3DKaohsiungCAF``), written here by
/// `tools/train-models/glb_to_swift.py` (``encoded``). It takes the place of
/// decision 496's drawn modules (#1506's, some 15,300 to 15,700 triangles a
/// half train).
///
/// The real train: five modules M1 SC1 NP SC2 M2, 33.40 m over the
/// couplers, 2.65 m wide, its folded charging collector 3.58 m high, on the
/// 1,435 mm gauge, a cab at each end, the two suspended modules without
/// wheels. White with an upright all-black face in a thin green frame and
/// green bands slanting along its sides. One model the whole train, the
/// cut between its two halves at x 0 (no triangle crosses it). No company
/// mark, lettering, number or destination text is drawn.
public enum Map3DKaohsiungCitadis {
    /// The key of its sets (``Map3DTrainSet``).
    static let key = "klrtCitadis"

    /// The whole train, its front cab at +x; `far`, the light version
    /// drawn from 500 m out. `nil` if its mesh does not decode. Its
    /// palette is the CAF's (``Map3DKaohsiungCAF/meshPalette``): the same
    /// nine materials in the same order.
    public static func model(far: Bool = false) -> Map3DModelPack.Model? {
        let name = far ? "klrt-alstom-citadis305-far" : "klrt-alstom-citadis305"
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: Map3DKaohsiungCAF.meshPalette,
                                            glass: Map3DKaohsiungCAF.glassIndex)
    }
}

extension Map3DKaohsiungCitadis {
    static var encoded: [String: String] { Map3DMeshData.Map3DKaohsiungCitadisMesh.encoded }
}
