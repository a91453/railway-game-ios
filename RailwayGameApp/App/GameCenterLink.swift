import GameKit
import GamePresentation
import Network
import Observation
import UIKit

/// The app's link to Game Center (decision 396): signs the player in in the
/// background and sends what GamePresentation's ``GameCenterReport`` says.
/// It never blocks the start: iOS's sign-in screen is kept and shown only
/// when the player taps "Sign in to Game Center", and a player who is not
/// signed in, or declined, plays on with nothing said. What to send, and
/// when, is decided in GamePresentation; this only calls GameKit.
///
/// Decision 2557 (P1-5): confirms entries in ``GameCenterLedger`` only when
/// `GKAchievement.report` and `GKLeaderboard.submitScore` complete with
/// `error == nil`, automatically retrying unsent reports when network
/// connectivity returns or the app becomes active.
@MainActor
@Observable
final class GameCenterLink {
    /// Whether the player is signed in to Game Center.
    private(set) var isSignedIn = false
    /// Whether iOS handed a sign-in screen to show when the player asks.
    private(set) var canSignIn = false

    @ObservationIgnored private var signInScreen: UIViewController?
    @ObservationIgnored private var ledger = GameCenterLedger()
    @ObservationIgnored private var ledgerGeneration = 0
    @ObservationIgnored private var latestReport: GameCenterReport?
    @ObservationIgnored private var needsRetry = false
    @ObservationIgnored private var pathMonitor: NWPathMonitor?
    @ObservationIgnored private var activeObserver: NSObjectProtocol?
    @ObservationIgnored private weak var launcher: GameLauncher?

    /// Whether the links beside the achievements are shown.
    var isAvailable: Bool {
        isSignedIn || canSignIn
    }

    /// Starts signing in and reports `launcher`'s achievements and results
    /// from then on.
    func start(launcher: GameLauncher) {
        self.launcher = launcher
        launcher.reportToGameCenter = { [weak self] report in self?.send(report) }
        startRetryObservers()
        GKLocalPlayer.local.authenticateHandler = { @Sendable screen, _ in
            Task { @MainActor in self.authenticated(screen) }
        }
    }

    private func startRetryObservers() {
        if pathMonitor == nil {
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { [weak self] path in
                guard path.status == .satisfied else { return }
                Task { @MainActor [weak self] in self?.retryIfNeeded() }
            }
            monitor.start(queue: DispatchQueue(label: "game-center.network-path", qos: .utility))
            pathMonitor = monitor
        }
        if activeObserver == nil {
            activeObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.didBecomeActiveNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.retryIfNeeded() }
            }
        }
    }

    private func authenticated(_ screen: UIViewController?) {
        signInScreen = screen
        canSignIn = screen != nil
        let signedIn = GKLocalPlayer.local.isAuthenticated
        guard signedIn != isSignedIn else { return }
        isSignedIn = signedIn
        // A new player, or the same one again: everything once more.
        ledgerGeneration += 1
        ledger = GameCenterLedger()
        needsRetry = false
        if signedIn, let launcher { send(launcher.gameCenterReport()) }
    }

    private func send(_ report: GameCenterReport) {
        latestReport = report
        guard isSignedIn else {
            needsRetry = true
            return
        }
        let changes = ledger.beginSubmission(for: report)
        let generation = ledgerGeneration
        if !changes.achievements.isEmpty {
            let submitted = changes.achievements
            let achievements = submitted.map { id, percent in
                let achievement = GKAchievement(identifier: id)
                achievement.percentComplete = Double(percent)
                // The game says so itself, on its status line.
                achievement.showsCompletionBanner = false
                return achievement
            }
            GKAchievement.report(achievements) { [weak self] error in
                let succeeded = error == nil
                Task { @MainActor [weak self] in
                    self?.completeAchievements(submitted, generation: generation, succeeded: succeeded)
                }
            }
        }
        if let score = changes.score {
            GKLeaderboard.submitScore(
                score.days, context: score.riders, player: GKLocalPlayer.local, leaderboardIDs: [score.leaderboardID]
            ) { [weak self] error in
                let succeeded = error == nil
                Task { @MainActor [weak self] in
                    self?.completeScore(score, generation: generation, succeeded: succeeded)
                }
            }
        }
    }

    private func completeAchievements(_ submitted: [String: Int], generation: Int, succeeded: Bool) {
        guard generation == ledgerGeneration else { return }
        ledger.completeAchievements(submitted, succeeded: succeeded)
        if !succeeded { needsRetry = true }
    }

    private func completeScore(_ submitted: GameCenterScore, generation: Int, succeeded: Bool) {
        guard generation == ledgerGeneration else { return }
        ledger.completeScore(submitted, succeeded: succeeded)
        if !succeeded { needsRetry = true }
    }

    private func retryIfNeeded() {
        guard isSignedIn, needsRetry else { return }
        needsRetry = false
        let report = launcher?.gameCenterReport() ?? latestReport
        if let report { send(report) }
    }

    /// Shows iOS's sign-in screen, kept from the start.
    func signIn() {
        guard let signInScreen, signInScreen.presentingViewController == nil else { return }
        present(signInScreen)
    }

    /// Opens Game Center's leaderboards, where this week's is.
    func showLeaderboards() {
        GKAccessPoint.shared.trigger(state: .leaderboards) {}
    }

    /// Opens Game Center's achievements.
    func showAchievements() {
        GKAccessPoint.shared.trigger(state: .achievements) {}
    }

    private func present(_ screen: UIViewController) {
        let window = UIApplication.shared.connectedScenes
            .compactMap { ($0 as? UIWindowScene)?.keyWindow }
            .first
        guard var top = window?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        guard top !== screen, !top.isBeingPresented, !top.isBeingDismissed,
              top.transitionCoordinator == nil, !screen.isBeingDismissed else { return }
        top.present(screen, animated: true)
    }
}
