/// Japan placement-audit baseline counts for ``Map3DPlacementAuditBaseline``.
/// See `Map3DPlacementAuditBaseline.swift` for history and update rules.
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
        d5: 16,
        d6: 9,
        d7: 3,
        d8: 0,
        d9: 7,
        d10: 2,
        d11: 20
    )

    static let wholeJapan = CountryCounts(
        r1: 16,
        r2: 0,
        r3: 0,
        r4: 1,
        d1: 2,
        d2: 20,
        d3: 4,
        d4: 11,
        d5: 31,
        d6: 11,
        d7: 10,
        d8: 0,
        d9: 25,
        d10: 9,
        d11: 215
    )
}
