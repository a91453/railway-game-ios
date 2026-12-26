// Hong Kong West Kowloon Station (香港西九龍站), the 2018 Aedas terminus for the
// Guangzhou–Shenzhen–Hong Kong Express Rail Link with its sweeping multi-rib silver
// metal roof rising southwards to 27.0 m, curved rooftop greenery ribbons, dramatic
// south-facing V-wing glazing with white curving structural columns, and recessed
// south entrances on Austin Road West, on the Hong Kong map. Modelled by the local
// studio from photographs (the private assets repository's
// `game-art-previews/docs/art/hk-landmarks-west-kowloon-coliseum-2026-12/revision-3`,
// #875; lessons in `docs/studio/lessons/hk-landmarks-west-kowloon-coliseum.md`),
// turned 6.0° anticlockwise (aligned with Austin Road West and the sculpted atrium
// spine) and written here by `tools/landmarks/glb_to_swift.py --centre --turn 6.0`
// (``encoded``).

import Map3DMeshData

/// Hong Kong West Kowloon Station (2018).
enum Map3DHKWestKowloonStation {
    /// roofSilver, metalBright, frameWhite, roofGreen, paneBlue, paneDark, dark:
    /// all existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.mtrRoofSilver,
        Map3DPalette.tankSteel,
        Map3DPalette.tileWhite,
        Map3DPalette.trackLawn,
        Map3DPalette.glazing,
        Map3DPalette.shadedGlass,
        Map3DPalette.dark,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-west-kowloon-station", map: "hongkong",
        // OSM way 623740603 main sculpted atrium centre (22.3040740, 114.1655553)
        // plus `--centre` shift (+4.72 m east, +0.91 m north).
        latitude: 22.3040822, longitude: 114.1656011,
        palette: palette,
        glass: [4, 5], floodlit: [2],
        encoded: encoded,
        // LANDMARK-PLINTH: the station plaza is level with Austin Road West,
        // while the Copernicus DEM captures the 2011–2015 open-cut excavation
        // pit (-14 m) under the footprint; stand on the surrounding street
        // level and skirt the pit down to the lowest terrain sample.
        plinth: Map3DPalette.concrete,
        // 96.00 m by 200.00 m turned 6.0° anticlockwise, 27.00 m to the south V-wing tip.
        size: (105.13, 203.06, 27.00))
}

extension Map3DHKWestKowloonStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKWestKowloonStationMesh.encoded }
}
