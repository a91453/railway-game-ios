import Map3DMeshData

/// Decision 2224: JR Nobeoka Station (JR 延岡駅) and the city's civic hall at
/// its front, on the Miyazaki side of the Fukuoka map: the hall's three
/// tall bays of bare concrete at the west entrance, its long two-storey
/// wing under a pale roof, the bus shelters, the station's two platforms
/// with their canopies, the bridge over the tracks to the timber-faced
/// stair tower of the east entrance, and the staff's bridge north of it.
/// Modelled by the local studio on OpenStreetMap's outlines and tracks
/// (ODbL), the Geospatial Information Authority of Japan's heights, two
/// storeys' heights of Project PLATEAU's city model of Nobeoka and
/// photographs, and written here by `tools/landmarks/glb_to_swift.py
/// --turn 0 --raise 2.0` (``encoded``): its feet reach 2 m under its ground.
enum Map3DNobeokaStation {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-station-nobeoka-encross", map: "fukuoka",
        // The studio's origin, from which the tracks and outlines round it
        // were measured: not the middle of its footprint (`middle` below).
        latitude: 32.589950, longitude: 131.672350,
        sink: 2.0,
        // The last is the skylights', of the windows' colour.
        palette: [Map3DPalette.concrete, Map3DPalette.steel, Map3DPalette.slateRoofTile, Map3DPalette.rail,
                  Map3DPalette.timber, Map3DPalette.paneSky, Map3DPalette.platform, Map3DPalette.terrazzo,
                  Map3DPalette.park, Map3DPalette.trunk, Map3DPalette.crown, Map3DPalette.embankment,
                  Map3DPalette.ballast, Map3DPalette.portal, Map3DPalette.tankSteel, Map3DPalette.paneSky],
        // The upright panes only: a lit skylight would shine up at the sky.
        glass: [5],
        encoded: encoded,
        // The Nippo Line's rails 0.1 m under its ground, on the real
        // tracks: not moved off them, its own platforms kept. What is in
        // the ground stays there where the game lays the rails higher.
        station: Map3DStationLandmark(railHeight: 1.90, suppressesPlatforms: .all, keepsBelow: 0.95, maxShift: 0,
                                      ownsPlatforms: true, middle: (10.33, 11.85)),
        // Two neighbours south of the hall that the plan's 4 m cells reach.
        keeps: [(-7.5, -92.6), (-19.4, -89.4)],
        size: (114.48, 189.30, 13.06))
}

extension Map3DNobeokaStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DNobeokaStationMesh.encoded }
}
