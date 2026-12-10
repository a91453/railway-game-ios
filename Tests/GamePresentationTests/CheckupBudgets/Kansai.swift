extension TimetableCheckupBudgets {
    /// Kansai's lines alone (decision 1292; nightly `48492641199` on
    /// 2026-12-10, `main`): Osaka Metro Midosuji Line has 0 not sent, 0
    /// late, 0 late out of a depot and a +1 min peak gap (+0.5 min at
    /// Esaka 08:03 realistic, +0.2 min at Nakamozu 17:50 simple).
    static let kansaiFull: [String: TimetableCheckup.Budget] = [
        "osakametro:M realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 1),
        "osakametro:M simple": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 1),
    ]
}
