package io.github.a91453.railwaygame.ui.panels

import android.content.res.AssetManager
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.platform.LocalContext
import io.github.a91453.railwaygame.AdvisorLanguage
import io.github.a91453.railwaygame.NETWORK_OVERVIEW_WATER_ASSET
import io.github.a91453.railwaygame.NetworkOverviewWater
import io.github.a91453.railwaygame.NetworkRecords
import io.github.a91453.railwaygame.PostcardMapStyle
import io.github.a91453.railwaygame.PostcardPosterMap
import io.github.a91453.railwaygame.WorldRegionInfo
import io.github.a91453.railwaygame.ui.components.AlongSegmentedTabs
import io.github.a91453.railwaygame.ui.theme.AlongTheme
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

// Decision 2413: the choice between the postcard's two maps, and the map
// chosen, worked out when it is first shown.

/** "Diagram" or "Map", beside light or dark: outside the card, so not in the picture shared. */
@Composable
internal fun PostcardModeToggle(style: PostcardMapStyle, language: AdvisorLanguage, onChange: (PostcardMapStyle) -> Unit) {
    Column {
        Text(text = PostcardMapStyle.choiceTitle(language), color = AlongTheme.colors.textSecondary, style = AlongTheme.typography.chipLabel)
        AlongSegmentedTabs(
            tabs = PostcardMapStyle.entries.map { it.title(language) },
            selectedIndex = style.ordinal,
            onSelect = { onChange(PostcardMapStyle.entries[it]) },
        )
    }
}

/** [style]'s map of [records], `null` while it is worked out; the records keep it, so going away and back does not do it again. */
@Composable
internal fun rememberPostcardMap(records: NetworkRecords, style: PostcardMapStyle): PostcardPosterMap? {
    val assets = LocalContext.current.applicationContext.assets
    val worked by produceState(records.mapOrNull(style)?.let { style to it }, records, style) {
        value = records.mapOrNull(style)?.let { style to it }
        if (value == null) {
            value = style to withContext(Dispatchers.Default) {
                when (style) {
                    PostcardMapStyle.SCHEMATIC -> records.workOutPoster()
                    PostcardMapStyle.GEOGRAPHIC -> records.workOutGeographic { readWater(assets, it) }
                }
            }
        }
    }
    // Not the other map for the moment before the one chosen is there.
    return worked?.takeIf { it.first == style }?.second
}

/** The water the network overview draws, of the map [region] is on; `null` where there is none. */
private fun readWater(assets: AssetManager, region: WorldRegionInfo): NetworkOverviewWater? = try {
    assets.open(NETWORK_OVERVIEW_WATER_ASSET).bufferedReader().useLines { lines ->
        NetworkOverviewWater.at(region.anchorLongitudeE7 / 1e7, region.anchorLatitudeE7 / 1e7, lines)
    }
} catch (_: IOException) {
    null
}
