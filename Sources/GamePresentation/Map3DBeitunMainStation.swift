import Map3DMeshData

/// Decision 2298: the Taichung MRT's Beitun Main Station (臺中捷運北屯總站),
/// the Green Line's end, on the ground: two silver wings of roof meeting in
/// a valley with a long green skylight over the tracks, the glazed concourse
/// over the platforms, two entrances on Dunfu East Street, the plant rooms
/// at either end and the covered way to the depot. Modelled by the local
/// studio on OpenStreetMap's outline (ODbL) and photographs, with no
/// lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 2.5`: its feet reach
/// 2.5 m under the street and its rails lie at the street's height, so
/// ``Map3DStationLandmark/railHeight`` is the same 2.5.
///
/// Its platforms stand beside the five tracks the game lays here, which run
/// between them wherever the line is laid (``RealLineDepotTrace/beitun``'s
/// approach), so it is not moved across.
enum Map3DBeitunMainStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tmrt-beitun-main", map: "taiwan",
        latitude: 24.188796, longitude: 120.708751,
        sink: 2.5,
        palette: [Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.tankSteel, Map3DPalette.cityRoof, Map3DPalette.steel,
                  Map3DPalette.bridge, Map3DPalette.slateRoofTile, Map3DPalette.patinaGreen, Map3DPalette.embankment, Map3DPalette.paneSky,
                  Map3DPalette.platform, Map3DPalette.playerRoof, Map3DPalette.concrete, Map3DPalette.rail, Map3DPalette.park],
        glass: [9], floodlit: [5],
        encoded: encoded,
        station: Map3DStationLandmark(railHeight: 2.5, suppressesPlatforms: .all, keepsBelow: 1.25, maxShift: 0,
                                      ownsPlatforms: true, middle: (-5.235, 14.855)),
        size: (64.03, 192.07, 19.95))
}

extension Map3DBeitunMainStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DBeitunMainStationMesh.encoded }
}
