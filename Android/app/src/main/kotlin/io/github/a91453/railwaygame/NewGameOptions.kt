package io.github.a91453.railwaygame

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/*
 * Decision 2534: the money rules and the deeper economy of a new game, chosen
 * before it begins. iOS's `NewGameOptions.worldRules` and `economyDepth`, kept on
 * the device and used by every new game until changed.
 *
 * Nothing here changes a world already open: the choices are given to the world
 * just made, through the same functions as the cards in the settings, before the
 * player sees it. The bundled demo keeps its own.
 */

internal data class NewGameOptions(
    val worldRules: WorldRuleModifiers = WorldRuleModifiers.STANDARD,
    val economyDepth: Boolean = false,
) {
    /** The deeper economy is a managed company's; in free play the choice waits for the next managed game. */
    fun hasEconomyDepth(managementMode: Boolean): Boolean = economyDepth && managementMode

    /**
     * Gives [world], just made, these choices, and gives it back; `null` for no
     * world, and for one GameCore refused them, which is [free]d: a game never
     * begins by other rules than the player chose.
     */
    fun begin(
        world: Long?,
        managementMode: Boolean,
        core: ContractsFreightCore = ContractsFreightBridge,
        free: (Long) -> Unit = GameCoreNative::free,
    ): Long? {
        if (world == null || world == 0L) return null
        val isDone = (worldRules == WorldRuleModifiers.STANDARD || core.setRules(world, worldRules) == ContractsFreightAnswer.DONE) &&
            (!hasEconomyDepth(managementMode) || core.setEconomyDepth(world, true) == ContractsFreightAnswer.DONE)
        if (!isDone) free(world)
        return world.takeIf { isDone }
    }

    /** The card of these choices, [preset] being what the player sees chosen. */
    fun card(preset: WorldRulePreset, managementMode: Boolean, language: AdvisorLanguage): WorldRulesCardModel =
        ContractsFreightPresenter.buildWorldRules(
            modifiers = worldRules,
            economyDepthEnabled = hasEconomyDepth(managementMode),
            isManagedMode = managementMode,
            rulesAreFixed = false,
            language = language,
        ).copy(presetTitle = preset.title(language), presetExplanation = preset.explanation(language))

    /** Under iOS's own names (`NewGameOptions.CodingKeys`). */
    fun toText(): String =
        MultiRegionJson.encode(MultiRegionJson.obj("worldRules" to worldRules.toJson(), "economyDepth" to JsonValue.Bool(economyDepth)))

    companion object {
        fun heading(language: AdvisorLanguage): String = language.pick("New Game Options", "新遊戲選項", "ニューゲームの設定")

        /** What was kept; the standard game's for none, and for a part that cannot be read. */
        fun parse(text: String?): NewGameOptions {
            val kept = MiniJson.parseObject(text) ?: return NewGameOptions()
            val rules = try {
                kept.members["worldRules"]?.let(WorldRuleModifiers::fromJson)
            } catch (_: MultiRegionDecodingException) {
                null
            }
            return NewGameOptions(rules ?: WorldRuleModifiers.STANDARD, (kept.members["economyDepth"] as? JsonValue.Bool)?.value ?: false)
        }
    }
}

/** The choices as the settings show them; [keep] writes them to the device. */
internal class NewGameOptionsEditing(kept: NewGameOptions, private val keep: (NewGameOptions) -> Unit) {
    var options by mutableStateOf(kept)
        private set

    /** [next], chosen on a card that showed [shown]; a second tap before it is drawn again changes nothing back. */
    fun choose(shown: NewGameOptions, next: NewGameOptions) {
        if (shown != options || next == options) return
        options = next
        keep(next)
    }
}
