import GameCore
import GamePresentation
import SwiftUI

/// The achievements (decision 181): each with what it asks, how to get it
/// (the reference's `how`), the day it was unlocked, and, from a game, how
/// far the game is towards it. Opened from the start screen and from the
/// company rank in a free game. From the start screen and the game menu
/// it also opens the passport of station stamps (decision 348).
struct AchievementsView: View {
    let language: DisplayLanguage
    let records: AchievementRecords
    /// The game's facts, for the progress; `nil` on the start screen.
    var facts: AchievementFacts?
    /// Why the game counts none (decision 200), above the list.
    var note: String? = nil
    /// The station stamps (decision 348), for the passport's link; `nil`
    /// where the list is shown without it.
    var stamps: StationStampRecords? = nil
    var railways: RealRailways? = nil
    /// The counties, for the passport's list by county (decision 353).
    var placeNames: PlaceNames? = nil
    /// The active game world (decision 1098), for live exploration mission progress in the passport.
    var world: GameWorld? = nil
    /// Decision 396: the links to Game Center, when the player is signed
    /// in or can sign in.
    @Environment(GameCenterLink.self) private var gameCenter: GameCenterLink?

    var body: some View {
        List {
            if let gameCenter, gameCenter.isAvailable {
                gameCenterSection(gameCenter)
            }
            if let stamps {
                Section {
                    NavigationLink {
                        StationStampPassportView(language: language, records: stamps, railways: railways, placeNames: placeNames, world: world)
                    } label: {
                        Label {
                            Text(verbatim: StationStampPassport.summary(count: stamps.count, total: nil, in: language))
                        } icon: {
                            Image(systemName: "seal")
                        }
                    }
                    .accessibilityIdentifier("achievements.stamps")
                }
            }
            if let note {
                Section {
                    Label {
                        Text(verbatim: note)
                    } icon: {
                        Image(systemName: "infinity")
                    }
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .accessibilityIdentifier("achievements.note")
                }
            }
            Section {
                // Decision 174 and 180: in a game without attractions or
                // trains priced by type, their marks are not listed.
                ForEach(Achievement.all.filter { $0.isListed(for: facts) }) { achievement in
                    row(achievement)
                }
            } footer: {
                Text(verbatim: language.text(
                    "Checked every midnight in your own games; the demos do not count. Kept on this device.",
                    "每天午夜在你自己的遊戲裡檢查，示範地圖不算。記錄在這台裝置上。"
                ))
            }
        }
        .navigationTitle(Text(verbatim: language.text(
            "Achievements \(records.count)/\(Achievement.all.count)", "成就 \(records.count)/\(Achievement.all.count)"
        )))
        .navigationBarTitleDisplayMode(.inline)
    }

    private func gameCenterSection(_ gameCenter: GameCenterLink) -> some View {
        Section {
            if gameCenter.isSignedIn {
                Button {
                    gameCenter.showLeaderboards()
                } label: {
                    Label {
                        Text(verbatim: GameCenterText.leaderboard(in: language))
                    } icon: {
                        Image(systemName: "list.number")
                    }
                }
                .accessibilityIdentifier("achievements.gameCenterLeaderboard")
                Button {
                    gameCenter.showAchievements()
                } label: {
                    Label {
                        Text(verbatim: GameCenterText.achievements(in: language))
                    } icon: {
                        Image(systemName: "gamecontroller.fill")
                    }
                }
                .accessibilityIdentifier("achievements.gameCenterAchievements")
            } else {
                Button {
                    gameCenter.signIn()
                } label: {
                    Label {
                        Text(verbatim: GameCenterText.signIn(in: language))
                    } icon: {
                        Image(systemName: "person.crop.circle")
                    }
                }
                .accessibilityIdentifier("achievements.gameCenterSignIn")
            }
        } header: {
            Text(verbatim: "Game Center")
        } footer: {
            Text(verbatim: GameCenterText.footer(in: language))
        }
    }

    private func row(_ achievement: Achievement) -> some View {
        let date = records.unlocked[achievement.id]
        return HStack(alignment: .top, spacing: 12) {
            // Decision 396: the same badge as its Game Center achievement.
            Image(decorative: achievement.imageName)
                .resizable()
                .frame(width: 32, height: 32)
                .opacity(date == nil ? 0.5 : 1)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(verbatim: achievement.title(in: language))
                        .fontWeight(.semibold)
                    Spacer()
                    if let date {
                        Text(date, format: .dateTime.year().month().day())
                            .font(.caption)
                            .foregroundStyle(Theme.success)
                    }
                }
                Text(verbatim: achievement.detail(in: language))
                    .font(.footnote)
                if date == nil, let facts, let progress = achievement.progress(of: facts),
                   let text = achievement.progressText(of: facts) {
                    ProgressView(value: Double(progress.now), total: Double(progress.need))
                        .tint(Theme.primary)
                    Text(verbatim: text)
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(Theme.textSecondary)
                }
                Text(verbatim: achievement.how(in: language))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("achievement.\(achievement.id)")
    }
}

/// The achievements from the game menu's first level (decision 226,
/// later): the list with a Done button, why a game with unlimited funds
/// counts none (decision 200), and the game's progress measured once a
/// day rather than on every tick.
struct AchievementsSheet: View {
    let session: GameSession
    let records: AchievementRecords
    var stamps: StationStampRecords? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var facts: AchievementFacts?

    var body: some View {
        let today = session.world.clock.now.seconds / GameTime.secondsPerDay
        NavigationStack {
            AchievementsView(
                language: session.language, records: records, facts: facts,
                note: GameMenuLayout.achievementsNote(unlimitedFunds: session.world.economy.unlimitedFunds, easedRules: session.world.ruleModifiers.easesTheGame, wholeTaiwan: session.world.isWholeTaiwan, wholeMap: session.world.wholeMapOpen, in: session.language),
                stamps: stamps, railways: session.railways, placeNames: session.placeNames, world: session.world
            )
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button {
                            dismiss()
                        } label: {
                            Text(verbatim: session.language.text("Done", "完成"))
                        }
                        .accessibilityIdentifier("achievements.done")
                    }
                }
        }
        .task(id: today) {
            facts = AchievementFacts(world: session.world)
        }
    }
}
