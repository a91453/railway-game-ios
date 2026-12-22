import Foundation
import GameCore

/// Decision 1833 (UI-A): Which presentation layer currently owns session-driven
/// modal cards (monthly/year-end reports, challenge and lesson results,
/// real-line and real-station offers, new-line confirmation, career goal
/// celebration, island rebuild prompt, and route hint).
///
/// Exactly one host owns session cards at any instant so a sheet on the 2D
/// root underneath the 3D full-screen cover never competes with or dismisses
/// the 3D map, and a card triggered from inside a panel opened over 3D stacks
/// cleanly above that panel instead of colliding with it on the 3D root.
public enum SheetHost: String, CaseIterable, Equatable, Hashable, Sendable {
    /// The 2D root (`ContentView`) owns session cards when the 3D map is closed.
    case flat2D
    /// The 3D full-screen map (`Map3DPreviewScreen`) owns session cards when 3D
    /// is open without an inner panel sheet covering it.
    case scene3D
    /// An inner panel sheet opened over 3D (for example Lines or Station) owns
    /// session cards so offers and confirmations present cleanly over it.
    case in3DPanel

    /// The host that matches the current stage layout when no active card locks
    /// ownership to an existing presenter.
    public static func desired(is3DOpen: Bool, hasIn3DPanel: Bool) -> SheetHost {
        guard is3DOpen else { return .flat2D }
        return hasIn3DPanel ? .in3DPanel : .scene3D
    }

    /// Resolves the single authoritative host, keeping ownership pinned to
    /// `locked` while a card is active (`hasActiveCard == true`) so rapid panel
    /// or 3D transitions cannot mount the same card twice or drop it
    /// mid-dismissal.
    public static func resolve(
        is3DOpen: Bool,
        hasIn3DPanel: Bool,
        hasActiveCard: Bool,
        locked: SheetHost?
    ) -> SheetHost {
        if hasActiveCard, let locked {
            return locked
        }
        return desired(is3DOpen: is3DOpen, hasIn3DPanel: hasIn3DPanel)
    }

    /// Which map stage renders non-blocking session overlays (the new train
    /// arrival card, bought-line opening banner, and high-speed guardrail
    /// banner): over the 3D map while it is open, otherwise over the 2D map.
    public static func overlayHost(is3DOpen: Bool) -> SheetHost {
        is3DOpen ? .scene3D : .flat2D
    }
}

/// Pure state machine tracking which ``SheetHost`` currently owns modal session
/// cards and locking ownership until the active card closes or the locked host
/// finishes dismissing.
public struct SheetHostState: Equatable, Hashable, Sendable {
    /// The single host currently allowed to present modal session cards.
    public private(set) var activeHost: SheetHost
    /// Non-nil while a session card is presented: holds ownership on the host
    /// that started presenting it until the card closes.
    public private(set) var lockedHost: SheetHost?

    public init(is3DOpen: Bool = false, hasIn3DPanel: Bool = false) {
        self.activeHost = SheetHost.desired(is3DOpen: is3DOpen, hasIn3DPanel: hasIn3DPanel)
        self.lockedHost = nil
    }

    /// Updates the active host from the latest stage flags and card activity.
    ///
    /// - While `hasActiveCard` is `true`, ownership stays pinned to the first
    ///   host that took the card (`lockedHost`) until `hasActiveCard` becomes
    ///   `false` (preventing duplicate sheets or dropped presentations when an
    ///   in-3D panel closes right after tapping Acquire / Open Line).
    /// - Once `hasActiveCard` is `false`, any lock clears and ownership moves
    ///   to `SheetHost.desired(is3DOpen:hasIn3DPanel:)`.
    @discardableResult
    public mutating func update(
        is3DOpen: Bool,
        hasIn3DPanel: Bool,
        hasActiveCard: Bool
    ) -> SheetHost {
        let nextDesired = SheetHost.desired(is3DOpen: is3DOpen, hasIn3DPanel: hasIn3DPanel)
        if hasActiveCard {
            if let lockedHost {
                activeHost = lockedHost
            } else {
                lockedHost = nextDesired
                activeHost = nextDesired
            }
        } else {
            lockedHost = nil
            activeHost = nextDesired
        }
        return activeHost
    }

    /// Releases `host` after its SwiftUI presentation finishes dismissing
    /// (`onDismiss`), so a card that is still pending (such as a real-line
    /// offer still preparing after the player closed the 3D panel) transfers
    /// cleanly to the remaining live host instead of being stranded.
    @discardableResult
    public mutating func hostDidDismiss(
        _ host: SheetHost,
        is3DOpen: Bool,
        hasIn3DPanel: Bool,
        hasActiveCard: Bool
    ) -> SheetHost {
        if lockedHost == host {
            lockedHost = nil
        }
        return update(is3DOpen: is3DOpen, hasIn3DPanel: hasIn3DPanel, hasActiveCard: hasActiveCard)
    }

    /// Returns `true` for the single host that currently owns modal session
    /// cards.
    public func ownsSheets(_ candidate: SheetHost) -> Bool {
        activeHost == candidate
    }
}

/// Priority-ordered modal session cards coordinated through ``SheetHost``.
/// Presenting at most one card at a time guarantees a single SwiftUI presenter
/// never collides two `.sheet` modifiers simultaneously.
public enum SessionCardKind: String, CaseIterable, Equatable, Hashable, Sendable, Identifiable {
    case realLineAcquisition
    case realStationOffer
    case lineConfirmation
    case lessonResult
    case scenarioEnd
    case yearEnd
    case monthEnd
    case careerGoal
    case islandRebuild

    public var id: Self { self }

    /// Chooses the single modal session card eligible to present right now, or
    /// `nil` if none should present.
    ///
    /// - Parameters:
    ///   - blocksAutoReports: `true` when an open side panel on 2D defers
    ///     auto-triggered reports (`scenarioEnd`, `yearEnd`, `monthEnd`) until
    ///     the panel closes, while still allowing player-triggered acquisition
    ///     and line-confirmation cards.
    ///   - blocksAllSheets: `true` when the active host already presents an
    ///     unrelated modal sheet or full-screen cover (such as Settings on 2D
    ///     or Camera Spots / Snapshot on 3D) or is itself dismissing.
    public static func active(
        hasRealLineCard: Bool,
        hasRealStationOffer: Bool,
        hasLineConfirmation: Bool,
        hasLessonResult: Bool,
        hasScenarioEnd: Bool,
        hasYearEnd: Bool,
        hasMonthEnd: Bool,
        hasCareerGoalCelebration: Bool,
        hasIslandRebuildList: Bool,
        blocksAutoReports: Bool,
        blocksAllSheets: Bool = false
    ) -> SessionCardKind? {
        guard !blocksAllSheets else { return nil }
        if hasRealLineCard { return .realLineAcquisition }
        if hasRealStationOffer { return .realStationOffer }
        if hasLineConfirmation { return .lineConfirmation }
        if hasLessonResult { return .lessonResult }
        if !blocksAutoReports {
            if hasScenarioEnd { return .scenarioEnd }
            if hasYearEnd { return .yearEnd }
            if hasMonthEnd { return .monthEnd }
        }
        if hasCareerGoalCelebration { return .careerGoal }
        if hasIslandRebuildList { return .islandRebuild }
        return nil
    }
}

#if DEBUG
extension GameSession {
    /// Decision 1833 (UI-A): UI test helper that populates ``monthEndReport``
    /// on the current world (including demo maps where `closeMonth` normally
    /// suppresses automatic popups) and pauses the clock, exercising the full
    /// `GameSessionSheets` presentation flow over 3D.
    public func triggerMonthEndReportForUITest() {
        let today = world.clock.now.seconds / GameTime.secondsPerDay
        let month = max(0, GameCalendar.monthIndex(ofDay: today))
        guard let report = MonthlyReport.make(month: month, in: world, baseline: news.baseline) else { return }
        lastMonthReport = report
        monthEndReport = report
        pauseForEvent()
    }
}
#endif
