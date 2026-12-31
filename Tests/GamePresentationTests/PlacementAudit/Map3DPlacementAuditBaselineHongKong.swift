/// Hong Kong placement-audit baseline counts for ``Map3DPlacementAuditBaseline``.
/// See `Map3DPlacementAuditBaseline.swift` for history and update rules.
/// Decision 1247 (`REVIEW-L47-JAPAN-R2-D3-PLACEMENT`, 2026-12-09): general
/// viaduct pier slide + side/portal fallback also clears Hong Kong's lone
/// remaining D3 (`1 → 0` in both sample and whole).
///
/// Decision 1289 (`AEL-CORRIDOR-ON`, 2026-12-11): the Airport Express
/// bought with the Tung Chung Line runs on its track west of Tsing Yi,
/// so its own track over that stretch is not laid. R3 `20 → 11` in both
/// (the cells under that track are gone with it). R4 `0 → 1` in both:
/// the Airport Express is laid in pieces now, its nodes fall elsewhere,
/// AsiaWorld–Expo's platform lies 3 cm lower, and the last 99 m down to
/// it in the shorter lane of the curve are 25.16 in 1000 (24.85 before;
/// the other track's 100 m are 24.90). The flying junctions' ramps (15
/// edges at 29 to 34 in 1000) are held to their own limit, not counted
/// here (``Map3DPlacementAuditTests/overGrade(world:snapshot:grades:)``).
/// D4 of the whole `8 → 5`: three roads the Airport Express's own
/// viaduct stood low over on that stretch (with the switch off the
/// whole audit still counts R3 20, R4 0, D4 8).
///
/// Decision 1424 (2026-12-13): the whole audit's D7 `30 → 31` and D11
/// `380 → 381`, red in the nightlies of 2026-12-12 and 2026-12-13 after
/// decision 1299 lowered the roads and their markings, and measured so on
/// `main` `0589763cd` (`PLACEMENT_AUDIT_ONLY=hongKong,finland`; D7 by
/// region 18 + 0 + 8 + 5, D11 149 + 37 + 40 + 155). The sample is
/// unchanged.
///
/// Decision 1594 (DEBUG-174, 2026-12-15): the whole audit's D7 `31 → 29`
/// (中環金鐘 18 → 16; by region 16 + 0 + 8 + 5, D11 unchanged), fewer
/// in nightly 49551000589 on `main` `771da7bc4`: decision 1392 (#3498,
/// `ac7da7ba7`) stands the signal posts on the kerb. Not #3508's
/// footbridges and slopes, which the audit's own road steps do not add.
/// The sample is unchanged.
///
/// Decision 1764 (2026-12-21): the whole audit's D11 `381 → 377`
/// (中環金鐘 149 → 145) and D7 `29 → 30` (中環金鐘 16 → 17), side
/// streets that would stand more than 2 m over another street kept on
/// the ground: the one more is a street light that moved with its street
/// to a steep corner's pavement, where two segments' beds differ by
/// 0.22 m (the kind the count already held), not a new step. The sample
/// is unchanged.
///
/// Decision 2255 (2026-12-27), roads held to their class's grade: the whole
/// audit's D7 `30 → 26`, D9 `65 → 63`, D10 `57 → 49` and D11 `377 → 232`; the
/// sample's D9 `24 → 22`, D10 `31 → 22` and D11 `195 → 107`.
///
/// Decision 2288 (2026-12-27), no signals under a viaduct's fork and none in
/// the water: D7 `13 → 12` in the sample and `26 → 25` in the whole audit.
///
/// Decision 2384 (2026-12-29), a viaduct on a hillside runs level rather than
/// with the ground: D1 `8 → 3` and D11 `107 → 104` in the sample, D1
/// `17 → 12` and D11 `232 → 229` in the whole audit. D7 `12 → 13` and
/// `25 → 26`: one prop at 黃竹坑 stands 0.13 m under a road that now starts
/// at its bridge's height.
extension Map3DPlacementAuditBaseline {
    static let sampleHongKong = CountryCounts(
        // R1: the height plan's phase 3 (#2893) hangs a platform's walls
        // to the ground, and the count is of the wall's foot since: Hong
        // Kong 1 to 0.
        r1: 0,
        r2: 0,
        r3: 11,
        r4: 1,
        d1: 3,
        d2: 1,
        d3: 0,
        d4: 1,
        d5: 0,
        d6: 0,
        d7: 13,
        d8: 0,
        d9: 22,
        d10: 22,
        d11: 104
    )

    static let wholeHongKong = CountryCounts(
        r1: 0,
        r2: 0,
        r3: 11,
        r4: 1,
        d1: 12,
        d2: 3,
        d3: 0,
        d4: 5,
        d5: 4,
        d6: 0,
        d7: 26,
        d8: 0,
        d9: 63,
        d10: 49,
        d11: 229
    )
}
