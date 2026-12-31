import GameCore
import GamePresentation
import SwiftUI

/// The new game's options (decision 177):
/// the rules, simple or realistic (decision 258);
/// easy, standard or expert, with the cash each starts with; how much the
/// holidays and weather disturb the traffic; whether building materials,
/// the towns beyond the map's edge and buying the map are on; a real-world
/// map's ground, real or flat (decision 198); the funds, standard or
/// unlimited (decision 200); the money rules and the deeper economy
/// (decision 2257); and the map's
/// seed, to share a map; and the game's colours (decision 1261, kept apart
/// from the game, as in the settings). The choices are kept on the device
/// (``GameLauncher/newGameOptions``) and used by every new game until
/// changed; a line at the bottom says what they change.
struct NewGameOptionsView: View {
    let launcher: GameLauncher
    @Environment(\.dismiss) private var dismiss
    @State private var seedText = ""
    /// Decision 1261: the game's colours, as in the settings; kept on the
    /// device, not in the game, and shown at once.
    @AppStorage(AppearancePreference.key) private var appearance: AppearancePreference = .standard

    private var language: DisplayLanguage { launcher.language }

    private var options: Binding<NewGameOptions> {
        Binding(get: { launcher.newGameOptions }, set: { launcher.newGameOptions = $0 })
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(selection: difficulty) {
                        ForEach(NewGameOptions.Difficulty.allCases, id: \.self) { level in
                            Text(verbatim: level.title(in: language)).tag(level)
                        }
                    } label: {
                        Text(verbatim: language.text("Difficulty", "難度"))
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("newGameOptions.difficulty")
                    LabeledContent(
                        language.text("Starting cash", "起始資金"),
                        value: launcher.newGameOptions.funds == .unlimited ? "∞" : launcher.newGameOptions.startingBalance.compactTextWithReference(in: language)
                    )
                } header: {
                    Text(verbatim: language.text("Difficulty", "難度"))
                }
                // Decision 258: simple rules unless chosen realistic.
                Section {
                    Picker(selection: options.rules) {
                        ForEach(NewGameRules.allCases, id: \.self) { rules in
                            Text(verbatim: rules.title(in: language)).tag(rules)
                        }
                    } label: {
                        Text(verbatim: language.text("Rules", "規則"))
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("newGameOptions.rules")
                } header: {
                    Text(verbatim: language.text("Rules", "規則"))
                } footer: {
                    Text(verbatim: launcher.newGameOptions.rules.explanation(in: language)
                        + " " + language.text("A game keeps its rules to the end.", "開始後不能更改。"))
                }
                // Decision 1072: optional long-term career goal; no deadline, cannot fail.
                Section {
                    Picker(selection: options.careerGoal) {
                        ForEach(NewGameOptions.CareerGoalChoice.allCases, id: \.self) { choice in
                            Text(verbatim: choice.title(in: language)).tag(choice)
                        }
                    } label: {
                        Text(verbatim: language.text("Career goal", "經營志向"))
                    }
                    .accessibilityIdentifier("newGameOptions.careerGoal")
                } header: {
                    Text(verbatim: language.text("Career goal", "經營志向"))
                } footer: {
                    Text(verbatim: launcher.newGameOptions.careerGoal.detail(in: language)
                        + " " + language.text(
                            "Optional, with no deadline and no failure. Reaching it plays the credits once and lets you keep playing.",
                            "可不選、沒有期限也不會失敗。達成時會播一次製作名單，關閉後可照常繼續玩。"
                        ))
                }
                // Decision 200: a managed game that pays for nothing.
                Section {
                    Picker(selection: options.funds) {
                        ForEach(NewGameOptions.Funds.allCases, id: \.self) { funds in
                            Text(verbatim: funds.title(in: language)).tag(funds)
                        }
                    } label: {
                        Text(verbatim: language.text("Funds", "資金"))
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("newGameOptions.funds")
                } header: {
                    Text(verbatim: language.text("Funds", "資金"))
                } footer: {
                    Text(verbatim: language.text(
                        "Unlimited: building and buying cost nothing, and fares, costs, passengers and towns follow the usual rules. Games with unlimited funds do not count for achievements.",
                        "無限：建造與購買都不扣款，票收、成本、乘客與城鎮照一般規則。資金無限的局不計成就。"
                    ))
                }
                // Decision 2257: the money rules and the deeper economy.
                WorldRulesSection(
                    language: language, modifiers: options.worldRules, economyDepth: options.economyDepth, screen: "newGameOptions"
                )
                Section {
                    Picker(selection: disruption) {
                        ForEach(NewGameOptions.Disruption.allCases, id: \.self) { level in
                            Text(verbatim: level.title(in: language)).tag(level)
                        }
                    } label: {
                        Text(verbatim: language.text("Holidays, weather and typhoons", "假日、天氣與颱風"))
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("newGameOptions.disruption")
                } header: {
                    Text(verbatim: language.text("Disruptions", "干擾事件"))
                } footer: {
                    Text(verbatim: language.text(
                        "How strongly public holidays, weather, typhoons and fuel prices change the number of passengers. The difficulty chooses this unless you do.",
                        "國定假日、天氣、颱風與油價對旅客數的影響強度。除非自己選擇，否則由難度決定。"
                    ))
                }
                Section {
                    // Decision 258: simple rules have none.
                    Toggle(language.text("Building materials", "建材供應"), isOn: toggle(\.buildingMaterials))
                        .disabled(launcher.newGameOptions.rules == .simple)
                    Toggle(language.text("Outside connections", "外部連接"), isOn: toggle(\.outsideConnections))
                    // Decision 298: real-world maps only.
                    Toggle(language.text("Transfers from real railways", "現實路網：轉乘"), isOn: toggle(\.realTransfers))
                    // Decision 1423: named for what pays for it, the
                    // game's own funds; "buy the map" read as a purchase
                    // with real money, which the game has none of.
                    Toggle(language.text("Expand the map with game funds", "用遊戲資金擴建地圖"), isOn: toggle(\.buysMap))
                } header: {
                    Text(verbatim: language.text("More rules", "其他規則"))
                } footer: {
                    Text(verbatim: language.text(
                        "Materials (realistic rules only): towns need them to grow. Outside connections: riders arrive from beyond the map's edge. Transfers (real-world maps): a station within 450 m of a real station gets riders changing from the real trains. Expanding the map with game funds applies to a blank map; real-world maps decide for themselves.",
                        "建材（只有寫實規則）：城市要有建材才能成長。外部連接：地圖邊緣外的旅客會進來。轉乘（實景地圖）：車站在真實車站 450 公尺內，會有從真實列車轉乘過來的旅客。用遊戲資金擴建地圖只適用於空白地圖，實景地圖有自己的規則。"
                    ))
                }
                Section {
                    // Decision 198: real-world maps only; a blank map is flat.
                    Picker(selection: options.ground) {
                        ForEach(NewGameOptions.Ground.allCases, id: \.self) { ground in
                            Text(verbatim: ground.title(in: language)).tag(ground)
                        }
                    } label: {
                        Text(verbatim: language.text("Terrain", "地形"))
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("newGameOptions.ground")
                } header: {
                    Text(verbatim: language.text("Terrain (real-world maps)", "地形（實景地圖）"))
                } footer: {
                    Text(verbatim: language.text(
                        "Real: track rises and falls with the hills, with tunnels and viaducts where they are steep. Flat: track is always level, with no grades or tunnels to think about. Blank maps are always flat.",
                        "真實：軌道隨山勢起伏，太陡的地方要用隧道或高架。平坦：軌道一律水平，不用考慮坡度與隧道。空白地圖一律平坦。"
                    ))
                }
                Section {
                    TextField(language.text("Random each game", "每局隨機"), text: $seedText)
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("newGameOptions.seed")
                        .onChange(of: seedText) { _, text in
                            let seed = text.isEmpty ? nil : NewGameOptions.seed(from: text)
                            if launcher.newGameOptions.seed != seed { launcher.newGameOptions.seed = seed }
                        }
                    Button(language.text("Pick a seed", "挑一個種子")) {
                        seedText = String(UInt32.random(in: .min ... .max))
                    }
                    if !seedText.isEmpty {
                        Button(language.text("Random each game", "每局隨機")) {
                            seedText = ""
                        }
                    }
                } header: {
                    Text(verbatim: language.text("Map seed", "地圖種子"))
                } footer: {
                    Text(verbatim: language.text(
                        "The same seed draws the same towns and events, so a map can be shared. Digits only, up to 10 of them.",
                        "相同的種子會產生相同的城鎮與事件，可以和朋友分享地圖。只能輸入數字，最多 10 位。"
                    ))
                }
                // Decision 1261: the same three cards as the settings.
                Section {
                    AppearanceChoiceCards(selection: $appearance, language: language, screen: "newGameOptions")
                } header: {
                    Text(verbatim: AppearancePreference.settingTitle(in: language))
                } footer: {
                    Text(verbatim: AppearancePreference.footer(in: language))
                }
                Section {
                    Text(verbatim: launcher.newGameOptions.summary(in: language))
                        .font(.footnote)
                        .accessibilityIdentifier("newGameOptions.summary")
                    // Decision 1261: the screen's one main action, in gold.
                    AlongActionButton(
                        language.text("Start New Game", "開始新遊戲"),
                        systemImage: "play.fill",
                        style: .gold,
                        expands: true
                    ) {
                        dismiss()
                        launcher.startNewGame()
                    }
                    .accessibilityIdentifier("newGameOptions.start")
                } header: {
                    Text(verbatim: language.text("What this changes", "這些設定的效果"))
                }
            }
            .navigationTitle(language.text("New Game Options", "新遊戲選項"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(language.text("Done", "完成")) { dismiss() }
                        .accessibilityIdentifier("newGameOptions.done")
                }
            }
            .onAppear {
                seedText = launcher.newGameOptions.seed.map(String.init) ?? ""
            }
        }
    }

    /// Changing the difficulty also drops a disruption level chosen apart,
    /// so the new difficulty is what the player sees.
    private var difficulty: Binding<NewGameOptions.Difficulty> {
        Binding(
            get: { launcher.newGameOptions.difficulty },
            set: {
                launcher.newGameOptions.difficulty = $0
                launcher.newGameOptions.disruptionChoice = nil
            }
        )
    }

    private var disruption: Binding<NewGameOptions.Disruption> {
        Binding(
            get: { launcher.newGameOptions.disruption },
            set: {
                let followsDifficulty = $0 == launcher.newGameOptions.difficulty.disruption
                launcher.newGameOptions.disruptionChoice = followsDifficulty ? nil : $0
            }
        )
    }

    private func toggle(_ keyPath: WritableKeyPath<NewGameOptions, Bool>) -> Binding<Bool> {
        Binding(get: { launcher.newGameOptions[keyPath: keyPath] }, set: { launcher.newGameOptions[keyPath: keyPath] = $0 })
    }
}
