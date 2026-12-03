import GameCore

// Side-by-side comparison of surface, elevated and tunnel construction for
// a drafted track stretch (decision 1078, FUSE-STRUCTURE-CARD).
//
// Everything shown is read from GameCore's real pricing and economy rates:
//
// - construction cost: built on a ``GameWorld/trackPreviewCopy()`` for each
//   structure, so structure factors, earthwork, tall piers, double track,
//   crossovers, track system and building clearing are all included;
// - annual operating cost: ``Operations.swift``'s fixed route-kilometre
//   maintenance (`36` NTD/km/hr × 24 = `864` NTD/km/day) and route energy
//   (`660` NTD/km/day) over a 365-day year (`556,260` NTD/km/year), using
//   pure integer arithmetic;
// - payback years: when a pricier structure saves annual operating cost over
//   the baseline, the ceiling of `extraConstruction ÷ annualSavings`; when
//   it does not save annual cost, a plain-language advantage is shown instead.

/// Side-by-side comparison of surface, elevated and tunnel options for a
/// drafted track stretch (decision 1078).
public struct TrackStructureComparison: Hashable, Sendable {
    /// The three structures compared side by side, in display order.
    public static let structures: [TrackStructure] = [.surface, .elevated, .tunnel]

    /// Days in a year of the game's calendar (``GameCalendar/commonYearDays``,
    /// decision 1107; 360 before it).
    public static let daysPerYear: Int64 = GameCalendar.commonYearDays

    /// Hourly route maintenance per route-kilometre, in whole NTD
    /// (`Operations.swift`: `12 × 3`).
    public static let hourlyMaintenancePerKmDollars: Int64 = 36

    /// Daily route energy per route-kilometre, in whole NTD
    /// (`Operations.swift`: `220 × 3`).
    public static let dailyEnergyPerKmDollars: Int64 = 660

    /// Fixed annual route maintenance and energy per route-kilometre, in
    /// whole NTD (`(36 × 24 + 660) × 365 = 556,260`).
    public static let annualRouteCostPerKmDollars: Int64 =
        (hourlyMaintenancePerKmDollars * 24 + dailyEnergyPerKmDollars) * daysPerYear

    /// Raw input for one structure option before deltas and payback are
    /// derived.
    public struct Entry: Hashable, Sendable {
        public let structure: TrackStructure
        /// Total construction cost from GameCore; `nil` when GameCore
        /// refuses this structure for the stretch.
        public let constructionCost: Money?
        /// Estimated fixed annual maintenance and operating cost for this
        /// stretch; `nil` when the structure is unavailable.
        public let annualOperatingCost: Money?
        /// Whether the player's balance covers ``constructionCost``.
        public let isAffordable: Bool
        /// Brief localized reason when the structure cannot be built here.
        public let unavailableReason: String?

        public init(
            structure: TrackStructure,
            constructionCost: Money?,
            annualOperatingCost: Money?,
            isAffordable: Bool = true,
            unavailableReason: String? = nil
        ) {
            self.structure = structure
            self.constructionCost = constructionCost
            self.annualOperatingCost = annualOperatingCost
            self.isAffordable = isAffordable
            self.unavailableReason = unavailableReason
        }
    }

    /// One column of the comparison card: surface, elevated, or tunnel.
    public struct Option: Hashable, Sendable, Identifiable {
        public var id: TrackStructure { structure }
        public let structure: TrackStructure
        /// Total construction cost; `nil` when structurally unavailable.
        public let constructionCost: Money?
        /// Annual fixed maintenance and operating cost; `nil` when unavailable.
        public let annualOperatingCost: Money?
        /// Construction cost minus the baseline option's construction cost.
        public let constructionDelta: Money?
        /// Annual operating cost minus the baseline option's annual cost.
        public let annualOperatingDelta: Money?
        /// Whole years (rounded up) until annual savings pay back the extra
        /// construction cost; `nil` unless `constructionDelta > 0` and
        /// `annualOperatingDelta < 0`.
        public let paybackYears: Int64?
        /// Whether this structure is currently selected for the draft.
        public let isSelected: Bool
        /// Whether this option serves as the cost baseline (surface when
        /// available, otherwise the cheapest available structure).
        public let isBaseline: Bool
        /// Whether the player can currently afford ``constructionCost``.
        public let isAffordable: Bool
        /// Brief localized reason when unavailable.
        public let unavailableReason: String?

        /// Whether this structure can be built for the current stretch.
        public var isAvailable: Bool { constructionCost != nil }
    }

    /// The three compared options, in the order of ``structures``.
    public let options: [Option]
    /// The structure currently active for the draft, if one of ``structures``.
    public let selectedStructure: TrackStructure?

    /// Builds a comparison from raw entries, deriving baseline deltas and
    /// payback years with integer arithmetic.
    public init(entries: [Entry], selectedStructure: TrackStructure?) {
        self.selectedStructure = selectedStructure
        let available = entries.filter { $0.constructionCost != nil }
        let baseline: Entry? = available.first { $0.structure == .surface }
            ?? available.min { ($0.constructionCost?.amount ?? .max) < ($1.constructionCost?.amount ?? .max) }

        self.options = entries.map { entry in
            let isBaseline = baseline?.structure == entry.structure && entry.constructionCost != nil
            let constructionDelta: Money? = if let cost = entry.constructionCost, let baseCost = baseline?.constructionCost {
                cost - baseCost
            } else {
                nil
            }
            let annualDelta: Money? = if let annual = entry.annualOperatingCost, let baseAnnual = baseline?.annualOperatingCost {
                annual - baseAnnual
            } else {
                nil
            }
            let payback: Int64? = if let cDelta = constructionDelta, let aDelta = annualDelta, aDelta.amount < 0 {
                Self.paybackYears(extraConstruction: cDelta, annualSavings: Money(-aDelta.amount))
            } else {
                nil
            }
            return Option(
                structure: entry.structure,
                constructionCost: entry.constructionCost,
                annualOperatingCost: entry.annualOperatingCost,
                constructionDelta: constructionDelta,
                annualOperatingDelta: annualDelta,
                paybackYears: payback,
                isSelected: selectedStructure == entry.structure,
                isBaseline: isBaseline,
                isAffordable: entry.constructionCost != nil && entry.isAffordable,
                unavailableReason: entry.unavailableReason
            )
        }
    }

    /// Fixed annual route maintenance and energy cost for a stretch of
    /// `length` world units (`64` units = `1 m`, `64,000` units = `1 km`),
    /// rounded half up to whole NTD.
    public static func annualRouteOperatingCost(length: Int64) -> Money {
        guard length > 0 else { return .zero }
        let km = 1_000 * WorldCoordinate.unitsPerMetre
        let (product, overflow) = length.multipliedReportingOverflow(by: annualRouteCostPerKmDollars)
        guard !overflow else { return .zero }
        let dollars = (product + km / 2) / km
        return Money(dollars * 100)
    }

    /// Whole years (rounded up) until `annualSavings` pays back
    /// `extraConstruction`; `nil` when either is not positive.
    public static func paybackYears(extraConstruction: Money, annualSavings: Money) -> Int64? {
        guard extraConstruction.amount > 0, annualSavings.amount > 0 else { return nil }
        return (extraConstruction.amount + annualSavings.amount - 1) / annualSavings.amount
    }

    /// Card header title.
    public static func title(in language: DisplayLanguage) -> String {
        language.text("Structure comparison", "結構比較")
    }
}

// MARK: - Formatting

extension TrackStructureComparison.Option {
    /// SF Symbol representing this structure.
    public var symbol: String {
        switch structure {
        case .surface: "road.lanes"
        case .elevated: "bridge"
        case .tunnel: "mountain.2"
        default: "tram"
        }
    }

    /// Short display title for the column ("Surface", "Elevated", "Tunnel").
    public func title(in language: DisplayLanguage) -> String {
        structure.name(in: language)
    }

    /// Badge text when this option is currently selected.
    public static func selectedBadge(in language: DisplayLanguage) -> String {
        language.text("Selected", "目前")
    }

    /// Formatted construction cost, or "—" when unavailable.
    public func constructionCostText() -> String {
        constructionCost?.moneyText ?? "—"
    }

    /// Formatted annual fixed operating cost, or annual delta relative to
    /// the baseline when non-zero; `nil` when unavailable.
    public func annualCostText(in language: DisplayLanguage) -> String? {
        guard let annual = annualOperatingCost else { return nil }
        if !isBaseline, let delta = annualOperatingDelta, delta != .zero {
            if delta.amount > 0 {
                return language.text("+\(delta.moneyText)/yr", "+\(delta.moneyText)/年")
            } else {
                let saved = Money(-delta.amount).moneyText
                return language.text("-\(saved)/yr", "-\(saved)/年")
            }
        }
        return language.text("\(annual.moneyText)/yr", "\(annual.moneyText)/年")
    }

    /// Payback line when the pricier option saves annual operating cost;
    /// otherwise a concise plain-language advantage, or the refusal reason
    /// when unavailable.
    public func noteText(in language: DisplayLanguage) -> String {
        guard isAvailable else {
            return unavailableReason ?? language.text("Unavailable here", "此段不適用")
        }
        if let years = paybackYears {
            return years == 1
                ? language.text("~1 yr payback", "約 1 年回本")
                : language.text("~\(years.groupedText) yr payback", "約 \(years.groupedText) 年回本")
        }
        switch structure {
        case .surface:
            return language.text("Lowest build cost", "造價最省")
        case .elevated:
            return language.text("Clears ground roads", "不佔地面道路")
        case .tunnel:
            return language.text("Unconstrained by surface", "不受地表地形限制")
        default:
            return ""
        }
    }

    /// Short notice when the option is buildable structurally but exceeds
    /// the company's current cash; `nil` otherwise.
    public func shortfallText(in language: DisplayLanguage) -> String? {
        guard isAvailable, !isAffordable else { return nil }
        return language.text("Short of cash", "資金不足")
    }

    /// VoiceOver summary combining structure name, selection state, costs,
    /// and payback or advantage.
    public func accessibilityLabel(in language: DisplayLanguage) -> String {
        var parts = [title(in: language)]
        if isSelected {
            parts.append(Self.selectedBadge(in: language))
        }
        if isAvailable {
            parts.append(constructionCostText())
            if let annual = annualCostText(in: language) {
                parts.append(annual)
            }
            if let shortfall = shortfallText(in: language) {
                parts.append(shortfall)
            }
        }
        let note = noteText(in: language)
        if !note.isEmpty {
            parts.append(note)
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - GameSession integration

/// Cache key for ``GameSession/networkStructureComparison``.
struct NetworkStructureComparisonKey: Equatable {
    let preview: NetworkPreviewMemo.Key
    let language: DisplayLanguage
}

extension GameSession {
    /// Side-by-side comparison of surface, elevated and tunnel options for
    /// the current drafted track stretch (decision 1078); `nil` while no
    /// regular stretch is drafted, while a finger is still dragging, or for
    /// traced real lines and X crossovers.
    public var networkStructureComparison: TrackStructureComparison? {
        networkStructureComparison(now: false)
    }

    /// Switches the network tool's structure directly from the comparison
    /// card.
    public func selectNetworkStructure(_ structure: TrackStructure) {
        networkStructure = structure
        networkStructureRaisedForGuideway = false
    }

    /// ``networkStructureComparison``; `now` computes immediately without
    /// waiting for the next main-actor turn.
    func networkStructureComparison(now: Bool) -> TrackStructureComparison? {
        guard networkMode == .build, networkDragFinger == nil,
              let start = networkStart, let end = networkEnd,
              let preview = networkPreview, preview.traced == nil,
              scissorsPlan() == nil
        else { return nil }
        _ = world
        let key = NetworkStructureComparisonKey(
            preview: NetworkPreviewMemo.Key(
                start: start, end: end, structure: networkStructure, system: networkSystem, gauge: networkGauge,
                height: networkHeight, startRaise: networkStartRaise, endRaise: networkEndRaise,
                followsTrack: networkFollowsTrack, buildsScissors: networkBuildsScissors, easesGrade: networkEasesGrade,
                buildsDouble: networkBuildsDouble, doubleChosen: networkDoubleChosen, doubleSide: networkDoubleSide,
                traces: tracesRealRailway, commandRevision: commandRevision
            ),
            language: language
        )
        if let memo = networkStructureComparisonMemo, memo.key == key,
           memo.affordable == memo.comparison.options.map({ $0.constructionCost.map(world.economy.canAfford) ?? false }) {
            return memo.comparison
        }
        if !now, waits(for: .networkStructureComparison, workOut: { _ = $0.networkStructureComparison(now: true) }) {
            return nil
        }
        let comparison = workOutNetworkStructureComparison(from: start, to: end, currentPreview: preview)
        let affordable = comparison.options.map { $0.constructionCost.map(world.economy.canAfford) ?? false }
        networkStructureComparisonMemo = (key, comparison, affordable)
        return comparison
    }

    /// Evaluates surface, elevated and tunnel options on copies of the
    /// world. Never inlined (decision 590).
    @inline(never)
    private func workOutNetworkStructureComparison(
        from start: NetworkAnchor, to end: NetworkAnchor, currentPreview: NetworkPreview
    ) -> TrackStructureComparison {
        let selected = effectiveComparisonStructure(for: currentPreview)
        var entries: [TrackStructureComparison.Entry] = []
        entries.reserveCapacity(TrackStructureComparison.structures.count)

        for structure in TrackStructureComparison.structures {
            let candidate: NetworkPreview? = if structure == networkStructure {
                currentPreview
            } else {
                preview(from: start, to: end, structure: structure)?.0
            }
            if let candidate, candidate.refusal == nil, let cost = candidate.cost {
                entries.append(TrackStructureComparison.Entry(
                    structure: structure,
                    constructionCost: cost,
                    annualOperatingCost: TrackStructureComparison.annualRouteOperatingCost(length: candidate.length),
                    isAffordable: world.economy.canAfford(cost),
                    unavailableReason: nil
                ))
            } else {
                entries.append(TrackStructureComparison.Entry(
                    structure: structure,
                    constructionCost: nil,
                    annualOperatingCost: nil,
                    isAffordable: false,
                    unavailableReason: candidate?.problemBrief ?? candidate?.problem
                ))
            }
        }
        return TrackStructureComparison(entries: entries, selectedStructure: selected)
    }

    /// Which of the three compared structures is currently active for the
    /// draft: the explicit choice when set, or the single structure
    /// `.automatic` resolves to on this stretch.
    private func effectiveComparisonStructure(for preview: NetworkPreview) -> TrackStructure? {
        if TrackStructureComparison.structures.contains(networkStructure) {
            return networkStructure
        }
        guard networkStructure == .automatic else { return nil }
        if let spans = preview.longSection?.spans, !spans.isEmpty {
            let resolved = Set(spans.map(\.kind.structure))
            if resolved.count == 1, let only = resolved.first, TrackStructureComparison.structures.contains(only) {
                return only
            }
            return nil
        }
        if preview.startHeight == 0 && preview.endHeight == 0 {
            return .surface
        }
        return nil
    }
}
