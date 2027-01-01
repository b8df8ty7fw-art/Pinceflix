package com.pirateflix.app.ui

import android.accessibilityservice.AccessibilityServiceInfo
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.media.MediaPlayer
import android.speech.RecognizerIntent
import android.speech.tts.TextToSpeech
import android.view.accessibility.AccessibilityManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.ui.window.Dialog
import com.pirateflix.app.data.CinephileAlternative
import com.pirateflix.app.data.CinephileAssistant
import com.pirateflix.app.data.CinephileQueryContext
import com.pirateflix.app.data.EdgeNeuralTtsClient
import java.io.File
import java.util.Locale
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.withContext
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.MarqueeAnimationMode
import androidx.compose.foundation.background
import androidx.compose.foundation.basicMarquee
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items as lazyItems
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import coil.compose.AsyncImage
import coil.request.ImageRequest
import coil.size.Precision
import com.pirateflix.app.data.CastMember
import com.pirateflix.app.data.ContentRating
import com.pirateflix.app.data.MetaPreview
import com.pirateflix.app.data.PosterCardSize
import com.pirateflix.app.data.StremioClient
import com.pirateflix.app.store.AppState
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@Composable
fun OfficialTitleLogo(
    item: MetaPreview,
    apiKey: String?,
    maxHeight: androidx.compose.ui.unit.Dp,
    maxWidth: androidx.compose.ui.unit.Dp,
    fallbackFontSize: androidx.compose.ui.unit.TextUnit,
    alignment: Alignment = Alignment.CenterStart
) {
    var resolvedUrl by remember(item.uniqueKey, item.logo) { mutableStateOf(item.logo) }
    var failed by remember(item.uniqueKey, resolvedUrl) { mutableStateOf(false) }

    LaunchedEffect(item.uniqueKey, apiKey) {
        if (resolvedUrl.isNullOrBlank()) {
            val fetched = StremioClient.fetchOfficialLogo(item, apiKey)
            if (!fetched.isNullOrBlank()) {
                resolvedUrl = fetched
                failed = false
            }
        }
    }

    if (!resolvedUrl.isNullOrBlank() && !failed) {
        AsyncImage(
            model = resolvedUrl,
            contentDescription = item.name,
            contentScale = ContentScale.Fit,
            alignment = alignment,
            onError = { failed = true },
            modifier = Modifier
                .heightIn(max = maxHeight)
                .widthIn(max = maxWidth)
        )
    } else {
        Text(
            item.name,
            color = Color.White,
            fontSize = fallbackFontSize,
            fontWeight = FontWeight.Black,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis
        )
    }
}

@Composable
fun rememberCardRestoreFocusModifier(appState: AppState, originKey: String): Modifier {
    val req = remember(originKey) { FocusRequester() }
    val shouldRestore = appState.isTV &&
        appState.restoreFocusNonce > 0 &&
        appState.lastOpenedOriginKey == originKey
    if (shouldRestore) {
        LaunchedEffect(appState.restoreFocusNonce) {
            val noOverlay = appState.activeDetailPreview == null &&
                appState.activePlayback == null &&
                appState.activePerson == null &&
                appState.activeCollectionRow == null &&
                !appState.showProfilePicker
            if (noOverlay && appState.lastOpenedOriginKey == originKey) {
                delay(65)
                runCatching { req.requestFocus() }
            }
        }
    }
    return Modifier.focusRequester(req)
}

val LocalPirateFlixAppState = staticCompositionLocalOf<AppState?> { null }

private data class PosterMenuOrigin(
    val item: MetaPreview,
    val rowKey: String,
    val itemIdx: Int,
    val rowOrderIdx: Int
)

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun PosterCard(
    item: MetaPreview,
    isTV: Boolean,
    posterSize: PosterCardSize = PosterCardSize.STANDARD,
    progress: Double? = null,
    subtitleNote: String? = null,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
    onLongClick: (() -> Unit)? = null
) {
    val context = LocalContext.current
    val density = LocalDensity.current
    val appState = LocalPirateFlixAppState.current
    val isWatched = appState?.isMediaWatched(item) == true
    val itemRating = appState?.ratingOf(item)
    val interactionSource = remember { MutableInteractionSource() }
    var focused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(
        targetValue = if (focused) 1.045f else 1.0f,
        animationSpec = tween(durationMillis = 115, easing = FastOutSlowInEasing),
        label = "posterFocusScale"
    )
    val baseW = if (isTV) posterSize.tvWidthDp else posterSize.mobileWidthDp
    val w = baseW.dp
    val h = (baseW * 3 / 2).dp
    val posterUrl = item.poster ?: item.background
    val wPx = remember(baseW, density) { with(density) { (baseW.dp.toPx() * 1.15f).toInt().coerceIn(140, 460) } }
    val hPx = remember(wPx) { (wPx * 3) / 2 }
    val imageRequest = remember(posterUrl, wPx, hPx) {
        if (posterUrl.isNullOrBlank()) null
        else ImageRequest.Builder(context)
            .data(posterUrl)
            .size(wPx, hPx)
            .precision(Precision.INEXACT)
            .allowHardware(true)
            .crossfade(false)
            .build()
    }
    val effectiveNote = remember(subtitleNote, item.releaseInfo) {
        subtitleNote?.takeIf { it.isNotBlank() } ?: StremioClient.formatFrenchDate(item.releaseInfo)
    }

    Column(
        modifier = modifier
            .zIndex(if (focused) 10f else 0f)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .width(w)
            .onFocusChanged { focused = it.isFocused || it.hasFocus }
            .onDpadLongPress(onLongClick)
            .combinedClickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = onClick,
                onLongClick = onLongClick
            )
            .clearAndSetSemantics {
                contentDescription = buildString {
                    append(item.name)
                    if (isWatched) append(", Déjà vu")
                    if (itemRating == ContentRating.LIKED) append(", Aimé")
                    if (itemRating == ContentRating.DISLIKED) append(", Pas aimé")
                    if (!subtitleNote.isNullOrBlank()) append(", $subtitleNote")
                    if (!item.imdbRating.isNullOrBlank()) append(", Note ${item.imdbRating}")
                }
            }
    ) {
        Box(
            modifier = Modifier
                .width(w)
                .height(h)
                .clip(RoundedCornerShape(12.dp))
                .background(Color(0xFF1A1A22))
                .border(
                    width = if (focused) 3.5.dp else 0.dp,
                    color = if (focused) Color.White else Color.Transparent,
                    shape = RoundedCornerShape(12.dp)
                )
        ) {
            if (imageRequest != null) {
                AsyncImage(
                    model = imageRequest,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize()
                )
            }
            if (!item.imdbRating.isNullOrBlank()) {
                Text(
                    "★ ${item.imdbRating}",
                    color = Color(0xFFFACC15),
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(6.dp)
                        .clip(RoundedCornerShape(4.dp))
                        .background(Color.Black.copy(alpha = 0.78f))
                        .padding(horizontal = 5.dp, vertical = 2.dp)
                )
            }
            if (isWatched || itemRating != null) {
                Row(
                    horizontalArrangement = Arrangement.spacedBy(4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .align(Alignment.TopEnd)
                        .padding(6.dp)
                ) {
                    if (itemRating == ContentRating.LIKED) {
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .size(if (isTV) 24.dp else 21.dp)
                                .clip(CircleShape)
                                .background(Color(0xE815803D))
                                .border(1.dp, Color.White.copy(alpha = 0.75f), CircleShape)
                        ) {
                            Icon(
                                Icons.Default.ThumbUp,
                                contentDescription = null,
                                tint = Color.White,
                                modifier = Modifier.size(if (isTV) 13.dp else 11.dp)
                            )
                        }
                    } else if (itemRating == ContentRating.DISLIKED) {
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .size(if (isTV) 24.dp else 21.dp)
                                .clip(CircleShape)
                                .background(Color(0xE8B91C1C))
                                .border(1.dp, Color.White.copy(alpha = 0.75f), CircleShape)
                        ) {
                            Icon(
                                Icons.Default.ThumbDown,
                                contentDescription = null,
                                tint = Color.White,
                                modifier = Modifier.size(if (isTV) 13.dp else 11.dp)
                            )
                        }
                    }
                    if (isWatched) {
                        Box(
                            contentAlignment = Alignment.Center,
                            modifier = Modifier
                                .size(if (isTV) 24.dp else 21.dp)
                                .clip(CircleShape)
                                .background(Color(0xF216A34A))
                                .border(1.2.dp, Color.White.copy(alpha = 0.92f), CircleShape)
                        ) {
                            Icon(
                                Icons.Default.Check,
                                contentDescription = null,
                                tint = Color.White,
                                modifier = Modifier.size(if (isTV) 15.dp else 13.dp)
                            )
                        }
                    }
                }
            }
            if (progress != null && progress > 0.0) {
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomStart)
                        .fillMaxWidth()
                        .height(5.dp)
                        .background(Color.White.copy(alpha = 0.25f))
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxHeight()
                            .fillMaxWidth(progress.coerceIn(0.05, 1.0).toFloat())
                            .background(PirateFlixAccent)
                    )
                }
            }
        }
        Spacer(Modifier.height(6.dp))
        // Sur TV : marquee actif UNIQUEMENT sur l'affiche focusée (zéro surcharge CPU/layout pendant le défilement rapide !)
        val titleModifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(8.dp))
            .background(if (focused) Color.White else Color.Transparent)
            .padding(horizontal = if (focused) 8.dp else 0.dp, vertical = if (focused) 3.dp else 0.dp)
            .then(
                if (focused || (!isTV && item.name.length > 18)) {
                    Modifier.basicMarquee(
                        iterations = Int.MAX_VALUE,
                        animationMode = MarqueeAnimationMode.Immediately,
                        initialDelayMillis = if (focused) 1050 else 1500,
                        repeatDelayMillis = 1500,
                        velocity = 28.dp
                    )
                } else {
                    Modifier
                }
            )
        Text(
            item.name,
            color = if (focused) Color.Black else Color.White,
            fontSize = if (isTV) 14.sp else 12.sp,
            fontWeight = FontWeight.Bold,
            maxLines = 1,
            softWrap = false,
            overflow = TextOverflow.Ellipsis,
            modifier = titleModifier
        )
        if (!effectiveNote.isNullOrBlank()) {
            Text(
                effectiveNote,
                color = Color.White.copy(alpha = 0.62f),
                fontSize = 11.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
fun HomeScreen(appState: AppState) {
    val context = LocalContext.current
    var heroIdx by remember { mutableIntStateOf(0) }
    var heroManualResetNonce by remember { mutableIntStateOf(0) }
    val scope = rememberCoroutineScope()

    val isTalkBackActive = remember {
        val am = context.getSystemService(Context.ACCESSIBILITY_SERVICE) as? AccessibilityManager
        am != null && am.isEnabled && (am.isTouchExplorationEnabled || am.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_SPOKEN).isNotEmpty())
    }

    LaunchedEffect(appState.activeProfileId) {
        heroIdx = 0
        if (appState.homeRows.isEmpty() && appState.activeProfile != null) {
            appState.refreshHome()
        }
    }

    // Pause la rotation automatique du Hero quand TalkBack est actif, ou quand un overlay/lecteur est ouvert (zéro micro-saccade !)
    LaunchedEffect(appState.heroSlides.size, isTalkBackActive, heroManualResetNonce) {
        if (appState.heroSlides.size > 1 && !isTalkBackActive) {
            while (true) {
                delay(6500)
                if (appState.activeDetailPreview == null && appState.activePlayback == null && !appState.showProfilePicker && !appState.showIntroNow) {
                    heroIdx = (heroIdx + 1) % appState.heroSlides.size
                }
            }
        }
    }

    if (appState.isLoadingHome && appState.homeRows.isEmpty()) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                CircularProgressIndicator(color = PirateFlixAccent)
                Spacer(Modifier.height(12.dp))
                Text("Chargement des catalogues...", color = Color.White.copy(alpha = 0.8f))
            }
        }
        return
    }

    if (appState.errorMessage != null && appState.homeRows.isEmpty()) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.padding(24.dp)) {
                Text("Erreur : ${appState.errorMessage}", color = Color.White)
                Spacer(Modifier.height(12.dp))
                PirateFlixFocusButton(
                    text = "Réessayer",
                    primary = true,
                    onClick = { scope.launch { appState.refreshHome() } }
                )
            }
        }
        return
    }

    val hPad = if (appState.isTV) 42.dp else 16.dp
    var posterMenuTarget by remember { mutableStateOf<PosterMenuOrigin?>(null) }
    val listState = rememberLazyListState()
    val bannerUpdateFocus = remember { FocusRequester() }
    val heroPlayFocus = remember { FocusRequester() }
    val heroFavFocus = remember { FocusRequester() }
    var heroPlayFocused by remember { mutableStateOf(false) }
    var heroFavFocused by remember { mutableStateOf(false) }
    val heroHasFocus = heroPlayFocused || heroFavFocused
    val rowStates = remember { mutableMapOf<String, LazyListState>() }
    val rowRegistries = remember { mutableMapOf<String, TvFocusRegistry>() }
    val rowLastFocusedIdx = remember { mutableMapOf<String, Int>() }
    val rowItemCounts = remember { mutableMapOf<String, Int>() }
    fun rowListStateFor(key: String): LazyListState = rowStates.getOrPut(key) { LazyListState() }
    fun rowRegistryFor(key: String): TvFocusRegistry = rowRegistries.getOrPut(key) { TvFocusRegistry() }

    val availVer = appState.availableUpdateVersion
    val hasBanner = availVer != null && !appState.updateDismissedForSession
    val hasHero = appState.heroSlides.isNotEmpty()
    val cw = appState.continueWatchingItems
    val top10M = remember(appState.top10FranceMovies, appState.contentRatings) {
        appState.top10FranceMovies.filterNot { appState.isDisliked(it) }.take(10)
    }
    val top10S = remember(appState.top10FranceSeries, appState.contentRatings) {
        appState.top10FranceSeries.filterNot { appState.isDisliked(it) }.take(10)
    }
    val recMovies = remember(appState.recommendedMoviesForYou, appState.contentRatings) {
        appState.recommendedMoviesForYou.filterNot { appState.isDisliked(it) }
    }
    val recSeries = remember(appState.recommendedSeriesForYou, appState.contentRatings) {
        appState.recommendedSeriesForYou.filterNot { appState.isDisliked(it) }
    }
    val bwList = remember(appState.becauseYouWatchedItems, appState.becauseYouWatchedTitle, appState.contentRatings) {
        if (appState.becauseYouWatchedTitle.isNullOrBlank()) emptyList()
        else appState.becauseYouWatchedItems.filterNot { appState.isDisliked(it) }
    }
    val visibleHomeRows = remember(appState.homeRows, appState.contentRatings) {
        appState.homeRows.mapNotNull { r ->
            val v = r.items.filterNot { appState.isDisliked(it) }
            if (v.isNotEmpty()) r to v else null
        }
    }
    val orderedRowKeys = remember(
        hasBanner, hasHero, cw.size, top10M.size, top10S.size,
        recMovies.size, recSeries.size, bwList.size, visibleHomeRows
    ) {
        buildList {
            if (hasBanner) add("banner")
            if (hasHero) add("hero")
            if (cw.isNotEmpty()) add("cw")
            if (top10M.isNotEmpty()) add("top10_m")
            if (top10S.isNotEmpty()) add("top10_s")
            if (recMovies.isNotEmpty()) add("rec_m")
            if (recSeries.isNotEmpty()) add("rec_s")
            if (bwList.isNotEmpty()) add("because_watched")
            visibleHomeRows.forEach { (r, _) -> add("row_${r.id}") }
        }
    }

    // Navigation verticale déterministe à Job unique (annule tout scroll précédent) :
    // lit toujours l'ordre à jour via `latestOrderedKeys`, transfère la bulle blanche AVANT de scroller
    // si la ligne est déjà dans le viewport, et utilise une zone de confort douce (0 saccade, 0 perte de focus !).
    val latestOrderedKeys by rememberUpdatedState(orderedRowKeys)
    var homeMoveJob by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }

    fun moveToHomeRow(targetOrderIdx: Int, animate: Boolean = false) {
        if (!appState.isTV) return
        val keys = latestOrderedKeys
        if (targetOrderIdx < 0) {
            homeMoveJob?.cancel()
            appState.focusTopBarNonce++
            return
        }
        if (targetOrderIdx >= keys.size) return
        val targetKey = keys[targetOrderIdx]
        TvFocusCoordinator.markTransition(460L)
        homeMoveJob?.cancel()
        homeMoveJob = scope.launch {
            val info = listState.layoutInfo
            val vpStart = info.viewportStartOffset
            val vpEnd = info.viewportEndOffset
            val vpHeight = (vpEnd - vpStart).coerceAtLeast(1)
            val vis = info.visibleItemsInfo.firstOrNull { it.index == targetOrderIdx }
            val useAnim = animate && !TvFocusCoordinator.isRapidScrolling()
            val isTopAnchor = (targetKey == "banner" || targetKey == "hero")
            val comfortOffset = if (isTopAnchor) 0 else -(vpHeight * 0.12f).toInt().coerceIn(0, 96)

            suspend fun tryFocusTarget(): Boolean = when (targetKey) {
                "banner" -> runCatching { bannerUpdateFocus.requestFocus() }.isSuccess
                "hero" -> runCatching { heroPlayFocus.requestFocus() }.isSuccess
                else -> {
                    val maxIdx = ((rowItemCounts[targetKey] ?: 1) - 1).coerceAtLeast(0)
                    val savedIdx = (rowLastFocusedIdx[targetKey] ?: 0).coerceIn(0, maxIdx)
                    val rState = rowListStateFor(targetKey)
                    val rReg = rowRegistryFor(targetKey)
                    val rVis = rState.layoutInfo.visibleItemsInfo.any { it.index == savedIdx }
                    if (!rVis) {
                        runCatching { rState.scrollToItem(savedIdx, if (savedIdx == 0) 0 else -48) }
                        withFrameNanos {}
                        val immediate = runCatching { rReg.requester(savedIdx).requestFocus() }.isSuccess
                        if (immediate) true else {
                            val fallbackVis = rState.layoutInfo.visibleItemsInfo.firstOrNull()?.index ?: 0
                            runCatching { rReg.requester(fallbackVis).requestFocus() }.isSuccess
                        }
                    } else {
                        runCatching { rReg.requester(savedIdx).requestFocus() }.isSuccess
                    }
                }
            }

            if (vis != null) {
                // La ligne cible est déjà montée : avec TvNoBringIntoView, ZERO saut involontaire de Compose !
                // On donne la bulle blanche directement à l'objectif puis on ajuste uniquement du delta minimal nécessaire.
                val focusedNow = tryFocusTarget()
                val margin = (vpHeight * 0.08f).toInt().coerceIn(18, 72)
                if (isTopAnchor) {
                    if (listState.firstVisibleItemIndex != targetOrderIdx || listState.firstVisibleItemScrollOffset != 0) {
                        runCatching {
                            if (useAnim) listState.animateScrollToItem(targetOrderIdx, 0)
                            else listState.scrollToItem(targetOrderIdx, 0)
                        }
                    }
                } else if (vis.offset + vis.size > vpEnd - margin) {
                    val delta = (vis.offset + vis.size - (vpEnd - margin)).toFloat()
                    runCatching {
                        if (useAnim) listState.animateScrollBy(delta)
                        else listState.scrollBy(delta)
                    }
                } else if (vis.offset < vpStart + margin) {
                    val delta = (vis.offset - (vpStart + margin)).toFloat()
                    runCatching {
                        if (useAnim) listState.animateScrollBy(delta)
                        else listState.scrollBy(delta)
                    }
                }
                if (focusedNow) return@launch
            } else {
                runCatching {
                    if (useAnim) listState.animateScrollToItem(targetOrderIdx, comfortOffset)
                    else listState.scrollToItem(targetOrderIdx, comfortOffset)
                }
            }

            repeat(12) { attempt ->
                if (attempt > 0) withFrameNanos {}
                if (tryFocusTarget()) return@launch
            }
        }
    }

    fun moveFromRowKey(rowKey: String, delta: Int, animate: Boolean) {
        val idx = latestOrderedKeys.indexOf(rowKey)
        if (idx >= 0) moveToHomeRow(idx + delta, animate = animate)
    }

    OnNonceChange(appState.homeScrollToTopNonce) {
        homeMoveJob?.cancel()
        runCatching { listState.animateScrollToItem(0, 0) }
    }
    OnNonceChange(appState.enterTabContentNonce) {
        if (appState.isTV && appState.selectedTab == 0 && latestOrderedKeys.isNotEmpty()) {
            moveToHomeRow(0, animate = false)
        }
    }
    OnNonceChange(appState.restoreFocusNonce) {
        if (appState.selectedTab == 0) {
            homeMoveJob?.cancel()
            val origin = appState.lastOpenedOriginKey
            if (origin != null && origin.startsWith("more_")) {
                val rId = origin.removePrefix("more_")
                val rowKey = "row_$rId"
                val rowIdx = latestOrderedKeys.indexOf(rowKey)
                val moreIdx = ((rowItemCounts[rowKey] ?: 1) - 1).coerceAtLeast(0)
                if (rowIdx >= 0) {
                    TvFocusCoordinator.markTransition(520L)
                    rowLastFocusedIdx[rowKey] = moreIdx
                    val rState = rowListStateFor(rowKey)
                    val rReg = rowRegistryFor(rowKey)
                    delay(45)
                    runCatching { listState.scrollToItem(rowIdx, -64) }
                    runCatching { rState.scrollToItem(moreIdx, -40) }
                    if (appState.isTV) {
                        repeat(14) { attempt ->
                            if (attempt > 0) withFrameNanos {}
                            if (runCatching { rReg.requester(moreIdx).requestFocus() }.isSuccess) return@OnNonceChange
                        }
                    }
                }
            } else if (appState.isTV) {
                TvFocusCoordinator.markTransition(460L)
                if (origin == "hero_play") {
                    val heroIdxRow = latestOrderedKeys.indexOf("hero")
                    if (heroIdxRow >= 0) moveToHomeRow(heroIdxRow, animate = false)
                }
            }
        }
    }
    // 2e Retour après visionnage d'un épisode/film -> pose EXACTEMENT la bulle blanche et le scroll
    // sur la fiche du titre regardé dans la ligne « Reprendre la lecture » (jamais tout en haut !)
    LaunchedEffect(appState.focusCwTargetNonce) {
        if (appState.focusCwTargetNonce <= 0) return@LaunchedEffect
        val cwOrderIdx = latestOrderedKeys.indexOf("cw")
        if (cwOrderIdx < 0) return@LaunchedEffect
        val maxIdx = (appState.continueWatchingItems.size - 1).coerceAtLeast(0)
        val targetIdx = appState.focusCwTargetIdx.coerceIn(0, maxIdx)
        homeMoveJob?.cancel()
        rowLastFocusedIdx["cw"] = targetIdx
        heroPlayFocused = false
        heroFavFocused = false
        val cwState = rowListStateFor("cw")
        val cwReg = rowRegistryFor("cw")
        TvFocusCoordinator.markTransition(520L)
        delay(65)
        runCatching { listState.scrollToItem(cwOrderIdx, -64) }
        runCatching { cwState.scrollToItem(targetIdx, if (targetIdx == 0) 0 else -48) }
        if (appState.isTV) {
            repeat(14) { attempt ->
                if (attempt > 0) withFrameNanos {}
                if (runCatching { cwReg.requester(targetIdx).requestFocus() }.isSuccess) {
                    appState.focusCwTargetNonce = 0
                    return@LaunchedEffect
                }
            }
        }
        appState.focusCwTargetNonce = 0
    }
    TvNoBringIntoView(enabled = appState.isTV) {
    LazyColumn(
        state = listState,
        modifier = Modifier.fillMaxSize(),
        contentPadding = PaddingValues(top = 6.dp, bottom = 40.dp),
        verticalArrangement = Arrangement.spacedBy(24.dp)
    ) {
        // Bannière de mise à jour automatique dès l'ouverture (directement sur l'Accueil, 1 clic pour installer !)
        if (hasBanner && availVer != null) {
            item(key = "home_update_banner") {
                val bannerKeyMod = Modifier.onPreviewKeyEvent { ev ->
                    if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                    when (ev.key) {
                        Key.DirectionDown -> { moveFromRowKey("banner", +1, animate = ev.nativeKeyEvent.repeatCount == 0); true }
                        Key.DirectionUp -> { appState.focusTopBarNonce++; true }
                        else -> false
                    }
                }
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = hPad, vertical = 4.dp)
                        .clip(RoundedCornerShape(16.dp))
                        .background(AppBrandTheme.accentSelectedBg)
                        .border(2.dp, PirateFlixAccent, RoundedCornerShape(16.dp))
                        .padding(if (appState.isTV) 20.dp else 14.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Icon(Icons.Default.SystemUpdate, contentDescription = null, tint = PirateFlixAccent, modifier = Modifier.size(26.dp))
                        Column(Modifier.weight(1f)) {
                            Text(
                                "Mise à jour PirateFlix v$availVer disponible",
                                color = Color.White,
                                fontWeight = FontWeight.Black,
                                fontSize = if (appState.isTV) 18.sp else 15.sp
                            )
                            val desc = appState.updateStatus.ifBlank {
                                appState.availableUpdateNotes.ifBlank { "Nouvelle version disponible (code Downloader : 4584195)." }
                            }
                            Text(desc, color = Color.White.copy(alpha = 0.88f), fontSize = 12.sp, maxLines = 3, overflow = TextOverflow.Ellipsis)
                        }
                    }
                    if (appState.isDownloadingUpdate) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            LinearProgressIndicator(
                                progress = { (appState.updateDownloadProgress / 100f).coerceIn(0f, 1f) },
                                color = PirateFlixAccent,
                                trackColor = Color.White.copy(alpha = 0.2f),
                                modifier = Modifier.weight(1f).height(6.dp).clip(RoundedCornerShape(999.dp))
                            )
                            Text("${appState.updateDownloadProgress} %", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 12.sp)
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        PirateFlixFocusButton(
                            text = if (appState.isDownloadingUpdate) "Téléchargement (${appState.updateDownloadProgress} %)…" else "Mettre à jour maintenant",
                            icon = Icons.Default.Download,
                            primary = true,
                            modifier = Modifier.focusRequester(bannerUpdateFocus).then(bannerKeyMod),
                            onClick = { if (!appState.isDownloadingUpdate) appState.downloadAndInstallUpdate(context) }
                        )
                        PirateFlixFocusButton(
                            text = "Plus tard",
                            modifier = bannerKeyMod,
                            onClick = {
                                appState.updateDismissedForSession = true
                                if (appState.isTV) {
                                    scope.launch {
                                        repeat(2) { withFrameNanos {} }
                                        moveToHomeRow(0, animate = false)
                                    }
                                }
                            }
                        )
                    }
                }
            }
        }

        // Carrousel Hero évolutif plein cadre sur TV (zéro découpe en haut lors du zapping Gauche/Droite)
        if (hasHero) {
            item(key = "home_hero_banner") {
                val slide = appState.heroSlides[heroIdx % appState.heroSlides.size]
                val heroBgUrl = slide.item.background ?: slide.item.poster
                val heroReq = remember(heroBgUrl) {
                    if (heroBgUrl.isNullOrBlank()) null
                    else ImageRequest.Builder(context)
                        .data(heroBgUrl)
                        .size(1280, 720)
                        .precision(Precision.INEXACT)
                        .allowHardware(true)
                        .crossfade(false)
                        .build()
                }
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = if (appState.isTV) 24.dp else hPad)
                        .then(
                            if (appState.isTV) Modifier.fillParentMaxHeight(0.84f).heightIn(min = 360.dp, max = 560.dp)
                            else Modifier.height(260.dp)
                        )
                        .clip(RoundedCornerShape(18.dp))
                        .background(Color(0xFF14141D))
                ) {
                    if (heroReq != null) {
                        AsyncImage(
                            model = heroReq,
                            contentDescription = null,
                            alignment = Alignment.TopCenter,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier.fillMaxSize()
                        )
                    }
                    Box(
                        modifier = Modifier
                            .fillMaxSize()
                            .background(
                                Brush.verticalGradient(
                                    0.0f to Color.Black.copy(alpha = 0.08f),
                                    0.42f to Color.Black.copy(alpha = 0.24f),
                                    1.0f to Color(0xFF0B0B0F).copy(alpha = 0.94f)
                                )
                            )
                    )
                    if (appState.isTV) {
                        Box(
                            modifier = Modifier
                                .fillMaxSize()
                                .background(
                                    Brush.horizontalGradient(
                                        0.0f to Color(0xFF0B0B0F).copy(alpha = 0.80f),
                                        0.48f to Color.Black.copy(alpha = 0.26f),
                                        1.0f to Color.Transparent
                                    )
                                )
                        )
                    }
                    Column(
                        modifier = Modifier
                            .align(Alignment.BottomStart)
                            .padding(
                                start = if (appState.isTV) 34.dp else 16.dp,
                                end = if (appState.isTV) 34.dp else 16.dp,
                                top = if (appState.isTV) 24.dp else 14.dp,
                                bottom = if (appState.isTV) 26.dp else 16.dp
                            )
                    ) {
                        Text(
                            slide.badge.uppercase(),
                            color = PirateFlixAccent,
                            fontSize = 11.sp,
                            fontWeight = FontWeight.Black,
                            letterSpacing = 1.sp
                        )
                        Spacer(Modifier.height(6.dp))
                        OfficialTitleLogo(
                            item = slide.item,
                            apiKey = appState.effectiveTmdbApiKey,
                            maxHeight = if (appState.isTV) 114.dp else 64.dp,
                            maxWidth = if (appState.isTV) 480.dp else 250.dp,
                            fallbackFontSize = if (appState.isTV) 34.sp else 22.sp
                        )
                        if (!slide.item.description.isNullOrBlank()) {
                            Spacer(Modifier.height(6.dp))
                            Text(
                                slide.item.description,
                                color = Color.White.copy(alpha = 0.86f),
                                fontSize = if (appState.isTV) 14.sp else 12.sp,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.widthIn(max = 680.dp)
                            )
                        }
                        Spacer(Modifier.height(14.dp))
                        val slidesCount = appState.heroSlides.size
                        val activeSlideIdx = if (slidesCount > 0) (heroIdx % slidesCount) else 0
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            PirateFlixFocusButton(
                                text = "Lecture",
                                icon = Icons.Default.PlayArrow,
                                primary = true,
                                modifier = Modifier
                                    .focusRequester(heroPlayFocus)
                                    .onFocusChanged { heroPlayFocused = it.isFocused || it.hasFocus }
                                    .onPreviewKeyEvent { ev ->
                                        if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                                        when (ev.key) {
                                            Key.DirectionDown -> {
                                                heroPlayFocused = false
                                                heroFavFocused = false
                                                moveFromRowKey("hero", +1, animate = ev.nativeKeyEvent.repeatCount == 0)
                                                true
                                            }
                                            Key.DirectionUp -> {
                                                heroPlayFocused = false
                                                heroFavFocused = false
                                                moveFromRowKey("hero", -1, animate = true)
                                                true
                                            }
                                            Key.DirectionLeft -> {
                                                if (slidesCount > 1) {
                                                    heroIdx = (activeSlideIdx - 1 + slidesCount) % slidesCount
                                                    heroManualResetNonce++
                                                }
                                                true
                                            }
                                            Key.DirectionRight -> { runCatching { heroFavFocus.requestFocus() }; true }
                                            else -> false
                                        }
                                    },
                                onClick = { appState.openDetail(slide.item, originKey = "hero_play") }
                            )
                            PirateFlixFocusButton(
                                text = if (appState.isFavorite(slide.item)) "✓ Ma liste" else "+ Ma liste",
                                modifier = Modifier
                                    .focusRequester(heroFavFocus)
                                    .onFocusChanged { heroFavFocused = it.isFocused || it.hasFocus }
                                    .onPreviewKeyEvent { ev ->
                                        if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                                        when (ev.key) {
                                            Key.DirectionDown -> {
                                                heroPlayFocused = false
                                                heroFavFocused = false
                                                moveFromRowKey("hero", +1, animate = ev.nativeKeyEvent.repeatCount == 0)
                                                true
                                            }
                                            Key.DirectionUp -> {
                                                heroPlayFocused = false
                                                heroFavFocused = false
                                                moveFromRowKey("hero", -1, animate = true)
                                                true
                                            }
                                            Key.DirectionLeft -> { runCatching { heroPlayFocus.requestFocus() }; true }
                                            Key.DirectionRight -> {
                                                if (slidesCount > 1) {
                                                    heroIdx = (activeSlideIdx + 1) % slidesCount
                                                    heroManualResetNonce++
                                                }
                                                true
                                            }
                                            else -> false
                                        }
                                    },
                                onClick = { appState.toggleFavorite(slide.item) }
                            )
                            if (slidesCount > 1) {
                                Spacer(Modifier.weight(1f))
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    if (!appState.isTV) {
                                        Box(
                                            contentAlignment = Alignment.Center,
                                            modifier = Modifier
                                                .size(28.dp)
                                                .clip(CircleShape)
                                                .background(Color.Black.copy(alpha = 0.55f))
                                                .clickable {
                                                    heroIdx = (activeSlideIdx - 1 + slidesCount) % slidesCount
                                                    heroManualResetNonce++
                                                }
                                        ) {
                                            Icon(Icons.Default.ChevronLeft, contentDescription = "Affiche précédente", tint = Color.White, modifier = Modifier.size(18.dp))
                                        }
                                    }
                                    for (dotIdx in 0 until slidesCount) {
                                        val isCur = dotIdx == activeSlideIdx
                                        Box(
                                            modifier = Modifier
                                                .height(6.dp)
                                                .width(if (isCur) 22.dp else 6.dp)
                                                .clip(RoundedCornerShape(999.dp))
                                                .background(if (isCur) PirateFlixAccent else Color.White.copy(alpha = 0.35f))
                                                .then(
                                                    if (!appState.isTV) Modifier.clickable {
                                                        heroIdx = dotIdx
                                                        heroManualResetNonce++
                                                    } else Modifier
                                                )
                                        )
                                    }
                                    if (!appState.isTV) {
                                        Box(
                                            contentAlignment = Alignment.Center,
                                            modifier = Modifier
                                                .size(28.dp)
                                                .clip(CircleShape)
                                                .background(Color.Black.copy(alpha = 0.55f))
                                                .clickable {
                                                    heroIdx = (activeSlideIdx + 1) % slidesCount
                                                    heroManualResetNonce++
                                                }
                                        ) {
                                            Icon(Icons.Default.ChevronRight, contentDescription = "Affiche suivante", tint = Color.White, modifier = Modifier.size(18.dp))
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // Ligne « Reprendre la lecture »
        if (cw.isNotEmpty()) {
            val rowKey = "cw"
            val rowOrderIdx = orderedRowKeys.indexOf(rowKey)
            rowItemCounts[rowKey] = cw.size
            item(key = "home_cw_row", contentType = "catalog_row") {
                val rState = rowListStateFor(rowKey)
                val rReg = rowRegistryFor(rowKey)
                Column {
                    Text(
                        "Reprendre la lecture",
                        color = Color.White,
                        fontSize = if (appState.isTV) 20.sp else 17.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.padding(horizontal = hPad)
                    )
                    Spacer(Modifier.height(10.dp))
                    LazyRow(
                        state = rState,
                        contentPadding = PaddingValues(horizontal = hPad),
                        horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 18.dp else 12.dp)
                    ) {
                        itemsIndexed(cw, key = { _, it -> it.item.uniqueKey }, contentType = { _, _ -> "poster_card" }) { itemIdx, entry ->
                            val originKey = "cw::${entry.item.uniqueKey}"
                            PosterCard(
                                item = entry.item,
                                isTV = appState.isTV,
                                posterSize = appState.posterCardSize,
                                progress = entry.progressFraction,
                                subtitleNote = entry.episodeTitle,
                                modifier = rememberCardRestoreFocusModifier(appState, originKey)
                                    .onFocusChanged { if (it.isFocused || it.hasFocus) rowLastFocusedIdx[rowKey] = itemIdx }
                                    .tvHorizontalRowItemDpad(
                                        isTV = appState.isTV,
                                        itemIndex = itemIdx,
                                        itemCount = cw.size,
                                        rowListState = rState,
                                        itemRegistry = rReg,
                                        scope = scope,
                                        onDown = { isRep -> moveFromRowKey(rowKey, +1, animate = !isRep) },
                                        onUp = { isRep -> moveFromRowKey(rowKey, -1, animate = !isRep) }
                                    ),
                                onClick = { appState.openDetail(entry.item, entry.episodeId, originKey = originKey) },
                                onLongClick = { posterMenuTarget = PosterMenuOrigin(entry.item, rowKey, itemIdx, rowOrderIdx) }
                            )
                        }
                    }
                }
            }
        }

        // Top 10 des films en France aujourd'hui (toutes plateformes, actualisé chaque jour)
        if (top10M.isNotEmpty()) {
            val rowKey = "top10_m"
            val rowOrderIdx = orderedRowKeys.indexOf(rowKey)
            rowItemCounts[rowKey] = top10M.size
            item(key = "home_top10_fr_movies", contentType = "top10_row") {
                val rState = rowListStateFor(rowKey)
                val rReg = rowRegistryFor(rowKey)
                Column {
                    Top10FranceRowHeader(
                        title = if (appState.activeProfileIsKidsMode) "Top 10 des films Jeunesse en France" else "Top 10 des films en France aujourd'hui",
                        isTV = appState.isTV,
                        hPad = hPad
                    )
                    Spacer(Modifier.height(10.dp))
                    LazyRow(
                        state = rState,
                        contentPadding = PaddingValues(horizontal = hPad),
                        horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 22.dp else 14.dp)
                    ) {
                        itemsIndexed(top10M, key = { _, m -> "top10_m_${m.uniqueKey}" }, contentType = { _, _ -> "top10_card" }) { idx, m ->
                            val originKey = "top10_m::${m.uniqueKey}"
                            Top10RankPosterCard(
                                rank = idx + 1,
                                item = m,
                                isTV = appState.isTV,
                                posterSize = appState.posterCardSize,
                                modifier = rememberCardRestoreFocusModifier(appState, originKey)
                                    .onFocusChanged { if (it.isFocused || it.hasFocus) rowLastFocusedIdx[rowKey] = idx }
                                    .tvHorizontalRowItemDpad(
                                        isTV = appState.isTV,
                                        itemIndex = idx,
                                        itemCount = top10M.size,
                                        rowListState = rState,
                                        itemRegistry = rReg,
                                        scope = scope,
                                        onDown = { isRep -> moveFromRowKey(rowKey, +1, animate = !isRep) },
                                        onUp = { isRep -> moveFromRowKey(rowKey, -1, animate = !isRep) }
                                    ),
                                onClick = { appState.openDetail(m, originKey = originKey) },
                                onLongClick = { posterMenuTarget = PosterMenuOrigin(m, rowKey, idx, rowOrderIdx) }
                            )
                        }
                    }
                }
            }
        }

        // Top 10 des séries en France aujourd'hui (toutes plateformes, actualisé chaque jour)
        if (top10S.isNotEmpty()) {
            val rowKey = "top10_s"
            val rowOrderIdx = orderedRowKeys.indexOf(rowKey)
            rowItemCounts[rowKey] = top10S.size
            item(key = "home_top10_fr_series", contentType = "top10_row") {
                val rState = rowListStateFor(rowKey)
                val rReg = rowRegistryFor(rowKey)
                Column {
                    Top10FranceRowHeader(
                        title = if (appState.activeProfileIsKidsMode) "Top 10 des séries Jeunesse en France" else "Top 10 des séries en France aujourd'hui",
                        isTV = appState.isTV,
                        hPad = hPad
                    )
                    Spacer(Modifier.height(10.dp))
                    LazyRow(
                        state = rState,
                        contentPadding = PaddingValues(horizontal = hPad),
                        horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 22.dp else 14.dp)
                    ) {
                        itemsIndexed(top10S, key = { _, m -> "top10_s_${m.uniqueKey}" }, contentType = { _, _ -> "top10_card" }) { idx, m ->
                            val originKey = "top10_s::${m.uniqueKey}"
                            Top10RankPosterCard(
                                rank = idx + 1,
                                item = m,
                                isTV = appState.isTV,
                                posterSize = appState.posterCardSize,
                                modifier = rememberCardRestoreFocusModifier(appState, originKey)
                                    .onFocusChanged { if (it.isFocused || it.hasFocus) rowLastFocusedIdx[rowKey] = idx }
                                    .tvHorizontalRowItemDpad(
                                        isTV = appState.isTV,
                                        itemIndex = idx,
                                        itemCount = top10S.size,
                                        rowListState = rState,
                                        itemRegistry = rReg,
                                        scope = scope,
                                        onDown = { isRep -> moveFromRowKey(rowKey, +1, animate = !isRep) },
                                        onUp = { isRep -> moveFromRowKey(rowKey, -1, animate = !isRep) }
                                    ),
                                onClick = { appState.openDetail(m, originKey = originKey) },
                                onLongClick = { posterMenuTarget = PosterMenuOrigin(m, rowKey, idx, rowOrderIdx) }
                            )
                        }
                    }
                }
            }
        }

        // Lignes personnalisées « Films pour vous » et « Séries pour vous »
        if (recMovies.isNotEmpty()) {
            val rowKey = "rec_m"
            val rowOrderIdx = orderedRowKeys.indexOf(rowKey)
            val recList = recMovies
            rowItemCounts[rowKey] = recList.size
            item(key = "home_rec_movies_row", contentType = "catalog_row") {
                val rState = rowListStateFor(rowKey)
                val rReg = rowRegistryFor(rowKey)
                Column {
                    Text(
                        "✨ Films pour vous",
                        color = Color.White,
                        fontSize = if (appState.isTV) 20.sp else 17.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.padding(horizontal = hPad)
                    )
                    Spacer(Modifier.height(10.dp))
                    LazyRow(
                        state = rState,
                        contentPadding = PaddingValues(horizontal = hPad),
                        horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 18.dp else 12.dp)
                    ) {
                        itemsIndexed(recList, key = { _, m -> "rec_m_${m.uniqueKey}" }, contentType = { _, _ -> "poster_card" }) { idx, m ->
                            val originKey = "rec_m::${m.uniqueKey}"
                            PosterCard(
                                item = m,
                                isTV = appState.isTV,
                                posterSize = appState.posterCardSize,
                                modifier = rememberCardRestoreFocusModifier(appState, originKey)
                                    .onFocusChanged { if (it.isFocused || it.hasFocus) rowLastFocusedIdx[rowKey] = idx }
                                    .tvHorizontalRowItemDpad(
                                        isTV = appState.isTV,
                                        itemIndex = idx,
                                        itemCount = recList.size,
                                        rowListState = rState,
                                        itemRegistry = rReg,
                                        scope = scope,
                                        onDown = { isRep -> moveFromRowKey(rowKey, +1, animate = !isRep) },
                                        onUp = { isRep -> moveFromRowKey(rowKey, -1, animate = !isRep) }
                                    ),
                                onClick = { appState.openDetail(m, originKey = originKey) },
                                onLongClick = { posterMenuTarget = PosterMenuOrigin(m, rowKey, idx, rowOrderIdx) }
                            )
                        }
                    }
                }
            }
        }
        if (recSeries.isNotEmpty()) {
            val rowKey = "rec_s"
            val rowOrderIdx = orderedRowKeys.indexOf(rowKey)
            val recList = recSeries
            rowItemCounts[rowKey] = recList.size
            item(key = "home_rec_series_row", contentType = "catalog_row") {
                val rState = rowListStateFor(rowKey)
                val rReg = rowRegistryFor(rowKey)
                Column {
                    Text(
                        "✨ Séries pour vous",
                        color = Color.White,
                        fontSize = if (appState.isTV) 20.sp else 17.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier.padding(horizontal = hPad)
                    )
                    Spacer(Modifier.height(10.dp))
                    LazyRow(
                        state = rState,
                        contentPadding = PaddingValues(horizontal = hPad),
                        horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 18.dp else 12.dp)
                    ) {
                        itemsIndexed(recList, key = { _, m -> "rec_s_${m.uniqueKey}" }, contentType = { _, _ -> "poster_card" }) { idx, m ->
                            val originKey = "rec_s::${m.uniqueKey}"
                            PosterCard(
                                item = m,
                                isTV = appState.isTV,
                                posterSize = appState.posterCardSize,
                                modifier = rememberCardRestoreFocusModifier(appState, originKey)
                                    .onFocusChanged { if (it.isFocused || it.hasFocus) rowLastFocusedIdx[rowKey] = idx }
                                    .tvHorizontalRowItemDpad(
                                        isTV = appState.isTV,
                                        itemIndex = idx,
                                        itemCount = recList.size,
                                        rowListState = rState,
                                        itemRegistry = rReg,
                                        scope = scope,
                                        onDown = { isRep -> moveFromRowKey(rowKey, +1, animate = !isRep) },
                                        onUp = { isRep -> moveFromRowKey(rowKey, -1, animate = !isRep) }
                                    ),
                                onClick = { appState.openDetail(m, originKey = originKey) },
                                onLongClick = { posterMenuTarget = PosterMenuOrigin(m, rowKey, idx, rowOrderIdx) }
                            )
                        }
                    }
                }
            }
        }

        if (bwList.isNotEmpty()) {
            val rowKey = "because_watched"
            val rowOrderIdx = orderedRowKeys.indexOf(rowKey)
            rowItemCounts[rowKey] = bwList.size
            item(key = "home_because_watched_row", contentType = "catalog_row") {
                val rState = rowListStateFor(rowKey)
                val rReg = rowRegistryFor(rowKey)
                Column {
                    Text(
                        "✨ Parce que vous avez regardé « ${appState.becauseYouWatchedTitle} »",
                        color = Color.White,
                        fontSize = if (appState.isTV) 20.sp else 17.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(horizontal = hPad)
                    )
                    Spacer(Modifier.height(10.dp))
                    LazyRow(
                        state = rState,
                        contentPadding = PaddingValues(horizontal = hPad),
                        horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 18.dp else 12.dp)
                    ) {
                        itemsIndexed(bwList, key = { _, m -> "bw_${m.uniqueKey}" }, contentType = { _, _ -> "poster_card" }) { idx, m ->
                            val originKey = "bw::${m.uniqueKey}"
                            PosterCard(
                                item = m,
                                isTV = appState.isTV,
                                posterSize = appState.posterCardSize,
                                modifier = rememberCardRestoreFocusModifier(appState, originKey)
                                    .onFocusChanged { if (it.isFocused || it.hasFocus) rowLastFocusedIdx[rowKey] = idx }
                                    .tvHorizontalRowItemDpad(
                                        isTV = appState.isTV,
                                        itemIndex = idx,
                                        itemCount = bwList.size,
                                        rowListState = rState,
                                        itemRegistry = rReg,
                                        scope = scope,
                                        onDown = { isRep -> moveFromRowKey(rowKey, +1, animate = !isRep) },
                                        onUp = { isRep -> moveFromRowKey(rowKey, -1, animate = !isRep) }
                                    ),
                                onClick = { appState.openDetail(m, originKey = originKey) },
                                onLongClick = { posterMenuTarget = PosterMenuOrigin(m, rowKey, idx, rowOrderIdx) }
                            )
                        }
                    }
                }
            }
        }

        // Catalogues AIOStreams + case « Voir toute la collection → »
        itemsIndexed(visibleHomeRows, key = { _, pair -> pair.first.id }, contentType = { _, _ -> "catalog_row" }) { _, (row, visible) ->
            val rowKey = "row_${row.id}"
            val rowOrderIdx = orderedRowKeys.indexOf(rowKey)
            val totalRowItems = visible.size + 1
            rowItemCounts[rowKey] = totalRowItems
            val rState = rowListStateFor(rowKey)
            val rReg = rowRegistryFor(rowKey)
            Column {
                Text(
                    row.title,
                    color = Color.White,
                    fontSize = if (appState.isTV) 20.sp else 17.sp,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.padding(horizontal = hPad)
                )
                Spacer(Modifier.height(10.dp))
                LazyRow(
                    state = rState,
                    contentPadding = PaddingValues(horizontal = hPad),
                    horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 18.dp else 12.dp)
                ) {
                    itemsIndexed(visible, key = { _, m -> m.uniqueKey }, contentType = { _, _ -> "poster_card" }) { idx, m ->
                        val originKey = "row_${row.id}::${m.uniqueKey}"
                        PosterCard(
                            item = m,
                            isTV = appState.isTV,
                            posterSize = appState.posterCardSize,
                            modifier = rememberCardRestoreFocusModifier(appState, originKey)
                                .onFocusChanged { if (it.isFocused || it.hasFocus) rowLastFocusedIdx[rowKey] = idx }
                                .tvHorizontalRowItemDpad(
                                    isTV = appState.isTV,
                                    itemIndex = idx,
                                    itemCount = totalRowItems,
                                    rowListState = rState,
                                    itemRegistry = rReg,
                                    scope = scope,
                                    onDown = { isRep -> moveFromRowKey(rowKey, +1, animate = !isRep) },
                                    onUp = { isRep -> moveFromRowKey(rowKey, -1, animate = !isRep) }
                                ),
                            onClick = { appState.openDetail(m, originKey = originKey) },
                            onLongClick = { posterMenuTarget = PosterMenuOrigin(m, rowKey, idx, rowOrderIdx) }
                        )
                    }
                    item(key = "more_${row.id}") {
                        val moreOriginKey = "more_${row.id}"
                        val moreIndex = visible.size
                        val baseW = if (appState.isTV) appState.posterCardSize.tvWidthDp else appState.posterCardSize.mobileWidthDp
                        val cardW = baseW.dp
                        val cardH = (baseW * 3 / 2).dp
                        var moreFocused by remember { mutableStateOf(false) }
                        var moreFocusedAtMs by remember { mutableLongStateOf(0L) }
                        val moreScale by animateFloatAsState(
                            targetValue = if (moreFocused) 1.045f else 1.0f,
                            animationSpec = tween(durationMillis = 115, easing = FastOutSlowInEasing),
                            label = "moreCardScale"
                        )
                        Box(
                            modifier = rememberCardRestoreFocusModifier(appState, moreOriginKey)
                                .tvHorizontalRowItemDpad(
                                    isTV = appState.isTV,
                                    itemIndex = moreIndex,
                                    itemCount = totalRowItems,
                                    rowListState = rState,
                                    itemRegistry = rReg,
                                    scope = scope,
                                    onRightAtEnd = { rep ->
                                        // Appui maintenu : fige proprement sans remonter à la barre haute.
                                        // Appui franc Droite une fois posé sur « Voir toute la collection → » : ouvre la collection !
                                        if (rep == 0 && (android.os.SystemClock.uptimeMillis() - moreFocusedAtMs) >= 220L) {
                                            appState.openCollection(row, originKey = moreOriginKey)
                                        }
                                    },
                                    onDown = { isRep -> moveFromRowKey(rowKey, +1, animate = !isRep) },
                                    onUp = { isRep -> moveFromRowKey(rowKey, -1, animate = !isRep) }
                                )
                                .zIndex(if (moreFocused) 10f else 0f)
                                .graphicsLayer {
                                    scaleX = moreScale
                                    scaleY = moreScale
                                }
                                .size(width = cardW, height = cardH)
                                .onFocusChanged {
                                    val f = it.isFocused || it.hasFocus
                                    if (f && !moreFocused) {
                                        moreFocusedAtMs = android.os.SystemClock.uptimeMillis()
                                        rowLastFocusedIdx[rowKey] = moreIndex
                                    }
                                    moreFocused = f
                                }
                                .clip(RoundedCornerShape(12.dp))
                                .background(if (moreFocused) Color.White else Color(0xFF171826))
                                .border(
                                    width = if (moreFocused) 4.dp else 1.5.dp,
                                    color = if (moreFocused) Color.White else PirateFlixAccent.copy(alpha = 0.6f),
                                    shape = RoundedCornerShape(12.dp)
                                )
                                .clickable { appState.openCollection(row, originKey = moreOriginKey) }
                                .padding(12.dp),
                            contentAlignment = Alignment.Center
                        ) {
                            Column(
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Icon(
                                    Icons.Default.GridView,
                                    contentDescription = null,
                                    tint = if (moreFocused) Color.Black else PirateFlixAccent,
                                    modifier = Modifier.size(if (appState.isTV) 32.dp else 26.dp)
                                )
                                Text(
                                    "Voir toute la collection →",
                                    color = if (moreFocused) Color.Black else Color.White,
                                    fontWeight = FontWeight.Black,
                                    fontSize = if (appState.isTV) 13.sp else 12.sp,
                                    textAlign = TextAlign.Center
                                )
                            }
                        }
                    }
                }
            }
        }
    }
    }
    posterMenuTarget?.let { origin ->
        PosterCardActionDialog(
            appState = appState,
            item = origin.item,
            onDismiss = {
                posterMenuTarget = null
                if (appState.isTV) {
                    scope.launch {
                        // Laisse la boîte de dialogue se fermer et la LazyRow mettre à jour sa liste,
                        // puis replace la bulle blanche exactement sur la même ligne et la même position (ou la ligne suivante).
                        repeat(3) { withFrameNanos {} }
                        val keys = latestOrderedKeys
                        val sameRowIdx = keys.indexOf(origin.rowKey)
                        if (sameRowIdx >= 0) {
                            val maxIdx = ((rowItemCounts[origin.rowKey] ?: 1) - 1).coerceAtLeast(0)
                            val keepIdx = origin.itemIdx.coerceIn(0, maxIdx)
                            rowLastFocusedIdx[origin.rowKey] = keepIdx
                            moveToHomeRow(sameRowIdx, animate = false)
                        } else if (keys.isNotEmpty()) {
                            val fallbackRowIdx = origin.rowOrderIdx.coerceIn(0, keys.lastIndex)
                            moveToHomeRow(fallbackRowIdx, animate = false)
                        }
                    }
                }
            }
        )
    }
}

@Composable
private fun Top10FranceRowHeader(
    title: String,
    isTV: Boolean,
    hPad: androidx.compose.ui.unit.Dp
) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        modifier = Modifier.padding(horizontal = hPad)
    ) {
        Box(
            modifier = Modifier
                .clip(RoundedCornerShape(6.dp))
                .background(PirateFlixAccent)
                .padding(horizontal = 8.dp, vertical = 3.dp)
        ) {
            Text(
                "TOP 10",
                color = Color.White,
                fontSize = if (isTV) 12.sp else 10.sp,
                fontWeight = FontWeight.Black,
                letterSpacing = 0.8.sp
            )
        }
        Text(
            title,
            color = Color.White,
            fontSize = if (isTV) 20.sp else 17.sp,
            fontWeight = FontWeight.Black,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f, fill = false)
        )
        if (isTV) {
            Text(
                "• Toutes plateformes • Mis à jour aujourd'hui",
                color = Color.White.copy(alpha = 0.56f),
                fontSize = 12.sp,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1
            )
        }
    }
}

@Composable
private fun Top10RankPosterCard(
    rank: Int,
    item: MetaPreview,
    isTV: Boolean,
    posterSize: PosterCardSize,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
    onLongClick: (() -> Unit)? = null
) {
    val baseW = if (isTV) posterSize.tvWidthDp else posterSize.mobileWidthDp
    val posterH = (baseW * 3 / 2).dp
    val numW = if (rank >= 10) (if (isTV) 86.dp else 62.dp) else (if (isTV) 62.dp else 46.dp)
    val numSize = if (rank >= 10) (if (isTV) 82.sp else 58.sp) else (if (isTV) 112.sp else 78.sp)
    val overlap = if (isTV) 16.dp else 11.dp

    Row(
        verticalAlignment = Alignment.Top,
        modifier = Modifier.wrapContentWidth()
    ) {
        Box(
            contentAlignment = Alignment.BottomEnd,
            modifier = Modifier
                .width(numW)
                .height(posterH)
                .padding(bottom = 2.dp)
        ) {
            val rankStr = rank.toString()
            val letterSp = if (rank >= 10) (-6).sp else 0.sp
            // Contour blanc-argenté net façon classement Netflix
            Text(
                text = rankStr,
                style = androidx.compose.ui.text.TextStyle(
                    color = Color(0xFFD4D4DD),
                    fontSize = numSize,
                    fontWeight = FontWeight.Black,
                    letterSpacing = letterSp,
                    drawStyle = Stroke(width = if (isTV) 5.5f else 4f)
                ),
                maxLines = 1,
                softWrap = false
            )
            // Remplissage sombre élégant à l'intérieur du chiffre
            Text(
                text = rankStr,
                style = androidx.compose.ui.text.TextStyle(
                    color = Color(0xFF14141E),
                    fontSize = numSize,
                    fontWeight = FontWeight.Black,
                    letterSpacing = letterSp
                ),
                maxLines = 1,
                softWrap = false
            )
        }
        Box(modifier = Modifier.offset(x = -overlap)) {
            PosterCard(
                item = item,
                isTV = isTV,
                posterSize = posterSize,
                modifier = modifier,
                onClick = onClick,
                onLongClick = onLongClick
            )
        }
    }
}

@Composable
fun PosterCardActionDialog(
    appState: AppState,
    item: MetaPreview,
    onDismiss: () -> Unit
) {
    val isFav = appState.isFavorite(item)
    val isWatched = appState.isMediaWatched(item)
    val inContinue = appState.isInWatchHistory(item)
    AlertDialog(
        onDismissRequest = { if (!DpadLongPressGuard.shouldIgnoreResidualClick()) onDismiss() },
        containerColor = Color(0xFF14141D),
        titleContentColor = Color.White,
        textContentColor = Color.White,
        title = { Text(item.name, fontWeight = FontWeight.Black, maxLines = 2, overflow = TextOverflow.Ellipsis) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                PirateFlixFocusPill(
                    text = if (isFav) "Retirer de Ma liste" else "+ Ajouter à Ma liste",
                    icon = if (isFav) Icons.Default.BookmarkRemove else Icons.Default.BookmarkAdd,
                    selected = !isFav,
                    accentColor = PirateFlixAccent,
                    onClick = {
                        appState.toggleFavorite(item)
                        onDismiss()
                    },
                    modifier = Modifier.fillMaxWidth()
                )
                PirateFlixFocusPill(
                    text = if (isWatched) "Retirer de « Déjà vu »" else "✓ Marquer comme déjà vu",
                    icon = Icons.Default.CheckCircle,
                    selected = false,
                    accentColor = Color(0xFF15803D),
                    onClick = {
                        if (isWatched) appState.unmarkMovieWatched(item)
                        else appState.markMovieWatched(item)
                        onDismiss()
                    },
                    modifier = Modifier.fillMaxWidth()
                )
                if (inContinue) {
                    PirateFlixFocusPill(
                        text = "Supprimer de « Reprendre la lecture »",
                        icon = Icons.Default.DeleteOutline,
                        selected = false,
                        accentColor = Color(0xFF991B1B),
                        onClick = {
                            appState.removeFromWatchHistory(item)
                            onDismiss()
                        },
                        modifier = Modifier.fillMaxWidth()
                    )
                }
            }
        },
        confirmButton = {
            PirateFlixFocusPill(text = "Fermer", onClick = onDismiss)
        }
    )
}

@Composable
fun CastAvatarChip(
    member: CastMember,
    isTV: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }
    var focused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(
        targetValue = if (focused) 1.05f else 1.0f,
        animationSpec = tween(durationMillis = 50),
        label = "castFocusScale"
    )
    val imgSize = if (isTV) 96.dp else 74.dp
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = modifier
            .zIndex(if (focused) 10f else 0f)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .width(if (isTV) 118.dp else 88.dp)
            .onFocusChanged { focused = it.isFocused || it.hasFocus }
            .clickable(interactionSource = interactionSource, indication = null, onClick = onClick)
    ) {
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(imgSize)
                .clip(CircleShape)
                .background(Color(0xFF20202C))
                .border(
                    width = if (focused) 4.dp else 1.5.dp,
                    color = if (focused) Color.White else Color.White.copy(alpha = 0.22f),
                    shape = CircleShape
                )
        ) {
            if (!member.photoUrl.isNullOrBlank()) {
                AsyncImage(
                    model = member.photoUrl,
                    contentDescription = member.name,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize()
                )
            } else {
                Text(
                    member.name.take(1).uppercase(),
                    color = Color.White,
                    fontWeight = FontWeight.Black,
                    fontSize = if (isTV) 30.sp else 22.sp
                )
            }
        }
        Spacer(Modifier.height(6.dp))
        Text(
            member.name,
            color = if (focused) Color.Black else Color.White,
            fontSize = if (isTV) 13.sp else 11.sp,
            fontWeight = FontWeight.Bold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier
                .clip(RoundedCornerShape(8.dp))
                .background(if (focused) Color.White else Color.Transparent)
                .padding(horizontal = if (focused) 6.dp else 0.dp, vertical = if (focused) 2.dp else 0.dp)
        )
        val sub = member.character?.takeIf { it.isNotBlank() } ?: member.roleFr
        if (sub.isNotBlank()) {
            Text(
                sub,
                color = Color.White.copy(alpha = 0.65f),
                fontSize = 10.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
fun SearchScreen(appState: AppState) {
    val scope = rememberCoroutineScope()
    val keyboardController = LocalSoftwareKeyboardController.current
    var menuItem by remember { mutableStateOf<Pair<MetaPreview, Int>?>(null) }
    val searchFieldFocus = remember { FocusRequester() }
    val firstHistoryFocus = remember { FocusRequester() }
    val filterKeys = remember { listOf("all", "movie", "series", "people") }
    val filterRequesters = remember { filterKeys.associateWith { FocusRequester() } }
    val firstPersonFocus = remember { FocusRequester() }
    val searchGridState = rememberLazyGridState()
    val searchGridRegistry = remember { TvFocusRegistry() }
    var searchSubmittedByUser by remember { mutableStateOf(false) }

    val allResults = appState.searchResults
    val allPeople = appState.searchPeopleResults
    val isMovieType: (MetaPreview) -> Boolean = { m ->
        val t = m.type.trim().lowercase()
        t == "movie" || t == "movies" || t == "film"
    }
    val movieCount = remember(allResults) { allResults.count(isMovieType) }
    val seriesCount = remember(allResults) { allResults.count { !isMovieType(it) } }
    val peopleCount = allPeople.size
    val filteredResults = remember(allResults, appState.searchFilter) {
        when (appState.searchFilter) {
            "movie" -> allResults.filter(isMovieType)
            "series" -> allResults.filterNot(isMovieType)
            "people" -> emptyList()
            else -> allResults
        }
    }
    val visiblePeople = remember(allPeople, appState.searchFilter) {
        when (appState.searchFilter) {
            "movie", "series" -> emptyList()
            else -> allPeople
        }
    }
    val hasHistory = appState.recentSearches.isNotEmpty()
    val hasFilters = allResults.isNotEmpty() || allPeople.isNotEmpty()

    fun focusActiveFilter(): Boolean {
        val req = filterRequesters[appState.searchFilter] ?: filterRequesters["all"]
        return runCatching { req?.requestFocus() }.isSuccess
    }

    fun focusFirstSearchResult() {
        if (filteredResults.isNotEmpty()) {
            searchGridRegistry.launchMove(scope) {
                focusGridItemSafely(0, searchGridState, searchGridRegistry, animate = false)
            }
        } else if (visiblePeople.isNotEmpty()) {
            scope.launch {
                TvFocusCoordinator.markTransition(420L)
                runCatching { searchGridState.scrollToItem(0) }
                repeat(8) { attempt ->
                    if (attempt > 0) withFrameNanos {}
                    if (runCatching { firstPersonFocus.requestFocus() }.isSuccess) return@launch
                }
            }
        }
    }

    fun triggerSearch(custom: String? = null) {
        keyboardController?.hide()
        searchSubmittedByUser = true
        appState.runSearch(custom)
    }

    OnNonceChange(appState.enterTabContentNonce) {
        if (appState.isTV && appState.selectedTab == 2) {
            runCatching { searchFieldFocus.requestFocus() }
        }
    }

    // Dès que la recherche vient de se terminer, amène automatiquement la bulle blanche sur le 1er résultat !
    LaunchedEffect(appState.isSearching, filteredResults.size, visiblePeople.size) {
        if (appState.isTV && searchSubmittedByUser && !appState.isSearching && appState.selectedTab == 2) {
            if (filteredResults.isNotEmpty() || visiblePeople.isNotEmpty()) {
                searchSubmittedByUser = false
                repeat(2) { withFrameNanos {} }
                focusFirstSearchResult()
            } else {
                searchSubmittedByUser = false
                runCatching { searchFieldFocus.requestFocus() }
            }
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(horizontal = if (appState.isTV) 42.dp else 16.dp, vertical = 12.dp)
    ) {
        val searchRowDownAction: () -> Unit = {
            when {
                hasHistory -> runCatching { firstHistoryFocus.requestFocus() }
                hasFilters -> focusActiveFilter()
                else -> focusFirstSearchResult()
            }
        }
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            PirateFlixTvTextField(
                value = appState.searchQuery,
                onValueChange = { appState.searchQuery = it },
                label = "Rechercher un film, une série ou une personnalité",
                placeholder = if (appState.isTV) "Appuyez sur OK pour saisir puis validez sur le clavier..." else "Film, série, animé ou acteur / réalisateur / doubleur...",
                isTV = appState.isTV,
                imeAction = ImeAction.Search,
                onSubmit = { triggerSearch() },
                modifier = Modifier
                    .weight(1f)
                    .focusRequester(searchFieldFocus)
                    .onPreviewKeyEvent { ev ->
                        if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                        when (ev.key) {
                            Key.DirectionUp -> { appState.focusTopBarNonce++; true }
                            Key.DirectionDown -> { searchRowDownAction(); true }
                            else -> false
                        }
                    }
            )
            if (appState.searchQuery.isNotEmpty()) {
                PirateFlixFocusIconButton(
                    icon = Icons.Default.Close,
                    contentDescription = "Effacer la recherche",
                    modifier = Modifier.onPreviewKeyEvent { ev ->
                        if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                        when (ev.key) {
                            Key.DirectionUp -> { appState.focusTopBarNonce++; true }
                            Key.DirectionDown -> { searchRowDownAction(); true }
                            else -> false
                        }
                    },
                    onClick = {
                        appState.searchQuery = ""
                        appState.searchResults = emptyList()
                        appState.searchPeopleResults = emptyList()
                        appState.searchFilter = "all"
                        runCatching { searchFieldFocus.requestFocus() }
                    }
                )
            }
        }

        // Historique des recherches (cliquable pour relancer instantanément, navigation Haut/Bas verrouillée)
        if (hasHistory) {
            Spacer(Modifier.height(10.dp))
            val histKeyMod = Modifier.onPreviewKeyEvent { ev ->
                if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                when (ev.key) {
                    Key.DirectionUp -> { runCatching { searchFieldFocus.requestFocus() }; true }
                    Key.DirectionDown -> {
                        if (hasFilters) focusActiveFilter()
                        else focusFirstSearchResult()
                        true
                    }
                    else -> false
                }
            }
            LazyRow(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                item {
                    Text("Historique :", color = Color.White.copy(alpha = 0.65f), fontSize = 12.sp, fontWeight = FontWeight.Bold)
                }
                itemsIndexed(appState.recentSearches, key = { _, term -> "hist_$term" }) { hIdx, term ->
                    PirateFlixFocusPill(
                        text = term,
                        icon = Icons.Default.History,
                        onClick = { triggerSearch(term) },
                        modifier = (if (hIdx == 0) Modifier.focusRequester(firstHistoryFocus) else Modifier).then(histKeyMod),
                        fontSize = 12.sp,
                        horizontalPadding = 12.dp,
                        verticalPadding = 6.dp
                    )
                }
                item {
                    PirateFlixFocusPill(
                        text = "Effacer",
                        icon = Icons.Default.DeleteOutline,
                        onClick = {
                            appState.clearRecentSearches()
                            runCatching { searchFieldFocus.requestFocus() }
                        },
                        modifier = histKeyMod,
                        fontSize = 12.sp,
                        horizontalPadding = 10.dp,
                        verticalPadding = 6.dp
                    )
                }
            }
        }

        // Filtres Tout / Films / Séries / Personnalités dès qu'il y a des résultats (navigation Gauche/Droite/Haut/Bas déterministe)
        if (hasFilters) {
            Spacer(Modifier.height(10.dp))
            fun searchFilterKeyMod(idx: Int): Modifier = Modifier.onPreviewKeyEvent { ev ->
                if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                when (ev.key) {
                    Key.DirectionDown -> {
                        focusFirstSearchResult()
                        true
                    }
                    Key.DirectionUp -> {
                        if (hasHistory) runCatching { firstHistoryFocus.requestFocus() }
                        else runCatching { searchFieldFocus.requestFocus() }
                        true
                    }
                    Key.DirectionRight -> {
                        if (idx + 1 < filterKeys.size) {
                            runCatching { filterRequesters[filterKeys[idx + 1]]?.requestFocus() }
                        }
                        true
                    }
                    Key.DirectionLeft -> {
                        if (idx > 0) {
                            runCatching { filterRequesters[filterKeys[idx - 1]]?.requestFocus() }
                        }
                        true
                    }
                    else -> false
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                PirateFlixFocusPill(
                    text = "Tout (${allResults.size + peopleCount})",
                    selected = appState.searchFilter == "all",
                    onClick = { appState.searchFilter = "all" },
                    modifier = Modifier.focusRequester(filterRequesters["all"]!!).then(searchFilterKeyMod(0)),
                    fontSize = 13.sp,
                    horizontalPadding = 14.dp,
                    verticalPadding = 7.dp
                )
                PirateFlixFocusPill(
                    text = "Films ($movieCount)",
                    selected = appState.searchFilter == "movie",
                    onClick = { appState.searchFilter = "movie" },
                    modifier = Modifier.focusRequester(filterRequesters["movie"]!!).then(searchFilterKeyMod(1)),
                    fontSize = 13.sp,
                    horizontalPadding = 14.dp,
                    verticalPadding = 7.dp
                )
                PirateFlixFocusPill(
                    text = "Séries ($seriesCount)",
                    selected = appState.searchFilter == "series",
                    onClick = { appState.searchFilter = "series" },
                    modifier = Modifier.focusRequester(filterRequesters["series"]!!).then(searchFilterKeyMod(2)),
                    fontSize = 13.sp,
                    horizontalPadding = 14.dp,
                    verticalPadding = 7.dp
                )
                PirateFlixFocusPill(
                    text = "Personnalités ($peopleCount)",
                    selected = appState.searchFilter == "people",
                    onClick = { appState.searchFilter = "people" },
                    modifier = Modifier.focusRequester(filterRequesters["people"]!!).then(searchFilterKeyMod(3)),
                    fontSize = 13.sp,
                    horizontalPadding = 14.dp,
                    verticalPadding = 7.dp
                )
            }
        }

        Spacer(Modifier.height(12.dp))
        if (appState.isSearching) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = PirateFlixAccent)
            }
        } else if (filteredResults.isEmpty() && visiblePeople.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text(
                    if (appState.searchQuery.isBlank()) "Cliquez sur la barre ci-dessus, tapez un titre ou une personnalité puis validez sur le clavier."
                    else "Aucun résultat trouvé pour ce filtre.",
                    color = Color.White.copy(alpha = 0.65f)
                )
            }
        } else {
            val minColDp = ((if (appState.isTV) appState.posterCardSize.tvWidthDp else appState.posterCardSize.mobileWidthDp) + 6).dp
            val hSpace = 14.dp
            OnNonceChange(appState.homeScrollToTopNonce) {
                runCatching { searchGridState.animateScrollToItem(0) }
            }
            BoxWithConstraints(modifier = Modifier.weight(1f).fillMaxWidth()) {
                val cols = ((maxWidth + hSpace) / (minColDp + hSpace)).toInt().coerceAtLeast(if (appState.isTV) 4 else 2)
                LazyVerticalGrid(
                    state = searchGridState,
                    columns = GridCells.Fixed(cols),
                    modifier = Modifier.fillMaxSize(),
                    horizontalArrangement = Arrangement.spacedBy(hSpace),
                    verticalArrangement = Arrangement.spacedBy(18.dp),
                    contentPadding = PaddingValues(bottom = 36.dp)
                ) {
                    // PRIORITÉ AU CONTENU (Films & Séries en premier !)
                    if (filteredResults.isNotEmpty()) {
                        itemsIndexed(filteredResults, key = { _, m -> m.uniqueKey }) { idx, m ->
                            val originKey = "search::${m.uniqueKey}"
                            PosterCard(
                                item = m,
                                isTV = appState.isTV,
                                posterSize = appState.posterCardSize,
                                modifier = rememberCardRestoreFocusModifier(appState, originKey)
                                    .tvGridDpad(
                                        isTV = appState.isTV,
                                        index = idx,
                                        count = filteredResults.size,
                                        columns = cols,
                                        gridState = searchGridState,
                                        registry = searchGridRegistry,
                                        scope = scope,
                                        onUpFromTopRow = {
                                            when {
                                                hasFilters -> focusActiveFilter()
                                                hasHistory -> runCatching { firstHistoryFocus.requestFocus() }
                                                else -> runCatching { searchFieldFocus.requestFocus() }
                                            }
                                        },
                                        onDownFromBottomRow = if (visiblePeople.isNotEmpty()) {
                                            {
                                                scope.launch {
                                                    TvFocusCoordinator.markTransition(420L)
                                                    runCatching { searchGridState.animateScrollToItem(filteredResults.size) }
                                                    repeat(8) { attempt ->
                                                        if (attempt > 0) withFrameNanos {}
                                                        if (runCatching { firstPersonFocus.requestFocus() }.isSuccess) return@launch
                                                    }
                                                }
                                            }
                                        } else null
                                    ),
                                onClick = { appState.openDetail(m, originKey = originKey) },
                                onLongClick = { menuItem = m to idx }
                            )
                        }
                    }
                    // PERSONNALITÉS EN DERNIER (ou seules si le filtre « Personnalités » est sélectionné)
                    if (visiblePeople.isNotEmpty()) {
                        item(span = { androidx.compose.foundation.lazy.grid.GridItemSpan(cols) }) {
                            Column(verticalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.padding(top = if (filteredResults.isNotEmpty()) 12.dp else 0.dp)) {
                                Text(
                                    "Personnalités (${visiblePeople.size})",
                                    color = Color.White,
                                    fontWeight = FontWeight.Bold,
                                    fontSize = if (appState.isTV) 18.sp else 15.sp
                                )
                                LazyRow(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                                    itemsIndexed(visiblePeople, key = { _, p -> p.id }) { pIdx, person ->
                                        Box(
                                            modifier = (if (pIdx == 0) Modifier.focusRequester(firstPersonFocus) else Modifier)
                                                .onPreviewKeyEvent { ev ->
                                                    if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                                                    if (ev.key == Key.DirectionUp) {
                                                        if (filteredResults.isNotEmpty()) {
                                                            searchGridRegistry.launchMove(scope) {
                                                                focusGridItemSafely(filteredResults.lastIndex, searchGridState, searchGridRegistry, animate = false)
                                                            }
                                                        } else if (hasFilters) {
                                                            focusActiveFilter()
                                                        } else {
                                                            runCatching { searchFieldFocus.requestFocus() }
                                                        }
                                                        true
                                                    } else if (ev.key == Key.DirectionDown) {
                                                        true
                                                    } else false
                                                }
                                        ) {
                                            CastAvatarChip(
                                                member = person,
                                                isTV = appState.isTV,
                                                onClick = { appState.openPerson(person) }
                                            )
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    menuItem?.let { (target, targetIdx) ->
        PosterCardActionDialog(
            appState = appState,
            item = target,
            onDismiss = {
                menuItem = null
                if (appState.isTV && filteredResults.isNotEmpty()) {
                    searchGridRegistry.launchMove(scope) {
                        repeat(2) { withFrameNanos {} }
                        focusGridItemSafely(targetIdx.coerceIn(0, filteredResults.lastIndex), searchGridState, searchGridRegistry, animate = false)
                    }
                }
            }
        )
    }
}

@Composable
fun RandomPickerScreen(appState: AppState) {
    // État stocké dans AppState -> conservé intact (Films/Séries + Style + dernier tirage) au retour d'une fiche ou du lecteur !
    val filter = appState.randomFilter
    val selectedStyleKey = appState.randomSelectedStyleKey
    var showStyleDialog by remember { mutableStateOf(false) }
    val picked = appState.randomPickedItem
    var rolling by remember { mutableStateOf(false) }

    // Mémoire de session anti-répétition infinie (ID brut + ID enrichi + titre normalisé -> 0 boucle !)
    val seenIds = appState.randomSeenIds
    val seenTitles = appState.randomSeenTitles

    val scope = rememberCoroutineScope()
    val movieFilterFocus = remember { FocusRequester() }
    val seriesFilterFocus = remember { FocusRequester() }
    val styleBtnFocus = remember { FocusRequester() }
    val rollBtnFocusRequester = remember { FocusRequester() }
    val watchBtnFocusRequester = remember { FocusRequester() }
    val favBtnFocusRequester = remember { FocusRequester() }
    val likeBtnFocusRequester = remember { FocusRequester() }
    val dislikeBtnFocusRequester = remember { FocusRequester() }

    fun markSeen(raw: MetaPreview?, enriched: MetaPreview?) {
        listOfNotNull(raw, enriched).forEach { it ->
            seenIds.add(it.uniqueKey)
            seenIds.add(it.id)
            val nt = CinephileAssistant.normTitle(it.name)
            if (nt.isNotBlank()) seenTitles.add(nt)
        }
    }

    fun roll(keepRollFocus: Boolean = false) {
        if (rolling) return
        scope.launch {
            rolling = true
            val targetType = if (appState.randomFilter == "series") "series" else "movie"
            val styleKey = appState.randomSelectedStyleKey
            val hardExcluded = buildSet {
                addAll(seenIds)
                appState.favorites.forEach { add(it.uniqueKey) }
                appState.watchHistory.forEach { add(it.item.uniqueKey) }
                appState.contentRatings.values.filter { it.rating == ContentRating.DISLIKED }.forEach { add(it.key) }
            }
            fun isSeen(m: MetaPreview): Boolean {
                val nt = CinephileAssistant.normTitle(m.name)
                return hardExcluded.contains(m.uniqueKey) || hardExcluded.contains(m.id) || (nt.isNotBlank() && seenTitles.contains(nt))
            }

            val discovered = CinephileAssistant.fetchDeepRandomPool(targetType, styleKey, appState.effectiveTmdbApiKey)
            var pool = discovered.filter {
                !isSeen(it) && CinephileAssistant.matchesStyle(it, styleKey) && (!appState.activeProfileIsKidsMode || StremioClient.isAllowedInKidsMode(it))
            }
            if (pool.isEmpty()) {
                pool = appState.homeRows.flatMap { it.items }.filter {
                    val isSer = it.type == "series" || it.type == "anime"
                    val typeOk = if (targetType == "movie") !isSer else isSer
                    typeOk && !isSeen(it) && CinephileAssistant.matchesStyle(it, styleKey) && !appState.isDisliked(it)
                }.shuffled()
            }
            if (pool.isEmpty()) {
                seenIds.clear()
                seenTitles.clear()
                pool = discovered.filter { CinephileAssistant.matchesStyle(it, styleKey) && !appState.isDisliked(it) }
            }
            val rawChoice = pool.firstOrNull()
            if (rawChoice != null) {
                val enriched = StremioClient.resolveMetaPreview(appState.activeBaseURL, rawChoice.type, rawChoice.id, appState.effectiveTmdbApiKey) ?: rawChoice
                appState.randomPickedItem = enriched
                markSeen(rawChoice, enriched)
            }
            rolling = false
            if (keepRollFocus) {
                runCatching { rollBtnFocusRequester.requestFocus() }
            }
        }
    }

    OnNonceChange(appState.enterTabContentNonce) {
        if (appState.isTV && appState.selectedTab == 3) {
            runCatching {
                if (appState.randomPickedItem != null) rollBtnFocusRequester.requestFocus()
                else movieFilterFocus.requestFocus()
            }
        }
    }

    // Retour depuis la fiche détail / lecteur d'un titre tiré au sort -> reste sur ce titre + focus DIRECT sur « Nouveau tirage » !
    OnNonceChange(appState.focusRandomRollNonce) {
        if (appState.selectedTab == 3 && appState.activeDetailPreview == null && appState.activePlayback == null) {
            TvFocusCoordinator.markTransition(350L)
            kotlinx.coroutines.delay(75)
            runCatching { rollBtnFocusRequester.requestFocus() }
        }
    }

    OnNonceChange(appState.restoreFocusNonce) {
        if (appState.isTV && appState.selectedTab == 3 && appState.activeDetailPreview == null && appState.activePlayback == null) {
            TvFocusCoordinator.markTransition(300L)
            kotlinx.coroutines.delay(65)
            runCatching { rollBtnFocusRequester.requestFocus() }
        }
    }

    LaunchedEffect(Unit) { if (appState.randomPickedItem == null) roll(keepRollFocus = false) }

    val topControlsRequesters = remember { listOf(movieFilterFocus, seriesFilterFocus, styleBtnFocus, rollBtnFocusRequester) }
    val bottomActionsRequesters = remember { listOf(watchBtnFocusRequester, favBtnFocusRequester, likeBtnFocusRequester, dislikeBtnFocusRequester) }

    fun topRowDpad(pos: Int): Modifier {
        if (!appState.isTV) return Modifier
        return Modifier.onPreviewKeyEvent { ev ->
            if (ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
            when (ev.key) {
                Key.DirectionUp -> { appState.focusTopBarNonce++; true }
                Key.DirectionDown -> {
                    if (picked != null) runCatching { watchBtnFocusRequester.requestFocus() }
                    true
                }
                Key.DirectionLeft -> {
                    if (pos > 0) runCatching { topControlsRequesters[pos - 1].requestFocus() }
                    true
                }
                Key.DirectionRight -> {
                    if (pos + 1 < topControlsRequesters.size) runCatching { topControlsRequesters[pos + 1].requestFocus() }
                    true
                }
                else -> false
            }
        }
    }

    fun bottomRowDpad(pos: Int): Modifier {
        if (!appState.isTV) return Modifier
        return Modifier.onPreviewKeyEvent { ev ->
            if (ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
            when (ev.key) {
                Key.DirectionUp -> { runCatching { movieFilterFocus.requestFocus() }; true }
                Key.DirectionDown -> true
                Key.DirectionLeft -> {
                    if (pos > 0) runCatching { bottomActionsRequesters[pos - 1].requestFocus() }
                    true
                }
                Key.DirectionRight -> {
                    if (pos + 1 < bottomActionsRequesters.size) runCatching { bottomActionsRequesters[pos + 1].requestFocus() }
                    true
                }
                else -> false
            }
        }
    }

    val currentStyleLabel = CinephileAssistant.styleByKey(selectedStyleKey).label

    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(horizontal = if (appState.isTV) 42.dp else 14.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        if (!appState.isTV) {
            Text("Au hasard", color = Color.White, fontSize = 19.sp, fontWeight = FontWeight.Black)
        }
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 10.dp else 6.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            if (appState.isTV) {
                Text("Au hasard", color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Black)
                Spacer(Modifier.width(12.dp))
            }
            PirateFlixFocusPill(
                text = "Films",
                selected = filter == "movie",
                onClick = { appState.randomFilter = "movie"; roll(keepRollFocus = false) },
                modifier = Modifier.focusRequester(movieFilterFocus).then(topRowDpad(0)),
                fontSize = if (appState.isTV) 13.sp else 12.sp,
                horizontalPadding = if (appState.isTV) 14.dp else 10.dp,
                verticalPadding = if (appState.isTV) 8.dp else 6.dp
            )
            PirateFlixFocusPill(
                text = "Séries",
                selected = filter == "series",
                onClick = { appState.randomFilter = "series"; roll(keepRollFocus = false) },
                modifier = Modifier.focusRequester(seriesFilterFocus).then(topRowDpad(1)),
                fontSize = if (appState.isTV) 13.sp else 12.sp,
                horizontalPadding = if (appState.isTV) 14.dp else 10.dp,
                verticalPadding = if (appState.isTV) 8.dp else 6.dp
            )
            PirateFlixFocusPill(
                text = if (selectedStyleKey == "all") "Style ▾" else "$currentStyleLabel ▾",
                selected = selectedStyleKey != "all",
                onClick = { showStyleDialog = true },
                modifier = Modifier.focusRequester(styleBtnFocus).then(topRowDpad(2)),
                fontSize = if (appState.isTV) 13.sp else 12.sp,
                horizontalPadding = if (appState.isTV) 14.dp else 10.dp,
                verticalPadding = if (appState.isTV) 8.dp else 6.dp
            )
            Spacer(Modifier.weight(1f))
            PirateFlixFocusButton(
                text = if (rolling) "…" else if (appState.isTV) "Nouveau tirage" else "Tirage",
                icon = Icons.Default.Shuffle,
                primary = true,
                onClick = { if (!rolling) roll(keepRollFocus = true) },
                modifier = Modifier.focusRequester(rollBtnFocusRequester).then(topRowDpad(3))
            )
        }

        val item = picked
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f)
                .clip(RoundedCornerShape(18.dp))
                .background(Color(0xFF14141D))
                .padding(if (appState.isTV) 20.dp else 14.dp)
        ) {
            if (item == null) {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = PirateFlixAccent)
                }
            } else {
                Row(
                    modifier = Modifier.fillMaxSize(),
                    horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 22.dp else 14.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    AsyncImage(
                        model = item.poster ?: item.background,
                        contentDescription = item.name,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier
                            .width(if (appState.isTV) 210.dp else 118.dp)
                            .fillMaxHeight()
                            .clip(RoundedCornerShape(14.dp))
                            .then(if (!appState.isTV) Modifier.clickable { appState.openDetail(item) } else Modifier)
                    )
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight(),
                        verticalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column(
                            modifier = Modifier.weight(1f),
                            verticalArrangement = Arrangement.spacedBy(7.dp)
                        ) {
                            Text(
                                if (selectedStyleKey != "all") "${currentStyleLabel.uppercase()} • ${if (item.type == "movie") "FILM" else "SÉRIE"}"
                                else "DÉCOUVERTE • ${if (item.type == "movie") "FILM" else "SÉRIE"}",
                                color = PirateFlixAccent,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Black
                            )
                            OfficialTitleLogo(
                                item = item,
                                apiKey = appState.effectiveTmdbApiKey,
                                maxHeight = if (appState.isTV) 58.dp else 44.dp,
                                maxWidth = if (appState.isTV) 360.dp else 210.dp,
                                fallbackFontSize = if (appState.isTV) 25.sp else 18.sp
                            )
                            Text(
                                listOfNotNull(
                                    item.releaseInfo,
                                    item.imdbRating?.let { "★ $it" },
                                    item.genres.take(3).joinToString(" • ").takeIf { it.isNotBlank() }
                                ).joinToString(" • "),
                                color = Color.White.copy(alpha = 0.74f),
                                fontSize = 13.sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Text(
                                item.description?.takeIf { it.isNotBlank() } ?: "Aucun résumé disponible.",
                                color = Color.White.copy(alpha = 0.88f),
                                fontSize = 13.sp,
                                lineHeight = 18.sp,
                                maxLines = 4,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        Spacer(Modifier.height(8.dp))
                        @OptIn(ExperimentalLayoutApi::class)
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            PirateFlixFocusButton(
                                text = "Regarder",
                                icon = Icons.Default.PlayArrow,
                                primary = true,
                                modifier = Modifier.focusRequester(watchBtnFocusRequester).then(bottomRowDpad(0)),
                                onClick = { appState.openDetail(item) }
                            )
                            PirateFlixFocusButton(
                                text = if (appState.isFavorite(item)) "✓ Ma liste" else "+ Ma liste",
                                icon = if (appState.isFavorite(item)) Icons.Default.Check else Icons.Default.Add,
                                modifier = Modifier.focusRequester(favBtnFocusRequester).then(bottomRowDpad(1)),
                                onClick = { appState.toggleFavorite(item) }
                            )
                            PirateFlixFocusIconButton(
                                icon = Icons.Default.ThumbUp,
                                contentDescription = "J'aime",
                                activeColor = if (appState.isLiked(item)) Color(0xFF16A34A) else null,
                                modifier = Modifier.focusRequester(likeBtnFocusRequester).then(bottomRowDpad(2)),
                                onClick = { appState.setRating(ContentRating.LIKED, item) }
                            )
                            PirateFlixFocusIconButton(
                                icon = Icons.Default.ThumbDown,
                                contentDescription = "Je n'aime pas, autre proposition",
                                activeColor = if (appState.isDisliked(item)) Color(0xFFDC2626) else null,
                                modifier = Modifier.focusRequester(dislikeBtnFocusRequester).then(bottomRowDpad(3)),
                                onClick = {
                                    appState.setRating(ContentRating.DISLIKED, item)
                                    if (appState.isDisliked(item)) roll(keepRollFocus = false)
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    // Sélecteur de Style D-Pad verrouillé (Freebox Pop / Android TV : la bulle blanche suit 1 par 1 sans jamais devoir remonter/redescendre !)
    if (showStyleDialog) {
        val styles = CinephileAssistant.styles
        val initialIdx = styles.indexOfFirst { it.key == selectedStyleKey }.coerceAtLeast(0)
        val styleListState = rememberLazyListState(initialFirstVisibleItemIndex = (initialIdx - 2).coerceAtLeast(0))
        val styleRequesters = remember(styles.size) { List(styles.size) { FocusRequester() } }
        val closeBtnFocus = remember { FocusRequester() }

        fun dismissStylePicker() {
            showStyleDialog = false
            if (appState.isTV) {
                scope.launch {
                    withFrameNanos {}
                    runCatching { styleBtnFocus.requestFocus() }
                }
            }
        }

        LaunchedEffect(Unit) {
            if (appState.isTV && styles.isNotEmpty()) {
                styleListState.scrollToItem((initialIdx - 2).coerceAtLeast(0))
                withFrameNanos {}
                runCatching { styleRequesters[initialIdx].requestFocus() }
            }
        }

        Dialog(onDismissRequest = { dismissStylePicker() }) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(18.dp))
                    .background(Color(0xFF121824))
                    .border(1.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(18.dp))
                    .padding(18.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Text(
                    "Choisir un style (${if (filter == "series") "Séries" else "Films"})",
                    color = Color.White,
                    fontSize = 18.sp,
                    fontWeight = FontWeight.Black
                )
                TvNoBringIntoView(enabled = appState.isTV) {
                    LazyColumn(
                        state = styleListState,
                        verticalArrangement = Arrangement.spacedBy(6.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(max = 360.dp)
                    ) {
                        itemsIndexed(styles, key = { _, it -> it.key }) { idx, opt ->
                            PirateFlixFocusPill(
                                text = opt.label,
                                selected = selectedStyleKey == opt.key,
                                onClick = {
                                    appState.randomSelectedStyleKey = opt.key
                                    dismissStylePicker()
                                    roll(keepRollFocus = false)
                                },
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .focusRequester(styleRequesters[idx])
                                    .onPreviewKeyEvent { ev ->
                                        if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                                        when (ev.key) {
                                            Key.DirectionUp -> {
                                                val prev = idx - 1
                                                if (prev >= 0) {
                                                    scope.launch {
                                                        styleListState.animateScrollToItem((prev - 2).coerceAtLeast(0))
                                                        withFrameNanos {}
                                                        runCatching { styleRequesters[prev].requestFocus() }
                                                    }
                                                }
                                                true
                                            }
                                            Key.DirectionDown -> {
                                                val next = idx + 1
                                                if (next < styles.size) {
                                                    scope.launch {
                                                        styleListState.animateScrollToItem((next - 2).coerceAtLeast(0))
                                                        withFrameNanos {}
                                                        runCatching { styleRequesters[next].requestFocus() }
                                                    }
                                                } else {
                                                    runCatching { closeBtnFocus.requestFocus() }
                                                }
                                                true
                                            }
                                            Key.Back, Key.Escape -> { dismissStylePicker(); true }
                                            else -> false
                                        }
                                    }
                            )
                        }
                    }
                }
                Row(modifier = Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                    PirateFlixFocusPill(
                        text = "Fermer",
                        onClick = { dismissStylePicker() },
                        modifier = Modifier
                            .focusRequester(closeBtnFocus)
                            .onPreviewKeyEvent { ev ->
                                if (appState.isTV && ev.type == KeyEventType.KeyDown && ev.key == Key.DirectionUp && styles.isNotEmpty()) {
                                    scope.launch {
                                        val last = styles.lastIndex
                                        styleListState.animateScrollToItem((last - 2).coerceAtLeast(0))
                                        withFrameNanos {}
                                        runCatching { styleRequesters[last].requestFocus() }
                                    }
                                    true
                                } else false
                            }
                    )
                }
            }
        }
    }
}

@Composable
fun CineChatScreen(appState: AppState) {
    val context = LocalContext.current
    var picked by remember { mutableStateOf<MetaPreview?>(null) }
    var pickedRuntime by remember { mutableIntStateOf(0) }
    var pickedAiPitch by remember { mutableStateOf("") }
    var pickedAlternatives by remember { mutableStateOf<List<CinephileAlternative>>(emptyList()) }
    var aiStatus by remember { mutableStateOf("Parlez ou écrivez votre envie (genre, durée, époque, pépite…) : CinéChat vous conseille à voix haute !") }
    var aiTranscript by remember { mutableStateOf("") }
    var aiTextInput by remember { mutableStateOf("") }
    var aiCtx by remember { mutableStateOf(CinephileQueryContext(type = "movie")) }
    var isSpeaking by remember { mutableStateOf(false) }
    var lastSpokenPitch by remember { mutableStateOf("") }
    var loading by remember { mutableStateOf(false) }

    val aiExcludedIds = remember { mutableSetOf<String>() }
    val aiExcludedTitles = remember { mutableSetOf<String>() }
    val scope = rememberCoroutineScope()

    val micBtnFocus = remember { FocusRequester() }
    val replayBtnFocus = remember { FocusRequester() }
    val voiceAutoFocus = remember { FocusRequester() }
    val anotherBtnFocus = remember { FocusRequester() }
    val watchBtnFocus = remember { FocusRequester() }
    val favBtnFocus = remember { FocusRequester() }
    val cardAnotherBtnFocus = remember { FocusRequester() }
    val likeBtnFocus = remember { FocusRequester() }
    val dislikeBtnFocus = remember { FocusRequester() }
    val firstAltFocus = remember { FocusRequester() }
    val firstSampleFocus = remember { FocusRequester() }

    // Moteur Voix Naturelle HD (Microsoft Edge Neural TTS v2 direct -> secours Android TTS)
    var ttsEngine by remember { mutableStateOf<TextToSpeech?>(null) }
    var ttsReady by remember { mutableStateOf(false) }
    var neuralPlayer by remember { mutableStateOf<MediaPlayer?>(null) }
    var speechJob by remember { mutableStateOf<Job?>(null) }

    fun stopVoice() {
        speechJob?.cancel()
        speechJob = null
        runCatching {
            neuralPlayer?.stop()
            neuralPlayer?.release()
        }
        neuralPlayer = null
        runCatching { ttsEngine?.stop() }
        isSpeaking = false
    }

    DisposableEffect(Unit) {
        var engine: TextToSpeech? = null
        engine = TextToSpeech(context.applicationContext) { status ->
            if (status == TextToSpeech.SUCCESS) {
                runCatching { engine?.language = Locale.FRENCH }
                ttsReady = true
            }
        }
        ttsEngine = engine
        onDispose {
            stopVoice()
            runCatching { engine?.shutdown() }
            ttsEngine = null
        }
    }

    fun speakNaturalFrench(text: String, force: Boolean = false) {
        val clean = text.replace(Regex("\\s+"), " ").trim()
        if (clean.isBlank()) return
        lastSpokenPitch = clean
        stopVoice()
        if (!force && !appState.cinechatAutoVoice) return
        val voiceId = appState.neuralTtsVoice.takeIf { it.isNotBlank() && it != "fr-FR-HenriNeural" }
            ?: "fr-FR-VivienneMultilingualNeural"
        isSpeaking = true
        speechJob = scope.launch {
            val mp3Bytes = withContext(Dispatchers.IO) {
                runCatching { EdgeNeuralTtsClient.synthesizeBlocking(clean.take(360), voiceId, 1.02f) }.getOrNull()
            }
            if (mp3Bytes != null && mp3Bytes.size >= 128) {
                val tmp = withContext(Dispatchers.IO) {
                    File.createTempFile("cinechat_tts_", ".mp3", context.cacheDir).apply {
                        writeBytes(mp3Bytes)
                    }
                }
                val mp = MediaPlayer()
                neuralPlayer = mp
                runCatching {
                    mp.setDataSource(tmp.absolutePath)
                    mp.setOnCompletionListener {
                        isSpeaking = false
                        runCatching { tmp.delete() }
                    }
                    mp.setOnErrorListener { _, _, _ ->
                        isSpeaking = false
                        runCatching { tmp.delete() }
                        true
                    }
                    mp.prepare()
                    mp.start()
                }.onFailure {
                    isSpeaking = false
                    runCatching { tmp.delete() }
                }
            } else if (ttsReady && ttsEngine != null) {
                runCatching {
                    ttsEngine?.stop()
                    ttsEngine?.setSpeechRate(1.0f)
                    ttsEngine?.speak(clean, TextToSpeech.QUEUE_FLUSH, null, "cinechat_${System.currentTimeMillis()}")
                }
            } else {
                isSpeaking = false
            }
        }
    }

    fun selectAlternative(alt: CinephileAlternative) {
        stopVoice()
        picked = alt.preview
        pickedRuntime = alt.runtimeMinutes
        pickedAiPitch = alt.pitch
        pickedAlternatives = pickedAlternatives.filterNot { it.preview.uniqueKey == alt.preview.uniqueKey }
        aiExcludedIds.add(alt.preview.uniqueKey)
        aiExcludedIds.add(alt.preview.id)
        val nt = CinephileAssistant.normTitle(alt.preview.name)
        if (nt.isNotBlank()) aiExcludedTitles.add(nt)
        aiStatus = "Autre choix ciblé pour votre demande :"
        speakNaturalFrench(alt.pitch)
    }

    fun runAiQuery(rawText: String) {
        val q = rawText.trim()
        if (q.isBlank() || loading) return
        val qNorm = q.lowercase()
        val isJustNext = Regex("\\b(un autre|une autre|autre chose|pas celui|pas celle|déjà vu|deja vu|suivant|prochain|encore un|autre proposition|change|non autre)\\b").containsMatchIn(qNorm) && qNorm.length < 48
        if (isJustNext && pickedAlternatives.isNotEmpty()) {
            selectAlternative(pickedAlternatives.first())
            return
        }
        stopVoice()
        aiTranscript = q
        aiStatus = "CinéChat fouille sa vidéothèque…"
        scope.launch {
            loading = true
            val parsed = CinephileAssistant.parseFrenchVoiceQuery(q, aiCtx, defaultType = aiCtx.type ?: "movie")
            aiCtx = parsed
            val disliked = appState.contentRatings.values.filter { it.rating == ContentRating.DISLIKED }.map { it.key }.toSet()
            val res = CinephileAssistant.findRecommendation(
                ctx = parsed,
                apiKey = appState.effectiveTmdbApiKey,
                baseUrl = appState.activeBaseURL,
                excludedIds = aiExcludedIds + disliked,
                excludedTitles = aiExcludedTitles,
                kidsMode = appState.activeProfileIsKidsMode
            )
            if (res == null) {
                val msg = "Je n'ai pas trouvé de nouveau titre exact pour ces critères. Essayez d'élargir un peu le style ou la durée."
                aiStatus = msg
                pickedAlternatives = emptyList()
                speakNaturalFrench(msg)
            } else {
                picked = res.preview
                pickedRuntime = res.runtimeMinutes
                pickedAiPitch = res.pitch
                pickedAlternatives = res.alternatives
                aiStatus = if (res.criteriaSummary.isNotBlank()) "Critères compris : ${res.criteriaSummary}" else "Voici ma recommandation CinéChat :"
                aiExcludedIds.add(res.preview.uniqueKey)
                aiExcludedIds.add(res.preview.id)
                val nt = CinephileAssistant.normTitle(res.preview.name)
                if (nt.isNotBlank()) aiExcludedTitles.add(nt)
                speakNaturalFrench(res.pitch)
            }
            loading = false
        }
    }

    val voiceLauncher = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        if (result.resultCode == Activity.RESULT_OK) {
            val spoken = result.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()?.trim()
            if (!spoken.isNullOrBlank()) {
                runAiQuery(spoken)
            } else {
                aiStatus = "Je n'ai pas bien entendu. Appuyez sur Parler pour réessayer."
            }
        }
    }

    fun launchVoiceInput() {
        stopVoice()
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            putExtra(RecognizerIntent.EXTRA_LANGUAGE, "fr-FR")
            putExtra(RecognizerIntent.EXTRA_PROMPT, "Décrivez le film ou la série que vous voulez voir…")
        }
        runCatching { voiceLauncher.launch(intent) }.onFailure {
            aiStatus = "Micro système indisponible sur cet appareil : utilisez les suggestions ou le champ texte."
        }
    }

    OnNonceChange(appState.enterTabContentNonce) {
        if (appState.isTV && appState.selectedTab == 7) {
            runCatching { micBtnFocus.requestFocus() }
        }
    }

    val bottomBtns = remember { listOf(watchBtnFocus, favBtnFocus, cardAnotherBtnFocus, likeBtnFocus, dislikeBtnFocus) }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(horizontal = if (appState.isTV) 42.dp else 14.dp, vertical = 10.dp),
        verticalArrangement = Arrangement.spacedBy(if (appState.isTV) 10.dp else 8.dp)
    ) {
        // En-tête CinéChat + contrôle Voix auto + Autre
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Text(
                "🍿 CinéChat",
                color = Color.White,
                fontSize = if (appState.isTV) 22.sp else 19.sp,
                fontWeight = FontWeight.Black
            )
            Spacer(Modifier.weight(1f))
            PirateFlixFocusPill(
                text = if (appState.cinechatAutoVoice) "🔊 Voix auto" else "🔇 Voix off",
                selected = appState.cinechatAutoVoice,
                onClick = {
                    appState.cinechatAutoVoice = !appState.cinechatAutoVoice
                    appState.saveSettings()
                    if (!appState.cinechatAutoVoice) stopVoice()
                    else if (lastSpokenPitch.isNotBlank()) speakNaturalFrench(lastSpokenPitch, force = true)
                },
                modifier = Modifier
                    .focusRequester(voiceAutoFocus)
                    .onPreviewKeyEvent { ev ->
                        if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                        when (ev.key) {
                            Key.DirectionUp -> { appState.focusTopBarNonce++; true }
                            Key.DirectionLeft -> true
                            Key.DirectionRight -> { runCatching { anotherBtnFocus.requestFocus() }; true }
                            Key.DirectionDown -> { runCatching { micBtnFocus.requestFocus() }; true }
                            else -> false
                        }
                    },
                fontSize = if (appState.isTV) 12.5.sp else 11.5.sp,
                horizontalPadding = 10.dp,
                verticalPadding = 6.dp
            )
            PirateFlixFocusButton(
                text = if (loading) "…" else "Autre",
                icon = Icons.Default.Shuffle,
                primary = true,
                onClick = {
                    if (!loading) runAiQuery(if (aiCtx.lastQuery.isNotBlank()) "Un autre" else "Un excellent film culte surprenant")
                },
                modifier = Modifier
                    .focusRequester(anotherBtnFocus)
                    .onPreviewKeyEvent { ev ->
                        if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                        when (ev.key) {
                            Key.DirectionUp -> { appState.focusTopBarNonce++; true }
                            Key.DirectionLeft -> { runCatching { voiceAutoFocus.requestFocus() }; true }
                            Key.DirectionRight -> true
                            Key.DirectionDown -> {
                                if (lastSpokenPitch.isNotBlank()) runCatching { replayBtnFocus.requestFocus() }
                                else runCatching { micBtnFocus.requestFocus() }
                                true
                            }
                            else -> false
                        }
                    }
            )
        }

        // Dock vocal + texte 1 ligne
        Column(
            modifier = Modifier
                .fillMaxWidth()
                .clip(RoundedCornerShape(14.dp))
                .background(AppBrandTheme.accentSelectedBg)
                .border(1.dp, PirateFlixAccent.copy(alpha = 0.45f), RoundedCornerShape(14.dp))
                .padding(horizontal = if (appState.isTV) 14.dp else 10.dp, vertical = if (appState.isTV) 10.dp else 8.dp),
            verticalArrangement = Arrangement.spacedBy(5.dp)
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.fillMaxWidth()
            ) {
                PirateFlixFocusButton(
                    text = if (appState.isTV) "🎙️ Parler à CinéChat" else "Parler",
                    icon = Icons.Default.Mic,
                    primary = true,
                    modifier = Modifier
                        .focusRequester(micBtnFocus)
                        .onPreviewKeyEvent { ev ->
                            if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                            when (ev.key) {
                                Key.DirectionUp -> { runCatching { voiceAutoFocus.requestFocus() }; true }
                                Key.DirectionLeft -> true
                                Key.DirectionRight -> {
                                    if (lastSpokenPitch.isNotBlank()) runCatching { replayBtnFocus.requestFocus() }
                                    else runCatching { anotherBtnFocus.requestFocus() }
                                    true
                                }
                                Key.DirectionDown -> {
                                    if (picked != null) runCatching { watchBtnFocus.requestFocus() }
                                    else runCatching { firstSampleFocus.requestFocus() }
                                    true
                                }
                                else -> false
                            }
                        },
                    onClick = { launchVoiceInput() }
                )
                if (lastSpokenPitch.isNotBlank()) {
                    PirateFlixFocusPill(
                        text = if (isSpeaking) "⏹️" else "🔊",
                        selected = isSpeaking,
                        onClick = { if (isSpeaking) stopVoice() else speakNaturalFrench(lastSpokenPitch, force = true) },
                        modifier = Modifier
                            .focusRequester(replayBtnFocus)
                            .onPreviewKeyEvent { ev ->
                                if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                                when (ev.key) {
                                    Key.DirectionLeft -> { runCatching { micBtnFocus.requestFocus() }; true }
                                    Key.DirectionRight -> { runCatching { anotherBtnFocus.requestFocus() }; true }
                                    Key.DirectionUp -> { runCatching { anotherBtnFocus.requestFocus() }; true }
                                    Key.DirectionDown -> {
                                        if (picked != null) runCatching { watchBtnFocus.requestFocus() }
                                        else runCatching { firstSampleFocus.requestFocus() }
                                        true
                                    }
                                    else -> false
                                }
                            },
                        fontSize = 12.sp,
                        horizontalPadding = 10.dp,
                        verticalPadding = 6.dp
                    )
                }
                if (!appState.isTV) {
                    OutlinedTextField(
                        value = aiTextInput,
                        onValueChange = { aiTextInput = it },
                        singleLine = true,
                        placeholder = { Text("Ex : horreur < 2h niche…", fontSize = 12.sp) },
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Send),
                        keyboardActions = KeyboardActions(onSend = {
                            if (aiTextInput.isNotBlank()) {
                                val q = aiTextInput
                                aiTextInput = ""
                                runAiQuery(q)
                            }
                        }),
                        colors = OutlinedTextFieldDefaults.colors(
                            focusedTextColor = Color.White,
                            unfocusedTextColor = Color.White,
                            focusedBorderColor = PirateFlixAccent,
                            unfocusedBorderColor = Color.White.copy(alpha = 0.25f)
                        ),
                        modifier = Modifier.weight(1f)
                    )
                } else {
                    Text(
                        if (aiTranscript.isNotBlank()) "« $aiTranscript » — $aiStatus" else aiStatus,
                        color = Color.White.copy(alpha = 0.88f),
                        fontSize = 13.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f)
                    )
                }
            }
            if (!appState.isTV) {
                Text(
                    if (aiTranscript.isNotBlank()) "« $aiTranscript » • $aiStatus" else aiStatus,
                    color = Color.White.copy(alpha = 0.80f),
                    fontSize = 11.5.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }

        // Zone recommandation plein écran (0 défilement requis)
        val item = picked
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .weight(1f)
                .clip(RoundedCornerShape(18.dp))
                .background(Color(0xFF14141D))
                .padding(if (appState.isTV) 20.dp else 14.dp)
        ) {
            if (loading && item == null) {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(color = PirateFlixAccent)
                }
            } else if (item == null) {
                Column(
                    modifier = Modifier.fillMaxSize(),
                    verticalArrangement = Arrangement.Center,
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Text("🍿🎙️", fontSize = 34.sp)
                    Spacer(Modifier.height(8.dp))
                    Text("Que regardez-vous ce soir ?", color = Color.White, fontSize = 18.sp, fontWeight = FontWeight.Black)
                    Spacer(Modifier.height(6.dp))
                    Text(
                        "Appuyez sur Parler ou choisissez une envie rapide :",
                        color = Color.White.copy(alpha = 0.74f),
                        fontSize = 13.sp
                    )
                    Spacer(Modifier.height(14.dp))
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        PirateFlixFocusPill(
                            text = "👻 Horreur < 2h niche",
                            onClick = { runAiQuery("Film d'horreur de moins de 2h classique et de niche") },
                            modifier = Modifier.focusRequester(firstSampleFocus).onPreviewKeyEvent { ev ->
                                if (appState.isTV && ev.type == KeyEventType.KeyDown && ev.key == Key.DirectionUp) {
                                    runCatching { micBtnFocus.requestFocus() }; true
                                } else false
                            },
                            fontSize = 12.sp, horizontalPadding = 12.dp, verticalPadding = 8.dp
                        )
                        PirateFlixFocusPill(
                            text = "🥊 Boxe / Action culte",
                            onClick = { runAiQuery("Film de boxe culte des années 70 ou 80") },
                            modifier = Modifier.onPreviewKeyEvent { ev ->
                                if (appState.isTV && ev.type == KeyEventType.KeyDown && ev.key == Key.DirectionUp) {
                                    runCatching { micBtnFocus.requestFocus() }; true
                                } else false
                            },
                            fontSize = 12.sp, horizontalPadding = 12.dp, verticalPadding = 8.dp
                        )
                        if (appState.isTV) {
                            PirateFlixFocusPill(
                                text = "🚀 Série SF culte",
                                onClick = { runAiQuery("Série de science-fiction culte") },
                                modifier = Modifier.onPreviewKeyEvent { ev ->
                                    if (appState.isTV && ev.type == KeyEventType.KeyDown && ev.key == Key.DirectionUp) {
                                        runCatching { micBtnFocus.requestFocus() }; true
                                    } else false
                                },
                                fontSize = 12.sp, horizontalPadding = 12.dp, verticalPadding = 8.dp
                            )
                        }
                    }
                }
            } else {
                Row(
                    modifier = Modifier.fillMaxSize(),
                    horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 22.dp else 14.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    AsyncImage(
                        model = item.poster ?: item.background,
                        contentDescription = item.name,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier
                            .width(if (appState.isTV) 210.dp else 118.dp)
                            .fillMaxHeight()
                            .clip(RoundedCornerShape(14.dp))
                            .then(if (!appState.isTV) Modifier.clickable { stopVoice(); appState.openDetail(item) } else Modifier)
                    )
                    Column(
                        modifier = Modifier
                            .weight(1f)
                            .fillMaxHeight(),
                        verticalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column(
                            modifier = Modifier.weight(1f),
                            verticalArrangement = Arrangement.spacedBy(7.dp)
                        ) {
                            Text(
                                "🍿 CINÉCHAT • ${if (item.type == "movie") "FILM" else "SÉRIE"}",
                                color = PirateFlixAccent,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Black
                            )
                            OfficialTitleLogo(
                                item = item,
                                apiKey = appState.effectiveTmdbApiKey,
                                maxHeight = if (appState.isTV) 56.dp else 42.dp,
                                maxWidth = if (appState.isTV) 360.dp else 210.dp,
                                fallbackFontSize = if (appState.isTV) 24.sp else 18.sp
                            )
                            val rtBadge = CinephileAssistant.formatDuration(pickedRuntime).takeIf { it.isNotBlank() }
                            Text(
                                listOfNotNull(
                                    item.releaseInfo,
                                    rtBadge,
                                    item.imdbRating?.let { "★ $it" },
                                    item.genres.take(3).joinToString(" • ").takeIf { it.isNotBlank() }
                                ).joinToString(" • "),
                                color = Color.White.copy(alpha = 0.74f),
                                fontSize = 13.sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis
                            )
                            Text(
                                pickedAiPitch.takeIf { it.isNotBlank() } ?: item.description ?: "",
                                color = Color.White.copy(alpha = 0.90f),
                                fontSize = 13.sp,
                                lineHeight = 18.sp,
                                maxLines = 4,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                        Spacer(Modifier.height(8.dp))
                        @OptIn(ExperimentalLayoutApi::class)
                        FlowRow(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            verticalArrangement = Arrangement.spacedBy(8.dp),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            fun cardDpad(pos: Int): Modifier = if (!appState.isTV) Modifier else Modifier.onPreviewKeyEvent { ev ->
                                if (ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                                when (ev.key) {
                                    Key.DirectionUp -> {
                                        if (pos >= 2) runCatching { anotherBtnFocus.requestFocus() }
                                        else runCatching { micBtnFocus.requestFocus() }
                                        true
                                    }
                                    Key.DirectionDown -> {
                                        if (pickedAlternatives.isNotEmpty()) runCatching { firstAltFocus.requestFocus() }
                                        true
                                    }
                                    Key.DirectionLeft -> { if (pos > 0) runCatching { bottomBtns[pos - 1].requestFocus() }; true }
                                    Key.DirectionRight -> { if (pos + 1 < bottomBtns.size) runCatching { bottomBtns[pos + 1].requestFocus() }; true }
                                    else -> false
                                }
                            }
                            PirateFlixFocusButton(
                                text = "Regarder",
                                icon = Icons.Default.PlayArrow,
                                primary = true,
                                modifier = Modifier.focusRequester(watchBtnFocus).then(cardDpad(0)),
                                onClick = { stopVoice(); appState.openDetail(item) }
                            )
                            PirateFlixFocusButton(
                                text = if (appState.isFavorite(item)) "✓ Ma liste" else "+ Ma liste",
                                icon = if (appState.isFavorite(item)) Icons.Default.Check else Icons.Default.Add,
                                modifier = Modifier.focusRequester(favBtnFocus).then(cardDpad(1)),
                                onClick = { appState.toggleFavorite(item) }
                            )
                            PirateFlixFocusButton(
                                text = if (loading) "…" else "Autre",
                                icon = Icons.Default.Shuffle,
                                modifier = Modifier.focusRequester(cardAnotherBtnFocus).then(cardDpad(2)),
                                onClick = {
                                    if (!loading) runAiQuery(if (aiCtx.lastQuery.isNotBlank()) "Un autre" else "Un excellent film culte surprenant")
                                }
                            )
                            PirateFlixFocusIconButton(
                                icon = Icons.Default.ThumbUp,
                                contentDescription = "J'aime",
                                activeColor = if (appState.isLiked(item)) Color(0xFF16A34A) else null,
                                modifier = Modifier.focusRequester(likeBtnFocus).then(cardDpad(3)),
                                onClick = { appState.setRating(ContentRating.LIKED, item) }
                            )
                            PirateFlixFocusIconButton(
                                icon = Icons.Default.ThumbDown,
                                contentDescription = "Je n'aime pas, autre proposition",
                                activeColor = if (appState.isDisliked(item)) Color(0xFFDC2626) else null,
                                modifier = Modifier.focusRequester(dislikeBtnFocus).then(cardDpad(4)),
                                onClick = {
                                    appState.setRating(ContentRating.DISLIKED, item)
                                    if (appState.isDisliked(item)) runAiQuery("Un autre")
                                }
                            )
                        }
                        if (pickedAlternatives.isNotEmpty()) {
                            Spacer(Modifier.height(6.dp))
                            LazyRow(
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                verticalAlignment = Alignment.CenterVertically,
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                item {
                                    Text(
                                        "Autres choix :",
                                        color = Color.White.copy(alpha = 0.65f),
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.Bold
                                    )
                                }
                                itemsIndexed(pickedAlternatives, key = { _, a -> a.preview.uniqueKey }) { altIdx, alt ->
                                    PirateFlixFocusPill(
                                        text = "${alt.preview.name} (${if (alt.preview.type == "series") "Série" else "Film"})",
                                        selected = false,
                                        onClick = { selectAlternative(alt) },
                                        modifier = (if (altIdx == 0) Modifier.focusRequester(firstAltFocus) else Modifier)
                                            .onPreviewKeyEvent { ev ->
                                                if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                                                when (ev.key) {
                                                    Key.DirectionUp -> { runCatching { watchBtnFocus.requestFocus() }; true }
                                                    Key.DirectionDown -> true
                                                    else -> false
                                                }
                                            },
                                        fontSize = if (appState.isTV) 11.5.sp else 11.sp,
                                        horizontalPadding = 10.dp,
                                        verticalPadding = 5.dp
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
