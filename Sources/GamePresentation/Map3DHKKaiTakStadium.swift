// Hong Kong Kai Tak Stadium (香港啟德主場館), the 2025 Populous / Arup 50,000-seat
// flagship arena of Kai Tak Sports Park on the former Kai Tak Airport site in
// Kowloon on the Hong Kong map: the elongated oval bowl (225.80 × 280.80 × 55.00 m,
// OSM relation/13900176) wrapped in four-band triangulated iridescent blue-to-lilac
// facade cladding with staggered colour transitions, two closed white retractable
// roof panels flanked by twin north-south silver main trusses (OSM way/1037933569),
// three deeply recessed serrated-edge concourse openings (south harbour-facing,
// north-east, and north-west) with dark glazing and recessed halls, recessed dark
// ground-floor perimeter with 49 columns, and south and north-east entrance boxes.
// Modelled from scratch by the local studio from OpenStreetMap footprints
// (`relation/13900176`, `way/1037933569`, ODbL 1.0) and photographs
// (`hk-kai-tak-stadium-2026-12/revision-1`; lessons in
// `docs/studio/lessons/hk-kai-tak-stadium.md`), already aligned to true north and
// written here by `tools/landmarks/glb_to_swift.py --centre` (``encoded``).
// Decision 1841.

import Map3DMeshData

/// Hong Kong Kai Tak Stadium at Kai Tak Sports Park, Kowloon (decision 1841).
enum Map3DHKKaiTakStadium {
    /// shellLowerBlue (cityRoofs[4]), shellMidPurple (trimBlue),
    /// shellUpperPurple (e500Roof), shellCrownLilac (tymetroLilac),
    /// roofWhite (tileWhite), trussSilver (tankSteel),
    /// paneBlue (roofSlate), paneDark (tymetroDark):
    /// all 8 existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.cityRoofs[4].color,
        Map3DPalette.trimBlue,
        Map3DPalette.e500Roof,
        Map3DPalette.tymetroLilac,
        Map3DPalette.tileWhite,
        Map3DPalette.tankSteel,
        Map3DPalette.roofSlate,
        Map3DPalette.tymetroDark,
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-kai-tak-stadium", map: "hongkong",
        // OSM relation/13900176 surveyed centre (22.3222275, 114.1973634) plus
        // local frame SHIFT (-0.80 m east, -1.59 m north) and `--centre` shift
        // (0.00 m east, 0.00 m north), aligning within 0.05 m of
        // EventVenueCatalog `hk01` (22.322213, 114.197356).
        latitude: 22.3222132, longitude: 114.1973556,
        palette: palette,
        glass: [6, 7], floodlit: [3],
        encoded: encoded,
        // LANDMARK-PLINTH (decision 1162): Hong Kong's 64 m drawnGround slopes
        // ~2.98 m across the 225.80 × 280.80 m stadium footprint (5.00–7.98 m,
        // smoothed from construction-era DTM excavation/spoil relief). Stand
        // the stadium level on the highest drawnGround under its foot so zero
        // part of the 8.4 m south / north-east entrance boxes is buried, and
        // skirt the downhill perimeter down to lowest ground in matching concrete.
        plinth: Map3DPalette.concrete,
        // 225.80 m east-west by 280.80 m north-south (true-north axis),
        // 55.00 m to the closed retractable roof seam apex.
        size: (225.80, 280.80, 55.00))
}

extension Map3DHKKaiTakStadium {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKKaiTakStadiumMesh.encoded }
}
