import GameCore

/// What the settings show of the game they were opened from (decision
/// 1920). None of it changes as the clock runs, so a page drawn from it is
/// drawn again only when one of these does, not on every tick: a switch
/// drawn again while a finger is on it does not turn.
public struct SettingsGameFacts: Equatable, Sendable {
    public let language: DisplayLanguage
    /// Decision 154: how strongly holidays and events bite; `nil` for off.
    public let disruptionLevel: DisruptionLevel?
    /// Whose public holidays the game keeps, an ISO 3166 code.
    public let holidayCountry: String?
    /// Whether the events' menu only shows (``GameSession/eventsAreFixed``).
    public let eventsAreFixed: Bool
    /// Decision 258: the rules the game began with.
    public let rules: NewGameRules
    /// The city whose map pack the game is played on, if any.
    public let playingCity: OverseasMap?

    /// The facts of `session`'s game now; `grounds` are the open cities'
    /// (``GameLauncher/overseasGrounds``).
    @MainActor
    public init(of session: GameSession, grounds: [OverseasGround] = []) {
        let world = session.world
        language = session.language
        disruptionLevel = world.disruptions?.level
        holidayCountry = world.disruptions?.country
        eventsAreFixed = session.eventsAreFixed
        rules = NewGameRules(of: world)
        playingCity = session.overseasCity ?? grounds.first { $0.holds(world) }?.city
    }
}
