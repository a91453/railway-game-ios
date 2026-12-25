import Map3DMeshData

/// Decision 2179: Hakata Station (JR 博多駅) and the station building over
/// it, in the place of the first model (decision 854's later note): the
/// Hakata exit's front of upright slats with its great clock and the white
/// wave of its canopy on branching posts, the roof garden with its little
/// railway and shrine, the conventional lines' four platforms, the
/// Shinkansen's viaduct with its three and the car park over them, and the
/// Chikushi exit's bands. Modelled by the local studio on OpenStreetMap's
/// outlines and tracks (ODbL), the Geospatial Information Authority of
/// Japan's heights, Project PLATEAU's city model of Fukuoka and photographs,
/// and written here by `tools/landmarks/glb_to_swift.py --turn 0 --raise
/// 2.50` (``encoded``): its feet reach 2.5 m under its ground. A registered
/// landmark (decision 895) and a station landmark (decision 1020,
/// ``Map3DStationLandmark``).
enum Map3DHakataStation {
    static let registration = Map3DLandmarkRegistration(
        id: "hakata-station", map: "fukuoka",
        // The studio's origin, from which the tracks and outlines round it
        // were measured: not the middle of its footprint (`middle` below).
        latitude: 33.5895973, longitude: 130.4203736,
        sink: 2.50,
        palette: [Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.crown, Map3DPalette.embankment,
                  Map3DPalette.ground, Map3DPalette.paneSky, Map3DPalette.paved, Map3DPalette.portal,
                  Map3DPalette.rail, Map3DPalette.signBracket, Map3DPalette.slatGold, Map3DPalette.slateRoofTile,
                  Map3DPalette.steel, Map3DPalette.terracottaTile, Map3DPalette.tunnelLining],
        // paneSky: upright panes only.
        glass: [5],
        encoded: encoded,
        // The Shinkansen's rails 8.6 m over its ground. Its platforms run
        // on north to the road under the tracks, further than south. Not
        // moved off its surveyed place for the tracks the game lays.
        station: Map3DStationLandmark(railHeight: 11.1, keepsBelow: 2.5, maxShift: 0, middle: (5.81, 30.20)),
        // Neighbours clear of it that the plan's 4 m cells reach
        // (OpenStreetMap ways where they have one). The three others
        // it reaches are not kept: pieces on the Shinkansen's viaduct, which
        // would stand as houses across its tracks.
        keeps: [
            (-62.7, 165.2), (110.8, 100.7), (102.2, -7.9),
            (-69.0, 148.1), (-69.0, 132.5),  // 826416678
            (-70.1, 120.6), (-72.7, 98.8),  // 825778277, 737000018
        ],
        size: (202.20, 467.95, 63.50))
}

extension Map3DHakataStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DHakataStationMesh.encoded }
}
