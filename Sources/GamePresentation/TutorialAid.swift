import GameCore

// Decision 2558 (P1-2): a lesson's step that needs cash the company does not
// have and cannot earn is a dead end, as Undo is off while the tutorial is on
// screen. The company is then given what the step takes. It follows decision
// 1523's rescue: up to 1.5 times the step's cost.

extension GameSession {
    /// The least the step on screen takes to do, for what it still waits
    /// for: `nil` when it is done, or is done without paying.
    var tutorialStepMinimumCost: Money? {
        guard let tutorial, !isTutorialStepDone else { return nil }
        let costs = world.chargedCosts
        switch tutorial.step.goal {
        case .drawTrack, .buildTrack:
            return trackCost(tutorialTrackLengthLeft)
        case .chooseNetworkMode(.platform), .pickPlatformSite, .buildStation:
            return costs.station
        case .createLine, .createFreightLine, .startService, .addTrain:
            // The card's own price once it is up, with the passing loops its
            // trains need.
            return lineConfirmationPreview(now: true)?.cost ?? world.purchaseCost(of: nil, cars: 1)
        case .earnFare, .timeRuns:
            return hasTrainOnALine ? nil : world.purchaseCost(of: nil, cars: 1)
        case .selectTrack, .draftDoubleTrack, .buildDoubleTrack:
            guard let id = tutorialDoubleTrackStretch, let edge = world.network.edge(id) else { return nil }
            return trackCost(edge.length)
        case .pickDepotEnd, .buildDepot:
            return tutorialDepotCost
        case .buildFreightYard:
            return world.ruleModifiers.constructionCost(Freight.facilityCost)
        case .pickBuildingSite, .putUpBuilding:
            return buildingPreview?.cost ?? buildingStartingCost(buildingKind)
        default:
            return nil
        }
    }

    /// Whether the step on screen is a dead end for want of cash: a lesson's
    /// step the cash does not reach, and no train to earn the rest. A company
    /// whose trains pay waits for the fares, as the card says
    /// (``tutorialHint``, decision 376).
    ///
    /// Only in a lesson: the tutorial can be opened from the menu over any
    /// game, whose money stays what the player made of it.
    var tutorialAidTarget: Money? {
        guard tutorial != nil, lesson != nil, !canEarnInTutorial,
              let cost = tutorialStepMinimumCost, !world.economy.canAfford(cost) else { return nil }
        return Self.tutorialAidTarget(for: cost)
    }

    /// What the cash is raised to for a step that costs `cost`: decision
    /// 1523's 1.5 times, so a stretch a little longer than the shortest still
    /// fits.
    static func tutorialAidTarget(for cost: Money) -> Money? {
        let (scaled, overflow) = cost.amount.multipliedReportingOverflow(by: Int64(AppStoreTutorialOnboardingRegistry.rescueGrantPermille))
        return overflow ? nil : Money(scaled / 1_000)
    }

    /// Gives the company what ``tutorialAidTarget`` says and tells the
    /// player; nothing where there is no dead end. Looked at as a step comes
    /// up, as a command says what it did or why not, and each game hour.
    func giveTutorialAidIfStuck() {
        guard let target = tutorialAidTarget else { return }
        var aid = Money.zero
        logging(.tutorialAid(upTo: target)) { aid = $0.grantTutorialAid(upTo: target) }
        guard aid > .zero else { return }
        let text = language.text(
            "You got \(aid.moneyText) in tutorial aid. Carry on with this step.",
            "收到教學補助 \(aid.moneyText)，可以繼續這一步。"
        )
        // What a command just did is still said; a refusal for want of cash
        // is out of date.
        let done = message.flatMap { $0.kind == .success ? $0.text : nil }
        message = StatusMessage(kind: .success, text: done.map { $0 + " " + text } ?? text)
    }

    // MARK: - What it is worked out from

    /// Whether time brings the company money: a train on a line, and the
    /// last day that closed did not lose money.
    private var canEarnInTutorial: Bool {
        guard hasTrainOnALine else { return false }
        let today = world.clock.now.seconds / GameTime.secondsPerDay
        guard let closed = world.accounts.days.last(where: { $0.day < today }) else { return true }
        return closed.fareRevenue + closed.freightRevenue + closed.propertyRevenue
            > closed.totalCost + closed.propertyCost + closed.interestCost + closed.taxCost
    }

    private var hasTrainOnALine: Bool {
        world.lines.contains { !$0.assignedTrains.isEmpty }
    }

    /// How much track the step still waits for, as the crow flies: the
    /// shortest first stretch, or out to the places the lesson links
    /// (decision 390) from the nearest end of the track there is.
    private var tutorialTrackLengthLeft: Int64 {
        let nodes = world.network.nodes
        let reach = nodes.isEmpty ? nil : tutorialPlacesToReach
        let out = (reach?.places ?? []).reduce(Int64(0)) { total, place in
            let nearest = nodes.map { node -> Double in
                let (dx, dy) = (Double(node.position.x - place.x), Double(node.position.y - place.y))
                return (dx * dx + dy * dy).squareRoot()
            }.min() ?? 0
            return total + Int64(nearest.rounded(.up))
        }
        return max(Tutorial.minimumTrackLength, out)
    }

    /// `length` of plain track on the ground.
    private func trackCost(_ length: Int64) -> Money {
        let priced = ConstructionCosts.trackPricingLength
        return Money(world.chargedCosts.track.amount * ((length + priced - 1) / priced))
    }

    /// The depot drafted, or else the cheapest one an end of the tracks takes.
    private var tutorialDepotCost: Money? {
        if let cost = networkDepotPreview?.cost { return cost }
        return world.network.nodes.filter { $0.ends.count == 1 }.compactMap {
            depotYardPreview(from: $0.id, sidings: networkDepotSidings, side: networkDepotSide, template: networkDepotTemplate).cost
        }.min()
    }
}
