import Map3DMeshData

/// Decision 1925: the Kaohsiung Exhibition Center (高雄展覽館, 36.8 m) on
/// the harbour beside the light rail's stop of its name: the two long
/// waves of its white roof, one higher than the other, with their grey
/// peaks along both sides, and the tall glass ends behind white columns
/// and raking struts. The hall of `EventVenueCatalog`'s `tw23`. Modelled
/// by the local studio on OpenStreetMap's outline (relation 6464911,
/// ODbL), its shape read from photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 0.25 --centre`
/// (``encoded``). Decision 895: a registered landmark.
enum Map3DKaohsiungExhibitionCenter {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-kaohsiung-exhibition-center", map: "taiwan",
        // The studio's origin is 22.6078221, 120.2984027; the footprint's
        // middle 6.02 m east and 0.84 m north of it.
        latitude: 22.6078297, longitude: 120.2984613,
        // roofWhite, roofPale, roofGrey, peakGrey, peakSlate, archSlate,
        // deepDark, trussWhite, frameSteel, paneTeal, paneBlue, paneDeep:
        // all existing slots.
        palette: [Map3DPalette.tankWhite, Map3DPalette.tankSteel, Map3DPalette.tymetroRoof, Map3DPalette.steel,
                  Map3DPalette.slateRoofTile, Map3DPalette.tymetroHardware, Map3DPalette.tymetroDark, Map3DPalette.tankWhite,
                  Map3DPalette.steel, Map3DPalette.shopAwnings[0], Map3DPalette.r100BreezyRoof, Map3DPalette.tymetroDark],
        glass: [9, 10, 11],
        encoded: encoded,
        // The rectangle along the hall (224 m by 139 m, its length 19.4
        // degrees north of east): the light rail runs beside it, inside
        // the box east and north.
        body: [(-89.72, -101.77), (121.82, -27.49), (75.65, 104.01), (-135.89, 29.73)],
        plinth: Map3DPalette.concrete,
        // 36.8 m over its floor, its foot 0.25 m under it.
        size: (224.37, 191.56, 37.05))
}

extension Map3DKaohsiungExhibitionCenter {
    static var encoded: [String: String] { Map3DMeshData.Map3DKaohsiungExhibitionCenterMesh.encoded }
}
