import GameCore
import GamePresentation
import SwiftUI

/// The legend of the population and travel layer on the map, ported from
/// the `Ci/` reference's `map-overlay-legend--poptravel` cards and the map
/// layer panel's timeline (`map-layer-poptravel-timeline`):
///
/// - population (`legend-poptravel-population`): "人口网格", the 1 km grid's
///   gradient from 0 to 10000+ (`chinaGrid`), few → many;
/// - travel demand (`legend-poptravel-travel`): the six swatches
///   #000088 → #FF1100, few → many;
/// - demand change (`legend-poptravel-movement`): blue for a fall, red for
///   a rise, "颜色越深表示变化越大";
///
/// each with the opacity row and slider (`透明度`, 10 %–100 %), and for
/// the two hourly layers the hour (`08:00`), a 0–23 slider and play. The
/// city's layers (Phase 6d, ``CityMap``) have keys of their own: the three
/// uses' shades D1 to D4, the land value steps in $ a m², and the
/// catchment coverage's colours.
struct PopulationLegendView: View {
    let mode: PopTravelMode
    let language: DisplayLanguage
    @Binding var opacity: Double
    @Binding var hour: Int
    let isPlaying: Bool
    let onTogglePlay: () -> Void
    /// Whether the player has zoned nothing yet: the zoning layer then shows
    /// nothing, and says so (decision 123).
    var nothingZoned = false
    /// Whether the map has no ground to show (decision 124, H3): the height
    /// layer then shows nothing, and says so.
    var isFlat = false
    /// Whether the map's track is level whatever the heights shown: a
    /// real-world map on flat ground (decision 198), which the layer says.
    var tracksLevel = false
    /// Folded to its title and colour bar (TestFlight 59.1, ``LegendFold``):
    /// the opacity, the timeline and the rest show when it opens.
    @Binding var isFolded: Bool
    /// Decision 568: folded to the title row alone, its switches and bar
    /// too, while a new line is picked on the map, so the line's pill has
    /// room above it; opened, it shows all as before.
    var titleOnly = false
    /// Decision 292: how many of the residents and jobs the stations reach,
    /// under the coverage layer's title; `nil` while it is worked out.
    var coverage: CoverageSummary? = nil
    /// Decision 311: while the building layer shows, its switches.
    var building: Building? = nil
    /// Decision 416: opens the network's flow report from the section flow
    /// layer; `nil` hides the button.
    var onShowRanking: (() -> Void)? = nil
    /// The tallest it may be (``HUDMargins/legendMaximumHeight(mapHeight:top:bottom:buttons:minimum:)``):
    /// below its title, what does not fit scrolls (TestFlight 83.1).
    var maxHeight: CGFloat = .infinity
    /// Decision 2238: renders a single-row ultra-compact capsule pill while
    /// folded inside compact-height panels (such as landscape iPhone network
    /// overview) so the folded legend does not steal two rows of map height.
    var isCompactFolded = false
    /// Decision 2238: uses a lightweight flat panel surface instead of live
    /// Liquid Glass backdrop compositing when sitting over an opaque 2D canvas
    /// inside a floating panel over the 3D Metal map.
    var usesFlatSurface = false
    var onDismiss: (() -> Void)? = nil
    @State private var showsInfo = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// How tall the title row and what is below it are, for ``maxHeight``.
    @State private var titleHeight: CGFloat = 0
    @State private var contentHeight: CGFloat = 0
    /// The card's margins over and under what is in it, and at its sides.
    private static let margin: CGFloat = 8
    private static let sideMargin: CGFloat = 10
    /// Between the title row and what is under it.
    private static let spacing: CGFloat = 6

    /// Decision 311: the building layer's switches, between where people
    /// are and coverage and among the hours, and whether a new line has
    /// stations (the title and line then speak of trips from them).
    struct Building {
        let choice: Binding<PopTravelMode>
        let period: Binding<PotentialPeriod>
        let hasDrafts: Bool
    }

    var body: some View {
        if isCompactFolded && isFolded && building == nil {
            compactFoldedPill
        } else {
            standardCard
        }
    }

    /// Decision 2238: single-row capsule pill for narrow/landscape folded
    /// legends: expand chevron, title, inline colour gradient bar, and close
    /// button in one slim row with 44 pt hit areas.
    private var compactFoldedPill: some View {
        HStack(spacing: 0) {
            Button {
                withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) { isFolded = false }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "chevron.up")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(Theme.textSecondary)
                    Text(verbatim: title)
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Theme.textPrimary)
                        .lineLimit(1)
                    compactMiniSwatch
                }
                .padding(.leading, 10)
                .padding(.trailing, onDismiss == nil ? 10 : 4)
                .frame(minWidth: 44, minHeight: 34, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .padding(.vertical, -5)
            .accessibilityLabel(Text(verbatim: language.text("Show the whole legend", "展開圖例")))
            .accessibilityIdentifier("map.legend.fold")

            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.textSecondary)
                        .frame(width: 44, height: 34)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.vertical, 5)
                .contentShape(Rectangle())
                .padding(.vertical, -5)
                .accessibilityLabel(Text(verbatim: language.text("Close population legend", "關閉人口圖例")))
            }
        }
        .modifier(LegendSurface(shape: Capsule(), flat: usesFlatSurface))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(Text(verbatim: "\(lowText), \(highText)"))
        .accessibilityIdentifier("map.populationLegend")
    }

    @ViewBuilder
    private var compactMiniSwatch: some View {
        switch mode {
        case .population:
            LinearGradient(
                stops: PopTravel.populationGradient.map { Gradient.Stop(color: Color($0.color), location: $0.position) },
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 34, height: 8)
            .clipShape(Capsule())
        case .sectionFlow:
            LinearGradient(
                colors: stride(from: 0.0, through: 1.0, by: 0.25).map { Color(SectionFlow.color(ratio: $0)) } + [Color(SectionFlow.overloadedColor)],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(width: 34, height: 8)
            .clipShape(Capsule())
            .accessibilityIdentifier("map.sectionFlowLegend")
        case .coverage:
            HStack(spacing: 2) {
                Circle().fill(Color(CityMap.coveredColor)).frame(width: 8, height: 8)
                Circle().fill(Color(CityMap.uncoveredColor)).frame(width: 8, height: 8)
            }
        case .travel, .movement, .potential, .landValue, .landUse, .zoning, .terrain:
            EmptyView()
        }
    }

    private var standardCard: some View {
        VStack(alignment: .leading, spacing: Self.spacing) {
            // Decision 1945: each of its buttons takes a finger's 44 points
            // side by side, none over another: the row reaches into the
            // card's margins over and beside it and the space under it, so
            // the card grows by less than the row.
            HStack(spacing: 0) {
                Button {
                    withAnimation(MotionRule.change.layout(reduceMotion: reduceMotion)) { isFolded.toggle() }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: isFolded ? "chevron.up" : "chevron.down")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                        Text(verbatim: title)
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(Theme.textPrimary)
                            .multilineTextAlignment(.leading)
                    }
                    // The whole title a finger can hit.
                    .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: isFolded
                        ? language.text("Show the whole legend", "展開圖例")
                        : language.text("Fold the legend", "收合圖例")))
                .accessibilityIdentifier("map.legend.fold")
                Spacer(minLength: 8)
                if building != nil {
                    Button {
                        showsInfo = true
                    } label: {
                        Image(systemName: "info.circle")
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: language.text("About this map", "關於這張圖")))
                    .accessibilityIdentifier("map.buildingLayer.info")
                    .popover(isPresented: $showsInfo) {
                        Text(verbatim: StationPotentialMap.info(in: language))
                            .font(.footnote)
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: 280)
                            .padding()
                            .presentationCompactAdaptation(.popover)
                    }
                }
                if let onDismiss {
                    Button {
                        onDismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(Theme.textSecondary)
                            .frame(width: 44, height: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(Text(verbatim: language.text("Close population legend", "關閉人口圖例")))
                }
            }
            .padding(.top, -Self.margin)
            .padding(.bottom, -Self.spacing)
            .padding(.trailing, -Self.sideMargin)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { titleHeight = $0 }

            // TestFlight 83.1: on a phone on its side the opened legend
            // reached up behind the status bar; what does not fit under
            // the title scrolls.
            let room = maxHeight - titleHeight - Self.spacing - 2 * Self.margin
            if titleOnly && isFolded {
                EmptyView()
            } else if contentHeight > room {
                ScrollView(.vertical) {
                    measuredContent
                }
                .frame(height: max(0, room))
                .scrollBounceBehavior(.basedOnSize)
            } else {
                measuredContent
            }
        }
        .padding(.horizontal, Self.sideMargin)
        .padding(.vertical, Self.margin)
        .modifier(LegendSurface(shape: RoundedRectangle(cornerRadius: 12, style: .continuous), flat: usesFlatSurface))
        // Folded with both buttons (the building layer), a button wider, so
        // its title keeps the room it had.
        .frame(maxWidth: !isFolded ? 260 : building == nil ? 190 : 214)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityValue(Text(verbatim: "\(lowText), \(highText)"))
        .accessibilityIdentifier("map.populationLegend")
    }

    private var measuredContent: some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
    }

    /// Below the title: decision 311's choice, where people are or
    /// coverage, and the key folded or open.
    private var content: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let building {
                buildingChoice(building)
            }
            if isFolded {
                foldedBar
            } else {
                details
            }
        }
    }

    /// The colour bar alone, for a folded legend: the layers whose key is
    /// one bar (with the open key's identifier, for the UI tests); the
    /// others fold to their title.
    @ViewBuilder
    private var foldedBar: some View {
        switch mode {
        case .population, .travel, .movement:
            scale
        case .landValue:
            HStack(spacing: 0) {
                ForEach(Array(CityMap.valueColors.enumerated()), id: \.offset) { _, color in
                    Color(color)
                }
            }
            .frame(height: 12)
            .clipShape(Capsule())
            .accessibilityIdentifier("map.landValueLegend")
        case .sectionFlow:
            LinearGradient(
                colors: stride(from: 0.0, through: 1.0, by: 0.25).map { Color(SectionFlow.color(ratio: $0)) } + [Color(SectionFlow.overloadedColor)],
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 12)
            .clipShape(Capsule())
            .accessibilityIdentifier("map.sectionFlowLegend")
        case .coverage:
            coverageShare
        case .potential:
            scale
        case .landUse, .zoning, .terrain:
            EmptyView()
        }
    }

    /// Decision 311: the switch between where people are and coverage.
    private func buildingChoice(_ building: Building) -> some View {
        Picker(selection: building.choice) {
            Text(verbatim: language.text("Potential", "潛力")).tag(PopTravelMode.potential)
            Text(verbatim: language.text("Coverage", "涵蓋")).tag(PopTravelMode.coverage)
        } label: {
            Text(verbatim: language.text("Show", "顯示"))
        }
        .pickerStyle(.segmented)
        .controlSize(.small)
        .accessibilityIdentifier("map.buildingLayer.choice")
    }

    /// Decision 292: the share the stations reach, and that it is an
    /// estimate, folded or open.
    @ViewBuilder
    private var coverageShare: some View {
        if let coverage {
            Text(verbatim: coverage.text(in: language))
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("map.coverageShare")
        }
    }

    /// Everything under the title of an open legend.
    @ViewBuilder
    private var details: some View {
        scale
        if mode == .coverage {
            coverageShare
        }
        if mode == .potential {
            // Decision 311: what the colours say, and the hours.
            Text(verbatim: StationPotentialMap.line(hasDrafts: building?.hasDrafts ?? false, in: language))
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("map.potentialLine")
            if let building {
                Picker(selection: building.period) {
                    ForEach(PotentialPeriod.allCases, id: \.self) { period in
                        Text(verbatim: period.title(in: language)).tag(period)
                    }
                } label: {
                    Text(verbatim: language.text("Hours", "時段"))
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .accessibilityIdentifier("map.potential.period")
            }
        }

        if mode != .coverage, mode != .zoning, mode != .terrain {
            HStack {
                Text(verbatim: lowText)
                Spacer()
                Text(verbatim: highText)
            }
            .font(.caption2.monospacedDigit())
            .foregroundStyle(Theme.textSecondary)
        }

        if mode == .movement {
            Text(verbatim: language.text("Darker means a bigger change", "顏色越深表示變化越大"))
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
        }
        if mode == .landValue {
            Text(verbatim: language.text("\(Money.currencySymbol) a square metre; tap a cell for its parts", "單位：每平方公尺 \(Money.currencySymbol)；點一格看分項"))
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
        }

        if mode != .sectionFlow {
            HStack {
                Text(verbatim: language.text("Opacity", "透明度"))
                Spacer()
                Text(verbatim: "\(Int((opacity * 100).rounded()))%")
                    .monospacedDigit()
            }
            .font(.caption2)
            .foregroundStyle(Theme.textPrimary)
            Slider(value: $opacity, in: PopTravel.opacityRange, step: 0.01)
                .accessibilityLabel(Text(verbatim: language.text("\(title) opacity", "\(title)透明度")))
                .accessibilityIdentifier("map.popTravel.opacity")
        }

        if mode.followsTimeline {
            timeline
        }
    }

    /// The reference's `map.layers.populationGrid`, `travelDemand` and
    /// `demandChange`.
    private var title: String {
        switch mode {
        case .population: language.text("Population grid", "人口網格")
        case .travel: language.text("Travel demand", "交通需求")
        case .movement: language.text("Demand change", "需求變化")
        case .landUse, .landValue, .coverage, .zoning, .terrain, .sectionFlow: mode.title(in: language)
        case .potential: StationPotentialMap.title(hasDrafts: building?.hasDrafts ?? false, in: language)
        }
    }

    private var lowText: String {
        switch mode {
        case .population: "0"
        case .travel: language.text("Few", "少")
        case .movement: language.text("Decrease", "減少")
        case .landUse: language.text("Low-rise", "低層")
        case .landValue: Money.zero.moneyText
        case .sectionFlow: language.text("Empty", "空")
        case .potential: language.text("Few", "少")
        case .coverage, .zoning, .terrain: ""
        }
    }

    private var highText: String {
        switch mode {
        case .population: "10000+"
        case .travel: language.text("Many", "多")
        case .movement: language.text("Increase", "增加")
        case .landUse: language.text("Towers", "超高層")
        case .landValue: "\(Money((CityMap.valueSteps.last ?? 0) * 100).moneyText)+ / m²"
        case .sectionFlow: language.text("Full", "滿載")
        case .potential: language.text("Many", "多")
        case .coverage, .zoning, .terrain: ""
        }
    }

    // Theme: kept for Phase 8. The scale's colours are the map layer's own
    // (PopTravel, CityMap) and must match what the map draws; they move
    // with the map's colours when its renderer is replaced.
    @ViewBuilder
    private var scale: some View {
        let language = language
        switch mode {
        case .population:
            LinearGradient(
                stops: PopTravel.populationGradient.map { Gradient.Stop(color: Color($0.color), location: $0.position) },
                startPoint: .leading,
                endPoint: .trailing
            )
            .frame(height: 12)
            .clipShape(Capsule())
        case .travel:
            HStack(spacing: 0) {
                ForEach(Array(PopTravel.travelLegend.enumerated()), id: \.offset) { _, color in
                    Color(color)
                }
            }
            .frame(height: 12)
            .clipShape(Capsule())
        case .potential:
            // Decision 311: pale warm yellow to navy, few to many.
            HStack(spacing: 0) {
                ForEach(Array(StationPotentialMap.colors.enumerated()), id: \.offset) { _, color in
                    Color(color)
                }
            }
            .frame(height: 12)
            .clipShape(Capsule())
            .accessibilityIdentifier("map.potentialLegend")
        case .movement:
            HStack(spacing: 0) {
                ForEach(Array(PopTravel.decreaseColors.reversed().enumerated()), id: \.offset) { _, color in
                    Color(color)
                }
                ForEach(Array(PopTravel.increaseColors.enumerated()), id: \.offset) { _, color in
                    Color(color)
                }
            }
            .frame(height: 12)
            .clipShape(Capsule())
        case .landUse:
            // Sendable closures, not main-actor code (CRASHSWEEP-2): a lazy
            // grid builds its cells as it lays them out, which SwiftUI's
            // asynchronous renderer may do off the main thread (CRASH101).
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], alignment: .leading, spacing: 3) {
                ForEach(Array(CityMap.useNames.enumerated()), id: \.offset) { @Sendable _, use in
                    LandUseLegendRow(use: use.use, name: language.text(use.english, use.chinese))
                }
            }
            .accessibilityIdentifier("map.landUseLegend")
        case .landValue:
            let lowest = CityMap.valueSteps.first ?? 0
            let highest = CityMap.valueSteps.last ?? 0
            VStack(spacing: 2) {
                HStack(spacing: 0) {
                    ForEach(Array(CityMap.valueColors.enumerated()), id: \.offset) { _, color in
                        Color(color)
                    }
                }
                .frame(height: 12)
                .clipShape(Capsule())
                HStack(spacing: 0) {
                    ForEach(CityMap.valueSteps, id: \.self) { step in
                        Text(verbatim: "\(step)")
                            .font(.caption2.monospacedDigit())
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                            .foregroundStyle(Theme.textSecondary)
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: language.text("Land value, \(Money.currencySymbol) a square metre", "地價，每平方公尺多少 \(Money.currencySymbol)")))
            .accessibilityValue(Text(verbatim: language.text("From \(lowest) to \(highest)", "從 \(lowest) 到 \(highest)")))
            .accessibilityIdentifier("map.landValueLegend")
        case .coverage:
            VStack(alignment: .leading, spacing: 3) {
                ForEach(Array([
                    (CityMap.coveredColor, "Within 800 m of a station", "車站 800 公尺內"),
                    (CityMap.coveredEmptyColor, "Within 800 m, no one there", "800 公尺內、沒有人"),
                    (CityMap.uncoveredColor, "People no station reaches", "有人但沒有車站涵蓋"),
                ].enumerated()), id: \.offset) { _, entry in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2).fill(Color(entry.0)).frame(width: 14, height: 10)
                        Text(verbatim: language.text(entry.1, entry.2))
                            .font(.caption2)
                            .foregroundStyle(Theme.textPrimary)
                    }
                }
            }
            .accessibilityIdentifier("map.coverageLegend")
        case .zoning:
            // Decision 98: each zone's colour.
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], alignment: .leading, spacing: 3) {
                ForEach(Zone.allCases, id: \.self) { @Sendable zone in
                    ZoneLegendRow(zone: zone, language: language)
                }
            }
            .accessibilityIdentifier("map.zoningLegend")
            // Decision 514: what an empty zoned cell will do, and why.
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], alignment: .leading, spacing: 3) {
                ForEach(ZoneOutlook.allCases, id: \.self) { @Sendable outlook in
                    ZoneOutlookLegendRow(outlook: outlook, language: language)
                }
            }
            .accessibilityIdentifier("map.zoneOutlookLegend")
            Text(verbatim: ZoneOutlook.hint(in: language))
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if nothingZoned {
                Text(verbatim: language.text(
                    "Nothing zoned yet: draw zones with Build, then Zoning.",
                    "還沒有劃分區：點「建設」→「分區」來劃。"
                ))
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        case .sectionFlow:
            // Decision 178: pale to deep blue by load against capacity,
            // red over it; the line's width is the number of riders.
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    LinearGradient(
                        colors: stride(from: 0.0, through: 1.0, by: 0.25).map { Color(SectionFlow.color(ratio: $0)) },
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(height: 12)
                    .clipShape(Capsule())
                    Color(SectionFlow.overloadedColor)
                        .frame(width: 24, height: 12)
                        .clipShape(Capsule())
                }
                HStack(spacing: 6) {
                    Capsule().fill(Theme.textSecondary).frame(width: 14, height: 2)
                    Capsule().fill(Theme.textSecondary).frame(width: 14, height: 6)
                    Text(verbatim: language.text("Wider line, more riders; red is over capacity", "線越寬人越多；紅色超過運能"))
                        .font(.caption2)
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(verbatim: language.text("Tap a stretch of track for its riders", "點一段軌道看載客量"))
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                if let onShowRanking {
                    Button(action: onShowRanking) {
                        Label {
                            Text(verbatim: language.text("Busiest sections and unmet demand", "最擠區間與未滿足需求"))
                        } icon: {
                            Image(systemName: "list.number")
                        }
                        .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.borderless)
                    .accessibilityIdentifier("map.sectionFlowRanking")
                }
            }
            .accessibilityIdentifier("map.sectionFlowLegend")
        case .terrain:
            // Decision 124, H3: the tints by height, and the hatching.
            VStack(alignment: .leading, spacing: 3) {
                LinearGradient(
                    stops: TerrainMap.tints.map { Gradient.Stop(color: Color($0.color), location: $0.metres / (TerrainMap.tints.last?.metres ?? 1)) },
                    startPoint: .leading,
                    endPoint: .trailing
                )
                .frame(height: 12)
                .clipShape(Capsule())
                HStack {
                    Text(verbatim: language.text("0 m", "0 公尺"))
                    Spacer()
                    Text(verbatim: language.text("3,500 m", "3,500 公尺"))
                }
                .font(.caption2.monospacedDigit())
                .foregroundStyle(Theme.textSecondary)
                HStack(spacing: 6) {
                    SteepSwatch()
                        .frame(width: 14, height: 10)
                    Text(verbatim: language.text("Steep slope, over 30%", "陡坡（超過 30%）"))
                        .font(.caption2)
                        .foregroundStyle(Theme.textPrimary)
                }
                if isFlat {
                    Text(verbatim: language.text(
                        "This map is flat: only real-world maps have hills.",
                        "這張地圖是平地：實景地圖才有起伏。"
                    ))
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                } else if tracksLevel {
                    Text(verbatim: language.text(
                        "Flat ground: track stays level whatever the heights here.",
                        "地形平坦：不論這裡的高度，軌道一律水平。"
                    ))
                    .font(.caption2)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .accessibilityIdentifier("map.terrainLegend")
        }
    }

    /// The timeline: the hour, a 0–23 slider and play (`poptravel-hour-range`,
    /// `poptravel-play-btn`).
    private var timeline: some View {
        HStack(spacing: 8) {
            Text(verbatim: PopTravel.hourLabel(hour))
                .font(.caption.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.textPrimary)
                .accessibilityIdentifier("map.popTravel.hourLabel")
            Slider(
                value: Binding(get: { Double(hour) }, set: { hour = PopTravel.clampedHour(Int($0.rounded())) }),
                in: 0 ... 23,
                step: 1
            )
            .accessibilityLabel(Text(verbatim: language.text("Hour", "時段")))
            .accessibilityValue(Text(verbatim: PopTravel.hourLabel(hour)))
            .accessibilityIdentifier("map.popTravel.hour")
            Button(action: onTogglePlay) {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.primaryOnTint)
                    .frame(width: 32, height: 32)
                    .background(Theme.primary.opacity(0.14), in: Circle())
                    // Drawn small, touched over a finger's 44 points.
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: language.text("Play or pause", "播放或暫停")))
            .accessibilityIdentifier("map.popTravel.play")
        }
    }
}

/// One land use in the land-use layer's key: its name, and its colour at
/// each of the four densities.
private struct LandUseLegendRow: View {
    let use: Int
    let name: String

    var body: some View {
        let use = use
        HStack(spacing: 6) {
            Text(verbatim: name)
                .font(.caption2)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 52, alignment: .leading)
            HStack(spacing: 0) {
                ForEach(1...4, id: \.self) { @Sendable density in
                    Color(CityMap.useColor(use: use, density: density))
                }
            }
            .frame(height: 10)
            .clipShape(Capsule())
        }
    }
}

/// One zone in the zoning layer's key (decision 98): its colour and name.
private struct ZoneLegendRow: View {
    let zone: Zone
    let language: DisplayLanguage

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2).fill(Color(CityMap.zoneColor(zone))).frame(width: 14, height: 10)
            Text(verbatim: zone.title(in: language))
                .font(.caption2)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

/// One of decision 514's outlooks in the zoning layer's key: its swatch
/// and name.
private struct ZoneOutlookLegendRow: View {
    let outlook: ZoneOutlook
    let language: DisplayLanguage

    var body: some View {
        HStack(spacing: 6) {
            ZoneOutlookSwatch(outlook: outlook).frame(width: 14, height: 10)
            Text(verbatim: outlook.title(in: language))
                .font(.caption2)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
    }
}

/// The steep slopes' hatching in the height layer's key (decision 124,
/// H3), as the map draws it.
private struct SteepSwatch: View {
    var body: some View {
        Canvas { context, size in
            var lines = Path()
            for k in stride(from: 0.0, through: size.width + size.height, by: 4) {
                lines.move(to: CGPoint(x: max(0, k - size.height), y: min(size.height, k)))
                lines.addLine(to: CGPoint(x: min(size.width, k), y: max(0, k - size.width)))
            }
            context.stroke(lines, with: .color(Color(TerrainMap.steepColor)), lineWidth: 0.75)
        }
        .overlay(RoundedRectangle(cornerRadius: 2).strokeBorder(Color(TerrainMap.steepColor).opacity(0.5), lineWidth: 0.5))
    }
}

/// Decision 514: a zoning legend swatch, homes' colour marked as the map
/// marks an empty zoned cell of `outlook` (``ZoneOutlook``).
private struct ZoneOutlookSwatch: View {
    let outlook: ZoneOutlook

    var body: some View {
        let outlook = outlook
        // A sendable closure (CRASHSWEEP-2): the swatch stands in a lazy
        // grid's cell (``ZoneOutlookLegendRow``).
        Canvas { @Sendable context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(Path(rect), with: .color(Color(CityMap.zoneColor(.residential))))
            var lines = Path()
            for k in stride(from: -size.height, through: size.width, by: 4) {
                switch outlook {
                case .builds, .tooFar: break
                case .waitsForStation:
                    lines.move(to: CGPoint(x: k, y: size.height))
                    lines.addLine(to: CGPoint(x: k + size.height, y: 0))
                case .notWanted:
                    lines.move(to: CGPoint(x: k, y: size.height))
                    lines.addLine(to: CGPoint(x: k + size.height, y: 0))
                    lines.move(to: CGPoint(x: k, y: 0))
                    lines.addLine(to: CGPoint(x: k + size.height, y: size.height))
                }
            }
            if outlook == .tooFar {
                context.fill(Path(rect), with: .color(Color(CityMap.tooFarColor).opacity(0.8)))
            }
            context.stroke(lines, with: .color(.white.opacity(0.9)), lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 2))
        .accessibilityHidden(true)
    }
}

/// Decision 2238: flat panel surface inside the network overview panel (avoids
/// stacking live Liquid Glass backdrop blurs over the 3D Metal scene) while
/// preserving ``View/glassBackground(in:interactive:)`` on the 2D map.
private struct LegendSurface<S: InsettableShape>: ViewModifier {
    let shape: S
    let flat: Bool

    func body(content: Content) -> some View {
        if flat {
            content
                .background(Theme.panel.opacity(0.94), in: shape)
                .overlay(shape.strokeBorder(Theme.panelBorder, lineWidth: 1))
        } else {
            content
                .glassBackground(in: shape)
                .overlay(shape.strokeBorder(Theme.panelBorder, lineWidth: 1))
        }
    }
}
