import Map3DMeshData

/// Decision 2116: the rugby stadium of Hanazono in Higashi-Osaka, north of
/// the Kintetsu Nara Line: the main stand under its flat roof on the west,
/// the slanting columns and lozenge panels of its southern front with the
/// brick forecourt before it, the big screen over the north stand, four
/// floodlight masts and the striped turf with its two goals, from the
/// studio's model (outlines © OpenStreetMap contributors, ways 1047327212
/// and 619628134, ODbL 1.0; heights from the Geospatial Information Authority
/// of Japan's elevation data). It bears no name, letters or marks.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.0 --centre`. The
/// studio measured from a point on the turf (34.66894, 135.62639); it is
/// registered at the middle of its whole footprint, 6.90 m west and 16.79 m
/// south of that, so every part stands where it was measured.
enum Map3DHanazonoRugbyStadium {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-hanazono-rugby-stadium", map: OverseasMap.kansai.packFolder,
        latitude: 34.6687887, longitude: 135.6263143,
        // 0.4 m higher than surveyed: the ground the map draws there, levelled
        // to within 0.7 m, and the park on it are then under all of its
        // paving, which is level.
        sink: 2.6,
        // The materials' names are the palette's own.
        palette: [Map3DPalette.arcade, Map3DPalette.canopy, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.crown,
                  Map3DPalette.embankment, Map3DPalette.ground, Map3DPalette.heritageBrick, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
                  Map3DPalette.paved, Map3DPalette.plaza, Map3DPalette.portal, Map3DPalette.rail, Map3DPalette.redBrick,
                  Map3DPalette.roof, Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel,
                  Map3DPalette.terracottaTile, Map3DPalette.tunnelWall],
        // The front's low windows, the press box's and the side walls' bands.
        glass: [8],
        encoded: encoded,
        // 37 m over its paving to the floodlights' top, 3 m of base under it.
        size: (184.86, 246.78, 40.00))
}

extension Map3DHanazonoRugbyStadium {
    static var encoded: [String: String] { Map3DMeshData.Map3DHanazonoRugbyStadiumMesh.encoded }
}
