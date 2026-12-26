import GameCore
import GamePresentation
import SwiftUI

/// The government's contracts (decision 2257, over GameCore's decision
/// 1802), in the economy panel while the deeper economy is on: the one on
/// offer to take on or turn down, those in hand with their progress and
/// days left, and the last results.
struct GovernmentContractsSection: View {
    let session: GameSession

    var body: some View {
        let language = session.language
        if let board = GovernmentContractsBoard(world: session.world, language: language) {
            Section {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: board.handText)
                        .fontWeight(.semibold)
                    Text(verbatim: board.totalsText)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    if let punctuality = board.punctualityText {
                        Text(verbatim: punctuality)
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                    }
                }
                .monospacedDigit()
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("contracts.totals")
                if board.offers.isEmpty {
                    Text(verbatim: GovernmentContractsBoard.emptyText(in: language))
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("contracts.empty")
                } else {
                    groupTitle(GovernmentContractsBoard.offersTitle(in: language))
                    ForEach(board.offers) { row($0, hasRoom: board.hasRoom, language: language) }
                }
                if !board.active.isEmpty {
                    groupTitle(GovernmentContractsBoard.activeTitle(in: language))
                    ForEach(board.active) { row($0, hasRoom: board.hasRoom, language: language) }
                }
                if !board.results.isEmpty {
                    groupTitle(GovernmentContractsBoard.resultsTitle(in: language))
                    ForEach(board.results) { resultRow($0) }
                }
            } header: {
                Text(verbatim: GovernmentContractsBoard.title(in: language))
            } footer: {
                Text(verbatim: GovernmentContractsBoard.help(in: language))
            }
        }
    }

    private func groupTitle(_ title: String) -> some View {
        Text(verbatim: title)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.textSecondary)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ row: GovernmentContractRow, hasRoom: Bool, language: DisplayLanguage) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 6) {
                Label {
                    Text(verbatim: row.title)
                        .fontWeight(.semibold)
                } icon: {
                    Image(systemName: symbol(of: row.kind))
                        .foregroundStyle(row.isActive ? Theme.primary : Theme.textSecondary)
                }
                Text(verbatim: row.detail)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                Text(verbatim: row.rewardText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.success)
                if let progress = row.progressText {
                    ProgressView(value: Double(row.progress) / 1_000)
                        .tint(Theme.primary)
                    Text(verbatim: progress)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                if let earned = row.earnedText {
                    Text(verbatim: earned)
                        .font(.caption)
                }
                if let warning = row.warning {
                    Label {
                        Text(verbatim: warning)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill")
                    }
                    .font(.caption)
                    .foregroundStyle(Theme.warning)
                }
                Text(verbatim: row.daysLeftText)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            .monospacedDigit()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: row.accessibilityText))
            .accessibilityIdentifier("contracts.row.\(row.id)")
            if !row.isActive, !hasRoom {
                Text(verbatim: GovernmentContractsBoard.fullText(in: language))
                    .font(.caption)
                    .foregroundStyle(Theme.warning)
            }
            HStack(spacing: 12) {
                if !row.isActive {
                    Button {
                        session.acceptGovernmentContract(row.id)
                    } label: {
                        Text(verbatim: language.text("Take on", "承接"))
                            .frame(minHeight: 32)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(!hasRoom)
                    .accessibilityLabel(Text(verbatim: language.text("Take on: \(row.title)", "承接：\(row.title)")))
                    .accessibilityIdentifier("contracts.accept.\(row.id)")
                }
                Button(role: row.isActive ? ButtonRole.destructive : nil) {
                    session.declineGovernmentContract(row.id)
                } label: {
                    Text(verbatim: row.isActive ? language.text("Give up", "放棄") : language.text("Turn down", "婉拒"))
                        .frame(minHeight: 32)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(Text(verbatim: row.isActive
                        ? language.text("Give up: \(row.title)", "放棄：\(row.title)")
                        : language.text("Turn down: \(row.title)", "婉拒：\(row.title)")))
                .accessibilityIdentifier("contracts.decline.\(row.id)")
            }
            .font(.caption)
        }
        .font(.footnote)
        .padding(.vertical, 2)
    }

    private func resultRow(_ result: GovernmentContractResultRow) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: result.title)
                Text(verbatim: result.text)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
            }
        } icon: {
            Image(systemName: result.succeeded ? "checkmark.seal.fill" : "xmark.circle")
                .foregroundStyle(result.succeeded ? Theme.success : Theme.textSecondary)
        }
        .font(.footnote)
        .accessibilityElement(children: .combine)
    }

    private func symbol(of kind: GovernmentContractKind) -> String {
        switch kind {
        case .ruralBranch: "tram"
        case .airportLink: "airplane"
        case .lowEmission: "leaf"
        }
    }
}
