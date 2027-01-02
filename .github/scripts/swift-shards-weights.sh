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
AchievementsTests:1
AdvisorTelemetryBridgeTests:6
AirCollectionTests:24
AirRoutesPaywallTests:3
AirRoutesTests:22
AirportLineWholeIslandTests:20
AlishanSaleTests:32
AlishanWholeLineTraceTests:3
AmbientAndTimbreAudioTests:3
AmbientRealTrainsTests:15
AndroidScene3DPackTests:3
AndroidScene3DRegionalPacksTests:80
AnkengLineTests:9
AnswerAuditTests:15
AppStoreIAPWiringTests:47
AppStoreStoreKitReviewGuardTests:1
AppStoreSubmissionGuardTests:2
AsyncRenderClosureSourceTests:5
AutoServiceTests:2
BoardingPropertyTests:53
BoughtLineGroundTests:29
BusMotionTests:3
BusOneWayAndTunnelRealMapTests:94
BusReadAheadTests:9
BusRoadsRealMapTests:5
BusRouteTests:2
BusSaveHardeningTests:1
BusStopLabelsRealMapTests:3
CabStationAudioLibraryTests:4
CabinFollowTests:39
CablewayTests:2
CablewayToolTests:38
CatalogLineStockTests:13
CircularLineTests:71
CityGrowthTests:2
CityRequestsTests:3
CityTitleReportTests:2
CoachCatalogTests:6
CollectionShowcaseTests:25
ColorBlindRouteContrastTests:1
CommandLogTests:10
ContinuousTrackPropertyTests:15
CoverageGridTests:8
CoverageSummaryTests:1
CrowdSurgeAdviceTests:2
CurrentPlaceNameTests:1
DanhaiBlueThenGreenRealisticDayTests:14
DanhaiBlueThenGreenSimpleDayTests:18
DanhaiBothLinesDayTests:21
DanhaiDepotTests:31
DanhaiGreenLineDayTests:10
DataSourceCreditsIndependentDisclaimerTests:1
DataSourceCreditsOfflineLicenseTests:1
DeadlockPropertyTests:19
DeadlockSearchCostTests:10
DemoAtTests:1
DemoRealLinesEverySystemTests:52
DemoRealLinesSecondTrackSideTests:17
DemoRealLinesTests:3
DemoRealLinesTrackTests:19
DemoRealLinesTrainTypeTests:5
DemoSightsAndTransfersTests:23
DepotBerthChangeAnySidingTests:1
DepotLadderSpacingTests:8
DepotTurnBackTests:19
DiscoverableEntriesTests:3
DispatchTierRealLinesTests:83
DistrictStationPassportJournalTests:2
DoubleTrackDeadlockTests:8
DynamicTypeAndBuildBarA11yTests:1
EconomyDepthTests:4
EconomyPropertyTests:26
EconomySecondHalfPropertyTests:27
EmptyRunTurnBackTests:1
ExplorationBountyTests:2
FairSingleTrackTests:4
FerryCijinShoreTests:10
FerryFollowTests:1
FerryPierSnapTests:5
FerryTerminalBerthTests:19
FiveMaps3DInvariantsTests:54
FlatTraceBridgeTests:1
FlexDispatchPropertyTests:6
FollowBusTests:52
FollowBusVisibleTests:66
FrameTimeBenchTests:8
FrameTimeMemoryLimitSourceTests:1
FukuokaBuildingsTests:10
FukuokaGroundTests:19
FukuokaRailwaysTests:55
GameAudioMemoryReleaseTests:1
GameCoreCTests:12
GameLauncherQueuedSaveTests:1
GameLauncherTests:3
GameLoopTests:1
GameWorldLayoutBudgetTests:1
GarageDioramaTests:25
GoldenScenarioTests:138
GradedVerticalClearancePresentationTests:5
GradedVerticalClearanceTests:1
HKFootbridgesAndSlopesTests:119
HakozakiThroughTests:5
HeightGridZeroCopyTests:1
HeldDepartureMemoTests:11
HighSpeedDemoBatchTests:29
HighSpeedDemoDayTests:60
HighSpeedDemoIsTheBoughtLineTests:87
HighSpeedDemoTests:91
HighSpeedStationRailsTests:42
HighSpeedTurnoutSlabTests:37
HohiLineTests:22
HolderUpdateTests:13
HongKongAirportTests:28
HongKongBaseMapTests:79
HongKongBoughtAgainTests:9
HongKongBuildingsTests:112
HongKongCorridorBoughtAgainTests:61
HongKongDepotTests:39
HongKongEveryLineFlatTests:6
HongKongEveryLineTests:27
HongKongHarbourFerryTests:120
HongKongLandCoverTests:14
HongKongLevelCrossingTests:69
HongKongMapTests:41
HongKongRailwaysTests:15
HongKongSharedCorridorTests:55
HongKongSharedTrackBuyOrderTests:37
HongKongTungChungDayTests:24
IdleTrainDeadlockTests:8
JapanBusRoadsTests:12
JapanCorridorAnnouncementTests:2
JourneyTraceReuseTests:2
KagoshimaTramTests:25
KansaiAirportsTests:10
KansaiCorridorChainTests:227
KansaiEveryLineFlatPart2Tests:212
KansaiEveryLineFlatTests:110
KansaiEveryLinePart2Tests:230
KansaiEveryLineTests:84
KansaiHanwaKankuClearanceTests:74
KansaiHanwaKankuDayTests:361
KansaiHanwaKankuTests:94
KansaiHarukaFastPairDayTests:350
KansaiHarukaFastPairTests:260
KansaiQuadTrackTests:110
KansaiRailwaysDayTests:606
KansaiRailwaysTests:7
KansaiShinOsakaTests:295
KansaiShinkansenThroughTests:149
KansaiSkyGateSharedTrackTests:78
KansaiStationAlignmentKyotoTests:73
KansaiStationAlignmentOsakaTests:65
KansaiStationAlignmentShinOsakaTests:32
KansaiStationTrackAlignmentTests:102
KansaiWave2ADayTests:79
KansaiWave2AHanshinKintetsuTests:16
KansaiWave2AInterchangeTests:14
KansaiWave2BDayTests:129
KansaiWave2BInterchangeTests:137
KansaiWave2BKeihanNankaiTests:56
KaohsiungLightRailDayTests:41
KaohsiungOrangeLineTests:47
KaohsiungRedLineTests:84
KernelDifferentialTests:17
KitakyushuMonorailSaleTests:104
KumamotoTramCrossingTests:39
KumamotoTramTests:56
KyushuShinkansenOldMapTests:81
KyushuShinkansenTests:124
KyushuStreetLevelsTests:2
LandCoverGridTests:17
LandImportTests:7
LandPriceGridTests:10
LanguageChoiceTests:1
LargerTextChromeCapTests:1
LauncherPreferencesTests:1
LegacySavePaywallIsolationGuardTests:30
LessonGuideTests:6
LessonTests:2
LineAccountsTests:2
LineBadgeColorblindContrastTests:1
LineDispatchPropertyTests:74
LineLossFixesTests:6
LineOpeningCeremonyTests:5
LinePatternPropertyTests:28
LineRemovalTrainsTests:6
LineRoutePreferencePropertyTests:4
LineRoutePreferenceTests:2
LineRunIndexTests:10
LiujiaLineTrainsTests:58
LiveOvertakeTests:7
LoadJourneyCacheTests:36
LocalPassTests:7
LongLegClaimTests:3
LongLegReplayTests:2
LongPlatformThroatRegressionTests:19
LongTracedLineTests:4
LoopLineBoardingTests:1
LoopsStraightBesidePlatformsTests:106
ManualDriveDoorSidesTests:35
ManualDriveSessionTests:3
ManualDriveStopPlaceTests:10
ManualDriveStopTests:1
ManualDriveTests:1
Map3DAdaptiveDrapeTests:13
Map3DAdaptiveScaleGovernorTests:8
Map3DAircraftLayerTests:18
Map3DAirfieldsTests:75
Map3DAlishanEviTests:26
Map3DAmagasakiCastleTests:15
Map3DAonami1000Tests:1
Map3DAsoStationTests:21
Map3DBeigangChaotianTempleTests:7
Map3DBeitunMainStationTests:105
Map3DBicycleTests:8
Map3DBikeParkingSceneTests:10
Map3DBikeParkingTests:1
Map3DBiomeTreesTests:60
Map3DBlockMemoTests:3
Map3DBoxInstanceTests:47
Map3DBreezyBlueIntegrationTests:8
Map3DBuildReturnTests:76
Map3DBuildingsTests:50
Map3DBusLayerTests:65
Map3DBusRegistryTests:19
Map3DBusesTests:81
Map3DByodoinPhoenixHallTests:7
Map3DC341IntegrationTests:42
Map3DC341Tests:5
Map3DC371C381Tests:28
Map3DC381Tests:22
Map3DCableCarTests:8
Map3DCableNightLightsTests:19
Map3DCableStayedBridgeTests:58
Map3DCablewayClearanceTests:61
Map3DCablewaysTests:7
Map3DCameraGuardTests:11
Map3DChanghuaRoundhouseTests:3
Map3DCheKungTempleTests:49
Map3DChihkanTowerTests:9
Map3DChristmasLiveryTests:28
Map3DChuKuangIntegrationTests:8
Map3DChuKuangPassengerTests:1
Map3DCityBusTests:1
Map3DCityGodAndJinanTests:6
Map3DCityPaletteTests:49
Map3DClassicStationsTests:15
Map3DClosedMeshCCWTests:16
Map3DCoachLiveryTests:23
Map3DCoachesTests:60
Map3DCoarseChunkTests:100
Map3DCoastalKitTests:1
Map3DCompactMeshTests:33
Map3DCrossingGateTests:1
Map3DCrossroadsClusterTests:2
Map3DCutawayPlacementTests:1
Map3DCuttingPierTests:12
Map3DDR3100Tests:3
Map3DDajiaJennLannTempleTests:7
Map3DDaqingStationsTests:59
Map3DDecision2247LandmarksTests:50
Map3DDecision2300LandmarksTests:69
Map3DDecision2317LandmarksTests:48
Map3DDecision2321LandmarksTests:115
Map3DDecision2324LandmarksTests:131
Map3DDecision2328LandmarksTests:86
Map3DDecision2332LandmarksTests:54
Map3DDecision2340LandmarksTests:67
Map3DDecision2366LandmarksTests:99
Map3DDecision2377StationsTests:236
Map3DDecision2385StationsTests:161
Map3DDecision2390LandmarksTests:98
Map3DDecision2394LandmarksTests:72
Map3DDecision2395LandmarksTests:36
Map3DDecision2396LandmarksTests:67
Map3DDecision2399LandmarksTests:76
Map3DDecision2400LandmarksTests:68
Map3DDecision2402LandmarksTests:84
Map3DDecision2404LandmarksTests:132
Map3DDecision2411LandmarksTests:36
Map3DDecision2414LandmarksTests:39
Map3DDecision2420LandmarksTests:42
Map3DDecision2473LandmarksTests:66
Map3DDecision2477LandmarksTests:78
Map3DDecision2482StationsTests:38
Map3DDecision2492LandmarksTests:79
Map3DDecision2497LandmarksTests:113
Map3DDecision2498SquareTests:23
Map3DDecision2498StationsTests:127
Map3DDecision2502StationsTests:90
Map3DDecision2517LandmarksTests:133
Map3DDecision2519LandmarksTests:81
Map3DDecision2524LandmarksTests:84
Map3DDecision2528LandmarksTests:24
Map3DDecision2533LandmarksTests:108
Map3DDecision2536LandmarksTests:50
Map3DDecision2539LandmarksTests:88
Map3DDecision2545LandmarksTests:140
Map3DDecision2550LandmarksTests:123
Map3DDepotShedHeightTests:1
Map3DDetailTests:40
Map3DDragonTigerPagodasTests:4
Map3DDuplexSteamTests:24
Map3DE500Tests:11
Map3DEMU3000Tests:29
Map3DEMU500Tests:15
Map3DEMU700IntegrationTests:26
Map3DEMU800IntegrationTests:21
Map3DEMU800Tests:28
Map3DEMU900IntegrationTests:38
Map3DEMU900Tests:2
Map3DEstateKitTests:22
Map3DEstateStudioTests:10
Map3DEternalGoldenCastleTests:6
Map3DFarGroundTests:46
Map3DFarSets420Tests:9
Map3DFarSightTests:6
Map3DFarViewTests:1028
Map3DFerriesTests:27
Map3DFerryTerminalsAndHuisTenBoschTests:6
Map3DFieldEdgesSceneWiringTests:79
Map3DFinlandStreetTests:1
Map3DFinlandTrains2Tests:1
Map3DFiveSectionLRTTests:20
Map3DFiveTrainsPack1843Tests:9
Map3DFoGuangShanTests:33
Map3DFollowCostGateTests:21
Map3DFourCarMetroTests:20
Map3DFreightLookTests:35
Map3DFreightTrainTests:2
Map3DFrontageLandmarkAvoidanceTests:110
Map3DFrontageTests:51
Map3DFukuokaLandmarksTests:2
Map3DFukuokaTanksTests:2
Map3DFukuokaTrainsTests:9
Map3DFushimiInariTests:2
Map3DGarbageTruckTests:17
Map3DGhostSignalTests:88
Map3DGreatHarborBridgeTests:5
Map3DGreenCommuterTests:1
Map3DGreenTramTests:1
Map3DGroundGridSeamTests:6
Map3DGroundTintTests:25
Map3DGuanduBridgeTests:11
Map3DHKAirportTests:7
Map3DHKCentralTowersTests:39
Map3DHKCulturalCentreTests:9
Map3DHKDreamParkTests:12
Map3DHKHungHomStationTests:5
Map3DHKKaiTakStadiumTests:7
Map3DHKObservationWheelTests:13
Map3DHKRailwayMuseumTests:13
Map3DHKSpaceMuseumTests:1
Map3DHKTSTClockTowerTests:6
Map3DHKWestKowloonTests:5
Map3DHKXiquCentreTests:10
Map3DHakataStationTests:26
Map3DHanazonoRugbyStadiumTests:8
Map3DHandoffTests:54
Map3DHanshinKoshienStadiumTests:35
Map3DHeijoDaigokudenTests:2
Map3DHeijoSuzakumonTests:11
Map3DHepFiveFerrisWheelTests:39
Map3DHigashiHonganjiTests:6
Map3DHighSpeedPlatformBarriersTests:220
Map3DHighSpeedSetsTests:10
Map3DHirakataParkFerrisWheelTests:11
Map3DHongKongCableStayedBridgeTests:63
Map3DHongKongLandmarksTests:9
Map3DHongKongScienceParkGoldenEggTests:6
Map3DHongKongTowerVillagesPortTests:49
Map3DHongKongVehiclesTests:1
Map3DHorizonRingsTests:3
Map3DHoryujiSaiinTests:3
Map3DHsinchuHSRStationTests:127
Map3DHyugashiStationTests:28
Map3DIkutaShrineTests:5
Map3DInterchangeStreetTests:51
Map3DIsahayaMeganebashiTests:5
Map3DIwashimizuHachimanguTests:3
Map3DIzumiStationTests:72
Map3DJRCentral313Tests:1
Map3DJREastE2330Tests:1
Map3DJREastE2331000Tests:18
Map3DJREastE2333000Tests:1
Map3DJREastE235Tests:1
Map3DJapanCarsTests:1
Map3DJapanRoadsideRestaurantTests:2
Map3DJapanSignalTests:18
Map3DKansaiModelsTests:6
Map3DKansaiStationsTests:212
Map3DKaohsiungArenaTests:5
Map3DKaohsiungCruiseTerminalTests:2
Map3DKaohsiungExhibitionCenterTests:4
Map3DKaohsiungLRTTests:22
Map3DKaohsiungLandmarksTests:108
Map3DKaohsiungNationalStadiumTests:4
Map3DKaohsiungNewStationTests:52
Map3DKaohsiungTests:31
Map3DKeihan13000Tests:26
Map3DKeihan3000Tests:1
Map3DKeikyu2100Tests:1
Map3DKeio5000Tests:1
Map3DKishiwadaCastleTests:14
Map3DKobeHarborFerrisWheelTests:1
Map3DKobeStationTests:29
Map3DKumamotoCastleTests:10
Map3DKumamotoTramTests:11
Map3DKyoceraDomeOsakaTests:13
Map3DKyotoKiyomizuDeraTests:5
Map3DKyotoRacecourseTests:11
Map3DKyotoTogetsukyoTests:1
Map3DKyotoTojiPagodaTests:1
Map3DKyushu783Tests:1
Map3DKyushuKawasemiYamasemiTests:1
Map3DKyushuKiha185Tests:1
Map3DKyushuLandmarksTests:8
Map3DKyushuN700Tests:20
Map3DLandmarkBridgeDeckTests:48
Map3DLandmarkColoursTests:3
Map3DLandmarkGroundPlateTests:16
Map3DLandmarkGroundTests:33
Map3DLandmarkInstancesTests:5
Map3DLandmarkNightLightingTests:17
Map3DLandmarkPlinthTests:49
Map3DLandmarkRegistryTests:109
Map3DLandmarksTests:4
Map3DLanyangMuseumTests:3
Map3DLeanTests:37
Map3DLevel1Batch4LandmarksTests:55
Map3DLevelCrossingDeckTests:20
Map3DLightRailCrossingTests:44
Map3DLightRailStationTests:29
Map3DLotGroundTests:13
Map3DLovePierStationTests:3
Map3DMTRTuenMaLineTests:19
Map3DMaibaraStationTests:11
Map3DMemoryAndVertexManifestTests:1
Map3DMeshSimplifierTests:11
Map3DMiaoliHSRStationTests:178
Map3DMinatogawaShrineTests:3
Map3DMinquanWestStationTests:3
Map3DMiyazakiAirportStationTests:35
Map3DModelBufferBudgetTests:1
Map3DModelCatalogTests:11
Map3DModelPackBatchedTests:89
Map3DModelPackLockTests:24
Map3DModelPackSizeTests:27
Map3DModelPackSlimTests:1
Map3DModelTests:84
Map3DModelVertexFileTests:15
Map3DNagasakiTemplesTests:24
Map3DNakatsuCastleTests:11
Map3DNankai12000Tests:1
Map3DNatureTreesTests:1
Map3DNearestTrackTests:1
Map3DNewYearFireworksTests:4
Map3DNextDepartureTests:92
Map3DNightAndGroundTests:82
Map3DNightTests:25
Map3DNishinomiyaShrineTests:20
Map3DNobeokaStationTests:27
Map3DNorthernMapTests:13
Map3DOceanParkCablewayTests:17
Map3DOdakyu5000Tests:1
Map3DOldTakaoStationTests:7
Map3DOmuraDepotTests:10
Map3DOpenEveryStartTests:14
Map3DOpeningLiveryTests:5
Map3DOsakaAbenoHarukasTests:122
Map3DOsakaCentralPublicHallTests:10
Map3DOunaskoskenSiltaTests:13
Map3DPPIntegrationTests:14
Map3DPackedMeshTests:28
Map3DPackedMeshesTrainsTests:3
Map3DPaintLUTTests:6
Map3DParksTests:66
Map3DPengwanBridgeTests:3
Map3DPlacementAuditAirfieldTests:57
Map3DPlacementAuditBuildingsTests:1
Map3DPlacementAuditCablewaysTests:5
Map3DPlacementAuditKansaiTests:1
Map3DPlacementAuditLandmarksTests:58
Map3DPlacementAuditOverheadLineTests:95
Map3DPlacementAuditTests:124
Map3DPlacementAuditWaterTests:4
Map3DPlatformClearanceTests:27
Map3DPlatformFootTests:4
Map3DPlayableStep1Tests:33
Map3DPlayerScreenDoorsTests:2
Map3DPropsTests:175
Map3DPushPullTests:12
Map3DQuadZeroDiffHarnessTests:107
Map3DR100IntegrationTests:9
Map3DRealBuildingsTests:105
Map3DRealDispatchTests:29
Map3DRealGroundTests:178
Map3DRealLevelCrossingTests:2
Map3DRealPOIBuildingsTests:1
Map3DRealPOIsPlacementTests:1
Map3DRealTracksTests:21
Map3DRealTrainsJapanStockTests:25
Map3DRealTrainsTests:31
Map3DRegionLookTests:19
Map3DReindeerTests:7
Map3DRingTrackKindsTests:2
Map3DRinkuGateTowerTests:39
Map3DRoadBedTests:34
Map3DRoadBridgePiersAndroidSweepTests:11
Map3DRoadBridgeSlopSynthesisTests:34
Map3DRoadBridgeTests:3
Map3DRoadCutFacesTests:36
Map3DRoadExpansionJointsTests:29
Map3DRoadLeapCutTests:1
Map3DRoadLevelDeckTests:22
Map3DRoadMarkingTests:20
Map3DRoadOverpassControlTests:9
Map3DRoadRampGradeTests:3
Map3DRoadSlopeTests:2
Map3DRoadStackRampTests:56
Map3DRoadTunnelTests:48
Map3DRoofContrastTests:4
Map3DRoundaboutTests:14
Map3DRoundhouseStockTests:4
Map3DRovaniemiArcticVillageTests:16
Map3DRovaniemiLandmarksTests:5
Map3DRovaniemiStationWinterTests:4
Map3DSaidaijiNaraTests:11
Map3DSanjusangendoTests:4
Map3DSanying466Tests:9
Map3DSceneKitTests:9
Map3DSceneLayerRegistryTests:28
Map3DSceneMemoryTests:210
Map3DSceneMeshReleaseTests:80
Map3DSceneRebuildTests:262
Map3DSceneryPropsTests:183
Map3DScreenDoorsTests:74
Map3DScreenshotViewTests:2
Map3DSeeThroughTests:27
Map3DSendaiKyushuStationTests:61
Map3DShadowProxySubgridTests:6
Map3DShadowTests:59
Map3DShinShimonosekiStationTests:53
Map3DShinSuizenjiStationTests:30
Map3DShinTosuStationTests:93
Map3DShitennojiTests:2
Map3DShopStreetTests:22
Map3DSignSheetTests:24
Map3DSignTests:68
Map3DSimplifiedCacheTests:10
Map3DSkyGateBridgeTests:61
Map3DSkylineBeaconsGroundTests:3
Map3DSkylineBeaconsTests:6
Map3DSnowSceneTests:12
Map3DSongzhuStationsTests:70
Map3DStationCommerceTests:24
Map3DStationDecksTests:6
Map3DStationExteriorBatch1Tests:1
Map3DStationExteriorBatch2MapTests:8
Map3DStationExteriorFootprintsTests:2
Map3DStationExteriorsTests:78
Map3DStationHubKitTests:7
Map3DStationKitTests:7
Map3DStationLandmarksTests:311
Map3DStationLevelsTests:20
Map3DStationPlatformGapFillTests:32
Map3DStationWaitingCrowdsTests:27
Map3DStationsTests:29
Map3DStreamingMemoryGuardTests:8
Map3DStreamingMemoryThresholdTests:1
Map3DStreamingPaceTests:43
Map3DStreamingTests:76
Map3DStreetLifeTests:94
Map3DStreetQueueTests:45
Map3DStreetRegionalTrafficTests:97
Map3DStreetScootersTests:66
Map3DStreetsTests:52
Map3DStudioStationPlacementTests:279
Map3DStudioStationsTests:10
Map3DSuizenjiGardenTests:14
Map3DSumiyoshiTaishaTests:3
Map3DSunMoonCabinTests:2
Map3DSunMoonLandmarksTests:22
Map3DSurfaceTests:52
Map3DSuspensionBridgeTests:28
Map3DTEMU2000Tests:15
Map3DTaichungGreenTests:5
Map3DTaichungHSRStationTests:142
Map3DTaichungMuseumStadiumHuashanTests:114
Map3DTaichungPrefecturalHallTests:3
Map3DTaichungTRAStationTests:91
Map3DTainanArtMuseum2Tests:23
Map3DTainanConfuciusTempleTests:5
Map3DTainanHSRStationTests:125
Map3DTainanJudicialMuseumTests:5
Map3DTaipeiDomeTests:3
Map3DTaipeiEastGateTests:5
Map3DTaipeiLandmarksTests:30
Map3DTaipeiMetro461Tests:9
Map3DTaipeiSmallSouthGateTests:18
Map3DTaipeiSouthGateTests:4
Map3DTaipeiStudioTemplesTests:4
Map3DTaoyuanHSRStationTests:50
Map3DTaoyuanMainLibraryTests:4
Map3DTests:24
Map3DTianTanBuddhaTests:23
Map3DTodaijiDaibutsudenTests:2
Map3DTofukujiTests:3
Map3DTokuyamaStationTests:25
Map3DTokyoMetro1000Tests:1
Map3DTokyoMetro2000Tests:1
Map3DTokyu2020Tests:1
Map3DTourismEMU500Tests:7
Map3DTrackCantWiringTests:3
Map3DTrackKindsTests:25
Map3DTrainAutoSmoothTests:4
Map3DTrainBoardAnchorsTests:48
Map3DTrainBoardMetalWiringTests:18
Map3DTrainBoardTests:6
Map3DTrainDoorsTests:5
Map3DTrainLabelsTests:22
Map3DTrainMaterialTests:17
Map3DTrainOcclusionTests:44
Map3DTrainOwnGlassListTests:8
Map3DTrainOwnGlassTests:25
Map3DTrainRunningGearTests:3
Map3DTrainSetTests:33
Map3DTrainSightTests:10
Map3DTransparentGlassTests:25
Map3DTrussBridgesTests:7
Map3DTsuiSingLauTests:3
Map3DTunnel6mClearanceTests:1
Map3DTunnelTests:3
Map3DViaductBarriersTests:33
Map3DWakayamashiStationTests:39
Map3DWenwuTempleTests:90
Map3DWinterLightsTests:85
Map3DWongTaiSinTests:25
Map3DWuriStationsTests:134
Map3DXRayRealTests:4
Map3DYamazakiDistilleryTests:11
Map3DYasakaShrineTests:3
Map3DYehliuMiramarSunMoonTests:41
Map3DYellowTitTests:1
Map3DYeouidoShaderTests:28
Map3DYilanStationTests:73
Map3DYufuinStationTests:12
Map3DZuoyingStationTests:87
MapGrowthLayoutTests:26
MapPackBoundaryAndNightSkipTests:1
MapPackCopyBudgetTests:1
MapPackDownloadsTests:9
MapPackHotReloadTests:25
MapPackIntegrityAndQueueTests:3
MapPackRetryFuseTests:1
MapPackSaveGuardTests:145
MapTrainCarsOnTrackTests:2
MapUnlockCopyTrademarkTests:1
MelodyWorkshopTests:6
MetroStructuresTests:3
MiniMapVoiceOverTests:1
MinquanWestLayoutTests:36
ModeShiftTests:2
ModeShiftTextTests:2
MoneyTextSourceTests:10
MonthlyReportTests:2
MountainTraceTests:1
MultiRegionNewWorldTests:1
NagasakiTramTests:16
NetworkOverviewBackdropTests:93
NetworkPostcardTests:24
NetworkSectionPropertyTests:8
NetworkServicePropertyTests:28
NewGameSavePropertyTests:15
NewTrainArrivalTests:2
NewsSessionTests:1
NightSkipTests:8
NippoLineTests:71
NishiKyushuShinkansenTests:23
NorthLinkLineSaleTests:126
OccupiedRoutingPropertyTests:7
OldStationCrossoverTests:16
OnboardingPolish1782Tests:1
OnboardingTests:11
OneRowPerGameTests:5
OsakaLoopLineTests:52
OverlayMemoryAndAppearanceCacheTests:5
OverseasGradeSeparationTests:146
OverseasLineCatalogTests:113
OverseasLineCrossingTests:120
OverseasMapStationTests:3
OverseasPlaceNamesTests:2
OverseasSightsTests:8
OverseasStartLandHongKongTests:3
OverseasStartLandJapanTests:15
OverseasStartLandTests:7
PMTilesOverflowTests:1
PassengerCheckOnceTests:24
PassengerPlanKeyTests:2
PassengerPropertyTests:11
PassengerRouteSearchTests:15
PerFrameMemoTests:1
Phase5ABridgeTests:14
PhotoSpotsTests:37
PingtungLineSaleTests:357
PlaceNamingTests:1
PlatformNameBoardLongNamesTests:2
PlatformNameBoardStylesTests:38
PolicyTests:4
PopTravelTests:3
PopulationGridTests:2
PostcardSchematicTests:14
PrivacyManifestTests:2
QuadLayoutParityTests:1
QuadTrackBindingTests:1
QuestionMemoTests:3
RailDiscovery4RegionsAlignmentTests:1
RailNoiseTests:1
RealBusesTests:9
RealCoachesTests:2
RealDepotKitPlacementTests:13
RealDepotOSMAlignmentTests:236
RealDepotPhase2g2iAlignmentTests:57
RealDepotPhase2gAlignmentTests:2
RealDepotPhase2hAlignmentTests:40
RealDepotTaiwanWaveE1AlignmentTests:60
RealDepotTrackDumpTests:1
RealDepotWaveE2Tests:15
RealForestRailwayTests:16
RealLineAcquisitionTests:58
RealLineAirportPartingTests:33
RealLineBoughtAgainHongKongTests:13
RealLineBoughtAgainKansaiTests:72
RealLineBoughtAgainKyushuTests:115
RealLineBoughtAgainTests:33
RealLineBundleTests:55
RealLineCardPauseTests:7
RealLineDepotAdditionTests:23
RealLineDepotCensusTests:46
RealLineDepotEngineBTests:22
RealLineDepotThroatCrossoverTests:63
RealLineDepotTurnBackTests:9
RealLineDualGroundTests:33
RealLineGradeCapTests:48
RealLineJapaneseNamesTests:1
RealLineListingTests:73
RealLineOfferCostTests:4
RealLineOfferPreparingTests:2
RealLinePlatformLengthTests:25
RealLineQuadMainTracksTests:4
RealLineQuadTrackTests:3
RealLineRebuildTests:31
RealLineRunningSideTests:5
RealLineStockNamesTests:1
RealLineStoreysTests:16
RealLineTerminalThroatDeadlockTests:72
RealLineTerminalThroatTests:22
RealLineTimetableRefreshTests:208
RealLineTrackProfileTests:3
RealLineTrialFingerprintTests:9
RealRailwayGameplayTests:2
RealRailwayLoopTracingTests:3
RealRailwayTracingTests:9
RealRoadCellsTests:4
RealStationLoopBoundaryTests:9
RealTRAScheduleTests:1
RealUndergroundTests:51
RealWorldDataLoadTests:54
RealWorldDemoGroundTests:4
RealWorldDemoRoadsTests:2
RealWorldDemoTests:4
RealWorldExpansionTests:8
RegionalStarterLoanTests:76
RelayKamomeTests:15
ReplayFixtureTests:3
ReservationShortcutTests:26
RoadDrawRealMapTests:8
RoadJoinDrawRealMapTests:2
RoadLookRealTests:7
RoadsTurnOnTests:6
RovaniemiBuildingsTests:25
RovaniemiDiscoveryAlignmentTests:1
RovaniemiEveryLineFlatTests:2
RovaniemiEveryLineTests:3
RovaniemiRailwaysTests:16
RunAttributionTests:43
SantaFlightTests:1
SanyingDepotTests:3
SanyingLineFreezeTests:2
SanyingLineRealisticDayTests:10
SanyingLineSimpleDayTests:13
SanyoShinkansenOldMapTests:57
SanyoShinkansenTests:157
SanyoThroughDeadlockTests:47
SaveAutosaveSelfCheckAndPrivacyTests:1
SaveMutationSecondHalfTests:98
SaveMutationTests:80
SaveSyncTests:4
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
ScreenDoorAlignmentTests:3
ScreenshotLandmarkTests:5
ScreenshotSceneTests:86
ScreenshotStreetFrontsTests:66
SeededStreetPlanTests:66
ServiceLinePropertyTests:57
ServicePropertyTests:48
ServiceRepeatingPropertyTests:47
ServiceRepeatingSecondHalfPropertyTests:48
SharedNetworkTests:5
SharedStationLayoutAirportLinesTests:10
SharedStationLayoutHongKongTests:19
SharedStationLayoutKansaiTests:137
SharedStationLayoutKyushuTests:115
SharedStationLayoutSanyoTests:81
SharedStationLayoutShinkansenTests:75
SharedStationLayoutTests:48
ShinkansenThroughRunsTests:198
ShowcaseJapaneseCoverageTests:1
SightVisitorsTests:3
SingleLineThreeTrainsTests:18
SingleTrackCapacityPropertyTests:3
SingleTrackLengthTests:13
SouthLinkLineSaleTests:58
SpacingRingTests:8
SparseCityLandTests:5
StarterRegionClaimTimingTests:14
StationAlignmentReportTests:31
StationCommerceCardTests:1
StationNamesAndVoiceOverHygieneTests:1
StationPassportJournalTests:5
StationSecondNameTests:2
TRADemoDayTests:8
TRADemoTests:15
TaichungGreenLineTests:28
TaitungLineSaleTests:115
TaiwanOverlayPackLoaderTests:2
TaiwanOverlayRoadLODTests:2
TaiwanStreetLevelsTests:2
TaiwanTrunkExpressRunsTests:32
TamsuiShellsBoughtTests:2
TandemDepotStablingTests:1
TaoyuanAirportLineTests:16
TermLoanBoardTests:4
TerminalPlatformWaitTests:12
TerminalThroatTaiwanTests:74
ThsrDemoPlatformsAndViaductDeckTests:4
ThsrEndPlatformsTests:64
ThsrExpressThroughAndSpeedTests:55
ThsrSaleTests:243
ThsrTaichungPlatformsTests:87
TickPerf1235Tests:3
TimetableCheckupAllBoughtTests:13
TimetableCheckupTaiwanTests:35
TimetableCheckupTests:28
TimetablePropertyTests:14
TokyoCorridorEngineATests:48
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
TrainCarsPlanTests:4
TrainPaintTests:3
TrainPortraitTests:25
TrainPurchaseEstimateTests:2
TrainRosterTests:4
TrainSessionPropertyTests:2
TrainTripLogTests:2
TrainTypePickTests:3
TurnbackPropertyTests:5
TurnbackTests:5
UndergroundStationsBoundsTests:6
UndergroundStationsTests:18
VerticalRailwayPropertyTests:18
WaterGridTests:4
WeeklyPunctualityTests:2
WenhuLineTests:93
WenhuUndergroundTests:52
WholeTaiwanTests:8
WorldPathNearTests:3
WorldRuleModifiersTests:2
WorldSharedAcrossTasksTests:32
WorldStateMachineTests:6
XinzuoyingSurfaceGeometryTests:140
YilanLineExpressRunsTests:14
YilanLineSaleTests:44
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
# Decision 2566 (2027-01-02, Build 0.9.0 (190)): every class the 24 jobs of
# the full run 53148368005 (main 944810963) ran takes its seconds there, with
# the job's runner speed (0.58-1.48x, from the same classes' times in four other
# runs) divided out: 294 raised, 289 lowered, 168 the same, and 59 classes of
# 2 s or more that had no weight added (841 -> 901 entries with
# KansaiQuadTrackTests of decision 2549). The 91 that run did not select
# (GameCore's) keep theirs. HighSpeedDemoTests no longer keeps 169 for the
# self-test: it takes 91, and the self-test expects that order.
# The table: docs/decisions/2566.md.
