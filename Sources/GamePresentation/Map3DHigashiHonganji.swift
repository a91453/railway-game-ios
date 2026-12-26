import Map3DMeshData

/// Decision 2036: Higashi Honganji in Kyoto, 645 m north of Kyoto Station:
/// the Founder's Hall and the Amida Hall side by side, the galleries between
/// them, the three gates and the tile-roofed wall on Karasuma Street and the
/// white gravel court, from the studio's model (outlines © OpenStreetMap
/// contributors, ODbL 1.0, checked against Project PLATEAU's Kyoto City
/// (2025) model; heights from the Geospatial Information Authority of
/// Japan's elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 4.00 --centre
/// --slope=0.006,0.0045`. The studio measured from a point in the Founder's
/// Hall (34.99102, 135.75846); it is registered at the middle of its
/// footprint, 35.32 m east and 1.90 m north of that. The map's ground falls
/// 1.2 m from the north gate to the south wall, evenly, so the court leans
/// with it (0.4°) and what stands on it stays upright.
enum Map3DHigashiHonganji {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-higashi-honganji", map: OverseasMap.kansai.packFolder,
        latitude: 34.9910371, longitude: 135.7588473,
        // The 4 m its base goes down, the 0.89 m the slope takes it lower,
        // less 0.40 m: all of its court is over the drawn ground.
        sink: 4.49,
        // Its materials' names are the palette's own; it has no glass.
        palette: [Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.signBracket, Map3DPalette.arcade,
                  Map3DPalette.trunk, Map3DPalette.paved, Map3DPalette.slatGold, Map3DPalette.terrazzo,
                  Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.portal],
        floodlit: [5, 6, 7],
        encoded: encoded,
        // Five neighbours hard against it: the house inside the street wall
        // (way 99130308), the three galleries to the west (ways 1239574516,
        // 1239574515 and 1239574514) and the one to the south (1239574509).
        keeps: [(55.6, 34.8), (-71.8, 4.4), (-71.2, -16.1), (-71.8, -37.5), (-53.7, -114.6)],
        size: (130.25, 252.20, 43.20))
}

extension Map3DHigashiHonganji {
    static var encoded: [String: String] { Map3DMeshData.Map3DHigashiHonganjiMesh.encoded }
}
