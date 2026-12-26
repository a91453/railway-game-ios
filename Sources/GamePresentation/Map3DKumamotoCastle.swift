// Decision 2118: Kumamoto Castle (熊本城) on Fukuoka's map: the great and
// the small keep on their curving stone walls (musha-gaeshi), and the Uto
// turret (宇土櫓) with the long wing south of it, as it stood before the
// earthquake of 2016. The local studio's models, measured on seven
// photographs, OpenStreetMap's outlines and the Geospatial Information
// Authority of Japan's heights; they take the place of decision 1018's.
// Written by `tools/landmarks/glb_to_swift.py --turn 0 --centre` (``encoded``;
// decision 2118 has the commands). The long wall is ``Map3DKumamotoNagabei``.
//
// The studio measured each part from its own origin; registered at the
// middle of its footprint, each stands where it does there.

import Map3DMeshData

extension Map3DPalette {
    /// Decision 1018: grey roof tiles (the castle's, Chi Lin Nunnery's),
    /// the studio's `slate`, the tourist train's roof grey.
    static let roofSlate = Map3DColor.rgb(0x5A5F65)
}

/// The great keep, the small keep to its north and what joins them.
enum Map3DKumamotoCastleKeep {
    /// plaster, plasterShade, boardBlack, tile, tileEdge, ridge, boardOld,
    /// boardGrey, boardWarm, stone, stoneStep, patina.
    static let palette: [UInt32] = [
        Map3DPalette.ground, Map3DPalette.paved, Map3DPalette.signBracket, Map3DPalette.slateRoofTile,
        Map3DPalette.rail, Map3DPalette.steel, Map3DPalette.arcade, Map3DPalette.shopInterior,
        Map3DPalette.trunk, Map3DPalette.ballast, Map3DPalette.portal, Map3DPalette.patinaGreen,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "kumamoto-castle-keep", map: "fukuoka",
        // 1.43 m east and 0.62 m south of the studio's origin (32.8061710,
        // 130.7058344), the middle of OpenStreetMap's way 331477851.
        latitude: 32.8061654, longitude: 130.7058497,
        // Its base goes 11 m under the studio's 0. The map's smoothed
        // ground has the castle's terrace 6 to 10 m too low: set so that
        // the lowest of the entrance's ten steps comes down to it.
        sink: 6.10,
        palette: palette,
        floodlit: [0],
        encoded: encoded,
        size: (37.24, 64.56, 45.20))
}

/// The Uto turret and the wing south of it.
enum Map3DKumamotoCastleUto {
    static let registration = Map3DLandmarkRegistration(
        id: "kumamoto-castle-uto-yagura", map: "fukuoka",
        // 1.93 m east and 6.08 m south of the studio's origin (32.8064256,
        // 130.7047811), the middle of OpenStreetMap's way 331477852.
        latitude: 32.8063710, longitude: 130.7048017,
        // Its base goes 9 m under the studio's 0. Set so that it stands as
        // far under the keeps, 7.88 m, as it does at Kumamoto: its stone
        // walls show, and the ground is well under its doors.
        sink: 6.33,
        palette: Map3DKumamotoCastleKeep.palette,
        floodlit: [0],
        encoded: encoded,
        size: (23.89, 52.49, 32.36))
}

extension Map3DKumamotoCastleKeep {
    static var encoded: [String: String] { Map3DMeshData.Map3DKumamotoCastleKeepMesh.encoded }
}

extension Map3DKumamotoCastleUto {
    static var encoded: [String: String] { Map3DMeshData.Map3DKumamotoCastleUtoMesh.encoded }
}
