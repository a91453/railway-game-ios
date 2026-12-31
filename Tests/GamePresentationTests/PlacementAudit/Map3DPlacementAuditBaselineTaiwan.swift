/// Taiwan placement-audit baseline counts for ``Map3DPlacementAuditBaseline``.
/// See `Map3DPlacementAuditBaseline.swift` for history and update rules.
extension Map3DPlacementAuditBaseline {
    /// Decision 2255 (2026-12-27): the scene is the game's now, with the surveyed
    /// streets (`taiwan_road_levels.dat`) and the water (`taiwan_water.json`), so
    /// these numbers do not compare with the ones before (D1 0, D10 0, D11 43): the
    /// roads lie on the surveyed levels over the 64 m ground, which D10 counts.
    /// Decision 2288 (2026-12-27): D7 3 → 2, no signals under a viaduct's fork.
    static let sampleTaiwan = CountryCounts(
        r1: 0,
        r2: 0,
        r3: 0,
        r4: 0,
        d1: 1,
        d2: 0,
        d3: 0,
        d4: 0,
        d5: 0,
        d6: 0,
        d7: 2,
        d8: 0,
        d9: 4,
        d10: 42,
        d11: 14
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
    ///
    /// Decision 2255 (2026-12-27): counted in the game's own scene, with the
    /// surveyed streets and the water, and with roads held to their class's grade.
    /// The same scene without the decision: D10 113, D11 127, all else as here. In
    /// the plain scene before, D1 1, D4 5, D7 9, D10 3, D11 190. By region D11 is
    /// 17 + 4 + 1 + 11 + 12 + 11 + 4 + 3 + 3; D9 (56) is underpasses in level
    /// streets, which decision 611 gives no portal.
    ///
    /// Decision 2288 (2026-12-27), no signals under a viaduct's fork: D7 12 → 8.
    ///
    /// Decision 2384 (2026-12-29), a viaduct on a hillside runs level rather than
    /// with the ground: D1 14 → 13, D4 6 → 3 (Wuri, a second-level road over a
    /// first-level one) and D11 66 → 69: at 十分望古 one stretch of 84 m rising
    /// up to 1.32 m in 10 m is now two of 18 and 48 m rising up to 1.03 m; at
    /// Wuri a minor road climbs 1.56 m in 10 m for 24 m where 1.2 m is its limit; at
    /// 國姓 a mountain road no longer lifted 6 m off its bed falls as the bed does.
    static let wholeTaiwan = CountryCounts(
        r1: 0,
        r2: 0,
        r3: 0,
        r4: 1,
        d1: 13,
        d2: 2,
        d3: 0,
        d4: 3,
        d5: 1,
        d6: 0,
        d7: 8,
        d8: 0,
        d9: 56,
        d10: 110,
        d11: 69
    )
}
