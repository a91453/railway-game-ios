import Map3DMeshData

/// The Tropical Rainforest Conservatory (熱帶雨林溫室) of the National Museum
/// of Natural Science's Botanical Garden in Taichung, decision 2309: the
/// tapering glass hall 31 m tall, held from outside by six leaning steel
/// trusses and their red cables, its two tiers of skylights, the great
/// birdwing butterfly over the forecourt's stairs and the two ponds round
/// it, from the author's studio's model. Its outline and place ©
/// OpenStreetMap contributors, way 219476253, ODbL 1.0; its fronts from
/// photographs.
///
/// Converted with `glb_to_swift.py --turn 0 --raise 0 --centre`: the
/// studio's origin, the glass hall's middle, is 24.15857275, 120.66835045;
/// it is registered at the middle of its footprint, ponds and all, 26.82 m
/// west and 4.45 m south of that.
enum Map3DNMNSRainforestConservatory {
    static let latitude = 24.1585328, longitude = 120.6680864

    /// The ground under it, level at 93 m: it has no footings, and the map's
    /// falls 1.7 m from the hall to the western pond's far end, which would
    /// hang in the air.
    static let site = Map3DLevelledSite(id: "tw-landmark-nmns-rainforest-conservatory", latitude: latitude, longitude: longitude,
                                        west: -59.80, east: 59.80, south: -43.00, north: 43.00, height: 93)

    static let registration = Map3DLandmarkRegistration(
        id: "tw-landmark-nmns-rainforest-conservatory", map: "taiwan", latitude: latitude, longitude: longitude,
        baseHeight: 93,
        palette: [
            Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.slateRoofTile, Map3DPalette.bridge, Map3DPalette.tankSteel,
            Map3DPalette.ground, Map3DPalette.water, Map3DPalette.playerRim, Map3DPalette.signBracket, Map3DPalette.terracottaTile,
            Map3DPalette.slatGold, Map3DPalette.playerRoof, Map3DPalette.limestoneWarm, Map3DPalette.redBrick, Map3DPalette.concrete,
            Map3DPalette.plaza, Map3DPalette.crown, Map3DPalette.embankment,
        ],
        // The glass hall's panes, a third of them lit.
        glass: [0],
        // Lit at night (decision 2242): the pale steel of its trusses and
        // the rings round its glass.
        floodlit: [5],
        source: .packed(Map3DNMNSRainforestConservatoryMesh.self),
        // The conservatory itself, as OpenStreetMap has it.
        replaces: [(26.82, 4.45)],
        size: (117.58, 83.90, 30.96),
        clearsProps: true)
}
