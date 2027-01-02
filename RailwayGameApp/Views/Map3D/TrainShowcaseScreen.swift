import Foundation
import GamePresentation
import SwiftUI
import UIKit

/// Decision 434: the train showcase, full screen: the trains
/// picked laid side by side on open ground (``Map3DShowcase``), to turn
/// round, come close to and photograph. One finger turns the camera round
/// them, a pinch comes closer, two fingers move it; the camera's ready
/// views, the time of day, near or far models and a turntable are under
/// the picture, and "Hide Buttons" leaves only the trains until the
/// picture is tapped. Its photos are the 3D map's (decision 403, 續二).
/// Decision 492: open to every player as the garage, from the settings;
/// the train pack's trains are listed only once it is unlocked.
///
/// Decision 632: with `exhibit`, the collection's ferries or cable cars on
/// the same stage, with the same buttons but the train picker. Decision
/// 701: the aircraft and the two airports too.
struct TrainShowcaseScreen: View {
    var exhibit: Map3DCollectionShowcase.Exhibit? = nil
    /// Decision 701: which of the aircraft page's aircraft the close and
    /// side views look at.
    var focus = 0
    let close: () -> Void
    @State private var selection: Map3DShowcase.Selection

    /// Decision 696: with `keys`, opened on those trains (a railway
    /// museum's exhibit) rather than the garage's first ones.
    init(exhibit: Map3DCollectionShowcase.Exhibit? = nil, focus: Int = 0, keys shown: [String]? = nil, close: @escaping () -> Void) {
        self.exhibit = exhibit
        self.focus = focus
        self.close = close
        // Decision 492: the pack's sets as the 3D map reads them
        // (``Map3DPreviewScreen``), when the garage opens.
        let defaults = UserDefaults.standard
        let unlocked = TrainPack.isUnlocked
        let locked = TrainPack.locked(unlocked: unlocked, pushPullE1000: defaults.bool(forKey: TrainPack.pushPullE1000Key))
        var keys = shown ?? Map3DShowcase.defaultKeys
        #if DEBUG
        // Decision 558: `-screenshot-showcase key,key` opens the garage on
        // those trains, for the website's screenshots (Debug builds only).
        let arguments = ProcessInfo.processInfo.arguments
        if let index = arguments.firstIndex(of: "-screenshot-showcase"), arguments.indices.contains(index + 1) {
            keys = arguments[index + 1].split(separator: ",").map(String.init)
        }
        #endif
        var selection = Map3DShowcase.Selection(keys: keys, hiding: locked)
        // An exhibit the locked train pack hides: the garage's own first ones.
        if selection.keys.isEmpty { selection = Map3DShowcase.Selection(hiding: locked) }
        _selection = State(initialValue: selection)
    }
    @State private var far = false
    @State private var light = Map3DShowcase.Light.day
    /// Decision 1087: active miniature 3D diorama choice (defaults to automatic
    /// per-train matching) and expandable trilingual train story card.
    @State private var dioramaChoice: GarageDiorama.Choice = .auto
    @State private var storyExpanded = false
    @State private var focusedStoryKey: String?
    /// The ready view asked for last, and how many times one was asked
    /// for, so the same one asked again moves the camera back to it.
    @State private var cameraView = Map3DShowcase.View.closeUp
    @State private var viewRequests = 0
    /// Off when opened: with Reduce Motion it never starts by itself.
    @State private var turntable = false
    @State private var controlsHidden = false
    @State private var picking = false
    /// The models, made once off the main thread before the stage shows.
    @State private var ready = false
    @State private var photo = Map3DPhotoState()
    @State private var cameraLink = Map3DCameraLink()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Decision 1087's later note: an iPhone held sideways is too short
    /// for the story card and the controls at once.
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @AppStorage(Map3DQuality.key) private var quality: Map3DQuality = .forThisDevice

    private var activeDiorama: GarageDiorama.Theme {
        dioramaChoice.resolved(for: selection.keys)
    }

    private var activeStoryKey: String? {
        if let key = focusedStoryKey, selection.keys.contains(key) { return key }
        return selection.keys.first
    }

    /// What the stage shows: the trains picked in their diorama, or the exhibit.
    private var content: Map3DShowcaseContent {
        if let exhibit { return .exhibit(Map3DCollectionShowcase.layout(exhibit, far: far, focus: focus)) }
        return .diorama(Map3DShowcase.layout(keys: selection.keys, cars: selection.cars, far: far), activeDiorama)
    }

    var body: some View {
        let language = DisplayLanguage.app
        ZStack {
            if ready {
                TrainShowcaseStage(content: content, cameraView: cameraView, viewRequests: viewRequests, light: light, turntable: turntable,
                                   quality: quality.drawn, cameraLink: cameraLink,
                                   onTap: controlsHidden ? { reveal() } : nil)
                    .ignoresSafeArea()
                    .accessibilityIdentifier("trainShowcase.view")
            } else {
                // Decorative loading backdrop; VoiceOver uses the dedicated reveal button below.
                Theme.background.ignoresSafeArea()
                    .onTapGesture { if controlsHidden { reveal() } }
                    .accessibilityHidden(true)
                ProgressView()
                    .controlSize(.large)
            }
            if controlsHidden {
                // Decision 434's 2026-12-03 note: no curtain over the
                // picture, which kept a finger from turning the camera
                // while the buttons were hidden. A tap on the picture (the
                // stage's own tap) or this small button in the hide
                // button's place brings them back; VoiceOver presses it.
                VStack {
                    HStack {
                        Spacer()
                        Button(action: reveal) {
                            Image(systemName: "eye")
                                .font(.headline)
                                .frame(width: 44, height: 44)
                                .glassBackground(in: Circle(), interactive: true)
                        }
                        .opacity(0.55)
                        .accessibilityLabel(Text(verbatim: language.text("Show Buttons", "顯示按鈕")))
                        .accessibilityIdentifier("trainShowcase.reveal")
                    }
                    Spacer()
                }
                .padding(CGFloat(HUDMargins.edge))
            } else {
                // Decision 1087's later note: sideways on an iPhone the
                // open story card takes the controls' place, so the top
                // bar (and its button that closes the card) stays on screen.
                let storyOpen = exhibit == nil && storyExpanded && activeStoryKey != nil
                let storyReplacesControls = storyOpen && verticalSizeClass == .compact
                VStack(spacing: 8) {
                    topBar(language)
                        .transition(.card(from: .top, reduceMotion: reduceMotion))
                    if storyOpen, let key = activeStoryKey {
                        // Taller than the room left, it scrolls rather
                        // than pushing the bars off the screen.
                        ViewThatFits(in: .vertical) {
                            storyCard(for: key, language: language)
                            ScrollView(.vertical) {
                                storyCard(for: key, language: language)
                            }
                            .scrollBounceBehavior(.basedOnSize)
                            .frame(maxWidth: 560)
                        }
                        // Before the spacer, so it scrolls only when it must.
                        .layoutPriority(1)
                        .transition(.card(from: .top, reduceMotion: reduceMotion))
                    }
                    Spacer(minLength: 0)
                    if !storyReplacesControls {
                        controls(language)
                            .transition(.card(from: .bottom, reduceMotion: reduceMotion))
                    }
                }
                .padding(CGFloat(HUDMargins.edge))
            }
        }
        // As the reference's garage: Reduce Motion turned on stops it.
        .onChange(of: reduceMotion) { _, reduce in
            if reduce { turntable = false }
        }
        .task {
            // Every train's models, made once and on the GPU; decision 608:
            // the 3D map's own (``Map3DTrainModels``), not a second copy.
            await Map3DTrainModels.shared.make()
            ready = true
        }
        .sheet(isPresented: $picking) {
            TrainShowcasePicker(selection: $selection, language: language)
                .gameSheetDetents()
        }
        .sheet(item: $photo.snapshot) { snapshot in
            Map3DSnapshotSheet(snapshot: snapshot, language: language)
        }
    }

    private func reveal() {
        controlsHidden = false
    }

    private func toggleStory() {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.24)) {
            storyExpanded.toggle()
        }
    }

    private func topBar(_ language: DisplayLanguage) -> some View {
        HStack(alignment: .center, spacing: 8) {
            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .glassBackground(in: Circle(), interactive: true)
            }
            .accessibilityLabel(Text(verbatim: language.text("Close", "關閉")))
            .accessibilityIdentifier("trainShowcase.close")
            if exhibit == nil, let key = activeStoryKey, let entry = Map3DShowcase.entry(key) {
                Button(action: toggleStory) {
                    HStack(spacing: 6) {
                        Image(systemName: activeDiorama.symbol)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: entry.name(in: language))
                                .font(.subheadline.weight(.semibold))
                                .lineLimit(1)
                            Text(verbatim: activeDiorama.name(in: language))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Image(systemName: storyExpanded ? "chevron.up" : "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 44)
                    .glassBackground(in: Capsule(), interactive: true)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: language.text("Train Story", "名車故事")))
                .accessibilityIdentifier("trainShowcase.storyBadge")
            }
            // Decision 1941: the badge is the bar's one story button.
            Spacer(minLength: 4)
            Button(action: takePhoto) {
                Image(systemName: "camera.fill")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .glassBackground(in: Circle(), interactive: true)
            }
            .accessibilityLabel(Text(verbatim: language.text("Take Photo", "拍照")))
            .accessibilityHint(Text(verbatim: exhibit?.photoHint(in: language)
                    ?? language.text("Takes a photo of the trains to save or share.", "拍下列車的照片，可以存起來或分享。")))
            .accessibilityIdentifier("trainShowcase.photo")
            Button {
                controlsHidden = true
            } label: {
                Image(systemName: "eye.slash")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .glassBackground(in: Circle(), interactive: true)
            }
            .accessibilityLabel(Text(verbatim: language.text("Hide Buttons", "隱藏按鈕")))
            .accessibilityHint(Text(verbatim: exhibit?.hideHint(in: language)
                    ?? language.text("Leaves only the trains on screen. Tap the picture to bring the buttons back.",
                                     "畫面只留下列車。點一下畫面，按鈕就回來。")))
            .accessibilityIdentifier("trainShowcase.hide")
        }
    }

    private func storyCard(for key: String, language: DisplayLanguage) -> some View {
        let story = GarageTrainStories.story(for: key)
        let entry = Map3DShowcase.entry(key)
        let focus = $focusedStoryKey
        let chips = selection.keys.compactMap { candidate in
            Map3DShowcase.entry(candidate).map { TrainStoryChip.Item(id: candidate, name: $0.name(in: language)) }
        }
        let highlights = story.highlights.map { $0.text(in: language) }
        return VStack(alignment: .leading, spacing: 8) {
            if selection.keys.count > 1 {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        // Sendable rows of their own (CRASH101): this card
                        // stands in a ViewThatFits, which SwiftUI may
                        // measure off the main thread.
                        ForEach(chips) { @Sendable chip in
                            TrainStoryChip(chip: chip, selected: chip.id == key, focus: focus)
                        }
                    }
                }
            }
            HStack(alignment: .center, spacing: 8) {
                Text(verbatim: entry?.name(in: language) ?? key)
                    .font(.headline)
                Spacer(minLength: 4)
                Text(verbatim: story.era.text(in: language))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                // The card's own close, where the eye reading it ends up.
                Button(action: toggleStory) {
                    Image(systemName: "chevron.up")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(Color.primary.opacity(0.07)))
                        .contentShape(Rectangle().inset(by: -6))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text(verbatim: language.text("Close Story", "收起介紹")))
                .accessibilityIdentifier("trainShowcase.storyClose")
            }
            Text(verbatim: story.tagline.text(in: language))
                .font(.subheadline.weight(.medium))
                .foregroundStyle(Color.accentColor)
            Text(verbatim: story.summary.text(in: language))
                .font(.footnote)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 12) {
                Label {
                    Text(verbatim: story.route.text(in: language))
                        .lineLimit(1)
                } icon: {
                    Image(systemName: "point.topleft.down.to.point.bottomright.curvepath")
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                Text(verbatim: GarageTrainStories.gaugeLabel(for: key, in: language))
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(highlights.enumerated()), id: \.offset) { @Sendable line in
                    TrainStoryHighlight(text: line.element)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: 560, alignment: .leading)
        .glassBackground(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trainShowcase.storyCard")
    }

    private func dioramaStrip(_ language: DisplayLanguage) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(GarageDiorama.Choice.allCases) { choice in
                    let selected = dioramaChoice == choice
                    Button {
                        dioramaChoice = choice
                    } label: {
                        Label {
                            Text(verbatim: choice.name(in: language))
                                .font(.caption.weight(selected ? .semibold : .regular))
                                .lineLimit(1)
                        } icon: {
                            Image(systemName: choice.symbol)
                                .font(.caption)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            Capsule().fill(selected ? Theme.primary : Color.primary.opacity(0.08))
                        )
                        .foregroundStyle(selected ? Theme.onPrimary : Color.primary)
                        // Decision 1941: drawn as before, touched over 44.
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("trainShowcase.diorama.\(choice.id)")
                }
            }
        }
        // The touch area reaches 8 points into the card's margin (12) and
        // into the space over the light picker (10), so the card is no taller.
        .padding(.vertical, -8)
        .accessibilityIdentifier("trainShowcase.dioramaStrip")
    }

    private func controls(_ language: DisplayLanguage) -> some View {
        VStack(spacing: 10) {
            if exhibit == nil {
                dioramaStrip(language)
            }
            FittingSegments(
                label: language.text("Time of Day", "時段"),
                choices: Map3DShowcase.Light.allCases.map { light in (light, light.name(in: language)) },
                selection: $light,
                identifier: "trainShowcase.light"
            )
            HStack(spacing: 8) {
                Picker(selection: $far) {
                    Text(verbatim: language.text("Near", "近景")).tag(false)
                    Text(verbatim: language.text("Far", "遠景")).tag(true)
                } label: {
                    Text(verbatim: language.text("Detail", "細節"))
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("trainShowcase.far")
                Toggle(isOn: $turntable) {
                    Label {
                        Text(verbatim: language.text("Turntable", "轉台"))
                    } icon: {
                        Image(systemName: "arrow.triangle.2.circlepath")
                    }
                }
                .toggleStyle(.button)
                .accessibilityHint(Text(verbatim: exhibit?.turntableHint(in: language)
                        ?? language.text("Turns the camera slowly round the trains.", "鏡頭慢慢繞著列車轉。")))
                .accessibilityIdentifier("trainShowcase.turntable")
            }
            HStack(spacing: 8) {
                ForEach(Map3DShowcase.View.allCases, id: \.self) { view in
                    Button {
                        cameraView = view
                        viewRequests &+= 1
                    } label: {
                        Text(verbatim: exhibit?.viewName(view, in: language) ?? view.name(in: language))
                            .font(.subheadline)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 36)
                    }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("trainShowcase.camera.\(view.rawValue)")
                }
                if exhibit == nil {
                    Button {
                        picking = true
                    } label: {
                        Label {
                            Text(verbatim: language.text("Trains", "選車"))
                        } icon: {
                            Image(systemName: "tram")
                        }
                        .font(.subheadline)
                        .lineLimit(1)
                        // As tall as the bordered buttons beside it.
                        .frame(minHeight: 50)
                    }
                    // Decision 1941: the system's prominent style is white
                    // on the dark appearance's light teal (1.85:1).
                    .buttonStyle(ThemeProminentButtonStyle())
                    .accessibilityHint(Text(verbatim: language.text("Chooses the trains shown and their cars.", "選要展示的列車與節數。")))
                    .accessibilityIdentifier("trainShowcase.pick")
                }
            }
        }
        .padding(12)
        .frame(maxWidth: 560)
        .glassBackground(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("trainShowcase.controls")
    }

    /// The picture as drawn next, with the game's name in its corner
    /// (``Map3DShowcase/photoCredit(in:)``), shared as the 3D map's photo.
    private func takePhoto() {
        guard let view = cameraLink.view else { return }
        let language = DisplayLanguage.app
        let title = exhibit?.title(in: language) ?? language.text("Train Garage", "車庫")
        let credit = Map3DShowcase.photoCredit(in: language)
        let photo = photo
        view.capture { image in
            guard let image else { return }
            photo.snapshot = Map3DSnapshot(image: Map3DPreviewScreen.credited(image, credit), title: title)
        }
    }
}

/// Decision 434: the showcase's Metal view. It takes only what to show
/// (the rows, the light) and how to look at it, so the train pack's 3D
/// preview can use it as it is. The ground and the cars are made again
/// only when the rows change; turning the camera makes nothing again.
struct TrainShowcaseStage: UIViewRepresentable {
    /// Decision 632: the trains' rows or the collection's exhibit.
    let content: Map3DShowcaseContent
    let cameraView: Map3DShowcase.View
    let viewRequests: Int
    let light: Map3DShowcase.Light
    let turntable: Bool
    let quality: Map3DQuality
    let cameraLink: Map3DCameraLink
    /// Decision 434's 2026-12-03 note: a tap on the picture, while the
    /// buttons are hidden; nil while they show.
    var onTap: (() -> Void)? = nil

    /// Where the ground goes among the Metal view's chunks.
    private static let groundKey = Map3DStreaming.Key(column: 0, row: 0)

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeUIView(context: Context) -> UIView {
        guard let view = Map3DMetalView.make(samples: quality.samplesPerPixel(device: Map3DQuality.systemDeviceTier)) else {
            let label = UILabel()
            label.text = DisplayLanguage.app.text("3D isn't available on this device.", "這台裝置無法顯示 3D。")
            label.textAlignment = .center
            label.numberOfLines = 0
            return label
        }
        context.coordinator.view = view
        context.coordinator.cameraLink = cameraLink
        cameraLink.attach(view)
        if let models = Map3DTrainModels.shared.uploaded { view.useModels(models) }
        let orbit = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.orbit(_:)))
        orbit.maximumNumberOfTouches = 1
        let move = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.move(_:)))
        move.minimumNumberOfTouches = 2
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pinch(_:)))
        // A tap, which a drag or a pinch is not.
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tap(_:)))
        for recognizer in [orbit, move, pinch, tap] as [UIGestureRecognizer] {
            recognizer.delegate = context.coordinator
            view.addGestureRecognizer(recognizer)
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        guard let view = uiView as? Map3DMetalView else { return }
        let coordinator = context.coordinator
        coordinator.onTap = onTap
        view.lighting = light.lighting
        view.quality = quality
        view.reduceMotion = context.environment.accessibilityReduceMotion
        if coordinator.shownContent != content {
            let first = coordinator.shownContent == nil
            coordinator.shownContent = content
            view.place([content.ground()], at: [Self.groundKey])
            let frame = content.frame()
            view.trains = { _, _ in frame }
            if first { show(cameraView, in: view) }
        }
        if coordinator.shownRequests != viewRequests {
            coordinator.shownRequests = viewRequests
            show(cameraView, in: view)
        }
        coordinator.turn(turntable)
    }

    /// Decision 2601 (`IOS-M4`): actively pause and release the garage's
    /// second `Map3DMetalView` (chunks, train callback, frame pacing,
    /// camera link and Metal drawables) on dismissal so no second 3D buffer
    /// set lingers after leaving the showcase.
    static func dismantleUIView(_ uiView: UIView, coordinator: Coordinator) {
        coordinator.turn(false)
        coordinator.onTap = nil
        coordinator.shownContent = nil
        coordinator.view = nil
        guard let view = uiView as? Map3DMetalView else { return }
        if coordinator.cameraLink?.view === view {
            coordinator.cameraLink?.attach(nil)
        }
        view.trains = nil
        view.remove([Self.groundKey])
        view.setFramePacing(coveredBySheet: false, hidden: true, isPaused: true, isDriving: false)
        view.isPaused = true
        view.releaseDrawables()
    }

    /// The camera of `cameraView` at once, worked out at the next frame
    /// from the view as laid out.
    private func show(_ cameraView: Map3DShowcase.View, in view: Map3DMetalView) {
        let content = content
        view.fly(reduceMotion: true) { camera in
            content.camera(cameraView, viewport: camera.viewport)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var view: Map3DMetalView?
        weak var cameraLink: Map3DCameraLink?
        var shownContent: Map3DShowcaseContent?
        var shownRequests = 0
        var onTap: (() -> Void)?
        /// The turntable, a frame at a time.
        private var turning: CADisplayLink?
        private var lastTurn: CFTimeInterval?

        func turn(_ on: Bool) {
            guard on != (turning != nil) else { return }
            if on {
                let link = CADisplayLink(target: self, selector: #selector(turnStep(_:)))
                link.add(to: .main, forMode: .common)
                turning = link
            } else {
                turning?.invalidate()
                turning = nil
                lastTurn = nil
            }
        }

        @objc private func turnStep(_ link: CADisplayLink) {
            guard let view else { return }
            let elapsed = lastTurn.map { link.timestamp - $0 } ?? 0
            lastTurn = link.timestamp
            view.camera = Map3DShowcase.turning(view.camera, seconds: min(elapsed, 0.1))
        }

        @objc func orbit(_ recognizer: UIPanGestureRecognizer) {
            guard let view else { return }
            let moved = recognizer.translation(in: view)
            view.camera = Map3DShowcase.orbited(view.camera, dx: Float(moved.x), dy: Float(moved.y))
            recognizer.setTranslation(.zero, in: view)
        }

        @objc func move(_ recognizer: UIPanGestureRecognizer) {
            guard let view else { return }
            let moved = recognizer.translation(in: view)
            view.camera = view.camera.panned(dx: Float(moved.x), dy: Float(moved.y))
            recognizer.setTranslation(.zero, in: view)
        }

        @objc func tap(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended else { return }
            onTap?()
        }

        @objc func pinch(_ recognizer: UIPinchGestureRecognizer) {
            guard let view else { return }
            view.camera = Map3DShowcase.zoomed(view.camera, by: Float(recognizer.scale))
            recognizer.scale = 1
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}

/// A train's name on the story card's row of chips, when several stand
/// together (decision 1087); a view of its own so its row is sendable.
private struct TrainStoryChip: View {
    struct Item: Identifiable, Sendable {
        let id: String
        let name: String
    }

    let chip: Item
    let selected: Bool
    let focus: Binding<String?>

    var body: some View {
        Button {
            focus.wrappedValue = chip.id
        } label: {
            Text(verbatim: chip.name)
                .font(.caption.weight(selected ? .semibold : .regular))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    Capsule().fill(selected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.07))
                )
        }
        .buttonStyle(.plain)
    }
}

/// One line of what a train is known for, on its story card.
private struct TrainStoryHighlight: View {
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            Image(systemName: "sparkle")
                .font(.caption2)
                .foregroundStyle(Color.accentColor)
                .padding(.top, 2)
            Text(verbatim: text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Decision 434: the trains to show, by kind, and the cars of those shown;
/// at most ``Map3DShowcase/mostRows`` at once.
private struct TrainShowcasePicker: View {
    @Binding var selection: Map3DShowcase.Selection
    let language: DisplayLanguage
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(selection.keys, id: \.self) { key in
                        if let entry = Map3DShowcase.entry(key) {
                            carsRow(entry)
                        }
                    }
                } header: {
                    Text(verbatim: language.text("Shown", "展示中"))
                } footer: {
                    Text(verbatim: language.text("Shows up to \(Map3DShowcase.mostRows) trains at once. To add another, take one off first.",
                                                 "一次最多展示 \(Map3DShowcase.mostRows) 列。要加別的車，先取消一列。"))
                }
                ForEach(Map3DShowcase.Category.allCases, id: \.self) { category in
                    let entries = selection.offered.filter { $0.category == category }
                    if !entries.isEmpty {
                        Section {
                            ForEach(entries) { entry in
                                pickRow(entry)
                            }
                        } header: {
                            Text(verbatim: category.name(in: language))
                        }
                    }
                }
            }
            .navigationTitle(language.text("Trains", "選車"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("Done", "完成")) { dismiss() }
                        .accessibilityIdentifier("trainShowcase.pick.done")
                }
            }
        }
    }

    private func carsRow(_ entry: Map3DShowcase.Entry) -> some View {
        let cars = selection.cars(of: entry.key)
        let label = Text(verbatim: entry.name(in: language) + language.text(" · \(cars) cars", "・\(cars) 節"))
        return Group {
            if entry.fewestCars == entry.mostCars {
                label
            } else {
                Stepper(value: Binding(get: { selection.cars(of: entry.key) }, set: { selection.setCars($0, of: entry.key) }),
                        in: entry.fewestCars...entry.mostCars) {
                    label
                }
            }
        }
        .accessibilityIdentifier("trainShowcase.cars.\(entry.key)")
    }

    private func pickRow(_ entry: Map3DShowcase.Entry) -> some View {
        let picked = selection.keys.contains(entry.key)
        return Button {
            selection.toggle(entry.key)
        } label: {
            HStack {
                Text(verbatim: entry.name(in: language))
                    .foregroundStyle(.primary)
                Spacer()
                if picked {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .disabled(!picked && selection.isFull)
        .accessibilityAddTraits(picked ? .isSelected : [])
        .accessibilityIdentifier("trainShowcase.pick.\(entry.key)")
    }
}
