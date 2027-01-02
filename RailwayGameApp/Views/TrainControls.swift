import GameCore
import GamePresentation
import SwiftUI

/// The train tool's options: which train, where GameCore has it, the path
/// it has left and the station it is stopped at, the run it follows and
/// its performance (Stage C3), its own timetable (Stage C2), its km/h speed, and
/// the train commands that need no station.
///
/// Everything shown is read from `session.world` each time the view is
/// drawn, and every control calls a `GameSession` method that applies one
/// `GameWorld` command, so the view keeps no train state of its own. Trains
/// move only when the game loop advances the world (the HUD's speed
/// controls).
struct TrainControls: View {
    @Bindable var session: GameSession
    @Environment(GameScreenState.self) private var screen
    /// The train whose sale is being confirmed (decision 327).
    @State private var sellingTrain: Train?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if let train = session.selectedTrain {
                status(of: train)
                // TRAIN-IDENTITY: one name for the train, the one the 3D
                // map draws it as, with its model; how it runs and what
                // its cars carry are figures under it.
                // Stage C3: how it runs between calls (Stage W2c), on the
                // same row as the picture, under the name (owner,
                // 2026-11-24: one block, the figures on one line).
                identity(of: train)
                // Decision 1946: three rows of text, each touched over 44
                // points and laid one against the next.
                VStack(alignment: .leading, spacing: 0) {
                    // Stage C2: its own timetable. Decision 196, later
                    // (2026-10-16): shown whether or not the lines panel's
                    // Advanced is on; a row saying where to turn it on would
                    // take the same room and one more trip.
                    Button {
                        screen.panel = .timetable
                    } label: {
                        Label(session.world.timetableSummary(of: train.id, in: session.language) ?? String(localized: "Timetable"), systemImage: "calendar.badge.clock")
                            .font(.footnote)
                            .monospacedDigit()
                            .touchSized()
                    }
                    .accessibilityHint(Text(verbatim: session.language.text("Shows the train's own timetable: its stops, times and whether it repeats.", "顯示列車自己的時刻表：停靠站、時刻與是否重複。")))
                    .accessibilityIdentifier("train.timetable")
                    // Decision 327: a train on no line is sold from here too,
                    // taken off the track first.
                    if session.world.canSellTrainWhereItStands(train.id) {
                        Button(role: .destructive) {
                            sellingTrain = train
                        } label: {
                            Label {
                                Text(verbatim: session.language.text(
                                    "Sell \(session.world.trainSaleQuote(train.id).moneyText)",
                                    "出售 \(session.world.trainSaleQuote(train.id).moneyText)"
                                ))
                            } icon: {
                                Image(systemName: "dollarsign.circle")
                            }
                            .font(.footnote)
                            .touchSized()
                        }
                        .accessibilityIdentifier("train.sell")
                        .confirmationDialog(
                            Text(verbatim: sellingTrain.map { session.language.text("Sell \($0.name)?", "出售 \($0.name)？") } ?? ""),
                            isPresented: Binding(get: { sellingTrain != nil }, set: { if !$0 { sellingTrain = nil } }),
                            titleVisibility: .visible,
                            presenting: sellingTrain
                        ) { selling in
                            Button(role: .destructive) {
                                session.sellTrain(selling.id)
                            } label: {
                                Text(verbatim: session.language.text(
                                    "Sell for \(session.world.trainSaleQuote(selling.id).moneyText)",
                                    "以 \(session.world.trainSaleQuote(selling.id).moneyText) 出售"
                                ))
                            }
                        } message: { selling in
                            Text(verbatim: selling.position == nil
                                ? session.language.text(
                                    "Brings \(session.world.trainSaleQuote(selling.id).moneyText).",
                                    "可取回 \(session.world.trainSaleQuote(selling.id).moneyText)。"
                                )
                                : session.language.text(
                                    "Takes it off the track and brings \(session.world.trainSaleQuote(selling.id).moneyText).",
                                    "會先把它移出軌道，可取回 \(session.world.trainSaleQuote(selling.id).moneyText)。"
                                ))
                        }
                    }
                    // Item 2: the type of its cars, as the reference's
                    // `TRAIN_TYPES` (what a car carries, and its doors).
                    // Decision 915: chosen in the train types over the
                    // whole screen, in place of a 23-row menu. Decision
                    // 960: on the track too, changed when it waits for its
                    // next trip.
                    TrainTypeButton(session: session, train: train.id, type: train.type)
                    // Decision 2303: and how many it has, on the track too.
                    // Off it, its cars stand over the Place button.
                    if train.position != nil {
                        TrainCarsButton(session: session, train: train)
                            .id(train.id)
                    }
                }
                if train.position == nil {
                    // Decision 588: the cars and the platform stand over
                    // the Place button, in the card's foot, which stays in
                    // view (``TrainPlacementChoices``).
                    headingPicker
                } else {
                    HStack {
                        VStack(alignment: .leading, spacing: 0) {
                            Label(session.world.trainSpeedText(of: train.id), systemImage: "speedometer")
                                .monospacedDigit()
                                .accessibilityIdentifier("train.speed")
                            // Decision 217.
                            if let curve = session.world.curveLimit(of: train.id) {
                                Text(verbatim: curve.text(in: session.language))
                                    .font(.caption)
                                    .foregroundStyle(Theme.textSecondary)
                                    .monospacedDigit()
                            }
                        }
                        Spacer()
                        Button {
                            if train.movement.rate > 0 { session.holdSelectedTrain() }
                            else { session.resumeSelectedTrain() }
                        } label: {
                            Label(
                                train.movement.rate > 0
                                    ? session.language.text("Hold train", "暫停列車")
                                    : session.language.text("Resume train", "恢復列車"),
                                systemImage: train.movement.rate > 0 ? "pause.fill" : "play.fill"
                            )
                            .touchSized()
                        }
                        .accessibilityIdentifier("train.motion")
                    }
                    commands
                }
                if let freight = FreightTonnageShuntingAdvisor.Selection(world: session.world, train: train.id) {
                    FreightTonnageShuntingCard(session: session, selection: freight, revision: session.commandRevision)
                        .id(train.id)
                }
            } else {
                Text("No train yet. Buy one, then select a station to place it.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    /// The selected train, a menu to choose another, and the buy button,
    /// all drawn 44 points high (decision 1946).
    private var header: some View {
        HStack(spacing: 8) {
            if let train = session.selectedTrain {
                // TestFlight 54.1: built from the trains' names alone, so
                // the ticks of a running game leave it alone while it is
                // open (it scrolled back and showed two layers of text).
                TrainPickerMenu(session: session, choices: session.trainMenuChoices, selectedName: train.name)
                    .equatable()
                    // Author's report, 2026-10-14: the buy button took the
                    // row and left the name a bare "…". The name comes
                    // first; the buy button falls back to its plus.
                    .layoutPriority(1)
            }

            Button {
                screen.panel = .fleet
            } label: {
                // 2026-10-16: with its name, not the icon alone.
                Label {
                    Text(verbatim: session.language.text("Fleet", "車隊總覽"))
                        .lineLimit(1)
                        .fixedSize()
                } icon: {
                    Image(systemName: "list.bullet.rectangle.portrait")
                }
                .labelStyle(.titleAndIcon)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(minHeight: 44)
                .background(Theme.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Theme.panelBorder, lineWidth: 1)
                )
            }
            .accessibilityLabel(Text(verbatim: session.language.text("Fleet Overview", "車隊總覽")))
            .accessibilityIdentifier("train.fleetOverview")

            Spacer(minLength: 4)

            Button {
                session.purchaseTrain()
            } label: {
                // Decision 196: on one line; where the price does not fit
                // (a phone held on its side) the plus alone, named by the
                // accessibility label below.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 4) {
                        Image(systemName: "plus")
                            .font(.caption.weight(.bold))
                        Text("Buy · \(session.world.chargedCosts.train.moneyText)")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                    }
                    .fixedSize()
                    Image(systemName: "plus")
                        .font(.subheadline.weight(.bold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .frame(minHeight: 44)
            }
            .buttonStyle(ThemeProminentButtonStyle())
            .accessibilityLabel(Text(verbatim: session.language.text("Buy a train for \(session.world.chargedCosts.train.moneyText)", "花 \(session.world.chargedCosts.train.moneyText) 購買列車")))
            // The step that asks for it keeps the card off it.
            .tutorialTarget(.buyTrain)
        }
    }

    /// TRAIN-IDENTITY: the train's one name and its 3D model small.
    private func identity(of train: Train) -> some View {
        let name = train.identityName(in: session.language)
        return HStack(alignment: .center, spacing: 10) {
            TrainPortraitView(key: TrainPortrait.key(type: train.type, performance: train.performance), cars: 2, stripe: Theme.primary)
                .frame(width: 84, height: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: name)
                    .font(.subheadline.weight(.bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(Text(verbatim: name))
                    .accessibilityIdentifier("train.identity")
                // Decision 962: how it runs is its model's, not a choice.
                Text(verbatim: train.performance.figuresText(in: session.language))
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(Theme.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityIdentifier("train.performance")
                if train.hasCustomPerformance {
                    customPerformance(of: train)
                }
            }
        }
    }

    /// Decision 962: a train a save gave another performance than its
    /// model's says so, with a button back to its model's.
    private func customPerformance(of train: Train) -> some View {
        HStack(spacing: 8) {
            Text(verbatim: session.language.text("Custom performance", "自訂性能"))
                .font(.caption.weight(.bold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Theme.chip, in: Capsule())
                .foregroundStyle(Theme.textPrimary)
            Button {
                session.restoreTrainFactoryPerformance(train.id)
            } label: {
                Text(verbatim: session.language.text("Restore factory", "改回原廠"))
                    .font(.caption.weight(.bold))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .disabled(train.execution != nil)
            .accessibilityIdentifier("train.restoreFactory")
        }
    }

    /// Where the train is, the path it has left and the station it is
    /// stopped at, exactly as GameCore records or derives them.
    private func status(of train: Train) -> some View {
        let language = session.language
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                // Author's report, 2026-10-14: the nearest station, not
                // the track number and offset in units.
                Text(verbatim: "\(session.world.trainWhereText(of: train.id, in: language) ?? train.positionText(in: language)) · \(train.carsText(in: language))")
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)

                Spacer()

                if train.position != nil {
                    Button {
                        session.toggleFollowTrain()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: session.isFollowing(train.id) ? "location.fill" : "location")
                                .font(.caption2.weight(.bold))
                            Text(verbatim: session.isFollowing(train.id) ? language.text("Following", "跟隨中") : language.text("Follow", "跟隨"))
                                .font(.caption2.weight(.bold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(session.isFollowing(train.id) ? Theme.primary.opacity(0.14) : Theme.chip)
                        .foregroundStyle(session.isFollowing(train.id) ? Theme.primaryOnTint : Theme.textPrimary)
                        .clipShape(Capsule())
                    }
                    // 12 points above and below it: within the card's 8 and
                    // the 8 under the header, and beside the text's lines.
                    .buttonStyle(TouchTargetButtonStyle(size: CGSize(width: 44, height: 21)))
                    .accessibilityIdentifier("train.follow")
                }
            }
            // Decision 536: on a real line bought, what the train is.
            if let stock = session.world.boughtStockText(of: train.id, in: language) {
                Label(stock, systemImage: "tram.fill")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("train.stock")
            }

            if train.position != nil {
                Text(session.trainPathStatusText(of: train.id))
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
                if let stop = session.world.stationStopText(of: train.id, in: language) {
                    Text(stop)
                        .font(.footnote.weight(.semibold))
                }
                if let loadInfo = session.world.trainLoadInfo(of: train.id) {
                    TrainLoadBar(load: loadInfo, language: language, cars: train.cars)
                        .padding(.top, 2)
                }
            }
            // Decision 214: in its depot, or on its way out or in.
            if let depot = session.world.depotState(of: train.id) {
                DepotBadge(depot, language: language)
                    .accessibilityIdentifier("train.depot")
            }
            if let service = session.world.trainServiceStatus(of: train.id, in: language) {
                serviceStatus(service)
            }
            // Stage W2c: the running curve it follows to the next call.
            if let run = session.world.trainRunText(of: train.id, in: language) {
                Label(run, systemImage: "speedometer")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
            }
            // Under traffic control: which train holds the route it waits for.
            if let wait = session.routeWaitText(of: train.id) {
                Label(wait, systemImage: "hourglass")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.warning)
            }
            // Decision 755: stopping, this once, outside its leg's list.
            if let off = session.world.offListPlatformText(of: train.id, in: language) {
                Label(off, systemImage: "arrow.triangle.branch")
                    .font(.footnote)
                    .foregroundStyle(Theme.warning)
                    .accessibilityIdentifier("train.offListPlatform")
            }
            // TestFlight 60.1: a line set to run fewer trains than it has
            // leaves this one waiting; one tap runs them all.
            if case .serviceFull? = session.world.lineDispatchHold(of: train.id),
               let unused = session.world.lineUnusedTrains(ofTrain: train.id) {
                Button {
                    session.runAllAssignedTrains(ofTrain: train.id)
                } label: {
                    Label(
                        session.language.text("Run \(unused.target) trains", "加開到 \(unused.target) 列"),
                        systemImage: "plus.circle"
                    )
                    .font(.footnote.weight(.semibold))
                    .borderedTouchSized()
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("train.runAllAssigned")
            }
            // Decision 196: what to do with a train that stands still.
            if let next = session.world.trainNextStepText(of: train.id, in: language) {
                Label(next, systemImage: "arrow.forward.circle")
                    .font(.footnote)
                    .foregroundStyle(Theme.primary)
                    .accessibilityIdentifier("train.nextStep")
            }
        }
        .themeCard(padding: 8, cornerRadius: 10)
        .accessibilityElement(children: .combine)
    }

    /// The line or timetable the train runs, where it is in it, whether it
    /// is early or late and, at a stop, where its dwell has got to, derived
    /// from its service's times and the clock.
    private func serviceStatus(_ service: TrainServiceStatus) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if let name = service.serviceName {
                Label(name, systemImage: "point.3.connected.trianglepath.dotted")
                    .font(.footnote.weight(.semibold))
            }
            HStack(spacing: 6) {
                Text(service.stopText)
                if let punctuality = service.punctuality {
                    Text(punctuality.text(in: session.language))
                        .fontWeight(.semibold)
                        .foregroundStyle(punctuality == .onTime ? Theme.success : Theme.warning)
                }
            }
            .font(.footnote)
            .monospacedDigit()
            // Stage W2b: doors and boarding while it waits at a stop.
            if let dwell = service.dwell {
                Label(dwell.text(in: session.language), systemImage: "door.sliding.left.hand.open")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    /// The heading an unplaced train will get when it is placed.
    private var headingPicker: some View {
        HStack(spacing: 6) {
            Text("Faces")
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
            ForEach(CompassHeading.allCases, id: \.self) { heading in
                let isActive = session.placementHeading == heading
                Button {
                    session.setPlacementHeading(heading)
                } label: {
                    Text(heading.abbreviation(in: session.language))
                        .font(.subheadline.weight(.bold))
                        // And the style's 4 above and below.
                        .frame(width: 44, height: 36)
                }
                .buttonStyle(ThemeSelectableButtonStyle(isActive: isActive))
                .accessibilityLabel(Text(verbatim: session.language.text("Face \(heading.name(in: session.language))", "面向\(heading.name(in: session.language))")))
                .accessibilityAddTraits(isActive ? .isSelected : [])
            }
        }
    }

    private var commands: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                commandButtons
            }
            lineMenu
        }
        .buttonStyle(.bordered)
    }

    /// Decision 196: a train on the track without a line or a service of
    /// its own is given a line here, not only from the Lines panel.
    @ViewBuilder
    private var lineMenu: some View {
        if let train = session.selectedTrain, session.offersLineMenu(for: train.id) {
            LineAssignMenu(session: session, train: train.id, choices: session.lineMenuChoices, language: session.language)
                .equatable()
        }
    }

    @ViewBuilder
    private var commandButtons: some View {
        Button {
            session.reverseSelectedTrain()
        } label: {
            Label("Reverse", systemImage: "arrow.uturn.backward")
                .font(.subheadline)
                .borderedTouchSized()
        }
        Button {
            session.unplaceSelectedTrain()
        } label: {
            Label("Take Off", systemImage: "xmark.circle")
                .font(.subheadline)
                .borderedTouchSized()
        }
        .accessibilityLabel(Text(verbatim: session.language.text("Take the train off the track", "把列車移出軌道")))
        serviceCommand
    }

    /// Takes a line's train off its line, or starts or stops a train's own
    /// timetable. GameCore decides whether the command is allowed.
    @ViewBuilder
    private var serviceCommand: some View {
        if let train = session.selectedTrain {
            if session.world.assignedLine(of: train.id) != nil {
                Button {
                    session.unassignSelectedTrain()
                } label: {
                    Label("Off Line", systemImage: "minus.circle")
                        .font(.subheadline)
                        .borderedTouchSized()
                }
                .accessibilityLabel(Text(verbatim: session.language.text("Take the train off its line", "把列車移出路線")))
            } else if train.execution != nil {
                Button {
                    session.stopSelectedTrainService()
                } label: {
                    Label("Stop", systemImage: "stop.circle")
                        .font(.subheadline)
                        .borderedTouchSized()
                }
                .accessibilityLabel(Text(verbatim: session.language.text("Stop the train's timetable", "停止列車的時刻表")))
            } else if !train.timetable.isEmpty {
                Button {
                    session.startSelectedTrainService()
                } label: {
                    Label("Run", systemImage: "play.circle")
                        .font(.subheadline)
                        .borderedTouchSized()
                }
                .accessibilityLabel(Text(verbatim: session.language.text("Run the train's timetable", "讓列車依時刻表運行")))
            }
        }
    }
}

/// Decision 1629. Keep the route search off the main actor and leave
/// the existing controls above the read-only assessment.
private struct FreightTonnageShuntingCard: View {
    let session: GameSession
    let selection: FreightTonnageShuntingAdvisor.Selection
    let revision: Int
    @State private var advice: FreightTonnageShuntingAdvisor?
    @State private var unavailable = false

    var body: some View {
        let language = session.language
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: FreightTonnageShuntingAdvisor.title(in: language))
                .font(.subheadline.bold())
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let advice {
                Text(verbatim: advice.traction(in: language))
                    .bold()
                    .foregroundStyle(advice.needsAction ? Theme.warning : Theme.success)
                    .accessibilityIdentifier("train.freightTonnage.traction")
                Text(verbatim: advice.tonnage(in: language))
                Text(verbatim: advice.summary(in: language))
                Divider()
                Text(verbatim: advice.shunting(in: language))
                    .bold()
                    .foregroundStyle(advice.sidingWarning ? Theme.warning : Theme.textPrimary)
                    .accessibilityIdentifier("train.freightTonnage.shunting")
                if let details = advice.sidingDetails(in: language) {
                    Text(verbatim: details)
                }
                Text(verbatim: advice.note(in: language))
                    .font(.caption)
            } else if unavailable {
                Text(verbatim: FreightTonnageShuntingAdvisor.unavailable(in: language))
            } else {
                ProgressView()
            }
        }
        .font(.footnote)
        .monospacedDigit()
        .foregroundStyle(Theme.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .themeCard(padding: 8, cornerRadius: 10)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("train.freightTonnage")
        .task(id: StableKey(selection, revision)) {
            let world = session.world
            let estimate = await FreightTonnageShuntingAdvisor.snapshot(world: world, selection: selection)
            guard !Task.isCancelled else { return }
            advice = estimate
            unavailable = estimate == nil
        }
    }
}

/// The menu that chooses the train to control, labelled with the selected
/// one. An equatable view of the trains' names: the game loop replaces the
/// world every tick, and an open native menu drawn again is rebuilt, back
/// to its top and with its rows cross-faded (TestFlight 54.1).
private struct TrainPickerMenu: View, Equatable {
    let session: GameSession
    let choices: [MenuChoice<TrainID>]
    let selectedName: String

    nonisolated static func == (lhs: TrainPickerMenu, rhs: TrainPickerMenu) -> Bool {
        lhs.session === rhs.session && lhs.choices == rhs.choices && lhs.selectedName == rhs.selectedName
    }

    var body: some View {
        Menu {
            ForEach(choices) { candidate in
                Button(candidate.title) {
                    session.selectTrain(candidate.id)
                }
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "train.side.front.car")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Theme.primary)
                Text(selectedName)
                    .font(.subheadline.weight(.bold))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .background(Theme.chip, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Theme.panelBorder, lineWidth: 1)
            )
        }
        .accessibilityLabel(Text(verbatim: session.language.text("Train: \(selectedName)", "列車：\(selectedName)")))
        .accessibilityHint(Text(verbatim: session.language.text("Chooses the train to control.", "選擇要操作的列車。")))
        .accessibilityIdentifier("train.picker")
    }
}

/// The lines to give the selected train (decision 196), as the Lines
/// panel's own assign menu does. Equatable on the lines' names, as
/// ``TrainPickerMenu``.
private struct LineAssignMenu: View, Equatable {
    let session: GameSession
    let train: TrainID
    let choices: [MenuChoice<LineID>]
    let language: DisplayLanguage

    nonisolated static func == (lhs: LineAssignMenu, rhs: LineAssignMenu) -> Bool {
        lhs.session === rhs.session && lhs.train == rhs.train && lhs.choices == rhs.choices && lhs.language == rhs.language
    }

    var body: some View {
        Menu {
            ForEach(choices) { line in
                Button(line.title) {
                    session.assignTrain(train, toLine: line.id)
                }
            }
        } label: {
            Label {
                Text(verbatim: language.text("Assign to a Line", "配屬路線"))
            } icon: {
                Image(systemName: "point.3.connected.trianglepath.dotted")
            }
            .font(.subheadline)
            .borderedTouchSized()
        }
        .accessibilityIdentifier("train.assignLine")
    }
}

/// The type of a train's cars (the reference's `TRAIN_TYPES`): its name,
/// what a car carries and its doors; touched, the train types over the
/// whole screen (decision 915, ``RollingStockCatalogView``), whose choice
/// applies one `GameWorld` command through the session. In a scenario's
/// era (decision 153) the catalog lists only the era's types.
private struct TrainTypeButton: View {
    let session: GameSession
    let train: TrainID
    let type: TrainType?
    @State private var showsCatalog = false

    var body: some View {
        let language = session.language
        Button {
            showsCatalog = true
        } label: {
            // TRAIN-IDENTITY: what its cars carry, said to be the cars';
            // the train's name is the card's (``TrainControls``).
            Label {
                Text(verbatim: Train.carsFigureText(type, in: language))
            } icon: {
                Image(systemName: "tram")
            }
            .font(.footnote)
            .monospacedDigit()
            .touchSized()
        }
        .accessibilityIdentifier("train.type")
        .accessibilityLabel(Text(verbatim: Train.typeText(type, in: language)))
        .accessibilityHint(Text(verbatim: language.text(
            "Opens the train types to choose the type of its cars: how many passengers each carries and how many doors it has.",
            "打開車種型錄選擇車種：每節載客數與車門數。"
        )))
        .fullScreenCover(isPresented: $showsCatalog) {
            RollingStockCatalogView(session: session, train: train)
                .coversTheMap(session)
        }
    }
}

/// Decision 2303: how many cars a train on the track has, and, unfolded,
/// changing it where the train stands.
private struct TrainCarsButton: View {
    let session: GameSession
    let train: Train
    @State private var isOpen = false

    var body: some View {
        let language = session.language
        VStack(alignment: .leading, spacing: 0) {
            Button {
                isOpen.toggle()
            } label: {
                Label {
                    Text(verbatim: language.text("Cars: \(train.cars) (change)", "編組：\(train.cars) 節（調整車廂數）"))
                } icon: {
                    Image(systemName: isOpen ? "chevron.down" : "plusminus")
                }
                .font(.footnote)
                .monospacedDigit()
                .touchSized()
            }
            .accessibilityAddTraits(isOpen ? .isSelected : [])
            .accessibilityIdentifier("train.consist")
            if isOpen {
                TrainCarsEditor(session: session, scope: .train(train.id), identifier: "train.consist")
            }
        }
    }
}

/// Decision 2303: how many cars a line's trains, or one train, have, with −
/// and + beside it; once another number is chosen, what it makes of them,
/// what it costs and the button that does it, which asks again in its place
/// for a costly one (``TrainCarsConfirmation``).
struct TrainCarsEditor: View {
    let session: GameSession
    let scope: TrainCarsPlan.Scope
    /// The start of its controls' identifiers.
    let identifier: String
    /// The cars asked for; `nil` while the player has asked for none.
    @State private var target: Int?
    @State private var confirmation = TrainCarsConfirmation()

    var body: some View {
        let language = session.language
        if let plan = session.world.trainCarsPlan(for: scope, to: target) {
            VStack(alignment: .leading, spacing: 4) {
                TrainCarsStepper(plan: plan, language: language, isChosen: target != nil, identifier: identifier) { target = $0 }
                if target == nil {
                    if let note = plan.onTripText(in: language) { TrainCarsNote(text: note) }
                } else if plan.asksForChange {
                    TrainCarsPreview(
                        plan: plan, language: language, isWaiting: confirmation.isWaiting(for: plan), identifier: identifier
                    ) {
                        if confirmation.press(plan) { session.changeCars(plan) }
                    }
                }
            }
        }
    }
}

/// The number of cars between its − and +, each touched over 44 points.
private struct TrainCarsStepper: View {
    let plan: TrainCarsPlan
    let language: DisplayLanguage
    let isChosen: Bool
    let identifier: String
    let choose: (Int) -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        // At the accessibility sizes the words take the row above.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 8))
        layout {
            Text(verbatim: language.text("Cars a train", "編組車廂數"))
                .font(.subheadline)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                step(to: plan.target - 1, symbol: "minus", label: language.text("One car fewer", "少一節"), id: "less")
                Text(verbatim: plan.countText(chosen: isChosen, in: language))
                    .font(.subheadline.weight(.semibold))
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                    .frame(minWidth: 56)
                    .accessibilityIdentifier("\(identifier).count")
                step(to: plan.target + 1, symbol: "plus", label: language.text("One car more", "多一節"), id: "more")
            }
        }
    }

    private func step(to cars: Int, symbol: String, label: String, id: String) -> some View {
        Button {
            choose(cars)
        } label: {
            Image(systemName: symbol)
                .font(.subheadline.weight(.bold))
                .frame(width: 34, height: 34)
                .background(Theme.chip, in: Circle())
                .touchSized()
        }
        // Not the row's own button: a form's row would take both.
        .buttonStyle(.borderless)
        .disabled(!(Train.minimumCars...Train.maximumCars).contains(cars))
        .accessibilityLabel(Text(verbatim: label))
        .accessibilityValue(Text(verbatim: plan.countText(chosen: isChosen, in: language)))
        .accessibilityIdentifier("\(identifier).\(id)")
    }
}

/// What the cars asked for do, cost and cannot do, and the button for it.
private struct TrainCarsPreview: View {
    let plan: TrainCarsPlan
    let language: DisplayLanguage
    let isWaiting: Bool
    let identifier: String
    let apply: () -> Void

    var body: some View {
        Text(verbatim: plan.changeText(in: language))
            .font(.footnote.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(plan.isAffordable ? Theme.textPrimary : Theme.error)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("\(identifier).plan")
        if let scope = plan.scopeText(in: language) { TrainCarsNote(text: scope) }
        if let platform = plan.platformText(in: language) {
            Label {
                Text(verbatim: platform)
            } icon: {
                Image(systemName: "exclamationmark.triangle")
            }
            .font(.footnote)
            .foregroundStyle(Theme.warning)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("\(identifier).platform")
        }
        Button(action: apply) {
            Text(verbatim: plan.actionTitle(confirming: isWaiting, in: language))
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(ThemeProminentButtonStyle(isPurchase: isWaiting))
        .disabled(plan.changing == 0)
        .accessibilityIdentifier("\(identifier).apply")
    }
}

/// A line of small words under the cars.
private struct TrainCarsNote: View {
    let text: String

    var body: some View {
        Text(verbatim: text)
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(Theme.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Decision 588: what is chosen for a train being placed, its cars (with
/// their price) and, at a station of two or more platforms, its platform
/// (decision 584), in the details card's foot over the Place button: the
/// middle of the card on a phone held on its side shows some 70 pt, and
/// they needed scrolling there (``DetailsCardLayout/placesTrain``).
struct TrainPlacementChoices: View {
    let session: GameSession

    static func shows(_ session: GameSession) -> Bool {
        DetailsCardLayout.placesTrain(tool: session.tool, trainIsSelected: session.selectedTrain != nil,
                                      trainIsOnTrack: session.selectedTrain?.position != nil)
    }

    var body: some View {
        if let train = session.selectedTrain, train.position == nil {
            VStack(alignment: .leading, spacing: 8) {
                Stepper(value: Binding(get: { train.cars }, set: { session.setSelectedTrainCars($0) }), in: Train.minimumCars...Train.maximumCars) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(train.carsText(in: session.language))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                        if let price = session.world.carPriceText(for: train.type, in: session.language) {
                            Text(price)
                                .font(.caption)
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
                .accessibilityHint(Text(verbatim: session.language.text("Each car is 16 m long. A train of several cars needs track behind it, and platforms as long as it.", "每節車廂長 16 公尺。多節的列車後方要有軌道，月台也要和列車一樣長。")))
                .accessibilityIdentifier("train.cars")
                PlacementPlatformPicker(session: session)
            }
        }
    }
}

/// Decision 584: the platforms of the selected station the selected train
/// can be placed on, when it has two or more, as one row of small buttons
/// beside their label: the one it will go on filled, the others outlined,
/// so a phone's short card shows at once that there is a choice. More
/// than fit scroll sideways. Nothing at a station of one platform.
private struct PlacementPlatformPicker: View {
    let session: GameSession

    var body: some View {
        let choices = session.placementPlatformChoices
        if !choices.isEmpty {
            let picked = session.placementPlatform
            let language = session.language
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(verbatim: language.text("Platform", "月台"))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize()
                    // Plain buttons, not a segmented control: a drag that
                    // starts on one does not scroll the card (#1809).
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(choices) { choice in
                                chip(choice, isActive: choice.platform == picked, language: language)
                            }
                        }
                        .padding(.vertical, 1)
                    }
                    .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
                }
                // What a warning is about, for the platform picked: who
                // stands on it, or that it is shorter than the train.
                if let choice = choices.first(where: { $0.platform == picked }), choice.warns,
                   let note = session.placementPlatformNote(choice) {
                    Label {
                        Text(verbatim: note)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle")
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.warning)
                    .accessibilityIdentifier("train.platform.note")
                }
            }
        }
    }

    private func chip(_ choice: PlacementPlatformChoice, isActive: Bool, language: DisplayLanguage) -> some View {
        let note = session.placementPlatformNote(choice)
        let marked = choice.warns || choice.isOnLine
        return Button {
            session.pickPlacementPlatform(choice.platform)
        } label: {
            VStack(spacing: 1) {
                Text(verbatim: choice.name(in: language))
                    .font(.footnote.weight(.semibold))
                HStack(spacing: 3) {
                    if marked {
                        Image(systemName: choice.warns ? "exclamationmark.triangle" : "point.3.connected.trianglepath.dotted")
                    }
                    Text(verbatim: choice.lengthText(in: language))
                }
                .font(.caption2)
                .foregroundStyle(isActive ? Theme.onPrimary : (choice.warns ? Theme.warning : Theme.textSecondary))
            }
            .monospacedDigit()
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(minWidth: 64, minHeight: 36)
        }
        .buttonStyle(ThemeSelectableButtonStyle(isActive: isActive))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Text(verbatim: "\(choice.name(in: language)), \(choice.lengthText(in: language))"))
        .accessibilityValue(Text(verbatim: note ?? ""))
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .accessibilityIdentifier("train.platform.\(choice.number)")
    }
}
