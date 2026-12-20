extension TimetableCheckupBudgets {
    /// Kansai's lines alone (decision 1292; nightly `48492641199` on
    /// 2026-12-10, `main`): Osaka Metro Midosuji Line has 0 not sent, 0
    /// late, 0 late out of a depot and a +1 min peak gap (+0.5 min at
    /// Esaka 08:03 realistic, +0.2 min at Nakamozu 17:50 simple).
    /// Decision 1300: JR Osaka Loop Line (`jrwest:O`, 498 runs, 22 eight-car
    /// 323 series sets stabled in Morinomiya Depot): `simple` has 0 not sent,
    /// 0 late, 0 late out of a depot and +1 min peak gap (+0.6 min at
    /// Morinomiya 07:13); `realistic` has 0 not sent, 4 late (3 out of
    /// Morinomiya Depot during the 07:30 peak headway step-up from 300 s to
    /// 225 s) and +3 min peak gap (+2.6 min at Morinomiya 07:30).
    /// Decision 1301: Sanyo Shinkansen (`sanyoshinkansen:SYK`, 282 runs, 16-car
    /// N700S/500 sets with Shin-Osaka Sidings, `realistic` only): 0 not sent,
    /// 0 late (worst 0.2 min), 0 late out of depot (4/4 on time) and +0.0 min
    /// peak gap (7.5 against 7.5 at Shin-Kobe 07:07).
    static let kansaiFull: [String: TimetableCheckup.Budget] = [
        // Decision 1424 gave the Hanshin Main Line (`hanshin:HS`, decision
        // 1333, 250 runs) its first numbers: 16 six-car sets turned at
        // 大阪梅田 and 元町 in 3 min 20 s, and 31 calls 11 s longer each in
        // the game (36 s, not the timetable's 25) left them no turn: 0 / 82
        // / 2 / +13 realistic, 3 / 93 / 4 / +18 simple. Decision 1427
        // (`tools/kansai-map/extract_kansai_runs.py`'s `GAME_DWELL_LINES`
        // and `LINE_RECOVERY`) counts the sets by the game's dwell and five
        // minutes at each end: 20 sets, the twelve not at an end overnight
        // in the Amagasaki Depot's twelve sidings. Measured 2026-12-13:
        // realistic 12 late (82), worst 元町 05:40 26.7 min; the rest are
        // 元町's first runs out of the depot (05:50 18 min, 06:00 17 min,
        // 07:52 6 min: the depot is 24 stations from 元町) and its 07:30 to
        // 08:22 step-up to 7.5 min, 6 to 11 min late; peak gap +4.5 min
        // (12.0 against 7.5 at 元町 07:48). Simple 61 late (93), 3 not sent
        // (元町 05:40, 18:00, 18:07), 9 of 21 runs out of the depot late
        // (4 of 12 before; more sets come out of it), worst gap still
        // 元町 18:39, 25.0 against 7.5. What is left is the depot's distance
        // from 元町, the decision's next step.
        // Decision 1646: tightened peak gap +5 → +4 after decision 1626
        // (nightlies 49932453291–50390229847 and `main` `fd1ad6eb1`: 250 runs,
        // 0 not sent, 12 late, 3 of 12 late out of a depot, peak gap +3.5 min,
        // 11.0 against 7.5 at 元町 07:47).
        // Decision 1675: the Ishiyagawa Depot, 6 km from 元町 (eight
        // sidings; the six sets standing overnight between 新在家 and
        // 神戶三宮 are there, not in Amagasaki). Measured 2026-12-20 on
        // `main` `f5b0e705` with it: realistic 0 late (12; worst 4.2 min),
        // 0 of 18 runs out of a depot late (3 of 12), peak gap +2.5 min
        // (10.0 against 7.5 at 元町 07:56); simple 0 not sent (3), 22 late
        // (61; worst 15.7 min, in the 07:15 to 09:15 and 17:15 to 19:07
        // peaks), 1 of 22 out of a depot late (9 of 21), peak gap +15.7
        // min (23.2 against 7.5 at 大阪梅田 17:30; 25.0 at 元町 before).
        "hanshin:HS realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 3),
        "hanshin:HS simple": .init(notSent: 0, late: 22, lateOutOfDepot: 1, peakGapMinutes: 16),
        "jrwest:O realistic": .init(notSent: 0, late: 4, lateOutOfDepot: 3, peakGapMinutes: 3),
        "jrwest:O simple": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 1),
        "osakametro:M realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 1),
        "osakametro:M simple": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 1),
        // Decision 1646: tightened peak gap +1 → +0 (282 runs, 0 / 0 / 0,
        // worst 0.2 min, peak gap +0.0 min across nightlies 49750330616–50390229847
        // and `main` `fd1ad6eb1`).
        "sanyoshinkansen:SYK realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 0),
    ]
}
