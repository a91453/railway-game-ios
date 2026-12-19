extension TimetableCheckupBudgets {
    /// Taiwan's lines alone (decision 844; `main` `2cd9c94`, 2026-11-18).
    /// Decision 871 (the Taoyuan Airport MRT under the Tamsui River and
    /// at Huanbei, its viaduct stations at 16 m) moved its realistic
    /// day from 2 not sent, 26 late, 11 late out of a depot and a peak
    /// gap of +10 min to 1, 19, 7 and +13 (one gap of 27.7 min against
    /// 15 at Airport Terminal 1 at 18:01); under a new game's rules it
    /// is as it was. Decision 943 (the Ministry of the Interior's 20 m
    /// terrain) moved it again: realistic 1, 9, 4, +5 to 1, 20, 6, +13
    /// (27.7 min against 15 at Airport Terminal 1 at 18:01), simple 12,
    /// 97, 10, +31 to 13, 92, 9, +31. The line is laid the same length
    /// (871 edges to 803); with the curve limits off its realistic day
    /// is 18 late on the old ground and 16 on the new, so its peaks'
    /// knock-on delays (decision 228) swing with small changes in how it
    /// is laid, not one stretch slower (TYMC-PEAK-CASCADE). Decision 954
    /// (TYMC-DAWN-TAIPEI): Taipei Main Station keeps the trains for its
    /// first runs overnight, realistic 1, 8, 3, +4 to 1, 5, 2, +4.
    /// Decision 993 (THSR-SALE): the Taiwan High Speed Rail, measured
    /// with its ends seven tracks: under the realistic rules none not
    /// sent, 36 late (the worst 26.7 min; most at Zuoying southbound and
    /// at Banqiao and Taipei northbound), 10 late out of a depot and a
    /// peak gap of +12 min (31.7 against 20 at Zuoying at 19:26); with
    /// Taipei to Tainan four tracks, the stopping trains at the side
    /// platforms (THSR-SALE, 2026-11-26), none, 38 (the worst 26.7 min),
    /// 9 and +11.7 min (31.7 against 20 at Zuoying at 19:26). Decision
    /// 1060 (THSR-PLATFORMS, 2026-11-30): Taichung laid with six tracks
    /// and two islands moved the realistic day to none not sent, 37 late
    /// (the worst 26.7 min), 7 late out of a depot (of 55, worst 10.7 min)
    /// and a peak gap of +13.7 min (33.7 against 20.0 at Nangang at 07:58).
    /// Decision 1111 (TERMINUS-BERTH-CHANGE, 2026-12-02): a train stopped
    /// outside a terminus behind one ending its service on its platform
    /// takes a free platform before that service ends; on `main`
    /// `673c4d3` the day was none not sent, 28 late (the worst 22.7 min),
    /// 7 late out of a depot (of 68, worst 15.7 min) and +12.7 min, with
    /// it none, 27 (22.7), 9 (of 67, worst 16.7 min) and +12.7 min, and
    /// two nights' deadlock minutes 47 to 17 (the chains at the termini
    /// from 01:02 to 01:51 gone).
    /// Simple rules have no line of it: it is not sold without block sections.
    /// Decision 1071 (2026-11-30): depot pull-outs to intermediate stops under
    /// block sections now prefer the platform matching their next pending run's
    /// direction (`intermediatePullOutBerths`), taking `tymc:A realistic` from
    /// 2 not sent (`[3, 7]`), 6 late, 2 late out of a depot and +8 min peak gap
    /// (Taipei Main Station 07:45) to **0 not sent** (all 333 runs sent), 11 late
    /// (worst 9.7 min, down from 28.7 min), 4 late out of a depot and +5 min
    /// (+4.7 min at Taipei Main Station 18:31). For `tymc:A simple` (5 not sent
    /// vs 13, 123 late, 8 late out of a depot, +32 min at Airport Terminal 1
    /// 18:23) and `trtc:BR realistic` (0 not sent, 159 late, 0 late out of a
    /// depot, +10 min at Taipei Zoo 18:05), the budgets follow decision 1008
    /// for the post-#2856 (`taut: true`) profile shift.
    /// The Yilan Line under a new game's rules (decision 1093, later): 39
    /// not sent, 43 late (the worst 30.7 min), 14 late out of a depot and
    /// a peak gap of +29 min (49.0 against 20.2 at 八堵 at 19:48), the
    /// same before and after #3012 (`d33013f`, `eec25f4`) and already
    /// short of its timetable when it went on sale (#2990: 10 not sent by
    /// noon of the first day). Without block sections a train holds its
    /// whole route to its next call, and an express from 八堵 to 蘇澳新
    /// passes 22 stops: the trains brought out of 七堵 for 八堵's runs wait
    /// at the platform for a route the trains ahead hold, then go back,
    /// and the run is not sent. As `tymc:A simple`; YILAN-SIMPLE in the
    /// priorities follows it up.
    /// The Yilan Line with block sections (decision 1112, 2026-12-03): on
    /// `main` `e6eaa828f` none of the second day's 173 runs was sent, a
    /// ring of five trains standing from 17:35 of the first day (14 at
    /// Luodong kept by decision 562 for the empty 8, which stood behind
    /// 4, 6 and 12, 12 bound for 14's platform). With the ring let go: 9
    /// not sent, 24 late (the worst 25.7 min), 7 late out of a depot (of
    /// 58, worst 21.6 min) and +7 min (27.0 against 20.2 at 八堵 at
    /// 19:35). The 9 left are three other places (the decision's §5).
    static let taiwanFull: [String: TimetableCheckup.Budget] = [
        "thsr_sched:THSR realistic": .init(notSent: 0, late: 14, lateOutOfDepot: 0, peakGapMinutes: 2),
        // Decision 1149: the Alishan Forest Railway, its trains turning
        // back at its three zigzags; one run late under a new game's rules
        // until its later note (laid within its 66 in 1000, 屏遮那 out of
        // the tunnel), none.
        "afr:AFR_ALISHAN simple": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 0),
        // TIMETABLE-CHECKUP-SAME-MINUTE: 14 → 16 late out of a depot, a
        // count, not a change in play (runs sent in one minute from one
        // station, read off one train before, each off its own now).
        // Traced run by run: the two are the 08:35 from 八堵 (sent 08:43,
        // before read off train 3, now off train 4 from the depot) and the
        // 10:56 (sent 11:10 with the 11:08, before both read off train 6,
        // now off trains 8 and 9 from the depot).
        "tra:宜蘭線 simple": .init(notSent: 39, late: 43, lateOutOfDepot: 16, peakGapMinutes: 29),
        "tra:宜蘭線 realistic": .init(notSent: 0, late: 14, lateOutOfDepot: 6, peakGapMinutes: 7),
        // Decision 1424: the North-Link Line (decision 1360, 93 runs of
        // the second day, Hualien Depot and 蘇澳新) was on sale with no
        // budget. Its first numbers, measured 2026-12-13 (`main`
        // `0589763cd`), traced run by run (a run's index is its place
        // among the line's runs other than 回送):
        // - simple: 38 not sent (31 of them 自強, 20 from 蘇澳新 and 16
        //   from 花蓮, as `tra:宜蘭線 simple` without block sections),
        //   worst gap 蘇澳新 09:56, 90.0 min against 46.6.
        // - realistic: 1 not sent, 4006 (蘇澳新 08:26 to 和平); the
        //   蘇澳新 departures 408 (08:40), 410 (09:27) and 272 (09:40) 29
        //   min late and 4146 (10:23) 25; worst gap 蘇澳新 09:10, 54.0 min
        //   against 46.6.
        "tra:北迴線 simple": .init(notSent: 38, late: 22, lateOutOfDepot: 8, peakGapMinutes: 44),
        // Decision 1643: replaying the unmodified base 56c422f61 and
        // the whole Taiwan branch check both gave 3 / 16 / 6 / +8.
        // On the base, the unsent runs were 18, 45 and 94.
        "tra:北迴線 realistic": .init(notSent: 3, late: 16, lateOutOfDepot: 6, peakGapMinutes: 8),
        // Decision 1594 (DEBUG-174): the Taitung Line (decision 1363,
        // #3522, `c00a32129`; 65 runs of the day, 臺東 depot and 玉里
        // sidings) went on sale with no budget, as the North-Link Line
        // did (decision 1424). Its first nightly, run 49551000589 on
        // `main` `771da7bc4`:
        // - simple: 10 not sent, 13 late (worst 28.7 min), 2 of 15 late
        //   out of a depot (worst 15.7 min), worst gap 花蓮 09:01, 68.0
        //   min against 39.0. That gap is 402 (自強, 花蓮 08:22, next
        //   call 瑞穗 08:58) not sent: 07:53 (4516) to 09:01 (406) is the
        //   68 min. Without block sections a train holds its whole route
        //   to its next call, and 402's passes 13 stops and two
        //   single-track stretches (壽豐–花蓮 17.2 km, 瑞穗–光復 19.9 km)
        //   while 4015, 407, 4517 and 411 come the other way, as
        //   `tra:宜蘭線 simple`. The other 9 not sent were not traced.
        // - realistic: 3 not sent, 5 late (worst 30.7 min, a run out of
        //   a depot), 2 of 16 late out of a depot, +0 (34.7 min against
        //   38.0 at 臺東 18:38). The 3 not sent are a game fault, not
        //   the timetable's, left for a later fix of the dispatching
        //   (the long single-track stretches' cut-off and 玉里's dawn
        //   pull-outs first); lower this budget with it.
        "tra:臺東線 simple": .init(notSent: 10, late: 13, lateOutOfDepot: 2, peakGapMinutes: 29),
        "tra:臺東線 realistic": .init(notSent: 3, late: 5, lateOutOfDepot: 2, peakGapMinutes: 0),
        // Decision 1601: the South-Link Line (40 runs of the day the
        // checkup looks at; 枋寮 sidings past the line's west end, 臺東's
        // four sets on its own tracks), measured on the branch
        // `feat/1601-taiwan-south-link` before its pull request
        // (`TIMETABLE_CHECKUP_ONLY`, a macOS debug build; GameCore is the
        // same on Linux):
        // - simple: 10 not sent, 8 late (worst 26.7 min), 3 of 9 late out
        //   of a depot (worst 19.2 min), worst gap 臺東 18:38, 98.7 min
        //   against 41.0. Without block sections a train holds its whole
        //   route to its next call, as on `tra:臺東線 simple`, and an
        //   express's next call here is often 40 to 90 km of mostly single
        //   line away (枋寮 to 大武 or 知本). Not traced run by run.
        // - realistic: 5 not sent, 6 late (worst 25.7 min, a run out of a
        //   depot), 3 of 8 late out of a depot, worst gap 臺東 18:33, 63.0
        //   min against 41.0. The runs not sent were not traced one by
        //   one; lower these with the single line's dispatching.
        "tra:南迴線 simple": .init(notSent: 10, late: 8, lateOutOfDepot: 3, peakGapMinutes: 58),
        "tra:南迴線 realistic": .init(notSent: 5, late: 6, lateOutOfDepot: 3, peakGapMinutes: 22),
        // Decision 1643: Pingtung's 216 passenger runs and 23 transfers.
        // With block sections only the 12:16 transfer out of Fangliao
        // (run 103) is not sent. Without them the longest peak gap is
        // 57 minutes instead of 34 at Chaozhou.
        "tra:屏東線 simple": .init(notSent: 27, late: 123, lateOutOfDepot: 21, peakGapMinutes: 23),
        "tra:屏東線 realistic": .init(notSent: 1, late: 39, lateOutOfDepot: 14, peakGapMinutes: 0),
        "ntalrt:K simple": .init(notSent: 0, late: 2, lateOutOfDepot: 0, peakGapMinutes: 0),
        "ntalrt:K realistic": .init(notSent: 0, late: 1, lateOutOfDepot: 0, peakGapMinutes: 0),
        "sanying:LB simple": .init(notSent: 0, late: 7, lateOutOfDepot: 0, peakGapMinutes: 5),
        // TIMETABLE-CHECKUP-SAME-MINUTE: 30 → 21 late out of a depot.
        "trtc:BR simple": .init(notSent: 6, late: 179, lateOutOfDepot: 21, peakGapMinutes: 10),
        "trtc:BR realistic": .init(notSent: 0, late: 159, lateOutOfDepot: 0, peakGapMinutes: 10),
        "tymc:A simple": .init(notSent: 5, late: 123, lateOutOfDepot: 8, peakGapMinutes: 32),
        "tymc:A realistic": .init(notSent: 0, late: 7, lateOutOfDepot: 4, peakGapMinutes: 2),
    ]

    /// Taiwan's lines that share a station, bought together (2026-11-18).
    /// The Liujia line's three late runs under the realistic rules are
    /// its own (`tra:LIUJIA realistic`, LIUJIA-LATE), the same with the
    /// Neiwan line bought; under a new game's rules it has none since
    /// decision 849 (measured again on `main` `5a1efcf`), as alone.
    /// Decision 885 (SHALUN-ONE-ISLAND): the Blue Coast Line's trains
    /// run from Hongshulin on the Green Mountain Line's track, and those
    /// toward Fisherman's Wharf share Binhai Shalun's south platform
    /// track with the Green Mountain Line's trains toward Hongshulin
    /// (the game has no level crossing), so some wait there: none not
    /// sent, the latest 19 minutes behind (measured 2026-11-19).
    /// GRADE-CROSSING-SHALUN (decision 885, later): those toward the
    /// wharf now stop on the north face and cross the Green Mountain
    /// Line's track west of the station on the flat, and wait there no
    /// more. Of the 11 runs still late under a new game's rules, 10 leave
    /// Hongshulin late, both lines' (HONGSHULIN-TURN); 4 under the
    /// realistic rules; none late out of the depot (measured 2026-11-19).
    /// HONGSHULIN-TURN: the Green Mountain Line's Hongshulin is laid with
    /// 7 tracks, so the Blue Coast Line's three trains stand there at
    /// night as the real ones do, not one of them at the wharf: none
    /// leaves Hongshulin late. One run is left under a new game's rules,
    /// the Green Mountain Line's from Kanding at 17:38, 15 minutes late,
    /// and its evening peak gap at Hongshulin of 24.7 minutes against 18;
    /// none under the realistic rules (measured 2026-11-19).
    static let taiwanAllBought: [String: TimetableCheckup.Budget] = [
        "taiwan ntdlrt:V+ntdlrt:VB simple": .init(notSent: 0, late: 1, lateOutOfDepot: 0, peakGapMinutes: 7),
        "taiwan tra:LIUJIA+tra:NEIWAN realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 0),
        "taiwan tra:NEIWAN+tra:LIUJIA realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 0),
    ]
}
