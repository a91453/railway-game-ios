import Map3DMeshData

/// Decision 2244: Taichung's high-speed station (高鐵臺中站), TRA's Xinwuri
/// (臺鐵新烏日站) and the Taichung MRT's terminus (中捷高鐵臺中站), one
/// interchange in Wuri, Taichung, in place of decision 625's study.
/// Modelled by the local studio on OpenStreetMap's outlines and tracks
/// (ODbL), the Ministry of the Interior's heights and photographs, and
/// written here by `tools/landmarks/glb_to_swift.py --turn 0 --raise 1.6`:
/// how far its feet reach under its own ground.
///
/// The High Speed Rail's real rails are 18.4 m over the ground, and since
/// decision 2254 (``HighSpeedStationHeights``) the game's are there too,
/// whether or not the line is bought: the hall stands as it was made. Taiwan
/// Railway's and the MRT's halls and the covered ways are a landmark of
/// their own that stays on the ground (``grounds``), from the same origin,
/// whatever the height of the rails the player lays there.
enum Map3DTaichungHSRStation {
    /// The High Speed Rail's hall, platforms and viaduct.
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-hsr-taichung", map: "taiwan",
        latitude: 24.1112536, longitude: 120.61474665,
        sink: 3.6,
        palette: [Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.paneSky,
                  Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.rail,
                  Map3DPalette.slatGold, Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel],
        // patinaGreen: the windows lit after dark, upright panes only.
        // paneSky is the blinded window bands and the canopies, not lit.
        glass: [4],
        encoded: encoded,
        station: Map3DStationLandmark(railHeight: 22, suppressesPlatforms: .all, keepsBelow: 10.9, maxShift: 0,
                                      ownsPlatforms: true, middle: (95.84, 40.37)),
        size: (143.45, 425.12, 32.55))

    /// Xinwuri's hall and platforms, the MRT's station and the covered ways
    /// between the three.
    static let grounds = Map3DLandmarkRegistration(
        id: "tw-station-hsr-taichung-grounds", map: "taiwan",
        latitude: 24.1112536, longitude: 120.61474665,
        sink: 3.6,
        palette: [Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.paneSky,
                  Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.rail,
                  Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terracottaTile],
        glass: [4],
        encoded: groundsEncoded,
        station: Map3DStationLandmark(suppressesPlatforms: .all, maxShift: 0, ownsPlatforms: true, middle: (-123.51, -148.57)),
        size: (399.02, 157.13, 26.06))
}

extension Map3DTaichungHSRStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaichungHSRStationMesh.encoded }
    static var groundsEncoded: [String: String] { Map3DMeshData.Map3DTaichungHSRStationGroundsMesh.encoded }
}
