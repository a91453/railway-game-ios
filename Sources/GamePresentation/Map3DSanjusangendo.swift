import Map3DMeshData

/// Decision 2039: Sanjusangendo (Rengeo-in) in Kyoto, the whole precinct
/// beside the Tokaido Shinkansen: the main hall, 120 m long, the earthen
/// Taiko wall and the great south gate, the vermilion east gate and its
/// corridors, the bell tower, the water pavilion and the two pond gardens,
/// from the studio's model (outlines © OpenStreetMap contributors, ODbL 1.0;
/// heights from the Geospatial Information Authority of Japan's elevation
/// tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 2.60 --centre
/// --slope=0.012,0.002 --deeper-bases=-0.6:1`. The studio measured from the
/// middle of the main hall (34.987852, 135.771744); it is registered at the
/// middle of its footprint, 6.10 m east and 15.92 m south of that. The real
/// precinct is nearly level; the map's ground climbs 3 m across it from
/// west to east, so its courts lean 0.7° with it and what stands on them
/// stays upright.
enum Map3DSanjusangendo {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-sanjusangendo", map: OverseasMap.kansai.packFolder,
        latitude: 34.9877090, longitude: 135.7718109,
        // The 2.60 m its bases go down, the 0.75 m the slope takes them
        // lower, less 0.29 m: every court is over the drawn ground.
        sink: 3.06,
        // Its materials' names are the palette's own; it has no glass.
        palette: [Map3DPalette.slateRoofTile, Map3DPalette.rail, Map3DPalette.signBracket, Map3DPalette.arcade,
                  Map3DPalette.paved, Map3DPalette.slatGold, Map3DPalette.limestoneWarm, Map3DPalette.concrete,
                  Map3DPalette.shutterGrey, Map3DPalette.timber, Map3DPalette.terracottaTile, Map3DPalette.heritageBrick,
                  Map3DPalette.patinaGreen, Map3DPalette.embankment],
        floodlit: [4, 5, 9, 10, 11],
        encoded: encoded,
        // Six neighbours inside its box, 0.2 m from it at the nearest: the
        // two north of the hall (way 99185523 and the north gate, way
        // 466943459), the one south-west of it (way 466943465) and the three
        // east of the south gate (ways 503072282, 503072281 and 503072279).
        keeps: [(-19.8, 90.5), (47.7, 92.4), (-36, -66), (61.8, -69.8), (63.8, -76.5), (61.3, -85.1)],
        size: (115.14, 175.17, 19.80))
}

extension Map3DSanjusangendo {
    static var encoded: [String: String] { Map3DMeshData.Map3DSanjusangendoMesh.encoded }
}
