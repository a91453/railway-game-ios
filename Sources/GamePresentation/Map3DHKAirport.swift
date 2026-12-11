// Hong Kong International Airport's terminals and control tower on the
// `hongkong` map (decision 1290): Terminal 1's east hall, its two piers,
// its central concourse and its Y-shaped west end, the North Satellite
// Concourse with its bridge over the taxiway, the Midfield Concourse in
// two parts, and the control tower with its technical block. Ten
// landmarks, so that each stays within the encoding's ±327.67 m.
//
// Built by the local studio from the owner's own earlier model, their
// outlines checked against the Lands Department's building outlines
// (`hongKongBuildings`) and the tower against OpenStreetMap's point
// (`hk-airport-terminals-2026-12`, revision 2; lessons in the studio's
// `hk-airport-terminals`). Written here by
// `tools/landmarks/glb_to_swift.py --turn 0 --centre`: each model's
// footprint middle at its origin. The studio laid the ten in metres east
// and north of one origin (22.3158712, 113.9365583); each one's latitude
// and longitude here is its footprint's middle laid back from that
// origin by the map's own frame (a metre of the world to a metre at the
// map's anchor, 22.3543496°, decision 969), so that the seams between
// them (the Midfield Concourse's two parts, the central concourse and
// the south-west arm) close to the centimetre (decision 1290 §2). The
// latitudes the studio wrote with its models took the metre at
// 22.3193°: laid by the map's frame they overlapped 9 cm at the
// Midfield Concourse's seam.
//
// Their glass (`commPanelGlass`, `paneSky`, `gymGreen` and
// `taipeiTempleRidgeGreen`) is curtain glass: its upright faces lit at
// night (decision 817). Each one's `replaces` are the middles of the
// building outlines it stands in the place of that reach beyond it
// (decision 1018, continued 4), so no blue-grey terminal block of the
// map is drawn inside or beside it.

import Map3DMeshData

/// Hong Kong International Airport's terminals and control tower (decision 1290).
enum Map3DHKAirport {
    /// How high the ten's floor stands (metres): the ground the airfield's
    /// levels lay under them (decision 1056: 6.9 to 7.6 m round them), one
    /// height for all, so that no seam between two steps. The world's
    /// surface model under them (up to 8 m, and the departures forecourt
    /// along the east hall's east front up to 15.6 m) is not.
    static let floor: Float = 7.2

    /// Terminal 1's east hall: the eight-bay arched roof over the check-in hall, facing the Airport Express station.
    static let eastHall = Map3DLandmarkRegistration(
        id: "hk-airport-t1-east-hall", map: "hongkong",
        // The footprint's middle, -0.24 m east and -0.76 m north of the studio's anchor.
        latitude: 22.3154790737, longitude: 113.9348226334,
        // One floor for the ten (decision 1290 §3), the airfield's level.
        baseHeight: floor,
        palette: [
            Map3DPalette.commPanelGlass,
            Map3DPalette.concrete,
            Map3DPalette.mtrRoofSilver,
            Map3DPalette.paneSky,
            Map3DPalette.tankSteel,
            Map3DPalette.tymetroSteel,
        ],
        // commPanelGlass, paneSky.
        glass: [0, 3],
        encoded: Map3DMeshData.Map3DHKAirportT1EastHallMesh.encoded,
        // The Lands Department outlines it stands in the place of that reach beyond it.
        replaces: [(east: 195.70, north: 190.61), (east: -25.19, north: 181.53), (east: 166.91, north: 42.98), (east: -70.14, north: -28.68)],
        // Decision 1033: the rectangle round it turned 20° west of north,
        // along the Airport Express's viaduct past its east front (24 m
        // clear of it); its box east and north reaches over the viaduct,
        // and with the line bought it would not stand.
        body: [(x: -122.5, y: -231.3), (x: -234.7, y: 77.0), (x: 89.4, y: 194.9), (x: 201.5, y: -113.5)],
        size: (386.48, 374.01, 38.42))

    /// Terminal 1's north-east pier off the east hall.
    static let northWing = Map3DLandmarkRegistration(
        id: "hk-airport-t1-north-wing", map: "hongkong",
        // The footprint's middle, -3.50 m east and -0.56 m north of the studio's anchor.
        latitude: 22.3177291359, longitude: 113.9332146727,
        // One floor for the ten (decision 1290 §3), the airfield's level.
        baseHeight: floor,
        palette: [
            Map3DPalette.commPanelGlass,
            Map3DPalette.concrete,
            Map3DPalette.mtrRoofSilver,
            Map3DPalette.paneSky,
            Map3DPalette.tankSteel,
            Map3DPalette.tymetroDark,
            Map3DPalette.tymetroSteel,
        ],
        // commPanelGlass, paneSky.
        glass: [0, 3],
        encoded: Map3DMeshData.Map3DHKAirportT1NorthWingMesh.encoded,
        // The Lands Department outlines it stands in the place of that reach beyond it.
        replaces: [(east: 100.44, north: 137.02), (east: 46.09, north: -48.30)],
        size: (194.15, 322.02, 33.35))

    /// Terminal 1's south-east pier off the east hall.
    static let southWing = Map3DLandmarkRegistration(
        id: "hk-airport-t1-south-wing", map: "hongkong",
        // The footprint's middle, -2.57 m east and -2.41 m north of the studio's anchor.
        latitude: 22.3127879746, longitude: 113.9350939756,
        // One floor for the ten (decision 1290 §3), the airfield's level.
        baseHeight: floor,
        palette: [
            Map3DPalette.commPanelGlass,
            Map3DPalette.concrete,
            Map3DPalette.mtrRoofSilver,
            Map3DPalette.paneSky,
            Map3DPalette.tankSteel,
            Map3DPalette.tymetroDark,
            Map3DPalette.tymetroSteel,
        ],
        // commPanelGlass, paneSky.
        glass: [0, 3],
        encoded: Map3DMeshData.Map3DHKAirportT1SouthWingMesh.encoded,
        // The Lands Department outlines it stands in the place of that reach beyond it.
        replaces: [(east: 12.47, north: 40.51)],
        size: (144.43, 261.40, 33.35))

    /// Terminal 1's central concourse west of the east hall.
    static let spine = Map3DLandmarkRegistration(
        id: "hk-airport-t1-spine", map: "hongkong",
        // The footprint's middle, 0.00 m east and 0.54 m north of the studio's anchor.
        latitude: 22.3140713987, longitude: 113.9305361867,
        // One floor for the ten (decision 1290 §3), the airfield's level.
        baseHeight: floor,
        palette: [
            Map3DPalette.commPanelGlass,
            Map3DPalette.concrete,
            Map3DPalette.mtrRoofSilver,
            Map3DPalette.paneSky,
            Map3DPalette.tankSteel,
            Map3DPalette.tymetroDark,
            Map3DPalette.tymetroSteel,
        ],
        // commPanelGlass, paneSky.
        glass: [0, 3],
        encoded: Map3DMeshData.Map3DHKAirportT1SpineMesh.encoded,
        // The Lands Department outlines it stands in the place of that reach beyond it.
        replaces: [(east: 133.40, north: 112.73), (east: -9.48, north: -14.17)],
        size: (570.00, 342.59, 31.37))

    /// The north-west arm of Terminal 1's Y-shaped west end.
    static let northWestWing = Map3DLandmarkRegistration(
        id: "hk-airport-t1-nw-wing", map: "hongkong",
        // The footprint's middle, -1.70 m east and 1.31 m north of the studio's anchor.
        latitude: 22.3143702913, longitude: 113.9251742310,
        // One floor for the ten (decision 1290 §3), the airfield's level.
        baseHeight: floor,
        palette: [
            Map3DPalette.commPanelGlass,
            Map3DPalette.concrete,
            Map3DPalette.mtrRoofSilver,
            Map3DPalette.paneSky,
            Map3DPalette.tankSteel,
            Map3DPalette.tymetroDark,
            Map3DPalette.tymetroSteel,
        ],
        // commPanelGlass, paneSky.
        glass: [0, 3],
        encoded: Map3DMeshData.Map3DHKAirportT1NorthWestWingMesh.encoded,
        // The Lands Department outlines it stands in the place of that reach beyond it.
        replaces: [(east: 79.28, north: -73.85)],
        size: (560.02, 266.82, 31.75))

    /// The south-west arm of Terminal 1's Y-shaped west end, with the hall where the two arms meet.
    static let southWestWing = Map3DLandmarkRegistration(
        id: "hk-airport-t1-sw-wing", map: "hongkong",
        // The footprint's middle, -1.65 m east and -2.34 m north of the studio's anchor.
        latitude: 22.3112438150, longitude: 113.9263360079,
        // One floor for the ten (decision 1290 §3), the airfield's level.
        baseHeight: floor,
        palette: [
            Map3DPalette.commPanelGlass,
            Map3DPalette.concrete,
            Map3DPalette.mtrRoofSilver,
            Map3DPalette.paneSky,
            Map3DPalette.tankSteel,
            Map3DPalette.tymetroDark,
            Map3DPalette.tymetroSteel,
        ],
        // commPanelGlass, paneSky.
        glass: [0, 3],
        encoded: Map3DMeshData.Map3DHKAirportT1SouthWestWingMesh.encoded,
        // The Lands Department outlines it stands in the place of that reach beyond it.
        replaces: [(east: 45.14, north: 48.90)],
        size: (294.83, 496.52, 31.75))

    /// The North Satellite Concourse and the bridge over the taxiway to Terminal 1.
    static let northSatellite = Map3DLandmarkRegistration(
        id: "hk-airport-north-satellite", map: "hongkong",
        // The footprint's middle, -0.71 m east and -2.56 m north of the studio's anchor.
        latitude: 22.3162350942, longitude: 113.9308511709,
        // One floor for the ten (decision 1290 §3), the airfield's level.
        baseHeight: floor,
        palette: [
            Map3DPalette.commPanelGlass,
            Map3DPalette.concrete,
            Map3DPalette.mtrRoofSilver,
            Map3DPalette.paneSky,
            Map3DPalette.tankSteel,
            Map3DPalette.tileWhite,
            Map3DPalette.tymetroDark,
            Map3DPalette.tymetroSteel,
        ],
        // commPanelGlass, paneSky.
        glass: [0, 3],
        encoded: Map3DMeshData.Map3DHKAirportNorthSatelliteMesh.encoded,
        // The Lands Department outlines it stands in the place of that reach beyond it.
        replaces: [(east: -53.61, north: 103.58), (east: 9.58, north: 54.48), (east: 100.97, north: -128.07)],
        size: (268.62, 359.58, 43.30))

    /// The Midfield Concourse's north part, with its domed hall; meets the south part at a seam.
    static let midfieldNorth = Map3DLandmarkRegistration(
        id: "hk-airport-midfield-north", map: "hongkong",
        // The footprint's middle, 2.37 m east and -3.48 m north of the studio's anchor.
        latitude: 22.3112797830, longitude: 113.9174532124,
        // One floor for the ten (decision 1290 §3), the airfield's level.
        baseHeight: floor,
        palette: [
            Map3DPalette.commPanelGlass,
            Map3DPalette.concrete,
            Map3DPalette.limestoneWarm,
            Map3DPalette.mtrRoofSilver,
            Map3DPalette.paneSky,
            Map3DPalette.tankSteel,
            Map3DPalette.tymetroDark,
            Map3DPalette.tymetroSteel,
        ],
        // commPanelGlass, paneSky.
        glass: [0, 4],
        encoded: Map3DMeshData.Map3DHKAirportMidfieldNorthMesh.encoded,
        // The Lands Department outlines it stands in the place of that reach beyond it.
        replaces: [(east: 24.08, north: -148.22)],
        size: (284.60, 408.08, 27.50))

    /// The Midfield Concourse's south part, closed at its south end.
    static let midfieldSouth = Map3DLandmarkRegistration(
        id: "hk-airport-midfield-south", map: "hongkong",
        // The footprint's middle, 32.14 m east and -0.60 m north of the studio's anchor.
        latitude: 22.3082770006, longitude: 113.9185366716,
        // One floor for the ten (decision 1290 §3), the airfield's level.
        baseHeight: floor,
        palette: [
            Map3DPalette.commPanelGlass,
            Map3DPalette.concrete,
            Map3DPalette.limestoneWarm,
            Map3DPalette.mtrRoofSilver,
            Map3DPalette.paneSky,
            Map3DPalette.tankSteel,
            Map3DPalette.tymetroDark,
            Map3DPalette.tymetroSteel,
        ],
        // commPanelGlass, paneSky.
        glass: [0, 4],
        encoded: Map3DMeshData.Map3DHKAirportMidfieldSouthMesh.encoded,
        size: (235.96, 260.25, 24.90))

    /// The control tower (its cab's roof 93.15 m up) and the six-storey technical block beside it.
    static let controlTower = Map3DLandmarkRegistration(
        id: "hk-airport-atc-tower", map: "hongkong",
        // The footprint's middle, 13.69 m east and -13.89 m north of the studio's anchor.
        latitude: 22.3103568299, longitude: 113.9215618705,
        // One floor for the ten (decision 1290 §3), the airfield's level.
        baseHeight: floor,
        palette: [
            Map3DPalette.concrete,
            Map3DPalette.gymGreen,
            Map3DPalette.mtrRoofSilver,
            Map3DPalette.taipeiTempleRidgeGreen,
            Map3DPalette.tileWhite,
            Map3DPalette.tymetroDark,
            Map3DPalette.tymetroSteel,
        ],
        // gymGreen, taipeiTempleRidgeGreen.
        glass: [1, 3],
        encoded: Map3DMeshData.Map3DHKAirportControlTowerMesh.encoded,
        // The Lands Department outlines it stands in the place of that reach beyond it.
        replaces: [(east: -7.77, north: -14.68)],
        size: (51.86, 88.75, 93.15))

    /// The ten, from east to west.
    static let all: [Map3DLandmarkRegistration] = [
        eastHall, northWing, southWing, spine, northSatellite, northWestWing, southWestWing, controlTower, midfieldNorth, midfieldSouth,
    ]
}
