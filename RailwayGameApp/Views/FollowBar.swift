import GameCore
import GamePresentation
import SwiftUI

/// The bar over the map while the camera follows a train
/// (``GameSession/followedTrain``), ported from the `Railway/` site's
/// `.followbar` (`renderFollowBar`): a 9-point dot in the train's colour
/// (its line's, ``Palette/lineColor(_:)``), the train's name in bold, its
/// service, first → last stop and first departure – last arrival, the
/// follow status ("Not departed", "Arrived"), and the stop-following button
/// (`取消跟隨`, "Stop following") at the end. Its content is what the
/// session keeps of the world for it (``GameSession/followBar``, decision
/// 471), so a tick that changes nothing it shows does not rebuild it.
/// Decision 1260: in ``AlongTheme``'s colours (`accentTeal` for the speed
/// the game runs at, the status capsule's green and orange), with the stop
/// the train runs to and the minutes to it under its name
/// (``FollowBarNextStop``, a view of its own, as the progress is).
struct FollowBar: View {
    let facts: FollowBarFacts
    let session: GameSession
    /// Decision 333: opens the 3D map following this train from behind;
    /// `nil` hides the button.
    var open3D: (() -> Void)? = nil
    let onUnfollow: () -> Void
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.alongTheme) private var theme

    var body: some View {
        let language = session.language
        // Decision 226 (2026-10-15): beside the layer strip, the room left
        // before the details card, which says the trip in full: the widest
        // of these that fits, the name never broken over lines, down to the
        // badge and the stop (decision 251).
        ViewThatFits(in: .horizontal) {
            row {
                badge
                title
                if let detail = facts.detail, !detail.isEmpty {
                    Text(verbatim: detail)
                        .font(.footnote.monospacedDigit())
                        .foregroundStyle(theme.colors.textSecondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                }
                if let trip = facts.trip {
                    if horizontalSizeClass == .regular {
                        FollowBarProgress(session: session)
                            .frame(width: 72)
                    }
                    times(trip)
                    status(trip)
                }
                speeds(language)
                threeD
                unfollow(short: false)
            }
            row {
                badge
                title
                if let trip = facts.trip {
                    times(trip)
                    status(trip)
                }
                speeds(language)
                threeD
                unfollow(short: true)
            }
            row {
                badge
                title
                speeds(language)
                threeD
                unfollow(short: true)
            }
            row {
                badge
                speeds(language)
                threeD
                unfollow(short: true)
            }
            // Decision 251: the last of them always fits, down to the badge
            // and the stop (the bar beside a narrow layer strip on a small
            // phone went past the screen's edge); the speeds are in the
            // status bar too.
            row {
                badge
                unfollow(short: true)
            }
        }
        .accessibilityElement(children: .contain)
        .hudFrameMark("follow.bar")
    }

    private func row(@ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 9) {
            content()
        }
        .fixedSize()
        .padding(.horizontal, 13)
        .padding(.vertical, 6)
        .glassBackground(in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(theme.colors.borderSubtle, lineWidth: theme.dimens.hairlineWidth)
        )
    }

    /// Decision 216: the train's line by its badge; a dot when it runs on
    /// none.
    @ViewBuilder
    private var badge: some View {
        if let line = facts.line {
            LineCodeBadge(
                code: facts.lineCode,
                color: Palette.lineColor(line, custom: facts.lineColor),
                size: .small
            )
        } else {
            Circle()
                .fill(Palette.train)
                .frame(width: 9, height: 9)
        }
    }

    /// Decision 1260: the name, and under it the stop the train runs to.
    /// The bar's buttons are 44 points tall, so the second line adds no
    /// height at the usual text sizes.
    private var title: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: facts.name)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(theme.colors.textPrimary)
                .monospacedDigit()
                .lineLimit(dynamicTypeSize.isAccessibilitySize ? 2 : 1)
                .minimumScaleFactor(0.85)
            FollowBarNextStop(session: session)
        }
    }

    /// Decision 223: the trip's times, the arrival struck through when late.
    private func times(_ trip: FollowBarFacts.Trip) -> some View {
        // Decision 2597: stack departure and arrival at accessibility sizes,
        // and allow modest scaling on narrow widths before truncating.
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 3))
        return layout {
            Text(verbatim: trip.departure + "–")
                .foregroundStyle(theme.colors.textPrimary)
            LateTimeText(scheduled: trip.arrival, expected: trip.expectedArrival)
                .foregroundStyle(theme.colors.textPrimary)
        }
        .font(.footnote.monospacedDigit())
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }

    /// Decision 223: on time, late or the follow status, as the train
    /// card's capsule (``TrainStatusCapsule/init(card:language:)``).
    private func status(_ trip: FollowBarFacts.Trip) -> some View {
        TrainStatusCapsule(text: trip.statusText, kind: trip.showsPunctuality ? (trip.isLate ? .late : .onTime) : .neutral)
    }

    /// Decision 195: real time or ten times it, one tap each, through the
    /// speed the speed menu sets; following stops without changing it back.
    private func speeds(_ language: DisplayLanguage) -> some View {
        let session = session
        let running = facts.runningSpeed
        // A sendable closure, not main-actor code (CRASH101, CRASHSWEEP):
        // the bar's rows stand in a ViewThatFits, whose layouts SwiftUI's
        // asynchronous renderer may measure, and build, off the main thread.
        return ForEach(FollowBarInfo.speedShortcuts, id: \.self) { @Sendable speed in
            FollowSpeedButton(session: session, speed: speed, isCurrent: running == speed, language: language)
        }
    }

    /// Decision 333: the 3D map's button, following this train there.
    @ViewBuilder
    private var threeD: some View {
        if let open3D {
            Button(action: open3D) {
                Image("Glyph3DMap")
                    .resizable()
                    .renderingMode(.template)
                    .frame(width: 18, height: 18)
                    .foregroundStyle(theme.colors.textPrimary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: session.language.text("Follow in 3D", "在 3D 跟車")))
            .accessibilityIdentifier("follow.map3D")
        }
    }

    /// The stop, in words where there is room, else a cross.
    private func unfollow(short: Bool) -> some View {
        Button {
            onUnfollow()
        } label: {
            Group {
                if short {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.heavy))
                        .frame(width: 26, height: 26)
                        .background(theme.colors.surfaceChip, in: Circle())
                        .overlay(Circle().strokeBorder(theme.colors.borderSubtle, lineWidth: theme.dimens.hairlineWidth))
                } else {
                    Text(verbatim: unfollowText)
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3)
                        .background(theme.colors.surfaceChip, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(theme.colors.borderSubtle, lineWidth: theme.dimens.hairlineWidth))
                }
            }
            // Stopping following loses nothing, so it is not red (UI health check O).
            .foregroundStyle(theme.colors.textPrimary)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(verbatim: unfollowText))
        .accessibilityIdentifier("train.unfollow")
    }

    /// The site's `取消跟隨` ("Stop following" in its translations).
    private var unfollowText: String {
        session.language.text("Stop following", "取消跟隨")
    }
}

/// Decision 471: the follow bar's trip progress, its own view, so the
/// progress, which moves at most ticks, rebuilds only itself.
private struct FollowBarProgress: View {
    let session: GameSession

    var body: some View {
        TrainTripProgressBar(progress: session.followProgress, height: 6, marker: 16)
    }
}

/// Decision 1260: the stop the followed train runs to and the minutes to
/// it ("→ Taoyuan · 3 min"), under its name, with digits of one width so
/// the minutes count down in place. A view of its own, read from
/// ``GameSession/followNextStop``, which is apart from
/// ``GameSession/followBar`` as the progress is: at the higher speeds the
/// minutes change at every tick, and only this line looks again. Nothing
/// at the last stop or while the train is on no trip.
private struct FollowBarNextStop: View {
    let session: GameSession
    @Environment(\.alongTheme) private var theme

    var body: some View {
        if let text = session.followNextStop {
            HStack(spacing: 3) {
                Image(systemName: "arrow.right")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(theme.colors.accentTeal)
                Text(verbatim: text)
                    .font(.caption.weight(.medium).monospacedDigit())
                    .foregroundStyle(theme.colors.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: session.language.text("Next stop", "下一站")))
            .accessibilityValue(Text(verbatim: text))
            .accessibilityIdentifier("follow.nextStop")
        }
    }
}

/// A follow bar speed shortcut (decision 195): a chip of at least 38 by 26 points,
/// filled while the game runs at its speed, touched over at least 44 by 44 points.
/// The touch area belongs to the style's body, as the status pill's
/// buttons have it (a touch area set inside a button's label is not used).
/// One of ``FollowBar``'s speed shortcuts (decision 195).
private struct FollowSpeedButton: View {
    let session: GameSession
    let speed: GameSpeed
    let isCurrent: Bool
    let language: DisplayLanguage

    var body: some View {
        Button {
            session.setSpeed(speed)
        } label: {
            Text(verbatim: speed.label(in: language))
                .font(.caption.weight(.bold))
                .monospacedDigit()
        }
        .buttonStyle(FollowSpeedButtonStyle(isCurrent: isCurrent))
        .disabled(session.isLayingDemoRealLines)
        .accessibilityLabel(Text(verbatim: speed.accessibilityName(in: language)))
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("follow.speed.\(speed.rawValue)")
    }
}

private struct FollowSpeedButtonStyle: ButtonStyle {
    let isCurrent: Bool
    @Environment(\.alongTheme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        // Decision 1260: the speed the game runs at is the chosen one, in
        // `accentTeal`.
        configuration.label
            .padding(.horizontal, 4)
            .frame(minWidth: 38, minHeight: 26)
            .background(isCurrent ? theme.colors.accentTeal : theme.colors.surfaceChip, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .foregroundStyle(isCurrent ? theme.colors.onAccentTeal : theme.colors.textPrimary)
            .opacity(configuration.isPressed ? 0.6 : 1)
            // 3 points out each side and 9 up and down: 44 by 44.
            .padding(.horizontal, 3)
            .padding(.vertical, 9)
            .contentShape(Rectangle())
            .padding(.horizontal, -3)
            .padding(.vertical, -9)
    }
}
