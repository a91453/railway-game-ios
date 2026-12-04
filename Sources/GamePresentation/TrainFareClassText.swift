import GameCore

// Decision 1138 (FARE-CLASS): what a train type's fare class and load limit
// are, as the player reads them: two figures on the showroom's card, a line
// under what the type suits, and a line on the line's page. Nothing is kept
// and the world is only read.

public enum TrainFareClassText {
    /// "1.55×" / "1.55 倍": a fare class in thousandths, without the
    /// zeros it does not need ("1×", "1.2×").
    public static func timesText(_ fareClass: Int64, in language: DisplayLanguage) -> String {
        let hundredths = (fareClass + 5) / 10
        var digits = "\(hundredths / 100)"
        let rest = hundredths % 100
        if rest > 0 { digits += "." + (rest % 10 == 0 ? "\(rest / 10)" : (rest < 10 ? "0\(rest)" : "\(rest)")) }
        return language.base == .traditionalChinese ? "\(digits) 倍" : "\(digits)×"
    }

    /// "150%": a load limit in thousandths.
    public static func percentText(_ loadLimit: Int64) -> String {
        "\((loadLimit + 5) / 10)%"
    }

    /// The line under what a type suits (decision 1047's card), or `nil`
    /// for a type that charges the fare itself and fills as every train
    /// did: "Riders pay 1.55× the fare, so fewer ride: best where its
    /// seats fill anyway."
    public static func cardText(_ type: TrainType?, in language: DisplayLanguage) -> String? {
        let fareClass = Train.fareClass(of: type)
        let loadLimit = Train.loadLimit(of: type)
        let times = timesText(fareClass, in: language)
        let percent = percentText(loadLimit)
        if fareClass > Train.standardFareClass {
            return loadLimit <= 1_000
                ? language.text(
                    "Riders pay \(times) the fare and fewer ride. It sells only its seats: best where they fill anyway.",
                    "乘客付 \(times)票價，搭的人會少一些。只賣座位，不能多擠：適合本來就坐得滿的線。"
                )
                : language.text(
                    "Riders pay \(times) the fare and fewer ride: best where its seats fill anyway.",
                    "乘客付 \(times)票價，搭的人會少一些：適合本來就坐得滿的線。"
                )
        }
        if loadLimit > Train.legacyLoadLimit(of: nil) {
            return language.text(
                "At busy hours it crowds to \(percent) of its room, at the ordinary fare.",
                "尖峰時最多可以擠到定員的 \(percent)，票價照一般算。"
            )
        }
        return nil
    }
}

extension GameWorld {
    /// What line `id`'s page says of its trains' fares and room (decision
    /// 1138): "Fares 1.55× on this line's trains · they fill to 100% of
    /// their room", or `nil` for a company that keeps no books, a freight
    /// line, a line with no train, and a line whose trains all charge the
    /// fare itself and fill as every train did.
    public func lineFareClassText(_ id: LineID, in language: DisplayLanguage) -> String? {
        guard accounts.mode == .management, let line = line(id: id), !line.isFreight else { return nil }
        let trains = line.assignedTrains.compactMap { train(id: $0) }
        guard !trains.isEmpty else { return nil }
        let fareClass = Self.meanFareClass(trains.map(\.fareClass))
        let rated = trains.reduce(0) { $0 + $1.ratedCapacity }
        let room = trains.reduce(0) { $0 + $1.capacity }
        let loadLimit = rated > 0 ? room * 1_000 / rated : Train.legacyLoadLimit(of: nil)
        guard fareClass != Train.standardFareClass || trains.contains(where: { $0.loadLimit != Train.legacyLoadLimit(of: $0.type) }) else { return nil }
        let times = TrainFareClassText.timesText(fareClass, in: language)
        let percent = TrainFareClassText.percentText(loadLimit)
        return language.text(
            "Riders of this line's trains pay \(times) the fare · the trains fill to \(percent) of their room",
            "這條線的列車收 \(times)票價 · 最多載到定員的 \(percent)"
        )
    }
}
