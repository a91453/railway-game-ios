import Foundation
import Map3DMeshData

/// The local studio's night and leisure company buildings
/// (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/company-buildings-night-leisure-2026-11/revision-1`),
/// written here by `tools/train-models/glb_to_swift.py --centimetres`
/// (``encoded``):
///
/// - `estate-night-theater`: evening theatre with four-column canopy porch,
///   curved auditorium roof and tall rear fly tower
///   (30.0 × 28.0 m, 18.5 m high, 1,120 triangles; far 448);
/// - `estate-sports-arena`: sports arena with buttressed concrete plinth,
///   arched metal roof shell, five exposed steel arch ribs and ridge band
///   (42.0 × 36.0 m, 18.0 m high, 1,668 triangles; far 788);
/// - `estate-onsen-ryokan`: hot-spring inn with L-shaped three-storey main
///   wing, gabled entrance porch and walled open-air bath courtyard
///   (32.0 × 26.0 m, 14.8 m high, 1,636 triangles; far 784).
///
/// Each faces −y (its entrance), its middle at the origin, the ground at
/// z 0. `estate-onsen-ryokan` draws the player's hotel's third look
/// (`PlacedBuildingKind.hotel`, look 2); the theatre and arena are ready
/// to wire once `FUSE-BUILDING-KINDS` adds their `PlacedBuildingKind`
/// cases in GameCore.
enum Map3DEstateNightLeisure {
    /// The models' names in ``encoded``.
    static let nightTheaterName = "estate-night-theater"
    static let nightTheaterFarName = "estate-night-theater-far"
    static let sportsArenaName = "estate-sports-arena"
    static let sportsArenaFarName = "estate-sports-arena-far"
    static let onsenRyokanName = "estate-onsen-ryokan"
    static let onsenRyokanFarName = "estate-onsen-ryokan-far"

    /// The studio's materials (the brief's §4), in the order
    /// `glb_to_swift.py --materials` gave them, each its game colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.terrazzo,          // terrazzo #E3DCCB
        Map3DPalette.redBrick,          // redBrick #B07A62
        Map3DPalette.concrete,          // concrete #CFCBC2
        Map3DPalette.tankSteel,         // tankSteel #C8CDD2
        Map3DPalette.steel,             // steel #8A9099
        Map3DPalette.arcade,            // arcade #6F6A64
        Map3DPalette.roof,              // roof #C4C8D6
        Map3DPalette.dark,              // dark #2B2F36
        Map3DPalette.gold,              // gold #C8A24E
        Map3DPalette.playerRim,         // playerRim #26385C
        Map3DPalette.canopy,            // canopy #2F6DB5
        Map3DPalette.timber,            // timber #9A7657
        Map3DPalette.trunk,             // trunk #8A6A4F
        Map3DPalette.water,             // water #86D3E3
    ]

    /// The model called `name` in the palette's colours; `nil` if it does
    /// not decode. The 32 m wide onsen ryokan uses `perMetre: 100.1` (0.1 %
    /// inset) so 90° Float rotation never exceeds the 32 m hotel plot's ±16 m
    /// boundary by floating-point ulp (-16.000002).
    static func model(_ name: String) -> Map3DModelPack.Model? {
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        let scale: Float = (name == onsenRyokanName || name == onsenRyokanFarName) ? 100.1 : 100
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, perMetre: scale)
    }
}

extension Map3DEstateNightLeisure {
    static var encoded: [String: String] { Map3DMeshData.Map3DEstateNightLeisureMesh.encoded }
}
