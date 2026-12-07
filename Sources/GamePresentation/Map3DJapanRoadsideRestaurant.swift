import Foundation
import Map3DMeshData

/// Decision 1108: a family restaurant by a suburban road of Japan (ファミレス,
/// ドライブイン), the local studio's (`a91453/railway-assets-private-2`,
/// `game-art-previews/docs/art/jp-roadside-restaurant-2026-11/revision-2`,
/// drawn anew for the game; the author's old blue-roofed レストラン only
/// showed what to avoid), written here by `tools/train-models/glb_to_swift.py`
/// (``encoded``): a single-storey hall of warm sand walls on a stone plinth
/// with a timber band round it, a 15 m band of glass along its front, under
/// an irimoya roof of terracotta tiles with dark ridges and pale eaves 0.9 m
/// out; a gabled porch over its glass doors; a sign tower 11.6 m tall at its
/// west end, red framed and yellow faced with no word on it; three windows
/// and an awning on its east side, kitchen windows, a back door, a hood and
/// outdoor units behind (896 triangles).
///
/// Its body is 24 × 16 m (its middle at the origin, its front −y, the ground
/// at z 0); the sign tower stands 3.6 m beyond its west wall and the porch
/// 3.1 m before its front. On a Japanese map, near, a real building of one
/// floor that its use calls a shop, and whose outline is nearly the box
/// round it and that box within a fifth of the body either way, is drawn as
/// it (``fits(kind:storeys:single:area:length:width:)``), its front to a
/// street when one of its long sides looks onto one; afar, as its box,
/// ``farHeight`` high.
///
/// No word, number or mark is drawn.
enum Map3DJapanRoadsideRestaurant {
    /// The model's name in ``encoded``.
    static let name = "jp-roadside-restaurant"

    /// Its body's size, metres: along x (its front) and y.
    static let body: (length: Float, width: Float) = (24, 16)

    /// How far it is stretched to an outline, either way: a fifth, as
    /// ``Map3DNordicHouses/stretch``.
    static let stretch: ClosedRange<Float> = 0.8...1.2

    /// The least share of the box round an outline the outline fills: an
    /// L or a T is not a hall under one roof.
    static let fill: Float = 0.85

    /// The box it is drawn as from afar, metres high: halfway up its roof
    /// (eaves 4.0 m, ridge 7.72 m), so the roof stays about where it was
    /// as the view draws back.
    static let farHeight: Float = 5.9

    /// The studio's materials (its README's table), in the order
    /// `glb_to_swift.py --materials` gave them, each its game colour: none
    /// new.
    static let meshPalette: [UInt32] = [
        Map3DPalette.houseWalls[4].color,   // wallSand #E8D8B8
        Map3DPalette.timber,                // timber #9A7657
        Map3DPalette.terracottaTile,        // roofTile #B56A4C
        Map3DPalette.slateRoofTile,         // ridgeTile #4F5660
        Map3DPalette.shopAwnings[1],        // fasciaRed #C65A4E
        Map3DPalette.signs[2],              // signYellow #F0B847
        Map3DDepotFacilities.glass,         // glazingDark #26313D
        Map3DPalette.steel,                 // sash #8A9099
        Map3DPalette.dark,                  // dark #2B2F36
        Map3DPalette.stone,                 // stone #BFBBB2
    ]

    /// The model, each triangle's colour its material's index in
    /// ``meshPalette`` (laid by `appendNordic`, which gives the colours);
    /// `nil` if its mesh does not decode.
    static let model: Map3DModelPack.Model? = {
        guard let text = encoded[name], let data = Data(base64Encoded: text, options: .ignoreUnknownCharacters) else { return nil }
        return Map3DRedCommuter.decodedMesh([UInt8](data), named: name, palette: meshPalette.indices.map { UInt32($0) })
    }()

    /// Whether a real building of `kind` and `storeys`, of one outline
    /// (`single`) of `area` m² whose box is `length` by `width` metres, is
    /// drawn as the restaurant: a shop of one floor, its outline at least
    /// ``fill`` of its box, the box within ``stretch`` of the body.
    static func fits(kind: Map3DScene.Builder.RealKind, storeys: Int, single: Bool, area: Float, length: Float, width: Float) -> Bool {
        guard kind == .shophouse, storeys == 1, single, length > 0, width > 0 else { return false }
        return area >= fill * length * width && stretch.contains(length / body.length) && stretch.contains(width / body.width)
    }
}

extension Map3DJapanRoadsideRestaurant {
    static var encoded: [String: String] { Map3DMeshData.Map3DJapanRoadsideRestaurantMesh.encoded }
}
