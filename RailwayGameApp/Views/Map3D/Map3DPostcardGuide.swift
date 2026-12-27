import GamePresentation
import SwiftUI

/// Decision 2322: the postcard near the camera, over the photo mode's
/// buttons: its name and the next step to it; a tap opens its tip, and sets
/// the lens and exposure that suit it. It stands and goes with the buttons,
/// and is no part of the map's picture.
struct Map3DPostcardGuide: View {
    let state: Map3DPhotoModeState
    let language: DisplayLanguage
    /// What to do next, from where the camera is now.
    let find: Finder
    let apply: (PostcardSpot) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    typealias Finder = @MainActor (Map3DCamera) async -> RailPassportPhotoEvaluator.Guidance?

    /// How often the camera is looked at while it moves.
    private static let pause = Duration.milliseconds(600)

    var body: some View {
        VStack(spacing: 8) {
            if let guidance = state.postcard {
                if state.showsPostcardTip {
                    Map3DPostcardTip(spot: guidance.spot, language: language, isApplied: isApplied(guidance.spot)) { apply(guidance.spot) }
                        .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                }
                capsule(guidance)
                    .transition(.pop(reduceMotion: reduceMotion))
            }
        }
        .frame(maxWidth: Map3DPhotoBar.controlsWidth)
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: state.postcard?.spot.id)
        .animation(MotionRule.change.layout(reduceMotion: reduceMotion), value: state.showsPostcardTip)
        .task { await follow() }
    }

    /// Asks again whenever the camera has moved or a postcard was taken.
    private func follow() async {
        var asked: Map3DCamera?, taken = state.postcardsTaken
        while !Task.isCancelled {
            if let camera = state.mapView.map({ state.drawn($0.camera) }), camera != asked || taken != state.postcardsTaken {
                asked = camera
                taken = state.postcardsTaken
                let found = await find(camera)
                guard !Task.isCancelled else { return }
                state.guide(to: found)
            }
            try? await Task.sleep(for: Self.pause)
        }
    }

    private func isApplied(_ spot: PostcardSpot) -> Bool {
        state.look?.lens == spot.recommendedLens && state.look?.exposure == spot.recommendedEV
    }

    private func capsule(_ guidance: RailPassportPhotoEvaluator.Guidance) -> some View {
        let isReady = guidance.step == .ready
        return Button {
            state.togglePostcardTip()
        } label: {
            HStack(spacing: 10) {
                Image(systemName: guidance.isCollected ? "checkmark.seal.fill" : "photo.on.rectangle.angled")
                    .font(.headline)
                    .foregroundStyle(guidance.isCollected ? Theme.success : Theme.primary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: guidance.spot.title.text(in: language))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    Label {
                        Text(verbatim: RailPassportPresenter.text(of: guidance, in: language))
                    } icon: {
                        Image(systemName: RailPassportPresenter.symbol(of: guidance.step))
                    }
                    .font(.footnote.weight(isReady ? .semibold : .regular))
                    .foregroundStyle(isReady ? Theme.success : Theme.textSecondary)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                Image(systemName: state.showsPostcardTip ? "chevron.down" : "chevron.up")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.textSecondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .contentShape(Capsule())
            .glassBackground(in: Capsule(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: guidance.spot.title.text(in: language)))
        .accessibilityValue(Text(verbatim: [
            RailPassportPresenter.collected(guidance.isCollected, in: language), RailPassportPresenter.text(of: guidance, in: language),
        ].joined(separator: language.text(", ", "，"))))
        .accessibilityHint(Text(verbatim: RailPassportPresenter.tipHint(isOpen: state.showsPostcardTip, in: language)))
        .accessibilityIdentifier("map3D.photoMode.postcard")
    }
}

/// The postcard's tip: how to frame it, and one button for its lens and
/// exposure. The hour is the player's to choose, in the light's own menu.
private struct Map3DPostcardTip: View {
    let spot: PostcardSpot
    let language: DisplayLanguage
    let isApplied: Bool
    let apply: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: RailPassportPresenter.settings(of: spot, in: language))
                .font(.subheadline.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.textPrimary)
            Text(verbatim: spot.tip.text(in: language))
                .font(.footnote)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(action: apply) {
                Label {
                    Text(verbatim: RailPassportPresenter.apply(spot, in: language))
                } icon: {
                    Image(systemName: isApplied ? "checkmark" : "camera.aperture")
                }
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(isApplied ? Theme.textSecondary : Theme.onPrimary)
                .background(isApplied ? Theme.chip : Theme.primary, in: Capsule())
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .disabled(isApplied)
            .accessibilityIdentifier("map3D.photoMode.postcard.apply")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .glassBackground(cornerRadius: 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("map3D.photoMode.postcard.tip")
    }
}
