import Map3DMeshData

/// The Kaohsiung Museum of Fine Arts (高雄市立美術館) by Neiweipi, decision
/// 2492: the shallow arch of its porch between red granite columns, the
/// round opening beside it, the slanted skylight behind and the three wings
/// that step down to the west, the author's own model. Its outline and place
/// © OpenStreetMap contributors, way 87243043, ODbL 1.0; its fronts from
/// photographs. No writing is on it. The covered walk that curves round it
/// to the east stays a building of the map's.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3 --pack`: the studio's
/// origin is the middle of its footprint already.
enum Map3DKaohsiungMuseumFineArts {
    static let latitude = 22.65650774773806, longitude = 120.2861992221256

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-kaohsiung-museum-fine-arts", map: "taiwan", latitude: latitude, longitude: longitude,
        sink: 3.2,
        palette: [
            Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.bridge, Map3DPalette.cityRoof,
            Map3DPalette.concrete, Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky,
            Map3DPalette.redBrick, Map3DPalette.roof, Map3DPalette.shopInterior, Map3DPalette.signBracket,
            Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.terrazzo,
        ],
        // Its windows and the dark glass of its porch; its granite lit at
        // night (decision 2242).
        glass: [7, 11], floodlit: [8],
        source: .packed(Map3DKaohsiungMuseumFineArtsMesh.self),
        body: [
            (-48.01, 17.61), (-56.59, 4.96), (-38.64, -7.21), (-40.31, -9.67), (-43.54, -7.49), (-50.31, -17.47),
            (5.63, -55.4), (14.07, -42.95), (21.75, -48.16), (39.25, -22.36), (35.89, -20.09), (42.4, -10.48),
            (38.08, -7.55), (53.35, 14.98), (53.47, 14.9), (56.59, 19.5), (56.32, 19.69), (56.36, 19.76), (55.47, 20.36),
            (55.94, 21.06), (49.94, 25.12), (50.02, 25.24), (26.47, 41.21), (26.39, 41.1), (20.39, 45.16), (19.92, 44.47),
            (15.95, 47.16), (18.42, 50.8), (18.82, 51.31), (19.16, 51.86), (18.09, 52.58), (14.91, 47.86), (14.58, 48.09),
            (14.73, 48.32), (8.34, 52.66), (8.18, 52.43), (3.96, 55.29), (3.92, 55.22), (3.65, 55.4), (0.52, 50.8),
            (0.64, 50.72), (-9, 36.51), (-18.26, 42.78), (-26.67, 30.38), (-21.8, 27.07), (-24.03, 23.79),
            (-33.29, 30.07), (-41.87, 17.42), (-32.61, 11.13), (-34.45, 8.42),
        ],
        size: (113.06, 110.68, 23.06),
        clearsProps: true)
}
