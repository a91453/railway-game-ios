import Foundation
import Map3DMeshData

/// The local studio's day and work company buildings
/// (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/company-buildings-day-work-2026-11/revision-1`),
/// written here by `tools/train-models/glb_to_swift.py --centimetres`
/// (``encoded``):
///
/// - `estate-morning-market`: traditional morning market with three green
///   gabled bays, brick dado wall, arched gate and red/gold awnings
///   (32.0 × 24.0 m, 10.5 m high, 768 triangles; far 372);
/// - `estate-glass-office`: evening glass office tower with two-storey
///   stone podium, chamfered curtain-wall shaft and recessed crown
///   (26.0 × 24.0 m, 44.0 m high, 1,968 triangles; far 760);
/// - `estate-leisure-farm`: leisure farm with red-brick gambrel barn,
///   twelve-sided silo, steel-frame greenhouse and timber fence
///   (34.0 × 28.0 m, 13.6 m high, 2,006 triangles; far 746).
///
/// Each faces −y (its entrance), its middle at the origin, the ground at
/// z 0; ready to wire into `Map3DScene.Builder.placedKitLayouts` once
/// `FUSE-BUILDING-KINDS` adds their `PlacedBuildingKind` cases in GameCore.
enum Map3DEstateDayWork {
    /// The models' names in ``encoded``.
    static let morningMarketName = "estate-morning-market"
    static let morningMarketFarName = "estate-morning-market-far"
    static let glassOfficeName = "estate-glass-office"
    static let glassOfficeFarName = "estate-glass-office-far"
    static let leisureFarmName = "estate-leisure-farm"
    static let leisureFarmFarName = "estate-leisure-farm-far"

    /// The studio's materials (the brief's §4), in the order
    /// `glb_to_swift.py --materials` gave them, each its game colour.
    static let meshPalette: [UInt32] = [
        Map3DPalette.concrete,          // concrete #CFCBC2
        Map3DPalette.redBrick,          // redBrick #B07A62
        Map3DPalette.terrazzo,          // terrazzo #E3DCCB
        Map3DPalette.sidewalk,          // sidewalk #F7F7F4
        Map3DPalette.dark,              // dark #2B2F36
        Map3DPalette.playerRim,         // playerRim #26385C
        Map3DPalette.hallRoofs[1],      // marketGreen #3C8A5A
        Map3DPalette.trainRed,          // trainRed #8C1C1C
        Map3DPalette.gold,              // gold #C8A24E
        Map3DPalette.officeWalls[0],    // curtainPale #AEBFCC
        Map3DPalette.officeWalls[2],    // curtainSlate #9FB3C2
        Map3DPalette.tankSteel,         // tankSteel #C8CDD2
        Map3DPalette.steel,             // steel #8A9099
        Map3DPalette.roof,              // roof #C4C8D6
        Map3DPalette.arcade,            // arcade #6F6A64
        Map3DPalette.timber,            // timber #9A7657
        Map3DPalette.farm,              // farm #E2EBCF
    ]

    /// The model called `name` in the palette's colours; `nil` if it does
    /// not decode.
    static func model(_ name: String) -> Map3DModelPack.Model? {
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette, perMetre: 100)
    }
}

extension Map3DEstateDayWork {
    static var encoded: [String: String] { Map3DMeshData.Map3DEstateDayWorkMesh.encoded }
}
