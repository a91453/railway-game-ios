// Decision 1660 (docs/decisions/1660.md): Cross-platform pure-value rules for
// IAP-1 that carry zero dependency on pending App Store Connect constants
// (product identifier, Family Sharing toggle, or final firstLockedBuild cutoff):
//
// 1. `AppStoreOriginalBuildGate`: parses leading decimal `CFBundleVersion`
//    build numbers from `AppTransaction.originalAppVersion`, distinguishes
//    `.production` / `.sandbox` / `.xcode` environments, rejects the StoreKit
//    sandbox `"1.0"` placeholder and malformed inputs, checks caller-supplied
//    `firstLockedBuild` cutoffs for legacy free migration, and enforces the
//    evidence-based downgrade ("有證據才降級") offline cache protection rule
//    while preserving IAP-0 option 4A save playability.
// 2. `AppStoreStarterRegionInferenceEngine`: resolves the player's free
//    starter region strictly along the five-layer fallback order ratified in
//    Decision 1649 (`AppStoreIAPEntitlementSpec` / `IAPStarterRegionSource`):
//      Layer 1: device-local `LauncherPreferences.freeMap`
//      Layer 2: Keychain `FreeMapKeychain`
//      Layer 3: `LauncherPreferences.airRoutesOpened` first eligible region
//      Layer 4: earliest readable real-world save ordered by `SaveLibrary.Entry.row`
//               UTC creation timestamp ascending (fixing the legacy `savedAt`
//               ordering bug, plus ASCII `-` vs `.` / `-10` vs `-2` collision
//               tie-breaking), scanning up to `maxRealWorldSavesToScan` (default 3)
//      Layer 5: `.needsUserSelection` (`.unselectedFirstLaunch`)
//    Only launch regions in `AppStoreIAPEntitlementRegistry.regions` are
//    eligible; always-free regions (e.g. Rovaniemi), unlaunched/unknown map
//    IDs, and caller-supplied `revokedRegions` are excluded with an explicit
//    diagnostic trace.
//
// Pure values only: `import Foundation`, no StoreKit, no wall clock, no
// randomness, no hardcoded App Store Connect constants. Compiles and tests
// identically on Linux and Apple platforms.

import Foundation

// MARK: - Component A: AppStoreOriginalBuildGate

/// StoreKit `AppTransaction.Environment` mapped to a cross-platform value type.
/// Only `.production` is ever eligible for legacy free migration; `.sandbox`
/// and `.xcode` return placeholder `"1.0"` versions and must never grant access.
public enum AppStoreTransactionEnvironment: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case production
    case sandbox
    case xcode
}

/// Detailed parse outcome for `AppTransaction.originalAppVersion` (which holds
/// `CFBundleVersion` on iOS, or `"1.0"` in StoreKit sandbox/Xcode environments).
public enum AppStoreBuildNumberParseResult: Sendable, Equatable, Hashable, Codable {
    /// Positive leading integer build number parsed successfully.
    case valid(Int)
    /// Input was `nil`.
    case missing
    /// Input was empty or whitespace-only.
    case empty
    /// Input matched the StoreKit sandbox/review placeholder string `"1.0"`.
    case sandboxPlaceholder
    /// Leading digits parsed to zero or a non-positive value.
    case nonPositive(Int)
    /// Leading digits exceeded `Int.max`.
    case overflow
    /// Input did not begin with a valid positive decimal build number or had an invalid suffix.
    case invalidFormat

    /// The parsed positive build number when `.valid`, otherwise `nil`.
    public var buildNumber: Int? {
        if case .valid(let build) = self { return build }
        return nil
    }
}

/// Why `AppStoreOriginalBuildGate.evaluateLegacyBuild` declined legacy free access.
public enum AppStoreLegacyBuildDenialReason: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Caller passed `firstLockedBuild == nil` (legacy migration disabled, e.g. 1.0 first public release).
    case gateDisabledNoCutoff
    /// Caller passed `firstLockedBuild <= 1`, leaving no valid positive build strictly below the cutoff.
    case invalidCutoffThreshold
    /// Transaction came from `.sandbox` or `.xcode`, never eligible for legacy free migration.
    case nonProductionEnvironment
    /// `originalAppVersion` was StoreKit's `"1.0"` sandbox placeholder (rejected even if environment claims production).
    case sandboxPlaceholderVersion
    /// `originalAppVersion` was `nil`, empty, non-positive, overflowed, or malformed.
    case missingOrUnparseableVersion
    /// Parsed positive production build was `>= firstLockedBuild`.
    case buildAtOrAboveCutoff
}

/// Verdict of comparing an `AppTransaction`'s original build against a caller-supplied cutoff.
public enum AppStoreLegacyBuildVerdict: Sendable, Equatable, Hashable, Codable {
    /// Production user whose original build is strictly earlier than `firstLockedBuild`.
    case legacyFreeAccess(parsedBuild: Int, firstLockedBuild: Int)
    /// User does not qualify for legacy free migration and follows normal free-starter / bundle rules.
    case standardLocked(reason: AppStoreLegacyBuildDenialReason, parsedBuild: Int?)

    public var isLegacyFreeAccess: Bool {
        if case .legacyFreeAccess = self { return true }
        return false
    }

    public var parsedBuild: Int? {
        switch self {
        case .legacyFreeAccess(let build, _): return build
        case .standardLocked(_, let build): return build
        }
    }
}

/// Paid non-consumable ownership channels from StoreKit 2.
public enum AppStorePaidOwnershipKind: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case purchased
    case familyShared
}

/// Explicit StoreKit revocation reasons that provide definitive downgrade evidence.
public enum AppStoreRevocationCause: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case refunded
    case familySharingExited
    case entitlementExpired
}

/// Effective unlock origin derived from locally cached verification flags.
public enum AppStoreEffectiveUnlockOrigin: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    case purchased
    case familyShared
    case legacyFreeAccess
    case locked
}

/// Device-local cached unlock state (UserDefaults only, never synced via iCloud KVS).
/// Keeps paid ownership and verified legacy production eligibility orthogonal so that
/// StoreKit IAP sync/revocation never erases a verified legacy production entitlement.
public struct AppStoreCachedUnlockState: Sendable, Equatable, Hashable, Codable {
    public var paidOwnership: AppStorePaidOwnershipKind?
    public var legacyFreeAccessVerified: Bool

    public init(
        paidOwnership: AppStorePaidOwnershipKind? = nil,
        legacyFreeAccessVerified: Bool = false
    ) {
        self.paidOwnership = paidOwnership
        self.legacyFreeAccessVerified = legacyFreeAccessVerified
    }

    public var isUnlocked: Bool {
        paidOwnership != nil || legacyFreeAccessVerified
    }

    public var effectiveOrigin: AppStoreEffectiveUnlockOrigin {
        if let paidOwnership {
            switch paidOwnership {
            case .purchased: return .purchased
            case .familyShared: return .familyShared
            }
        }
        if legacyFreeAccessVerified {
            return .legacyFreeAccess
        }
        return .locked
    }
}

/// Single unit of evidence delivered by StoreKit 2 or `AppTransaction` for cache reconciliation.
public enum AppStoreEntitlementEvidence: Sendable, Equatable, Hashable, Codable {
    /// Verified active paid or family-shared `allRegionsBundle` transaction.
    case verifiedActive(ownership: AppStorePaidOwnershipKind)
    /// Verified `AppTransaction` carrying `originalAppVersion` and `environment`.
    case appTransaction(originalAppVersion: String?, environment: AppStoreTransactionEnvironment)
    /// Ask to Buy pending guardian approval: grants nothing and revokes nothing.
    case pendingAskToBuy
    /// Explicit StoreKit revocation (`revocationDate != nil`): definitive downgrade evidence for paid ownership.
    case revoked(cause: AppStoreRevocationCause)
    /// Authoritative online confirmation (e.g. `AppStore.sync()` succeeded with empty active entitlements).
    case notOwnedConfirmed
    /// Failed JWS signature verification: never trusted to grant or downgrade.
    case unverifiedSignature
    /// Offline, timeout, transient StoreKit error, or empty non-authoritative query: preserves cache verbatim.
    case unavailableOffline
}

/// How `AppStoreOriginalBuildGate.reconcileEntitlement` updated cached access.
public enum AppStoreEntitlementTransition: Sendable, Equatable, Hashable, Codable {
    case grantedPaid(AppStorePaidOwnershipKind)
    case grantedLegacyFreeAccess(parsedBuild: Int)
    case preservedCacheOffline
    case preservedCacheUnverified
    case preservedCachePending
    case preservedCacheNoChange
    case downgradedByRevocation(AppStoreRevocationCause)
    case downgradedByConfirmedNotOwned
    case paidRevokedRetainedLegacy(AppStoreRevocationCause)
    case paidClearedRetainedLegacy
}

/// Result of applying evidence to locally cached unlock state under the
/// evidence-based downgrade ("有證據才降級") and IAP-0 4A preservation rules.
public struct AppStoreEntitlementReconciliation: Sendable, Equatable, Hashable, Codable {
    public var previousState: AppStoreCachedUnlockState
    public var nextState: AppStoreCachedUnlockState
    public var transition: AppStoreEntitlementTransition
    /// `true` only when effective access actually transitioned from unlocked to locked.
    public var downgraded: Bool
    /// Always `true` (IAP-0 option 4A): existing saves stay readable, playable, and saveable, with zero deletions.
    public var existingSavesRemainPlayable: Bool
    /// Populated when `.appTransaction` evidence was evaluated.
    public var legacyVerdict: AppStoreLegacyBuildVerdict?
    public var diagnosticReason: String

    public init(
        previousState: AppStoreCachedUnlockState,
        nextState: AppStoreCachedUnlockState,
        transition: AppStoreEntitlementTransition,
        downgraded: Bool,
        existingSavesRemainPlayable: Bool = true,
        legacyVerdict: AppStoreLegacyBuildVerdict? = nil,
        diagnosticReason: String
    ) {
        self.previousState = previousState
        self.nextState = nextState
        self.transition = transition
        self.downgraded = downgraded
        self.existingSavesRemainPlayable = existingSavesRemainPlayable
        self.legacyVerdict = legacyVerdict
        self.diagnosticReason = diagnosticReason
    }
}

/// Pure-value legacy `AppTransaction` build gate and evidence-based offline cache protector.
public enum AppStoreOriginalBuildGate {
    /// Parses `originalAppVersion` (iOS `CFBundleVersion`, e.g. `"175"`, `"175.0"`,
    /// `"175.2"`, `"175 (debug)"`, `" 174 "`) into its leading positive decimal integer.
    ///
    /// Rejects `nil`, empty/whitespace strings, StoreKit's sandbox sentinel `"1.0"`,
    /// zero/negative values, non-ASCII digits, malformed suffixes (e.g. `"175abc"`, `"175."`),
    /// and integer overflow. Never uses lexicographical string comparison.
    public static func parseBuildNumber(_ rawVersion: String?) -> AppStoreBuildNumberParseResult {
        guard let rawVersion else { return .missing }
        let trimmed = rawVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }
        if trimmed == "1.0" {
            return .sandboxPlaceholder
        }

        let digits = trimmed.prefix(while: { $0.isASCII && $0.isNumber })
        guard !digits.isEmpty else { return .invalidFormat }

        let remainder = trimmed.dropFirst(digits.count)
        if let separator = remainder.first {
            if separator == "." {
                let afterDot = remainder.dropFirst()
                guard let nextChar = afterDot.first, nextChar.isASCII && nextChar.isNumber else {
                    return .invalidFormat
                }
            } else if separator != " " && separator != "\t" && separator != "(" && separator != "-" && separator != "+" {
                return .invalidFormat
            }
        }

        guard let value = Int(digits) else { return .overflow }
        guard value > 0 else { return .nonPositive(value) }
        return .valid(value)
    }

    /// Convenience accessor returning the parsed positive leading build integer, or `nil`.
    public static func parseLeadingBuildNumber(_ rawVersion: String?) -> Int? {
        parseBuildNumber(rawVersion).buildNumber
    }

    /// Evaluates whether an `AppTransaction` qualifies for legacy free access against a
    /// caller-supplied `firstLockedBuild` cutoff (never hardcoded here).
    ///
    /// Grants `.legacyFreeAccess` if and only if:
    /// 1. `firstLockedBuild` is non-nil and `> 1`,
    /// 2. `environment == .production` (rejecting `.sandbox` and `.xcode`),
    /// 3. `originalAppVersion` parses to a positive decimal integer (rejecting `"1.0"` and malformed inputs),
    /// 4. `parsedBuild < firstLockedBuild` using integer arithmetic.
    public static func evaluateLegacyBuild(
        originalAppVersion: String?,
        environment: AppStoreTransactionEnvironment,
        firstLockedBuild: Int?
    ) -> AppStoreLegacyBuildVerdict {
        guard let cutoff = firstLockedBuild else {
            return .standardLocked(reason: .gateDisabledNoCutoff, parsedBuild: nil)
        }
        guard cutoff > 1 else {
            return .standardLocked(reason: .invalidCutoffThreshold, parsedBuild: nil)
        }

        let parsed = parseBuildNumber(originalAppVersion)
        guard environment == .production else {
            return .standardLocked(reason: .nonProductionEnvironment, parsedBuild: parsed.buildNumber)
        }

        switch parsed {
        case .sandboxPlaceholder:
            return .standardLocked(reason: .sandboxPlaceholderVersion, parsedBuild: nil)
        case .missing, .empty, .nonPositive, .overflow, .invalidFormat:
            return .standardLocked(reason: .missingOrUnparseableVersion, parsedBuild: nil)
        case .valid(let build):
            if build < cutoff {
                return .legacyFreeAccess(parsedBuild: build, firstLockedBuild: cutoff)
            }
            return .standardLocked(reason: .buildAtOrAboveCutoff, parsedBuild: build)
        }
    }

    /// Applies one StoreKit / `AppTransaction` evidence event to the device-local cached
    /// unlock state under the "有證據才降級" (evidence-based downgrade) rule:
    /// - Offline / transient errors / unverified signatures / Ask to Buy pending NEVER downgrade cached access.
    /// - Only explicit revocation (`revocationDate != nil`) or authoritative online `notOwnedConfirmed`
    ///   clears cached paid access, and existing saves always remain playable (IAP-0 4A).
    public static func reconcileEntitlement(
        cached: AppStoreCachedUnlockState,
        evidence: AppStoreEntitlementEvidence,
        firstLockedBuild: Int? = nil
    ) -> AppStoreEntitlementReconciliation {
        var next = cached
        let transition: AppStoreEntitlementTransition
        var legacyVerdict: AppStoreLegacyBuildVerdict?
        let reason: String

        switch evidence {
        case .verifiedActive(let ownership):
            next.paidOwnership = ownership
            transition = .grantedPaid(ownership)
            reason = "verifiedActive ownership=\(ownership.rawValue)"

        case .appTransaction(let originalAppVersion, let environment):
            let verdict = evaluateLegacyBuild(
                originalAppVersion: originalAppVersion,
                environment: environment,
                firstLockedBuild: firstLockedBuild
            )
            legacyVerdict = verdict
            switch verdict {
            case .legacyFreeAccess(let build, let cutoff):
                next.legacyFreeAccessVerified = true
                transition = .grantedLegacyFreeAccess(parsedBuild: build)
                reason = "legacyFreeAccess build=\(build) cutoff=\(cutoff)"
            case .standardLocked(let denial, let build):
                transition = .preservedCacheNoChange
                let buildLabel = build.map(String.init) ?? "nil"
                reason = "legacyDenied reason=\(denial.rawValue) build=\(buildLabel) preservedCache=\(cached.effectiveOrigin.rawValue)"
            }

        case .pendingAskToBuy:
            transition = .preservedCachePending
            reason = "pendingAskToBuy preservedCache=\(cached.effectiveOrigin.rawValue)"

        case .unverifiedSignature:
            transition = .preservedCacheUnverified
            reason = "unverifiedSignature preservedCache=\(cached.effectiveOrigin.rawValue)"

        case .unavailableOffline:
            transition = .preservedCacheOffline
            reason = "unavailableOffline preservedCache=\(cached.effectiveOrigin.rawValue)"

        case .revoked(let cause):
            if cached.paidOwnership != nil {
                next.paidOwnership = nil
                if next.isUnlocked {
                    transition = .paidRevokedRetainedLegacy(cause)
                    reason = "revoked cause=\(cause.rawValue) paidCleared retainedLegacy=true"
                } else {
                    transition = .downgradedByRevocation(cause)
                    reason = "revoked cause=\(cause.rawValue) downgraded=true existingSavesPlayable4A=true"
                }
            } else {
                transition = .preservedCacheNoChange
                reason = "revoked cause=\(cause.rawValue) noCachedPaidAccess"
            }

        case .notOwnedConfirmed:
            if cached.paidOwnership != nil {
                next.paidOwnership = nil
                if next.isUnlocked {
                    transition = .paidClearedRetainedLegacy
                    reason = "notOwnedConfirmed paidCleared retainedLegacy=true"
                } else {
                    transition = .downgradedByConfirmedNotOwned
                    reason = "notOwnedConfirmed downgraded=true existingSavesPlayable4A=true"
                }
            } else {
                transition = .preservedCacheNoChange
                reason = "notOwnedConfirmed noCachedPaidAccess"
            }
        }

        let downgraded = cached.isUnlocked && !next.isUnlocked
        return AppStoreEntitlementReconciliation(
            previousState: cached,
            nextState: next,
            transition: transition,
            downgraded: downgraded,
            existingSavesRemainPlayable: true,
            legacyVerdict: legacyVerdict,
            diagnosticReason: reason
        )
    }
}

// MARK: - Component B: AppStoreStarterRegionInferenceEngine

/// Parsed UTC creation timestamp from `SaveLibrary.Entry.row` (`save-yyyy-MM-dd HHmmss[-N].json`).
/// Pure integer components avoid `DateFormatter` locale/timezone drift and fix both:
/// - sorting by `Entry.savedAt` (last-modified time) instead of creation time, and
/// - ASCII string sorting traps (`'-'` < `'.'` placing `-2.json` before `.json`, and `"-10"` before `"-2"`).
public struct AppStoreSaveRowCreationStamp: Sendable, Equatable, Hashable, Codable, Comparable {
    public var year: Int
    public var month: Int
    public var day: Int
    public var hour: Int
    public var minute: Int
    public var second: Int
    /// Collision sequence number from `SaveLibrary.freeName`: `1` for `save-<stamp>.json`,
    /// `2` for `save-<stamp>-2.json`, etc.
    public var sequenceNumber: Int

    public init(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        second: Int,
        sequenceNumber: Int = 1
    ) {
        self.year = year
        self.month = month
        self.day = day
        self.hour = hour
        self.minute = minute
        self.second = second
        self.sequenceNumber = sequenceNumber
    }

    public static func < (lhs: AppStoreSaveRowCreationStamp, rhs: AppStoreSaveRowCreationStamp) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        if lhs.day != rhs.day { return lhs.day < rhs.day }
        if lhs.hour != rhs.hour { return lhs.hour < rhs.hour }
        if lhs.minute != rhs.minute { return lhs.minute < rhs.minute }
        if lhs.second != rhs.second { return lhs.second < rhs.second }
        return lhs.sequenceNumber < rhs.sequenceNumber
    }
}

/// Pure-value projection of one `SaveLibrary.Entry` plus its resolved map identifier for Layer 4 inference.
public struct AppStoreSaveCandidate: Sendable, Equatable, Hashable, Codable {
    /// Save filename (`SaveLibrary.Entry.id`), used as final deterministic tie-breaker.
    public var id: String
    /// Save row (`SaveLibrary.Entry.row`), encoding UTC creation timestamp when present.
    public var row: String?
    /// Last saved timestamp in Unix seconds (`SaveLibrary.Entry.savedAt`), used only as a
    /// secondary tie-breaker or fallback when `row` is absent or non-standard.
    public var savedAtUnixSec: Int64?
    /// Whether `SaveSummary.realWorld == true`. Blank/sandbox saves are ignored.
    public var isRealWorld: Bool
    /// Whether `SaveLibrary.Entry.problem == nil`. Unreadable saves are ignored.
    public var isReadable: Bool
    /// Resolved map ID from the save (e.g. `"taiwan"`, `"hongKong"`, `"fukuoka"`, `"kansai"`, `"rovaniemi"`).
    public var mapID: String?

    public init(
        id: String,
        row: String? = nil,
        savedAtUnixSec: Int64? = nil,
        isRealWorld: Bool = true,
        isReadable: Bool = true,
        mapID: String? = nil
    ) {
        self.id = id
        self.row = row
        self.savedAtUnixSec = savedAtUnixSec
        self.isRealWorld = isRealWorld
        self.isReadable = isReadable
        self.mapID = mapID
    }

    /// Bridges directly from an existing `SaveLibrary.Entry` without modifying `SaveLibrary.swift`.
    public init(entry: SaveLibrary.Entry, mapID: String?) {
        let unixSec: Int64?
        if let savedAt = entry.savedAt {
            let interval = savedAt.timeIntervalSince1970.rounded(.down)
            if interval.isFinite, interval >= Double(Int64.min), interval < Double(Int64.max) {
                unixSec = Int64(interval)
            } else {
                unixSec = nil
            }
        } else {
            unixSec = nil
        }
        self.init(
            id: entry.id,
            row: entry.row,
            savedAtUnixSec: unixSec,
            isRealWorld: entry.summary?.realWorld == true,
            isReadable: entry.problem == nil,
            mapID: mapID
        )
    }
}

/// Inputs to the five-layer free starter region inference engine.
public struct AppStoreStarterInferenceInput: Sendable, Equatable, Hashable, Codable {
    /// Layer 1: device-local `LauncherPreferences.freeMap` raw map ID.
    public var launcherPreferencesFreeMapID: String?
    /// Layer 2: Keychain `FreeMapKeychain` raw map ID.
    public var keychainFreeMapID: String?
    /// Layer 3: `LauncherPreferences.airRoutesOpened` raw map IDs in open order.
    public var airRoutesOpenedMapIDs: [String]
    /// Layer 4: Local save entries (readable real-world saves ordered by `Entry.row` UTC creation stamp).
    public var saveCandidates: [AppStoreSaveCandidate]
    /// Launch regions disqualified from free-starter inference (e.g. refunded paid regions).
    public var revokedRegions: Set<IAPRegion>
    /// Maximum number of ordered readable real-world saves scanned in Layer 4 (default `3`).
    public var maxRealWorldSavesToScan: Int

    public init(
        launcherPreferencesFreeMapID: String? = nil,
        keychainFreeMapID: String? = nil,
        airRoutesOpenedMapIDs: [String] = [],
        saveCandidates: [AppStoreSaveCandidate] = [],
        revokedRegions: Set<IAPRegion> = [],
        maxRealWorldSavesToScan: Int = AppStoreStarterRegionInferenceEngine.defaultMaxRealWorldSavesToScan
    ) {
        self.launcherPreferencesFreeMapID = launcherPreferencesFreeMapID
        self.keychainFreeMapID = keychainFreeMapID
        self.airRoutesOpenedMapIDs = airRoutesOpenedMapIDs
        self.saveCandidates = saveCandidates
        self.revokedRegions = revokedRegions
        self.maxRealWorldSavesToScan = maxRealWorldSavesToScan
    }
}

/// Why a candidate inside Layers 1–4 was skipped during starter inference.
public enum AppStoreStarterSkipReason: String, Sendable, Equatable, Hashable, Codable, CaseIterable {
    /// Always-free non-commercial map (e.g. Rovaniemi) that never occupies the starter slot.
    case alwaysFreeNonStarterRegion
    /// Map identifier is empty, unknown, or refers to an unlaunched/retired region.
    case unknownOrUnlaunchedMapID
    /// Candidate region is in `revokedRegions` and disqualified from free-starter eligibility.
    case revokedRegionExcluded
    /// Save is not a real-world map (`SaveSummary.realWorld != true`).
    case nonRealWorldSave
    /// Save failed header/readability checks (`SaveLibrary.Entry.problem != nil`).
    case unreadableSave
    /// Save had no resolved map identifier (e.g. custom free-placement outside map packs).
    case missingMapID
    /// Save ranked beyond `maxRealWorldSavesToScan` in Layer 4.
    case exceededSaveScanLimit
}

/// One skipped candidate recorded for deterministic diagnostics and audit tests.
public struct AppStoreStarterSkippedCandidate: Sendable, Equatable, Hashable, Codable {
    public var layer: IAPStarterRegionSource
    public var candidateID: String
    public var rawMapID: String?
    public var reason: AppStoreStarterSkipReason

    public init(
        layer: IAPStarterRegionSource,
        candidateID: String,
        rawMapID: String?,
        reason: AppStoreStarterSkipReason
    ) {
        self.layer = layer
        self.candidateID = candidateID
        self.rawMapID = rawMapID
        self.reason = reason
    }
}

/// Final outcome of five-layer free starter region inference.
public enum AppStoreStarterInferenceOutcome: Sendable, Equatable, Hashable, Codable {
    /// An eligible launch region was inferred from Layers 1–4.
    case inferred(region: IAPRegion, source: IAPStarterRegionSource)
    /// No eligible evidence found across Layers 1–4; UI presents the 4-pick-1 selection flow.
    case needsUserSelection

    public var region: IAPRegion? {
        if case .inferred(let region, _) = self { return region }
        return nil
    }

    public var source: IAPStarterRegionSource {
        switch self {
        case .inferred(_, let source): return source
        case .needsUserSelection: return .unselectedFirstLaunch
        }
    }

    public var needsUserSelection: Bool {
        if case .needsUserSelection = self { return true }
        return false
    }
}

/// Full deterministic result of five-layer free starter inference, including the
/// sanitized `IAPStarterFallbackInput` and exact `IAPStarterResolution` produced
/// by `AppStoreIAPEntitlementEngine.resolveStarter(from:)`.
public struct AppStoreStarterInferenceResult: Sendable, Equatable, Hashable, Codable {
    public var outcome: AppStoreStarterInferenceOutcome
    public var fallbackInput: IAPStarterFallbackInput
    public var resolution: IAPStarterResolution
    /// Winning save candidate ID when Layer 4 (`earliestRealWorldSave`) supplied the region.
    public var matchedSaveID: String?
    /// Ordered trace of skipped candidates across Layers 1–4.
    public var skippedCandidates: [AppStoreStarterSkippedCandidate]
    /// Deterministic single-line diagnostic summary for telemetry and tests.
    public var diagnosticReason: String

    public init(
        outcome: AppStoreStarterInferenceOutcome,
        fallbackInput: IAPStarterFallbackInput,
        resolution: IAPStarterResolution,
        matchedSaveID: String? = nil,
        skippedCandidates: [AppStoreStarterSkippedCandidate] = [],
        diagnosticReason: String
    ) {
        self.outcome = outcome
        self.fallbackInput = fallbackInput
        self.resolution = resolution
        self.matchedSaveID = matchedSaveID
        self.skippedCandidates = skippedCandidates
        self.diagnosticReason = diagnosticReason
    }
}

/// Deterministic five-layer free starter region inference engine aligned with
/// Decision 1649 (`AppStoreIAPEntitlementSpec` / `AppStoreIAPEntitlementEngine`).
public enum AppStoreStarterRegionInferenceEngine {
    /// Layer 4 scans at most the three earliest readable real-world saves by `Entry.row`.
    public static let defaultMaxRealWorldSavesToScan = 3

    /// Launch real-world 4-pick-1 regions, sourced directly from `AppStoreIAPEntitlementRegistry`.
    public static let eligibleRegions: [IAPRegion] = AppStoreIAPEntitlementRegistry.regions

    /// Always-free real-world map IDs that never consume the free starter slot.
    public static let alwaysFreeNonStarterMapIDs: Set<String> = ["rovaniemi"]

    /// Maps a game/preference map identifier (`AirMap.id`, `OverseasMap.rawValue`, or
    /// `IAPRegion.rawValue`) to an eligible launch `IAPRegion`, or `nil` for Rovaniemi,
    /// blank/sandbox/custom maps, retired keys, or unlaunched regions.
    public static func region(forMapID mapID: String) -> IAPRegion? {
        let candidate: IAPRegion?
        switch mapID {
        case "taiwan":
            candidate = .taiwan
        case "hongKong":
            candidate = .hongKong
        case "fukuoka", "kyushuYamaguchi":
            candidate = .kyushuYamaguchi
        case "kansai":
            candidate = .kansai
        default:
            candidate = nil
        }
        guard let region = candidate, eligibleRegions.contains(region) else { return nil }
        return region
    }

    /// Canonical `AirMap.id` / `OverseasMap.rawValue` corresponding to a launch `IAPRegion`.
    public static func canonicalAirMapID(for region: IAPRegion) -> String {
        switch region {
        case .taiwan: return "taiwan"
        case .hongKong: return "hongKong"
        case .kyushuYamaguchi: return "fukuoka"
        case .kansai: return "kansai"
        }
    }

    /// Whether `mapID` is an always-free real-world region (Rovaniemi) excluded from 4-pick-1.
    public static func isAlwaysFreeNonStarterMapID(_ mapID: String) -> Bool {
        alwaysFreeNonStarterMapIDs.contains(mapID)
    }

    /// Parses a `SaveLibrary.Entry.row` name (`save-YYYY-MM-DD HHMMSS.json` or
    /// `save-YYYY-MM-DD HHMMSS-N.json`) into a validated UTC creation stamp.
    public static func parseSaveRowCreationStamp(_ row: String?) -> AppStoreSaveRowCreationStamp? {
        guard let row,
              row.hasPrefix("save-"),
              row.hasSuffix(".json") else {
            return nil
        }

        let body = row.dropFirst("save-".count).dropLast(".json".count)
        let bytes = Array(body.utf8)
        // Minimum length: "YYYY-MM-DD HHMMSS" == 17 ASCII bytes.
        guard bytes.count >= 17 else { return nil }
        guard bytes[4] == UInt8(ascii: "-"),
              bytes[7] == UInt8(ascii: "-"),
              bytes[10] == UInt8(ascii: " ") else {
            return nil
        }

        guard let year = parseFixedASCIIUnsignedInt(bytes, start: 0, length: 4),
              let month = parseFixedASCIIUnsignedInt(bytes, start: 5, length: 2),
              let day = parseFixedASCIIUnsignedInt(bytes, start: 8, length: 2),
              let hour = parseFixedASCIIUnsignedInt(bytes, start: 11, length: 2),
              let minute = parseFixedASCIIUnsignedInt(bytes, start: 13, length: 2),
              let second = parseFixedASCIIUnsignedInt(bytes, start: 15, length: 2) else {
            return nil
        }

        guard (1...12).contains(month),
              let maxDay = daysInMonth(year: year, month: month),
              (1...maxDay).contains(day),
              (0...23).contains(hour),
              (0...59).contains(minute),
              (0...59).contains(second) else {
            return nil
        }

        let sequenceNumber: Int
        if bytes.count == 17 {
            sequenceNumber = 1
        } else {
            guard bytes[17] == UInt8(ascii: "-"), bytes.count > 18 else { return nil }
            let suffixBytes = bytes[18...]
            // `SaveLibrary.freeName` starts collision suffixes at "-2" with no leading zero.
            guard suffixBytes.first != UInt8(ascii: "0"),
                  let parsedSeq = parseASCIIUnsignedInt(suffixBytes),
                  parsedSeq >= 2 else {
                return nil
            }
            sequenceNumber = parsedSeq
        }

        return AppStoreSaveRowCreationStamp(
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            second: second,
            sequenceNumber: sequenceNumber
        )
    }

    /// Orders readable real-world saves deterministically from earliest game creation to newest:
    /// 1. Deduplicates multiple entries (e.g. autosaves + manual file) pointing to the same non-empty `row`,
    ///    preferring an entry with a resolved `mapID`, then manual (`id == row`), then earliest `savedAtUnixSec`, then `id`.
    /// 2. Tier 0: Valid parsed `Entry.row` UTC creation stamp ascending (`sequenceNumber` 1 before `-2` before `-10`).
    /// 3. Tier 1: Non-empty custom `row` (non-standard filename), ordered by `savedAtUnixSec` ascending (`nil` last), `row`, `id`.
    /// 4. Tier 2: `row == nil` (autosaves with no manual row), ordered by `savedAtUnixSec` ascending (`nil` last), `id`.
    ///
    /// Output is completely invariant to input array order.
    public static func orderedRealWorldSaves(_ candidates: [AppStoreSaveCandidate]) -> [AppStoreSaveCandidate] {
        let eligible = candidates.filter { $0.isReadable && $0.isRealWorld }

        var byRow: [String: AppStoreSaveCandidate] = [:]
        var rowless: [AppStoreSaveCandidate] = []

        for candidate in eligible {
            if let normalizedRow = normalizedNonEmptyRow(candidate.row) {
                var normalized = candidate
                normalized.row = normalizedRow
                if let existing = byRow[normalizedRow] {
                    if isBetterRowRepresentative(normalized, than: existing) {
                        byRow[normalizedRow] = normalized
                    }
                } else {
                    byRow[normalizedRow] = normalized
                }
            } else {
                var normalized = candidate
                normalized.row = nil
                rowless.append(normalized)
            }
        }

        let combined = Array(byRow.values) + rowless
        return combined.sorted(by: compareSaveCandidates)
    }

    /// Runs the full five-layer free starter region inference:
    /// 1. `launcherPreferencesFreeMap`
    /// 2. `keychainFreeMap`
    /// 3. `airRoutesOpenedFirst`
    /// 4. `earliestRealWorldSave` (by `Entry.row` UTC creation timestamp ascending, up to `maxRealWorldSavesToScan`)
    /// 5. `unselectedFirstLaunch` (`.needsUserSelection`)
    ///
    /// Delegates final fallback resolution to `AppStoreIAPEntitlementEngine.resolveStarter(from:)`
    /// to preserve a single source of truth with Decision 1649.
    public static func inferStarterRegion(from input: AppStoreStarterInferenceInput) -> AppStoreStarterInferenceResult {
        var skipped: [AppStoreStarterSkippedCandidate] = []

        // Layer 1: device-local LauncherPreferences.freeMap
        let layer1: IAPRegion?
        if let rawPrefs = input.launcherPreferencesFreeMapID {
            layer1 = resolveEligibleRegion(
                rawMapID: rawPrefs,
                revokedRegions: input.revokedRegions,
                layer: .launcherPreferencesFreeMap,
                candidateID: "launcherPreferences.freeMap",
                skipped: &skipped
            )
        } else {
            layer1 = nil
        }

        // Layer 2: Keychain FreeMapKeychain
        let layer2: IAPRegion?
        if let rawKeychain = input.keychainFreeMapID {
            layer2 = resolveEligibleRegion(
                rawMapID: rawKeychain,
                revokedRegions: input.revokedRegions,
                layer: .keychainFreeMap,
                candidateID: "keychain.freeMap",
                skipped: &skipped
            )
        } else {
            layer2 = nil
        }

        // Layer 3: LauncherPreferences.airRoutesOpened (first eligible non-revoked launch region)
        var layer3: IAPRegion?
        for (index, rawMapID) in input.airRoutesOpenedMapIDs.enumerated() {
            if let region = resolveEligibleRegion(
                rawMapID: rawMapID,
                revokedRegions: input.revokedRegions,
                layer: .airRoutesOpenedFirst,
                candidateID: "airRoutesOpened[\(index)]",
                skipped: &skipped
            ) {
                layer3 = region
                break
            }
        }

        // Layer 4: Earliest readable real-world save by Entry.row UTC creation timestamp
        let invalidSaves = input.saveCandidates
            .filter { !$0.isReadable || !$0.isRealWorld }
            .sorted { lhs, rhs in
                if lhs.id != rhs.id { return lhs.id < rhs.id }
                return (lhs.row ?? "") < (rhs.row ?? "")
            }
        for candidate in invalidSaves {
            let reason: AppStoreStarterSkipReason = !candidate.isReadable ? .unreadableSave : .nonRealWorldSave
            skipped.append(
                AppStoreStarterSkippedCandidate(
                    layer: .earliestRealWorldSave,
                    candidateID: candidate.id,
                    rawMapID: candidate.mapID,
                    reason: reason
                )
            )
        }

        let orderedSaves = orderedRealWorldSaves(input.saveCandidates)
        let scanLimit = max(0, input.maxRealWorldSavesToScan)
        var layer4: IAPRegion?
        var layer4MatchedSaveID: String?

        for (index, candidate) in orderedSaves.enumerated() {
            if index >= scanLimit {
                if layer4 == nil {
                    skipped.append(
                        AppStoreStarterSkippedCandidate(
                            layer: .earliestRealWorldSave,
                            candidateID: candidate.id,
                            rawMapID: candidate.mapID,
                            reason: .exceededSaveScanLimit
                        )
                    )
                }
                continue
            }

            guard let rawMapID = candidate.mapID else {
                skipped.append(
                    AppStoreStarterSkippedCandidate(
                        layer: .earliestRealWorldSave,
                        candidateID: candidate.id,
                        rawMapID: nil,
                        reason: .missingMapID
                    )
                )
                continue
            }

            if let region = resolveEligibleRegion(
                rawMapID: rawMapID,
                revokedRegions: input.revokedRegions,
                layer: .earliestRealWorldSave,
                candidateID: candidate.id,
                skipped: &skipped
            ) {
                layer4 = region
                layer4MatchedSaveID = candidate.id
                break
            }
        }

        let fallbackInput = IAPStarterFallbackInput(
            launcherPreferencesFreeMap: layer1,
            keychainFreeMap: layer2,
            airRoutesOpenedFirst: layer3,
            earliestRealWorldSave: layer4
        )
        let resolution = AppStoreIAPEntitlementEngine.resolveStarter(from: fallbackInput)

        if let resolvedRegion = resolution.region {
            let winningSaveID = (resolution.source == .earliestRealWorldSave) ? layer4MatchedSaveID : nil
            let saveSuffix = winningSaveID.map { " save=\($0)" } ?? ""
            return AppStoreStarterInferenceResult(
                outcome: .inferred(region: resolvedRegion, source: resolution.source),
                fallbackInput: fallbackInput,
                resolution: resolution,
                matchedSaveID: winningSaveID,
                skippedCandidates: skipped,
                diagnosticReason: "inferred region=\(resolvedRegion.rawValue) source=\(resolution.source.rawValue)\(saveSuffix)"
            )
        }

        return AppStoreStarterInferenceResult(
            outcome: .needsUserSelection,
            fallbackInput: fallbackInput,
            resolution: resolution,
            matchedSaveID: nil,
            skippedCandidates: skipped,
            diagnosticReason: "needsUserSelection source=\(resolution.source.rawValue) skipped=\(skipped.count)"
        )
    }

    // MARK: - Private helpers

    private static func resolveEligibleRegion(
        rawMapID: String,
        revokedRegions: Set<IAPRegion>,
        layer: IAPStarterRegionSource,
        candidateID: String,
        skipped: inout [AppStoreStarterSkippedCandidate]
    ) -> IAPRegion? {
        if isAlwaysFreeNonStarterMapID(rawMapID) {
            skipped.append(
                AppStoreStarterSkippedCandidate(
                    layer: layer,
                    candidateID: candidateID,
                    rawMapID: rawMapID,
                    reason: .alwaysFreeNonStarterRegion
                )
            )
            return nil
        }
        guard let region = region(forMapID: rawMapID) else {
            skipped.append(
                AppStoreStarterSkippedCandidate(
                    layer: layer,
                    candidateID: candidateID,
                    rawMapID: rawMapID,
                    reason: .unknownOrUnlaunchedMapID
                )
            )
            return nil
        }
        if revokedRegions.contains(region) {
            skipped.append(
                AppStoreStarterSkippedCandidate(
                    layer: layer,
                    candidateID: candidateID,
                    rawMapID: rawMapID,
                    reason: .revokedRegionExcluded
                )
            )
            return nil
        }
        return region
    }

    private static func normalizedNonEmptyRow(_ row: String?) -> String? {
        guard let row else { return nil }
        let trimmed = row.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func isBetterRowRepresentative(_ lhs: AppStoreSaveCandidate, than rhs: AppStoreSaveCandidate) -> Bool {
        let lhsHasMap = lhs.mapID != nil
        let rhsHasMap = rhs.mapID != nil
        if lhsHasMap != rhsHasMap { return lhsHasMap }

        let lhsIsManualFile = lhs.row != nil && lhs.id == lhs.row
        let rhsIsManualFile = rhs.row != nil && rhs.id == rhs.row
        if lhsIsManualFile != rhsIsManualFile { return lhsIsManualFile }

        if let cmp = compareOptionalInt64AscendingNilLast(lhs.savedAtUnixSec, rhs.savedAtUnixSec) {
            return cmp
        }
        return lhs.id < rhs.id
    }

    private static func compareSaveCandidates(_ lhs: AppStoreSaveCandidate, _ rhs: AppStoreSaveCandidate) -> Bool {
        let lhsStamp = parseSaveRowCreationStamp(lhs.row)
        let rhsStamp = parseSaveRowCreationStamp(rhs.row)

        let lhsTier = saveOrderingTier(row: lhs.row, stamp: lhsStamp)
        let rhsTier = saveOrderingTier(row: rhs.row, stamp: rhsStamp)
        if lhsTier != rhsTier { return lhsTier < rhsTier }

        if let left = lhsStamp, let right = rhsStamp, left != right {
            return left < right
        }

        if let cmp = compareOptionalInt64AscendingNilLast(lhs.savedAtUnixSec, rhs.savedAtUnixSec) {
            return cmp
        }

        let lhsRow = lhs.row ?? ""
        let rhsRow = rhs.row ?? ""
        if lhsRow != rhsRow { return lhsRow < rhsRow }

        return lhs.id < rhs.id
    }

    private static func saveOrderingTier(row: String?, stamp: AppStoreSaveRowCreationStamp?) -> Int {
        if stamp != nil { return 0 }
        if row != nil { return 1 }
        return 2
    }

    private static func compareOptionalInt64AscendingNilLast(_ lhs: Int64?, _ rhs: Int64?) -> Bool? {
        switch (lhs, rhs) {
        case let (left?, right?) where left != right:
            return left < right
        case (.some, nil):
            return true
        case (nil, .some):
            return false
        default:
            return nil
        }
    }

    private static func parseFixedASCIIUnsignedInt(_ bytes: [UInt8], start: Int, length: Int) -> Int? {
        parseASCIIUnsignedInt(bytes[start..<(start + length)])
    }

    private static func parseASCIIUnsignedInt(_ slice: ArraySlice<UInt8>) -> Int? {
        guard !slice.isEmpty else { return nil }
        var value = 0
        for byte in slice {
            guard byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9") else { return nil }
            let digit = Int(byte - UInt8(ascii: "0"))
            let (mul, overflow1) = value.multipliedReportingOverflow(by: 10)
            if overflow1 { return nil }
            let (add, overflow2) = mul.addingReportingOverflow(digit)
            if overflow2 { return nil }
            value = add
        }
        return value
    }

    private static func daysInMonth(year: Int, month: Int) -> Int? {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: return 31
        case 4, 6, 9, 11: return 30
        case 2:
            let isLeap = (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
            return isLeap ? 29 : 28
        default:
            return nil
        }
    }
}
