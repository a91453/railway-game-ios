import Map3DMeshData

/// Decision 2482: Taiwan Railway's Lilin Station (臺鐵栗林站) on its viaduct
/// beside Tanfeng Road, north of Taichung: two side platforms under one long
/// roof open down the middle, a steel plate with 25 round holes over the gap,
/// twelve folded screens on either side, rust-red girders from end to end, and
/// under the tracks the pale tiled hall with its wide stairs and glass stair
/// tower. Modelled by the author's studio after the author's own model of it,
/// on OpenStreetMap's tracks and outlines (ODbL) and photographs, with no
/// lettering, and written here by
/// `tools/landmarks/glb_to_swift.py --turn 0 --raise 1.6 --pack`: its feet
/// reach 1.6 m under the street.
///
/// It may stand half a metre further across
/// (``Map3DStationLandmark/maxShift``), no more: the cycle path west of it
/// comes that close.
enum Map3DLilinTRAStation {
    static let registration = Map3DLandmarkRegistration(
        id: "tw-station-tra-lilin", map: "taiwan",
        latitude: 24.234603007, longitude: 120.710618017,
        sink: 1.6,
        palette: [
            Map3DPalette.arcade, Map3DPalette.bridge, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.heritageBrick,
            Map3DPalette.paneSky, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.rail, Map3DPalette.slatGold,
            Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terrazzo, Map3DPalette.tunnelLining,
        ],
        // paneSky: upright panes only. At night the pale concrete is lit:
        // the piers, the platforms' sides and the hall's frame, not the roof.
        glass: [5], floodlit: [3],
        source: .packed(Map3DLilinTRAStationMesh.self),
        station: Map3DStationLandmark(railHeight: 11.2, suppressesPlatforms: .all, keepsBelow: 1.6, minRailHeight: 10.1, maxShift: 0.5,
                                      ownsPlatforms: true),
        size: (84.08, 179.86, 20.22))
}
