import Foundation

// Decision 1518: the integer engine of the station crowd flow contract
// (`Map3DStationCrowdFlowRegistry`). Deterministic and platform independent:
// no floating point, no randomness, no rendering. The same inputs give the
// same figures, door by door and station by station, on every device.

public enum Map3DStationCrowdFlowError: Error, Sendable, Equatable {
    case waitingOutOfRange(Int)
    case areaOutOfRange(Int)
    case widthOutOfRange(Int)
    case carCountOutOfRange(Int)
    case doorsPerCarOutOfRange(Int)
    /// Not even one file fits between the yellow lines.
    case platformTooNarrowForQueue(queueDepthMm: Int)
    case emptyStationID
    case duplicateStationID(String)
    case multipleFocusedStations
    case desiredActorsOutOfRange(String, Int)
    case distanceOutOfRange(String, Int)
    case caseInputMissing(String)
}

/// What one platform face shows.
public struct Map3DStationCrowdPlatformResult: Sendable, Equatable, Codable {
    public let densityPer100Sqm: Int
    public let level: Map3DStationCrowdDensityLevel
    public let platformOvercrowded: Bool
    public let desiredActors: Int
    public let queueDepthMm: Int
    public let queueFile: Map3DStationCrowdQueueFile
    /// Each lane's centre, measured from the edge of the platform the train
    /// stops at; every lane lies wholly behind the yellow line.
    public let laneCenterOffsetsMm: [Int]
    public let totalDoorZones: Int
    /// Figures at each door, car by car, door by door; sums to
    /// `desiredActors`.
    public let doorZoneActors: [Int]
    public let maxQueueRows: Int
    public let withinYellowLine: Bool
}

public struct Map3DStationCrowdSceneAllocation: Sendable, Equatable, Codable {
    public let stationID: String
    public let desiredActors: Int
    public let lod: Map3DStationCrowdLOD
    public let drawnActors: Int
}

/// What the whole scene draws; `allocations` in priority order (the focused
/// station, then nearer, then by station id).
public struct Map3DStationCrowdSceneResult: Sendable, Equatable, Codable {
    public let tier: Map3DStationCrowdDeviceTier
    public let maxScenePedestrians: Int
    public let totalDemand: Int
    public let drawn: Int
    public let focusFloor: Int
    public let focusDrawn: Int
    public let animatedDrawn: Int
    public let staticDrawn: Int
    public let allocations: [Map3DStationCrowdSceneAllocation]
}

public enum Map3DStationCrowdFlowEngine: Sendable {
    private typealias Registry = Map3DStationCrowdFlowRegistry

    // MARK: - 1. Density and representative figures

    /// `(waitingPassengers * 100) / usableAreaSqm`, rounded down.
    public static func densityPer100Sqm(waitingPassengers: Int, usableAreaSqm: Int) throws -> Int {
        guard (0...Registry.maxWaitingPassengers).contains(waitingPassengers) else {
            throw Map3DStationCrowdFlowError.waitingOutOfRange(waitingPassengers)
        }
        guard (1...Registry.maxUsableAreaSqm).contains(usableAreaSqm) else {
            throw Map3DStationCrowdFlowError.areaOutOfRange(usableAreaSqm)
        }
        return (waitingPassengers * 100) / usableAreaSqm
    }

    /// The highest level whose start the density reaches.
    public static func densityLevel(densityPer100Sqm: Int) -> Map3DStationCrowdDensityLevel {
        var level = Map3DStationCrowdDensityLevel.sparse
        for threshold in Registry.densityThresholds where densityPer100Sqm >= threshold.fromPer100Sqm {
            level = threshold.level
        }
        return level
    }

    /// One figure per passenger up to 20, then one per four more, never
    /// more than `maxPlatformActors`.
    public static func desiredActors(waitingPassengers: Int) -> Int {
        guard waitingPassengers > 0 else { return 0 }
        let passThrough = Registry.compressionPassThrough
        let raw = waitingPassengers <= passThrough
            ? waitingPassengers
            : passThrough + (waitingPassengers - passThrough) / Registry.compressionDivisor
        return min(Registry.maxPlatformActors, raw)
    }

    // MARK: - 2. Yellow line and door queues

    /// Each door zone's weight: the middle car or cars (under the stairs
    /// and escalators) `+250‰`, the two end cars `-200‰` (from three cars
    /// on), the rest `1000‰`.
    public static func doorZoneWeightsPermille(carCount: Int, doorsPerCar: Int) -> [Int] {
        let centre: Set<Int> = [(carCount - 1) / 2, carCount / 2]
        let ends: Set<Int> = carCount >= 3 ? [0, carCount - 1] : []
        var weights: [Int] = []
        weights.reserveCapacity(carCount * doorsPerCar)
        for car in 0..<carCount {
            let weight: Int
            if centre.contains(car) {
                weight = Registry.baseZoneWeightPermille + Registry.hotZoneBonusPermille
            } else if ends.contains(car) {
                weight = Registry.baseZoneWeightPermille - Registry.coldZonePenaltyPermille
            } else {
                weight = Registry.baseZoneWeightPermille
            }
            weights.append(contentsOf: repeatElement(weight, count: doorsPerCar))
        }
        return weights
    }

    /// Largest remainder: each zone gets `total * weight / sum` rounded
    /// down, and the people left over go one each to the zones with the
    /// largest remainders (the lower index first on a tie). The result
    /// sums to `total` exactly and has no negative entry. `weights` must be
    /// positive.
    public static func partition(total: Int, weights: [Int]) -> [Int] {
        let whole = weights.reduce(0, +)
        guard total > 0, whole > 0 else { return Array(repeating: 0, count: weights.count) }
        var shares = weights.map { total * $0 / whole }
        let rests = weights.map { total * $0 % whole }
        let left = total - shares.reduce(0, +)
        let order = weights.indices.sorted { a, b in rests[a] != rests[b] ? rests[a] > rests[b] : a < b }
        for index in order.prefix(left) {
            shares[index] += 1
        }
        return shares
    }

    public static func evaluatePlatform(_ input: Map3DStationCrowdPlatformInput) throws -> Map3DStationCrowdPlatformResult {
        let density = try densityPer100Sqm(waitingPassengers: input.waitingPassengers, usableAreaSqm: input.usableAreaSqm)
        guard (1...Registry.maxPlatformWidthMm).contains(input.platformWidthMm) else {
            throw Map3DStationCrowdFlowError.widthOutOfRange(input.platformWidthMm)
        }
        guard Registry.carCountRange.contains(input.carCount) else {
            throw Map3DStationCrowdFlowError.carCountOutOfRange(input.carCount)
        }
        guard Registry.doorsPerCarRange.contains(input.doorsPerCar) else {
            throw Map3DStationCrowdFlowError.doorsPerCarOutOfRange(input.doorsPerCar)
        }
        let setback = Registry.yellowLineSetbackMm
        let spacing = Registry.queueSpacingMm
        let depth = input.platformWidthMm - (input.isIslandPlatform ? 2 * setback : setback)
        guard depth >= spacing else {
            throw Map3DStationCrowdFlowError.platformTooNarrowForQueue(queueDepthMm: depth)
        }
        let file: Map3DStationCrowdQueueFile = depth < Registry.minSafeQueueDepthMm ? .narrowPlatformSingleFile : .doubleFile
        let lanes = file == .narrowPlatformSingleFile ? 1 : 2
        let offsets = (0..<lanes).map { setback + spacing / 2 + $0 * spacing }
        let within = offsets.allSatisfy { $0 - spacing / 2 >= setback && $0 + spacing / 2 <= setback + depth }
        let level = densityLevel(densityPer100Sqm: density)
        let actors = desiredActors(waitingPassengers: input.waitingPassengers)
        let shares = partition(total: actors, weights: doorZoneWeightsPermille(carCount: input.carCount, doorsPerCar: input.doorsPerCar))
        let rows = ((shares.max() ?? 0) + lanes - 1) / lanes
        return Map3DStationCrowdPlatformResult(
            densityPer100Sqm: density, level: level, platformOvercrowded: level == .crushWarning,
            desiredActors: actors, queueDepthMm: depth, queueFile: file, laneCenterOffsetsMm: offsets,
            totalDoorZones: input.carCount * input.doorsPerCar, doorZoneActors: shares, maxQueueRows: rows,
            withinYellowLine: within
        )
    }

    // MARK: - 3. Distance and the scene budget

    public static func lod(cameraDistanceM: Int) -> Map3DStationCrowdLOD {
        if cameraDistanceM < Registry.animatedFullBelowM { return .animatedFull }
        if cameraDistanceM < Registry.staticBelowM { return .staticBillboardOrLowPoly }
        return .culled
    }

    /// Culled stations want nobody. When the rest want more than the tier
    /// allows, the focused station first keeps `min(its want, 400‰ of the
    /// cap)`; the room left is shared in proportion to what each station
    /// (the focused one's remainder included) still wants, rounded down,
    /// and the figures left over go one each in priority order to the
    /// stations whose share was rounded. Never more than the cap, never
    /// more than a station wants.
    public static func allocateScene(
        tier: Map3DStationCrowdDeviceTier, stations: [Map3DStationCrowdSceneStation]
    ) throws -> Map3DStationCrowdSceneResult {
        var seen = Set<String>()
        var focusedCount = 0
        for station in stations {
            guard !station.stationID.isEmpty else { throw Map3DStationCrowdFlowError.emptyStationID }
            guard seen.insert(station.stationID).inserted else {
                throw Map3DStationCrowdFlowError.duplicateStationID(station.stationID)
            }
            guard (0...Registry.maxSceneDesiredActors).contains(station.desiredActors) else {
                throw Map3DStationCrowdFlowError.desiredActorsOutOfRange(station.stationID, station.desiredActors)
            }
            guard (0...Registry.maxCameraDistanceM).contains(station.cameraDistanceM) else {
                throw Map3DStationCrowdFlowError.distanceOutOfRange(station.stationID, station.cameraDistanceM)
            }
            if station.isFocusedStation { focusedCount += 1 }
        }
        guard focusedCount <= 1 else { throw Map3DStationCrowdFlowError.multipleFocusedStations }

        let cap = Registry.maxScenePedestrians(tier)
        let order = stations.sorted { a, b in
            if a.isFocusedStation != b.isFocusedStation { return a.isFocusedStation }
            if a.cameraDistanceM != b.cameraDistanceM { return a.cameraDistanceM < b.cameraDistanceM }
            return a.stationID.unicodeScalars.lexicographicallyPrecedes(b.stationID.unicodeScalars)
        }
        let levels = order.map { lod(cameraDistanceM: $0.cameraDistanceM) }
        let demand = zip(order, levels).map { $1 == .culled ? 0 : $0.desiredActors }
        let total = demand.reduce(0, +)
        let focusIndex = order.firstIndex { $0.isFocusedStation }
        let floor = focusIndex.map { min(demand[$0], cap * Registry.minFocusedStationSharePermille / 1_000) } ?? 0

        var drawn = demand
        if total > cap {
            var rest = demand
            drawn = Array(repeating: 0, count: order.count)
            if let focusIndex {
                drawn[focusIndex] = floor
                rest[focusIndex] -= floor
            }
            let room = cap - floor
            let restSum = rest.reduce(0, +)
            var rounded = Array(repeating: false, count: order.count)
            for index in order.indices {
                drawn[index] += room * rest[index] / restSum
                rounded[index] = room * rest[index] % restSum > 0
            }
            var left = cap - drawn.reduce(0, +)
            for index in order.indices where left > 0 && rounded[index] {
                drawn[index] += 1
                left -= 1
            }
        }

        let allocations = order.indices.map {
            Map3DStationCrowdSceneAllocation(
                stationID: order[$0].stationID, desiredActors: order[$0].desiredActors, lod: levels[$0], drawnActors: drawn[$0]
            )
        }
        return Map3DStationCrowdSceneResult(
            tier: tier, maxScenePedestrians: cap, totalDemand: total, drawn: drawn.reduce(0, +), focusFloor: floor,
            focusDrawn: focusIndex.map { drawn[$0] } ?? 0,
            animatedDrawn: allocations.filter { $0.lod == .animatedFull }.reduce(0) { $0 + $1.drawnActors },
            staticDrawn: allocations.filter { $0.lod == .staticBillboardOrLowPoly }.reduce(0) { $0 + $1.drawnActors },
            allocations: allocations
        )
    }

    // MARK: - 4. The 16 standard cases

    /// The case's line, in the exact form of its `expected`.
    public static func format(_ standardCase: Map3DStationCrowdCase) throws -> String {
        let id = standardCase.id
        switch standardCase.kind {
        case .platform:
            guard let input = standardCase.platform else { throw Map3DStationCrowdFlowError.caseInputMissing(id) }
            let result = try evaluatePlatform(input)
            let doors = (0..<input.carCount).map { car in
                result.doorZoneActors[(car * input.doorsPerCar)..<((car + 1) * input.doorsPerCar)]
                    .map(String.init).joined(separator: ",")
            }.joined(separator: "/")
            return [
                "\(id) platform",
                "waiting=\(input.waitingPassengers)",
                "area=\(input.usableAreaSqm)",
                "density=\(result.densityPer100Sqm)",
                "level=\(result.level.rawValue)",
                "overcrowded=\(result.platformOvercrowded)",
                "actors=\(result.desiredActors)",
                "depth=\(result.queueDepthMm)",
                "file=\(result.queueFile.rawValue)",
                "lanes=\(result.laneCenterOffsetsMm.map(String.init).joined(separator: ","))",
                "zones=\(result.totalDoorZones)",
                "doors=\(doors)",
                "sum=\(result.doorZoneActors.reduce(0, +))",
                "maxRows=\(result.maxQueueRows)",
            ].joined(separator: " ")
        case .scene:
            guard let tier = standardCase.tier else { throw Map3DStationCrowdFlowError.caseInputMissing(id) }
            let result = try allocateScene(tier: tier, stations: standardCase.stations)
            let alloc = result.allocations.map {
                "\($0.stationID):\($0.drawnActors)/\($0.desiredActors):\($0.lod.rawValue)"
            }.joined(separator: ",")
            return [
                "\(id) scene",
                "tier=\(tier.rawValue)",
                "cap=\(result.maxScenePedestrians)",
                "demand=\(result.totalDemand)",
                "drawn=\(result.drawn)",
                "focusFloor=\(result.focusFloor)",
                "focus=\(result.focusDrawn)",
                "animated=\(result.animatedDrawn)",
                "static=\(result.staticDrawn)",
                "alloc=\(alloc)",
            ].joined(separator: " ")
        case .lod:
            guard let distance = standardCase.distanceM else { throw Map3DStationCrowdFlowError.caseInputMissing(id) }
            return "\(id) lod distance=\(distance) level=\(lod(cameraDistanceM: distance).rawValue)"
        }
    }

    /// Every case and scenario recomputed: an empty list when the registry
    /// and the engine agree, otherwise one line per problem.
    public static func selfCheck() -> [String] {
        var problems: [String] = []
        let ids = Registry.cases.map(\.id)
        let wanted = (1...16).map { $0 < 10 ? "C0\($0)" : "C\($0)" }
        if ids != wanted { problems.append("case ids \(ids) are not C01...C16") }
        for standardCase in Registry.cases {
            do {
                let line = try format(standardCase)
                if line != standardCase.expected {
                    problems.append("\(standardCase.id): \(line) != \(standardCase.expected)")
                }
                if let scenarioID = standardCase.scenarioID, Registry.scenario(id: scenarioID)?.input != standardCase.platform {
                    problems.append("\(standardCase.id): inputs differ from scenario \(scenarioID)")
                }
            } catch {
                problems.append("\(standardCase.id): \(error)")
            }
        }
        if Registry.scenarios.count != 12 || Set(Registry.scenarios.map(\.id)).count != 12 {
            problems.append("the registry does not hold 12 unique scenarios")
        }
        for scenario in Registry.scenarios {
            do {
                let result = try evaluatePlatform(scenario.input)
                if result.doorZoneActors.reduce(0, +) != result.desiredActors || result.doorZoneActors.contains(where: { $0 < 0 }) {
                    problems.append("\(scenario.id): door zones do not conserve the figures")
                }
                if !result.withinYellowLine { problems.append("\(scenario.id): a lane crosses the yellow line") }
            } catch {
                problems.append("\(scenario.id): \(error)")
            }
        }
        return problems
    }
}
