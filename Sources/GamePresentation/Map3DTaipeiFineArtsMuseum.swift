import Map3DMeshData

/// Decision 1925: the Taipei Fine Arts Museum (臺北市立美術館, 16.1 m) in
/// Yuanshan: white square tubes laid across each other like the strokes of
/// 井, their glazed ends reaching out over open air, round two courts.
/// Modelled by the local studio on OpenStreetMap's outline (relation
/// 11736180, ODbL), its shape read from photographs (the height is the
/// studio's estimate: none is published), and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --centre`
/// (``encoded``). Decision 895: a registered landmark.
enum Map3DTaipeiFineArtsMuseum {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taipei-fine-arts-museum", map: "taiwan",
        // The studio's origin is 25.0719999, 121.5246372; the footprint's
        // middle 4.47 m west and 1.84 m north of it.
        latitude: 25.0720165, longitude: 121.5245929,
        // wall, soffit, roofDeck, stone, paneGlass, frame, galleryGlass,
        // galleryRoof, galleryFrame: all existing slots.
        palette: [Map3DPalette.paved, Map3DPalette.cityConcreteWalls[2], Map3DPalette.cityRoof, Map3DPalette.concrete,
                  Map3DPalette.paneSky, Map3DPalette.slateRoofTile, Map3DPalette.patinaGreen, Map3DPalette.patinaGreen,
                  Map3DPalette.tankSteel],
        glass: [4, 6],
        encoded: encoded,
        plinth: Map3DPalette.concrete,
        // 16.1 m over its floor, its foot 0.25 m under it.
        size: (111.49, 123.82, 16.35))
}

extension Map3DTaipeiFineArtsMuseum {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaipeiFineArtsMuseumMesh.encoded }
}
