import GameCore
import GamePresentation
import SwiftUI

// Decision 2583: the line over the follow bar that tells of a landmark before
// it comes by the window. What is told, and when, is ``Map3DWindowSights``'s,
// in GamePresentation.

/// The sights ahead of the train followed, and the one looked at.
@MainActor
@Observable
final class Map3DWindowSightsState {
    /// A landmark the view is turned to, out of its side of the train.
    struct Look: Hashable {
        let id: String
        let side: Map3DWindowSide
    }

    private(set) var line: Map3DWindowSights.Line?
    private(set) var look: Look?
    /// Changes when the sights ahead were looked up again.
    fileprivate private(set) var lookedUp = 0
    @ObservationIgnored private var sights: [Map3DWindowSights.Sight] = []
    @ObservationIgnored private var guide = Map3DWindowSights.Guide()

    fileprivate func found(_ sights: [Map3DWindowSights.Sight]) {
        self.sights = sights
        lookedUp += 1
    }

    fileprivate func step(at moment: Map3DWindowSights.Moment, isEnabled: Bool) {
        let next = guide.line(at: moment, of: sights, isEnabled: isEnabled)
        if next != line { line = next }
        // Gone by, or another: the view turns back with its line.
        if let look, look.id != next?.id { self.look = nil }
    }

    fileprivate func toggleLook() {
        look = if look == nil, let line { Look(id: line.id, side: line.side) } else { nil }
    }

    fileprivate func lookBack() {
        if look != nil { look = nil }
    }

    /// Out of the train's views: nothing is told till the player is back.
    fileprivate func leave() {
        lookBack()
        if line != nil { line = nil }
    }
}

/// Decision 2583: one line, there only while there is something to tell. A
/// tap turns the view to the landmark; another, or a few seconds, back.
struct Map3DWindowSightStrip: View {
    let train: Train
    let session: GameSession
    let state: Map3DWindowSightsState
    let reduceMotion: Bool
    @AppStorage(Map3DWindowSights.storageKey) private var isEnabled = Map3DWindowSights.defaultEnabled
    @Environment(\.alongTheme) private var theme

    /// What the line is chosen from: again whenever any of it changes.
    private struct Step: Hashable {
        let moment: Map3DWindowSights.Moment
        let isEnabled: Bool
        let lookedUp: Int
    }

    var body: some View {
        let world = session.map3DWorld
        let step = Step(moment: Map3DWindowSights.moment(of: train, in: world), isEnabled: isEnabled, lookedUp: state.lookedUp)
        VStack(spacing: 0) {
            if let line = state.line {
                button(line)
                    .padding(.bottom, 8)
                    .transition(.card(from: .bottom, reduceMotion: reduceMotion))
            }
        }
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: state.line?.id)
        .onChange(of: step, initial: true) { _, step in
            state.step(at: step.moment, isEnabled: step.isEnabled)
        }
        .task(id: isEnabled ? Map3DWindowSights.Outing(train: train, in: world) : nil) {
            guard isEnabled, Map3DWindowSights.Outing(train: train, in: world) != nil else { return }
            // Looks up routes, so off the main thread.
            let looking = Task.detached(priority: .utility) { () -> [Map3DWindowSights.Sight]? in
                guard !Task.isCancelled else { return nil }
                return Map3DWindowSights.sights(ahead: train, in: world)
            }
            let found = await withTaskCancellationHandler {
                await looking.value
            } onCancel: {
                looking.cancel()
            }
            guard !Task.isCancelled, let found else { return }
            state.found(found)
        }
        .task(id: state.look) {
            guard state.look != nil else { return }
            try? await Task.sleep(for: .seconds(Map3DWindowSights.lookSeconds))
            guard !Task.isCancelled else { return }
            state.lookBack()
        }
        .onDisappear { state.leave() }
    }

    private func button(_ line: Map3DWindowSights.Line) -> some View {
        let language = session.language, isLooking = state.look != nil
        return Button {
            state.toggleLook()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: line.side == .left ? "arrow.left" : "arrow.right")
                    .foregroundStyle(theme.colors.accentTeal)
                    .accessibilityHidden(true)
                Text(verbatim: line.text(in: language))
                    .foregroundStyle(theme.colors.textPrimary)
                    .monospacedDigit()
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: isLooking ? "arrow.uturn.backward" : "eye.fill")
                    .foregroundStyle(theme.colors.textSecondary)
                    .accessibilityHidden(true)
            }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .glassBackground(in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityHint(Text(verbatim: Map3DWindowSights.hint(isLooking: isLooking, in: language)))
        .accessibilityAddTraits(isLooking ? .isSelected : [])
        .accessibilityIdentifier("map3D.windowSight")
    }
}
