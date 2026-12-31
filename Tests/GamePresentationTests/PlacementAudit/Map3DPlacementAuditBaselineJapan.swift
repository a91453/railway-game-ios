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
/// D11 23 → 32 (Kumamoto's tram 29 of them), and D10 6 → 2. The whole
/// audit (`PLACEMENT_AUDIT_ONLY=japan`, cloud Linux, Swift 6.4.3) is the
/// first since the Nagasaki tram went on sale (#3020; the nightly's of
/// 2026-12-02 was cancelled), so its place 長崎站／山坡道路與高架隧道口 and
/// its 23 street stops (R1) come in too: R1 15 → 39 (Kumamoto's tram 16),
/// D2 12 → 17, D3 2 → 1, D4 8 → 7, D5 22 → 42, D6 9 → 13, D7 5 → 11,
/// D9 22 → 23, D10 12 → 7, D11 209 → 208.
///
/// HEALTH-161 (2026-12-04): the first whole audit since the Kagoshima
/// tram went on sale (decision 1119, #3051), in a job of its own
/// (ci.yml's `Placement audit (japan)`, run 47312788100, 17 minutes): its
/// 15 street stops come in, R1 39 → 54 (Kumamoto's tram 16, Nagasaki's
/// 23, Kagoshima's 15: いづろ通 to 純心學園前), and D4 7 → 8 (博多站 3).
/// Counted as they stand, as Nagasaki's were; the trams' street stops
/// standing off the ground is PLACEMENT-R1-TRAM-STOPS, to be scored.
/// Decision 1196 (TRAM-EMBEDDED-FLUSH, 2026-12-06): street-running embedded
/// tram tracks (and their crossovers, tram stops, and cars) now subdivide at
/// 2 m and flush directly onto the unified `Map3DRoadBed` surface (+0.015 m)
/// instead of lifting roads into a +0.53 m hump. Sample Japan drops sharply:
/// R1 4 → 3, D2 7 → 1 (Kumamoto 0), D5 20 → 4 (-80%), D11 31 → 12 (-61%).
/// D6 rises 8 → 10 because two previously floating (>1.5 m) Kumamoto street
/// tram stops now sit properly on the road surface (+0.365 m safety islands),
/// bringing them within D6's 1.5 m road-level band. Whole baselines await the
/// nightly `PLACEMENT_AUDIT=1` run.
///
/// Decision 1216 (JP-GSI-SNAP-TRAMS-W1A, 2026-12-07): Kumamoto and Nagasaki
/// tram tracks are centred on GSI `optimal_bvmap` `RailCL` (eliminating
/// 3.0–5.4 m opposing-track splits). Sample Japan D5 drops 4 → 3 (-25%);
/// D6 rises 10 → 13 (+3) for the same reason as decision 1196 (centring the
/// avenue tracks places symmetric safety-island stops within the dual-road
/// carriageway band, which D6 does not exclude for `laid.tramStop`); R1
/// moves 3 → 4 (+1, existing `PLACEMENT-R1-TRAM-STOPS` 64 m DEM edge on one
/// shifted stop, awaiting Japan's surveyed `road_levels.dat`).
///
/// Decision 1223 (JP-ROAD-LEVELS, 2026-12-07): all 8 Kyushu prefecture parts
/// load surveyed `road_levels.dat` (`STRL` v2, GSI 1 m LiDAR + 5 m/10 m DEM)
/// through multi-part `StreetLevelGrid.load`. Sample Japan lifts streets out
/// of 58 m river/moat-averaged `heights.dat` cells onto surveyed ground: D1
/// 1 → 5 (Kumamoto 0 → 4), D4 1 → 2 (Kumamoto 0 → 1), D10 2 → 35 (Kumamoto
/// 0 → 33 along Shirakawa/Tsuboi rivers and Kumamoto Castle moat banks), D11
/// 12 → 27 (Tenjin 3 → 11, Kumamoto 9 → 16); R1..R4, D2, D3, D5..D9 hold.
///
/// 2026-12-08 (`REVIEW-L47` P2-1, `NIGHTLY-PLACEMENT-AUDIT-BASELINES-STALE`):
/// whole Japan measured on `main` `6de183987` (Linux x86_64, Swift 6.4.3,
/// `PLACEMENT_AUDIT_ONLY=japan`) after Decisions 1182, 1196, 1216, 1222,
/// 1223, 1225, 1226 and 1227: D2 17 → 9, D5 42 → 10, D11 208 → 112; D1
/// 2 → 10 (博多站 1, 熊本站 4, 熊本市電 4), D4 8 → 10 (博多站 5, 長崎站 3,
/// 熊本市電 1), D6 13 → 20 (長崎站 7, 熊本市電 13), D10 7 → 73 (熊本站 9,
/// 長崎站 29, 熊本市電 33), R2 0 → 2 (長崎市電 體育場城市北, 螢茶屋) and
/// D3 1 → 2 (博多站 2); R1 54 (Kagoshima 15, Nagasaki 23, Kumamoto 16),
/// R3 0, R4 1, D7 11, D8 0 and D9 23 hold.
///
/// Decision 1247 (`REVIEW-L47-JAPAN-R2-D3-PLACEMENT`, 2026-12-09): zero out
/// Japan's last R2 (2 → 0, Nagasaki street tram stops 體育場城市北 and
/// 螢茶屋) and D3 (2 → 0, 博多站／福岡都市高速／鹿兒島本線 viaduct piers)
/// without regressing any other category across whole Japan.
///
/// Decision 1255 (KUMAMOTO-TRAM-THROUGH, 2026-12-09): Line B run through
/// onto Line A past Karashimacho, with no end of its own there: the
/// sample's D5 3 → 1 and D6 13 → 12 (CI, `Swift 6.4 (Linux) / selected-3`);
/// whole Japan not measured again.
///
/// Decision 2288 (2026-12-27), no signals under a viaduct's fork and no bus
/// stops along a bridge: D7 2 → 0 in the sample and 9 → 3 in the whole audit.
///
/// Decision 2384 (2026-12-29), a viaduct on a hillside runs level rather than
/// with the ground: D1 5 → 1 and D11 24 → 23 in the sample, D1 12 → 3 and
/// D11 103 → 99 in the whole audit. D7 0 → 1 and 3 → 4: one prop at 天神
/// stands 0.21 m under a road that now starts at its bridge's height.
extension Map3DPlacementAuditBaseline {
    static let sampleJapan = CountryCounts(
        // R1: Japan's 4 are on Kumamoto's city tram.
        r1: 4,
        r2: 0,
        r3: 0,
        r4: 0,
        d1: 1,
        d2: 1,
        d3: 0,
        d4: 2,
        d5: 1,
        d6: 12,
        d7: 1,
        d8: 0,
        d9: 7,
        d10: 35,
        d11: 23
    )

    /// Nightly `48492641199` on 2026-12-10 (`main`): D5 10 → 8, D6 20 → 19.
    ///
    /// Decision 1298 (`HAKATA-THROAT-D4-BASELINE`, 2026-12-11): D4 10 → 12 after
    /// Decision 1279 (`#3333`) laid Hakata's second northern throat track
    /// (`throatTrack`, `edge(1459)`/`edge(1460)`) 5 m east of track 1 and branched
    /// platform loops 15–16 (`edge(1476)`/`edge(1481)`) off it over the pre-existing
    /// Mikasa River `minor` bridge's west ramp (`p=(137.6,-485.1)`), adding two 5 m
    /// viaduct-clearance cells `(23,-94)` and `(24,-95)` (Hakata D4: 5 → 7).
    ///
    /// Decision 1424 (2026-12-13): D2 9 → 11 and D11 112 → 115, D4 12 → 11
    /// and D5 8 → 7, red in the nightlies of 2026-12-12 and 2026-12-13
    /// after decision 1299 lowered the roads and their markings, and
    /// measured so on `main` `0589763cd` (`PLACEMENT_AUDIT_ONLY=japan`; D2
    /// by region 0 + 0 + 1 + 0 + 10 + 0, Nagasaki's 10; D11 0 + 10 + 11 +
    /// 28 + 50 + 16).
    ///
    /// Decision 1594 (DEBUG-174, 2026-12-15): nightly 49551000589 on
    /// `main` `771da7bc4` (`Placement audit (japan)`): D1 10 → 12, D2
    /// 11 → 16, D4 11 → 13, D5 7 → 12, D10 73 → 75, D11 115 → 123, and
    /// D7 11 → 10. Not new geometry but a new coverage: decision 1448
    /// (#3485, `5dd8925e4`) let the audit's first start (start 0) buy
    /// Kumamoto's city tram after the Hōhi Main Line, the Kyushu
    /// Shinkansen and the Kagoshima Main Line, so 熊本站／田崎橋 is now
    /// measured with the 田崎橋 street track for the first time, where
    /// before the tram was refused there and its region was measured
    /// alone in a later start. By region (佐賀, 博多, 天神, 熊本市電,
    /// 熊本站, 長崎): D2 0 + 0 + 1 + 0 + 5 + 10, D11 0 + 10 + 11 + 17 +
    /// 35 + 50 (熊本站 D2 +5 and D11 +7 of the +8), D1 0 + 1 + 1 + 4 + 6
    /// + 0, D10 0 + 0 + 2 + 33 + 11 + 29, D4 0 + 7 + 1 + 1 + 2 + 2, D5
    /// 0 + 0 + 0 + 4 + 2 + 6. D7 0 + 0 + 2 + 1 + 1 + 6: decision 1392
    /// (#3498, `ac7da7ba7`) stands the signal posts on the kerb. The
    /// attribution reads the regions' counts in the log, not hit by hit,
    /// and the old start-0 log was not reread (UNVERIFIED). 熊本站's five
    /// D2 road steps over 3 m are real and players can see them; they
    /// are left for a later fix, which lowers D2 here to 11.
    ///
    /// Decision 1767 (2026-12-21): R4 1 → 0. The one edge over its grade
    /// was the arm of the Tomiai depot's wye off the Kyushu Shinkansen's
    /// second track (28 ‰ on the line's 25 ‰, 2.2 km from the yard); a
    /// wye that far keeps the line's grade now. Measured on Linux with
    /// ``overGrade(world:snapshot:grades:)`` over the four starts' games.
    ///
    /// Decision 2256 (2026-12-26): D4 13 → 12 (博多站 7 → 6): a high road
    /// crosses over a low viaduct instead of being pressed under it. The
    /// other road and track counts hold (macOS, Swift 6.4.3).
    ///
    /// Decision 2255 (2026-12-27), roads held to their class's grade: D2 16 → 14,
    /// D5 12 → 10, D7 10 → 9, D10 75 → 68 and D11 123 → 103; the sample's D11
    /// 27 → 24.
    ///
    /// Decision 2468 (2026-12-30): D2 14 → 10, D5 10 → 8 and D11 99 → 95,
    /// Nagasaki's (長崎站 8 → 4, 4 → 2 and 31 → 27): since decision 2445
    /// Route 3's sidings lie in the street at 長崎站前. D6 19 → 18: its
    /// islands, which that brought down to the road (21), stop short of
    /// the side street they lay over (長崎站 9 → 6). R1 stays 54: the
    /// Urakami depot's sidings are no tram stops (55).
    static let wholeJapan = CountryCounts(
        r1: 54,
        r2: 0,
        r3: 0,
        r4: 0,
        d1: 3,
        d2: 10,
        d3: 0,
        d4: 12,
        d5: 8,
        d6: 18,
        d7: 4,
        d8: 0,
        d9: 23,
        d10: 68,
        d11: 95
    )
}
