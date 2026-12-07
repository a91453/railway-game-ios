import Foundation
import Map3DMeshData

/// Decision 1123: the Wenhu line's two fleets, Matra's VAL256 and
/// Bombardier's 370 (the INNOVIA APM256), as the local studio modelled
/// them from photographs (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/trtc-wenhu-val256-370-2026-12/revision-2`,
/// its `tools/build.py`; lessons in `docs/studio/lessons/trtc-wenhu-val256-370.md`),
/// written here by `tools/train-models/glb_to_swift.py` (``encoded``). They
/// take the place of #1742's drawn units (decision 558).
///
/// Each fleet's pair is an A car and a B car, 13.78 m over their couplers,
/// the VAL256 2.56 m wide and 3.46 m high, the 370 2.54 m and 3.53 m, on
/// rubber tyres with their running surface at 0. The A car's outer end
/// (the automatic coupler, the obstacle bar and the lamps) is at +x, the
/// B car's at -x, the pair's semi-permanent ends between them; the B car
/// carries three small boxes on its roof. White with a blue skirt, the
/// window band pale blue-grey, the 370 with a thin green line over its
/// blue. No company mark, lettering, number or destination text is drawn.
public enum Map3DWenhuTrains {
    /// The colours of the mesh's palette indices, in the order
    /// `glb_to_swift.py --materials` gave them: body, blue, green,
    /// window-band, mask, glass, roof, hardware, frame, rubber, headlamp,
    /// taillamp. The tile white, the line's blue, green, window band and
    /// rubber (decision 558's colours, now in the palette), the palette's
    /// dark, the trains' glass, the Hong Kong trains' roof silver, the
    /// palette's steel, the charcoal frame and the lamps.
    static let meshPalette: [UInt32] = [
        Map3DPalette.tileWhite, Map3DPalette.wenhuBlue, Map3DPalette.wenhuGreen, Map3DPalette.wenhuWindowBand,
        Map3DPalette.dark, Map3DTrainStyle.glass, Map3DPalette.mtrRoofSilver, Map3DPalette.steel,
        Map3DPalette.mtrCharcoal, Map3DPalette.wenhuRubber, Map3DPalette.tunnelLamp, Map3DPalette.lantern,
    ]

    /// The palette index of the studio's glass material: its faces, and
    /// only they, are the windows the game lights at night.
    static let glassIndex = 5

    /// The GLB named `name`'s car, `nil` if its mesh does not decode.
    static func model(named name: String) -> Map3DModelPack.Model? {
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, glass: glassIndex)
    }
}

/// Decision 558: the Wenhu line's VAL256; decision 1123: the studio's.
public enum Map3DWenhuVAL256 {
    /// The pair's two cars: A, its outer end at +x; B, at -x.
    public enum Role: String, CaseIterable, Sendable { case a, b }

    /// `role`'s car; `far`, the light version drawn from 500 m out.
    public static func model(_ role: Role, far: Bool = false) -> Map3DModelPack.Model? {
        Map3DWenhuTrains.model(named: "trtc-wenhu-val256-" + role.rawValue + (far ? "-far" : ""))
    }
}

/// Decision 558: the Wenhu line's 370, the INNOVIA APM256; decision 1123:
/// the studio's.
public enum Map3DWenhuAPM256 {
    /// The pair's two cars: A, its outer end at +x; B, at -x.
    public enum Role: String, CaseIterable, Sendable { case a, b }

    /// `role`'s car; `far`, the light version drawn from 500 m out.
    public static func model(_ role: Role, far: Bool = false) -> Map3DModelPack.Model? {
        Map3DWenhuTrains.model(named: "trtc-wenhu-370-" + role.rawValue + (far ? "-far" : ""))
    }
}

extension Map3DPalette {
    /// Decision 558's Wenhu line blue skirt, the studio's too (decision 1123).
    public static let wenhuBlue = Map3DColor.rgb(0x397BAD)
    /// Decision 558's thin green line of the 370.
    public static let wenhuGreen = Map3DColor.rgb(0x468D63)
    /// Decision 558's pale blue-grey window band (and, decision 1123, the
    /// VAL256's flat air-conditioning covers).
    public static let wenhuWindowBand = Map3DColor.rgb(0xA8B1C1)
    /// Decision 558's near-black of the rubber tyres and the 370's coupler recess.
    public static let wenhuRubber = Map3DColor.rgb(0x24292E)
}

extension Map3DWenhuTrains {
    static var encoded: [String: String] { Map3DMeshData.Map3DWenhuTrainsMesh.encoded }
}
