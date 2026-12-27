import Map3DMeshData

/// Decision 2293: Taichung's 2016 elevated station (臺鐵臺中站), in place of
/// decision 1174's model: its great roof of two shells that meet along a
/// slant, with slanting bands of daylight across it, on white columns that
/// branch like trees, the three platforms' wings on the viaduct, and the
/// broad flight of steps up to the deck in front, with the green arched
/// leaves and the dragonfly. Modelled by the local studio on
/// OpenStreetMap's outline (way 442234244), platforms and tracks (ODbL),
/// photographs and an aerial picture, with no lettering, and written here
/// by `tools/landmarks/glb_to_swift.py --turn 0 --raise 3.2`: its feet
/// reach 3.2 m under the street.
///
/// The game draws the tracks lower than its own and up to 3 m to either
/// side of them, so it stands down onto them and across. On rails lower than
/// 10.2 m over its foot the bus lanes under its deck would have no room, and
/// it is not drawn (``Map3DStationLandmark/minRailHeight``).
///
/// The 1917 station beside it (``Map3DTaichungOldStation``) stays where it
/// is, the whole of ``Map3DStationExteriorBatch1``'s Taichung study now.
enum Map3DTaichungTRAStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tra-taichung", map: "taiwan",
        latitude: 24.13732601, longitude: 120.68671829,
        sink: 3.2,
        palette: [Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.ground, Map3DPalette.limestoneWarm,
                  Map3DPalette.paneSky, Map3DPalette.park, Map3DPalette.platform, Map3DPalette.redBrick, Map3DPalette.slateRoofTile,
                  Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.tunnelLining],
        // paneSky: upright panes only. Lit at night: the white tree columns
        // and the walls and ceilings under the roof. (tankSteel is the
        // roof's bands of daylight, seen from above, and stays dark.)
        glass: [5], floodlit: [3, 4],
        encoded: encoded,
        station: Map3DStationLandmark(railHeight: 15.9, suppressesPlatforms: .elevated, keepsBelow: 3.2, minRailHeight: 10.2, maxShift: 3,
                                      ownsPlatforms: true, middle: (12.585, -21.665)),
        // The building across the lane south-east of the viaduct, clear of
        // it but within the plan's margin.
        keeps: [(138, 0.5)],
        size: (326.37, 177.73, 40.65))
}

extension Map3DTaichungTRAStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DTaichungTRAStationMesh.encoded }
}
