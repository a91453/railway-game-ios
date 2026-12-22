import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 1801 (PATCH-8 / R-12): extends the 5A trademark guardrail
/// (`TrainAppearanceOverrideEngine.trademarkViolations(in:)`) to every
/// player-facing function of `MapUnlockCopy` across English, Traditional
/// Chinese, and Japanese.
///
/// Whitelist is strictly restricted to the standard geographic region name
/// "京阪神" (whose characters contain the operator substrings "京阪" and "阪神")
/// and the four existing `OverseasMap.name(in:)` region names.
final class MapUnlockCopyTrademarkTests: XCTestCase {
    private static func whitelistedRegionNames(in language: DisplayLanguage) -> [String] {
        var names: Set<String> = ["京阪神"]
        for map in OverseasMap.allCases {
            names.insert(map.name(in: language))
        }
        return names.sorted { lhs, rhs in
            if lhs.count != rhs.count { return lhs.count > rhs.count }
            return lhs < rhs
        }
    }

    private static func scrubbingWhitelistedRegions(_ text: String, in language: DisplayLanguage) -> String {
        var scrubbed = text
        for allowed in whitelistedRegionNames(in: language) where !allowed.isEmpty {
            scrubbed = scrubbed.replacingOccurrences(of: allowed, with: " ")
        }
        return scrubbed
    }

    private static func trademarkViolations(_ text: String, in language: DisplayLanguage) -> [String] {
        TrainAppearanceOverrideEngine.trademarkViolations(
            in: scrubbingWhitelistedRegions(text, in: language)
        )
    }

    private static func makeSnapshot(
        isPaywallActive: Bool = true,
        unlockOrigin: AppStoreEffectiveUnlockOrigin,
        starterRegion: IAPRegion? = nil,
        needsStarterSelection: Bool = false
    ) -> IAPCoordinatorSnapshot {
        IAPCoordinatorSnapshot(
            isPaywallActive: isPaywallActive,
            configurationIssues: [],
            phase: .idle,
            isBusy: false,
            regions: IAPRegion.allCases.map { region in
                IAPRegionAccess(
                    region: region,
                    origin: unlockOrigin == .purchased ? .purchasedBundle : (starterRegion == region ? .freeStarter : .locked),
                    canStartNewGame: unlockOrigin != .locked || starterRegion == region,
                    canOpenExistingSave: true,
                    canSaveExistingGame: true
                )
            },
            unlockOrigin: unlockOrigin,
            starterRegion: starterRegion,
            starterSource: starterRegion == nil ? .unselectedFirstLaunch : .launcherPreferencesFreeMap,
            claimableStarterRegions: needsStarterSelection ? IAPRegion.allCases : [],
            needsStarterSelection: needsStarterSelection,
            starterMapIDForLocalPreferences: nil,
            isAwaitingApproval: false,
            isPurchaseStillProcessing: false,
            purchaseVerdict: unlockOrigin == .locked ? .allowedPurchase : .alreadyOwnedBlocked,
            canPurchase: unlockOrigin == .locked,
            canRestore: true,
            product: nil,
            productAvailability: .available,
            revokedRegions: (!needsStarterSelection && unlockOrigin == .locked && starterRegion == nil) ? IAPRegion.allCases : [],
            entitlementLossNotice: nil,
            offlineAccess: nil,
            lastVerifiedAtUnixSec: 0,
            needsRefresh: false,
            storageHealth: .healthy,
            storeEnvironment: nil,
            rejectedUnverifiedCount: 0,
            auditTrail: []
        )
    }

    func testAllMapUnlockCopyFunctionsAreZeroTrademarkViolationsAcrossAllThreeLanguages() {
        let snapshots: [(label: String, snapshot: IAPCoordinatorSnapshot)] = [
            ("paywallOff", Self.makeSnapshot(isPaywallActive: false, unlockOrigin: .locked)),
            ("purchased", Self.makeSnapshot(unlockOrigin: .purchased)),
            ("familyShared", Self.makeSnapshot(unlockOrigin: .familyShared)),
            ("legacy", Self.makeSnapshot(unlockOrigin: .legacyFreeAccess)),
            ("lockedUnselected", Self.makeSnapshot(unlockOrigin: .locked, needsStarterSelection: true)),
            ("lockedRefunded", Self.makeSnapshot(unlockOrigin: .locked, starterRegion: nil, needsStarterSelection: false)),
        ] + IAPRegion.allCases.map { region in
            ("lockedStarter.\(region.rawValue)", Self.makeSnapshot(unlockOrigin: .locked, starterRegion: region, needsStarterSelection: false))
        }

        var checkedCount = 0
        for language in DisplayLanguage.allCases {
            var entries: [(name: String, text: String)] = [
                ("productName", MapUnlockCopy.productName(in: language)),
                ("regionList", MapUnlockCopy.regionList(in: language)),
                ("paywallLead", MapUnlockCopy.paywallLead(in: language)),
                ("paywallList", MapUnlockCopy.paywallList(in: language)),
                ("paywallOneTime", MapUnlockCopy.paywallOneTime(in: language)),
                ("paywallSaves", MapUnlockCopy.paywallSaves(in: language)),
                ("paywallDownload", MapUnlockCopy.paywallDownload(in: language)),
                ("paywallBuy", MapUnlockCopy.paywallBuy(price: "PRICE_TOKEN", in: language)),
                ("paywallBuyLoading", MapUnlockCopy.paywallBuyLoading(in: language)),
                ("paywallRetry", MapUnlockCopy.paywallRetry(in: language)),
                ("paywallRestore", MapUnlockCopy.paywallRestore(in: language)),
                ("paywallClose", MapUnlockCopy.paywallClose(in: language)),
                ("paywallPlay", MapUnlockCopy.paywallPlay(in: language)),
                ("seeDetails", MapUnlockCopy.seeDetails(in: language)),
                ("lockedRow", MapUnlockCopy.lockedRow(in: language)),
                ("freeHintPicker", MapUnlockCopy.freeHintPicker(in: language)),
                ("freeConfirmBody", MapUnlockCopy.freeConfirmBody(in: language)),
                ("freeConfirmCancel", MapUnlockCopy.freeConfirmCancel(in: language)),
                ("freeNoneRefunded", MapUnlockCopy.freeNoneRefunded(in: language)),
                ("resultStorage", MapUnlockCopy.resultStorage(in: language)),
                ("resultBought", MapUnlockCopy.resultBought(in: language)),
                ("resultAskToBuy", MapUnlockCopy.resultAskToBuy(in: language)),
                ("resultTimeout", MapUnlockCopy.resultTimeout(in: language)),
                ("resultOffline", MapUnlockCopy.resultOffline(in: language)),
                ("resultFailed", MapUnlockCopy.resultFailed(in: language)),
                ("resultUnverified", MapUnlockCopy.resultUnverified(in: language)),
                ("resultRestricted", MapUnlockCopy.resultRestricted(in: language)),
                ("resultUnavailable", MapUnlockCopy.resultUnavailable(in: language)),
                ("resultRestored", MapUnlockCopy.resultRestored(in: language)),
                ("resultNone", MapUnlockCopy.resultNone(in: language)),
                ("resultOfflineRestore", MapUnlockCopy.resultOfflineRestore(in: language)),
                ("noticeRevokedRefund", MapUnlockCopy.noticeRevokedRefund(in: language)),
                ("noticeRevokedFamily", MapUnlockCopy.noticeRevokedFamily(in: language)),
                ("noticeRevokedNotOwned", MapUnlockCopy.noticeRevokedNotOwned(in: language)),
                ("noticeOK", MapUnlockCopy.noticeOK(in: language)),
                ("settingsSection", MapUnlockCopy.settingsSection(in: language)),
                ("settingsStatusLockedUnselected", MapUnlockCopy.settingsStatusLockedUnselected(in: language)),
                ("settingsStatusOwn", MapUnlockCopy.settingsStatusOwn(in: language)),
                ("settingsStatusFamily", MapUnlockCopy.settingsStatusFamily(in: language)),
                ("settingsStatusLegacy", MapUnlockCopy.settingsStatusLegacy(in: language)),
                ("legacyWelcomeTitle", MapUnlockCopy.legacyWelcomeTitle(in: language)),
                ("legacyWelcomeBody", MapUnlockCopy.legacyWelcomeBody(in: language)),
                ("aboutDisclaimer", MapUnlockCopy.aboutDisclaimer(in: language)),
            ]

            for region in IAPRegion.allCases {
                entries.append(("regionName.\(region.rawValue)", MapUnlockCopy.regionName(region, in: language)))
                entries.append(("airLocked.\(region.rawValue)", MapUnlockCopy.airLocked(region: region, in: language)))
                entries.append(("freeRow.\(region.rawValue)", MapUnlockCopy.freeRow(region: region, in: language)))
                entries.append(("freeConfirmTitle.\(region.rawValue)", MapUnlockCopy.freeConfirmTitle(region: region, in: language)))
                entries.append(("freeConfirmOK.\(region.rawValue)", MapUnlockCopy.freeConfirmOK(region: region, in: language)))
                entries.append(("settingsStatusLocked.\(region.rawValue)", MapUnlockCopy.settingsStatusLocked(starterRegion: region, in: language)))
            }

            for cause in IAPEntitlementLossCause.allCases {
                entries.append(("revocationNotice.\(cause.rawValue)", MapUnlockCopy.revocationNotice(for: cause, in: language)))
            }

            for item in snapshots {
                if let hint = MapUnlockCopy.pickerHint(for: item.snapshot, in: language) {
                    entries.append(("pickerHint.\(item.label)", hint))
                }
                entries.append(("settingsStatus.\(item.label)", MapUnlockCopy.settingsStatus(for: item.snapshot, in: language)))
                entries.append(("pickerRowStatus.\(item.label)", MapUnlockCopy.pickerRowStatus(for: item.snapshot, in: language)))
            }

            for entry in entries {
                checkedCount += 1
                XCTAssertFalse(entry.text.isEmpty, "MapUnlockCopy.\(entry.name) (\(language)) must not be empty")
                let violations = Self.trademarkViolations(entry.text, in: language)
                XCTAssertEqual(
                    violations,
                    [],
                    "5A trademark violation(s) [\(violations.joined(separator: ", "))] in MapUnlockCopy.\(entry.name) (\(language)): '\(entry.text)'"
                )
            }
        }
        XCTAssertGreaterThan(checkedCount, 250, "expected full three-language MapUnlockCopy coverage")
    }

    func testWhitelistAllowsOnlyKeihanshinAndFourRegionNamesWhileCatchingOperators() {
        for language in DisplayLanguage.allCases {
            // Confirm whitelist contains strictly "京阪神" and the four OverseasMap names.
            XCTAssertEqual(Self.trademarkViolations("京阪神", in: language), [])
            for map in OverseasMap.allCases {
                XCTAssertEqual(Self.trademarkViolations(map.name(in: language), in: language), [])
            }

            // Standalone operator trademarks — including "京阪" and "阪神" outside
            // "京阪神" — MUST still be caught.
            for forbidden in ["京阪電車", "阪神本線", "JR西日本", "港鐵", "台鐵", "台灣高鐵", "Osaka Metro", "北捷"] {
                XCTAssertFalse(
                    Self.trademarkViolations("Unlock \(forbidden) map", in: language).isEmpty,
                    "Expected trademark guardrail to reject '\(forbidden)' in \(language)"
                )
            }
        }
    }
}
