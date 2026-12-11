import Foundation
import Map3DMeshData

/// EMD G22U / TRA R100: R122 orange era and R123 Breezy Blue, 22 January 2023.
/// Metres, +X the SHORT hood (cab) end, +Y left looking toward +X, +Z up,
/// rail Z=0; the TTSB class envelope 15.800 x 2.950 x 3.920 m.
/// Decision 1131: the local studio's locomotive
/// (`a91453/railway-assets-private-2`
/// `game-art-previews/docs/art/tra-e1000-r100-2026-12/revision-1`, #999,
/// reviewed three rounds; decision 1302: its `revision-2`, #1339, the
/// exhaust behind the cab, solid pilots, its black parts all `dark`;
/// lessons in `docs/studio/lessons/tra-e1000-r100.md`),
/// written in with `tools/train-models/glb_to_swift.py` (``encoded``), in
/// place of the drawn recipe: the cab at x 4.42–6.36, the short hood's
/// visible 1.00 m, the long hood's top at 3.70 m, from `r100-side.jpg`.
/// One mesh for both liveries: its body and roof slots take each
/// livery's colours.
public enum Map3DR100 {
    public enum Livery: String, CaseIterable, Sendable {
        case orange, breezyBlue
        public var identifier: String {
            self == .orange ? "tra-r100-r122-orange-locomotive" : "tra-r100-r123-breezy-blue-locomotive"
        }
        public var representativeNumber: String { self == .orange ? "R122" : "R123" }
        public var body: UInt32 { self == .orange ? Map3DPalette.e500Orange : Map3DPalette.r100BreezyNavy }
        /// R123's documented 2019 restoration painted the roof navy as well;
        /// the ordinary orange-era R122 keeps its grey roof.
        public var roof: UInt32 { self == .orange ? Map3DPalette.r100Roof : Map3DPalette.r100BreezyRoof }
    }
    public static let length: Float = 15.8
    public static let width: Float = 2.95
    public static let height: Float = 3.92
    /// The A1A-A1A bogies: each three axles 1.65 m apart (the studio's
    /// third round, from the photographs).
    public static let bogieCentres: [Float] = [-4.55, 4.55]
    public static let axleOffsets: [Float] = [-1.65, 0, 1.65]

    /// The colours of the mesh's palette indices for `livery`, in the
    /// order `glb_to_swift.py --materials` gave them: r100_body, r100_roof,
    /// r100_white, warning_yellow, glass, steel, dark, headlamp, taillamp.
    static func meshPalette(_ livery: Livery) -> [UInt32] {
        [livery.body, livery.roof, Map3DPalette.tileWhite, Map3DPalette.warningYellow, Map3DTrainStyle.glass,
         Map3DPalette.steel, Map3DPalette.tymetroDark, Map3DPalette.tunnelLamp, Map3DPalette.lantern]
    }
    static let glassIndex = 4

    /// The locomotive in `livery`, near or `far` (from 500 m out).
    public static func model(livery: Livery = .orange, far: Bool = false) -> Map3DModelPack.Model {
        let file = "tra-r100-locomotive" + (far ? "-far" : "")
        guard let text = encoded[file], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters),
              let model = Map3DRedCommuter.decodedMesh([UInt8](data), named: livery.identifier + (far ? "-far" : ""),
                                                       palette: meshPalette(livery), glass: glassIndex)
        else { preconditionFailure("\(file): its mesh does not decode") }
        return model
    }
}

extension Map3DPalette {
    /// Decision 1131: the R100's grey roof in the orange era (the old
    /// recipe's and the studio's #727B81; no palette grey within ΔE 4).
    public static let r100Roof = Map3DColor.rgb(0x727B81)
    /// Decision 1131 (decision 541's R123): the Breezy Blue R100's navy
    /// body and its navy roof of the 2019 restoration, kept from the
    /// recipe the studio matched.
    public static let r100BreezyNavy = Map3DColor.rgb(0x243E59)
    public static let r100BreezyRoof = Map3DColor.rgb(0x30475C)
}

extension Map3DR100 {
    static var encoded: [String: String] { Map3DMeshData.Map3DR100Mesh.encoded }
}
