import GameController
import GamePresentation
import Observation
import SwiftUI
import UIKit

/// Decision 2500: what the pencil and the pointer show over the 3D map.
/// Read only by ``IPadProInputLayer``, so moving the pencil works nothing
/// else out again.
@MainActor
@Observable
final class IPadProInputState {
    /// The round palette, while it is open.
    var palette: PencilRadialPalette?
    /// The palette's tool the pencil points at.
    var pointed: PencilRadialPalette.Item?
    /// The figures beside the tip, and where the tip is.
    var readout: HoverReadout?
    var tip: CGPoint = .zero
    /// Decision 2506: the notch a key or the barrel just moved the driven
    /// train's handle to, for a moment.
    var notch: ManualDrive.Notch?
}

/// Decision 2506: how each ``IPadProHapticCue`` feels. Tied to the map's
/// view, so the system gives it to what the player holds: an Apple Pencil
/// Pro, or the trackpad under the keyboard. Where neither can, nothing is
/// felt and nothing else changes.
@MainActor
private final class IPadProHaptics {
    /// `nil` before iOS 17.5, which has none tied to a view.
    private var canvas: UICanvasFeedbackGenerator?
    private let light: UIImpactFeedbackGenerator
    private let click: UIImpactFeedbackGenerator
    private let heavy: UIImpactFeedbackGenerator
    private let notice: UINotificationFeedbackGenerator

    init(view: UIView) {
        if #available(iOS 17.5, *) {
            canvas = UICanvasFeedbackGenerator(view: view)
            light = UIImpactFeedbackGenerator(style: .light, view: view)
            click = UIImpactFeedbackGenerator(style: .rigid, view: view)
            heavy = UIImpactFeedbackGenerator(style: .heavy, view: view)
            notice = UINotificationFeedbackGenerator(view: view)
        } else {
            light = UIImpactFeedbackGenerator(style: .light)
            click = UIImpactFeedbackGenerator(style: .rigid)
            heavy = UIImpactFeedbackGenerator(style: .heavy)
            notice = UINotificationFeedbackGenerator()
        }
    }

    func play(_ cue: IPadProHapticCue, at point: CGPoint) {
        guard #available(iOS 17.5, *) else { return playWithoutPlace(cue) }
        switch cue {
        case .trackSnap, .radialSectorChange:
            if let canvas { canvas.alignmentOccurred(at: point) } else { light.impactOccurred(at: point) }
        case .trackInvalid: notice.notificationOccurred(.warning, at: point)
        case .throttleNotch: click.impactOccurred(intensity: 0.7, at: point)
        case .emergencyBrake: heavy.impactOccurred(intensity: 1, at: point)
        case .elevationSwitch: light.impactOccurred(at: point)
        }
    }

    private func playWithoutPlace(_ cue: IPadProHapticCue) {
        switch cue {
        case .trackSnap, .radialSectorChange, .elevationSwitch: light.impactOccurred()
        case .trackInvalid: notice.notificationOccurred(.warning)
        case .throttleNotch: click.impactOccurred(intensity: 0.7)
        case .emergencyBrake: heavy.impactOccurred(intensity: 1)
        }
    }

    /// The round palette opened: its ring is closed round the tip.
    func ringOpened(at point: CGPoint) {
        guard #available(iOS 17.5, *), let canvas else { return light.impactOccurred() }
        canvas.pathCompleted(at: point)
    }
}

/// Decision 2500: an iPad's keyboard, trackpad and pencil on the 3D map's
/// Metal view: UIKit's events turned into ``IPadProAction``s and camera
/// steps. What each means is decided in GamePresentation
/// (`IPadProInputController.swift`); what it does is the screen's. On an
/// iPhone nothing is put on the view.
@MainActor
final class IPadProInput: NSObject {
    /// What the screen lends it, at each update.
    struct Host {
        var mode = IPadProInputMode.off
        var isPhotographing = false
        var language = DisplayLanguage.app
        /// Does it, and says what the hand feels.
        var perform: @MainActor (IPadProAction) -> IPadProFeedback? = { _ in nil }
        /// The pencil's double tap or squeeze, by the player's settings.
        var pencil: @MainActor (PencilPreference) -> PencilGestureResult = { _ in .none }
        /// The barrel turned so many clicks; `nil` where nothing moved.
        var roll: @MainActor (Int) -> IPadProFeedback? = { _ in nil }
        /// How long a blast of the driven train's horn lasts.
        var hornSeconds: @MainActor () -> Double = { 1 }
        /// The height new track is laid at, for the palette's layers.
        var trackHeight: @MainActor () -> Int64 = { 0 }
        /// What to say of the place under a point of the view.
        var readout: @MainActor (CGPoint) -> HoverReadout? = { _ in nil }
    }

    /// How the coordinator moves the camera for it.
    struct Camera {
        let step: @MainActor (KeyboardCameraStep) -> Void
        let zoom: @MainActor (Float) -> Void
    }

    /// Decision 2506: where the pencil drawing track is, and how far it
    /// reaches there, from one place read off the map to the next.
    final class Stroke {
        var tip = CGPoint.zero
        var reach: Int64 = 0
    }

    let state = IPadProInputState()
    let stroke = Stroke()
    private(set) var host = Host()
    private var camera: Camera?
    private weak var view: UIView?
    private weak var keys: IPadProKeyView?
    private var haptics: IPadProHaptics?
    /// The pencil's touch on the map, while it is down.
    private weak var pencilTouch: UITouch?
    /// Decision 2506: whether the last touch the map took was the pencil's:
    /// only what it draws is felt.
    private(set) var isPencilTouch = false
    /// Whether the pencil or the pointer is held over the map.
    private var isHovering = false
    /// Puts ``IPadProInputState/notch`` away.
    private var notchTask: Task<Void, Never>?
    /// Decision 2567: puts away what the mode left behind.
    private var tidyTask: Task<Void, Never>?

    private var ratchet = PencilRollRatchet()
    private var rollTurn = PencilRollTurn()
    /// The next readout, a few a second at most, and when the last was.
    private var readoutTask: Task<Void, Never>?
    private var readoutAt = 0.0

    static let isOffered = UIDevice.current.userInterfaceIdiom == .pad

    /// Decision 2567: called inside SwiftUI's own update of the map, so it
    /// neither reads nor writes ``IPadProInputState`` here, nor moves the
    /// keyboard's focus: both wait until the update is over.
    func update(_ host: Host) {
        let was = self.host.mode
        self.host = host
        guard host.mode != was else { return }
        ratchet.reset()
        rollTurn.reset()
        readoutTask?.cancel()
        readoutTask = nil
        notchTask?.cancel()
        notchTask = nil
        tidySoon()
        keys?.modeChanged()
    }

    private func tidySoon() {
        tidyTask?.cancel()
        tidyTask = Task { @MainActor [weak self] in
            guard !Task.isCancelled else { return }
            self?.tidy()
        }
    }

    /// By the mode as it is now: what was opened since, back on the map, stays.
    private func tidy() {
        if host.mode != .map { clearReadout() }
        // A notch shown since has a task of its own to put it away.
        if notchTask == nil { showNotch(nil) }
        if host.mode != .map, host.mode != .following, state.palette != nil { closePalette() }
    }

    // MARK: Putting it on the view

    func install(on view: UIView, camera: Camera) {
        self.camera = camera
        self.view = view
        guard Self.isOffered else { return }
        let keys = IPadProKeyView(input: self)
        view.addSubview(keys)
        self.keys = keys

        let pencil = UIPencilInteraction(delegate: self)
        view.addInteraction(pencil)
        haptics = IPadProHaptics(view: view)

        let hover = UIHoverGestureRecognizer(target: self, action: #selector(hover(_:)))
        hover.delegate = self
        view.addGestureRecognizer(hover)

        // Scrolls alone: a finger's drag stays the map's own recognizer's.
        for (types, action) in [(UIScrollTypeMask.continuous, #selector(scroll(_:))), (.discrete, #selector(wheel(_:)))] {
            let scroll = UIPanGestureRecognizer(target: self, action: action)
            scroll.allowedScrollTypesMask = types
            scroll.allowedTouchTypes = []
            scroll.delegate = self
            view.addGestureRecognizer(scroll)
        }

        let back = UITapGestureRecognizer(target: self, action: #selector(secondaryClick(_:)))
        back.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        back.buttonMaskRequired = .secondary
        back.delegate = self
        view.addGestureRecognizer(back)
    }

    // MARK: Fingers beside the pencil

    /// Whether the map takes `touch`: not a hand's while the pencil is down.
    func takes(_ touch: UITouch) -> Bool {
        let isPencil = touch.type == .pencil
        if isPencil { pencilTouch = touch }
        let isDown: Bool = switch pencilTouch?.phase {
        case .began?, .moved?, .stationary?: true
        default: false
        }
        // The player touches the map: its keys work from here on.
        // Decision 2567: not inside the touch's own delivery.
        keys?.claimSoon()
        let takes = PencilTouchRule.takes(isPencil: isPencil, isFinger: touch.type == .direct, pencilIsDown: isDown)
        if takes { isPencilTouch = isPencil }
        return takes
    }

    // MARK: What the hand feels

    /// At `point` of the view, or else where the tip last was.
    func feel(_ cue: IPadProHapticCue?, at point: CGPoint? = nil) {
        guard let cue else { return }
        haptics?.play(cue, at: point ?? state.tip)
    }

    private func give(_ feedback: IPadProFeedback?) {
        guard let feedback else { return }
        feel(feedback.cue)
        if let notch = feedback.notch { showNotch(notch) }
    }

    private func showNotch(_ notch: ManualDrive.Notch?) {
        notchTask?.cancel()
        notchTask = nil
        if state.notch != notch { state.notch = notch }
        guard notch != nil else { return }
        notchTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(IPadProFeedback.notchSeconds))
            guard !Task.isCancelled else { return }
            self?.showNotch(nil)
        }
    }

    // MARK: Keys

    func perform(_ action: IPadProAction) {
        if action == .cancel, state.palette != nil { return closePalette() }
        give(host.perform(action))
        if action.changesCallout { refreshReadout() }
    }

    func move(_ step: KeyboardCameraStep) {
        camera?.step(step)
        // The map went by under a tip held still.
        if isHovering { askForReadout() }
    }

    // MARK: Hover

    @objc private func hover(_ recognizer: UIHoverGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed:
            if recognizer.state == .began {
                ratchet.reset()
                rollTurn.reset()
            }
            isHovering = true
            state.tip = recognizer.location(in: view)
            roll(to: Double(recognizer.rollAngle))
            askForReadout()
        default:
            isHovering = false
            ratchet.reset()
            rollTurn.reset()
            clearReadout()
        }
    }

    private func roll(to angle: Double) {
        switch host.mode {
        case .driving, .map:
            let clicks = ratchet.clicks(at: angle)
            if clicks != 0 { give(host.roll(clicks)) }
        case .viewing where host.isPhotographing:
            let turn = rollTurn.turn(to: angle)
            guard turn != 0 else { return }
            var step = KeyboardCameraStep()
            step.turn = turn
            move(step)
        case .off, .viewing, .following:
            break
        }
    }

    /// Asks what is under the tip, at most some six times a second: a
    /// track's price is worked out on a copy of the world.
    private func askForReadout() {
        guard host.mode == .map, state.palette == nil else { return clearReadout() }
        guard readoutTask == nil else { return }
        let wait = max(0, readoutAt + 0.16 - CACurrentMediaTime())
        readoutTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(wait))
            guard let self, !Task.isCancelled else { return }
            readoutTask = nil
            readOut()
        }
    }

    private func readOut() {
        let found = host.readout(state.tip)
        readoutAt = CACurrentMediaTime()
        if state.readout != found { state.readout = found }
    }

    /// Decision 2506: at once, for a key that changed what is laid, the tip
    /// held still.
    private func refreshReadout() {
        guard isHovering, host.mode == .map, state.palette == nil else { return }
        readoutTask?.cancel()
        readoutTask = nil
        readOut()
    }

    private func clearReadout() {
        readoutTask?.cancel()
        readoutTask = nil
        if state.readout != nil { state.readout = nil }
    }

    // MARK: Scrolling

    /// Two fingers on the trackpad move the map as one on the glass does;
    /// with ⌘ or ⌥, and on a vehicle followed, they zoom.
    @objc private func scroll(_ recognizer: UIPanGestureRecognizer) {
        guard host.mode != .off else { return }
        let moved = recognizer.translation(in: view)
        recognizer.setTranslation(.zero, in: view)
        let zooms = host.mode == .following || host.mode == .driving || !recognizer.modifierFlags.isDisjoint(with: [.command, .alternate])
        if zooms { return zoom(by: moved.y) }
        var step = KeyboardCameraStep()
        step.dragX = Double(moved.x)
        step.dragY = Double(moved.y)
        move(step)
    }

    /// A mouse's wheel zooms.
    @objc private func wheel(_ recognizer: UIPanGestureRecognizer) {
        guard host.mode != .off else { return }
        let moved = recognizer.translation(in: view)
        recognizer.setTranslation(.zero, in: view)
        zoom(by: moved.y)
    }

    private func zoom(by points: CGFloat) {
        guard points != 0 else { return }
        camera?.zoom(Float(exp(Double(min(max(points, -120), 120)) * 0.004)))
    }

    @objc private func secondaryClick(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, host.mode == .map || host.mode == .following else { return }
        perform(.cancel)
    }

    // MARK: The palette

    func closePalette() {
        state.palette = nil
        state.pointed = nil
    }

    func choose(_ item: PencilRadialPalette.Item) {
        closePalette()
        perform(item.action(height: host.trackHeight()))
    }

    /// The palette's tool under `point`, felt as the pencil comes onto it.
    func point(at point: CGPoint?) {
        let item = point.flatMap { state.palette?.item(at: .init(x: $0.x, y: $0.y)) }
        guard item != state.pointed else { return }
        feel(.sector(from: state.pointed, to: item), at: point)
        state.pointed = item
    }

    private func openPalette(at tip: CGPoint) {
        guard let view else { return }
        clearReadout()
        let room = view.bounds.inset(by: view.safeAreaInsets)
        state.palette = PencilRadialPalette(
            at: .init(x: tip.x, y: tip.y),
            in: .init(minX: room.minX, minY: room.minY, maxX: room.maxX, maxY: room.maxY)
        )
        haptics?.ringOpened(at: tip)
    }

    fileprivate func take(_ result: PencilGestureResult, at tip: CGPoint?) {
        switch result {
        case .none: break
        case .choose(let tool):
            closePalette()
            perform(.tool(tool))
            if let tip { feel(.radialSectorChange, at: tip) }
        case .togglePalette:
            guard state.palette == nil else { return closePalette() }
            // Held away from the screen, the pencil has no place on it.
            let middle = view.map { CGPoint(x: $0.bounds.midX, y: $0.bounds.midY) }
            if let tip = tip ?? middle { openPalette(at: tip) }
        }
    }
}

extension IPadProInput: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}

extension IPadProInput: UIPencilInteractionDelegate {
    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveTap tap: UIPencilInteraction.Tap) {
        guard host.mode == .map || host.mode == .following else { return }
        take(host.pencil(PencilPreference(UIPencilInteraction.preferredTapAction)), at: tap.hoverPose?.location)
    }

    func pencilInteraction(_ interaction: UIPencilInteraction, didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        guard squeeze.phase == .ended else { return }
        let preference = PencilPreference(UIPencilInteraction.preferredSqueezeAction)
        switch host.mode {
        case .driving:
            if preference != .ignore, preference != .runShortcut { perform(.horn) }
        case .map, .following:
            // Squeezed over a tool of the open palette, it is chosen.
            if let item = state.pointed, state.palette != nil {
                choose(item)
            } else {
                take(host.pencil(preference), at: squeeze.hoverPose?.location)
            }
        case .off, .viewing:
            break
        }
    }
}

extension PencilPreference {
    init(_ action: UIPencilPreferredAction) {
        self = switch action {
        case .ignore: .ignore
        case .switchEraser: .switchEraser
        case .switchPrevious: .switchPrevious
        case .showColorPalette, .showInkAttributes, .showContextualPalette: .showPalette
        case .runSystemShortcut: .runShortcut
        @unknown default: .ignore
        }
    }
}

// MARK: - The keyboard

/// Decision 2500: the 3D map's first responder for a hardware keyboard: it
/// lists the mode's keys for the system (⌘ held shows them) and moves the
/// view while a key is down. It has no size, takes no touches and is no
/// element of the screen's, and never takes the keyboard from a text field.
private final class IPadProKeyView: UIView {
    private weak var input: IPadProInput?
    private var commands: [UIKeyCommand] = []
    private var bindings: [IPadProKeyBinding] = []
    /// The keys that move the view, held now, and when each last asked.
    private var held: [IPadProKeyBinding: CFTimeInterval] = [:]
    /// Decision 2506: the horn's key, tapped or held.
    private var horn = HornKey()
    private var link: CADisplayLink?
    /// Decision 2567: the one change of focus waiting, to take the keyboard
    /// or to give it back: a newer one replaces it.
    private var responderTask: Task<Void, Never>?

    init(input: IPadProInput) {
        self.input = input
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        let centre = NotificationCenter.default
        for name in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification, UIApplication.didBecomeActiveNotification] {
            centre.addObserver(self, selector: #selector(claimSoon), name: name, object: nil)
        }
        centre.addObserver(self, selector: #selector(letGoOfKeys), name: UIApplication.willResignActiveNotification, object: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var canBecomeFirstResponder: Bool { input.map { $0.host.mode != .off } ?? false }
    override var keyCommands: [UIKeyCommand]? { commands }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { letGoOfKeys() } else { claimSoon() }
    }

    override func resignFirstResponder() -> Bool {
        letGoOfKeys()
        return super.resignFirstResponder()
    }

    func modeChanged() {
        letGoOfKeys()
        guard let host = input?.host else { return }
        bindings = IPadProKeyBinding.all(in: host.mode)
        commands = bindings.enumerated().map { index, binding in
            let command = UIKeyCommand(
                title: "", action: #selector(key(_:)), input: binding.key.input,
                modifierFlags: binding.modifiers, propertyList: index,
                discoverabilityTitle: binding.action.title(in: host.language)
            )
            // Tab, the arrows and Escape are the focus engine's otherwise.
            command.wantsPriorityOverSystemBehavior = true
            command.repeatBehavior = binding.action.repeats ? .repeatable : .nonRepeatable
            return command
        }
        if host.mode == .off { resignSoon() } else { claimSoon() }
    }

    /// Once what ended (a sheet, a text field) has let go. Where the keys
    /// are off there is nothing to claim, and a resign waiting stays.
    @objc func claimSoon() {
        guard canBecomeFirstResponder else { return }
        responderTask?.cancel()
        responderTask = Task { @MainActor [weak self] in self?.claim() }
    }

    /// Decision 2567: never at once. UIKit looks for the next responder as
    /// the focus is given up and asks SwiftUI's hosting view, which updates
    /// its graph to answer: inside `updateUIView` that is the graph already
    /// being updated, and the main thread never came back. The keys
    /// themselves stop at once, with ``commands`` empty.
    private func resignSoon() {
        responderTask?.cancel()
        responderTask = Task { @MainActor [weak self] in self?.resign() }
    }

    private func resign() {
        guard !Task.isCancelled, isFirstResponder, input?.host.mode == .off else { return }
        _ = resignFirstResponder()
    }

    private func claim() {
        guard !Task.isCancelled, !isFirstResponder, canBecomeFirstResponder, let window, window.firstResponderInside == nil else { return }
        becomeFirstResponder()
    }

    @objc private func key(_ command: UIKeyCommand) {
        guard let index = command.propertyList as? Int, bindings.indices.contains(index) else { return }
        let binding = bindings[index], now = CACurrentMediaTime()
        if binding.action == .horn {
            if horn.press(at: now, every: input?.host.hornSeconds() ?? 1) { input?.perform(.horn) }
        } else if !binding.action.movesView {
            input?.perform(binding.action)
            return
        }
        held[binding] = now
        guard link == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// One frame of the keys held. A key command says when a key goes down
    /// and not when it comes up, which the keyboard itself is asked; where
    /// it cannot tell (another layout), a press moves the view a little and
    /// its repeats go on.
    @objc private func step(_ link: CADisplayLink) {
        let keyboard = GCKeyboard.coalesced?.keyboardInput, now = CACurrentMediaTime()
        held = held.filter { binding, asked in
            now - asked < 0.12 || binding.key.code.flatMap { keyboard?.button(forKeyCode: $0)?.isPressed } == true
        }
        if !held.keys.contains(where: { $0.action == .horn }) {
            horn.release()
        } else if horn.hold(at: now, every: input?.host.hornSeconds() ?? 1) {
            input?.perform(.horn)
        }
        guard !held.isEmpty else { return letGoOfKeys() }
        guard held.keys.contains(where: \.action.movesView) else { return }
        input?.move(KeyboardCameraStep(Set(held.keys.map(\.action)), seconds: link.targetTimestamp - link.timestamp))
    }

    @objc private func letGoOfKeys() {
        held = [:]
        horn.release()
        link?.invalidate()
        link = nil
        // Off the window there is no focus to take or give back.
        if window == nil {
            responderTask?.cancel()
            responderTask = nil
        }
    }
}

private extension UIView {
    /// The view inside this one that has the keyboard.
    var firstResponderInside: UIView? {
        if isFirstResponder { return self }
        for view in subviews {
            if let found = view.firstResponderInside { return found }
        }
        return nil
    }
}

private extension IPadProKeyBinding {
    var modifiers: UIKeyModifierFlags {
        var flags: UIKeyModifierFlags = []
        if command { flags.insert(.command) }
        if shift { flags.insert(.shift) }
        return flags
    }
}

private extension IPadProKeyBinding.Key {
    var input: String {
        switch self {
        case .character(let character): String(character)
        case .up: UIKeyCommand.inputUpArrow
        case .down: UIKeyCommand.inputDownArrow
        case .left: UIKeyCommand.inputLeftArrow
        case .right: UIKeyCommand.inputRightArrow
        case .space: " "
        case .escape: UIKeyCommand.inputEscape
        case .tab: "\t"
        }
    }

    /// The key on the board, of those that go on while held.
    var code: GCKeyCode? {
        switch self {
        case .character("w"): .keyW
        case .character("a"): .keyA
        case .character("s"): .keyS
        case .character("d"): .keyD
        case .character("q"): .keyQ
        case .character("e"): .keyE
        case .character("r"): .keyR
        case .character("f"): .keyF
        case .up: .upArrow
        case .down: .downArrow
        case .left: .leftArrow
        case .right: .rightArrow
        case .space: .spacebar
        case .character, .escape, .tab: nil
        }
    }
}

// MARK: - The handle's notch

/// Decision 2506: the notch a key or the pencil's barrel moved the handle
/// to, small at the foot of the view for a second, clear of the track
/// ahead and of the lever at the trailing edge, which has it for VoiceOver.
struct IPadNotchFlash: View {
    let input: IPadProInput
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let notch = input.state.notch
        VStack {
            Spacer(minLength: 0)
            if let notch {
                Text(verbatim: notch.mark)
                    .font(.title2.weight(.heavy))
                    .monospacedDigit()
                    .foregroundStyle(notch.isEmergency ? Theme.error : Theme.textPrimary)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .glassBackground(in: Capsule())
                    .transition(.pop(reduceMotion: reduceMotion))
            }
        }
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(MotionRule.pop.layout(reduceMotion: reduceMotion), value: notch != nil)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
