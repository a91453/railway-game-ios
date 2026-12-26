import Map3DMeshData

/// Decision 2086: the rainbow big wheel on the hill of the park by
/// Hirakata-koen on the Keihan Main Line: 55 m high, 40 cabins, each pair
/// with its spokes in the next of ten colours, twice round; two white rims,
/// four white legs on each side, and at its foot the boarding decks under
/// their two blue sails with the small house beside them, from the studio's
/// model (the wheel's size as its owner gives it, the rest from photographs;
/// its place and bearing from three years' aerial photographs and the ground
/// from the elevation data of the Geospatial Information Authority of
/// Japan). No sign, name or logo is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.20`: the wheel's axle
/// is over the origin, the middle of its footprint, and its bearing
/// (345.07°) is in the mesh.
enum Map3DHirakataParkFerrisWheel {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-hirakata-park-ferris-wheel", map: OverseasMap.kansai.packFolder,
        latitude: 34.8061773, longitude: 135.6401075,
        // The real square is level. The map's ground, on 64 m corners, has
        // no flat top there: it falls 7.2 m under the legs from south to
        // north, for its north-west corner is the park's pool at 15 m. So
        // the square is 1.2 m under the ground at the axle, which puts the
        // north legs 0.8 m into it, and is cut into the hill to the south.
        sink: 4.4,
        // The rainbow: pink, red, orange, amber, yellow, lime, green, mint,
        // teal, blue; then white, rim, sign, steel, navy, sail, glass.
        palette: [Map3DPalette.redBrick, Map3DPalette.heritageBrick, Map3DPalette.terracottaTile, Map3DPalette.slatGold,
                  Map3DPalette.playerRoof, Map3DPalette.embankment, Map3DPalette.crown, Map3DPalette.patinaGreen,
                  Map3DPalette.water, Map3DPalette.canopy,
                  Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.concrete, Map3DPalette.steel,
                  Map3DPalette.playerRim, Map3DPalette.paneSky, Map3DPalette.slateRoofTile],
        glass: [16], floodlit: [11], glowing: [0, 2, 3, 4, 6, 7],
        encoded: encoded,
        size: (28.12, 53.36, 58.20),
        terraces: [square])
}

extension Map3DHirakataParkFerrisWheel {
    /// The square under the wheel, level at the studio's datum (3.2 m over
    /// the model's foot): out past the legs and the decks, and on under the
    /// wheel to the south, where its cabins come down over the hill.
    static let square = Map3DLandmarkTerrace([
        (-14.5, 5, 3.2), (-14.5, -5.5, 3.2), (1, -19.5, 3.2), (8.5, -19.5, 3.2),
        (14.5, -3, 3.2), (14.5, 5.5, 3.2), (0, 15.4, 3.2), (-8, 14, 3.2),
    ])

    static var encoded: [String: String] { Map3DMeshData.Map3DHirakataParkFerrisWheelMesh.encoded }
}
