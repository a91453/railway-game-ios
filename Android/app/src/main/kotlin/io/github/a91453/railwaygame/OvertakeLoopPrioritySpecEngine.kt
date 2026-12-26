package io.github.a91453.railwaygame

/** Decision 2208. The specification and audit vectors only, as in OvertakeLoopPrioritySpec.swift. */
internal object OvertakeLoopPrioritySpecEngine {
    enum class OvertakeAssumptionProvenance : MultiRegionRawValue {
        exactMath,
        gameDefault,
        publicRailwayFact;

        override val rawValue: String get() = name
    }

    data class OvertakeAssumption(
        val id: String,
        val name: String,
        val value: Long,
        val unit: String,
        val provenance: OvertakeAssumptionProvenance,
        val rationale: String,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "id" to JsonValue.Text(id),
            "name" to JsonValue.Text(name),
            "value" to JsonValue.Number(value),
            "unit" to JsonValue.Text(unit),
            "provenance" to provenance.toJson(),
            "rationale" to JsonValue.Text(rationale),
        )

        companion object {
            fun fromJson(json: JsonValue): OvertakeAssumption {
                val fields = MultiRegionJsonObject(json)
                return OvertakeAssumption(
                    id = fields.text("id"),
                    name = fields.text("name"),
                    value = fields.long("value"),
                    unit = fields.text("unit"),
                    provenance = fields.enum("provenance"),
                    rationale = fields.text("rationale"),
                )
            }
        }
    }

    enum class TrainServiceClass : MultiRegionRawValue {
        local,
        freightLight,
        freightHeavy,
        rapid,
        express,
        limitedExpress;

        override val rawValue: String get() = name
        val isFreight: Boolean get() = this == freightLight || this == freightHeavy
    }

    data class StationRefugeProfile(
        val stationID: String,
        val stationName: String,
        val totalTracks: Long,
        val mainTracks: Long,
        val occupiedMainTracks: Long,
        val sidingTracks: Long,
        val occupiedSidingTracks: Long,
        val sidingEffectiveLengthM: Long,
        val isDoubleIslandPlatform: Boolean,
        val isPocketSiding: Boolean,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "stationID" to JsonValue.Text(stationID),
            "stationName" to JsonValue.Text(stationName),
            "totalTracks" to JsonValue.Number(totalTracks),
            "mainTracks" to JsonValue.Number(mainTracks),
            "occupiedMainTracks" to JsonValue.Number(occupiedMainTracks),
            "sidingTracks" to JsonValue.Number(sidingTracks),
            "occupiedSidingTracks" to JsonValue.Number(occupiedSidingTracks),
            "sidingEffectiveLengthM" to JsonValue.Number(sidingEffectiveLengthM),
            "isDoubleIslandPlatform" to JsonValue.Bool(isDoubleIslandPlatform),
            "isPocketSiding" to JsonValue.Bool(isPocketSiding),
        )

        companion object {
            fun fromJson(json: JsonValue): StationRefugeProfile {
                val fields = MultiRegionJsonObject(json)
                return StationRefugeProfile(
                    stationID = fields.text("stationID"),
                    stationName = fields.text("stationName"),
                    totalTracks = fields.long("totalTracks"),
                    mainTracks = fields.long("mainTracks"),
                    occupiedMainTracks = fields.long("occupiedMainTracks"),
                    sidingTracks = fields.long("sidingTracks"),
                    occupiedSidingTracks = fields.long("occupiedSidingTracks"),
                    sidingEffectiveLengthM = fields.long("sidingEffectiveLengthM"),
                    isDoubleIslandPlatform = fields.bool("isDoubleIslandPlatform"),
                    isPocketSiding = fields.bool("isPocketSiding"),
                )
            }
        }
    }

    data class OvertakeEvaluationInput(
        val caseID: String,
        val corridorName: String,
        val slowTrainClass: TrainServiceClass,
        val expressTrainClass: TrainServiceClass,
        val slowTrainLengthM: Long,
        val distanceToNextRefugeM: Long,
        val slowRunToNextRefugeSec: Long,
        val expressRunToNextRefugeSec: Long,
        val slowAvgSpeedKmh: Long,
        val expressAvgSpeedKmh: Long,
        val currentLeadSec: Long,
        val minHeadwaySec: Long,
        val passAheadMarginSec: Long,
        val switchClearanceSec: Long,
        val slowScheduledDwellSec: Long,
        val expressStopsAtCurrentStation: Boolean,
        val expressDwellAtCurrentStationSec: Long,
        val requestTimedTransfer: Boolean,
        val climbGradePermille: Long,
        val climbLengthM: Long,
        val currentStation: StationRefugeProfile,
        val nextRefugeStation: StationRefugeProfile?,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "caseID" to JsonValue.Text(caseID),
            "corridorName" to JsonValue.Text(corridorName),
            "slowTrainClass" to slowTrainClass.toJson(),
            "expressTrainClass" to expressTrainClass.toJson(),
            "slowTrainLengthM" to JsonValue.Number(slowTrainLengthM),
            "distanceToNextRefugeM" to JsonValue.Number(distanceToNextRefugeM),
            "slowRunToNextRefugeSec" to JsonValue.Number(slowRunToNextRefugeSec),
            "expressRunToNextRefugeSec" to JsonValue.Number(expressRunToNextRefugeSec),
            "slowAvgSpeedKmh" to JsonValue.Number(slowAvgSpeedKmh),
            "expressAvgSpeedKmh" to JsonValue.Number(expressAvgSpeedKmh),
            "currentLeadSec" to JsonValue.Number(currentLeadSec),
            "minHeadwaySec" to JsonValue.Number(minHeadwaySec),
            "passAheadMarginSec" to JsonValue.Number(passAheadMarginSec),
            "switchClearanceSec" to JsonValue.Number(switchClearanceSec),
            "slowScheduledDwellSec" to JsonValue.Number(slowScheduledDwellSec),
            "expressStopsAtCurrentStation" to JsonValue.Bool(expressStopsAtCurrentStation),
            "expressDwellAtCurrentStationSec" to JsonValue.Number(expressDwellAtCurrentStationSec),
            "requestTimedTransfer" to JsonValue.Bool(requestTimedTransfer),
            "climbGradePermille" to JsonValue.Number(climbGradePermille),
            "climbLengthM" to JsonValue.Number(climbLengthM),
            "currentStation" to currentStation.toJson(),
            "nextRefugeStation" to nextRefugeStation?.toJson(),
        )

        companion object {
            fun fromJson(json: JsonValue): OvertakeEvaluationInput {
                val fields = MultiRegionJsonObject(json)
                return OvertakeEvaluationInput(
                    caseID = fields.text("caseID"),
                    corridorName = fields.text("corridorName"),
                    slowTrainClass = fields.enum("slowTrainClass"),
                    expressTrainClass = fields.enum("expressTrainClass"),
                    slowTrainLengthM = fields.long("slowTrainLengthM"),
                    distanceToNextRefugeM = fields.long("distanceToNextRefugeM"),
                    slowRunToNextRefugeSec = fields.long("slowRunToNextRefugeSec"),
                    expressRunToNextRefugeSec = fields.long("expressRunToNextRefugeSec"),
                    slowAvgSpeedKmh = fields.long("slowAvgSpeedKmh"),
                    expressAvgSpeedKmh = fields.long("expressAvgSpeedKmh"),
                    currentLeadSec = fields.long("currentLeadSec"),
                    minHeadwaySec = fields.long("minHeadwaySec"),
                    passAheadMarginSec = fields.long("passAheadMarginSec"),
                    switchClearanceSec = fields.long("switchClearanceSec"),
                    slowScheduledDwellSec = fields.long("slowScheduledDwellSec"),
                    expressStopsAtCurrentStation = fields.bool("expressStopsAtCurrentStation"),
                    expressDwellAtCurrentStationSec = fields.long("expressDwellAtCurrentStationSec"),
                    requestTimedTransfer = fields.bool("requestTimedTransfer"),
                    climbGradePermille = fields.long("climbGradePermille"),
                    climbLengthM = fields.long("climbLengthM"),
                    currentStation = StationRefugeProfile.fromJson(fields.value("currentStation")),
                    nextRefugeStation = fields.optional("nextRefugeStation")?.let(StationRefugeProfile::fromJson),
                )
            }
        }
    }

    enum class OvertakeStatusCode : MultiRegionRawValue {
        okEscapeAhead,
        okTimedTransferRefuge,
        okPassThroughRefuge,
        okSkipShortSidingToNext,
        okUpstreamHoldDeadlockGuard,
        degradedTransferBrokenToPassRefuge,
        rejectedNoEmergencyMainTrack,
        rejectedAllSidingsExceededLength,
        rejectedInvalidInput;

        override val rawValue: String get() = name
    }

    enum class OvertakeAction : MultiRegionRawValue {
        escapeToNextRefuge,
        timedTransferRefuge,
        passThroughRefuge,
        skipToNextLongSiding,
        holdAtUpstreamStation,
        rejectInput;

        override val rawValue: String get() = name
    }

    enum class OvertakeDecisionFlag : MultiRegionRawValue {
        invalidTrainLength,
        invalidDistance,
        invalidSpeedOrRunTime,
        invalidTimingParameter,
        invalidGradeParameter,
        invalidStationTopology,
        heavyFreightClimbPriorityApplied,
        emergencyMainTrackViolated,
        crossPlatformTransferGuaranteed,
        timedTransferBroken,
        noSidingAvailable,
        sidingLengthExceeded,
        sidingFullLockout,
        pocketSidingBlocked,
        skipShortSidingToFarStation,
        expressCautionedBehindFreight,
        excessiveHoldWarning;

        override val rawValue: String get() = name
    }

    data class OvertakeDecisionResult(
        val statusCode: OvertakeStatusCode,
        val selectedAction: OvertakeAction,
        val slowExtraHoldSec: Long,
        val expressClearMarginSec: Long,
        val flags: List<OvertakeDecisionFlag>,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "statusCode" to statusCode.toJson(),
            "selectedAction" to selectedAction.toJson(),
            "slowExtraHoldSec" to JsonValue.Number(slowExtraHoldSec),
            "expressClearMarginSec" to JsonValue.Number(expressClearMarginSec),
            "flags" to MultiRegionJson.array(flags),
        )

        companion object {
            fun fromJson(json: JsonValue): OvertakeDecisionResult {
                val fields = MultiRegionJsonObject(json)
                return OvertakeDecisionResult(
                    statusCode = fields.enum("statusCode"),
                    selectedAction = fields.enum("selectedAction"),
                    slowExtraHoldSec = fields.long("slowExtraHoldSec"),
                    expressClearMarginSec = fields.long("expressClearMarginSec"),
                    flags = fields.enums("flags"),
                )
            }
        }
    }

    data class OvertakeScenarioDescriptor(
        val id: String,
        val region: String,
        val corridor: String,
        val title: String,
        val caseIDs: List<String>,
        val ruleFocus: String,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "id" to JsonValue.Text(id),
            "region" to JsonValue.Text(region),
            "corridor" to JsonValue.Text(corridor),
            "title" to JsonValue.Text(title),
            "caseIDs" to MultiRegionJson.texts(caseIDs),
            "ruleFocus" to JsonValue.Text(ruleFocus),
        )

        companion object {
            fun fromJson(json: JsonValue): OvertakeScenarioDescriptor {
                val fields = MultiRegionJsonObject(json)
                return OvertakeScenarioDescriptor(
                    id = fields.text("id"),
                    region = fields.text("region"),
                    corridor = fields.text("corridor"),
                    title = fields.text("title"),
                    caseIDs = fields.texts("caseIDs"),
                    ruleFocus = fields.text("ruleFocus"),
                )
            }
        }
    }

    data class OvertakeAuditCase(
        val id: String,
        val scenarioID: String,
        val description: String,
        val input: OvertakeEvaluationInput,
        val expectedSummary: String,
    ) : MultiRegionEncodable {
        override fun toJson(): JsonValue = MultiRegionJson.obj(
            "id" to JsonValue.Text(id),
            "scenarioID" to JsonValue.Text(scenarioID),
            "description" to JsonValue.Text(description),
            "input" to input.toJson(),
            "expectedSummary" to JsonValue.Text(expectedSummary),
        )

        companion object {
            fun fromJson(json: JsonValue): OvertakeAuditCase {
                val fields = MultiRegionJsonObject(json)
                return OvertakeAuditCase(
                    id = fields.text("id"),
                    scenarioID = fields.text("scenarioID"),
                    description = fields.text("description"),
                    input = OvertakeEvaluationInput.fromJson(fields.value("input")),
                    expectedSummary = fields.text("expectedSummary"),
                )
            }
        }
    }

    const val decisionNumber: Long = 1545
    const val formulaVersion: String = "overtake-loop-priority-v1"

    const val metersPerKilometer: Long = 1_000
    const val secondsPerHour: Long = 3_600
    const val permilleDenominator: Long = 1_000
    const val doubleIslandMinTracks: Long = 4
    const val sidingLengthOverflowToleranceM: Long = 0

    const val defaultPassAheadMarginSec: Long = 45
    const val refugeSwitchClearanceSec: Long = 30
    const val timedTransferWindowSec: Long = 90
    const val refugeReentryHeadwaySec: Long = 60
    const val heavyFreightMinClimbGradePermille: Long = 15
    const val heavyFreightMinClimbLengthM: Long = 3_000
    const val heavyFreightClimbPriorityBonusSec: Long = 40
    const val minEmergencyMainTracks: Long = 1
    const val pocketSidingLockoutThresholdPermille: Long = 1_000
    const val maxUpstreamHoldSec: Long = 600

    val pendingAssumptions = listOf(
        OvertakeAssumption(
            id = "math.metersPerKilometer",
            name = "metersPerKilometer",
            value = 1_000,
            unit = "m",
            provenance = OvertakeAssumptionProvenance.exactMath,
            rationale = "SI unit conversion for integer speed-to-runtime ceiling division."
        ),
        OvertakeAssumption(
            id = "math.secondsPerHour",
            name = "secondsPerHour",
            value = 3_600,
            unit = "s",
            provenance = OvertakeAssumptionProvenance.exactMath,
            rationale = "SI unit conversion: runSec = ceil(distanceM * 3600 / (speedKmh * 1000))."
        ),
        OvertakeAssumption(
            id = "math.permilleDenominator",
            name = "permilleDenominator",
            value = 1_000,
            unit = "permille",
            provenance = OvertakeAssumptionProvenance.exactMath,
            rationale = "Exact denominator for ruling grade and siding occupancy ratios in permille."
        ),
        OvertakeAssumption(
            id = "math.doubleIslandMinTracks",
            name = "doubleIslandMinTracks",
            value = 4,
            unit = "tracks",
            provenance = OvertakeAssumptionProvenance.exactMath,
            rationale = "Minimum 2 main + 2 siding tracks required for bidirectional double-island cross-platform transfer."
        ),
        OvertakeAssumption(
            id = "math.sidingLengthGuard",
            name = "sidingLengthOverflowToleranceM",
            value = 0,
            unit = "m",
            provenance = OvertakeAssumptionProvenance.exactMath,
            rationale = "Strict clearance inequality slowTrainLengthM <= sidingEffectiveLengthM so consist tail never fouls mainline points."
        ),
        OvertakeAssumption(
            id = "default.passAheadMarginSec",
            name = "defaultPassAheadMarginSec",
            value = 45,
            unit = "s",
            provenance = OvertakeAssumptionProvenance.gameDefault,
            rationale = "Minimum express clearance margin at next refuge approach block to permit slow train escape."
        ),
        OvertakeAssumption(
            id = "default.refugeSwitchClearanceSec",
            name = "refugeSwitchClearanceSec",
            value = 30,
            unit = "s",
            provenance = OvertakeAssumptionProvenance.gameDefault,
            rationale = "Turnout throw and signal aspect release time after slow train clears mainline into siding."
        ),
        OvertakeAssumption(
            id = "default.timedTransferWindowSec",
            name = "timedTransferWindowSec",
            value = 90,
            unit = "s",
            provenance = OvertakeAssumptionProvenance.gameDefault,
            rationale = "Minimum cross-platform timed transfer dwell buffer after express arrival before slow train departs."
        ),
        OvertakeAssumption(
            id = "default.refugeReentryHeadwaySec",
            name = "refugeReentryHeadwaySec",
            value = 60,
            unit = "s",
            provenance = OvertakeAssumptionProvenance.gameDefault,
            rationale = "Minimum block clearance delay after express passes/departs before refuged slow train re-enters mainline."
        ),
        OvertakeAssumption(
            id = "default.heavyFreightMinClimbGradePermille",
            name = "heavyFreightMinClimbGradePermille",
            value = 15,
            unit = "permille",
            provenance = OvertakeAssumptionProvenance.gameDefault,
            rationale = "Minimum continuous ruling gradient to grant heavy freight climb-momentum priority bonus."
        ),
        OvertakeAssumption(
            id = "default.heavyFreightMinClimbLengthM",
            name = "heavyFreightMinClimbLengthM",
            value = 3_000,
            unit = "m",
            provenance = OvertakeAssumptionProvenance.gameDefault,
            rationale = "Minimum continuous climb length to grant heavy freight climb-momentum priority bonus."
        ),
        OvertakeAssumption(
            id = "default.heavyFreightClimbPriorityBonusSec",
            name = "heavyFreightClimbPriorityBonusSec",
            value = 40,
            unit = "s",
            provenance = OvertakeAssumptionProvenance.gameDefault,
            rationale = "Escape threshold reduction for heavy freight ahead of a steep continuous climb while keeping margin >= 0."
        ),
        OvertakeAssumption(
            id = "default.minEmergencyMainTracks",
            name = "minEmergencyMainTracks",
            value = 1,
            unit = "tracks",
            provenance = OvertakeAssumptionProvenance.gameDefault,
            rationale = "At least one unobstructed emergency main track must remain free at the refuge station."
        ),
        OvertakeAssumption(
            id = "default.pocketSidingLockoutThresholdPermille",
            name = "pocketSidingLockoutThresholdPermille",
            value = 1_000,
            unit = "permille",
            provenance = OvertakeAssumptionProvenance.gameDefault,
            rationale = "Siding occupancy threshold (1000 permille = full) rejecting further slow trains into pocket loops to prevent deadlock."
        ),
        OvertakeAssumption(
            id = "default.maxUpstreamHoldSec",
            name = "maxUpstreamHoldSec",
            value = 600,
            unit = "s",
            provenance = OvertakeAssumptionProvenance.gameDefault,
            rationale = "Maximum nominal hold before emitting excessiveHoldWarning for dispatcher escalation."
        ),
    )

    val standardScenarios = listOf(
        OvertakeScenarioDescriptor(
            id = "S01",
            region = "JP-Kansai",
            corridor = "JR東海道本線（京都線・高槻）",
            title = "新快速與普通車雙島 4 股緩急對面轉乘（達標與晚到破局）",
            caseIDs = listOf("C01", "C02"),
            ruleFocus = "Cross-platform timed transfer synchronization and late-arrival degradation"
        ),
        OvertakeScenarioDescriptor(
            id = "S02",
            region = "JP-Kansai",
            corridor = "JR東海道本線（神戶線・蘆屋）",
            title = "普通車領先餘裕充足，先跑至下一待避站不拖慢新快速",
            caseIDs = listOf("C03"),
            ruleFocus = "Escape-vs-refuge kinematics with positive pass-ahead margin"
        ),
        OvertakeScenarioDescriptor(
            id = "S03",
            region = "JP-Chubu",
            corridor = "近鐵名古屋線（蟹江）",
            title = "急行超越普通車之先跑門檻邊界（30 s 強制待避 vs 45 s 先跑）",
            caseIDs = listOf("C04", "C05"),
            ruleFocus = "Exact passAheadMarginSec boundary discrimination"
        ),
        OvertakeScenarioDescriptor(
            id = "S04",
            region = "TW-North",
            corridor = "台鐵北部三線（汐止—七堵）",
            title = "EMU3000 新自強通過超越 EMU900 區間車副線純待避",
            caseIDs = listOf("C06"),
            ruleFocus = "High-speed nonstop limited express overtaking 200 m commuter consist"
        ),
        OvertakeScenarioDescriptor(
            id = "S05",
            region = "TW-West",
            corridor = "台鐵西部幹線（樹林雙島站）",
            title = "EMU900 與停站自強號同島緩急接續，保底 90 s 轉乘窗生效",
            caseIDs = listOf("C07"),
            ruleFocus = "timedTransferWindowSec binding over short express dwell"
        ),
        OvertakeScenarioDescriptor(
            id = "S06",
            region = "TW-East",
            corridor = "台鐵北迴線（崇德—和平）",
            title = "380 m 長編貨物列車因 260 m 短側線超限跳站改至 460 m 大站待避",
            caseIDs = listOf("C08"),
            ruleFocus = "Train length vs siding effective length guard with skip-to-far-station fallback"
        ),
        OvertakeScenarioDescriptor(
            id = "S07",
            region = "TW-East",
            corridor = "台鐵北迴線（花蓮北段）",
            title = "420 m 超長貨列遭遇雙站側線有效長皆不足，拒絕進副線前站扣車",
            caseIDs = listOf("C09"),
            ruleFocus = "No eligible siding length anywhere ahead -> upstream hold rejection"
        ),
        OvertakeScenarioDescriptor(
            id = "S08",
            region = "TW-Central",
            corridor = "台鐵山線／北迴連續長坡",
            title = "18‰・4,200 m 連續爬坡段重貨列獲 +40 s 加成先跑 vs 普通車強制待避",
            caseIDs = listOf("C10", "C11"),
            ruleFocus = "Heavy freight continuous climb priority bonus while preserving margin >= 0"
        ),
        OvertakeScenarioDescriptor(
            id = "S09",
            region = "JP-Kansai",
            corridor = "阪急京都線（袋狀待避站）",
            title = "2 股袋狀待避線 1000‰ 滿線拒絕再收慢車，前站扣車防死鎖",
            caseIDs = listOf("C12"),
            ruleFocus = "Pocket-siding full lockout deadlock prevention"
        ),
        OvertakeScenarioDescriptor(
            id = "S10",
            region = "TW-West",
            corridor = "台鐵西部幹線（3 股中型站）",
            title = "非雙島 3 股車站誤設緩急對面轉乘，降級為純待避並告警轉乘破局",
            caseIDs = listOf("C13"),
            ruleFocus = "Two-island >= 4 tracks requirement for timed transfer"
        ),
        OvertakeScenarioDescriptor(
            id = "S11",
            region = "JP-Kanto",
            corridor = "首都圈複線樞紐（正線全佔用）",
            title = "雙正線皆遭佔用違反至少 1 股緊急逃生正線規則，拒絕進站待避",
            caseIDs = listOf("C14"),
            ruleFocus = "Emergency main track preservation guard"
        ),
        OvertakeScenarioDescriptor(
            id = "S12",
            region = "TW-West",
            corridor = "標準速度推算與非法輸入防護",
            title = "非整除距離均速整數上取整推算先跑，與負距離非法輸入拒絕",
            caseIDs = listOf("C15", "C16"),
            ruleFocus = "Exact integer ceiling speed-to-runtime derivation and strict input validation"
        ),
    )

    val standardAuditCases = listOf(
        OvertakeAuditCase(
            id = "C01",
            scenarioID = "S01",
            description = "JR Tokaido Takatsuki: 321 local & 225 Special Rapid synchronized cross-platform timed transfer",
            input = OvertakeEvaluationInput(
                caseID = "C01",
                corridorName = "JR-Tokaido-Kyoto",
                slowTrainClass = TrainServiceClass.local,
                expressTrainClass = TrainServiceClass.express,
                slowTrainLengthM = 140,
                distanceToNextRefugeM = 7_500,
                slowRunToNextRefugeSec = 420,
                expressRunToNextRefugeSec = 270,
                slowAvgSpeedKmh = 65,
                expressAvgSpeedKmh = 100,
                currentLeadSec = 40,
                minHeadwaySec = 120,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 30,
                expressStopsAtCurrentStation = true,
                expressDwellAtCurrentStationSec = 45,
                requestTimedTransfer = true,
                climbGradePermille = 0,
                climbLengthM = 0,
                currentStation = StationRefugeProfile(
                    stationID = "JP-JRW-TAKATSUKI",
                    stationName = "高槻",
                    totalTracks = 4,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 2,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 260,
                    isDoubleIslandPlatform = true,
                    isPocketSiding = false
                ),
                nextRefugeStation = null
            ),
            expectedSummary = "status=okTimedTransferRefuge|action=timedTransferRefuge|hold=145|margin=-215|flags=crossPlatformTransferGuaranteed"
        ),
        OvertakeAuditCase(
            id = "C02",
            scenarioID = "S01",
            description = "JR Tokaido Takatsuki: local arrives 20 s after Special Rapid -> timed transfer broken, degraded to pass-through refuge",
            input = OvertakeEvaluationInput(
                caseID = "C02",
                corridorName = "JR-Tokaido-Kyoto",
                slowTrainClass = TrainServiceClass.local,
                expressTrainClass = TrainServiceClass.express,
                slowTrainLengthM = 140,
                distanceToNextRefugeM = 7_500,
                slowRunToNextRefugeSec = 420,
                expressRunToNextRefugeSec = 270,
                slowAvgSpeedKmh = 65,
                expressAvgSpeedKmh = 100,
                currentLeadSec = -20,
                minHeadwaySec = 120,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 30,
                expressStopsAtCurrentStation = true,
                expressDwellAtCurrentStationSec = 45,
                requestTimedTransfer = true,
                climbGradePermille = 0,
                climbLengthM = 0,
                currentStation = StationRefugeProfile(
                    stationID = "JP-JRW-TAKATSUKI",
                    stationName = "高槻",
                    totalTracks = 4,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 2,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 260,
                    isDoubleIslandPlatform = true,
                    isPocketSiding = false
                ),
                nextRefugeStation = null
            ),
            expectedSummary = "status=degradedTransferBrokenToPassRefuge|action=passThroughRefuge|hold=85|margin=-275|flags=timedTransferBroken"
        ),
        OvertakeAuditCase(
            id = "C03",
            scenarioID = "S02",
            description = "JR Tokaido Ashiya: local holds +60 s margin over Special Rapid -> escapes to next refuge",
            input = OvertakeEvaluationInput(
                caseID = "C03",
                corridorName = "JR-Tokaido-Kobe",
                slowTrainClass = TrainServiceClass.local,
                expressTrainClass = TrainServiceClass.express,
                slowTrainLengthM = 140,
                distanceToNextRefugeM = 6_000,
                slowRunToNextRefugeSec = 360,
                expressRunToNextRefugeSec = 240,
                slowAvgSpeedKmh = 60,
                expressAvgSpeedKmh = 90,
                currentLeadSec = 330,
                minHeadwaySec = 120,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 30,
                expressStopsAtCurrentStation = false,
                expressDwellAtCurrentStationSec = 0,
                requestTimedTransfer = false,
                climbGradePermille = 0,
                climbLengthM = 0,
                currentStation = StationRefugeProfile(
                    stationID = "JP-JRW-ASHIYA",
                    stationName = "蘆屋",
                    totalTracks = 4,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 2,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 260,
                    isDoubleIslandPlatform = true,
                    isPocketSiding = false
                ),
                nextRefugeStation = null
            ),
            expectedSummary = "status=okEscapeAhead|action=escapeToNextRefuge|hold=0|margin=60|flags=none"
        ),
        OvertakeAuditCase(
            id = "C04",
            scenarioID = "S03",
            description = "Kintetsu Nagoya Kanie: express behind local with +30 s margin (< 45 s threshold) -> mandatory refuge",
            input = OvertakeEvaluationInput(
                caseID = "C04",
                corridorName = "Kintetsu-Nagoya",
                slowTrainClass = TrainServiceClass.local,
                expressTrainClass = TrainServiceClass.express,
                slowTrainLengthM = 84,
                distanceToNextRefugeM = 8_200,
                slowRunToNextRefugeSec = 510,
                expressRunToNextRefugeSec = 330,
                slowAvgSpeedKmh = 58,
                expressAvgSpeedKmh = 90,
                currentLeadSec = 360,
                minHeadwaySec = 120,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 30,
                expressStopsAtCurrentStation = false,
                expressDwellAtCurrentStationSec = 0,
                requestTimedTransfer = false,
                climbGradePermille = 0,
                climbLengthM = 0,
                currentStation = StationRefugeProfile(
                    stationID = "JP-KINTETSU-KANIE",
                    stationName = "蟹江",
                    totalTracks = 4,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 2,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 180,
                    isDoubleIslandPlatform = true,
                    isPocketSiding = false
                ),
                nextRefugeStation = null
            ),
            expectedSummary = "status=okPassThroughRefuge|action=passThroughRefuge|hold=420|margin=30|flags=none"
        ),
        OvertakeAuditCase(
            id = "C05",
            scenarioID = "S03",
            description = "Kintetsu Nagoya Kanie: exact +45 s margin boundary -> local permitted to escape ahead",
            input = OvertakeEvaluationInput(
                caseID = "C05",
                corridorName = "Kintetsu-Nagoya",
                slowTrainClass = TrainServiceClass.local,
                expressTrainClass = TrainServiceClass.express,
                slowTrainLengthM = 84,
                distanceToNextRefugeM = 8_200,
                slowRunToNextRefugeSec = 510,
                expressRunToNextRefugeSec = 330,
                slowAvgSpeedKmh = 58,
                expressAvgSpeedKmh = 90,
                currentLeadSec = 375,
                minHeadwaySec = 120,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 30,
                expressStopsAtCurrentStation = false,
                expressDwellAtCurrentStationSec = 0,
                requestTimedTransfer = false,
                climbGradePermille = 0,
                climbLengthM = 0,
                currentStation = StationRefugeProfile(
                    stationID = "JP-KINTETSU-KANIE",
                    stationName = "蟹江",
                    totalTracks = 4,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 2,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 180,
                    isDoubleIslandPlatform = true,
                    isPocketSiding = false
                ),
                nextRefugeStation = null
            ),
            expectedSummary = "status=okEscapeAhead|action=escapeToNextRefuge|hold=0|margin=45|flags=none"
        ),
        OvertakeAuditCase(
            id = "C06",
            scenarioID = "S04",
            description = "TRA Northern 3-Track Xizhi: nonstop EMU3000 overtakes 200 m EMU900 local in siding",
            input = OvertakeEvaluationInput(
                caseID = "C06",
                corridorName = "TRA-North-ThreeTrack",
                slowTrainClass = TrainServiceClass.local,
                expressTrainClass = TrainServiceClass.limitedExpress,
                slowTrainLengthM = 200,
                distanceToNextRefugeM = 6_400,
                slowRunToNextRefugeSec = 390,
                expressRunToNextRefugeSec = 210,
                slowAvgSpeedKmh = 60,
                expressAvgSpeedKmh = 110,
                currentLeadSec = 240,
                minHeadwaySec = 150,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 40,
                expressStopsAtCurrentStation = false,
                expressDwellAtCurrentStationSec = 0,
                requestTimedTransfer = false,
                climbGradePermille = 4,
                climbLengthM = 1_200,
                currentStation = StationRefugeProfile(
                    stationID = "TW-TRA-XIZHI",
                    stationName = "汐止",
                    totalTracks = 3,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 1,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 260,
                    isDoubleIslandPlatform = false,
                    isPocketSiding = false
                ),
                nextRefugeStation = null
            ),
            expectedSummary = "status=okPassThroughRefuge|action=passThroughRefuge|hold=300|margin=-120|flags=none"
        ),
        OvertakeAuditCase(
            id = "C07",
            scenarioID = "S05",
            description = "TRA Western Trunk Shulin: EMU900 & stopping limited express timed transfer with 90 s window actively binding",
            input = OvertakeEvaluationInput(
                caseID = "C07",
                corridorName = "TRA-Western-Trunk",
                slowTrainClass = TrainServiceClass.local,
                expressTrainClass = TrainServiceClass.limitedExpress,
                slowTrainLengthM = 200,
                distanceToNextRefugeM = 9_000,
                slowRunToNextRefugeSec = 540,
                expressRunToNextRefugeSec = 330,
                slowAvgSpeedKmh = 60,
                expressAvgSpeedKmh = 98,
                currentLeadSec = 50,
                minHeadwaySec = 150,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 40,
                expressStopsAtCurrentStation = true,
                expressDwellAtCurrentStationSec = 20,
                requestTimedTransfer = true,
                climbGradePermille = 0,
                climbLengthM = 0,
                currentStation = StationRefugeProfile(
                    stationID = "TW-TRA-SHULIN",
                    stationName = "樹林",
                    totalTracks = 4,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 2,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 320,
                    isDoubleIslandPlatform = true,
                    isPocketSiding = false
                ),
                nextRefugeStation = null
            ),
            expectedSummary = "status=okTimedTransferRefuge|action=timedTransferRefuge|hold=140|margin=-320|flags=crossPlatformTransferGuaranteed"
        ),
        OvertakeAuditCase(
            id = "C08",
            scenarioID = "S06",
            description = "TRA North-Link Chongde->Heping: 380 m freight exceeds 260 m short siding, skips to 460 m Heping loop",
            input = OvertakeEvaluationInput(
                caseID = "C08",
                corridorName = "TRA-North-Link",
                slowTrainClass = TrainServiceClass.freightHeavy,
                expressTrainClass = TrainServiceClass.limitedExpress,
                slowTrainLengthM = 380,
                distanceToNextRefugeM = 11_000,
                slowRunToNextRefugeSec = 720,
                expressRunToNextRefugeSec = 420,
                slowAvgSpeedKmh = 55,
                expressAvgSpeedKmh = 95,
                currentLeadSec = 360,
                minHeadwaySec = 150,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 0,
                expressStopsAtCurrentStation = false,
                expressDwellAtCurrentStationSec = 0,
                requestTimedTransfer = false,
                climbGradePermille = 8,
                climbLengthM = 1_500,
                currentStation = StationRefugeProfile(
                    stationID = "TW-TRA-CHONGDE",
                    stationName = "崇德",
                    totalTracks = 3,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 1,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 260,
                    isDoubleIslandPlatform = false,
                    isPocketSiding = false
                ),
                nextRefugeStation = StationRefugeProfile(
                    stationID = "TW-TRA-HEPING",
                    stationName = "和平",
                    totalTracks = 4,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 2,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 460,
                    isDoubleIslandPlatform = false,
                    isPocketSiding = false
                )
            ),
            expectedSummary = "status=okSkipShortSidingToNext|action=skipToNextLongSiding|hold=0|margin=-120|flags=sidingLengthExceeded,skipShortSidingToFarStation,expressCautionedBehindFreight"
        ),
        OvertakeAuditCase(
            id = "C09",
            scenarioID = "S07",
            description = "TRA North-Link: 420 m freight exceeds both current 280 m and next 360 m sidings -> rejected, hold upstream",
            input = OvertakeEvaluationInput(
                caseID = "C09",
                corridorName = "TRA-North-Link",
                slowTrainClass = TrainServiceClass.freightHeavy,
                expressTrainClass = TrainServiceClass.limitedExpress,
                slowTrainLengthM = 420,
                distanceToNextRefugeM = 10_000,
                slowRunToNextRefugeSec = 660,
                expressRunToNextRefugeSec = 380,
                slowAvgSpeedKmh = 55,
                expressAvgSpeedKmh = 95,
                currentLeadSec = 240,
                minHeadwaySec = 150,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 0,
                expressStopsAtCurrentStation = false,
                expressDwellAtCurrentStationSec = 0,
                requestTimedTransfer = false,
                climbGradePermille = 5,
                climbLengthM = 1_000,
                currentStation = StationRefugeProfile(
                    stationID = "TW-TRA-XINBO",
                    stationName = "新城短側線",
                    totalTracks = 3,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 1,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 280,
                    isDoubleIslandPlatform = false,
                    isPocketSiding = false
                ),
                nextRefugeStation = StationRefugeProfile(
                    stationID = "TW-TRA-JINGMEI",
                    stationName = "景美側線",
                    totalTracks = 3,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 1,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 360,
                    isDoubleIslandPlatform = false,
                    isPocketSiding = false
                )
            ),
            expectedSummary = "status=rejectedAllSidingsExceededLength|action=holdAtUpstreamStation|hold=300|margin=-220|flags=sidingLengthExceeded"
        ),
        OvertakeAuditCase(
            id = "C10",
            scenarioID = "S08",
            description = "TRA Mountain Line 18 permille 4200 m climb: 340 m heavy freight gets +40 s bonus at +18 s margin -> escapes",
            input = OvertakeEvaluationInput(
                caseID = "C10",
                corridorName = "TRA-Mountain-Line",
                slowTrainClass = TrainServiceClass.freightHeavy,
                expressTrainClass = TrainServiceClass.limitedExpress,
                slowTrainLengthM = 340,
                distanceToNextRefugeM = 8_000,
                slowRunToNextRefugeSec = 540,
                expressRunToNextRefugeSec = 340,
                slowAvgSpeedKmh = 54,
                expressAvgSpeedKmh = 85,
                currentLeadSec = 398,
                minHeadwaySec = 150,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 0,
                expressStopsAtCurrentStation = false,
                expressDwellAtCurrentStationSec = 0,
                requestTimedTransfer = false,
                climbGradePermille = 18,
                climbLengthM = 4_200,
                currentStation = StationRefugeProfile(
                    stationID = "TW-TRA-MIAOLI",
                    stationName = "苗栗",
                    totalTracks = 4,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 2,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 420,
                    isDoubleIslandPlatform = false,
                    isPocketSiding = false
                ),
                nextRefugeStation = null
            ),
            expectedSummary = "status=okEscapeAhead|action=escapeToNextRefuge|hold=0|margin=18|flags=heavyFreightClimbPriorityApplied"
        ),
        OvertakeAuditCase(
            id = "C11",
            scenarioID = "S08",
            description = "TRA Mountain Line 18 permille 4200 m climb: passenger local gets no freight bonus at +18 s margin -> mandatory refuge",
            input = OvertakeEvaluationInput(
                caseID = "C11",
                corridorName = "TRA-Mountain-Line",
                slowTrainClass = TrainServiceClass.local,
                expressTrainClass = TrainServiceClass.limitedExpress,
                slowTrainLengthM = 160,
                distanceToNextRefugeM = 8_000,
                slowRunToNextRefugeSec = 540,
                expressRunToNextRefugeSec = 340,
                slowAvgSpeedKmh = 54,
                expressAvgSpeedKmh = 85,
                currentLeadSec = 398,
                minHeadwaySec = 150,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 0,
                expressStopsAtCurrentStation = false,
                expressDwellAtCurrentStationSec = 0,
                requestTimedTransfer = false,
                climbGradePermille = 18,
                climbLengthM = 4_200,
                currentStation = StationRefugeProfile(
                    stationID = "TW-TRA-MIAOLI",
                    stationName = "苗栗",
                    totalTracks = 4,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 2,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 420,
                    isDoubleIslandPlatform = false,
                    isPocketSiding = false
                ),
                nextRefugeStation = null
            ),
            expectedSummary = "status=okPassThroughRefuge|action=passThroughRefuge|hold=458|margin=18|flags=none"
        ),
        OvertakeAuditCase(
            id = "C12",
            scenarioID = "S09",
            description = "Hankyu Kyoto pocket siding 2/2 full (1000 permille) -> lockout triggers upstream hold to prevent deadlock",
            input = OvertakeEvaluationInput(
                caseID = "C12",
                corridorName = "Hankyu-Kyoto",
                slowTrainClass = TrainServiceClass.local,
                expressTrainClass = TrainServiceClass.limitedExpress,
                slowTrainLengthM = 160,
                distanceToNextRefugeM = 7_000,
                slowRunToNextRefugeSec = 450,
                expressRunToNextRefugeSec = 270,
                slowAvgSpeedKmh = 56,
                expressAvgSpeedKmh = 94,
                currentLeadSec = 180,
                minHeadwaySec = 120,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 30,
                expressStopsAtCurrentStation = false,
                expressDwellAtCurrentStationSec = 0,
                requestTimedTransfer = false,
                climbGradePermille = 0,
                climbLengthM = 0,
                currentStation = StationRefugeProfile(
                    stationID = "JP-HANKYU-SOJIJI-POCKET",
                    stationName = "袋狀待避站",
                    totalTracks = 4,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 2,
                    occupiedSidingTracks = 2,
                    sidingEffectiveLengthM = 220,
                    isDoubleIslandPlatform = false,
                    isPocketSiding = true
                ),
                nextRefugeStation = null
            ),
            expectedSummary = "status=okUpstreamHoldDeadlockGuard|action=holdAtUpstreamStation|hold=240|margin=-150|flags=sidingFullLockout,pocketSidingBlocked"
        ),
        OvertakeAuditCase(
            id = "C13",
            scenarioID = "S10",
            description = "TRA 3-track station requested timed transfer -> lacks double-island 4 tracks, degrades to pass-through refuge",
            input = OvertakeEvaluationInput(
                caseID = "C13",
                corridorName = "TRA-Western-Trunk",
                slowTrainClass = TrainServiceClass.local,
                expressTrainClass = TrainServiceClass.limitedExpress,
                slowTrainLengthM = 200,
                distanceToNextRefugeM = 7_200,
                slowRunToNextRefugeSec = 440,
                expressRunToNextRefugeSec = 260,
                slowAvgSpeedKmh = 59,
                expressAvgSpeedKmh = 100,
                currentLeadSec = 90,
                minHeadwaySec = 150,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 35,
                expressStopsAtCurrentStation = true,
                expressDwellAtCurrentStationSec = 30,
                requestTimedTransfer = true,
                climbGradePermille = 0,
                climbLengthM = 0,
                currentStation = StationRefugeProfile(
                    stationID = "TW-TRA-YANGMEI",
                    stationName = "楊梅",
                    totalTracks = 3,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 1,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 260,
                    isDoubleIslandPlatform = false,
                    isPocketSiding = false
                ),
                nextRefugeStation = null
            ),
            expectedSummary = "status=degradedTransferBrokenToPassRefuge|action=passThroughRefuge|hold=180|margin=-240|flags=timedTransferBroken"
        ),
        OvertakeAuditCase(
            id = "C14",
            scenarioID = "S11",
            description = "Metro double-track hub with both main tracks occupied -> violates minEmergencyMainTracks = 1",
            input = OvertakeEvaluationInput(
                caseID = "C14",
                corridorName = "JP-Kanto-Trunk",
                slowTrainClass = TrainServiceClass.local,
                expressTrainClass = TrainServiceClass.express,
                slowTrainLengthM = 160,
                distanceToNextRefugeM = 6_000,
                slowRunToNextRefugeSec = 360,
                expressRunToNextRefugeSec = 240,
                slowAvgSpeedKmh = 60,
                expressAvgSpeedKmh = 90,
                currentLeadSec = 120,
                minHeadwaySec = 120,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 30,
                expressStopsAtCurrentStation = false,
                expressDwellAtCurrentStationSec = 0,
                requestTimedTransfer = false,
                climbGradePermille = 0,
                climbLengthM = 0,
                currentStation = StationRefugeProfile(
                    stationID = "JP-KANTO-CONGESTED",
                    stationName = "正線佔滿樞紐",
                    totalTracks = 4,
                    mainTracks = 2,
                    occupiedMainTracks = 2,
                    sidingTracks = 2,
                    occupiedSidingTracks = 1,
                    sidingEffectiveLengthM = 260,
                    isDoubleIslandPlatform = true,
                    isPocketSiding = false
                ),
                nextRefugeStation = null
            ),
            expectedSummary = "status=rejectedNoEmergencyMainTrack|action=holdAtUpstreamStation|hold=0|margin=-150|flags=emergencyMainTrackViolated"
        ),
        OvertakeAuditCase(
            id = "C15",
            scenarioID = "S12",
            description = "Exact integer ceiling speed-to-runtime derivation (5500 m at 64 vs 95 km/h -> 310 s vs 209 s) -> escapes with +59 s margin",
            input = OvertakeEvaluationInput(
                caseID = "C15",
                corridorName = "TRA-Western-Derived",
                slowTrainClass = TrainServiceClass.local,
                expressTrainClass = TrainServiceClass.rapid,
                slowTrainLengthM = 160,
                distanceToNextRefugeM = 5_500,
                slowRunToNextRefugeSec = 0,
                expressRunToNextRefugeSec = 0,
                slowAvgSpeedKmh = 64,
                expressAvgSpeedKmh = 95,
                currentLeadSec = 310,
                minHeadwaySec = 120,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 30,
                expressStopsAtCurrentStation = false,
                expressDwellAtCurrentStationSec = 0,
                requestTimedTransfer = false,
                climbGradePermille = 0,
                climbLengthM = 0,
                currentStation = StationRefugeProfile(
                    stationID = "TW-TRA-TAOYUAN",
                    stationName = "桃園",
                    totalTracks = 4,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 2,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 260,
                    isDoubleIslandPlatform = true,
                    isPocketSiding = false
                ),
                nextRefugeStation = null
            ),
            expectedSummary = "status=okEscapeAhead|action=escapeToNextRefuge|hold=0|margin=59|flags=none"
        ),
        OvertakeAuditCase(
            id = "C16",
            scenarioID = "S12",
            description = "Invalid negative distanceToNextRefugeM (-500 m) -> rejected deterministically",
            input = OvertakeEvaluationInput(
                caseID = "C16",
                corridorName = "Validation-Guard",
                slowTrainClass = TrainServiceClass.local,
                expressTrainClass = TrainServiceClass.express,
                slowTrainLengthM = 160,
                distanceToNextRefugeM = -500,
                slowRunToNextRefugeSec = 300,
                expressRunToNextRefugeSec = 200,
                slowAvgSpeedKmh = 60,
                expressAvgSpeedKmh = 90,
                currentLeadSec = 180,
                minHeadwaySec = 120,
                passAheadMarginSec = 45,
                switchClearanceSec = 30,
                slowScheduledDwellSec = 30,
                expressStopsAtCurrentStation = false,
                expressDwellAtCurrentStationSec = 0,
                requestTimedTransfer = false,
                climbGradePermille = 0,
                climbLengthM = 0,
                currentStation = StationRefugeProfile(
                    stationID = "TW-TRA-TAOYUAN",
                    stationName = "桃園",
                    totalTracks = 4,
                    mainTracks = 2,
                    occupiedMainTracks = 0,
                    sidingTracks = 2,
                    occupiedSidingTracks = 0,
                    sidingEffectiveLengthM = 260,
                    isDoubleIslandPlatform = true,
                    isPocketSiding = false
                ),
                nextRefugeStation = null
            ),
            expectedSummary = "status=rejectedInvalidInput|action=rejectInput|hold=0|margin=0|flags=invalidDistance"
        ),
    )
}
