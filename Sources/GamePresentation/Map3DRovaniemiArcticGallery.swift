import Map3DMeshData

/// Decision 1965: Arktikum, the museum on both sides of Kantatie 79: the
/// curved south house round its forecourt, and beyond the road the exhibition
/// halls under their snowy bank with the glass gallery out to the Ounasjoki.
/// The road runs between them in the open, 35.6 m clear at every height. It
/// takes the place of decision 907's one 172 m glass tube, which lay across
/// the road. Modelled by the local studio on the National Land Survey of
/// Finland's Buildings 3D (2022, CC BY 4.0) and OpenStreetMap's outlines
/// (ways 200188742, 200188743 and 1486452140, ODbL), and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --centre
/// --slope=-0.0119,-0.0278 --feet-deeper 0.8` (``encoded``). A registered
/// landmark (decision 895).
enum Map3DRovaniemiArcticGallery {
    static let registration = Map3DLandmarkRegistration(
        id: "rovaniemi-glass-gallery", map: "rovaniemi",
        // The studio's origin, the middle of the forecourt, is 66.507444,
        // 25.725775; the footprint's middle 46.34 m east and 68.92 m north of it.
        latitude: 66.50806417, longitude: 25.72682106,
        // The ground falls 6 m from the forecourt to the river: the model falls
        // with it, its forecourt 0.3 m over the ground at the middle's level.
        sink: 3.9,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.ground, Map3DPalette.limestoneWarm, Map3DPalette.plaza, Map3DPalette.concrete,
                  Map3DPalette.ballast, Map3DPalette.slateRoofTile, Map3DPalette.signBracket, Map3DPalette.paneSky,
                  Map3DPalette.bridge],
        glass: [7, 8],
        encoded: encoded,
        // 15 m over its forecourt; the rest is the slope and its feet.
        size: (138.67, 180.60, 21.62))
}

extension Map3DRovaniemiArcticGallery {
    static var encoded: [String: String] { Map3DMeshData.Map3DRovaniemiArcticGalleryMesh.encoded }
}
