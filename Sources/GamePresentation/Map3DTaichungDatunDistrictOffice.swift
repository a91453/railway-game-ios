import Map3DMeshData

/// The former Datun District Office (大屯郡役所) on Minsheng Road in Taichung,
/// decision 2589: a front of red brick with white bands and a white porch of
/// paired columns, its restored upper floor set back in dark metal, the north
/// wing with a colonnade on the court, the curved walk that joins them and the
/// annex with two roof vents, the author's own model. It stands west of the
/// former Prefectural Hall (``Map3DTaichungPrefecturalHall``), 33 m clear of
/// it. Its outlines and place © OpenStreetMap contributors, ways 1240365923,
/// 1240365918, 1240365926 and 1308376692, ODbL 1.0; its fronts from
/// photographs. No writing is on it.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2 --pack`: the model's
/// origin is the middle of its footprint already.
enum Map3DTaichungDatunDistrictOffice {
    static let latitude = 24.1382458, longitude = 120.6768757

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-taichung-datun-district-office", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 2.6,
        palette: [
            Map3DPalette.concrete, Map3DPalette.limestoneWarm, Map3DPalette.paved, Map3DPalette.rail,
            Map3DPalette.signBracket, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.terracottaTile,
            Map3DPalette.trunk,
        ],
        // Its windows and doors; the white bands, cornices, columns and porch.
        glass: [4], floodlit: [2],
        source: .packed(Map3DTaichungDatunDistrictOfficeMesh.self),
        // The houses in its court and round it, clear of its walls.
        keeps: [
            (-9.93, 30.14), (-16.71, 32.37), (-17.86, 19.1), (3.61, 6.68), (9.03, 8.58), (16.88, 7.91), (20.01, 5.61),
            (12.73, -0.83), (12.45, -9.83), (22.31, -11.36), (1.85, -2.59), (-38.28, 4.23), (-35.18, -8.06),
        ],
        body: [
            (-34.19, -3.62), (-34.17, -4.44), (-33.77, -4.86), (-20.73, -18.08), (-16.11, -22.48), (-2.27, -34.86),
            (-1.83, -35.24), (-1.01, -35.22), (0.61, -33.56), (8.21, -25.58), (34.19, 1.74), (12.46, 26.44), (3.22, 35.24),
            (-25.01, 6.06), (-32.61, -1.92),
        ],
        size: (68.38, 70.48, 14.68),
        clearsProps: true)
}
