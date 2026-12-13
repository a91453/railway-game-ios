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
        // Decision 1424: the Hanshin Main Line (`hanshin:HS`, decision 1333,
        // 250 runs, 16 six-car sets) was on sale with no budget, so the
        // nightly checkup held it to nothing. These are its first numbers,
        // a stopgap until `tools/kansai-map/extract_kansai_runs.py` gives
        // it a timetable 16 sets can run; then lower them. Measured
        // 2026-12-13 (`main` `0589763cd`): the timetable turns each set at
        // 大阪梅田 and 元町 in 3 min 20 s (arrive xx:56:40, leave xx:00),
        // and with any turn of 190 s or more it needs 18 sets, not 16. So
        // from 07:37 the 元町 departures run 9 to 24 min late, the 大阪梅田
        // ones after them: 列車29 (大阪梅田 09:00) leaves 09:13, 列車30
        // (09:07) 09:33, a 20.0 min gap against 7.5 (realistic). Evening the
        // same from 17:30. Simple also leaves 3 runs not sent (列車130 元町
        // 05:40, 列車212 元町 18:07, 列車96 大阪梅田 19:15); its worst gap is
        // 元町 18:39, 25.0 against 7.5.
        "hanshin:HS realistic": .init(notSent: 0, late: 82, lateOutOfDepot: 2, peakGapMinutes: 13),
        "hanshin:HS simple": .init(notSent: 3, late: 93, lateOutOfDepot: 4, peakGapMinutes: 18),
        "jrwest:O realistic": .init(notSent: 0, late: 4, lateOutOfDepot: 3, peakGapMinutes: 3),
        "jrwest:O simple": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 1),
        "osakametro:M realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 1),
        "osakametro:M simple": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 1),
        "sanyoshinkansen:SYK realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 1),
    ]
}
