/// Finland placement-audit baseline counts for ``Map3DPlacementAuditBaseline``.
/// See `Map3DPlacementAuditBaseline.swift` for history and update rules.
///
/// Decision 2237: D11 38 → 36 in both, the roads onto the Candle Bridge
/// brought to its deck (nothing else moved).
extension Map3DPlacementAuditBaseline {
    static let sampleFinland = CountryCounts(
        r1: 0,
        r2: 0,
        r3: 0,
        r4: 0,
        d1: 1,
        d2: 0,
        d3: 0,
        d4: 0,
        d5: 2,
        d6: 1,
        d7: 8,
        d8: 0,
        d9: 5,
        d10: 34,
        d11: 36
    )

    static let wholeFinland = CountryCounts(
        r1: 0,
        r2: 0,
        r3: 0,
        r4: 0,
        d1: 1,
        d2: 0,
        d3: 0,
        d4: 0,
        d5: 2,
        d6: 1,
        d7: 8,
        d8: 0,
        d9: 5,
        d10: 34,
        d11: 36
    )
}
