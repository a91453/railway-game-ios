import GameCore
import GamePresentation
import SwiftUI

/// How the station master looks (decision 122): pleased when there is
/// nothing to fix, worried (the lantern dimmed) over a worry.
enum StationMasterMood: String {
    case normal = "Normal"
    case happy = "Happy"
    case worried = "Worried"
}

/// The station master's face (decision 118): since decision 122 the
/// region's character (``RegionStyle/stationMasterArt``), for Taiwan the
/// yellow tit with its lantern, drawn as SVG in the asset catalog, in a
/// circle.
struct StationMasterAvatar: View {
    var size: CGFloat = 40
    var mood: StationMasterMood = .normal
    @Environment(\.regionStyle) private var region
    /// Decision 884: the Christmas hat follows the event's decorations.
    @AppStorage(WinterEvent.decorationsKey) private var festiveDecorations = true

    /// Narrower than this, the avatar shows the head alone, a size up, so
    /// the face still reads (decision 122).
    private static let headOnlyBelow: CGFloat = 60

    var body: some View {
        Image(region.stationMasterArt + mood.rawValue + WinterStationMaster.outfit(at: Date(), switchedOn: festiveDecorations))
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size)
            .scaleEffect(size < Self.headOnlyBelow ? 1.45 : 1, anchor: UnitPoint(x: 0.44, y: 0.3))
            .clipShape(Circle())
            .overlay(Circle().strokeBorder(Theme.panelBorder, lineWidth: 1))
            .accessibilityHidden(true)
    }
}

/// A face of a challenge's story (decision 387): the station master's, or
/// the character's portrait from the asset catalog, in a circle.
struct StoryPortrait: View {
    let speaker: StoryCharacter
    var size: CGFloat = 40

    var body: some View {
        if let portrait = speaker.portrait {
            Image(portrait)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(Theme.panelBorder, lineWidth: 1))
                .accessibilityHidden(true)
        } else {
            StationMasterAvatar(size: size)
        }
    }
}

/// The station master beside the dock (decision 118): says the advice in a
/// bubble when it changes, for a few seconds, and again when tapped. A dot
/// on the face while there is advice not on screen. Not during the
/// tutorial, whose card the station master speaks instead.
struct StationMasterCorner: View {
    let session: GameSession
    /// The most width the bubble may take.
    let maxBubbleWidth: CGFloat
    /// Under a panel beside the map: shows nothing, but stays, so it
    /// remembers what it has said.
    var isCovered = false
    /// Decision 508: whether the tutorial (lesson 1) was finished on this
    /// device, the player's answer to the offer of it, and what answers it.
    var tutorialCompleted = true
    var firstLineGuide: FirstLineGuide.Choice?
    var answerFirstLineGuide: (FirstLineGuide.Choice) -> Void = { _ in }
    /// Decision 1866: on the 3D map, the last command and game hour it was
    /// told of: another draws it again (``Map3DStationMaster``).
    var moment: Map3DStationMaster.Moment?
    @State private var isTalking = false
    /// Mac playtest A4: this view's key in ``GameScreenState/stationMasterFrames``.
    @State private var frameKey = UUID()
    @State private var lastSpoken: StationMasterAdvice?
    @State private var talk = 0
    /// The advice, worked out again only when an edit or a new game hour
    /// can have changed it (decision 184, later): not at every tick.
    @State private var advice: StationMasterAdvice?
    /// Decision 224: the company's title it wears, worked out with the
    /// advice (the rank reads the whole network).
    @State private var title: StationMasterTitle?
    /// Decision 332: the one-time word about riders who take a scooter or
    /// a car instead, worked out off the main actor once a game day until
    /// it has been said.
    @State private var modeShiftHint: StationMasterAdvice?
    @AppStorage(ModeShiftHint.seenKey) private var modeShiftHintSeen = false
    /// Decision 884: the last winter week whose mission the station master
    /// told on this device.
    @AppStorage(WinterStationMaster.toldKey) private var winterMissionTold = ""
    /// Decision 2173: the year of the last opening festival it told of.
    @AppStorage(OpeningStationMaster.toldKey) private var openingTold = ""
    /// Decision 387: the challenge's story, told here, a beat at a time,
    /// in the bubble's place and with its speaker's face.
    @State private var teller = StoryTeller()
    /// The game the teller has looked at: another is told afresh.
    @State private var tellerGame: ObjectIdentifier?
    @State private var storyQueue: [StoryBeat] = []
    @State private var storyBeat: StoryBeat?
    /// The station master's line under the story's (the festival to come),
    /// worked out when the beat is told.
    @State private var storyAdvice: StationMasterAdvice?
    /// Advice a story card has said already, not said again by itself.
    @State private var coveredAdvice: StationMasterAdvice?
    @State private var storyTalk = 0
    /// Decision 635 (Mac playtest D1): while a goal's check shows in the
    /// middle of the map, new advice waits, and is said once it has gone.
    @State private var goalCheckShows = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.onMap3D) private var onMap3D
    /// Decision 194, later: a losing line's bubble opens the line panel.
    @Environment(GameScreenState.self) private var screen

    /// How long the bubble stays. A UI test can make it longer
    /// (`-speaking-ms`, Debug builds only), as `storyTime`: the
    /// Simulator's main thread stood still 2 to 8 s at a time, and the
    /// bubble had gone before the test read it (decision 604).
    private static let speakingTime: Duration = {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-speaking-ms"), arguments.indices.contains(index + 1),
           let milliseconds = Int(arguments[index + 1]) {
            return .milliseconds(milliseconds)
        }
        #endif
        return .seconds(7)
    }()
    /// How long a story card stays: a longer line than the advice's. A UI
    /// test can make it longer (`-story-card-ms`, Debug builds only): the
    /// Simulator's main thread can stand still 6 to 11 s of the 14 in the
    /// story world, and the test's looks at the card then outlast it
    /// (main 6ebf8c7's full lane, run 41353036789; 0c6e5ce's had the same
    /// stalls and passed).
    private static let storyTime: Duration = {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-story-card-ms"), arguments.indices.contains(index + 1),
           let milliseconds = Int(arguments[index + 1]) {
            return .milliseconds(milliseconds)
        }
        #endif
        return .seconds(14)
    }()
    /// The avatar's side.
    static let avatarSize: CGFloat = 44
    /// The title's least height.
    private static let titleHeight: CGFloat = 32
    /// How far below the title its touch area reaches, to a finger's 44
    /// points (decision 1945): on the 2D map into the 10 points under the
    /// bottom row and the 6 above the credits, on the 3D map into the 8 over
    /// the dock and the dock's own 4 of padding, so it meets no other
    /// button. The avatar, a button too, stands right above it.
    private static let titleReach: CGFloat = 12
    /// How tall the avatar stands with the title under it: the height of a
    /// phone's bottom row, which what floats over the map keeps above.
    static let standingHeight: CGFloat = avatarSize + titleHeight

    // Decision 379: timed for the frame readout.
    var body: some View { timed(.stationMasterBody) { timedBody } }

    @ViewBuilder private var timedBody: some View {
        ZStack(alignment: .bottomLeading) {
            if !isCovered {
                corner
            }
        }
        // Decision 465: the advice and the title worked out off the main
        // actor.
        .task(id: session.stationMasterRefreshKey) {
            guard let look = await session.stationMasterLook() else { return }
            // The advice first: a goal's cheer the story waits for.
            advice = ModeShiftHint.advice(look.advice, hint: modeShiftHint)
            lookForStory()
            title = look.title
        }
        .onChange(of: modeShiftHint) { refreshAdvice() }
        .task(id: modeShiftHintDay) { await workOutModeShiftHint(modeShiftHintDay) }
        // Once said and put away, the hint gives way to the other advice.
        .onChange(of: isTalking) { _, talking in
            if !talking, modeShiftHintSeen, modeShiftHint != nil { modeShiftHint = nil }
            // Decision 387: a beat waiting for the bubble follows it.
            if !talking { tellNextBeat() }
        }
        .onChange(of: advice, initial: true) { _, advice in
            if advice == nil { isTalking = false }
            sayIfNew(advice)
        }
        // Decision 508: each step of the first line, named after "I'll do
        // it myself", is said as it comes.
        .onChange(of: guide) { _, guide in
            guard guide != nil, storyBeat == nil, hasRoom, !offersTutorial else { return }
            isTalking = true
            talk &+= 1
        }
        // Advice that came while a side panel left no room for the bubble
        // is said once the room is back.
        .onChange(of: hasRoom) { _, _ in sayIfNew(advice) }
        // Decision 387: not while paused or building, nor without room;
        // a card put away by that comes back when play goes on.
        .onChange(of: canTell) { _, can in
            if can {
                tellNextBeat()
            } else if let beat = storyBeat {
                storyQueue.insert(beat, at: 0)
                storyBeat = nil
            }
        }
        .task(id: storyTalk) {
            guard storyTalk > 0 else { return }
            try? await Task.sleep(for: Self.storyTime)
            guard !Task.isCancelled else { return }
            finishBeat()
        }
        .task(id: session.goalPulse?.serial) {
            guard session.goalPulse != nil else { return }
            goalCheckShows = true
            try? await Task.sleep(for: .seconds(GoalPulse.shownSeconds))
            guard !Task.isCancelled else { return }
            goalCheckShows = false
            sayIfNew(advice)
        }
        .task(id: talk) {
            try? await Task.sleep(for: Self.speakingTime)
            guard !Task.isCancelled else { return }
            isTalking = false
        }
    }

    private var corner: some View {
        HStack(alignment: .bottom, spacing: 8) {
            // Decision 224 (6C): the company's title under the avatar.
            // Decision 1945: not over its foot, which took 3 of the
            // avatar's 44 points.
            VStack(spacing: 0) {
            Button {
                if storyBeat != nil {
                    finishBeat()
                } else if isTalking {
                    // Decision 175, later: a second tap, while it talks,
                    // puts the bubble away. The news log is the bell's.
                    isTalking = false
                } else {
                    // With nothing to advise it says all is well
                    // (decision 123).
                    isTalking = true
                    talk &+= 1
                }
            } label: {
                Group {
                    if let storyBeat {
                        StoryPortrait(speaker: storyBeat.speaker, size: Self.avatarSize)
                    } else {
                        StationMasterAvatar(size: Self.avatarSize, mood: mood(advice))
                    }
                }
                    // Decision 122: a hop each time it speaks, not with
                    // Reduce Motion.
                    .keyframeAnimator(initialValue: 0.0, trigger: reduceMotion ? 0 : talk) { content, lift in
                        content.offset(y: -lift)
                    } keyframes: { _ in
                        SpringKeyframe(8, duration: 0.15)
                        SpringKeyframe(0, duration: 0.35, spring: .bouncy)
                    }
                    .overlay(alignment: .topTrailing) {
                        if let advice, !isTalking, storyBeat == nil {
                            Circle()
                                .fill(advice.isWorry ? Theme.warning : Theme.primary)
                                .frame(width: 11, height: 11)
                                .overlay(Circle().strokeBorder(Theme.panel, lineWidth: 2))
                        }
                    }
                    .shadow(color: .black.opacity(0.18), radius: 4, y: 2)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text(verbatim: storyBeat?.speaker.name(in: session.language) ?? session.language.text("Station master", "站長")))
            .accessibilityValue(Text(verbatim: storyBeat.map { $0.text(in: session.language) } ?? said(advice)))
            .accessibilityIdentifier("stationMaster")
            // The bubble is hidden from VoiceOver (the button says its
            // words): where a tap on it goes is an action of the button.
            .accessibilityActions {
                if storyBeat == nil, let destination = advice?.destination {
                    Button {
                        isTalking = false
                        go(destination)
                    } label: {
                        Text(verbatim: destination.actionName(in: session.language))
                    }
                }
            }
            if let title, StationMasterTitle.isShown(in: session.world) {
                titleBadge(title)
            }
            }
            // A layer's legend under a phone's panel keeps above it
            // (``HUDMargins/legendFootUnderPanel``); the bubble, a few
            // seconds' word, does not move it.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { screen.stationMasterFrames[frameKey] = $0 }
            .onDisappear { screen.stationMasterFrames[frameKey] = nil }
            if offersTutorial, storyBeat == nil, hasRoom {
                offerCard
            } else if let storyBeat, hasRoom {
                storyCard(storyBeat)
            } else if isTalking, hasRoom {
                let width = min(maxBubbleWidth, 320)
                let worry = advice?.isWorry ?? false
                let symbol = guiding ? guide?.symbol : nil
                // A mark at its end when a tap takes the player somewhere.
                let leads = advice?.destination != nil
                let room: CGFloat = 24 + (symbol == nil ? 0 : Self.symbolRoom) + (leads ? Self.leadRoom : 0)
                // One line when it fits, else wrapped at the width it has.
                ViewThatFits(in: .horizontal) {
                    bubble(said(advice), symbol: symbol, worry: worry, leads: leads) { $0.fixedSize() }
                    bubble(said(advice), symbol: symbol, worry: worry, leads: leads) {
                        $0.fixedSize(horizontal: false, vertical: true).frame(width: width - room, alignment: .leading)
                    }
                }
                .frame(maxWidth: width, alignment: .leading)
                .onTapGesture {
                    // Decision 177: advice that points at a place takes
                    // the map there. Decision 175, later: advice about a
                    // station takes the map there and, while selecting,
                    // selects it; any other only puts the bubble away.
                    isTalking = false
                    go(advice?.destination)
                }
                .accessibilityHidden(true)
                .transition(.scale(scale: 0.8, anchor: .bottomLeading).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3, bounce: 0.3), value: isTalking)
        .animation(MotionRule.pop.layout(reduceMotion: reduceMotion), value: storyBeat)
        .animation(MotionRule.pop.layout(reduceMotion: reduceMotion), value: offersTutorial)
    }

    /// Decision 508: whether the tutorial is offered now: a free game with
    /// no line, for a player who has neither finished it nor answered.
    private var offersTutorial: Bool {
        FirstLineGuide.offers(in: session, tutorialCompleted: tutorialCompleted, choice: firstLineGuide)
    }

    /// Decision 508: the first line's next step, named, after "I'll do it
    /// myself".
    private var guide: FirstLineGuide.Hint? {
        FirstLineGuide.hint(in: session, choice: firstLineGuide)
    }

    /// Whether the bubble says ``guide`` in place of the advice: the advice
    /// is a step of the first line (not a worry that comes first).
    private var guiding: Bool {
        guide != nil && (advice?.isFirstLineStep ?? false)
    }

    /// The width a step's icon takes before its words.
    private static let symbolRoom: CGFloat = 22
    /// The width the mark after the words takes, when a tap on the bubble
    /// goes somewhere.
    private static let leadRoom: CGFloat = 16

    /// Decision 508: the station master's first word in a game with no
    /// line, to a player who skipped the tutorial: the five-minute
    /// tutorial, or each step named. Stays until answered.
    private var offerCard: some View {
        let language = session.language
        return VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: FirstLineGuide.offerText(in: language))
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { offerButtons }
                VStack(alignment: .leading, spacing: 4) { offerButtons }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: min(maxBubbleWidth, 340), alignment: .leading)
        .glassBackground(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.accent, lineWidth: 1.5))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("stationMaster.offer")
        .transition(.pop(anchor: .bottomLeading, reduceMotion: reduceMotion))
    }

    /// The offer's two answers: the tutorial, then finding one's own way.
    @ViewBuilder private var offerButtons: some View {
        let language = session.language
        Button {
            answerFirstLineGuide(.tutorial)
        } label: {
            Text(verbatim: FirstLineGuide.tutorialButtonTitle(in: language))
                .font(.footnote.weight(.bold))
                .foregroundStyle(Theme.onPrimary)
                // L2-3 (#1573's review): two lines where the card is too
                // narrow for the words on one, not cut short.
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .frame(minHeight: 32)
                .background(Theme.primary, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("stationMaster.offer.tutorial")
        Button {
            answerFirstLineGuide(.selfGuided)
        } label: {
            Text(verbatim: FirstLineGuide.selfGuidedButtonTitle(in: language))
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Theme.primary)
                // L2-3 (#1573's review): two lines where the card is too
                // narrow for the words on one, not cut short.
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 12)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("stationMaster.offer.self")
    }

    /// Decision 387: a beat of the challenge's story, who says it over what
    /// they say, and under it the station master's word it carries; a tap
    /// puts it away.
    private func storyCard(_ beat: StoryBeat) -> some View {
        let language = session.language
        return VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: beat.speaker.name(in: language))
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.primary)
            Text(verbatim: beat.text(in: language))
                .font(.footnote.weight(.medium))
                .foregroundStyle(Theme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            if let storyAdvice {
                Divider()
                Text(verbatim: storyAdvice.text(in: language))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(width: min(maxBubbleWidth, 340), alignment: .leading)
        .glassBackground(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.panelBorder, lineWidth: 1))
        .contentShape(Rectangle())
        .onTapGesture { finishBeat() }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("storyCard")
        .transition(.pop(anchor: .bottomLeading, reduceMotion: reduceMotion))
    }

    /// Whether a story card may show now: the game running, not building,
    /// with room for it. Not while the building tools are out or the map
    /// shows a ✓ (a new line picked with Select, say), even with the clock
    /// running: the card then waits rather than standing near them.
    private var canTell: Bool {
        !isCovered && hasRoom && !session.world.clock.isPaused && !session.isPausedForBuilding
            && !BuildToolRail.isShown(session) && !MapBuildConfirm.isShown(session, panel: screen.panel)
    }

    /// The beats of a day the teller sees begin, queued; another game
    /// starts the teller afresh.
    private func lookForStory() {
        let game = ObjectIdentifier(session)
        if tellerGame != game {
            tellerGame = game
            teller = StoryTeller()
            storyQueue = []
            storyBeat = nil
        }
        storyQueue += teller.look(at: session.world)
        // Decision 884: the winter week's mission, once a week.
        if let winter = WinterStationMaster.announcement(
            at: Date(), told: winterMissionTold, onSantaMap: WinterSantaVillage.place(in: session.world) != nil
        ), !storyQueue.contains(winter.beat), storyBeat != winter.beat {
            storyQueue.append(winter.beat)
        }
        // Decision 2173: that the opening festival began, once.
        if let opening = OpeningStationMaster.announcement(at: EventClock.now, told: openingTold),
           !storyQueue.contains(opening.beat), storyBeat != opening.beat {
            storyQueue.append(opening.beat)
        }
        tellNextBeat()
    }

    /// Tells the next queued beat, when nothing else is being told and it
    /// may. A goal's cheer not yet said goes first, and the card waits for
    /// the bubble, never beside it (decision 387); a bubble saying what the
    /// card stands for gives way to it.
    private func tellNextBeat() {
        guard storyBeat == nil, canTell, let beat = storyQueue.first else { return }
        if case .goalMet? = advice, advice != lastSpoken, advice != coveredAdvice {
            sayIfNew(advice)
            return
        }
        let covered = beat.advice(in: session.world)
        guard !isTalking || (covered != nil && covered == lastSpoken) else { return }
        storyQueue.removeFirst()
        storyAdvice = beat.adviceLine(in: session.world)
        if let covered {
            // Decision 387: one card, not the story and the advice apart.
            coveredAdvice = covered
            lastSpoken = covered
        }
        isTalking = false
        storyBeat = beat
        storyTalk &+= 1
        if case .winterWeek(let season, let week) = beat.moment {
            winterMissionTold = WinterStationMaster.key(season: season, week: week)
        }
        if case .openingFestival(let year) = beat.moment { openingTold = String(year) }
    }

    /// Puts the card away; the next beat, else the advice waiting, follows.
    private func finishBeat() {
        guard storyBeat != nil else { return }
        storyBeat = nil
        storyAdvice = nil
        tellNextBeat()
        if storyBeat == nil { sayIfNew(advice) }
    }

    /// The title on a warm plate with a navy edge, and under it how far to
    /// the next title; opens the goals panel, where the rank is.
    private func titleBadge(_ title: StationMasterTitle) -> some View {
        let language = session.language
        let titleText = title.title.title(in: language)
        return Button {
            screen.panel = .goals
        } label: {
            VStack(spacing: 2) {
                Text(verbatim: titleText)
                    .font(.caption2.weight(.heavy))
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(Theme.onAccent)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Theme.accent, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Palette.ink, lineWidth: 1.5))
                MeterBar(fraction: CGFloat(title.progress), fill: Theme.primary, track: Theme.panel)
                    .overlay(Capsule().strokeBorder(Palette.ink, lineWidth: 1))
                    .frame(width: 40, height: 5)
            }
            .frame(minWidth: 44, minHeight: Self.titleHeight)
        }
        .buttonStyle(TouchBelowButtonStyle(reach: Self.titleReach))
        .accessibilityLabel(Text(verbatim: titleText))
        .accessibilityHint(Text(verbatim: language.text("Opens your company's rank.", "打開公司評等。")))
        .accessibilityShowsLargeContentViewer {
            Text(verbatim: titleText)
        }
        .accessibilityIdentifier("stationMaster.title")
    }

    /// The station the advice is about, if it is about one.
    /// Where a tap on the bubble takes the player
    /// (``StationMasterAdvice/destination``).
    private func go(_ destination: StationMasterAdvice.Destination?) {
        switch destination {
        case .zoning(let station):
            // Decision 509: "zone here" opens the zoning tool at the
            // station.
            session.zone(near: station)
        case .line(let line):
            // Decision 194, later: a losing line opens in the line
            // panel, its card saying why.
            session.openLine(line)
            screen.panel = .lines
        case .place(let target):
            session.lookAt(target)
        case .station(let id):
            guard let station = session.world.station(id: id) else { return }
            session.lookAt(station.point)
            if session.tool == .select { session.selectStation(id) }
        case nil:
            break
        }
    }

    private func refreshAdvice() {
        // Decision 459: the hour's advice the session already worked out.
        advice = ModeShiftHint.advice(session.stationMasterAdvice, hint: modeShiftHint)
    }

    /// The game day the hint is worked out for, or `nil` once said, with
    /// riders who cannot switch, or in the tutorial or a lesson.
    private var modeShiftHintDay: Int64? {
        let tutorialRuns = session.tutorial != nil || session.lesson != nil
        guard ModeShiftHint.looks(in: session.world, seen: modeShiftHintSeen, tutorialRuns: tutorialRuns) else { return nil }
        return session.world.clock.now.seconds / GameTime.secondsPerDay
    }

    /// Works out ``modeShiftHint`` off the main actor: it reads every
    /// station's trips.
    /// Decision 1236: forwards task cancellation to the detached worker so
    /// day transitions or dismissal stop background work immediately.
    private func workOutModeShiftHint(_ day: Int64?) async {
        guard day != nil else { return }
        let world = session.world
        let task = Task.detached(priority: .utility) {
            world.modeShiftHint { !Task.isCancelled }
        }
        let hint = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        guard !Task.isCancelled else { return }
        modeShiftHint = hint
    }

    /// Whether the bubble has the width it needs to show.
    private var hasRoom: Bool { maxBubbleWidth >= 140 }

    /// New advice is said once by itself; the same again is not. Without
    /// room for the bubble it is kept, with its dot, until there is.
    private func sayIfNew(_ advice: StationMasterAdvice?) {
        guard let advice, advice != lastSpoken, advice != coveredAdvice, storyBeat == nil, hasRoom, !offersTutorial, !goalCheckShows else { return }
        if case .modeShift = advice {
            // Decision 332: said once, leaving what was said before it as
            // said, so that is not said again when the hint goes.
            guard !modeShiftHintSeen else { return }
            modeShiftHintSeen = true
        } else {
            lastSpoken = advice
        }
        isTalking = true
        talk &+= 1
    }

    private func mood(_ advice: StationMasterAdvice?) -> StationMasterMood {
        guard let advice else { return .happy }
        // Decision 128: pleased when a town grew; decision 153, when a
        // goal was met.
        if advice.isCheer { return .happy }
        return advice.isWorry ? .worried : .normal
    }

    /// The advice, or that all is well.
    /// Decision 508: after "I'll do it myself", a first-line step names
    /// its control.
    private func said(_ advice: StationMasterAdvice?) -> String {
        let words = if guiding, let guide {
            guide.text(in: session.language)
        } else {
            advice?.text(in: session.language) ?? StationMasterAdvice.allWellText(in: session.language)
        }
        // Decision 2303: the 3D map's Build by its own name.
        return onMap3D ? MapStageHUD.namingTheDocksBuild(words, in: session.language) : words
    }

    /// What it says in a glass bubble, its text laid out by `sized`, after
    /// the icon of the control it names (decision 508), if any.
    private func bubble<Sized: View>(_ text: String, symbol: String? = nil, worry: Bool, leads: Bool = false, sized: (Text) -> Sized) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.primary)
                    .frame(width: Self.symbolRoom - 6)
                    .accessibilityHidden(true)
            }
            sized(
                Text(verbatim: text)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.textPrimary)
            )
            if leads {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(Theme.primary)
                    .frame(width: Self.leadRoom - 6)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .glassBackground(in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(worry ? Theme.warning.opacity(0.6) : Theme.panelBorder, lineWidth: 1)
        )
        .hudFrameMark("stationMaster.bubble")
    }
}

/// A plain button touched over `reach` points more below it than it is laid
/// out at (``TouchTargetButtonStyle`` reaches the same on every side): for
/// one with another button right above it.
private struct TouchBelowButtonStyle: ButtonStyle {
    let reach: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.5 : 1)
            .padding(.bottom, reach)
            .contentShape(.interaction, Rectangle())
            .padding(.bottom, -reach)
            // To VoiceOver as big as it is laid out: its foot stays on the
            // bottom row's line (``HUDMargins``).
            .contentShape(.accessibility, Rectangle())
    }
}
