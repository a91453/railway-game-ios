import GamePresentation
import SwiftUI

/// Decision 1791: identifiable presentation payload for ``MapUnlockSheet``.
struct MapUnlockPresentation: Identifiable {
    let id = UUID()
    let region: IAPRegion?
}

/// Decision 1791: paywall and restore sheet for the single non-consumable
/// "Unlock All Maps".
///
/// Binds purely to ``IAPStoreModel`` / ``IAPCoordinatorSnapshot`` with no
/// hardcoded prices, no subscription or trial language, and no persistent Ask
/// to Buy waiting badge or disabled buy state while waiting for approval.
struct MapUnlockSheet: View {
    let store: IAPStoreModel
    let language: DisplayLanguage

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var snapshot: IAPCoordinatorSnapshot { store.snapshot }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let loss = snapshot.entitlementLossNotice {
                        MapUnlockRevocationBanner(cause: loss, language: language) {
                            store.acknowledgeRevocationNotice()
                        }
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Theme.panelBorder, lineWidth: 1)
                        )
                    }

                    summaryCard

                    if let notice = store.notice {
                        noticeBanner(notice)
                    }

                    actionArea
                }
                .padding()
                .frame(maxWidth: 520)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .navigationTitle(MapUnlockCopy.productName(in: language))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(verbatim: MapUnlockCopy.paywallClose(in: language))
                    }
                    .accessibilityIdentifier("mapUnlock.close")
                }
            }
            .onAppear {
                store.sheetDidAppear()
            }
            .task {
                await store.prepareSheet()
            }
            .onDisappear {
                store.sheetDidDisappear()
            }
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(systemName: snapshot.purchaseVerdict == .alreadyOwnedBlocked ? "checkmark.seal.fill" : "map.fill")
                    .font(.title2)
                    .foregroundStyle(snapshot.purchaseVerdict == .alreadyOwnedBlocked ? Theme.success : Theme.primary)
                    .accessibilityHidden(true)
                Text(verbatim: MapUnlockCopy.paywallLead(in: language))
                    .font(.headline)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            bulletRow(symbol: "globe.asia.australia.fill", text: MapUnlockCopy.paywallList(in: language))
            bulletRow(symbol: "checkmark.circle.fill", text: MapUnlockCopy.paywallOneTime(in: language))
            bulletRow(symbol: "tray.full.fill", text: MapUnlockCopy.paywallSaves(in: language))
            bulletRow(symbol: "wifi", text: MapUnlockCopy.paywallDownload(in: language))
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.panelBorder, lineWidth: 1)
        )
    }

    private func bulletRow(symbol: String, text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .font(.subheadline)
                .foregroundStyle(Theme.primary)
                .frame(width: 20)
                .accessibilityHidden(true)
            Text(verbatim: text)
                .font(.subheadline)
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func noticeBanner(_ notice: MapUnlockNotice) -> some View {
        let tone: Color = notice.isError ? Theme.error : notice.isPositive ? Theme.success : Theme.textPrimary
        let symbol: String = notice.isError ? "exclamationmark.triangle.fill" : notice.isPositive ? "checkmark.circle.fill" : "info.circle.fill"
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(tone)
                .accessibilityHidden(true)
            Text(verbatim: notice.text(in: language))
                .font(.footnote)
                .foregroundStyle(tone)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.panel, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(notice.isError ? Theme.error.opacity(0.4) : Theme.panelBorder, lineWidth: 1)
        )
        .accessibilityIdentifier("mapUnlock.notice")
    }

    @ViewBuilder
    private var actionArea: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let note = primaryExplanation {
                Text(verbatim: note)
                    .font(.footnote)
                    .foregroundStyle(primaryExplanationIsError ? Theme.error : Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 10) {
                    primaryButton
                    restoreButton
                }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 10) {
                        primaryButton
                        restoreButton
                    }
                    VStack(spacing: 10) {
                        primaryButton
                        restoreButton
                    }
                }
            }
        }
    }

    private var primaryExplanation: String? {
        if snapshot.purchaseVerdict == .alreadyOwnedBlocked {
            return store.notice == .bought ? nil : MapUnlockCopy.resultBought(in: language)
        }
        if !store.canMakePayments {
            return MapUnlockCopy.resultRestricted(in: language)
        }
        if snapshot.isPurchaseStillProcessing {
            return store.notice == .timeout ? nil : MapUnlockCopy.resultTimeout(in: language)
        }
        switch snapshot.productAvailability {
        case .unavailable:
            return store.notice == .offline ? nil : MapUnlockCopy.resultOffline(in: language)
        case .notFound:
            return MapUnlockCopy.resultUnavailable(in: language)
        case .notLoaded, .loading, .available:
            return nil
        }
    }

    private var primaryExplanationIsError: Bool {
        snapshot.purchaseVerdict != .alreadyOwnedBlocked
            && store.canMakePayments
            && !snapshot.isPurchaseStillProcessing
            && snapshot.productAvailability == .unavailable
    }

    @ViewBuilder
    private var primaryButton: some View {
        if snapshot.purchaseVerdict == .alreadyOwnedBlocked {
            Button {
                dismiss()
            } label: {
                Text(verbatim: MapUnlockCopy.paywallPlay(in: language))
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(ThemeProminentButtonStyle())
            .accessibilityIdentifier("mapUnlock.play")
        } else if !store.canMakePayments || snapshot.productAvailability == .notFound {
            EmptyView()
        } else if snapshot.isBusy {
            Button {} label: {
                HStack(spacing: 8) {
                    ProgressView()
                    if let price = snapshot.product?.displayPrice {
                        Text(verbatim: MapUnlockCopy.paywallBuy(price: price, in: language))
                            .font(.body.weight(.semibold))
                    } else {
                        Text(verbatim: MapUnlockCopy.paywallBuyLoading(in: language))
                            .font(.body.weight(.semibold))
                    }
                }
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(ThemeProminentButtonStyle())
            .disabled(true)
            .accessibilityIdentifier("mapUnlock.buy")
        } else if snapshot.isPurchaseStillProcessing {
            Button {} label: {
                Text(verbatim: snapshot.product.map { MapUnlockCopy.paywallBuy(price: $0.displayPrice, in: language) }
                     ?? MapUnlockCopy.paywallBuyLoading(in: language))
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(ThemeProminentButtonStyle())
            .disabled(true)
            .accessibilityIdentifier("mapUnlock.buy")
        } else if snapshot.productAvailability == .unavailable {
            Button {
                Task { await store.reloadProduct() }
            } label: {
                Text(verbatim: MapUnlockCopy.paywallRetry(in: language))
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(ThemeProminentButtonStyle())
            .accessibilityIdentifier("mapUnlock.retry")
        } else if snapshot.productAvailability == .available, let price = snapshot.product?.displayPrice {
            Button {
                Task { await store.buy() }
            } label: {
                Text(verbatim: MapUnlockCopy.paywallBuy(price: price, in: language))
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(ThemeProminentButtonStyle())
            .disabled(!snapshot.canPurchase)
            .accessibilityIdentifier("mapUnlock.buy")
        } else {
            Button {} label: {
                Text(verbatim: MapUnlockCopy.paywallBuyLoading(in: language))
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .buttonStyle(ThemeProminentButtonStyle())
            .disabled(true)
            .accessibilityIdentifier("mapUnlock.buy")
        }
    }

    private var restoreButton: some View {
        Button {
            Task { await store.restore(requiresSheetVisible: true) }
        } label: {
            Text(verbatim: MapUnlockCopy.paywallRestore(in: language))
                .font(.body.weight(.medium))
                .frame(maxWidth: .infinity, minHeight: 44)
                .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.bordered)
        .tint(Theme.primary)
        .disabled(!snapshot.canRestore)
        .accessibilityIdentifier("mapUnlock.restore")
    }
}
