import GameCore
import GamePresentation
import SwiftUI

/// Decision 303: the card a new line's ✓ raises before anything is bought.
/// Its name and colour, its length, time and stops, its first and last
/// train, and the trains at each time of day with how often they come;
/// what is still to buy and what it costs. Everything starts at what the
/// ✓ opened before (one train all day), so Confirm alone opens the line
/// as it did. The settings and the figures are the session's
/// (``GameSession/lineConfirmation``, ``GameSession/lineConfirmationPreview``);
/// this view only draws them.
struct LineConfirmationCard: View {
    let session: GameSession
    /// Called after Confirm opened the line.
    var opened: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    /// Decision 1944: the lines this card opened, each felt once.
    @State private var linesOpened = 0

    var body: some View {
        let language = session.language
        NavigationStack {
            Form {
                if let card = session.lineConfirmation {
                    let preview = session.lineConfirmationPreview
                    nameSection(card, preview: preview, in: language)
                    // Decision 376: a line between freight yards may carry
                    // freight, set before its trains are bought.
                    if session.lineConfirmationOffersFreight {
                        freightSection(card, in: language)
                    }
                    hoursSection(card, preview: preview, in: language)
                    if let preview {
                        trainsSection(preview, in: language)
                    }
                    if preview == nil {
                        Text(verbatim: language.text(
                            "This line can't run as set. Go back and change the stops or the track.",
                            "這條路線照這樣開不了。請返回改停靠站或軌道。"
                        ))
                        .font(.footnote)
                        .foregroundStyle(Theme.warning)
                    }
                }
            }
            // Always in sight, under the list however far it is scrolled
            // (a row below the fold is not loaded): what it costs, and Open Line.
            .safeAreaInset(edge: .bottom) {
                purchaseBar(session.lineConfirmationPreview, in: language)
            }
            // Decision 643: this card covers the tutorial's own, so it
            // shows the step it is at.
            .safeAreaInset(edge: .top) {
                if let tutorial = session.tutorialStepInLineCard {
                    TutorialStepNote(session: session, tutorial: tutorial)
                }
            }
            .navigationTitle(Text(verbatim: language.text("New line", "新路線")))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        session.cancelLineConfirmation()
                    } label: {
                        Text(verbatim: language.text("Back", "返回"))
                    }
                    .accessibilityIdentifier("line.confirm.back")
                }
            }
        }
        // Decision 1944: the only answer the opening gives by touch: no cue
        // of a drawn line's opening taps the phone (``GameAudio``).
        .sensoryFeedback(.success, trigger: linesOpened)
    }

    // MARK: - Sections

    private func nameSection(_ card: LineConfirmation, preview: LineConfirmationPreview?, in language: DisplayLanguage) -> some View {
        Section {
            TextField(
                language.text("Line name", "路線名稱"),
                text: Binding(
                    get: { session.lineConfirmation?.name ?? "" },
                    set: { name in session.updateLineConfirmation { var card = $0; card.name = name; return card } }
                )
            )
            .accessibilityIdentifier("line.confirm.name")
            colorRow(card, in: language)
            if let preview {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: preview.figures)
                        .monospacedDigit()
                    Text(verbatim: preview.direction)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                .font(.subheadline)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("line.confirm.figures")
            }
        }
    }

    private func freightSection(_ card: LineConfirmation, in language: DisplayLanguage) -> some View {
        Section {
            Toggle(isOn: Binding(
                get: { session.lineConfirmation?.isFreight ?? false },
                set: { freight in session.updateLineConfirmation { var card = $0; card.isFreight = freight; return card } }
            )) {
                Text(verbatim: language.text("Freight line", "貨運路線"))
            }
            .accessibilityIdentifier("line.confirm.freight")
        } footer: {
            Text(verbatim: language.text(
                "Nobody rides a freight line: its trains load and unload goods at the stations with a freight yard.",
                "貨運路線不載客：列車只在有貨運場的車站裝卸貨物。"
            ))
        }
    }

    /// The colour-blind-friendly colours (#567), and Automatic first.
    private func colorRow(_ card: LineConfirmation, in language: DisplayLanguage) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                swatch(nil, chosen: card.color == nil, in: language)
                ForEach(LineConfirmation.colors, id: \.self) { color in
                    swatch(color, chosen: card.color == color, in: language)
                }
            }
            .padding(.vertical, 4)
        }
        .accessibilityIdentifier("line.confirm.colors")
    }

    private func swatch(_ color: LineColor?, chosen: Bool, in language: DisplayLanguage) -> some View {
        Button {
            session.updateLineConfirmation { var card = $0; card.color = color; return card }
        } label: {
            ZStack {
                // Decision 2452: the automatic one in the colour the line
                // will open in, not grey.
                let automatic = color == nil ? session.automaticLineConfirmationColor(palette: .current) : nil
                Circle()
                    .fill((color ?? automatic).map(Palette.color) ?? Theme.textSecondary.opacity(0.25))
                if let automatic {
                    Text(verbatim: language.text("A", "自"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(LineBadge.wantsDarkMark(on: automatic.rgb) ? Palette.rgb(0x262C57) : .white)
                }
                if chosen {
                    Circle()
                        .strokeBorder(Theme.textPrimary, lineWidth: 3)
                }
            }
            .frame(width: 32, height: 32)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(verbatim: swatchName(color, in: language)))
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }

    /// A colour's name; the automatic one's with the colour it is now.
    private func swatchName(_ color: LineColor?, in language: DisplayLanguage) -> String {
        if let color { return color.nameText(in: language) }
        let name = language.text("Automatic colour", "自動顏色")
        guard let automatic = session.automaticLineConfirmationColor(palette: .current) else { return name }
        return name + language.text(", ", "，") + automatic.nameText(in: language)
    }

    private func hoursSection(_ card: LineConfirmation, preview: LineConfirmationPreview?, in language: DisplayLanguage) -> some View {
        Section {
            clockRow(
                title: language.text("First train", "首班車"),
                time: preview?.firstTrain ?? "",
                id: "line.confirm.first",
                canMove: { card.canMoveOpen(by: $0) },
                move: { minutes in session.updateLineConfirmation { $0.movingOpen(by: minutes) } }
            )
            clockRow(
                title: language.text("Last train", "末班車"),
                time: preview?.lastTrain ?? "",
                id: "line.confirm.last",
                canMove: { card.canMoveClose(by: $0) },
                move: { minutes in session.updateLineConfirmation { $0.movingClose(by: minutes) } }
            )
        } header: {
            Text(verbatim: language.text("Hours", "營運時間"))
        }
    }

    /// One clock time, 10 minutes back or on with the stepper, whose button
    /// is off where the time can go no further (decision 1944).
    private func clockRow(title: String, time: String, id: String, canMove: (Int) -> Bool, move: @escaping (Int) -> Void) -> some View {
        let step = LineConfirmation.minuteStep
        return Stepper(
            onIncrement: canMove(step) ? { move(step) } : nil,
            onDecrement: canMove(-step) ? { move(-step) } : nil
        ) {
            titleAndFigure {
                Text(verbatim: title)
            } figure: {
                Text(verbatim: time)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityIdentifier(id)
    }

    /// Decision 1944: a stepper's name and its figure at the row's two ends;
    /// at the accessibility sizes the figure goes under the name, as the two
    /// cut each other short beside the stepper.
    @ViewBuilder
    private func titleAndFigure(@ViewBuilder title: () -> some View, @ViewBuilder figure: () -> some View) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 2) {
                title()
                figure()
            }
        } else {
            HStack {
                title()
                Spacer()
                figure()
            }
        }
    }

    private func trainsSection(_ preview: LineConfirmationPreview, in language: DisplayLanguage) -> some View {
        Section {
            ForEach(preview.rows, id: \.period) { row in
                // Decision 1944: a button that would change nothing is off.
                Stepper(
                    onIncrement: preview.canAddTrain(to: row) ? { set(row, to: row.trains + 1) } : nil,
                    onDecrement: preview.canRemoveTrain(from: row) ? { set(row, to: row.trains - 1) } : nil
                ) {
                    VStack(alignment: .leading, spacing: 1) {
                        titleAndFigure {
                            Text(verbatim: row.period.title(in: language))
                        } figure: {
                            Text(verbatim: language.text(row.trains == 1 ? "1 train" : "\(row.trains) trains", "\(row.trains) 列"))
                                .monospacedDigit()
                        }
                        .font(.subheadline)
                        Text(verbatim: row.hours + " · " + row.headwayText(in: language))
                            .font(.caption)
                            .foregroundStyle(Theme.textSecondary)
                            .monospacedDigit()
                    }
                }
                .accessibilityIdentifier("line.confirm.trains.\(row.period.rawValue)")
            }
        } header: {
            Text(verbatim: language.text("Trains", "列車"))
        } footer: {
            if let limit = preview.trackLimit {
                Text(verbatim: limit)
                    .accessibilityIdentifier("line.confirm.limit")
            } else {
                Text(verbatim: language.text(
                    "The morning and evening peaks run the same trains.",
                    "早晚尖峰跑一樣多的列車。"
                ))
            }
        }
    }

    private func set(_ row: LineConfirmation.Row, to trains: Int) {
        session.updateLineConfirmation { $0.setting(row.period.level, to: trains) }
    }

    private func purchaseBar(_ preview: LineConfirmationPreview?, in language: DisplayLanguage) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            if let preview {
                Text(verbatim: preview.purchaseText(in: language))
                    .font(.subheadline.monospacedDigit())
                    .accessibilityIdentifier("line.confirm.purchase")
                if let shortfall = preview.shortfall {
                    Text(verbatim: shortfall)
                        .font(.footnote)
                        .foregroundStyle(Theme.warning)
                        .accessibilityIdentifier("line.confirm.shortfall")
                }
            }
            Button {
                session.confirmLine()
                if session.lineConfirmation == nil {
                    linesOpened += 1
                    opened()
                }
            } label: {
                Text(verbatim: language.text("Open Line", "開通路線"))
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            // Decision 110: the card's main action, as the theme draws one.
            .buttonStyle(ThemeProminentButtonStyle())
            .disabled(preview == nil || preview?.shortfall != nil)
            .accessibilityIdentifier("line.confirm.done")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.panel)
        .overlay(alignment: .top) {
            Rectangle().fill(Theme.panelBorder).frame(height: 1)
        }
    }
}
