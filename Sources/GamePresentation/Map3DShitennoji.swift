import Map3DMeshData

/// Decision 2015: Shitennoji Temple in Osaka, the whole of its old plan on
/// the Uemachi plateau: the south gate, the middle gate, the five-storied
/// pagoda, the golden hall and the lecture hall in one line, the cloister
/// round them, and to the west the great gate and the stone torii, from the
/// studio's model (outlines © OpenStreetMap contributors, ODbL 1.0; heights
/// from the Geospatial Information Authority of Japan's elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.00 --centre
/// --slope=-0.0092,0.004`. The studio measured from the middle of the golden
/// hall (34.653878, 135.516447); it is registered at the middle of its
/// footprint, 65.82 m west and 28.27 m south of that. The map's ground falls
/// 2.4 m from the torii to the cloister's east side, evenly, so the paving
/// leans with it (0.6°) and what stands on it stays upright.
enum Map3DShitennoji {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-shitennoji", map: OverseasMap.kansai.packFolder,
        latitude: 34.6536231, longitude: 135.5157254,
        // The 3 m its bases go down, the 1.10 m the slope takes them lower,
        // less 0.15 m: every piece of its paving is over the drawn ground.
        sink: 3.95,
        // Its materials' names are the palette's own; it has no glass.
        palette: [Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.slateRoofTile, Map3DPalette.rail,
                  Map3DPalette.steel, Map3DPalette.patinaGreen, Map3DPalette.slatGold, Map3DPalette.ground,
                  Map3DPalette.terrazzo, Map3DPalette.limestoneWarm, Map3DPalette.concrete, Map3DPalette.platform,
                  Map3DPalette.ballast, Map3DPalette.arcade],
        floodlit: [6, 7],
        encoded: encoded,
        // The house beside the south gate (way 258317672).
        keeps: [(east: 90.9, north: -68.4)],
        size: (212.84, 158.50, 42.48))
}

extension Map3DShitennoji {
    static var encoded: [String: String] { Map3DMeshData.Map3DShitennojiMesh.encoded }
}
