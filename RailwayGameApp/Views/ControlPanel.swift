import GameCore
import GamePresentation
import SwiftUI
import UIKit

/// The way into building, selection inspector, tool options and the
/// action button: the Build entry, always shown in the dock, and the
/// details, in a card the screen shows only when there is something to
/// show (``ContentView``), with the inspector at its head, the options in
/// its middle and the action button at its foot. The tools themselves are in a
/// column at the map's edge while building (``BuildToolRail``, decision
/// 114).
struct ControlPanel: View {
    enum Arrangement {
        /// The Build entry, the lines and the figures, and Undo, in a row.
        case tools
        /// Decision 226: Data, Lines and Build in a column down the leading
        /// edge of a phone held sideways, Build at the bottom, under the
        /// thumb.
        case toolsColumn
        /// Decision 226: Build alone, at the foot of that column while the
        /// building tools are out over it, where a second tap closes them.
        case buildEntry
        /// Decision 226: Undo and Redo in a row beside the column's foot,
        /// when there is an edit to take back or make again.
        case editsRow
        /// The selection inspector, or what the network tool's taps
        /// picked: the details card's head, which stays put.
        case inspector
        /// The tool's options: the details card's middle, which scrolls.
        case options
        /// The action button, and what is chosen for a train being placed
        /// (decision 588): the details card's foot, which stays put.
        case action
    }

    let session: GameSession
    let arrangement: Arrangement
    /// The height of a row pinned above the options (the network tool's
    /// modes, #2614), which takes the place of their first row.
    var rowAbove: CGFloat = 0
    /// Whether the lines panel is open (decision 568's Undo); absent where
    /// the screen is not.
    @Environment(GameScreenState.self) private var screen: GameScreenState?

    /// Whether the details card has an inspector to show: the building
    /// tool's taps pick a site, not a station, so the selection row only
    /// took the room its kinds need.
    static func showsInspector(_ session: GameSession) -> Bool {
        // NETWORK-PANEL-SIMPLE: before a track's start is picked, its one
        // line stands under the build options instead (``NetworkControls``),
        // so a phone held sideways shows the options without a scroll; and
        // before a station's track is picked, over the station's options.
        if session.networkHintStandsInOptions { return false }
        return session.tool != .building
    }

    /// Whether the details card has an action button to show.
    static func showsAction(_ session: GameSession) -> Bool {
        ActionButton(session: session).title != nil
    }

    /// Decision 226: whether Undo and Redo show. Only while there is an
    /// edit to take back or make again (in practice just after one, while
    /// paused), so most of the time the screen has two buttons fewer; and
    /// never in the tutorial, as the details toggle is not, so its steps'
    /// spotlights stay where they were (the session refuses Undo then too,
    /// ``GameSession/canUndo``).
    /// Decision 568: not while a new line is picked on the map, whose
    /// pill's ↶ takes back its last stop: two kinds of taking back side by
    /// side, the player could not tell apart.
    static func showsEdits(_ session: GameSession, linesPanelOpen: Bool) -> Bool {
        session.tutorial == nil && (session.canUndo || session.canRedo)
            && session.lineDrawingChrome(linesPanelOpen: linesPanelOpen).showsWorldEdits
    }

    var body: some View {
        switch arrangement {
        case .tools:
            // In the dock's one glass (``ContentView``), as before decision
            // 226; Undo and Redo only while they can be used.
            HStack(spacing: 8) {
                BuildEntry(session: session)
                    .dockEntryFrame()
                // Decision 104: the lines and the company's figures, named,
                // beside the tools.
                QuickEntries(session: session, vertical: false)
                if Self.showsEdits(session, linesPanelOpen: screen?.panel == .lines) {
                    UndoButton(session: session)
                    RedoButton(session: session)
                }
            }
        case .toolsColumn:
            VStack(spacing: ToolColumnStyle.buttonSpacing) {
                QuickEntries(session: session, vertical: true)
                BuildEntry(session: session)
            }
            .controlTile()
        case .buildEntry:
            BuildEntry(session: session)
                .controlTile()
        case .editsRow:
            if Self.showsEdits(session, linesPanelOpen: screen?.panel == .lines) {
                HStack(spacing: 4) {
                    UndoButton(session: session)
                    RedoButton(session: session)
                }
                .controlTile()
            }
        case .inspector:
            if Self.showsInspector(session) {
                InspectorView(session: session)
            }
        case .options:
            ToolOptions(session: session)
                .frame(minHeight: CGFloat(DetailsCardLayout.optionsMinimum(under: Double(rowAbove))), alignment: .topLeading)
        case .action:
            // Decision 588: a train being placed has its cars and platform
            // chosen over the button that places it; DEPOT-SIDINGS-HIT: a
            // depot its sidings, over the button that lays them.
            VStack(alignment: .leading, spacing: 12) {
                if TrainPlacementChoices.shows(session) {
                    TrainPlacementChoices(session: session)
                }
                if DepotSidingsChoice.shows(session) {
                    DepotSidingsChoice(session: session)
                }
                ActionButton(session: session)
            }
        }
    }

    /// The space between tiles (decision 226): the map shows through it.
    static let tileGap = CGFloat(ToolColumn.tileGap)
}

extension View {
    /// Decision 226: a group of the screen's controls in its own glass
    /// (since 2026-10-15; at first a solid tile with an outline).
    /// `vertical`: the glass above and below, where the building tools are
    /// short of room (``ToolColumn/tightTilePadding``).
    func controlTile(vertical: CGFloat = ToolColumnStyle.tilePadding) -> some View {
        padding(.horizontal, ToolColumnStyle.tilePadding)
            .padding(.vertical, vertical)
            .glassBackground(cornerRadius: 16)
    }

    /// The thin frame round Build, and round the lines and the figures, in
    /// the dock along the bottom (61.1's look).
    func dockEntryFrame() -> some View {
        padding(3)
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(Theme.panelBorder, lineWidth: 1)
            )
    }
}

extension View {
    /// Decision 1946: a text or icon button's label, over at least 44 by 44
    /// points (Apple's smallest target) all of which take a finger. Set as
    /// the label's last modifier: the room is laid out, so two buttons side
    /// by side never share a touch.
    func touchSized() -> some View {
        frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }

    /// The same for a label in the system's `.bordered` style, which adds
    /// ``BorderedButtonPadding/vertical`` above and below: the button is
    /// drawn 44 points high.
    func borderedTouchSized() -> some View {
        frame(minHeight: 44 - 2 * BorderedButtonPadding.vertical)
    }
}

/// What the system's `.bordered` style adds round a label.
private enum BorderedButtonPadding {
    static let vertical: CGFloat = 7
}

/// An icon over a short name, for the tools and the entries beside them
/// (decision 104), and the tools at the map's edge (decision 114).
struct TabLabel: View {
    let systemImage: String
    let title: String
    var isActive = false
    @Environment(\.toolColumnStyle) private var column

    var body: some View {
        Group {
            if column?.compact == true {
                // 32 points and the style's 4 above and below: the buttons in
                // the room a phone held sideways leaves (decision 123); the
                // names stay the buttons' accessibility labels.
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                    .frame(width: column?.buttonWidth)
                    .frame(minHeight: 32)
            } else {
                VStack(spacing: 2) {
                    Image(systemName: systemImage)
                        .font(.subheadline.weight(.semibold))
                    // Decision 106: caption, not caption2, so the name reads on glass.
                    Text(verbatim: title)
                        .font(.caption.weight(isActive ? .bold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                .padding(.horizontal, 4)
                .frame(minWidth: 48, maxWidth: .infinity, minHeight: 40)
                // In the column, one width whether chosen or not: a chosen
                // button's bolder name made it wider (TestFlight, 2026-10-16).
                .frame(width: column?.buttonWidth)
            }
        }
        .accessibilityShowsLargeContentViewer {
            Label(title, systemImage: systemImage)
        }
    }
}

/// Decision 226, later (TestFlight, 2026-10-16): the buttons of a tools
/// column (``ToolColumn``) are one size, chosen or not, labelled or, where
/// the column has not the height, icons alone (`compact`), all of them
/// together. `nil` outside a column: the dock's buttons are as wide as
/// their names.
struct ToolColumnStyle: Equatable {
    var compact: Bool
    /// Every button's width: the phone's column, or the wider building
    /// tools beside the map (``ToolColumn/railButtonWidth``).
    var buttonWidth = CGFloat(ToolColumn.buttonWidth)

    static let tilePadding = CGFloat(ToolColumn.tilePadding)
    static let buttonSpacing = CGFloat(ToolColumn.buttonSpacing)
    static let width = CGFloat(ToolColumn.width)
    /// A building tool, Done and Build (100.1, decision 509): drawn 40
    /// high with its icon alone, touched over 44, reaching 2 into the
    /// spaces either side (``ToolColumn/touchReach``).
    static func touchStyle(isActive: Bool) -> ThemeSelectableTouchTargetButtonStyle {
        ThemeSelectableTouchTargetButtonStyle(
            isActive: isActive,
            size: CGSize(width: ToolColumn.buttonWidth, height: ToolColumn.compactButtonHeight),
            reach: CGFloat(ToolColumn.touchReach)
        )
    }
}

extension EnvironmentValues {
    @Entry var toolColumnStyle: ToolColumnStyle?
}

/// The lines and the company's figures, named beside the tools (decision
/// 104). Since decision 106 the lines open only here: the HUD's unnamed
/// icon is gone, and this entry took its name, "Lines", and its place in
/// the tutorial.
private struct QuickEntries: View {
    let session: GameSession
    /// Decision 226: in a column, Data above Lines, so Build, under them,
    /// is nearest the thumb; in a row, Lines first, beside Build.
    let vertical: Bool
    @Environment(GameScreenState.self) private var screen

    var body: some View {
        // In the column (decision 226) no frame of their own, the glass they
        // sit in is it; in the dock a thin frame, as on 61.1.
        if vertical {
            VStack(spacing: ToolColumnStyle.buttonSpacing) {
                data
                lines
            }
            .fixedSize(horizontal: true, vertical: false)
        } else {
            HStack(spacing: 6) {
                lines
                data
            }
            .dockEntryFrame()
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var lines: some View {
        entry(.lines, systemImage: "point.3.connected.trianglepath.dotted",
              title: session.language.text("Lines", "路線"),
              name: Text("Lines"), id: "entry.lines")
            .accessibilityHint(Text(verbatim: session.language.text("Shows the service lines and their timetables.", "顯示路線與它們的時刻表。")))
            .tutorialTarget(.linesButton)
    }

    private var data: some View {
        entry(.economy, systemImage: "chart.bar.fill",
              title: session.language.text("Data", "資料"),
              name: Text(verbatim: session.language.text("Open the company's figures", "開啟經營資料")), id: "entry.economy")
    }

    private func entry(_ panel: GameScreenState.Panel, systemImage: String, title: String, name: Text, id: String) -> some View {
        Button {
            screen.panel = panel
        } label: {
            TabLabel(systemImage: systemImage, title: title, isActive: screen.panel == panel)
        }
        // Touched over 44, as the tools are (100.1, decision 509).
        .buttonStyle(ToolColumnStyle.touchStyle(isActive: screen.panel == panel))
        .frame(minWidth: 44)
        .accessibilityLabel(name)
        .accessibilityIdentifier(id)
    }
}

/// Undo and Redo as drawn: 40 by 40 and the style's 4 points above and
/// below. Touched over 44 wide, 2 points each side: the two meet, never
/// cross, in the 4 between them.
enum EditButtonSize {
    static let drawn = CGSize(width: 40, height: 48)
}

/// A status message's button, as drawn (a caption and 5 points above and
/// below: 24 high, 23 at the smallest text size), touched over 44 points
/// high.
private enum BannerChip {
    static let size = CGSize(width: 44, height: 23)
}

/// Takes back the last edit (ARCHITECTURE decision 82, MapBuilder's undo
/// button). Disabled while there is nothing to take back: before any edit,
/// and once game time has moved on since, so in practice while paused.
private struct UndoButton: View {
    let session: GameSession

    var body: some View {
        Button {
            session.undo()
        } label: {
            Image(systemName: "arrow.uturn.backward")
                .font(.subheadline.weight(.bold))
                .frame(width: 40, height: 40)
                .opacity(session.canUndo ? 1 : 0.4)
        }
        .buttonStyle(ThemeSelectableTouchTargetButtonStyle(isActive: false, size: EditButtonSize.drawn))
        .disabled(!session.canUndo)
        .accessibilityLabel(Text(verbatim: session.language.text("Undo", "復原")))
        .accessibilityHint(Text(verbatim: session.language.text("Takes back the last edit, refunding what it cost. Only until game time moves on.", "撤回上一步編輯，並退回它花的錢。只能在遊戲時間前進之前使用。")))
        .accessibilityIdentifier("controls.undo")
    }
}

/// Makes again the edit Undo last took back (decision 184, the
/// simulator's redo). Enabled by the same rule as ``UndoButton``: until a
/// new edit or game time moves on.
private struct RedoButton: View {
    let session: GameSession

    var body: some View {
        Button {
            session.redo()
        } label: {
            Image(systemName: "arrow.uturn.forward")
                .font(.subheadline.weight(.bold))
                .frame(width: 40, height: 40)
                .opacity(session.canRedo ? 1 : 0.4)
        }
        .buttonStyle(ThemeSelectableTouchTargetButtonStyle(isActive: false, size: EditButtonSize.drawn))
        .disabled(!session.canRedo)
        .accessibilityLabel(Text(verbatim: session.language.text("Redo", "重做")))
        .accessibilityHint(Text(verbatim: session.language.text(
            "Makes again the edit Undo took back. Only until another edit or game time moves on.",
            "重新做一次剛才復原的編輯。再做別的編輯或遊戲時間前進後就不能重做。"
        )))
        .accessibilityIdentifier("controls.redo")
    }
}

/// What the active tool needs besides a tap on the map: in the details card
/// and, since decision 1859, over the 3D map's building bar.
struct ToolOptions: View {
    @Bindable var session: GameSession

    var body: some View {
        switch session.tool {
        case .select:
            Label("Tap Build, then Network, to lay track, platforms and stations. With no tool, a tap on the map only looks.", systemImage: "info.circle")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
        case .network:
            NetworkControls(session: session)
        case .train:
            TrainControls(session: session)
        case .building:
            BuildingControls(session: session)
        case .bus:
            VStack(alignment: .leading, spacing: 8) {
                // Decision 438: routes, or the player's own roads;
                // decision 585: or ferries, which need no roads. Decision
                // 2303: chosen in the row over the card (``FeederModeRow``)
                // or on the 3D map's bar.
                if session.busMode == .ferries, session.allowsFerryMode {
                    FerryControls(session: session)
                } else if let offer = session.roadsOffer {
                    // Decision 428: a game without roads offers to turn them on.
                    RoadsOfferControls(session: session, offer: offer)
                } else {
                    switch session.busMode {
                    case .routes, .ferries: BusControls(session: session)
                    case .roads: RoadControls(session: session)
                    }
                }
            }
        }
    }
}

/// The transit tool's ferry mode (decision 585): taps put down the piers
/// in turn, by the water; here the boats and how often they sail, the last
/// pier taken back, a real ferry on this map laid as it is, and the
/// company's ferry routes, each on a card that sets its boats and headway
/// or takes it away.
private struct FerryControls: View {
    @Bindable var session: GameSession
    /// The ferry route the player asked to take away, for the confirmation.
    @State private var removing: FerryRouteID?
    /// Decision 585 PR-4 (FERRYFOLLOW): the card's follow button opens the 3D map.
    @Environment(GameScreenState.self) private var screen: GameScreenState?
    @AppStorage(Map3DQuality.key) private var map3DQuality: Map3DQuality = .forThisDevice

    /// The headways offered: the real Tamsui–Bali boats sail every 15 to 30 minutes.
    private static let headways: [Int64] = [10, 15, 20, 30]

    var body: some View {
        let language = session.language
        VStack(alignment: .leading, spacing: 8) {
            // The routes already sailing come first, whole, so the panel
            // opens on them; the new route's options follow. The mode's
            // instruction is the card at the top (InspectorView).
            let cards = session.world.ferryRoutes.compactMap { session.ferryCard($0.id) }
            ForEach(cards) { card in
                routeCard(card)
            }
            if !cards.isEmpty { Divider() }
            Picker(selection: Binding(get: { session.ferryDraftMinutesApart }, set: { session.setFerryDraftMinutesApart($0) })) {
                ForEach(choices(including: session.ferryDraftMinutesApart), id: \.self) { minutes in
                    Text(verbatim: language.text("\(minutes) min", "\(minutes) 分")).tag(minutes)
                }
            } label: {
                Text(verbatim: language.text("A boat every", "班距"))
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("ferry.headway")
            Stepper(value: Binding(get: { session.ferryDraftBoats }, set: { session.setFerryDraftBoats($0) }), in: 1...FerryRoute.maximumBoats) {
                Text(verbatim: language.text("Boats: \(session.ferryDraftBoats)", "船：\(session.ferryDraftBoats) 艘"))
                    .font(.subheadline)
                    .monospacedDigit()
            }
            .accessibilityIdentifier("ferry.boats")
            if let preview = session.ferryPreview, preview.problem == nil {
                Group {
                    if let headway = preview.headway {
                        Text(verbatim: language.text(
                            "A boat every \(headway) min · \(preview.dailyCapacity.groupedText) seats a weekday",
                            "每 \(headway) 分一班 · 平日 \(preview.dailyCapacity.groupedText) 個座位"
                        ))
                    }
                    if let station = preview.station {
                        Text(verbatim: language.text("Meets \(station) station", "接 \(station)站"))
                    }
                }
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
            }
            ChipFlow(spacing: 8) {
                Button {
                    session.undoFerryPier()
                } label: {
                    Label {
                        Text(verbatim: language.text("Last Pier", "上一個碼頭"))
                    } icon: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .borderedTouchSized()
                }
                .disabled(session.ferryDraft.isEmpty)
                .accessibilityIdentifier("ferry.undo")
                ForEach(session.realFerryOffers, id: \.name) { real in
                    Button {
                        session.traceRealFerry(real)
                    } label: {
                        Label {
                            Text(verbatim: language.text("Lay the \(real.englishName) ferry", "照真實航線拉\(real.name)"))
                        } icon: {
                            Image(systemName: "ferry")
                        }
                        .borderedTouchSized()
                    }
                    .accessibilityIdentifier(real == session.realFerryOffers.first ? "ferry.real" : "ferry.real.\(real.englishName)")
                }
            }
            .buttonStyle(.bordered)
            .font(.footnote)
            Text(verbatim: language.text(
                "Boats sail 7:00 to 19:00 on weekdays and to 20:00 at weekends, and stay in port when a typhoon reaches a pier.",
                "平日 7:00 到 19:00、假日到 20:00 開船；颱風到碼頭時停航。"
            ))
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .confirmationDialog(
            Text(verbatim: language.text("Close this ferry route?", "要撤掉這條渡輪航線嗎？")),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible,
            presenting: removing
        ) { id in
            Button(role: .destructive) {
                session.removeFerryRoute(id)
            } label: {
                Text(verbatim: language.text("Close Route", "撤掉航線"))
            }
        } message: { _ in
            Text(verbatim: language.text("Its piers and boats go. Nothing is refunded.", "碼頭與船都會撤掉。不退還費用。"))
        }
    }

    /// A ferry route's card: its rows, its boats and headway, and a way to close it.
    private func routeCard(_ card: FerryCard) -> some View {
        let language = session.language
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(verbatim: card.title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                // Decision 585 PR-4 (FERRYFOLLOW): ride a boat on the 3D map.
                if let screen, session.tutorial == nil, map3DQuality.shows3D {
                    Button {
                        session.followFerry(on: card.id)
                        screen.map3DHandoff = nil
                        screen.showsMap3D = true
                    } label: {
                        Text(verbatim: language.text("Follow", "跟隨"))
                            .touchSized()
                    }
                    .buttonStyle(.borderless)
                    .font(.footnote)
                    .accessibilityHint(Text(verbatim: language.text("Rides along on a boat on the 3D map.", "在 3D 地圖上跟著一艘船。")))
                    .accessibilityIdentifier("ferry.follow")
                    .disabled(!session.hasFerryBoatToFollow(on: card.id))
                }
                Button(role: .destructive) {
                    removing = card.id
                } label: {
                    Text(verbatim: language.text("Close", "撤掉"))
                        .touchSized()
                }
                .buttonStyle(.borderless)
                .font(.footnote)
                .accessibilityIdentifier("ferry.remove")
            }
            ForEach(Array(card.rows.enumerated()), id: \.element) { index, row in
                Text(verbatim: row)
                    .font(.footnote.monospacedDigit())
                    .foregroundStyle(index == 2 && !card.sails ? Theme.warning : Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Stepper(value: Binding(get: { card.boats }, set: { session.setFerryBoats(card.id, to: $0) }), in: 1...FerryRoute.maximumBoats) {
                Text(verbatim: language.text("Boats: \(card.boats)", "船：\(card.boats) 艘"))
                    .font(.footnote)
                    .monospacedDigit()
            }
            .accessibilityIdentifier("ferry.cardBoats")
            Picker(selection: Binding(get: { card.minutesApart }, set: { session.setFerryMinutesApart(card.id, to: $0) })) {
                ForEach(choices(including: card.minutesApart), id: \.self) { minutes in
                    Text(verbatim: language.text("\(minutes) min", "\(minutes) 分")).tag(minutes)
                }
            } label: {
                Text(verbatim: language.text("A boat every", "班距"))
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("ferry.cardHeadway")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ferry.card")
    }

    /// The headways offered, with `own` when it is none of them.
    private func choices(including own: Int64) -> [Int64] {
        Self.headways.contains(own) ? Self.headways : (Self.headways + [own]).sorted()
    }
}

/// The bus tool in a game without roads (decision 428): what turning them
/// on does, and a button that does it after a confirmation; or why this
/// map has none.
private struct RoadsOfferControls: View {
    let session: GameSession
    let offer: RoadsOffer
    @State private var confirming = false

    var body: some View {
        let language = session.language
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text(verbatim: offer.text(in: language))
            } icon: {
                Image(systemName: "road.lanes")
            }
            .font(.footnote)
            .foregroundStyle(Theme.textSecondary)
            .accessibilityIdentifier("bus.roadsOffer")
            if offer == .available {
                Button {
                    confirming = true
                } label: {
                    Text(verbatim: RoadsOffer.buttonTitle(in: language))
                        .font(.subheadline.weight(.semibold))
                        .touchSized()
                }
                .accessibilityIdentifier("bus.turnOnRoads")
                .confirmationDialog(
                    Text(verbatim: RoadsOffer.buttonTitle(in: language)), isPresented: $confirming, titleVisibility: .visible
                ) {
                    Button {
                        session.turnOnRoads()
                    } label: {
                        Text(verbatim: RoadsOffer.buttonTitle(in: language))
                    }
                    Button(role: .cancel) {} label: {
                        Text(verbatim: language.text("Cancel", "取消"))
                    }
                } message: {
                    Text(verbatim: RoadsOffer.confirmation(in: language))
                }
            }
        }
    }
}

/// The bus tool (decision 400, 10i-5): a tap picks the station a route
/// feeds, each next tap a stop on a road; the headway and buses, and what
/// GameCore would make of the route (``BusRoutePreview``). The action
/// button, or the map's ✓, opens it.
private struct BusControls: View {
    let session: GameSession
    /// Decision 1859: the 3D map's bar says what to tap itself.
    @Environment(\.onMap3D) private var onMap3D

    var body: some View {
        let language = session.language
        let draft = session.busDraft
        VStack(alignment: .leading, spacing: 8) {
            if let id = draft.route {
                Text(verbatim: language.text("Changing \(BusRouteText.name(id, in: language))", "修改\(BusRouteText.name(id, in: language))"))
                    .font(.footnote.weight(.semibold))
            }
            if !onMap3D {
                Label {
                    Text(verbatim: session.busHintText)
                } icon: {
                    Image(systemName: "hand.tap")
                }
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityIdentifier("bus.hint")
            }
            if draft.isBegun {
                Picker(selection: Binding(get: { session.busDraft.vehicle }, set: { session.setBusDraftVehicle($0) })) {
                    ForEach(BusVehicleKind.allCases, id: \.self) { kind in
                        Text(verbatim: BusRouteText.vehicleSpec(kind, in: language)).tag(kind)
                    }
                } label: {
                    Text(verbatim: language.text("Vehicle", "車型"))
                }
                .accessibilityIdentifier("bus.vehicle")
                Picker(selection: Binding(get: { session.busDraft.headway }, set: { session.setBusDraftHeadway($0) })) {
                    ForEach(headways, id: \.self) { minutes in
                        Text(verbatim: language.text("\(minutes) min", "\(minutes) 分")).tag(minutes)
                    }
                } label: {
                    Text(verbatim: language.text("A bus every", "班距"))
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("bus.headway")
                Picker(selection: Binding(get: { session.busDraft.schedulePreset }, set: { session.setBusDraftSchedulePreset($0) })) {
                    ForEach(BusSchedulePreset.allCases, id: \.self) { preset in
                        Text(verbatim: BusRouteText.schedulePresetName(preset, in: language)).tag(preset)
                    }
                } label: {
                    Text(verbatim: language.text("Schedule", "時段班距"))
                }
                .accessibilityIdentifier("bus.schedule")
                Stepper(value: Binding(get: { session.busDraft.buses }, set: { session.setBusDraftBuses($0) }), in: 1...BusRoute.maximumBuses) {
                    Text(verbatim: language.text("Buses: \(draft.buses)", "公車：\(draft.buses) 輛"))
                        .font(.subheadline)
                        .monospacedDigit()
                }
                .accessibilityIdentifier("bus.count")
            }
            if let preview = session.busPreview {
                ForEach(KeyedLine.make(preview.lines(for: draft, in: language))) { keyed in
                    Text(verbatim: keyed.text)
                        .font(.footnote)
                        .monospacedDigit()
                }
                if let problem = preview.problem {
                    Text(verbatim: problem)
                        .font(.footnote)
                        .foregroundStyle(Theme.error)
                        .accessibilityIdentifier("bus.problem")
                }
            }
            if draft.isBegun {
                Button {
                    session.removeLastBusStop()
                } label: {
                    Label {
                        Text(verbatim: draft.stops.isEmpty && !draft.city
                             ? language.text("Pick another station", "換一座車站")
                             : language.text("Take back the last stop", "收回最後一個站牌"))
                    } icon: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .font(.footnote)
                    .touchSized()
                }
                .disabled(draft.stops.isEmpty && draft.route != nil)
                .accessibilityIdentifier("bus.undoStop")
            } else {
                CityBusRouteList(session: session)
            }
        }
    }

    /// The headways offered, with the route's own when it is none of them.
    private var headways: [Int64] {
        let own = session.busDraft.headway
        return BusRouteDraft.headwayChoices.contains(own) ? BusRouteDraft.headwayChoices : (BusRouteDraft.headwayChoices + [own]).sorted()
    }
}

/// The bus tool's roads mode (decision 438): drag across the map to draw
/// a road, the action button or the map's ✓ lays it; a tap on one of the
/// player's roads picks its stretch to take up.
private struct RoadControls: View {
    let session: GameSession
    @Environment(\.onMap3D) private var onMap3D

    var body: some View {
        let language = session.language
        VStack(alignment: .leading, spacing: 8) {
            if !onMap3D {
                Label {
                    Text(verbatim: session.roadHintText)
                } icon: {
                    Image(systemName: "hand.draw")
                }
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .accessibilityIdentifier("road.hint")
            }
            if let removal = session.roadRemoval {
                Text(verbatim: language.text("\(removal.cells.count) cells of your road", "自己鋪的路 \(removal.cells.count) 格"))
                    .font(.footnote)
                    .monospacedDigit()
                if let problem = removal.problem {
                    Text(verbatim: problem)
                        .font(.footnote)
                        .foregroundStyle(Theme.error)
                        .accessibilityIdentifier("road.problem")
                } else {
                    Text(verbatim: language.text("Nothing is refunded.", "不退還費用。"))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
            }
            if let preview = session.roadPreview {
                if let line = preview.line(in: language) {
                    Text(verbatim: line)
                        .font(.footnote)
                        .monospacedDigit()
                }
                if let problem = preview.problem {
                    Text(verbatim: problem)
                        .font(.footnote)
                        .foregroundStyle(Theme.error)
                        .accessibilityIdentifier("road.problem")
                }
            }
            if !session.roadDraft.isEmpty {
                HStack {
                    Button {
                        session.removeLastRoadCell()
                    } label: {
                        Label {
                            Text(verbatim: language.text("Take back the last cell", "收回最後一格"))
                        } icon: {
                            Image(systemName: "arrow.uturn.backward")
                        }
                        .font(.footnote)
                        .touchSized()
                    }
                    .accessibilityIdentifier("road.undoCell")
                    Spacer()
                    Button {
                        session.clearRoadDraft()
                    } label: {
                        Text(verbatim: language.text("Clear", "清除"))
                            .font(.footnote)
                            .touchSized()
                    }
                    .accessibilityIdentifier("road.clear")
                }
            }
        }
    }
}

/// The city bus routes (decision 438), which feed no station and so have
/// no station's panel: each with its last day's account, and a way to
/// change its stops or close it.
private struct CityBusRouteList: View {
    let session: GameSession
    @State private var closing: BusRouteID?
    @Environment(GameScreenState.self) private var screen: GameScreenState?
    @AppStorage(Map3DQuality.key) private var map3DQuality: Map3DQuality = .forThisDevice

    var body: some View {
        let language = session.language
        let cards = session.world.cityBusRouteCards(in: language)
        if !cards.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(verbatim: language.text("City bus routes", "市區公車路線"))
                    .font(.footnote.weight(.semibold))
                ForEach(cards) { card in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: card.title)
                            .font(.subheadline.weight(.semibold))
                        Text(verbatim: "\(card.wayText) · \(card.vehicleText) · \(card.serviceText)")
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                        Picker(selection: Binding(get: { card.vehicle }, set: { session.setBusVehicle(card.id, to: $0) })) {
                            ForEach(BusVehicleKind.allCases, id: \.self) { kind in
                                Text(verbatim: BusRouteText.vehicleSpec(kind, in: language)).tag(kind)
                            }
                        } label: {
                            Text(verbatim: language.text("Vehicle", "車型"))
                        }
                        .accessibilityIdentifier("bus.city.vehicle")
                        Picker(selection: Binding(get: { card.schedulePreset }, set: { session.setBusSchedulePreset(card.id, to: $0) })) {
                            ForEach(BusSchedulePreset.allCases, id: \.self) { preset in
                                Text(verbatim: BusRouteText.schedulePresetName(preset, in: language)).tag(preset)
                            }
                        } label: {
                            Text(verbatim: language.text("Schedule", "時段班距"))
                        }
                        .accessibilityIdentifier("bus.city.schedule")
                        Text(verbatim: card.dayText)
                            .font(.footnote.monospacedDigit())
                            .foregroundStyle(card.net.map { $0 < .zero ? Theme.error : Theme.textPrimary } ?? Theme.textSecondary)
                        HStack {
                            Button {
                                session.editBusRoute(card.id)
                            } label: {
                                Text(verbatim: language.text("Change Route", "改路線"))
                                    .touchSized()
                            }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("bus.city.edit")
                            Spacer()
                            // Decision 400 (FOLLOWBUS): watch a bus of this
                            // route from the 3D map.
                            if let screen, session.tutorial == nil, map3DQuality.shows3D {
                                Button {
                                    session.followBus(onRoute: card.id)
                                    screen.map3DHandoff = nil
                                    screen.showsMap3D = true
                                } label: {
                                    Text(verbatim: language.text("Follow a Bus", "跟隨公車"))
                                        .touchSized()
                                }
                                .buttonStyle(.borderless)
                                .accessibilityIdentifier("bus.city.follow")
                                .disabled(!session.hasBusToFollow(onRoute: card.id))
                                Spacer()
                            }
                            Button(role: .destructive) {
                                closing = card.id
                            } label: {
                                Text(verbatim: language.text("Close Route", "停駛"))
                                    .touchSized()
                            }
                            .buttonStyle(.borderless)
                            .accessibilityIdentifier("bus.city.close")
                        }
                        .font(.footnote)
                    }
                }
            }
            .confirmationDialog(
                Text(verbatim: language.text("Close this bus route?", "要讓這條公車路線停駛嗎？")),
                isPresented: Binding(get: { closing != nil }, set: { if !$0 { closing = nil } }),
                titleVisibility: .visible,
                presenting: closing
            ) { id in
                Button(role: .destructive) {
                    session.removeBusRoute(id)
                } label: {
                    Text(verbatim: language.text("Close Route", "停駛"))
                }
            } message: { _ in
                Text(verbatim: language.text(
                    "Its stops come down and its buses go. Nothing is refunded.",
                    "站牌會拆掉，公車也會開走。不退還費用。"
                ))
            }
        }
    }
}

/// The building tool (city building P0-A, decision 92): what a tap on the
/// map puts up, and how many the player has put up. GameCore decides
/// whether a building fits where the player taps. Since P0-C1 (decision 94)
/// it also demolishes, and shows a managed company what building costs and
/// what its buildings earn. Since P0-B (decision 98) it zones cells: tap
/// one, or drag across a rectangle; since decision 509 from a button of
/// its own (``BuildToolbarButton/zoning``), with only the zones.
private struct BuildingControls: View {
    @Bindable var session: GameSession
    /// A kind's glyph, as large as the subheadline it sits beside.
    @ScaledMetric(relativeTo: .subheadline) private var cardArtSize = 44.0

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Decision 509: zoning is a button of its own, without the
            // building tool's modes or its buildings' figures.
            if session.buildingMode == .zone {
                zoneOptions
            } else {
                buildingOptions
            }
        }
    }

    @ViewBuilder
    private var buildingOptions: some View {
        Picker("Building mode", selection: $session.buildingMode) {
            ForEach(BuildingToolMode.buildingModes, id: \.self) { mode in
                Text(mode.title(in: session.language)).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("building.mode")
        switch session.buildingMode {
        case .build:
            buildOptions
        case .demolish:
            Label("Tap one of your buildings to demolish it. A managed company pays a tenth of what it cost.", systemImage: "hand.tap")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
        case .sell:
            sellOptions
        case .zone:
            zoneOptions
        }
        Text(verbatim: session.placedBuildingsText)
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .accessibilityIdentifier("building.count")
        if let economy = session.buildingEconomyText {
            Text(verbatim: economy)
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
                .accessibilityIdentifier("building.economy")
        }
    }

    @ViewBuilder
    private var buildOptions: some View {
        // Three a row, as the zones: five in one row cut a phone's names to
        // "小…" and "漁…".
        let session = session
        let cardArtSize = cardArtSize
        // A sendable closure, not main-actor code (CRASHSWEEP-2): a lazy
        // grid builds its cells as it lays them out, which SwiftUI's
        // asynchronous renderer may do off the main thread (CRASH101).
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
            ForEach(session.buildingKindsOffered, id: \.self) { @Sendable kind in
                BuildingKindButton(session: session, kind: kind, cardArtSize: cardArtSize)
            }
        }
        // Decision 361: the kind's looks, and what a park or a temple does.
        if session.buildingKind.looks > 1 {
            Picker(selection: $session.buildingLook) {
                ForEach(0..<session.buildingKind.looks, id: \.self) { look in
                    Text(verbatim: session.buildingKind.lookTitle(look, in: session.language) ?? "\(look + 1)").tag(look)
                }
            } label: {
                Text(verbatim: session.language.text("Look", "外觀"))
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("building.look")
        }
        if let effect = session.buildingKind.effectText(in: session.language) {
            Label {
                Text(verbatim: effect)
            } icon: {
                Image(systemName: "sparkles")
            }
            .font(.footnote)
            .foregroundStyle(Theme.textSecondary)
            .accessibilityIdentifier("building.effect")
        }
        // Decision 103: one tap builds, for one building after another.
        Toggle(isOn: $session.buildingBuildsOnTap) {
            Text(verbatim: session.language.text("Build where I tap", "點一下直接蓋"))
                .font(.footnote)
        }
        .accessibilityIdentifier("building.buildsOnTap")
        if let preview = session.buildingPreview {
            // Decision 95: the site's cost and what it pulls down, or why
            // it cannot stand there; the action button builds it.
            if let text = session.buildingPreviewText {
                Text(verbatim: text)
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(preview.problem == nil ? Theme.textPrimary : Theme.error)
                    .accessibilityIdentifier("building.preview")
            }
            if preview.problem == nil {
                Label {
                    Text(verbatim: session.language.text(
                        "Tap it again to build, or drag it somewhere else.",
                        "再點一下就蓋，或把它拖到別的地方。"
                    ))
                } icon: {
                    Image(systemName: "hand.tap")
                }
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            }
        } else {
            // Short: where it cannot stand, the preview says when it is so.
            Label("Tap the map to choose a site. A city building in the way is bought out.", systemImage: "hand.tap")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            if let quote = session.buildingQuoteText {
                Text(verbatim: quote)
                    .font(.footnote)
                    .monospacedDigit()
                    .accessibilityIdentifier("building.quote")
            }
        }
    }
}

extension BuildingControls {
    /// Decision 130: what the building tapped would sell for, part by part,
    /// and the gain or loss against its book value; the action button or
    /// the map's pill sells it.
    @ViewBuilder
    private var sellOptions: some View {
        if let sale = session.salePreview {
            let lines = session.salePreviewLines
            VStack(alignment: .leading, spacing: 2) {
                ForEach(KeyedLine.make(lines)) { keyed in
                    let index = keyed.index, line = keyed.text
                    let isLoss = index == lines.count - 1 && sale.quote.gain < .zero && session.world.accounts.mode == .management
                    Text(verbatim: line)
                        .font(index == 0 || index == lines.count - 1 ? .footnote.weight(.semibold) : .footnote)
                        .foregroundStyle(isLoss ? Theme.error : Theme.textPrimary)
                }
            }
            .monospacedDigit()
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("building.sale")
            Label {
                Text(verbatim: session.language.text(
                    "The city takes it over: its people stay.", "賣掉的建物留給城市，居民與就業照舊。"
                ))
            } icon: {
                Image(systemName: "building.2")
            }
            .font(.footnote)
            .foregroundStyle(Theme.textSecondary)
        } else {
            Label {
                Text(verbatim: session.language.text(
                    "Tap one of your buildings to see what it would sell for.", "點選自己的建物，先看售價與損益。"
                ))
            } icon: {
                Image(systemName: "hand.tap")
            }
            .font(.footnote)
            .foregroundStyle(Theme.textSecondary)
        }
    }

    /// Decision 98: the zones, and clearing them, three a row; what the
    /// chosen one does, and how many cells are zoned.
    @ViewBuilder
    private var zoneOptions: some View {
        let choices: [Zone?] = Zone.allCases.map { $0 } + [nil]
        let session = session
        // A sendable closure, as the building kinds' (CRASHSWEEP-2).
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
            ForEach(choices, id: \.self) { @Sendable zone in
                ZoneChoiceButton(session: session, zone: zone)
            }
        }
        Label {
            Text(verbatim: session.zoningHelpText)
        } icon: {
            Image(systemName: "hand.draw")
        }
        .font(.footnote)
        .foregroundStyle(Theme.textSecondary)
        Text(verbatim: session.zonedCellsText)
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .accessibilityIdentifier("building.zoneCount")
        // Decision 139: what the city is short of.
        if let demand = session.cityDemandText {
            Text(verbatim: demand)
                .font(.footnote.weight(.semibold))
                .monospacedDigit()
                .accessibilityIdentifier("building.cityDemand")
        }
    }
}

/// One of ``BuildingControls``' building kinds: its picture, name and
/// starting cost (decisions 103, 122), chosen with a tap.
private struct BuildingKindButton: View {
    let session: GameSession
    let kind: PlacedBuildingKind
    let cardArtSize: Double

    var body: some View {
        let isActive = session.buildingKind == kind
        Button {
            session.buildingKind = kind
        } label: {
            VStack(spacing: 2) {
                // Decision 122, later: the kind's picture over its
                // name, as a building card.
                Image(kind.cardArt)
                    .resizable()
                    .scaledToFit()
                    .frame(width: cardArtSize, height: cardArtSize)
                    .accessibilityHidden(true)
                // GLASS-POLISH: a long English name ("Railway museum")
                // was cut to "Railway m…" in bold, and shrunk where it
                // fitted; one line at full size, else two, broken between
                // words. A Chinese name, with no space to break at, keeps
                // its one line, as before.
                let title = kind.title(in: session.language)
                let font = Font.subheadline.weight(isActive ? .bold : .medium)
                if title.contains(" ") {
                    ViewThatFits(in: .horizontal) {
                        Text(title)
                            .font(font)
                            .lineLimit(1)
                        Text(title)
                            .font(font)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.85)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text(title)
                        .font(font)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                // Decision 103: what each costs before its land.
                if let cost = session.buildingStartingCost(kind) {
                    Text(verbatim: cost.moneyText)
                        .font(.caption2)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 38)
        }
        .buttonStyle(ThemeSelectableButtonStyle(isActive: isActive))
        .accessibilityIdentifier("building.kind.\(kind.rawValue)")
        .accessibilityAddTraits(isActive ? .isSelected : [])
        // Decision 376: lesson 9's step points at the hotel.
        .tutorialTarget(kind == .hotel ? .hotelKind : nil)
    }
}

/// One of ``BuildingControls``' zones, or clearing them (decision 98).
private struct ZoneChoiceButton: View {
    let session: GameSession
    let zone: Zone?

    var body: some View {
        let isActive = session.zoningZone == zone
        Button {
            session.zoningZone = zone
        } label: {
            HStack(spacing: 4) {
                if let zone {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(Color(CityMap.zoneColor(zone)))
                        .frame(width: 10, height: 10)
                } else {
                    Image(systemName: "eraser")
                        .font(.caption.weight(.semibold))
                }
                Text(verbatim: zone?.title(in: session.language) ?? session.language.text("Clear", "清除"))
                    .font(.caption.weight(isActive ? .bold : .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
            }
            // And the style's 4 above and below.
            .frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(ThemeSelectableButtonStyle(isActive: isActive))
        .accessibilityIdentifier("building.zone.\(zone?.rawValue ?? "clear")")
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }
}

extension PlacedBuildingKind {
    /// The kind's glyph, the same on its button and on the map
    /// (decision 121).
    var mapGlyph: MapGlyph {
        switch self {
        case .house: .house
        case .shop: .shop
        case .office: .office
        case .wharf: .wharf
        case .marina: .marina
        case .departmentStore: .departmentStore
        case .hotel: .hotel
        case .amusementPark: .amusementPark
        case .park: .park
        case .temple: .temple
        case .school: .school
        case .hospital: .hospital
        case .nightMarket: .nightMarket
        case .railwayMuseum: .railwayMuseum
        case .morningMarket: .morningMarket
        case .officeTower: .officeTower
        case .leisureFarm: .leisureFarm
        case .theatre: .theatre
        case .sportsArena: .sportsArena
        }
    }

    /// The kind's picture on its building card (decision 122, later): a
    /// many-coloured illustration, where the map keeps ``mapGlyph``.
    var cardArt: String {
        switch self {
        case .house: "BuildingHouse"
        case .shop: "BuildingShop"
        case .office: "BuildingOffice"
        case .wharf: "BuildingWharf"
        case .marina: "BuildingMarina"
        case .departmentStore: "BuildingDepartmentStore"
        case .hotel: "BuildingHotel"
        case .amusementPark: "BuildingAmusementPark"
        case .park: "BuildingPark"
        case .temple: "BuildingTemple"
        case .school: "BuildingSchool"
        case .hospital: "BuildingHospital"
        case .nightMarket: "BuildingNightMarket"
        case .railwayMuseum: "BuildingRailwayMuseum"
        case .morningMarket: "BuildingMorningMarket"
        case .officeTower: "BuildingOfficeTower"
        case .leisureFarm: "BuildingLeisureFarm"
        case .theatre: "BuildingTheatre"
        case .sportsArena: "BuildingSportsArena"
        }
    }
}

/// Applies the train tool to the selected station, or, with the network
/// tool, builds, adds or removes what its taps picked. Shows the cost read
/// from the world's economy or GameCore's preview; GameCore decides whether
/// the action is allowed.
private struct ActionButton: View {
    let session: GameSession
    @Environment(GameScreenState.self) private var screen: GameScreenState?

    var body: some View {
        if let title {
            Button {
                act()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: session.tool == .bus && session.busMode == .ferries ? "ferry.fill" : session.tool.systemImage)
                        .font(.body.weight(.bold))
                    Text(title)
                        .font(.headline.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(ThemeProminentButtonStyle(isDestructive: isRemoval))
            .disabled(!isReady)
            .accessibilityHint(hint)
            .accessibilityIdentifier(TutorialTarget.actionButton.rawValue)
            .tutorialTarget(.actionButton)
        }
    }

    private var isRemoval: Bool {
        session.tool == .network && session.networkMode == .remove
    }

    private var isReady: Bool {
        if session.tool == .bus {
            if session.busMode == .ferries { return session.ferryPreview.map { $0.problem == nil } ?? false }
            guard session.busMode == .roads else { return session.busPreview?.canOpen ?? false }
            return session.roadRemoval?.canRemove ?? session.roadPreview?.canBuild ?? false
        }
        if session.tool == .building {
            if session.buildingMode == .sell { return session.salePreview != nil }
            return session.buildingPreview.map { $0.problem == nil } ?? false
        }
        // Decision 584: the train tool acts on a picked station only.
        if session.tool == .train { return session.trainActionIsReady }
        guard session.tool == .network else { return session.selectedPoint != nil }
        switch session.networkMode {
        case .build: return session.networkPreview != nil
        case .platform, .remove: return session.networkEdgePoint != nil
        case .passingLoop: return session.networkLoopPreview.map { $0.problem == nil } ?? false
        case .depot: return session.networkDepotPreview.map { $0.problem == nil } ?? false
        case .cableway: return session.cablewayPreview.map { $0.problem == nil } ?? false
        }
    }

    private func act() {
        if session.tool == .bus {
            if session.busMode == .ferries {
                _ = session.buildFerryRoute()
            } else if session.busMode == .roads {
                session.confirmRoad()
            } else {
                if session.confirmBusRoute(), screen?.map3DBuildReturn.waits == true {
                    session.selectTool(.select)
                }
            }
            return
        }
        if session.tool == .building {
            if session.buildingMode == .sell {
                session.confirmSale()
            } else {
                session.confirmBuilding()
            }
            return
        }
        guard session.tool == .network else {
            session.applyTool()
            return
        }
        switch session.networkMode {
        case .build: session.buildNetworkTrack()
        case .platform: session.addNetworkPlatform()
        case .remove: session.removeNetworkEdge()
        case .passingLoop: session.addPassingLoop()
        case .depot: session.addDepotYard()
        case .cableway: session.buildCableway()
        }
    }

    private var hint: String {
        guard !isReady else { return "" }
        switch session.tool {
        case .network: return String(localized: "Tap the map first.")
        case .building:
            if session.buildingMode == .sell { return session.language.text("Tap one of your buildings first.", "請先點選自己的建物。") }
            return String(localized: "Tap the map where it goes first.")
        case .bus:
            if session.busMode == .ferries {
                return session.language.text("Tap the shore for two piers or more.", "先在岸邊點兩個以上的碼頭。")
            }
            if session.busMode == .roads {
                return session.language.text("Drag across the map for a road, or tap one of yours.", "先在地圖上拖出路，或點自己鋪的路。")
            }
            return session.language.text("Tap a station or a road, then roads for the stops.", "先點車站或路面，再點路面放站牌。")
        case .select, .train: return String(localized: "Select a station on the map first.")
        }
    }

    fileprivate var title: String? {
        switch session.tool {
        case .select: return nil
        case .building:
            // Decision 95: a tap chooses the site, this builds there;
            // demolishing acts on the tap itself. Decision 130: a tap
            // chooses the building to sell, this sells it.
            switch session.buildingMode {
            case .build:
                guard let cost = session.buildingPreview?.cost, cost > .zero else { return String(localized: "Build") }
                return String(localized: "Build · \(cost.moneyText)")
            case .sell:
                guard let price = session.salePreview?.quote.price, price > .zero else { return session.language.text("Sell", "出售") }
                return session.language.text("Sell · \(price.moneyText)", "出售 · \(price.moneyText)")
            case .demolish, .zone:
                return nil
            }
        case .network:
            switch session.networkMode {
            case .build:
                guard let cost = session.networkPreview?.cost else { return String(localized: "Build Track") }
                return String(localized: "Build Track · \(cost.moneyText)")
            case .platform: return session.networkPlatformActionTitle
            case .remove: return String(localized: "Remove Track")
            case .passingLoop:
                // Decision 204: the loop and its signal station, for what.
                guard let cost = session.networkLoopPreview?.cost else { return session.language.text("Add Passing Loop", "加待避線") }
                return session.language.text("Add Passing Loop · \(cost.moneyText)", "加待避線 · \(cost.moneyText)")
            case .depot:
                // Decision 214: the sidings and the depot, for what.
                guard let cost = session.networkDepotPreview?.cost else { return session.language.text("Lay Depot Sidings", "鋪機廠停車線") }
                return session.language.text("Lay Depot Sidings · \(cost.moneyText)", "鋪機廠停車線 · \(cost.moneyText)")
            case .cableway:
                // Decision 574: the stations, the rope and its cabins, for what.
                guard let price = session.cablewayPreview?.price else { return session.language.text("Build Cable Car", "蓋纜車") }
                return session.language.text("Build Cable Car · \(price.moneyText)", "蓋纜車 · \(price.moneyText)")
            }
        case .bus:
            let language = session.language
            // Decision 585: the piers, the boats, for what; roads or not.
            if session.busMode == .ferries {
                guard session.allowsFerryMode else { return nil }
                guard let price = session.ferryPreview?.price else { return language.text("Open Ferry Route", "開渡輪航線") }
                return language.text("Open Ferry Route · \(price.moneyText)", "開渡輪航線 · \(price.moneyText)")
            }
            // Decision 428: none until the game has roads.
            guard session.world.roads != nil else { return nil }
            // Decision 400, 10i-5: the route drawn, or the edited one's stops.
            if session.busMode == .roads {
                if session.roadRemoval != nil { return language.text("Take Up Road", "拆掉這段路") }
                guard let price = session.roadPreview?.price, price > .zero else { return language.text("Build Road", "鋪路") }
                return language.text("Build Road · \(price.moneyText)", "鋪路 · \(price.moneyText)")
            }
            let what = session.busDraft.route == nil ? language.text("Open Bus Route", "開公車路線") : language.text("Save Bus Route", "儲存公車路線")
            guard let price = session.busPreview?.price, price > .zero else { return what }
            return "\(what) · \(price.moneyText)"
        case .train:
            // Placing and sending both act on the selected train.
            guard let train = session.selectedTrain else { return nil }
            // Decision 584: with no station picked, the button asks for one.
            guard session.trainActionIsReady else { return session.trainActionTitle }
            return train.position == nil ? String(localized: "Place \(train.name) Here") : String(localized: "Send \(train.name) Here")
        }
    }
}

/// The result of the last action, shown over the top of the map and
/// announced to VoiceOver, since focus stays on the button that caused it.
struct StatusBanner: View {
    let session: GameSession
    /// Whether this banner tells VoiceOver of a new message. The map's
    /// banner does; a panel's beside it shows the same message and stays
    /// quiet, so VoiceOver reads it once (decision 184, later).
    var announces = true
    @Environment(GameScreenState.self) private var screen: GameScreenState?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if let message = session.message {
                banner(for: message)
                    // Decision 253: in from the top, out faster.
                    .transition(.card(from: .top, reduceMotion: reduceMotion))
            }
        }
        // By the serial, not the message: the same text posted again (a
        // second save) is announced again and waits its own while.
        .onChange(of: session.messageSerial) {
            if announces, let message = session.message {
                AccessibilityNotification.Announcement(message.text).post()
            }
        }
        // Every message clears itself (``StatusMessage/autoDismissDelay``),
        // so none stays over the map or a panel's last row; a newer message
        // restarts the wait. While VoiceOver runs a problem stays until
        // dismissed, as before decision 106.
        .task(id: session.messageSerial) {
            let serial = session.messageSerial
            guard let message = session.message else { return }
            if message.kind == .failure, UIAccessibility.isVoiceOverRunning { return }
            try? await Task.sleep(for: message.autoDismissDelay)
            guard !Task.isCancelled else { return }
            session.dismissMessage(posted: serial)
        }
    }

    /// Decision 573: a button for each line `offer` names.
    private func depotChips(_ offer: DepotLinkOffer) -> some View {
        ForEach(offer.lines, id: \.self) { line in
            Button {
                session.linkDepot(offer.depot, to: line)
            } label: {
                Text(verbatim: session.depotOfferChip(line: line))
                    .font(.caption.weight(.bold))
                    .lineLimit(1)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Theme.chip, in: Capsule())
            }
            .buttonStyle(TouchTargetButtonStyle(size: BannerChip.size))
            .foregroundStyle(Theme.textPrimary)
            .accessibilityLabel(Text(verbatim: session.depotOfferTitle(line: line)))
            .accessibilityIdentifier("banner.depotLine")
        }
    }

    private func banner(for message: StatusMessage) -> some View {
        let isSuccess = message.kind == .success
        let kindName = isSuccess ? String(localized: "Done") : String(localized: "Problem")
        let tintColor = isSuccess ? Theme.success : Theme.warning
        // Read here: the animators' closures run off the main actor.
        let reduceMotion = self.reduceMotion
        // Decision 573: a new depot near several lines with none offers
        // each by name, in a row under the whole banner (the banner is
        // narrow between the tools and the side panel), 8 points apart,
        // so each is touched over 44 and no two touch areas meet. One
        // row, not a ViewThatFits (CRASH101: its rows would be built off
        // the main thread); a long name is cut short.
        // Decision 1946: 20 above that row, for the 10.5 its touch areas
        // reach up and the 9 the ✕'s reaches down.
        return VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: isSuccess ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(tintColor)
                    .accessibilityLabel(kindName)
                Text(message.text)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                // Decision 327: a train standing on no line that is in the way
                // is sold from here (Undo brings it back).
                if let id = message.sellableTrain, let train = session.world.train(id: id) {
                    Button {
                        session.sellTrain(id)
                    } label: {
                        Text(verbatim: session.language.text(
                            "Sell \(train.name) \(session.world.trainSaleQuote(id).moneyText)",
                            "出售 \(train.name) \(session.world.trainSaleQuote(id).moneyText)"
                        ))
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.chip, in: Capsule())
                    }
                    // About 24 points high, touched over 44: the message may
                    // go away before a finger finds a smaller one.
                    .buttonStyle(TouchTargetButtonStyle(size: BannerChip.size))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityIdentifier("banner.sellTrain")
                }
                // Decision 336: land not bought yet; this ends building and
                // starts choosing a tile.
                if session.offersMapExpansion(for: message.text) {
                    Button {
                        session.startChoosingMapTile()
                    } label: {
                        Text(verbatim: session.language.text("Expand Map", "擴建地圖"))
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Theme.chip, in: Capsule())
                    }
                    .buttonStyle(TouchTargetButtonStyle(size: BannerChip.size))
                    .foregroundStyle(Theme.textPrimary)
                    .accessibilityIdentifier("banner.expandMap")
                }
                Button {
                    session.dismissMessage()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .frame(width: 26, height: 26)
                        .background(Theme.panelBorder, in: Circle())
                }
                // 9 points round it, within the 10 before it and the
                // message's 14 after.
                .buttonStyle(TouchTargetButtonStyle(size: CGSize(width: 26, height: 26)))
                .foregroundStyle(Theme.textSecondary)
                .accessibilityLabel(Text(verbatim: session.language.text("Dismiss message", "關閉訊息")))
                .accessibilityIdentifier("banner.dismiss")
            }
            // Decision 584: the train in the way, to go and see it, in the
            // row under the message (as decision 573's depot chips): beside
            // it the long message was squeezed to a narrow column.
            if let id = message.goToTrain, session.world.train(id: id)?.position != nil {
                Button {
                    session.goToTrain(id)
                } label: {
                    Text(verbatim: session.goToTrainTitle(id))
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.chip, in: Capsule())
                }
                .buttonStyle(TouchTargetButtonStyle(size: BannerChip.size))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityIdentifier("banner.goToTrain")
            }
            // Decision 2303: too little cash for the cars asked for.
            if message.opensFinances, let screen, screen.panel != .economy {
                Button {
                    screen.panel = .economy
                } label: {
                    Text(verbatim: session.language.text("Open Finances", "前往財務"))
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Theme.chip, in: Capsule())
                }
                .buttonStyle(TouchTargetButtonStyle(size: BannerChip.size))
                .foregroundStyle(Theme.textPrimary)
                .accessibilityIdentifier("banner.finances")
            }
            if let offer = message.depotOffer {
                HStack(spacing: 8) { depotChips(offer) }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .glassBackground(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(tintColor.opacity(0.5), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        // The same message again, or a newer one, moves the banner rather
        // than stacking another (the reference's `notify()`). Decision 253:
        // good news bumps it a little; a refusal shakes it sideways
        // (``RefusalShake``); with Reduce Motion neither.
        .phaseAnimator([false, true], trigger: session.messageSerial) { banner, isBumped in
            banner.scaleEffect(isBumped && isSuccess && !reduceMotion ? 1.04 : 1)
        } animation: { _ in MotionRule.confirm.animation }
        .keyframeAnimator(initialValue: 0.0, trigger: session.messageSerial) { banner, progress in
            banner.offset(x: isSuccess || reduceMotion ? 0 : RefusalShake.offset(at: progress))
        } keyframes: { _ in
            MoveKeyframe(0.0)
            LinearKeyframe(1.0, duration: MotionRule.refuse.seconds)
        }
        .padding(10)
    }
}

extension BuildToolbarButton {
    /// Decision 509: zoning's grid, as the zoning layer's.
    var systemImage: String {
        self == .zoning ? "square.grid.3x3.fill" : tool.systemImage
    }

    func accessibilityName(in language: DisplayLanguage) -> String {
        self == .zoning ? language.text("Zoning tool", "分區工具") : tool.accessibilityName
    }
}

extension ConstructionTool {
    var systemImage: String {
        switch self {
        case .select: "hand.point.up.left"
        case .network: "point.topleft.down.curvedto.point.bottomright.up"
        case .train: "train.side.front.car"
        case .building: "building.2"
        case .bus: "bus.fill"
        }
    }

    var accessibilityName: String {
        switch self {
        case .select: String(localized: "Select tool")
        case .network: String(localized: "Track network tool")
        case .train: String(localized: "Train tool")
        case .building: String(localized: "Building tool")
        case .bus: String(localized: "Transit tool")
        }
    }
}


/// A line of text with an identity that follows its words, not its place
/// in the list (a repeat of the same words gets the next number).
private struct KeyedLine: Identifiable {
    let id: String
    let index: Int
    let text: String

    static func make(_ lines: [String]) -> [KeyedLine] {
        var seen: [String: Int] = [:]
        return lines.enumerated().map { index, text in
            let count = seen[text, default: 0]
            seen[text] = count + 1
            return KeyedLine(id: "\(count)#\(text)", index: index, text: text)
        }
    }
}
