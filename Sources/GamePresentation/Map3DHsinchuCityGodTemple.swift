import Map3DMeshData

/// Decision 1958: Hsinchu City God Temple (新竹都城隍廟), the whole precinct:
/// the front hall with its swallowtail ridges, the main and rear halls, Falian
/// Temple beside them on the south, the Maitreya hall, the tiered furnace, the
/// food stalls' roof over the forecourt and the row of shops along Dongmen
/// Street. Modelled by the local studio on OpenStreetMap's outlines (way
/// 1387946573 and the fifteen round it, ODbL), its heights read from
/// photographs, and written here by `tools/landmarks/glb_to_swift.py --turn 0
/// --raise 0.25 --centre --slope=0.0025,-0.0033 --feet-deeper 0.5`
/// (``encoded``). A registered landmark (decision 895).
enum Map3DHsinchuCityGodTemple {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-hsinchu-city-god-temple", map: "taiwan",
        // The studio's origin, in the front hall, is 24.80445, 120.96596;
        // the footprint's middle 0.02 m west and 7.29 m south of it.
        latitude: 24.80438451, longitude: 120.9659598,
        // Its floors rise with the map's ground, 2.5 mm a metre east and
        // 3.3 mm a metre south, the street over its foot at its middle.
        sink: 0.9,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.patinaGreen, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick, Map3DPalette.redBrick,
                  Map3DPalette.limestoneWarm, Map3DPalette.terrazzo, Map3DPalette.cityRoof, Map3DPalette.tankSteel,
                  Map3DPalette.portal, Map3DPalette.ballast, Map3DPalette.arcade, Map3DPalette.signBracket,
                  Map3DPalette.paneSky, Map3DPalette.gold, Map3DPalette.trainRed],
        floodlit: [4, 13, 14],
        encoded: encoded,
        // The shops along its south side, in the same 4 m squares as its
        // plan.
        keeps: [(-6.3, -21.7), (-26.6, -16.8), (32.2, -27.4)],
        // 12.05 m over the street.
        size: (71.03, 52.45, 13.01))
}

extension Map3DHsinchuCityGodTemple {
    static var encoded: [String: String] { Map3DMeshData.Map3DHsinchuCityGodTempleMesh.encoded }
}
