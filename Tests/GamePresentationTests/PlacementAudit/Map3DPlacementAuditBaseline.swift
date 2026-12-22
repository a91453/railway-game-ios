/// PLACEMENT-AUDIT: the counts ``Map3DPlacementAuditTests`` holds the
/// scene to, `main`'s, one a category a country (what each counts: that
/// class's comment). A count over its number is a change for the worse
/// (red); one under it is a fix, and the pull request that makes it
/// lowers the number here (red until it does), so that it cannot come
/// back unseen. The test's log prints every count (`PLACEMENT-AUDIT`
/// lines) and which to lower. Each phase of the repair plan brings its
/// categories to its target. A pull request that changes what is
/// measured (the base maps' monthly rebuild, a line put on sale) moves
/// the counts either way: it writes the new numbers here and says why.
///
/// Layout: per-country baselines live in their own sibling files so pull
/// requests touching different countries do not conflict on the same file,
/// and every metric in ``CountryCounts`` sits on its own line so edits to
/// different categories within one country rarely conflict either:
/// - `Map3DPlacementAuditBaselineTaiwan.swift`
/// - `Map3DPlacementAuditBaselineHongKong.swift`
/// - `Map3DPlacementAuditBaselineJapan.swift`
/// - `Map3DPlacementAuditBaselineKansai.swift`
/// - `Map3DPlacementAuditBaselineFinland.swift`
///
/// Measured on `main` `f5a806e` (2026-11-29: after phase 1, #2882, the
/// base maps of OpenStreetMap of 2026-11-29, #2874, the piers kept off
/// the roads, #2890, the grade cap, #2886, the street furniture's foot,
/// #2892, the fixed levels, #2895, and Nangang's islands and the Kyushu
/// Shinkansen's loops, #2885; ``whole``'s Hong Kong and Finland on
/// `da5fe1b`, a pull request before, which changed neither). Decision 1057
/// (WATER-LEVEL) then moved D4, D10 and D11, both measured again with it
/// on `main` `2f1cc5c`: the water lies level, so the ground of a cell
/// beside it falls to the water across that cell, and a road on the
/// bank there (kept at the bank's height) stands more than 3 m over it
/// (D10 of ``sample``: Hong Kong 49 to 54, Japan 0 to 2, Finland 0 to
/// 10; of ``whole``: Hong Kong 79 to 94, Japan 2 to 9, Finland 0 to 10);
/// D4 of ``whole`` Hong Kong and Japan one more each; D11 Finland 44
/// to 45 in both, and of ``whole`` Japan five fewer. After #2896 the
/// sample and ``whole``'s Hong Kong and Finland were measured again on
/// `main` `8d876f0`; after #2910 (`main` `77bae0b`) the sample and
/// ``whole``'s Japan (D2 20, D3 4, D4 11, D6 11, D10 9, D11 215) were
/// measured again and match this table. The
/// audits' own numbers (``audit``) were counted by another tool over
/// other samples (the pull request that added this compares them).
///
/// Decision 375's later note (ROAD-OVER-TRACK-CLEARANCE, 2026-11-29): a
/// road lifted over the track stands 1.64 m higher (its girder over the
/// wires) and comes down 27 m further each side. Japan's D2 5 → 7 in
/// the sample and 18 → 20 in the whole (Kumamoto's tram, taken as on a
/// bank where it runs in the street), its D4 10 → 11 and D11 213 → 216,
/// Hong Kong's D11 575 → 577; the price of the clearance, as the
/// interchanges' count (`Map3DInterchangeTests`, 370 → 378).
///
/// Decision 1065 (amending decision 607, 2026-11-30): each side street
/// meeting a ramp at 0.5–4.5 m gets its own join dropping back to the
/// ground at 5–11 % (skipping embedded streetcar roads, so D5 is
/// unchanged). D2 falls across Taiwan (4 → 2), Hong Kong (10 → 2, sample
/// 5 → 0) and Finland (1 → 0 in both); Hong Kong's D7 falls (35 → 32) and
/// its sample D11 falls (328 → 323). On sloped hillsides a side street's
/// ramp grade adds to the terrain's own slope, nudging whole D11 slightly
/// (Taiwan 291 → 296, Hong Kong 581 → 587, Japan 215 → 217, sample
/// 20 → 27, Finland 45 → 48 in both).
///
/// Decision 1182 (ROAD-PROFILE-UNIFIED, 2026-12-06): LOESS longitudinal
/// road profiling + roadbed cuts and retaining walls drop sample
/// defects across Taiwan (D11 55 → 43), Hong Kong (D7 22 → 19, D9
/// 26 → 24, D10 54 → 15, D11 323 → 222), Japan (D5 21 → 20, D11
/// 32 → 31), and Finland (D7 9 → 5, D11 48 → 29); whole baselines
/// await the nightly `PLACEMENT_AUDIT=1` run.
///
/// Decision 1196 (TRAM-EMBEDDED-FLUSH, 2026-12-06): ground-level embedded
/// streetcars/LRTs subdivide at 2 m and flush directly to `Map3DRoadBed`
/// (+0.015 m) instead of lifting roads up to `railLift`, dropping sample
/// Japan R1 4 → 3, D2 7 → 1, D5 20 → 4, D11 31 → 12 (D6 8 → 10 as two
/// formerly floating street tram stops now sit at road surface level).
///
/// Decision 1218 (ROAD-LEVELS-V2-HK-FIX, 2026-12-07): wire `streets.levels`
/// into `Map3DPlacementAuditTests.roads(in:)`, remove the Decision 1176
/// upward bias from `build_hk_road_levels.py`, fill unsurveyed alleys with
/// CSDI 5 m DTM, fix < 30 m intersection stubs, and drop elevated skywalk
/// contamination (`> DTM + 8 m`): sample Hong Kong D4 2 → 1, D7 19 → 13,
/// D11 222 → 195; D10 15 → 31 (Tsing Yi ridge/terrace roads now follow 5 m
/// DTM / surveyed grade rather than floating at 64 m `drawnGround`) and D2
/// 0 → 1 (one unclipped 1.5 m MVT tile-buffer stub outside `road.bounds` in
/// Wong Chuk Hang). Whole Hong Kong baseline awaits nightly `PLACEMENT_AUDIT=1`.
///
/// Decision 1221 (FI-ROAD-LEVELS, 2026-12-07): add Rovaniemi's `STRL` v2
/// `road_levels.dat` from Väylävirasto Digiroad 3D centrelines (`link_tila = 3`,
/// `silta_alik = 0`, drivable links within `[-2.5, +3.0]` m of 2 m DEM) and
/// National Land Survey of Finland 2 m bare-earth DEM for streets outside
/// Digiroad (`3220.5 / 3206.5 km` covered): sample Finland D7 5 → 8, D10 10 → 34
/// (sunken E75 highway cut, Candle Bridge ramp and station embankments follow
/// 2 m bare-earth street levels rather than 58 m `heights.dat` triangles,
/// matching Decision 1218), and D11 29 → 38 (real steep riverbank/hillside
/// approaches resolved at 2 m scale). Whole Finland baseline awaits nightly
/// `PLACEMENT_AUDIT=1`.
///
/// Decision 1223 (JP-ROAD-LEVELS, 2026-12-07): add Kyushu's 8-prefecture
/// surveyed `STRL` v2 `road_levels.dat` parts (`fukuoka` + 7 `fukuoka-*`
/// prefecture packs, 973,658 roads / 225,326 km covered from GSI 1 m LiDAR,
/// 5 m DEM and 10 m DEM): sample Japan D1 1 → 5 (Kumamoto moat bridges
/// 0 → 4), D4 1 → 2 (Kumamoto 0 → 1), D10 2 → 35 (Kumamoto 0 → 33 beside
/// Shirakawa/Tsuboi/moat banks where 1 m LiDAR keeps real embankment heights
/// above 58 m `heights.dat` river-averaged cells, matching Decisions 1218 and
/// 1221), and D11 12 → 27 (Tenjin 3 → 11, Kumamoto 9 → 16, fine 1 m LiDAR /
/// 5 m DEM grade relief); R1..R4, D2, D3 and D5..D9 are unchanged. Whole
/// Japan baseline awaits nightly `PLACEMENT_AUDIT=1`.
///
/// 2026-12-08 (`REVIEW-L47` P2-1, `NIGHTLY-PLACEMENT-AUDIT-BASELINES-STALE`):
/// four-region whole-audit sync measured on `main` `6de183987` (Linux x86_64,
/// Swift 6.4.3, `PLACEMENT_AUDIT=1` across all 128 Taiwan surface stations,
/// 4 Hong Kong / 2 Finland / 9 Taiwan / 6 Japan road regions and all bought
/// lines) after Decisions 1182, 1196, 1216, 1218 (#3235), 1221 (#3236),
/// 1222 (#3237), 1223 (#3238), 1224 (#3239), 1225 (#3241), 1226 (#3242), and
/// 1227 (#3240):
/// - Taiwan: pure drops — D7 10 → 8, D10 6 → 3, D11 296 → 193 (R1/R2 0
///   across all 128 surface stations; all 9 road regions match Dec 6
///   `fb52b1f6` after Decision 1224).
/// - Hong Kong: D4 10 → 8, D5 7 → 4, D7 32 → 30, D9 67 → 65, D10 94 → 57,
///   D11 587 → 380; D1 15 → 17 (+1 Decision 1182, +1 Central Decision 1218)
///   and D2 2 → 3 (+1 Wong Chuk Hang MVT tile-buffer stub noted in Decision
///   1218).
/// - Japan: D2 17 → 9, D5 42 → 10 (-76%), D11 208 → 112 (-46%); surveyed
///   1 m LiDAR / 5 m DEM road levels and GSI-centred flush trams raise D1
///   2 → 10, D4 8 → 10, D6 13 → 20, D10 7 → 73, plus two minor items to
///   track as follow-ups: R2 0 → 2 (Nagasaki valley street tram stops
///   體育場城市北 and 螢茶屋 flushed under coarse 58 m `heights.dat` outer
///   ground) and D3 1 → 2 (+1 viaduct pier in carriageway at 博多站).
/// - Finland: syncs to `sampleFinland` — D7 9 → 8, D10 10 → 34, D11 48 → 38.
///
/// Decision 1247 (`REVIEW-L47-JAPAN-R2-D3-PLACEMENT`, 2026-12-09): trench
/// cutting follows actual embedded tram-stop height (`Map3DTramStop.top`)
/// and shared curved trenches, while viaduct piers slide across split
/// segments and escalate to side/portal offsets even after sliding.
/// Measured on Linux x86_64 (Swift 6.4.3): whole Japan clears R2 2 → 0
/// and D3 2 → 0, and whole/sample Hong Kong also clear their lone D3 1 → 0
/// (all other categories, Taiwan and Finland unchanged).
enum Map3DPlacementAuditBaseline {
    typealias Counts = [String: [Map3DPlacementAuditTests.Country: Int]]

    /// Per-country counts for every category in ``counted``, one metric per
    /// field so edits to different metrics in the same country rarely
    /// conflict and missing categories are caught at compile time.
    struct CountryCounts: Sendable {
        let r1: Int
        let r2: Int
        let r3: Int
        let r4: Int
        let d1: Int
        let d2: Int
        let d3: Int
        let d4: Int
        let d5: Int
        let d6: Int
        let d7: Int
        let d8: Int
        let d9: Int
        let d10: Int
        let d11: Int
        let d13: Int

        // Decision 1439: all three kinds of feet reach or pass below
        // openGround, so D13 is zero in every country's sample and whole.
        init(r1: Int, r2: Int, r3: Int, r4: Int, d1: Int, d2: Int, d3: Int, d4: Int, d5: Int, d6: Int,
             d7: Int, d8: Int, d9: Int, d10: Int, d11: Int, d13: Int = 0) {
            self.r1 = r1
            self.r2 = r2
            self.r3 = r3
            self.r4 = r4
            self.d1 = d1
            self.d2 = d2
            self.d3 = d3
            self.d4 = d4
            self.d5 = d5
            self.d6 = d6
            self.d7 = d7
            self.d8 = d8
            self.d9 = d9
            self.d10 = d10
            self.d11 = d11
            self.d13 = d13
        }

        var byCategory: [String: Int] {
            [
                "R1": r1, "R2": r2, "R3": r3, "R4": r4,
                "D1": d1, "D2": d2, "D3": d3, "D4": d4,
                "D5": d5, "D6": d6, "D7": d7, "D8": d8,
                "D9": d9, "D10": d10, "D11": d11, "D13": d13,
            ]
        }
    }

    /// The categories counted, in the order the log prints them.
    static let counted = ["R1", "R2", "R3", "R4", "D1", "D2", "D3", "D4", "D5", "D6", "D7", "D8", "D9", "D10", "D11", "D13"]

    /// The categories this test cannot count, and why: they are held to
    /// the audits' numbers by the pull requests of phase 5, with fixtures
    /// of their own.
    static let uncounted: [String: String] = [
        "R5": "stations and track off OpenStreetMap by more than 3 m; needs an OpenStreetMap extract CI does not have; audit 499",
        "D12": "road width and lanes off OpenStreetMap; the base map keeps neither (phase 5); audit 146",
    ]

    /// The two audits' numbers, for the log.
    static let audit: [String: Int] = [
        "R1": 68, "R2": 14, "R3": 3, "R4": 12, "R5": 499, "D1": 20, "D2": 0, "D3": 25, "D4": 6, "D5": 38, "D6": 11, "D7": 171,
        "D8": 2, "D9": 127, "D10": 75, "D11": 310, "D12": 146,
    ]

    private static func assemble(
        taiwan: CountryCounts,
        hongKong: CountryCounts,
        japan: CountryCounts,
        finland: CountryCounts
    ) -> Counts {
        let byCountry: [(Map3DPlacementAuditTests.Country, [String: Int])] = [
            (.taiwan, taiwan.byCategory),
            (.hongKong, hongKong.byCategory),
            (.japan, japan.byCategory),
            (.finland, finland.byCategory),
        ]
        var result: Counts = [:]
        for category in counted {
            var row: [Map3DPlacementAuditTests.Country: Int] = [:]
            for (country, values) in byCountry {
                row[country] = values[category]
            }
            result[category] = row
        }
        return result
    }

    /// Each pull request's sample (``Map3DPlacementAuditTests/sample``).
    /// Decisions 1055 and 1059 (#2896): Japan's D5 50 → 16 and D6 11 → 9
    /// (the street filled up to the tram's rails, no station house at a
    /// tram stop), Hong Kong's D2 12 → 5 and D4 5 → 2 (the roads at 黃竹坑
    /// no longer carried 17 m up under the viaduct). Those roads lie on
    /// their hillside now, 12–14 % where their class allows 9 %: the
    /// cliffs D2 counted are four stretches of D11 (324 → 328) and one
    /// street light of D7 (21 → 22), the only numbers raised.
    static let sample: Counts = assemble(
        taiwan: sampleTaiwan,
        hongKong: sampleHongKong,
        japan: sampleJapan,
        finland: sampleFinland
    )

    /// The nightly whole audit (``Map3DPlacementAuditTests/whole``).
    /// #2896 (decisions 1055 and 1059), measured on `main` `55bdaf5` with
    /// it: Japan's D5 66 → 31 and D6 16 → 12 (the tram's street), D2 20 →
    /// 19, D4 11 → 10, and R1 22 → 16 (#2893's platforms, which left
    /// these rows); D11 216 → 219, the streets meeting a filled street
    /// held up to it and coming down at the bed's ramp.
    /// Hong Kong's D2 17 → 10 and D4 12 → 9 (黃竹坑), D7 34 → 35 and D11
    /// 577 → 581 (its roads on their hillside, as the sample's); R1 10 →
    /// 0, R2 1 → 0, Finland's R1 1 → 0 and Taiwan's R1 39 → 0 and R2 7 → 0
    /// are #2893's platforms. Not measured again after #2901's airfields.
    static let whole: Counts = assemble(
        taiwan: wholeTaiwan,
        hongKong: wholeHongKong,
        japan: wholeJapan,
        finland: wholeFinland
    )
}
