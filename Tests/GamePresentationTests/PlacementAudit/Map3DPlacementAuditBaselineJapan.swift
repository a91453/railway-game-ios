/// Japan placement-audit baseline counts for ``Map3DPlacementAuditBaseline``.
/// See `Map3DPlacementAuditBaseline.swift` for history and update rules.
///
/// Decision 1070 (KAGOSHIMA-PACK, 2026-11-30): Japan's map grew south to
/// 30.98°N (anchor re-centred, base map and buildings rebuilt from
/// 2026-11-28 OpenStreetMap). Whole Japan drops across R1, D2–D7, D9 and
/// D11; D10 moves 9 → 12 (sample 2 → 6) and sample D5 16 → 20 from the
/// shifted 64 m grid alignment.
///
/// 2026-12-02 (REVIEW-L42 P3-4, PLACEMENT-D6-JAPAN): the nightly's whole
/// Japan D6 10 > 9 (run 46602058064, 8a9079e: 熊本市電共用路段 7, 熊本站 3)
/// is back to 9 since #2989 retired the yard outside Kumamoto; measured
/// with #3016 on main d33013f (cloud Linux, Swift 6.4.3), whole Japan
/// also fell D2 16 → 12, D5 23 → 22 and D11 210 → 209.
///
/// Decision 1115 (YAMAGUCHI-PACK, 2026-12-03): the map grew north to
/// 34.70°N and east to 132.25°E (anchor re-centred again, ground rebuilt
/// from 2026-12-01 OpenStreetMap). The 64 m grid lies anew under the
/// sample's two places: R1 3 → 4, D5 20 → 21, D7 1 → 2, D9 6 → 7,
/// D11 23 → 32 (Kumamoto's tram 29 of them), and D10 6 → 2.
extension Map3DPlacementAuditBaseline {
    static let sampleJapan = CountryCounts(
        // R1: Japan's 4 are on Kumamoto's city tram, as before.
        r1: 4,
        r2: 0,
        r3: 0,
        r4: 0,
        d1: 1,
        d2: 7,
        d3: 0,
        d4: 1,
        d5: 21,
        d6: 8,
        d7: 2,
        d8: 0,
        d9: 7,
        d10: 2,
        d11: 32
    )

    static let wholeJapan = CountryCounts(
        r1: 15,
        r2: 0,
        r3: 0,
        r4: 1,
        d1: 2,
        d2: 12,
        d3: 2,
        d4: 8,
        d5: 22,
        d6: 9,
        d7: 5,
        d8: 0,
        d9: 22,
        d10: 12,
        d11: 209
    )
}
