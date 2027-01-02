import Foundation
import GameCore

extension GameSession {
    // MARK: - Trains

    /// The selected train as the world has it now, or `nil` if none is
    /// selected. Its position, rate and continuation are always GameCore's;
    /// the session never keeps a copy.
    public var selectedTrain: Train? {
        selectedTrainID.flatMap { world.train(id: $0) }
    }

    /// The selected train's rate as GameCore has it (0 without a selected
    /// train). Setting it calls ``setSelectedTrainRate(_:)``, so a control
    /// bound to it never holds a rate of its own. A slider bound to it
    /// brackets each drag with ``beginEditGesture()`` and
    /// ``endEditGesture()`` (its `onEditingChanged`), so one drag is one
    /// edit to undo.
    public var selectedTrainRate: Int64 {
        get { selectedTrain?.movement.rate ?? 0 }
        set { setSelectedTrainRate(newValue) }
    }

    /// Chooses the heading for the next placement. Never changes the world.
    public func setPlacementHeading(_ heading: CompassHeading) {
        placementHeading = heading
    }

    /// Buys a train through `GameWorld.purchaseTrain(named:)`, which charges
    /// its cost and allocates its ID, and selects it. It is not on the track
    /// until it is placed.
    public func purchaseTrain() {
        let bought = perform(.purchaseTrain(name: Self.suggestedTrainName(for: world, in: language))) { outcome, _, _ in
            let name = outcome.train?.name ?? ""
            return language.text("Bought \(name). Select a station to place it.", "已購買 \(name)。請選擇要放置它的車站。")
        }
        if let purchased = bought?.train?.id {
            selectedTrainID = purchased
            tappedTrainID = purchased
        }
    }

    /// Buys one train of `type` with `cars` cars, off the track, and
    /// selects it (decision 960: the train types opened from the fleet).
    public func purchaseTrain(of type: TrainType?, cars: Int) {
        let name = Self.suggestedTrainName(for: world, in: language)
        let bought = perform(.purchaseTrainOfType(name: name, type, cars: cars)) { outcome, before, world in
            let spent = before.economy.balance - world.economy.balance
            return language.text(
                "Bought \(outcome.train?.name ?? name), \(Train.typeText(type, in: language)), for \(spent.moneyText). Assign it to a line in the fleet.",
                "已買下 \(outcome.train?.name ?? name)（\(Train.typeText(type, in: language))），花費 \(spent.moneyText)。到車隊總覽把它配屬到路線。"
            )
        }
        if let purchased = bought?.train?.id {
            selectedTrainID = purchased
            tappedTrainID = purchased
        }
    }

    /// Sells train `id` back through `GameWorld.sellTrain(_:)` (decision
    /// 180): 70 % of its books, and only a train off its lines. Decision
    /// 327: one on the track is stopped and taken off it first. A sold
    /// train that was selected or followed is let go.
    public func sellTrain(_ id: TrainID) {
        guard let train = world.train(id: id) else { return }
        let quote = world.trainSaleQuote(id)
        guard perform(.sellTrainWhereItStands(id), message: { _, _, _ in
            language.text("Sold \(train.name) for \(quote.moneyText).", "已出售 \(train.name)，取得 \(quote.moneyText)。")
        }) != nil else { return }
        if selectedTrainID == id { selectedTrainID = world.trains.first?.id }
        if tappedTrainID == id { tappedTrainID = nil }
    }

    /// Puts the selected train on a platform of the selected station on
    /// the track network (Stage C1; see ``place(_:atPlatformOf:)``).
    ///
    /// Decision 584: a placement that would be refused says why, tried
    /// first on a copy: no station picked, no platform, whose train holds
    /// the platform (with "Go" to it), or how short the platform is.
    public func placeSelectedTrain() {
        guard let train = requireSelectedTrain() else { return }
        if train.position == nil,
           let problem = world.trainPlacementProblem(
               train.id, at: selectedStation?.id, heading: placementHeading,
               platform: selectedStation.flatMap { placementPlatformToUse(for: train, at: $0) }
           ) {
            if case .refused = problem {
                // GameCore's own refusal, as the command reports it.
            } else {
                var holder: TrainID?
                if case .held(_, let by) = problem { holder = by }
                message = StatusMessage(
                    kind: .failure, text: world.trainPlacementProblemText(problem, train: train.id, in: language), goToTrain: holder
                )
                return
            }
        }
        guard let station = selectedStation else { return }
        place(train, atPlatformOf: station)
    }

    /// Sets how many cars the selected train has through
    /// `GameWorld.setTrainCars(_:to:)`: only while it is off the track.
    public func setSelectedTrainCars(_ cars: Int) {
        guard let train = requireSelectedTrain() else { return }
        perform(.setTrainCars(train.id, cars: cars)) { _, before, world in
            let balance = before.economy.balance
            let count = Train.carsText(cars, in: language)
            // Added cars are paid for (decision 46).
            let paid = balance - world.economy.balance
            // Decision 565: and when it is now longer than a platform of
            // its line, which and what to do.
            let short = world.shortPlatformCall(ofTrain: train.id).map { short in
                language.text(" ", "") + world.shortPlatformText(short, in: language) + language.text(".", "。")
            } ?? ""
            guard paid > .zero else { return language.text("\(train.name) now has \(count).", "\(train.name) 現在有 \(count)。") + short }
            return language.text("\(train.name) now has \(count), for \(paid.moneyText).", "\(train.name) 現在有 \(count)，花費 \(paid.moneyText)。") + short
        }
    }

    /// Renames the selected station through `GameWorld.renameStation(_:to:)`.
    public func renameSelectedStation(to name: String) {
        guard let station = selectedStation else { return }
        perform(.renameStation(station.id, name: name)) { _, _, _ in
            language.text("Renamed \(station.name) to \(name).", "已將 \(station.name) 更名為 \(name)。")
        }
    }

    /// Renames the selected line through `GameWorld.renameLine(_:to:)`.
    public func renameSelectedLine(to name: String) {
        guard let line = requireSelectedLine() else { return }
        perform(.renameLine(line.id, name: name)) { _, _, _ in
            language.text("Renamed \(line.name) to \(name).", "已將 \(line.name) 更名為 \(name)。")
        }
    }

    /// Sets the selected line's colour through
    /// `GameWorld.setLineColor(_:to:)`; `nil` gives back the app's pick.
    public func setSelectedLineColor(_ color: LineColor?) {
        guard let line = requireSelectedLine() else { return }
        perform(.setLineColor(line.id, color)) { _, _, _ in
            language.text("\(line.name) has a new colour.", "\(line.name) 換了顏色。")
        }
    }

    /// Sets the selected line's code (decision 216) through
    /// `GameWorld.setLineCode(_:to:)`: `text` as ``LineBadge/code(from:)``
    /// reads it, or the app's own for a blank one. Text that is no code
    /// changes nothing and says why.
    public func setSelectedLineCode(_ text: String) {
        guard let line = requireSelectedLine() else { return }
        let code = LineBadge.code(from: text)
        guard code != nil || LineBadge.isBlank(text) else {
            message = StatusMessage(kind: .failure, text: language.text(
                "A line code is one to three letters A–Z or digits.",
                "線號是一到三個英文字母或數字。"
            ))
            return
        }
        perform(.setLineCode(line.id, code)) { _, _, _ in
            code.map { language.text("\(line.name) is now \($0.text).", "\(line.name) 的線號改為 \($0.text)。") }
                ?? language.text("\(line.name) has its own code again.", "\(line.name) 改回自動線號。")
        }
    }

    /// Borrows one ``CompanyAccounts/loanStep`` through
    /// `GameWorld.borrow(_:)` (decision 67).
    public func borrowLoanStep() {
        borrow(CompanyAccounts.loanStep)
    }

    /// Borrows `amount` (a whole multiple of ``CompanyAccounts/loanStep``)
    /// through `GameWorld.borrow(_:)` (decision 67 / decision 1782).
    @discardableResult
    public func borrow(_ amount: Money) -> Bool {
        perform(.borrow(amount)) { _, _, _ in
            language.text("Borrowed \(amount.moneyText).", "借入 \(amount.moneyText)。")
        } != nil
    }

    /// Repays one ``CompanyAccounts/loanStep`` through
    /// `GameWorld.repayLoan(_:)` (decision 67).
    public func repayLoanStep() {
        perform(.repayLoan(CompanyAccounts.loanStep)) { _, _, _ in
            language.text("Repaid \(CompanyAccounts.loanStep.moneyText).", "償還 \(CompanyAccounts.loanStep.moneyText)。")
        }
    }

    /// Signs a term loan through `GameWorld.takeTermLoan(principal:years:)`
    /// (decision 715), after the panel showed its quote.
    public func takeTermLoan(principal: Money, years: Int64) {
        perform(.takeTermLoan(principal, years: years)) { _, _, after in
            guard let loan = after.accounts.termLoans.last else { return "" }
            let term = TermLoanBoard.yearsText(years, in: language), date = GameDate(day: loan.dueDay).text(in: language)
            return language.text(
                "Signed a term loan of \(principal.moneyText) for \(term). \(loan.total.moneyText) is due on \(date).",
                "簽了 \(term)的定期貸款 \(principal.moneyText)，\(date)到期付 \(loan.total.moneyText)。"
            )
        }
    }

    /// Pays term loan `id` back today through
    /// `GameWorld.repayTermLoanEarly(_:)` (decision 715), after the panel
    /// showed what it costs.
    public func repayTermLoanEarly(_ id: Int64) {
        perform(.repayTermLoanEarly(id)) { _, before, _ in
            guard let quote = try? before.termLoanRepaymentQuote(id) else { return "" }
            return language.text(
                "Repaid the term loan of \(quote.loan.principal.moneyText): \(quote.total.moneyText) in all.",
                "還清定期貸款 \(quote.loan.principal.moneyText)，共付 \(quote.total.moneyText)。"
            )
        }
    }

    /// Sets the type of the selected train's cars through
    /// `GameWorld.setTrainType(_:to:)` (`nil`: the standard car): only while
    /// it is off the track. A train still running as standard that is given a
    /// type with its own way of running (the high-speed set, decision 168)
    /// runs that way, in the same edit; and so does the line it is assigned
    /// to, if it runs high-speed sets and nothing else.
    public func setSelectedTrainType(_ type: TrainType?) {
        guard let train = requireSelectedTrain() else { return }
        setTrainType(train.id, to: type)
    }

    /// Sets train `id`'s type as ``setSelectedTrainType(_:)`` does the
    /// selected train's (decision 959: the train types change the train
    /// they were opened for, whichever is selected when the choice is
    /// made).
    public func setTrainType(_ id: TrainID, to type: TrainType?) {
        guard let train = world.train(id: id) else { return }
        perform(.setTrainType(train.id, type)) { outcome, before, world in
            let balance = before.economy.balance
            let text = Train.typeText(type, in: language)
            var said = language.text("\(train.name) now has \(text).", "\(train.name) 現在是 \(text)。")
            // Decision 180: a change of type is a refit, paid for.
            let refit = balance - world.economy.balance
            if refit > .zero {
                said += language.text(" The refit cost \(refit.moneyText).", "改裝費 \(refit.moneyText)。")
            }
            if outcome.highSpeed, let id = world.assignedLine(of: train.id), let line = world.line(id: id) {
                said += language.nowHighSpeedText(line.name)
            }
            // Decision 955: a guideway train with no guideway to run on yet.
            said += world.guidewayFirstHint(for: type, in: language) ?? ""
            said += world.gaugeFirstHint(for: type, in: language) ?? ""
            return said
        }
    }

    /// Sets the selected train's rate through
    /// `GameWorld.setTrainMovementRate(_:to:)`. Like a speed change, a new
    /// rate is shown by the control itself rather than announced; a rejected
    /// one is reported.
    public func setSelectedTrainRate(_ rate: Int64) {
        guard let train = requireSelectedTrain() else { return }
        do throws(GameError) {
            try performCommand(.edit(.setTrainRate(train.id, rate: rate)))
        } catch {
            message = refusal(error)
        }
    }

    /// An explicit operational hold, separate from the configured km/h speed.
    public func holdSelectedTrain() {
        setSelectedTrainRate(0)
    }

    public func resumeSelectedTrain() {
        guard let train = requireSelectedTrain() else { return }
        perform(.resumeTrain(train.id)) { _, _, _ in
            language.text("Resumed \(train.name).", "已恢復 \(train.name) 運行。")
        }
    }

    /// Sends the selected train to the selected station: to where it stops
    /// at one of the station's platforms on the track network that it
    /// fits, along `GameWorld.path(from:toStation:length:)`, committed
    /// unchanged with `GameWorld.setTrainContinuation(_:along:stoppingAt:)`
    /// (Stage S5). Both run against the same world within this one call,
    /// with nothing in between, so the path can never be stale. The session
    /// never finds or edits a path itself.
    ///
    /// Without a path (no platform as long as the train that it can reach
    /// without turning back) nothing changes, and the train keeps the path
    /// it had.
    public func sendSelectedTrain() {
        guard let train = requireSelectedTrain() else { return }
        guard let station = selectedStation else {
            message = StatusMessage(kind: .failure, text: language.text("Select the station to send \(train.name) to.", "請選擇 \(train.name) 要前往的車站。"))
            return
        }
        guard let position = train.position else {
            message = StatusMessage(kind: .failure, text: GameError.trainNotPlaced(train.id).playerMessage(in: language))
            return
        }
        guard let path = world.path(from: position, toStation: station.id, length: train.length) else {
            message = StatusMessage(
                kind: .failure,
                text: language.text(
                    "No route for \(train.name) to \(station.name): it needs a platform on the track network as long as the train, that it can reach without turning back. Its path is unchanged.",
                    "\(train.name) 沒有路可以到 \(station.name)：路網上要有不短於列車、而且不折返就能到達的月台。路徑沒有改變。"
                )
            )
            return
        }
        perform(.sendTrain(train.id, along: path.traversals.map(PlayerCommand.Edit.Step.init), stoppingAt: path.end)) { _, _, _ in
            let sent = path.distance == 0
                ? language.text("\(train.name) stops at \(station.name).", "\(train.name) 停在 \(station.name)。")
                : language.text(
                    "Sent \(train.name) to \(station.name), \(NetworkBuilding.distanceText(path.distance, in: language)) along the track.",
                    "已派 \(train.name) 前往 \(station.name)，沿軌道 \(NetworkBuilding.distanceText(path.distance, in: language))。"
                )
            return sent
        }
    }

    /// Turns the selected train around where it stands through
    /// `GameWorld.reverseTrain(_:)`, which also clears its continuation.
    public func reverseSelectedTrain() {
        guard let train = requireSelectedTrain() else { return }
        perform(.reverseTrain(train.id)) { _, _, _ in
            language.text("Reversed \(train.name); its path was cleared.", "\(train.name) 已反向，路徑已清除。")
        }
    }

    /// Takes the selected train off the track through
    /// `GameWorld.unplaceTrain(_:)`, which also clears its rate and path.
    public func unplaceSelectedTrain() {
        guard let train = requireSelectedTrain() else { return }
        // Follow ends only once the train is off the track (``perform``
        // checks): a refused command leaves it where it was, still followed.
        perform(.unplaceTrain(train.id)) { _, _, _ in
            language.text("Took \(train.name) off the track.", "已將 \(train.name) 移出軌道。")
        }
    }

    /// The selected train, or `nil` after reporting that there is none.
    func requireSelectedTrain() -> Train? {
        guard let id = selectedTrainID else {
            message = StatusMessage(kind: .failure, text: language.text("Buy a train first.", "請先購買列車。"))
            return nil
        }
        guard let train = world.train(id: id) else {
            message = StatusMessage(kind: .failure, text: GameError.unknownTrain(id).playerMessage(in: language))
            return nil
        }
        return train
    }

    // MARK: - Lines

    /// The selected line as the world has it now, or `nil` if none is
    /// selected (or it was removed).
    public var selectedLine: ServiceLine? {
        selectedLineID.flatMap { world.line(id: $0) }
    }

    /// Chooses the line the line panel shows. Never changes the world; an
    /// ID the world does not have is ignored.
    public func selectLine(_ id: LineID) {
        guard id != selectedLineID, world.line(id: id) != nil else { return }
        selectedLineID = id
        // Decision 481: a line's page open shows the line selected, whose
        // commands its controls give.
        if openedLineID != nil { openedLineID = id }
        message = nil
    }

    /// Adds the selected station to the end of the new line's stops. Never
    /// changes the world.
    public func addSelectedStationToLineDraft() {
        guard let station = selectedStation else {
            message = StatusMessage(
                kind: .failure,
                text: language.text("Select a station on the map to add it to the new line.", "請在地圖上選擇車站，加到新路線。")
            )
            return
        }
        appendToLineDraft(station.id)
    }

    /// Adds station `id` to the end of the new line's stops, unless it is
    /// already the last.
    /// Adds station `id` to the new line's stops; returns whether it did.
    @discardableResult
    func appendToLineDraft(_ id: StationID) -> Bool {
        guard let station = world.station(id: id) else { return false }
        guard lineDraft.last != station.id else {
            message = StatusMessage(
                kind: .failure,
                text: language.text(
                    "\(station.name) is already the last stop. A line cannot call at the same station twice in a row.",
                    "\(station.name) 已經是最後一站。路線不能連續兩次停靠同一站。"
                )
            )
            return false
        }
        // TestFlight 2026-11-27: a station the line passes, or one on
        // another way between two picked, goes where the track has it, not
        // after the end the line would have to turn back from
        // (``GameWorld/trackInsertionIndex(of:into:preferring:)``).
        if let index = world.trackInsertionIndex(of: station.id, into: lineDraft, preferring: lineDraft.count) {
            lineDraft.insert(station.id, at: index)
        } else {
            lineDraft.append(station.id)
        }
        refreshLineDraftRoute()
        message = nil
        return true
    }

    /// Drops the last stop picked for the new line.
    public func removeLastLineDraftStop() {
        guard !lineDraft.isEmpty else { return }
        lineDraft.removeLast()
        refreshLineDraftRoute()
    }

    public func clearLineDraft() {
        lineConfirmation = nil
        lineDraft = []
        lineDraftStopping = .everyStation
        lineDraftSkipped = []
        isPickingLineStops = false
        refreshLineDraftRoute()
    }

    /// Starts adding the stations tapped on the map (``tapMap(at:reach:)``)
    /// to the new line (decision 100). The app sends map taps there while
    /// the lines panel is open, whichever tool is chosen. `announces`:
    /// whether the status line says how; the tutorial's lines panel starts
    /// picking by itself, its card saying it (decision 188).
    public func startPickingLineStops(announces: Bool = true) {
        isPickingLineStops = true
        guard announces else { return }
        message = StatusMessage(
            kind: .success,
            text: language.text(
                "Tap the line's first station on the map, then its last. Tap a station between to choose the way.",
                "在地圖上點路線的起點，再點終點。有分岔時，點中間的車站指定經過哪裡。"
            )
        )
    }

    /// Starts a new line at the selected station (decision 112): a new
    /// draft with it as the first stop, and the next station tapped on the
    /// map as the next. A draft already begun is dropped. Never changes
    /// the world.
    public func startLineFromSelectedStation() {
        guard let station = selectedStation else {
            addSelectedStationToLineDraft()
            return
        }
        clearLineDraft()
        appendToLineDraft(station.id)
        isPickingLineStops = true
        message = StatusMessage(
            kind: .success,
            text: language.text(
                "The line starts at \(station.name). Tap its last station on the map.",
                "路線從\(station.name)出發。在地圖上點它的終點站。"
            )
        )
    }

    /// Stops adding tapped stations to the new line; the draft stays.
    public func stopPickingLineStops() {
        isPickingLineStops = false
    }

    /// Leaves station `id` out of the new line, or puts it back
    /// (``LineDraftStopping/custom``). The two ends are always called at.
    public func toggleLineDraftStop(_ id: StationID) {
        guard let route = lineDraftRoute, id != route.first, id != route.last else { return }
        lineDraftStopping = .custom
        if lineDraftSkipped.contains(id) {
            lineDraftSkipped.remove(id)
        } else {
            lineDraftSkipped.insert(id)
        }
    }

    /// The stops the new line will call at, in order: the stations along
    /// the track as ``lineDraftStopping`` chooses them, or the picked
    /// stations when no track joins them (``lineDraftRoute`` is `nil`).
    public var lineDraftStops: [StationID] {
        guard let route = lineDraftRoute else { return lineDraft }
        switch lineDraftStopping {
        case .everyStation:
            return route
        case .pickedStations:
            return lineDraft
        case .custom:
            return route.enumerated().filter { index, station in
                index == 0 || index == route.count - 1 || !lineDraftSkipped.contains(station)
            }.map(\.element)
        }
    }

    /// Finds ``lineDraftRoute`` again; a station skipped that is no
    /// longer on it is forgotten.
    func refreshLineDraftRoute() {
        let route = world.stationsAlongTrack(through: lineDraft)
        if route != lineDraftRoute { lineDraftRoute = route }
        let gap = route == nil ? world.lineDraftGap(through: lineDraft) : nil
        if gap != lineDraftGap { lineDraftGap = gap }
        let along = Set(route ?? [])
        if !lineDraftSkipped.isSubset(of: along) { lineDraftSkipped.formIntersection(along) }
    }

    /// Creates a line calling at ``lineDraftStops``, in order, through
    /// `GameWorld.createLine(named:stops:)`, and selects it. The draft is
    /// kept when GameCore refuses the stops.
    ///
    /// Where the stops are on a real line (``realLine(calling:)``), the new
    /// line starts with that line's peak and off-peak headways as its
    /// targets (``realTargetHeadways(of:inSystem:)``), through
    /// `GameWorld.setLineTargetHeadways(_:to:pattern:)` in the same step.
    ///
    /// `card`: the confirmation card's settings (decision 303), which set
    /// the line's name, colour, hours and trains at each time of day.
    public func createLineFromDraft(as card: LineConfirmation? = nil) {
        refreshLineDraftRoute()
        let stops = lineDraftStops
        let real = realLine(calling: stops).flatMap { match in
            realTargetHeadways(of: match.line, inSystem: match.system).map { (name: match.line.name, targets: $0) }
        }
        // Decision 264: under simple rules the line comes with its first
        // train, and the passing loop its single track needs.
        let name = Self.suggestedLineName(for: world, in: language)
        // Decision 614: tried on a copy only when it is the line made; the
        // trial is most of what the command costs on a big network, and a
        // game that does not run its lines for the player threw it away.
        let planned = !runsLinesForThePlayer ? nil : card.map { lineConfirmationPlan($0, stops: stops, targets: real?.targets) }
            ?? autoServicePlan(creating: name, stops: stops, targets: real?.targets).flatMap({ feasible($0) })
        if let found = planned {
            // Decision 2452: a line the player picked no colour for opens in
            // the one its card showed.
            let plan = found.plan.opening(in: LineBadge.colorToOpenIn(found.plan.newLine?.color, in: world))
            let balance = world.economy.balance
            let made = perform(.autoService(plan)) { outcome, _, world in
                guard let id = outcome.line?.id else { return "" }
                return Self.autoServiceText(
                    plan, outcome: outcome, line: id, cost: Money(balance.amount - world.economy.balance.amount), in: world, language: language,
                    loopWaits: found.trainInTheWay
                )
            }
            if let created = made?.line?.id {
                selectedLineID = created
                // Decision 481: the new line's own page, where its trains are.
                openedLineID = created
                clearLineDraft()
            }
            return
        }
        let made = perform(.createLine(
            name: name, stops: stops, targets: real?.targets, color: LineBadge.colorToOpenIn(nil, in: world), keepsRight: world.runsOnTheRight ? true : nil
        )) { outcome, _, _ in
            let name = outcome.line?.name ?? ""
            var detail = ""
            if let real {
                let levels = [(ServiceLevel.peak, real.targets.peak), (.offPeak, real.targets.offPeak)].compactMap { level, minutes in
                    minutes.map { "\(level.title(in: language)) \(headwayText(minutes: $0, in: language).lowercased())" }
                }.joined(separator: language.text(", ", "、"))
                detail = language.text(" Target headways from \(real.name): \(levels).", "目標班距依 \(real.name)：\(levels)。")
            }
            return language.text(
                "Created \(name) with \(stops.count) stops. Set how many trains it runs.",
                "已建立 \(name)，共 \(stops.count) 站。請設定上線列車數。"
            ) + detail
        }
        if let created = made?.line?.id {
            selectedLineID = created
            openedLineID = created
            clearLineDraft()
        }
    }

    /// Removes the selected line through `GameWorld.removeLine(_:)` and
    /// sells its trains (decision 327), so none is left on the track.
    public func removeSelectedLine() {
        guard let line = requireSelectedLine() else { return }
        // SHALUN-ONE-ISLAND: not a bought line whose track another line's
        // trains run on and stop along (the Green Mountain Line's, the
        // Blue Coast Line's): removed, its track would stay under the
        // other line, and bought again it could not be taken up.
        if let refusal = lineRemovalRefusal(line.id) {
            message = StatusMessage(kind: .failure, text: refusal)
            return
        }
        let followsLineTrain = followedTrainID.map { world.assignedLine(of: $0) == line.id } ?? false
        let sale = world.lineRemovalSale(line.id)
        let removed = perform(.removeLineSellingTrains(line.id)) { _, _, _ in
            guard sale.trains > 0 else { return language.text("Removed \(line.name).", "已刪除 \(line.name)。") }
            return language.text(
                "Removed \(line.name) and sold its \(sale.trains) \(sale.trains == 1 ? "train" : "trains") for \(sale.proceeds.moneyText).",
                "已刪除 \(line.name)，並賣掉它的 \(sale.trains) 列車，取得 \(sale.proceeds.moneyText)。"
            )
        }
        // The reference removes a line's trains with it, which ends
        // following one of them (`trackedTrainId` of a gone train).
        if removed != nil && followsLineTrain {
            followedTrainID = nil
            updateFollowSounds()
        }
        selectedLineID = world.lines.first?.id
        // Decision 481: back to the list the removed line's page came from.
        if removed != nil { openedLineID = nil }
    }

    /// One directed leg of the selected service (for `lane`, or shared when
    /// `nil`): replace or clear its preference through the world's atomic
    /// command.
    public func setSelectedLineRoute(from: Int, to: Int, preference: LineRoutePreference?, pattern: Int? = nil, lane: RunLane? = nil) {
        guard let line = requireSelectedLine() else { return }
        var routes = pattern.flatMap { line.patterns.indices.contains($0) ? line.patterns[$0].routePreferences : nil } ?? line.routePreferences
        // Decision 1304: the leg's preference of this lane; other lanes' stay.
        let old = routes.first { $0.from == from && $0.to == to && $0.lane == lane }
        routes.removeAll { $0.from == from && $0.to == to && $0.lane == lane }
        // Decision 755: a new first platform keeps the leg's list behind it.
        if let preference {
            let aligned = LineRoutePreference(
                from: preference.from, to: preference.to, tracks: preference.tracks,
                platform: preference.platform, alternates: preference.alternates, lane: lane
            )
            routes.append(PlatformListEdit.keepingList(of: old, in: aligned))
        }
        let chosen = routes
        let done = perform(.setLineRoutes(line.id, chosen, pattern: pattern)) { _, _, _ in
            language.text("Updated the tracks the line takes between these stops.", "已更新路線在這兩站之間走的軌段。")
        }
        // Decision 201 / 1606: the map shows the leg as that lane's trains now take it.
        if done != nil { previewRoute(from: from, to: to, pattern: pattern, lane: lane) }
    }

    /// Runs the selected line all day, or from 06:00 to midnight.
    public func setSelectedLineAllDay(_ allDay: Bool) {
        guard let line = requireSelectedLine() else { return }
        perform(.setLineWindow(line.id, allDay ? .allDay : .standard)) { _, _, _ in
            allDay
                ? language.text("\(line.name) runs all day.", "\(line.name) 全天營運。")
                : language.text("\(line.name) runs from 06:00 to midnight.", "\(line.name) 從 06:00 營運到午夜。")
        }
    }

    /// Moves the selected line's first train by `minutes` (decision 1150),
    /// by the line confirmation card's rules
    /// (``ServiceWindow/movingOpen(by:)``). Nothing for a line that runs
    /// all day, or when it cannot move further.
    public func moveSelectedLineFirstTrain(by minutes: Int) {
        guard let line = requireSelectedLine() else { return }
        let moved = line.window.movingOpen(by: minutes)
        guard moved != line.window, let first = moved.firstTrainText else { return }
        perform(.setLineWindow(line.id, moved)) { _, _, _ in
            language.text("\(line.name)'s first train now leaves at \(first).", "\(line.name) 首班車改為 \(first)。")
        }
    }

    /// Moves the selected line's last train by `minutes` (decision 1150),
    /// by the card's rules (``ServiceWindow/movingClose(by:)``). Nothing
    /// for a line that runs all day, or when it cannot move further.
    public func moveSelectedLineLastTrain(by minutes: Int) {
        guard let line = requireSelectedLine() else { return }
        let moved = line.window.movingClose(by: minutes)
        guard moved != line.window, let last = moved.lastTrainText(in: language) else { return }
        perform(.setLineWindow(line.id, moved)) { _, _, _ in
            language.text("\(line.name)'s last train now leaves at \(last).", "\(line.name) 末班車改為 \(last)。")
        }
    }

    /// Decision 1150, later: moves the first train the selected line with
    /// runs sends `steps` runs later (earlier for fewer than 0), leaving
    /// out the runs before it. Nothing when it cannot move further.
    public func moveSelectedLineFirstRun(by steps: Int) {
        guard let line = requireSelectedLine(), let change = line.runHoursMovingFirst(by: steps) else { return }
        setSelectedLineRunHours(change.hours, of: line, first: true)
    }

    /// Decision 1150, later: moves the last train the selected line with
    /// runs sends `steps` runs later, leaving out the runs after it.
    public func moveSelectedLineLastRun(by steps: Int) {
        guard let line = requireSelectedLine(), let change = line.runHoursMovingLast(by: steps) else { return }
        setSelectedLineRunHours(change.hours, of: line, first: false)
    }

    /// Decision 1150, later: the selected line sends every run of its
    /// timetable again.
    public func sendSelectedLineWholeTimetable() {
        guard let line = requireSelectedLine(), line.runHours != nil else { return }
        perform(.setLineRunHours(line.id, nil)) { _, _, _ in
            language.text("\(line.name) runs its whole timetable again.", "\(line.name) 恢復完整時刻表。")
        }
    }

    private func setSelectedLineRunHours(_ hours: LineRunHours?, of line: ServiceLine, first: Bool) {
        perform(.setLineRunHours(line.id, hours)) { _, _, world in
            let changed = world.line(id: line.id)
            let time = (first ? changed?.timetableFirstTrainText : changed?.timetableLastTrainText(in: language)) ?? ""
            return first
                ? language.text("\(line.name)'s first train now leaves at \(time).", "\(line.name) 首班車改為 \(time)。")
                : language.text("\(line.name)'s last train now leaves at \(time).", "\(line.name) 末班車改為 \(time)。")
        }
    }

    /// Makes the selected line a ring, its trains going on from its last
    /// stop back to the first, half of them each way round (decision 49),
    /// or a line that turns round at its ends again. A ring runs its trains
    /// in pairs: GameCore makes its counts even, down.
    public func setSelectedLineRing(_ isRing: Bool) {
        guard let line = requireSelectedLine(), line.isRing != isRing else { return }
        perform(.setLineRing(line.id, isRing)) { _, _, _ in
            isRing
                ? language.text(
                    "\(line.name) is a ring: its trains go on from the last stop to the first, half of them each way round.",
                    "\(line.name) 改為環線：列車從最後一站接著開回第一站，一半依站序、一半反方向。"
                )
                : language.text("\(line.name) turns round at its ends again.", "\(line.name) 改回在兩端折返。")
        }
    }

    /// Sets how many trains a service of the selected line runs at `level`
    /// (its own for `pattern` `nil`), keeping the other levels. How many it
    /// can run is derived; see ``GameWorld/lineServiceSummaries(_:)``. A
    /// ring's count is made even, down (decision 49).
    public func setSelectedLineTrains(_ count: Int, at level: ServiceLevel, pattern: Int? = nil) {
        guard let line = requireSelectedLine() else { return }
        let current = pattern.flatMap { line.patterns.indices.contains($0) ? line.patterns[$0].trainsInService : nil } ?? line.trainsInService
        var counts = current
        switch level {
        case .peak: counts.peak = count
        case .offPeak: counts.offPeak = count
        case .low: counts.low = count
        }
        let changed = counts
        perform(.setLineTrains(line.id, changed, pattern: pattern)) { _, _, world in
            language.text(
                "\(line.name): \(count) \(count == 1 ? "train" : "trains") at \(level.title(in: language).lowercased()).",
                "\(line.name)：\(level.title(in: language))上線 \(count) 列。"
            ) + Self.passingWarningText(for: line.id, in: world, language: language)
        }
    }

    /// Sets or clears a service's target headway at `level`, keeping the
    /// other levels.
    public func setSelectedLineTargetHeadway(_ minutes: Int64?, at level: ServiceLevel, pattern: Int? = nil) {
        guard let line = requireSelectedLine() else { return }
        let current = pattern.flatMap { line.patterns.indices.contains($0) ? line.patterns[$0].targetHeadways : nil } ?? line.targetHeadways
        var targets = current
        switch level {
        case .peak: targets.peak = minutes
        case .offPeak: targets.offPeak = minutes
        case .low: targets.low = minutes
        }
        let changed = targets
        perform(.setLineTargets(line.id, changed, pattern: pattern)) { _, _, _ in
            let levelName = level.title(in: language)
            switch language {
            case .english, .japanese:
                let what = minutes.map { headwayText(minutes: $0, in: language).lowercased() } ?? "the train count"
                return "\(line.name) at \(levelName.lowercased()): \(what)."
            case .traditionalChinese:
                let what = minutes.map { headwayText(minutes: $0, in: language) } ?? "依上線列車數"
                return "\(line.name)：\(levelName)\(what)。"
            }
        }
    }

    /// Adds a pattern to the selected line from stop `first` to stop
    /// `last` (indices into its stops): calling at every stop between, a
    /// short working, or at the two ends only, an express.
    public func addPatternToSelectedLine(from first: Int, to last: Int, express: Bool) {
        guard let line = requireSelectedLine() else { return }
        let calls = express ? [first, last] : (first <= last ? Array(first...last) : [first, last])
        perform(.addLinePattern(line.id, calls: calls)) { outcome, _, world in
            let index = outcome.number
            let title = world.serviceTitle(of: world.line(id: line.id)!, calls: calls, in: language)
            return language.text(
                "Added \(title) to \(line.name) as pattern \(index + 1).",
                "已在 \(line.name) 加入\(title)（停站模式 \(index + 1)）。"
            )
        }
    }

    /// Removes the selected line's pattern at `index`; its trains finish
    /// the trip they are on.
    public func removePatternFromSelectedLine(_ index: Int) {
        guard let line = requireSelectedLine() else { return }
        perform(.removeLinePattern(line.id, index: index)) { _, _, _ in
            language.text("Removed pattern \(index + 1) from \(line.name).", "已從 \(line.name) 刪除停站模式 \(index + 1)。")
        }
    }

    /// Assigns the selected train to a service of the selected line (its
    /// own for `pattern` `nil`), which sends it out from the service's first
    /// stop once it waits there.
    ///
    /// A new line runs no trains at any level and has no target headways,
    /// so a train assigned to it would never leave: when the service runs
    /// none, it is set to run its assigned trains at every level (a ring's
    /// count made even, up, as each way needs one).
    public func assignSelectedTrainToSelectedLine(pattern: Int? = nil) {
        guard let train = requireSelectedTrain(), let line = requireSelectedLine() else { return }
        assign(train, to: line, pattern: pattern)
    }

    /// Assigns train `trainID` to a service of line `lineID` (its own for
    /// `pattern` `nil`), as ``assignSelectedTrainToSelectedLine(pattern:)``
    /// does: the train
    /// card's line menu and the line panel's menu of trains without a
    /// line (TestFlight 54.1).
    public func assignTrain(_ trainID: TrainID, toLine lineID: LineID, pattern: Int? = nil) {
        guard let train = world.train(id: trainID) else {
            message = StatusMessage(kind: .failure, text: GameError.unknownTrain(trainID).playerMessage(in: language))
            return
        }
        guard let line = world.line(id: lineID) else {
            message = StatusMessage(kind: .failure, text: GameError.unknownLine(lineID).playerMessage(in: language))
            return
        }
        assign(train, to: line, pattern: pattern)
    }

    private func assign(_ train: Train, to line: ServiceLine, pattern: Int?) {
        perform(.assignTrain(train.id, line.id, pattern: pattern)) { outcome, _, world in
            let fast = outcome.highSpeed, started = outcome.number
            let service = world.assignedServiceName(of: train.id, in: language) ?? line.name
            var text = language.text(
                "\(train.name) now runs for \(service). It leaves once it waits at the first stop.",
                "\(train.name) 現在為 \(service) 服務。它在第一站等候後就會出發。"
            )
            if fast { text += language.nowHighSpeedText(line.name) }
            // A line outside its window sends nobody out until it opens.
            let opens: String
            if let assigned = world.line(id: line.id), world.serviceLevel(of: line.id, at: world.clock.now) == nil,
               case .hours(let open, _) = assigned.window {
                let time = clockText(minuteOfDay: open % 1_440)
                opens = language.text(" \(line.name) opens at \(time).", "\(line.name) \(time) 開始營運。")
            } else {
                opens = ""
            }
            // Decision 284: a train too long for a call never leaves; say
            // so, last, as it is assigned.
            let tooLong = (world.shortPlatformCall(ofTrain: train.id).map { short in
                language.text(" ", "") + world.shortPlatformText(short, in: language) + language.text(".", "。")
            } ?? "") + Self.passingWarningText(for: line.id, in: world, language: language)
            // TestFlight 60.1: a line already running trains keeps its
            // counts, so the new train would wait: say so, and how.
            if started == 0, let unused = world.lineUnusedTrains(ofTrain: train.id) {
                let now = unused.busiest
                return text + opens + language.text(
                    " \(service) is set to run \(now) \(now == 1 ? "train" : "trains"): tap Run \(unused.target) on the train card, or set it in the Lines panel.",
                    "\(service) 只設定上線 \(now) 列：在列車卡按「加開到 \(unused.target) 列」，或在路線面板設定。"
                ) + tooLong
            }
            guard started > 0 else { return text + opens + tooLong }
            return text + opens + language.text(
                " \(service) ran no trains, so it now runs \(started) at every level.",
                "\(service) 原本沒有上線列車，現在各時段上線 \(started) 列。"
            ) + tooLong
        }
    }

    /// Takes the selected train off its line; a trip under way is finished.
    public func unassignSelectedTrain() {
        guard let train = requireSelectedTrain() else { return }
        unassignTrain(train.id)
    }

    /// Takes train `trainID` off its line, as ``unassignSelectedTrain()``
    /// does: the line card's "take off a train" (decision 194, later).
    public func unassignTrain(_ trainID: TrainID) {
        guard let train = world.train(id: trainID) else {
            message = StatusMessage(kind: .failure, text: GameError.unknownTrain(trainID).playerMessage(in: language))
            return
        }
        perform(.unassignTrain(train.id)) { _, _, _ in
            language.text("Took \(train.name) off its line. A trip under way is finished.", "已將 \(train.name) 移出路線。進行中的這一趟會跑完。")
        }
    }

    /// Starts the selected train's own timetable through
    /// `GameWorld.startTrainService(_:)`.
    public func startSelectedTrainService() {
        guard let train = requireSelectedTrain() else { return }
        perform(.startTrainService(train.id)) { _, _, _ in
            language.text("\(train.name) is running its timetable.", "\(train.name) 開始依時刻表運行。")
        }
    }

    /// Stops the selected train's service through
    /// `GameWorld.stopTrainService(_:)`; it keeps its timetable.
    public func stopSelectedTrainService() {
        guard let train = requireSelectedTrain() else { return }
        perform(.stopTrainService(train.id)) { _, _, _ in
            language.text("Stopped \(train.name)'s service. It stays where it is.", "已停止 \(train.name) 的服務。它會停在原地。")
        }
    }

    /// The selected line, or `nil` after reporting that there is none.
    func requireSelectedLine() -> ServiceLine? {
        guard let line = selectedLine else {
            message = StatusMessage(kind: .failure, text: language.text("Create or choose a line first.", "請先建立或選擇一條路線。"))
            return nil
        }
        return line
    }
}
