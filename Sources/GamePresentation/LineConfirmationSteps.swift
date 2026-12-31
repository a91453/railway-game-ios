import GameCore

// Decision 1944: which steps the new line's card can still take, so that a
// stepper at its end shows its button off instead of taking taps that do
// nothing.

extension LineConfirmation {
    /// Whether the first train can move by `minutes`.
    public func canMoveOpen(by minutes: Int) -> Bool {
        movingOpen(by: minutes).open != open
    }

    /// Whether the last train can move by `minutes`.
    public func canMoveClose(by minutes: Int) -> Bool {
        movingClose(by: minutes).close != close
    }
}

extension LineConfirmationPreview {
    /// Whether `row` can run one train fewer: never under one.
    public func canRemoveTrain(from row: LineConfirmation.Row) -> Bool {
        row.trains > 1
    }

    /// Whether `row` can run one train more: not past the card's most, nor
    /// past what the track holds once the card says so (``trackLimit``).
    public func canAddTrain(to row: LineConfirmation.Row) -> Bool {
        guard row.trains < LineConfirmation.maximumTrains else { return false }
        return trackLimit == nil || row.trains < trainsToBuy
    }
}
