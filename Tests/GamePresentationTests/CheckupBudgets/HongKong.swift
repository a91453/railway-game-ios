extension TimetableCheckupBudgets {
    /// Hong Kong's lines alone (decision 844; `main` `2cd9c94`, 2026-11-18).
    /// Decision 849 (the home signal) lowered Hong Kong's under a new
    /// game's rules: the South Island Line from 21 not sent, the East
    /// Rail Line from 15, the Tseung Kwan O Line from 92 late to none
    /// (and the Liujia Line's 3 late).
    /// The Tung Chung Line's went from 2 not sent, 81 late and 6 late out
    /// of a depot to 1, 64 and 7: one more late out of Siu Ho Wan, a run
    /// after midnight, which decision 850 (TCL-DEPOT-CLAIM) took back,
    /// with two of the late runs.
    /// Decision 849's later part (the home signal with block sections
    /// too) lowered Hong Kong's under the realistic rules: the South
    /// Island Line from 10 not sent, the East Rail Line from 4, the Tung
    /// Chung Line from 4 (alone) and 3 (with the Airport Express and the
    /// Disneyland Resort Line, 64 late on `main` `5a1efcf`), the Tseung
    /// Kwan O Line from 92 late to none (and the Liujia Line's 3 late).
    /// Decision 1008 (#2727, Hong Kong's people and jobs from the 2021
    /// census) moved the riders at every station and so the dwell times;
    /// measured on `main` `f1da01c` (run 45805083341), late / late out of
    /// a depot / peak gap:
    /// - EAL_LMC simple: 40 → 36 late (better).
    /// - EAL_LMC realistic: 9 → 15 late, peak gap +3 → +7 min.
    /// - SIL simple: 70 → 80 late, 0 → 1 late out of a depot, peak gap
    ///   +8 → +6 min (Admiralty 18:29, 11.0 min against 5.8).
    /// - SIL realistic: 88 → 68 late, peak gap +7 → +6 min (better).
    /// - TCL simple, alone and with AEL and DRL: 62 → 67 late, 6 → 7 late
    ///   out of a depot (the +19 min at Hong Kong 07:56 is older).
    ///   TIMETABLE-CHECKUP-SAME-MINUTE: 7 → 8 late out of a depot, a
    ///   count, not a change in play: at Hong Kong the 07:44, 07:50,
    ///   07:56 and 08:02 runs went out in one minute (08:14), all read
    ///   off train 4 before; now each off its own, and the 08:02 run's
    ///   train 11 came out of the depot. SIL and EAL simple's peak gaps
    ///   +6 → +4 and +7 → +6 the same way.
    /// - TCL realistic, alone and with AEL and DRL: 17 → 11 late, peak gap
    ///   +13 → +6 and +5 min (better).
    /// Decision 1064 (PUNCTUALITY-SIL-EAL, 2026-11-30): with block sections,
    /// a train following another toward a station's home signal (decision 849)
    /// now stays capped at that home signal instead of extending past it into
    /// the terminus throat kilometres away. Measured on day 1:
    /// - EAL_LMC realistic: 24 → 1 late (worst 5.4 min), peak gap +7 → +1 min.
    /// - SIL realistic: 129 → 11 late (worst 6.0 min, 0 evening peak delays),
    ///   0 → 1 late out of a depot (run 44, 5.0 min), peak gap +7 → +4 min.
    /// - TCL realistic: 11 → 4 late, peak gap +6 → +2 min.
    /// - TCL+AEL+DRL realistic: 15 → 5 late, 3 → 1 late out of a depot,
    ///   peak gap +10 → +4 min; TCL+AEL and DRL+TCL+AEL the same (5 / 1 / +4).
    /// Decision 1322 (HEALTH-168-FUKUOKA-DIAG-FIX, 2026-12-12): the way to
    /// a line's platform keeps left when it takes as many crossovers as
    /// the shortest, not only fewer. The Lok Ma Chau branch's trains ran
    /// back to Sheung Shui on the track they came in by (7.2 km of its
    /// 7.4, the other track unused); now on the other track. Day 1:
    /// - EAL_LMC simple: 36 → 21 late (worst 11.3 → 11.9 min), peak gap
    ///   +6 → +8 min (Lok Ma Chau 08:40, 19.4 min against 12.1; it was
    ///   Sheung Shui 08:38, 17.4): the trains now cross in Lok Ma Chau's
    ///   throat, where the next one waits for them.
    /// - EAL_LMC realistic: 1 → 3 late (worst 5.4 → 5.9 min), peak gap +1
    ///   min as before.
    /// Every other world of Hong Kong measured the same as `main`.
    static let hongKongFull: [String: TimetableCheckup.Budget] = [
        "hk EAL_LMC simple": .init(notSent: 0, late: 21, lateOutOfDepot: 0, peakGapMinutes: 8),
        "hk EAL_LMC realistic": .init(notSent: 0, late: 3, lateOutOfDepot: 0, peakGapMinutes: 1),
        "hk SIL simple": .init(notSent: 0, late: 68, lateOutOfDepot: 1, peakGapMinutes: 4),
        // Decision 1646: tightened on nightlies 49750330616–50390229847 and
        // `main` `fd1ad6eb1`: SIL realistic 0 / 11 / 1 / +4 → 0 / 0 / 0 / +2
        // (458 runs, worst 4.0 min, peak gap +1.0 min, 6.8 against 5.8 at
        // 海怡半島 07:34); TCL realistic 0 / 4 / 1 / +2 → 0 / 1 / 1 / +0
        // (274 runs, worst 5.1 min, peak gap +0.0 min).
        "hk SIL realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 2),
        "hk TCL simple": .init(notSent: 1, late: 67, lateOutOfDepot: 8, peakGapMinutes: 19),
        "hk TCL realistic": .init(notSent: 0, late: 1, lateOutOfDepot: 1, peakGapMinutes: 0),
        "hk TCL+AEL+DRL simple": .init(notSent: 1, late: 67, lateOutOfDepot: 8, peakGapMinutes: 19),
        // Decision 1289: with the Airport Express on the Tung Chung Line's
        // track (below), 1 late, 0 late out of a depot and +3. Decision
        // 1424: +4 here and in the two rows after it, red in the nightlies
        // of 2026-12-12 and 2026-12-13 (after decision 1322) and measured
        // so on `main` `0589763cd`: 0 not sent, 1 late (run 42, due 08:38,
        // 5.1 min), 0 late out of a depot, and the Tung Chung Line's +3.1
        // min at Tung Chung 17:14 (12.1 against 9.0), which rounds up to +4.
        // Decision 1646: after decision 1626 (advancing behind standing trains
        // with block sections), measured across nightlies 49932453291–50390229847
        // and `main` `fd1ad6eb1`:
        // - `TCL+AEL+DRL` and `DRL+TCL+AEL` realistic: 0 / 1 / 0 / +4 →
        //   0 / 3 / 0 / +5 (TCL 3 late: runs 36 due 08:20 5 min, 40 due 08:32
        //   7 min, 53 due 09:08 6 min, worst 7.1 min, peak gap +3.1 min;
        //   AEL 0 late, worst 4.7 min, peak gap +4.7 min, 14.7 against 10.0 at
        //   博覽館 08:43; DRL 0 / 0 / 0 / +0.0).
        // - `TCL+AEL` realistic: tightened 0 / 1 / 0 / +4 → 0 / 1 / 0 / +2
        //   (TCL 1 late, worst 5.1 min, peak gap +2.0 min at 東涌 08:25; AEL
        //   0 late, peak gap +0.7 min).
        // Decision 2439: 3 → 7 late, 0 → 2 of them out of a depot, +5 → +6:
        // late trains keep the curve limits when they set off again on their
        // way (decision 2205), where the leg set off under them.
        "hk TCL+AEL+DRL realistic": .init(notSent: 0, late: 7, lateOutOfDepot: 2, peakGapMinutes: 6),
        // Decision 1058 (BUNDLE-SHARED-TRACK): the Disneyland Resort Line
        // is sold by itself, so the two it meets without it, and with it
        // bought first (2026-11-29, `main` `92f626b`). Under a new game's
        // rules both are the three's numbers. Under the realistic rules
        // decision 1064 lowered both to 5 late, 1 late out of a depot and +4.
        "hk TCL+AEL simple": .init(notSent: 1, late: 67, lateOutOfDepot: 8, peakGapMinutes: 19),
        // Decision 2439: 0 → 1 late out of a depot (decision 2205).
        "hk TCL+AEL realistic": .init(notSent: 0, late: 1, lateOutOfDepot: 1, peakGapMinutes: 2),
        "hk DRL+TCL+AEL simple": .init(notSent: 1, late: 67, lateOutOfDepot: 8, peakGapMinutes: 19),
        // Decision 2439: as the three above.
        "hk DRL+TCL+AEL realistic": .init(notSent: 0, late: 7, lateOutOfDepot: 2, peakGapMinutes: 6),
        // Decisions 1286 and 1289 (AEL-CORRIDOR-ON): the three realistic
        // rows above with the Tung Chung Line and the Airport Express are
        // now played with the Airport Express on the Tung Chung Line's
        // track west of Tsing Yi (decision 1281, on in the game since
        // 1289). Measured 0 not sent, 1 late, 0 late out of a depot and +3
        // each (2026-12-11), from 5 / 1 / +4 budgeted apart; before the
        // empty runs kept to their own line's platforms (decision 1286),
        // 82 late, 3 late out of a depot and +5.
        // This row is the two apart, as a game has them that bought the
        // Airport Express first, or either before decision 1289: what
        // "hk TCL+AEL realistic" played before. Measured 0 not sent, 1
        // late, 1 late out of a depot and +0 (2026-12-11).
        "hk TCL+AEL apart realistic": .init(notSent: 0, late: 1, lateOutOfDepot: 1, peakGapMinutes: 0),
    ]
}
