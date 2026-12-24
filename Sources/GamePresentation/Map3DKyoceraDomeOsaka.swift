import Map3DMeshData

/// Decision 1975: Kyocera Dome Osaka (京セラドーム大阪, 1997) in Nishi Ward,
/// between the Osaka Loop Line's viaduct and Hanshin's Dome-mae Station: the
/// silver ring that waves up and down all the way round it, its dark ribs,
/// the smooth dome with its star of roof glass and the round crown, the band
/// of blue under the ring, eight stair towers and the long covered escalator
/// on the east. The dome of ``EventVenueCatalog``'s `jp01`. Modelled by the
/// local studio on OpenStreetMap's outline (way 149991212, ODbL) and
/// photographs, and written here by `tools/landmarks/glb_to_swift.py
/// --turn 0 --raise 1.80` (``encoded``). A registered landmark (decision
/// 895).
enum Map3DKyoceraDomeOsaka {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-kyocera-dome-osaka", map: "kansai",
        latitude: 34.6693013, longitude: 135.4760929,
        // Its foot 1.8 m into the ground, which as the map draws it is 0.6 m
        // lower at its north-west than at its middle and 0.6 m higher at its
        // south-east.
        sink: 1.80,
        // Its materials' names are the palette's own; the last three are its
        // upright windows.
        palette: [Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.limestoneWarm, Map3DPalette.railTop,
                  Map3DPalette.tankSteel, Map3DPalette.concrete, Map3DPalette.roof, Map3DPalette.cityRoof, Map3DPalette.tunnelWall,
                  Map3DPalette.paneSky, Map3DPalette.steel, Map3DPalette.tunnelLining, Map3DPalette.arcade, Map3DPalette.slateRoofTile,
                  Map3DPalette.signBracket, Map3DPalette.paneSky, Map3DPalette.slateRoofTile, Map3DPalette.canopy],
        glass: [16, 17, 18],
        encoded: encoded,
        // 83 m over its floor to the crown.
        size: (207.67, 206.43, 84.80))
}

extension Map3DKyoceraDomeOsaka {
    static var encoded: [String: String] { Map3DMeshData.Map3DKyoceraDomeOsakaMesh.encoded }
}
