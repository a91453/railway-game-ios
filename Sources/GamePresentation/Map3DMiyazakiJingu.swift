import Map3DMeshData

/// Miyazaki Shrine (宮崎神宮), decision 2396: the gravel approach through its
/// second torii, the gate and the worship hall, the inner hall with its
/// corridors, the offering hall and the main hall behind, and the fence along
/// the wood, from the author's studio's model. Its outlines © OpenStreetMap
/// contributors, ways 518831984 to 518831990, ODbL 1.0; its ground from the
/// Geospatial Information Authority of Japan's elevation tiles; its fronts
/// from photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --pack`; the studio's
/// origin is the middle of its footprint.
enum Map3DMiyazakiJingu {
    static let latitude = 31.937800798478182, longitude = 131.42358613094294

    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-miyazaki-jingu", map: "fukuoka", latitude: latitude, longitude: longitude,
        sink: 3,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment,
            Map3DPalette.limestoneWarm, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.plaza,
            Map3DPalette.rail, Map3DPalette.shopInterior, Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.terrazzo,
            Map3DPalette.timber, Map3DPalette.trunk, Map3DPalette.tunnelLamp,
        ],
        // Its plain timbers lit at night (decision 2242); it has no glass.
        floodlit: [15],
        source: .packed(Map3DMiyazakiJinguMesh.self),
        // The house beside its approach.
        keeps: [(32.6, -51.3)],
        size: (74.04, 198.26, 20),
        clearsProps: true)
}
