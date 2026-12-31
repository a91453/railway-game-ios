import Accessibility
import Charts
import GameCore
import GamePresentation
import SwiftUI

/// The economy panel's income and cost donuts (decision 480): what the
/// report's period earned and spent, by kind, each ring with its total in
/// the middle. The slices, their shares and the sentences are
/// ``FinanceComposition``'s (tested in `GamePresentation`).
///
/// Each kind keeps its colour (``FinanceComposition/Category/colorSlot``,
/// the theme's chart colours in the dataviz order; "Other" is grey), and
/// colour is never the only cue: every slice is listed beside its ring
/// with its name, amount and share. Touching a slice, or its row, spells
/// it out under the ring; VoiceOver plays each ring as an audio graph.
struct FinanceCompositionChart: View {
    let composition: FinanceComposition
    let language: DisplayLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(verbatim: language.text("Income and costs by kind", "收支組成"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            ForEach([composition.income, composition.costs], id: \.side) { ring in
                CompositionRing(ring: ring, language: language)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("economy.composition")
    }

    /// Nonisolated: a slice's chart content (``CompositionSector``) asks
    /// for it too.
    nonisolated static func color(_ category: FinanceComposition.Category) -> Color {
        switch category.colorSlot {
        case 1: Theme.chartBlue
        case 2: Theme.chartOrange
        case 3: Theme.chartAqua
        case 4: Theme.chartYellow
        case 5: Theme.chartMagenta
        case 6: Theme.chartGreen
        case 7: Theme.chartViolet
        case 8: Theme.chartRed
        default: Theme.textSecondary
        }
    }
}

/// One donut and its slices listed beside it; an empty ring keeps its
/// place with its total ($ 0, or "—" with no accounts yet) and no ring.
private struct CompositionRing: View {
    let ring: FinanceComposition.Ring
    let language: DisplayLanguage
    /// Where a finger is on the ring, in dollars from its start.
    @State private var touched: Double?
    /// The slice whose row was tapped, until it is tapped again.
    @State private var pinned: FinanceComposition.Category?
    /// iPhone held sideways is short: a smaller ring keeps the whole of it
    /// on the screen with the rows beside it.
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// Grows with Dynamic Type so the figure in the middle keeps its room.
    @ScaledMetric(relativeTo: .footnote) private var baseDiameter: CGFloat = 136
    @ScaledMetric(relativeTo: .footnote) private var compactDiameter: CGFloat = 104

    private var diameter: CGFloat {
        verticalSizeClass == .compact ? compactDiameter : baseDiameter
    }

    private var selected: FinanceComposition.Slice? {
        if let touched, let slice = ring.slice(atDollars: touched) { return slice }
        return pinned.flatMap { category in ring.slices.first { $0.category == category } }
    }

    private var identifier: String {
        ring.side == .income ? "economy.composition.income" : "economy.composition.costs"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 16) {
                    donut
                    rows
                }
                VStack(alignment: .leading, spacing: 12) {
                    donut
                    rows
                }
            }
            Text(verbatim: selected.map { ring.detailText(of: $0, in: language) } ?? ring.summaryText(in: language))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .monospacedDigit()
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("\(identifier).detail")
        }
        // A Form row sizes itself from the ring's ideal height; stating it
        // keeps the whole ring in the row.
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var donut: some View {
        if ring.isEmpty {
            centre
                .frame(width: diameter, height: diameter)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(identifier)
        } else {
            chart
        }
    }

    /// The ring's name and total, in its middle.
    private var centre: some View {
        VStack(spacing: 2) {
            Text(verbatim: ring.title(in: language))
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
            Text(verbatim: ring.centreText(in: language))
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }

    // The ring stands in a ViewThatFits, whose layouts SwiftUI's
    // asynchronous renderer may measure, and build, off the main thread,
    // where a main-actor closure handed to SwiftUI or Charts stops the app
    // (CRASH101). So the slices are built in sendable closures, and the
    // total stands behind the chart rather than in a chart background's
    // GeometryReader: a ring has no axes or legend, so its plot is the
    // whole chart (CRASHSWEEP).
    private var chart: some View {
        let spec = ring.chart(in: language)
        let yTitle = spec.yTitle
        let selected = selected
        return Chart(ring.slices) { @Sendable slice in
            CompositionSector(slice: slice, yTitle: yTitle, dimmed: selected != nil && selected != slice)
        }
        .chartAngleSelection(value: $touched)
        .chartLegend(.hidden)
        .background {
            centre
                .frame(width: diameter * 0.58)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityLabel(Text(verbatim: spec.title))
        .accessibilityValue(Text(verbatim: spec.summary))
        .accessibilityChartDescriptor(ChartAudioGraph(spec: spec))
        .accessibilityIdentifier(identifier)
    }

    private var rows: some View {
        let ring = ring
        let language = language
        let selected = selected
        let identifier = identifier
        let pinned = $pinned
        // No room between: each row is 44 points to the finger (decision 1956).
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(ring.slices) { @Sendable slice in
                CompositionSliceRow(ring: ring, slice: slice, language: language, isSelected: selected == slice,
                                    pinned: pinned, identifier: identifier)
            }
        }
    }
}

/// One slice of a ``CompositionRing``'s donut.
private struct CompositionSector: ChartContent {
    let slice: FinanceComposition.Slice
    let yTitle: String
    let dimmed: Bool

    var body: some ChartContent {
        SectorMark(
            angle: .value(yTitle, Double(slice.amount.amount) / 100),
            innerRadius: .ratio(0.62),
            angularInset: 1
        )
        .cornerRadius(3)
        .foregroundStyle(FinanceCompositionChart.color(slice.category))
        .opacity(dimmed ? 0.45 : 1)
    }
}

/// One slice listed beside a ``CompositionRing``: its colour, name, amount
/// and share; a tap pins it, a second tap lets it go.
private struct CompositionSliceRow: View {
    let ring: FinanceComposition.Ring
    let slice: FinanceComposition.Slice
    let language: DisplayLanguage
    let isSelected: Bool
    @Binding var pinned: FinanceComposition.Category?
    let identifier: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // Decision 1956: at the accessibility sizes the amount goes under
        // the name, so neither breaks inside a word or a number.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
        Button {
            pinned = pinned == slice.category ? nil : slice.category
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(FinanceCompositionChart.color(slice.category))
                    .frame(width: 10, height: 10)
                layout {
                    Text(verbatim: slice.category.displayName(in: language))
                        .foregroundStyle(Theme.textPrimary)
                        .fontWeight(isSelected ? .semibold : .regular)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(verbatim: "\(slice.amount.moneyText) · \(ring.percentText(of: slice))")
                        .foregroundStyle(Theme.textSecondary)
                        .monospacedDigit()
                }
            }
            .font(.caption)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: ring.detailText(of: slice, in: language)))
        .accessibilityAddTraits(pinned == slice.category ? .isSelected : [])
        .accessibilityIdentifier("\(identifier).\(slice.category.rawValue)")
    }
}
