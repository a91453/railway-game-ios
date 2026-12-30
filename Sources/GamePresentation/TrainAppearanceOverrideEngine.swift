// Decision 1654 (docs/decisions/1654.md) & Decision 1796 (docs/decisions/1796.md):
// deterministic presentation-layer engine and lightweight preference persistence
// for the "Real Train Appearance Picker" (D1).
//
// Rules enforced:
// - Free single region: allows applying acquired real-line appearances from
//   the player's entitled region onto compatible custom lines in that region;
//   unacquired real lines and cross-region/sandbox/Rovaniemi options are locked.
// - All-regions unlock (`allRegionsBundleActive` via paid bundle, active Family
//   Sharing, verified legacy free access, or inactive paywall): allows every
//   compatible catalog appearance on any map (same-region, cross-region,
//   blank sandbox, or Rovaniemi) without per-world real-line acquisition.
// - Non-destructive revocation / fallback: refund, Family Sharing exit,
//   free-region switch, missing acquisition, incompatible train class, or
//   retired appearance IDs fall back to the system default at display time
//   WITHOUT deleting stored preferences, so restoring entitlements recovers
//   every override verbatim.
// - Future schema protection: payloads with `schemaVersion > currentSchemaVersion`
//   decode as read-only (`unsupportedFutureSchemaVersion`) and are never
//   silently overwritten or cleared by older builds.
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

/// Audit record for one stored override that fell back to the system default
/// (display-only) or was pruned because its line no longer exists in the world.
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

/// Outcome of auditing/pruning a preference snapshot against current world
/// lines, entitlements, acquisitions, and catalog integrity.
///
/// Decision 1796: entitlement revocation, missing acquisition, train-type
/// incompatibility, unknown/retired appearance IDs, and non-integer keys never
/// delete stored preference entries; only lines removed from `targets` are
/// pruned so restoring entitlements recovers every override verbatim.
public struct TrainAppearanceSanitizationResult: Sendable, Equatable, Hashable, Codable {
    public var preferences: TrainAppearancePreferenceSnapshot
    /// Line IDs whose stored overrides remain preserved in `preferences`.
    public var preservedLineIDs: [LineID]
    /// Diagnostic fallback/pruning events (display fallbacks keep stored
    /// entries untouched).
    public var revertedEntries: [TrainAppearanceFallbackEvent]
    /// Line keys actually removed from `preferences` (only `.lineNotFound` when
    /// pruning against world line targets).
    public var removedLineKeys: [String]

    public init(
        preferences: TrainAppearancePreferenceSnapshot,
        preservedLineIDs: [LineID],
        revertedEntries: [TrainAppearanceFallbackEvent],
        removedLineKeys: [String] = []
    ) {
        self.preferences = preferences
        self.preservedLineIDs = preservedLineIDs
        self.revertedEntries = revertedEntries
        self.removedLineKeys = removedLineKeys
    }

    /// `true` only when stored entries were actually removed from `preferences`
    /// (for example, deleted world lines). Display-only revocation fallbacks
    /// preserve all entries and leave `didModifyPreferences == false`.
    public var didModifyPreferences: Bool {
        !removedLineKeys.isEmpty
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

    /// Options compatible with the target line (excludes structurally
    /// incompatible train classes, freight lines, and acquired real lines).
    public var compatibleOptions: [TrainAppearanceMenuEntry] {
        allOptions.filter { $0.verdict != .lockedIncompatibleLineOrTrainType }
    }

    /// Decision 1834: one region's rows of the picker.
    public struct RegionGroup: Sendable, Equatable, Identifiable {
        public let region: IAPRegion
        public let entries: [TrainAppearanceMenuEntry]

        public var id: IAPRegion { region }
    }

    /// Decision 1834: ``compatibleOptions`` by region, in the menu's order
    /// (this map's first); a region with none is left out.
    public var regionGroups: [RegionGroup] {
        var order: [IAPRegion] = []
        var entries: [IAPRegion: [TrainAppearanceMenuEntry]] = [:]
        for entry in compatibleOptions {
            if entries[entry.option.region] == nil { order.append(entry.option.region) }
            entries[entry.option.region, default: []].append(entry)
        }
        return order.map { RegionGroup(region: $0, entries: entries[$0] ?? []) }
    }

    public var storeUpsellProductTitle: TrainAppearanceLocalizedText {
        TrainAppearanceOverrideRegistry.storeProductTitle
    }
}

// MARK: - Preference Codec & Storage Abstraction

/// Errors thrown when attempting to serialize a read-only future-schema snapshot.
public enum TrainAppearancePreferenceCodecError: Error, Sendable, Equatable, Hashable {
    case unsupportedFutureSchemaVersion(Int)
}

/// Pure deterministic JSON codec for `TrainAppearancePreferenceSnapshot`.
public enum TrainAppearancePreferenceCodec {
    private struct SchemaVersionHeader: Decodable {
        let schemaVersion: Int
    }

    /// Reads only `schemaVersion` from serialized JSON bytes, even if a newer
    /// schema changed or added other fields.
    public static func schemaVersion(in data: Data) -> Int? {
        guard !data.isEmpty else { return nil }
        return try? JSONDecoder().decode(SchemaVersionHeader.self, from: data).schemaVersion
    }

    /// `true` when `data` carries a `schemaVersion` newer than this build supports.
    public static func isFutureSchemaPayload(_ data: Data) -> Bool {
        guard let version = schemaVersion(in: data) else { return false }
        return version > TrainAppearancePreferenceSnapshot.currentSchemaVersion
    }

    public static func encode(_ snapshot: TrainAppearancePreferenceSnapshot) throws -> Data {
        if snapshot.schemaVersion > TrainAppearancePreferenceSnapshot.currentSchemaVersion {
            throw TrainAppearancePreferenceCodecError.unsupportedFutureSchemaVersion(snapshot.schemaVersion)
        }
        var normalizedOverrides: [String: String] = [:]
        for (rawKey, rawValue) in snapshot.overridesByLineKey {
            let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !value.isEmpty else { continue }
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

    /// Decodes serialized JSON bytes:
    /// - Empty bytes -> `.empty`.
    /// - Newer schema (`schemaVersion > currentSchemaVersion`) -> read-only
    ///   `.unsupportedFutureSchemaVersion(version)` preserving `rawPayloadData`
    ///   and the future `schemaVersion` so callers render defaults without
    ///   overwriting or clearing newer data.
    /// - Older/invalid schema (`< currentSchemaVersion`) -> safe recovery to `.empty`.
    /// - Corrupt JSON -> safe recovery to `.empty`.
    /// - Valid current schema -> `.loaded`, preserving non-empty keys (non-integer
    ///   keys are retained untouched and ignored by typed `LineID` lookups).
    public static func decode(_ data: Data) -> TrainAppearancePreferenceLoadResult {
        guard !data.isEmpty else {
            return TrainAppearancePreferenceLoadResult(snapshot: .empty, status: .empty)
        }
        if let version = schemaVersion(in: data) {
            if version > TrainAppearancePreferenceSnapshot.currentSchemaVersion {
                return TrainAppearancePreferenceLoadResult(
                    snapshot: TrainAppearancePreferenceSnapshot(
                        schemaVersion: version,
                        overridesByLineKey: [:]
                    ),
                    status: .unsupportedFutureSchemaVersion(version),
                    rawPayloadData: data
                )
            }
            if version < TrainAppearancePreferenceSnapshot.currentSchemaVersion {
                return TrainAppearancePreferenceLoadResult(
                    snapshot: .empty,
                    status: .recoveredUnsupportedSchemaVersion(version)
                )
            }
        }
        guard let decoded = try? JSONDecoder().decode(TrainAppearancePreferenceSnapshot.self, from: data) else {
            return TrainAppearancePreferenceLoadResult(snapshot: .empty, status: .recoveredCorruptPayload)
        }
        var validOverrides: [String: String] = [:]
        for (rawKey, rawValue) in decoded.overridesByLineKey {
            let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
            let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, !value.isEmpty else { continue }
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
    /// Decision 1801: canonical save-row storage key (`row:<gameRow>`),
    /// aligned with Decision 983 (`trainPaints`) and Decision 1095
    /// (`row:<gameRow>`) so separate saves on the same map never share or
    /// prune each other's per-`LineID` overrides. Returns `nil` for `nil` or
    /// blank save rows.
    static func saveRowStorageKey(for gameRow: String?) -> String? {
        guard let trimmed = gameRow?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else {
            return nil
        }
        return trimmed.hasPrefix("row:") ? trimmed : "row:\(trimmed)"
    }

    func load() -> TrainAppearancePreferenceLoadResult {
        load(for: TrainAppearanceOverrideRegistry.defaultStorageKey)
    }

    func save(_ snapshot: TrainAppearancePreferenceSnapshot) {
        save(snapshot, for: TrainAppearanceOverrideRegistry.defaultStorageKey)
    }

    func clear() {
        clear(for: TrainAppearanceOverrideRegistry.defaultStorageKey)
    }

    /// Loads appearance overrides scoped to a single save row
    /// (`GameLauncher.gameRow`). Returns `.empty` when `gameRow` is `nil` or
    /// blank so unsaved games never read another save's overrides.
    func load(forSaveRow gameRow: String?) -> TrainAppearancePreferenceLoadResult {
        guard let key = Self.saveRowStorageKey(for: gameRow) else {
            return TrainAppearancePreferenceLoadResult(snapshot: .empty, status: .empty)
        }
        return load(for: key)
    }

    /// Persists appearance overrides scoped to a single save row
    /// (`GameLauncher.gameRow`). No-op when `gameRow` is `nil` or blank.
    func save(_ snapshot: TrainAppearancePreferenceSnapshot, forSaveRow gameRow: String?) {
        guard let key = Self.saveRowStorageKey(for: gameRow) else { return }
        save(snapshot, for: key)
    }

    /// Clears appearance overrides scoped to a single save row
    /// (`GameLauncher.gameRow`). No-op when `gameRow` is `nil` or blank.
    func clear(forSaveRow gameRow: String?) {
        guard let key = Self.saveRowStorageKey(for: gameRow) else { return }
        clear(for: key)
    }

    /// Loads appearance overrides for a ``SaveLibrary/Entry`` using its
    /// save-row identifier (`entry.row`).
    func load(forSaveEntry entry: SaveLibrary.Entry) -> TrainAppearancePreferenceLoadResult {
        load(forSaveRow: entry.row)
    }

    /// Persists appearance overrides for a ``SaveLibrary/Entry`` using its
    /// save-row identifier (`entry.row`).
    func save(_ snapshot: TrainAppearancePreferenceSnapshot, forSaveEntry entry: SaveLibrary.Entry) {
        save(snapshot, forSaveRow: entry.row)
    }

    /// Clears appearance overrides for a ``SaveLibrary/Entry`` using its
    /// save-row identifier (`entry.row`).
    func clear(forSaveEntry entry: SaveLibrary.Entry) {
        clear(forSaveRow: entry.row)
    }

    @available(
        *,
        deprecated,
        message: "Use save-row-scoped `load(forSaveRow:)` instead; map-keyed storage collides across saves on the same map (Decision 1801)."
    )
    func load(for world: GameWorld) -> TrainAppearancePreferenceLoadResult {
        load(for: CameraSpotStore.mapKey(for: world))
    }

    @available(
        *,
        deprecated,
        message: "Use save-row-scoped `save(_:forSaveRow:)` instead; map-keyed storage collides across saves on the same map (Decision 1801)."
    )
    func save(_ snapshot: TrainAppearancePreferenceSnapshot, for world: GameWorld) {
        save(snapshot, for: CameraSpotStore.mapKey(for: world))
    }

    @available(
        *,
        deprecated,
        message: "Use save-row-scoped `clear(forSaveRow:)` instead; map-keyed storage collides across saves on the same map (Decision 1801)."
    )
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
        guard snapshot.schemaVersion <= TrainAppearancePreferenceSnapshot.currentSchemaVersion else {
            return
        }
        let key = TrainAppearanceOverrideRegistry.userDefaultsKey(for: storageKey)
        let encoded: Data?
        if snapshot.isEmpty {
            encoded = nil
        } else {
            guard let data = try? TrainAppearancePreferenceCodec.encode(snapshot) else { return }
            encoded = data
        }
        lock.withLock {
            if let existing = payloads[key],
               TrainAppearancePreferenceCodec.isFutureSchemaPayload(existing) {
                return
            }
            if let encoded {
                payloads[key] = encoded
            } else {
                _ = payloads.removeValue(forKey: key)
            }
        }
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
        guard snapshot.schemaVersion <= TrainAppearancePreferenceSnapshot.currentSchemaVersion else {
            return
        }
        let key = defaultsKey(for: storageKey)
        if let existing = defaults.object(forKey: key) as? Data,
           TrainAppearancePreferenceCodec.isFutureSchemaPayload(existing) {
            return
        }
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
    // MARK: Built-In Catalog Lookups (Decision 1851)

    /// The built-in catalog in each region's menu order, made once; `nil` is
    /// a map of no region.
    private static let menuOrders: [IAPRegion?: [TrainAppearanceOption]] = {
        let catalog = TrainAppearanceOverrideRegistry.catalog
        let regions: [IAPRegion?] = [nil] + IAPRegion.allCases
        return Dictionary(uniqueKeysWithValues: regions.map { ($0, sortedForMenu(catalog, region: $0)) })
    }()

    /// Whether `catalog` is the built-in one itself (the default argument
    /// everywhere in the app), told by its storage and not its contents.
    private static func isBuiltIn(_ catalog: [TrainAppearanceOption]) -> Bool {
        catalog.withUnsafeBufferPointer { given in
            TrainAppearanceOverrideRegistry.catalog.withUnsafeBufferPointer { builtIn in
                given.count == builtIn.count && given.baseAddress == builtIn.baseAddress
            }
        }
    }

    /// The option `id` of `catalog`: looked up in the built-in one, searched
    /// for in any other.
    private static func option(_ id: String, in catalog: [TrainAppearanceOption]) -> TrainAppearanceOption? {
        isBuiltIn(catalog) ? TrainAppearanceOverrideRegistry.catalogByID[id] : catalog.first { $0.id == id }
    }

    /// `catalog` with `region`'s options first, then by region, else in its
    /// own order.
    private static func menuOrder(of catalog: [TrainAppearanceOption], region: IAPRegion?) -> [TrainAppearanceOption] {
        if isBuiltIn(catalog), let made = menuOrders[region] { return made }
        return sortedForMenu(catalog, region: region)
    }

    private static func sortedForMenu(_ catalog: [TrainAppearanceOption], region: IAPRegion?) -> [TrainAppearanceOption] {
        catalog.enumerated().sorted { lhs, rhs in
            let lSame = lhs.element.region == region
            let rSame = rhs.element.region == region
            if lSame != rSame { return lSame }
            if lhs.element.region.order != rhs.element.region.order {
                return lhs.element.region.order < rhs.element.region.order
            }
            return lhs.offset < rhs.offset
        }.map(\.element)
    }

    // MARK: Gate Evaluation

    /// Evaluates whether `option` can be applied onto `target` under the given
    /// `entitlement` and `acquiredRealLineIDs`.
    ///
    /// Precedence (Decision 1796):
    /// 0–1. Structural custom/freight/train-class compatibility (never surfaces
    ///      an IAP upsell for incompatible train classes, freight lines, or
    ///      acquired real lines). Decision 2450: an acquired real line passes
    ///      where the option's rule allows it (the forest railway's).
    /// 2. All-regions unlock (`allRegionsBundleActive`, including paid bundle,
    ///    active Family Sharing, verified legacy access, or inactive paywall):
    ///    skips per-world `acquiredRealLineIDs` checks; returns
    ///    `.allowedSameRegion` when `target.region == option.region`, or
    ///    `.allowedCrossRegionMix` across regions and on `region == nil` maps
    ///    (blank sandbox / Rovaniemi).
    /// 3–4. Without all-regions unlock, `target.region == nil`, cross-region
    ///      options, or unentitled regions return `.lockedRequiresAllRegionsBundle`.
    /// 5. Same entitled region without primary or alternate source real line
    ///    acquired in this world returns `.lockedRequiresRealLineAcquisition`.
    /// 6. Otherwise `.allowedSameRegion`.
    public static func evaluateOption(
        _ option: TrainAppearanceOption,
        for target: TrainAppearanceLineTarget,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>
    ) -> TrainAppearanceGateVerdict {
        guard !target.isFreightLine else {
            return .lockedIncompatibleLineOrTrainType
        }
        guard option.compatibility.isCompatible(with: target) else {
            return .lockedIncompatibleLineOrTrainType
        }

        let isSameRegion = target.region == option.region
        if entitlement.allRegionsBundleActive {
            return isSameRegion ? .allowedSameRegion : .allowedCrossRegionMix
        }

        guard let targetRegion = target.region,
              targetRegion == option.region,
              entitlement.entitledRegions.contains(option.region)
        else {
            return .lockedRequiresAllRegionsBundle
        }

        guard option.isUnlocked(by: acquiredRealLineIDs) else {
            return .lockedRequiresRealLineAcquisition
        }

        return .allowedSameRegion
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
        guard let option = option(trimmed, in: catalog) else {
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

        guard let option = option(storedID, in: catalog) else {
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

    /// Non-destructive preference pruning: removes ONLY integer line keys whose
    /// lines no longer exist in `existingLineKeys`.
    ///
    /// Entitlement revocation, missing real-line acquisition, train-type
    /// incompatibility, unknown/retired appearance IDs, and non-integer keys
    /// are all preserved untouched so restoring entitlements or switching train
    /// types back recovers every override verbatim.
    public static func prunedPreferences(
        _ preferences: TrainAppearancePreferenceSnapshot,
        existingLineKeys: Set<String>
    ) -> TrainAppearancePreferenceSnapshot {
        var kept: [String: String] = [:]
        kept.reserveCapacity(preferences.overridesByLineKey.count)
        for (lineKey, appearanceID) in preferences.overridesByLineKey {
            if Int(lineKey) != nil {
                guard existingLineKeys.contains(lineKey) else { continue }
            }
            kept[lineKey] = appearanceID
        }
        return TrainAppearancePreferenceSnapshot(
            schemaVersion: preferences.schemaVersion,
            overridesByLineKey: kept
        )
    }

    /// Typed `LineID` convenience wrapper for `prunedPreferences(_:existingLineKeys:)`.
    public static func prunedPreferences(
        _ preferences: TrainAppearancePreferenceSnapshot,
        existingLineIDs: Set<LineID>
    ) -> TrainAppearancePreferenceSnapshot {
        prunedPreferences(
            preferences,
            existingLineKeys: Set(existingLineIDs.map { String($0.rawValue) })
        )
    }

    /// Audits stored overrides against full per-line `targets` without erasing
    /// preferences on entitlement revocation, missing acquisition, train-type
    /// incompatibility, unknown/retired appearance IDs, or non-integer keys.
    ///
    /// Only integer line keys whose lines no longer exist in `targets` are
    /// pruned (`removedLineKeys`). Display-only fallbacks remain stored in
    /// `preferences` and are reported in `revertedEntries` for diagnostics so
    /// repurchasing or restoring entitlements automatically recovers them.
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
        var removedLineKeys: [String] = []

        for lineKey in preferences.overridesByLineKey.keys.sorted() {
            guard let appearanceID = preferences.overridesByLineKey[lineKey] else { continue }
            guard let rawLineID = Int(lineKey) else {
                kept[lineKey] = appearanceID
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
                removedLineKeys.append(lineKey)
                reverted.append(TrainAppearanceFallbackEvent(
                    lineKey: lineKey,
                    lineID: lineID,
                    previousAppearanceID: appearanceID,
                    reason: .lineNotFound
                ))
                continue
            }

            // Preserve the stored override regardless of transient entitlement,
            // acquisition, train-type, or catalog state.
            kept[lineKey] = appearanceID
            preservedLineIDs.append(lineID)

            let resolution = resolvedAppearance(
                for: target,
                preferences: preferences,
                entitlement: entitlement,
                acquiredRealLineIDs: acquiredRealLineIDs,
                catalog: catalog
            )
            if resolution.effectiveOption == nil {
                reverted.append(TrainAppearanceFallbackEvent(
                    lineKey: lineKey,
                    lineID: lineID,
                    previousAppearanceID: appearanceID,
                    reason: resolution.fallbackReason ?? .entitlementRevokedOrDowngraded
                ))
            }
        }

        let sanitized = TrainAppearancePreferenceSnapshot(
            schemaVersion: preferences.schemaVersion,
            overridesByLineKey: kept
        )
        return TrainAppearanceSanitizationResult(
            preferences: sanitized,
            preservedLineIDs: preservedLineIDs.sorted(),
            revertedEntries: reverted,
            removedLineKeys: removedLineKeys
        )
    }

    /// Region-level non-destructive audit overload for entitlement updates when
    /// per-line `TrainAppearanceLineTarget` metadata is not yet loaded.
    /// Never deletes stored preference entries (`didModifyPreferences == false`);
    /// reports display-only fallback diagnostics in `revertedEntries`.
    public static func sanitizedPreferences(
        _ preferences: TrainAppearancePreferenceSnapshot,
        currentRegion: IAPRegion?,
        entitlement: TrainAppearanceEntitlementContext,
        acquiredRealLineIDs: Set<String>,
        catalog: [TrainAppearanceOption] = TrainAppearanceOverrideRegistry.catalog
    ) -> TrainAppearanceSanitizationResult {
        let byID = isBuiltIn(catalog)
            ? TrainAppearanceOverrideRegistry.catalogByID
            : Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
        var kept: [String: String] = [:]
        var preservedLineIDs: [LineID] = []
        var reverted: [TrainAppearanceFallbackEvent] = []

        for lineKey in preferences.overridesByLineKey.keys.sorted() {
            guard let appearanceID = preferences.overridesByLineKey[lineKey] else { continue }
            kept[lineKey] = appearanceID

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
            preservedLineIDs.append(lineID)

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
                let isSameEntitledRegion = currentRegion == option.region
                    && entitlement.entitledRegions.contains(option.region)
                if !isSameEntitledRegion {
                    reverted.append(TrainAppearanceFallbackEvent(
                        lineKey: lineKey,
                        lineID: lineID,
                        previousAppearanceID: appearanceID,
                        reason: entitlement.hasRevocation ? .entitlementRevokedOrDowngraded : .crossRegionRequiresAllRegionsBundle
                    ))
                    continue
                }
                if !option.isUnlocked(by: acquiredRealLineIDs) {
                    reverted.append(TrainAppearanceFallbackEvent(
                        lineKey: lineKey,
                        lineID: lineID,
                        previousAppearanceID: appearanceID,
                        reason: .sourceRealLineNotAcquired
                    ))
                    continue
                }
            }
        }

        let sanitized = TrainAppearancePreferenceSnapshot(
            schemaVersion: preferences.schemaVersion,
            overridesByLineKey: kept
        )
        return TrainAppearanceSanitizationResult(
            preferences: sanitized,
            preservedLineIDs: preservedLineIDs.sorted(),
            revertedEntries: reverted,
            removedLineKeys: []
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

        let orderedCatalog = menuOrder(of: catalog, region: target.region)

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
            targets[line.id] = lineTarget(of: line, in: world, region: region, isCustomLine: !acquiredLineIDs.contains(line.id))
        }
        return targets
    }

    /// Decision 1834: the descriptor of the one line `lineID`, without those
    /// of every other line in `world`; `nil` when there is no such line.
    public static func lineTarget(
        for lineID: LineID,
        in world: GameWorld,
        region: IAPRegion?
    ) -> TrainAppearanceLineTarget? {
        guard let line = world.line(id: lineID) else { return nil }
        let isAcquired = world.acquisitions.contains { $0.kind == .railway && $0.line == lineID }
        return lineTarget(of: line, in: world, region: region, isCustomLine: !isAcquired)
    }

    private static func lineTarget(
        of line: ServiceLine,
        in world: GameWorld,
        region: IAPRegion?,
        isCustomLine: Bool
    ) -> TrainAppearanceLineTarget {
        TrainAppearanceLineTarget(
            lineID: line.id,
            region: region,
            isCustomLine: isCustomLine,
            isFreightLine: line.isFreight,
            trainType: firstTrainType(of: line, in: world)
        )
    }

    private static func firstTrainType(of line: ServiceLine, in world: GameWorld) -> TrainType? {
        for id in line.assignedTrains {
            if let train = world.train(id: id) { return train.type }
        }
        return nil
    }

    /// Resolves the `Map3DTrainSet.key` override for `lineID` in `world`, or
    /// `nil` when the line should render with its system default appearance.
    ///
    /// Decision 1851: looks at this line alone, and only at one with a
    /// choice; the acquired lines are gathered only when they decide.
    public static func resolvedTrainSetKey(
        for lineID: LineID,
        in world: GameWorld,
        region: IAPRegion?,
        preferences: TrainAppearancePreferenceSnapshot,
        entitlement: TrainAppearanceEntitlementContext,
        catalog: [TrainAppearanceOption] = TrainAppearanceOverrideRegistry.catalog
    ) -> String? {
        guard preferences.overrideID(for: lineID) != nil,
              let target = lineTarget(for: lineID, in: world, region: region)
        else { return nil }
        return resolvedAppearance(
            for: target,
            preferences: preferences,
            entitlement: entitlement,
            acquiredRealLineIDs: entitlement.allRegionsBundleActive ? [] : acquiredRealLineIDs(in: world),
            catalog: catalog
        ).effectiveTrainSetKey
    }

    /// Computes effective `Map3DTrainSet.key` overrides for every custom line in
    /// `world`. Intended to be recomputed on choice, entitlement, or acquisition
    /// changes rather than per simulation tick.
    public static func lineSetKeys(
        in world: GameWorld,
        region: IAPRegion?,
        chosen: [LineID: String],
        entitlement: TrainAppearanceEntitlementContext,
        catalog: [TrainAppearanceOption] = TrainAppearanceOverrideRegistry.catalog
    ) -> [LineID: String] {
        guard !chosen.isEmpty else { return [:] }
        let preferences = TrainAppearancePreferenceSnapshot(overrides: chosen)
        let targets = lineTargets(in: world, region: region)
        let acquired = acquiredRealLineIDs(in: world)
        var resolved: [LineID: String] = [:]
        for (lineID, target) in targets {
            guard preferences.overrideID(for: lineID) != nil else { continue }
            if let key = resolvedAppearance(
                for: target,
                preferences: preferences,
                entitlement: entitlement,
                acquiredRealLineIDs: acquired,
                catalog: catalog
            ).effectiveTrainSetKey {
                resolved[lineID] = key
            }
        }
        return resolved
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
                let validKeys = RealLineStock.allSetKeys(ofRealLine: realLineID)
                if !validKeys.contains(option.trainSetKey) {
                    let expectedKey = RealLineStock.setKey(ofRealLine: realLineID)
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

// MARK: - 3D models of a chosen appearance (Decision 1834)

public extension TrainAppearanceOption {
    /// The 3D map's set this appearance is drawn as, near the camera.
    internal var trainSet: Map3DTrainSet? { Map3DTrainSet.byKey[trainSetKey] }

    /// The cab the driver's view shows for this appearance, the one of the
    /// cars drawn (`Map3DTrains.Head.cabVariant`).
    var cabVariant: Map3DCabVariant { Map3DCabModels.variant(forModelKey: trainSetKey) }
}

extension Map3DModelPack {
    /// Decision 1834: ``layout(forType:count:)`` of an appearance chosen for
    /// a train `trainLength` metres long. A set of fixed length (a 16-car
    /// high-speed set) longer than that loses cars from its middle, its two
    /// ends kept, until it is at most half a car over, rather than every car
    /// being squeezed to fit; a shorter one is drawn as it is.
    func wornLayout(forType code: String, count: Int, trainLength: Float) -> [LaidCar]? {
        guard let laid = layout(forType: code, count: count) else { return nil }
        guard let set = drawnSet(forKey: code, count: count), set.fixedCars != nil, index(of: set.tenderName) == nil else { return laid }
        let room = trainLength + Self.wornSlack
        var units = laid.count
        var whole = laid.reduce(0) { $0 + $1.length }
        while units > 1, whole > room {
            units -= 1
            // The car before the tail goes; the last one left is the head.
            whole -= laid[max(units - 1, 1)].length
        }
        guard units < laid.count else { return laid }
        return (0..<units).map { at in
            let model = modelIndex(of: set, carIndex: at, count: units) ?? laid[at].model
            return LaidCar(model: model, length: models[model].length, gap: 0)
        }
    }

    /// Half a drawn car (``TrainCars/drawnCarLength``), in metres.
    private static let wornSlack: Float = 10
}
