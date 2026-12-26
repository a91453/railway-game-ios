import Map3DMeshData

/// Decision 2067: Nishinomiya Shrine in Hyogo, the head shrine of Japan's
/// Ebisu shrines, the whole precinct: the vermilion main gate behind its
/// great torii, the 247 m earthen wall round the south and east (大練塀),
/// the worship hall and the three gables of the main hall behind it, the
/// offices' green roofs and the sacred pond with its islands and bridges,
/// from the studio's model (outlines © OpenStreetMap contributors, ODbL
/// 1.0; heights from the Geospatial Information Authority of Japan's
/// elevation tiles).
///
/// Converted with `glb_to_swift.py --turn 0 --raise 3.2 --centre
/// --deeper-bases=-0.3:0.3,-0.2:0.3,0.02:0.4,0.05:0.4` (the two bridges'
/// ends). The studio measured from the front of the worship hall
/// (34.73573, 135.33458); it is registered at the middle of its footprint,
/// 31.74 m east and 77.63 m south of that. The map's ground is within
/// 0.25 m of level there, but its pond's water lies 0.245 m over it where
/// the model's lies 0.08 m, so the whole precinct stands 0.35 m up.
enum Map3DNishinomiyaShrine {
    static let registration = Map3DLandmarkRegistration(
        id: "jp-landmark-nishinomiya-shrine", map: OverseasMap.kansai.packFolder,
        latitude: 34.7350305, longitude: 135.3349280,
        // The 3.2 m its bases go down, less the 0.35 m its 0 stands over
        // the ground at the registered point.
        sink: 2.85,
        // Its materials' names are the palette's own.
        palette: [Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.concrete, Map3DPalette.crown,
                  Map3DPalette.heritageBrick, Map3DPalette.limestoneWarm, Map3DPalette.paneSky, Map3DPalette.patinaGreen,
                  Map3DPalette.paved, Map3DPalette.plaza, Map3DPalette.rail, Map3DPalette.slatGold,
                  Map3DPalette.slateRoofTile, Map3DPalette.steel, Map3DPalette.tankSteel, Map3DPalette.terracottaTile,
                  Map3DPalette.terrazzo, Map3DPalette.timber, Map3DPalette.trunk, Map3DPalette.water],
        // paneSky: the assembly hall's windows.
        glass: [6], floodlit: [9, 11, 15, 16],
        encoded: encoded,
        // The shrine's own buildings (OpenStreetMap ways) that its far
        // model, which clears the ground, leaves out or stands beside:
        // 521259168, 581411845, 521269803, 521269801, 390762304, 521269761,
        // 521269762, 521673081, 521269772, 521269760 and 521269763.
        replaces: [(-53.8, 99.5), (-73.4, -13.2), (-46.3, -21.8), (-48.1, -40.6), (-61.7, -83.7), (73.1, 17.2),
                   (64.3, 16.6), (80.6, 31.8), (84.0, 14.8), (80.2, -1.6), (52.9, 4.2)],
        // The house 4.5 m east of the assembly hall is not the shrine's.
        keeps: [(74.8, 57.0)],
        size: (192.49, 205.13, 14.40))
}

extension Map3DNishinomiyaShrine {
    static var encoded: [String: String] { Map3DMeshData.Map3DNishinomiyaShrineMesh.encoded }
}
