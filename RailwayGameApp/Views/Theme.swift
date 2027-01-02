import GamePresentation
import SwiftUI
import UIKit

/// The interface colours, in the app icon's style: flat, rounded, teal track,
/// navy buildings, warm lights and a pale blue-grey ground. Each colour has a
/// light and a dark variant. Decision 1945: the dark ones are the Slate
/// Cockpit's, token for token ``AlongColors``' (`ThemeContrastTests` holds
/// the two together), so a screen that uses both shows one dark palette.
///
/// The icon's own colours (both PNGs and their SVG sources) are teal
/// #12A08F (dark #45D3C0) with a #BDEFE7 (dark #D4FAF4) centre line, navy
/// #262C57 (the dark icon's ground, no longer the interface's), warm #FFC86B
/// and ground #ECEEF6. The icon's light teal is too pale for text on the
/// light ground (2.8:1), so ``primary`` darkens it along the same hue.
///
/// Every text colour here is at least 4.5:1 (WCAG AA) on both ``background``
/// and ``panel`` in its appearance, and ``onPrimary`` and ``onAccent`` are
/// at least 4.5:1 on the colour they sit on. ``accent`` and ``panelBorder``
/// are fills and edges, never text.
///
/// Every screen uses these. The map's colours and the lines' colours stay in
/// ``Palette``; what is kept there, and until when, is listed in
/// docs/UI_THEME.md and marked "Theme: kept" where it is used.
enum Theme {
    /// Teal: the app's tint and its main colour (the `AccentColor` asset,
    /// #0D766A light, #45D3C0 dark), for controls, icons and selection.
    /// 4.75:1 on the light background, 9.02:1 on the dark panel.
    static let primary = Color("AccentColor")
    /// Text and icons on ``primary`` (5.50:1 light, 10.17:1 dark), and on
    /// ``success`` and ``warning``.
    static let onPrimary = dynamic(light: 0xFFFFFF, dark: 0x0A121A)
    /// The icon's warm light and station: highlights and badges, with
    /// ``onAccent`` on top. Not for text, nor alone on the light background.
    static let accent = dynamic(light: 0xFFC86B, dark: 0xFFC86B)
    /// Text and icons on ``accent`` (8.69:1): the icon's navy in both
    /// appearances, as ``AlongColors/badgeStationInk``.
    static let onAccent = dynamic(light: 0x262C57, dark: 0x262C57)

    /// The screen's ground: the light icon's ground, the Slate Cockpit's
    /// canvas.
    static let background = dynamic(light: 0xECEEF6, dark: 0x0A121A)
    /// Cards, chips and panels over the background or the map.
    static let panel = dynamic(light: 0xFFFFFF, dark: 0x111F2C)
    /// The edge of a ``panel``.
    static let panelBorder = dynamic(light: 0x262C57, dark: 0x465565, lightAlpha: 0.14, darkAlpha: 0.6)
    /// A faint fill for chips and icon tiles on a ``panel`` or glass; never
    /// under text that needs more than its own contrast with the panel.
    static let chip = dynamic(light: 0x262C57, dark: 0xECEEF6, lightAlpha: 0.06, darkAlpha: 0.08)

    /// Body text: the icon's buildings (11.47:1 light, 16.72:1 dark).
    static let textPrimary = dynamic(light: 0x262C57, dark: 0xFFFFFF)
    /// Secondary text (5.16:1 light, 12.26:1 dark).
    static let textSecondary = dynamic(light: 0x5B6189, dark: 0xD3DEE9)

    /// Good news: a positive balance, a finished action (5.10:1, 9.71:1).
    static let success = dynamic(light: 0x1E7334, dark: 0x60DC99)
    /// Needs attention: paused, short of something (5.06:1, 10.05:1).
    static let warning = dynamic(light: 0x8A5B0F, dark: 0xFEBB7E)
    /// Something is wrong: a negative balance, a failed action (4.85:1,
    /// 6.89:1).
    static let error = dynamic(light: 0xC62828, dark: 0xFF8080)
    // Decision 2572: a label in its own colour on a light tint of it, up to
    // 16 % (``MapSurfaceContrast/strongestTint``), on a card or on the glass
    // over the map. ``primary`` and the three above fall under 4.5:1 there.
    /// Android's `accentTealOnTint`.
    static let primaryOnTint = dynamic(light: 0x095E54, dark: 0x45D3C0)
    static let successOnTint = dynamic(light: 0x165C28, dark: 0x60DC99)
    static let warningOnTint = dynamic(light: 0x6F4809, dark: 0xFEBB7E)
    static let errorOnTint = dynamic(light: 0xA81E1E, dark: 0xFF9C9C)

    /// A label in `rgb`, a colour that is data, on a tint of it
    /// (``MapSurfaceContrast/ink(onTintOf:panel:isDark:opacity:)``).
    static func onTint(of rgb: UInt32) -> Color {
        dynamic(
            light: UInt32(MapSurfaceContrast.ink(onTintOf: Int(rgb), panel: 0xFFFFFF, isDark: false)),
            dark: UInt32(MapSurfaceContrast.ink(onTintOf: Int(rgb), panel: 0x111F2C, isDark: true))
        )
    }

    /// Text and icons on ``error`` (5.62:1 light, 7.76:1 dark).
    static let onError = dynamic(light: 0xFFFFFF, dark: 0x0A121A)

    // The finance charts' series (the dataviz categorical slots 1 to 3):
    // marks, never text, each at least 3:1 on ``panel`` (WCAG 1.4.11).
    /// Fares and passengers (4.42:1 light, 4.59:1 dark).
    static let chartBlue = dynamic(light: 0x2A78D6, dark: 0x3987E5)
    /// Freight (3.20:1, 5.22:1).
    static let chartOrange = dynamic(light: 0xEB6834, dark: 0xEB6834)
    /// Rent (3.33:1, 4.91:1).
    static let chartAqua = dynamic(light: 0x18A070, dark: 0x199E70)
    // Decision 480: slots 4 to 8, for the income and cost donuts. Below 3:1
    // on the light ``panel`` (yellow and magenta), so
    // every slice also has its name, amount and share written beside it.
    /// Slot 4 (2.17:1, 5.44:1).
    static let chartYellow = dynamic(light: 0xEDA100, dark: 0xC98500)
    /// Slot 5 (2.69:1, 4.24:1).
    static let chartMagenta = dynamic(light: 0xE87BA4, dark: 0xD55181)
    /// Slot 6 (4.95:1, 3.38:1).
    static let chartGreen = dynamic(light: 0x008300, dark: 0x008300)
    /// Slot 7 (5.77:1, 5.35:1).
    static let chartViolet = dynamic(light: 0x6250D6, dark: 0x9085E9)
    /// Slot 8 (3.95:1, 5.17:1).
    static let chartRed = dynamic(light: 0xE34948, dark: 0xE66767)

    /// Decision 771: the flight window's sky, top and horizon, by day and
    /// by night (an illustration's, the same in light and dark mode), and
    /// its clouds.
    static let flightSkyDayTop = fixed(0x3E6FB8)
    static let flightSkyDayHorizon = fixed(0xBFD9F2)
    static let flightSkyNightTop = fixed(0x0B1430)
    static let flightSkyNightHorizon = fixed(0x34467A)
    static let flightCloud = fixed(0xF4F7FC)

    private static func fixed(_ rgb: UInt32) -> Color {
        Color(uiColor: uiColor(rgb, alpha: 1))
    }

    private static func dynamic(
        light: UInt32,
        dark: UInt32,
        lightAlpha: Double = 1,
        darkAlpha: Double = 1
    ) -> Color {
        Color(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? Theme.uiColor(dark, alpha: darkAlpha)
                : Theme.uiColor(light, alpha: lightAlpha)
        })
    }

    private static func uiColor(_ rgb: UInt32, alpha: Double) -> UIColor {
        UIColor(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255,
            alpha: alpha
        )
    }
}

/// A button that is on or off, in ``Theme`` colours: filled with
/// ``Theme/primary`` while on, and only its label in a
/// ``Theme/panelBorder`` outline while off, so the state does not depend on
/// colour alone. Flat, like the icon.
struct ThemeSelectableButtonStyle: ButtonStyle {
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        configuration.label
            .padding(.vertical, 4)
            .foregroundStyle(isActive ? Theme.onPrimary : Theme.textPrimary)
            .background(isActive ? Theme.primary : Color.clear, in: shape)
            .overlay(shape.strokeBorder(isActive ? Color.clear : Theme.panelBorder, lineWidth: 1))
            // Decision 253: with Reduce Motion it only dims.
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(MotionRule.press.running(reduceMotion: reduceMotion)?.animation, value: configuration.isPressed)
            .contentShape(shape)
            .pressSound(.uiToggle, isPressed: configuration.isPressed)
    }
}

/// A plain icon button, dimmed while pressed, touched over at least 44
/// by 44 points while drawn at `size`. The touch area belongs to the
/// style's body: one set inside a button's label was not used (run
/// 38333522943: a tap 4 points under the drawn bell missed it).
struct TouchTargetButtonStyle: ButtonStyle {
    let size: CGSize
    /// The most the touch area reaches past `size` on any side: half the
    /// space to the nearest other button, so neighbours never share one.
    var reach: CGFloat = .infinity

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
            .touchTarget(around: size, reach: reach)
            .pressSound(.uiTap, isPressed: configuration.isPressed)
    }
}

/// ``ThemeSelectableButtonStyle`` drawn at `size` (its label and the
/// style's 4 points above and below), touched over at least 44 by 44.
struct ThemeSelectableTouchTargetButtonStyle: ButtonStyle {
    let isActive: Bool
    let size: CGSize
    /// As ``TouchTargetButtonStyle/reach``.
    var reach: CGFloat = .infinity

    func makeBody(configuration: Configuration) -> some View {
        ThemeSelectableButtonStyle(isActive: isActive)
            .makeBody(configuration: configuration)
            .touchTarget(around: size, reach: reach)
    }
}

extension View {
    /// Touched over at least 44 by 44 points (Apple's smallest target)
    /// while drawn and laid out at `size`, so what holds it keeps its
    /// size: the touch area reaches into the margins and the spaces
    /// between controls, and two neighbours' areas never meet (on the
    /// status pill, the bell's 5 and the menu's 3 points in at least 10
    /// between them, the pause button's 3 in the 4 before the speed menu).
    /// Set in a button style's body, not its label (``TouchTargetButtonStyle``).
    /// Never more than `reach` past `size` on a side, where other buttons
    /// are closer than 44 points allow: less than 44 rather than shared.
    func touchTarget(around size: CGSize, reach: CGFloat = .infinity) -> some View {
        let dx = CGFloat(AccessibleLayout.touchOutset(length: size.width, reach: reach))
        let dy = CGFloat(AccessibleLayout.touchOutset(length: size.height, reach: reach))
        return padding(.horizontal, dx)
            .padding(.vertical, dy)
            .contentShape(Rectangle())
            .padding(.horizontal, -dx)
            .padding(.vertical, -dy)
    }
}

/// A screen's main action, flat and filled: ``Theme/primary``, or
/// ``Theme/error`` for one that removes something, or ``Theme/accent``
/// for a purchase that is not building; a quiet fill while it
/// cannot be used.
struct ThemeProminentButtonStyle: ButtonStyle {
    var isDestructive = false
    /// In ``Theme/accent``: a purchase that is not building, such as a
    /// tile of the map, so it is not taken for a build's ✓.
    var isPurchase = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 13, style: .continuous)
        let fill = isDestructive ? Theme.error : isPurchase ? Theme.accent : Theme.primary
        let text = isDestructive ? Theme.onError : isPurchase ? Theme.onAccent : Theme.onPrimary
        configuration.label
            .padding(.horizontal, 14)
            .foregroundStyle(isEnabled ? text : Theme.textSecondary)
            .background(isEnabled ? fill : Theme.panelBorder, in: shape)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.98 : 1.0)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(MotionRule.press.running(reduceMotion: reduceMotion)?.animation, value: configuration.isPressed)
            .contentShape(shape)
            .pressSound(isDestructive ? .uiCancel : .uiConfirm, isPressed: configuration.isPressed)
    }
}

/// Decision 675: plays a Kenney interface sound (``SoundCue``) as a button
/// goes down, through the app's ``GameAudio``, which keeps to the sound
/// switch and volumes and to the silent switch. Nothing plays where the
/// environment holds no audio (previews, tests).
private struct PressSound: ViewModifier {
    let cue: SoundCue
    let isPressed: Bool
    @Environment(GameAudio.self) private var audio: GameAudio?

    func body(content: Content) -> some View {
        content.onChange(of: isPressed) { _, pressed in
            if pressed { audio?.play(cue) }
        }
    }
}

/// Decision 675: a panel's page opening. Only the opening sounds: a page
/// change would otherwise ring the old page's close and the new one's open.
private struct PanelSound: ViewModifier {
    @Environment(GameAudio.self) private var audio: GameAudio?

    func body(content: Content) -> some View {
        content
            .onAppear { audio?.play(.uiOpen) }
    }
}

extension View {
    func pressSound(_ cue: SoundCue, isPressed: Bool) -> some View {
        modifier(PressSound(cue: cue, isPressed: isPressed))
    }

    /// A flat card in ``Theme`` colours: ``Theme/panel`` with a
    /// ``Theme/panelBorder`` edge, so text on it keeps its stated contrast
    /// even over glass.
    func themeCard(padding: CGFloat = 12, cornerRadius: CGFloat = 14) -> some View {
        self
            .padding(padding)
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Theme.panelBorder, lineWidth: 1)
            }
    }

    /// The title of a page in a panel beside the map: inline, in the bar's
    /// middle, on up to two lines and a little smaller before it is cut.
    /// The panel is narrow with the back and Done buttons either side, and
    /// the system title kept one line and ended in "…" (author's report,
    /// iPhone on its side, 2026-10-30). On a phone on its side it stands
    /// on a row under the bar instead (``PanelTitlePlacement``).
    func panelTitle(_ title: String) -> some View {
        modifier(PanelTitle(title: title))
    }

    /// A hard edge where a panel's form scrolls under its navigation bar:
    /// the soft edge left a section's header half under the bar, blurred
    /// (author's report, 2026-10-14).
    func hardTopScrollEdge() -> some View {
        scrollEdgeEffectStyle(.hard, for: .top)
    }

    /// The heights a card raised over the map opens at (decision 643,
    /// ``SheetHeight``): half the screen and pulled up in a narrow window
    /// (an iPhone, an iPad's Split View or Slide Over), its full height in
    /// a wide one (decision 656).
    func gameSheetDetents() -> some View {
        modifier(GameSheetDetents())
    }

    /// Glass behind this view, in `shape`, for the controls that float over
    /// the map: Liquid Glass, reacting to touches when `interactive`.
    /// Decision 2607: the system's own clear glass, and nearly solid only
    /// for a player who asks the system for that (``GlassBackground``).
    func glassBackground(in shape: some Shape, interactive: Bool = false) -> some View {
        modifier(GlassBackground(shape: shape, interactive: interactive))
    }

    /// ``glassBackground(in:interactive:)`` in a rounded rectangle of
    /// `radius` that follows the shape round it (the screen's corners, a
    /// card it sits in) with `radius` as its smallest corner, so a card
    /// near a screen corner curves with the display. A view with no shape
    /// round it keeps the plain corner of `radius`.
    func glassBackground(cornerRadius radius: CGFloat, interactive: Bool = false) -> some View {
        glassBackground(
            in: ConcentricRectangle(corners: .concentric(minimum: .fixed(radius)), isUniform: true),
            interactive: interactive
        )
    }

    /// Decision 388: under `-ui-testing`, in a Debug build, an element
    /// `identifier` as big as this view, its glass and padding and all, for
    /// the alignment UI test (a container's own element reports only its
    /// children's frames, a button's its touch area). Nothing otherwise.
    @ViewBuilder
    func hudFrameMark(_ identifier: String) -> some View {
        #if DEBUG
        if UITestTrace.isOn {
            background {
                // A container combined is as big as itself; a text alone
                // would be as big as its letters.
                ZStack {
                    Color.clear
                    Text(verbatim: identifier)
                        .font(.system(size: 1))
                        .foregroundStyle(.clear)
                }
                .allowsHitTesting(false)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(identifier)
                // First among its siblings: the iOS 27.2 Simulator orders a
                // background after the view it is behind, and XCTest found
                // the mark, not the control under it, at the control's hit
                // point (the Station mode and the tools never hittable,
                // pull request #2453). Higher priorities come first.
                .accessibilitySortPriority(1)
            }
        } else {
            self
        }
        #else
        self
        #endif
    }
}

// Decision 253: the interface's motion rules (``MotionRule``,
// GamePresentation) as SwiftUI animations and transitions.

extension MotionRule {
    /// The rule as a SwiftUI animation.
    var animation: Animation {
        switch curve {
        case .decelerate: .easeOut(duration: seconds)
        case .accelerate: .easeIn(duration: seconds)
        case .standard: .easeInOut(duration: seconds)
        case .spring(let bounce): .spring(duration: seconds, bounce: bounce)
        }
    }

    /// The rule as a spring, for a keyframe: its own, or one that does not
    /// pass its mark.
    var spring: Spring {
        if case .spring(let bounce) = curve { return Spring(duration: seconds, bounce: bounce) }
        return Spring(duration: seconds, bounce: 0)
    }

    /// The animation of the layout round what comes and goes (a view's
    /// `.animation(_:value:)`): none with Reduce Motion on, so nothing
    /// slides; the transitions (``AnyTransition/card(from:fades:reduceMotion:)``,
    /// ``AnyTransition/pop(from:anchor:reduceMotion:)``) carry their own
    /// fade.
    func layout(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }
}

extension AnyTransition {
    /// A card or panel standing at `edge` (decision 253): it slides in from
    /// there, fading in if `fades` (``MotionRule/cardIn``), and slides back
    /// faster (``MotionRule/cardOut``). With Reduce Motion it only fades.
    static func card(from edge: Edge, fades: Bool = true, reduceMotion: Bool) -> AnyTransition {
        if reduceMotion {
            return .asymmetric(
                insertion: .opacity.animation(MotionRule.cardIn.reduced?.animation),
                removal: .opacity.animation(MotionRule.cardOut.reduced?.animation)
            )
        }
        let slide: AnyTransition = fades ? .move(edge: edge).combined(with: .opacity) : .move(edge: edge)
        return .asymmetric(
            insertion: slide.animation(MotionRule.cardIn.animation),
            removal: slide.animation(MotionRule.cardOut.animation)
        )
    }

    /// A small thing popping up from `scale` at `anchor` (decision 253,
    /// ``MotionRule/pop``). With Reduce Motion it only fades.
    static func pop(from scale: CGFloat = 0.8, anchor: UnitPoint = .center, reduceMotion: Bool) -> AnyTransition {
        if reduceMotion { return .opacity.animation(MotionRule.pop.reduced?.animation) }
        return .scale(scale: scale, anchor: anchor).combined(with: .opacity).animation(MotionRule.pop.animation)
    }
}

extension View {
    /// Asks before a removal one tap would otherwise make from a panel
    /// (UI review 2026-10-28, A): Undo is emptied by the next tick, and the
    /// panels leave the game running. The removing button is the
    /// destructive one, named for what it does; Cancel keeps everything.
    func removalConfirmation(
        _ removal: RemovalConfirmation,
        isPresented: Binding<Bool>,
        language: DisplayLanguage,
        perform: @escaping @MainActor () -> Void
    ) -> some View {
        confirmationDialog(
            Text(verbatim: removal.title(in: language)), isPresented: isPresented, titleVisibility: .visible
        ) {
            Button(role: .destructive) {
                perform()
            } label: {
                Text(verbatim: removal.button(in: language))
            }
            Button(role: .cancel) {} label: {
                Text(verbatim: language.text("Cancel", "取消"))
            }
        } message: {
            if let message = removal.message(in: language) {
                Text(verbatim: message)
            }
        }
    }
}

/// ``View/glassBackground(in:interactive:)``. With Reduce Transparency or
/// Increase Contrast on, a veil of ``Theme/panel`` lies under the words, a
/// point inside the glass's own bright edge, so they read over snow and over
/// an unlit night alike (``MapSurfaceContrast``, decisions 2572 and 2607).
private struct GlassBackground<Outline: Shape>: ViewModifier {
    let shape: Outline
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        content
            .background {
                if MapSurfaceContrast.usesOpaqueVeil(reduceTransparency: reduceTransparency, increasedContrast: contrast == .increased) {
                    shape.fill(Theme.panel.opacity(MapSurfaceContrast.veilOpacity))
                        .padding(1)
                        .allowsHitTesting(false)
                }
            }
            .glassEffect(.regular.interactive(interactive), in: shape)
    }
}

/// ``View/panelTitle(_:)``: the title in the bar's middle, or on a row
/// under the bar on a compact height (``PanelTitlePlacement``).
private struct PanelTitle: ViewModifier {
    let title: String
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    func body(content: Content) -> some View {
        let placement = PanelTitlePlacement.place(compactHeight: verticalSizeClass == .compact,
                                                  accessibilitySize: dynamicTypeSize.isAccessibilitySize)
        content
            .modifier(PanelSound())
            // Kept in both places: the back button of the page pushed
            // from this one reads it.
            .navigationTitle(Text(verbatim: title))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    if placement == .bar {
                        label
                    } else {
                        // Holds the bar's middle, so the system does not
                        // put the navigation title back there.
                        Color.clear
                            .frame(width: 1, height: 1)
                            .accessibilityHidden(true)
                    }
                }
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                if placement == .belowBar {
                    label
                        .frame(maxWidth: .infinity)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 6)
                        .background(Color(uiColor: .systemGroupedBackground))
                }
            }
    }

    private var label: some View {
        Text(verbatim: title)
            .font(.headline)
            .lineLimit(PanelTitlePlacement.lineLimit)
            .minimumScaleFactor(0.8)
            .multilineTextAlignment(.center)
            .accessibilityAddTraits(.isHeader)
    }
}

/// ``View/gameSheetDetents()``: the heights ``SheetHeight`` offers in the
/// window's layout, read from the environment the window's root sets.
private struct GameSheetDetents: ViewModifier {
    @Environment(\.windowLayout) private var layout

    func body(content: Content) -> some View {
        content.presentationDetents(Set(SheetHeight.offered(in: layout).map { height -> PresentationDetent in
            switch height {
            case .half: .medium
            case .full: .large
            }
        }))
    }
}

extension View {
    /// Tells `session` this sheet or full-screen cover is over the 2D map
    /// while it is on screen (decision 656): the speed hint's popover, by
    /// the 2D map's speed, waits until it has gone, since coming under it
    /// took it away. Nothing without a game (`nil`, the start screen).
    func coversTheMap(_ session: GameSession?) -> some View {
        modifier(CoversTheMap(session: session))
    }
}

/// ``View/coversTheMap(_:)``.
private struct CoversTheMap: ViewModifier {
    let session: GameSession?
    @State private var token: Int?
    /// The session the token is from.
    @State private var covered: GameSession?

    func body(content: Content) -> some View {
        content
            .onAppear {
                guard token == nil, let session else { return }
                token = session.coverOpened()
                covered = session
            }
            .onDisappear {
                if let token { covered?.coverClosed(token) }
                token = nil
                covered = nil
            }
    }
}

extension View {
    /// Keeps the content out of the notch and the Dynamic Island on a
    /// phone held sideways (owner's report on 133: the train roster's
    /// Arrange page had its names under the notch). Pads each side by
    /// what the window's safe area reaches past this view's own edge, so
    /// a view already laid inside the safe area gets no padding.
    func clearsTheNotch() -> some View {
        modifier(NotchClearance())
    }
}

/// ``View/clearsTheNotch()``.
private struct NotchClearance: ViewModifier {
    @State private var leading: CGFloat = 0
    @State private var trailing: CGFloat = 0

    func body(content: Content) -> some View {
        // The measured frame is the space offered: a clear colour takes
        // exactly that, and the padded content lies over it. Content that
        // is for a moment wider than the space (the roster's table as the
        // Arrange page's column comes in) cannot widen what is measured.
        // Measured on a frame around the padded content, it did: more
        // padding made the content wider, the frame reach further out and
        // the padding grow again, without end, and the app stopped
        // answering (ROSTERCRASH-2).
        Color.clear
            .overlay {
                content
                    .padding(.leading, leading)
                    .padding(.trailing, trailing)
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
                let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
                let window = activeScene?.keyWindow
                    ?? activeScene?.windows.first(where: \.isKeyWindow)
                    ?? activeScene?.windows.first
                guard let window else { return }
                let insets = window.safeAreaInsets
                leading = max(0, insets.left - frame.minX)
                trailing = max(0, insets.right - (window.bounds.width - frame.maxX))
            }
    }
}

extension GeometryProxy {
    /// Additional safe-area insets derived from iOS 27.1+ active
    /// `ReservedRegion` (`.occlusion` such as a camera hole along an edge
    /// on foldable or dual-screen devices, decision 1194). Compiles cleanly
    /// on older Xcode toolchains without the iOS 27 SDK.
    var reservedRegionInsets: EdgeInsets {
        #if os(iOS) && compiler(>=6.4)
        if #available(iOS 27.1, *) {
            var top: Double = 0
            var leading: Double = 0
            var bottom: Double = 0
            var trailing: Double = 0
            let width = Double(size.width)
            let height = Double(size.height)
            guard width > 0, height > 0 else { return EdgeInsets() }
            for region in reservedRegions(kind: .occlusion) where region.isActive {
                let rect = region.frame
                guard !rect.isEmpty else { continue }
                if rect.minY <= 24, rect.height < height * 0.25 {
                    top = max(top, Double(rect.maxY))
                } else if rect.maxY >= height - 24, rect.height < height * 0.25 {
                    bottom = max(bottom, height - Double(rect.minY))
                } else if rect.minX <= 24, rect.width < width * 0.25 {
                    leading = max(leading, Double(rect.maxX))
                } else if rect.maxX >= width - 24, rect.width < width * 0.25 {
                    trailing = max(trailing, width - Double(rect.minX))
                }
            }
            return EdgeInsets(
                top: max(0, top - Double(safeAreaInsets.top)),
                leading: max(0, leading - Double(safeAreaInsets.leading)),
                bottom: max(0, bottom - Double(safeAreaInsets.bottom)),
                trailing: max(0, trailing - Double(safeAreaInsets.trailing))
            )
        }
        #endif
        return EdgeInsets()
    }
}
