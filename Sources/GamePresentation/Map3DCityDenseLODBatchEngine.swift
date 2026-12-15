import Foundation

// Decision 1512: the integer engine of ``Map3DCityDenseLODBatchRegistry``.
// It picks a dense city building's distance tier (with hysteresis and the
// hero landmark's longer reach), merges a frame's instances into batches
// per pass, counts the triple-buffered instance ring's bytes, and holds the
// frame to its device's draw call, triangle and ring budget, climbing the
// downgrade ladder until the frame fits. Every number it uses comes from
// the registry; it writes none of its own.

/// One merged instanced draw: one pass, mesh, tier and material bucket, at
/// most ``Map3DCityDenseLODBatchRegistry/maxInstancesPerBatch`` instances.
public struct Map3DCityDenseInstancedDrawBatch: Sendable, Equatable, Codable {
    public var pass: Map3DCityDenseRenderPass
    public var meshAssetID: Int
    public var lodTier: Map3DCityDenseLODTier
    public var materialBucketID: Int
    public var instanceCount: Int
    /// The batch's first instance in the frame's slot, in bytes (page aligned).
    public var byteOffset: Int

    public init(pass: Map3DCityDenseRenderPass, meshAssetID: Int, lodTier: Map3DCityDenseLODTier,
                materialBucketID: Int, instanceCount: Int, byteOffset: Int) {
        self.pass = pass
        self.meshAssetID = meshAssetID
        self.lodTier = lodTier
        self.materialBucketID = materialBucketID
        self.instanceCount = instanceCount
        self.byteOffset = byteOffset
    }
}

/// One group already given its tier, ready to batch.
public struct Map3DCityDenseDrawItem: Sendable, Equatable, Codable {
    public var pass: Map3DCityDenseRenderPass
    public var meshAssetID: Int
    public var lodTier: Map3DCityDenseLODTier
    public var materialBucketID: Int
    public var instanceCount: Int
    public var trianglesPerInstance: Int

    public init(pass: Map3DCityDenseRenderPass, meshAssetID: Int, lodTier: Map3DCityDenseLODTier,
                materialBucketID: Int, instanceCount: Int, trianglesPerInstance: Int) {
        self.pass = pass
        self.meshAssetID = meshAssetID
        self.lodTier = lodTier
        self.materialBucketID = materialBucketID
        self.instanceCount = instanceCount
        self.trianglesPerInstance = trianglesPerInstance
    }
}

/// A frame's batches and what was turned away.
public struct Map3DCityDenseBatchPlan: Sendable, Equatable, Codable {
    /// In pass order, then by mesh, tier and material bucket.
    public var batches: [Map3DCityDenseInstancedDrawBatch]
    /// Items whose material bucket belongs to another pass.
    public var rejected: [Map3DCityDenseDrawItem]
    /// Triangles of the accepted, drawn items.
    public var triangles: Int
    /// One ring slot: every batch rounded up to whole pages.
    public var frameBytes: Int
    /// All ring slots.
    public var ringBytes: Int

    public var rejectedInstances: Int { rejected.reduce(0) { $0 + $1.instanceCount } }
}

/// The gate's word on one frame.
public struct Map3DCityDenseGateResult: Sendable, Equatable, Codable {
    public var verdict: Map3DCityDenseBudgetVerdict
    /// The ladder's steps this verdict calls for, in order.
    public var recommended: [Map3DCityDenseDowngradeStep]
}

/// A frame measured at one rung of the ladder.
public struct Map3DCityDenseFrameMeasure: Sendable, Equatable, Codable {
    public var drawCalls: Int
    public var triangles: Int
    public var frameBytes: Int
    public var ringBytes: Int
    public var batches: Int
    public var verdict: Map3DCityDenseBudgetVerdict
}

/// What a scenario's run gives.
public struct Map3DCityDenseScenarioOutcome: Sendable, Equatable, Codable {
    /// Instances at each tier before the ladder, nearest first.
    public var instancesPerTier: [Int]
    public var rejectedInstances: Int
    public var initial: Map3DCityDenseFrameMeasure
    public var applied: [Map3DCityDenseDowngradeStep]
    public var final: Map3DCityDenseFrameMeasure
}

public enum Map3DCityDenseLODBatchEngine {
    private typealias Registry = Map3DCityDenseLODBatchRegistry

    // MARK: 1. The tier

    /// The distance from which a building is culled.
    public static func cullMeters(isHeroLandmark: Bool) -> Int {
        isHeroLandmark ? Registry.heroLandmarkCullMeters : Registry.farMassingMaxMeters
    }

    /// The tier's `lower ..< upper` range in metres; `upper` is `nil` for `culled`.
    public static func range(of tier: Map3DCityDenseLODTier, isHeroLandmark: Bool,
                             nearMaxMeters: Int = Map3DCityDenseLODBatchRegistry.nearDetailedMaxMeters) -> (lower: Int, upper: Int?) {
        switch tier {
        case .nearDetailed: (0, nearMaxMeters)
        case .midSimplified: (nearMaxMeters, Registry.midSimplifiedMaxMeters)
        case .farMassingBox: (Registry.midSimplifiedMaxMeters, cullMeters(isHeroLandmark: isHeroLandmark))
        case .culled: (cullMeters(isHeroLandmark: isHeroLandmark), nil)
        }
    }

    /// The tier by distance alone.
    public static func rawTier(distanceMeters: Int, isHeroLandmark: Bool,
                               nearMaxMeters: Int = Map3DCityDenseLODBatchRegistry.nearDetailedMaxMeters) -> Map3DCityDenseLODTier {
        let d = max(0, distanceMeters)
        if d < nearMaxMeters { return .nearDetailed }
        if d < Registry.midSimplifiedMaxMeters { return .midSimplified }
        if d < cullMeters(isHeroLandmark: isHeroLandmark) { return .farMassingBox }
        return .culled
    }

    /// The tier to draw at: the previous tier is kept while the distance is
    /// within ``Map3DCityDenseLODBatchRegistry/lodHysteresisMeters`` of its
    /// range (`lower - band <= d < upper + band`), else the tier by distance.
    /// A hero landmark is never culled short of its reach.
    public static func evaluateTier(distanceMeters: Int, previousTier: Map3DCityDenseLODTier?,
                                    isHeroLandmark: Bool) -> Map3DCityDenseLODTier {
        let d = max(0, distanceMeters)
        var tier = rawTier(distanceMeters: d, isHeroLandmark: isHeroLandmark)
        if let previous = previousTier, previous != tier {
            let band = Registry.lodHysteresisMeters
            let (lower, upper) = range(of: previous, isHeroLandmark: isHeroLandmark)
            if d >= lower - band, upper.map({ d < $0 + band }) ?? true {
                tier = previous
            }
        }
        if isHeroLandmark, tier == .culled, d < Registry.heroLandmarkCullMeters {
            tier = .farMassingBox
        }
        return tier
    }

    // MARK: 2. Batches and the ring

    /// `bytes` rounded up to a whole number of ring pages.
    public static func pageAligned(_ bytes: Int) -> Int {
        let page = Registry.ringPageAlignmentBytes
        return (bytes + page - 1) / page * page
    }

    /// One batch's bytes in a ring slot.
    public static func batchBytes(instanceCount: Int) -> Int {
        pageAligned(instanceCount * Registry.instanceStrideBytes)
    }

    /// Whether `item` may be drawn in its pass: its material bucket must
    /// belong to the same pass.
    public static func accepts(_ item: Map3DCityDenseDrawItem) -> Bool {
        Registry.pass(ofMaterialBucket: item.materialBucketID) == item.pass
    }

    /// Merges `items` by `(pass, meshAssetID, lodTier, materialBucketID)`,
    /// leaves out culled items, turns away items of another pass's
    /// material, splits each key into batches of at most
    /// ``Map3DCityDenseLODBatchRegistry/maxInstancesPerBatch`` and lays them
    /// out on page boundaries.
    public static func batch(_ items: [Map3DCityDenseDrawItem]) -> Map3DCityDenseBatchPlan {
        struct Key: Hashable, Comparable {
            var pass: Int
            var mesh: Int
            var tier: Int
            var material: Int
            static func < (a: Key, b: Key) -> Bool {
                (a.pass, a.mesh, a.tier, a.material) < (b.pass, b.mesh, b.tier, b.material)
            }
        }
        var totals: [Key: Int] = [:]
        var rejected: [Map3DCityDenseDrawItem] = []
        var triangles = 0
        for item in items where item.lodTier != .culled && item.instanceCount > 0 {
            guard accepts(item) else {
                rejected.append(item)
                continue
            }
            let key = Key(pass: item.pass.rank, mesh: item.meshAssetID, tier: item.lodTier.rank, material: item.materialBucketID)
            totals[key, default: 0] += item.instanceCount
            triangles += item.instanceCount * item.trianglesPerInstance
        }
        var batches: [Map3DCityDenseInstancedDrawBatch] = []
        var offset = 0
        for key in totals.keys.sorted() {
            guard let pass = Map3DCityDenseRenderPass.allCases.first(where: { $0.rank == key.pass }),
                  let tier = Map3DCityDenseLODTier.allCases.first(where: { $0.rank == key.tier }),
                  var left = totals[key] else { continue }
            while left > 0 {
                let count = min(left, Registry.maxInstancesPerBatch)
                batches.append(.init(pass: pass, meshAssetID: key.mesh, lodTier: tier, materialBucketID: key.material,
                                     instanceCount: count, byteOffset: offset))
                offset += batchBytes(instanceCount: count)
                left -= count
            }
        }
        return Map3DCityDenseBatchPlan(batches: batches, rejected: rejected, triangles: triangles,
                                       frameBytes: offset, ringBytes: offset * Registry.tripleBufferSlotCount)
    }

    // MARK: 3. The budget gate

    /// The verdict of a frame on `deviceClass`: over any hard limit (the
    /// ring's included) is `exceededForceBoxFallback`, else over a soft
    /// limit is `throttleLodBias`.
    public static func gate(deviceClass: Map3DCityDenseDeviceClass, drawCalls: Int, triangles: Int,
                            ringBytes: Int) -> Map3DCityDenseGateResult {
        let budget = Registry.budget(for: deviceClass)
        let steps = Map3DCityDenseDowngradeStep.allCases
        if drawCalls > budget.maxDrawCallsHard || triangles > budget.maxTrianglesHard
            || ringBytes > budget.maxInstanceRingBytesHard {
            return .init(verdict: .exceededForceBoxFallback, recommended: steps)
        }
        if drawCalls > budget.maxDrawCallsSoft || triangles > budget.maxTrianglesSoft {
            return .init(verdict: .throttleLodBias, recommended: Array(steps.dropLast()))
        }
        return .init(verdict: .withinBudget, recommended: [])
    }

    // MARK: 4. A scenario

    /// The tier of `group` with the first `level` steps of the ladder taken.
    /// The ladder moves only opaque structures; trains and glass keep theirs.
    public static func tier(of group: Map3DCityDenseInstanceGroup, level: Int) -> Map3DCityDenseLODTier {
        let base = evaluateTier(distanceMeters: group.distanceMeters, previousTier: group.previousTier,
                                isHeroLandmark: group.isHeroLandmark)
        guard group.pass == .opaqueStructure, base != .culled else { return base }
        let steps = Map3DCityDenseDowngradeStep.allCases
        if level >= steps.count { return .farMassingBox }
        if level > steps.firstIndex(of: .shrinkNearRadius) ?? 0, base == .nearDetailed,
           group.distanceMeters >= Registry.shrunkNearRadiusMeters {
            return .farMassingBox
        }
        if level > steps.firstIndex(of: .demoteMidToFarMassing) ?? 0, base == .midSimplified {
            return .farMassingBox
        }
        return base
    }

    /// The frame of `scenario` with the first `level` steps taken.
    public static func measure(_ scenario: Map3DCityDenseViewScenario, level: Int) -> (Map3DCityDenseFrameMeasure, Map3DCityDenseBatchPlan) {
        let items = scenario.groups.map { group -> Map3DCityDenseDrawItem in
            let tier = tier(of: group, level: level)
            return .init(pass: group.pass, meshAssetID: group.meshAssetID, lodTier: tier,
                         materialBucketID: group.materialBucketID, instanceCount: group.instanceCount,
                         trianglesPerInstance: group.trianglesPerInstance(at: tier))
        }
        let plan = batch(items)
        let drawCalls = scenario.fixedDrawCalls + plan.batches.count
        let triangles = scenario.fixedTriangles + plan.triangles
        let verdict = gate(deviceClass: scenario.deviceClass, drawCalls: drawCalls, triangles: triangles,
                           ringBytes: plan.ringBytes).verdict
        return (.init(drawCalls: drawCalls, triangles: triangles, frameBytes: plan.frameBytes, ringBytes: plan.ringBytes,
                      batches: plan.batches.count, verdict: verdict), plan)
    }

    /// Runs `scenario`: measures it, then takes the ladder's steps one at a
    /// time until it is within budget or no step is left.
    public static func run(_ scenario: Map3DCityDenseViewScenario) -> Map3DCityDenseScenarioOutcome {
        var perTier = Map3DCityDenseLODTier.allCases.map { _ in 0 }
        for group in scenario.groups {
            perTier[tier(of: group, level: 0).rank] += group.instanceCount
        }
        let (initial, plan) = measure(scenario, level: 0)
        var final = initial
        var level = 0
        let steps = Map3DCityDenseDowngradeStep.allCases
        while final.verdict != .withinBudget, level < steps.count {
            level += 1
            final = measure(scenario, level: level).0
        }
        return .init(instancesPerTier: perTier, rejectedInstances: plan.rejectedInstances, initial: initial,
                     applied: Array(steps.prefix(level)), final: final)
    }

    // MARK: 5. The verbatim strings

    static func list(_ steps: [Map3DCityDenseDowngradeStep]) -> String {
        steps.isEmpty ? "none" : steps.map(\.rawValue).joined(separator: ",")
    }

    /// A scenario's run as one line, compared verbatim with its `expected`.
    public static func summary(of outcome: Map3DCityDenseScenarioOutcome) -> String {
        let tiers = zip(["near", "mid", "far", "culled"], outcome.instancesPerTier).map { "\($0):\($1)" }.joined(separator: ",")
        let a = outcome.initial
        let b = outcome.final
        return "tiers=\(tiers);batches=\(a.batches);drawCalls=\(a.drawCalls);triangles=\(a.triangles)"
            + ";frameBytes=\(a.frameBytes);ringBytes=\(a.ringBytes);rejected=\(outcome.rejectedInstances)"
            + ";verdict=\(a.verdict.rawValue);applied=\(list(outcome.applied));final=\(b.verdict.rawValue)"
            + ";finalDrawCalls=\(b.drawCalls);finalTriangles=\(b.triangles);finalRingBytes=\(b.ringBytes)"
    }

    /// A standard case's result as one line, compared verbatim with its `expected`.
    public static func outcome(of check: Map3DCityDenseVerificationCase) -> String {
        switch check.kind {
        case .lodTier:
            let tier = evaluateTier(distanceMeters: check.distanceMeters, previousTier: check.previousTier,
                                    isHeroLandmark: check.isHeroLandmark)
            return "tier=\(tier.rawValue)"
        case .batchSplit, .ringBytes, .crossPassMix:
            let tier = evaluateTier(distanceMeters: check.distanceMeters, previousTier: check.previousTier,
                                    isHeroLandmark: check.isHeroLandmark)
            let plan = batch([.init(pass: check.pass, meshAssetID: 1, lodTier: tier, materialBucketID: check.materialBucketID,
                                    instanceCount: check.instanceCount, trianglesPerInstance: 1)])
            switch check.kind {
            case .batchSplit:
                return "batches=\(plan.batches.count);sizes=\(plan.batches.map { String($0.instanceCount) }.joined(separator: ","))"
            case .ringBytes:
                return "frameBytes=\(plan.frameBytes);ringBytes=\(plan.ringBytes)"
            default:
                return "batches=\(plan.batches.count);rejectedItems=\(plan.rejected.count);rejectedInstances=\(plan.rejectedInstances)"
            }
        case .budgetGate:
            let result = gate(deviceClass: check.deviceClass, drawCalls: check.drawCalls, triangles: check.triangles,
                              ringBytes: check.ringBytes)
            return "verdict=\(result.verdict.rawValue);recommended=\(list(result.recommended))"
        }
    }

    /// Every scenario and case whose result is not its `expected`, as
    /// `id: got … expected …`; empty when all match.
    public static func mismatches() -> [String] {
        var found: [String] = []
        for scenario in Registry.scenarios {
            let got = summary(of: run(scenario))
            if got != scenario.expected { found.append("\(scenario.id): got \(got) expected \(scenario.expected)") }
        }
        for check in Registry.cases {
            let got = outcome(of: check)
            if got != check.expected { found.append("\(check.id): got \(got) expected \(check.expected)") }
        }
        return found
    }
}
