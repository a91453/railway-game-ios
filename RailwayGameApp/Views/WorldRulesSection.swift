import GameCore
import GamePresentation
import SwiftUI

/// The world's money rules and the deeper economy (decision 2257, over
/// GameCore's decisions 1800 and 1802), as the new game's options and the
/// settings both show them: a preset, the custom rules under it, and the
/// deeper economy's switch. The rules are the caller's; only whether
/// "Custom" was picked while its rules still match a preset is kept here.
struct WorldRulesSection: View {
    let language: DisplayLanguage
    let modifiers: Binding<WorldRuleModifiers>
    let economyDepth: Binding<Bool>
    /// The screen's name in the identifiers: "newGameOptions" or "settings".
    let screen: String
    /// Why nothing here can be changed; `nil` where it can.
    var fixedText: String?
    /// Why the deeper economy cannot be turned on; `nil` where it can.
    var depthUnavailableText: String?
    /// Whether turning the deeper economy off asks first.
    var confirmsTurningOff = false

    @State private var picksCustom = false
    @State private var isConfirmingTurningOff = false

    private var preset: WorldRulePreset {
        picksCustom ? .custom : WorldRulePreset(of: modifiers.wrappedValue)
    }

    var body: some View {
        rulesSection
        depthSection
    }

    private var rulesSection: some View {
        let rules = modifiers.wrappedValue
        let preset = preset
        return Section {
            // Decision 184, later: menus the ticks leave alone.
            TickStable(StableKey(preset, rules, language)) {
                Picker(selection: presetBinding) {
                    ForEach(WorldRulePreset.allCases, id: \.self) { choice in
                        Text(verbatim: choice.title(in: language)).tag(choice)
                    }
                } label: {
                    Text(verbatim: language.text("Money rules", "收支規則"))
                }
                .accessibilityIdentifier("\(screen).worldRules")
            }
            .disabled(fixedText != nil)
            if preset == .custom {
                TickStable(StableKey(rules, language)) {
                    customRules(rules)
                }
                .disabled(fixedText != nil)
            }
        } header: {
            Text(verbatim: language.text("Money rules", "收支規則"))
        } footer: {
            Text(verbatim: footer(preset, eased: rules.easesTheGame))
        }
    }

    @ViewBuilder
    private func customRules(_ rules: WorldRuleModifiers) -> some View {
        Toggle(isOn: modifiers.noCosts) {
            Text(verbatim: language.text("Everything is free", "全部免費"))
        }
        .accessibilityIdentifier("\(screen).worldRules.noCosts")
        sharePicker(
            language.text("Income", "收入"), modifiers.revenueMultiplierPermille,
            steps: WorldRuleSteps.revenue, isCost: false, identifier: "revenue"
        )
        // Nothing costs anything there, so there is no price to set.
        if !rules.noCosts {
            sharePicker(
                language.text("Building and buying", "建造與購買"), modifiers.constructionCostMultiplierPermille,
                steps: WorldRuleSteps.costs, isCost: true, identifier: "construction"
            )
            sharePicker(
                language.text("Running and upkeep", "營運與維護"), modifiers.maintenanceCostMultiplierPermille,
                steps: WorldRuleSteps.costs, isCost: true, identifier: "maintenance"
            )
            Toggle(isOn: modifiers.refundsMisbuilds) {
                Text(verbatim: language.text("Refund for building by mistake", "誤建退費"))
            }
            .accessibilityIdentifier("\(screen).worldRules.refund")
            if rules.refundsMisbuilds {
                Picker(selection: modifiers.misbuildRefundWindowSeconds) {
                    ForEach(WorldRuleSteps.offering(WorldRuleSteps.windows, and: rules.misbuildRefundWindowSeconds), id: \.self) { seconds in
                        Text(verbatim: WorldRuleSteps.windowText(seconds, in: language)).tag(seconds)
                    }
                } label: {
                    Text(verbatim: language.text("Refund within (game time)", "退費期限（遊戲時間）"))
                }
                .accessibilityIdentifier("\(screen).worldRules.refundWindow")
            }
        }
    }

    private func sharePicker(_ title: String, _ value: Binding<Int>, steps: [Int], isCost: Bool, identifier: String) -> some View {
        Picker(selection: value) {
            ForEach(WorldRuleSteps.offering(steps, and: value.wrappedValue), id: \.self) { permille in
                Text(verbatim: WorldRuleSteps.shareText(permille, isCost: isCost, in: language)).tag(permille)
            }
        } label: {
            Text(verbatim: title)
        }
        .accessibilityIdentifier("\(screen).worldRules.\(identifier)")
    }

    private var depthSection: some View {
        let isOn = economyDepth.wrappedValue
        return Section {
            Toggle(isOn: Binding(
                get: { isOn },
                set: { turnsOn in
                    if !turnsOn, confirmsTurningOff {
                        isConfirmingTurningOff = true
                    } else {
                        economyDepth.wrappedValue = turnsOn
                    }
                }
            )) {
                Text(verbatim: EconomyDepthText.title(in: language))
            }
            .disabled(fixedText != nil || (depthUnavailableText != nil && !isOn))
            .accessibilityIdentifier("\(screen).economyDepth")
            .confirmationDialog(
                Text(verbatim: EconomyDepthText.turnOffWarning(in: language)),
                isPresented: $isConfirmingTurningOff,
                titleVisibility: .visible
            ) {
                Button(role: .destructive) {
                    economyDepth.wrappedValue = false
                } label: {
                    Text(verbatim: language.text("Turn off", "關閉"))
                }
            }
        } header: {
            Text(verbatim: EconomyDepthText.title(in: language))
        } footer: {
            Text(verbatim: depthUnavailableText ?? EconomyDepthText.explanation(in: language))
        }
    }

    private func footer(_ preset: WorldRulePreset, eased: Bool) -> String {
        if let fixedText { return fixedText }
        return preset.explanation(in: language) + (eased ? "\n" + GameEconomy.easedRulesUncountedText(in: language) : "")
    }

    /// Picking a preset sets its rules; picking "Custom" keeps those there
    /// are, to change from.
    private var presetBinding: Binding<WorldRulePreset> {
        Binding(
            get: { preset },
            set: { choice in
                picksCustom = choice == .custom
                if let chosen = choice.modifiers { modifiers.wrappedValue = chosen }
            }
        )
    }
}

extension WorldRulesSection {
    /// The game being played, in the settings.
    init(session: GameSession) {
        self.init(
            language: session.language,
            modifiers: Binding(get: { session.world.ruleModifiers }, set: { session.setWorldRules($0) }),
            economyDepth: Binding(get: { session.world.economyDepth }, set: { session.setEconomyDepth($0) }),
            screen: "settings",
            fixedText: session.worldRulesAreFixed ? session.worldRulesFixedText : nil,
            depthUnavailableText: session.world.accounts.mode == .management ? nil : EconomyDepthText.managedOnly(in: session.language),
            confirmsTurningOff: session.economyDepthHoldsSomething
        )
    }
}
