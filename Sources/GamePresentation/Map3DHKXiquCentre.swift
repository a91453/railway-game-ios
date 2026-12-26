// Hong Kong Xiqu Centre (香港戲曲中心), the 2019 Revery Architecture / Ronald Lu
// & Partners traditional Chinese opera theatre at the south-east corner of the
// West Kowloon Cultural District (Canton Road and Austin Road West) on the
// Hong Kong map: the rounded-corner lantern box wrapped in diagonally pleated
// silver-grey aluminium fins, continuous pale top rim band (38.0 m) and stepped
// roof plant enclosure (40.0 m), three dramatic parted-curtain parabolic corner
// arches (south-east main entrance, north-east, and north-west) with upper
// blue-grey glazing above deeply recessed dark atria and pale balcony bands,
// main-arch ceiling with radial dark slots and opera-red oval ornament, and
// slender leaf-shaped facade slits accented in opera red and cool glass.
// Modelled from scratch by the local studio from OpenStreetMap footprint
// `way/545997140` (ODbL 1.0) and street photographs
// (`hk-xiqu-centre-2026-12/revision-1`; lessons in
// `docs/studio/lessons/hk-xiqu-centre.md`), turned 4.4° anticlockwise so its
// local +X axis aligns to its real 85.6° ENE Canton Road / Austin Road West
// bearing and written here by
// `tools/landmarks/glb_to_swift.py --turn 4.4 --centre` (``encoded``).
// Decision 1837.

import Map3DMeshData

/// Hong Kong Xiqu Centre at 88 Austin Road West, West Kowloon Cultural District (decision 1837).
enum Map3DHKXiquCentre {
    /// finSilver (mtrFrontSilver), finShadow (steel), finBright (tileWhite),
    /// roofGrey (roofSlate), paneBlue (glazing), paneDark (tymetroDark),
    /// operaRed (shopColours[6]): all 7 existing ``Map3DPalette`` slots.
    static let palette: [UInt32] = [
        Map3DPalette.mtrFrontSilver,
        Map3DPalette.steel,
        Map3DPalette.tileWhite,
        Map3DPalette.roofSlate,
        Map3DPalette.glazing,
        Map3DPalette.tymetroDark,
        Map3DPalette.shopColours[6],
    ]

    static let registration = Map3DLandmarkRegistration(
        id: "hk-xiqu-centre", map: "hongkong",
        // OSM way/545997140 surveyed centre (22.3021722, 114.1671927) plus
        // local frame SHIFT rotated +4.4° (+3.99 m east, -1.17 m north) and
        // `--turn 4.4 --centre` shift (-1.82 m east, -0.42 m north), giving a
        // net RealWorldFrame shift of (+2.17 m east, -1.59 m north).
        latitude: 22.3021579, longitude: 114.1672137,
        palette: palette,
        glass: [4, 5], floodlit: [2, 6],
        encoded: encoded,
        // LANDMARK-PLINTH (decision 1162): Hong Kong's 64 m drawnGround slopes
        // ~1.68 m across the 92.88 × 72.90 m footprint (5.10–6.78 m across the
        // West Kowloon excavation dip up to Canton Road). Stand the theatre
        // level on the highest drawnGround under its foot (zero uphill sinking)
        // and skirt the downhill edge in matching concrete.
        plinth: Map3DPalette.concrete,
        // 92.88 m by 72.90 m turned 4.4° anticlockwise (bearing 85.6° ENE),
        // 40.00 m to the stepped roof plant top.
        size: (92.80, 76.89, 40.00))
}

extension Map3DHKXiquCentre {
    static var encoded: [String: String] { Map3DMeshData.Map3DHKXiquCentreMesh.encoded }
}
