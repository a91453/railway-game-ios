import GameCore
import GamePresentation
import SwiftUI

/// The network's records (decision 2011): the stations farthest each way,
/// the longest line, yesterday's busiest lines and the rest of
/// ``NetworkExtremes``, one card for each kind. Opened from the postcard
/// sheet with the world as it was then; it changes nothing in the game.
struct NetworkExtremesView: View {
    let world: GameWorld
    let language: DisplayLanguage
    @Environment(\.dismiss) private var dismiss
    /// Worked out off the main thread; `nil` until it is ready.
    @State private var records: NetworkExtremes?

    var body: some View {
        NavigationStack {
            ScrollView {
                if let records {
                    if records.isEmpty {
                        ContentUnavailableView {
                            Label {
                                Text(verbatim: language.text("No Records Yet", "還沒有紀錄"))
                            } icon: {
                                Image(systemName: "trophy")
                            }
                        } description: {
                            Text(verbatim: NetworkExtremes.emptyText(in: language))
                        }
                        .accessibilityIdentifier("records.empty")
                    } else {
                        VStack(alignment: .leading, spacing: 20) {
                            ForEach(records.sections(in: language)) { section in
                                card(section)
                            }
                        }
                        .padding()
                        .frame(maxWidth: 560)
                        .frame(maxWidth: .infinity)
                    }
                } else {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                        .padding(.top, 48)
                }
            }
            .background(Theme.background)
            .navigationTitle(NetworkExtremes.title(in: language))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("Done", "完成")) { dismiss() }
                        .accessibilityIdentifier("records.done")
                }
            }
            .task {
                guard records == nil else { return }
                let world = world
                let work = Task.detached(priority: .userInitiated) {
                    guard !Task.isCancelled else { return nil as NetworkExtremes? }
                    return NetworkExtremes(world: world)
                }
                let worked = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
                guard !Task.isCancelled, let worked else { return }
                records = worked
            }
        }
    }

    private func card(_ section: NetworkExtremes.Section) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: section.title)
                .font(.headline)
                .foregroundStyle(Theme.textPrimary)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 12) {
                ForEach(section.rows) { row in
                    if row.id != section.rows.first?.id { Divider() }
                    NetworkExtremesRow(row: row, color: row.line.map { line in
                        Palette.lineColor(line, custom: world.line(id: line)?.color, among: world.lines)
                    })
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .themeCard()
        }
    }
}

/// One record: what it is for, then who holds it and with what. The figure
/// goes under the name where the two do not fit side by side.
private struct NetworkExtremesRow: View {
    let row: NetworkExtremes.Row
    /// The line's own colour, for a record a line holds.
    let color: Color?
    @ScaledMetric(relativeTo: .title3) private var iconWidth = 28.0

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: row.symbolName)
                .font(.title3)
                .foregroundStyle(Theme.primary)
                .frame(width: iconWidth)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: row.title)
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        holder
                        Spacer(minLength: 0)
                        detail
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        holder
                        detail
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var holder: some View {
        HStack(spacing: 6) {
            if let color {
                RoundedRectangle(cornerRadius: 2)
                    .fill(color)
                    .frame(width: 6, height: 16)
                    .accessibilityHidden(true)
            }
            Text(verbatim: row.holder)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.textPrimary)
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let text = row.detail {
            Text(verbatim: text)
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(Theme.textSecondary)
        }
    }
}
