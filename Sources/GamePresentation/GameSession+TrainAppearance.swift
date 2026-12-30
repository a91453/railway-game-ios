import GameCore

// Decision 1834: the appearance a player chooses for a line's trains. Only
// how they are drawn: no command, nothing in the save. The rules (which
// appearances suit a line, which are unlocked) are
// ``TrainAppearanceOverrideEngine``'s.

/// Decision 1834: the set each train on a line with a chosen appearance is
/// drawn as, kept until a choice, an entitlement or one of those lines
/// changes, so neither a tick nor a frame looks the catalogue up again.
struct TrainAppearanceTable {
    /// A line with a choice, and what of it the answer depends on.
    struct Wearer: Equatable {
        let target: TrainAppearanceLineTarget
        let trains: [TrainID]
    }

    /// ``GameSession/trainAppearanceRevision`` it was made at.
    let revision: Int
    /// The lines with a choice, in order.
    let lines: [LineID]
    let acquisitions: [LineAcquisition]
    let wearers: [Wearer]
    let keys: [TrainID: String]
    /// How many tables the session has made, this one included.
    let build: Int
}

extension GameSession {
    private typealias Engine = TrainAppearanceOverrideEngine

    /// Whether the line page offers `line` another appearance: a passenger
    /// line the company laid itself, or a real line it bought that has a
    /// look of its own to choose (decision 2450: the forest railway's two;
    /// any other keeps its own trains), and a record on the device this
    /// build can write.
    public func offersTrainAppearance(on line: LineID) -> Bool {
        guard canChangeTrainAppearance, let target = appearanceTarget(of: line) else { return false }
        if target.isCustomLine { return !target.isFreightLine }
        return TrainAppearanceOverrideRegistry.catalog.contains { $0.compatibility.isCompatible(with: target) }
    }

    /// `false` while the device's record is one a newer build wrote, which
    /// this one must not write over.
    var canChangeTrainAppearance: Bool {
        trainAppearancePreferences.schemaVersion <= TrainAppearancePreferenceSnapshot.currentSchemaVersion
    }

    /// What `line`'s trains are drawn as now: the player's choice, or their
    /// own with the reason when a choice is kept but cannot be used.
    public func trainAppearance(of line: LineID) -> TrainAppearanceResolution? {
        appearanceTarget(of: line).map {
            Engine.resolvedAppearance(
                for: $0, preferences: trainAppearancePreferences, entitlement: trainAppearanceEntitlement,
                acquiredRealLineIDs: Engine.acquiredRealLineIDs(in: world)
            )
        }
    }

    /// The picker's rows for `line`, this map's region first.
    public func trainAppearanceMenu(for line: LineID) -> TrainAppearanceMenuSnapshot? {
        appearanceTarget(of: line).map {
            Engine.menuSnapshot(
                for: $0, preferences: trainAppearancePreferences, entitlement: trainAppearanceEntitlement,
                acquiredRealLineIDs: Engine.acquiredRealLineIDs(in: world)
            )
        }
    }

    /// The key of the picture of `line`'s trains (``TrainPortrait``) as they
    /// look now, or with `asDefault` as they look with nothing chosen.
    public func trainAppearancePortraitKey(for line: LineID, asDefault: Bool = false) -> String? {
        if !asDefault, let worn = trainAppearance(of: line)?.effectiveTrainSetKey { return worn }
        guard let train = world.line(id: line)?.assignedTrains.first.flatMap({ world.train(id: $0) }) else { return nil }
        return TrainPortrait.key(type: train.type, performance: train.performance)
    }

    /// Draws `line`'s trains as the appearance `id`. One that is locked, does
    /// not suit the line or is not in the catalogue changes nothing; the
    /// verdict says why. `nil` when `line` has no appearance to choose.
    @discardableResult
    public func chooseTrainAppearance(_ id: String, on line: LineID) -> TrainAppearanceGateVerdict? {
        guard canChangeTrainAppearance, let target = appearanceTarget(of: line) else { return nil }
        let result = Engine.applyOverride(
            appearanceID: id, to: target, in: trainAppearancePreferences, entitlement: trainAppearanceEntitlement,
            acquiredRealLineIDs: Engine.acquiredRealLineIDs(in: world)
        )
        if result.didApply { keepTrainAppearances(result.preferences) }
        return result.verdict
    }

    /// `line`'s trains as their own again.
    public func restoreDefaultTrainAppearance(on line: LineID) {
        guard canChangeTrainAppearance else { return }
        keepTrainAppearances(Engine.clearOverride(for: line, in: trainAppearancePreferences))
    }

    private func keepTrainAppearances(_ chosen: TrainAppearancePreferenceSnapshot) {
        // As the paints (decision 983): a line that is gone drops its record
        // at the next choice.
        let kept = Engine.prunedPreferences(chosen, existingLineIDs: Set(world.lines.map(\.id)))
        guard kept != trainAppearancePreferences else { return }
        trainAppearancePreferences = kept
        trainAppearanceRevision &+= 1
        trainAppearanceChanged?(kept)
    }

    /// The launcher's record of the game's row, as the game opens.
    func takeTrainAppearances(_ preferences: TrainAppearancePreferenceSnapshot) {
        guard preferences != trainAppearancePreferences else { return }
        trainAppearancePreferences = preferences
        trainAppearanceRevision &+= 1
    }

    /// What the launcher's purchases unlock, on a map of `region`. A choice
    /// they no longer cover stays recorded and is drawn again once they do.
    func setTrainAppearanceAccess(_ entitlement: TrainAppearanceEntitlementContext, region: IAPRegion?) {
        guard entitlement != trainAppearanceEntitlement || region != trainAppearanceRegion else { return }
        trainAppearanceEntitlement = entitlement
        trainAppearanceRegion = region
        trainAppearanceRevision &+= 1
    }

    /// The set (``Map3DTrainSet/key``) the 3D map draws each train on a line
    /// with a chosen appearance as (``Map3DTrains/Heights/wearing(_:)``);
    /// a train not here is drawn as its own.
    public var trainAppearanceSetKeys: [TrainID: String] {
        guard !trainAppearancePreferences.isEmpty else {
            trainAppearanceTable = nil
            return [:]
        }
        let world = map3DWorld
        let last = trainAppearanceTable.flatMap { $0.revision == trainAppearanceRevision ? $0 : nil }
        let lines = last?.lines ?? trainAppearancePreferences.overridesByLineID.keys.sorted()
        let wearers = lines.compactMap { id -> TrainAppearanceTable.Wearer? in
            guard let target = Engine.lineTarget(for: id, in: world, region: trainAppearanceRegion) else { return nil }
            return .init(target: target, trains: world.line(id: id)?.assignedTrains ?? [])
        }
        if let last, last.wearers == wearers, last.acquisitions == world.acquisitions { return last.keys }
        let acquired = Engine.acquiredRealLineIDs(in: world)
        var keys: [TrainID: String] = [:]
        for wearer in wearers {
            guard let key = Engine.resolvedAppearance(
                for: wearer.target, preferences: trainAppearancePreferences, entitlement: trainAppearanceEntitlement, acquiredRealLineIDs: acquired
            ).effectiveTrainSetKey else { continue }
            for train in wearer.trains { keys[train] = key }
        }
        trainAppearanceTable = TrainAppearanceTable(
            revision: trainAppearanceRevision, lines: lines, acquisitions: world.acquisitions, wearers: wearers, keys: keys,
            build: (trainAppearanceTable?.build ?? 0) + 1
        )
        return keys
    }

    private func appearanceTarget(of line: LineID) -> TrainAppearanceLineTarget? {
        Engine.lineTarget(for: line, in: world, region: trainAppearanceRegion)
    }
}
