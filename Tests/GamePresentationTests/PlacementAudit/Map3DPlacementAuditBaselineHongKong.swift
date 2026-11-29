/// Hong Kong placement-audit baseline counts for ``Map3DPlacementAuditBaseline``.
/// See `Map3DPlacementAuditBaseline.swift` for history and update rules.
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
        d2: 5,
        d3: 1,
        d4: 2,
        d5: 0,
        d6: 0,
        d7: 22,
        d8: 0,
        d9: 26,
        d10: 54,
        d11: 328
    )

    static let wholeHongKong = CountryCounts(
        r1: 0,
        r2: 0,
        r3: 20,
        r4: 0,
        d1: 15,
        d2: 10,
        d3: 1,
        d4: 10,
        d5: 7,
        d6: 0,
        d7: 35,
        d8: 0,
        d9: 67,
        d10: 94,
        d11: 581
    )
}
