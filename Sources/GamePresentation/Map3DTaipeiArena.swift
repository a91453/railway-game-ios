import Map3DMeshData

/// Decision 1922: Taipei Arena (臺北小巨蛋, 44 m) at Nanjing East and
/// Dunhua North roads: the long ridged roof that opens like a fan over the
/// north front, its slanted silver fins before the glass, the low ring
/// round the west and south, and the vaulted ice rink to the east. The
/// hall of `EventVenueCatalog`'s `tw02`. Modelled by the local studio on
/// OpenStreetMap's outline (way 244001544, ODbL), its shape read from
/// photographs (the height is the studio's estimate: none is published),
/// and written here by `tools/landmarks/glb_to_swift.py --turn 0 --raise
/// 0.25 --centre` (``encoded``). Decision 895: a registered landmark.
enum Map3DTaipeiArena {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taipei-arena", map: "taiwan",
        // The studio's origin is 25.0507214, 121.5500996; the footprint's
        // middle 2.80 m east and 0.49 m south of it.
        latitude: 25.0507170, longitude: 121.5501274,
        // roofMain, roofRim, hallSide, soffit, paneGlass, finSteel,
        // groundSlate, stone, deck, annexRoof, annexSeam, annexFrame,
        // seamSlate, roofSeam, plant, cupPane: all existing slots.
        palette: [Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.portal, Map3DPalette.portal,
                  Map3DPalette.paneSky, Map3DPalette.tankSteel, Map3DPalette.slateRoofTile, Map3DPalette.concrete,
                  Map3DPalette.cityConcreteWalls[3], Map3DPalette.tankSteel, Map3DPalette.bridge, Map3DPalette.roof,
                  Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.steel, Map3DPalette.paneSky],
        glass: [4],
        encoded: encoded,
        // The map's ground falls 1.25 m across it, highest at its middle:
        // it stands on a base of its podium's concrete, or its edge would
        // be a metre in the air.
        plinth: Map3DPalette.concrete,
        // 44 m over its ground floor, its podium 0.25 m under it.
        size: (158.51, 160.18, 44.25))
}

extension Map3DTaipeiArena {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaipeiArenaMesh.encoded }
}
