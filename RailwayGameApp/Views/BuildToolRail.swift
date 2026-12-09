import GameCore
import GamePresentation
import SwiftUI

/// The tools, in a column down the map's leading edge while building
/// (decision 114): the track network, trains, buildings, zoning (decision
/// 509) and buses, then Done,
/// which goes back to looking at the map (the Select tool). The dock's
/// Build entry (``BuildEntry``) opens it; there is no Select button in
/// the dock any more, as a tap on the map selects whenever no tool is
/// chosen. In the tutorial too only while building (decision 226, later:
/// the tutorial uses the game's own controls; its first step points at
/// Build).
struct BuildToolRail: View {
    let session: GameSession
    /// The most height the rail may take: between the status pill and the
    /// dock. Past it the rail scrolls.
    let maxHeight: CGFloat

    /// The column's width: 66.1's 72 points, wider than the phone's tools
    /// column, as the map has room to spare beside it (``ToolColumn``).
    static let width = CGFloat(ToolColumn.railWidth)

    /// Whether the rail shows.
    @MainActor
    static func isShown(_ session: GameSession) -> Bool {
        ScreenTools.showsBuildingTools(tool: session.tool)
    }

    /// The column with names under the icons where it fits, else the icons
    /// alone (decision 123: a phone held sideways has less room than the
    /// labelled column between the pill and the dock, and the last button,
    /// Done, was cut in half; the names stay the buttons' accessibility
    /// labels), else the icons scrolling. Chosen by `ViewThatFits`, not by
    /// heights the rail measured and kept: a rail on screen from the first
    /// frame (a game opened at a later tutorial step) kept its scroll view
    /// below its buttons once the screen settled, and Done could not be
    /// tapped (TutorialUITests, run 38259103200).
    var body: some View {
        ViewThatFits(in: .vertical) {
            column(compact: false)
            column(compact: true)
            ScrollView {
                column(compact: true)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.hidden)
            .tutorialClip()
        }
        .frame(width: Self.width)
        .glassBackground(cornerRadius: 20)
        .hudFrameMark("hud.rail")
        // Offered only the room between the pill and the dock, from the top.
        .frame(maxHeight: maxHeight, alignment: .top)
    }

    private func column(compact: Bool) -> some View {
        BuildToolButtons(session: session)
            .padding(ToolColumnStyle.tilePadding)
            .environment(\.toolColumnStyle, ToolColumnStyle(compact: compact, buttonWidth: CGFloat(ToolColumn.railButtonWidth)))
    }
}

/// The building tools and Done, one under the other, in the size the
/// column they stand in gives them (``ToolColumnStyle``): the rail beside
/// the map (``BuildToolRail``), or a group of the phone's tools column.
struct BuildToolButtons: View {
    let session: GameSession
    /// Whether Done closes the group: not where it stands apart, pinned
    /// over Build (``BuildDoneButton``).
    var includesDone = true
    @Environment(\.toolColumnStyle) private var column

    var body: some View {
        VStack(spacing: ToolColumnStyle.buttonSpacing) {
            // Decision 266: in a lesson, only the tools it has unlocked.
            // Decision 509: zoning a button of its own, after Buildings.
            // A sendable closure, not main-actor code (CRASH101): this
            // column stands in a ViewThatFits whose other layouts SwiftUI's
            // asynchronous renderer may measure, and build their buttons,
            // off the main thread when a lesson unlocks a tool.
            ForEach(session.buildToolbarButtons, id: \.self) { @Sendable button in
                BuildToolButton(session: session, button: button)
            }
            if includesDone {
                if column?.compact != true {
                    Divider()
                        .padding(.horizontal, 6)
                }
                BuildDoneButton(session: session)
            }
        }
    }
}

/// One building tool's button in ``BuildToolButtons``.
struct BuildToolButton: View {
    let session: GameSession
    let button: BuildToolbarButton

    var body: some View {
        let isActive = session.isChosen(button)
        return Button {
            // A tool chosen again stays chosen: Done, or Build in the dock,
            // goes back to looking at the map.
            UITestTrace.action(button.identifier)
            session.choose(button)
        } label: {
            TabLabel(systemImage: button.systemImage, title: button.title(in: session.language), isActive: isActive)
        }
        // Decision 1261: the chosen tool in railway teal.
        .buttonStyle(ToolColumnStyle.alongTouchStyle(isActive: isActive, tone: .teal))
        .accessibilityLabel(button.accessibilityName(in: session.language))
        // Stable across localizations for the Traditional Chinese toolbar UI test.
        .accessibilityIdentifier(button.identifier)
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .tutorialTarget(button == .zoning ? nil : TutorialTarget(tool: button.tool))
    }
}

/// Done: back to looking at the map (or back to 3D when building started there).
struct BuildDoneButton: View {
    let session: GameSession
    @Environment(GameScreenState.self) private var screen: GameScreenState?
    @Environment(\.toolColumnStyle) private var column
    @Environment(\.alongTheme) private var theme

    var body: some View {
        let isActive = session.tool == .select
        let returnsTo3D = screen?.map3DBuildReturn.waits == true
        return Button {
            UITestTrace.action("tool.select")
            session.selectTool(.select)
        } label: {
            if returnsTo3D, column?.compact == true {
                // Compact "↩ 3D" pill mirroring the 3D view's "2D" button.
                HStack(spacing: 3) {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.caption.weight(.bold))
                    Text(verbatim: "3D")
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                }
                .foregroundStyle(theme.colors.accentTeal)
                .padding(.horizontal, 6)
                .frame(minHeight: 32)
            } else {
                TabLabel(
                    systemImage: returnsTo3D ? "arrow.uturn.backward" : "xmark",
                    title: returnsTo3D
                        ? "3D"
                        : session.language.text("Done", "完成"),
                    isActive: isActive || returnsTo3D
                )
            }
        }
        .buttonStyle(ToolColumnStyle.alongTouchStyle(isActive: isActive, tone: .teal))
        .accessibilityLabel(Text(verbatim: returnsTo3D
            ? session.language.text("Back to 3D", "回到 3D 地圖")
            : session.language.text("Done building", "完成建設")))
        // The Select tool's identifier: the tutorial and the UI tests choose
        // it by this name.
        .accessibilityIdentifier("tool.select")
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .tutorialTarget(TutorialTarget(tool: .select))
    }
}

/// The dock's way into building (decision 114): opens the tools at the
/// map's edge (``BuildToolRail``), starting with the track network, and,
/// pressed again, closes them and goes back to looking at the map. In the
/// tutorial only on its step that asks for that (Done's), as its other
/// steps wait for a tool to stay chosen (as decision 104's second tap).
struct BuildEntry: View {
    let session: GameSession

    var body: some View {
        let isActive = session.tool != .select
        Button {
            if !isActive {
                session.selectTool(.network)
            } else if session.tutorial.map({ $0.step.goal == .chooseTool(.select) }) ?? true {
                session.selectTool(.select)
            }
        } label: {
            TabLabel(systemImage: "hammer.fill", title: session.language.text("Build", "建設"), isActive: isActive)
        }
        // Decision 1261: building under way is the one tool in gold.
        .buttonStyle(ToolColumnStyle.alongTouchStyle(isActive: isActive, tone: .gold))
        .accessibilityLabel(Text(verbatim: session.language.text("Construction", "建設")))
        .accessibilityHint(Text(verbatim: session.language.text(
            "Shows the track, train and building tools at the map's edge.",
            "在地圖邊緣顯示軌道、列車與建築工具。"
        )))
        .accessibilityIdentifier("dock.build")
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .tutorialTarget(.buildEntry)
    }
}

// MARK: - AlongTheme (decision 1261)

/// Decision 1261: an on/off button of the building tools and the build
/// card in ``AlongTheme`` colours, as ``ThemeSelectableButtonStyle``: on,
/// filled (railway teal for a chosen tool, gold only for building under
/// way); off, its label in ``AlongColors/textPrimary`` in a
/// ``AlongColors/borderSubtle`` outline, so the state does not rest on
/// colour alone.
struct AlongSelectableButtonStyle: ButtonStyle {
    enum Tone: Hashable, Sendable {
        case teal
        case gold
    }

    let isActive: Bool
    var tone = Tone.teal
    @Environment(\.alongTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let colors = theme.colors
        let (fill, text): (Color, Color) = switch tone {
        case .teal: (colors.accentTeal, colors.onAccentTeal)
        case .gold: (colors.accentGoldCta, colors.onAccentGoldCta)
        }
        configuration.label
            .padding(.vertical, 4)
            .foregroundStyle(!isEnabled ? colors.textTertiary : isActive ? text : colors.textPrimary)
            .background(isActive ? fill : Color.clear, in: shape)
            .overlay(shape.strokeBorder(isActive ? Color.clear : colors.borderSubtle, lineWidth: theme.dimens.hairlineWidth))
            // Decision 253: with Reduce Motion it only dims.
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(MotionRule.press.running(reduceMotion: reduceMotion)?.animation, value: configuration.isPressed)
            .contentShape(shape)
            .pressSound(.uiToggle, isPressed: configuration.isPressed)
    }
}

/// ``AlongSelectableButtonStyle`` drawn at `size`, touched over at least 44
/// by 44 (``ThemeSelectableTouchTargetButtonStyle``'s rule).
struct AlongSelectableTouchTargetButtonStyle: ButtonStyle {
    let isActive: Bool
    let tone: AlongSelectableButtonStyle.Tone
    let size: CGSize
    var reach: CGFloat = .infinity

    func makeBody(configuration: Configuration) -> some View {
        AlongSelectableButtonStyle(isActive: isActive, tone: tone)
            .makeBody(configuration: configuration)
            .touchTarget(around: size, reach: reach)
    }
}

extension ToolColumnStyle {
    /// ``touchStyle(isActive:)`` in ``AlongTheme`` colours (decision 1261):
    /// the same size and reach.
    static func alongTouchStyle(isActive: Bool, tone: AlongSelectableButtonStyle.Tone) -> AlongSelectableTouchTargetButtonStyle {
        AlongSelectableTouchTargetButtonStyle(
            isActive: isActive,
            tone: tone,
            size: CGSize(width: ToolColumn.buttonWidth, height: ToolColumn.compactButtonHeight),
            reach: CGFloat(ToolColumn.touchReach)
        )
    }
}
