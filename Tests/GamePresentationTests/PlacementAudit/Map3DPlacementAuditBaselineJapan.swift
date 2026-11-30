/// Japan placement-audit baseline counts for ``Map3DPlacementAuditBaseline``.
/// See `Map3DPlacementAuditBaseline.swift` for history and update rules.
///
/// Decision 1070 (KAGOSHIMA-PACK, 2026-11-30): Japan's map grew south to
/// 30.98°N (anchor re-centred, base map and buildings rebuilt from
/// 2026-11-28 OpenStreetMap). Whole Japan drops across R1, D2–D7, D9 and
/// D11; D10 moves 9 → 12 (sample 2 → 6) and sample D5 16 → 20 from the
/// shifted 64 m grid alignment.
extension Map3DPlacementAuditBaseline {
    static let sampleJapan = CountryCounts(
        // R1: Japan's 3 are on Kumamoto's city tram, as before.
        r1: 3,
        r2: 0,
        r3: 0,
        r4: 0,
        d1: 1,
        d2: 7,
        d3: 0,
        d4: 1,
        d5: 20,
        d6: 8,
        d7: 1,
        d8: 0,
        d9: 6,
        d10: 6,
        d11: 23
    )

    static let wholeJapan = CountryCounts(
        r1: 15,
        r2: 0,
        r3: 0,
        r4: 1,
        d1: 2,
        d2: 16,
        d3: 2,
        d4: 8,
        d5: 23,
        d6: 9,
        d7: 5,
        d8: 0,
        d9: 22,
        d10: 12,
        d11: 210
    )
}
