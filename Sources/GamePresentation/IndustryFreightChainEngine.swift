// Decision 2263: pure-integer, stateless state machine for 1.1 industry freight
// supply chains and regional contract campaigns (`IndustryFreightChainEngine`).
//
// Every function is pure, deterministic, order-independent and operates on
// whole integers (`Int64`, `Int`, `UInt64`) and permille ratios alone — zero
// floating-point arithmetic, zero mutation of `GameCore` or saves.
//
// Android mirrors every rule 1:1 in `IndustryFreightChainEngine.kt`: change
// the two together.

// MARK: - Inputs

/// Observed operational snapshot for one stage of a supply chain recipe.
public struct IndustryFreightStageObservation: Hashable, Sendable, Codable {
    public let stageIndex: Int
    /// Available origin supply (stage 0) or intermediate yard buffer (stage > 0), in metric tons.
    public let sourceSupplyTons: Int64
    /// Dispatched rail freight capacity on this leg, in metric tons.
    public let transportCapacityTons: Int64
    /// Target downstream consumption/order demand, in metric tons.
    public let destinationDemandTons: Int64
    /// Existing stock sitting in the destination yard/warehouse, in metric tons.
    public let destinationStockTons: Int64
    /// Maximum storage capacity at the destination node, in metric tons.
    public let destinationStorageCapTons: Int64
    /// Number of transshipment hops performed on this stage leg.
    public let transferHops: Int64
    /// Whether this stage routes through a dedicated transshipment hub (port or warehouse).
    public let usesDedicatedTransferHub: Bool
    /// Observed transshipment yard congestion ratio in permille (`0...2_000`; `> 1_000` is over capacity).
    public let transferCongestionPermille: Int64

    public init(
        stageIndex: Int,
        sourceSupplyTons: Int64,
        transportCapacityTons: Int64,
        destinationDemandTons: Int64,
        destinationStockTons: Int64 = 0,
        destinationStorageCapTons: Int64 = 2_000,
        transferHops: Int64 = 0,
        usesDedicatedTransferHub: Bool = false,
        transferCongestionPermille: Int64 = 0
    ) {
        self.stageIndex = stageIndex
        self.sourceSupplyTons = sourceSupplyTons
        self.transportCapacityTons = transportCapacityTons
        self.destinationDemandTons = destinationDemandTons
        self.destinationStockTons = destinationStockTons
        self.destinationStorageCapTons = destinationStorageCapTons
        self.transferHops = transferHops
        self.usesDedicatedTransferHub = usesDedicatedTransferHub
        self.transferCongestionPermille = transferCongestionPermille
    }
}

/// Persisted best completion record for one campaign chapter (pure value; sidecar or future save payload).
public struct IndustryFreightCampaignRecord: Hashable, Sendable, Codable {
    public let chapterID: String
    public let bestGrade: IndustryFreightContractGrade
    public let bestElapsedDays: Int64
    public let bestDeliveredTons: Int64

    public init(
        chapterID: String,
        bestGrade: IndustryFreightContractGrade,
        bestElapsedDays: Int64,
        bestDeliveredTons: Int64
    ) {
        self.chapterID = chapterID
        self.bestGrade = bestGrade
        self.bestElapsedDays = bestElapsedDays
        self.bestDeliveredTons = bestDeliveredTons
    }
}

/// Complete stateless input to evaluate one regional freight contract.
public struct IndustryFreightContractInput: Hashable, Sendable, Codable {
    public let chapterID: String
    public let elapsedDays: Int64
    public let deliveredFinalTonsSoFar: Int64
    public let stageObservations: [IndustryFreightStageObservation]

    public init(
        chapterID: String,
        elapsedDays: Int64,
        deliveredFinalTonsSoFar: Int64 = 0,
        stageObservations: [IndustryFreightStageObservation]
    ) {
        self.chapterID = chapterID
        self.elapsedDays = elapsedDays
        self.deliveredFinalTonsSoFar = deliveredFinalTonsSoFar
        self.stageObservations = stageObservations
    }
}

// MARK: - Outputs

/// One bottleneck alert raised during supply-chain or contract evaluation.
public struct IndustryFreightBottleneckAlert: Hashable, Sendable, Codable {
    /// Stage index (`0..<stages.count`) or `-1` for a contract-level alert.
    public let stageIndex: Int
    public let kind: IndustryFreightBottleneckKind
    public let severity: IndustryFreightAlertSeverity
    /// Triggering ratio in permille (supply ratio, capacity ratio, occupancy, congestion, or lag).
    public let metricPermille: Int64
    /// Shortfall, unshipped, or spilled tonnage associated with this alert (0 for pure congestion).
    public let shortfallTons: Int64

    public init(
        stageIndex: Int,
        kind: IndustryFreightBottleneckKind,
        severity: IndustryFreightAlertSeverity,
        metricPermille: Int64,
        shortfallTons: Int64
    ) {
        self.stageIndex = stageIndex
        self.kind = kind
        self.severity = severity
        self.metricPermille = metricPermille
        self.shortfallTons = shortfallTons
    }
}

/// Pure-integer flow, conservation, transfer bonus and bottleneck output for one recipe stage.
public struct IndustryFreightStageEvaluation: Hashable, Sendable, Codable {
    public let stageIndex: Int
    public let availableSupplyTons: Int64
    public let rawHauledTons: Int64
    public let deliveredTons: Int64
    public let spilledTons: Int64
    public let unshippedSupplyTons: Int64
    public let unmetDemandTons: Int64
    public let producedOutputTons: Int64
    public let conversionLossTons: Int64
    public let demandFulfillmentPermille: Int64
    public let capacityUtilizationPermille: Int64
    public let storageOccupancyPermille: Int64
    public let transferBonusPermille: Int64
    public let baseCredits: Int64
    public let adjustedCredits: Int64
    public let alerts: [IndustryFreightBottleneckAlert]

    /// Mass conservation check: supply == hauled + unshipped, hauled == delivered + spilled, delivered == output + loss.
    public var conservesMass: Bool {
        availableSupplyTons == rawHauledTons + unshippedSupplyTons
            && rawHauledTons == deliveredTons + spilledTons
            && deliveredTons == producedOutputTons + conversionLossTons
            && deliveredTons >= 0
            && spilledTons >= 0
            && unshippedSupplyTons >= 0
            && producedOutputTons >= 0
            && conversionLossTons >= 0
    }
}

/// Pure-integer multi-stage supply chain evaluation.
public struct IndustryFreightChainEvaluation: Hashable, Sendable, Codable {
    public let recipeID: String
    public let stages: [IndustryFreightStageEvaluation]
    public let finalOutputTons: Int64
    public let totalDeliveredTons: Int64
    public let totalSpilledTons: Int64
    public let totalUnshippedTons: Int64
    public let isChainUnbroken: Bool
    public let totalBaseCredits: Int64
    public let chainBonusCredits: Int64
    public let totalCredits: Int64
    /// Net effective bonus permille across the entire chain (`(totalCredits - totalBaseCredits) * 1000 / totalBaseCredits`).
    public let effectiveTransferBonusPermille: Int64
    /// All stage alerts in deterministic severity / stage / kind order.
    public let alerts: [IndustryFreightBottleneckAlert]
}

/// Pure-integer contract deadline and S/A/B/C grading evaluation.
public struct IndustryFreightContractEvaluation: Hashable, Sendable, Codable {
    public let chapterID: String
    public let region: IndustryFreightRegion
    public let recipeID: String
    public let chain: IndustryFreightChainEvaluation
    public let totalDeliveredFinalTons: Int64
    public let targetFinalTons: Int64
    public let progressPermille: Int64
    public let elapsedDays: Int64
    public let deadlineDays: Int64
    public let remainingDays: Int64
    public let earlyMarginPermille: Int64
    public let status: IndustryFreightContractStatus
    public let grade: IndustryFreightContractGrade
    public let earnedPoints: Int64
    public let contractRewardCredits: Int64
    public let totalEarnedCredits: Int64
    public let criticalAlertCount: Int
    public let warningAlertCount: Int
    /// Stage alerts combined with any contract-level deadline risk alert, deterministically sorted.
    public let alerts: [IndustryFreightBottleneckAlert]
}

/// Unlock and mastery state of one campaign chapter.
public struct IndustryFreightChapterState: Hashable, Sendable, Codable {
    public let chapter: IndustryFreightChapterSpec
    public let unlockStatus: IndustryFreightChapterUnlockStatus
    public let bestGrade: IndustryFreightContractGrade
    public let bestElapsedDays: Int64?
    public let bestDeliveredTons: Int64
    public let earnedPoints: Int64
    public let missingPrerequisiteChapterID: String?
    public let missingRegionPoints: Int64
    public let missingTotalPoints: Int64
}

/// Aggregated campaign progress for one active region.
public struct IndustryFreightRegionCampaignProgress: Hashable, Sendable, Codable {
    public let region: IndustryFreightRegion
    public let completedChapters: Int
    public let totalChapters: Int
    public let earnedPoints: Int64
    public let maxPoints: Int64
    public let completionPermille: Int64
    public let pointsPermille: Int64
    public let nextUnlockedChapterID: String?
}

/// Whole-campaign unlock progression across all active regions.
public struct IndustryFreightCampaignProgress: Hashable, Sendable, Codable {
    public let chapters: [IndustryFreightChapterState]
    public let regions: [IndustryFreightRegionCampaignProgress]
    public let completedChapters: Int
    public let totalChapters: Int
    public let earnedPoints: Int64
    public let maxPoints: Int64
    public let completionPermille: Int64
    public let pointsPermille: Int64
    public let rank: IndustryFreightCampaignRank
    public let recommendedChapterID: String?
}

// MARK: - Stateless Engine

public enum IndustryFreightChainEngine {
    private typealias Spec = IndustryFreightChainSpec

    // MARK: Arithmetic Helpers

    private static func clamp(_ value: Int64, min lower: Int64, max upper: Int64) -> Int64 {
        if value < lower { return lower }
        if value > upper { return upper }
        return value
    }

    private static func clampedAdd(_ a: Int64, _ b: Int64, max upper: Int64) -> Int64 {
        let lhs = clamp(a, min: 0, max: upper)
        let rhs = clamp(b, min: 0, max: upper)
        let room = upper - lhs
        return rhs >= room ? upper : lhs + rhs
    }

    private static func permille(_ part: Int64, of whole: Int64) -> Int64 {
        guard whole > 0, part > 0 else { return 0 }
        let clampedPart = min(part, whole)
        return clampedPart * Spec.permilleScale / whole
    }

    private static func compareAlerts(_ lhs: IndustryFreightBottleneckAlert, _ rhs: IndustryFreightBottleneckAlert) -> Bool {
        if lhs.severity != rhs.severity { return lhs.severity > rhs.severity }
        if lhs.stageIndex != rhs.stageIndex { return lhs.stageIndex < rhs.stageIndex }
        if lhs.kind != rhs.kind { return lhs.kind.order < rhs.kind.order }
        if lhs.metricPermille != rhs.metricPermille { return lhs.metricPermille > rhs.metricPermille }
        return lhs.shortfallTons > rhs.shortfallTons
    }

    private static func precedesUTF8(_ lhs: String, _ rhs: String) -> Bool {
        lhs.utf8.lexicographicallyPrecedes(rhs.utf8)
    }

    // MARK: 1. Multi-Stage Supply Chain Evaluation

    /// Computes stage-by-stage supply/demand flow, transfer bonus and bottleneck alerts for `recipe`.
    /// Duplicate observations for the same `stageIndex` keep the last entry; missing stages default to zeroed flow.
    public static func evaluateChain(
        recipe: IndustryFreightRecipeSpec,
        observations: [IndustryFreightStageObservation]
    ) -> IndustryFreightChainEvaluation {
        var obsByStage: [Int: IndustryFreightStageObservation] = [:]
        for item in observations {
            obsByStage[item.stageIndex] = item
        }

        var evaluatedStages: [IndustryFreightStageEvaluation] = []
        var allAlerts: [IndustryFreightBottleneckAlert] = []
        var previousOutputTons: Int64 = 0
        var totalDeliveredTons: Int64 = 0
        var totalSpilledTons: Int64 = 0
        var totalUnshippedTons: Int64 = 0
        var totalBaseCredits: Int64 = 0
        var totalAdjustedCredits: Int64 = 0
        var isChainUnbroken = !recipe.stages.isEmpty

        for stage in recipe.stages {
            let obs = obsByStage[stage.stageIndex] ?? IndustryFreightStageObservation(
                stageIndex: stage.stageIndex,
                sourceSupplyTons: 0,
                transportCapacityTons: 0,
                destinationDemandTons: 0,
                destinationStockTons: 0,
                destinationStorageCapTons: 0,
                transferHops: 0,
                usesDedicatedTransferHub: false,
                transferCongestionPermille: 0
            )

            let localSupply = clamp(obs.sourceSupplyTons, min: 0, max: Spec.maxTons)
            let availableSupply: Int64 = stage.stageIndex == 0
                ? localSupply
                : clampedAdd(previousOutputTons, localSupply, max: Spec.maxTons)

            let transportCap = clamp(obs.transportCapacityTons, min: 0, max: Spec.maxTons)
            let demand = clamp(obs.destinationDemandTons, min: 0, max: Spec.maxTons)
            let stock = clamp(obs.destinationStockTons, min: 0, max: Spec.maxTons)
            let storageCap = clamp(obs.destinationStorageCapTons, min: 0, max: Spec.maxTons)
            let hops = clamp(obs.transferHops, min: 0, max: Spec.maxHops)
            let congestion = clamp(obs.transferCongestionPermille, min: 0, max: Spec.maxCongestionPermille)

            let freeSpace = max(0, storageCap - stock)
            let rawHauled = min(availableSupply, transportCap)
            let absorbable = clampedAdd(demand, freeSpace, max: Spec.maxTons)
            let delivered = min(rawHauled, absorbable)
            let spilled = rawHauled - delivered
            let unshipped = availableSupply - rawHauled
            let unmetDemand = max(0, demand - delivered)

            let yieldPermille = clamp(stage.yieldPermille, min: 0, max: Spec.permilleScale)
            let producedOutput = delivered * yieldPermille / Spec.permilleScale
            let conversionLoss = delivered - producedOutput

            let demandFulfillment = permille(delivered, of: demand)
            let capacityUtilization = permille(rawHauled, of: transportCap)
            let addedToStorage = max(0, delivered - demand)
            let endingStock = clampedAdd(stock, addedToStorage, max: Spec.maxTons)
            let storageOccupancy: Int64 = storageCap > 0
                ? permille(min(endingStock, storageCap), of: storageCap)
                : Spec.permilleScale

            // Transfer bonus & anti-exploit penalty (pure integer permille)
            let transferBonus = stageTransferBonusPermille(
                stage: stage,
                deliveredTons: delivered,
                hops: hops,
                usesDedicatedTransferHub: obs.usesDedicatedTransferHub,
                congestionPermille: congestion
            )

            // Credits (bounded so Int64 multiplication never overflows)
            let unitValue = clamp(stage.baseValuePerTon, min: 0, max: Spec.permilleScale)
            let baseCredits = min(Spec.maxCredits, delivered * unitValue)
            let netMultiplier = Spec.permilleScale + transferBonus
            let adjustedCredits = min(Spec.maxCredits, baseCredits * netMultiplier / Spec.permilleScale)

            // Bottleneck alerts for this stage
            var stageAlerts: [IndustryFreightBottleneckAlert] = []
            if demand > 0 && availableSupply < demand {
                let supplyRatio = permille(availableSupply, of: demand)
                if supplyRatio < Spec.starvationWarningPermille {
                    let severity: IndustryFreightAlertSeverity =
                        (availableSupply == 0 || supplyRatio < Spec.starvationCriticalPermille) ? .critical : .warning
                    stageAlerts.append(IndustryFreightBottleneckAlert(
                        stageIndex: stage.stageIndex,
                        kind: .upstreamStarvation,
                        severity: severity,
                        metricPermille: supplyRatio,
                        shortfallTons: demand - availableSupply
                    ))
                }
            }

            if availableSupply > transportCap && unshipped > 0 {
                let capRatio = permille(transportCap, of: availableSupply)
                if capRatio < Spec.capacityWarningPermille {
                    let severity: IndustryFreightAlertSeverity =
                        (transportCap == 0 || capRatio < Spec.capacityCriticalPermille) ? .critical : .warning
                    stageAlerts.append(IndustryFreightBottleneckAlert(
                        stageIndex: stage.stageIndex,
                        kind: .capacityShortfall,
                        severity: severity,
                        metricPermille: capRatio,
                        shortfallTons: unshipped
                    ))
                }
            }

            if spilled > 0 || storageCap == 0 || storageOccupancy >= Spec.saturationWarningPermille {
                let severity: IndustryFreightAlertSeverity =
                    (spilled > 0 || storageCap == 0) ? .critical : .warning
                stageAlerts.append(IndustryFreightBottleneckAlert(
                    stageIndex: stage.stageIndex,
                    kind: .downstreamSaturation,
                    severity: severity,
                    metricPermille: storageOccupancy,
                    shortfallTons: spilled
                ))
            }

            if congestion >= Spec.congestionWarningPermille || hops > Spec.maxEfficientHops {
                let isCritical = congestion >= Spec.congestionCriticalPermille || hops > Spec.excessHopCriticalThreshold
                let metric = congestion >= Spec.congestionWarningPermille
                    ? congestion
                    : hops * Spec.permilleScale / Spec.maxEfficientHops
                stageAlerts.append(IndustryFreightBottleneckAlert(
                    stageIndex: stage.stageIndex,
                    kind: .transferCongestion,
                    severity: isCritical ? .critical : .warning,
                    metricPermille: metric,
                    shortfallTons: 0
                ))
            }

            stageAlerts.sort(by: compareAlerts)

            if delivered == 0 || demandFulfillment < Spec.unbrokenChainMinFulfillmentPermille {
                isChainUnbroken = false
            }

            let stageEval = IndustryFreightStageEvaluation(
                stageIndex: stage.stageIndex,
                availableSupplyTons: availableSupply,
                rawHauledTons: rawHauled,
                deliveredTons: delivered,
                spilledTons: spilled,
                unshippedSupplyTons: unshipped,
                unmetDemandTons: unmetDemand,
                producedOutputTons: producedOutput,
                conversionLossTons: conversionLoss,
                demandFulfillmentPermille: demandFulfillment,
                capacityUtilizationPermille: capacityUtilization,
                storageOccupancyPermille: storageOccupancy,
                transferBonusPermille: transferBonus,
                baseCredits: baseCredits,
                adjustedCredits: adjustedCredits,
                alerts: stageAlerts
            )

            evaluatedStages.append(stageEval)
            allAlerts.append(contentsOf: stageAlerts)
            previousOutputTons = producedOutput
            totalDeliveredTons = clampedAdd(totalDeliveredTons, delivered, max: Spec.maxTons)
            totalSpilledTons = clampedAdd(totalSpilledTons, spilled, max: Spec.maxTons)
            totalUnshippedTons = clampedAdd(totalUnshippedTons, unshipped, max: Spec.maxTons)
            totalBaseCredits = clampedAdd(totalBaseCredits, baseCredits, max: Spec.maxCredits)
            totalAdjustedCredits = clampedAdd(totalAdjustedCredits, adjustedCredits, max: Spec.maxCredits)
        }

        let chainBonusPermille = clamp(recipe.chainCompletionBonusPermille, min: 0, max: Spec.permilleScale)
        let chainBonusCredits: Int64 = isChainUnbroken
            ? min(Spec.maxCredits, totalAdjustedCredits * chainBonusPermille / Spec.permilleScale)
            : 0
        let totalCredits = clampedAdd(totalAdjustedCredits, chainBonusCredits, max: Spec.maxCredits)

        let effectiveTransferBonusPermille: Int64
        if totalBaseCredits > 0 {
            let delta = totalCredits - totalBaseCredits
            if delta >= 0 {
                effectiveTransferBonusPermille = delta * Spec.permilleScale / totalBaseCredits
            } else {
                effectiveTransferBonusPermille = -((-delta) * Spec.permilleScale / totalBaseCredits)
            }
        } else {
            effectiveTransferBonusPermille = 0
        }

        allAlerts.sort(by: compareAlerts)

        return IndustryFreightChainEvaluation(
            recipeID: recipe.id,
            stages: evaluatedStages,
            finalOutputTons: previousOutputTons,
            totalDeliveredTons: totalDeliveredTons,
            totalSpilledTons: totalSpilledTons,
            totalUnshippedTons: totalUnshippedTons,
            isChainUnbroken: isChainUnbroken,
            totalBaseCredits: totalBaseCredits,
            chainBonusCredits: chainBonusCredits,
            totalCredits: totalCredits,
            effectiveTransferBonusPermille: effectiveTransferBonusPermille,
            alerts: allAlerts
        )
    }

    /// Computes net transfer bonus permille for a single stage (pure integer, congestion-attenuated, hop-capped).
    public static func stageTransferBonusPermille(
        stage: IndustryFreightStageSpec,
        deliveredTons: Int64,
        hops: Int64,
        usesDedicatedTransferHub: Bool,
        congestionPermille: Int64
    ) -> Int64 {
        guard deliveredTons > 0 else { return 0 }
        let clampedHops = clamp(hops, min: 0, max: Spec.maxHops)
        let clampedCongestion = clamp(congestionPermille, min: 0, max: Spec.maxCongestionPermille)

        let hubPart: Int64 = (stage.requiresTransferHub && usesDedicatedTransferHub && clampedHops >= 1)
            ? Spec.hubTransferBonusPermille
            : 0
        let extraHops: Int64 = usesDedicatedTransferHub
            ? min(max(0, clampedHops - 1), Spec.maxBonusExtraHops)
            : 0
        let hopPart = extraHops * Spec.additionalHopBonusPermille
        let touchesPort = stage.fromNodeKind == .port || stage.toNodeKind == .port
        let portPart: Int64 = (touchesPort && usesDedicatedTransferHub && clampedHops >= 1)
            ? Spec.portIntermodalBonusPermille
            : 0
        let rawBonus = min(Spec.maxStageTransferBonusPermille, hubPart + hopPart + portPart)

        let effectiveBonus: Int64
        if clampedCongestion <= Spec.congestionPenaltyStartPermille {
            effectiveBonus = rawBonus
        } else if clampedCongestion >= Spec.permilleScale {
            effectiveBonus = 0
        } else {
            let span = Spec.permilleScale - Spec.congestionPenaltyStartPermille
            effectiveBonus = rawBonus * (Spec.permilleScale - clampedCongestion) / span
        }

        let excessHops = max(0, clampedHops - Spec.maxEfficientHops)
        let excessPenalty = excessHops * Spec.excessHopPenaltyPerHopPermille
        return max(Spec.minStageTransferModifierPermille, effectiveBonus - excessPenalty)
    }

    // MARK: 2. Contract Deadline & S/A/B/C Grading

    /// Evaluates a regional contract chapter against current supply-chain observations and elapsed days.
    public static func evaluateContract(
        _ input: IndustryFreightContractInput,
        chapters: [IndustryFreightChapterSpec] = IndustryFreightChainSpec.chapters,
        recipes: [IndustryFreightRecipeSpec] = IndustryFreightChainSpec.recipes
    ) -> IndustryFreightContractEvaluation? {
        guard let chapter = chapters.first(where: { $0.id == input.chapterID }),
              let recipe = recipes.first(where: { $0.id == chapter.recipeID })
        else { return nil }

        let chain = evaluateChain(recipe: recipe, observations: input.stageObservations)
        let targetTons = max(1, clamp(chapter.targetFinalTons, min: 1, max: Spec.maxTons))
        let deadlineDays = max(1, clamp(chapter.deadlineDays, min: 1, max: Spec.maxDays))
        let elapsedDays = clamp(input.elapsedDays, min: 0, max: Spec.maxDays)
        let priorDelivered = clamp(input.deliveredFinalTonsSoFar, min: 0, max: Spec.maxTons)
        let totalDeliveredFinal = clampedAdd(priorDelivered, chain.finalOutputTons, max: Spec.maxTons)

        let progressPermille = permille(totalDeliveredFinal, of: targetTons)
        let remainingDays = max(0, deadlineDays - elapsedDays)
        let earlyMarginPermille = permille(remainingDays, of: deadlineDays)

        var alerts = chain.alerts
        let status: IndustryFreightContractStatus
        if totalDeliveredFinal >= targetTons && elapsedDays <= deadlineDays {
            status = .completed
        } else if elapsedDays >= deadlineDays {
            status = .overdueFailed
            let shortfall = max(0, targetTons - totalDeliveredFinal)
            let lag = max(0, Spec.permilleScale - progressPermille)
            let overtime = elapsedDays > deadlineDays
                ? min(Spec.maxCongestionPermille, (elapsedDays - deadlineDays) * Spec.permilleScale / deadlineDays)
                : 0
            alerts.append(IndustryFreightBottleneckAlert(
                stageIndex: -1,
                kind: .deadlineRisk,
                severity: .critical,
                metricPermille: max(lag, overtime),
                shortfallTons: shortfall
            ))
        } else {
            status = .active
            let elapsedPermille = permille(elapsedDays, of: deadlineDays)
            let lag = elapsedPermille - progressPermille
            if lag >= Spec.deadlineLagWarningPermille {
                let severity: IndustryFreightAlertSeverity =
                    lag >= Spec.deadlineLagCriticalPermille ? .critical : .warning
                alerts.append(IndustryFreightBottleneckAlert(
                    stageIndex: -1,
                    kind: .deadlineRisk,
                    severity: severity,
                    metricPermille: lag,
                    shortfallTons: targetTons - totalDeliveredFinal
                ))
            }
        }

        alerts.sort(by: compareAlerts)
        let criticalCount = alerts.count { $0.severity == .critical }
        let warningCount = alerts.count { $0.severity == .warning }

        let grade: IndustryFreightContractGrade
        if status == .completed {
            grade = contractGrade(
                earlyMarginPermille: earlyMarginPermille,
                criticalCount: criticalCount,
                warningCount: warningCount,
                isChainUnbroken: chain.isChainUnbroken
            )
        } else {
            grade = .unmet
        }

        let baseReward = clamp(chapter.baseRewardCredits, min: 0, max: Spec.maxCredits)
        let contractRewardCredits = min(
            Spec.maxCredits,
            baseReward * grade.rewardMultiplierPermille / Spec.permilleScale
        )
        let totalEarnedCredits = clampedAdd(chain.totalCredits, contractRewardCredits, max: Spec.maxCredits)

        return IndustryFreightContractEvaluation(
            chapterID: chapter.id,
            region: chapter.region,
            recipeID: recipe.id,
            chain: chain,
            totalDeliveredFinalTons: totalDeliveredFinal,
            targetFinalTons: targetTons,
            progressPermille: progressPermille,
            elapsedDays: elapsedDays,
            deadlineDays: deadlineDays,
            remainingDays: remainingDays,
            earlyMarginPermille: earlyMarginPermille,
            status: status,
            grade: grade,
            earnedPoints: grade.points,
            contractRewardCredits: contractRewardCredits,
            totalEarnedCredits: totalEarnedCredits,
            criticalAlertCount: criticalCount,
            warningAlertCount: warningCount,
            alerts: alerts
        )
    }

    /// Pure S/A/B/C grading rule for a completed on-time contract.
    public static func contractGrade(
        earlyMarginPermille: Int64,
        criticalCount: Int,
        warningCount: Int,
        isChainUnbroken: Bool
    ) -> IndustryFreightContractGrade {
        if earlyMarginPermille >= Spec.gradeSEarlyMarginPermille
            && criticalCount == 0
            && Int64(warningCount) <= Spec.gradeSMaxWarnings
            && isChainUnbroken
        {
            return .s
        }
        if earlyMarginPermille >= Spec.gradeAEarlyMarginPermille && criticalCount == 0 {
            return .a
        }
        if earlyMarginPermille >= Spec.gradeBEarlyMarginPermille && Int64(criticalCount) <= Spec.gradeBMaxCriticals {
            return .b
        }
        return .c
    }

    // MARK: 3. Campaign Record Merging & Unlock Progression

    /// Merges two campaign record lists (commutative, associative, idempotent; ordered by UTF-8 bytes of `chapterID`).
    public static func mergeRecords(
        _ lhs: [IndustryFreightCampaignRecord],
        _ rhs: [IndustryFreightCampaignRecord]
    ) -> [IndustryFreightCampaignRecord] {
        normalizeRecords(lhs + rhs)
    }

    /// Applies one contract evaluation result into an existing record list without mutating inputs.
    public static func applyContractResult(
        _ result: IndustryFreightContractEvaluation,
        to records: [IndustryFreightCampaignRecord]
    ) -> [IndustryFreightCampaignRecord] {
        let candidate = IndustryFreightCampaignRecord(
            chapterID: result.chapterID,
            bestGrade: result.grade,
            bestElapsedDays: result.elapsedDays,
            bestDeliveredTons: result.totalDeliveredFinalTons
        )
        return normalizeRecords(records + [candidate])
    }

    /// Normalizes a record list: clamps values, deduplicates by `chapterID`, and sorts by UTF-8 bytes.
    public static func normalizeRecords(_ records: [IndustryFreightCampaignRecord]) -> [IndustryFreightCampaignRecord] {
        let cleaned = records
            .filter { !$0.chapterID.isEmpty }
            .map { rec in
                IndustryFreightCampaignRecord(
                    chapterID: rec.chapterID,
                    bestGrade: rec.bestGrade,
                    bestElapsedDays: clamp(rec.bestElapsedDays, min: 0, max: Spec.maxDays),
                    bestDeliveredTons: clamp(rec.bestDeliveredTons, min: 0, max: Spec.maxTons)
                )
            }
            .sorted { precedesUTF8($0.chapterID, $1.chapterID) }

        var result: [IndustryFreightCampaignRecord] = []
        for record in cleaned {
            if let last = result.last, last.chapterID.utf8.elementsEqual(record.chapterID.utf8) {
                result[result.count - 1] = mergeSingleRecord(last, record)
            } else {
                result.append(record)
            }
        }
        return result
    }

    private static func mergeSingleRecord(
        _ a: IndustryFreightCampaignRecord,
        _ b: IndustryFreightCampaignRecord
    ) -> IndustryFreightCampaignRecord {
        let bestGrade = max(a.bestGrade, b.bestGrade)
        let bestElapsed: Int64
        switch (a.bestGrade.isPassed, b.bestGrade.isPassed) {
        case (true, true):
            bestElapsed = min(a.bestElapsedDays, b.bestElapsedDays)
        case (true, false):
            bestElapsed = a.bestElapsedDays
        case (false, true):
            bestElapsed = b.bestElapsedDays
        case (false, false):
            bestElapsed = min(a.bestElapsedDays, b.bestElapsedDays)
        }
        return IndustryFreightCampaignRecord(
            chapterID: a.chapterID,
            bestGrade: bestGrade,
            bestElapsedDays: bestElapsed,
            bestDeliveredTons: max(a.bestDeliveredTons, b.bestDeliveredTons)
        )
    }

    /// Computes campaign rank from earned mastery points share in permille.
    public static func campaignRank(pointsPermille: Int64) -> IndustryFreightCampaignRank {
        IndustryFreightCampaignRank.allCases.last { pointsPermille >= $0.requiredPointsPermille } ?? .apprentice
    }

    /// Evaluates regional and overall campaign unlock progression using fixed-point resolution.
    /// Locked chapters do not grant mastery points or unlock downstream prerequisites.
    public static func evaluateCampaign(
        records: [IndustryFreightCampaignRecord],
        activeRegions: Set<IndustryFreightRegion> = Set(IndustryFreightRegion.allCases),
        chapters: [IndustryFreightChapterSpec] = IndustryFreightChainSpec.chapters
    ) -> IndustryFreightCampaignProgress {
        let normalized = normalizeRecords(records)
        var recordByID: [String: IndustryFreightCampaignRecord] = [:]
        for record in normalized {
            recordByID[record.chapterID] = record
        }

        let orderedChapters = chapters
            .filter { activeRegions.contains($0.region) }
            .sorted { lhs, rhs in
                if lhs.region.order != rhs.region.order { return lhs.region.order < rhs.region.order }
                if lhs.chapterOrder != rhs.chapterOrder { return lhs.chapterOrder < rhs.chapterOrder }
                return precedesUTF8(lhs.id, rhs.id)
            }

        // Fixed-point unlock resolution guarantees input-order independence across any prerequisite DAG.
        var unlockedIDs: Set<String> = []
        var effectiveGradeByID: [String: IndustryFreightContractGrade] = [:]
        var changed = true
        while changed {
            changed = false
            var regionPoints: [IndustryFreightRegion: Int64] = [:]
            var totalPoints: Int64 = 0
            for chapter in orderedChapters where unlockedIDs.contains(chapter.id) {
                let pts = (effectiveGradeByID[chapter.id] ?? .unmet).points
                regionPoints[chapter.region, default: 0] += pts
                totalPoints += pts
            }

            for chapter in orderedChapters where !unlockedIDs.contains(chapter.id) {
                let prereqMet: Bool
                if let prereqID = chapter.prerequisiteChapterID {
                    let minGrade = chapter.minimumPrerequisiteGrade ?? .c
                    let achieved = effectiveGradeByID[prereqID] ?? .unmet
                    prereqMet = unlockedIDs.contains(prereqID) && achieved >= minGrade
                } else {
                    prereqMet = true
                }
                let regPts = regionPoints[chapter.region, default: 0]
                if prereqMet && regPts >= chapter.requiredRegionPoints && totalPoints >= chapter.requiredTotalPoints {
                    unlockedIDs.insert(chapter.id)
                    if let rec = recordByID[chapter.id], rec.bestGrade.isPassed {
                        effectiveGradeByID[chapter.id] = rec.bestGrade
                    } else {
                        effectiveGradeByID[chapter.id] = .unmet
                    }
                    changed = true
                }
            }
        }

        var finalRegionPoints: [IndustryFreightRegion: Int64] = [:]
        var finalTotalPoints: Int64 = 0
        for chapter in orderedChapters where unlockedIDs.contains(chapter.id) {
            let pts = (effectiveGradeByID[chapter.id] ?? .unmet).points
            finalRegionPoints[chapter.region, default: 0] += pts
            finalTotalPoints += pts
        }

        let chapterStates: [IndustryFreightChapterState] = orderedChapters.map { chapter in
            let isUnlocked = unlockedIDs.contains(chapter.id)
            let rec = recordByID[chapter.id]
            if isUnlocked {
                let grade = effectiveGradeByID[chapter.id] ?? .unmet
                let status: IndustryFreightChapterUnlockStatus = grade.isPassed ? .completed : .unlocked
                return IndustryFreightChapterState(
                    chapter: chapter,
                    unlockStatus: status,
                    bestGrade: grade,
                    bestElapsedDays: grade.isPassed ? rec?.bestElapsedDays : nil,
                    bestDeliveredTons: rec?.bestDeliveredTons ?? 0,
                    earnedPoints: grade.points,
                    missingPrerequisiteChapterID: nil,
                    missingRegionPoints: 0,
                    missingTotalPoints: 0
                )
            } else {
                let missingPrereq: String?
                if let prereqID = chapter.prerequisiteChapterID {
                    let minGrade = chapter.minimumPrerequisiteGrade ?? .c
                    let achieved = effectiveGradeByID[prereqID] ?? .unmet
                    missingPrereq = (unlockedIDs.contains(prereqID) && achieved >= minGrade) ? nil : prereqID
                } else {
                    missingPrereq = nil
                }
                let regPts = finalRegionPoints[chapter.region, default: 0]
                return IndustryFreightChapterState(
                    chapter: chapter,
                    unlockStatus: .locked,
                    bestGrade: .unmet,
                    bestElapsedDays: nil,
                    bestDeliveredTons: 0,
                    earnedPoints: 0,
                    missingPrerequisiteChapterID: missingPrereq,
                    missingRegionPoints: max(0, chapter.requiredRegionPoints - regPts),
                    missingTotalPoints: max(0, chapter.requiredTotalPoints - finalTotalPoints)
                )
            }
        }

        let orderedRegions = IndustryFreightRegion.allCases.filter { activeRegions.contains($0) }
        let regionProgress: [IndustryFreightRegionCampaignProgress] = orderedRegions.map { region in
            let states = chapterStates.filter { $0.chapter.region == region }
            let completed = states.count { $0.unlockStatus == .completed }
            let total = states.count
            let earned = states.reduce(Int64(0)) { $0 + $1.earnedPoints }
            let maxPts = Int64(total) * IndustryFreightContractGrade.s.points
            let nextChapter = states.first { $0.unlockStatus == .unlocked }?.chapter.id
                ?? states.first { $0.unlockStatus == .completed && $0.bestGrade < .s }?.chapter.id
            return IndustryFreightRegionCampaignProgress(
                region: region,
                completedChapters: completed,
                totalChapters: total,
                earnedPoints: earned,
                maxPoints: maxPts,
                completionPermille: permille(Int64(completed), of: Int64(total)),
                pointsPermille: permille(earned, of: maxPts),
                nextUnlockedChapterID: nextChapter
            )
        }

        let totalCompleted = chapterStates.count { $0.unlockStatus == .completed }
        let totalChapters = chapterStates.count
        let maxPoints = Int64(totalChapters) * IndustryFreightContractGrade.s.points
        let completionPermille = permille(Int64(totalCompleted), of: Int64(totalChapters))
        let pointsPermille = permille(finalTotalPoints, of: maxPoints)
        let recommendedChapterID = chapterStates.first { $0.unlockStatus == .unlocked }?.chapter.id
            ?? chapterStates.first { $0.unlockStatus == .completed && $0.bestGrade < .s }?.chapter.id

        return IndustryFreightCampaignProgress(
            chapters: chapterStates,
            regions: regionProgress,
            completedChapters: totalCompleted,
            totalChapters: totalChapters,
            earnedPoints: finalTotalPoints,
            maxPoints: maxPoints,
            completionPermille: completionPermille,
            pointsPermille: pointsPermille,
            rank: campaignRank(pointsPermille: pointsPermille),
            recommendedChapterID: recommendedChapterID
        )
    }

    // MARK: 4. Canonical Cross-Platform Case Formatting

    /// Runs one worked standard case and formats its deterministic canonical answer line.
    public static func answer(_ workedCase: IndustryFreightStandardCase) -> String {
        let input = IndustryFreightContractInput(
            chapterID: workedCase.chapterID,
            elapsedDays: workedCase.elapsedDays,
            deliveredFinalTonsSoFar: workedCase.deliveredFinalTonsSoFar,
            stageObservations: workedCase.stageObservations
        )
        guard let contract = evaluateContract(input) else {
            return "\(workedCase.id) invalid-chapter=\(workedCase.chapterID)"
        }
        let updatedRecords = applyContractResult(contract, to: workedCase.priorCampaignRecords)
        let campaign = evaluateCampaign(records: updatedRecords, activeRegions: workedCase.activeRegions)

        let stageSummary = contract.chain.stages.map { st in
            "s\(st.stageIndex):\(st.deliveredTons)/\(st.producedOutputTons)/\(st.spilledTons)/\(st.unshippedSupplyTons)/\(st.transferBonusPermille)"
        }.joined(separator: ",")

        let alertSummary = contract.alerts.map { alert in
            "\(alert.stageIndex):\(alert.kind.rawValue):\(alert.severity.code):\(alert.metricPermille):\(alert.shortfallTons)"
        }.joined(separator: ",")

        let regionSummary = campaign.regions.map { reg in
            "\(reg.region.rawValue)=\(reg.completedChapters)/\(reg.totalChapters):\(reg.earnedPoints)"
        }.joined(separator: ",")

        let unlockedSummary = campaign.chapters
            .filter { $0.unlockStatus != .locked }
            .map { "\($0.chapter.id)=\($0.unlockStatus == .completed ? $0.bestGrade.letter : "open")" }
            .joined(separator: ",")

        let nextRec = campaign.recommendedChapterID ?? "none"
        let massOk = contract.chain.stages.allSatisfy(\.conservesMass)

        return "\(workedCase.id) \(contract.chapterID) st=\(contract.status.rawValue) gr=\(contract.grade.letter) "
            + "out=\(contract.totalDeliveredFinalTons)/\(contract.targetFinalTons)(\(contract.progressPermille)) "
            + "day=\(contract.elapsedDays)/\(contract.deadlineDays)(\(contract.earlyMarginPermille)) "
            + "intact=\(contract.chain.isChainUnbroken) mass=\(massOk) "
            + "bon=\(contract.chain.effectiveTransferBonusPermille) cred=\(contract.chain.totalCredits)+\(contract.contractRewardCredits)=\(contract.totalEarnedCredits) "
            + "stages=[\(stageSummary)] alerts=[\(alertSummary)] "
            + "camp=\(campaign.completedChapters)/\(campaign.totalChapters):\(campaign.earnedPoints)/\(campaign.maxPoints)(\(campaign.pointsPermille)) "
            + "rank=\(campaign.rank.rawValue) next=\(nextRec) reg=[\(regionSummary)] unl=[\(unlockedSummary)]"
    }
}
