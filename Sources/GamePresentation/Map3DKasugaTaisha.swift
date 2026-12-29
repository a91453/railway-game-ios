import Map3DMeshData

/// Kasuga Taisha (春日大社) in Nara, decision 2396: the four main halls side
/// by side behind the middle gate, the vermilion corridors round them with
/// their green lattices, the south gate, the treasure house on its stilts and
/// the offering and dance halls, from the author's studio's model. Its
/// outlines © OpenStreetMap contributors, ODbL 1.0; its ground from the
/// Geospatial Information Authority of Japan's elevation tiles; its fronts
/// from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 10 --pack`; the studio's
/// origin is the middle of its footprint.
enum Map3DKasugaTaisha {
    static let latitude = 34.681390399771544, longitude = 135.8483715058366

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-kasuga-taisha", map: "kansai", latitude: latitude, longitude: longitude,
        sink: 10.4,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.embankment, Map3DPalette.heritageBrick,
            Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.slatGold,
            Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.terrazzo, Map3DPalette.timber, Map3DPalette.trunk,
            Map3DPalette.tunnelLamp,
        ],
        // The windows of its reception, and its vermilion timbers lit at
        // night (decision 2242).
        glass: [6], floodlit: [11],
        source: .packed(Map3DKasugaTaishaMesh.self),
        size: (71.84, 86.12, 25.73),
        clearsProps: true)
}
