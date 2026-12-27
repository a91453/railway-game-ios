import GameCore

// Decision 2303 (build 185's playtest: a player could not find where to
// make a line's trains longer). Changing only the cars was there, behind a
// change of type or a train taken off the track. The line's page and the
// train's card now both offer it, and say before it is done what it makes
// of the trains, what it costs and what it cannot do. GameCore's rules are
// the ones it always had: cars added are paid for, cars taken off bring
// nothing back, and a train on a trip keeps its cars until it waits for
// its next one.

/// What changing how many cars some trains have would do, worked out before
/// it is done: a line's trains, or one train.
public struct TrainCarsPlan: Hashable, Sendable {
    /// What it changes.
    public enum Scope: Hashable, Sendable {
        case line(LineID)
        case train(TrainID)
    }

    /// The platform that is too short for the trains.
    public struct ShortPlatform: Hashable, Sendable {
        public let station: String
        /// The most cars that stand inside a platform at every stop.
        public let cars: Int
        /// Whether the trains stop there all the same, the last car past the
        /// end, rather than not at all (``ShortPlatformCall/overhangs``).
        public let overhangs: Bool
    }

    public let scope: Scope
    /// The cars asked for, a train.
    public let target: Int
    /// The cars the trains have now: those that change, or where none does,
    /// all of them.
    public let current: ClosedRange<Int>
    /// How many trains change now.
    public let changing: Int
    /// How many have other cars but are on a trip, and stay as they are.
    public let running: Int
    /// How many have the cars asked for already.
    public let matching: Int
    /// What the cars added cost in all; nothing where cars are taken off.
    public let cost: Money
    /// How many per cent more (or, negative, fewer) riders each train that
    /// changes carries.
    public let capacityPercent: Int
    public let shortPlatform: ShortPlatform?
    /// Whether every one of the trains is on a trip.
    public let isOnTrip: Bool
    /// Whether the cash in hand pays ``cost``.
    public let isAffordable: Bool
    /// Whether it is asked twice: it takes much of the cash, or takes cars
    /// off, which bring nothing back.
    public let needsConfirmation: Bool

    /// Whether some train loses cars.
    public var removesCars: Bool { current.upperBound > target }
    /// Whether any train has other cars than those asked for.
    public var asksForChange: Bool { changing + running > 0 }

    /// Asked twice from this share of the cash up: a fifth.
    static let costlyShare: Int64 = 5
}

extension TrainCarsPlan {
    /// The number between − and +: the cars asked for once the player has
    /// chosen some, else those the trains have, "4–6 節" where they differ.
    public func countText(chosen: Bool, in language: DisplayLanguage) -> String {
        guard !chosen, asksForChange else { return Self.carsText(target, in: language) }
        return Self.carsText(min(current.lowerBound, target), max(current.upperBound, target), in: language)
    }

    /// "4 節 → 6 節｜單列運能 +50%｜費用 $1,200", or how many cars they have
    /// while no other number is asked for.
    public func changeText(in language: DisplayLanguage) -> String {
        let from = Self.carsText(current.lowerBound, current.upperBound, in: language)
        guard asksForChange else { return from }
        var parts = [language.text("\(from) → \(Self.carsText(target, in: language))", "\(from) → \(Self.carsText(target, in: language))")]
        guard changing > 0 else { return parts[0] }
        let percent = capacityPercent > 0 ? "+\(capacityPercent)%" : capacityPercent < 0 ? "−\(-capacityPercent)%" : "0%"
        parts.append(language.text("capacity a train \(percent)", "單列運能 \(percent)"))
        if cost > .zero || !removesCars { parts.append(language.text("cost \(cost.moneyText)", "費用 \(cost.moneyText)")) }
        if removesCars { parts.append(language.text("no refund", "不退費")) }
        return parts.joined(separator: language.text(" · ", "｜"))
    }

    /// Why the one train it is about cannot change now, or `nil`.
    public func onTripText(in language: DisplayLanguage) -> String? {
        guard case .train = scope, isOnTrip else { return nil }
        return language.text(
            "It is on a trip. Its cars can change while it waits at a station for its next one.",
            "列車正在行駛，等它在站上等下一趟時就能改。"
        )
    }

    /// Which trains change now and which do not, or why none can.
    public func scopeText(in language: DisplayLanguage) -> String? {
        guard asksForChange else { return nil }
        guard case .line = scope else { return onTripText(in: language) }
        guard changing > 0 else {
            return language.text(
                "All that would change are on a trip (\(running)). Try again while one waits at a station.",
                "要改的 \(running) 列都在行駛，現在改不了；等有列車在站上等下一趟時再按。"
            )
        }
        var text = language.text("Changes \(changing) \(changing == 1 ? "train" : "trains") now.", "現在會改 \(changing) 列。")
        if running > 0 {
            text += language.text(
                " \(running) on a trip \(running == 1 ? "stays as it is" : "stay as they are").",
                "\(running) 列正在行駛，維持原樣。"
            )
        }
        return text
    }

    /// What the platforms have to say about trains this long.
    public func platformText(in language: DisplayLanguage) -> String? {
        guard asksForChange, let shortPlatform else { return nil }
        let (name, fit) = (shortPlatform.station, Self.carsText(shortPlatform.cars, in: language))
        return shortPlatform.overhangs
            ? language.text(
                "The platforms at \(name) take \(fit): the last car would stop past the end.",
                "\(name)的月台只夠停 \(fit)，最後一節會停在月台外。"
            )
            : language.text(
                "The platforms at \(name) take \(fit): longer trains cannot stop there. Lengthen them first.",
                "\(name)的月台只夠停 \(fit)，再長就停不了，請先加長月台。"
            )
    }

    /// The button's words; `confirming` once it has been pressed.
    public func actionTitle(confirming: Bool, in language: DisplayLanguage) -> String {
        let cars = Self.carsText(target, in: language)
        guard confirming else { return language.text("Change to \(cars)", "改成 \(cars)") }
        if cost > .zero {
            return language.text("Press again to pay \(cost.moneyText)", "再按一次，花費 \(cost.moneyText)")
        }
        return language.text("Press again: no refund", "再按一次，不退費")
    }

    /// "4–6 cars", or as the next where both are the same.
    private static func carsText(_ fewest: Int, _ most: Int, in language: DisplayLanguage) -> String {
        fewest == most ? carsText(most, in: language) : language.text("\(fewest)–\(most) cars", "\(fewest)–\(most) 節")
    }

    /// "1 car", "6 cars", 「6 節」.
    static func carsText(_ cars: Int, in language: DisplayLanguage) -> String {
        cars == 1 ? language.text("1 car", "1 節") : language.text("\(cars) cars", "\(cars) 節")
    }
}

/// The second press a costly change of cars waits for, in the same place as
/// the first.
public struct TrainCarsConfirmation: Hashable, Sendable {
    private var pressed: TrainCarsPlan?

    public init() {}

    /// Whether `plan` waits for its second press: what was pressed first
    /// asked for the same cars, and no less than it costs now.
    public func isWaiting(for plan: TrainCarsPlan) -> Bool {
        guard plan.needsConfirmation, let pressed else { return false }
        return pressed.scope == plan.scope && pressed.target == plan.target && plan.cost <= pressed.cost
    }

    /// The button pressed for `plan`: whether to do it now.
    public mutating func press(_ plan: TrainCarsPlan) -> Bool {
        // What the cash does not pay is refused at once, not asked twice.
        if !plan.needsConfirmation || !plan.isAffordable || isWaiting(for: plan) {
            pressed = nil
            return true
        }
        pressed = plan
        return false
    }
}

extension GameWorld {
    /// What `cars` cars would do for the trains of `scope`; with none named,
    /// the most cars any of them has.
    public func trainCarsPlan(for scope: TrainCarsPlan.Scope, to cars: Int?) -> TrainCarsPlan? {
        switch scope {
        case .line(let id): trainCarsPlan(ofLine: id, to: cars ?? line(id: id)?.assignedTrains.compactMap { train(id: $0)?.cars }.max() ?? 1)
        case .train(let id): trainCarsPlan(ofTrain: id, to: cars ?? train(id: id)?.cars ?? 1)
        }
    }

    /// What re-forming line `id`'s trains into `cars` cars would do, or
    /// `nil` for a line with no train.
    public func trainCarsPlan(ofLine id: LineID, to cars: Int) -> TrainCarsPlan? {
        guard let line = line(id: id) else { return nil }
        return trainCarsPlan(of: line.assignedTrains.compactMap { train(id: $0) }, scope: .line(id), to: cars)
    }

    /// What giving train `id` `cars` cars would do.
    public func trainCarsPlan(ofTrain id: TrainID, to cars: Int) -> TrainCarsPlan? {
        guard let train = train(id: id) else { return nil }
        return trainCarsPlan(of: [train], scope: .train(id), to: cars)
    }

    private func trainCarsPlan(of trains: [Train], scope: TrainCarsPlan.Scope, to cars: Int) -> TrainCarsPlan? {
        let target = min(max(cars, Train.minimumCars), Train.maximumCars)
        let different = trains.filter { $0.cars != target }
        let changing = different.filter { $0.execution == nil }
        let shown = (changing.isEmpty ? different.isEmpty ? trains : different : changing).map(\.cars)
        guard let fewest = shown.min(), let most = shown.max() else { return nil }
        let cost = changing.reduce(Money.zero) { $0 + carsCost(of: $1, to: target) }
        let before = changing.reduce(Int64(0)) { $0 + Int64($1.cars) * $1.ratedCapacityPerCar }
        let after = changing.reduce(Int64(0)) { $0 + Int64(target) * $1.ratedCapacityPerCar }
        let short = different.lazy.compactMap { shortPlatformCall(ofTrain: $0.id, cars: target) }.first
        let takesMuch = cost > .zero && !economy.unlimitedFunds
            && cost.amount >= max(economy.balance.amount, 0) / TrainCarsPlan.costlyShare
        return TrainCarsPlan(
            scope: scope, target: target, current: fewest...most,
            changing: changing.count, running: different.count - changing.count, matching: trains.count - different.count,
            cost: cost, capacityPercent: before > 0 ? Int((Double(after - before) * 100 / Double(before)).rounded()) : 0,
            shortPlatform: short.map { .init(station: stationName($0.station), cars: $0.cars, overhangs: $0.overhangs) },
            isOnTrip: trains.allSatisfy { $0.execution != nil }, isAffordable: cost <= .zero || economy.canAfford(cost),
            needsConfirmation: takesMuch || changing.contains { $0.cars > target }
        )
    }

    /// What `GameWorld.setTrainCars(_:to:)` charges for `train`'s cars up to
    /// `cars`.
    private func carsCost(of train: Train, to cars: Int) -> Money {
        guard cars > train.cars else { return .zero }
        let each = rollingStockEconomics ? RollingStock.pricing(of: train.type).eachCar : economy.costs.car
        let (plain, overflow) = each.amount.multipliedReportingOverflow(by: Int64(cars - train.cars))
        return overflow ? Money(.max) : ruleModifiers.constructionCost(Money(plain))
    }
}

extension GameSession {
    /// Does what `plan` shows.
    public func changeCars(_ plan: TrainCarsPlan) {
        switch plan.scope {
        case .line(let id):
            guard selectedLineID == id else { return }
            changeSelectedLineCars(to: plan.target)
        case .train(let id): changeTrainCars(id, to: plan.target)
        }
    }

    /// Re-forms the selected line's waiting trains into `cars` cars, each
    /// keeping its type (``reformSelectedLine(type:cars:)``). Where the cash
    /// does not pay for all of them, none changes and the message leads to
    /// the finances.
    public func changeSelectedLineCars(to cars: Int) {
        guard let line = selectedLine, let plan = world.trainCarsPlan(ofLine: line.id, to: cars) else { return }
        if refusesForCash(plan, doing: .reformLine(line.id, type: nil, cars: plan.target, language: language)) { return }
        reformSelectedLine(type: nil, cars: plan.target)
    }

    /// Gives train `id` `cars` cars wherever it is: off the track as
    /// ``setSelectedTrainCars(_:)`` does; on the track, when it is not on a
    /// trip, taken off, changed and put back where it stood (on a line, back
    /// on its service, at the start of the line when there is no room where
    /// it stood); on a trip, refused with a word on when.
    public func changeTrainCars(_ id: TrainID, to cars: Int) {
        guard let train = world.train(id: id), let plan = world.trainCarsPlan(ofTrain: id, to: cars), plan.asksForChange else { return }
        if train.execution != nil {
            message = StatusMessage(kind: .failure, text: language.text(
                "\(train.name) is on a trip: change its cars when it waits for its next one.",
                "\(train.name) 正在行駛，等它在站上等下一趟時再改節數。"
            ))
            return
        }
        let edit: PlayerCommand.Edit = train.position == nil ? .setTrainCars(id, cars: plan.target) : .refitTrainCars(id, cars: plan.target)
        if refusesForCash(plan, doing: edit) { return }
        perform(edit) { _, before, world in
            let count = Train.carsText(plan.target, in: language)
            let paid = before.economy.balance - world.economy.balance
            let short = world.shortPlatformCall(ofTrain: id).map { short in
                language.text(" ", "") + world.shortPlatformText(short, in: language) + language.text(".", "。")
            } ?? ""
            guard paid > .zero else { return language.text("\(train.name) now has \(count).", "\(train.name) 現在有 \(count)。") + short }
            return language.text("\(train.name) now has \(count), for \(paid.moneyText).", "\(train.name) 現在有 \(count)，花費 \(paid.moneyText)。") + short
        }
    }

    /// Whether the cash does not pay for `plan`: says so, with the way to the
    /// finances.
    private func refusesForCash(_ plan: TrainCarsPlan, doing edit: PlayerCommand.Edit) -> Bool {
        guard plan.changing > 0, !plan.isAffordable, let text = shortfallText(plan.cost, doing: .edit(edit)) else { return false }
        message = StatusMessage(kind: .failure, text: text, fundsNeeded: plan.cost, opensFinances: true)
        return true
    }
}
