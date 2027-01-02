# shellcheck shell=bash
# shellcheck disable=SC2034 # swift-shards.sh, which sources this file, reads them
# The weights of the test classes: data only, read by swift-shards.sh
# (decision 2449), which deals selections and rest out into parts by them.
#
# To weigh a class, add or change its line in CLASS_WEIGHTS below:
# `Class:seconds`, one class a line, in the order of `LC_ALL=C sort` by name.
# Two pull requests that weigh different classes then touch different lines.
# swift-shards-selftest.sh fails on a line in another form, a class named
# twice or a line out of order.
#
# The name starts with swift-shards and ends in .sh because ios-build.yml's
# path filter and ui-gate.py leave out `swift-shards*.sh`: under another name
# every change of a weight would start the macOS build.
#
# Which campaign shard runs a class is classes_of, in swift-shards.sh.

CLASS_WEIGHTS="
AchievementsTests:2
AdvisorTelemetryBridgeTests:6
AirCollectionTests:21
AirRoutesPaywallTests:3
AirRoutesTests:122
AirportLineWholeIslandTests:18
AlishanSaleTests:26
AlishanWholeLineTraceTests:4
AmbientAndTimbreAudioTests:3
AmbientRealTrainsTests:10
AndroidScene3DRegionalPacksTests:86
AnkengLineTests:8
AnswerAuditTests:15
AppStoreIAPWiringTests:34
AppStoreStoreKitReviewGuardTests:1
AsyncRenderClosureSourceTests:4
AutoServiceTests:3
BoardingPropertyTests:53
BoughtLineGroundTests:23
BusMotionTests:2
BusOneWayAndTunnelRealMapTests:74
BusReadAheadTests:9
BusRoadsRealMapTests:4
BusRouteTests:2
BusSaveHardeningTests:1
BusStopLabelsRealMapTests:3
CabStationAudioLibraryTests:2
CabinFollowTests:32
CablewayTests:2
CablewayToolTests:38
CatalogLineStockTests:14
CircularLineTests:92
CityGrowthTests:2
CityRequestsTests:3
CityTitleReportTests:2
CoachCatalogTests:6
CollectionShowcaseTests:21
ColorBlindRouteContrastTests:1
CommandLogTests:12
ContinuousTrackPropertyTests:15
CoverageGridTests:7
CoverageSummaryTests:2
CrowdSurgeAdviceTests:3
CurrentPlaceNameTests:3
DanhaiBlueThenGreenRealisticDayTests:20
DanhaiBlueThenGreenSimpleDayTests:18
DanhaiBothLinesDayTests:26
DanhaiDepotTests:30
DanhaiGreenLineDayTests:10
DataSourceCreditsIndependentDisclaimerTests:1
DataSourceCreditsOfflineLicenseTests:1
DeadlockPropertyTests:19
DeadlockSearchCostTests:10
DemoAtTests:2
DemoRealLinesEverySystemTests:52
DemoRealLinesTests:4
DemoRealLinesTrackTests:12
DemoRealLinesTrainTypeTests:3
DemoSightsAndTransfersTests:14
DepotBerthChangeAnySidingTests:1
DepotLadderSpacingTests:8
DepotTurnBackTests:19
DiscoverableEntriesTests:3
DispatchTierRealLinesTests:190
DistrictStationPassportJournalTests:2
DoubleTrackDeadlockTests:6
DynamicTypeAndBuildBarA11yTests:1
EconomyDepthTests:4
EconomyPropertyTests:26
EconomySecondHalfPropertyTests:27
EmptyRunTurnBackTests:1
ExplorationBountyTests:2
FairSingleTrackTests:4
FerryCijinShoreTests:14
FerryFollowTests:15
FerryPierSnapTests:7
FiveMaps3DInvariantsTests:46
FlatTraceBridgeTests:3
FlexDispatchPropertyTests:6
FollowBusTests:71
FollowBusVisibleTests:69
FrameTimeBenchTests:10
FrameTimeMemoryLimitSourceTests:1
FukuokaBuildingsTests:9
FukuokaGroundTests:24
FukuokaRailwaysTests:61
GameAudioMemoryReleaseTests:1
GameCoreCTests:12
GameLauncherQueuedSaveTests:1
GameLoopTests:2
GameWorldLayoutBudgetTests:1
GarageDioramaTests:20
GoldenScenarioTests:138
GradedVerticalClearancePresentationTests:7
GradedVerticalClearanceTests:1
HKFootbridgesAndSlopesTests:137
HakozakiThroughTests:7
HeightGridZeroCopyTests:1
HeldDepartureMemoTests:11
HighSpeedDemoBatchTests:15
HighSpeedDemoDayTests:59
HighSpeedDemoIsTheBoughtLineTests:66
HighSpeedDemoTests:169
HighSpeedStationRailsTests:32
HohiLineTests:21
HolderUpdateTests:13
HongKongAirportTests:30
HongKongBaseMapTests:54
HongKongBoughtAgainTests:10
HongKongBuildingsTests:83
HongKongCorridorBoughtAgainTests:68
HongKongDepotTests:71
HongKongEveryLineFlatTests:13
HongKongEveryLineTests:27
HongKongHarbourFerryTests:180
HongKongLandCoverTests:13
HongKongLevelCrossingTests:68
HongKongMapTests:39
HongKongRailwaysTests:17
HongKongSharedCorridorTests:60
HongKongSharedTrackBuyOrderTests:45
HongKongTungChungDayTests:26
IdleTrainDeadlockTests:8
JapanBusRoadsTests:10
JapanCorridorAnnouncementTests:2
JourneyTraceReuseTests:3
KagoshimaTramTests:36
KansaiAirportsTests:8
KansaiCorridorChainTests:115
KansaiEveryLineFlatPart2Tests:335
KansaiEveryLineFlatTests:109
KansaiEveryLinePart2Tests:317
KansaiEveryLineTests:74
KansaiHanwaKankuClearanceTests:81
KansaiHanwaKankuDayTests:248
KansaiHanwaKankuTests:104
KansaiQuadTrackTests:110
KansaiRailwaysDayTests:719
KansaiRailwaysTests:6
KansaiShinOsakaTests:354
KansaiShinkansenThroughTests:192
KansaiSkyGateSharedTrackTests:223
KansaiStationAlignmentKyotoTests:139
KansaiStationAlignmentOsakaTests:86
KansaiStationAlignmentShinOsakaTests:36
KansaiStationTrackAlignmentTests:114
KansaiWave2ADayTests:118
KansaiWave2AHanshinKintetsuTests:30
KansaiWave2AInterchangeTests:22
KansaiWave2BDayTests:192
KansaiWave2BInterchangeTests:152
KansaiWave2BKeihanNankaiTests:74
KaohsiungLightRailDayTests:69
KaohsiungOrangeLineTests:46
KaohsiungRedLineTests:84
KernelDifferentialTests:17
KitakyushuMonorailSaleTests:100
KumamotoTramCrossingTests:41
KumamotoTramTests:63
KyushuShinkansenOldMapTests:77
KyushuShinkansenTests:117
KyushuStreetLevelsTests:2
LandCoverGridTests:16
LandImportTests:9
LandPriceGridTests:9
LanguageChoiceTests:1
LargerTextChromeCapTests:1
LauncherPreferencesTests:1
LegacySavePaywallIsolationGuardTests:30
LessonGuideTests:6
LessonTests:2
LineAccountsTests:2
LineBadgeColorblindContrastTests:1
LineDispatchPropertyTests:74
LineLossFixesTests:9
LineOpeningCeremonyTests:3
LinePatternPropertyTests:28
LineRemovalTrainsTests:9
LineRoutePreferencePropertyTests:4
LineRoutePreferenceTests:2
LineRunIndexTests:10
LiujiaLineTrainsTests:62
LiveOvertakeTests:7
LoadJourneyCacheTests:36
LocalPassTests:7
LongLegClaimTests:3
LongLegReplayTests:2
LongPlatformThroatRegressionTests:17
LongTracedLineTests:3
LoopLineBoardingTests:2
LoopsStraightBesidePlatformsTests:119
ManualDriveSessionTests:2
ManualDriveStopTests:2
ManualDriveTests:2
Map3DAdaptiveScaleGovernorTests:9
Map3DAircraftLayerTests:5
Map3DAirfieldsTests:61
Map3DAmagasakiCastleTests:16
Map3DAonami1000Tests:21
Map3DAsoStationTests:19
Map3DBeigangChaotianTempleTests:7
Map3DBeitunMainStationTests:94
Map3DBicycleTests:9
Map3DBikeParkingSceneTests:2
Map3DBikeParkingTests:7
Map3DBiomeTreesTests:53
Map3DBlockMemoTests:4
Map3DBoxInstanceTests:32
Map3DBreezyBlueIntegrationTests:4
Map3DBuildReturnTests:85
Map3DBuildingsTests:50
Map3DBusLayerTests:197
Map3DBusRegistryTests:1
Map3DBusesTests:74
Map3DByodoinPhoenixHallTests:8
Map3DC341IntegrationTests:36
Map3DC341Tests:27
Map3DC371C381Tests:25
Map3DC381Tests:20
Map3DCableCarTests:6
Map3DCableNightLightsTests:16
Map3DCableStayedBridgeTests:49
Map3DCablewayClearanceTests:37
Map3DCablewaysTests:6
Map3DCameraGuardTests:11
Map3DChanghuaRoundhouseTests:3
Map3DCheKungTempleTests:44
Map3DChihkanTowerTests:10
Map3DChristmasLiveryTests:35
Map3DChuKuangIntegrationTests:5
Map3DChuKuangPassengerTests:21
Map3DCityBusTests:1
Map3DCityGodAndJinanTests:6
Map3DCityPaletteTests:65
Map3DClassicStationsTests:17
Map3DClosedMeshCCWTests:13
Map3DCoachLiveryTests:20
Map3DCoachesTests:75
Map3DCoarseChunkTests:84
Map3DCoastalKitTests:17
Map3DCompactMeshTests:19
Map3DCrossingGateTests:9
Map3DCrossroadsClusterTests:2
Map3DCutawayPlacementTests:5
Map3DDR3100Tests:24
Map3DDajiaJennLannTempleTests:8
Map3DDaqingStationsTests:104
Map3DDecision2247LandmarksTests:46
Map3DDecision2300LandmarksTests:55
Map3DDecision2317LandmarksTests:56
Map3DDecision2321LandmarksTests:84
Map3DDecision2324LandmarksTests:135
Map3DDecision2328LandmarksTests:69
Map3DDecision2332LandmarksTests:51
Map3DDecision2340LandmarksTests:85
Map3DDecision2366LandmarksTests:80
Map3DDecision2377StationsTests:155
Map3DDecision2385StationsTests:140
Map3DDecision2390LandmarksTests:140
Map3DDecision2394LandmarksTests:130
Map3DDecision2395LandmarksTests:63
Map3DDecision2396LandmarksTests:120
Map3DDecision2399LandmarksTests:65
Map3DDecision2400LandmarksTests:78
Map3DDecision2402LandmarksTests:104
Map3DDecision2404LandmarksTests:113
Map3DDecision2420LandmarksTests:60
Map3DDecision2473LandmarksTests:65
Map3DDecision2477LandmarksTests:64
Map3DDecision2492LandmarksTests:206
Map3DDecision2497LandmarksTests:97
Map3DDecision2498StationsTests:132
Map3DDepotShedHeightTests:2
Map3DDetailTests:62
Map3DDragonTigerPagodasTests:5
Map3DDuplexSteamTests:1
Map3DE500Tests:4
Map3DEMU3000Tests:5
Map3DEMU500Tests:8
Map3DEMU700IntegrationTests:6
Map3DEMU800IntegrationTests:8
Map3DEMU800Tests:25
Map3DEMU900IntegrationTests:32
Map3DEMU900Tests:2
Map3DEstateKitTests:2
Map3DEternalGoldenCastleTests:6
Map3DFarGroundTests:51
Map3DFarSets420Tests:4
Map3DFarSightTests:4
Map3DFarViewTests:866
Map3DFerriesTests:12
Map3DFerryTerminalsAndHuisTenBoschTests:10
Map3DFieldEdgesSceneWiringTests:72
Map3DFinlandStreetTests:1
Map3DFinlandTrains2Tests:1
Map3DFiveSectionLRTTests:18
Map3DFiveTrainsPack1843Tests:9
Map3DFoGuangShanTests:31
Map3DFollowCostGateTests:22
Map3DFreightTrainTests:32
Map3DFrontageLandmarkAvoidanceTests:181
Map3DFrontageTests:46
Map3DFukuokaLandmarksTests:2
Map3DFukuokaTanksTests:2
Map3DFukuokaTrainsTests:4
Map3DFushimiInariTests:5
Map3DGarbageTruckTests:1
Map3DGhostSignalTests:84
Map3DGreatHarborBridgeTests:6
Map3DGreenCommuterTests:19
Map3DGreenTramTests:19
Map3DGroundGridSeamTests:8
Map3DGroundTintTests:7
Map3DGuanduBridgeTests:8
Map3DHKAirportTests:13
Map3DHKCentralTowersTests:34
Map3DHKCulturalCentreTests:10
Map3DHKDreamParkTests:5
Map3DHKHungHomStationTests:6
Map3DHKKaiTakStadiumTests:8
Map3DHKObservationWheelTests:13
Map3DHKRailwayMuseumTests:11
Map3DHKSpaceMuseumTests:1
Map3DHKTSTClockTowerTests:7
Map3DHKWestKowloonTests:11
Map3DHKXiquCentreTests:8
Map3DHakataStationTests:25
Map3DHanazonoRugbyStadiumTests:8
Map3DHandoffTests:13
Map3DHanshinKoshienStadiumTests:38
Map3DHeijoDaigokudenTests:5
Map3DHeijoSuzakumonTests:11
Map3DHepFiveFerrisWheelTests:42
Map3DHighSpeedPlatformBarriersTests:166
Map3DHighSpeedSetsTests:9
Map3DHirakataParkFerrisWheelTests:13
Map3DHongKongCableStayedBridgeTests:47
Map3DHongKongLandmarksTests:5
Map3DHongKongScienceParkGoldenEggTests:6
Map3DHongKongTowerVillagesPortTests:48
Map3DHongKongVehiclesTests:1
Map3DHoryujiSaiinTests:2
Map3DHsinchuHSRStationTests:206
Map3DHyugashiStationTests:32
Map3DIkutaShrineTests:4
Map3DInterchangeStreetTests:51
Map3DIsahayaMeganebashiTests:6
Map3DIwashimizuHachimanguTests:5
Map3DIzumiStationTests:54
Map3DJRCentral313Tests:1
Map3DJREastE2330Tests:1
Map3DJREastE2331000Tests:1
Map3DJREastE2333000Tests:1
Map3DJREastE235Tests:1
Map3DJapanCarsTests:19
Map3DJapanRoadsideRestaurantTests:2
Map3DKansaiModelsTests:2
Map3DKansaiStationsTests:260
Map3DKaohsiungArenaTests:3
Map3DKaohsiungCruiseTerminalTests:2
Map3DKaohsiungExhibitionCenterTests:3
Map3DKaohsiungLRTTests:25
Map3DKaohsiungLandmarksTests:95
Map3DKaohsiungNationalStadiumTests:3
Map3DKaohsiungNewStationTests:41
Map3DKaohsiungTests:3
Map3DKeihan13000Tests:1
Map3DKeihan3000Tests:1
Map3DKeikyu2100Tests:1
Map3DKeio5000Tests:1
Map3DKishiwadaCastleTests:11
Map3DKobeHarborFerrisWheelTests:2
Map3DKobeStationTests:26
Map3DKumamotoCastleTests:13
Map3DKumamotoTramTests:4
Map3DKyoceraDomeOsakaTests:14
Map3DKyotoKiyomizuDeraTests:5
Map3DKyotoRacecourseTests:13
Map3DKyotoTogetsukyoTests:3
Map3DKyotoTojiPagodaTests:3
Map3DKyushu783Tests:1
Map3DKyushuKawasemiYamasemiTests:1
Map3DKyushuKiha185Tests:9
Map3DKyushuLandmarksTests:116
Map3DLandmarkBridgeDeckTests:46
Map3DLandmarkColoursTests:2
Map3DLandmarkGroundPlateTests:4
Map3DLandmarkGroundTests:24
Map3DLandmarkInstancesTests:5
Map3DLandmarkNightLightingTests:9
Map3DLandmarkPlinthTests:46
Map3DLandmarkRegistryTests:82
Map3DLandmarksTests:3
Map3DLanyangMuseumTests:3
Map3DLeanTests:7
Map3DLevel1Batch4LandmarksTests:59
Map3DLevelCrossingDeckTests:7
Map3DLightRailCrossingTests:56
Map3DLightRailStationTests:34
Map3DLotGroundTests:7
Map3DLovePierStationTests:3
Map3DMaibaraStationTests:12
Map3DMemoryAndVertexManifestTests:1
Map3DMeshSimplifierTests:7
Map3DMiaoliHSRStationTests:142
Map3DMinquanWestStationTests:3
Map3DMiyazakiAirportStationTests:29
Map3DModelBufferBudgetTests:1
Map3DModelCatalogTests:4
Map3DModelPackBatchedTests:112
Map3DModelPackLockTests:6
Map3DModelPackSizeTests:4
Map3DModelPackSlimTests:4
Map3DModelTests:90
Map3DModelVertexFileTests:10
Map3DNagasakiTemplesTests:24
Map3DNakatsuCastleTests:9
Map3DNankai12000Tests:1
Map3DNatureTreesTests:18
Map3DNearestTrackTests:13
Map3DNextDepartureTests:100
Map3DNightAndGroundTests:102
Map3DNightTests:7
Map3DNishinomiyaShrineTests:19
Map3DNobeokaStationTests:24
Map3DNorthernMapTests:11
Map3DOdakyu5000Tests:1
Map3DOldTakaoStationTests:7
Map3DOmuraDepotTests:17
Map3DOpenEveryStartTests:16
Map3DOpeningLiveryTests:4
Map3DOsakaAbenoHarukasTests:49
Map3DOsakaCentralPublicHallTests:10
Map3DOunaskoskenSiltaTests:16
Map3DPPIntegrationTests:9
Map3DPackedMeshTests:18
Map3DPaintLUTTests:7
Map3DParksTests:66
Map3DPengwanBridgeTests:2
Map3DPlacementAuditAirfieldTests:60
Map3DPlacementAuditBuildingsTests:2
Map3DPlacementAuditCablewaysTests:3
Map3DPlacementAuditKansaiTests:1
Map3DPlacementAuditLandmarksTests:59
Map3DPlacementAuditOverheadLineTests:167
Map3DPlacementAuditTests:111
Map3DPlacementAuditWaterTests:4
Map3DPlatformClearanceTests:105
Map3DPlatformFootTests:5
Map3DPlayableStep1Tests:8
Map3DPlayerScreenDoorsTests:2
Map3DPropsTests:143
Map3DPushPullTests:11
Map3DQuadZeroDiffHarnessTests:80
Map3DR100IntegrationTests:5
Map3DRealBuildingsTests:210
Map3DRealDispatchTests:9
Map3DRealGroundTests:138
Map3DRealPOIBuildingsTests:1
Map3DRealPOIsPlacementTests:1
Map3DRealTracksTests:9
Map3DRealTrainsJapanStockTests:1
Map3DRealTrainsTests:49
Map3DRegionLookTests:20
Map3DReindeerTests:6
Map3DRingTrackKindsTests:2
Map3DRinkuGateTowerTests:97
Map3DRoadBedTests:32
Map3DRoadBridgeSlopSynthesisTests:33
Map3DRoadBridgeTests:3
Map3DRoadCutFacesTests:35
Map3DRoadExpansionJointsTests:27
Map3DRoadLeapCutTests:1
Map3DRoadMarkingTests:1
Map3DRoadRampGradeTests:3
Map3DRoadSlopeTests:2
Map3DRoadStackRampTests:58
Map3DRoadTunnelTests:45
Map3DRoofContrastTests:7
Map3DRoundaboutTests:8
Map3DRoundhouseStockTests:2
Map3DRovaniemiArcticVillageTests:15
Map3DRovaniemiLandmarksTests:6
Map3DRovaniemiStationWinterTests:7
Map3DSaidaijiNaraTests:10
Map3DSanjusangendoTests:4
Map3DSanying466Tests:5
Map3DSceneKitTests:15
Map3DSceneLayerRegistryTests:23
Map3DSceneMemoryTests:243
Map3DSceneMeshReleaseTests:75
Map3DSceneRebuildTests:420
Map3DSceneryPropsTests:156
Map3DScreenDoorsTests:90
Map3DSeeThroughTests:7
Map3DSendaiKyushuStationTests:53
Map3DShadowProxySubgridTests:5
Map3DShadowTests:70
Map3DShinShimonosekiStationTests:47
Map3DShinSuizenjiStationTests:25
Map3DShinTosuStationTests:82
Map3DSignTests:42
Map3DSimplifiedCacheTests:10
Map3DSkyGateBridgeTests:70
Map3DSkylineBeaconsGroundTests:3
Map3DSkylineBeaconsTests:5
Map3DSnowSceneTests:8
Map3DSongzhuStationsTests:81
Map3DStationDecksTests:90
Map3DStationExteriorBatch1Tests:4
Map3DStationExteriorBatch2MapTests:6
Map3DStationExteriorFootprintsTests:4
Map3DStationExteriorsTests:71
Map3DStationHubKitTests:3
Map3DStationKitTests:7
Map3DStationLandmarksTests:587
Map3DStationsTests:10
Map3DStreamingMemoryGuardTests:6
Map3DStreamingMemoryThresholdTests:1
Map3DStreamingPaceTests:33
Map3DStreamingTests:88
Map3DStreetLifeTests:102
Map3DStreetQueueTests:47
Map3DStreetRegionalTrafficTests:85
Map3DStreetScootersTests:50
Map3DStreetsTests:57
Map3DStudioStationPlacementTests:293
Map3DStudioStationsTests:3
Map3DSuizenjiGardenTests:14
Map3DSumiyoshiTaishaTests:3
Map3DSunMoonCabinTests:2
Map3DSunMoonLandmarksTests:25
Map3DSurfaceTests:74
Map3DSuspensionBridgeTests:22
Map3DTEMU2000Tests:6
Map3DTaichungGreenTests:25
Map3DTaichungHSRStationTests:105
Map3DTaichungMuseumStadiumHuashanTests:113
Map3DTaichungPrefecturalHallTests:3
Map3DTaichungTRAStationTests:89
Map3DTainanArtMuseum2Tests:22
Map3DTainanConfuciusTempleTests:4
Map3DTainanHSRStationTests:107
Map3DTainanJudicialMuseumTests:5
Map3DTaipeiDomeTests:2
Map3DTaipeiEastGateTests:4
Map3DTaipeiLandmarksTests:15
Map3DTaipeiMetro461Tests:2
Map3DTaipeiSmallSouthGateTests:15
Map3DTaipeiSouthGateTests:4
Map3DTaipeiStudioTemplesTests:4
Map3DTaoyuanHSRStationTests:97
Map3DTaoyuanMainLibraryTests:4
Map3DTests:71
Map3DTianTanBuddhaTests:19
Map3DTofukujiTests:4
Map3DTokuyamaStationTests:24
Map3DTokyoMetro1000Tests:1
Map3DTokyoMetro2000Tests:1
Map3DTokyu2020Tests:1
Map3DTourismEMU500Tests:8
Map3DTrackCantWiringTests:4
Map3DTrackKindsTests:25
Map3DTrainAutoSmoothTests:3
Map3DTrainBoardAnchorsTests:52
Map3DTrainDoorsTests:3
Map3DTrainLabelsTests:7
Map3DTrainMaterialTests:6
Map3DTrainOcclusionTests:50
Map3DTrainOwnGlassListTests:2
Map3DTrainOwnGlassTests:23
Map3DTrainRunningGearTests:3
Map3DTrainSetTests:38
Map3DTrainSightTests:6
Map3DTrussBridgesTests:6
Map3DTsuiSingLauTests:3
Map3DTunnel6mClearanceTests:1
Map3DTunnelTests:3
Map3DViaductBarriersTests:8
Map3DWakayamashiStationTests:44
Map3DWenwuTempleTests:88
Map3DWinterLightsTests:85
Map3DWongTaiSinTests:24
Map3DWuriStationsTests:74
Map3DXRayRealTests:11
Map3DYamazakiDistilleryTests:13
Map3DYasakaShrineTests:3
Map3DYehliuMiramarSunMoonTests:37
Map3DYellowTitTests:12
Map3DYeouidoShaderTests:6
Map3DYilanStationTests:80
Map3DYufuinStationTests:10
Map3DZuoyingStationTests:118
MapGrowthLayoutTests:24
MapPackBoundaryAndNightSkipTests:1
MapPackCopyBudgetTests:1
MapPackDownloadsTests:8
MapPackHotReloadTests:21
MapPackIntegrityAndQueueTests:3
MapPackRetryFuseTests:1
MapPackSaveGuardTests:100
MapTrainCarsOnTrackTests:2
MapUnlockCopyTrademarkTests:1
MelodyWorkshopTests:6
MetroStructuresTests:3
MiniMapVoiceOverTests:1
MinquanWestLayoutTests:80
ModeShiftTests:2
ModeShiftTextTests:4
MoneyTextSourceTests:6
MonthlyReportTests:2
MountainTraceTests:2
MultiRegionNewWorldTests:1
NagasakiTramTests:23
NetworkOverviewBackdropTests:86
NetworkPostcardTests:8
NetworkSectionPropertyTests:8
NetworkServicePropertyTests:28
NewGameSavePropertyTests:17
NewTrainArrivalTests:5
NewsSessionTests:3
NightSkipTests:6
NippoLineTests:128
NishiKyushuShinkansenTests:17
NorthLinkLineSaleTests:118
OccupiedRoutingPropertyTests:7
OldStationCrossoverTests:15
OnboardingPolish1782Tests:1
OnboardingTests:12
OneRowPerGameTests:3
OsakaLoopLineTests:64
OverlayMemoryAndAppearanceCacheTests:4
OverseasGradeSeparationTests:192
OverseasLineCatalogTests:113
OverseasLineCrossingTests:66
OverseasMapStationTests:2
OverseasPlaceNamesTests:2
OverseasSightsTests:4
OverseasStartLandHongKongTests:4
OverseasStartLandJapanTests:15
OverseasStartLandTests:6
PMTilesOverflowTests:1
PassengerCheckOnceTests:26
PassengerPlanKeyTests:2
PassengerPropertyTests:11
PassengerRouteSearchTests:15
PerFrameMemoTests:4
Phase5ABridgeTests:14
PhotoSpotsTests:6
PingtungLineSaleTests:380
PlaceNamingTests:2
PlatformNameBoardLongNamesTests:2
PlatformNameBoardStylesTests:54
PolicyTests:5
PopTravelTests:3
PopulationGridTests:2
PostcardSchematicTests:18
PrivacyManifestTests:2
QuadLayoutParityTests:1
QuadTrackBindingTests:1
QuestionMemoTests:3
RailDiscovery4RegionsAlignmentTests:1
RailNoiseTests:1
RealBusesTests:6
RealCoachesTests:3
RealDepotKitPlacementTests:12
RealDepotOSMAlignmentTests:277
RealDepotPhase2g2iAlignmentTests:143
RealDepotPhase2gAlignmentTests:3
RealDepotPhase2hAlignmentTests:44
RealDepotTaiwanWaveE1AlignmentTests:158
RealDepotTrackDumpTests:1
RealDepotWaveE2Tests:14
RealLineAcquisitionTests:88
RealLineBoughtAgainHongKongTests:14
RealLineBoughtAgainKansaiTests:77
RealLineBoughtAgainKyushuTests:97
RealLineBoughtAgainTests:31
RealLineBundleTests:66
RealLineCardPauseTests:6
RealLineDepotAdditionTests:26
RealLineDepotCensusTests:43
RealLineDepotEngineBTests:22
RealLineDepotThroatCrossoverTests:48
RealLineDepotTurnBackTests:9
RealLineDualGroundTests:38
RealLineGradeCapTests:49
RealLineJapaneseNamesTests:1
RealLineListingTests:116
RealLineOfferCostTests:4
RealLineOfferPreparingTests:2
RealLinePlatformLengthTests:31
RealLineQuadMainTracksTests:6
RealLineQuadTrackTests:4
RealLineRebuildTests:29
RealLineRunningSideTests:7
RealLineStockNamesTests:1
RealLineStoreysTests:20
RealLineTerminalThroatDeadlockTests:75
RealLineTerminalThroatTests:22
RealLineTimetableRefreshTests:271
RealLineTrackProfileTests:3
RealLineTrialFingerprintTests:9
RealRailwayGameplayTests:2
RealRailwayTracingTests:119
RealRoadCellsTests:5
RealTRAScheduleTests:3
RealUndergroundTests:63
RealWorldDataLoadTests:58
RealWorldDemoGroundTests:4
RealWorldDemoRoadsTests:2
RealWorldDemoTests:4
RealWorldExpansionTests:9
RegionalStarterLoanTests:151
RelayKamomeTests:14
ReplayFixtureTests:3
ReservationShortcutTests:26
RoadDrawRealMapTests:6
RoadJoinDrawRealMapTests:2
RoadLookRealTests:6
RoadsTurnOnTests:6
RovaniemiBuildingsTests:22
RovaniemiDiscoveryAlignmentTests:1
RovaniemiEveryLineFlatTests:5
RovaniemiEveryLineTests:4
RovaniemiRailwaysTests:16
RunAttributionTests:46
SantaFlightTests:1
SanyingDepotTests:4
SanyingLineFreezeTests:2
SanyingLineRealisticDayTests:14
SanyingLineSimpleDayTests:15
SanyoShinkansenOldMapTests:56
SanyoShinkansenTests:184
SanyoThroughDeadlockTests:39
SaveAutosaveSelfCheckAndPrivacyTests:1
SaveMutationSecondHalfTests:98
SaveMutationTests:80
SaveSyncTests:2
SavedGameTests:22
Scene3DStationSuppressionTests:110
ScheduledOvertakeTrackFinalPropertyTests:14
ScheduledOvertakeTrackLastPropertyTests:12
ScheduledOvertakeTrackMiddlePropertyTests:16
ScheduledOvertakeTrackPropertyTests:12
ScheduledOvertakeTrackTests:2
ScheduledTrafficPropertyTests:27
ScheduledTrafficSecondHalfPropertyTests:33
ScheduledTrafficTests:4
ScreenDoorAlignmentTests:5
ScreenshotLandmarkTests:5
ScreenshotSceneTests:72
ScreenshotStreetFrontsTests:45
SeededStreetPlanTests:83
ServiceLinePropertyTests:57
ServicePropertyTests:48
ServiceRepeatingPropertyTests:47
ServiceRepeatingSecondHalfPropertyTests:48
SharedNetworkTests:4
SharedStationLayoutAirportLinesTests:11
SharedStationLayoutHongKongTests:22
SharedStationLayoutKansaiTests:135
SharedStationLayoutKyushuTests:206
SharedStationLayoutSanyoTests:163
SharedStationLayoutShinkansenTests:79
SharedStationLayoutTests:56
ShinkansenThroughRunsTests:245
ShowcaseJapaneseCoverageTests:1
SightVisitorsTests:6
SingleLineThreeTrainsTests:14
SingleTrackCapacityPropertyTests:3
SingleTrackLengthTests:8
SouthLinkLineSaleTests:119
SpacingRingTests:8
SparseCityLandTests:5
StationAlignmentReportTests:28
StationCommerceCardTests:2
StationNamesAndVoiceOverHygieneTests:1
StationPassportJournalTests:4
StationSecondNameTests:3
TRADemoDayTests:9
TRADemoTests:13
TaichungGreenLineTests:32
TaitungLineSaleTests:137
TaiwanOverlayPackLoaderTests:2
TaiwanOverlayRoadLODTests:1
TaiwanStreetLevelsTests:2
TaiwanTrunkExpressRunsTests:28
TamsuiShellsBoughtTests:2
TandemDepotStablingTests:1
TaoyuanAirportLineTests:42
TermLoanBoardTests:6
TerminalPlatformWaitTests:12
TerminalThroatTaiwanTests:115
ThsrDemoPlatformsAndViaductDeckTests:22
ThsrEndPlatformsTests:90
ThsrExpressThroughAndSpeedTests:50
ThsrSaleTests:13
ThsrTaichungPlatformsTests:77
TickPerf1235Tests:3
TimetableCheckupAllBoughtTests:8
TimetableCheckupTaiwanTests:44
TimetableCheckupTests:47
TimetablePropertyTests:14
TokyoCorridorEngineATests:36
TokyoDarkLaunchWiringTests:7
TraceDragCostTests:2
TraceOverlapTests:2
TracePreviewDrawnOnceTests:2
TrackGeometryProblemTests:2
TrafficControlPropertyTests:60
TrafficControlTests:2
TrafficCoreKeptTests:10
TrafficFollowingPropertyTests:34
TrafficMeetIndexTests:18
TrafficPlanKeptTests:9
TrafficSpeedTests:4
TrainAppearanceOverrideTests:1
TrainCarsPlanTests:3
TrainPaintTests:7
TrainPortraitTests:32
TrainPurchaseEstimateTests:2
TrainRosterTests:8
TrainSessionPropertyTests:2
TrainTripLogTests:2
TrainTypePickTests:3
TurnbackPropertyTests:5
TurnbackTests:5
UndergroundStationsTests:44
VerticalRailwayPropertyTests:18
WaterGridTests:6
WeeklyPunctualityTests:2
WenhuLineTests:83
WenhuUndergroundTests:40
WholeTaiwanTests:6
WorldPathNearTests:2
WorldRuleModifiersTests:2
WorldSharedAcrossTasksTests:16
WorldStateMachineTests:6
XinzuoyingSurfaceGeometryTests:107
YilanLineExpressRunsTests:16
YilanLineSaleTests:118
"

# A class with no line above counts this many seconds.
CLASS_WEIGHT_DEFAULT=1
# Decision 1803 (CIOPT-41): a class no weight names yet takes its family's
# default: the real-depot alignment classes take 40-300 s each.
# Decision 2355 (CIOPT-50): so do the landmark classes named after their
# decision (Map3DDecision2324LandmarksTests): the eight so far take 46-272 s,
# the middle two 57 and 69, and six of them reached main with no weight.
# Decision 2465 (CIOPT-53): raised Map3DDecision prefix default 60 -> 130 to
# match the recent landmark and station decision suites.
CLASS_WEIGHT_PREFIXES="RealDepot:200 Map3DDecision:130"

# Where the weights come from, oldest first. "The last line" in a note before
# decision 2449 is the last line of the table as it was then, not sorted.
#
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
# Decision 2465 (CIOPT-53, 2026-12-31): added 11 unweighted heavy classes
# (46-260 s each), raised 17 underestimated classes (notably
# Map3DStreetLifeTests 104->240, Map3DTaichungHSRStationTests 123->230,
# Map3DSongzhuStationsTests 119->220, Map3DSurfaceTests 35->140,
# Map3DTests 42->135, Map3DStreetsTests 41->130,
# Scene3DStationSuppressionTests 14->110, Map3DPlatformClearanceTests 24->105,
# Map3DNextDepartureTests 24->100), lowered 5 classes sped up since #4540
# (Map3DFarViewTests 1083->720, PingtungLineSaleTests 562->380,
# Map3DKansaiStationsTests 478->260, RealDepotOSMAlignmentTests 327->277,
# Map3DDecision2385StationsTests 220->115), and raised CLASS_WEIGHT_PREFIXES
# Map3DDecision 60->130. The table: docs/decisions/2465.md.
# Decision 2505 (2026-12-31, Build 0.9.0 (189)): calibrated from the 48
# presentation shard jobs of full runs 52950816190 (PR #4605, selected-5
# reached 2,637 s / 44.0 m) and 52960847477 (main 27c097d7d), dividing out
# each job's runner speed (0.69-1.37x). Added all 9 unweighted classes that
# warned (>= 60 s: Map3DHsinchuHSRStationTests 206,
# Map3DDecision2492LandmarksTests 206, Map3DDecision2498StationsTests 132,
# Map3DDecision2402LandmarksTests 104, Map3DDecision2497LandmarksTests 97,
# OverseasLineCrossingTests 66, Map3DDecision2473LandmarksTests 65,
# Map3DDecision2477LandmarksTests 64, Map3DBiomeTreesTests 53; 832 -> 841
# entries), raised 29 underestimated classes (clearing all 6 >2x warnings:
# Map3DRealGroundTests 89->138, Map3DModelTests 55->90,
# HighSpeedDemoDayTests 29->59, Map3DLightRailCrossingTests 16->56,
# Map3DBuildingsTests 27->50, Map3DRealTrainsTests 13->49; plus
# Map3DFarViewTests 720->866, KansaiSkyGateSharedTrackTests 158->223,
# Map3DRealBuildingsTests 158->210, Map3DBusLayerTests 125->197,
# OverseasGradeSeparationTests 150->192, HongKongHarbourFerryTests 126->180,
# Map3DSceneryPropsTests 85->156, etc.), and lowered 24 classes sped up by
# decisions 2467/2469/2472/2476 or running below weight (17 directly measured
# plus 7 Batch 3-5 classes capped at their runner-normalized 5th-place upper
# bound across both runs). HighSpeedDemoTests keeps 169 for the self-test;
# Map3DDecision2324LandmarksTests lowers to 135 (still > prefix 130). All 16
# campaigns stay within 1.15x of average without editing swift-shards.sh.
# The table: docs/decisions/2505.md.
