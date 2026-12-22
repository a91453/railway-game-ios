import GamePresentation
import SwiftUI

/// Decision 1791: compact "Unlock All Maps" status row shared by the top of
/// `RealWorldPicker` (visible before and after picking the free starter so
/// App Review can always find purchase and restore) and `SettingsView`.
struct MapUnlockRow: View {
    enum Style {
        case picker
        case settings
    }

    let snapshot: IAPCoordinatorSnapshot
    let language: DisplayLanguage
    let style: Style
    let onOpenSheet: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isUnlocked: Bool {
        snapshot.unlockOrigin != .locked
    }

    private var statusText: String {
        switch style {
        case .picker:
            return MapUnlockCopy.pickerRowStatus(for: snapshot, in: language)
        case .settings:
            return MapUnlockCopy.settingsStatus(for: snapshot, in: language)
        }
    }

    var body: some View {
        Button(action: onOpenSheet) {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 8) {
                    headerContent
                    detailsTag
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            } else {
                HStack(spacing: 12) {
                    headerContent
                    Spacer(minLength: 8)
                    detailsTag
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("mapUnlock.row")
    }

    private var headerContent: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: isUnlocked ? "checkmark.seal.fill" : "map.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(isUnlocked ? Theme.success : Theme.primary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: MapUnlockCopy.productName(in: language))
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(verbatim: statusText)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var detailsTag: some View {
        Text(verbatim: MapUnlockCopy.seeDetails(in: language))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.primary)
            .fixedSize(horizontal: true, vertical: true)
    }
}

/// Decision 1791: one-time notice shown after a refund, ended Family Sharing,
/// or authoritative restore confirming no active purchase (4A: saves stay playable).
struct MapUnlockRevocationBanner: View {
    let cause: IAPEntitlementLossCause
    let language: DisplayLanguage
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "info.circle.fill")
                    .foregroundStyle(Theme.warning)
                    .accessibilityHidden(true)
                Text(verbatim: MapUnlockCopy.revocationNotice(for: cause, in: language))
                    .font(.footnote)
                    .foregroundStyle(Theme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button(action: onDismiss) {
                Text(verbatim: MapUnlockCopy.noticeOK(in: language))
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 44)
            }
            .buttonStyle(.bordered)
            .tint(Theme.primary)
            .accessibilityIdentifier("mapUnlock.revocationDismiss")
        }
        .padding(.vertical, 4)
        .accessibilityIdentifier("mapUnlock.revocationBanner")
    }
}
