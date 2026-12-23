/// Taiwan placement-audit baseline counts for ``Map3DPlacementAuditBaseline``.
/// See `Map3DPlacementAuditBaseline.swift` for history and update rules.
extension Map3DPlacementAuditBaseline {
    static let sampleTaiwan = CountryCounts(
        r1: 0,
        r2: 0,
        r3: 0,
        r4: 0,
        d1: 0,
        d2: 0,
        d3: 0,
        d4: 0,
        d5: 0,
        d6: 0,
        d7: 3,
        d8: 0,
        d9: 4,
        d10: 0,
        d11: 43
    )

    /// Decision 1424 (2026-12-13): D7 8 → 9, red in the nightlies of
    /// 2026-12-12 and 2026-12-13 and measured so on `main` `0589763cd`
    /// (`PLACEMENT_AUDIT_ONLY=taiwan PLACEMENT_AUDIT_PART=2/2`; by region
    /// 0 + 1 + 0 + 3 + 2 + 2 + 1 + 0 + 0). Every other cell as before.
    /// Decision 1643: D4 4 → 5 (all five at Wuri), D11 193 → 192.
    /// Decision 1764: D11 192 → 190 (bridge ends cut on both sides of
    /// their leap, side streets kept off steps over other streets).
    /// The same nine regions with all 26 lines and with only the 25
    /// other lines gave identical counts, including both R4 grades.
    /// Decision 1845: R4 2 → 1 (the nightly of 2026-12-21 already counted
    /// one; the same with the terminals' double-track throats).
    static let wholeTaiwan = CountryCounts(
        r1: 0,
        r2: 0,
        r3: 0,
        r4: 1,
        d1: 1,
        d2: 2,
        d3: 0,
        d4: 5,
        d5: 1,
        d6: 0,
        d7: 9,
        d8: 0,
        d9: 56,
        d10: 3,
        d11: 190
    )
}
