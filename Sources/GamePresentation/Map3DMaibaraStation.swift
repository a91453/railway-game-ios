import Map3DMeshData

/// Decision 2081: JR Maibara Station (JR 米原駅), the Tokaido Shinkansen's
/// station in Shiga and the end of the line on Kansai's map: the free
/// passage over every track from the west entrance's glazed lookout, lift
/// tower and covered escalators to the east entrance's brick front and
/// slate gable, the Shinkansen's copper-green roof, and six platforms with
/// their canopies (the Shinkansen's two, the JR lines' three, the Ohmi
/// Railway's one). Modelled by the local studio on OpenStreetMap's outlines
/// and tracks (ODbL), the Geospatial Information Authority of Japan's
/// heights and photographs, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 3.0 --centre`
/// (``encoded``): its feet reach 3 m under its west plaza.
enum Map3DMaibaraStation {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-maibara", map: "kansai",
        // The middle of the model's footprint: 11.73 m west and 8.55 m
        // north, in the game's metres, of the studio's origin
        // (35.314766408785374, 136.28988987537898).
        latitude: 35.3148429, longitude: 136.2897613,
        // Its plazas 1 m under the ground at its middle: the game's ground
        // falls about 0.7 m from there to the west entrance, not the real
        // 1.65 m, and 1.65 m would bury the entrances by a metre.
        sink: 4.00,
        palette: [Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.limestoneWarm,
                  Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform,
                  Map3DPalette.portal, Map3DPalette.rail, Map3DPalette.shutterGrey, Map3DPalette.signBracket,
                  Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terrazzo,
                  Map3DPalette.timber],
        // paneSky and signBracket: upright panes only.
        glass: [4, 11],
        encoded: encoded,
        // The Shinkansen's rails 2.75 m over its west plaza, on the real
        // tracks: not moved off them, its own platforms kept.
        station: Map3DStationLandmark(railHeight: 5.75, suppressesPlatforms: .all, maxShift: 0, ownsPlatforms: true),
        size: (191.87, 445.85, 19.25))
}

extension Map3DMaibaraStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DMaibaraStationMesh.encoded }
}
