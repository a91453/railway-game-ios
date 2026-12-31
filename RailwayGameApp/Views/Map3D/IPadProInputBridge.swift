import GameController
import GamePresentation
import Observation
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
        var perform: @MainActor (IPadProAction) -> Void = { _ in }
        /// The pencil's double tap or squeeze, by the player's settings.
        var pencil: @MainActor (PencilPreference) -> PencilGestureResult = { _ in .none }
        /// The barrel turned so many clicks; whether anything moved.
        var roll: @MainActor (Int) -> Bool = { _ in false }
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

    let state = IPadProInputState()
    private(set) var host = Host()
    private var camera: Camera?
    private weak var view: UIView?
    private weak var keys: IPadProKeyView?
    private var canvasFeedback: UICanvasFeedbackGenerator?
    /// The pencil's touch on the map, while it is down.
    private weak var pencilTouch: UITouch?

    private var ratchet = PencilRollRatchet()
    private var rollTurn = PencilRollTurn()
    /// The next readout, a few a second at most, and when the last was.
    private var readoutTask: Task<Void, Never>?
    private var readoutAt = 0.0

    static let isOffered = UIDevice.current.userInterfaceIdiom == .pad

    func update(_ host: Host) {
        let was = self.host.mode
        self.host = host
        guard host.mode != was else { return }
        ratchet.reset()
        rollTurn.reset()
        clearReadout()
        if host.mode != .map, host.mode != .following { closePalette() }
        keys?.modeChanged()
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
        canvasFeedback = UICanvasFeedbackGenerator(view: view)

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
        keys?.claim()
        return PencilTouchRule.takes(isPencil: isPencil, isFinger: touch.type == .direct, pencilIsDown: isDown)
    }

    // MARK: Keys

    func perform(_ action: IPadProAction) {
        if action == .cancel, state.palette != nil { return closePalette() }
        host.perform(action)
    }

    func move(_ step: KeyboardCameraStep) { camera?.step(step) }

    // MARK: Hover

    @objc private func hover(_ recognizer: UIHoverGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed:
            if recognizer.state == .began {
                ratchet.reset()
                rollTurn.reset()
            }
            let tip = recognizer.location(in: view)
            state.tip = tip
            roll(to: Double(recognizer.rollAngle), at: tip)
            askForReadout()
        default:
            ratchet.reset()
            rollTurn.reset()
            clearReadout()
        }
    }

    private func roll(to angle: Double, at tip: CGPoint) {
        switch host.mode {
        case .driving, .map:
            let clicks = ratchet.clicks(at: angle)
            if clicks != 0, host.roll(clicks) { canvasFeedback?.alignmentOccurred(at: tip) }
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
            let found = host.readout(state.tip)
            readoutAt = CACurrentMediaTime()
            if state.readout != found { state.readout = found }
        }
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
        host.perform(item.action(height: host.trackHeight()))
    }

    /// The palette's tool under `point`, felt as the pencil comes onto it.
    func point(at point: CGPoint?) {
        let item = point.flatMap { state.palette?.item(at: .init(x: $0.x, y: $0.y)) }
        guard item != state.pointed else { return }
        state.pointed = item
        if item != nil, let point { canvasFeedback?.alignmentOccurred(at: point) }
    }

    private func openPalette(at tip: CGPoint) {
        guard let view else { return }
        clearReadout()
        let room = view.bounds.inset(by: view.safeAreaInsets)
        state.palette = PencilRadialPalette(
            at: .init(x: tip.x, y: tip.y),
            in: .init(minX: room.minX, minY: room.minY, maxX: room.maxX, maxY: room.maxY)
        )
        canvasFeedback?.pathCompleted(at: tip)
    }

    fileprivate func take(_ result: PencilGestureResult, at tip: CGPoint?) {
        switch result {
        case .none: break
        case .choose(let tool):
            closePalette()
            host.perform(.tool(tool))
            if let tip { canvasFeedback?.alignmentOccurred(at: tip) }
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
            if preference != .ignore, preference != .runShortcut { host.perform(.horn) }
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
    private var link: CADisplayLink?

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
        if host.mode == .off { _ = resignFirstResponder() } else { claimSoon() }
    }

    /// Once what ended (a sheet, a text field) has let go.
    @objc private func claimSoon() {
        Task { @MainActor [weak self] in self?.claim() }
    }

    func claim() {
        guard !isFirstResponder, canBecomeFirstResponder, let window, window.firstResponderInside == nil else { return }
        becomeFirstResponder()
    }

    @objc private func key(_ command: UIKeyCommand) {
        guard let index = command.propertyList as? Int, bindings.indices.contains(index) else { return }
        let binding = bindings[index]
        guard binding.action.movesView else {
            input?.perform(binding.action)
            return
        }
        held[binding] = CACurrentMediaTime()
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
        guard !held.isEmpty else { return letGoOfKeys() }
        input?.move(KeyboardCameraStep(Set(held.keys.map(\.action)), seconds: link.targetTimestamp - link.timestamp))
    }

    @objc private func letGoOfKeys() {
        held = [:]
        link?.invalidate()
        link = nil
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

    /// The key on the board, of those that move the view.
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
        case .character, .space, .escape, .tab: nil
        }
    }
}
