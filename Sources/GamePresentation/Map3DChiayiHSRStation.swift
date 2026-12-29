import Map3DMeshData

/// Decision 2377: the high-speed Chiayi Station (高鐵嘉義站) in Taibao, in place
/// of decision 929's model, in two: the viaduct with its halls under the
/// tracks, its two side platforms and the arched roofs in their middle; and
/// west of it the main hall under its one great folded roof with the oval
/// skylight, on tree-like columns, the bus shelters round it and the bridge
/// over the street between the two. Modelled by the local studio on
/// OpenStreetMap's outlines and tracks (ODbL), heights, photographs and an
/// aerial picture, with no lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 1.5`
/// (``encoded``, ``hallEncoded``).
///
/// The viaduct goes up and down with the rails the game draws, 13 m over
/// the street as the real ones (decision 2254); the hall and the bridge
/// keep their height, so the street under it keeps its room.
enum Map3DChiayiHSRStation {
    /// The viaduct: platforms, roofs and the halls under the tracks.
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-hsr-chiayi", map: "taiwan",
        latitude: 23.459199, longitude: 120.323273,
        baseHeight: 14, sink: 1.5,
        palette: [Map3DPalette.concrete, Map3DPalette.paved, Map3DPalette.cityRoof, Map3DPalette.roof,
                  Map3DPalette.tankSteel, Map3DPalette.steel, Map3DPalette.rail, Map3DPalette.slateRoofTile,
                  Map3DPalette.bridge, Map3DPalette.paneSky, Map3DPalette.platform, Map3DPalette.slatGold,
                  Map3DPalette.canopy],
        // paneSky: upright panes only. Lit at night: the trusses and rims of
        // the platforms' roofs.
        glass: [9], floodlit: [4],
        encoded: encoded,
        // Not moved across: the bridge ends 0.2 m inside it. The line is laid
        // where it stands (``HighSpeedStationTracks/chiayi``).
        station: Map3DStationLandmark(railHeight: 14.5, suppressesPlatforms: .elevated, keepsBelow: 5.5, maxShift: 0,
                                      ownsPlatforms: true, middle: (52.215, -0.775)),
        size: (57.09, 331.45, 23.9))

    /// The main hall west of the tracks, the bridge and the bus shelters:
    /// `--centre` too, its place 16.41 m west and 0.88 m south of the
    /// viaduct's. On the origin the two were modelled round, its box would
    /// reach over the tracks and it would not be drawn.
    static let hall = Map3DLandmarkRegistration(
        id: "tw-station-hsr-chiayi-hall", map: "taiwan",
        latitude: 23.45919114, longitude: 120.3231123,
        baseHeight: 14, sink: 1.5,
        palette: [Map3DPalette.concrete, Map3DPalette.paved, Map3DPalette.ground, Map3DPalette.cityRoof,
                  Map3DPalette.roof, Map3DPalette.tankSteel, Map3DPalette.steel, Map3DPalette.rail,
                  Map3DPalette.slateRoofTile, Map3DPalette.bridge, Map3DPalette.paneSky, Map3DPalette.canopy,
                  Map3DPalette.patinaGreen, Map3DPalette.terracottaTile],
        // paneSky: upright panes only. Lit at night: the roof's edges and the
        // skylight's rim.
        glass: [10], floodlit: [5],
        encoded: hallEncoded,
        size: (97.82, 142.03, 15.76))
}

extension Map3DChiayiHSRStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DChiayiHSRStationMesh.encoded }
    static var hallEncoded: [String: String] { Map3DMeshData.Map3DChiayiHSRStationHallMesh.encoded }
}
