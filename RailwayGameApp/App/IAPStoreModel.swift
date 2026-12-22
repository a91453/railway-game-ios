import Foundation
import GamePresentation
import Observation
import StoreKit

/// Decision 1791: one-time UI notice derived from coordinator purchase,
/// restore, or revocation outcomes.
enum MapUnlockNotice: Equatable {
    case bought
    case askToBuySent
    case restored
    case noPurchasesFound
    case offlineRestore
    case offline
    case unverified
    case failed
    case timeout

    /// Only true failures render in the error tone (Guideline 3.1.1).
    var isError: Bool {
        switch self {
        case .offline, .unverified, .failed:
            return true
        case .bought, .askToBuySent, .restored, .noPurchasesFound, .offlineRestore, .timeout:
            return false
        }
    }

    var isPositive: Bool {
        switch self {
        case .bought, .restored:
            return true
        case .askToBuySent, .noPurchasesFound, .offlineRestore, .offline, .unverified, .failed, .timeout:
            return false
        }
    }

    func text(in language: DisplayLanguage) -> String {
        switch self {
        case .bought:
            return MapUnlockCopy.resultBought(in: language)
        case .askToBuySent:
            return MapUnlockCopy.resultAskToBuy(in: language)
        case .restored:
            return MapUnlockCopy.resultRestored(in: language)
        case .noPurchasesFound:
            return MapUnlockCopy.resultNone(in: language)
        case .offlineRestore:
            return MapUnlockCopy.resultOfflineRestore(in: language)
        case .offline:
            return MapUnlockCopy.resultOffline(in: language)
        case .unverified:
            return MapUnlockCopy.resultUnverified(in: language)
        case .failed:
            return MapUnlockCopy.resultFailed(in: language)
        case .timeout:
            return MapUnlockCopy.resultTimeout(in: language)
        }
    }
}

/// Decision 1791: observable SwiftUI model bridging ``AppStoreIAPCoordinator``
/// into the app's screens.
///
/// This is the only file in `RailwayGameApp` that imports `StoreKit` (solely
/// for `AppStore.canMakePayments`; every transaction runs inside the
/// coordinator).
@MainActor
@Observable
final class IAPStoreModel {
    static let legacyWelcomeSeenKey = "iap.legacyWelcomeSeen.v1"

    let coordinator: AppStoreIAPCoordinator
    private(set) var snapshot: IAPCoordinatorSnapshot
    /// One-time feedback for the last buy/restore attempt; cleared on dismiss.
    var notice: MapUnlockNotice?
    /// Decision 1801: tracks whether ``MapUnlockSheet`` is currently visible
    /// so async purchase/restore/timeout completions arriving after dismissal
    /// (or across a dismiss-and-reopen cycle) never leave a stale notice.
    private(set) var isSheetVisible = false
    /// `false` when Screen Time restricts in-app purchases.
    private(set) var canMakePayments: Bool
    private var legacyWelcomeSeen: Bool
    private var sheetSession = 0

    init(
        coordinator: AppStoreIAPCoordinator,
        onSnapshot: (@MainActor (IAPCoordinatorSnapshot) -> Void)? = nil
    ) {
        self.coordinator = coordinator
        self.snapshot = coordinator.snapshot()
        self.canMakePayments = AppStore.canMakePayments
        self.legacyWelcomeSeen = UserDefaults.standard.bool(forKey: Self.legacyWelcomeSeenKey)
        coordinator.onSnapshotChange = { [weak self] newSnapshot in
            self?.snapshot = newSnapshot
            onSnapshot?(newSnapshot)
        }
    }

    /// True once when a production legacy player is first recognized under L1.
    var showsLegacyWelcome: Bool {
        snapshot.isPaywallActive
            && snapshot.unlockOrigin == .legacyFreeAccess
            && !legacyWelcomeSeen
    }

    func dismissLegacyWelcome() {
        guard !legacyWelcomeSeen else { return }
        legacyWelcomeSeen = true
        UserDefaults.standard.set(true, forKey: Self.legacyWelcomeSeenKey)
    }

    func sheetDidAppear() {
        isSheetVisible = true
        sheetSession &+= 1
        notice = nil
    }

    func sheetDidDisappear() {
        isSheetVisible = false
        sheetSession &+= 1
        clearTransientNotice()
    }

    func prepareSheet() async {
        canMakePayments = AppStore.canMakePayments
        guard snapshot.isPaywallActive else { return }
        if snapshot.product == nil, snapshot.productAvailability != .loading {
            await coordinator.loadProduct()
        }
    }

    func reloadProduct() async {
        canMakePayments = AppStore.canMakePayments
        notice = nil
        guard snapshot.isPaywallActive else { return }
        await coordinator.loadProduct()
    }

    func buy() async {
        canMakePayments = AppStore.canMakePayments
        guard canMakePayments else { return }
        let session = sheetSession
        notice = nil
        let result = await coordinator.purchaseAllRegions()
        switch result {
        case .awaitingApproval, .blocked(.awaitingApprovalBlocked):
            // Always return coordinator phase to idle so Ask to Buy never
            // leaves a persistent waiting state even if the sheet closed.
            coordinator.acknowledgePhase()
        default:
            break
        }
        guard isSheetVisible, sheetSession == session else { return }
        switch result {
        case .purchased:
            notice = .bought
        case .awaitingApproval:
            // Show one-time guidance and return immediately to idle; never
            // render a persistent waiting badge or disable future attempts.
            notice = .askToBuySent
        case .userCancelled:
            notice = nil
        case .blocked(.alreadyOwnedBlocked):
            notice = .bought
        case .blocked(.awaitingApprovalBlocked):
            notice = .askToBuySent
        case .blocked, .paywallDisabled, .ignoredOperationInFlight:
            break
        case .failed(.networkUnavailable), .failed(.storeUnavailable):
            notice = .offline
        case .failed(.verificationFailed):
            notice = .unverified
        case .failed(.purchaseNotGranted):
            notice = .failed
        case .failed(.timedOut):
            notice = .timeout
        }
    }

    func restore(requiresSheetVisible: Bool? = nil) async {
        let requireSheet = requiresSheetVisible ?? isSheetVisible
        let session = sheetSession
        notice = nil
        let result = await coordinator.restorePurchases()
        if requireSheet {
            guard isSheetVisible, sheetSession == session else { return }
        } else {
            guard !isSheetVisible, sheetSession == session else { return }
        }
        switch result {
        case .completed(.restoredCount(let count)) where count >= 1:
            notice = .restored
        case .completed(.restoredCount), .completed(.noPurchasesFound):
            notice = .noPurchasesFound
        case .completed(.networkUnavailableKeptLocalCache):
            notice = .offlineRestore
        case .userCancelled, .ignoredOperationInFlight, .paywallDisabled:
            break
        }
    }

    func acknowledgeRevocationNotice() {
        coordinator.acknowledgeEntitlementLossNotice()
    }

    func clearTransientNotice() {
        notice = nil
    }
}
