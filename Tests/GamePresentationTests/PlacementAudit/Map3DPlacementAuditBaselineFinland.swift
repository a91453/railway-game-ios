/// Finland placement-audit baseline counts for ``Map3DPlacementAuditBaseline``.
/// See `Map3DPlacementAuditBaseline.swift` for history and update rules.
///
/// Decision 2237: D11 38 → 36 in both, the roads onto the Candle Bridge
/// brought to its deck (nothing else moved).
///
/// Decision 2255 (2026-12-27), roads held to their class's grade: D7 8 → 4,
/// D10 34 → 31 and D11 36 → 33 in both.
///
/// Decision 2384 (2026-12-29): D1 1 → 2 in both: a link road by the station
/// rises 1.48 m in 12 m, 2 cm over the limit, to a road that now starts at its
/// bridge's height.
extension Map3DPlacementAuditBaseline {
    static let sampleFinland = CountryCounts(
        r1: 0,
        r2: 0,
        r3: 0,
        r4: 0,
        d1: 2,
        d2: 0,
        d3: 0,
        d4: 0,
        d5: 2,
        d6: 1,
        d7: 4,
        d8: 0,
        d9: 5,
        d10: 31,
        d11: 33
    )

    static let wholeFinland = CountryCounts(
        r1: 0,
        r2: 0,
        r3: 0,
        r4: 0,
        d1: 2,
        d2: 0,
        d3: 0,
        d4: 0,
        d5: 2,
        d6: 1,
        d7: 4,
        d8: 0,
        d9: 5,
        d10: 31,
        d11: 33
    )
}
