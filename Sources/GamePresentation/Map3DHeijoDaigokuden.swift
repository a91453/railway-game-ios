import Map3DMeshData

/// Decision 2059: the Former Audience Hall (Daigokuden, rebuilt in 2010) of
/// the Heijo Palace site in Nara and its south gate (Daigokumon, 2022),
/// 241 m apart on one axis, from the studio's model (the outlines
/// © OpenStreetMap contributors, ways 105145325 and 1423223776, ODbL 1.0;
/// the heights from the Geospatial Information Authority of Japan's
/// elevation data). The towers either side of the gate are the map's own.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 7.50 --centre
/// --slope=0,-0.0057`. The studio measured from the middle of the hall
/// (34.693933, 135.794242); it is registered at the middle of the two's
/// footprint, 115.84 m south of that, so the hall stands where it was
/// measured. The gate's ground is 5.28 m under the hall's; the map's, read
/// every 64 m, falls 3.5 m between them. The model leans 0.33° north to
/// south to follow it, or the gate would stand 1.7 m in the ground; the
/// columns stay upright and the ridges, which run east and west, level.
enum Map3DHeijoDaigokuden {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-heijo-daigokuden", map: OverseasMap.kansai.packFolder,
        latitude: 34.6928888, longitude: 135.794242,
        // The hall's foot 1.98 m over the ground at this middle, as the
        // map's ground is round the hall.
        sink: 5.63,
        palette: [Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.paved, Map3DPalette.patinaGreen,
                  Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.slatGold, Map3DPalette.limestoneWarm,
                  Map3DPalette.plaza, Map3DPalette.signBracket],
        floodlit: [0, 6],
        encoded: encoded,
        size: (61.60, 268.78, 36.21),
        // The foot of the hall's three northern stairs, where the map's
        // ground is up to 0.35 m over their lowest step.
        terraces: [Map3DLandmarkTerrace([(-20, 129.5, 7.75), (20, 129.5, 7.75), (20, 134.8, 7.72), (-20, 134.8, 7.72)],
                                        open: [0, 1, 2, 3])])
}

extension Map3DHeijoDaigokuden {
    static var encoded: [String: String] { Map3DMeshData.Map3DHeijoDaigokudenMesh.encoded }
}
