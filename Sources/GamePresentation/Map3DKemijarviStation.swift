import Map3DMeshData

/// Decision 2247: Kemijärvi's railway station of 1954, at the end of the line
/// from Rovaniemi: ochre walls under snowy roofs, a low wing beside a block of
/// two storeys, two brick chimneys, the brick porch on the platform side and
/// the spruces at its northern end. The local studio's model, on
/// OpenStreetMap's outline (way 220938043, © OpenStreetMap contributors, ODbL
/// 1.0), the National Land Survey of Finland's elevation model (CC BY 4.0)
/// and photographs, its boards blank. The church (``Map3DKemijarviChurch``)
/// is 1.9 km away, in the town.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.20`, not `--centre`: the
/// building is on its outline round the studio's own origin.
enum Map3DKemijarviStation {
    static let registration = Map3DLandmarkRegistration(
        id: "fi-station-kemijarvi", map: "rovaniemi",
        // The studio's origin, in the station building.
        latitude: 66.7242227, longitude: 27.4031826,
        // The studio's 2.20 m less 0.35 m: the map's ground rises 0.5 m to
        // the building's street side, and would lie over its paths there.
        sink: 1.85,
        // Its materials' names are the palette's own.
        palette: [
            Map3DPalette.arcade, Map3DPalette.canopy, Map3DPalette.concrete, Map3DPalette.ground, Map3DPalette.heritageBrick,
            Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.signBracket, Map3DPalette.slatGold,
            Map3DPalette.slateRoofTile, Map3DPalette.terracottaTile, Map3DPalette.timber,
        ],
        // paneSky: the windows and the doors' panes.
        glass: [5],
        encoded: encoded,
        // Beside its platform, not over the rails, and never moved off its
        // survey. The game's platforms' middles are up to 14 m past it: its
        // own station building is left out, its platforms stay.
        station: Map3DStationLandmark(railHeight: nil, suppressesPlatforms: .none, maxShift: 0, ownsPlatforms: true, middle: (-1.09, 0.30),
                                      platformReach: 16),
        // 10.56 m over the ground, to the top of the chimney.
        size: (18.03, 41.85, 12.76))
}

extension Map3DKemijarviStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DKemijarviStationMesh.encoded }
}
