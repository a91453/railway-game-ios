#!/usr/bin/env bash
# The Swift package's test selections for ci.yml, and a proof that each one ran
# exactly the tests it was meant to run.
#
#   swift-shards.sh build            `swift build --build-tests -Xswiftc
#                                    -warnings-as-errors`, once more when
#                                    swift-build itself crashes (build_package)
#                                    (a build on the cache that fails is
#                                    built again from nothing, decision 545)
#   swift-shards.sh stamp            set every tracked file's modification
#                                    time from .build's source stamps, so a
#                                    build restored from the cache recompiles
#                                    exactly the changed files (decision 545;
#                                    CI only: it rewrites the checkout's times)
#   swift-shards.sh pack <file>      pack .build into <file> (tar, gzip -1)
#   swift-shards.sh unpack <file>    unpack it where it was built (decision
#                                    411, shared build)
#   swift-shards.sh run <shard>      run one shard after `swift build --build-tests`
#                                    (`selected`: the classes in SELECTED_TESTS)
#   swift-shards.sh select <shard>   print the test IDs a shard selects (offline)
#   swift-shards.sh shards           print the shard names, one per line
#   swift-shards.sh classes          print every class the campaign shards name
#   swift-shards.sh matrix           print them as the JSON matrix ci.yml uses
#   swift-shards.sh relevant         read changed file names on stdin; print
#                                    true if any can change the package's tests
#   swift-shards.sh push-base        print the commit a push to main is compared
#                                    with (push_base below), or nothing
#   swift-shards.sh plan             read a pull request's changed files on
#                                    stdin; print its tier and the tests it
#                                    runs (pr_plan below)
#   swift-shards.sh decide           ci.yml's change detection: whether the
#                                    Swift jobs run, the tier, the matrix
#   swift-shards.sh head-full-run    print a successful full ci.yml run of
#                                    HEAD (head_full_run below), or nothing
#   swift-shards.sh gate             the "Swift CI (gate)" verdict
#   swift-shards.sh ios-gate         a pull request's gate waits for its
#                                    iOS App Build run (ios_gate below)
#   swift-shards.sh superseded       whether a cancelled pull request run was
#                                    replaced by a newer push (superseded)
#
# Shards (a test ID is `Module.Class/method`, as `swift test list` prints it):
#   campaigns-1 .. campaigns-16   the long property, differential and mutation
#                                campaigns, and the golden scenarios, named
#                                below
#   rest                         every test that no campaign shard names: the
#                                ordinary unit and golden tests, the
#                                GamePresentation tests, and whatever is added
#                                later, which therefore always runs somewhere.
#                                Its campaigns are named too since Stage F3b
#                                (it was the slowest shard once they ran on
#                                the track network)
#   all                          everything, for a local full run
#   selected                     the tests SELECTED_TESTS names: a pull
#                                request's partial tier (pr_plan) or its
#                                affected tier (decision 1012). Words are
#                                class names, or `Module.*` for a module
#
# Every shard runs on Swift 6.4 only; the Swift 6.0 job, and its `light`
# selection (everything but the campaigns), were removed on 2026-10-05.
#
# The campaign shards run every test of the classes they name and nothing else;
# `rest` runs every other class. Together they are the whole package
# once, which `run` proves before it starts (the selections partition the
# `swift test list` output) and after it finishes (the tests XCTest reports
# starting are exactly the selection). Moving a class to another shard is an
# edit to classes_of below and nothing else.
#
# `run` needs only bash and coreutils besides swift. SWIFT_EXTRA_ARGS is added
# to every swift invocation (for example --scratch-path, locally);
# SWIFT_TEST_LIST_FILE replaces `swift test list` for offline use;
# SWIFT_SHARD_BATCH_CHARS bounds one `swift test` run (batch_classes).
set -euo pipefail

# The balance follows the measured class times; the `run` summary prints the
# slowest classes of every shard, so a rebalance is a look at those and an edit
# of this table. Take each class's time from the slower of several runs: the
# same class takes about 1.8 times as long on a slower runner (EconomyPropertyTests
# 302 s on one, 513 s on another), and the slow runners are the ones that set
# the wall time.
#
# Stage F3b moved the campaigns to the track network, which made several of
# them slower, and five campaign shards no longer fitted the 20-minute job
# limit (campaigns-2 was cancelled after 18 minutes of tests). Seconds on the
# runner of run 37156617604 (2026-10-03), and, marked ~, estimated from a
# local run at 0.81 times the local time (LinePatternPropertyTests: 427 s
# there, 530 s locally):
#   campaigns-1  EconomyPropertyTests 341, ContinuousTrackPropertyTests 34,
#                PassengerPropertyTests 29, KernelDifferentialTests 105
#   campaigns-2  BoardingPropertyTests ~510
#   campaigns-3  SaveMutationTests 538
#   campaigns-4  LinePatternPropertyTests 427
#   campaigns-5  LineDispatchPropertyTests 409, TimetablePropertyTests 106
#   campaigns-6  ServicePropertyTests ~285, VerticalRailwayPropertyTests 132,
#                NetworkSectionPropertyTests ~42 (Stage F3c, 52 s locally)
#   campaigns-7  ServiceRepeatingPropertyTests ~395
#   campaigns-8  NetworkServicePropertyTests 160, ServiceLinePropertyTests 322
#   campaigns-9  TrafficControlPropertyTests ~370 (Stage U2: with the
#                following campaign, 196 s locally, 455 s locally in all,
#                it no longer fitted beside ServiceRepeatingPropertyTests in
#                campaigns-7)
#   rest         GoldenScenarioTests 35, WorldStateMachineTests 31, and the
#                rest, about 170 in all
# so about 400 to 540 s a shard there, up to about 970 s on a slower runner.
# Stage F3c-3b deleted the grid's campaigns (StationFacilityPropertyTests and
# TrackResourcePropertyTests here, and the grid's position, movement, route
# and topology campaigns from rest) with the grid's tests.
#
# Stages V1 to V3 added campaigns-10 to campaigns-12 and made
# TrafficControlPropertyTests slower (1052 s of tests in run 37260822506);
# after the V3 fixes campaigns-9 and campaigns-12 were cancelled at the
# limit (run 37269381885). So traffic.following has a class of its own,
# TrafficFollowingPropertyTests, and traffic.scheduledMeets runs cases 0 to
# 8 of each seed in ScheduledTrafficPropertyTests and 9 to 17 in
# ScheduledTrafficSecondHalfPropertyTests. Seconds locally (Swift 6.4, two
# shards at a time):
#   campaigns-9   TrafficControlPropertyTests 578
#   campaigns-10  OccupiedRoutingPropertyTests 100
#   campaigns-11  DeadlockPropertyTests 153
#   campaigns-12  ScheduledTrafficPropertyTests 563
#   campaigns-13  TrafficFollowingPropertyTests 558
#   campaigns-14  ScheduledTrafficSecondHalfPropertyTests 563
#
# V4a adds all six three-train cases (18 to 23) of traffic.scheduledMeets,
# across four shards, without reducing any existing case. Swift 6.4 local
# measurements on 2026-10-05, two to four shards running at a time:
#   campaigns-12  ScheduledTrafficPropertyTests 375 s
#   campaigns-14  ScheduledTrafficSecondHalfPropertyTests 377 s
#   campaigns-15  ScheduledOvertakeTrackPropertyTests 179 s
#   campaigns-16  ScheduledOvertakeTrackMiddlePropertyTests 191 s
#   campaigns-17  ScheduledOvertakeTrackLastPropertyTests 136 s
#   campaigns-18  ScheduledOvertakeTrackFinalPropertyTests 195 s
# The new shards stay below 560 s even at 1.8 times these local times.
# Runner measurements are reported in the PR; keep the 20-minute job limit.
# Stage V4b adds campaigns-19: LineRoutePreferencePropertyTests, 18.2 s
# locally on Swift 6.4 (680 full-state/batch-second steps). Existing campaigns
# are unchanged. All jobs keep their 20-minute timeout.
# V4b CI run 37316105112: campaigns-5 took 624 s (LineDispatch 488,
# Timetable 135), campaigns-8 586 s (ServiceLine 305, NetworkService 280).
# Put NetworkService/Timetable beside the 20 s new campaign (~435 s),
# and the smaller campaigns from campaigns-1 beside occupied routing.
# campaigns-1 took 976 s, including Economy 657 s, ContinuousTrack 145 s,
# Kernel 115 s, Passenger 58 s. Economy keeps all 12 cases/seed, split at
# case 6 into campaigns-1/20; the halves' event-volume minima sum to the
# original bound. campaigns-10 carries the smaller classes.
# This preserves all original cases, operations and checks without timeout changes.
# V4c: run 37321507070 passed all 780 tests, but SaveMutation took 732 s.
# Keep every method's original cases/seeds/mutations/assertions; seven methods
# stay in SaveMutationTests (campaigns-3), seven run in its second-half class
# (campaigns-21). New line.singleTrackCapacity's 576 steps use campaigns-22.
# Phase 5F R1: PassengerPlanKeyTests (a 40-station network plan worked out
# afresh twice, and a day of minute calls) took 312 s locally on Swift 6.4;
# it runs alone in campaigns-23 rather than lengthen rest.
# 2026-10-08: rest had become the slowest shard (14.1 min of job on #204's run
# 37727430223, the others at most 11.6), and GoldenScenarioTests took 284 s of
# its 728 s of tests there (RealWorldDemoTests 85, ScheduledTrafficTests 71,
# WorldStateMachineTests 55, the rest under 40 each). The golden scenarios run
# alone in campaigns-24, which leaves rest about 444 s.
# 2026-10-09: the account's runners were the bottleneck, not the shards'
# length. Linux shards themselves waited up to 16 minutes for a runner (run
# 37892260732), and every job also spends about 1.8 minutes starting its
# container and building (44 of the run's 190 job-minutes), so 25 jobs a run
# were 25 runners and 25 builds. The short shards were paired with others,
# keeping every class (and so every test) and no shard above the slowest one,
# old campaigns-7 (ServiceRepeatingPropertyTests, 792 s of tests, alone).
# Seconds of tests, the slower of runs 37892260732 and 37883215492; the old
# shard names on the left are the ones the notes above use:
#   campaigns-1   old 7                                       792
#   campaigns-2   old 6 (652) + old 22 (63)                   715
#   campaigns-3   old 5 (579) + old 17 (100)                  679
#   campaigns-4   old 10 (518) + old 11 (133)                 651
#   campaigns-5   old 12 (501) + old 15 (164)                 665
#   campaigns-6   old 21 (413) + old 1 (276)                  689
#   campaigns-7   old 4 (405) + old 3 (240)                   645
#   campaigns-8   old 19 (465) + old 16 (253)                 718
#   campaigns-9   old 20 (330) + old 24 (321)                 651
#   campaigns-10  old 18 (267) + old 23 (261)                 528
#   campaigns-11  old 14                                      500
#   campaigns-12  old 9                                       492
#   campaigns-13  old 2                                       491
#   campaigns-14  old 8                                       488
#   campaigns-15  old 13                                      468
#   rest          (unchanged)                                 488
# 16 jobs instead of 25; the wall time is still the slowest shard's.
# 2026-10-12: rest had grown to 13.8 minutes of job at the median and up to
# 18.9 (ten runs between 17.8 and 18.9) against the 20-minute limit, as the
# GamePresentation tests grew (docs/research/CI_INCIDENT_2026-10-12.md, 4A-3).
# Two of its slowest classes, both GamePresentation demo-map tests, move to
# the shortest campaign shards: HighSpeedDemoTests to campaigns-11 and
# RealWorldDemoTests to campaigns-15. Estimated on a slow runner: rest about
# 18.9 -> 15.8 minutes, campaigns-11 about 9.5 -> 11.4, campaigns-15 about
# 10.1 -> 11.5; the slowest shard is campaigns-1 again.
# 2026-10-12 (NEXT_PRIORITIES §2 item 6): ReservationShortcutTests, which
# asks route reservation the long way it replaced on long legs (about 1.5
# minutes locally), joins campaigns-10, the shortest shard, rather than rest.
# 2026-10-13: rest reached the 20-minute limit on main (run 38382988433:
# 1042 s of tests, all passing, and the job cancelled at its limit while it
# cleaned up). Eight GamePresentation classes leave it for the shortest
# campaign shards; a GamePresentation file runs the presentation tier
# whichever shard runs its class, so a pull request's tier does not change.
# Seconds on that run: NewGameSavePropertyTests 88 to campaigns-15 (259 s of
# tests); OnboardingTests 52 and LineLossFixesTests 27 to campaigns-14
# (272 s); ScreenshotSceneTests 22 and NewGameBalanceTests 21 to campaigns-8
# (387 s); RealWorldDemoGroundTests 18, RealWorldDataLoadTests 15 and
# MonthlyReportTests 14 to campaigns-12 (461 s). rest about 1042 -> 786 s.
# 2026-10-14: campaigns-14 had become the slowest shard (784 s of tests on
# run 38524235458: ServiceLinePropertyTests 480, LineLossFixesTests 231,
# OnboardingTests 72) while campaigns-3, -5 and -9 took 6 to 6.5 minutes.
# Seconds of tests, the slower of runs 38524235458 and 38521807996:
#   campaigns-14  784 -> 552   LineLossFixesTests (231) to campaigns-5
#   campaigns-5   361 -> 592   ScheduledTraffic 219, ScheduledOvertakeTrack
#                              142, LineLossFixes 231
#   campaigns-6   735 -> 450   EconomyPropertyTests (285) to campaigns-3
#   campaigns-3   405 -> 692   LineDispatch 339, ScheduledOvertakeTrackLast
#                              68, Economy 285
# campaigns-9 (EconomySecondHalfPropertyTests 323, GoldenScenarioTests 281)
# was the other place for EconomyPropertyTests, but would have reached 889.
# The slowest shards are now rest (865) and campaigns-1 (801), unchanged.
# LineLossFixesTests is being made faster (about 30 s); campaigns-5 then
# drops to about 390.
# 2026-10-14, later: on a slow runner campaigns-3 took 1000 s of tests
# (run 38533025112: LineDispatchPropertyTests 590, not 339; Economy 284,
# ScheduledOvertakeTrackLast 125), its job about 19.6 of its 20 minutes.
# LineDispatch alone swings from 322 to 590, so it keeps no large class
# beside it: EconomyPropertyTests moves on to campaigns-12 (TrafficControl
# 476 at most; 508 to 524 s of tests in all), about 800 s with it.
# #571 made LineLossFixesTests about 38 s (231 before): campaigns-5 about
# 450 s. campaigns-1, ServiceRepeatingPropertyTests alone, took up to 802 s
# of tests (run 38521807996) and timed #571's first run out on a slow
# runner. Its campaign now runs as two halves (cases 0 to 14 and 15 to 29
# of every seed): the first stays in campaigns-1 (about 400 s), the second,
# ServiceRepeatingSecondHalfPropertyTests, joins campaigns-6
# (SaveMutationSecondHalfTests 272 to 450 s), about 850 s at most.
# 2026-10-14, later still: rest took 15:45 to 17:01 of tests (1013 s of
# classes in run 38617840641) and, with a 4:25 build on a slow runner, ran
# out of its 20 minutes on main (run 38615317464). Four of its larger
# GameCore classes move to the shortest shards: WorldStateMachineTests (66 s)
# and IdleTrainDeadlockTests (48 s) to campaigns-1 (4:46 to 6:25 of tests),
# ScheduledTrafficTests (45 s) and TurnbackTests (32 s) to campaigns-14
# (5:32 to 7:44); rest drops to about 820 s. FlexDispatchPropertyTests
# (160 s) stays: the self-test's plans use it as a class no campaign names.
# 2026-10-14, after #627: campaigns-6 (SaveMutationSecondHalf 478,
# ServiceRepeatingSecondHalf 395) took up to 873 s of tests and 1060 s of job
# (run 38634945104), campaigns-12 up to 810 s and rest up to 836 s, all
# within three minutes of the limit once the build (up to 2.3 minutes) and
# the job's start are added. Rebalanced on the slowest time of each class in
# the five full runs of main 38634945104, 38634446023, 38631310379,
# 38625192268 and 38615317464 (a shard's sum of those maxima: what a slow
# runner takes for all of it). No shard goes over 715 s (12 minutes), and
# the two halves of each split campaign stay in different shards:
#   campaigns-1   ServiceRepeating 390, ScheduledTraffic 260, WSM 65      715
#   campaigns-2   Service 398, VerticalRailway 217, NetworkSection 50,
#                 SingleTrackCapacity 24 (TurnbackProperty to -13)       690
#   campaigns-3   LineDispatch 602, IdleTrainDeadlock 48,
#                 LineRoutePreference 24 (no large class beside it)       675
#   campaigns-4   unchanged                                               672
#   campaigns-5   SaveMutationSecondHalf 478, ScheduledOvertakeTrack 165,
#                 LineLossFixes 31                                        674
#   campaigns-6   ServiceRepeatingSecondHalf 395, Economy 288             683
#   campaigns-7   LinePattern 401, NetworkService 289                     689
#   campaigns-8   GoldenScenario 333, ScheduledOvertakeTrackMiddle 175,
#                 Timetable 168, NewGameBalance 17, ScreenshotScene 14    708
#   campaigns-9   SaveMutation 359, EconomySecondHalf 350                 708
#   campaigns-10  PassengerPlanKey 405, ReservationShortcut 154, and from
#                 rest NetworkPostcard 63, StationCommerceCard 18,
#                 LineLossDiagnosis 13                                    653
#   campaigns-11  unchanged                                               711
#   campaigns-12  TrafficControl 475, ScheduledOvertakeTrackFinal 177,
#                 the three small GamePresentation classes 47             699
#   campaigns-13  Boarding 624, TurnbackProperty 33                       657
#   campaigns-14  ServiceLine 487, Onboarding 77, CommandLog 59 (from
#                 rest), ScheduledTrafficTests 46, Turnback 32            701
#   campaigns-15  TrafficFollowing 434, ScheduledOvertakeTrackLast 128,
#                 NewGameSave 87, RealWorldDemo 56                        705
#   rest          the other classes                                       703
# The classes taken from rest are GamePresentation's, whose files run the
# presentation tier wherever their class runs, so no pull request's tier
# changes.
# 2026-10-15 (ARCHITECTURE decision 228): the high-speed demo's real day
# runs minute by minute (so no two sets on one edge go unseen) and keeps
# its sets apart, which takes a debug build about 480 s locally for the day
# where it took 140 (main's HighSpeedDemoTests 567 s locally, 443 on CI:
# about 0.78). The day's tests move to a class of their own,
# HighSpeedDemoDayTests, with the demo built and opened again for it: about
# 660 s locally, some 520 on CI. No shard has room for that (each is about
# 700 s), so it is a shard of its own, campaigns-16: one job more. What
# stays of HighSpeedDemoTests in campaigns-11 is about 530 s locally,
# some 415 on CI, as before.
# Later (the #647–#684 review, decision 228 later): a minute moved in one
# go now moves the trains second by second where a set may be held up, as
# sixty one-second steps do (decision 37): HighSpeedDemoDayTests takes
# about 760 s locally where it took 401, TRADemoDayTests 185 where it took
# 162 (CI runs these about as fast as a local debug build: 395 and 164 on
# main's #684 run). Together they passed campaigns-16's 20 minutes (run
# 38822987126). TRADemoDayTests went to campaigns-12 first: its job took
# 18m11s of 20 (run 38825240720), so it goes to campaigns-8, the shortest
# job on that run (9m07s); campaigns-16 keeps the high-speed day alone
# (its job 16m59s).
# On main after #687 (run 38830182218, against #684's 38813149430) the
# longest jobs were campaigns-11 16m58s and campaigns-16 16m57s, past the
# 15m47s of rest before it. Each train's way is now kept while the trains
# move a second (decision 228 later), some 12% off both demos' days, and
# HighSpeedDemoBatchTests goes to campaigns-14 (9m09s on that run), where
# it opens the demo for itself (about a minute). On this branch's run
# (38845130413) campaigns-8 took 18m33s with TRADemoDayTests (186 s of its
# 923), so the TRA day goes to campaigns-12, the lightest shard by
# CLASS_WEIGHTS (about 620 s; a single run's job times swing by minutes). HighSpeedDemoBatchTests, which checks
# that, opens the same demo as HighSpeedDemoTests, so it goes with it to
# campaigns-11 (8m42s with it on run 38822987126).
# 2026-10-16 (the #685–#711 review): after decision 248 (#702) the
# high-speed day is fast again, and campaigns-16 the shortest job (median
# 9.8 min of main's last ten full push runs, 38856199600–38878358538),
# while campaigns-12 ended last in nine of them (median 17.8: its test step
# 14.4, TRADemoDayTests 2.8 of it) and campaigns-14 next (16.6,
# HighSpeedDemoBatchTests 1.5). Both demo classes go to campaigns-16 (about
# 14 min with them); rest (15.7) is then the longest.
# 2026-10-19 (ARCHITECTURE decision 283): the high-speed demo is built over
# the ground at its real structures, about three times as many edges.
# Local debug, each class alone, main fa1e360 against the branch:
# HighSpeedDemoTests 334.6 -> about 517 s, HighSpeedDemoDayTests 240.1 ->
# 443.6, HighSpeedDemoBatchTests 88.6 -> 196.2; TRADemoDayTests 113.9 ->
# 115.8 (unchanged). CI ran main's HighSpeedDemoTests and
# HighSpeedDemoBatchTests about 1.24 times as long as this machine
# (CLASS_WEIGHTS 415 and 110), so their weights are the branch's times
# times 1.24 (HighSpeedDemoDayTests' 780 was from before decision 248).
# campaigns-16 would then hold some 1,150 s of tests (the day and the batch
# test share one build of the demo, so a little less), so
# FlexDispatchPropertyTests (161) goes to campaigns-10, the lightest
# (about 650).
# 2026-10-21: rest timed out on main 4a9685b (run 39603500311): a slow
# runner took its tests about 1.34 times as long as #912's run of the same
# classes (746 s there, past 958 s and unfinished at the 20 minutes on
# main), and a fast runner's rest job was already 12m40s (c841882). Eight
# GamePresentation classes leave rest for the three shortest jobs of
# c841882's run (campaigns-9 8m39s, campaigns-2 9m07s, campaigns-10
# 9m36s); seconds of tests on #912's run (job 119249810901):
#   campaigns-2   RealLineAcquisition 38, Map3DOpenEveryStart 17, Lesson 13
#   campaigns-9   NightSkip 40, Policy 18
#   campaigns-10  RealRailwayTracing 31, Map3DStreetLife 14, Map3D 11
# Rest loses about 182 s (some 245 on a slow runner). These are
# GamePresentation's, so no pull request's tier changes (see 2026-10-14).
# 2026-10-23 (decision 368): two new GamePresentation classes,
# Map3DSceneMemoryTests (it opens the high-speed demo and builds the 3D
# scene round Banqiao: 154 s locally, about 190 on CI) and
# Map3DCoarseChunkTests (26 s locally), go to campaigns-13, the shortest
# job of main eb251ee's run 39889912827 (9 min, 5.6 of tests), not to rest
# (19 min of its 20 on that run). The memory test sat in HighSpeedDemoTests
# first and timed #1070's selected-3 out (run 39894227203); a class of its
# own is dealt by its weight.
# 2026-10-23 (decision 364): rest timed out at its 20 minutes twice on
# #1065's run 39907268084, its tests still passing when cut off. That pull
# request adds LongLegReplayTests' three hours without a deadlock (13 s
# locally) and LoopLineBoardingTests (15 s), both in rest. They go to
# campaigns-11, the shortest job of that run (10.5 min).
# 2026-10-23, later: rest reached the 20-minute limit again on main 43852fa
# (run 39906598034: cancelled after 15.9 minutes of tests; the re-run's
# rest job 19m54s, 953 s of tests for 3526 tests in 469 classes), where
# ffb3ee8's rest took 11 minutes on a fast runner. No class dominates: the
# five slowest took 172 s, the 440 classes under 6 s about 400. So 33
# classes of 6 s or more leave rest for the four shortest jobs of that run
# (campaigns-16 4.8, -7 5.9, -15 6.5, -12 6.6 minutes of tests): every
# GamePresentation class of 6 s or more, whose file runs the presentation
# tier wherever its class runs, and the four GameCore classes over 25 s
# (LocalPass 59, LineAccounts 33, CityRequests 28, LoadJourneyCache 27).
# The smaller GameCore classes stay, as a class a campaign shard names
# counts as an edited campaign in pr_plan; AchievementsTests and
# TrainSessionPropertyTests stay as the self-test's ordinary classes.
# Seconds of tests on that run, dealt heaviest first to the lightest shard
# (the classes in the order they were dealt):
#   campaigns-16  288 -> about 467 (LocalPass, LineAccounts, LoadJourney-
#                 Cache, NewsSession, DemoAt, Map3DNextDeparture,
#                 TutorialSession, Map3DSign, Map3DProps)
#   campaigns-7   354 -> about 474 (CityRequests, DemoRealLines,
#                 Map3DSurface, SeededStreetPlan, Map3DBuildings,
#                 AutoService, Map3DHandoff, Map3DDetail, Map3DNightAndGround)
#   campaigns-15  390 -> about 476 (Map3DStreaming, Map3DRealBuildings,
#                 MetroStructures, NewGameCampaign, PingxiChallenge,
#                 RealWorldExpansion, Map3DShadow, ShortTurnCard)
#   campaigns-12  396 -> about 470 (Map3DStreets, LineConfirmation,
#                 FreightSession, Map3DRealGround, SparseCityLand,
#                 LinePanelMemo, Map3DStationKit)
#   rest          953 -> about 490
# On this change's first run (39919727863) rest took 510 s of tests (its
# classes as fast as on 43852fa's run: TrafficSpeedTests 17.9 s there, 17.1
# here), but campaigns-7's own two campaigns took 603 s (LinePattern 337,
# NetworkService 266) where they had taken 354, and with the nine classes
# 721 s (12.1 minutes). So those nine go on to the two shards that were
# short on both runs: CityRequests and DemoRealLines to campaigns-6 (8.2
# and 5.9 minutes of tests), the seven Map3D and street classes (about
# 66 s) to campaigns-16 (6.3 minutes with its first nine). Rest is some 11
# minutes on a runner 1.34 times slower (see 2026-10-21); the longest job
# stays campaigns-10 (13.6 and 13.8 minutes of tests on the two runs).
# 2026-10-23, after #1087: on main 4d2c8ce's run 39932184002 campaigns-10's
# job took 19.0 minutes (891 s of tests), campaigns-11 812 s and
# campaigns-15 793 s. Every runner can be some 1.9 times slower than
# another on the same classes (campaigns-1 384 s there, 738 on 43852fa's),
# so a shard's room is read from its longest run, not that one. Only
# GamePresentation classes move (no pull request's tier changes);
# FlexDispatchPropertyTests (GameCore, in the self-test) stays. Seconds of
# tests on 39932184002, the destination's at its longest run:
#   campaigns-3   552 -> about 675 (TRADemo 123, from -11)
#   campaigns-4   684 -> about 733 (RealWorldDemo 49, from -15)
#   campaigns-6   660 -> about 725 (Map3DStreetLife, StationCommerceCard,
#                 Map3D, LineLossDiagnosis: about 65, from -10)
#   campaigns-13  666 -> about 725 (RealRailwayTracing 36 from -10,
#                 Map3DStreaming 23 from -15)
#   rest          510 -> about 661 (NetworkPostcard 61 from -10,
#                 NewGameSaveProperty 90 from -15)
#   campaigns-10  891 -> about 729; -11 812 -> about 690; -15 793 -> 632
# campaigns-1, -2 and -14 (12.3 to 13.5 minutes of tests on their longest
# runs) take nothing.
# 2026-10-24: rest timed out on main 82fffc7 (run 40081281220): 15m03s of
# tests, 458 classes passed (868 s) and 26 small ones (TransferGroupSession
# to Zoning, some 30 s) not reached, after a 4m17s build. A new class,
# Map3DPlatformClearanceTests (113 s), had landed in rest. campaigns-13 took
# 19m16s of its 20 (825 s of tests: BoardingProperty 421 and
# Map3DSceneMemoryTests 274, whose weight said 57; #1070's runs had 258).
# The shortest jobs' test steps on that run: campaigns-3 393 s (left alone:
# LineDispatchPropertyTests swings 322 to 602), campaigns-1 397, -11 412,
# -12 434, -4 434, -8 440. Five GamePresentation classes move (no pull
# request's tier changes), seconds on that run:
#   campaigns-11  412 -> about 686 (Map3DSceneMemory 274, from -13)
#   campaigns-1   397 -> about 510 (Map3DPlatformClearance 113, from rest)
#   campaigns-4   434 -> about 526 (NewGameSaveProperty 92, from rest)
#   campaigns-12  434 -> about 498 (NetworkPostcard 64, from rest)
#   campaigns-8   440 -> about 500 (LessonGuide 60, from rest)
#   rest          some 900 -> about 570; campaigns-13 825 -> about 551
# The longest jobs are then campaigns-2 (749 s of tests) and -10 (745).
# 2026-10-24, later: #1184's full run (40083863654) passed, but on slow
# runners (every build over 4 minutes) six jobs took 18m42s to 19m31s, and
# all 17 shards together held 11,712 s of tests, about 650 s a shard if
# spread over 18. So campaigns-17, one job more (a full tier is 20 jobs;
# game planning's call, decision 404). Seconds of tests on that run, and
# where a class's slower run elsewhere was longer, that one:
#   campaigns-17  new: ScheduledOvertakeTrackFinal 168 and five small
#                 GamePresentation classes 103 (from -12), Timetable 169
#                 (from -8), Map3DSceneMemory 156 (274 on main's run, from
#                 -11): about 596, 714 at the slower
#   campaigns-12  857 -> about 586
#   campaigns-8   827 -> about 658
#   campaigns-11  838 -> about 682
#   campaigns-4   818 -> about 652 (OccupiedRouting 78 to -13,
#                 NewGameSaveProperty 88 to rest)
#   campaigns-2   831 -> about 627 (VerticalRailway 204 to -10)
#   campaigns-1   819 -> about 656 (Map3DPlatformClearance 101 and
#                 WorldStateMachine 62 to -15)
#   campaigns-10  432 -> about 636; -13 559 -> about 637; -15 469 ->
#                 about 632; rest 559 -> about 647
# The longest shard is then about 690 s of tests, some 16.5 minutes of job
# with a 4.5-minute build. Campaign classes moved only between campaign
# shards, so no pull request's tier changes.
# That PR's own full run (40085496377, builds about 4m15s) put campaigns-15
# at 815 s of tests (18m46s of job: TrafficFollowing 440 there), -14 at
# 737, -17 at 734, -5 at 712 and -16 at 706, while -1 had 362, -11 402,
# -7 419, -4 485 and -9 501. So, by that run's seconds:
#   Map3DPlatformClearance 109, WorldStateMachine 64   -15 -> -11
#   Onboarding 93                                      -14 -> -1
#   Map3DStreets, RealWorldDemoGround, RealWorldDataLoad, Map3DRealGround,
#   MonthlyReport (103 together)                       -17 -> -7
#   LineLossFixes 47                                   -5  -> -4
#   LocalPass 58                                       -16 -> -9
# -15 then about 642, -14 644, -17 631, -5 665, -16 648, -11 575, -1 455,
# -7 522, -4 532, -9 559; the longest are -6 (694) and -3 (676), about
# 16.5 minutes of job.
# The next full run (40087061202) put campaigns-10 past 20 minutes twice
# (over 15 minutes of tests each time). Its classes took 839 s of tests on a
# 4-core Linux machine (PassengerPlanKey 343, ReservationShortcut 209,
# VerticalRailway 194, FlexDispatch 84), not the 596 the fast runner gave, so
# VerticalRailway moved on to -11 (519 to about 575 s before it), and the
# run after that (40090204048) put -11 past 20 minutes in turn while -10
# took 428. The same shard takes up to twice as long on one runner as on
# another, so VerticalRailway goes to -12, the shortest shard on all three
# full runs (593, 423 and 333 s): about 800 at its slowest.
# 2026-10-24, later (decision 405): on #1189's last run (40108236578, slow
# runners, builds up to 4m33s) campaigns-11 took 19m09s of job (852 s of
# tests) and -12 18m31s, and the same class swings up to 1.8 times from one
# run to the next (ServiceRepeating 222 to 397 s), so a shard balanced on
# one run is not balanced on the next. Each shard's seconds of tests were
# summed per run over four full runs (40108236578, 40093112308, 40091661566,
# 40083863654) and the classes dealt out to keep the largest of those sums
# low: with 17 campaign shards the best found was 661 s (about 16 minutes
# of job), with 18 it is 631 s. So campaigns-18, one job more (a full tier
# is 21 jobs). Before and after, the four runs' sums (s):
#   -1  747 426 544 747 -> 573 490 449 600   -10 562 428 414 427 -> 623 626 522 627
#   -2  466 620 626 627 -> 503 612 567 618   -11 843 552 850 844 -> 626 594 585 566
#   -3  656 666 668 666 -> 625 423 525 628   -12 793 784 787 789 -> 625 622 626 631
#   -4  427 692 416 700 -> 606 616 589 617   -13 470 636 481 628 -> 471 624 479 619
#   -5  396 378 387 665 -> 408 359 402 606   -14 626 623 471 634 -> 609 608 466 620
#   -6  394 744 746 743 -> 338 627 577 630   -15 357 628 642 462 -> 398 619 623 564
#   -7  557 744 441 455 -> 627 584 481 593   -16 648 615 625 658 -> 621 588 600 631
#   -8  659 654 466 658 -> 576 600 576 600   -17 644 358 641 492 -> 624 550 605 627
#   -9  733 437 539 733 -> 608 497 546 626   -18 new             -> 605 403 615 616
#   rest 637 421 654 618 -> 550 365 567 530 (NewGameSavePropertyTests, 88 s,
#        back to a campaign shard, -3)
# 30 classes moved, all between campaign shards but that one, so no pull
# request's tier changes. HighSpeedDemoTests (400 s, its fixture built once
# for the class) has -18 with two shorter campaigns; HighSpeedDemoDay and
# HighSpeedDemoBatch stay in -16 with the small GamePresentation classes.
# Its own full run (40111697925) still had -17 at 18m08s (767 s) and -4
# at 17m29s (756 s): classes that were slow on different runs before were
# slow on the same one (PassengerPlanKey 380, Economy 190, Timetable 164).
# So the shards are now dealt on each class's slowest of five runs added
# up, not on one run's sum: 14 more classes moved (-16 and -18 kept as
# they were), and the largest such sum went from 778 to 684 s. With 18
# campaign shards it cannot go much lower (all of them add up to 11,960 s,
# 664 a shard), so about 16 minutes of job is the slow runners' worst.
# 2026-10-25 (decision 411): rest's job took 19m44s on main 647d799 (run
# 40190946365: 859 s of tests) as two new GamePresentation classes landed
# there, DemoRealLinesTrackTests (160 s) and SharedNetworkTests (46 s).
# On each class's slowest of ten full push runs of main (40154741372 to
# 40190946365, decision 411 lists them) the shards add up to 13,106 s, 690
# a shard; eight classes moved (DemoRealLinesTrack and Map3DModel out of
# rest, the rest between campaign shards, so no pull request's tier
# changes) and the largest sum went from 871 s (rest) to 700. A slow
# runner's job is that plus a build of about 5 minutes, some 17.5 minutes;
# one more shard would save only some 35 s. The build, 29% of the Swift
# jobs' time, is the room left (docs/research/CI_SHARED_BUILD_2026-10-25.md).
# 2026-10-28 (decision 400, 10j-3): the Sanying Line's two real days, a
# class for each rule: SanyingLineSimpleDayTests 365 s locally and
# SanyingLineRealisticDayTests 229-243 s (debug, this Linux container;
# about 1.24 times that on CI), too long together for one shard's 20
# minutes. The simple one goes to campaigns-9 and the realistic one to
# campaigns-2, two of the shortest jobs above (8m39s and 9m07s).
# 2026-10-29: rest timed out at 20 minutes on main 6ff5ffe (run
# 40866614287, in ViewingSpeedTests with every earlier test passed); its job
# had taken 12.5, 15.5, 13 and 17.7 minutes on the nights before, as the
# Sanying Line's classes (SanyingDepot 40 s, BusOneWayAndTunnelRealMap 27,
# SanyingLineFreeze 27) and others landed there. On each class's slowest of
# runs 40586990177, 40775591241 and 40866614287 (the last one's rest log was
# lost with the cancel, so the new classes count at the seconds its job
# showed), rest added up to about 907 s (787 s on the nightly 40775591241).
# 20 GamePresentation classes move (no pull request's tier changes), seconds
# of tests on those runs, the destination's before -> after:
#   campaigns-6   578 -> about 698 (SanyingDepot, BusOneWayAndTunnelRealMap,
#                 SanyingLineFreeze, Map3DSceneryProps: 120)
#   campaigns-18  642 -> about 698 (Achievements, RealWorldDemoRoads,
#                 TrainNightLightsReadBack, RealBuses: 56)
#   campaigns-14  652 -> about 698 (Map3DRealTracks, Map3DEMU3000, MapMarks,
#                 Map3DC341Integration, Map3DBoxInstance: 46)
#   campaigns-17  664 -> about 696 (Map3DTaipeiLandmarks, TrainPack,
#                 Map3DParks, Map3DSceneKit: 32)
#   campaigns-1   683 -> about 698 (Map3DTrainLabels, Map3DRealTrains: 15)
#   campaigns-10  683 -> about 690 (Map3DEMU900Integration: 7)
#   rest          907 -> about 631 (787 -> about 511 on the nightly)
# campaigns-2, -4, -5, -7 and -9 were already above 700 on their slowest
# runs (Sanying Line's two real days sit in -2 and -9); they take nothing.
# 2026-10-29 (decision 489): the Danhai Light Rail's real days, a class
# for each pair of lines: DanhaiGreenLineDayTests about 165 s locally and
# DanhaiBothLinesDayTests about 245 s (debug, this Linux container; about
# 1.24 times that on CI), to campaigns-11 and campaigns-13, which have
# taken none of the late additions above; DanhaiDepotTests (some 20 s)
# stays in rest.
# 2026-10-30: those three and LiujiaLineTrainsTests, Map3DBusLayerTests had
# no CLASS_WEIGHTS entry, so a pull request's tier counted them 1 s each and
# put DanhaiBothLinesDayTests beside HighSpeedDemoDayTests: selected-3 hit
# the 20-minute limit on main (run 40925534792) and on #1514 and #1515. The
# weights are CI's times where a run reported them (DanhaiGreenLineDay 107,
# LiujiaLineTrains 108, Map3DBusLayer 65) and 1.24 times the local ones
# otherwise (DanhaiBothLinesDay 245 -> 300, DanhaiDepot 20 -> 25).
# 2026-10-30, later: #1515's six selected jobs (head 738494a) measured
# them again, with the classes of 10 s or more that had no weight or one
# off by a third: RealLineAcquisition 165 -> 290, DanhaiGreenLineDay
# 110 -> 185, Map3DBuses (none) 59, SharedNetwork (none) 47 and others,
# and the ones that ran a third shorter there than their weight said
# (SanyingLineSimpleDay 450 -> 192, SanyingLineRealisticDay 300 -> 226,
# Map3DSceneMemory 310 -> 136, HighSpeedDemoBatch 146 -> 95, TRADemoDay
# 93 -> 59): only the proportions matter, so one run's times keep them in
# step. Dealt into seven parts by these weights, that run's classes come to
# 658 to 738 s each (six parts by the old weights: 493 to 1,026).
# 2026-10-29 (decision 493): the Blue Coast Line, then the Green Mountain
# Line, a class for each rule, some 330 s each locally (debug), about 410 on
# CI: too long together for one shard. On the full run 40917483376 (main
# a0a4ebe, campaigns not reduced) campaigns-12 took 10 minutes and
# campaigns-8 8, so the simple one goes to campaigns-12 and the realistic
# one to campaigns-8 (campaigns-3, at 14 minutes there, would pass 20 with
# about 7 more); weights 1.24 times the local times.
# The same day, for the release's full run: RealLineAcquisitionTests (about
# 290 s) from campaigns-9 to campaigns-7, campaigns-9 having taken 14, 17
# and 19 minutes on the full runs 40866614287, 40910293493 and 40917483376
# and campaigns-7 10 on the last; LiujiaLineTrainsTests (about 108 s) from
# rest to campaigns-13, rest having taken 16 to 19 minutes on those runs and
# campaigns-13 9 (with DanhaiBothLinesDayTests about 14 from now on).
# 2026-10-30: campaigns-13 took 19 minutes on #1519's full tier (run of
# 9d455a3: BoardingPropertyTests 414 s, DanhaiBothLinesDayTests 253,
# LiujiaLineTrainsTests 104 and six more, 1,061 s of tests), one slow
# runner from the job's 20; DanhaiBothLinesDayTests to campaigns-5, 11
# minutes on the full run of a0a4ebe (run 40917483376).
# Decision 495 (2026-10-30): #1521's full tiers cancelled campaigns-7 at 20
# minutes with RealLineAcquisitionTests in it (run 40961584034) and took
# campaigns-14 to 19.7 with it there (run 40965386985): the runners were
# up to 1.7 times slower than on run 40917483376, and every shard holds
# 700 to 1,000 s of tests. So the three classes the real lines added this
# week, RealLineAcquisitionTests (about 290 s), DanhaiBothLinesDayTests
# (about 190 to 250) and LiujiaLineTrainsTests (about 105), get a shard of
# their own, campaigns-19, about 590 s; campaigns-5, -13 and -14 go back to
# 584, 438 and 564 s on run 40917483376. A full tier is 23 jobs.
# 2026-10-31: rest timed out at its 20 minutes three times on #1593's
# run 41181157543 (head 019a9c3) and once on #1599's (b398816), its tests
# still passing when cut off; the script's warning named the slowest
# classes: PassengerCheckOnceTests 81 s, DeadlockSearchCostTests 66 s,
# PassengerRouteSearchTests 35 s. They go to the shortest jobs of #1593's
# run: campaigns-9 (8.5 minutes), campaigns-8 (10.7) and campaigns-18 (11).
# 2026-10-31, later (CIREST): rest still took 958 s of tests on main
# 171cd7b's full run 41187751239 (job 17.5 minutes) and 962 on #1593's
# 41185968556, but its classes added up to only 665 and 669 s: no class
# over 24 s, 595 classes. The other ~290 s were the starts of its six
# swift test runs, 37 s each and up to 73 on those runners (and 37 more
# for swift test list in every shard): SwiftPM lists the tests to apply
# --filter, and GamePresentationTests' runner, listing, makes an instance
# of every test, whose `let pack = Map3DModelPack.standard` (or
# `.unbaked`) built the whole train model pack. 26 such properties in 23
# classes are now computed (`var pack: Map3DModelPack { .standard }`; the
# packs are static, built once a process either way). Locally the listing
# went from 33 s to 0.1 and a swift test start from 35 s to 1.4. The pack is
# now built by the first test that reads it, so those classes (14 of them,
# and Map3DC371C381Tests and Map3DE500Tests, which read it first once the
# others had gone) go together to campaigns-10, and rest builds no pack.
# Then 35 classes were dealt on each class's slower time of the two runs,
# 35 s added for a shard that builds a pack, keeping the split campaigns'
# halves apart and taking only GamePresentation classes from rest (s):
#   shard  before -> after     shard  before -> after
#   -1      715 -> 796          -11     873 -> 796
#   -2      889 -> 796          -12     911 -> 792
#   -3      694 -> 794          -13     718 -> 788
#   -4      863 -> 799          -14     773 -> 798
#   -5      785 -> 796          -15     722 -> 792
#   -6      771 -> 792          -16     754 -> 789
#   -7      845 -> 792          -17     628 -> 799
#   -8      980 -> 791          -18     767 -> 785
#   -9      791 -> 791          -19     661 -> 791
#   -10     637 -> 797          rest    678 -> 592 (and no ~290 s of starts)
# A job is about a minute more than its tests, so some 14.5 minutes on
# those runners at most, rest about 11. Locally (this change, Linux, about
# 1.1 times run 41187751239's times) rest took 652 s of tests in its six
# runs with Map3DC371C381Tests (30 s) and Map3DE500Tests (15 s) still in
# it, campaigns-10 857 s without them. No shard was added; a full tier
# stays 23 jobs.
# 2026-11-01 (run 41318166302, full tier): rest took 18m38s (894 s of tests in
# 600 classes) and campaigns-12 17m23s (952 s); campaigns-1, 3, 4, 6, 9 and 15
# were above 780 s of tests. About 90 s (campaigns) to 220 s (rest) of a shard
# is not test time. A first rebalance (PR 1679, run 41320779892) left
# campaigns-11 at 726 s on a slow runner (LinePatternPropertyTests 362 s
# against 205 s): cancelled at 20 minutes. So the 18 campaigns with a
# measurement were dealt out again by their seconds in run 41318166302, each
# now 664 to 687 s (before: 421 to 952 s), and DemoSightsAndTransfersTests
# 142, AnkengLineTests 74, WeeklyPunctualityTests 30, ReplayFixtureTests 22,
# TrafficSpeedTests 18, LoadTrackCheckIndexTests 17, BusRouteTests 14,
# CityGrowthTests 14 and TownGrowthTests 12 left rest (894 s to about 550 s).
# campaigns-19 (no measurement in that run) is unchanged. Twenty shards
# cannot hold every shard under 15 minutes on a runner 1.8 times slower: the
# next step is another shard (decision 495's way).
# 2026-11-02 (decision 544, continued): with GameCore and GameCoreTests
# built -O on Linux, the whole package's tests fell from about 14,500 s to
# 3,500-3,900 s, and every weight above was a debug time: on the full tiers
# of runs 41370019390, 41374181013 and 41376957404 rest took 8.6, 6.8 and
# 8.7 minutes, campaigns-9 and -12 as little as 2.5. Each job also spends
# about 95 s before its tests (container, checkout, download and unpacking
# of the build, `swift test list`) and about 26 s to start each `swift
# test` batch. So the shards went from 19 campaigns to 13: every class of
# 2 s or more (176, the slowest of its three times in those runs, 3,985 s
# together) was dealt out heaviest first to the lightest shard, about 307 s
# each, with no other rule (the old rules kept halves of a split campaign
# apart and pack readers together; with about 300 s a shard neither moves
# the slowest job by more than half a minute). rest keeps the 551 smaller
# classes (160 s of tests, more in starts) and anything added later. A job
# should take about 7 minutes on top of the build, and a full tier is 17
# jobs.
# 2026-11-08 (decision 639, CI-SLIM): rest-2 took 13.8 minutes (749 s of
# tests) on the nightly full run 42414041231, and on the full run
# 42444099325 (main 4abcc0c) rest-1 took 12.6 (675 s) and rest-2 10.8
# (568 s), while the campaigns took 2.8 to 7.1. The same campaign took up
# to twice as long in one run as in the other (campaigns-7 206 and 428 s),
# so each campaign counts the slower of the two. Map3DStationExteriorsTests
# (231 s, new in #1946) fits no campaign under 8 minutes and stays in rest;
# five others went to the five campaigns with the most room, each to some
# 375-400 s: WenhuLineTests (125 s) to -3 (267 s), Map3DModelPackLockTests
# (152) to -4 (249), KaohsiungLightRailDayTests (148) to -5 (231),
# Map3DSceneRebuildTests (88) to -6 (299), TaoyuanAirportLineTests (107) to
# -9 (269). rest keeps some 770 s of tests (that run's times), two parts.
# The pull request run 42448198498 (#1969) then took 474, 486 and 497 s
# in -3, -4 and -5 (9.1-9.3 minutes; KaohsiungLightRailDayTests 187 s),
# so each gave a class to a campaign that has stayed under 300 s:
# Map3DBusesTests (75 s) to -13, Map3DBusLayerTests (84) to -6,
# Map3DModelTests (54) to -10, DemoSightsAndTransfersTests (31) to -11.
# (Map3DBusesTests first went to -9, which then took 536 s in run
# 42449200714: its 278 s had been a fast runner's, Taoyuan included;
# -13 has the lowest mean of the four runs, some 280 s.) A campaign still
# takes up to twice as long on one runner as on another, so a single run
# can pass 8 minutes; judge by several runs before moving more.
# 2026-11-13 (decision 719, CIOPT-8): rest's jobs took 15.1 to 17.5
# minutes in seven of the eight full tiers measured that day (runs
# 43406085807, 43406280254, 43395636723, 43402962214, 43402960284,
# 43398073587, 43392035945; tests 822-984 s in the slower part, 521-763
# in the other), against campaigns of 189 to 549 s. Three classes new
# since decision 679 had no weight: HongKongMapTests (184 s),
# Map3DFarViewTests (135) and DemoRealLinesEverySystemTests (78). Those
# three and rest's next two heaviest go to the five campaigns with the
# lowest medians in four of those runs: HongKongMapTests to -1 (285 s),
# Map3DFarViewTests to -8 (273), RealLineRebuildTests (105) to -2 (309),
# RealLineListingTests (99) to -10 (317), DemoRealLinesEverySystemTests
# to -12 (311). rest keeps some 1,000 s of tests on those runs' times.
# 2026-11-15 (CI-SPEED-2): HongKongMapTests took 502 s in campaigns-1 of
# the full tier 43671486441 (that job 12.8 minutes, the other campaigns
# 3.5-7.5) and 638 s in selected-3 of the pull request tier 43666349107
# (18.2 minutes, the other parts 6.5-12): one class longer than any
# shard. Its four slowest tests went to classes of their own, unchanged:
# HongKongSharedTrackBuyOrderTests (the three lines in every order, 250 s
# there) to -2, HongKongEveryLineTests (every line bought, the demo's
# lines, 104 s) to -4 and HongKongTungChungDayTests (111 s) to -5, the
# three campaigns with the lowest of those runs' times and decision 719's
# medians (-2 290/309 s, -4 213/367, -5 265/329); HongKongMapTests keeps
# 13 tests, some 38 s, in -1.
# 2026-11-15 (POST-133): the full tier of 49fffa3 (ci.yml 43721353917)
# had campaigns-2 at 579 s of tests (job step 10.0 minutes, the longest)
# and campaigns-6 at 528 s, against campaigns-11 at 171 s and -3 at 201.
# HongKongSharedTrackBuyOrderTests (156.5 s there) went from -2 to -11
# and Map3DSceneRebuildTests (104.2 s) from -6 to -3: about 423, 424, 328
# and 305 s, under rest-1's 9.1-minute step, now the longest.
# 2026-11-21 (CIOPT-12, after 143): the full manual run 44880888733
# (fee58d6, after CIOPT-11) had campaigns-5 at 658 s of tests and -4 at
# 615, against -9 at 251 and -12 at 257 (rest-1 591, rest-2 603).
# KaohsiungLightRailDayTests (95.5 s there) went from -5 to -9 and
# HongKongEveryLineTests (92.3 s) from -4 to -12: about 563, 523, 346 and
# 349 s, so rest-2's 603 s is the longest.
# 2026-11-22 (CIOPT-13, after 144): the nightly run 44956141155 (53b6da1,
# after CIOPT-12) had rest-2 at 734 s of tests and rest-1 at 600, against
# campaigns-1 at 244, the lightest (-10 301, -7 327; -5 543, the longest
# campaign). HongKongBoughtAgainTests (91.2 s there, in rest-2) went
# from rest to -1 beside the other Hong Kong classes: about 336 s there,
# and rest's two parts deal to about 605 and 638 s. It weighs its 91 s
# (was 69), and PlatformNameBoardStylesTests, new and unweighted, its 48.
# 2026-11-23 (CIOPT-14, after 145): the full manual run 45118429711
# (559162f, after CIOPT-13) had campaigns-3 at 735 s of tests (job 14.5
# minutes, the longest; rest-2 638, rest-1 623) against campaigns-11 at
# 324, the lightest (-4 326, -1 327). HongKongDepotTests (152.6 s there)
# went from -3 to -11 beside HongKongSharedTrackBuyOrderTests: about 582
# and 477 s, so campaigns-8's 646 s is the longest campaign. It weighs its
# 153 s (was 110). Three classes ran past twice their weight there and
# take that run's times: Map3DFarViewTests 135 -> 375, Map3DPropsTests
# 22 -> 108, Map3DRealGroundTests 24 -> 88.
# 2026-11-24 (CIOPT-15, after 146): the full manual run 45395190941
# (main 0ecdedc) had rest-1 at 924 s of tests (job 18.5 minutes, the
# longest; rest-2 549) against campaigns-13 at 374, the lightest (-12 386,
# -2 and -9 389). Five classes of rest-1 at 39-48 s had no weight and
# RealUndergroundTests (113.8 s) weighed 64, so the deal put 375 s more in
# rest-1. RealUndergroundTests went from rest to -13: about 488 s there.
# It weighs its 114 s; eight classes of 14 s or more with no weight take
# that run's times, and seven that ran past twice their weight take theirs
# (BusOneWayAndTunnelRealMapTests 17 -> 67, Map3DC371C381Tests 14 -> 34,
# AirRoutesTests 11 -> 34, ScreenshotStreetFrontsTests 13 -> 32,
# Map3DParksTests 8 -> 27, Map3DCoachesTests 12 -> 27, CabinFollowTests
# 2 -> 18). Dealt by the new weights, that run's rest comes to about 668
# and 691 s, and campaigns-6's 608 s is the longest campaign. No class
# printed "has no CLASS_WEIGHTS entry" (none without one took 60 s).
# 2026-11-26 (CIOPT-16, after 147): the nightly 45526632957 (main d7f47c5)
# and the 147 manual run 45650235089 (main 628fd6a) had rest-2 at 790 and
# 844 s of tests (job 17.4 minutes, the longest) and rest-1 at 507 and 508:
# the weights were even (1,229 and 1,228) but rest-1's weighted classes
# ran at 0.48 of their weights and rest-2's at 0.78, and rest-2 held 179
# and 269 s of unweighted classes. Every rest class of 3 s or more in
# either run now weighs the slower of the two (26 new, 50 changed: the
# old ones came from older, slower runs). Dealt by them, those runs' rest
# comes to 606/691 and 674/679 s (`select` on the second run's list).
# 2026-11-26 (CIOPT-17, before 148): the next nightly, 45733575677 (main
# 8174381), put rest-1 at 951 s of tests (job 19.9 minutes, the longest
# shard by 8; the gate waited for it) and rest-2 at 558. Weights alone do
# not hold rest even: new classes join it every day and a class's time
# swings by half from one runner to the next, so the heavy ones fall on
# one side. The six heaviest of rest in either run leave it for the six
# lightest campaigns (6.4-7.2 minutes of tests in that run):
# FukuokaRailwaysTests (82 s) to -9, HongKongHarbourFerryTests (63) to -1,
# UndergroundStationsTests (51) to -4, Map3DHSRStudioStationTests (53) to
# -10, PlatformNameBoardStylesTests (55) to -12, KyushuShinkansenTests (40)
# to -7, each campaign about 1 minute more. They and seven other rest
# classes off their weight by half again take the slower of that run and
# the 147 run (Map3DTrackKindsTests 25, AirportLineWholeIslandTests 24 and
# so on). rest keeps some 1,165 s; dealt by the new weights the two runs
# come to 616/554 and 540/549 s.
# 2026-11-27 (CIOPT-18, after 153): the nightly 45920779013 (main
# 1ed26fd) had rest-2 at 725 s of tests (job 13.9 minutes, the longest)
# and rest-1 at 608, against campaigns-3 at 359, the lightest. rest-2's
# two heaviest, TrainPortraitTests (40 s) and Map3DCoachesTests (36),
# go to -3 (about 435 s), and take that run's times as their weights.
# 2026-11-28 (CIOPT-19, after 154): main 1f5ef1a's and fdfdb36's push
# runs and #2851's first run had selected-3 time out at 30 minutes in
# SharedStationLayoutTests (635 s of tests in #2851's second run, weighed
# 281), and #2851's selected-4 took 28.5 of its 30 minutes with
# RealLineBoughtAgainTests (595 s, weighed 270): the Kyushu and Sanyo
# Shinkansen tests (decisions 1028-1032) had come into both. Each is split
# by map: SharedStationLayoutTests keeps Rovaniemi, Taiwan, Hong Kong's
# and Fukuoka's whole-map tests and the helpers (70 s), and
# SharedStationLayoutHongKongTests (Tsing Yi, the airport lines, 160 s),
# SharedStationLayoutKyushuTests (Hakata over the subway, the Relay
# Kamome, 148 s) and SharedStationLayoutShinkansenTests (Sanyo,
# Kumamoto-Shin-Minamata, 256 s) take the rest; those four ran on a fast
# runner (the same shard reached the class 1.5 times later on the slow
# one of 1f5ef1a's push), so they weigh 1.5 times as much.
# RealLineBoughtAgainTests keeps the Taiwanese, Rovaniemi and Fukuoka
# subway groups (80 s), RealLineBoughtAgainHongKongTests (284 s) and
# RealLineBoughtAgainKyushuTests (233 s) the two heavy ones, at that
# slow run's times. Map3DNightAndGroundTests took 72 s against its 33.
# The last full run, main 025b147's push 46071649004 (the nightly of
# 11-28 was skipped for it, decision 413), had campaigns-4 at 16.4
# minutes of tests and -5 at 12.2 (the two classes'), rest-2 at 17.2
# (1,012 s; KyushuShinkansenSouthTests 107 s, no weight) and rest-1 at
# 14.7 (SanyoShinkansenTests 64 s, no weight), against -2 6.3, -7 7.0,
# -9 7.2, -1 7.6, -10 8.6. The four heavy new classes go to those four
# and -10 (Shinkansen to -2, the Hong Kong rebuy to -7, the Kyushu rebuy
# to -9, the Kyushu layout to -1, the Hong Kong layout to -10), and the
# two rest classes, at their times, to -5, which they leave lighter.
# 2026-11-29 (CIOPT-20, after 155): main 16bf1e9's push 46263371175, the
# last full run, lost rest-1 to its 30-minute limit (BoughtLineGroundTests
# 256 s, Map3DPlacementAuditTests 147 against its 82, RealLineGradeCapTests
# 104, LoopsStraightBesidePlatformsTests 57: all new on 11-29, three with
# no weight) and had campaigns-2 at 26.5 minutes of tests:
# SharedStationLayoutShinkansenTests took 892 s there (868 on da5fe1b's
# push), against 256 the day before; its two tests are 538 and 354 s, and
# the Hong Kong class's two 210 and 134. The presentation parts came as
# close: 28.2 minutes (da5fe1b, selected-1) and 27.1 (2f1cc5c, selected-5,
# with ThsrEndPlatformsTests, new, 372 s, no weight). So the Sanyo test is
# SharedStationLayoutSanyoTests and the airport lines' islands
# SharedStationLayoutAirportLinesTests; every class those runs measured
# heavier than its weight takes the slower time (Map3DFarViewTests 508,
# HongKongSharedTrackBuyOrderTests 432, RealUndergroundTests 185,
# Map3DSceneRebuildTests 172 and 14 more; none is lowered), and twelve
# with no weight take theirs. The full run's other jobs took 5.4 (-4),
# 9.0 (-3, -13), 9.4 (-12), 9.7 (-6), 10.1 (-7) to 16.0 (-11) minutes of
# tests: the Sanyo class goes to -4, the Kumamoto one from -2 to -13,
# BoughtLineGroundTests from rest to -3, ThsrEndPlatformsTests to -12,
# Map3DPlacementAuditTests to -6, RealLineGradeCapTests to -7, and the
# airport lines' class stays beside the Hong Kong one in -10. That leaves
# -2 at about 11.6, the heaviest campaign at 16, and rest some 14 a part.
# 2026-11-30 (CIOPT-21, after 156): 156's full run (46382075556) and the
# 11-29 nightly (46322617616) had rest-1 at 1,545 s (25m45s, tripping the
# 25m warning on its 30m limit), rest-2 at 1,211-1,381 s, and campaigns-8 at
# 1,268 s, against campaigns-5 at 510-619 s (2.5x spread). Move
# ThsrTaichungPlatformsTests (212-377 s) from rest-1 to campaigns-5,
# LoopsStraightBesidePlatformsTests (135-180 s) from rest-2 to campaigns-10
# (lighter than campaigns-4: 958 vs 1,103 in CLASS_WEIGHTS), and
# campaigns-8's secondary heavy classes (LineDispatchPropertyTests,
# Map3DSceneryPropsTests, BoardingPropertyTests) to campaigns-2 (lightest at
# 670, 823 after). Refresh five stale weights (LoopsStraightBesidePlatforms,
# RealLineBundle, Map3DBuses, ScreenshotScene, Map3DFarView) and add initial
# weights for recent test classes (1068, 1073-1075, 1077).
# 2026-12-02 (MAIN-RED-AIRCRAFT-LOCK): campaigns-8 lost its 30-minute
# limit on main d115e57's push (46758609363) and selected-1 on 18e158f's
# (46754791460): Map3DFarViewTests took 909-932 s (733 on ff75c1e's
# 46745895429, weight 750), as the studio DR3100 family and civil aircraft
# added far models, and SharedStationLayoutKyushuTests 891 s there (weight
# 657), together some 1,950 s. The Kyushu layout goes to campaigns-11, the
# lightest job in both full runs (10-11 minutes against -1's 10), and both
# classes take their slower times.
# 2026-12-02 (CIOPT-23, after 158): 72e65a6's full run 46788362818 timed
# campaigns-4 (Map3DStationLandmarksTests 788 s, weight 595) and
# campaigns-11 (SharedStationLayoutKyushuTests, just moved there) out at
# 30 minutes, db4ed45's push 46801095213 campaigns-11 again, and #3022's
# run 46801280966 selected-8 (LoopsStraightBesidePlatformsTests 756 s,
# weight 180); none had a failing test. Each class's slowest time in the
# 20 runs from 2026-12-01 21:00 to 2026-12-02 04:35 UTC (558 shard jobs;
# the same class swings up to 1.8 times between runners) put the campaigns
# at 774 (-1) to 1,765 (-11) s: -4 1,756, -10 1,734, -6 1,726, -5 1,471
# against -1 774, -2 934, -3 1,055, -13 1,091. Eleven moves bring every
# campaign to 1,297-1,361 s on those times (some 23 minutes of tests on
# the slowest runner, all 13 at once): SharedStationLayoutSanyoTests -4 ->
# -2, KaohsiungLightRailDayTests -9 -> -4, SharedStationLayoutTests -5 ->
# -8, RealLineAcquisitionTests -6 -> -13, RealLineBundleTests -6 -> -9,
# Map3DRealBuildingsTests -2 -> -13, ServiceLinePropertyTests and
# SharedStationLayoutHongKongTests -10 -> -3, RealLineListingTests and
# HongKongSharedTrackBuyOrderTests -10/-11 -> -1, LiujiaLineTrainsTests
# -11 -> -8. Every class of 30 s or more measured over 1.1 times its
# weight takes its slowest time (69, none lowered), and
# ThsrDemoPlatformsAndViaductDeckTests, with none, its 37. The campaigns
# hold some 17,200 s on these times, 1,324 each on average: the next
# growth needs a fourteenth campaign or faster Kyushu and Sanyo classes
# (Map3DFarViewTests 953, SharedStationLayoutKyushuTests 899,
# Map3DStationLandmarksTests 821, LoopsStraightBesidePlatformsTests 756,
# ShinkansenThroughRunsTests 734), not another reshuffle.
# 2026-12-03 (ROVANIEMI-HANG): main e6eaa82's push and #3048's runs
# timed selected-2 out "in" RovaniemiRailwaysTests.testRovaniemiIsOpen,
# three times; the test running was SharedStationLayoutKyushuTests' Relay
# Kamome (520 s on the green 45e18bd run, 967 s on the 12-02 nightly), the
# log stopped where a block of swift test's output ended. Laying a real
# line now asks the bridges and tunnels near it of the path's nearby
# segments only (WorldPath.Near) and finds a stretch's points by halving:
# the class took 723 s on a 4-core cloud session before, 272 after, the
# same results to the bit. Its weight, 891, becomes 360 (the slow
# runner's 1.3 times). The other Kyushu and Sanyo classes that lay the
# long lines (RealLineBoughtAgainKyushuTests, SanyoShinkansenTests,
# SharedStationLayoutShinkansenTests, ShinkansenThroughRunsTests) should
# shrink too; their weights wait for a run's times.
# 2026-12-05 (CIOPT-26, after 161): the full manual run 47371837462 (main
# 0e176ed9f, the nightly had not started) had rest-2 at 1,294 s of tests
# (job 24.0 minutes, the longest; rest-1 872 s, job 18.0) against
# campaigns-5 at 9.7 minutes, the lightest job. NippoLineTests (#3123,
# the Nippo Line's whole day) took 216 s there with no weight, so rest-2
# held it on top of an even deal: it goes to campaigns-5 (about 13.3
# minutes after) and weighs its 216. The other classes of 30 s or more
# with no weight or over 1.1 times theirs take that run's time
# (KagoshimaTramTests 48, SanyoShinkansenOldMapTests 53,
# Map3DKyushuLandmarksTests 40 -> 63, RealRailwayTracingTests 19 -> 125 in
# campaigns-9, warned since DEBUG-160): dealt by these weights, that
# run's rest comes to about 856 and 1,095 s.
# 2026-12-05, later (CIOPT-27): rest is mostly its tail. The full runs
# 47452103863 (the nightly, main b56b63a0) and 47474848444 (ae0aeebc) had
# rest-1 at 1,165 and 1,482 s of tests (jobs 23 and 29 minutes) and rest-2
# at 1,493 and 1,519 s (29 and 28), against campaigns-4, -10, -11 and -12
# at 10-11 minutes, -1 at 11-12 and -7 at 12-13. Rest's some 1,180 classes
# took about 3,000 s, 1,400 of them in classes under 25 s that no weight
# can deal, so the classes of 38 s or more go to those six campaigns, by
# the slower run's times: YilanLineSaleTests 131 and
# Map3DPlacementAuditAirfieldTests 72 to -10; KumamotoTramTests 94,
# SanyoShinkansenOldMapTests 79 and Map3DCableStayedBridgeTests 59 to -11;
# Map3DKyushuLandmarksTests 92, KyushuShinkansenOldMapTests 79 and
# Map3DStreetScootersTests 54 to -4; TimetableCheckupTaiwanTests 79,
# AirRoutesTests 70 and KagoshimaTramTests 64 to -12;
# TimetableCheckupTests 56, Map3DStreamingPaceTests 50,
# Map3DPlacementAuditLandmarksTests 49 and Map3DTrackKindsTests 48 to -1;
# Map3DPlacementAuditOverheadLineTests 47, ScreenshotStreetFrontsTests 46
# and HohiLineTests 38 to -7: 1,207 s, 131-232 a campaign (13-15 minutes
# after). Dealt as before, those two runs' rest comes to 778-902 s a part,
# jobs of 17-19 minutes. The weights under those times rise to them, and
# rest's classes of 28 s or more with none take theirs (AlishanSaleTests
# 33, YilanLineExpressRunsTests 32, NagasakiTramTests 32,
# MapGrowthLayoutTests 30, Map3DLandmarkRegistryTests 28).
# 2026-12-08 (CIOPT-28, DEBUG-164): across the four full 15-shard runs
# 47774405670, 47717298284, 47702828349 and 47693351078, campaigns-8 was
# consistently the heaviest shard (median 1,003 s, mean 1,076 s, 946-1,353 s
# of tests, 24.7 min wall on 47774405670) as Map3DFarViewTests grew to
# 702-1,035 s (median 754 s), while campaigns-3 (median 646 s), campaigns-7
# (median 657 s, mean 656 s) and campaigns-11 (median 658 s, lowest weight
# sum) had the most headroom. Three GamePresentation classes leave
# campaigns-8: SharedStationLayoutTests (median 76 s) to campaigns-7,
# LiujiaLineTrainsTests (median 53 s) to campaigns-3, and Map3DFrontageTests
# (median 43 s) to campaigns-11 (~172 s median off campaigns-8, dropping its
# 4-run median from 1,003 s to ~830 s and slow-runner wall from 24.7 to
# ~21.0 min). 0 missing CLASS_WEIGHTS entries across all four runs.
# 2026-12-08 (CIOPT-29, DEBUG-165): across the five full 15-shard runs after
# CIOPT-28 (47968808852, 47974365066, 47996920966, 48026601885, 48033521039),
# campaigns-4 was #1 slowest in four runs (#2 in the fifth) and timed out at
# the 30-minute limit on the 12-08 nightly 47996920966 (1,785 s of tests,
# 31m15s wall, all 162 tests passing right at cancellation; fast-runner
# median 1,212 s, mean 1,326 s, 22.2-23.4 m wall) as Map3DStationLandmarksTests
# grew to 713-1,069 s (median 719 s, weight 821). Meanwhile campaigns-10
# (median 596 s, mean 662 s), campaigns-9 (median 658 s, mean 741 s),
# campaigns-6 (mean 738 s, max 865 s), campaigns-8 (median 715 s, mean 779 s,
# post-CIOPT-28) and campaigns-12 (median 725 s, mean 774 s) had ample
# headroom. Seven GamePresentation classes leave campaigns-4 (no PR tier
# changes): KyushuShinkansenOldMapTests (median 80 s) and
# Map3DKyushuLandmarksTests (74 s) to campaigns-10; KaohsiungLightRailDayTests
# (62 s) and Map3DStreetScootersTests (36 s) to campaigns-9;
# RealLineBoughtAgainTests (39 s) to campaigns-6; Map3DSignTests (29 s) to
# campaigns-8; UndergroundStationsTests (29 s) to campaigns-12 (~347 s median /
# ~511 s slow-runner off campaigns-4, dropping its 5-run median from 1,202 s to
# ~855 s and the slow nightly from 1,770 s / 31.8 m to ~1,259 s / ~23.3 m).
# Zero missing CLASS_WEIGHTS warnings across all 75 shard jobs; refreshed 15
# underestimated weights (Map3DStationLandmarksTests 821 -> 1069, NippoLine
# 216 -> 376, Map3DSceneRebuild 207 -> 280, RealRailwayTracing 125 -> 184, etc.)
# and added 11 unweighted classes (>= 10 s in rest plus MapPackDownloadsTests
# and TickPerf1235Tests).
# 2026-12-09 (CIOPT-30, DEBUG-166): the four full 15-shard runs after
# CIOPT-29 (the 12-09 nightly 48216575361 and the push runs of #3268
# 48117933020, #3283 48225528121 and #3293 48261437366) took 578-1,209 s
# of tests a shard (11.8-23.1 minutes of job, none near the 30-minute
# limit); campaigns-4 is back to 788-870 s (was up to 1,785). The slowest
# shard changed from run to run (campaigns-7, -10, -12, -5, -1) with no
# shard slowest twice, so no class moves. 48261437366 printed one
# "has no CLASS_WEIGHTS entry": KansaiRailwaysTests (74 s in rest-2, new
# with #3292). It takes that time, RealLineBoughtAgainKansaiTests (31 s,
# new) and Map3DPaintLUTTests (13 s) take theirs, and
# RovaniemiBuildingsTests takes its slowest, 22 s (weight 6, median 15).
# 2026-12-10 (main push 48483749202 after #3316, plus #3317/#3319):
# selected-12 timed out at 30 minutes with 0 test failures because five new
# GamePresentation classes had no CLASS_WEIGHTS entry (falling back to 1 s
# and piling into selected-11/selected-12 and rest): KansaiShinOsakaTests
# (659 s), KansaiEveryLineTests (275 s), KitakyushuMonorailSaleTests (263 s),
# SanyoThroughDeadlockTests (103 s) and KansaiEveryLineFlatTests (96 s);
# KansaiRailwaysTests grew from 74 s to 155 s and
# RealLineBoughtAgainKansaiTests from 31 s to 59 s with three Kansai lines
# on sale. Add their measured weights (keeping KansaiShinOsakaTests in rest
# so deal_part pairs it only with small classes: rest-1 ~1,334, rest-2 ~1,335)
# and spread the other four classes across campaigns-12, -6, -9 and -11 so
# every shard stays well under the 30-minute limit.
# CIOPT-31 (2026-12-10, 0.6.0 (167) main pushes 48526550549 / 48536231079):
# selected-5 (32m06s), selected-11 (32m05s), and selected-12 (32m13s / 29m51s)
# hit the 30-minute step limit with 0 test failures. Two newly added classes
# had no CLASS_WEIGHTS entry (Map3DKansaiStationsTests 405 s in selected-12,
# HongKongSharedCorridorTests 157 s in selected-5), and total GamePresentation
# weight grew to ~23,880 s (~1,990 s / 33.2 min per shard across 12 parts).
# Add measured weights (and raise KansaiEveryLineTests 275->298,
# SharedStationLayoutKyushuTests 360->373, KansaiRailwaysTests 155->162), place
# Map3DKansaiStationsTests in campaigns-8 and HongKongSharedCorridorTests in
# campaigns-11 for full runs, and raise PRESENTATION_PARTS from 12 to 20 (~1,200 s
# worst-case weight / ~20-22 min per shard).
# CIOPT-32 (2026-12-11, decision 1295, main pushes 48681082583 / 48673800157):
# Three newly added GamePresentation classes had no CLASS_WEIGHTS entry
# (HongKongCorridorBoughtAgainTests 140 s, RealLineDualGroundTests 58 s,
# Map3DClosedMeshCCWTests 17 s) and Map3DKansaiStationsTests grew to 479 s
# (selected-10 reached 21m31s vs selected-20 9m43s), HongKongSharedCorridorTests
# to 162 s. Add the three missing weights, raise the two grown classes, and
# place HongKongCorridorBoughtAgainTests in campaigns-11 and
# RealLineDualGroundTests in campaigns-4 so full-lane rest shards stay balanced.
# CIOPT-33 (2026-12-11, DEBUG-168, main pushes 48715210340 / 48769686123):
# Keep PRESENTATION_PARTS=20 and recalibrate CLASS_WEIGHTS from measured
# selected-* durations: lower 10 badly overestimated classes (e.g.
# LoopsStraightBesidePlatformsTests 756->150, ShinkansenThroughRunsTests
# 734->271, SanyoShinkansenTests 610->186, RealLineBoughtAgainKyushuTests
# 504->107, HongKongSharedTrackBuyOrderTests 432->96, ThsrTaichungPlatformsTests
# 388->91, RealLineBundleTests 380->89, ThsrEndPlatformsTests 372->83,
# YilanLineSaleTests 360->76, ThsrExpressThroughAndSpeedTests 317->46), raise 5
# underestimated classes (HongKongCorridorBoughtAgainTests 140->241,
# Map3DLandmarkPlinthTests 22->38, Map3DRealBuildingsTests 161->176,
# AirRoutesTests 98->112, Map3DShadowTests 15->29), and add 5 missing weights
# (OsakaLoopLineTests:99 measured 98.9 s in PR #3346 run 48789218676,
# Map3DBusRegistryTests:14, RealLineStoreysTests:13,
# HongKongEveryLineFlatTests:13, LandPriceGridTests:12). Place
# OsakaLoopLineTests in campaigns-6 (lightest campaign on nightly 48746823351
# at 13.7 m) so rest-1 (28.6 m) stays clear of the 30-minute limit. This drops
# the slowest of the 20 presentation shards from ~1,083 s to ~846 s.
# CIOPT-34 (2026-12-13, Build 169): recalibrate GamePresentation CLASS_WEIGHTS
# from measured PRb/M durations (SharedStationLayoutTests 137->1171,
# KansaiRailwaysTests 480->833, plus unweighted >=30 s classes
# MapPackSaveGuardTests:112, RunAttributionTests:94,
# Map3DQuadZeroDiffHarnessTests:64, Map3DFieldEdgesSceneWiringTests:56;
# drops worst selected shard from 1,797/2,631 s timeout to 950/1,171 s) and
# assign all 11 unassigned quad-track classes across the lightest campaigns.
# Decision 1360: NorthLinkLineSaleTests (two whole days of the North-Link
# Line, PR #3411's rest-2 took 720 s for that one test while it deadlocked
# and ran past rest-2's 45-minute limit) in campaigns-12, the lightest
# campaign (1,388 in CLASS_WEIGHTS), so rest stays clear of the limit.
# Decision 1349 (2026-12-13, PR #3431 run 49070847812, every shard): the
# three Wave 2B classes were placed with estimated weights (300, 300, 350).
# Measured: KansaiWave2BKeihanNankaiTests 113 s, KansaiWave2BInterchangeTests
# 113 s, KansaiWave2BDayTests 214 s (225 with the night now followed to the
# last positioning run, 03:10 rather than 02:00). campaigns-10 was the third
# heaviest campaign of that run (1,618 s of tests, a 29.6-minute job) and
# campaigns-9 the lightest (942 s, 18.5 minutes), so KansaiWave2BDayTests
# moves from campaigns-10 to campaigns-9: about 1,404 s and 1,167 s. With
# four more lines in one world KansaiEveryLineTests took 1,304 s and
# KansaiEveryLineFlatTests 1,303 s (weights 800 and 739 were main's, before
# Wave 2B); they stay in campaigns-12 and campaigns-13.
# Decision 1570 (CIOPT-36, 2026-12-15, the full run 49468910886, every
# shard): campaigns-13 took 42m44s of its 45 minutes (2,350 s of tests:
# KansaiEveryLineFlatTests 1,331 and eight more classes of 67-187 s),
# campaigns-6 34m02s (1,886 s), campaigns-9 32m54s (1,781 s) and rest-3
# 32m10s (1,862 s), while campaigns-2 and -7 took 22 minutes (about 1,170 s
# each). Twelve classes move from the heaviest campaigns to the lightest
# (seconds of that run):
#   campaigns-13 -> -4   SharedStationLayoutShinkansenTests 187
#   campaigns-13 -> -12  Map3DStreamingTests 67
#   campaigns-13 -> -7   Map3DRealBuildingsTests 179
#   campaigns-13 -> -2   Map3DNightAndGroundTests 141
#   campaigns-13 -> -3   SanyoShinkansenOldMapTests 111, RealLineAcquisitionTests 87
#   campaigns-13 -> -1   ServiceRepeatingPropertyTests 67 (its second half stays in -10)
#   campaigns-6  -> -2   RealLineBoughtAgainKansaiTests 197
#   campaigns-6  -> -1   KansaiWave2BInterchangeTests 174
#   campaigns-9  -> -7   KansaiWave2BDayTests 212
#   campaigns-9  -> -12  Map3DStreetScootersTests 80
#   campaigns-11 -> -9   Map3DCoarseChunkTests 55
# Every campaign then comes to 1,503-1,590 s of that run's tests (it was
# 1,169-2,350), campaigns-13 to 1,510 s; about 28-30 minutes of job each. rest-3 was heavy because rest's two
# big classes were weighed far above what they took (SharedStationLayoutKansaiTests
# 1,150 for 480 s, KansaiRailwaysDayTests 950 for 693 s): each filled a part
# of its own and every other heavy class fell into the third. With the
# weights of CLASS_WEIGHTS' CIOPT-36 note the three parts come to
# 1,358-1,422 s, below the campaigns, so no class of rest moves to a
# campaign (that would only lengthen the longest campaign).
# Decision 1593 (CIOPT-37, 2026-12-15, the nightly 49551000589, every
# campaign and rest shard, and main's push 49541629028, selected-1..20, both
# of 771da7bc4): the campaigns took 933-2,079 s of tests (19.9-38.7 minutes
# of job) though their weights were within 1,493-1,636: KansaiShinkansenThroughTests
# (308 for 443 s), SharedStationLayoutSanyoTests (254 for 383 s) and
# Map3DSceneRebuildTests (186 for 278 s) were weighed low, a group of
# campaigns-7 and -10 classes high, and slow runners took campaigns-2, -3
# and -8. Ten classes move (seconds: the slower of the two runs):
#   campaigns-2  -> -10  KansaiShinkansenThroughTests 443
#   campaigns-3  -> -7   Map3DSceneRebuildTests 278
#   campaigns-8  -> -6   Map3DKansaiStationsTests 624
#   campaigns-4  -> -11  KansaiStationAlignmentKyotoTests 323
#   campaigns-6  -> -5   ShinkansenThroughRunsTests 304
#   campaigns-12 -> -8   NorthLinkLineSaleTests 126
#   campaigns-3  -> -1   KansaiWave2ADayTests 136
#   campaigns-2  -> -8   SaveMutationSecondHalfTests 107
#   campaigns-12 -> -7   Map3DStreamingTests 67
#   campaigns-3  -> -7   HighSpeedDemoDayTests 45
# Every campaign then comes to 1,526-1,573 s of those runs' slower times
# (it was 1,127-2,079); campaigns-13 (KansaiEveryLineFlatTests alone 1,364 s)
# is the heaviest. rest stays three parts.
# Decision 1686 (CIOPT-39, 2026-12-20): rebalance from three Swift 6.4.4 full
# runs (50589580308, 50594175261, 50535981007). PingtungLineSaleTests weighed
# 130 s but took 531-681 s (721.5 s in PR selected), pushing rest-3 to 44.6 m
# of its 45 m limit; campaigns-10/-11 sat at 37-39 m while -2/-3/-8/-12/-13
# sat at 16-24 m. Six moves + four weight updates bring median slowest shard
# from 2,083 s to ~1,667 s (spread 1,123 s -> 353 s) and free ~20 m on rest-3:
#   rest         -> campaigns-3   PingtungLineSaleTests 552/680/531 (weight 130->720)
#   campaigns-11 -> campaigns-2   SharedStationLayoutKyushuTests 430/428/288 (346->430)
#   campaigns-10 -> campaigns-8   LoopsStraightBesidePlatformsTests 223/228/226 (134->228)
#   campaigns-10 -> campaigns-12  ThsrEndPlatformsTests 129/133/130
#   campaigns-5  -> campaigns-4   SanyoShinkansenTests 184/208/262
#   campaigns-1  -> campaigns-13  KansaiWave2BInterchangeTests 136/173/113
#   weight only: KansaiStationAlignmentKyotoTests 323->498
# Decision 1832 (CIOPT-40, 2026-12-22): the five full runs since decision 1803
# (50975048127, 51022664224, 51025804634, 51046110561, 51070276012).
# campaigns-3 took 1,648-2,643 s of tests; its test step on 51022664224 ended
# 10 s before its 45-minute limit. Nine moves (seconds on a median runner)
# bring the heaviest shard from 1,969 s to 1,457 s and the lightest from 845 s
# to 1,317 s:
#   campaigns-3  -> campaigns-9   KansaiShinOsakaTests 480
#   campaigns-7  -> campaigns-6   Map3DSceneRebuildTests 209
#   campaigns-4  -> campaigns-11  SanyoShinkansenTests 217
#   campaigns-13 -> campaigns-8   KansaiWave2BInterchangeTests 121
#   campaigns-1  -> campaigns-10  Map3DSceneMemoryTests 195
#   campaigns-9  -> campaigns-8   RealRailwayTracingTests 128
#   campaigns-12 -> campaigns-4   ThsrEndPlatformsTests 82
#   campaigns-5  -> campaigns-1   RealUndergroundTests 64
#   campaigns-3  -> campaigns-11  RealLineAcquisitionTests 67
# Decision 1881 (CIOPT-44, 2026-12-23): KansaiEveryLineTests and
# KansaiEveryLineFlatTests, 1,170-1,856 s each as one test, are two classes
# each. The freed time in campaigns-12 and -13 takes the two heaviest classes
# of rest and one of the heaviest campaign's:
#   (new)        -> campaigns-13  KansaiEveryLinePart2Tests (the flat one is in rest)
#   rest         -> campaigns-12  KansaiRailwaysDayTests 741
#   rest         -> campaigns-13  SharedStationLayoutKansaiTests 574
#   campaigns-6  -> campaigns-12  Map3DSceneRebuildTests 198
# Decision 2068 (CIOPT-45, 2026-12-25): On nightly 51675829346 and Build 180
# push 51574321015, campaigns-8 reached 37.5 min (Map3DFarViewTests 1,015 s vs
# weight 633) and rest-3 reached 36.6 min (Map3DScreenDoorsTests 91 s vs weight
# 2, plus 4 unweighted >=60 s classes). Move three medium classes out of
# campaigns-8 to the three lightest campaign shards and update 23 weights:
#   campaigns-8  -> campaigns-13  NorthLinkLineSaleTests 192
#   campaigns-8  -> campaigns-4   RealRailwayTracingTests 157
#   campaigns-8  -> campaigns-12  LoopsStraightBesidePlatformsTests 146
# Decision 2165 (CIOPT-46, 2026-12-25): the full run 51778586329 (e0d4cf170)
# had campaigns-10 at 1,738 s of tests (job 33.7 minutes, the second longest).
# Over the seven full runs 51494541404, 51574321015, 51611124856, 51618900871,
# 51672256831, 51675829346 and 51778586329 it is the heaviest campaign,
# 1,494 s on a median runner. Its one class of 150-250 s goes to campaigns-11
# (1,141 s there; 817 in 51778586329, on a runner 1.4 times faster).
# campaigns-13 is lighter still (802 s) but its weights add up to 1,667, and
# with this class to 1,872, past the self-test's 1.25 times the average:
#   campaigns-10 -> campaigns-11  Map3DSceneMemoryTests 224 (median 191)
# Decision 2307 (CIOPT-49, 2026-12-27): campaigns-7 was the heaviest campaign
# (1,687 s on a median runner over five full runs, the average 1,251). One
# GamePresentation class, whose weight had said 35, goes to the lightest:
#   campaigns-7 -> campaigns-13  Map3DPlacementAuditOverheadLineTests 167
# Decision 2360 (CIOPT-51, 2026-12-29): sixteen campaigns. On run 52324543916
# campaigns-6 and rest-6 reached the 45 minutes on runners 2.2 and 2.8 times
# slower than the median (the slowest two of 671 jobs; every other one was
# within 1.4), which no weight evens out. The heaviest of thirteen took 1,585 s of
# tests on a median runner (campaigns-8); the heaviest of sixteen takes 1,148 s,
# and Map3DFarViewTests alone, 1,083 s, keeps it from going much lower. 26
# classes move, all to the three new campaigns. That is 28 Swift shards, and 29
# jobs at a time with the build's save.
classes_of() {
  case "$1" in
    campaigns-1) echo "KernelDifferentialTests ScheduledOvertakeTrackLastPropertyTests BusReadAheadTests RoadDrawRealMapTests NightSkipTests RoadsTurnOnTests CityRequestsTests TraceDragCostTests BusRouteTests HongKongMapTests RovaniemiRailwaysTests HongKongBuildingsTests HongKongRailwaysTests HongKongBoughtAgainTests HongKongHarbourFerryTests RealLineListingTests HongKongSharedTrackBuyOrderTests TimetableCheckupTests Map3DStreamingPaceTests Map3DPlacementAuditLandmarksTests Map3DTrackKindsTests TimetableCheckupTaiwanTests UndergroundStationsTests KansaiHanwaKankuClearanceTests QuadBindingPlannerTests ServiceRepeatingPropertyTests KansaiWave2ADayTests RealUndergroundTests" ;;
    campaigns-2) echo "KansaiWave2BKeihanNankaiTests Map3DBuildingsTests Map3DSurfaceTests ScheduledOvertakeTrackMiddlePropertyTests VerticalRailwayPropertyTests OnboardingTests Map3DChuKuangPassengerTests Map3DPPIntegrationTests Map3DStationsTests SingleTrackCapacityPropertyTests PolicyTests PingxiChallengeTests RealLineRebuildTests Map3DStationExteriorsTests LineDispatchPropertyTests BoardingPropertyTests Map3DSceneryPropsTests ThsrExpressThroughAndSpeedTests SharedStationLayoutSanyoTests ServicePropertyTests RealLineQuadTrackTests QuadTrackLaneTests Map3DQuadAcceptanceHarnessTests Map3DNightAndGroundTests RealLineBoughtAgainKansaiTests SharedStationLayoutKyushuTests" ;;
    campaigns-3) echo "DemoRealLinesTrackTests ScheduledTrafficSecondHalfPropertyTests EconomySecondHalfPropertyTests RealWorldDataLoadTests FlexDispatchPropertyTests Map3DC341Tests LessonGuideTests RealRoadCellsTests RealWorldExpansionTests Map3DTEMU2000Tests CityGrowthTests TrainPortraitTests Map3DCoachesTests BoughtLineGroundTests ServiceLinePropertyTests SharedStationLayoutHongKongTests Map3DQuadZeroDiffHarnessTests RealLineQuadMainTracksTests SanyoShinkansenOldMapTests PingtungLineSaleTests" ;;
    campaigns-4) echo "KansaiWave2AInterchangeTests QuadWalkTests KeihanQuadLayoutTests NetworkServicePropertyTests TrafficFollowingPropertyTests Map3DRealTracksTests Map3DC341IntegrationTests TRADemoTests RealBusesTests NetworkSectionPropertyTests Map3DEMU500Tests RealWorldDemoRoadsTests Map3DRoadBridgeTests CoverageGridTests Map3DLandmarksTests Map3DModelPackLockTests Map3DStationLandmarksTests RealLineDualGroundTests RealLineDepotCensusTests DemoRealLinesEverySystemTests QuadCarPosesTests RealRailwayTracingTests" ;;
    campaigns-5) echo "GoldenScenarioTests Map3DDetailTests SeededStreetPlanTests DeadlockPropertyTests Map3DBreezyBlueIntegrationTests Map3DTaichungGreenTests Map3DTaipeiLandmarksTests PassengerRouteSearchTests SanyingLineFreezeTests RealLineOfferPreparingTests Map3DEstateKitTests RealLineStockTests HongKongTungChungDayTests RealLineDepotAdditionTests LandCoverGridTests KyushuShinkansenSouthTests ThsrTaichungPlatformsTests NippoLineTests HongKongDepotTests KagoshimaTramTests KansaiHanwaKankuTests RealLineLaneRoundTripTests QuadFleetDepotTests QuadRolloutGateTests ShinkansenThroughRunsTests" ;;
    campaigns-6) echo "Map3DTests DanhaiBlueThenGreenSimpleDayTests Map3DStreetsTests EconomyPropertyTests DanhaiGreenLineDayTests NewGameSavePropertyTests MetroStructuresTests FrameTimeBenchTests Map3DTrainLabelsTests TurnbackTests WeeklyPunctualityTests Map3DLotGroundTests Map3DEMU800Tests Map3DBusLayerTests RealLineBoughtAgainTests KitakyushuMonorailSaleTests OsakaLoopLineTests KaohsiungLightRailDayTests QuadExtensionsTests Map3DKansaiStationsTests" ;;
    campaigns-7) echo "Map3DStreetLifeTests Map3DBuildReturnTests HighSpeedDemoBatchTests Map3DTrainSetTests Map3DNextDepartureTests DanhaiDepotTests Map3DC371C381Tests ScreenshotSceneTests DemoRealLinesTests WorldStateMachineTests ReplayFixtureTests Map3DMeshSimplifierTests TraceOverlapTests Map3DRoadTunnelTests RealLineBoughtAgainHongKongTests RealLineGradeCapTests ScreenshotStreetFrontsTests HohiLineTests SharedStationLayoutTests QuadConnectionsTests Map3DRealBuildingsTests KansaiWave2BDayTests Map3DStreamingTests HighSpeedDemoDayTests" ;;
    campaigns-8) echo "ScheduledOvertakeTrackFinalPropertyTests AnkengLineTests LocalPassTests OccupiedRoutingPropertyTests BusRoadsRealMapTests LineAccountsTests LessonTests LoopLineBoardingTests Map3DFarViewTests QuadRunPlanTests QuadRoutePanelTests" ;;
    campaigns-9) echo "SaveMutationTests Map3DPlatformClearanceTests ScheduledTrafficPropertyTests DanhaiBothLinesDayTests SanyingLineRealisticDayTests ContinuousTrackPropertyTests DeadlockSearchCostTests LineLossFixesTests NetworkPostcardTests WaterGridTests BusStopLabelsRealMapTests Map3DTrainShapeRefreshTests TaoyuanAirportLineTests FukuokaRailwaysTests RealLineBundleTests SanyoThroughDeadlockTests KansaiHanwaKankuDayTests Map3DCoarseChunkTests KansaiShinOsakaTests" ;;
    campaigns-10) echo "ServiceRepeatingSecondHalfPropertyTests BusOneWayAndTunnelRealMapTests PassengerPlanKeyTests Map3DTEMU1000Tests ScheduledOvertakeTrackPropertyTests TRADemoDayTests CommandLogTests RealWorldDemoTests ScheduledTrafficTests SparseCityLandTests WholeTaiwanTests Map3DFreightTrainTests Map3DKaohsiungLRTTests Map3DModelTests WenhuUndergroundTests SingleTrackLengthTests SharedStationLayoutAirportLinesTests Map3DPlacementAuditAirfieldTests KyushuShinkansenOldMapTests Map3DKyushuLandmarksTests PlatformNameBoardStylesTests Map3DTrackLayoutTests QuadTrackPhase2BD2RenderTests KansaiStationAlignmentOsakaTests KansaiShinkansenThroughTests" ;;
    campaigns-11) echo "KansaiWave2AHanshinKintetsuTests SanyingLineSimpleDayTests Map3DRealTrainsTests Map3DEMU800IntegrationTests TimetablePropertyTests Map3DTourismEMU500Tests Map3DShadowTests Map3DEMU3000Tests Map3DStationKitTests SharedNetworkTests LineRoutePreferencePropertyTests MoneyTextSourceTests DemoSightsAndTransfersTests KumamotoTramTests Map3DCableStayedBridgeTests Map3DFrontageTests HongKongSharedCorridorTests HongKongCorridorBoughtAgainTests Map3DBusesTests AirRoutesTests KansaiStationAlignmentShinOsakaTests SanyoShinkansenTests RealLineAcquisitionTests" ;;
    campaigns-12) echo "DanhaiBlueThenGreenRealisticDayTests Map3DHandoffTests PassengerPropertyTests RealWorldDemoGroundTests Map3DSceneKitTests Map3DEMU900Tests LandImportTests Map3DTrainMaterialTests OneRowPerGameTests KansaiEveryLineTests QuadTrackPhase2BD3PlatformsOverheadTests QuadTrackPhase2BD5VehiclePoseTests QuadTrackBindingTests QuadLayoutParityTests KansaiQuadInterchangeTests KansaiRailwaysDayTests LoopsStraightBesidePlatformsTests" ;;
    campaigns-13) echo "LinePatternPropertyTests PassengerCheckOnceTests Map3DTrainOcclusionTests Map3DChuKuangIntegrationTests Map3DOpenEveryStartTests IdleTrainDeadlockTests SanyingDepotTests TurnbackPropertyTests TrafficSpeedTests SavedGameTests NewGameBalanceTests KansaiEveryLineFlatTests KansaiEveryLinePart2Tests SharedStationLayoutKansaiTests NorthLinkLineSaleTests Map3DPlacementAuditOverheadLineTests" ;;
    campaigns-14) echo "OverseasGradeSeparationTests Map3DSceneRebuildTests Map3DPlacementAuditTests RealLineBoughtAgainKyushuTests SharedStationLayoutShinkansenTests LiujiaLineTrainsTests Map3DStreetScootersTests LoadJourneyCacheTests ReservationShortcutTests" ;;
    campaigns-15) echo "Map3DSceneMemoryTests KansaiWave2BInterchangeTests KansaiStationAlignmentKyotoTests Map3DRealGroundTests YilanLineSaleTests ThsrEndPlatformsTests Map3DSignTests Map3DEMU900IntegrationTests HongKongEveryLineTests" ;;
    campaigns-16) echo "HighSpeedDemoTests TaitungLineSaleTests Map3DPropsTests KyushuShinkansenTests SaveMutationSecondHalfTests WenhuLineTests Map3DParksTests TrafficControlPropertyTests Map3DBoxInstanceTests" ;;
    *) return 1 ;;
  esac
}
CAMPAIGN_SHARDS=(campaigns-1 campaigns-2 campaigns-3 campaigns-4 campaigns-5 campaigns-6 campaigns-7 campaigns-8 campaigns-9 campaigns-10 campaigns-11 campaigns-12 campaigns-13 campaigns-14 campaigns-15 campaigns-16)
# Decision 620 (2026-11-07): rest is two jobs, rest-1 and rest-2, each
# half of rest's classes dealt by CLASS_WEIGHTS as selected_part deals a
# selection. rest had grown from 470 s of tests (2026-11-04) to 1,270 s
# (run 42303936063, 22.6 of its job's 30 minutes): every new class that no
# campaign names lands in it. `run rest` still runs both halves at once.
# Decision 1452 (CIOPT-35, 2026-12-14): three rest parts so rest-1..rest-3 stay under 45 minutes on slow runners.
# Decision 1570 (CIOPT-36): still three; the parts were uneven (20, 25 and
# 32 minutes on run 49468910886) because of two stale weights, not too few parts.
# Decision 1803 (CIOPT-41, 2026-12-22): five rest parts (B5). On #3842
# (run 50950478795), rest-3 timed out at 45 minutes on a slow runner (1.32x
# slower; 38.6 min / 2,044 s on retry) because five post-CIOPT-39 heavy
# classes had no CLASS_WEIGHTS entry (counting 1 s each, ~748 s of unweighted
# classes landed in rest-3). Even with refreshed weights, three parts take
# ~41 min on a slow runner (~4,951 s total across rest); five parts bring
# each part to ~944-1,034 s (~20-21 min fast, ~25-27 min slow), giving 18
# Swift shards (20 full-tier jobs, two GameCore PRs = 40 <= account limit).
# Decision 2165 (CIOPT-46, 2026-12-25): six. On run 51778586329 the five took
# 1,124-1,906 s of tests (rest-5's job 37.2 minutes, the longest of all), some
# 1,410 s each on a median runner; six bring that to about 1,180. That is 19
# Swift shards, and 20 jobs at a time with the build's save beside them.
# Decision 2355 (CIOPT-50, 2026-12-28): twelve. On run 52282627720 rest-1,
# rest-3 and rest-6 reached the test step's 45 minutes, all on runners 1.3
# times slower than the median, 150-190 s of tests short of the end. rest is
# some 11,800 s of tests on a median runner (2,166 s in the heaviest of six
# parts), so even weights leave six at about 2,000. Twelve take 934-1,076 s:
# jobs of about 22 minutes, 29 at 1.3 times. That is 25 Swift shards, and 26
# jobs at a time with the build's save: two full tiers no longer fit in the
# account's 40, and the second waits for part of its shards.
REST_PARTS=12
REST_SHARDS=()
for ((part = 1; part <= REST_PARTS; part++)); do REST_SHARDS+=("rest-$part"); done
SHARDS=("${CAMPAIGN_SHARDS[@]}" "${REST_SHARDS[@]}")

WORK=""
trap '[[ -z "$WORK" ]] || rm -rf "$WORK"' EXIT

die() {
  echo "::error::$*"
  exit 1
}

# `\.(A|B)/` for the class names "A B": anchored on both sides, so a class
# named like a prefix of another (ServiceLineTests, ServiceLinePropertyTests)
# is never caught by accident. The same regex goes to grep and to SwiftPM.
pattern_for() {
  local classes
  IFS=' ' read -r -a classes <<<"$1"
  local IFS='|'
  echo "\\.(${classes[*]})/"
}

all_campaign_classes() {
  local shard
  for shard in "${CAMPAIGN_SHARDS[@]}"; do
    classes_of "$shard"
  done
}

is_shard() {
  local shard
  [[ "$1" != selected || -n "${SELECTED_TESTS:-}" ]] || return 1
  for shard in "${SHARDS[@]}" all selected rest; do
    [[ "$shard" == "$1" ]] && return 0
  done
  return 1
}

# The regex for SELECTED_TESTS: `^Module\.` for `Module.*`, `\.Class/` for
# a class.
selected_pattern() {
  local word words modules=() classes=() alternatives=()
  read -r -a words <<<"${SELECTED_TESTS:-}"
  for word in "${words[@]}"; do
    if [[ "$word" == *.\* ]]; then modules+=("${word%.\*}"); else classes+=("$word"); fi
  done
  [[ ${#modules[@]} -eq 0 ]] || alternatives+=("^($(IFS='|'; echo "${modules[*]}"))\\.")
  [[ ${#classes[@]} -eq 0 ]] || alternatives+=("$(pattern_for "${classes[*]}")")
  local IFS='|'
  echo "${alternatives[*]}"
}

# Seconds of tests per class, for dealing a selection out into parts
# (selected_part): every class that took 2 s or more, the slowest of its
# three times in the full-tier runs 41370019390, 41374181013 and
# 41376957404 (2026-11-02, the first with GameCore and GameCoreTests built
# -O, decision 544 continued),
# rounded; heaviest first. A partial tier is not only GamePresentation's
# classes, as a fixture directory or an edited test file adds GameCore
# ones, so both modules are listed. Any other class counts
# CLASS_WEIGHT_DEFAULT (the 551 classes under 2 s took 0.3 s each on
# average). Only the proportions matter: a stale or missing weight moves a
# class to another part, never out of the selection. The debug weights
# before (decisions 404, 405 and the 2026-10-23 measurement) are in this
# file's history.
# Decision 563 (CIOPT-6, 2026-11-03): every class measured at 2 s or more in
# four GamePresentation pull request tiers (runs 41623817021, 41638327376,
# 41646101866, 41650455897) and the full run 41646134590 takes the slowest
# of those times; the others keep the times above. WenhuLineTests (139 s),
# Map3DModelPackLockTests (100 s) and 14 more had no weight, and two of
# them in one part made selected-1 or selected-5 take 460-510 s of tests
# while others took 180-250; dealt by these weights the same runs' parts
# come to 341-375 s.
# Decision 620 (CIOPT, 2026-11-07): every class of rest measured at 2 s or
# more in the full runs 41928730361, 42124703223, 42211389525, 42303936063
# and 42317048280 and the pull request run 42343885098 that had no weight
# or a lower one takes the slowest of those times (none was lowered).
# KaohsiungLightRailDayTests took 428 s; decision 620 made its traffic plan
# about 30 % faster (364 -> 255 s locally), so it weighs 300.
# Decision 639: the slower of the full runs 42414041231 and 42444099325:
# KaohsiungLightRailDayTests 148 (it took 103 and 148 s, later 187, which
# it now weighs; its 300 had put
# rest's next three heaviest classes in rest-2 together, 13.8 minutes),
# Map3DStationExteriorsTests (new) 231, Map3DModelPackLockTests 152,
# TaoyuanAirportLineTests 107, Map3DSceneRebuildTests 88.
# Decision 679 (CIOPT-7, 2026-11-11): RealLineRebuildTests (66-106 s) and
# RealLineListingTests (58-100 s), new since decision 639 and the only two
# classes the full runs 42915103667 and 42954245069 and the pull request
# run 42949150339 named as having no weight, take the slowest of those
# times. Without one, RealLineRebuildTests fell in rest-1 beside
# Map3DStationExteriorsTests: 754-759 s of tests on a slow runner while
# rest-2 took 450-584.
# Decision 719 (CIOPT-8, 2026-11-13): the classes of rest-1 and rest-2 at
# 5 s or more with no weight in the full runs 43345319124, 43395636723 and
# 43406085807 take the slowest of their times (28 classes, from
# HongKongMapTests 184 down); TrainNightLightsReadBackTests 10 -> 18.
# Map3DStationExteriorsTests 231 -> 94: it took 74 and 94 s in those runs
# (decision 679 made its track faster), and at 231 it stood alone against
# rest's other heavy classes, 433 s in one part and 609 in the other.
# 2026-11-15 (CI-SPEED-2): HongKongMapTests (638 s in selected-3 of run
# 43666349107, 502 in campaigns-1 of 43671486441) split in four; each
# takes its tests' times in campaigns-1 times 1.27 (638/502), rounded:
# HongKongSharedTrackBuyOrderTests 320, HongKongTungChungDayTests 140,
# HongKongEveryLineTests 130, HongKongMapTests 50.
# 2026-11-18 (CIOPT-10, decision 719's later note): rest's parts took
# 439-782 s of tests on the full runs 43992341049, 43998595808,
# 44085363286, 44203604168 and the GameCore pull request run 44182350239
# (rest-1 16.4 minutes there, the other jobs 5.4-9.6), against campaign
# medians of 223-322 s. Ten of rest's heaviest classes (slowest of those
# five runs) went to six campaigns with room: RovaniemiRailwaysTests (30),
# HongKongBuildingsTests (28) and HongKongRailwaysTests (27) to -1 beside
# HongKongMapTests (324 s at most); Map3DStationExteriorsTests (123) to
# -2 (278); HongKongDepotTests (110, new, no weight) to -3 (294);
# RealLineDepotAdditionTests (31) and LandCoverGridTests (26) to -5 (342);
# Map3DRoadTunnelTests (68, weighed 7) to -7 (300); WenhuUndergroundTests
# (44) and SingleTrackLengthTests (35) to -10 (303). rest keeps some
# 700 s of tests on the slowest run. Sixteen classes of 13 s or more with
# no weight take the slowest of their times, and eleven whose weight was
# off by more than twice take theirs (Map3DRoadTunnelTests 7 -> 68,
# Map3DSceneryPropsTests 26 -> 58, SavedGameTests 2 -> 29 and so on).
# Decision 844 (TIMETABLE-CHECKUP, 2026-11-18): the pull request
# checkup's two classes, new, take their local debug times (63 and 56 s)
# times about 1.3: TimetableCheckupTests 80, TimetableCheckupTaiwanTests
# 75 (TimetableCheckupTests 100 since EAL-LMC-PEAK-GAP added the Lok Ma
# Chau branch's day, 15 s). TimetableCheckupFullTests skips without TIMETABLE_CHECKUP (its
# nightly jobs in ci.yml set it), so it weighs the default. They stay in rest
# (some 700 s after CIOPT-10, so about 855 s in its two parts).
# 2026-11-21 (CIOPT-11, decision 719's later note): main 6a9e23d's nightly
# run 44835852885 put rest-1 at 24.1 minutes (1,230 s of tests) and rest-2
# at 15.7 (739 s), against campaign medians of 330 s (219-682). Six classes
# had no weight: SharedStationLayoutTests 281 and RealLineBoughtAgainTests
# 270 (both in rest-1), RealLineBundleTests 101, HongKongBoughtAgainTests
# 69, FukuokaRailwaysTests 68, RealUndergroundTests 64; and
# Map3DRealBuildingsTests took 80 against its 39. They take those times.
# The three heaviest leave rest for the three shortest campaigns:
# SharedStationLayoutTests to -5 (219 -> about 500), RealLineBoughtAgainTests
# to -4 (230 -> 500), RealLineBundleTests to -6 (276 -> 377). rest keeps
# about 1,316 s of tests, some 660 in each part, beside campaigns-3's 682.
# 2026-11-29 (PLACEMENT-AUDIT): Map3DPlacementAuditTests, new, takes what its
# first pull request run measured (81 s in rest-1, run 46254668863): the
# sample of two regions a country; the whole audit skips without
# PLACEMENT_AUDIT (ci.yml's nightly job sets it).
# 2026-11-30 (THSR-PLATFORMS, decision 1060): ThsrTaichungPlatformsTests (388 s
# in selected-6, run 46287502859, pushing the shard over 30 minutes) had no weight.
# 2026-12-01 (after 157): main's push run 46680815903 (6151c3b, Kyushu
# Shinkansen to Kagoshima-Chuo, #2989) timed rest-2 out at 30 minutes with
# no failure, and rest-1 passed at 31 minutes of job: the Kyushu line made
# Map3DStationLandmarksTests take 595 s (weight 40) and
# ShinkansenThroughRunsTests 566 s (no weight), each in a rest part. They
# go to the two campaigns with the fewest seconds in that run:
# Map3DStationLandmarksTests to -4 (531 s -> about 1,126) and
# ShinkansenThroughRunsTests to -6 (608 -> about 1,174), under -5's 1,358.
# Map3DTrackKindsTests takes its 102 s. rest keeps about 2,000 s, some
# 1,000 in each part. Why those classes grew is CIOPT's to find.
# The same pull request's run 46702535244 then timed out campaigns-1
# (SharedStationLayoutKyushuTests, 657 s on main's run, weight 289) and
# rest-2 again (1,608 s of tests before the limit, ThsrExpressThroughAndSpeedTests
# 317 s with no weight). SharedStationLayoutKyushuTests goes to -8 (697 s ->
# about 1,354, that job 13 minutes) and ThsrExpressThroughAndSpeedTests to
# -2 (865 -> about 1,182, 11.5 minutes); both take their measured weights.
# 2026-12-02 (KS-OLD-SAVE-SOUTH, #3016): its run 46741397986 timed
# selected-9 out at 30 minutes with no failure: SanyoShinkansenTests took
# 610 s (weight 64; 424 s in #2989's selected run, since it buys the
# Kyushu Shinkansen to Kagoshima-Chuo and plays its day). It takes 610,
# RealLineBoughtAgainKyushuTests the 277 s of #2989's run, and
# KyushuShinkansenOldMapTests, new, about 1.5 times the 105 s it took on
# a 4-core cloud session.
# Decision 1570 (CIOPT-36, 2026-12-15): the full run 49468910886's times
# (rounded to the second), as one run's times keep rest's parts in
# proportion: every class of rest it timed at 5 s or more takes its time
# (SharedStationLayoutKansaiTests 1150 -> 520 and KansaiRailwaysDayTests
# 950 -> 720, a little above their 480 and 693 s; KansaiStationTrackAlignmentTests
# 120 -> 185, MapPackSaveGuardTests 112 -> 134, Map3DCableCarTests 5 -> 16 ...);
# a campaign class takes its time when it is off by a quarter or more and
# by 5 s or more (KansaiEveryLineFlatTests 1303 -> 1331, KansaiEveryLineTests
# 1304 -> 1258, SharedStationLayoutKyushuTests 274 -> 430, KansaiHanwaKankuTests
# 290 -> 390, TaitungLineSaleTests 600 -> 175 ...); and the nine classes of
# 5 s or more with no weight take theirs (KumamotoTramCrossingTests 61,
# which the run warned about, HKFootbridgesAndSlopesTests 47, SantaFlightTests
# 12, Map3DChuKuangPassengerTests 11, Map3DMeshSimplifierTests 7,
# Map3DStreamingMemoryGuardTests 6, Map3DTEMU2000Tests 6, OverseasStartLandTests
# 6, Map3DEMU3000Tests 5, on the last line). A class of rest the run timed
# under 5 s keeps its weight. The table and its reasons: docs/decisions/1570.md.
# Decision 1593 (CIOPT-37, 2026-12-15): the slower of the nightly
# 49551000589 and main's push 49541629028 (both 771da7bc4), as the note at
# the top says. Every class of 300 s or more takes it (Map3DStationLandmarksTests
# 711 -> 1054, KansaiRailwaysDayTests 720 -> 958, Map3DFarViewTests 810 -> 1009,
# KansaiEveryLineTests 1258 -> 1428 ...; 15), so selected deals each of the
# three 1,000-second classes a part of its own; a class of 20-300 s takes
# it when it is off by a quarter or more (91); a class weighed 10 or more
# that both runs timed under its weight / 1.8 and under 20 s comes down
# (15); and the three classes of 10 s or more with no weight take theirs
# (Map3DAonami1000Tests 14, Map3DFerriesTests 12, Map3DYellowTitTests 12, on
# the last line). SingleTrackCapacityPropertyTests, ServicePropertyTests,
# HighSpeedDemoTests and LineLossFixesTests, which the self-test reads, keep
# theirs. The table: docs/decisions/1593.md.
# Decision 1803 (CIOPT-41, 2026-12-22): refreshed 10 existing weights and
# added 15 previously unweighted classes (>= 20 s and >= 25% off in #3842
# run 50950478795, taking max(fast, slow / 1.32) for rest-3), moving newly
# added heavy rest classes (RealLineTimetableRefreshTests 271,
# RealDepotOSMAlignmentTests 234, RealDepotPhase2g2iAlignmentTests 143,
# Map3DShinTosuStationTests 129, etc.) out of the 1 s default.
# The table: docs/decisions/1803.md.
# Decision 1832 (CIOPT-40, 2026-12-22): the 78 classes added since decision
# 1686 that had no weight take one, and so do 13 older ones of 2 s or more
# (GamePresentation and GameCore; 1 is the default written out). 80 stale
# weights take their measured time: off by a quarter or more at 20 s or more,
# or by 10 s at 300 s or more. Times are medians over 11 runs with each job's
# runner speed (0.7-1.6x) divided out. A RealDepot* class that is quick or
# skips needs its own entry, or it takes the prefix default of 200
# (RealDepotKitPlacementTests 12, RealDepotPhase2gAlignmentTests 3,
# RealDepotTrackDumpTests 1). The four classes the self-test reads keep
# theirs. The table: docs/decisions/1832.md.
# Decision 1881 (CIOPT-44, 2026-12-23): KansaiEveryLineTests and
# KansaiEveryLineFlatTests, each now two classes: their seconds in CI
# (604, 555 and 374 s), times what decision 1889 left of each on one 4-core
# machine (0.65, 0.67 and 0.85). MinquanWestLayoutTests (60-80 s) and
# RealLineTerminalThroatDeadlockTests (66-75 s), new, had none.
# Decision 2173 (2026-12-25): Map3DOpeningLiveryTests, new, 19-23 s on one
# 4-core machine; OpeningEventTests and Map3DOpeningShowTests take under 1 s.
# Decision 2307 (CIOPT-49, 2026-12-27): 133 classes had no weight (the stations
# and landmarks of Builds 182 to 185, up to 132 s each, 3,169 s in all) and 137
# weights were stale by decision 1832's rule (15,477 s that measure 12,609).
# Its method again: medians over 15 runs (258 jobs) with each job's runner speed
# (0.7-1.5x) divided out. The table: docs/decisions/2307.md.
# Decision 2355 (CIOPT-50, 2026-12-28): the same method over 286 jobs of 16
# runs. 31 classes of 2 s or more had no weight (1,436 s in all, most of it
# landmarks and stations of the last two days), and 34 weights were stale. Of the
# stale ones, 15 whose time jumps by 20-30 s from run to run stay as they
# are: they pay for a shared fixture only when they are the first of their
# process to need it, so no one number fits. The table: docs/decisions/2355.md.
# Decision 2360 (CIOPT-51, 2026-12-29): the same method over 671 jobs of 35 runs.
# Eight classes of 2 s or more had no weight and 11 weights were stale;
# Map3DRoadCutFacesTests is new (20 s on one machine).
# KaohsiungRedLineTests (235), Map3DShinTosuStationTests (82),
# Map3DHyugashiStationTests (32) and Map3DRinkuGateTowerTests (97) keep theirs:
# they take 193, 83, 33 and 96 s, and their 462, 206, 121 and 189 s in the log of
# rest-6 on run 52324543916 are its runner's, 2.8 times slower than the median.
# The table: docs/decisions/2360.md.
CLASS_WEIGHTS="HongKongSharedTrackBuyOrderTests:45 HongKongHarbourFerryTests:126 KyushuShinkansenTests:117
  Map3DSceneLayerRegistryTests:23 HongKongBaseMapTests:54 Map3DModelCatalogTests:4 Map3DCableStayedBridgeTests:49
  DepotLadderSpacingTests:8 Map3DGroundTintTests:7 RoadLookRealTests:6 StationSecondNameTests:3
  Map3DLevelCrossingDeckTests:7 Map3DXRayRealTests:11 Map3DNightTests:7 Map3DRegionLookTests:20
  HongKongLandCoverTests:13 TrainRosterTests:8 ScreenDoorAlignmentTests:5 Map3DRoundaboutTests:8
  TermLoanBoardTests:6 Map3DBlockMemoTests:4 FairSingleTrackTests:4 Map3DRoofContrastTests:7
  Map3DScreenDoorsTests:90 Map3DGuanduBridgeTests:8 Map3DNorthernMapTests:11 SharedStationLayoutTests:56
  RealLineBoughtAgainTests:31 SharedStationLayoutShinkansenTests:79 SharedStationLayoutHongKongTests:22
  SharedStationLayoutKyushuTests:206 RealLineBoughtAgainHongKongTests:14 RealLineBoughtAgainKyushuTests:97
  SanyoShinkansenTests:184 KyushuShinkansenOldMapTests:77 NippoLineTests:128 KagoshimaTramTests:36
  SanyoShinkansenOldMapTests:56 KumamotoTramTests:63 Map3DStreetScootersTests:50 Map3DStationLandmarksTests:587
  StationAlignmentReportTests:28 RelayKamomeTests:14 Map3DKyushuLandmarksTests:116 NishiKyushuShinkansenTests:17
  RealLineBundleTests:66 HongKongBoughtAgainTests:10 PlatformNameBoardStylesTests:54 UndergroundStationsTests:44
  Map3DStreamingPaceTests:33 TrainPortraitTests:32 Map3DHKWestKowloonTests:11
  Map3DSuspensionBridgeTests:22 FukuokaRailwaysTests:61 RealUndergroundTests:63 TimetableCheckupTests:47
  TimetableCheckupTaiwanTests:44 HongKongDepotTests:102 RovaniemiRailwaysTests:16 HongKongBuildingsTests:83
  LandCoverGridTests:16 Map3DChristmasLiveryTests:35 Map3DOpeningLiveryTests:4 Map3DWinterLightsTests:20 RovaniemiBuildingsTests:22
  TerminalPlatformWaitTests:12 HolderUpdateTests:13 Map3DCityPaletteTests:20 SpacingRingTests:8
  FerryFollowTests:15 HongKongAirportTests:30 TrafficMeetIndexTests:18 RoadJoinDrawRealMapTests:2
  HongKongTungChungDayTests:26 Map3DFarViewTests:1083 HongKongEveryLineTests:27 HongKongMapTests:39
  DemoRealLinesEverySystemTests:52 WenhuUndergroundTests:40 AirportLineWholeIslandTests:18
  HongKongRailwaysTests:17 Map3DCablewaysTests:6 Map3DNearestTrackTests:13 SingleLineThreeTrainsTests:14
  AirCollectionTests:21 DemoRealLinesTrainTypeTests:3 Map3DCoachesTests:75 AirRoutesTests:122
  TrafficPlanKeptTests:9 Map3DStationExteriorBatch2MapTests:6 Map3DAircraftLayerTests:5 Map3DAirfieldsTests:61
  Map3DRoadTunnelTests:45 Map3DFarSightTests:4 NewTrainArrivalTests:5 Map3DStationExteriorsTests:53
  Map3DSceneMemoryTests:205 KaohsiungLightRailDayTests:69 WenhuLineTests:83 SaveMutationSecondHalfTests:98
  RealLineRebuildTests:29 RealLineListingTests:116 TaoyuanAirportLineTests:42 Map3DSceneRebuildTests:420
  Map3DBusesTests:183 RealLineAcquisitionTests:88 SaveMutationTests:80 Map3DBusLayerTests:125
  HighSpeedDemoTests:169 LiujiaLineTrainsTests:62 HighSpeedDemoDayTests:29 ServicePropertyTests:48
  ServiceRepeatingPropertyTests:47 Map3DStreetLifeTests:104 TrafficControlPropertyTests:60
  LinePatternPropertyTests:28 SingleTrackLengthTests:8 Map3DPlatformClearanceTests:24 LineDispatchPropertyTests:74
  Map3DCoarseChunkTests:65 Map3DModelTests:55 GoldenScenarioTests:138 TrafficFollowingPropertyTests:34
  Map3DC341IntegrationTests:36 Map3DTests:42 ServiceLinePropertyTests:57 Map3DStreetsTests:41
  Map3DBuildReturnTests:29 NetworkServicePropertyTests:28 DemoRealLinesTrackTests:12 BoardingPropertyTests:53
  SanyingLineSimpleDayTests:15 Map3DRealBuildingsTests:158 Map3DTrainSetTests:38 PassengerCheckOnceTests:26
  ServiceRepeatingSecondHalfPropertyTests:48 Map3DSurfaceTests:35 RealLineDepotAdditionTests:26
  DanhaiBothLinesDayTests:26 OldStationCrossoverTests:15 DemoSightsAndTransfersTests:14 HighSpeedDemoBatchTests:15
  Map3DNightAndGroundTests:102 ScheduledTrafficPropertyTests:27 SeededStreetPlanTests:19 DanhaiBlueThenGreenSimpleDayTests:18
  Map3DBuildingsTests:27 Map3DHandoffTests:13 DanhaiBlueThenGreenRealisticDayTests:20 Map3DC341Tests:27
  Map3DStreamingTests:67 ReservationShortcutTests:26 SanyingLineRealisticDayTests:14 DanhaiGreenLineDayTests:10
  EconomyPropertyTests:26 Map3DEMU900IntegrationTests:32 Map3DSceneryPropsTests:85 Map3DEMU700IntegrationTests:6
  FollowBusTests:30 KernelDifferentialTests:17 Map3DRealGroundTests:89 ScheduledOvertakeTrackMiddlePropertyTests:16
  Map3DEMU800IntegrationTests:8 Map3DPropsTests:118 Map3DTrainOcclusionTests:50 PassengerPlanKeyTests:2
  AmbientRealTrainsTests:10 Map3DPPIntegrationTests:9 RealLineRunningSideTests:7 ScheduledTrafficSecondHalfPropertyTests:33
  Map3DEMU500Tests:8 TimetablePropertyTests:14 DeadlockPropertyTests:19 EconomySecondHalfPropertyTests:27
  Map3DNextDepartureTests:24 RealRailwayTracingTests:119 Map3DDuplexSteamTests:1 VerticalRailwayPropertyTests:18
  BusOneWayAndTunnelRealMapTests:74 Map3DSignTests:42 ScheduledOvertakeTrackLastPropertyTests:12
  ScreenshotLandmarkTests:5 TRADemoTests:13 DanhaiDepotTests:30 DoubleTrackDeadlockTests:6
  Map3DChuKuangIntegrationTests:5 Map3DTourismEMU500Tests:8 NewGameSavePropertyTests:17 RealWorldDataLoadTests:58
  WorldSharedAcrossTasksTests:16 ContinuousTrackPropertyTests:15 FollowBusVisibleTests:24
  Map3DDetailTests:19 Map3DShadowTests:27 ScheduledOvertakeTrackFinalPropertyTests:14 AnkengLineTests:8
  Map3DBoxInstanceTests:32 Map3DC371C381Tests:25 Map3DCableCarTests:6 Map3DFrontageTests:46
  Map3DKaohsiungLRTTests:25 Map3DTrainMaterialTests:6 OnboardingTests:12 Map3DTaichungGreenTests:25
  MetroStructuresTests:3 ScreenshotStreetFrontsTests:45 TRADemoDayTests:9 BusReadAheadTests:9
  CommandLogTests:12 Map3DE500Tests:4 RealBusesTests:6 ScheduledOvertakeTrackPropertyTests:12
  Map3DBreezyBlueIntegrationTests:4 Map3DOpenEveryStartTests:16 PassengerPropertyTests:11
  RealWorldDemoGroundTests:4 DeadlockSearchCostTests:10 Map3DRealTracksTests:9 Map3DRoundhouseStockTests:2
  LineLossFixesTests:9 Map3DInterchangeStreetTests:51 Map3DTaipeiLandmarksTests:15 RealWorldDemoTests:4
  RoadDrawRealMapTests:6 ScreenshotSceneTests:72 FrameTimeBenchTests:10 IdleTrainDeadlockTests:8
  Map3DParksTests:46 Map3DRealTrainsTests:13 Map3DSceneKitTests:15 Map3DTrainLabelsTests:7
  NetworkPostcardTests:8 NetworkSectionPropertyTests:8 NightSkipTests:6 SanyingDepotTests:4
  CablewayToolTests:38 DemoRealLinesTests:4 FerryPierSnapTests:7 LessonGuideTests:6 LiveOvertakeTests:7
  LocalPassTests:7 Map3DRealDispatchTests:9 Map3DStationKitTests:7 Map3DStationsTests:10
  OccupiedRoutingPropertyTests:7 PassengerRouteSearchTests:15 QuestionMemoTests:3 RoadsTurnOnTests:6
  SharedNetworkTests:4 FlexDispatchPropertyTests:6 RealWorldDemoRoadsTests:2 WorldStateMachineTests:6
  BusRoadsRealMapTests:4 FerryCijinShoreTests:14 RealWorldExpansionTests:9 SparseCityLandTests:5
  TurnbackPropertyTests:5 TurnbackTests:5 BusMotionTests:2 LandImportTests:9 LineRoutePreferencePropertyTests:4
  LoadJourneyCacheTests:36 Map3DEstateKitTests:2 Map3DRoadBridgeTests:3 PolicyTests:5 RealLineOfferPreparingTests:2
  RealRoadCellsTests:5 SanyingLineFreezeTests:2 ScheduledTrafficTests:4 TrafficSpeedTests:4
  WeeklyPunctualityTests:2 WholeTaiwanTests:6 AchievementsTests:2 BusStopLabelsRealMapTests:3
  CityRequestsTests:3 CoverageGridTests:7 Map3DLotGroundTests:7 MoneyTextSourceTests:6 ReplayFixtureTests:3
  SingleTrackCapacityPropertyTests:3 TraceDragCostTests:2 WaterGridTests:6 AsyncRenderClosureSourceTests:4
  BusRouteTests:2 CabinFollowTests:32 CablewayTests:2 CityGrowthTests:2 DemoAtTests:2 LessonTests:2
  LineAccountsTests:2 LineRoutePreferenceTests:2 LongLegReplayTests:2 LoopLineBoardingTests:2
  Map3DFreightTrainTests:32 Map3DSunMoonCabinTests:2 Map3DTaipeiMetro461Tests:2 MapTrainCarsOnTrackTests:2
  MonthlyReportTests:2 NewsSessionTests:3 RealTRAScheduleTests:3 SavedGameTests:22 ScheduledOvertakeTrackTests:2
  StationCommerceCardTests:2 TraceOverlapTests:2 TrafficControlTests:2 TrainSessionPropertyTests:2
  TrainTripLogTests:2 Map3DTrackKindsTests:25 ThsrExpressThroughAndSpeedTests:50 ShinkansenThroughRunsTests:245
  Map3DFarSets420Tests:4 HeldDepartureMemoTests:11 Map3DPlacementAuditTests:111 SharedStationLayoutSanyoTests:163
  ThsrEndPlatformsTests:90 BoughtLineGroundTests:23 SharedStationLayoutAirportLinesTests:11
  RealLineGradeCapTests:49 LoopsStraightBesidePlatformsTests:119 Map3DPlacementAuditAirfieldTests:60
  Map3DPlacementAuditLandmarksTests:59 Map3DRoadStackRampTests:58 Map3DPlacementAuditOverheadLineTests:167
  CatalogLineStockTests:14 Map3DOmuraDepotTests:17 ThsrTaichungPlatformsTests:77 YilanLineSaleTests:118
  NorthLinkLineSaleTests:190 TaitungLineSaleTests:175 Map3DSunMoonLandmarksTests:25 CurrentPlaceNameTests:3 ThsrDemoPlatformsAndViaductDeckTests:22
  HohiLineTests:21 AlishanSaleTests:26 YilanLineExpressRunsTests:16 NagasakiTramTests:23 MapGrowthLayoutTests:24
  Map3DLandmarkRegistryTests:65 Map3DPushPullTests:11 Map3DLandmarkPlinthTests:46 OverseasStartLandJapanTests:15
  FukuokaGroundTests:24 GameCoreCTests:12 Map3DLandmarkGroundTests:24 JapanBusRoadsTests:10
  Map3DRoadBedTests:32 TrafficCoreKeptTests:10 MapPackDownloadsTests:8 TickPerf1235Tests:3
  KansaiRailwaysTests:6 RealLineBoughtAgainKansaiTests:77 Map3DPaintLUTTests:7 KansaiShinOsakaTests:354
  KansaiEveryLineTests:117 KansaiEveryLinePart2Tests:317 KitakyushuMonorailSaleTests:100 SanyoThroughDeadlockTests:39 KansaiEveryLineFlatTests:109 KansaiEveryLineFlatPart2Tests:305
  Map3DKansaiStationsTests:478 HongKongSharedCorridorTests:60 HongKongCorridorBoughtAgainTests:68
  RealLineDualGroundTests:38 Map3DClosedMeshCCWTests:13 KansaiWave2AHanshinKintetsuTests:30 OverseasGradeSeparationTests:150
  KansaiWave2AInterchangeTests:22 KansaiWave2ADayTests:118 OsakaLoopLineTests:64 KansaiShinkansenThroughTests:359
  KansaiHanwaKankuTests:165 KansaiHanwaKankuClearanceTests:141 KansaiHanwaKankuDayTests:248
  RealLineStoreysTests:20 HongKongEveryLineFlatTests:13 LandPriceGridTests:9 AlishanWholeLineTraceTests:4
  AmbientAndTimbreAudioTests:3 AutoServiceTests:3 CabStationAudioLibraryTests:2 CityTitleReportTests:2
  CoachCatalogTests:6 CoverageSummaryTests:2 CrowdSurgeAdviceTests:3 DiscoverableEntriesTests:3
  ExplorationBountyTests:2 FukuokaBuildingsTests:9 GameLoopTests:2 GarageDioramaTests:20 HakozakiThroughTests:7
  JourneyTraceReuseTests:3 KansaiAirportsTests:8 KyushuStreetLevelsTests:2 LineOpeningCeremonyTests:3
  LineRemovalTrainsTests:9 LongTracedLineTests:3 ManualDriveSessionTests:2 ManualDriveStopTests:2
  ManualDriveTests:2 Map3DBikeParkingTests:7 Map3DCablewayClearanceTests:37 Map3DClassicStationsTests:17
  Map3DCoachLiveryTests:20 Map3DCrossroadsClusterTests:2 Map3DDR3100Tests:24 Map3DDepotShedHeightTests:2
  Map3DFieldEdgesSceneWiringTests:72 QuadTrackBindingTests:1 QuadLayoutParityTests:1 Map3DFinlandStreetTests:1 Map3DFinlandTrains2Tests:1
  Map3DFukuokaLandmarksTests:2 Map3DFukuokaTanksTests:2 Map3DGroundGridSeamTests:8 Map3DHKAirportTests:13
  Map3DHKDreamParkTests:5 Map3DHongKongLandmarksTests:5 Map3DHongKongVehiclesTests:1 Map3DJapanRoadsideRestaurantTests:2
  Map3DKansaiModelsTests:2 Map3DKumamotoTramTests:4 Map3DLandmarkGroundPlateTests:4 Map3DModelPackSizeTests:4
  Map3DModelPackSlimTests:4 Map3DModelVertexFileTests:10 Map3DPengwanBridgeTests:2 Map3DPlacementAuditBuildingsTests:2
  Map3DPlacementAuditCablewaysTests:3 Map3DPlacementAuditWaterTests:4 Map3DPlatformFootTests:5
  Map3DPlayerScreenDoorsTests:2 Map3DQuadZeroDiffHarnessTests:57 Map3DR100IntegrationTests:5
  Map3DRoadRampGradeTests:3 Map3DRovaniemiStationWinterTests:7 Map3DSanying466Tests:5 Map3DSeeThroughTests:7
  Map3DSnowSceneTests:8 Map3DStationExteriorBatch1Tests:4 Map3DStationExteriorFootprintsTests:4
  Map3DStudioStationsTests:3 Map3DTrainDoorsTests:3 Map3DTrainOwnGlassListTests:2 Map3DTrainOwnGlassTests:23
  Map3DTrussBridgesTests:6 Map3DTunnelTests:3 MapPackSaveGuardTests:100 MelodyWorkshopTests:6
  ModeShiftTextTests:4 MountainTraceTests:2 OverseasMapStationTests:2 OverseasPlaceNamesTests:2
  OverseasSightsTests:4 OverseasStartLandHongKongTests:4 PerFrameMemoTests:4 PhotoSpotsTests:6
  PlaceNamingTests:2 PlatformNameBoardLongNamesTests:2 PopTravelTests:3 PopulationGridTests:2
  RealCoachesTests:3 RealLineQuadMainTracksTests:6 RealLineQuadTrackTests:4 RealLineTrackProfileTests:3
  RealRailwayGameplayTests:2 RovaniemiEveryLineFlatTests:5 RovaniemiEveryLineTests:4 RunAttributionTests:46
  SightVisitorsTests:6 TaiwanStreetLevelsTests:2 TamsuiShellsBoughtTests:2 ThsrSaleTests:13
  TimetableCheckupAllBoughtTests:8 TracePreviewDrawnOnceTests:2 TrackGeometryProblemTests:2
  TrainPaintTests:7 TrainPurchaseEstimateTests:2 TrainTypePickTests:3 WorldPathNearTests:2
  KansaiWave2BKeihanNankaiTests:74 KansaiWave2BInterchangeTests:152 KansaiWave2BDayTests:192
  KansaiStationAlignmentKyotoTests:139 KansaiStationAlignmentOsakaTests:86 KansaiStationAlignmentShinOsakaTests:36 SharedStationLayoutKansaiTests:184 KansaiRailwaysDayTests:690
  KansaiStationTrackAlignmentTests:114 Map3DOsakaAbenoHarukasTests:49 Map3DCableNightLightsTests:16 AnswerAuditTests:15 LanguageChoiceTests:1 Map3DCityBusTests:1
  Map3DBusRegistryTests:1 CollectionShowcaseTests:21 Map3DEMU800Tests:25 Map3DRoadMarkingTests:1 LineRunIndexTests:10 Phase5ABridgeTests:14 RealLineDepotCensusTests:43
  HKFootbridgesAndSlopesTests:97 KumamotoTramCrossingTests:41 Map3DChuKuangPassengerTests:21 Map3DEMU3000Tests:5 Map3DMeshSimplifierTests:7 Map3DStreamingMemoryGuardTests:6 Map3DTEMU2000Tests:6 OverseasStartLandTests:6 SantaFlightTests:1
  Map3DAonami1000Tests:21 Map3DFerriesTests:12 Map3DYellowTitTests:12
  CircularLineTests:92 KaohsiungOrangeLineTests:46 KaohsiungRedLineTests:235 SouthLinkLineSaleTests:119 PingtungLineSaleTests:562
  RealLineTimetableRefreshTests:271 RealDepotOSMAlignmentTests:327 RealDepotPhase2g2iAlignmentTests:143 Map3DShinTosuStationTests:82 Map3DShinShimonosekiStationTests:47
  Map3DHyugashiStationTests:32 Map3DMiyazakiAirportStationTests:29 RealDepotPhase2hAlignmentTests:44 RegionalStarterLoanTests:151 TaiwanTrunkExpressRunsTests:28
  AppStoreIAPWiringTests:34 Map3DShinSuizenjiStationTests:25 TaichungGreenLineTests:32 Map3DRoadBridgeSlopSynthesisTests:33 AndroidScene3DRegionalPacksTests:86
  Map3DStudioStationPlacementTests:293 RealDepotTaiwanWaveE1AlignmentTests:158 XinzuoyingSurfaceGeometryTests:107 Map3DModelPackBatchedTests:112
  RealLinePlatformLengthTests:31 Map3DHongKongCableStayedBridgeTests:47 Map3DAsoStationTests:19 MapPackHotReloadTests:21 RealDepotKitPlacementTests:12
  GradedVerticalClearancePresentationTests:7 AdvisorTelemetryBridgeTests:6 Map3DYeouidoShaderTests:6 Map3DShadowProxySubgridTests:5
  EconomyDepthTests:4 Map3DFukuokaTrainsTests:4 AirRoutesPaywallTests:3 Map3DKaohsiungTests:3 Map3DKyotoTogetsukyoTests:3 Map3DKyotoTojiPagodaTests:3
  Map3DMinquanWestStationTests:3 MapPackIntegrityAndQueueTests:3 OneRowPerGameTests:3 RealDepotPhase2gAlignmentTests:3
  JapanCorridorAnnouncementTests:2 Map3DBikeParkingSceneTests:2 ModeShiftTests:2 PrivacyManifestTests:2 SaveSyncTests:2 TaiwanOverlayPackLoaderTests:2
  WorldRuleModifiersTests:2 AppStoreStoreKitReviewGuardTests:1 BusSaveHardeningTests:1 ColorBlindRouteContrastTests:1
  DataSourceCreditsIndependentDisclaimerTests:1 DataSourceCreditsOfflineLicenseTests:1 DepotBerthChangeAnySidingTests:1
  DynamicTypeAndBuildBarA11yTests:1 EmptyRunTurnBackTests:1 FrameTimeMemoryLimitSourceTests:1 GameAudioMemoryReleaseTests:1
  GameLauncherQueuedSaveTests:1 GameWorldLayoutBudgetTests:1 GradedVerticalClearanceTests:1 HeightGridZeroCopyTests:1 LargerTextChromeCapTests:1
  LauncherPreferencesTests:1 LineBadgeColorblindContrastTests:1 Map3DHKSpaceMuseumTests:1 Map3DJREastE2330Tests:1 Map3DJREastE2331000Tests:1
  Map3DJREastE2333000Tests:1 Map3DJREastE235Tests:1 Map3DKeihan13000Tests:1 Map3DKeihan3000Tests:1 Map3DKeikyu2100Tests:1 Map3DKeio5000Tests:1
  Map3DKyushu783Tests:1 Map3DKyushuKawasemiYamasemiTests:1 Map3DMemoryAndVertexManifestTests:1 Map3DModelBufferBudgetTests:1 Map3DNankai12000Tests:1
  Map3DOdakyu5000Tests:1 Map3DPlacementAuditKansaiTests:1 Map3DRealPOIBuildingsTests:1 Map3DRealPOIsPlacementTests:1 Map3DRealTrainsJapanStockTests:1
  Map3DRoadLeapCutTests:1 Map3DStreamingMemoryThresholdTests:1 Map3DTokyoMetro1000Tests:1 Map3DTokyoMetro2000Tests:1 Map3DTokyu2020Tests:1
  Map3DTunnel6mClearanceTests:1 MapPackBoundaryAndNightSkipTests:1 MapPackCopyBudgetTests:1 MapPackRetryFuseTests:1 MapUnlockCopyTrademarkTests:1
  MiniMapVoiceOverTests:1 MultiRegionNewWorldTests:1 OnboardingPolish1782Tests:1 PMTilesOverflowTests:1 RailDiscovery4RegionsAlignmentTests:1
  RailNoiseTests:1 RealDepotTrackDumpTests:1 RealLineJapaneseNamesTests:1 RealLineStockNamesTests:1 RovaniemiDiscoveryAlignmentTests:1
  SaveAutosaveSelfCheckAndPrivacyTests:1 ShowcaseJapaneseCoverageTests:1 StationNamesAndVoiceOverHygieneTests:1 TaiwanOverlayRoadLODTests:1
  TandemDepotStablingTests:1
  MinquanWestLayoutTests:80 RealLineTerminalThroatDeadlockTests:75
  DispatchTierRealLinesTests:190 TerminalThroatTaiwanTests:115 Map3DKaohsiungLandmarksTests:95 Map3DSceneMeshReleaseTests:75
  HongKongLevelCrossingTests:68 Map3DHanshinKoshienStadiumTests:38 TokyoCorridorEngineATests:36 Map3DLightRailStationTests:34
  LegacySavePaywallIsolationGuardTests:30 RealLineTerminalThroatTests:22 Map3DFollowCostGateTests:22 TrainAppearanceOverrideTests:1
  Map3DKyoceraDomeOsakaTests:14 Map3DNagasakiTemplesTests:24 Map3DTainanArtMuseum2Tests:22
  Map3DRinkuGateTowerTests:97 RealLineDepotThroatCrossoverTests:48
  Map3DFrontageLandmarkAvoidanceTests:132 Map3DTaichungHSRStationTests:123 Map3DZuoyingStationTests:118
  Map3DTaichungMuseumStadiumHuashanTests:113 OverseasLineCatalogTests:113 Map3DTainanHSRStationTests:107 Map3DWuriStationsTests:104
  Map3DSkyGateBridgeTests:100 Map3DMiaoliHSRStationTests:99 Map3DTaoyuanHSRStationTests:97 Map3DTaichungTRAStationTests:89
  Map3DWenwuTempleTests:88 NetworkOverviewBackdropTests:86 Map3DGhostSignalTests:84 Map3DYilanStationTests:80
  Map3DDecision2300LandmarksTests:55 Map3DIzumiStationTests:54 Map3DSendaiKyushuStationTests:53 Map3DHongKongTowerVillagesPortTests:48
  Map3DDecision2247LandmarksTests:46 Map3DLandmarkBridgeDeckTests:46 Map3DCheKungTempleTests:44 Map3DWakayamashiStationTests:44
  Map3DHepFiveFerrisWheelTests:42 Map3DKaohsiungNewStationTests:41 Map3DYehliuMiramarSunMoonTests:37 Map3DHKCentralTowersTests:34
  HighSpeedStationRailsTests:32 Map3DBeitunMainStationTests:94 Map3DFoGuangShanTests:31 Map3DKobeStationTests:26 Map3DHakataStationTests:25
  Map3DFiveTrainsPack1843Tests:9 Map3DNobeokaStationTests:24 Map3DTokuyamaStationTests:24 Map3DWongTaiSinTests:24
  RealLineDepotEngineBTests:22 Map3DC381Tests:20 Map3DJRCentral313Tests:1 DepotTurnBackTests:19 Map3DCompactMeshTests:19
  Map3DGreenTramTests:19 Map3DNishinomiyaShrineTests:19 Map3DTianTanBuddhaTests:19 Map3DNatureTreesTests:18 Map3DPackedMeshTests:18
  LongPlatformThroatRegressionTests:17 Map3DCoastalKitTests:17 Map3DAmagasakiCastleTests:16 Map3DLightRailCrossingTests:16
  Map3DOunaskoskenSiltaTests:16 Map3DRovaniemiArcticVillageTests:15 Map3DTaipeiSmallSouthGateTests:15 Map3DSuizenjiGardenTests:14
  RealDepotWaveE2Tests:14 Scene3DStationSuppressionTests:14 Map3DHKObservationWheelTests:13 Map3DHirakataParkFerrisWheelTests:13
  Map3DKumamotoCastleTests:13 Map3DKyotoRacecourseTests:13 Map3DYamazakiDistilleryTests:13 Map3DMaibaraStationTests:12
  Map3DHKRailwayMuseumTests:11 Map3DHeijoSuzakumonTests:11 Map3DKishiwadaCastleTests:11 Map3DChihkanTowerTests:10
  Map3DFerryTerminalsAndHuisTenBoschTests:10 Map3DHKCulturalCentreTests:10 Map3DOsakaCentralPublicHallTests:10 Map3DSaidaijiNaraTests:10
  Map3DYufuinStationTests:10 Map3DCrossingGateTests:9 Map3DKyushuKiha185Tests:9 Map3DLandmarkNightLightingTests:9 Map3DNakatsuCastleTests:9
  RealLineDepotTurnBackTests:9 RealLineTrialFingerprintTests:9 Map3DByodoinPhoenixHallTests:8 Map3DDajiaJennLannTempleTests:8
  Map3DHKKaiTakStadiumTests:8 Map3DHKXiquCentreTests:8 Map3DHanazonoRugbyStadiumTests:8 Map3DPlayableStep1Tests:8
  Map3DViaductBarriersTests:8 Map3DBeigangChaotianTempleTests:7 Map3DHKTSTClockTowerTests:7 Map3DLeanTests:7 Map3DOldTakaoStationTests:7
  TokyoDarkLaunchWiringTests:7 Map3DCityGodAndJinanTests:6 Map3DEternalGoldenCastleTests:6 Map3DGreatHarborBridgeTests:6
  Map3DHKHungHomStationTests:6 Map3DHongKongScienceParkGoldenEggTests:6 Map3DIsahayaMeganebashiTests:6 Map3DReindeerTests:6
  Map3DRovaniemiLandmarksTests:6 Map3DTrainSightTests:6 RealLineCardPauseTests:6 Map3DCutawayPlacementTests:5 Map3DDragonTigerPagodasTests:5
  Map3DFushimiInariTests:5 Map3DHeijoDaigokudenTests:5 Map3DIwashimizuHachimanguTests:5 Map3DKyotoKiyomizuDeraTests:5
  Map3DLandmarkInstancesTests:5 Map3DTainanJudicialMuseumTests:5 Map3DIkutaShrineTests:4 Map3DSanjusangendoTests:4
  Map3DTainanConfuciusTempleTests:4 Map3DTaipeiEastGateTests:4 Map3DTaipeiSouthGateTests:4 Map3DTaipeiStudioTemplesTests:4
  Map3DTaoyuanMainLibraryTests:4 Map3DTofukujiTests:4 OverlayMemoryAndAppearanceCacheTests:4 RealLineOfferCostTests:4
  StationPassportJournalTests:4 FlatTraceBridgeTests:3 LongLegClaimTests:3 Map3DChanghuaRoundhouseTests:3 Map3DKaohsiungArenaTests:3
  Map3DKaohsiungExhibitionCenterTests:3 Map3DKaohsiungNationalStadiumTests:3 Map3DLandmarksTests:3 Map3DLanyangMuseumTests:3
  Map3DLovePierStationTests:3 Map3DStationHubKitTests:3 Map3DSumiyoshiTaishaTests:3 Map3DTaichungPrefecturalHallTests:3
  Map3DTsuiSingLauTests:3 Map3DYasakaShrineTests:3 TrainCarsPlanTests:3
  Map3DDecision2324LandmarksTests:272 Map3DDecision2340LandmarksTests:233 KansaiSkyGateSharedTrackTests:158
  Map3DDecision2395LandmarksTests:260
  Map3DDecision2390LandmarksTests:140 Map3DDecision2396LandmarksTests:120 Map3DDecision2404LandmarksTests:90 Map3DDecision2385StationsTests:220 Map3DSongzhuStationsTests:119 Map3DDaqingStationsTests:104 Map3DDecision2321LandmarksTests:84
  Map3DDecision2328LandmarksTests:69 Map3DStreetRegionalTrafficTests:68 Map3DLevel1Batch4LandmarksTests:59
  Map3DDecision2317LandmarksTests:56 Map3DDecision2332LandmarksTests:51 Map3DDecision2420LandmarksTests:60 Map3DRoadExpansionJointsTests:27
  Map3DDecision2394LandmarksTests:60
  Map3DGarbageTruckTests:1 Map3DGreenCommuterTests:19 Map3DJapanCarsTests:19 Map3DFiveSectionLRTTests:18
  Map3DCameraGuardTests:11 Map3DSimplifiedCacheTests:10 Map3DBicycleTests:9 Map3DModelPackLockTests:6
  Map3DTrainAutoSmoothTests:3 Map3DTrainRunningGearTests:3 DistrictStationPassportJournalTests:2 Map3DEMU900Tests:2
  Map3DHoryujiSaiinTests:2 Map3DKaohsiungCruiseTerminalTests:2 Map3DKobeHarborFerrisWheelTests:2 Map3DLandmarkColoursTests:2
  Map3DRingTrackKindsTests:2 Map3DRoadSlopeTests:2 Map3DTaipeiDomeTests:2
  Map3DFarGroundTests:51 Map3DStreetQueueTests:47 PostcardSchematicTests:18 Map3DAdaptiveScaleGovernorTests:9
  Map3DHighSpeedSetsTests:9 Map3DSkylineBeaconsTests:5 Map3DTrackCantWiringTests:4 Map3DSkylineBeaconsGroundTests:3 Map3DRoadCutFacesTests:35"
CLASS_WEIGHT_DEFAULT=1
# Decision 1803 (CIOPT-41): a class no weight names yet takes its family's
# default: the real-depot alignment classes take 40-300 s each.
# Decision 2355 (CIOPT-50): so do the landmark classes named after their
# decision (Map3DDecision2324LandmarksTests): the eight so far take 46-272 s,
# the middle two 57 and 69, and six of them reached main with no weight.
CLASS_WEIGHT_PREFIXES="RealDepot:200 Map3DDecision:60"

# With SELECTED_PART=k/n, the test IDs on stdin of the k-th of n parts. Each
# class stays in one part; the classes, heaviest first (CLASS_WEIGHTS; ties
# by name), each go to the part with the least weight so far (ties to the
# lowest part). Every part works this out from the same list, so the n parts
# split the selection exactly. Dealing the classes out in turn by name had
# put HighSpeedDemoTests, RealWorldDemoTests and LineLossDiagnosisTests in
# one part: 2.9, 7.2 and 9.6 minutes of tests on run 38525866535.
selected_part() {
  deal_part "${SELECTED_PART:-1/1}" SELECTED_PART
}

# deal_part <k/n> <what>: the test IDs on stdin of the k-th of n parts, as
# selected_part describes (decision 620: rest's parts too).
deal_part() {
  local part="$1"
  [[ "$part" =~ ^([1-9][0-9]*)/([1-9][0-9]*)$ && "${BASH_REMATCH[1]}" -le "${BASH_REMATCH[2]}" ]] ||
    die "$2 '$part' is not k/n."
  sort | awk -v k="${BASH_REMATCH[1]}" -v n="${BASH_REMATCH[2]}" \
    -v weights="$CLASS_WEIGHTS" -v prefixes="$CLASS_WEIGHT_PREFIXES" -v fallback="$CLASS_WEIGHT_DEFAULT" '
    BEGIN {
      count = split(weights, pairs, /[ \n]+/)
      for (i = 1; i <= count; i++) if (split(pairs[i], pair, ":") == 2) weight[pair[1]] = pair[2] + 0
      pn = 0
      pcount = split(prefixes, ppairs, /[ \n]+/)
      for (i = 1; i <= pcount; i++) if (split(ppairs[i], pp, ":") == 2 && pp[1] != "") { pfx[++pn] = pp[1]; pw[pn] = pp[2] + 0 }
    }
    {
      ids[NR] = $0
      split($0, id, "/"); split(id[1], name, ".")
      class_of[NR] = id[1]
      if (!(id[1] in seen)) {
        seen[id[1]] = 1
        classes[++class_count] = id[1]
        if (name[2] in weight) {
          w[id[1]] = weight[name[2]]
        } else {
          w[id[1]] = fallback
          for (i = 1; i <= pn; i++) if (index(name[2], pfx[i]) == 1) { w[id[1]] = pw[i]; break }
        }
      }
    }
    END {
      # Heaviest first, then by name: an insertion sort, as the classes are
      # a few hundred at most.
      for (i = 2; i <= class_count; i++) {
        c = classes[i]
        for (j = i - 1; j >= 1 && (w[classes[j]] < w[c] || (w[classes[j]] == w[c] && classes[j] > c)); j--)
          classes[j + 1] = classes[j]
        classes[j + 1] = c
      }
      for (p = 1; p <= n; p++) load[p] = 0
      for (i = 1; i <= class_count; i++) {
        best = 1
        for (p = 2; p <= n; p++) if (load[p] < load[best]) best = p
        load[best] += w[classes[i]]
        part_of[classes[i]] = best
      }
      for (i = 1; i <= NR; i++) if (part_of[class_of[i]] == k) print ids[i]
    }'
}

# The test IDs shard $1 selects from the list file $2.
select_ids() {
  case "$1" in
    all) cat "$2" ;;
    selected) grep -E "$(selected_pattern)" "$2" | selected_part || true ;;
    rest) grep -v -E "$(pattern_for "$(all_campaign_classes | tr '\n' ' ')")" "$2" || true ;;
    rest-*) select_ids rest "$2" | deal_part "${1#rest-}/$REST_PARTS" "rest part" ;;
    *) grep -E "$(pattern_for "$(classes_of "$1")")" "$2" || true ;;
  esac
}

# The classes of shard $1's selection from the list file $2, in batches, one
# line of class names each. SwiftPM hands a test runner the IDs a `swift test`
# selects as one comma-separated argument, and Linux refuses an argument
# longer than 128 KiB ("Argument list too long"): `rest` went past it at 1,656
# tests. So a shard runs one `swift test --filter` per batch, each selecting
# at most SWIFT_SHARD_BATCH_CHARS characters of test IDs (a class bigger than
# that is a batch of its own). It was 60,000 until 2026-11-02; each batch
# costs about 26 s to start, and rest's 4,334 tests (some 350,000
# characters) took six, so it is 100,000, still 31,000 under the limit.
batch_classes() {
  select_ids "$1" "$2" | awk -v limit="${SWIFT_SHARD_BATCH_CHARS:-100000}" '
    {
      split($0, id, "/"); split(id[1], name, ".")
      if (!(name[2] in size)) order[++count] = name[2]
      size[name[2]] += length($0) + 1
    }
    END {
      for (i = 1; i <= count; i++) {
        class = order[i]
        if (used > 0 && used + size[class] > limit) { print line; line = ""; used = 0 }
        line = (line == "" ? class : line " " class)
        used += size[class]
      }
      if (line != "") print line
    }'
}

# Module.Class/method  ->  Class.method, the name XCTest prints while running.
to_xctest_names() {
  sed -E 's#^[^.]+\.([^/]+)/(.*)$#\1.\2#'
}

# Fail unless the named campaign classes exist once each and the shard
# selections split the list exactly (no test twice, none missing).
check_partition() {
  local list="$1" shard class present
  local seen=" "
  present=" $(sed -E 's#^[^.]+\.([^/]+)/.*#\1#' "$list" | sort -u | tr '\n' ' ') "
  for shard in "${CAMPAIGN_SHARDS[@]}"; do
    for class in $(classes_of "$shard"); do
      [[ "$seen" != *" $class "* ]] || die "$class is named in two shards; name it in one."
      seen+="$class "
      [[ "$present" == *" $class "* ]] || die "$class (shard $shard) has no tests: it was renamed or removed. Update classes_of in .github/scripts/swift-shards.sh."
    done
  done
  local combined="$WORK/combined.txt"
  : >"$combined"
  for shard in "${SHARDS[@]}"; do
    select_ids "$shard" "$list" >>"$combined"
  done
  if ! diff <(sort "$list") <(sort "$combined") >/dev/null; then
    echo "The shards do not split the test list exactly (< in the package, > selected):"
    diff <(sort "$list") <(sort "$combined") | head -20 || true
    die "Shard selections overlap or miss tests."
  fi
}

# A tool that dies of a signal (exit code above 128: 139 is SIGSEGV) is not
# a compile error or a failed test, which exit 1 (decision 329). On main
# b28a790 (run 39682926653, 2026-10-21) swift-build crashed in libdispatch
# (_dispatch_event_loop_drain, signal 11) 19 seconds into planning, before
# it had compiled anything, in one shard of 17; that was 1 of 2,320 shard
# jobs in three days.
killed_by_signal() { (($1 > 128)); }

# The build every Swift job runs, once more when swift-build itself was
# killed by a signal. A compile error exits 1 and is not tried again, and
# neither is a second crash.
build_package() {
  local attempt rc
  for attempt in 1 2; do
    rc=0
    # shellcheck disable=SC2086
    swift build --build-tests -Xswiftc -warnings-as-errors ${SWIFT_EXTRA_ARGS:-} || rc=$?
    ((rc != 0)) || return 0
    if ! killed_by_signal "$rc" || ((attempt == 2)); then
      die "swift build failed (exit code $rc)."
    fi
    echo "::warning::swift build was killed by signal $((rc - 128)) (exit code $rc): the tool crashed, this is not a compile error. Building once more."
  done
}

# Decision 545: ci.yml's swift-build job restores .build from the cache
# (actions/cache) and builds on it. SwiftPM's compiler driver skips a source
# file whose modification time equals the one its build record holds, and a
# checkout sets every file's time to now, so the job first sets each tracked
# file's time from SOURCE_STAMPS, the list the cached build was built from
# (time, blob, path for every file): a file with the same blob (git's hash of
# its contents) gets the time the record holds and is not compiled again; a
# changed or new file gets a time later than every time in the list, so it
# cannot equal any time a record holds and is compiled again, along with
# whatever depends on it (the driver's own dependency tracking). Without a
# list (no cache, or a build from nothing) every file gets STAMP_EPOCH.
# The new list is written into .build, so the cache saved after the build
# carries the times its build record holds. Content decides, not the time a
# commit was made, so no git history is needed.
#
# The cache is used only when GameCore and Package.swift are what it was
# built from (CACHE_DISCARDING): a GameCore change compiled on a cache took
# longer than from nothing (decision 545's table: 349 s against 265 s; every
# module above it is compiled again, one after another), so such a change
# deletes the restored .build and builds from nothing, as before. CACHE_MARK says the build that
# follows stands on the cache (build_with_cache).
SOURCE_STAMPS="${SOURCE_STAMPS:-.build/ci-source-stamps}"
CACHE_MARK="${CACHE_MARK:-.build/ci-built-on-cache}"
CACHE_DISCARDING='^(Sources/GameCore/|Package\.swift$)'
STAMP_EPOCH=946684800 # 2000-01-01T00:00:00Z
stamp_sources() {
  local old="" new rc=0
  rm -f "$CACHE_MARK"
  [[ -s "$SOURCE_STAMPS" ]] && old="$SOURCE_STAMPS"
  mkdir -p "$(dirname "$SOURCE_STAMPS")"
  new="$SOURCE_STAMPS.new"
  # Records end in NUL, so any path is safe. Links (120000) and
  # submodules (160000) are left alone: utime would follow the link.
  # Exit code 3: the cached build is not to be used.
  git ls-files -s -z | perl -0 -e '
    my ($old, $new, $epoch, $discarding) = @ARGV;
    my (%time, %blob);
    my $latest = $epoch;
    local $/ = "\0";
    if ($old ne "") {
      open(my $in, "<", $old) or die "cannot read $old: $!";
      while (my $r = <$in>) {
        chomp $r;
        my ($t, $b, $p) = split(/ /, $r, 3);
        $time{$p} = $t; $blob{$p} = $b;
        $latest = $t if $t > $latest;
      }
    }
    my @files;
    while (my $r = <STDIN>) {
      chomp $r;
      my ($meta, $p) = split(/\t/, $r, 2);
      my ($mode, $b) = split(/ /, $meta);
      next if $mode eq "120000" || $mode eq "160000";
      push @files, [$p, $b];
    }
    if ($old ne "") {
      my %now = map { $_->[0] => 1 } @files;
      my @changed = map { $_->[0] } grep { !exists $blob{$_->[0]} || $blob{$_->[0]} ne $_->[1] } @files;
      my @gone = grep { !$now{$_} } keys %blob;
      my @moved = sort grep { /$discarding/ } (@changed, @gone);
      if (@moved) {
        print "The cached build is not used: GameCore or Package.swift changed since it was built (", scalar(@moved), " files, first $moved[0]).\n";
        exit 3;
      }
    }
    my $later = $latest + 1;
    open(my $out, ">", $new) or die "cannot write $new: $!";
    my ($same, $changed) = (0, 0);
    for my $f (@files) {
      my ($p, $b) = @$f;
      my $t;
      if ($old eq "") { $t = $epoch; }
      elsif (exists $blob{$p} && $blob{$p} eq $b) { $t = $time{$p}; $same++; }
      else { $t = $later; $changed++; }
      utime($t, $t, $p) or die "cannot set the time of $p: $!";
      print $out "$t $b $p\0";
    }
    close($out) or die "cannot write $new: $!";
    if ($old eq "") { print "No source stamps: every file stamped $epoch (a build from nothing).\n"; }
    else { print "Source stamps: $same files unchanged since the cached build, $changed changed or new (stamped $later).\n"; }
  ' "$old" "$new" "$STAMP_EPOCH" "$CACHE_DISCARDING" || rc=$?
  if ((rc == 3)); then
    rm -rf .build
    stamp_sources
    return
  fi
  ((rc == 0)) || die "Could not stamp the sources (exit code $rc)."
  mv "$new" "$SOURCE_STAMPS"
  [[ -z "$old" ]] || : >"$CACHE_MARK"
}

# Decision 545: a build standing on the restored cache (CACHE_MARK) that
# fails (a compile error, or a crash built twice) is built once more from
# nothing, so a stale cache can never be the reason a change turns red; a
# real compile error fails again and is reported as before.
build_with_cache() {
  if [[ ! -e "$CACHE_MARK" ]]; then
    build_package
    return
  fi
  if (build_package); then
    return 0
  fi
  echo "::warning::The build on the cached .build failed; building once more from nothing, to rule the cache out (decision 545)."
  rm -rf .build
  stamp_sources
  build_package
}

# Decision 411, shared build: ci.yml's swift-build job builds once and packs
# .build; each shard job unpacks it in the same container and workspace path
# and runs swift test --skip-build, which reads the built products and does
# not look at the sources' times (the checkout's are newer than the build's).
# tar keeps .build's links (debug points into swift-build's own layout).
pack_build() {
  local file="$1"
  [[ -d .build ]] || die "No .build to pack: build first."
  tar -cf - .build | gzip -1 >"$file"
  echo "Packed .build ($(du -sh .build | cut -f1)) into $file ($(du -h "$file" | cut -f1))."
}

unpack_build() {
  local file="$1"
  [[ -s "$file" ]] || die "No build to unpack at $file: did the swift-build job upload it?"
  [[ ! -e .build ]] || die ".build already exists; the shard would not run the downloaded build."
  gzip -dc "$file" | tar -xf -
  rm -f "$file"
  echo "Unpacked the build into .build ($(du -sh .build | cut -f1))."
}

# Decision 404: say so before a shard reaches its job limit, not after.
# Every rebalance above came after a red main, when a shard had drifted
# past the job's limit (ci.yml's timeout-minutes) as classes were added or
# grew; a cancelled job prints no summary, so its class times had to be read
# off the whole job log. JOB_STARTED (epoch seconds, set by the job's first
# step in ci.yml) gives the job's time so far; the container's start, some
# 40 s, comes before it. Without it (locally) only the class checks run.
# The warning line was 15 minutes; decision 405 put it at 17, since the
# rebalanced shards run to about 16.5 on slow runners and a warning on
# most runs goes unread.
# Decision 544 (continuation, CIWARN): the limit is 30 minutes since
# decision 540, and shards take about 7 (up to 12 on a slow runner), so the
# lines keep decision 405's place in the limit (17 of 20, 18.5 of 20): the
# warning at 25 minutes, the watchdog at 27.5, and the messages name the
# limit from SHARD_LIMIT_MINUTES instead of a number in their text. ci.yml
# sets SHARD_LIMIT_MINUTES next to the job's timeout-minutes, and
# swift-shards-selftest.sh fails when the two differ.
SHARD_LIMIT_MINUTES="${SHARD_LIMIT_MINUTES:-45}"
SHARD_WARN_SECONDS="${SHARD_WARN_SECONDS:-1500}"
SHARD_WATCHDOG_SECONDS="${SHARD_WATCHDOG_SECONDS:-1650}"
# A class this long whose weight is missing, or less than half its time,
# is reported: the selected parts are dealt by weight (selected_part).
CLASS_WARN_SECONDS="${CLASS_WARN_SECONDS:-60}"

# Seconds per class from XCTest's lines in the given logs, slowest first:
# "<seconds> <class>".
class_seconds() {
  cat "$@" 2>/dev/null |
    sed -n -E "s/^Test Case '([^.']+)\\.[^']*' (passed|failed) \\(([0-9.]+) seconds\\)/\\3 \\1/p" |
    awk '{ t[$2] += $1 } END { for (c in t) printf "%.0f %s\n", t[c], c }' | sort -rn
}

# Decision 404: SWIFT_TEST_WORKERS > 1 runs each batch with swift test
# --parallel on that many workers (auto: the machine's cores); 1, the
# default and what ci.yml sets, is the serial run of decisions 185 and 329.
# Each test then runs in a test runner process of its own, so a class's
# static fixture is built once per test: on CI that made the shards with
# costly fixtures slower, not faster (decision 404, the table). With
# --verbose swift test prints each test's whole XCTest output (started,
# passed or failed, seconds), one test at a time, so the coverage check,
# the failure count and class_seconds read the log as before; on Swift 6.4
# it prints them all when the batch ends, so the watchdog sees none. (Its --xunit-output report is no help: it gives tests
# that ran side by side the same time, the moment their results came in.)
# Sets WORKERS (not a subshell: die has to end the script).
test_workers() {
  WORKERS="${SWIFT_TEST_WORKERS:-1}"
  [[ "$WORKERS" != auto ]] || WORKERS="$(nproc 2>/dev/null || echo 1)"
  [[ "$WORKERS" =~ ^[1-9][0-9]*$ ]] || die "SWIFT_TEST_WORKERS must be a positive number or auto, not '$WORKERS'."
}

# The Class.method names XCTest's lines in the given logs say have started:
# in a parallel run, the tests that have ended.
started_tests() {
  cat "$@" 2>/dev/null | sed -n -E "s/^.*Test Case '([^']+)' started.*/\\1/p" | sort -u
}

# "a 274 s, b 113 s, c 92 s" from class_seconds lines on stdin.
slowest_text() {
  awk 'NR <= 3 { printf "%s%s %s s", (NR > 1 ? ", " : ""), $2, $1 }'
}

job_seconds() {
  [[ "${JOB_STARTED:-}" =~ ^[0-9]+$ ]] || return 1
  echo $(($(date +%s) - JOB_STARTED))
}

# time_warnings <shard> <class seconds file>: the warnings decision 404
# prints once a shard's tests are done (they show on the run's summary and
# on a pull request's checks).
time_warnings() {
  local shard="$1" times="$2" job
  if job="$(job_seconds)" && ((job >= SHARD_WARN_SECONDS)); then
    echo "::warning title=Shard $shard near its ${SHARD_LIMIT_MINUTES}-minute limit::$shard took $((job / 60))m$(printf '%02d' $((job % 60)))s of its ${SHARD_LIMIT_MINUTES} minutes (slowest: $(slowest_text <"$times")). Move a class to a shorter shard in classes_of (.github/scripts/swift-shards.sh, decision 404)."
    [[ -z "${GITHUB_STEP_SUMMARY:-}" ]] || echo "- :warning: $((job / 60))m$(printf '%02d' $((job % 60)))s of the job's ${SHARD_LIMIT_MINUTES} minutes (warns from $((SHARD_WARN_SECONDS / 60)))" >>"$GITHUB_STEP_SUMMARY"
  fi
  local secs class weight
  while read -r secs class; do
    ((secs >= CLASS_WARN_SECONDS)) || break
    weight="$(tr -s ' \n' '\n' <<<"$CLASS_WEIGHTS" | sed -n "s/^$class:\\([0-9]*\\)$/\\1/p")"
    if [[ -z "$weight" ]]; then
      echo "::warning title=$class has no weight::$class took $secs s in $shard and has no CLASS_WEIGHTS entry (.github/scripts/swift-shards.sh, decision 404)."
    elif ((secs > 2 * weight)); then
      echo "::warning title=$class weight out of date::$class took $secs s in $shard; CLASS_WEIGHTS says $weight (.github/scripts/swift-shards.sh, decision 404)."
    fi
  done <"$times"
}

# Runs in the background while a shard's tests run: shortly before the job
# limit cancels the job (and its summary with it), print what ran slowest
# so far.
watchdog() {
  local shard="$1" job
  shift
  job="$(job_seconds)" || return 0
  ((job < SHARD_WATCHDOG_SECONDS)) || return 0
  # Killed when the tests end first: take the sleep with it.
  sleep $((SHARD_WATCHDOG_SECONDS - job)) &
  local nap=$!
  trap 'kill "$nap" 2>/dev/null; exit 0' TERM
  wait "$nap"
  local what
  what="slowest classes so far: $(class_seconds "$@" | slowest_text)"
  if [[ -n "${WATCH_EXPECTED:-}" ]]; then
    # A parallel run prints a test only once it ends: name those still running.
    what="$what; still running: $(started_tests "$@" | comm -23 "$WATCH_EXPECTED" - | awk 'NR <= 4 { printf "%s%s", (NR > 1 ? ", " : ""), $0 }')"
  fi
  echo "::warning title=Shard $shard about to reach its ${SHARD_LIMIT_MINUTES}-minute limit::$shard has run $((SHARD_WATCHDOG_SECONDS / 60))m$(printf '%02d' $((SHARD_WATCHDOG_SECONDS % 60)))s; $what. Move a class to a shorter shard in classes_of (.github/scripts/swift-shards.sh, decision 404)."
}

# ROVANIEMI-HANG (2026-12-03): a test that runs past
# SWIFT_TEST_LIMIT_SECONDS (35 minutes since 2026-12-12, matching the
# 45-minute shard limit so 9+ line KansaiEveryLineTests has headroom while
# genuine hangs still abort with a full backtrace; 0 turns it off) is
# stopped with SIGABRT, so the job fails with the test's name and every
# thread's backtrace (SWIFT_BACKTRACE below) instead of "context canceled" at
# the job's limit. Three runs of selected-2 timed out "in"
# RovaniemiRailwaysTests.testRovaniemiIsOpen when the test running was
# SharedStationLayoutKyushuTests' (967 s on the 2026-12-02 nightly): swift
# test's output to a pipe is written a block at a time, so the log stopped
# wherever a block ended. The tests are now run under stdbuf -oL, one line
# at a time, so the last line is the test running. Serial runs only: a
# parallel run prints its tests when its batch ends.
SWIFT_TEST_LIMIT_SECONDS="${SWIFT_TEST_LIMIT_SECONDS:-2100}"

# The command swift test runs under: line by line where stdbuf is there.
line_buffered() {
  if command -v stdbuf >/dev/null 2>&1; then stdbuf -oL -eL "$@"; else "$@"; fi
}

# The test runner's process ids (SwiftPM's `<Product>-test-runner` or
# `<Package>PackageTests.xctest`), not swift test's own.
test_runner_pids() {
  pgrep -f -- '(-test-runner|PackageTests\.xctest)( |$)' 2>/dev/null || true
}

# Runs in the background while a serial batch runs: stops the test runner
# when one test has run SWIFT_TEST_LIMIT_SECONDS.
test_guard() {
  local log="$1" limit="${SWIFT_TEST_LIMIT_SECONDS}" last="" since now name pids
  [[ "$limit" =~ ^[0-9]+$ ]] && ((limit > 0)) || return 0
  since="$(date +%s)"
  while sleep "${SWIFT_TEST_GUARD_POLL:-10}"; do
    now="$(sed -n -E "s/^.*Test Case '([^']+)' (started|passed|failed|skipped).*/\\1 \\2/p" "$log" 2>/dev/null | tail -1)"
    if [[ "$now" != "$last" ]]; then
      last="$now"
      since="$(date +%s)"
      continue
    fi
    [[ "$now" == *" started" ]] || continue
    (($(date +%s) - since >= limit)) || continue
    name="${now% started}"
    echo "::error title=$name ran over $((limit / 60)) minutes::$name has run $((limit / 60)) minutes (SWIFT_TEST_LIMIT_SECONDS, .github/scripts/swift-shards.sh): it is stopped, and every thread's backtrace follows. A test this long is a hang or needs to be made faster."
    pids="$(test_runner_pids)"
    # shellcheck disable=SC2086 # one id a word
    [[ -z "$pids" ]] || kill -ABRT $pids 2>/dev/null || true
    return 0
  done
}

run_shard() {
  local shard="$1"
  is_shard "$shard" || die "Unknown shard '$shard'. Shards: ${SHARDS[*]} all."
  WORK="$(mktemp -d)"
  local list="$WORK/list.txt" log="$WORK/test.log"

  # shellcheck disable=SC2086 # SWIFT_EXTRA_ARGS is a word list on purpose
  if [[ -n "${SWIFT_TEST_LIST_FILE:-}" ]]; then
    cp "$SWIFT_TEST_LIST_FILE" "$list"
  else
    swift test list --skip-build ${SWIFT_EXTRA_ARGS:-} >"$list"
  fi
  local bad
  bad="$(grep -v -E '^[A-Za-z0-9_]+\.[A-Za-z0-9_]+/[A-Za-z0-9_]+$' "$list" || true)"
  [[ -z "$bad" ]] || die "Test IDs this script cannot follow (only XCTest's Module.Class/method): $(echo "$bad" | head -3 | tr '\n' ' ')"
  [[ -s "$list" ]] || die "swift test list printed no tests."
  local total
  total="$(wc -l <"$list" | tr -d ' ')"

  check_partition "$list"
  if [[ "$shard" == selected ]]; then
    local word words
    read -r -a words <<<"$SELECTED_TESTS"
    for word in "${words[@]}"; do
      if [[ "$word" == *.\* ]]; then
        grep -q -E "^${word%.\*}\\." "$list" || die "Module ${word%.\*} has no tests."
      else
        grep -q -E "\\.$word/" "$list" || die "$word has no tests: the class was not found (renamed, or not an XCTestCase)."
      fi
    done
  fi

  local expected="$WORK/expected.txt"
  select_ids "$shard" "$list" | to_xctest_names | sort >"$expected"
  local expected_count
  expected_count="$(wc -l <"$expected" | tr -d ' ')"
  [[ "$expected_count" -gt 0 ]] || die "Shard $shard selects no tests."
  echo "Shard $shard: $expected_count of $total tests in the package."

  local batches="$WORK/batches.txt" classes batch_rc started rc=0 workers parallel=()
  test_workers
  workers="$WORKERS"
  ((workers == 1)) || parallel=(--parallel --num-workers "$workers" --verbose)
  batch_classes "$shard" "$list" >"$batches"
  echo "Shard $shard: $(wc -l <"$batches" | tr -d ' ') swift test runs$( ((workers == 1)) || echo ", each on $workers workers")."
  : >"$log"
  started="$(date +%s)"
  local batch_log="$WORK/batch.log" watcher=""
  : >"$batch_log"
  if ((workers > 1)); then
    WATCH_EXPECTED="$expected" watchdog "$shard" "$log" "$batch_log" &
  else
    watchdog "$shard" "$log" "$batch_log" &
  fi
  watcher=$!
  # A failed batch does not stop the others; the shard fails after them.
  # A batch whose swift test was killed by a signal before any test started
  # runs once more (decision 329): no test result is thrown away. Once a test
  # has started, a crash may be the test's own and fails the shard.
  local attempt
  while IFS= read -r -u 3 classes; do
    for attempt in 1 2; do
      batch_rc=0
      local guard=""
      if ((workers == 1)); then
        : >"$batch_log"
        test_guard "$batch_log" &
        guard=$!
      fi
      # shellcheck disable=SC2086
      SWIFT_BACKTRACE="${SWIFT_BACKTRACE:-enable=yes,threads=all,registers=none,images=none}" \
        line_buffered swift test --skip-build ${SWIFT_EXTRA_ARGS:-} ${parallel[@]+"${parallel[@]}"} --filter "$(pattern_for "$classes")" 2>&1 | tee "$batch_log" || batch_rc=${PIPESTATUS[0]}
      if [[ -n "$guard" ]]; then
        kill "$guard" 2>/dev/null || true
        wait "$guard" 2>/dev/null || true
      fi
      cat "$batch_log" >>"$log"
      if ((attempt == 1)) && killed_by_signal "$batch_rc" && ! grep -q -E "Test Case '.*' started" "$batch_log"; then
        echo "::warning::swift test was killed by signal $((batch_rc - 128)) (exit code $batch_rc) before any test started: the tool crashed. Running this batch once more."
        continue
      fi
      break
    done
    [[ "$batch_rc" -eq 0 ]] || rc=$batch_rc
  done 3<"$batches"
  local seconds=$(($(date +%s) - started))
  kill "$watcher" 2>/dev/null || true
  wait "$watcher" 2>/dev/null || true

  local executed="$WORK/executed.txt"
  # Not anchored to the start of the line: a test's own print that has no
  # line end yet when XCTest writes its line glues the two (PR #1904's run
  # 42258969164 lost HighSpeedDemoTests.testZuoyingsDepotHasItsOwnTrack so).
  sed -n -E "s/^.*Test Case '([^']+)' started.*/\\1/p" "$log" | sort >"$executed"
  local executed_count failed_count
  executed_count="$(wc -l <"$executed" | tr -d ' ')"
  failed_count="$(grep -c -E "Test Case '.*' failed" "$log" || true)"

  echo "::group::Coverage check for shard $shard"
  echo "selected $expected_count, executed $executed_count, failed $failed_count, swift test exit code $rc, ${seconds}s"
  local problems=0
  if ! diff "$expected" "$executed" >"$WORK/diff.txt"; then
    echo "The tests that ran are not the tests the shard selects (< missing, > unexpected):"
    head -40 "$WORK/diff.txt"
    problems=1
  fi
  echo "Slowest classes:"
  # awk, not head: head stops reading after five lines, and sort, still
  # writing a long list (rest's), dies of SIGPIPE, which pipefail turns into
  # a failed shard whose tests all passed.
  sed -n -E "s/^Test Case '([^.']+)\\.[^']*' passed \\(([0-9.]+) seconds\\)/\\2 \\1/p" "$log" |
    awk '{ t[$2] += $1 } END { for (c in t) printf "%8.1fs  %s\n", t[c], c }' | sort -rn | awk 'NR <= 5'
  echo "::endgroup::"
  class_seconds "$log" >"$WORK/class-seconds.txt"

  if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    {
      echo "### Shard \`$shard\`"
      echo "- selected **$expected_count** of $total tests; executed **$executed_count**; failed **$failed_count**; ${seconds}s"
      if [[ "$shard" == selected ]]; then
        echo "- tests: $SELECTED_TESTS"
      elif [[ "$shard" != rest && "$shard" != rest-* && "$shard" != all ]]; then
        echo "- classes: $(classes_of "$shard")"
      fi
    } >>"$GITHUB_STEP_SUMMARY"
  fi

  time_warnings "$shard" "$WORK/class-seconds.txt"

  [[ "$rc" -eq 0 ]] || die "swift test failed in shard $shard (exit code $rc)."
  [[ "$failed_count" -eq 0 ]] || die "$failed_count tests failed in shard $shard."
  [[ "$problems" -eq 0 ]] || die "Shard $shard did not run exactly the tests it selects."
  echo "Shard $shard: all $executed_count selected tests ran and passed."
}

# true when a changed path can change what the package builds or tests.
relevant_paths() {
  local path
  while IFS= read -r path; do
    case "$path" in
      # Android-only C JNI glue (Package.swift links GameCoreJNI only for
      # `.when(platforms: [.android])`; android-probe.yml compiles and checks
      # it, while Linux Swift CI does not).
      Sources/GameCoreJNI/*) ;;
      Package.swift | Package.resolved | Sources/* | Tests/* | GoldenScenarios/* | SaveFixtures/* | ReplayFixtures/*) echo true; return ;;
      # The package's tests read the app's bundled data (the real-world
      # grids, the railways and their timetables, the licences).
      RailwayGameApp/Resources/*) echo true; return ;;
      # The app's own code, shaders and project (decision 1269): source scans
      # among the GamePresentation tests read them as text; the plan says
      # which (none when no test does).
      RailwayGameApp/*) echo true; return ;;
      .github/workflows/ci.yml | .github/scripts/swift-shards.sh | .github/scripts/swift-shards-selftest.sh) echo true; return ;;
      # A tool's file a test reads (the tourism catalogue, the railways'
      # OSM exceptions).
      tools/*) if grep -rqF -- "$path" Tests 2>/dev/null; then echo true; return; fi ;;
    esac
  done
  echo false
}

# true when a changed path is one tools/golden-checks/doc_numbers.py reads
# (decision 830): the docs it compares (OVERVIEW, ARCHITECTURE, the
# decision files), the save version and golden schema it reads from the
# code, the fixture directories it counts, and the tool itself. ci.yml then
# runs `doc_numbers.py --check`, and the gate is red when it fails; on
# 2026-11-17 decision 826's file (three `### N.` headings) reached main
# because nothing ran it. Keep this list beside the tool's constants
# (OVERVIEW, ARCHITECTURE, DECISIONS, SAVED_GAME, GOLDEN_SCENARIO).
doc_paths() {
  local path
  while IFS= read -r path; do
    case "$path" in
      docs/* | tools/golden-checks/doc_numbers.py) echo true; return ;;
      Sources/GameCore/World/SavedGame.swift | Tests/GameCoreTests/GoldenScenario.swift) echo true; return ;;
      SaveFixtures/* | GoldenScenarios/* | ReplayFixtures/*) echo true; return ;;
    esac
  done
  echo false
}

# The commit a push to main is compared with: the head of the newest
# successful push run of ci.yml on main, when it is an ancestor of HEAD.
# Pushes to main share one concurrency group in ci.yml, so a run that waits
# is replaced by a newer one and its commit never gets a run of its own;
# comparing with the commit main was at before the push would then miss what
# the replaced commits changed. Comparing with the last success also keeps
# testing after a red run: a later commit that changes only docs does not
# turn main green over an untested change. Prints nothing (and a warning on
# stderr) when no such commit can be found, so the caller tests everything.
# Needs `gh` with a token that can read Actions (GH_TOKEN) and GITHUB_REPOSITORY.
push_base() {
  local head runs sha
  head="$(git rev-parse HEAD)" || { echo "::warning::Cannot read HEAD." >&2; return 0; }
  if [[ -z "${GITHUB_REPOSITORY:-}" ]]; then
    echo "::warning::GITHUB_REPOSITORY is not set; cannot look up the last successful run." >&2
    return 0
  fi
  if ! runs="$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/ci.yml/runs?branch=main&event=push&status=success&per_page=20" \
    --jq '.workflow_runs[].head_sha')"; then
    echo "::warning::Could not list the successful push runs of ci.yml." >&2
    return 0
  fi
  # A successful run of this very commit (a re-run) is no base for it.
  sha="$(grep -v -x -F "$head" <<<"$runs" | head -n 1 || true)"
  if [[ ! "$sha" =~ ^[0-9a-f]{40}$ ]]; then
    echo "::warning::No successful push run of ci.yml on main found." >&2
    return 0
  fi
  if ! git cat-file -e "$sha^{commit}" 2>/dev/null &&
    ! git fetch --no-tags --filter=blob:none origin "$sha" >&2; then
    echo "::warning::Cannot fetch $sha, the head of the last successful push run." >&2
    return 0
  fi
  if ! git merge-base --is-ancestor "$sha" "$head"; then
    echo "::warning::$sha, the head of the last successful push run, is not an ancestor of $head." >&2
    return 0
  fi
  echo "$sha"
}

# ---------------------------------------------------------------------------
# Pull request tiers (decision 185), which a push to main uses too (decision
# 413). A manual run and the nightly run test everything; a pull request and
# a push run what their changed files can affect:
#
#   full          every shard. Anything GameCore is built from or tested
#                 with: Sources/GameCore, Package.swift and Package.resolved,
#                 the CI scripts and ci.yml, any other Sources/ or Tests/
#                 directory, a deleted or renamed test file, and a GameCore
#                 test file that other test files use (single_owner_classes).
#   presentation  every GamePresentation test, both modules of them
#                 (PRESENTATION_MODULES): Sources/GamePresentation,
#                 Tests/GamePresentationTests,
#                 Tests/GamePresentationStandaloneTests, and
#                 RailwayGameApp/Resources (the app's bundled data, which
#                 only those tests read). No GameCore test can see
#                 GamePresentation.
#   fixtures      the test classes that read GoldenScenarios/, SaveFixtures/
#                 or ReplayFixtures/ (fixture_readers), for a change there.
#                 A file of the app outside RailwayGameApp/Resources (its
#                 Swift code, the Metal shaders, the Xcode project;
#                 decision 1269) selects only the GamePresentation test
#                 classes that read it as text (app_plans).
#   tests-only    the XCTestCase classes a changed GameCore test file
#                 declares, when no other test file uses it.
#   none          nothing the package builds or tests (docs, tools, other
#                 workflows, an app file no test reads): the Swift jobs are
#                 skipped.
#
# A pull request's tier is its largest file's. Below full, the tests of every
# file are run together (the union), so a pull request that changes
# GamePresentation and adds a GameCore test runs both; nothing a changed file
# selects is dropped. A pull request labelled `full-ci` runs everything
# (ci.yml reads the label).
#
# The test files are read as text, not compiled: a top-level declaration is
# one that starts in column 0, the style of every test file here. Anything
# the reading cannot follow counts as shared, which means full.
#
# affected (decision 1012, pull requests only): below that broad tier, a pull
# request runs only the test classes its changed files can reach by name
# (affected-tests.py: the tests that use a changed file's declarations,
# followed through test helpers), plus a smoke list of the core (golden
# scenarios, saves, replays, the state machine, every start, the real data,
# the short timetable checkup). It is taken only when every changed file can
# be followed (a source file of GamePresentation, a test file, bundled data
# a Swift file names by path), the broad tier is not full (decision 1012's
# later note: GameCore, the package and the CI scripts run every shard on
# their pull request too) and the selection weighs at most half the broad
# tier's; otherwise the broad tier runs as before. Its jobs
# are `selected` parts of AFFECTED_PART_SECONDS each, at most
# PRESENTATION_PARTS. A push to main and the nightly and manual runs never
# take it, so the broad tier on main catches what the names missed.

TIERS=(none tests-only fixtures presentation full)

# GamePresentation's test modules, two since decision 1967: on Linux SwiftPM
# writes one test_entry_point.swift for each test target, and type-checking
# the one of 1,568 classes took 14 to 16 GB, all a runner has. Every rule
# below takes the two together. affected-tests.py names them too.
PRESENTATION_MODULES=(GamePresentationStandaloneTests GamePresentationTests)
PRESENTATION_TESTS="${PRESENTATION_MODULES[*]/%/.*}"

tier_rank() {
  local i
  for i in "${!TIERS[@]}"; do
    [[ "${TIERS[$i]}" == "$1" ]] && { echo "$i"; return; }
  done
  die "Unknown tier '$1'."
}

# A Swift file's lines without comments (a `//` line, a `*` line of a block
# comment, a ` // ` comment at the end of a line), so that a name in a
# comment is not a use.
code_lines() {
  if [[ -n "${CODE_CACHE:-}" && -f "$CODE_CACHE/$1" ]]; then
    cat "$CODE_CACHE/$1"
  else
    grep -v -E '^[[:space:]]*(//|/\*|\*)' "$1" | sed -E 's#[[:space:]]//.*$##' || true
  fi
}

# Every test file's code_lines, once, under $CODE_CACHE (the same paths).
CODE_CACHE=""
code_cache() {
  [[ -z "$CODE_CACHE" ]] || return 0
  [[ -n "$WORK" ]] || WORK="$(mktemp -d)"
  local file
  mkdir -p "$WORK/code"
  for file in Tests/*/*.swift; do
    [[ -f "$file" ]] || continue
    mkdir -p "$WORK/code/${file%/*}"
    code_lines "$file" >"$WORK/code/$file"
  done
  CODE_CACHE="$WORK/code"
}

# What a test file declares at the top level, one per line:
#   test <Class>   an XCTestCase subclass
#   name <Name>    a type, function or constant, or a member of an extension
#                  of a type from elsewhere, that another file could use by
#                  name
#   opaque         something whose uses cannot be found by a name: a class
#                  that is not directly an XCTestCase (it may be a test), an
#                  init, subscript, operator or conformance added to a type
#                  from elsewhere, or a line this reading does not know
# private and fileprivate declarations (and private extensions) are the
# file's own and are not listed; neither is an extension of a type the file
# declares, whose uses name that type.
swift_declarations() {
  code_lines "$1" | awk '
    function strip_attributes(s) {
      while (s ~ /^@[A-Za-z_]+(\([^)]*\))?[ \t]+/) sub(/^@[A-Za-z_]+(\([^)]*\))?[ \t]+/, "", s)
      return s
    }
    function identifier(s) { match(s, /^[A-Za-z_][A-Za-z0-9_]*/); return substr(s, RSTART, RLENGTH) }
    function top(s) {
      s = strip_attributes(s)
      sub(/^((public|internal|open|final|nonisolated|private|fileprivate)[ \t]+)*/, "", s)
      return s
    }
    { line[NR] = $0 }
    END {
      for (i = 1; i <= NR; i++) {
        if (line[i] !~ /^[A-Za-z@]/) continue
        s = top(line[i])
        if (match(s, /^(struct|enum|class|actor|protocol|typealias)[ \t]+/)) own[identifier(substr(s, RLENGTH + 1))] = 1
      }
      extension = 0
      for (i = 1; i <= NR; i++) {
        l = line[i]
        if (l ~ /^[A-Za-z@#]/) {
          extension = 0
          s = strip_attributes(l)
          if (s ~ /^@[A-Za-z_]+(\([^)]*\))?[ \t]*$/ || s ~ /^#/) continue   # an attribute line, #if
          if (s ~ /^(@testable[ \t]+)?import[ \t]/) continue
          if (s ~ /^(private|fileprivate)[ \t]/) continue
          sub(/^((public|internal|open|final|nonisolated)[ \t]+)*/, "", s)
          if (s ~ /^class[ \t]/) {
            sub(/^class[ \t]+/, "", s)
            name = identifier(s)
            if (name != "" && substr(s, length(name) + 1) ~ /^[ \t]*:[ \t]*XCTestCase([ \t{,]|$)/) print "test " name
            else print "opaque"
            continue
          }
          if (s ~ /^extension[ \t]/) {
            sub(/^extension[ \t]+/, "", s)
            name = identifier(s)
            if (name in own) continue
            if (substr(s, length(name) + 1) ~ /^[ \t]*:/) print "opaque"   # a conformance is used without a name
            extension = 1
            continue
          }
          if (match(s, /^(struct|enum|actor|protocol|typealias|func|let|var)[ \t]+/)) {
            name = identifier(substr(s, RLENGTH + 1))
            print (name == "" ? "opaque" : "name " name)
            continue
          }
          print "opaque"
          continue
        }
        if (extension && l ~ /^    [A-Za-z@]/) {
          s = strip_attributes(substr(l, 5))
          if (s ~ /^@[A-Za-z_]+(\([^)]*\))?[ \t]*$/) continue
          if (s ~ /^(private|fileprivate)[ \t]/) continue
          sub(/^((public|internal|static|class|mutating|nonmutating|override|nonisolated|final|convenience|required|lazy)[ \t]+)*/, "", s)
          if (s ~ /^(init|subscript)([ \t(<?!]|$)/) { print "opaque"; continue }
          if (match(s, /^(func|var|let|case|struct|enum|class|typealias)[ \t]+/)) {
            name = identifier(substr(s, RLENGTH + 1))
            print (name == "" ? "opaque" : "name " name)   # an operator has no identifier
          }
        }
      }
    }
  '
}

# The names test file $1 declares that another file could use: its test
# classes (a static generator another campaign calls) and its other
# declarations. Fails if one cannot be followed by name.
usable_names() {
  local declarations
  declarations="$(swift_declarations "$1")"
  ! grep -q -x opaque <<<"$declarations" || return 1
  sed -n -E 's/^(test|name) //p' <<<"$declarations" | sort -u
}

# The other test files of $1's module whose code names one of names $2 (one
# per line).
users_of() {
  local file="$1" names="$2" other
  [[ -n "$names" ]] || return 0
  code_cache
  grep -l -w -F -f <(printf '%s\n' "$names") "$CODE_CACHE/${file%/*}"/*.swift 2>/dev/null |
    while IFS= read -r other; do
      other="${other#"$CODE_CACHE/"}"
      [[ "$other" == "$file" ]] || echo "$other"
    done
}

# The test classes of test file $1 if no other file can use what it
# declares; fails otherwise (a helper, or a class another file calls).
single_owner_classes() {
  local file="$1" names tests
  names="$(usable_names "$file")" || return 1
  tests="$(swift_declarations "$file" | sed -n 's/^test //p')"
  [[ -n "$tests" ]] || return 1
  [[ -z "$(users_of "$file" "$names")" ]] || return 1
  # One line, the names split on whitespace.
  # shellcheck disable=SC2086
  echo $tests
}

# The top-level declarations of the test files in directory $1 whose code
# mentions token $2 (a whole word, or with $3 = text, any text), one per line
# as "<file>|<declaration>", the declaration as swift_declarations prints it;
# a mention inside an extension of a type from elsewhere is `opaque` (which
# of its members uses it is not followed). Reads code_cache.
containers_of() {
  local dir="$1" token="$2" mode="${3:-word}"
  # The awk program is in single quotes: its $ are awk's, not the shell's.
  # shellcheck disable=SC2016
  grep -l -F -e "$token" "$CODE_CACHE/$dir"/*.swift 2>/dev/null | xargs -r awk -v token="$token" -v mode="$mode" -v cache="$CODE_CACHE/" '
    function strip_attributes(s) {
      while (s ~ /^@[A-Za-z_]+(\([^)]*\))?[ \t]+/) sub(/^@[A-Za-z_]+(\([^)]*\))?[ \t]+/, "", s)
      return s
    }
    function identifier(s) { match(s, /^[A-Za-z_][A-Za-z0-9_]*/); return substr(s, RSTART, RLENGTH) }
    function mentions(l,   at, before, after) {
      if (mode == "text") return index(l, token) > 0
      while ((at = index(l, token)) > 0) {
        before = at == 1 ? "" : substr(l, at - 1, 1)
        after = substr(l, at + length(token), 1)
        if (before !~ /[A-Za-z0-9_]/ && after !~ /[A-Za-z0-9_]/) return 1
        l = substr(l, at + length(token))
      }
      return 0
    }
    function file_done(   i, l, s, rest, name, current, n) {
      split("", own); split("", printed)
      for (i = 1; i <= count; i++) {
        if (line[i] !~ /^[A-Za-z@]/) continue
        s = strip_attributes(line[i])
        sub(/^((public|internal|open|final|nonisolated|private|fileprivate)[ \t]+)*/, "", s)
        if (match(s, /^(struct|enum|class|actor|protocol|typealias)[ \t]+/)) own[identifier(substr(s, RLENGTH + 1))] = 1
      }
      n = substr(file, length(cache) + 1)
      current = ""
      for (i = 1; i <= count; i++) {
        l = line[i]
        if (l ~ /^[A-Za-z@]/) {
          s = strip_attributes(l)
          if (s !~ /^@[A-Za-z_]+(\([^)]*\))?[ \t]*$/ && s !~ /^(@testable[ \t]+)?import[ \t]/) {
            sub(/^((public|internal|open|final|nonisolated|private|fileprivate)[ \t]+)*/, "", s)
            current = "opaque"
            if (match(s, /^class[ \t]+/)) {
              rest = substr(s, RLENGTH + 1); name = identifier(rest)
              if (name != "") current = (substr(rest, length(name) + 1) ~ /^[ \t]*:[ \t]*XCTestCase([ \t{,]|$)/ ? "test " : "name ") name
            } else if (match(s, /^extension[ \t]+/)) {
              name = identifier(substr(s, RLENGTH + 1))
              if (name in own) current = "name " name
            } else if (match(s, /^(struct|enum|actor|protocol|typealias|func|let|var)[ \t]+/)) {
              name = identifier(substr(s, RLENGTH + 1))
              if (name != "") current = "name " name
            }
          }
        }
        if (current != "" && mentions(l) && !(current in printed)) { printed[current] = 1; print n "|" current }
      }
    }
    FNR == 1 && NR > 1 { file_done() }
    FNR == 1 { file = FILENAME; count = 0 }
    { line[++count] = $0 }
    END { if (NR > 0) file_done() }
  '
}

# The test classes that can read fixture directory $1 (GoldenScenarios,
# SaveFixtures or ReplayFixtures): those whose code names it, and those that
# use, by name, a declaration that names it or uses one that does, and so on
# (a loader such as GoldenScenarioFixtures, a `SavedGameTests.fixtures`
# another class reads through). Followed at the granularity of top-level
# declarations, within each test module. Fails if a mention is somewhere
# this cannot follow.
fixture_readers() {
  local dir="$1" file module entry kind name
  local -a queue=() classes=()
  local seen=" "
  code_cache
  for module in Tests/*/; do
    module="${module%/}"
    while IFS= read -r entry; do
      [[ -n "$entry" ]] || continue
      queue+=("$module|${entry#*|}")
    done < <(containers_of "$module" "$dir" text)
  done
  local i=0
  while [[ $i -lt ${#queue[@]} ]]; do
    entry="${queue[$i]}"
    i=$((i + 1))
    module="${entry%%|*}"
    entry="${entry#*|}"
    [[ "$entry" != opaque ]] || return 1
    kind="${entry%% *}"
    name="${entry#* }"
    [[ "$seen" != *" $module:$name "* ]] || continue
    seen+="$module:$name "
    [[ "$kind" != test ]] || classes+=("$name")
    while IFS= read -r entry; do
      [[ -n "$entry" ]] || continue
      queue+=("$module|${entry#*|}")
    done < <(containers_of "$module" "$name")
  done
  printf '%s\n' "${classes[@]}" | sort -u | tr '\n' ' ' | sed 's/ $//'
}

# The tier of one changed path, and the tests it selects below full:
# prints "<tier>[ <test>...]".
path_plan() {
  local path="$1" classes dir readers
  case "$path" in
    Package.swift | Package.resolved | Sources/GameCore/* | .github/scripts/* | .github/workflows/ci.yml)
      echo full ;;
    Sources/GamePresentation/* | Sources/Map3DMeshData/* | Tests/GamePresentationTests/* | Tests/GamePresentationStandaloneTests/*)
      echo "presentation $PRESENTATION_TESTS" ;;
    RailwayGameApp/Resources/*)
      # Only the GamePresentation tests read the app's bundled data; if a
      # GameCore test ever does, this is full.
      if grep -l -F 'RailwayGameApp' Tests/GameCoreTests/*.swift 2>/dev/null | while read -r f; do code_lines "$f"; done | grep -q -F 'RailwayGameApp'; then
        echo full
      else
        echo "presentation $PRESENTATION_TESTS"
      fi ;;
    RailwayGameApp/*)
      # The app's code, shaders and project (decision 1269): the test
      # classes that read it as text, as app_plans found them; every
      # GamePresentation test when that could not be worked out.
      echo "${APP_PLANS[$path]:-presentation $PRESENTATION_TESTS}" ;;
    GoldenScenarios/* | SaveFixtures/* | ReplayFixtures/*)
      dir="${path%%/*}"
      if [[ -z "${FIXTURE_PLANS[$dir]:-}" ]]; then
        if classes="$(fixture_readers "$dir")" && [[ -n "$classes" ]]; then
          FIXTURE_PLANS[$dir]="fixtures $classes"
        else
          FIXTURE_PLANS[$dir]=full
        fi
      fi
      echo "${FIXTURE_PLANS[$dir]}" ;;
    Tests/GameCoreTests/*.swift)
      if [[ -f "$path" ]] && classes="$(single_owner_classes "$path")"; then
        echo "tests-only $classes"
      else
        echo full
      fi ;;
    Sources/GameCoreJNI/*)
      echo none ;;
    Sources/* | Tests/*)
      echo full ;;
    tools/*)
      # Most of tools/ is only run by hand, but a test may read a tool's
      # file (TourismSessionTests the tourism catalogue, RealRailwaysTests
      # the railways' OSM exceptions): those tests' module then runs.
      readers="$(grep -rlF -- "$path" Tests 2>/dev/null || true)"
      if grep -qvE '^(Tests/GamePresentation(Standalone)?Tests/|$)' <<<"$readers"; then
        echo full
      elif [[ -n "$readers" ]]; then
        echo "presentation $PRESENTATION_TESTS"
      else
        echo none
      fi ;;
    *)
      echo none ;;
  esac
}

# A pull request's plan from its changed files on stdin, read in the
# repository root:
#   tier=<tier>
#   tests=<what `selected` runs (SELECTED_TESTS); empty for full and none>
#   parts=<how many jobs share it (SELECTED_PART)>
# with one line per file on stderr: its tier and why.
declare -A FIXTURE_PLANS=()
declare -A APP_PLANS=()
# The plans of the app's own files on stdin (decision 1269; #3276 changed
# only RailwayGameApp/Views and skipped every Linux test, and main turned red
# on two source scans): affected-tests.py --app-plans reads the test files
# once for all of them, the same way it finds a narrowed pull request's path
# readers. Leaves APP_PLANS empty when it fails, so path_plan falls back to
# every GamePresentation test.
app_plans() {
  local out path line
  out="$(python3 -I "$(dirname "${BASH_SOURCE[0]}")/affected-tests.py" --app-plans)" || {
    echo "::warning::Could not find the tests that read the app's files; every GamePresentation test runs for them." >&2
    return 0
  }
  while IFS=$'\t' read -r path line; do
    if [[ -n "$path" && "$line" =~ ^(none|full|presentation\ [A-Za-z0-9_.*\ ]+)$ ]]; then
      APP_PLANS["$path"]="$line"
    fi
  done <<<"$out"
}

# CIOPT-31 (2026-12-10): raised from 12 to 20 after total GamePresentation
# weight grew past 23,800 s (~33 min/shard at 12 parts, hitting the 30-min cap
# on 48526550549 / 48536231079); 20 parts keeps every shard around 1,200 s.
# Decision 2355 (CIOPT-50, 2026-12-28): 24. In the ten runs of 20 parts since
# decision 2307, 69 of 200 jobs took over 30 minutes, the longest 45.9. With
# every weight up to date 20 parts are still 1,279-1,409 s of tests each on a
# median runner; 24 are 1,039-1,170.
PRESENTATION_PARTS=24
pr_plan() {
  local path line tier rank best=0 tests="" edited="" plans files app
  code_cache
  plans="$WORK/plans.txt"
  files="$(cat)"
  app="$(grep -E '^RailwayGameApp/' <<<"$files" | grep -v -E '^RailwayGameApp/Resources/' || true)"
  [[ -z "$app" ]] || app_plans <<<"$app"
  while IFS= read -r path; do
    [[ -n "$path" ]] || continue
    path_plan "$path" >"$plans"
    line="$(cat "$plans")"
    tier="${line%% *}"
    echo "  $path: $line" >&2
    rank="$(tier_rank "$tier")"
    [[ "$rank" -le "$best" ]] || best="$rank"
    [[ "$line" != *" "* ]] || tests+=" ${line#* }"
    [[ "$tier" != tests-only ]] || edited+=" ${line#* }"
  done <<<"$files"
  tier="${TIERS[$best]}"
  local parts=1
  if [[ "$tier" == full || "$tier" == none ]]; then
    tests=""
  else
    tests="$(tr ' ' '\n' <<<"$tests" | sed '/^$/d' | sort -u | tr '\n' ' ' | sed 's/ $//')"
    # All the GamePresentation tests take longer than the rest of a partial
    # tier (452 s of tests locally on 2026-10-12, up to about 1.8 times that
    # on a slow runner, after a build of about 5 minutes); PRESENTATION_PARTS
    # jobs share them by the classes' weights (selected_part). They grew from
    # 1,169 s on 2026-10-14 to about 2,450 s on 2026-10-23, when three parts
    # of up to 947 s plus about 4.5 minutes of container and build reached
    # the job's 20 minutes; five parts are about 510 s each (about 13 minutes
    # a job). When a part nears 15 minutes again, add a part. Six since
    # 2026-10-29: the Sanying Line's two real days (decision 400, 10j-3,
    # weights 450 and 300) brought the five parts to about 854 each, and
    # pull request #1448's selected-4 took 18 minutes of tests and
    # selected-5 reached the job's 20 (run 40790641310); six are about 710.
    # Seven since 2026-10-30: #1515's six parts took 493 to 1,026 s of tests
    # (run of 738494a), its selected-3 19.5 minutes of the job's 20, with
    # the Danhai and Liujia classes added; seven are about 700.
    # Eight since 2026-11-01: main 7b09afa's selected-7 reached the 20 minutes
    # (run 41314182024) because DanhaiDepotTests (110 s, weight 11),
    # DemoSightsAndTransfersTests (146 s), HighSpeedDemoBatchTests (137 s) and
    # AnkengLineTests (76 s) were missing or far too light in CLASS_WEIGHTS;
    # with those and a few more refreshed the weights sum to about 6,600 s,
    # 940 s a part for seven and 825 for eight.
    # Ten since 2026-11-28 (CIOPT-19): the eight parts of main 5f2ffb4's
    # push run took 9.3 to 20.3 minutes of tests (112 minutes in all) and
    # #2851's first run up to 27 and a timeout, one class a part could not
    # hold aside; ten are about 670 s each on a fast runner.
    # Twelve since 2026-11-29 (CIOPT-20): the ten parts of main 2f1cc5c's
    # push run (46275781461) took 10.1 to 27.1 minutes of tests (160 in all,
    # 9,175 s of tests against 6,700 the day before: the classes 11-29
    # added, and the Kyushu and Sanyo Shinkansen's shared stations at 3.4
    # times their time), and da5fe1b's selected-1 28.2. Dealt by the
    # weights refreshed that day, ten parts are 14 to 17 minutes each at
    # that run's times and twelve 11 to 14.
    [[ " $tests " != *" GamePresentationTests.* "* ]] || parts="$PRESENTATION_PARTS"
    # An edited campaign file's class can take most of a job's 20 minutes
    # on its own (ServiceRepeatingPropertyTests 792 s of tests); two of
    # them, or one beside a part of the GamePresentation tests, would share
    # a job and reach the limit (ScheduledTrafficPropertyTests.swift
    # declares six campaigns, about 30 minutes of tests in one job). Those
    # run every shard, where each campaign has its own place. The fixtures'
    # readers are measured as they are (the golden scenarios' three
    # campaigns, about 370 s).
    local campaigns=0 class
    for class in $(all_campaign_classes); do
      [[ " $edited " != *" $class "* ]] || campaigns=$((campaigns + 1))
    done
    if [[ "$campaigns" -ge 2 || ( "$campaigns" -ge 1 && "$parts" -gt 1 ) ]]; then
      echo "  Edited campaign classes ($campaigns) would share a job: every shard runs." >&2
      tier=full
      tests=""
      parts=1
    fi
  fi
  echo "tier=$tier"
  echo "tests=$tests"
  echo "parts=$parts"
}

# A pull request's narrowed plan (decision 1012, CI-AFFECTED): the test
# classes its changed files (on stdin) reach and the smoke tests, read by
# affected-tests.py, which says why each class runs on stderr. $1 and $2 are
# the broad tier and its tests (pr_plan), which the narrowed selection must
# undercut by half. Prints tests=<classes> and parts=<jobs>, one part per
# AFFECTED_PART_SECONDS of CLASS_WEIGHTS (some 9 minutes of tests on a slow
# runner), at most PRESENTATION_PARTS; fails when the change cannot be
# narrowed, and the broad tier runs.
AFFECTED_PART_SECONDS=600
affected_plan() {
  local out weight parts
  out="$(BROAD_TIER="$1" BROAD_TESTS="$2" CLASS_WEIGHTS="$CLASS_WEIGHTS" CLASS_WEIGHT_PREFIXES="$CLASS_WEIGHT_PREFIXES" CLASS_WEIGHT_DEFAULT="$CLASS_WEIGHT_DEFAULT" \
    python3 -I "$(dirname "${BASH_SOURCE[0]}")/affected-tests.py")" || return 1
  weight="$(sed -n 's/^weight=//p' <<<"$out")"
  [[ "$weight" =~ ^[0-9]+$ ]] || return 1
  parts=$(((weight + AFFECTED_PART_SECONDS - 1) / AFFECTED_PART_SECONDS))
  ((parts >= 1)) || parts=1
  ((parts <= PRESENTATION_PARTS)) || parts="$PRESENTATION_PARTS"
  sed -n 's/^tests=/tests=/p' <<<"$out"
  echo "parts=$parts"
}

# What ci.yml's change detection decides, from the event and what it found:
#   EVENT    push, pull_request, workflow_dispatch or schedule
#   LISTED   true when the changed files (on stdin) could be listed
#   LABELS   the pull request's labels, separated by spaces or new lines
# Prints swift=<true|false>, tier=<tier>, matrix=<JSON> and docs=<true|false>
# for $GITHUB_OUTPUT (and the tests and tier on stderr). docs is true when a
# listed file is one doc_numbers.py reads (doc_paths, decision 830), and
# whenever the files are not listed (a manual run, the nightly run, a push
# whose base cannot be found). A pull request and a push to main run
# the tier of their listed files (decision 185 for pull requests, decision
# 413 for pushes: a push is compared with the last successful push run, so
# the files are everything since); a pull request labelled full-ci, a push
# whose files could not be listed, a manual run and the nightly run are full.
# NOTES_BASE (a pull request's base commit, HEAD the pull request merged
# into it) turns on the release-notes tier of decision 1017: when
# release-notes-only.py says only the release notes changed, the tier is
# `notes` and NOTES_TESTS alone run.
# Decision 2307: with the Japanese of those lines, so also the classes that
# read the whole translation tables (10 s more, most of it the currency scan);
# swift-shards-selftest.sh fails when one that does is not named here.
NOTES_TESTS="WhatsNewTests ReviewL19FixTests JapaneseGameTests JapaneseTutorialCoverageTests MoneyTextSourceTests PhotoDriveKansaiPolishTests TranslationTableTests"
ci_decide() {
  local files swift=true tier=full matrix plan tests parts k sep docs=true
  files="$(cat)"
  matrix="$("$0" matrix)"
  if [[ "${LISTED:-false}" == true ]]; then
    swift="$(relevant_paths <<<"$files")"
    docs="$(doc_paths <<<"$files")"
    if [[ "${EVENT:-}" == pull_request || "${EVENT:-}" == push ]]; then
      if [[ "${EVENT:-}" == pull_request && " $(tr '\n' ' ' <<<"${LABELS:-}") " == *" full-ci "* ]]; then
        echo "Label full-ci: every shard runs." >&2
        swift=true
      elif [[ "${EVENT:-}" == pull_request && -n "${NOTES_BASE:-}" ]] \
        && python3 -I "$(dirname "${BASH_SOURCE[0]}")/release-notes-only.py" --base "$NOTES_BASE" | grep -q -x 'notes=true'; then
        # Decision 1017: only the release notes changed (the entries of
        # WhatsNew.swift, WhatsNewNext's lines, their Japanese (decision
        # 2307), the What to Test text, docs):
        # the build still compiles them, and only the tests that read them
        # run.
        echo "Only the release notes changed (release-notes-only.py): $NOTES_TESTS." >&2
        tier=notes
        swift=true
        matrix="{\"include\":[{\"shard\":\"selected\",\"tests\":\"$NOTES_TESTS\",\"part\":\"1/1\"}]}"
      elif plan="$("$0" plan <<<"$files")"; then
        tier="$(sed -n 's/^tier=//p' <<<"$plan")"
        tests="$(sed -n 's/^tests=//p' <<<"$plan")"
        parts="$(sed -n 's/^parts=//p' <<<"$plan")"
        # A pull request runs only the tests its files reach and the smoke
        # tests, when that is at most half of its broad tier (decision 1012,
        # affected_plan); the push of main after the merge runs the broad
        # tier, and the nightly run everything. A full tier (GameCore, the
        # package, the CI scripts, a shared test file, two edited campaigns)
        # is never narrowed (decision 1012's later note, CIOPT-17 item 2):
        # a change there can move a deadlock or timetable campaign that no
        # name leads to, and it should turn its own pull request red, not
        # main after the merge.
        if [[ "${EVENT:-}" == pull_request && "$tier" == full ]]; then
          echo "Tier full: not narrowed (decision 1012's later note)." >&2
        elif [[ "${EVENT:-}" == pull_request && "$tier" != none ]] && narrow="$(affected_plan "$tier" "$tests" <<<"$files")"; then
          tier=affected
          tests="$(sed -n 's/^tests=//p' <<<"$narrow")"
          parts="$(sed -n 's/^parts=//p' <<<"$narrow")"
        fi
        case "$tier" in
          full) swift=true ;;
          none) swift=false ;;
          tests-only | fixtures | presentation | affected)
            swift=true
            [[ "$tests" =~ ^[A-Za-z0-9_.*\ ]+$ && "$parts" =~ ^[1-9][0-9]*$ ]] || die "Bad plan: tests '$tests', parts '$parts'."
            echo "Tests: $tests" >&2
            matrix='{"include":['
            sep=""
            for ((k = 1; k <= parts; k++)); do
              matrix+="$sep{\"shard\":\"selected$([[ "$parts" -eq 1 ]] || echo "-$k")\",\"tests\":\"$tests\",\"part\":\"$k/$parts\"}"
              sep=","
            done
            matrix+=']}' ;;
          *) die "Unknown tier '$tier' from plan." ;;
        esac
      else
        echo "::warning::Could not plan the tier; running every shard." >&2
        tier=full
        swift=true
      fi
    fi
  fi
  [[ "$swift" == true ]] || tier=none
  echo "swift=$swift"
  echo "tier=$tier"
  echo "matrix=$matrix"
  echo "docs=$docs"
}

# Has HEAD already passed every shard? Prints the URL of a successful ci.yml
# run of HEAD whose `rest` shard job (only the full tier has one) and a
# timetable checkup job (only the nightly and manual runs have them,
# decision 844) succeeded, or nothing. The nightly run (decision 413) is
# skipped when there is one: a manual run or an earlier nightly run of the
# same commit. A push run whose tier was full does not count (DEBUG-154,
# 2026-11-28): it has no timetable checkup, and the night of 11-28 skipped
# for one (main 025b147, run 46089136674), so 0.6.0 (154) had no full
# timetable checkup. Nothing (a warning on stderr) when the API fails,
# so the nightly run then tests everything.
# Needs `gh` with a token that can read Actions (GH_TOKEN) and GITHUB_REPOSITORY.
head_full_run() {
  local head runs id url jobs
  head="$(git rev-parse HEAD)" || { echo "::warning::Cannot read HEAD." >&2; return 0; }
  if [[ -z "${GITHUB_REPOSITORY:-}" ]]; then
    echo "::warning::GITHUB_REPOSITORY is not set; cannot look up the runs of HEAD." >&2
    return 0
  fi
  if ! runs="$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/ci.yml/runs?head_sha=$head&status=success&per_page=20" \
    --jq '.workflow_runs[] | "\(.id) \(.html_url)"')"; then
    echo "::warning::Could not list the successful ci.yml runs of $head." >&2
    return 0
  fi
  while read -r id url; do
    [[ "$id" =~ ^[0-9]+$ ]] || continue
    if ! jobs="$(gh api "repos/$GITHUB_REPOSITORY/actions/runs/$id/jobs?per_page=100" \
      --jq '.jobs[] | select(.conclusion == "success") | .name')"; then
      echo "::warning::Could not list the jobs of run $id." >&2
      continue
    fi
    # rest-1 since decision 620; rest before it (a full run of an older
    # commit).
    if grep -q -x -E "Swift 6\.4 \(Linux\) / rest(-1)?" <<<"$jobs" && grep -q "^Timetable checkup / " <<<"$jobs"; then
      echo "$url"
      return 0
    fi
  done <<<"$runs"
  echo "No successful full ci.yml run of $head." >&2
}

# The gate's verdict ("Swift CI (gate)", the check main's branch rule
# requires), from the jobs' results:
#   CHANGES       the change detection's result
#   SWIFT_NEEDED  its swift output
#   TIER          its tier output
#   SELFTEST      the shard script's self-test job's result (decision 563)
#   BUILD         the swift-build job's result (decision 411, shared build)
#   CURRENT       the test jobs' combined result (failure if any job failed,
#                 cancelled if any was cancelled, skipped if none ran)
#   DOCS_NEEDED   the detection's docs output (decision 830)
#   DOCS          the number check's result (doc_numbers.py --check)
# Passes only when the detection succeeded, the number check passed when it
# was needed (and skipped when not), and either the build and every test job
# of the tier succeeded or none was needed and none ran. The number check
# runs on a pull request that changes only docs too, where the Swift jobs
# skip, so the one required check is red when the numbers are wrong.
ci_gate() {
  echo "changes: ${CHANGES:-}; Swift needed: ${SWIFT_NEEDED:-}; tier: ${TIER:-}; self-test: ${SELFTEST:-}; build: ${BUILD:-}; Swift 6.4: ${CURRENT:-}; numbers needed: ${DOCS_NEEDED:-}; numbers: ${DOCS:-}"
  [[ "${CHANGES:-}" == success ]] || die "The change detection did not succeed (${CHANGES:-no result})."
  if [[ "${DOCS_NEEDED:-}" == true ]]; then
    [[ "${DOCS:-}" == success ]] || die "The number check (doc_numbers.py --check) did not succeed (${DOCS:-no result}): see its job's log."
    echo "The number check (doc_numbers.py --check) passed."
  elif [[ "${DOCS_NEEDED:-}" == false ]]; then
    [[ "${DOCS:-}" == skipped ]] || die "The number check was not needed but did not skip (${DOCS:-no result})."
  else
    die "The change detection said neither that the number check is needed nor that it is not ('${DOCS_NEEDED:-}')."
  fi
  if [[ "${SWIFT_NEEDED:-}" == true ]]; then
    [[ "${SELFTEST:-}" == success ]] || die "The shard script's self-test did not succeed (${SELFTEST:-no result})."
    [[ "${BUILD:-}" == success ]] || die "The Swift build did not succeed (${BUILD:-no result}); the test jobs need it."
    [[ "${CURRENT:-}" == success ]] || die "A Swift job of tier ${TIER:-?} did not succeed (Swift 6.4: ${CURRENT:-no result})."
    echo "The build and every Swift 6.4 job of tier ${TIER:-?} passed."
  elif [[ "${SWIFT_NEEDED:-}" == false ]]; then
    [[ "${SELFTEST:-}" == skipped ]] || die "The Swift jobs were not needed but the self-test did not skip (${SELFTEST:-no result})."
    [[ "${BUILD:-}" == skipped ]] || die "The Swift jobs were not needed but the build did not skip (${BUILD:-no result})."
    [[ "${CURRENT:-}" == skipped ]] || die "The Swift jobs were not needed but did not skip (Swift 6.4: ${CURRENT:-no result})."
    echo "No file that can change the Swift package changed; the Swift jobs were skipped."
  else
    die "The change detection said neither that the Swift jobs are needed nor that they are not ('${SWIFT_NEEDED:-}')."
  fi
}

# A pull request's gate also waits for ios-build.yml on the same commit
# (decision 265). main's branch rule requires only "Swift CI (gate)", so
# without this a pull request set to merge automatically, or merged by hand
# as soon as the gate turned green, went into main before its Xcode build
# and UI tests had finished: on 2026-10-16 #746 merged six minutes before
# its iOS run failed (RealWorldMapUITests), and #753 three minutes after it
# opened. Passes when the newest pull request run of ios-build.yml for
# HEAD_SHA passed or skipped, or when there is none (a change the app cannot
# see: that workflow's paths-ignore). The two runs start from the same
# event, so one that is coming is already listed; an empty list is looked
# at once more after a poll before it counts as none. A run by hand
# (workflow_dispatch) is not the pull request's. Waits while the run is
# queued or running (ci.yml's timeout bounds it); a run that failed, was
# cancelled or did not start fails the gate. The API failing IOS_GATE_TRIES
# times in a row fails it too: green must mean the iOS run was seen.
ios_gate() {
  local poll="${IOS_GATE_POLL_SECONDS:-30}" tries="${IOS_GATE_TRIES:-10}"
  local errors=0 empty=0 run status conclusion url
  [[ -n "${GITHUB_REPOSITORY:-}" ]] || die "GITHUB_REPOSITORY is not set."
  [[ "${HEAD_SHA:-}" =~ ^[0-9a-f]{40}$ ]] || die "HEAD_SHA is not a commit ('${HEAD_SHA:-}')."
  while true; do
    if ! run="$(gh api "repos/$GITHUB_REPOSITORY/actions/workflows/ios-build.yml/runs?head_sha=$HEAD_SHA&event=pull_request&per_page=20" \
      --jq '[.workflow_runs[]] | sort_by(.run_number) | last // empty | "\(.status) \(.conclusion // "-") \(.html_url)"')"; then
      errors=$((errors + 1))
      (( errors < tries )) || die "Could not list the iOS App Build runs of $HEAD_SHA ($errors tries)."
      echo "::warning::Could not list the iOS App Build runs; trying again in $poll s."
      sleep "$poll"
      continue
    fi
    errors=0
    if [[ -z "$run" ]]; then
      if (( empty == 0 )); then
        empty=1
        sleep "$poll"
        continue
      fi
      echo "No iOS App Build run for $HEAD_SHA: the change is one the app cannot see."
      return 0
    fi
    read -r status conclusion url <<<"$run"
    if [[ "$status" != completed ]]; then
      echo "iOS App Build is $status ($url); looking again in $poll s."
      sleep "$poll"
      continue
    fi
    case "$conclusion" in
      success | skipped)
        echo "iOS App Build passed ($conclusion): $url"
        return 0
        ;;
      cancelled)
        # A gate already waiting here when a newer push cancelled the run
        # cannot be skipped any more (decision 329): say why it is red.
        if [[ -n "${PR:-}" ]] && superseded 2>/dev/null | grep -q -x 'superseded=true'; then
          die "iOS App Build was cancelled because a newer push replaced this commit of pull request #$PR: not a test failure; the newer commit's run gives the verdict ($url)."
        fi
        die "iOS App Build did not pass ($conclusion): $url. After a re-run of it passes, re-run this gate (Re-run failed jobs)."
        ;;
      *)
        die "iOS App Build did not pass ($conclusion): $url. After a re-run of it passes, re-run this gate (Re-run failed jobs)."
        ;;
    esac
  done
}

# Prints superseded=true (the only line on stdout, for $GITHUB_OUTPUT) when this cancelled pull request run is for a
# commit that is no longer the pull request's head: a newer push replaced it
# (ci.yml's cancel-in-progress), and the newer run gives the verdict, so the
# gate is skipped rather than red on a commit no test failed on (decision
# 329; 33 of 36 cancelled runs from 2026-10-19 to 10-21 had a red gate).
# superseded=false otherwise: a run cancelled by hand on the head, or the
# head unreadable, keeps the red gate, which keeps the head from merging.
superseded() {
  local head
  [[ -n "${GITHUB_REPOSITORY:-}" ]] || die "GITHUB_REPOSITORY is not set."
  [[ "${HEAD_SHA:-}" =~ ^[0-9a-f]{40}$ ]] || die "HEAD_SHA is not a commit ('${HEAD_SHA:-}')."
  [[ "${PR:-}" =~ ^[0-9]+$ ]] || die "PR is not a pull request number ('${PR:-}')."
  if ! head="$(gh api "repos/$GITHUB_REPOSITORY/pulls/$PR" --jq .head.sha)" || [[ ! "$head" =~ ^[0-9a-f]{40}$ ]]; then
    echo "::warning::Could not read the head of pull request #$PR; the gate gives its verdict." >&2
    echo "superseded=false"
  elif [[ "$head" != "$HEAD_SHA" ]]; then
    echo "Pull request #$PR moved on to $head; the run of that commit gives the verdict." >&2
    echo "superseded=true"
  else
    echo "$HEAD_SHA is still the head of pull request #$PR; the gate gives its verdict." >&2
    echo "superseded=false"
  fi
}

case "${1:-}" in
  build)
    build_with_cache
    ;;
  stamp)
    stamp_sources
    ;;
  pack)
    [[ $# -eq 2 ]] || die "usage: $0 pack <file>"
    pack_build "$2"
    ;;
  unpack)
    [[ $# -eq 2 ]] || die "usage: $0 unpack <file>"
    unpack_build "$2"
    ;;
  run)
    [[ $# -eq 2 ]] || die "usage: $0 run <shard>"
    run_shard "$2"
    ;;
  select)
    [[ $# -eq 2 && -n "${SWIFT_TEST_LIST_FILE:-}" ]] || die "usage: SWIFT_TEST_LIST_FILE=<list> $0 select <shard>"
    is_shard "$2" || die "Unknown shard '$2'."
    select_ids "$2" "$SWIFT_TEST_LIST_FILE"
    ;;
  shards)
    printf '%s\n' "${SHARDS[@]}"
    ;;
  classes)
    all_campaign_classes | tr ' ' '\n'
    ;;
  matrix)
    printf '{"include":['
    sep=""
    for shard in "${SHARDS[@]}"; do
      printf '%s{"shard":"%s"}' "$sep" "$shard"
      sep=","
    done
    printf ']}\n'
    ;;
  relevant)
    relevant_paths
    ;;
  docs)
    doc_paths
    ;;
  push-base)
    push_base
    ;;
  plan)
    pr_plan
    ;;
  decide)
    ci_decide
    ;;
  head-full-run)
    head_full_run
    ;;
  gate)
    ci_gate
    ;;
  ios-gate)
    ios_gate
    ;;
  superseded)
    superseded
    ;;
  *)
    die "usage: $0 build | stamp | pack <file> | unpack <file> | run <shard> | select <shard> | shards | classes | matrix | relevant | docs | push-base | plan | decide | head-full-run | gate | ios-gate | superseded"
    ;;
esac
