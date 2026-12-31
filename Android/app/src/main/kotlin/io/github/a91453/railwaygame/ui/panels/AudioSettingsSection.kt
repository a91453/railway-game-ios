package io.github.a91453.railwaygame.ui.panels

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import io.github.a91453.railwaygame.AudioEngine
import io.github.a91453.railwaygame.LocalAudioEngine
import io.github.a91453.railwaygame.MusicSettings
import io.github.a91453.railwaygame.R
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import kotlin.math.roundToInt

/**
 * Decision 1868: the music's switch, its volume and the credit its instrument
 * samples ask for; decision 1972: the trains' sounds' switch and volume;
 * decision 2478: the interface, station and cab sound effects' switch and volume.
 * The settings' display tab shows it with one line, `AudioSettingsSection()`;
 * where no engine is provided (previews) it is empty.
 */
@Composable
fun AudioSettingsSection(engine: AudioEngine? = LocalAudioEngine.current) {
    if (engine == null) return
    val music by engine.settings.collectAsStateWithLifecycle()
    val trains by engine.trainSounds.collectAsStateWithLifecycle()
    val sfx by engine.sfxSettings.collectAsStateWithLifecycle()
    val c = AlongTheme.colors
    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Text(
            text = stringResource(R.string.audio_heading),
            color = c.textSecondary,
            style = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp),
            modifier = Modifier.semantics { heading() },
        )
        SoundCard(
            settings = music,
            title = stringResource(R.string.audio_music_title),
            subtitle = stringResource(R.string.audio_music_sub),
            volumeLabel = stringResource(R.string.audio_music_volume),
            onSwitch = engine::setMusicOn,
            onVolumeChange = engine::setVolume,
        ) {
            Text(
                text = stringResource(R.string.audio_music_credit),
                color = c.textTertiary,
                style = AlongTheme.typography.microLabel,
            )
        }
        SoundCard(
            settings = trains,
            title = stringResource(R.string.audio_trains_title),
            subtitle = stringResource(R.string.audio_trains_sub),
            volumeLabel = stringResource(R.string.audio_trains_volume),
            onSwitch = engine::setTrainSoundsOn,
            onVolumeChange = engine::setTrainVolume,
        )
        SoundCard(
            settings = sfx,
            title = stringResource(R.string.audio_sfx_title),
            subtitle = stringResource(R.string.audio_sfx_sub),
            volumeLabel = stringResource(R.string.audio_sfx_volume),
            onSwitch = engine::setSfxOn,
            onVolumeChange = engine::setSfxVolume,
        )
    }
}

/** One kind of sound: its switch, its volume and what goes under them. */
// The volume stays the engine's own, which the overload with a SliderState does not say.
@Suppress("DEPRECATION")
@Composable
private fun SoundCard(
    settings: MusicSettings,
    title: String,
    subtitle: String,
    volumeLabel: String,
    onSwitch: (Boolean) -> Unit,
    onVolumeChange: (Float) -> Unit,
    footer: @Composable () -> Unit = {},
) {
    val c = AlongTheme.colors
    val rowTitle = AlongTheme.typography.cardTitle.copy(fontSize = 12.sp)
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .background(c.surfaceInset, RoundedCornerShape(12.dp))
            .border(1.dp, c.divider, RoundedCornerShape(12.dp))
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        SoundSwitchRow(title, subtitle, settings.on, rowTitle, onSwitch)

        val safeVolume = if (settings.volume.isFinite()) settings.volume.coerceIn(0f, 1f) else 0f
        val percent = stringResource(R.string.audio_volume_percent_fmt, (safeVolume * 100).roundToInt())
        // The slider says both itself.
        Row(
            modifier = Modifier.fillMaxWidth().padding(top = 4.dp).clearAndSetSemantics {},
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(volumeLabel, Modifier.weight(1f), color = if (settings.on) c.textPrimary else c.textTertiary, style = rowTitle)
            Text(percent, color = c.textSecondary, style = AlongTheme.typography.metricValue)
        }
        Slider(
            value = safeVolume,
            onValueChange = onVolumeChange,
            enabled = settings.on,
            colors = SliderDefaults.colors(
                thumbColor = c.accentTeal,
                activeTrackColor = c.accentTeal,
                inactiveTrackColor = c.surfaceChip,
                disabledThumbColor = c.textTertiary,
                disabledActiveTrackColor = c.textTertiary,
                disabledInactiveTrackColor = c.surfaceChip,
            ),
            modifier = Modifier
                .fillMaxWidth()
                .heightIn(min = 48.dp)
                .semantics {
                    contentDescription = volumeLabel
                    stateDescription = percent
                },
        )
        footer()
    }
}

/** As the settings' other switches look, its text free to wrap at a large font. */
@Composable
private fun SoundSwitchRow(title: String, subtitle: String, on: Boolean, titleStyle: TextStyle, onChange: (Boolean) -> Unit) {
    val c = AlongTheme.colors
    val shape = RoundedCornerShape(8.dp)
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .clip(shape)
            .toggleable(value = on, role = Role.Switch, onValueChange = onChange)
            .padding(vertical = 2.dp),
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(title, color = c.textPrimary, style = titleStyle)
            Text(subtitle, color = c.textTertiary, style = AlongTheme.typography.microLabel)
        }
        Text(
            text = stringResource(if (on) R.string.toggle_on else R.string.toggle_off),
            color = if (on) c.accentTealOnTint else c.textTertiary,
            style = AlongTheme.typography.chipLabel,
            modifier = Modifier
                .background(if (on) c.accentTeal.copy(alpha = 0.20f) else c.surfaceCard, shape)
                .border(1.dp, if (on) c.accentTeal else c.divider, shape)
                .padding(horizontal = 9.dp, vertical = 5.dp),
        )
    }
}
