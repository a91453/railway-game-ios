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
        // Decision 1693: the line's times hold the game's station (36 s a
        // call, and 6 s more between stations), and the trains toward
        // 大阪梅田 leave five minutes after those from it; still 20 sets.
        // Measured 2026-12-20: realistic 0 late (worst 3.7 min), 0 of 18
        // out of a depot late, peak gap +2.5 min as before (10.0 against
        // 7.5 at 大阪梅田 08:02; +3.2 with both ends' trains off together);
        // simple 14 late (22; worst 10.2 min, 07:22 to 09:07 and 17:22 to
        // 18:00), 0 of 21 out of a depot late (1), peak gap +10.2 min
        // (17.7 against 7.5 at 大阪梅田 17:32; +15.7 before). The checkup
        // counts a run late by when it leaves; the trips that came in over
        // five minutes late, which it does not see, went from 250 of 250
        // to none (`DepotReturnReportTests.testARealLineByItsID`).
        "hanshin:HS realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 3),
        "hanshin:HS simple": .init(notSent: 0, late: 14, lateOutOfDepot: 0, peakGapMinutes: 11),
        // Decision 1693: twelve laps an hour each way all day (eight until
        // 06:00), 450 runs, a lap 2,550 s, 18 sets in Morinomiya Depot's 22
        // sidings (498 runs and 22 sets before, 16 an hour in the peaks).
        // Measured 2026-12-20: realistic 0 late (4; worst 2.6 min, a set out
        // of the depot before 06:00), peak gap +0.0 min (+2.6); simple 0
        // late, peak gap +0.0 min (+0.6). The laps that came in over five
        // minutes late went from 344 of 498 to none of 450.
        "jrwest:O realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 0),
        "jrwest:O simple": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 0),
        "osakametro:M realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 1),
        "osakametro:M simple": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 1),
        // Decision 1646: tightened peak gap +1 → +0 (282 runs, 0 / 0 / 0,
        // worst 0.2 min, peak gap +0.0 min across nightlies 49750330616–50390229847
        // and `main` `fd1ad6eb1`).
        // Decision 1723: 280 runs (新神戶's 06:00 and 06:07:30 are not
        // run, and those toward it leave 新大阪 a headway later), the
        // same 0 / 0 / 0, worst 0.7 min, peak gap +0.0 min.
        "sanyoshinkansen:SYK realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 0),
    ]

    /// Decision 1693: Kansai's lines no game round one line can buy, each
    /// with the lines it is sold with, on Kansai's own map
    /// (`TimetableCheckupAllBoughtTests.testKansaiLines`). No night had
    /// played these days: the numbers are their first, measured 2026-12-20
    /// on this decision's branch (Linux, Swift 6.4.4), not targets. Each
    /// world's lines in the order they are laid; by line where a world
    /// has more than one.
    static let kansaiAllBought: [String: TimetableCheckup.Budget] = [
        // 阪急京都本線 (372 runs): every run sent and on time under both
        // rules, peak gap +0.0 min. Listed so that a budget of nothing is
        // a number someone measured.
        "kansai hankyu:HK simple": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 0),
        "kansai hankyu:HK realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 0),
        // JR 京都・神戶線 (338 runs): from 08:00 every run leaves five to
        // thirty minutes late and two of the last are not sent (simple
        // 280 and 281, realistic 259 and 266); peak gap +2.5 min (10.0
        // against 7.5 at 神戶 18:56, at 京都 18:57). Its times give a call
        // the staged 25 s, not the game's 36 (decision 1693's next step).
        // Decision 1711: the line's times hold the game's station (36 s a
        // call, and 2 s more between stations), 26 sets (24 before), 342
        // runs with their positioning runs. Measured 2026-12-21: under
        // both rules 0 not sent (2), 0 late (256; worst 0.0 min), peak gap
        // +0.0 min (+2.5; 7.5 against 7.5 at 京都 and 神戶 07:07). The trips
        // that came in over five minutes late went from 320 of 336 to
        // none of 340 (the latest 44 s).
        "kansai jrwest:A simple": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 0),
        "kansai jrwest:A realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 0),
        // 阪和線 with 關西機場線 (and 關空特急遙 under the realistic rules,
        // as it is sold). Simple: 阪和線 302 runs, 20 not sent (05:45 to
        // 09:00), 88 late (worst 30.7 min), 16 of 19 out of a depot late,
        // peak gap +42.5 min (50.0 against 7.5 at 天王寺 08:03); 關西機場線
        // 146 runs, none late. Realistic: 阪和線 1 not sent (run 17), 35
        // late (worst 28.2 min, 05:07 to 10:15), 13 of 19 out of a depot
        // late, peak gap +18.7 min (26.2 against 7.5 at 和歌山 08:03);
        // 關西機場線 and 遙 (76 runs, worst 3.7 min) none late.
        // Decision 1723: not changed. 日根野支所 sends a train out some 18
        // minutes after its last toward 和歌山 and 31 after its last toward
        // 天王寺 (simple, the second day: 05:09, 05:27, 05:46, 06:05 and
        // 05:11, 05:42), and each end wants eight before the first train
        // from the other end comes in at 06:31.
        // Every 15 minutes until 06:00 was measured and is not kept:
        // simple 19 / 100 / 15 / +20, realistic 2 / 22 / 7 / +23, a
        // column worse under each.
        // Decision 1746: 遙 leaves 京都 at :11 and :41 and 關西機場 at :23
        // and :53, between 關西機場線's trains at the airport's two
        // platforms, with five sets (six): 75 runs, none late (worst 0.0
        // min, 3.7 before), and 關西機場線 as it was. These numbers count
        // departures and stay; what the change mends is arrivals (30 of
        // 34 trains from 京都 came in 8 or 14 minutes late, now only the
        // last), held by `KansaiHanwaKankuDayTests`.
        // Decision 1821: on short lines a depot sends trains to an end one
        // after another: simple 11 not sent (17 before, on the platforms'
        // real lengths), 60 late (90), peak gap +15.5 min (+20.5; 23.0
        // against 7.5 at 和歌山 08:21). Of 18 out of a depot 17 are late
        // (14): the runs sent now that were not sent before, a few minutes
        // late; raised from 16, the owner's choice on 2026-12-23
        // (docs/decisions/1821.md).
        // Decision 2439: 11 → 13 not sent and +16 → +18, since visitors from
        // outside are shared out by one unit (decision 2167) and trains dwell
        // longer; late (57) and late out of a depot (16) stay below.
        // Decision 2565: tightened from 13 / 60 / 17 / +18 to what is
        // measured; `main` was already this good, and 2565 changes nothing
        // here.
        "kansai jrwest:R+jrwest:S simple": .init(notSent: 1, late: 4, lateOutOfDepot: 2, peakGapMinutes: 2),
        "kansai jrwest:R+jrwest:S+jrwest:HRK realistic": .init(notSent: 1, late: 35, lateOutOfDepot: 13, peakGapMinutes: 19),
        // 京阪本線・鴨東線 (366 runs) with 京阪中之島線 (222, none late):
        // the Main Line's runs leave five to eleven minutes late from
        // 08:18 to 10:22 and from 18:18, simple 72 (worst 9.7 min),
        // realistic 80 (worst 11.2 min); peak gap +2.0 min (8.0 against
        // 6.0 at 淀屋橋).
        // Decision 1711: the Main Line's times hold the game's station
        // (36 s a call, and 5 s more between stations), 32 sets (28
        // before), 374 runs. Measured 2026-12-21: under both rules 0 late
        // (72 and 80; worst 0.3 min), peak gap +0.0 min (+2.0; 6.0 against
        // 6.0 at 淀屋橋 17:06); 京阪中之島線 as before. The Main Line's trips
        // that came in over five minutes late went from 346 of the two
        // lines' 588 to none of 596 (the latest 49 s).
        "kansai keihan:KH+keihan:KHN simple": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 0),
        "kansai keihan:KH+keihan:KHN realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 0),
        // 南海本線 (282 runs) with 南海空港線 (218, none late): 56 runs six
        // to eight minutes late under both rules, 08:22 to 10:10 and 18:22
        // on (worst 8.7 min); peak gap +2.5 min (10.0 against 7.5 at 難波
        // and 和歌山市 08:18).
        // Decision 1711: the Main Line's times hold the game's station
        // (36 s a call, and 6 s more between stations), 28 sets (24
        // before), 290 runs. Measured 2026-12-21: under both rules 0 late
        // (56; worst 2.0 min simple, 0.0 min realistic), peak gap +0.0
        // min (+2.5; 7.5 against 7.5 at 難波 07:07); 南海空港線 as before.
        // The Main Line's trips that came in over five minutes late went
        // from 266 of the two lines' 500 to none of 508 (the latest 58 s).
        "kansai nankai:NK+nankai:NKA simple": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 0),
        "kansai nankai:NK+nankai:NKA realistic": .init(notSent: 0, late: 0, lateOutOfDepot: 0, peakGapMinutes: 0),
        // 山陽新幹線 with 東海道新幹線, sold under the realistic rules
        // only, running through 新大阪. 山陽新幹線（新神戶—新大阪） 246
        // runs, 123 late (every other run five to fifteen minutes, all
        // day), 1 of 20 out of a depot late, peak gap +2.0 min; 東海道新幹線
        // 386 runs, 9 late (worst 7.7 min), 1 of 7 out of a depot late,
        // peak gap +6.1 min (11.6 against 5.5 at 新大阪 19:32); the 36
        // through runs none late. `sanyoshinkansen:SYK realistic` above
        // is the Sanyo line alone, on a map of its own, where none is late.
        // Decision 1723: 山陽新幹線's trains toward 新神戶 leave 新大阪
        // seven and a half minutes after those from it, and 新神戶's
        // first is the 06:15 (its 06:00 and 06:07:30 are not run), so one
        // set starts the day at 新神戶 and three at 新大阪, where the
        // line's sidings are (two and two before).
        // Measured 2026-12-21: 山陽新幹線 244 runs,
        // none late (123; worst 4.7 min), none of 20 out of a depot late,
        // peak gap +0.2 min; 東海道新幹線 386 runs, 1 late (9; run 2, due
        // 06:00, out of 鳥飼 7.7 min late), so 1 of 7 out of a depot
        // late, peak gap +3.2 min (8.7 against 5.5 at 新大阪 08:46); the
        // 36 through runs none late.
        "kansai sanyoshinkansen:SYK+tokaidoshinkansen:TK realistic": .init(notSent: 0, late: 1, lateOutOfDepot: 1, peakGapMinutes: 4),
        // 阪神本線 with 阪神難波線 and 近鐵難波・奈良線, which run through
        // 大阪難波. Simple: 阪神本線 22 late (14 alone), peak gap +13.2 min;
        // 阪神難波線 43 late (worst 14.7 min), +3.5 min; 近鐵難波・奈良線 3
        // not sent (runs 7, 9, 33), 26 late (worst 29.7 min), peak gap
        // +34.7 min (40.7 against 6.0 at 大阪難波 07:58). Realistic: 阪神
        // 本線 none late, +2.5 min, as alone; 阪神難波線 38 late (worst 8.7
        // min); 近鐵難波・奈良線 50 late (worst 24.7 min), 5 of 15 out of a
        // depot late, peak gap +5.0 min (11.0 against 6.0 at 近鐵奈良
        // 08:30).
        // Decision 1723: not changed. With the game's station in 阪神
        // 難波線's times (18 s more) the simple rules had 3 / 40 / 0 / +35
        // (阪神難波線 2 late) and 大阪難波 was full after midnight (eight
        // sets, a deadlock from 00:22 to the morning); with seven sets
        // 4 / 112 / 2 / +38. With it in 近鐵難波・奈良線's (14 s more)
        // 2 / 93 / 0 / +13, its own runs 82 late.
        "kansai hanshin:HS+hanshin:HSN+kintetsu:A simple": .init(notSent: 3, late: 91, lateOutOfDepot: 0, peakGapMinutes: 35),
        "kansai hanshin:HS+hanshin:HSN+kintetsu:A realistic": .init(notSent: 0, late: 88, lateOutOfDepot: 5, peakGapMinutes: 5),
    ]
}
