import GameCore

/// Decision 1629. A dry-rail estimate for the selected freight service.
/// Only the presentation layer uses the result, including a refusal.
public struct FreightTonnageShuntingAdvisor: Sendable {
    private typealias Registry = FreightTonnageRegistry
    private typealias Engine = RailFreightShuntingEngine

    let result: FreightTonnageResult
    let region: RailDiscoveryRegion
    let totalTons: Int
    private let siding: RailFreightShuntingSiding
    private let axleKg: Int
    private let marginM: Int
    private let usesRegionalTrack: Bool

    // The world has no separate propelling or yard-entry movement.
    private static let pushKmh = 15
    private static let entryKmh = 10

    /// Cheap, stable input for the view. Only a new load, selection or
    /// command needs another route search, never a change in position.
    public struct Selection: Hashable, Sendable {
        let train: TrainID
        let line: LineID?
        let cargoTons: Int

        public init?(world: GameWorld, train: TrainID) {
            let line = world.assignedLine(of: train)
            let cargo = world.cargoOnBoard(of: train)
            // Detached trains retain cargo until the next hourly settlement.
            // A passenger assignment always takes precedence.
            if let line {
                guard world.line(id: line)?.isFreight == true else { return nil }
            } else if cargo == 0 {
                return nil
            }
            self.train = train
            self.line = line
            cargoTons = Int(cargo)
        }
    }

    /// Decision 1655: snapshot the value world on the main actor and run the
    /// route-grade search off it with structured task cancellation.
    @concurrent public static func snapshot(world: GameWorld, selection: Selection) async -> Self? {
        guard !Task.isCancelled else { return nil }
        return Self(world: world, selection: selection)
    }

    public init?(world: GameWorld, selection: Selection) {
        guard !Task.isCancelled, let train = world.train(id: selection.train) else { return nil }
        let journey = selection.line.flatMap { world.lineJourney($0, pattern: world.assignedPattern(of: train.id)) }
        guard !Task.isCancelled else { return nil }
        let track = journey.flatMap { Track(journey: $0, world: world) }
        guard !Task.isCancelled else { return nil }
        self.init(
            region: RailDiscoveryRegion.detect(for: world) ?? .taiwan, type: train.type,
            cars: train.cars, cargoTons: selection.cargoTons, track: track
        )
    }

    /// Only the stretches travelled by this pattern, in both directions.
    struct Track {
        let gradePermille: Int
        let radiusM: Int

        init?(journey: LineJourney, world: GameWorld) {
            let pieces = LineMap.pieces(of: journey, in: world.network)
            guard !pieces.isEmpty else { return nil }
            var steepest = TrackGrade.level
            var slowest = CurveSpeedLimit.highest
            for (traversal, a, b) in pieces {
                guard !Task.isCancelled else { return nil }
                guard let alignment = world.trackAlignment(of: traversal.edge) else { return nil }
                let edge = alignment.edge
                let start = traversal.direction == .forward ? a : edge.length - b
                let end = traversal.direction == .forward ? b : edge.length - a
                // The grade increases in magnitude until the steady section,
                // then decreases. Clamp its start to the part actually used.
                let peak = min(end, max(start, edge.profile.startTransition))
                let grade = alignment.geometry.grade(at: peak)
                if !grade.isNoSteeper(than: steepest) { steepest = grade }

                // Mountain and guideway limits include non-curve restrictions.
                var limits = edge.speedLimits
                if edge.mountain || edge.system.speedLimit != nil {
                    guard let from = world.trackNode(edge.from), let to = world.trackNode(edge.to) else { return nil }
                    limits = CurveSpeedLimit.limits(from: from.position.plan, to: to.position.plan, curve: edge.curve, length: edge.length)
                }
                for limit in limits where limit.start < end && limit.end > start {
                    slowest = min(slowest, limit.speed)
                }
            }
            // A vertical transition may have a large rational denominator.
            let scaled = steepest.rise.magnitude.multipliedFullWidth(by: 1_000)
            let (whole, remainder) = steepest.run.magnitude.dividingFullWidth(scaled)
            gradePermille = Int(whole) + (remainder == 0 ? 0 : 1)
            // Invert decision 217's posted speed conservatively. With no
            // curve limit, use the speed threshold beyond which none is posted.
            radiusM = max(Registry.curveRadiusFloorM, Int(slowest * slowest * 100 / CurveSpeedLimit.kmhSquaredPerMetre))
        }
    }

    private static func profile(for region: RailDiscoveryRegion, type: TrainType?) -> (
        corridor: String, lead: String, wagon: String, siding: String
    ) {
        switch region {
        case .taiwan:
            if type == .alishan {
                return ("twAlishanMaterials", "afrDiesel", "twAggregateHopper", "twFenqihuMaterialsYard")
            }
            let lead: String
            switch type ?? .r200ChuKuang {
            case .r100ChuKuang, .blueTrain: lead = "traR100"
            case .e200ChuKuang: lead = "traE200"
            case .e500ChuKuang, .mingRi, .formosaStar: lead = "traE500"
            default: lead = "traR200"
            }
            return ("twNorthLinkHeping", lead, "twCementHopper", "twHepingCementSilo")
        case .hongKong:
            return ("hkEastRailFreight", "hkSandboxDiesel", "hkTankWagon", "hkHungHomFreightYard")
        case .kansai:
            return ("jpTokaidoFreight", "jrfEF210", "jpKoki", "jpNagoyaFreightTerminal")
        case .kyushu:
            return ("jpSanyoSenohachi", "jrfEF210", "jpKoki", "jpHiroshimaFreightTerminal")
        case .rovaniemi:
            return ("fiRovaniemiTimber", "vrSr3", "fiTimberWagon", "fiRovaniemiTimberYard")
        }
    }

    init?(region: RailDiscoveryRegion, type: TrainType? = nil, cars: Int, cargoTons: Int, track: Track? = nil) {
        let profile = Self.profile(for: region, type: type)
        guard (1...Registry.wagonCountCeiling).contains(cars), cargoTons >= 0,
              let lead = Registry.locomotives.first(where: { $0.id == profile.lead }),
              let wagon = Registry.wagons.first(where: { $0.id == profile.wagon }),
              let base = Registry.corridors.first(where: { $0.id == profile.corridor }),
              let siding = Registry.sidings.first(where: { $0.id == profile.siding }) else { return nil }

        let corridor = FreightTonnageCorridor(
            id: base.id, region: base.region, gauge: base.gauge, nameZh: base.nameZh,
            maxGradePermille: track?.gradePermille ?? base.maxGradePermille,
            minCurveRadiusM: track?.radiusM ?? base.minCurveRadiusM,
            rulingSpeedKmh: base.rulingSpeedKmh, axleLoadLimitKg: base.axleLoadLimitKg,
            helperLocomotiveId: base.helperLocomotiveId, splitAllowed: base.splitAllowed, source: base.source
        )
        // Every GameCore car can carry 40 t, including on maps whose
        // simulated wagon has a smaller capacity. Keep all the cargo for
        // the axle and traction checks without changing the registry.
        let gameWagon = FreightTonnageWagon(
            id: wagon.id, region: wagon.region, gauge: wagon.gauge, nameZh: wagon.nameZh,
            cargo: wagon.cargo, axles: wagon.axles, tareTons: wagon.tareTons,
            payloadCapacityTons: max(wagon.payloadCapacityTons, Int(Freight.tonsPerCar)),
            lengthM: wagon.lengthM, source: wagon.source
        )
        let catalog = FreightTonnageCatalog(
            locomotives: Registry.locomotives, wagons: [gameWagon], corridors: [corridor], sidings: [siding]
        )
        // The engine models identical wagons. Round a partial load up per
        // wagon so the rating never overlooks a ton on board.
        let payload = cargoTons / cars + (cargoTons % cars == 0 ? 0 : 1)
        let request = FreightTonnageRequest(
            corridorId: corridor.id, leadLocomotiveId: lead.id, wagonId: wagon.id, wagonCount: cars,
            payloadTonsPerWagon: payload, weather: .dry, sidingId: siding.id,
            pushSpeedKmh: Self.pushKmh, yardEntrySpeedKmh: Self.entryKmh
        )
        guard let result = try? Engine.evaluate(request, catalog: catalog) else { return nil }
        self.region = region
        self.result = result
        self.siding = siding
        usesRegionalTrack = track == nil
        totalTons = lead.massTons + result.trailingTons
        marginM = Engine.bufferMarginM(wagon.cargo)
        func perAxle(_ tons: Int, _ axles: Int) -> Int {
            (tons * Registry.kilogramsPerTonne + axles - 1) / axles
        }
        axleKg = max(perAxle(lead.massTons, lead.axles), perAxle(wagon.tareTons + payload, wagon.axles))
    }

    public var needsAction: Bool { result.verdict != .singleLocoWithinRating }
    public var sidingWarning: Bool { result.shunting != .clear && result.shunting != .notReached }

    public static func title(in language: DisplayLanguage) -> String {
        language.text("Freight tonnage and siding assessment", "貨運牽引噸位與專用線調車評估")
    }

    public static func unavailable(in language: DisplayLanguage) -> String {
        language.text("No estimate for this consist", "此編組無法試算")
    }

    public func traction(in language: DisplayLanguage) -> String {
        switch result.verdict {
        case .singleLocoWithinRating: language.text("One locomotive is enough", "單機可牽引")
        case .requireBankingHelper: language.text("Helper locomotive required", "需掛補機")
        case .splitConsistRequired:
            language.text("Split into \(result.parts) parts at the yard", "需於調車場解聯分 \(result.parts) 批")
        case .overRatingRejected: language.text("Rejected for excess tonnage", "牽引噸位超限拒收")
        case .axleLoadExceeded: language.text("Rejected for excess axle load", "軸重超限拒收")
        }
    }

    public func tonnage(in language: DisplayLanguage) -> String {
        let trailing = result.trailingTons.groupedText
        let rated = result.ratedSingleTons.groupedText
        return language.text("Wagons \(trailing) t · Single-loco rating \(rated) t", "貨車重 \(trailing) 噸 · 單機額定牽引 \(rated) 噸")
    }

    public func summary(in language: DisplayLanguage) -> String {
        let grade = result.equivalentGradePermille
        return language.text(
            "Est. train weight \(totalTons.groupedText) t · Equivalent ruling grade \(grade)‰",
            "列車估算總重 \(totalTons.groupedText) 噸 · 等效限制坡度 \(grade)‰"
        )
    }

    public func shunting(in language: DisplayLanguage) -> String {
        switch result.shunting {
        case .clear: language.text("Cleared for siding entry", "可推進專用線")
        case .notReached: language.text("Siding entry not assessed", "未進行專用線檢核")
        case .sidingAxleLoadExceeded: language.text("Siding axle limit exceeded", "超過專用線軸重上限")
        case .consistTooLongForSiding: language.text("Train too long for siding", "超過股道有效長")
        case .bufferStopMarginShort: language.text("Insufficient buffer stop clearance", "車擋裕度不足")
        case .pushSpeedTooHigh: language.text("Propelling speed too high", "超過推進速限")
        case .yardEntrySpeedTooHigh: language.text("Yard entry speed too high", "超過進場速限")
        case .crossingCutRequired:
            language.text("Crossing requires \(result.crossingCuts) separate moves", "平交道需分 \(result.crossingCuts) 次推進")
        }
    }

    public func sidingDetails(in language: DisplayLanguage) -> String? {
        guard result.shunting != .notReached else { return nil }
        let length = result.consistLengthM
        let usable = siding.effectiveLengthM
        let axle = axleKg.groupedText
        let limit = siding.axleLoadLimitKg.groupedText
        let push = Registry.maxPushShuntSpeedKmh
        let entry = Registry.maxYardEntrySpeedKmh
        let seconds = result.crossingOccupancySeconds
        let cap = Registry.crossingOccupancyLimitSeconds
        return [
            language.text("Axle load \(axle) / \(limit) kg", "軸重 \(axle) / \(limit) 公斤"),
            language.text("Entry length \(length) / \(usable) m · Reserve \(marginM) m at buffer stop",
                          "入線長 \(length) / 有效長 \(usable) 公尺 · 車擋需留 \(marginM) 公尺"),
            language.text("Propelling \(Self.pushKmh) / \(push) km/h · Yard entry \(Self.entryKmh) / \(entry) km/h",
                          "推進 \(Self.pushKmh) / \(push) km/h · 進場 \(Self.entryKmh) / \(entry) km/h"),
            siding.levelCrossingWidthM == 0
                ? language.text("No level crossing", "無平交道")
                : language.text("Crossing closure \(seconds) / \(cap) s", "平交道封閉 \(seconds) / \(cap) 秒")
        ].joined(separator: "\n")
    }

    public func note(in language: DisplayLanguage) -> String {
        let name = region.name(in: language)
        return usesRegionalTrack
            ? language.text("\(name) · Dry track, regional route and siding estimates only", "\(name) · 依區域預設路線與專用線試算，假設軌面乾燥")
            : language.text("\(name) · Dry track and simulated siding, estimate only", "\(name) · 乾軌與模擬專用線，僅供試算")
    }
}
