package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.IndustryFreightChainSpec as Spec

/*
 * Decision 2263: pure-integer, stateless state machine for 1.1 industry freight
 * supply chains and regional contract campaigns, rule by rule identical to
 * iOS's (Sources/GamePresentation/IndustryFreightChainEngine.swift).
 *
 * Every function is pure, deterministic, order-independent and operates on
 * whole integers (Long, Int, ULong) and permille ratios alone — zero
 * floating-point arithmetic, zero mutation of GameCore or saves.
 */

/** Observed operational snapshot for one stage of a supply chain recipe. */
internal data class IndustryFreightStageObservation(
    val stageIndex: Int,
    val sourceSupplyTons: Long,
    val transportCapacityTons: Long,
    val destinationDemandTons: Long,
    val destinationStockTons: Long = 0L,
    val destinationStorageCapTons: Long = 2_000L,
    val transferHops: Long = 0L,
    val usesDedicatedTransferHub: Boolean = false,
    val transferCongestionPermille: Long = 0L,
)

/** Persisted best completion record for one campaign chapter. */
internal data class IndustryFreightCampaignRecord(
    val chapterID: String,
    val bestGrade: IndustryFreightContractGrade,
    val bestElapsedDays: Long,
    val bestDeliveredTons: Long,
)

/** Complete stateless input to evaluate one regional freight contract. */
internal data class IndustryFreightContractInput(
    val chapterID: String,
    val elapsedDays: Long,
    val deliveredFinalTonsSoFar: Long = 0L,
    val stageObservations: List<IndustryFreightStageObservation>,
)

/** One bottleneck alert raised during supply-chain or contract evaluation. */
internal data class IndustryFreightBottleneckAlert(
    val stageIndex: Int,
    val kind: IndustryFreightBottleneckKind,
    val severity: IndustryFreightAlertSeverity,
    val metricPermille: Long,
    val shortfallTons: Long,
)

/** Pure-integer flow, conservation, transfer bonus and bottleneck output for one recipe stage. */
internal data class IndustryFreightStageEvaluation(
    val stageIndex: Int,
    val availableSupplyTons: Long,
    val rawHauledTons: Long,
    val deliveredTons: Long,
    val spilledTons: Long,
    val unshippedSupplyTons: Long,
    val unmetDemandTons: Long,
    val producedOutputTons: Long,
    val conversionLossTons: Long,
    val demandFulfillmentPermille: Long,
    val capacityUtilizationPermille: Long,
    val storageOccupancyPermille: Long,
    val transferBonusPermille: Long,
    val baseCredits: Long,
    val adjustedCredits: Long,
    val alerts: List<IndustryFreightBottleneckAlert>,
) {
    val conservesMass: Boolean
        get() = availableSupplyTons == rawHauledTons + unshippedSupplyTons &&
            rawHauledTons == deliveredTons + spilledTons &&
            deliveredTons == producedOutputTons + conversionLossTons &&
            deliveredTons >= 0L &&
            spilledTons >= 0L &&
            unshippedSupplyTons >= 0L &&
            producedOutputTons >= 0L &&
            conversionLossTons >= 0L
}

/** Pure-integer multi-stage supply chain evaluation. */
internal data class IndustryFreightChainEvaluation(
    val recipeID: String,
    val stages: List<IndustryFreightStageEvaluation>,
    val finalOutputTons: Long,
    val totalDeliveredTons: Long,
    val totalSpilledTons: Long,
    val totalUnshippedTons: Long,
    val isChainUnbroken: Boolean,
    val totalBaseCredits: Long,
    val chainBonusCredits: Long,
    val totalCredits: Long,
    val effectiveTransferBonusPermille: Long,
    val alerts: List<IndustryFreightBottleneckAlert>,
)

/** Pure-integer contract deadline and S/A/B/C grading evaluation. */
internal data class IndustryFreightContractEvaluation(
    val chapterID: String,
    val region: IndustryFreightRegion,
    val recipeID: String,
    val chain: IndustryFreightChainEvaluation,
    val totalDeliveredFinalTons: Long,
    val targetFinalTons: Long,
    val progressPermille: Long,
    val elapsedDays: Long,
    val deadlineDays: Long,
    val remainingDays: Long,
    val earlyMarginPermille: Long,
    val status: IndustryFreightContractStatus,
    val grade: IndustryFreightContractGrade,
    val earnedPoints: Long,
    val contractRewardCredits: Long,
    val totalEarnedCredits: Long,
    val criticalAlertCount: Int,
    val warningAlertCount: Int,
    val alerts: List<IndustryFreightBottleneckAlert>,
)

/** Unlock and mastery state of one campaign chapter. */
internal data class IndustryFreightChapterState(
    val chapter: IndustryFreightChapterSpec,
    val unlockStatus: IndustryFreightChapterUnlockStatus,
    val bestGrade: IndustryFreightContractGrade,
    val bestElapsedDays: Long?,
    val bestDeliveredTons: Long,
    val earnedPoints: Long,
    val missingPrerequisiteChapterID: String?,
    val missingRegionPoints: Long,
    val missingTotalPoints: Long,
)

/** Aggregated campaign progress for one active region. */
internal data class IndustryFreightRegionCampaignProgress(
    val region: IndustryFreightRegion,
    val completedChapters: Int,
    val totalChapters: Int,
    val earnedPoints: Long,
    val maxPoints: Long,
    val completionPermille: Long,
    val pointsPermille: Long,
    val nextUnlockedChapterID: String?,
)

/** Whole-campaign unlock progression across all active regions. */
internal data class IndustryFreightCampaignProgress(
    val chapters: List<IndustryFreightChapterState>,
    val regions: List<IndustryFreightRegionCampaignProgress>,
    val completedChapters: Int,
    val totalChapters: Int,
    val earnedPoints: Long,
    val maxPoints: Long,
    val completionPermille: Long,
    val pointsPermille: Long,
    val rank: IndustryFreightCampaignRank,
    val recommendedChapterID: String?,
)

/** UTF-8 unsigned byte order, matching Swift's `String.utf8.lexicographicallyPrecedes`. */
private val utf8Order = Comparator<String> { a, b ->
    val x = a.encodeToByteArray()
    val y = b.encodeToByteArray()
    val mismatch = (0 until minOf(x.size, y.size)).firstOrNull { x[it] != y[it] }
    if (mismatch == null) x.size.compareTo(y.size) else x[mismatch].toUByte().compareTo(y[mismatch].toUByte())
}

private val alertOrder = Comparator<IndustryFreightBottleneckAlert> { lhs, rhs ->
    if (lhs.severity != rhs.severity) return@Comparator rhs.severity.rawValue.compareTo(lhs.severity.rawValue)
    if (lhs.stageIndex != rhs.stageIndex) return@Comparator lhs.stageIndex.compareTo(rhs.stageIndex)
    if (lhs.kind != rhs.kind) return@Comparator lhs.kind.order.compareTo(rhs.kind.order)
    if (lhs.metricPermille != rhs.metricPermille) return@Comparator rhs.metricPermille.compareTo(lhs.metricPermille)
    rhs.shortfallTons.compareTo(lhs.shortfallTons)
}

internal object IndustryFreightChainEngine {
    private fun clamp(value: Long, lower: Long, upper: Long): Long = when {
        value < lower -> lower
        value > upper -> upper
        else -> value
    }

    private fun clampedAdd(a: Long, b: Long, upper: Long): Long {
        val lhs = clamp(a, 0L, upper)
        val rhs = clamp(b, 0L, upper)
        val room = upper - lhs
        return if (rhs >= room) upper else lhs + rhs
    }

    private fun permille(part: Long, whole: Long): Long {
        if (whole <= 0L || part <= 0L) return 0L
        val clampedPart = minOf(part, whole)
        return clampedPart * Spec.PERMILLE_SCALE / whole
    }

    // 1. Multi-Stage Supply Chain Evaluation

    fun evaluateChain(
        recipe: IndustryFreightRecipeSpec,
        observations: List<IndustryFreightStageObservation>,
    ): IndustryFreightChainEvaluation {
        val obsByStage = mutableMapOf<Int, IndustryFreightStageObservation>()
        for (item in observations) {
            obsByStage[item.stageIndex] = item
        }

        val evaluatedStages = mutableListOf<IndustryFreightStageEvaluation>()
        val allAlerts = mutableListOf<IndustryFreightBottleneckAlert>()
        var previousOutputTons = 0L
        var totalDeliveredTons = 0L
        var totalSpilledTons = 0L
        var totalUnshippedTons = 0L
        var totalBaseCredits = 0L
        var totalAdjustedCredits = 0L
        var isChainUnbroken = recipe.stages.isNotEmpty()

        for (stage in recipe.stages) {
            val obs = obsByStage[stage.stageIndex] ?: IndustryFreightStageObservation(
                stageIndex = stage.stageIndex,
                sourceSupplyTons = 0L,
                transportCapacityTons = 0L,
                destinationDemandTons = 0L,
                destinationStockTons = 0L,
                destinationStorageCapTons = 0L,
                transferHops = 0L,
                usesDedicatedTransferHub = false,
                transferCongestionPermille = 0L,
            )

            val localSupply = clamp(obs.sourceSupplyTons, 0L, Spec.MAX_TONS)
            val availableSupply = if (stage.stageIndex == 0) {
                localSupply
            } else {
                clampedAdd(previousOutputTons, localSupply, Spec.MAX_TONS)
            }

            val transportCap = clamp(obs.transportCapacityTons, 0L, Spec.MAX_TONS)
            val demand = clamp(obs.destinationDemandTons, 0L, Spec.MAX_TONS)
            val stock = clamp(obs.destinationStockTons, 0L, Spec.MAX_TONS)
            val storageCap = clamp(obs.destinationStorageCapTons, 0L, Spec.MAX_TONS)
            val hops = clamp(obs.transferHops, 0L, Spec.MAX_HOPS)
            val congestion = clamp(obs.transferCongestionPermille, 0L, Spec.MAX_CONGESTION_PERMILLE)

            val freeSpace = maxOf(0L, storageCap - stock)
            val rawHauled = minOf(availableSupply, transportCap)
            val absorbable = clampedAdd(demand, freeSpace, Spec.MAX_TONS)
            val delivered = minOf(rawHauled, absorbable)
            val spilled = rawHauled - delivered
            val unshipped = availableSupply - rawHauled
            val unmetDemand = maxOf(0L, demand - delivered)

            val yieldPermille = clamp(stage.yieldPermille, 0L, Spec.PERMILLE_SCALE)
            val producedOutput = delivered * yieldPermille / Spec.PERMILLE_SCALE
            val conversionLoss = delivered - producedOutput

            val demandFulfillment = permille(delivered, demand)
            val capacityUtilization = permille(rawHauled, transportCap)
            val addedToStorage = maxOf(0L, delivered - demand)
            val endingStock = clampedAdd(stock, addedToStorage, Spec.MAX_TONS)
            val storageOccupancy = if (storageCap > 0L) {
                permille(minOf(endingStock, storageCap), storageCap)
            } else {
                Spec.PERMILLE_SCALE
            }

            val transferBonus = stageTransferBonusPermille(
                stage = stage,
                deliveredTons = delivered,
                hops = hops,
                usesDedicatedTransferHub = obs.usesDedicatedTransferHub,
                congestionPermille = congestion,
            )

            val unitValue = clamp(stage.baseValuePerTon, 0L, Spec.PERMILLE_SCALE)
            val baseCredits = minOf(Spec.MAX_CREDITS, delivered * unitValue)
            val netMultiplier = Spec.PERMILLE_SCALE + transferBonus
            val adjustedCredits = minOf(Spec.MAX_CREDITS, baseCredits * netMultiplier / Spec.PERMILLE_SCALE)

            val stageAlerts = mutableListOf<IndustryFreightBottleneckAlert>()
            if (demand > 0L && availableSupply < demand) {
                val supplyRatio = permille(availableSupply, demand)
                if (supplyRatio < Spec.STARVATION_WARNING_PERMILLE) {
                    val severity = if (availableSupply == 0L || supplyRatio < Spec.STARVATION_CRITICAL_PERMILLE) {
                        IndustryFreightAlertSeverity.CRITICAL
                    } else {
                        IndustryFreightAlertSeverity.WARNING
                    }
                    stageAlerts += IndustryFreightBottleneckAlert(
                        stageIndex = stage.stageIndex,
                        kind = IndustryFreightBottleneckKind.UPSTREAM_STARVATION,
                        severity = severity,
                        metricPermille = supplyRatio,
                        shortfallTons = demand - availableSupply,
                    )
                }
            }

            if (availableSupply > transportCap && unshipped > 0L) {
                val capRatio = permille(transportCap, availableSupply)
                if (capRatio < Spec.CAPACITY_WARNING_PERMILLE) {
                    val severity = if (transportCap == 0L || capRatio < Spec.CAPACITY_CRITICAL_PERMILLE) {
                        IndustryFreightAlertSeverity.CRITICAL
                    } else {
                        IndustryFreightAlertSeverity.WARNING
                    }
                    stageAlerts += IndustryFreightBottleneckAlert(
                        stageIndex = stage.stageIndex,
                        kind = IndustryFreightBottleneckKind.CAPACITY_SHORTFALL,
                        severity = severity,
                        metricPermille = capRatio,
                        shortfallTons = unshipped,
                    )
                }
            }

            if (spilled > 0L || storageCap == 0L || storageOccupancy >= Spec.SATURATION_WARNING_PERMILLE) {
                val severity = if (spilled > 0L || storageCap == 0L) {
                    IndustryFreightAlertSeverity.CRITICAL
                } else {
                    IndustryFreightAlertSeverity.WARNING
                }
                stageAlerts += IndustryFreightBottleneckAlert(
                    stageIndex = stage.stageIndex,
                    kind = IndustryFreightBottleneckKind.DOWNSTREAM_SATURATION,
                    severity = severity,
                    metricPermille = storageOccupancy,
                    shortfallTons = spilled,
                )
            }

            if (congestion >= Spec.CONGESTION_WARNING_PERMILLE || hops > Spec.MAX_EFFICIENT_HOPS) {
                val isCritical = congestion >= Spec.CONGESTION_CRITICAL_PERMILLE || hops > Spec.EXCESS_HOP_CRITICAL_THRESHOLD
                val metric = if (congestion >= Spec.CONGESTION_WARNING_PERMILLE) {
                    congestion
                } else {
                    hops * Spec.PERMILLE_SCALE / Spec.MAX_EFFICIENT_HOPS
                }
                stageAlerts += IndustryFreightBottleneckAlert(
                    stageIndex = stage.stageIndex,
                    kind = IndustryFreightBottleneckKind.TRANSFER_CONGESTION,
                    severity = if (isCritical) IndustryFreightAlertSeverity.CRITICAL else IndustryFreightAlertSeverity.WARNING,
                    metricPermille = metric,
                    shortfallTons = 0L,
                )
            }

            stageAlerts.sortWith(alertOrder)

            if (delivered == 0L || demandFulfillment < Spec.UNBROKEN_CHAIN_MIN_FULFILLMENT_PERMILLE) {
                isChainUnbroken = false
            }

            val stageEval = IndustryFreightStageEvaluation(
                stageIndex = stage.stageIndex,
                availableSupplyTons = availableSupply,
                rawHauledTons = rawHauled,
                deliveredTons = delivered,
                spilledTons = spilled,
                unshippedSupplyTons = unshipped,
                unmetDemandTons = unmetDemand,
                producedOutputTons = producedOutput,
                conversionLossTons = conversionLoss,
                demandFulfillmentPermille = demandFulfillment,
                capacityUtilizationPermille = capacityUtilization,
                storageOccupancyPermille = storageOccupancy,
                transferBonusPermille = transferBonus,
                baseCredits = baseCredits,
                adjustedCredits = adjustedCredits,
                alerts = stageAlerts,
            )

            evaluatedStages += stageEval
            allAlerts += stageAlerts
            previousOutputTons = producedOutput
            totalDeliveredTons = clampedAdd(totalDeliveredTons, delivered, Spec.MAX_TONS)
            totalSpilledTons = clampedAdd(totalSpilledTons, spilled, Spec.MAX_TONS)
            totalUnshippedTons = clampedAdd(totalUnshippedTons, unshipped, Spec.MAX_TONS)
            totalBaseCredits = clampedAdd(totalBaseCredits, baseCredits, Spec.MAX_CREDITS)
            totalAdjustedCredits = clampedAdd(totalAdjustedCredits, adjustedCredits, Spec.MAX_CREDITS)
        }

        val chainBonusPermille = clamp(recipe.chainCompletionBonusPermille, 0L, Spec.PERMILLE_SCALE)
        val chainBonusCredits = if (isChainUnbroken) {
            minOf(Spec.MAX_CREDITS, totalAdjustedCredits * chainBonusPermille / Spec.PERMILLE_SCALE)
        } else {
            0L
        }
        val totalCredits = clampedAdd(totalAdjustedCredits, chainBonusCredits, Spec.MAX_CREDITS)

        val effectiveTransferBonusPermille = if (totalBaseCredits > 0L) {
            val delta = totalCredits - totalBaseCredits
            if (delta >= 0L) {
                delta * Spec.PERMILLE_SCALE / totalBaseCredits
            } else {
                -((-delta) * Spec.PERMILLE_SCALE / totalBaseCredits)
            }
        } else {
            0L
        }

        allAlerts.sortWith(alertOrder)

        return IndustryFreightChainEvaluation(
            recipeID = recipe.id,
            stages = evaluatedStages,
            finalOutputTons = previousOutputTons,
            totalDeliveredTons = totalDeliveredTons,
            totalSpilledTons = totalSpilledTons,
            totalUnshippedTons = totalUnshippedTons,
            isChainUnbroken = isChainUnbroken,
            totalBaseCredits = totalBaseCredits,
            chainBonusCredits = chainBonusCredits,
            totalCredits = totalCredits,
            effectiveTransferBonusPermille = effectiveTransferBonusPermille,
            alerts = allAlerts,
        )
    }

    fun stageTransferBonusPermille(
        stage: IndustryFreightStageSpec,
        deliveredTons: Long,
        hops: Long,
        usesDedicatedTransferHub: Boolean,
        congestionPermille: Long,
    ): Long {
        if (deliveredTons <= 0L) return 0L
        val clampedHops = clamp(hops, 0L, Spec.MAX_HOPS)
        val clampedCongestion = clamp(congestionPermille, 0L, Spec.MAX_CONGESTION_PERMILLE)

        val hubPart = if (stage.requiresTransferHub && usesDedicatedTransferHub && clampedHops >= 1L) {
            Spec.HUB_TRANSFER_BONUS_PERMILLE
        } else {
            0L
        }
        val extraHops = if (usesDedicatedTransferHub) {
            minOf(maxOf(0L, clampedHops - 1L), Spec.MAX_BONUS_EXTRA_HOPS)
        } else {
            0L
        }
        val hopPart = extraHops * Spec.ADDITIONAL_HOP_BONUS_PERMILLE
        val touchesPort = stage.fromNodeKind == IndustryFreightNodeKind.PORT || stage.toNodeKind == IndustryFreightNodeKind.PORT
        val portPart = if (touchesPort && usesDedicatedTransferHub && clampedHops >= 1L) {
            Spec.PORT_INTERMODAL_BONUS_PERMILLE
        } else {
            0L
        }
        val rawBonus = minOf(Spec.MAX_STAGE_TRANSFER_BONUS_PERMILLE, hubPart + hopPart + portPart)

        val effectiveBonus = when {
            clampedCongestion <= Spec.CONGESTION_PENALTY_START_PERMILLE -> rawBonus
            clampedCongestion >= Spec.PERMILLE_SCALE -> 0L
            else -> {
                val span = Spec.PERMILLE_SCALE - Spec.CONGESTION_PENALTY_START_PERMILLE
                rawBonus * (Spec.PERMILLE_SCALE - clampedCongestion) / span
            }
        }

        val excessHops = maxOf(0L, clampedHops - Spec.MAX_EFFICIENT_HOPS)
        val excessPenalty = excessHops * Spec.EXCESS_HOP_PENALTY_PER_HOP_PERMILLE
        return maxOf(Spec.MIN_STAGE_TRANSFER_MODIFIER_PERMILLE, effectiveBonus - excessPenalty)
    }

    // 2. Contract Deadline and S/A/B/C Grading

    fun evaluateContract(
        input: IndustryFreightContractInput,
        chapters: List<IndustryFreightChapterSpec> = Spec.chapters,
        recipes: List<IndustryFreightRecipeSpec> = Spec.recipes,
    ): IndustryFreightContractEvaluation? {
        val chapter = chapters.firstOrNull { it.id == input.chapterID } ?: return null
        val recipe = recipes.firstOrNull { it.id == chapter.recipeID } ?: return null

        val chain = evaluateChain(recipe, input.stageObservations)
        val targetTons = maxOf(1L, clamp(chapter.targetFinalTons, 1L, Spec.MAX_TONS))
        val deadlineDays = maxOf(1L, clamp(chapter.deadlineDays, 1L, Spec.MAX_DAYS))
        val elapsedDays = clamp(input.elapsedDays, 0L, Spec.MAX_DAYS)
        val priorDelivered = clamp(input.deliveredFinalTonsSoFar, 0L, Spec.MAX_TONS)
        val totalDeliveredFinal = clampedAdd(priorDelivered, chain.finalOutputTons, Spec.MAX_TONS)

        val progressPermille = permille(totalDeliveredFinal, targetTons)
        val remainingDays = maxOf(0L, deadlineDays - elapsedDays)
        val earlyMarginPermille = permille(remainingDays, deadlineDays)

        val alerts = chain.alerts.toMutableList()
        val status: IndustryFreightContractStatus
        if (totalDeliveredFinal >= targetTons && elapsedDays <= deadlineDays) {
            status = IndustryFreightContractStatus.COMPLETED
        } else if (elapsedDays >= deadlineDays) {
            status = IndustryFreightContractStatus.OVERDUE_FAILED
            val shortfall = maxOf(0L, targetTons - totalDeliveredFinal)
            val lag = maxOf(0L, Spec.PERMILLE_SCALE - progressPermille)
            val overtime = if (elapsedDays > deadlineDays) {
                minOf(Spec.MAX_CONGESTION_PERMILLE, (elapsedDays - deadlineDays) * Spec.PERMILLE_SCALE / deadlineDays)
            } else {
                0L
            }
            alerts += IndustryFreightBottleneckAlert(
                stageIndex = -1,
                kind = IndustryFreightBottleneckKind.DEADLINE_RISK,
                severity = IndustryFreightAlertSeverity.CRITICAL,
                metricPermille = maxOf(lag, overtime),
                shortfallTons = shortfall,
            )
        } else {
            status = IndustryFreightContractStatus.ACTIVE
            val elapsedPermille = permille(elapsedDays, deadlineDays)
            val lag = elapsedPermille - progressPermille
            if (lag >= Spec.DEADLINE_LAG_WARNING_PERMILLE) {
                val severity = if (lag >= Spec.DEADLINE_LAG_CRITICAL_PERMILLE) {
                    IndustryFreightAlertSeverity.CRITICAL
                } else {
                    IndustryFreightAlertSeverity.WARNING
                }
                alerts += IndustryFreightBottleneckAlert(
                    stageIndex = -1,
                    kind = IndustryFreightBottleneckKind.DEADLINE_RISK,
                    severity = severity,
                    metricPermille = lag,
                    shortfallTons = targetTons - totalDeliveredFinal,
                )
            }
        }

        alerts.sortWith(alertOrder)
        val criticalCount = alerts.count { it.severity == IndustryFreightAlertSeverity.CRITICAL }
        val warningCount = alerts.count { it.severity == IndustryFreightAlertSeverity.WARNING }

        val grade = if (status == IndustryFreightContractStatus.COMPLETED) {
            contractGrade(
                earlyMarginPermille = earlyMarginPermille,
                criticalCount = criticalCount,
                warningCount = warningCount,
                isChainUnbroken = chain.isChainUnbroken,
            )
        } else {
            IndustryFreightContractGrade.UNMET
        }

        val baseReward = clamp(chapter.baseRewardCredits, 0L, Spec.MAX_CREDITS)
        val contractRewardCredits = minOf(
            Spec.MAX_CREDITS,
            baseReward * grade.rewardMultiplierPermille / Spec.PERMILLE_SCALE,
        )
        val totalEarnedCredits = clampedAdd(chain.totalCredits, contractRewardCredits, Spec.MAX_CREDITS)

        return IndustryFreightContractEvaluation(
            chapterID = chapter.id,
            region = chapter.region,
            recipeID = recipe.id,
            chain = chain,
            totalDeliveredFinalTons = totalDeliveredFinal,
            targetFinalTons = targetTons,
            progressPermille = progressPermille,
            elapsedDays = elapsedDays,
            deadlineDays = deadlineDays,
            remainingDays = remainingDays,
            earlyMarginPermille = earlyMarginPermille,
            status = status,
            grade = grade,
            earnedPoints = grade.points,
            contractRewardCredits = contractRewardCredits,
            totalEarnedCredits = totalEarnedCredits,
            criticalAlertCount = criticalCount,
            warningAlertCount = warningCount,
            alerts = alerts,
        )
    }

    fun contractGrade(
        earlyMarginPermille: Long,
        criticalCount: Int,
        warningCount: Int,
        isChainUnbroken: Boolean,
    ): IndustryFreightContractGrade {
        if (earlyMarginPermille >= Spec.GRADE_S_EARLY_MARGIN_PERMILLE &&
            criticalCount == 0 &&
            warningCount.toLong() <= Spec.GRADE_S_MAX_WARNINGS &&
            isChainUnbroken
        ) {
            return IndustryFreightContractGrade.S
        }
        if (earlyMarginPermille >= Spec.GRADE_A_EARLY_MARGIN_PERMILLE && criticalCount == 0) {
            return IndustryFreightContractGrade.A
        }
        if (earlyMarginPermille >= Spec.GRADE_B_EARLY_MARGIN_PERMILLE && criticalCount.toLong() <= Spec.GRADE_B_MAX_CRITICALS) {
            return IndustryFreightContractGrade.B
        }
        return IndustryFreightContractGrade.C
    }

    // 3. Campaign Record Merging and Unlock Progression

    fun mergeRecords(
        lhs: List<IndustryFreightCampaignRecord>,
        rhs: List<IndustryFreightCampaignRecord>,
    ): List<IndustryFreightCampaignRecord> = normalizeRecords(lhs + rhs)

    fun applyContractResult(
        result: IndustryFreightContractEvaluation,
        records: List<IndustryFreightCampaignRecord>,
    ): List<IndustryFreightCampaignRecord> {
        val candidate = IndustryFreightCampaignRecord(
            chapterID = result.chapterID,
            bestGrade = result.grade,
            bestElapsedDays = result.elapsedDays,
            bestDeliveredTons = result.totalDeliveredFinalTons,
        )
        return normalizeRecords(records + candidate)
    }

    fun normalizeRecords(records: List<IndustryFreightCampaignRecord>): List<IndustryFreightCampaignRecord> {
        val cleaned = records
            .filter { it.chapterID.isNotEmpty() }
            .map { rec ->
                IndustryFreightCampaignRecord(
                    chapterID = rec.chapterID,
                    bestGrade = rec.bestGrade,
                    bestElapsedDays = clamp(rec.bestElapsedDays, 0L, Spec.MAX_DAYS),
                    bestDeliveredTons = clamp(rec.bestDeliveredTons, 0L, Spec.MAX_TONS),
                )
            }
            .sortedWith(compareBy(utf8Order) { it.chapterID })

        val result = mutableListOf<IndustryFreightCampaignRecord>()
        for (record in cleaned) {
            val last = result.lastOrNull()
            if (last != null && last.chapterID.encodeToByteArray().contentEquals(record.chapterID.encodeToByteArray())) {
                result[result.lastIndex] = mergeSingleRecord(last, record)
            } else {
                result += record
            }
        }
        return result
    }

    private fun mergeSingleRecord(
        a: IndustryFreightCampaignRecord,
        b: IndustryFreightCampaignRecord,
    ): IndustryFreightCampaignRecord {
        val bestGrade = if (a.bestGrade.rawValue >= b.bestGrade.rawValue) a.bestGrade else b.bestGrade
        val bestElapsed = when {
            a.bestGrade.isPassed && b.bestGrade.isPassed -> minOf(a.bestElapsedDays, b.bestElapsedDays)
            a.bestGrade.isPassed -> a.bestElapsedDays
            b.bestGrade.isPassed -> b.bestElapsedDays
            else -> minOf(a.bestElapsedDays, b.bestElapsedDays)
        }
        return IndustryFreightCampaignRecord(
            chapterID = a.chapterID,
            bestGrade = bestGrade,
            bestElapsedDays = bestElapsed,
            bestDeliveredTons = maxOf(a.bestDeliveredTons, b.bestDeliveredTons),
        )
    }

    fun campaignRank(pointsPermille: Long): IndustryFreightCampaignRank =
        IndustryFreightCampaignRank.entries.lastOrNull { pointsPermille >= it.requiredPointsPermille }
            ?: IndustryFreightCampaignRank.APPRENTICE

    fun evaluateCampaign(
        records: List<IndustryFreightCampaignRecord>,
        activeRegions: Set<IndustryFreightRegion> = IndustryFreightRegion.entries.toSet(),
        chapters: List<IndustryFreightChapterSpec> = Spec.chapters,
    ): IndustryFreightCampaignProgress {
        val normalized = normalizeRecords(records)
        val recordByID = normalized.associateBy { it.chapterID }

        val orderedChapters = chapters
            .filter { it.region in activeRegions }
            .sortedWith(
                compareBy<IndustryFreightChapterSpec> { it.region.order }
                    .thenBy { it.chapterOrder }
                    .thenBy(utf8Order) { it.id },
            )

        val unlockedIDs = mutableSetOf<String>()
        val effectiveGradeByID = mutableMapOf<String, IndustryFreightContractGrade>()
        var changed = true
        while (changed) {
            changed = false
            val regionPoints = mutableMapOf<IndustryFreightRegion, Long>()
            var totalPoints = 0L
            for (chapter in orderedChapters) {
                if (chapter.id !in unlockedIDs) continue
                val pts = (effectiveGradeByID[chapter.id] ?: IndustryFreightContractGrade.UNMET).points
                regionPoints[chapter.region] = (regionPoints[chapter.region] ?: 0L) + pts
                totalPoints += pts
            }

            for (chapter in orderedChapters) {
                if (chapter.id in unlockedIDs) continue
                val prereqID = chapter.prerequisiteChapterID
                val prereqMet = if (prereqID != null) {
                    val minGrade = chapter.minimumPrerequisiteGrade ?: IndustryFreightContractGrade.C
                    val achieved = effectiveGradeByID[prereqID] ?: IndustryFreightContractGrade.UNMET
                    prereqID in unlockedIDs && achieved.rawValue >= minGrade.rawValue
                } else {
                    true
                }
                val regPts = regionPoints[chapter.region] ?: 0L
                if (prereqMet && regPts >= chapter.requiredRegionPoints && totalPoints >= chapter.requiredTotalPoints) {
                    unlockedIDs += chapter.id
                    val rec = recordByID[chapter.id]
                    effectiveGradeByID[chapter.id] = if (rec != null && rec.bestGrade.isPassed) {
                        rec.bestGrade
                    } else {
                        IndustryFreightContractGrade.UNMET
                    }
                    changed = true
                }
            }
        }

        val finalRegionPoints = mutableMapOf<IndustryFreightRegion, Long>()
        var finalTotalPoints = 0L
        for (chapter in orderedChapters) {
            if (chapter.id !in unlockedIDs) continue
            val pts = (effectiveGradeByID[chapter.id] ?: IndustryFreightContractGrade.UNMET).points
            finalRegionPoints[chapter.region] = (finalRegionPoints[chapter.region] ?: 0L) + pts
            finalTotalPoints += pts
        }

        val chapterStates = orderedChapters.map { chapter ->
            val isUnlocked = chapter.id in unlockedIDs
            val rec = recordByID[chapter.id]
            if (isUnlocked) {
                val grade = effectiveGradeByID[chapter.id] ?: IndustryFreightContractGrade.UNMET
                val status = if (grade.isPassed) {
                    IndustryFreightChapterUnlockStatus.COMPLETED
                } else {
                    IndustryFreightChapterUnlockStatus.UNLOCKED
                }
                IndustryFreightChapterState(
                    chapter = chapter,
                    unlockStatus = status,
                    bestGrade = grade,
                    bestElapsedDays = if (grade.isPassed) rec?.bestElapsedDays else null,
                    bestDeliveredTons = rec?.bestDeliveredTons ?: 0L,
                    earnedPoints = grade.points,
                    missingPrerequisiteChapterID = null,
                    missingRegionPoints = 0L,
                    missingTotalPoints = 0L,
                )
            } else {
                val prereqID = chapter.prerequisiteChapterID
                val missingPrereq = if (prereqID != null) {
                    val minGrade = chapter.minimumPrerequisiteGrade ?: IndustryFreightContractGrade.C
                    val achieved = effectiveGradeByID[prereqID] ?: IndustryFreightContractGrade.UNMET
                    if (prereqID in unlockedIDs && achieved.rawValue >= minGrade.rawValue) null else prereqID
                } else {
                    null
                }
                val regPts = finalRegionPoints[chapter.region] ?: 0L
                IndustryFreightChapterState(
                    chapter = chapter,
                    unlockStatus = IndustryFreightChapterUnlockStatus.LOCKED,
                    bestGrade = IndustryFreightContractGrade.UNMET,
                    bestElapsedDays = null,
                    bestDeliveredTons = 0L,
                    earnedPoints = 0L,
                    missingPrerequisiteChapterID = missingPrereq,
                    missingRegionPoints = maxOf(0L, chapter.requiredRegionPoints - regPts),
                    missingTotalPoints = maxOf(0L, chapter.requiredTotalPoints - finalTotalPoints),
                )
            }
        }

        val orderedRegions = IndustryFreightRegion.entries.filter { it in activeRegions }
        val regionProgress = orderedRegions.map { region ->
            val states = chapterStates.filter { it.chapter.region == region }
            val completed = states.count { it.unlockStatus == IndustryFreightChapterUnlockStatus.COMPLETED }
            val total = states.size
            val earned = states.sumOf { it.earnedPoints }
            val maxPts = total.toLong() * IndustryFreightContractGrade.S.points
            val nextChapter = states.firstOrNull { it.unlockStatus == IndustryFreightChapterUnlockStatus.UNLOCKED }?.chapter?.id
                ?: states.firstOrNull {
                    it.unlockStatus == IndustryFreightChapterUnlockStatus.COMPLETED &&
                        it.bestGrade.rawValue < IndustryFreightContractGrade.S.rawValue
                }?.chapter?.id
            IndustryFreightRegionCampaignProgress(
                region = region,
                completedChapters = completed,
                totalChapters = total,
                earnedPoints = earned,
                maxPoints = maxPts,
                completionPermille = permille(completed.toLong(), total.toLong()),
                pointsPermille = permille(earned, maxPts),
                nextUnlockedChapterID = nextChapter,
            )
        }

        val totalCompleted = chapterStates.count { it.unlockStatus == IndustryFreightChapterUnlockStatus.COMPLETED }
        val totalChapters = chapterStates.size
        val maxPoints = totalChapters.toLong() * IndustryFreightContractGrade.S.points
        val completionPermille = permille(totalCompleted.toLong(), totalChapters.toLong())
        val pointsPermille = permille(finalTotalPoints, maxPoints)
        val recommendedChapterID = chapterStates.firstOrNull { it.unlockStatus == IndustryFreightChapterUnlockStatus.UNLOCKED }?.chapter?.id
            ?: chapterStates.firstOrNull {
                it.unlockStatus == IndustryFreightChapterUnlockStatus.COMPLETED &&
                    it.bestGrade.rawValue < IndustryFreightContractGrade.S.rawValue
            }?.chapter?.id

        return IndustryFreightCampaignProgress(
            chapters = chapterStates,
            regions = regionProgress,
            completedChapters = totalCompleted,
            totalChapters = totalChapters,
            earnedPoints = finalTotalPoints,
            maxPoints = maxPoints,
            completionPermille = completionPermille,
            pointsPermille = pointsPermille,
            rank = campaignRank(pointsPermille),
            recommendedChapterID = recommendedChapterID,
        )
    }

    // 4. Canonical Cross-Platform Case Formatting

    fun answer(workedCase: IndustryFreightStandardCase): String {
        val input = IndustryFreightContractInput(
            chapterID = workedCase.chapterID,
            elapsedDays = workedCase.elapsedDays,
            deliveredFinalTonsSoFar = workedCase.deliveredFinalTonsSoFar,
            stageObservations = workedCase.stageObservations,
        )
        val contract = evaluateContract(input)
            ?: return "${workedCase.id} invalid-chapter=${workedCase.chapterID}"
        val updatedRecords = applyContractResult(contract, workedCase.priorCampaignRecords)
        val campaign = evaluateCampaign(updatedRecords, workedCase.activeRegions)

        val stageSummary = contract.chain.stages.joinToString(",") { st ->
            "s${st.stageIndex}:${st.deliveredTons}/${st.producedOutputTons}/${st.spilledTons}/${st.unshippedSupplyTons}/${st.transferBonusPermille}"
        }
        val alertSummary = contract.alerts.joinToString(",") { alert ->
            "${alert.stageIndex}:${alert.kind.rawValue}:${alert.severity.code}:${alert.metricPermille}:${alert.shortfallTons}"
        }
        val regionSummary = campaign.regions.joinToString(",") { reg ->
            "${reg.region.rawValue}=${reg.completedChapters}/${reg.totalChapters}:${reg.earnedPoints}"
        }
        val unlockedSummary = campaign.chapters
            .filter { it.unlockStatus != IndustryFreightChapterUnlockStatus.LOCKED }
            .joinToString(",") { st ->
                val tag = if (st.unlockStatus == IndustryFreightChapterUnlockStatus.COMPLETED) st.bestGrade.letter else "open"
                "${st.chapter.id}=$tag"
            }

        val nextRec = campaign.recommendedChapterID ?: "none"
        val massOk = contract.chain.stages.all { it.conservesMass }

        return "${workedCase.id} ${contract.chapterID} st=${contract.status.rawValue} gr=${contract.grade.letter} " +
            "out=${contract.totalDeliveredFinalTons}/${contract.targetFinalTons}(${contract.progressPermille}) " +
            "day=${contract.elapsedDays}/${contract.deadlineDays}(${contract.earlyMarginPermille}) " +
            "intact=${contract.chain.isChainUnbroken} mass=$massOk " +
            "bon=${contract.chain.effectiveTransferBonusPermille} cred=${contract.chain.totalCredits}+${contract.contractRewardCredits}=${contract.totalEarnedCredits} " +
            "stages=[$stageSummary] alerts=[$alertSummary] " +
            "camp=${campaign.completedChapters}/${campaign.totalChapters}:${campaign.earnedPoints}/${campaign.maxPoints}(${campaign.pointsPermille}) " +
            "rank=${campaign.rank.rawValue} next=$nextRec reg=[$regionSummary] unl=[$unlockedSummary]"
    }
}
