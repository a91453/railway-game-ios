import GameCore

/// Decision 2258: what the seat picker shows of a train: its cars, and one
/// car's window seats as they lie while the train runs now, its front at the
/// top and its left on the left.
public struct Map3DWindowSeatPicker: Hashable, Sendable {
    public let consist: Map3DWindowSeatConsist
    /// The sea and the evening sun on each side, as the train runs.
    public let outlook: Map3DWindowSeatOutlook
    /// How full the train is, in thousandths.
    public let loadPermille: Int

    public init(consist: Map3DWindowSeatConsist, outlook: Map3DWindowSeatOutlook = .init(), loadPermille: Int = 0) {
        self.consist = consist
        self.outlook = outlook
        self.loadPermille = loadPermille
    }

    /// `nil` for a train with no seats (``Map3DWindowSeatConsist/init(train:in:)``).
    public init?(train: Train, in world: GameWorld, outlook: Map3DWindowSeatOutlook = .init()) {
        guard let consist = Map3DWindowSeatConsist(train: train, in: world) else { return nil }
        let load = world.trainLoadInfo(of: train.id)
        self.init(consist: consist, outlook: outlook, loadPermille: Map3DPassengerWindowSeatEngine.effectiveLoadPermille(
            onboardPassengers: Int(load?.passengerCount ?? 0), ratedCapacity: Int(load?.capacity ?? 0)))
    }

    // MARK: Cars

    public struct Car: Identifiable, Hashable, Sendable {
        /// The car's own index, car 1 is 0, whichever way the train runs.
        public let id: Int
        public let isLocomotive: Bool
    }

    /// The cars, the leading one first.
    public var cars: [Car] {
        (0..<consist.carCount).map {
            let car = consist.travelIndex(ofCar: $0)
            return Car(id: car, isLocomotive: consist.isLocomotive(car: car))
        }
    }

    /// The car shown first: the one the player sits in, else the middle one.
    public func firstCar(for seat: Map3DPassengerWindowSeatSelection?) -> Int {
        seat.map { consist.fitted($0).carIndex } ?? consist.middleCar
    }

    // MARK: Seats

    /// The two window seats of one row.
    public struct Row: Identifiable, Equatable, Sendable {
        public let id: Int
        public let left: Seat
        public let right: Seat
    }

    public struct Seat: Equatable, Sendable {
        let slot: Map3DWindowSeatSlot

        public var selection: Map3DPassengerWindowSeatSelection { .init(carIndex: slot.carIndex, bayIndex: slot.bayIndex, side: slot.side) }
        public var code: String { slot.seatCode }
        public var isTaken: Bool { slot.isOccupied }

        /// Decision 2064's words for it, for VoiceOver.
        public func summary(in language: DisplayLanguage) -> String {
            let locale: Map3DSeatTextLocale = switch language {
            case .english: .en
            case .traditionalChinese: .zhHant
            case .japanese: .ja
            }
            return Map3DPassengerWindowSeatEngine.accessibilitySummary(slot: slot, locale: locale)
        }
    }

    /// The seats of car `car`, the front row first.
    public func rows(ofCar car: Int) -> [Row] {
        // Row by row from car 1's end, the car's own left and right.
        let slots = map(ofCar: car).seats
        let rows = stride(from: 0, to: slots.count - 1, by: 2).map { index in
            let pair = [slots[index], slots[index + 1]]
            let leftFirst = pair[0].effectiveWindowSide == .left
            return Row(id: pair[0].bayIndex, left: Seat(slot: pair[leftFirst ? 0 : 1]), right: Seat(slot: pair[leftFirst ? 1 : 0]))
        }
        return consist.isReversed ? rows.reversed() : rows
    }

    /// The best free seat of car `car`: the side with the view, facing
    /// ahead, away from the doors.
    public func recommended(inCar car: Int) -> Map3DPassengerWindowSeatSelection {
        Seat(slot: map(ofCar: car).recommendedVacant).selection
    }

    /// What there is to see from `side` of the train as it runs.
    public func hint(_ side: Map3DWindowSide) -> Map3DScenicWindowHint {
        let hints = outlook.hints(isReversed: consist.isReversed)
        return side == .left ? hints.travelLeft : hints.travelRight
    }

    private func map(ofCar car: Int) -> Map3DCarSeatMap {
        Map3DPassengerWindowSeatEngine.buildCarSeatMap(
            trainSeed: consist.trainSeed, stopSequenceIndex: consist.stopSequence, profile: consist.profile,
            carIndex: consist.fitted(.init(carIndex: car, bayIndex: 0, side: .left)).carIndex, loadPermille: loadPermille,
            isReversed: consist.isReversed, seatsAlignedToTravel: consist.seatsAlignedToTravel,
            scenicHints: outlook.hints(isReversed: consist.isReversed))
    }
}

// MARK: - Words

extension Map3DWindowSeatPicker {
    public static func title(in language: DisplayLanguage) -> String {
        language.text("Choose a Seat", "選靠窗座位")
    }

    public static func buttonHint(in language: DisplayLanguage) -> String {
        language.text("Pick a car and a window seat to look out from.", "選一節車廂和靠窗座位，從那裡看窗外。")
    }

    public static func carTitle(_ car: Int, in language: DisplayLanguage) -> String {
        language.text("Car \(car + 1)", "第 \(car + 1) 節")
    }

    public static func locomotiveTitle(in language: DisplayLanguage) -> String {
        language.text("Locomotive", "機車")
    }

    public static func frontTitle(in language: DisplayLanguage) -> String {
        language.text("Front of the train", "列車前方")
    }

    public static func sideTitle(_ side: Map3DWindowSide, in language: DisplayLanguage) -> String {
        (side == .left ? Map3DFollow.WindowSide.left : .right).text(in: language)
    }

    /// `nil` where there is nothing to point out.
    public static func hintTitle(_ hint: Map3DScenicWindowHint, in language: DisplayLanguage) -> String? {
        switch hint {
        case .none: nil
        case .ocean: language.text("Sea side", "靠海側")
        case .sunset: language.text("Sunset side", "夕陽側")
        case .oceanAndSunset: language.text("Sea and sunset side", "靠海、夕陽側")
        }
    }

    public static func takenTitle(in language: DisplayLanguage) -> String { language.text("Taken seat", "有人坐") }
    public static func freeTitle(in language: DisplayLanguage) -> String { language.text("Free seat", "空位") }
    public static func yoursTitle(in language: DisplayLanguage) -> String { language.text("Your seat", "你的座位") }

    public static func recommendTitle(in language: DisplayLanguage) -> String {
        language.text("Best Free Seat", "選最佳空位")
    }

    public static func resetTitle(in language: DisplayLanguage) -> String {
        language.text("Default Window", "回到預設車窗")
    }
}
