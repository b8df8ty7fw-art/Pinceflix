package com.pinceflix.app.ui

import android.view.KeyEvent
import androidx.activity.compose.BackHandler
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import com.pinceflix.app.data.MetaPreview
import com.pinceflix.app.store.AppState
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@Composable
fun FavoritesScreen(appState: AppState) {
    val scope = rememberCoroutineScope()
    val hPad = if (appState.isTV) 42.dp else 16.dp
    var favFilter by remember { mutableStateOf("all") }
    val allFavs = appState.favorites
    val isMovieType: (MetaPreview) -> Boolean = { m ->
        val t = m.type.trim().lowercase()
        t == "movie" || t == "movies" || t == "film"
    }
    val movieCount = remember(allFavs) { allFavs.count(isMovieType) }
    val seriesCount = remember(allFavs) { allFavs.count { !isMovieType(it) } }
    val filteredFavs = remember(allFavs, favFilter) {
        when (favFilter) {
            "movie" -> allFavs.filter(isMovieType)
            "series" -> allFavs.filterNot(isMovieType)
            else -> allFavs
        }
    }
    val filterKeys = remember { listOf("all", "movie", "series") }
    val filterRequesters = remember { filterKeys.associateWith { FocusRequester() } }
    val favGridState = rememberLazyGridState()
    val favGridRegistry = remember { TvFocusRegistry() }

    LaunchedEffect(favFilter) {
        runCatching { favGridState.scrollToItem(0) }
    }
    LaunchedEffect(appState.homeScrollToTopNonce) {
        if (appState.homeScrollToTopNonce > 0) {
            runCatching { favGridState.animateScrollToItem(0) }
        }
    }
    LaunchedEffect(appState.enterTabContentNonce) {
        if (appState.isTV && appState.enterTabContentNonce > 0 && appState.selectedTab == 1) {
            if (allFavs.isNotEmpty()) {
                runCatching { filterRequesters[favFilter]?.requestFocus() }
            }
        }
    }

    fun filterKeyMod(pos: Int): Modifier {
        if (!appState.isTV) return Modifier
        return Modifier.onPreviewKeyEvent { ev ->
            if (ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
            when (ev.key) {
                Key.DirectionDown -> {
                    if (filteredFavs.isNotEmpty()) {
                        scope.launch { focusGridItemSafely(0, favGridState, favGridRegistry, animate = false) }
                    }
                    true
                }
                Key.DirectionUp -> {
                    appState.focusTopBarNonce++
                    true
                }
                Key.DirectionLeft -> {
                    if (pos > 0) runCatching { filterRequesters[filterKeys[pos - 1]]?.requestFocus() }
                    true
                }
                Key.DirectionRight -> {
                    if (pos < filterKeys.lastIndex) runCatching { filterRequesters[filterKeys[pos + 1]]?.requestFocus() }
                    true
                }
                else -> false
            }
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF0A0A0F))
            .padding(horizontal = hPad, vertical = 18.dp)
    ) {
        Text(
            "Ma liste",
            color = Color.White,
            fontSize = if (appState.isTV) 28.sp else 22.sp,
            fontWeight = FontWeight.Black
        )
        if (allFavs.isNotEmpty()) {
            Spacer(Modifier.height(10.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                PinceflixFocusPill(
                    text = "Tout (${allFavs.size})",
                    selected = favFilter == "all",
                    onClick = { favFilter = "all" },
                    modifier = Modifier.focusRequester(filterRequesters["all"]!!).then(filterKeyMod(0)),
                    fontSize = 13.sp,
                    horizontalPadding = 14.dp,
                    verticalPadding = 7.dp
                )
                PinceflixFocusPill(
                    text = "Films ($movieCount)",
                    selected = favFilter == "movie",
                    onClick = { favFilter = "movie" },
                    modifier = Modifier.focusRequester(filterRequesters["movie"]!!).then(filterKeyMod(1)),
                    fontSize = 13.sp,
                    horizontalPadding = 14.dp,
                    verticalPadding = 7.dp
                )
                PinceflixFocusPill(
                    text = "Séries ($seriesCount)",
                    selected = favFilter == "series",
                    onClick = { favFilter = "series" },
                    modifier = Modifier.focusRequester(filterRequesters["series"]!!).then(filterKeyMod(2)),
                    fontSize = 13.sp,
                    horizontalPadding = 14.dp,
                    verticalPadding = 7.dp
                )
            }
        }
        Spacer(Modifier.height(14.dp))
        if (allFavs.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text(
                    "Votre liste est vide. Ajoutez des films ou séries avec « + Ma liste ».",
                    color = Color.White.copy(alpha = 0.65f),
                    fontSize = 15.sp
                )
            }
        } else if (filteredFavs.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text(
                    "Aucun élément dans cette catégorie de Ma liste.",
                    color = Color.White.copy(alpha = 0.65f),
                    fontSize = 15.sp
                )
            }
        } else {
            var menuItem by remember { mutableStateOf<MetaPreview?>(null) }
            val minColDp = ((if (appState.isTV) appState.posterCardSize.tvWidthDp else appState.posterCardSize.mobileWidthDp) + 6).dp
            val hSpace = if (appState.isTV) 18.dp else 12.dp
            BoxWithConstraints(modifier = Modifier.weight(1f).fillMaxWidth()) {
                val cols = ((maxWidth + hSpace) / (minColDp + hSpace)).toInt().coerceAtLeast(if (appState.isTV) 4 else 2)
                LazyVerticalGrid(
                    state = favGridState,
                    columns = GridCells.Fixed(cols),
                    modifier = Modifier.fillMaxSize(),
                    horizontalArrangement = Arrangement.spacedBy(hSpace),
                    verticalArrangement = Arrangement.spacedBy(if (appState.isTV) 20.dp else 14.dp),
                    contentPadding = PaddingValues(bottom = 48.dp)
                ) {
                    itemsIndexed(filteredFavs, key = { _, item -> item.uniqueKey }) { idx, item ->
                        val originKey = "fav::${item.uniqueKey}"
                        PosterCard(
                            item = item,
                            isTV = appState.isTV,
                            posterSize = appState.posterCardSize,
                            modifier = rememberCardRestoreFocusModifier(appState, originKey)
                                .tvGridDpad(
                                    isTV = appState.isTV,
                                    index = idx,
                                    count = filteredFavs.size,
                                    columns = cols,
                                    gridState = favGridState,
                                    registry = favGridRegistry,
                                    scope = scope,
                                    onUpFromTopRow = { runCatching { filterRequesters[favFilter]?.requestFocus() } }
                                ),
                            onClick = { appState.openDetail(item, originKey = originKey) },
                            onLongClick = { menuItem = item }
                        )
                    }
                }
            }
            menuItem?.let { target ->
                PosterCardActionDialog(appState = appState, item = target, onDismiss = { menuItem = null })
            }
        }
    }
}

/**
 * Écran de veille cinéma pur style Netflix (Android TV / Chromecast / Mobile) :
 * - Affiche UNIQUEMENT l'affiche HD plein écran et le logo officiel du film/série (zéro gros bouton affiché !)
 * - Se quitte instantanément en appuyant sur n'importe quelle touche de la télécommande ou en touchant l'écran.
 */
@Composable
fun NetflixScreensaverOverlay(
    appState: AppState,
    onDismiss: () -> Unit,
    onOpenItem: (MetaPreview) -> Unit
) {
    BackHandler { onDismiss() }

    val slides = remember(appState.recommendedForYou, appState.heroSlides, appState.homeRows) {
        val out = mutableListOf<MetaPreview>()
        val seen = HashSet<String>()
        fun add(item: MetaPreview) {
            if (!seen.add(item.uniqueKey)) return
            val img = item.background ?: item.poster ?: return
            if (!img.startsWith("http")) return
            out.add(item)
        }
        val recs = appState.recommendedForYou.shuffled()
        val latest = appState.heroSlides.map { it.item }
        val n = maxOf(recs.size, latest.size)
        for (i in 0 until n) {
            if (i < recs.size) add(recs[i])
            if (i < latest.size) add(latest[i])
            if (out.size >= 16) break
        }
        if (out.size < 8) {
            appState.homeRows.flatMap { it.items }.shuffled().forEach {
                add(it)
                if (out.size >= 16) return@forEach
            }
        }
        out.toList()
    }

    var currentIndex by remember { mutableIntStateOf(0) }
    val dismissFocus = remember { FocusRequester() }
    val interactionSource = remember { MutableInteractionSource() }

    LaunchedEffect(slides.size) {
        delay(80)
        runCatching { dismissFocus.requestFocus() }
        while (true) {
            delay(10_000L)
            if (slides.size > 1) {
                currentIndex = (currentIndex + 1) % slides.size
            }
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
            .focusRequester(dismissFocus)
            .focusable()
            .onPreviewKeyEvent { ev ->
                if (ev.nativeKeyEvent.action == KeyEvent.ACTION_DOWN) {
                    onDismiss()
                    true
                } else {
                    false
                }
            }
            .clickable(interactionSource = interactionSource, indication = null) { onDismiss() }
    ) {
        if (slides.isNotEmpty()) {
            val item = slides[currentIndex % slides.size]
            Crossfade(targetState = item, animationSpec = tween(900), label = "screensaver") { cur ->
                val bg = cur.background ?: cur.poster ?: ""
                Box(Modifier.fillMaxSize()) {
                    AsyncImage(
                        model = bg,
                        contentDescription = null,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier.fillMaxSize()
                    )
                    Box(
                        Modifier
                            .fillMaxSize()
                            .background(
                                Brush.verticalGradient(
                                    listOf(
                                        Color.Transparent,
                                        Color.Transparent,
                                        Color.Black.copy(alpha = 0.45f),
                                        Color.Black.copy(alpha = 0.88f)
                                    )
                                )
                            )
                    )
                    Box(
                        modifier = Modifier
                            .align(Alignment.BottomStart)
                            .padding(
                                horizontal = if (appState.isTV) 64.dp else 26.dp,
                                vertical = if (appState.isTV) 52.dp else 36.dp
                            )
                    ) {
                        OfficialTitleLogo(
                            item = cur,
                            apiKey = appState.effectiveTmdbApiKey,
                            maxHeight = if (appState.isTV) 170.dp else 96.dp,
                            maxWidth = if (appState.isTV) 560.dp else 300.dp,
                            fallbackFontSize = if (appState.isTV) 48.sp else 28.sp
                        )
                    }
                }
            }
        }
    }
}
