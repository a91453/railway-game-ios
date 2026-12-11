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
        "jrwest:O realistic": .init(notSent: 0, late: 4, lateOutOfDepot: 3, peakGapMinutes: 3),
        "jrwest:O simple": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 1),
        "osakametro:M realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 1),
        "osakametro:M simple": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 1),
        "sanyoshinkansen:SYK realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 1),
    ]
}
