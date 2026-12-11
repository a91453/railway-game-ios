import Foundation
import Map3DMeshData

/// TRA Chu-Kuang automatic-door coach (the 10400–10600 shells), its
/// 1-end at +X. Decision 1137: the local studio's coach
/// (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tra-e500-chukuang-2026-12/revision-1`,
/// #1007, reviewed by another family; decision 1302: its `revision-3`,
/// #1355, the same coach as the reviewed second round, with silver window
/// frames, its aluminium transoms and three-tone bands; lessons in
/// `docs/studio/lessons/tra-e500-chukuang.md`), written in with
/// `tools/train-models/glb_to_swift.py` (``encoded``), in place of
/// #1306's drawn recipe. Metres, +Y left, +Z up, the rail at z 0;
/// 20.000 x 2.885 x 3.797 m, two two-axle bogies, a recessed door at each
/// end of each side.
public enum Map3DChuKuangPassenger {
    /// The end walls' outer faces (the gangways reach the couplers at ±10).
    public static let bodyHalfLength: Float = 9.65
    public static let couplingHalfLength: Float = 10.0
    /// Decision 1046: the real coaches' orange; the navy of decision 430
    /// is a paint (``Map3DPalette/chuKuangNavy``).
    public static let bodyColor = Map3DPalette.chuKuangOrange
    /// The studio trains' glass, marked pane by pane (decision 1137).
    public static let glassColor = Map3DTrainStyle.glass
    /// The line under the windows (the studio's; decision 1137).
    public static let creamColor = Map3DColor.rgb(0xECE2BC)

    /// Decision 953: the coach's paints. Decision 1137: the studio's shell
    /// paints three parts apart: the `body` below the windows and the
    /// ends, the `line` under the windows, and the `upper` window band.
    /// The roof, frames, glass, gangways and underframe keep their own
    /// colours.
    public struct Paint: Equatable, Sendable {
        public var body: UInt32
        public var line: UInt32
        public var upper: UInt32
        /// Decision 1137: the real Chu-Kuang's cream above, a white line
        /// under the windows, orange below (decision 1046 had it orange
        /// all over).
        public static let chuKuang = Paint(body: bodyColor, line: creamColor, upper: Map3DPalette.thirdRailCover)
        /// Decision 953: the Formosa Star's, ``TrainLivery/formosaStar``'s
        /// pink all over and its deep pink line.
        public static let formosaStar = Paint(body: Map3DColor.rgb(UInt32(TrainLivery.formosaStar.body!)),
                                              line: Map3DColor.rgb(UInt32(TrainLivery.formosaStar.stripe!)),
                                              upper: Map3DColor.rgb(UInt32(TrainLivery.formosaStar.body!)))
        /// Decision 1137: the Ming-Ri's coaches, rebuilt from the same
        /// shells (``TrainLivery/mingRi``): charcoal above, the thin
        /// orange line left under the windows and a charcoal waist line,
        /// orange below.
        public static let mingRi = Paint(body: Map3DColor.rgb(UInt32(TrainLivery.mingRi.stripe!)),
                                         line: Map3DColor.rgb(UInt32(TrainLivery.mingRi.body!)),
                                         upper: Map3DColor.rgb(UInt32(TrainLivery.mingRi.body!)))
    }

    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: ck_body, ck_waist,
    /// ck_upper (the three a ``Paint`` sets), roof_silver, dark_charcoal,
    /// steel, axlebox, mask, glass (decision 1137: the studio's
    /// photo-matched colours, an existing colour where one is within ΔE 4),
    /// frame (decision 1302: the third round's silver window frames and
    /// transoms, the studio's tankSteel; no paint changes it).
    static func meshPalette(_ paint: Paint) -> [UInt32] {
        [paint.body, paint.line, paint.upper, Map3DPalette.mtrSilver, Map3DPalette.tymetroDark,
         Map3DPalette.tymetroSteel, Map3DPalette.roofSlate, Map3DPalette.tamatebakoBlack, glassColor,
         Map3DPalette.tankSteel]
    }
    static let glassIndex = 8

    /// The coach, near or `far` (from 500 m out), in `paint`.
    public static func model(far: Bool = false, paint: Paint = .chuKuang) -> Map3DModelPack.Model {
        let file = "tra-chukuang-coach" + (far ? "-far" : "")
        let livery = paint == .chuKuang ? "" : paint == .formosaStar ? "star-" : paint == .mingRi ? "mingri-" : "painted-"
        guard let text = encoded[file], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let model = Map3DRedCommuter.decodedMesh([UInt8](data), named: "chukuang-" + livery + "standard" + (far ? "-far" : ""),
                                                       palette: meshPalette(paint), glass: glassIndex)
        else { preconditionFailure("\(file): its mesh does not decode") }
        return model
    }
}

extension Map3DChuKuangPassenger {
    static var encoded: [String: String] { Map3DMeshData.Map3DChuKuangPassengerMesh.encoded }
}
