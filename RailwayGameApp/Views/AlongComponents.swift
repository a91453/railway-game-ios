import GameCore
import GamePresentation
import SwiftUI

// MARK: - Liquid Glass Surface Encapsulation

private extension View {
    /// Layers native Liquid Glass (reusing ``Theme.swift``'s
    /// `glassBackground(cornerRadius:interactive:)` and
    /// `glassBackground(in:interactive:)`) or a solid surface fill with
    /// ``AlongTheme`` border contrast tokens.
    @ViewBuilder
    func alongSurface(
        cornerRadius: CGFloat?,
        solidFill: Color,
        borderColor: Color,
        borderWidth: CGFloat = 1,
        usesGlass: Bool = true,
        interactiveGlass: Bool = false
    ) -> some View {
        if let cornerRadius {
            let shape = ConcentricRectangle(
                corners: .concentric(minimum: .fixed(cornerRadius)),
                isUniform: true
            )
            alongLayeredSurface(
                shape: shape,
                solidFill: solidFill,
                borderColor: borderColor,
                borderWidth: borderWidth,
                usesGlass: usesGlass
            ) {
                Color.clear.glassBackground(cornerRadius: cornerRadius, interactive: interactiveGlass)
            }
        } else {
            let shape = Capsule()
            alongLayeredSurface(
                shape: shape,
                solidFill: solidFill,
                borderColor: borderColor,
                borderWidth: borderWidth,
                usesGlass: usesGlass
            ) {
                Color.clear.glassBackground(in: shape, interactive: interactiveGlass)
            }
        }
    }

    func alongLayeredSurface<S: Shape, Glass: View>(
        shape: S,
        solidFill: Color,
        borderColor: Color,
        borderWidth: CGFloat,
        usesGlass: Bool,
        @ViewBuilder glass: () -> Glass
    ) -> some View {
        background {
            if usesGlass {
                glass()
            } else {
                shape.fill(solidFill)
            }
        }
        .overlay {
            shape
                .stroke(borderColor, lineWidth: borderWidth * 2)
                .clipShape(shape)
                .allowsHitTesting(false)
        }
    }
}

/// Floating card with native Liquid Glass (or solid ``AlongColors/surfaceCard``)
/// layered with ``AlongTheme`` border contrast and concentric corner radius tokens.
struct AlongFloatingCard<Content: View>: View {
    var cornerRadius: CGFloat? = nil
    var padding: EdgeInsets? = nil
    var usesGlass: Bool = true
    var interactiveGlass: Bool = false
    var borderColor: Color? = nil
    @ViewBuilder let content: () -> Content
    @Environment(\.alongTheme) private var theme

    var body: some View {
        let radius = cornerRadius ?? theme.dimens.cornerCard
        let contentInsets = padding ?? EdgeInsets(
            top: theme.dimens.cardPadding,
            leading: theme.dimens.cardPadding,
            bottom: theme.dimens.cardPadding,
            trailing: theme.dimens.cardPadding
        )
        content()
            .padding(contentInsets)
            .alongSurface(
                cornerRadius: radius,
                solidFill: theme.colors.surfaceCard,
                borderColor: borderColor ?? theme.colors.borderSubtle,
                borderWidth: theme.dimens.hairlineWidth,
                usesGlass: usesGlass,
                interactiveGlass: interactiveGlass
            )
    }
}

/// Compact floating HUD capsule used in top status & budget strips.
/// Defaults to a true `Capsule` Liquid Glass surface; pass `cornerRadius`
/// (e.g. `AlongTheme.dimens.cornerControl`) for rounded control strips.
struct AlongHudPill<Content: View>: View {
    var cornerRadius: CGFloat? = nil
    var padding: EdgeInsets = EdgeInsets(top: 6, leading: 12, bottom: 6, trailing: 12)
    var usesGlass: Bool = true
    var interactiveGlass: Bool = false
    var isActive: Bool = false
    var borderColor: Color? = nil
    @ViewBuilder let content: () -> Content
    @Environment(\.alongTheme) private var theme

    var body: some View {
        let resolvedBorder = borderColor ?? (isActive ? theme.colors.accentTeal : theme.colors.borderSubtle)
        let borderWidth: CGFloat = isActive ? 1.5 : theme.dimens.hairlineWidth
        content()
            .padding(padding)
            .alongSurface(
                cornerRadius: cornerRadius,
                solidFill: theme.colors.surfaceHud,
                borderColor: resolvedBorder,
                borderWidth: borderWidth,
                usesGlass: usesGlass,
                interactiveGlass: interactiveGlass
            )
    }
}

// MARK: - Action Button

/// Semantic action button style aligned to Android's ``CtaStyle``:
/// `.gold` for primary CTAs and active construction completion, `.teal` for
/// selected confirmation actions, and `.secondary` for neutral actions.
enum AlongActionStyle: Hashable, Sendable {
    case gold
    case teal
    case secondary
}

/// Semantic action button aligned to Android's ``AlongActionButton``.
struct AlongActionButton<Label: View>: View {
    typealias Style = AlongActionStyle

    let style: AlongActionStyle
    let expands: Bool
    let action: () -> Void
    let label: Label

    init(
        style: AlongActionStyle = .gold,
        expands: Bool = false,
        action: @escaping () -> Void,
        @ViewBuilder label: () -> Label
    ) {
        self.style = style
        self.expands = expands
        self.action = action
        self.label = label()
    }

    var body: some View {
        Button(action: action) {
            label
        }
        .buttonStyle(AlongActionButtonStyle(style: style, expands: expands))
    }
}

extension AlongActionButton where Label == AlongActionButtonTextLabel {
    init(
        _ title: String,
        systemImage: String? = nil,
        style: AlongActionStyle = .gold,
        expands: Bool = false,
        action: @escaping () -> Void
    ) {
        self.init(style: style, expands: expands, action: action) {
            AlongActionButtonTextLabel(title: title, systemImage: systemImage)
        }
    }
}

/// The usual icon and title of an ``AlongActionButton``: one line, or two with
/// larger text (decision 2558; Android's `actionLabelMaxLines`).
struct AlongActionButtonTextLabel: View {
    let title: String
    let systemImage: String?
    @Environment(\.alongTheme) private var theme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: 6) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(theme.typography.bodyCompact.weight(.bold))
                    .accessibilityHidden(true)
            }
            Text(verbatim: title)
                .font(theme.typography.cardTitle.weight(.bold))
                .multilineTextAlignment(.center)
                .lineLimit(AccessibleLayout.actionLabelLines(isLargeText: dynamicTypeSize >= .xxLarge))
                .minimumScaleFactor(0.85)
        }
    }
}

private struct AlongActionButtonStyle: ButtonStyle {
    let style: AlongActionStyle
    let expands: Bool
    @Environment(\.alongTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.dimens.cornerControl, style: .continuous)
        let c = theme.colors
        let (fill, foreground, border): (Color, Color, Color) = if !isEnabled {
            (c.surfaceChip, c.textSecondary, c.borderSubtle)
        } else {
            switch style {
            case .gold: (c.accentGoldCta, c.onAccentGoldCta, c.accentGoldCta)
            case .teal: (c.accentTeal, c.onAccentTeal, c.accentTeal)
            case .secondary: (c.surfaceInset, c.textPrimary, c.borderStrong)
            }
        }
        let soundCue: SoundCue = style == .secondary ? .uiTap : .uiConfirm

        return configuration.label
            .foregroundStyle(foreground)
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .frame(maxWidth: expands ? .infinity : nil, minHeight: theme.dimens.touchTargetMin)
            .background(fill, in: shape)
            .overlay {
                shape
                    .strokeBorder(border, lineWidth: theme.dimens.hairlineWidth)
                    .allowsHitTesting(false)
            }
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1.0)
            .animation(MotionRule.press.running(reduceMotion: reduceMotion)?.animation, value: configuration.isPressed)
            .contentShape(shape)
            .pressSound(soundCue, isPressed: configuration.isPressed)
    }
}

// MARK: - Badges

/// Semantic operational health tone for ``AlongStatusBadge``.
enum AlongStatusTone: Hashable, Sendable {
    case onTime
    case minorDelay
    case delayed
    case suspended
}

/// Compact punctuality / operational status pill with semantic tinted background
/// and WCAG AA foreground contrast in both Daylight Transit and Slate Cockpit themes.
struct AlongStatusBadge: View {
    let text: String
    let tone: AlongStatusTone
    var systemImage: String? = nil
    @Environment(\.alongTheme) private var theme

    var body: some View {
        let c = theme.colors
        let (foreground, background): (Color, Color) = switch tone {
        case .onTime: (c.statusGreen, c.statusGreenBg)
        case .minorDelay: (c.statusOrange, c.statusOrangeBg)
        case .delayed: (c.statusRed, c.statusRedBg)
        case .suspended: (c.statusNeutral, c.statusNeutralBg)
        }

        HStack(spacing: 4) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(theme.typography.chipLabel)
                    .accessibilityHidden(true)
            }
            Text(verbatim: text)
                .font(theme.typography.chipLabel)
                .lineLimit(1)
        }
        .foregroundStyle(foreground)
        .fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(background, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(foreground.opacity(0.35), lineWidth: theme.dimens.hairlineWidth)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Transit route badge (e.g. `A`, `BL`, `R`, `TRA`, `THSR`) with automatic
/// WCAG contrast selection over the route colour.
struct AlongLineBadge: View {
    enum Size: Hashable, Sendable {
        case compact
        case regular
    }

    let code: String
    let color: Color
    var size: Size = .regular
    var foregroundColor: Color? = nil
    @Environment(\.alongTheme) private var theme
    @Environment(\.self) private var environment

    var body: some View {
        let corner = size == .compact ? 6 : theme.dimens.cornerChip
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        let labelColor = foregroundColor ?? resolvedForegroundColor

        Text(verbatim: code)
            .font(size == .compact
                ? .caption2.weight(.heavy).monospacedDigit()
                : theme.typography.chipLabel.weight(.heavy))
            .foregroundStyle(labelColor)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, size == .compact ? 6 : 8)
            .padding(.vertical, size == .compact ? 2 : 3)
            .background(color, in: shape)
            .accessibilityLabel(Text(verbatim: code))
    }

    private var resolvedForegroundColor: Color {
        let resolved = color.resolve(in: environment)
        let luminance = 0.2126 * Double(resolved.linearRed)
            + 0.7152 * Double(resolved.linearGreen)
            + 0.0722 * Double(resolved.linearBlue)
        let whiteContrast = 1.05 / (luminance + 0.05)
        return whiteContrast < 3.0 ? theme.colors.badgeStationInk : Color(red: 1, green: 1, blue: 1)
    }
}

// MARK: - Metrics & Progress Bars

/// Label-above-value metric tile with tabular numerals and optional meter bar.
struct AlongMetricTile: View {
    let label: String
    let value: String
    var valueColor: Color? = nil
    var progress: Double? = nil
    var progressColor: Color? = nil
    @Environment(\.alongTheme) private var theme

    var body: some View {
        let c = theme.colors
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)

        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: label)
                .font(theme.typography.microLabel)
                .tracking(AlongTypography.microLabelTracking)
                .foregroundStyle(c.textTertiary)
                .lineLimit(1)
                .truncationMode(.tail)
            Text(verbatim: value)
                .font(theme.typography.metricValue)
                .foregroundStyle(valueColor ?? c.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            if let progress {
                AlongMeterBar(
                    fraction: progress,
                    fillColor: progressColor ?? c.accentTeal,
                    trackColor: c.surfaceChip
                )
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(c.surfaceInset, in: shape)
        .overlay {
            shape
                .strokeBorder(c.divider, lineWidth: theme.dimens.hairlineWidth)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Data model for a single tile inside ``AlongMetricGrid``.
struct AlongMetricItem: Identifiable, Hashable, Sendable {
    let id: String
    let label: String
    let value: String
    var valueColor: Color? = nil
    var progress: Double? = nil
    var progressColor: Color? = nil

    init(
        id: String? = nil,
        label: String,
        value: String,
        valueColor: Color? = nil,
        progress: Double? = nil,
        progressColor: Color? = nil
    ) {
        self.id = id ?? label
        self.label = label
        self.value = value
        self.valueColor = valueColor
        self.progress = progress
        self.progressColor = progressColor
    }
}

/// Equal-row-height multi-column metric grid (2×2 by default) using ``AlongMetricTile``.
struct AlongMetricGrid: View {
    let items: [AlongMetricItem]
    var columns: Int = 2
    var spacing: CGFloat = 8

    var body: some View {
        let columnCount = max(1, columns)
        let rows = chunkedRows(columns: columnCount)

        Grid(alignment: .topLeading, horizontalSpacing: spacing, verticalSpacing: spacing) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(row) { item in
                        AlongMetricTile(
                            label: item.label,
                            value: item.value,
                            valueColor: item.valueColor,
                            progress: item.progress,
                            progressColor: item.progressColor
                        )
                    }
                    if row.count < columnCount {
                        ForEach(0..<(columnCount - row.count), id: \.self) { _ in
                            Color.clear
                                .gridCellUnsizedAxes([.horizontal, .vertical])
                        }
                    }
                }
            }
        }
    }

    private func chunkedRows(columns: Int) -> [[AlongMetricItem]] {
        stride(from: 0, to: items.count, by: columns).map { start in
            Array(items[start..<min(start + columns, items.count)])
        }
    }
}

/// Capsule meter bar clamped to `[0, 1]` used inside metric tiles and summary rows.
struct AlongMeterBar: View {
    let fraction: Double
    var fillColor: Color? = nil
    var trackColor: Color? = nil
    var height: CGFloat = 5
    var accessibilityLabel: String? = nil
    @Environment(\.alongTheme) private var theme

    var body: some View {
        let clamped = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        let resolvedFill = fillColor ?? theme.colors.accentTeal
        let resolvedTrack = trackColor ?? theme.colors.surfaceChip

        Canvas { context, size in
            let radius = size.height / 2
            let trackRect = CGRect(origin: .zero, size: size)
            context.fill(
                Path(roundedRect: trackRect, cornerRadius: radius),
                with: .color(resolvedTrack)
            )
            if clamped > 0 {
                let fillWidth = size.width * clamped
                let fillRect = CGRect(x: 0, y: 0, width: fillWidth, height: size.height)
                context.fill(
                    Path(roundedRect: fillRect, cornerRadius: radius),
                    with: .color(resolvedFill)
                )
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityHidden(accessibilityLabel == nil)
        .accessibilityLabel(Text(verbatim: accessibilityLabel ?? ""))
        .accessibilityValue(Text(verbatim: "\(Int((clamped * 100).rounded()))%"))
    }
}

/// Train journey progress track with warm station gold node marker (`badgeStationGold` + `badgeStationInk`).
struct AlongTrainProgressBar: View {
    let progress: Double
    let lineColor: Color
    var height: CGFloat = 16
    @Environment(\.alongTheme) private var theme

    var body: some View {
        let clamped = progress.isFinite ? min(max(progress, 0), 1) : 0
        let c = theme.colors

        Canvas { context, size in
            let trackHeight: CGFloat = 6
            let y = (size.height - trackHeight) / 2
            let corner = trackHeight / 2
            let trackRect = CGRect(x: 0, y: y, width: size.width, height: trackHeight)
            context.fill(
                Path(roundedRect: trackRect, cornerRadius: corner),
                with: .color(c.surfaceChip)
            )
            if clamped > 0 {
                let fillRect = CGRect(x: 0, y: y, width: size.width * clamped, height: trackHeight)
                context.fill(
                    Path(roundedRect: fillRect, cornerRadius: corner),
                    with: .color(lineColor)
                )
            }

            let outerRadius: CGFloat = 7
            let innerRadius: CGFloat = 5
            let maxX = max(outerRadius, size.width - outerRadius)
            let cx = min(max(size.width * clamped, outerRadius), maxX)
            let cy = size.height / 2

            let outerRect = CGRect(
                x: cx - outerRadius,
                y: cy - outerRadius,
                width: outerRadius * 2,
                height: outerRadius * 2
            )
            let innerRect = CGRect(
                x: cx - innerRadius,
                y: cy - innerRadius,
                width: innerRadius * 2,
                height: innerRadius * 2
            )
            context.fill(Path(ellipseIn: outerRect), with: .color(c.badgeStationInk))
            context.fill(Path(ellipseIn: innerRect), with: .color(c.badgeStationGold))
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .accessibilityElement(children: .ignore)
        .accessibilityValue(Text(verbatim: "\(Int((clamped * 100).rounded()))%"))
    }
}

// MARK: - Underline Tabs

/// Railway Teal underline tab bar with active indicator, `>= 44 pt` hit targets,
/// and Dynamic Type-safe horizontal scrolling when labels expand.
struct AlongUnderlineTabs: View {
    let tabs: [String]
    private let selection: Binding<Int>?
    private let externalIndex: Int?
    private let onSelect: ((Int) -> Void)?
    var accentColor: Color? = nil

    @Namespace private var tabNamespace
    @Environment(\.alongTheme) private var theme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        tabs: [String],
        selection: Binding<Int>,
        accentColor: Color? = nil
    ) {
        self.tabs = tabs
        self.selection = selection
        self.externalIndex = nil
        self.onSelect = nil
        self.accentColor = accentColor
    }

    init(
        tabs: [String],
        selectedIndex: Int,
        accentColor: Color? = nil,
        onSelect: @escaping (Int) -> Void
    ) {
        self.tabs = tabs
        self.selection = nil
        self.externalIndex = selectedIndex
        self.onSelect = onSelect
        self.accentColor = accentColor
    }

    var body: some View {
        let c = theme.colors
        let activeColor = accentColor ?? c.accentTeal
        let activeIndex = selection?.wrappedValue ?? externalIndex ?? 0

        VStack(alignment: .leading, spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 18) {
                    ForEach(Array(tabs.enumerated()), id: \.offset) { index, title in
                        let isSelected = index == activeIndex
                        Button {
                            selection?.wrappedValue = index
                            onSelect?(index)
                        } label: {
                            VStack(spacing: 6) {
                                Text(verbatim: title)
                                    .font(theme.typography.cardTitle.weight(isSelected ? .bold : .medium))
                                    .foregroundStyle(isSelected ? activeColor : c.textTertiary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                ZStack {
                                    Color.clear.frame(height: 2.5)
                                    if isSelected {
                                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                                            .fill(activeColor)
                                            .frame(height: 2.5)
                                            .matchedGeometryEffect(id: "activeUnderline", in: tabNamespace)
                                    }
                                }
                            }
                            .frame(minHeight: theme.dimens.touchTargetMin, alignment: .bottom)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(AlongTabButtonStyle())
                        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                    }
                }
            }
            .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: activeIndex)

            Rectangle()
                .fill(c.divider)
                .frame(height: 1)
        }
    }
}

private struct AlongTabButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.7 : 1.0)
            .pressSound(.uiToggle, isPressed: configuration.isPressed)
    }
}

// MARK: - Previews

#if DEBUG
private struct AlongDesignShowcase: View {
    @State private var selectedTab = 0
    @Environment(\.alongTheme) private var theme

    var body: some View {
        let c = theme.colors
        let previewMetrics: [AlongMetricItem] = [
            AlongMetricItem(label: "Headway", value: "7 min"),
            AlongMetricItem(label: "Active Trains", value: "8 / 10"),
            AlongMetricItem(label: "Load Factor", value: "84%", valueColor: c.accentTeal, progress: 0.84),
            AlongMetricItem(label: "Today Net", value: Money(48_200_000).signedText, valueColor: c.statusGreen),
        ]

        ZStack {
            SimulatedTransitMapBackdrop()
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 8) {
                        AlongHudPill {
                            HStack(spacing: 8) {
                                Text(verbatim: "Day 3 · 16:40")
                                    .font(theme.typography.hudClock)
                                    .foregroundStyle(c.textPrimary)
                                Rectangle()
                                    .fill(c.divider)
                                    .frame(width: 1, height: 14)
                                Text(verbatim: TrainRoster.shortMoney(Money(12_840_000_000), in: .english))
                                    .font(theme.typography.chipLabel)
                                    .foregroundStyle(c.statusGreen)
                            }
                        }
                        Spacer()
                        AlongHudPill(isActive: true) {
                            HStack(spacing: 6) {
                                AlongLineBadge(code: "A", color: TransitLineColors.airportPurple, size: .compact)
                                Text(verbatim: "3D View")
                                    .font(theme.typography.chipLabel)
                                    .foregroundStyle(c.accentTeal)
                            }
                        }
                    }

                    AlongFloatingCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(alignment: .center, spacing: 8) {
                                AlongLineBadge(code: "A", color: TransitLineColors.airportPurple)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(verbatim: "Airport Express")
                                        .font(theme.typography.panelTitle)
                                        .foregroundStyle(c.textPrimary)
                                    Text(verbatim: "A1 Taipei Main ↔ A21 Huanbei")
                                        .font(theme.typography.microLabel)
                                        .foregroundStyle(c.textTertiary)
                                }
                                Spacer()
                                AlongStatusBadge(text: "On Time 96.8%", tone: .onTime)
                            }

                            HStack(spacing: 6) {
                                AlongLineBadge(code: "BL", color: TransitLineColors.bannanBlue, size: .compact)
                                AlongLineBadge(code: "R", color: TransitLineColors.tamsuiRed, size: .compact)
                                AlongLineBadge(code: "G", color: TransitLineColors.songshanGreen, size: .compact)
                                AlongLineBadge(code: "TRA", color: TransitLineColors.traNavy, size: .compact)
                                AlongLineBadge(code: "Y", color: Color.along(argb: 0xFFFFD54F), size: .compact)
                            }

                            HStack(spacing: 6) {
                                AlongStatusBadge(text: "On Time", tone: .onTime)
                                AlongStatusBadge(text: "Minor Delay", tone: .minorDelay)
                                AlongStatusBadge(text: "Delayed", tone: .delayed)
                                AlongStatusBadge(text: "Suspended", tone: .suspended)
                            }

                            AlongUnderlineTabs(
                                tabs: ["Stops", "Headway", "Schedule", "Finance"],
                                selection: $selectedTab
                            )

                            AlongMetricGrid(items: previewMetrics)

                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: "Express #104 · Next: A8 Linkou")
                                    .font(theme.typography.bodyCompact)
                                    .foregroundStyle(c.textSecondary)
                                AlongTrainProgressBar(
                                    progress: 0.62,
                                    lineColor: TransitLineColors.airportPurple
                                )
                            }

                            HStack(spacing: 8) {
                                AlongActionButton("Adjust", systemImage: "clock", style: .secondary, expands: true) {}
                                AlongActionButton("Dispatch", systemImage: "tram.fill", style: .gold, expands: true) {}
                                AlongActionButton("Track", systemImage: "location.fill", style: .teal, expands: true) {}
                            }
                        }
                    }

                    AlongFloatingCard(usesGlass: false) {
                        TokenPaletteStrip()
                    }
                }
                .padding(theme.dimens.hudEdgePadding)
            }
        }
    }
}

private struct TokenPaletteStrip: View {
    @Environment(\.alongTheme) private var theme

    var body: some View {
        let c = theme.colors
        let swatches: [(String, Color)] = [
            ("Canvas", c.canvasBackdrop),
            ("Card", c.surfaceCard),
            ("Inset", c.surfaceInset),
            ("Chip", c.surfaceChip),
            ("Teal", c.accentTeal),
            ("Amber", c.accentAmber),
            ("GoldCTA", c.accentGoldCta),
            ("Green", c.statusGreen),
            ("Orange", c.statusOrange),
            ("Red", c.statusRed),
            ("Neutral", c.statusNeutral),
        ]

        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: "AlongTheme Tokens")
                .font(theme.typography.cardTitle)
                .foregroundStyle(c.textPrimary)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                ForEach(Array(stride(from: 0, to: swatches.count, by: 4)), id: \.self) { rowStart in
                    let rowEnd = min(rowStart + 4, swatches.count)
                    GridRow {
                        ForEach(swatches[rowStart..<rowEnd], id: \.0) { name, color in
                            VStack(spacing: 3) {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(color)
                                    .frame(height: 20)
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                                            .strokeBorder(c.borderSubtle, lineWidth: 1)
                                    }
                                Text(verbatim: name)
                                    .font(theme.typography.microLabel)
                                    .foregroundStyle(c.textSecondary)
                                    .lineLimit(1)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct SimulatedTransitMapBackdrop: View {
    @Environment(\.alongTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isDark = theme.isDark(in: colorScheme)
        let land = isDark ? Color.along(argb: 0xFF0E1924) : Color.along(argb: 0xFFEEF1F6)
        let river = isDark ? Color.along(argb: 0xFF092538) : Color.along(argb: 0xFFC5DFF3)
        let block = isDark ? Color.along(argb: 0xFF132231) : Color.along(argb: 0xFFE4E9F2)

        ZStack {
            land
            Canvas { context, size in
                let w = size.width
                let h = size.height

                let blockRects = [
                    CGRect(x: w * 0.08, y: h * 0.14, width: w * 0.22, height: h * 0.16),
                    CGRect(x: w * 0.36, y: h * 0.20, width: w * 0.24, height: h * 0.22),
                    CGRect(x: w * 0.66, y: h * 0.12, width: w * 0.24, height: h * 0.24),
                    CGRect(x: w * 0.14, y: h * 0.54, width: w * 0.28, height: h * 0.24),
                ]
                for rect in blockRects {
                    context.fill(Path(roundedRect: rect, cornerRadius: 12), with: .color(block))
                }

                var riverPath = Path()
                riverPath.move(to: CGPoint(x: w * 0.42, y: 0))
                riverPath.addCurve(
                    to: CGPoint(x: w * 0.38, y: h * 0.88),
                    control1: CGPoint(x: w * 0.50, y: h * 0.30),
                    control2: CGPoint(x: w * 0.32, y: h * 0.58)
                )
                riverPath.addLine(to: CGPoint(x: w * 0.35, y: h))
                context.stroke(
                    riverPath,
                    with: .color(river),
                    style: StrokeStyle(lineWidth: w * 0.06, lineCap: .round)
                )

                var bannan = Path()
                bannan.move(to: CGPoint(x: w * 0.14, y: h * 0.80))
                bannan.addLine(to: CGPoint(x: w * 0.66, y: h * 0.44))
                bannan.addLine(to: CGPoint(x: w * 0.94, y: h * 0.38))
                context.stroke(
                    bannan,
                    with: .color(TransitLineColors.bannanBlue),
                    style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
                )

                var airport = Path()
                airport.move(to: CGPoint(x: w * 0.10, y: h * 0.44))
                airport.addLine(to: CGPoint(x: w * 0.42, y: h * 0.36))
                airport.addLine(to: CGPoint(x: w * 0.66, y: h * 0.44))
                context.stroke(
                    airport,
                    with: .color(TransitLineColors.airportPurple),
                    style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round)
                )

                let stationPoints = [
                    CGPoint(x: w * 0.14, y: h * 0.43),
                    CGPoint(x: w * 0.42, y: h * 0.36),
                    CGPoint(x: w * 0.66, y: h * 0.44),
                ]
                for pt in stationPoints {
                    let outer = CGRect(x: pt.x - 8, y: pt.y - 8, width: 16, height: 16)
                    let inner = CGRect(x: pt.x - 5.5, y: pt.y - 5.5, width: 11, height: 11)
                    context.fill(Path(ellipseIn: outer), with: .color(theme.colors.badgeStationInk))
                    context.fill(Path(ellipseIn: inner), with: .color(theme.colors.badgeStationGold))
                }
            }
        }
    }
}

#Preview("Daylight Transit (Light)") {
    AlongDesignShowcase()
        .alongTheme(.daylightTransit)
}

#Preview("Slate Cockpit (Dark)") {
    AlongDesignShowcase()
        .alongTheme(.slateCockpit)
}
#endif

// MARK: - A few choices

/// Decision 2572: the system's segmented picker while every choice's words
/// fit their segment, else a row for each choice (``SegmentFit``), as the
/// Android app's `AlongSegmentedControl`: nothing is cut in a narrow panel,
/// a long language or at a large text size. Not in a `ViewThatFits`.
struct FittingSegments<Value: Hashable>: View {
    /// What is chosen, for VoiceOver.
    let label: String
    let choices: [(value: Value, title: String)]
    @Binding var selection: Value
    /// The picker's; a stacked choice has it with its place after it.
    let identifier: String
    /// The width offered, the same however the choices are laid out.
    @State private var width: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.isEnabled) private var isEnabled

    /// The segmented control's own font, which keeps its size.
    private static var segmentFont: UIFont { .systemFont(ofSize: 13, weight: .semibold) }

    private var arrangement: SegmentFit.Arrangement {
        SegmentFit.arrange(
            labels: choices.map { Double(($0.title as NSString).size(withAttributes: [.font: Self.segmentFont]).width) },
            available: Double(width), isAccessibilitySize: dynamicTypeSize.isAccessibilitySize
        )
    }

    var body: some View {
        Group {
            switch arrangement {
            case .row:
                Picker(selection: $selection) {
                    ForEach(choices, id: \.value) { choice in
                        Text(verbatim: choice.title).tag(choice.value)
                    }
                } label: {
                    Text(verbatim: label)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier(identifier)
            case .stacked:
                VStack(spacing: 2) {
                    ForEach(Array(choices.enumerated()), id: \.element.value) { index, choice in
                        row(choice.title, isChosen: choice.value == selection) { selection = choice.value }
                            .accessibilityIdentifier("\(identifier).\(index)")
                    }
                }
                .padding(3)
                .background(Theme.chip, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text(verbatim: label))
                .accessibilityIdentifier(identifier)
            }
        }
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.width.rounded() } action: { width = $0 }
    }

    private func row(_ title: String, isChosen: Bool, choose: @escaping () -> Void) -> some View {
        Button(action: choose) {
            HStack(spacing: 8) {
                Text(verbatim: title)
                    .font(.subheadline.weight(isChosen ? .semibold : .regular))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.primary)
                    .opacity(isChosen ? 1 : 0)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(isEnabled ? Theme.textPrimary : Theme.textSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(isChosen ? Theme.panel : Color.clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        // Each row is its own button in a form's one cell.
        .buttonStyle(.borderless)
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}
