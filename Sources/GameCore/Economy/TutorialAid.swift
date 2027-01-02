// Decision 2558: the help a tutorial gives a player who has spent all the
// cash and has no train to earn more. Who gets it and when is the
// tutorial's to say (GamePresentation, `TutorialAid.swift`); here only how
// it reaches the company.

extension GameWorld {
    /// Raises the cash to `target` and returns what that took: nothing when
    /// the company has as much already or its funds are unlimited.
    ///
    /// Like the cash a game starts with, it is the company's own money: not
    /// income, so it is in no statement, no tax counts it, and a goal that
    /// waits for fares does not take it for one. It writes no ledger row, so
    /// saves hold nothing new.
    @discardableResult
    public mutating func grantTutorialAid(upTo target: Money) -> Money {
        guard !economy.unlimitedFunds, target > economy.balance, target.amount <= Self.maximumBalance else { return .zero }
        let aid = target - economy.balance
        economy.earn(aid)
        return aid
    }
}
