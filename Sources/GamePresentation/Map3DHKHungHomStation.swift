// Hong Kong Hung Hom Station north half (香港紅磡站北半), the elevated railway
// station complex north of Hong Kong Coliseum (`hk-coliseum`) at Cheong Wan Road
// on the Hong Kong map: the 11-crest continuous cantilevered white wave-roof
// Exit C concourse with dark glazing and valley columns (OSM way/33613722), the
// nine-band multi-storey car park tower rising to 46.80 m at the north-west
// (way/33613728), the warm-terrazzo south-west office block (way/33613720), the
// twin forecourt taxi canopies, the low north platform roof, and the colonnaded
// elevated concrete station podium (way/224509062 north half, truncated strictly
// at local Y = -95.00 m to stay clear of Hong Kong Coliseum). Modelled from
// scratch by the local studio from OpenStreetMap footprints (ODbL 1.0) and
// street photographs (the private assets repository's
// `game-art-previews/docs/art/hk-hung-hom-station-2026-12/revision-1`; lessons
// in `docs/studio/lessons/hk-hung-hom-station.md`), turned 5.2° clockwise so its
// local +Y axis aligns to the real 5.2° NNE podium bearing (+X at 95.2° ESE) and
// written here by `tools/landmarks/glb_to_swift.py --turn -5.2 --centre`
// (``encoded``). Decision 1826.

import Map3DMeshData

/// Hong Kong Hung Hom Station (north half) at Cheong Wan Road, Kowloon (decision 1826).
enum Map3DHKHungHomStation {
    /// waveRoofWhite (tileWhite), roofSilver (mtrRoofSilver), podiumConcrete
    /// (concrete), towerWarm (terrazzo), roofDark (roofSlate), paneBlue
    /// (mtrCharcoal), paneDark (tymetroDark): all 7 existing ``Map3DPalette``
    /// slots.
    static let palette: [UInt32] = [
        Map3DPalette.tileWhite,
        Map3DPalette.mtrRoofSilver,
        Map3DPalette.concrete,
        Map3DPalette.terrazzo,
        Map3DPalette.roofSlate,
        Map3DPalette.mtrCharcoal,
        Map3DPalette.tymetroDark,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-hung-hom-station", map: "hongkong",
        // OSM way/224509062 north-half origin (22.302946, 114.181895);
        // `--turn -5.2 --centre` shift is (0.00 m east, 0.00 m north).
        latitude: 22.302946, longitude: 114.181895,
        palette: palette,
        glass: [5, 6], floodlit: [3],
        encoded: encoded,
        // LANDMARK-PLINTH (decision 1162): Hong Kong's 64 m drawnGround slopes
        // ~5.88 m across the 150.00 × 190.00 m podium footprint (11.08–16.96 m).
        // Stand the station podium on the highest drawnGround under its foot
        // (zero uphill sinking) and skirt the downhill edge in matching concrete.
        plinth: Map3DPalette.concrete,
        // 150.00 m by 190.00 m turned 5.2° clockwise (bearing 5.2° NNE),
        // 46.80 m to the north-west car park roof plant room.
        size: (166.60, 202.82, 46.80))
}

extension Map3DHKHungHomStation {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKHungHomStationMesh.encoded }
}
