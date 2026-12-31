import GameCore

/// Decision 1890: the one-time line over a line page's train appearance row
/// (decision 1834), once the company has bought a real line whose look this
/// line can wear. Never before: a look the player cannot use yet would read
/// as something to pay for.
public enum TrainAppearanceHint {
    /// The device's setting that says the hint has been seen
    /// (`@AppStorage`).
    public static let seenKey = "hints.trainAppearance.seen"

    /// Whether the page shows it: not seen yet, the row there
    /// (``GameSession/offersTrainAppearance(on:)``), a real line bought
    /// whose look can be chosen now, and not in a lesson or a UI test's
    /// game.
    public static func shows(seen: Bool, offersRow: Bool, wearsBoughtLook: Bool, lessonRuns: Bool, isAutomatedTest: Bool) -> Bool {
        !seen && offersRow && wearsBoughtLook && !lessonRuns && !isAutomatedTest
    }

    public static func text(in language: DisplayLanguage) -> String {
        language.text(
            "Tip: this line's trains can look like those of a real line you bought.",
            "提示：這條線的列車可以換成你收購的真實路線的外觀。"
        )
    }
}

extension GameSession {
    /// Decision 1890: whether `line`'s page shows ``TrainAppearanceHint``.
    public func showsTrainAppearanceHint(on line: LineID, seen: Bool, isAutomatedTest: Bool = false) -> Bool {
        // The menu is worked out only while the hint may still show.
        guard !seen, !isAutomatedTest, !world.acquisitions.isEmpty else { return false }
        return TrainAppearanceHint.shows(
            seen: seen, offersRow: offersTrainAppearance(on: line), wearsBoughtLook: canWearBoughtLook(on: line),
            lessonRuns: tutorial != nil || lesson != nil, isAutomatedTest: isAutomatedTest
        )
    }

    /// Whether an appearance `line` can be given now is a bought real
    /// line's, rather than one the map unlock alone opened.
    private func canWearBoughtLook(on line: LineID) -> Bool {
        let bought = TrainAppearanceOverrideEngine.acquiredRealLineIDs(in: world)
        guard !bought.isEmpty, let menu = trainAppearanceMenu(for: line) else { return false }
        return menu.availableOptions.contains { $0.option.isUnlocked(by: bought) }
    }
}
