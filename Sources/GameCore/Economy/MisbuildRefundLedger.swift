// What was paid lately for track, stations and the company's buildings
// (decision 1800; native), so that one taken down soon after it was built
// by mistake gives part of its price back.

/// The payments a world still remembers for ``WorldRuleModifiers/misbuildRefundWindowSeconds``,
/// by the game's clock. Empty while that is 0.
public struct MisbuildRefundLedger: Hashable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        /// A track edge, by its number.
        case track
        /// A station, by its ID.
        case station
        /// A building of the company's, by its ID.
        case building

        var assetKind: AssetRecord.Kind {
            switch self {
            case .track: .track
            case .station: .station
            case .building: .building
            }
        }
    }

    /// One payment. A track edge lengthened later has one more.
    public struct Entry: Hashable, Codable, Sendable {
        public let kind: Kind
        public let owner: Int
        /// When it was paid.
        public let paidAt: GameTime
        /// What left the company's cash.
        public let paid: Money
    }

    /// In the order paid.
    public private(set) var entries: [Entry] = []

    public init() {}

    public var isEmpty: Bool { entries.isEmpty }

    mutating func record(_ kind: Kind, owner: Int, paid: Money, at now: GameTime) {
        // All together no more than the asset records may cost.
        let room = entries.reduce(CompanyAccounts.maximumAssetCost) { $0 - $1.paid.amount }
        let kept = min(paid, Money(room))
        guard kept > .zero else { return }
        entries.append(Entry(kind: kind, owner: owner, paidAt: now, paid: kept))
    }

    /// What was paid for `owner` no more than `window` seconds before
    /// `now`, together; `nil` when nothing was.
    func paid(for kind: Kind, owner: Int, at now: GameTime, window: Int) -> Money? {
        let live = entries.filter { $0.kind == kind && $0.owner == owner && Self.isLive($0, at: now, window: window) }
        return live.isEmpty ? nil : live.reduce(.zero) { $0 + $1.paid }
    }

    /// Forgets what was paid for `owner`: it is gone.
    mutating func forget(_ kind: Kind, owner: Int) {
        entries.removeAll { $0.kind == kind && $0.owner == owner }
    }

    /// Forgets the payments the window has closed on.
    mutating func prune(at now: GameTime, window: Int) {
        guard !entries.isEmpty else { return }
        entries.removeAll { !Self.isLive($0, at: now, window: window) }
    }

    /// Shares the payments for track edge `edge` between the two it was
    /// split into, by length, as its asset record is
    /// (``GameWorld/splitTrackAsset(_:into:_:)``).
    mutating func splitTrack(_ edge: Int, into first: (edge: Int, length: Int64), _ second: (edge: Int, length: Int64)) {
        guard entries.contains(where: { $0.kind == .track && $0.owner == edge }) else { return }
        entries = entries.flatMap { entry -> [Entry] in
            guard entry.kind == .track, entry.owner == edge else { return [entry] }
            let share = AssetRecord.share(of: entry.paid, numerator: first.length, denominator: first.length + second.length)
            return [(first.edge, share), (second.edge, entry.paid - share)].compactMap { owner, paid in
                paid > .zero ? Entry(kind: .track, owner: owner, paidAt: entry.paidAt, paid: paid) : nil
            }
        }
    }

    private static func isLive(_ entry: Entry, at now: GameTime, window: Int) -> Bool {
        guard window > 0 else { return false }
        let (age, overflow) = now.seconds.subtractingReportingOverflow(entry.paidAt.seconds)
        return !overflow && age >= 0 && age <= Int64(window)
    }
}

extension MisbuildRefundLedger: Codable {
    public init(from decoder: any Decoder) throws {
        entries = try decoder.singleValueContainer().decode([Entry].self)
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(entries)
    }
}

extension GameWorld {
    /// What demolishing `owner` now would give back, or `nil` when it was
    /// not paid for within the window.
    func misbuildRefund(for kind: MisbuildRefundLedger.Kind, owner: Int) -> Money? {
        guard !misbuildRefundLedger.isEmpty else { return nil }
        return misbuildRefundLedger.paid(for: kind, owner: owner, at: clock.now, window: ruleModifiers.misbuildRefundWindowSeconds)
            .map(ruleModifiers.misbuildRefund(of:))
    }

    /// Remembers that `paid` left the cash for `owner` now. Nothing did
    /// with unlimited funds (the state's track among it, decision 828).
    mutating func recordMisbuildPayment(_ kind: MisbuildRefundLedger.Kind, owner: Int, paid: Money) {
        let window = ruleModifiers.misbuildRefundWindowSeconds
        guard window > 0, paid > .zero, !economy.unlimitedFunds else { return }
        misbuildRefundLedger.prune(at: clock.now, window: window)
        misbuildRefundLedger.record(kind, owner: owner, paid: paid, at: clock.now)
    }

    /// Takes demolished `owner` off the books: written off
    /// (``disposeAsset(_:owner:)``), or within the window its refund is
    /// received, once, and booked as a sale's is, so the loss is the book
    /// value less the refund. Free play is paid back too, as it paid.
    mutating func demolishAsset(_ kind: MisbuildRefundLedger.Kind, owner: Int) {
        let refund = misbuildRefund(for: kind, owner: owner) ?? .zero
        misbuildRefundLedger.forget(kind, owner: owner)
        guard refund > .zero else { return disposeAsset(kind.assetKind, owner: owner) }
        if accounts.mode == .management {
            sellAsset(kind.assetKind, owner: owner, for: refund)
        } else {
            disposeAsset(kind.assetKind, owner: owner)
            economy.earn(refund)
        }
    }

    /// Why the payments remembered break a rule, or `nil`.
    func misbuildRefundProblem() -> String? {
        let entries = misbuildRefundLedger.entries
        guard zip(entries, entries.dropFirst()).allSatisfy({ $0.paidAt <= $1.paidAt }), entries.last.map({ $0.paidAt <= clock.now }) ?? true,
              entries.allSatisfy({ $0.paid > .zero && $0.paid.amount <= CompanyAccounts.maximumAssetCost })
        else { return "Payments that may be refunded are listed in the order paid, none after now, each of an amount within bounds." }
        var total: Int64 = 0
        for entry in entries {
            let exists = switch entry.kind {
            case .track: network.edge(.edge(entry.owner)) != nil
            case .station: station(id: StationID(rawValue: entry.owner)) != nil
            case .building: placedBuilding(id: PlacedBuildingID(rawValue: entry.owner)) != nil
            }
            guard exists else { return "A payment that may be refunded names a \(entry.kind.rawValue) that does not exist." }
            let (sum, overflow) = total.addingReportingOverflow(entry.paid.amount)
            guard !overflow, sum <= CompanyAccounts.maximumAssetCost else { return "The payments that may be refunded are out of range." }
            total = sum
        }
        return nil
    }
}
