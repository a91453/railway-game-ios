import GameCore

// Decision 1206: prebuilt 1-, 2- and 4-track straight station templates with
// optional front/rear crossovers, built on top of ``StationLayout`` and
// GameCore's existing track and platform commands (no save format change).
//
// Each template selects the matching ``StationLayout`` for the picked track,
// suggests a practical default platform length (4 / 6 / 8 cars), and for
// 2- and 4-track double-track stations lets the player toggle the start and
// end crossovers individually before tapping ✓.

/// Which prebuilt straight-station template is chosen in the Station tool
/// (decision 1206).
public enum StationTemplate: String, CaseIterable, Hashable, Sendable, Identifiable {
    /// 1-track single-line station (one side platform, no auto crossovers).
    case oneTrack
    /// 2-track station (island or side on double track; island passing loop on single track).
    case twoTracks
    /// 4-track overtaking station (two islands: outer loops + inner mains).
    case fourTracks

    public var id: String { rawValue }

    /// How to arrange platforms for a 2-track station on double track.
    public enum TwoTrackStyle: String, CaseIterable, Hashable, Sendable, Identifiable {
        /// One island platform between the two tracks (1 platform, 2 tracks).
        case island
        /// Two side platforms outside the two tracks (2 platforms, 2 tracks).
        case side

        public var id: String { rawValue }

        public func title(in language: DisplayLanguage) -> String {
            switch self {
            case .island: language.text("Island", "島式")
            case .side: language.text("Side", "岸式")
            }
        }
    }

    /// Number of tracks through the station.
    public var tracks: Int {
        switch self {
        case .oneTrack: 1
        case .twoTracks: 2
        case .fourTracks: 4
        }
    }

    /// Suggested default platform length in cars when applying this template.
    public var defaultCars: Int {
        switch self {
        case .oneTrack: 4
        case .twoTracks: 6
        case .fourTracks: 8
        }
    }

    /// Recommended platform length range for this template, clamped to the
    /// game's supported train car range.
    public var carRange: ClosedRange<Int> {
        let lower: Int
        let upper: Int
        switch self {
        case .oneTrack:
            lower = 2; upper = 8
        case .twoTracks:
            lower = 2; upper = 12
        case .fourTracks:
            lower = 4; upper = 16
        }
        let clampedLower = min(max(lower, Train.minimumCars), Train.maximumCars)
        let clampedUpper = max(clampedLower, min(upper, Train.maximumCars))
        return clampedLower...clampedUpper
    }

    /// Default platform length clamped to ``Train/minimumCars``...``Train/maximumCars``.
    public var clampedDefaultCars: Int {
        min(max(defaultCars, Train.minimumCars), Train.maximumCars)
    }

    /// Whether this template supports automatic front/rear crossovers on
    /// double track. Single-track stations intentionally omit auto crossovers.
    public var supportsCrossovers: Bool {
        switch self {
        case .oneTrack: false
        case .twoTracks, .fourTracks: true
        }
    }

    /// The ``StationLayout`` this template resolves to on single or double track.
    public func layout(doubleTrack: Bool, twoTrackStyle: TwoTrackStyle) -> StationLayout {
        switch self {
        case .oneTrack:
            .singleSide
        case .twoTracks:
            if doubleTrack {
                twoTrackStyle == .island ? .doubleIsland : .doubleSide
            } else {
                .singleIsland
            }
        case .fourTracks:
            .doubleTwoIslands
        }
    }

    /// Maps an existing ``StationLayout`` back to its template tier and
    /// 2-track style.
    public static func from(_ layout: StationLayout) -> (template: StationTemplate, twoTrackStyle: TwoTrackStyle) {
        switch layout {
        case .singleSide: (.oneTrack, .island)
        case .singleIsland: (.twoTracks, .island)
        case .doubleSide: (.twoTracks, .side)
        case .doubleIsland: (.twoTracks, .island)
        case .doubleTwoIslands: (.fourTracks, .island)
        }
    }

    /// Compact track-count badge shown on the template card.
    public func badge(in language: DisplayLanguage) -> String {
        switch self {
        case .oneTrack: language.text("1 Track", "1 股")
        case .twoTracks: language.text("2 Tracks", "2 股")
        case .fourTracks: language.text("4 Tracks", "4 股")
        }
    }

    /// Short title shown on the template card.
    public func title(in language: DisplayLanguage) -> String {
        switch self {
        case .oneTrack: language.text("Single", "單線站")
        case .twoTracks: language.text("Standard", "標準站")
        case .fourTracks: language.text("Overtaking", "待避站")
        }
    }

    /// One-line description of what the template lays.
    public func subtitle(doubleTrack: Bool, twoTrackStyle: TwoTrackStyle, in language: DisplayLanguage) -> String {
        switch self {
        case .oneTrack:
            language.text("1 side platform", "1 岸式月台")
        case .twoTracks:
            if doubleTrack {
                twoTrackStyle == .island
                    ? language.text("1 island · 2 tracks", "1 島 2 線")
                    : language.text("2 sides · 2 tracks", "2 岸 2 線")
            } else {
                language.text("1 island loop · 2 tracks", "1 島 2 線交會")
            }
        case .fourTracks:
            language.text("2 islands · 4 tracks", "2 島 4 線")
        }
    }
}

/// Which ends of a double-track station template receive automatic crossovers
/// (decision 1206). Both ends are enabled by default to preserve existing
/// double-track station behaviour.
public struct StationTemplateCrossovers: Hashable, Sendable {
    /// Crossover before the platform's start end (`forward == false`).
    public var start: Bool
    /// Crossover beyond the platform's far end (`forward == true`).
    public var end: Bool

    public init(start: Bool = true, end: Bool = true) {
        self.start = start
        self.end = end
    }

    public static let both = StationTemplateCrossovers(start: true, end: true)
    public static let none = StationTemplateCrossovers(start: false, end: false)

    /// How many ends are enabled (0, 1 or 2).
    public var enabledCount: Int {
        (start ? 1 : 0) + (end ? 1 : 0)
    }

    public var anyEnabled: Bool { start || end }

    func includes(forward: Bool) -> Bool {
        forward ? end : start
    }
}

/// One card in the Station tool's 1 / 2 / 4-track template picker (decision 1206).
public struct StationTemplateCard: Hashable, Sendable, Identifiable {
    public let template: StationTemplate
    public let layout: StationLayout
    public let badge: String
    public let title: String
    public let subtitle: String
    public let fits: Bool
    public let unfitReason: String?
    public let isSelected: Bool

    public var id: StationTemplate { template }
}

extension GameSession {
    /// The template tier matching the currently effective ``networkStationLayout``.
    public var selectedStationTemplate: StationTemplate {
        StationTemplate.from(networkStationLayout).template
    }

    /// Whether the 2-track island/side style toggle applies right now: when
    /// the 2-track template is chosen and either no track is picked yet or a
    /// double track is picked.
    public var showsTwoTrackStylePicker: Bool {
        guard selectedStationTemplate == .twoTracks else { return false }
        return networkPlatformStretch == nil || networkPlatformBeside != nil
    }

    /// Whether front/rear crossover toggles apply right now: 2- or 4-track
    /// template on double track (or before a track is picked).
    public var showsStationCrossoverControls: Bool {
        guard selectedStationTemplate.supportsCrossovers else { return false }
        return networkPlatformStretch == nil || networkPlatformBeside != nil
    }

    /// The three prebuilt straight-station template cards (1 / 2 / 4 tracks),
    /// with fit status against the picked track.
    public var stationTemplateCards: [StationTemplateCard] {
        let hasStretch = networkPlatformStretch != nil
        let isDouble = networkPlatformBeside != nil
        let effective = selectedStationTemplate
        return StationTemplate.allCases.map { template in
            // Before picking a track, default 2-track preview assumes double
            // track so the player can toggle Island/Side up front.
            let targetDouble = hasStretch ? isDouble : (template != .oneTrack)
            let layout = template.layout(doubleTrack: targetDouble, twoTrackStyle: stationTwoTrackStyle)
            let fits = !hasStretch || self.fits(layout)
            let reason = fits ? nil : stationLayoutUnfitText(layout)
            return StationTemplateCard(
                template: template,
                layout: layout,
                badge: template.badge(in: language),
                title: template.title(in: language),
                subtitle: template.subtitle(doubleTrack: targetDouble, twoTrackStyle: stationTwoTrackStyle, in: language),
                fits: fits,
                unfitReason: reason,
                isSelected: template == effective
            )
        }
    }

    /// Selects a prebuilt 1 / 2 / 4-track station template in one tap
    /// (decision 1206). Updates ``stationLayout`` and optionally applies the
    /// template's suggested default car length.
    public func applyStationTemplate(_ template: StationTemplate, applyDefaultLength: Bool = true) {
        let targetDouble = networkPlatformStretch != nil ? (networkPlatformBeside != nil) : (template != .oneTrack)
        let layout = template.layout(doubleTrack: targetDouble, twoTrackStyle: stationTwoTrackStyle)
        if networkPlatformStretch == nil || fits(layout) {
            stationLayout = layout
        }
        if applyDefaultLength || !template.carRange.contains(platformCars) {
            platformCars = template.clampedDefaultCars
        }
    }

    /// Chooses island or side platforms for the 2-track double-track template.
    public func setStationTwoTrackStyle(_ style: StationTemplate.TwoTrackStyle) {
        stationTwoTrackStyle = style
        if selectedStationTemplate == .twoTracks {
            let targetDouble = networkPlatformStretch != nil ? (networkPlatformBeside != nil) : true
            if targetDouble {
                stationLayout = style == .island ? .doubleIsland : .doubleSide
            }
        }
    }

    /// Toggles the crossover before the station's start end.
    public func toggleStationCrossoverStart() {
        stationTemplateCrossovers.start.toggle()
    }

    /// Toggles the crossover beyond the station's far end.
    public func toggleStationCrossoverEnd() {
        stationTemplateCrossovers.end.toggle()
    }

    /// Warning text when building the previewed station costs more than half
    /// of the company's current cash (decision 1206, large-expense guardrail).
    /// Returns `nil` in free play / unlimited funds or when affordable with
    /// comfortable headroom.
    public func stationTemplateCostWarning(for cost: Money?) -> String? {
        guard !world.economy.unlimitedFunds, world.accounts.mode != .free, let cost, cost.amount > 0 else { return nil }
        let balance = world.economy.balance.amount
        guard balance > 0, cost.amount <= balance, cost.amount * 2 > balance else { return nil }
        let percent = min(100, Int((cost.amount * 100 + balance / 2) / balance))
        return language.text(
            "Large expense: uses \(percent)% of your cash.",
            "大額支出：將用掉現有現金的 \(percent)%。"
        )
    }

    /// Convenience warning for the currently previewed station template.
    public var stationTemplateCostWarning: String? {
        let cost = networkStationLayout.isLaidByLayout ? networkStationLayoutPreview?.cost : networkPlatformCost
        return stationTemplateCostWarning(for: cost)
    }

    /// Finds candidate crossover endpoint pairs beyond an island layout's
    /// turnouts (``StationLayout/doubleIsland`` or ``StationLayout/doubleTwoIslands``)
    /// on the untouched `world`, before the island loops split the main edges.
    func islandLayoutCrossoverPairs(
        for stretch: (edge: TrackEdgeID, start: Int64, end: Int64),
        ends: StationTemplateCrossovers,
        in world: GameWorld
    ) -> [(onBeside: WorldCoordinate, onTrack: WorldCoordinate)] {
        guard ends.anyEnabled, let geometry = world.trackGeometry(of: stretch.edge) else { return [] }
        let margin = DoubleTrack.crossoverMargin
        let nearOffset = PlatformTrackLayout.island.reach + 2 * margin
        let farOffset = nearOffset + DoubleTrack.crossoverReach
        var pairs: [(onBeside: WorldCoordinate, onTrack: WorldCoordinate)] = []
        for forward in [false, true] where ends.includes(forward: forward) {
            guard !turnout(from: stretch, forward: forward, within: DoubleTrack.stationCrossoverReach, in: world) else { continue }
            let near = forward ? stretch.end + nearOffset : stretch.start - nearOffset
            let far = forward ? stretch.end + farOffset : stretch.start - farOffset
            guard min(near, far) >= margin, max(near, far) <= geometry.length - margin,
                  let beside = trackBeside(stretch.edge, near: geometry.location(at: far).position.plan, in: world)?.beside,
                  let other = world.trackGeometry(of: beside.edge),
                  beside.distance >= margin, beside.distance <= other.length - margin,
                  world.sharesRailGauge(stretch.edge, beside.edge)
            else { continue }
            pairs.append((other.location(at: beside.distance).position, geometry.location(at: near).position))
        }
        return pairs
    }

    /// Plans and tests the crossovers from `pairs` on `probe` (after the
    /// island platforms and loops have been laid). Any crossover refused for
    /// geometry is skipped cleanly; insufficient funds is kept so total price
    /// and shortfall checks include it.
    func planIslandLayoutCrossovers(
        from pairs: [(onBeside: WorldCoordinate, onTrack: WorldCoordinate)],
        in probe: inout GameWorld
    ) -> [PlayerCommand.TrackStretch] {
        var stretches: [PlayerCommand.TrackStretch] = []
        for pair in pairs {
            guard let crossover = crossoverStretch(from: pair.onBeside, to: pair.onTrack, in: probe) else { continue }
            var trial = probe
            do throws(GameError) {
                _ = try crossover.build(in: &trial, heights: heights)
                probe = trial
                stretches.append(crossover)
            } catch {
                if case .insufficientFunds = error { stretches.append(crossover) }
            }
        }
        return stretches
    }
}
