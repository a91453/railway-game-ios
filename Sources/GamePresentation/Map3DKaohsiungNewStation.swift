import Map3DMeshData

/// Decision 2003: Kaohsiung Main Station's canopy (高雄車站雲朵天棚), in
/// place of decision 431's: the planted roof on its 38 tree columns, low
/// over the plazas and the roads that pass under it, with its white ovals
/// below, its five open wells, the glass halls, the round sunken plaza in
/// the middle and the one to the north, and the two long arms that come
/// down to the ground at their ends. The two towers beside it stay
/// ``Map3DTaipeiLandmark/kaohsiungMainStation``, the 1941 station on its
/// south plaza ``Map3DKaohsiungOldStation``. Modelled by the local studio
/// on OpenStreetMap's outline (way 1298938821, ODbL), its heights read from
/// photographs, and written here by `tools/landmarks/glb_to_swift.py`
/// (``encoded``; decision 2003 has the command). Decision 895: a registered
/// landmark.
enum Map3DKaohsiungNewStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-kaohsiung-new-station", map: "taiwan",
        // The middle of OpenStreetMap's outline, the model's origin.
        latitude: 22.639446, longitude: 120.302565,
        // It stands level, its floor 5 cm over the ground at its middle: the
        // map's ground comes 0.11 m up under its plazas and falls 1.3 m to
        // the end of its west arm, so its feet are 1.5 m deeper than the
        // studio's.
        sink: 1.45,
        // canopyWhite, ovalWhite, soffitMesh, lawnGreen, bankGreen,
        // walkCream, cycleGrey, steelGrey, hallGlass, plazaDark, plazaLight:
        // all existing slots.
        palette: [Map3DPalette.paved, Map3DPalette.ground, Map3DPalette.signBracket, Map3DPalette.park,
                  Map3DPalette.embankment, Map3DPalette.plaza, Map3DPalette.road(.minor), Map3DPalette.tankSteel,
                  Map3DPalette.paneSky, Map3DPalette.arcade, Map3DPalette.concrete],
        glass: [8], floodlit: [0],
        encoded: encoded,
        // The railways' station is underground: it stands over it before and
        // after they are bought, and never slides (a tower is 0.7 m away).
        station: Map3DStationLandmark(maxShift: 0),
        // 13.3 m over its floor, to the top of its green hill.
        size: (653.45, 332.13, 14.80))
}

extension Map3DKaohsiungNewStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DKaohsiungNewStationMesh.encoded }
}
