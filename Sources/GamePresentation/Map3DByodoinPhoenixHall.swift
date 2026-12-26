import Map3DMeshData

/// Decision 2022: the Phoenix Hall of Byodoin in Uji, on its island in the
/// Ajiike pond, from the studio's model (outlines © OpenStreetMap
/// contributors, ODbL 1.0; heights from the Geospatial Information Authority
/// of Japan's elevation tiles): the hall with its two gilt phoenixes, the
/// wing corridors and their corner towers, the tail corridor over the
/// water, the white sand and its shingle shore, the flat bridge and the
/// islet north of it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.00 --centre`. The
/// studio measured from the middle of the hall's outline (way 100296031:
/// 34.8892822, 135.8076505); it is registered at the middle of its whole
/// footprint, 2.17 m west and 7.16 m north of that.
enum Map3DByodoinPhoenixHall {
    /// The island, and the 64 m cells round it that hold nearly all of the
    /// pond, at one level: the map's ground fell 7 m across them, from the
    /// hill behind the hall to the river. 16 m is where the river side's
    /// ground already lies, and puts the white sand 0.1 m over the 16.6 m
    /// surveyed.
    static let site = Map3DLevelledSite(id: "jp-byodoin-phoenix-hall", latitude: 34.8893466, longitude: 135.8076267,
                                        west: -23.55, east: 23.55, south: -32.33, north: 32.33, height: 16,
                                        // Between the island (with the islet) and the pond's shore.
                                        island: [(-13.3, -15.2), (-6.8, -24.9), (-1.3, -27.7), (3.7, -34.4), (20.2, -33.2),
                                                 (28.2, -27.2), (32.2, -7.2), (22.2, 12.8), (18.2, 25.8), (6.2, 35.8),
                                                 (-1.8, 35.8), (-6.8, 20.8), (-16.4, -2.7), (-16.4, -11.2)])

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-byodoin-phoenix-hall", map: OverseasMap.kansai.packFolder,
        latitude: 34.8893466, longitude: 135.8076267,
        // The white sand is 2 m over the model's foot and its shingle ends
        // 0.46 m under the sand. The map draws a pond 0.245 m over its
        // ground, so the sand stands 0.7 m over it: the water meets the
        // shingle's lower edge and no ground comes through the sand.
        sink: 1.30,
        // Its materials' names are the palette's own; it has no glass.
        palette: [Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.slateRoofTile, Map3DPalette.rail,
                  Map3DPalette.paved, Map3DPalette.patinaGreen, Map3DPalette.slatGold, Map3DPalette.terrazzo,
                  Map3DPalette.limestoneWarm, Map3DPalette.concrete, Map3DPalette.shutterGrey, Map3DPalette.arcade],
        floodlit: [0, 6],
        encoded: encoded,
        size: (47.09, 64.65, 17.06))
}

extension Map3DByodoinPhoenixHall {
    static var encoded: [String: String] { Map3DMeshData.Map3DByodoinPhoenixHallMesh.encoded }
}
