import Map3DMeshData

/// Kimiidera (紀三井寺) in Wakayama, decision 2396: the vermilion gate at the
/// foot of its hill, the long flight of 231 steps, and on the terrace over
/// the bay the main hall, the bell tower, the many-treasure pagoda and the
/// great Buddha's hall, from the author's studio's model. Its outlines
/// © OpenStreetMap contributors, way 718344919, ODbL 1.0; its ground from the
/// Geospatial Information Authority of Japan's elevation tiles; its fronts
/// from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 4 --pack`; the studio's
/// origin is the middle of its footprint.
enum Map3DKimiidera {
    static let latitude = 34.184659212465526, longitude = 135.18970724612925

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-kimiidera", map: "kansai", latitude: latitude, longitude: longitude,
        // As surveyed: the studio's 0 is 5.8 m over the sea.
        baseHeight: 5.8, sink: 4,
        palette: [
            Map3DPalette.paved, Map3DPalette.terrazzo, Map3DPalette.platform, Map3DPalette.concrete, Map3DPalette.ballast,
            Map3DPalette.arcade, Map3DPalette.rail, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.terracottaTile,
            Map3DPalette.heritageBrick, Map3DPalette.timber, Map3DPalette.trunk, Map3DPalette.slatGold, Map3DPalette.patinaGreen,
            Map3DPalette.paneSky,
        ],
        // The windows of the Buddha's hall, and the vermilion and bare
        // timbers lit at night (decision 2242).
        glass: [15], floodlit: [9, 10, 11, 12],
        source: .packed(Map3DKimiideraMesh.self),
        size: (137.5, 138.6, 68.55),
        clearsProps: true)
}
