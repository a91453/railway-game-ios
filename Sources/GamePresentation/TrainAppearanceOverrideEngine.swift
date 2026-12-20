// Decision 1654 (docs/decisions/1654.md): deterministic presentation-layer
// engine and lightweight preference persistence for the "Real Train Appearance
// Picker" (D1).
//
// Rules enforced:
// - Free single region: allows applying acquired real-line appearances from
//   the player's entitled region onto compatible custom lines in that region;
//   unacquired real lines and cross-region appearances are locked.
// - All-regions unlock (`allRegionsBundle` active): allows cross-region mix of
//   any acquired real-line appearance onto any compatible custom line;
//   unacquired real lines remain locked.
// - Safe revocation / fallback: Family Sharing exit, bundle refund/downgrade,
//   free-region switch, missing acquisition, incompatible line/type, or retired
//   appearance IDs safely fall back to the system default appearance without
//   crashing or deleting valid same-region preferences.
// - Pure presentation layer: never mutates `GameCore` or save format v130.

import Foundation
import GameCore

/// Resolved effective appearance for one custom line at render or menu time.
public struct TrainAppearanceResolution: Sendable, Equatable, Hashable, Codable {
    public var lineID: LineID
    /// Raw appearance ID currently recorded in preferences (`nil` when unset).
    public var storedAppearanceID: String?
    /// Active appearance option when allowed (`nil` means system default).
    public var effectiveOption: TrainAppearanceOption?
    /// Gate verdict for the stored override (`nil` when no override is configured).
    public var verdict: TrainAppearanceGateVerdict?
    /// Non-nil when a stored override safely fell back to the system default.
    public var fallbackReason: TrainAppearanceFallbackReason?

    public init(
        lineID: LineID,
        storedAppearanceID: String?,
        effectiveOption: TrainAppearanceOption?,
        verdict: TrainAppearanceGateVerdict?,
        fallbackReason: TrainAppearanceFallbackReason?
    ) {
        self.lineID = lineID
        self.storedAppearanceID = storedAppearanceID
        self.effectiveOption = effectiveOption
        self.verdict = verdict
        self.fallbackReason = fallbackReason
    }

    /// `Map3DTrainSet.key` to render for this custom line, or `nil` for default rendering.
    public var effectiveTrainSetKey: String? {
        effectiveOption?.trainSetKey
    }

    public var usesSystemDefault: Bool {
        effectiveOption == nil
    }

    public var didFallbackToSystemDefault: Bool {
        verdict == .fallbackToSystemDefaultAfterRevocation
    }
}

/// Outcome of attempting to apply an appearance override onto a custom line.
public struct TrainAppearanceApplyResult: Sendable, Equatable, Hashable, Codable {
    public var verdict: TrainAppearanceGateVerdict
    public var preferences: TrainAppearancePreferenceSnapshot
    public var appliedOption: TrainAppearanceOption?

    public init(
        verdict: TrainAppearanceGateVerdict,
        preferences: TrainAppearancePreferenceSnapshot,
        appliedOption: TrainAppearanceOption?
    ) {
        self.verdict = verdict
        self.preferences = preferences
        self.appliedOption = appliedOption
    }

    public var didApply: Bool {
        verdict.isAllowed && appliedOption != nil
    }
}

/// Audit record for one stored override removed during sanitization.
public struct TrainAppearanceFallbackEvent: Sendable, Equatable, Hashable, Codable {
    public var lineKey: String
    public var lineID: LineID?
    public var previousAppearanceID: String
    public var reason: TrainAppearanceFallbackReason

    public init(
        lineKey: String,
        lineID: LineID?,
        previousAppearanceID: String,
        reason: TrainAppearanceFallbackReason
    ) {
        self.lineKey = lineKey
        self.lineID = lineID
        self.previousAppearanceID = previousAppearanceID
        self.reason = reason
    }
}

/// Outcome of sanitizing a preference snapshot against current entitlements,
/// acquisitions, and catalog integrity.
public struct TrainAppearanceSanitizationResult: Sendable, Equatable, Hashable, Codable {
    public var preferences: TrainAppearancePreferenceSnapshot
    public var preservedLineIDs: [LineID]
    public var revertedEntries: [TrainAppearanceFallbackEvent]

    public init(
        preferences: TrainAppearancePreferenceSnapshot,
        preservedLineIDs: [LineID],
        revertedEntries: [TrainAppearanceFallbackEvent]
    ) {
        self.preferences = preferences
        self.preservedLineIDs = preservedLineIDs
        self.revertedEntries = revertedEntries
    }

    public var didModifyPreferences: Bool {
        !revertedEntries.isEmpty
    }
}

/// One row presented in the train appearance picker menu.
public struct TrainAppearanceMenuEntry: Sendable, Equatable, Hashable, Codable, Identifiable {
    public var option: TrainAppearanceOption
    public var verdict: TrainAppearanceGateVerdict
    public var isSelected: Bool

    public init(
        option: TrainAppearanceOption,
        verdict: TrainAppearanceGateVerdict,
        isSelected: Bool
    ) {
        self.option = option
        self.verdict = verdict
        self.isSelected = isSelected
    }

    public var id: String { option.id }
    public var isSelectable: Bool { verdict.isAllowed }
    public var upsellProductKind: IAPProductKind? { verdict.upsellProductKind }

    public func statusText(in language: DisplayLanguage) -> String {
        verdict.message(in: language)
    }
}

/// Full query snapshot for rendering the train appearance picker UI.
public struct TrainAppearanceMenuSnapshot: Sendable, Equatable, Hashable, Codable {
    public var lineID: LineID
    public var activeResolution: TrainAppearanceResolution
    public var availableOptions: [TrainAppearanceMenuEntry]
    public var lockedOptions: [TrainAppearanceMenuEntry]
    public var allOptions: [TrainAppearanceMenuEntry]

    public init(
        lineID: LineID,
        activeResolution: TrainAppearanceResolution,
        availableOptions: [TrainAppearanceMenuEntry],
        lockedOptions: [TrainAppearanceMenuEntry],
        allOptions: [TrainAppearanceMenuEntry]
    ) {
        self.lineID = lineID
        self.activeResolution = activeResolution
        self.availableOptions = availableOptions
        self.lockedOptions = lockedOptions
        self.allOptions = allOptions
    }

    public var showsAllRegionsUpsell: Bool {
        lockedOptions.contains { $0.verdict == .lockedRequiresAllRegionsBundle }
    }

    public var storeUpsellProductTitle: TrainAppearanceLocalizedText {
        TrainAppearanceOverrideRegistry.storeProductTitle
    }
}

// MARK: - Preference Codec & Storage Abstraction

/// Pure deterministic JSON codec for `TrainAppearancePreferenceSnapshot`.
public enum TrainAppearancePreferenceCodec {
    public static func encode(_ snapshot: TrainAppearancePreferenceSnapshot) throws -> Data {
        var normalizedOverrides: [String: String] = [:]
        for (rawKey, rawValue) in snapshot.overridesByLineKey {
            let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard Int(key) != nil, !value.isEmpty else { continue }
            normalizedOverrides[key] = value
        }
        let normalized = TrainAppearancePreferenceSnapshot(
            schemaVersion: TrainAppearancePreferenceSnapshot.currentSchemaVersion,
            overridesByLineKey: normalizedOverrides
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(normalized)
    }

    /// Decodes serialized JSON bytes, safely recovering to `.empty` on corrupt
    /// JSON or unsupported schema versions instead of throwing or crashing.
    public static func decode(_ data: Data) -> TrainAppearancePreferenceLoadResult {
        guard !data.isEmpty else {
            return TrainAppearancePreferenceLoadResult(snapshot: .empty, status: .empty)
        }
        guard let decoded = try? JSONDecoder().decode(TrainAppearancePreferenceSnapshot.self, from: data) else {
            return TrainAppearancePreferenceLoadResult(snapshot: .empty, status: .recoveredCorruptPayload)
        }
        guard decoded.schemaVersion == TrainAppearancePreferenceSnapshot.currentSchemaVersion else {
            return TrainAppearancePreferenceLoadResult(
                snapshot: .empty,
                status: .recoveredUnsupportedSchemaVersion(decoded.schemaVersion)
            )
        }
        var validOverrides: [String: String] = [:]
        for (rawKey, rawValue) in decoded.overridesByLineKey {
            let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard Int(key) != nil, !value.isEmpty else { continue }
            validOverrides[key] = value
        }
        let snapshot = TrainAppearancePreferenceSnapshot(
            schemaVersion: TrainAppearancePreferenceSnapshot.currentSchemaVersion,
            overridesByLineKey: validOverrides
        )
        return TrainAppearancePreferenceLoadResult(snapshot: snapshot, status: .loaded)
    }

    public static func decodeSnapshotOrEmpty(_ data: Data) -> TrainAppearancePreferenceSnapshot {
        decode(data).snapshot
    }
}

/// Lightweight persistence abstraction for presentation-layer appearance
/// overrides, decoupled from `GameCore` saves so unit tests run side-effect-free.
public protocol TrainAppearancePreferenceStore {
    func load(for storageKey: String) -> TrainAppearancePreferenceLoadResult
    func save(_ snapshot: TrainAppearancePreferenceSnapshot, for storageKey: String)
    func clear(for storageKey: String)
}

public extension TrainAppearancePreferenceStore {
    func load() -> TrainAppearancePreferenceLoadResult {
        load(for: TrainAppearanceOverrideRegistry.defaultStorageKey)
    }

    func save(_ snapshot: TrainAppearancePreferenceSnapshot) {
        save(snapshot, for: TrainAppearanceOverrideRegistry.defaultStorageKey)
    }

    func clear() {
        clear(for: TrainAppearanceOverrideRegistry.defaultStorageKey)
    }

    func load(for world: GameWorld) -> TrainAppearancePreferenceLoadResult {
        load(for: CameraSpotStore.mapKey(for: world))
    }

    func save(_ snapshot: TrainAppearancePreferenceSnapshot, for world: GameWorld) {
        save(snapshot, for: CameraSpotStore.mapKey(for: world))
    }

    func clear(for world: GameWorld) {
        clear(for: CameraSpotStore.mapKey(for: world))
    }
}

/// Thread-safe in-memory preference store backed by encoded JSON payloads,
/// ideal for deterministic side-effect-free unit tests.
public final class InMemoryTrainAppearancePreferenceStore: TrainAppearancePreferenceStore, @unchecked Sendable {
    private let lock = NSLock()
    private var payloads: [String: Data] = [:]

    public init() {}

    public func load(for storageKey: String) -> TrainAppearancePreferenceLoadResult {
        let key = TrainAppearanceOverrideRegistry.userDefaultsKey(for: storageKey)
        let data: Data? = lock.withLock { payloads[key] }
        guard let data else {
            return TrainAppearancePreferenceLoadResult(snapshot: .empty, status: .empty)
        }
        return TrainAppearancePreferenceCodec.decode(data)
    }

    public func save(_ snapshot: TrainAppearancePreferenceSnapshot, for storageKey: String) {
        let key = TrainAppearanceOverrideRegistry.userDefaultsKey(for: storageKey)
        if snapshot.isEmpty {
            lock.withLock { _ = payloads.removeValue(forKey: key) }
            return
        }
        guard let encoded = try? TrainAppearancePreferenceCodec.encode(snapshot) else { return }
        lock.withLock { payloads[key] = encoded }
    }

    public func clear(for storageKey: String) {
        let key = TrainAppearanceOverrideRegistry.userDefaultsKey(for: storageKey)
        lock.withLock { _ = payloads.removeValue(forKey: key) }
    }

    /// Inspects raw serialized bytes for test verification.
    public func rawPayload(for storageKey: String = TrainAppearanceOverrideRegistry.defaultStorageKey) -> Data? {
        let key = TrainAppearanceOverrideRegistry.userDefaultsKey(for: storageKey)
        return lock.withLock { payloads[key] }
    }

    /// Injects raw bytes directly (for testing corrupt JSON / future schema recovery).
    public func setRawPayload(_ data: Data?, for storageKey: String = TrainAppearanceOverrideRegistry.defaultStorageKey) {
        let key = TrainAppearanceOverrideRegistry.userDefaultsKey(for: storageKey)
        lock.withLock {
            if let data {
                payloads[key] = data
            } else {
                payloads.removeValue(forKey: key)
            }
        }
    }
}

/// Device-local `UserDefaults` preference store using versioned JSON payloads.
public struct UserDefaultsTrainAppearancePreferenceStore: TrainAppearancePreferenceStore {
    private let defaults: UserDefaults
    public let keyPrefix: String

    public init(
        defaults: UserDefaults = .standard,
        keyPrefix: String = TrainAppearanceOverrideRegistry.userDefaultsKeyPrefix
    ) {
        self.defaults = defaults
        self.keyPrefix = keyPrefix
    }

    public func defaultsKey(for storageKey: String) -> String {
        let trimmed = storageKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.isEmpty ? TrainAppearanceOverrideRegistry.defaultStorageKey : trimmed
        return keyPrefix + normalized
    }

    public func load(for storageKey: String) -> TrainAppearancePreferenceLoadResult {
        let key = defaultsKey(for: storageKey)
        guard let object = defaults.object(forKey: key) else {
            return TrainAppearancePreferenceLoadResult(snapshot: .empty, status: .empty)
        }
        guard let data = object as? Data else {
            return TrainAppearancePreferenceLoadResult(snapshot: .empty, status: .recoveredCorruptPayload)
        }
        return TrainAppearancePreferenceCodec.decode(data)
    }

    public func save(_ snapshot: TrainAppearancePreferenceSnapshot, for storageKey: String) {
        let key = defaultsKey(for: storageKey)
        if snapshot.isEmpty {
            defaults.removeObject(forKey: key)
            return
        }
        guard let data = try? TrainAppearancePreferenceCodec.encode(snapshot) else { return }
        defaults.set(data, forKey: key)
    }

    public func clear(for storageKey: String) {
        defaults.removeObject(forKey: defaultsKey(for: storageKey))
    }
}

// MARK: - Core Pure-Value Engine

/// Deterministic presentation-layer engine for evaluating, applying, querying,
/// and safely resolving/sanitizing custom-line real-train appearance overrides.
public enum TrainAppearanceOverrideEngine {
    // MARK: Gate Evaluation

    /// Evaluates whether `option` can be applied onto `target` under the given
    /// `entitlement` and `acquiredRealLineIDs`.
    ///
    /// Precedence:
    /// 1. Structural line/train compatibility (never surfaces an IAP upsell for
    ///    incompatible train classes, freight lines, or non-custom real lines).
    /// 2. Region / entitlement gate (free single-region requires same region AND
    ///    region entitlement; `allRegionsBundleActive` permits cross-region mix).
    /// 3. Source real-line acquisition gate.
    public static func evaluateOption(
        _ option: TrainAppearanceOption,
        for target: TrainAppearanceLineTarget,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>
    ) -> TrainAppearanceGateVerdict {
        guard option.compatibility.isCompatible(with: target) else {
            return .lockedIncompatibleLineOrTrainType
        }

        let isSameRegion = target.region == option.region
        if !entitlement.allRegionsBundleActive {
            guard isSameRegion && entitlement.entitles(option.region) else {
                return .lockedRequiresAllRegionsBundle
            }
        }

        guard option.isUnlocked(by: acquiredRealLineIDs) else {
            return .lockedRequiresRealLineAcquisition
        }

        return isSameRegion ? .allowedSameRegion : .allowedCrossRegionMix
    }

    // MARK: Apply & Clear

    /// Attempts to set `appearanceID` on `target.lineID`. Rejects locked or
    /// unknown options without mutating `preferences`.
    public static func applyOverride(
        appearanceID: String,
        to target: TrainAppearanceLineTarget,
        in preferences: TrainAppearancePreferenceSnapshot,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
        catalog: [TrainAppearanceOption] = TrainAppearanceOverrideRegistry.catalog
    ) -> TrainAppearanceApplyResult {
        let trimmed = appearanceID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let option = catalog.first(where: { $0.id == trimmed }) else {
            return TrainAppearanceApplyResult(
                verdict: .fallbackToSystemDefaultAfterRevocation,
                preferences: preferences,
                appliedOption: nil
            )
        }

        let verdict = evaluateOption(
            option,
            for: target,
            entitlement: entitlement,
            acquiredRealLineIDs: acquiredRealLineIDs
        )
        guard verdict.isAllowed else {
            return TrainAppearanceApplyResult(
                verdict: verdict,
                preferences: preferences,
                appliedOption: nil
            )
        }

        var updated = preferences
        updated.setOverride(option.id, for: target.lineID)
        return TrainAppearanceApplyResult(
            verdict: verdict,
            preferences: updated,
            appliedOption: option
        )
    }

    /// Removes any stored appearance override for `lineID` (reverts to default).
    public static func clearOverride(
        for lineID: LineID,
        in preferences: TrainAppearancePreferenceSnapshot
    ) -> TrainAppearancePreferenceSnapshot {
        var updated = preferences
        updated.clearOverride(for: lineID)
        return updated
    }

    // MARK: Resolution & Safe Fallback

    /// Resolves the effective appearance for `target` from `preferences`.
    /// Any revoked, downgraded, unacquired, incompatible, or retired override
    /// automatically falls back to the system default without crashing.
    public static func resolvedAppearance(
        for target: TrainAppearanceLineTarget,
        preferences: TrainAppearancePreferenceSnapshot,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
        catalog: [TrainAppearanceOption] = TrainAppearanceOverrideRegistry.catalog
    ) -> TrainAppearanceResolution {
        guard let storedID = preferences.overrideID(for: target.lineID) else {
            return TrainAppearanceResolution(
                lineID: target.lineID,
                storedAppearanceID: nil,
                effectiveOption: nil,
                verdict: nil,
                fallbackReason: nil
            )
        }

        guard let option = catalog.first(where: { $0.id == storedID }) else {
            return TrainAppearanceResolution(
                lineID: target.lineID,
                storedAppearanceID: storedID,
                effectiveOption: nil,
                verdict: .fallbackToSystemDefaultAfterRevocation,
                fallbackReason: .unknownOrRetiredAppearanceID
            )
        }

        let verdict = evaluateOption(
            option,
            for: target,
            entitlement: entitlement,
            acquiredRealLineIDs: acquiredRealLineIDs
        )

        if verdict.isAllowed {
            return TrainAppearanceResolution(
                lineID: target.lineID,
                storedAppearanceID: storedID,
                effectiveOption: option,
                verdict: verdict,
                fallbackReason: nil
            )
        }

        let reason: TrainAppearanceFallbackReason
        switch verdict {
        case .lockedRequiresAllRegionsBundle:
            reason = entitlement.hasRevocation ? .entitlementRevokedOrDowngraded : .crossRegionRequiresAllRegionsBundle
        case .lockedRequiresRealLineAcquisition:
            reason = .sourceRealLineNotAcquired
        case .lockedIncompatibleLineOrTrainType:
            reason = .incompatibleLineOrTrainType
        case .fallbackToSystemDefaultAfterRevocation:
            reason = .entitlementRevokedOrDowngraded
        case .allowedSameRegion, .allowedCrossRegionMix:
            reason = .entitlementRevokedOrDowngraded
        }

        return TrainAppearanceResolution(
            lineID: target.lineID,
            storedAppearanceID: storedID,
            effectiveOption: nil,
            verdict: .fallbackToSystemDefaultAfterRevocation,
            fallbackReason: reason
        )
    }

    /// Sanitizes all stored overrides against full per-line `targets`,
    /// preserving every valid override (such as same-region overrides after
    /// bundle revocation) and removing any invalid/revoked/retired entries.
    public static func sanitizedPreferences(
        _ preferences: TrainAppearancePreferenceSnapshot,
        targets: [LineID: TrainAppearanceLineTarget],
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
        catalog: [TrainAppearanceOption] = TrainAppearanceOverrideRegistry.catalog
    ) -> TrainAppearanceSanitizationResult {
        var kept: [String: String] = [:]
        var preservedLineIDs: [LineID] = []
        var reverted: [TrainAppearanceFallbackEvent] = []

        for lineKey in preferences.overridesByLineKey.keys.sorted() {
            guard let appearanceID = preferences.overridesByLineKey[lineKey] else { continue }
            guard let rawLineID = Int(lineKey) else {
                reverted.append(TrainAppearanceFallbackEvent(
                    lineKey: lineKey,
                    lineID: nil,
                    previousAppearanceID: appearanceID,
                    reason: .invalidLineKey
                ))
                continue
            }
            let lineID = LineID(rawValue: rawLineID)
            guard let target = targets[lineID] else {
                reverted.append(TrainAppearanceFallbackEvent(
                    lineKey: lineKey,
                    lineID: lineID,
                    previousAppearanceID: appearanceID,
                    reason: .lineNotFound
                ))
                continue
            }
            let resolution = resolvedAppearance(
                for: target,
                preferences: preferences,
                entitlement: entitlement,
                acquiredRealLineIDs: acquiredRealLineIDs,
                catalog: catalog
            )
            if let option = resolution.effectiveOption {
                kept[String(lineID.rawValue)] = option.id
                preservedLineIDs.append(lineID)
            } else {
                reverted.append(TrainAppearanceFallbackEvent(
                    lineKey: lineKey,
                    lineID: lineID,
                    previousAppearanceID: appearanceID,
                    reason: resolution.fallbackReason ?? .entitlementRevokedOrDowngraded
                ))
            }
        }

        let sanitized = TrainAppearancePreferenceSnapshot(
            schemaVersion: TrainAppearancePreferenceSnapshot.currentSchemaVersion,
            overridesByLineKey: kept
        )
        return TrainAppearanceSanitizationResult(
            preferences: sanitized,
            preservedLineIDs: preservedLineIDs.sorted(),
            revertedEntries: reverted
        )
    }

    /// Region-level sanitization overload for entitlement updates when per-line
    /// `TrainAppearanceLineTarget` metadata is not yet loaded. Checks catalog
    /// validity, region/entitlement gating, and source real-line acquisition
    /// without discarding train-type-specific same-region overrides.
    public static func sanitizedPreferences(
        _ preferences: TrainAppearancePreferenceSnapshot,
        currentRegion: IAPRegion?,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
        catalog: [TrainAppearanceOption] = TrainAppearanceOverrideRegistry.catalog
    ) -> TrainAppearanceSanitizationResult {
        let byID = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
        var kept: [String: String] = [:]
        var preservedLineIDs: [LineID] = []
        var reverted: [TrainAppearanceFallbackEvent] = []

        for lineKey in preferences.overridesByLineKey.keys.sorted() {
            guard let appearanceID = preferences.overridesByLineKey[lineKey] else { continue }
            guard let rawLineID = Int(lineKey) else {
                reverted.append(TrainAppearanceFallbackEvent(
                    lineKey: lineKey,
                    lineID: nil,
                    previousAppearanceID: appearanceID,
                    reason: .invalidLineKey
                ))
                continue
            }
            let lineID = LineID(rawValue: rawLineID)
            guard let option = byID[appearanceID] else {
                reverted.append(TrainAppearanceFallbackEvent(
                    lineKey: lineKey,
                    lineID: lineID,
                    previousAppearanceID: appearanceID,
                    reason: .unknownOrRetiredAppearanceID
                ))
                continue
            }

            if !entitlement.allRegionsBundleActive {
                let isSameEntitledRegion = currentRegion == option.region && entitlement.entitles(option.region)
                guard isSameEntitledRegion else {
                    reverted.append(TrainAppearanceFallbackEvent(
                        lineKey: lineKey,
                        lineID: lineID,
                        previousAppearanceID: appearanceID,
                        reason: entitlement.hasRevocation ? .entitlementRevokedOrDowngraded : .crossRegionRequiresAllRegionsBundle
                    ))
                    continue
                }
            }

            guard option.isUnlocked(by: acquiredRealLineIDs) else {
                reverted.append(TrainAppearanceFallbackEvent(
                    lineKey: lineKey,
                    lineID: lineID,
                    previousAppearanceID: appearanceID,
                    reason: .sourceRealLineNotAcquired
                ))
                continue
            }

            kept[String(lineID.rawValue)] = option.id
            preservedLineIDs.append(lineID)
        }

        let sanitized = TrainAppearancePreferenceSnapshot(
            schemaVersion: TrainAppearancePreferenceSnapshot.currentSchemaVersion,
            overridesByLineKey: kept
        )
        return TrainAppearanceSanitizationResult(
            preferences: sanitized,
            preservedLineIDs: preservedLineIDs.sorted(),
            revertedEntries: reverted
        )
    }

    // MARK: Query API (Available / Locked / Menu Snapshot)

    /// Builds the ordered picker menu snapshot for `target`, placing same-region
    /// options ahead of other regions while preserving deterministic catalog order.
    public static func menuSnapshot(
        for target: TrainAppearanceLineTarget,
        preferences: TrainAppearancePreferenceSnapshot,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
        catalog: [TrainAppearanceOption] = TrainAppearanceOverrideRegistry.catalog
    ) -> TrainAppearanceMenuSnapshot {
        let resolution = resolvedAppearance(
            for: target,
            preferences: preferences,
            entitlement: entitlement,
            acquiredRealLineIDs: acquiredRealLineIDs,
            catalog: catalog
        )
        let activeID = resolution.effectiveOption?.id

        let orderedCatalog = catalog.enumerated().sorted { lhs, rhs in
            let lSame = lhs.element.region == target.region
            let rSame = rhs.element.region == target.region
            if lSame != rSame { return lSame }
            if lhs.element.region.order != rhs.element.region.order {
                return lhs.element.region.order < rhs.element.region.order
            }
            return lhs.offset < rhs.offset
        }.map(\.element)

        var available: [TrainAppearanceMenuEntry] = []
        var locked: [TrainAppearanceMenuEntry] = []
        var all: [TrainAppearanceMenuEntry] = []
        all.reserveCapacity(orderedCatalog.count)

        for option in orderedCatalog {
            let verdict = evaluateOption(
                option,
                for: target,
                entitlement: entitlement,
                acquiredRealLineIDs: acquiredRealLineIDs
            )
            let entry = TrainAppearanceMenuEntry(
                option: option,
                verdict: verdict,
                isSelected: activeID == option.id
            )
            all.append(entry)
            if verdict.isAllowed {
                available.append(entry)
            } else {
                locked.append(entry)
            }
        }

        return TrainAppearanceMenuSnapshot(
            lineID: target.lineID,
            activeResolution: resolution,
            availableOptions: available,
            lockedOptions: locked,
            allOptions: all
        )
    }

    public static func availableOptions(
        for target: TrainAppearanceLineTarget,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
        catalog: [TrainAppearanceOption] = TrainAppearanceOverrideRegistry.catalog
    ) -> [TrainAppearanceMenuEntry] {
        menuSnapshot(
            for: target,
            preferences: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquiredRealLineIDs,
            catalog: catalog
        ).availableOptions
    }

    public static func lockedOptions(
        for target: TrainAppearanceLineTarget,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
        catalog: [TrainAppearanceOption] = TrainAppearanceOverrideRegistry.catalog
    ) -> [TrainAppearanceMenuEntry] {
        menuSnapshot(
            for: target,
            preferences: .empty,
            entitlement: entitlement,
            acquiredRealLineIDs: acquiredRealLineIDs,
            catalog: catalog
        ).lockedOptions
    }

    // MARK: Read-Only GameWorld Bridge Helpers

    /// Reads acquired railway real-line IDs (`LineAcquisition.realLine`) from `world`.
    public static func acquiredRealLineIDs(in world: GameWorld) -> Set<String> {
        Set(world.acquisitions.filter { $0.kind == .railway }.map(\.realLine))
    }

    /// Derives `TrainAppearanceLineTarget` descriptors for every line in `world`
    /// without modifying `GameCore`.
    public static func lineTargets(
        in world: GameWorld,
        region: IAPRegion?
    ) -> [LineID: TrainAppearanceLineTarget] {
        let acquiredLineIDs = Set(world.acquisitions.compactMap { $0.kind == .railway ? $0.line : nil })
        var targets: [LineID: TrainAppearanceLineTarget] = [:]
        targets.reserveCapacity(world.lines.count)
        for line in world.lines {
            let dominantType = line.assignedTrains
                .compactMap { world.train(id: $0)?.type }
                .first
            targets[line.id] = TrainAppearanceLineTarget(
                lineID: line.id,
                region: region,
                isCustomLine: !acquiredLineIDs.contains(line.id),
                isFreightLine: line.isFreight,
                trainType: dominantType
            )
        }
        return targets
    }

    /// Resolves the `Map3DTrainSet.key` override for `lineID` in `world`, or
    /// `nil` when the line should render with its system default appearance.
    public static func resolvedTrainSetKey(
        for lineID: LineID,
        in world: GameWorld,
        region: IAPRegion?,
        preferences: TrainAppearancePreferenceSnapshot,
        entitlement: TrainAppearanceEntitlementContext,
        catalog: [TrainAppearanceOption] = TrainAppearanceOverrideRegistry.catalog
    ) -> String? {
        guard let target = lineTargets(in: world, region: region)[lineID] else { return nil }
        return resolvedAppearance(
            for: target,
            preferences: preferences,
            entitlement: entitlement,
            acquiredRealLineIDs: acquiredRealLineIDs(in: world),
            catalog: catalog
        ).effectiveTrainSetKey
    }

    // MARK: Trademark & Catalog Integrity Audits

    /// Scans `text` for forbidden real railway operator or entertainment brand
    /// trademarks (3A + 5A, Decision 1110 §7). Returns every matched term.
    public static func trademarkViolations(in text: String) -> [String] {
        let lowered = text.lowercased()
        var violations: [String] = []

        for term in TrainAppearanceOverrideRegistry.forbiddenTrademarkSubstrings {
            if lowered.contains(term.lowercased()) {
                violations.append(term)
            }
        }

        let scalars = Array(lowered.unicodeScalars)
        for acronym in TrainAppearanceOverrideRegistry.forbiddenTrademarkAcronyms {
            let needle = Array(acronym.lowercased().unicodeScalars)
            guard !needle.isEmpty, scalars.count >= needle.count else { continue }
            var matched = false
            for start in 0...(scalars.count - needle.count) {
                let end = start + needle.count
                let sliceMatches = (0..<needle.count).allSatisfy { scalars[start + $0] == needle[$0] }
                guard sliceMatches else { continue }
                let leftIsASCIILetter = start > 0 && isASCIILetter(scalars[start - 1])
                let rightIsASCIILetter = end < scalars.count && isASCIILetter(scalars[end])
                if !leftIsASCIILetter && !rightIsASCIILetter {
                    matched = true
                    break
                }
            }
            if matched {
                violations.append(acronym)
            }
        }

        return violations
    }

    /// Verifies built-in catalog completeness, uniqueness, `Map3DTrainSet` and
    /// `RealLineStock` alignment, and trademark hygiene. Returns empty array on pass.
    public static func catalogIntegrityIssues(
        catalog: [TrainAppearanceOption] = TrainAppearanceOverrideRegistry.catalog
    ) -> [String] {
        var issues: [String] = []
        var seenIDs: Set<String> = []
        var seenDisplayKeys: Set<String> = []
        var representedRegions: Set<IAPRegion> = []

        for option in catalog {
            if option.id.isEmpty {
                issues.append("Empty option ID")
            } else if !seenIDs.insert(option.id).inserted {
                issues.append("Duplicate option ID: \(option.id)")
            }

            if option.displayKey.isEmpty {
                issues.append("Empty displayKey for \(option.id)")
            } else if !seenDisplayKeys.insert(option.displayKey).inserted {
                issues.append("Duplicate displayKey: \(option.displayKey)")
            }

            representedRegions.insert(option.region)

            if Map3DTrainSet.byKey[option.trainSetKey] == nil {
                issues.append("Unknown Map3DTrainSet key '\(option.trainSetKey)' on \(option.id)")
            }

            for realLineID in option.allSourceRealLineIDs {
                let expectedKey = RealLineStock.setKey(ofRealLine: realLineID)
                if expectedKey != option.trainSetKey {
                    issues.append(
                        "RealLineStock mismatch for \(option.id) / \(realLineID): expected '\(option.trainSetKey)', got '\(expectedKey ?? "nil")'"
                    )
                }
            }

            let checkedStrings: [(String, String)] = [
                ("id", option.id),
                ("displayKey", option.displayKey),
                ("title.en", option.title.english),
                ("title.zhHant", option.title.traditionalChinese),
                ("title.ja", option.title.japanese),
                ("formation.en", option.formationSummary(in: .english)),
                ("formation.zhHant", option.formationSummary(in: .traditionalChinese)),
                ("formation.ja", option.formationSummary(in: .japanese)),
            ]
            for (field, value) in checkedStrings {
                let hits = trademarkViolations(in: value)
                if !hits.isEmpty {
                    issues.append("Trademark violation in \(option.id).\(field): \(hits.joined(separator: ", "))")
                }
            }
        }

        for region in IAPRegion.allCases where !representedRegions.contains(region) {
            issues.append("Missing catalog options for region \(region.rawValue)")
        }

        return issues
    }

    private static func isASCIILetter(_ scalar: UnicodeScalar) -> Bool {
        (scalar.value >= 65 && scalar.value <= 90) || (scalar.value >= 97 && scalar.value <= 122)
    }
}
