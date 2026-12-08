/// Hong Kong placement-audit baseline counts for ``Map3DPlacementAuditBaseline``.
/// See `Map3DPlacementAuditBaseline.swift` for history and update rules.
/// Decision 1247 (`REVIEW-L47-JAPAN-R2-D3-PLACEMENT`, 2026-12-09): general
/// viaduct pier slide + side/portal fallback also clears Hong Kong's lone
/// remaining D3 (`1 → 0` in both sample and whole).
extension Map3DPlacementAuditBaseline {
    static let sampleHongKong = CountryCounts(
        // R1: the height plan's phase 3 (#2893) hangs a platform's walls
        // to the ground, and the count is of the wall's foot since: Hong
        // Kong 1 to 0.
        r1: 0,
        r2: 0,
        r3: 20,
        r4: 0,
        d1: 8,
        d2: 1,
        d3: 0,
        d4: 1,
        d5: 0,
        d6: 0,
        d7: 13,
        d8: 0,
        d9: 24,
        d10: 31,
        d11: 195
    )

    static let wholeHongKong = CountryCounts(
        r1: 0,
        r2: 0,
        r3: 20,
        r4: 0,
        d1: 17,
        d2: 3,
        d3: 0,
        d4: 8,
        d5: 4,
        d6: 0,
        d7: 30,
        d8: 0,
        d9: 65,
        d10: 57,
        d11: 380
    )
}
