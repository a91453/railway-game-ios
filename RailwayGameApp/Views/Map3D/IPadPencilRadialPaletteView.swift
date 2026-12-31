import GamePresentation
import SwiftUI

/// Decision 2500: over the 3D map, where the pencil's tip or the pointer
/// is: the round palette a squeeze opens, or the few figures of the place
/// under the tip. In the Metal view's own points: the layer ignores the
/// safe area as the map does.
struct IPadProInputLayer: View {
    let session: GameSession
    let input: IPadProInput
    let language: DisplayLanguage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let state = input.state
        ZStack {
            if let palette = state.palette {
                ZStack {
                    // Anywhere else puts it away.
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { input.closePalette() }
                        .accessibilityHidden(true)
                    IPadPencilRadialPaletteView(
                        palette: palette,
                        pointed: state.pointed,
                        tool: session.map3DQuickBuildTool,
                        height: session.networkHeight,
                        canUndo: session.canUndo,
                        language: language,
                        choose: input.choose,
                        close: input.closePalette
                    )
                }
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let point): input.point(at: point)
                    case .ended: input.point(at: nil)
                    }
                }
                .transition(.pop(from: 0.9, reduceMotion: reduceMotion))
            } else if let readout = state.readout {
                IPadHoverReadoutView(readout: readout, tip: state.tip)
            }
        }
        .animation(MotionRule.pop.layout(reduceMotion: reduceMotion), value: state.palette)
        .ignoresSafeArea()
    }
}

/// Decision 2500: the round palette: the building tools round a hole that
/// closes it, each a button for a finger or the pencil; the one the pencil
/// points at grows.
struct IPadPencilRadialPaletteView: View {
    let palette: PencilRadialPalette
    let pointed: PencilRadialPalette.Item?
    let tool: Map3DQuickBuildTool?
    let height: Int64
    let canUndo: Bool
    let language: DisplayLanguage
    let choose: (PencilRadialPalette.Item) -> Void
    let close: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let buttonSize: CGFloat = 60

    var body: some View {
        let side = 2 * CGFloat(PencilRadialPalette.radius)
        ZStack {
            Color.clear
                .frame(width: side, height: side)
                .glassBackground(in: Circle())
            ForEach(PencilRadialPalette.Item.allCases, id: \.self) { item in
                button(item)
                    .offset(offset(of: item))
            }
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.textSecondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: language.text("Close", "關閉")))
            .accessibilityIdentifier("map3D.palette.close")
        }
        // The ring is as big at every text size.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map3D.palette")
        .position(x: CGFloat(palette.centre.x), y: CGFloat(palette.centre.y))
    }

    private func offset(of item: PencilRadialPalette.Item) -> CGSize {
        let at = palette.position(of: item)
        return CGSize(width: at.x - palette.centre.x, height: at.y - palette.centre.y)
    }

    private func button(_ item: PencilRadialPalette.Item) -> some View {
        let isChosen = item.isChosen(tool: tool, height: height)
        let isPointed = pointed == item
        let isOff = item == .undo && !canUndo
        return Button {
            choose(item)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: Self.symbol(of: item))
                    .font(.system(size: 19, weight: .semibold))
                    .frame(height: 24)
                Text(verbatim: item.title(in: language))
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.horizontal, 4)
            .frame(width: Self.buttonSize, height: Self.buttonSize)
            .foregroundStyle(isChosen ? Theme.onPrimary : isOff ? Theme.textSecondary : Theme.textPrimary)
            .background(isChosen ? Theme.primary : isPointed ? Theme.chip : Color.clear, in: Circle())
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(isOff)
        .scaleEffect(isPointed && !reduceMotion ? 1.1 : 1)
        .animation(MotionRule.press.running(reduceMotion: reduceMotion)?.animation, value: isPointed)
        .accessibilityLabel(Text(verbatim: item.title(in: language)))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
        .accessibilityIdentifier("map3D.palette.\(item)")
    }

    /// The building bar's own symbols, where it has the tool.
    private static func symbol(of item: PencilRadialPalette.Item) -> String {
        switch item {
        case .track: "point.topleft.down.curvedto.point.bottomright.up"
        case .station: "tram.fill"
        case .remove: "trash.fill"
        case .elevated: "arrow.up.to.line"
        case .underground: "arrow.down.to.line"
        case .undo: "arrow.uturn.backward"
        }
    }
}

/// Decision 2500: one small line beside the tip, over the hand that holds
/// the pencil and clear of the place it points at.
private struct IPadHoverReadoutView: View {
    let readout: HoverReadout
    let tip: CGPoint

    var body: some View {
        let readout = readout
        let tip = tip
        GeometryReader { @Sendable room in
            IPadHoverReadoutPill(readout: readout, tip: tip, roomWidth: room.size.width)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .accessibilityIdentifier("map3D.hover")
    }
}

private struct IPadHoverReadoutPill: View {
    let readout: HoverReadout
    let tip: CGPoint
    let roomWidth: CGFloat

    var body: some View {
        Text(verbatim: readout.text)
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(readout.isProblem ? Theme.error : Theme.textPrimary)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .glassBackground(in: Capsule())
            .frame(maxWidth: 280)
            .position(
                x: min(max(tip.x, 148), max(roomWidth - 148, 148)),
                y: tip.y > 90 ? tip.y - 40 : tip.y + 40
            )
    }
}
