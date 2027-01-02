import GamePresentation
import SwiftUI

/// The layers used most, one tap each, under the status pill (ARCHITECTURE
/// decision 224, option 5B, the private reference repository: `Railway/game-art-previews/docs/art/railway-ui-redesign-2026-10-14/s5-*.png`):
/// station names, waiting counts, passenger load, population and the fares
/// and stamps over the stations (decision 310), each an
/// icon over its name, framed in teal when on, and More, which opens the full layer
/// list. The same settings as the list (``StoredMapLayerSheet``), so each
/// shows what the other changed.
struct MapQuickLayerStrip: View {
    let language: DisplayLanguage
    /// Decision 469: on a narrow screen only the button that opens the
    /// full list, named for the layers. Decision 631: put away by the
    /// player, one round button that brings the strip back.
    var layout: MapTopRow.Layers = .strip
    let openList: () -> Void
    /// Decision 631: puts the strip away or brings it back.
    let setCollapsed: (Bool) -> Void
    /// Decision 1945: a layer's icon, 14 points at the standard text size,
    /// growing with the name under it (the strip is clamped at xxxLarge
    /// where it stands, ``ContentView``).
    @ScaledMetric(relativeTo: .caption2) private var symbolSize: CGFloat = 14
    /// The widest, three people, still stands inside the button at 18.
    private static let largestSymbol: CGFloat = 18
    /// The name's line: the same for a long name drawn smaller, so every
    /// button is as tall as the next.
    @ScaledMetric(relativeTo: .caption2) private var nameHeight: CGFloat = 14
    @AppStorage("mapShowsStationNames") private var showsStationNames = true
    @AppStorage("mapShowsWaitingCounts") private var showsWaitingCounts = true
    @AppStorage("mapShowsCatchmentRings") private var showsCatchmentRings = true
    @AppStorage("mapPopTravelMode") private var popTravelModeName = ""
    @AppStorage("mapShowsFaresAndStamps") private var showsFaresAndStamps = true

    private var layers: MapLayerPreferences {
        MapLayerPreferences(
            showsStationNames: showsStationNames,
            showsWaitingCounts: showsWaitingCounts,
            showsCatchmentRings: showsCatchmentRings,
            popTravelMode: PopTravelMode(rawValue: popTravelModeName),
            showsFaresAndStamps: showsFaresAndStamps
        )
    }

    var body: some View {
        if layout == .collapsed {
            expandButton
        } else {
            strip
        }
    }

    private var strip: some View {
        HStack(spacing: 2) {
            if layout == .button {
                more(title: language.text("Layers", "圖層"))
            } else {
                cells
            }
            collapseButton
        }
        .padding(3)
        // Glass, as the status pill above it and the tools (decision 226,
        // 2026-10-15): solid with a navy edge it was the one heavy piece
        // left on the map.
        .glassBackground(cornerRadius: 14)
        .hudFrameMark("map.quickLayer.strip")
    }

    @ViewBuilder
    private var cells: some View {
        ForEach(MapQuickLayer.allCases, id: \.self) { layer in
            let isOn = layer.isOn(in: layers)
            Button {
                store(layer.toggled(layers))
            } label: {
                cell(symbol: layer.symbolName, title: layer.title(in: language), isOn: isOn)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: layer.title(in: language)))
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .accessibilityIdentifier("map.quickLayer.\(layer)")
        }
        Rectangle()
            .fill(Theme.panelBorder)
            .frame(width: 1, height: 26)
            .padding(.horizontal, 2)
        more(title: language.text("More", "更多"))
    }

    /// Decision 631: puts the strip away, so it no longer covers the map.
    private var collapseButton: some View {
        Button { setCollapsed(true) } label: {
            Image(systemName: "chevron.left")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: MapTopRow.collapseCellWidth, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: language.text("Hide the layer buttons", "收起圖層按鈕")))
        .accessibilityIdentifier("map.quickLayer.collapse")
    }

    /// Decision 631: the strip put away, one round glass button.
    private var expandButton: some View {
        Button { setCollapsed(false) } label: {
            Image(systemName: "square.3.layers.3d")
                .font(.callout.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
                .frame(width: MapTopRow.collapsedWidth, height: MapTopRow.collapsedWidth)
                .glassBackground(in: Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: language.text("Show the layer buttons", "顯示圖層按鈕")))
        .accessibilityIdentifier("map.quickLayer.expand")
        .hudFrameMark("map.quickLayer.strip")
    }

    /// The button that opens the full layer list, the same id folded or
    /// not.
    private func more(title: String) -> some View {
        Button(action: openList) {
            cell(symbol: "square.3.layers.3d", title: title, isOn: false)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: language.text("All map layers", "全部地圖圖層")))
        .accessibilityIdentifier("map.quickLayer.more")
    }

    /// An icon over its name: teal on a light teal ground inside a teal
    /// frame when on, the secondary text colour when off, so the state
    /// shows by the frame too, not only by colour.
    private func cell(symbol: String, title: String, isOn: Bool) -> some View {
        VStack(spacing: 1) {
            Image(systemName: symbol)
                .font(.system(size: min(symbolSize, Self.largestSymbol), weight: .semibold))
                .frame(height: min(symbolSize, Self.largestSymbol) + 4)
            Text(verbatim: title)
                .font(.caption2.weight(.bold))
                .lineLimit(1)
                // The buttons keep their width (``MapTopRow/cellWidth``): a
                // long name gets smaller rather than be cut.
                .minimumScaleFactor(0.6)
                .frame(height: nameHeight)
                // Clear of the frame round it when on.
                .padding(.horizontal, 2)
        }
        .accessibilityShowsLargeContentViewer {
            Label(title, systemImage: symbol)
        }
        .foregroundStyle(isOn ? Theme.primaryOnTint : Theme.textSecondary)
        .frame(width: CGFloat(MapTopRow.cellWidth))
        .frame(minHeight: 44)
        .background(isOn ? Theme.primary.opacity(0.14) : Color.clear, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            if isOn {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Theme.primary, lineWidth: 1.5)
            }
        }
        .contentShape(Rectangle())
    }

    private func store(_ layers: MapLayerPreferences) {
        showsStationNames = layers.showsStationNames
        showsWaitingCounts = layers.showsWaitingCounts
        showsCatchmentRings = layers.showsCatchmentRings
        popTravelModeName = layers.popTravelMode?.rawValue ?? ""
        showsFaresAndStamps = layers.showsFaresAndStamps
    }
}
