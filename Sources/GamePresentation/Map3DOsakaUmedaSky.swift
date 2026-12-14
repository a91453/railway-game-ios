import Map3DMeshData

/// Decision 1443. Osaka's Umeda Sky Building (梅田スカイビル), its twin
/// towers joined by the Floating Garden and its two inclined escalators.
enum Map3DOsakaUmedaSky {
    // The converter assigns slots by material name in --materials order.
    static let palette: [UInt32] = [
        Map3DPalette.trimBlue,          // curtainGlass
        Map3DPalette.nagasakiAqua,      // upperGlass
        Map3DPalette.concreteWalls[0],  // frameSilver
        Map3DPalette.mtrRoofSilver,     // roofMetal
        Map3DPalette.steel,             // trussSteel
        Map3DPalette.r100BreezyRoof,    // tubeSteel
        Map3DPalette.slateRoofTile,     // recessSlate
        Map3DPalette.r100BreezyNavy,    // notchNavy
        Map3DPalette.stone,             // plinthStone
    ]

    static var encoded: [String: String] { Map3DOsakaUmedaSkyMesh.encoded }

    static let registration = Map3DLandmarkRegistration(
        id: "kansai-umeda-sky", map: "kansai",
        // OSM relation 3389505, long axis 93.7° from north (--turn -3.7).
        // --centre removes 0.01 m east and 0.15 m north from both meshes.
        latitude: 34.705295, longitude: 135.4901388,
        // --raise 1.5 includes the footings below the 173 m towers.
        // The GSI DEM5A ground varies by 0.22 m across the footprint.
        sink: 1.5,
        palette: palette,
        // Decision 1447: curtainGlass and upperGlass, the towers' walls,
        // drawn with mullions and floors and lit bay by bay at night.
        glass: [0, 1],
        encoded: encoded,
        size: (112.30, 61.86, 174.50))
}
