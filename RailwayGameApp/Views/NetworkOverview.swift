import GameCore
import GamePresentation
import SwiftUI

/// What has been built so far, read from the world: counts and every
/// station. Tapping a station selects it. Shown where there is room
/// (iPad, and the sidebar on wide screens).
struct NetworkOverview: View {
    let session: GameSession
    /// Decision 184: a station's name to find it by.
    @State private var search = ListSearch()

    var body: some View {
        let session = session
        let world = session.world
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Network")
                    .font(.headline)
                Spacer(minLength: 8)
                Text(world.networkSummary(in: session.language))
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .monospacedDigit()
            }
            .accessibilityElement(children: .combine)

            if world.stations.isEmpty {
                Text("No stations yet. Choose Network, then Platform, and tap the track to build one.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
            } else {
                if world.stations.count >= ListSearchField.minimumRows {
                    ListSearchField(
                        search: $search,
                        prompt: session.language.text("Search stations", "搜尋車站"),
                        identifier: "network.search",
                        language: session.language
                    )
                    .padding(.horizontal, 10)
                    .frame(minHeight: 36)
                    .background(Theme.panelBorder.opacity(0.25), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                let shown = world.stations(matching: world.stations.count >= ListSearchField.minimumRows ? search : ListSearch())
                if shown.isEmpty {
                    ListSearchEmpty(text: session.language.text("No station matches.", "沒有符合的車站。"))
                }
                // A sendable closure, not main-actor code (CRASHSWEEP-2): a
                // lazy grid builds its cells as it lays them out, which
                // SwiftUI's asynchronous renderer may do off the main
                // thread (CRASH101).
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 8)], alignment: .leading, spacing: 8) {
                    ForEach(shown) { @Sendable station in
                        NetworkStationButton(session: session, station: station)
                    }
                }
            }
        }
    }

}

/// One of ``NetworkOverview``'s stations: its name and place, selected
/// with a tap.
private struct NetworkStationButton: View {
    let session: GameSession
    let station: Station

    var body: some View {
        let isSelected = session.selectedStation?.id == station.id
        let place = station.placeText(in: session.language)
        Button {
            session.selectStation(station.id)
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "tram.fill")
                    .foregroundStyle(isSelected ? Theme.onPrimary : Theme.primary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(station.name)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(verbatim: place)
                        .font(.caption)
                        .monospacedDigit()
                        .opacity(0.75)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        }
        .buttonStyle(ThemeSelectableButtonStyle(isActive: isSelected))
        .accessibilityLabel(Text(verbatim: session.language.text("\(station.name) station, \(place)", "\(station.name) 車站，\(place)")))
        .accessibilityHint(Text(verbatim: session.language.text("Selects it on the map.", "在地圖上選取它。")))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
