import Map3DMeshData

/// The twin shopping centres in Taichung's East District (臺中東區雙館購物中心),
/// decision 2390: the northern hall in panels of green with its curved glass
/// corner, the southern one from brick red up to white with its deep stepped
/// gateway, and the glass bridge between them over the street, from the
/// author's studio's model. Its outlines and place © OpenStreetMap
/// contributors, ODbL 1.0; its fronts from photographs. No name, sign or
/// mark of any business is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2 --pack`; the studio's
/// origin is the middle of its footprint, its bearing its own.
enum Map3DTaichungEastTwinMall {
    static let latitude = 24.134944, longitude = 120.691992

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-east-twin-mall", map: "taiwan", latitude: latitude, longitude: longitude,
        // The studio's 0 is 2 m over the foot, on the ground at its middle.
        sink: 2,
        palette: [
            Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.ground, Map3DPalette.heritageBrick,
            Map3DPalette.paneSky, Map3DPalette.park, Map3DPalette.patinaGreen, Map3DPalette.platform, Map3DPalette.playerRoof, Map3DPalette.roof,
            Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile,
        ],
        glass: [5],
        // Lit at night (decision 2242): the white panels of the southern hall.
        floodlit: [3],
        source: .packed(Map3DTaichungEastTwinMallMesh.self),
        body: [(-96.82, -142.42), (103.22, -134.58), (92.44, 140.51), (-107.61, 132.67)],
        size: (204.21, 271.81, 43.00),
        clearsProps: true)
}
