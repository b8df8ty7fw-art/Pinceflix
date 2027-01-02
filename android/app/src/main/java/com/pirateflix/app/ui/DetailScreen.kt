package com.pirateflix.app.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import coil.request.ImageRequest
import coil.size.Precision
import com.pirateflix.app.data.*
import com.pirateflix.app.store.AppState
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

@Composable
fun DetailScreen(appState: AppState, preview: MetaPreview, autoResumeEpId: String? = null) {
    var detail by remember(preview.uniqueKey) { mutableStateOf<MetaDetail?>(null) }
    var isLoading by remember(preview.uniqueKey) { mutableStateOf(true) }
    var streams by remember(preview.uniqueKey) { mutableStateOf<List<StremioStream>>(emptyList()) }
    var subtitles by remember(preview.uniqueKey) { mutableStateOf<List<StremioSubtitle>>(emptyList()) }
    var selectedSeason by remember(preview.uniqueKey) { mutableIntStateOf(1) }
    var selectedEpisodeId by remember(preview.uniqueKey) { mutableStateOf<String?>(autoResumeEpId) }
    var showSources by remember(preview.uniqueKey) { mutableStateOf(false) }
    var showWatchParty by remember(preview.uniqueKey) { mutableStateOf(false) }
    var pendingAutoLaunch by remember(preview.uniqueKey) { mutableStateOf(false) }
    var unavailableLangMessage by remember(preview.uniqueKey) { mutableStateOf<String?>(null) }
    var showUnavailableDialog by remember(preview.uniqueKey) { mutableStateOf(false) }
    var credits by remember(preview.uniqueKey) { mutableStateOf<List<CastMember>>(emptyList()) }
    var sagaResult by remember(preview.uniqueKey) { mutableStateOf<StremioClient.SagaResult?>(null) }
    var sagaStoryOrder by remember(preview.uniqueKey) { mutableStateOf(false) }
    var similarRecs by remember(preview.uniqueKey) { mutableStateOf<List<MetaPreview>>(emptyList()) }
    var similarMenuTarget by remember(preview.uniqueKey) { mutableStateOf<MetaPreview?>(null) }
    var translatedByEpId by remember(preview.uniqueKey) { mutableStateOf<Map<String, VideoEpisode>>(emptyMap()) }
    var trailerBundle by remember(preview.uniqueKey) { mutableStateOf<TrailerBundle?>(null) }
    var trailerLoading by remember(preview.uniqueKey) { mutableStateOf(false) }
    var trailerNotice by remember(preview.uniqueKey) { mutableStateOf<String?>(null) }

    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val detailScrollState = rememberScrollState()
    val seasonListState = rememberLazyListState()
    val episodeRowState = rememberLazyListState()
    val castRowState = rememberLazyListState()
    val sagaRowState = rememberLazyListState()
    val recRowState = rememberLazyListState()
    val playFocusRequester = remember { FocusRequester() }
    val activeSeasonFocus = remember { FocusRequester() }
    val sagaSortFocus = remember { FocusRequester() }
    val castRegistry = remember(preview.uniqueKey) { TvFocusRegistry() }
    val episodeRegistry = remember(preview.uniqueKey) { TvFocusRegistry() }
    val sagaRegistry = remember(preview.uniqueKey) { TvFocusRegistry() }
    val recRegistry = remember(preview.uniqueKey) { TvFocusRegistry() }
    var lastFocusedEpisodeIdx by remember(preview.uniqueKey) { mutableIntStateOf(0) }
    var lastFocusedSagaIdx by remember(preview.uniqueKey) { mutableIntStateOf(0) }
    var lastFocusedRecIdx by remember(preview.uniqueKey) { mutableIntStateOf(0) }
    var didInitialEpisodeScroll by remember(preview.uniqueKey) { mutableStateOf(false) }

    val allEpisodes = remember(detail) {
        (detail?.videos ?: emptyList()).sortedWith(
            compareBy<VideoEpisode>(
                { val s = it.season ?: 999; if (s == 0) 9998 else s },
                { it.episode ?: 999 }
            )
        )
    }
    val seasons = remember(allEpisodes) {
        val raw = allEpisodes.mapNotNull { it.season }.distinct().sorted()
        raw.filter { it > 0 } + raw.filter { it == 0 }
    }
    val linearEpisodes = remember(allEpisodes, translatedByEpId) {
        allEpisodes.map { translatedByEpId[it.id] ?: it }
    }
    val seasonFirstIndexMap = remember(linearEpisodes) {
        val m = HashMap<Int, Int>()
        linearEpisodes.forEachIndexed { idx, ep ->
            val s = ep.season ?: 1
            if (!m.containsKey(s)) m[s] = idx
        }
        m
    }
    val currentEpObj = remember(allEpisodes, selectedEpisodeId) {
        allEpisodes.firstOrNull { it.id == selectedEpisodeId }
    }
    val resumeSeconds = remember(appState.watchHistory, preview.uniqueKey, selectedEpisodeId, detail?.streamId) {
        val altIds = listOfNotNull(detail?.streamId?.takeIf { it.isNotBlank() && it != preview.id })
        appState.savedPositionSeconds(preview.uniqueKey, selectedEpisodeId, altIds, detail?.name ?: preview.name)
    }

    fun launchPlayer(startIdx: Int, resume: Boolean) {
        if (streams.isEmpty()) return
        val safeIdx = startIdx.coerceIn(0, streams.lastIndex)
        val enrichedRaw = detail?.toPreview() ?: preview
        val resolvedOrig = detail?.originalLanguage ?: preview.originalLanguage
        val enriched = if (enrichedRaw.originalLanguage.isNullOrBlank() && !resolvedOrig.isNullOrBlank()) {
            enrichedRaw.copy(originalLanguage = resolvedOrig)
        } else {
            enrichedRaw
        }
        val localizedEpisodes = allEpisodes.map { translatedByEpId[it.id] ?: it }
        val localizedCurrent = selectedEpisodeId?.let { id -> localizedEpisodes.firstOrNull { it.id == id } } ?: currentEpObj
        val title = if (localizedCurrent != null) "${enriched.name} — ${localizedCurrent.displayTitle}" else enriched.name
        appState.activePlayback = PlaybackRequest(
            preview = enriched,
            streams = streams,
            startIndex = safeIdx,
            subtitles = subtitles,
            selectedSubtitle = subtitles.firstOrNull { it.isFrench } ?: subtitles.firstOrNull(),
            title = title,
            episodeId = selectedEpisodeId,
            episodeTitle = localizedCurrent?.displayTitle,
            allEpisodes = localizedEpisodes,
            startAtSeconds = if (resume) resumeSeconds else 0.0,
            canonicalContentId = detail?.streamId?.takeIf { it.startsWith("tt") }
        )
    }

    suspend fun loadStreamsFor(targetId: String, season: Int?, episode: Int?, autoPlayNow: Boolean) {
        val base = appState.activeBaseURL ?: return
        isLoading = true
        if (appState.autoReadSubtitles) {
            com.pirateflix.app.data.TalkBackSubtitleEngine.warmUpNeuralServer()
        }
        val candidates = mutableListOf(targetId)
        val streamBase = detail?.streamId
        if (!streamBase.isNullOrBlank() && season != null && episode != null) {
            val alt = "$streamBase:$season:$episode"
            if (!candidates.contains(alt)) candidates.add(alt)
        } else if (!streamBase.isNullOrBlank() && !candidates.contains(streamBase)) {
            candidates.add(streamBase)
        }
        val subIdFirst = candidates.firstOrNull { it.startsWith("tt") } ?: candidates.first()
        // Parallélisation complète : sous-titres lancés en même temps que les flux (0 ms d'attente supplémentaire !)
        val subJob = scope.launch {
            val s = StremioClient.fetchSubtitles(base, preview.type, subIdFirst)
            if (s.isNotEmpty()) subtitles = s
        }
        var foundStreams = emptyList<StremioStream>()
        var winningId = candidates.first()
        for (cid in candidates) {
            val res = StremioClient.fetchStreams(base, preview.type, cid)
            if (res.isNotEmpty()) {
                foundStreams = res
                winningId = cid
                break
            }
        }
        // Si les sous-titres sont déjà prêts on les utilise aussitôt, sinon on attend au plus 250 ms (jamais 2,2 s !)
        if (subtitles.isEmpty()) {
            withTimeoutOrNull(250L) { subJob.join() }
        }
        if (subtitles.isEmpty() && winningId != subIdFirst) {
            scope.launch {
                val s2 = StremioClient.fetchSubtitles(base, preview.type, winningId)
                if (s2.isNotEmpty()) subtitles = s2
            }
        }
        val foundSubs = subtitles
        val seasonPeers = if (season != null) allEpisodes.filter { (it.season ?: 1) == season } else emptyList()
        val matchedEpObj = if (season != null && episode != null) {
            allEpisodes.firstOrNull { (it.season ?: 1) == season && it.episode == episode }
        } else null
        val matchedEpTitle = matchedEpObj?.let { translatedByEpId[it.id]?.title ?: it.title ?: it.name }
        val resolvedOrigLang = detail?.originalLanguage ?: preview.originalLanguage
        val prefLang = if (StremioClient.isFrenchOriginalIso(resolvedOrigLang)) {
            PlaybackLanguageMode.VF
        } else {
            appState.preferredLanguageMode(preview.copy(originalLanguage = resolvedOrigLang), detail?.streamId)
        }
        val screenCaps = StremioClient.detectScreenCapabilities(context)
        val mediaYearInt = Regex("\\b(19|20)\\d{2}\\b").find(detail?.releaseInfo ?: preview.releaseInfo ?: "")?.value?.toIntOrNull()
        val seriesContinuityId = if (preview.type != "movie") (detail?.streamId ?: preview.id) else null
        val matchedStreams = StremioClient.filterAndSortStreamsForEpisode(
            streams = foundStreams,
            targetSeason = season,
            targetEpisode = episode,
            targetTitle = matchedEpTitle,
            seasonPeers = seasonPeers,
            preferredMode = prefLang,
            originalLanguage = resolvedOrigLang,
            subtitles = foundSubs,
            screenCaps = screenCaps,
            adaptToScreen = appState.adaptToScreen,
            hideIncompatibleQuality = appState.hideIncompatibleQuality,
            maxQualityPref = appState.maxQualityPref,
            mediaTitle = detail?.name ?: preview.name,
            mediaType = preview.type,
            mediaYear = mediaYearInt,
            originalTitle = preview.name.takeIf { it != detail?.name },
            seriesId = seriesContinuityId
        )
        val verifiedStreams = StremioClient.filterHealthyStreamsRealtime(
            streams = matchedStreams,
            isLiveTv = false,
            maxProbe = 8
        )
        streams = verifiedStreams
        val langSel = StremioClient.selectStreamForLanguage(verifiedStreams, foundSubs, prefLang, resolvedOrigLang, seriesContinuityId)
        unavailableLangMessage = langSel.unavailableMessage
        isLoading = false
        // Pré-résolution silencieuse des redirections AllDebrid CDN pour lancement Direct Play instantané (style Nuvio)
        if (verifiedStreams.isNotEmpty() && !autoPlayNow && !pendingAutoLaunch) {
            val topUrls = buildList {
                verifiedStreams.getOrNull(langSel.streamIndex)?.url?.let { add(it) }
                verifiedStreams.firstOrNull()?.url?.let { if (!contains(it)) add(it) }
            }
            if (topUrls.isNotEmpty()) {
                scope.launch { StremioClient.preResolveTopStreamUrls(topUrls) }
            }
        }
        if (autoPlayNow || pendingAutoLaunch) {
            pendingAutoLaunch = false
            if (langSel.unavailableMessage != null) {
                showUnavailableDialog = true
            } else if (verifiedStreams.isNotEmpty()) {
                launchPlayer(langSel.streamIndex, resume = resumeSeconds >= 5.0)
            }
        }
    }

    LaunchedEffect(preview.uniqueKey) {
        try { playFocusRequester.requestFocus() } catch (_: Exception) {}
        if (appState.autoReadSubtitles) {
            com.pirateflix.app.data.TalkBackSubtitleEngine.warmUpNeuralServer()
        }
        launch { appState.refreshWatchProgressQuick() }
        val base = appState.activeBaseURL
        isLoading = true
        val raw = StremioClient.fetchMeta(base, preview.type, preview.id)
            ?: MetaDetail(preview.id, preview.type, preview.name, preview.poster, preview.background, preview.description, preview.releaseInfo, preview.imdbRating, preview.genres)
        val enriched = StremioClient.enrichFrench(base, raw, appState.effectiveTmdbApiKey)
        detail = enriched

        // Charge la distribution (acteurs, doubleurs, réalisateurs), la bande-annonce (VF -> VO) et les recommandations en parallèle
        launch {
            trailerBundle = TrailerResolver.discover(enriched.streamId, preview.type, appState.effectiveTmdbApiKey)
        }
        launch {
            credits = StremioClient.fetchCredits(preview.copy(genres = enriched.genres), appState.effectiveTmdbApiKey, enriched.streamId)
        }
        launch {
            val foundSaga = StremioClient.fetchSagaForItem(preview, enriched, appState.effectiveTmdbApiKey)
            if (foundSaga != null) {
                val kidsOnly = appState.activeProfileIsKidsMode
                val filtered = foundSaga.items.filter { !kidsOnly || StremioClient.isAllowedInKidsMode(it.toPreview()) }
                if (filtered.size >= 2) {
                    sagaResult = foundSaga.copy(items = filtered)
                }
            }
        }
        launch {
            val seedPreview = enriched.toPreview()
            val tmdbRecs = StremioClient.fetchRecommendations(seedPreview, appState.effectiveTmdbApiKey, enriched.streamId)
            val fallbackRecs = if (tmdbRecs.size < 10) appState.relatedRecommendationsFromCatalog(seedPreview) else emptyList()
            val kidsOnly = appState.activeProfileIsKidsMode
            val seenKeys = mutableSetOf(preview.uniqueKey, seedPreview.uniqueKey)
            similarRecs = (tmdbRecs + fallbackRecs).filter { m ->
                !appState.isDisliked(m) &&
                    (!kidsOnly || StremioClient.isAllowedInKidsMode(m)) &&
                    seenKeys.add(m.uniqueKey)
            }.take(18)
        }

        val vids = enriched.videos.sortedWith(compareBy<VideoEpisode>({ it.season ?: 999 }, { it.episode ?: 999 }))
        if (vids.isNotEmpty()) {
            val resSE = AppState.parseSE(autoResumeEpId)
            val matched = if (autoResumeEpId != null) {
                vids.firstOrNull { it.id == autoResumeEpId }
                    ?: resSE?.let { (s, e) -> vids.firstOrNull { it.season == s && it.episode == e } }
            } else null
            val chosen = matched ?: vids.firstOrNull { (it.season ?: 0) > 0 } ?: vids.first()
            selectedSeason = chosen.season ?: 1
            selectedEpisodeId = chosen.id
            loadStreamsFor(chosen.id, chosen.season, chosen.episode, autoPlayNow = false)
        } else {
            selectedEpisodeId = null
            loadStreamsFor(enriched.streamId, null, null, autoPlayNow = false)
        }
    }

    // Positionne le carrousel horizontal directement sur l'épisode en cours (reprise) à l'ouverture de la fiche
    LaunchedEffect(linearEpisodes.size, selectedEpisodeId) {
        if (!didInitialEpisodeScroll && linearEpisodes.isNotEmpty() && selectedEpisodeId != null) {
            val idx = linearEpisodes.indexOfFirst { it.id == selectedEpisodeId }
            if (idx >= 0) {
                didInitialEpisodeScroll = true
                episodeRowState.scrollToItem(idx)
            }
        }
    }

    // Synchronise la barre des saisons quand l'utilisateur défile horizontalement au doigt / tactile
    LaunchedEffect(episodeRowState.firstVisibleItemIndex, linearEpisodes.size) {
        if (!appState.isTV && linearEpisodes.isNotEmpty()) {
            val visEp = linearEpisodes.getOrNull(episodeRowState.firstVisibleItemIndex)
            val s = visEp?.season
            if (s != null && s != selectedSeason) {
                selectedSeason = s
            }
        }
    }

    // Maintient la pilule de saison active visible + traduit automatiquement la saison active ET la suivante en français
    LaunchedEffect(detail?.id, selectedSeason, allEpisodes.size) {
        val sIdx = seasons.indexOf(selectedSeason)
        if (sIdx >= 0) {
            runCatching { seasonListState.animateScrollToItem((sIdx - 1).coerceAtLeast(0)) }
        }
        val nextSeason = if (sIdx >= 0 && sIdx + 1 < seasons.size) seasons[sIdx + 1] else null
        val seasonsToTranslate = listOfNotNull(selectedSeason, nextSeason)
        for (targetS in seasonsToTranslate) {
            val rawSeason = allEpisodes.filter { (it.season ?: 1) == targetS }
            val needsTr = rawSeason.any { ep ->
                val cur = translatedByEpId[ep.id] ?: ep
                val t = cur.title?.takeIf { it.isNotBlank() } ?: cur.name
                StremioClient.needsFrenchTranslation(t) || StremioClient.needsFrenchTranslation(cur.overview)
            }
            if (rawSeason.isNotEmpty() && needsTr) {
                val translated = StremioClient.translateEpisodesToFrench(rawSeason)
                val merged = translatedByEpId.toMutableMap()
                translated.forEach { merged[it.id] = it }
                translatedByEpId = merged
            }
        }
    }

    val displayMeta = detail?.toPreview() ?: preview
    val epSeasonTag = currentEpObj?.let { ep ->
        val sNum = ep.season ?: 1
        val eNum = ep.episode ?: 1
        " • Ép. $eNum • S$sNum"
    } ?: ""
    val playLabel = when {
        pendingAutoLaunch && streams.isEmpty() -> "Lancement..."
        resumeSeconds >= 5.0 -> "Reprendre (${formatShortMinSec(resumeSeconds)})$epSeasonTag"
        currentEpObj != null -> "Lecture$epSeasonTag"
        else -> "Lecture"
    }

    val hPad = if (appState.isTV) 48.dp else 16.dp
    val sortedSagaItems = remember(sagaResult, sagaStoryOrder) {
        val sr = sagaResult ?: return@remember emptyList()
        StremioClient.sortSagaEntries(sr.items, sagaStoryOrder)
    }
    val latestSagaItems by rememberUpdatedState(sortedSagaItems)
    val latestSimilarRecs by rememberUpdatedState(similarRecs)
    val latestLinearEpisodes by rememberUpdatedState(linearEpisodes)
    val latestCredits by rememberUpdatedState(credits)

    fun jumpToSaga() {
        val items = latestSagaItems
        if (items.isEmpty()) return
        val targetIdx = lastFocusedSagaIdx.coerceIn(0, items.lastIndex)
        sagaRegistry.launchMove(scope) {
            TvFocusCoordinator.markTransition(400L)
            val focused = focusListItemSafely(
                targetIndex = targetIdx,
                listState = sagaRowState,
                registry = sagaRegistry,
                scrollTargetIndex = targetIdx,
                animate = false
            )
            if (!focused) {
                runCatching { sagaSortFocus.requestFocus() }
            }
        }
    }

    fun jumpToRecommendations() {
        val recs = latestSimilarRecs
        if (recs.isEmpty()) return
        val targetIdx = lastFocusedRecIdx.coerceIn(0, recs.lastIndex)
        recRegistry.launchMove(scope) {
            TvFocusCoordinator.markTransition(450L)
            // Défile jusqu'en bas pour que toute la ligne « Parce que vous avez regardé » soit pleinement visible
            runCatching { detailScrollState.animateScrollTo(detailScrollState.maxValue) }
            val focused = focusListItemSafely(
                targetIndex = targetIdx,
                listState = recRowState,
                registry = recRegistry,
                scrollTargetIndex = targetIdx,
                animate = false
            )
            if (!focused) {
                runCatching { detailScrollState.scrollTo(detailScrollState.maxValue) }
                repeat(12) { attempt ->
                    if (attempt > 0) withFrameNanos {}
                    if (runCatching { recRegistry.requester(targetIdx).requestFocus() }.isSuccess) return@launchMove
                }
            }
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF0B0B10))
            .verticalScroll(detailScrollState)
            .padding(bottom = 84.dp),
        verticalArrangement = Arrangement.spacedBy(18.dp)
    ) {
        // Billboard supérieur
        run {
            val billboardUrl = displayMeta.background ?: displayMeta.poster
            val billboardReq = remember(billboardUrl) {
                if (billboardUrl.isNullOrBlank()) null
                else ImageRequest.Builder(context)
                    .data(billboardUrl)
                    .size(1280, 720)
                    .precision(Precision.INEXACT)
                    .allowHardware(true)
                    .crossfade(false)
                    .build()
            }
            Box(
                modifier = Modifier
                    .fillMaxWidth()
                    .height(if (appState.isTV) 430.dp else 290.dp)
            ) {
                if (billboardReq != null) {
                    AsyncImage(
                        model = billboardReq,
                        contentDescription = null,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier.fillMaxSize()
                    )
                }
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .background(
                            Brush.verticalGradient(
                                listOf(Color.Black.copy(alpha = 0.45f), Color.Transparent, Color(0xFF0B0B10))
                            )
                        )
                )
                PirateFlixFocusIconButton(
                    icon = Icons.AutoMirrored.Filled.ArrowBack,
                    contentDescription = "Retour",
                    unfocusedBg = Color.Black.copy(alpha = 0.65f),
                    onClick = { appState.closeDetail() },
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .padding(16.dp)
                )

                Column(
                    modifier = Modifier
                        .align(Alignment.BottomStart)
                        .padding(horizontal = hPad, vertical = 16.dp)
                ) {
                    OfficialTitleLogo(
                        item = preview.copy(name = displayMeta.name, background = displayMeta.background, poster = displayMeta.poster),
                        apiKey = appState.effectiveTmdbApiKey,
                        maxHeight = if (appState.isTV) 115.dp else 66.dp,
                        maxWidth = if (appState.isTV) 480.dp else 260.dp,
                        fallbackFontSize = if (appState.isTV) 36.sp else 24.sp
                    )
                    Spacer(Modifier.height(8.dp))
                    val isMovieDet = (detail?.type ?: preview.type) == "movie"
                    val movieDurationLabel = if (isMovieDet) StremioClient.formatMovieRuntimeFr(detail?.runtime) else null
                    val regularEps = remember(allEpisodes) {
                        val r = allEpisodes.filter { (it.season ?: 0) > 0 }
                        r.ifEmpty { allEpisodes }
                    }
                    val totalSeasonCount = if (!isMovieDet) {
                        maxOf(
                            regularEps.mapNotNull { it.season }.filter { it > 0 }.distinct().size,
                            detail?.numberOfSeasons ?: 0
                        )
                    } else 0
                    val totalEpCount = if (!isMovieDet) {
                        maxOf(regularEps.size, detail?.numberOfEpisodes ?: 0)
                    } else 0
                    val seriesCountsLabel = if (!isMovieDet && (totalSeasonCount > 0 || totalEpCount > 0)) {
                        buildList {
                            if (totalSeasonCount > 0) add("$totalSeasonCount ${if (totalSeasonCount > 1) "saisons" else "saison"}")
                            if (totalEpCount > 0) add("$totalEpCount ${if (totalEpCount > 1) "épisodes" else "épisode"}")
                        }.joinToString(" • ")
                    } else null
                    val seriesStatus = if (!isMovieDet) {
                        StremioClient.normalizeSeriesStatusFr(detail?.status, detail?.rawReleaseInfo ?: displayMeta.releaseInfo)
                    } else null

                    @OptIn(ExperimentalLayoutApi::class)
                    FlowRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        displayMeta.imdbRating?.takeIf { it.isNotBlank() }?.let { rt ->
                            Text(
                                "★ $rt",
                                color = Color(0xFF4ADE80),
                                fontWeight = FontWeight.Bold,
                                fontSize = if (appState.isTV) 14.sp else 13.sp,
                                modifier = Modifier.align(Alignment.CenterVertically)
                            )
                        }
                        (StremioClient.formatFrenchDate(displayMeta.releaseInfo) ?: displayMeta.releaseInfo)
                            ?.takeIf { it.isNotBlank() }?.let { dt ->
                                Text(
                                    dt,
                                    color = Color.White.copy(alpha = 0.88f),
                                    fontSize = if (appState.isTV) 14.sp else 13.sp,
                                    modifier = Modifier.align(Alignment.CenterVertically)
                                )
                            }
                        if (movieDurationLabel != null) {
                            Surface(
                                color = Color.White.copy(alpha = 0.13f),
                                shape = RoundedCornerShape(999.dp),
                                border = BorderStroke(1.dp, Color.White.copy(alpha = 0.22f))
                            ) {
                                Text(
                                    "⏱ $movieDurationLabel",
                                    color = Color.White,
                                    fontWeight = FontWeight.SemiBold,
                                    fontSize = if (appState.isTV) 13.sp else 12.sp,
                                    modifier = Modifier.padding(horizontal = 9.dp, vertical = 2.dp)
                                )
                            }
                        }
                        if (seriesCountsLabel != null) {
                            Surface(
                                color = Color.White.copy(alpha = 0.13f),
                                shape = RoundedCornerShape(999.dp),
                                border = BorderStroke(1.dp, Color.White.copy(alpha = 0.22f))
                            ) {
                                Text(
                                    seriesCountsLabel,
                                    color = Color.White,
                                    fontWeight = FontWeight.SemiBold,
                                    fontSize = if (appState.isTV) 13.sp else 12.sp,
                                    modifier = Modifier.padding(horizontal = 9.dp, vertical = 2.dp)
                                )
                            }
                        }
                        if (seriesStatus != null) {
                            val (statusLbl, statusKind) = seriesStatus
                            val (bgCol, borderCol, txtCol) = when (statusKind) {
                                "ongoing" -> Triple(Color(0xFF22C55E).copy(alpha = 0.22f), Color(0xFF4ADE80).copy(alpha = 0.6f), Color(0xFF86EFAC))
                                "canceled" -> Triple(Color(0xFFEF4444).copy(alpha = 0.24f), Color(0xFFF87171).copy(alpha = 0.6f), Color(0xFFFCA5A5))
                                else -> Triple(Color(0xFF94A3B8).copy(alpha = 0.22f), Color(0xFF94A3B8).copy(alpha = 0.5f), Color(0xFFE2E8F0))
                            }
                            Surface(
                                color = bgCol,
                                shape = RoundedCornerShape(999.dp),
                                border = BorderStroke(1.dp, borderCol)
                            ) {
                                Text(
                                    statusLbl,
                                    color = txtCol,
                                    fontWeight = FontWeight.Bold,
                                    fontSize = if (appState.isTV) 13.sp else 12.sp,
                                    modifier = Modifier.padding(horizontal = 9.dp, vertical = 2.dp)
                                )
                            }
                        }
                        displayMeta.genres.take(3).joinToString(" • ").takeIf { it.isNotBlank() }?.let { gStr ->
                            Text(
                                gStr,
                                color = Color.White.copy(alpha = 0.82f),
                                fontSize = if (appState.isTV) 14.sp else 13.sp,
                                modifier = Modifier.align(Alignment.CenterVertically)
                            )
                        }
                    }
                }
            }
        }

        // Boutons d'action (Lecture blanc focalisé en 1er + Ma liste + J'aime + Pas aimé + Sources)
        run {
            Column(
                modifier = Modifier.padding(horizontal = hPad),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                var showMediaWatchedDialog by remember { mutableStateOf(false) }
                Row(
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    PirateFlixFocusButton(
                        text = playLabel,
                        icon = Icons.Default.PlayArrow,
                        primary = true,
                        onClick = {
                            if (streams.isNotEmpty()) {
                                val resolvedOrigLang = detail?.originalLanguage ?: preview.originalLanguage
                                val prefLang = appState.preferredLanguageMode(preview, detail?.streamId)
                                val seriesContId = if (preview.type != "movie") (detail?.streamId ?: preview.id) else null
                                val langSel = StremioClient.selectStreamForLanguage(streams, subtitles, prefLang, resolvedOrigLang, seriesContId)
                                unavailableLangMessage = langSel.unavailableMessage
                                if (langSel.unavailableMessage != null) {
                                    showUnavailableDialog = true
                                } else {
                                    launchPlayer(langSel.streamIndex, resume = resumeSeconds >= 5.0)
                                }
                            } else if (!isLoading) {
                                val resolvedOrigLang = detail?.originalLanguage ?: preview.originalLanguage
                                val voLbl = StremioClient.originalLanguageLabel(resolvedOrigLang)
                                unavailableLangMessage = if (resolvedOrigLang == "fr") {
                                    "Aucun flux VF n'a pu être trouvé pour ce contenu."
                                } else {
                                    "Aucun flux VF ni VOSTFR (VO $voLbl sous-titrée français) n'a pu être trouvé pour ce contenu."
                                }
                                showUnavailableDialog = true
                            } else {
                                pendingAutoLaunch = true
                                scope.launch {
                                    loadStreamsFor(
                                        selectedEpisodeId ?: detail?.streamId ?: preview.id,
                                        currentEpObj?.season,
                                        currentEpObj?.episode,
                                        autoPlayNow = true
                                    )
                                }
                            }
                        },
                        onLongClick = { showMediaWatchedDialog = true },
                        modifier = Modifier.focusRequester(playFocusRequester)
                    )
                    if (showMediaWatchedDialog) {
                        val canonId = detail?.streamId ?: preview.id
                        val isMovie = preview.type == "movie"
                        val alreadySeen = appState.isMediaWatched(preview, canonId)
                        val firstOptionFocus = remember { FocusRequester() }
                        LaunchedEffect(Unit) {
                            kotlinx.coroutines.delay(50)
                            runCatching { firstOptionFocus.requestFocus() }
                        }
                        AlertDialog(
                            onDismissRequest = { showMediaWatchedDialog = false },
                            containerColor = Color(0xFF14141D),
                            titleContentColor = Color.White,
                            textContentColor = Color.White,
                            title = { Text(displayMeta.name, fontWeight = FontWeight.Bold) },
                            text = {
                                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                    PirateFlixFocusPill(
                                        text = if (streams.isNotEmpty()) "🎬 Choisir un flux (${streams.size} sources)" else "🎬 Voir les flux disponibles",
                                        selected = true,
                                        accentColor = PirateFlixAccent,
                                        modifier = Modifier.fillMaxWidth().focusRequester(firstOptionFocus),
                                        onClick = {
                                            showMediaWatchedDialog = false
                                            showSources = true
                                        }
                                    )
                                    if (isMovie) {
                                        PirateFlixFocusPill(
                                            text = if (alreadySeen) "Retirer ce film de « Déjà vu »" else "✓ Marquer ce film comme déjà vu",
                                            selected = false,
                                            accentColor = Color(0xFF15803D),
                                            modifier = Modifier.fillMaxWidth(),
                                            onClick = {
                                                if (alreadySeen) appState.unmarkMovieWatched(preview, canonId)
                                                else appState.markMovieWatched(preview, canonId)
                                                showMediaWatchedDialog = false
                                            }
                                        )
                                    } else {
                                        PirateFlixFocusPill(
                                            text = "✓ Marquer toute la série comme vue",
                                            selected = false,
                                            accentColor = Color(0xFF15803D),
                                            modifier = Modifier.fillMaxWidth(),
                                            onClick = {
                                                appState.markSeriesWatched(preview, allEpisodes, canonId)
                                                showMediaWatchedDialog = false
                                            }
                                        )
                                    }
                                }
                            },
                            confirmButton = {
                                PirateFlixFocusPill(text = "Fermer", onClick = { showMediaWatchedDialog = false })
                            }
                        )
                    }

                    PirateFlixFocusButton(
                        text = if (appState.isFavorite(displayMeta)) "✓ Ma liste" else "+ Ma liste",
                        onClick = { appState.toggleFavorite(displayMeta) }
                    )

                    PirateFlixFocusIconButton(
                        icon = Icons.Default.ThumbUp,
                        contentDescription = "J'aime ce titre",
                        activeColor = if (appState.isLiked(displayMeta)) Color(0xFF16A34A) else null,
                        onClick = { appState.setRating(ContentRating.LIKED, displayMeta) }
                    )

                    PirateFlixFocusIconButton(
                        icon = Icons.Default.ThumbDown,
                        contentDescription = "Je n'aime pas ce titre",
                        activeColor = if (appState.isDisliked(displayMeta)) Color(0xFFDC2626) else null,
                        onClick = { appState.setRating(ContentRating.DISLIKED, displayMeta) }
                    )

                    PirateFlixFocusButton(
                        text = if (com.pirateflix.app.data.WatchPartyManager.isActive) "Party ${com.pirateflix.app.data.WatchPartyManager.roomCode}" else "Watch Party",
                        icon = Icons.Default.Groups,
                        primary = com.pirateflix.app.data.WatchPartyManager.isActive,
                        onClick = { showWatchParty = true }
                    )

                    PirateFlixFocusButton(
                        text = when {
                            trailerLoading -> "BA…"
                            trailerBundle?.vf != null && trailerBundle?.vo != null -> "Bande-annonce (VF / VOSTFR)"
                            trailerBundle?.vf != null -> "Bande-annonce VF"
                            trailerBundle?.vo != null -> "Bande-annonce VOSTFR"
                            else -> "Bande-annonce"
                        },
                        icon = Icons.Default.Movie,
                        onClick = {
                            if (trailerLoading) return@PirateFlixFocusButton
                            trailerNotice = null
                            scope.launch {
                                trailerLoading = true
                                val tb = trailerBundle?.takeIf { it.hasAny }
                                    ?: TrailerResolver.discover(detail?.streamId ?: preview.id, preview.type, appState.effectiveTmdbApiKey).also {
                                        trailerBundle = it
                                    }
                                trailerLoading = false
                                if (!tb.hasAny) {
                                    trailerNotice = "Aucune bande-annonce disponible pour ce titre."
                                    return@launch
                                }
                                val prefLang = appState.preferredLanguageMode(preview, detail?.streamId)
                                val ordered = buildList {
                                    if (prefLang == PlaybackLanguageMode.VOSTFR) {
                                        tb.vo?.let { add(it) }
                                        tb.vf?.let { add(it) }
                                    } else {
                                        tb.vf?.let { add(it) }
                                        tb.vo?.let { add(it) }
                                    }
                                }
                                val trailerStreams = ordered.map { tr ->
                                    StremioStream(
                                        name = "Bande-annonce ${tr.langTag}",
                                        title = "${displayMeta.name} — Bande-annonce ${tr.langTag}",
                                        description = if (tr.langTag == "VF") "Version Française (VF)" else "Version Originale (VO)",
                                        url = tr.hlsUrl
                                    )
                                }
                                val primaryTrack = ordered.first()
                                val capSubs = ordered.flatMap { it.captions }.distinctBy { it.url }
                                val chosenSub = capSubs.firstOrNull { it.lang.startsWith("fr") } ?: capSubs.firstOrNull()
                                appState.activePlayback = PlaybackRequest(
                                    preview = displayMeta,
                                    streams = trailerStreams,
                                    startIndex = 0,
                                    subtitles = capSubs,
                                    selectedSubtitle = chosenSub,
                                    title = "${displayMeta.name} — Bande-annonce (${primaryTrack.langTag})",
                                    episodeId = null,
                                    episodeTitle = if (primaryTrack.langTag == "VF") "Version Française" else "Version Originale",
                                    allEpisodes = emptyList(),
                                    startAtSeconds = 0.0,
                                    canonicalContentId = detail?.streamId ?: preview.id,
                                    isLiveTv = false,
                                    isTrailer = true
                                )
                            }
                        }
                    )

                    PirateFlixFocusButton(
                        text = "Sources (${streams.size})",
                        primary = showSources,
                        onClick = { showSources = true }
                    )

                    if (!appState.isTV) {
                        PirateFlixFocusIconButton(
                            icon = Icons.Default.MoreVert,
                            contentDescription = "Options Déjà vu",
                            onClick = { showMediaWatchedDialog = true }
                        )
                    }
                }
                if (!trailerNotice.isNullOrBlank()) {
                    Text(
                        trailerNotice ?: "",
                        color = Color(0xFFFCA5A5),
                        fontSize = 13.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }

                if (!displayMeta.description.isNullOrBlank()) {
                    Text(
                        displayMeta.description,
                        color = Color.White.copy(alpha = 0.86f),
                        fontSize = if (appState.isTV) 15.sp else 14.sp,
                        lineHeight = 20.sp
                    )
                }

                if (isLoading && streams.isEmpty()) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp, color = PirateFlixAccent)
                        Text("Recherche des flux AIOStreams...", color = Color.White.copy(alpha = 0.7f), fontSize = 13.sp)
                    }
                } else if (!isLoading && unavailableLangMessage != null) {
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(Color(0xFF3A1216))
                            .padding(horizontal = 14.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Icon(Icons.Default.ErrorOutline, contentDescription = null, tint = Color(0xFFFCA5A5))
                        Text(
                            unavailableLangMessage ?: "",
                            color = Color(0xFFFECACA),
                            fontSize = 13.sp,
                            fontWeight = FontWeight.SemiBold,
                            modifier = Modifier.weight(1f)
                        )
                    }
                }
                if (showUnavailableDialog && unavailableLangMessage != null) {
                    AlertDialog(
                        onDismissRequest = { showUnavailableDialog = false },
                        containerColor = Color(0xFF14141D),
                        titleContentColor = Color.White,
                        textContentColor = Color.White,
                        title = { Text("VF et VOSTFR indisponibles", fontWeight = FontWeight.Black) },
                        text = {
                            Text(
                                unavailableLangMessage ?: "",
                                color = Color.White.copy(alpha = 0.9f),
                                fontSize = 14.sp
                            )
                        },
                        confirmButton = {
                            PirateFlixFocusButton(
                                text = "Compris",
                                primary = true,
                                onClick = { showUnavailableDialog = false }
                            )
                        },
                        dismissButton = {
                            if (streams.isNotEmpty()) {
                                PirateFlixFocusButton(
                                    text = "Voir les sources (${streams.size})",
                                    onClick = {
                                        showUnavailableDialog = false
                                        showSources = true
                                    }
                                )
                            }
                        }
                    )
                }
            }
        }

        // Distribution & Équipe (Acteurs, Doubleurs, Réalisateurs...) — cliquable vers la filmographie complète FR
        if (credits.isNotEmpty()) {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Text(
                    "Distribution & Équipe",
                    color = Color.White,
                    fontWeight = FontWeight.Bold,
                    fontSize = if (appState.isTV) 20.sp else 16.sp,
                    modifier = Modifier.padding(horizontal = hPad)
                )
                LazyRow(
                    state = castRowState,
                    contentPadding = PaddingValues(horizontal = hPad),
                    horizontalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    itemsIndexed(credits, key = { _, m -> m.id }) { cIdx, member ->
                        CastAvatarChip(
                            member = member,
                            isTV = appState.isTV,
                            modifier = Modifier.tvHorizontalRowItemDpad(
                                isTV = appState.isTV,
                                itemIndex = cIdx,
                                itemCount = credits.size,
                                rowListState = castRowState,
                                itemRegistry = castRegistry,
                                scope = scope,
                                onUp = { runCatching { playFocusRequester.requestFocus() } },
                                onDown = {
                                    when {
                                        seasons.isNotEmpty() -> runCatching { activeSeasonFocus.requestFocus() }
                                        latestSagaItems.isNotEmpty() -> runCatching { sagaSortFocus.requestFocus() }.onFailure { jumpToSaga() }
                                        latestSimilarRecs.isNotEmpty() -> jumpToRecommendations()
                                    }
                                }
                            ),
                            onClick = { appState.openPerson(member) }
                        )
                    }
                }
            }
        }

        // Modale dédiée « Choisir un flux » (accessible par appui long OK sur Regarder/Reprendre OU bouton Sources (N) — 100 % focus immédiat TV/mobile !)
        if (showSources) {
            val screenCaps = remember { StremioClient.detectScreenCapabilities(context) }
            var srcLangFilter by remember { mutableStateOf("all") }
            var srcQualFilter by remember { mutableStateOf("all") }
            val resolvedOrigLang = detail?.originalLanguage ?: preview.originalLanguage
            val hasExtFr = subtitles.any { it.isFrench }
            val firstSourceFocus = remember { FocusRequester() }
            val filteredIndexed = remember(streams, srcLangFilter, srcQualFilter, resolvedOrigLang, hasExtFr, screenCaps, appState.adaptToScreen, appState.maxQualityPref) {
                streams.mapIndexed { idx, st -> idx to st }.filter { (_, st) ->
                    val langOk = when (srcLangFilter) {
                        "vf" -> StremioClient.streamMatchesPreferredLanguage(st, PlaybackLanguageMode.VF, resolvedOrigLang, hasExtFr)
                        "vostfr" -> StremioClient.streamMatchesPreferredLanguage(st, PlaybackLanguageMode.VOSTFR, resolvedOrigLang, hasExtFr)
                        else -> true
                    }
                    val qa = StremioClient.analyzeStreamQuality(st, screenCaps, appState.adaptToScreen, appState.maxQualityPref)
                    val qualOk = when (srcQualFilter) {
                        "2160" -> qa.height >= 2160
                        "1080" -> qa.height == 1080
                        "720" -> qa.height == 720
                        else -> true
                    }
                    langOk && qualOk
                }
            }
            LaunchedEffect(streams.size) {
                kotlinx.coroutines.delay(60)
                runCatching { firstSourceFocus.requestFocus() }
            }
            AlertDialog(
                onDismissRequest = {
                    showSources = false
                    runCatching { playFocusRequester.requestFocus() }
                },
                containerColor = Color(0xFF12121B),
                titleContentColor = Color.White,
                textContentColor = Color.White,
                title = {
                    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(
                            "Choisir un flux (${filteredIndexed.size}/${streams.size})",
                            fontWeight = FontWeight.Black,
                            fontSize = if (appState.isTV) 20.sp else 17.sp
                        )
                        Text(
                            "Écran : ${screenCaps.summaryLabel}",
                            color = Color.White.copy(alpha = 0.68f),
                            fontSize = 12.sp
                        )
                    }
                },
                text = {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(max = if (appState.isTV) 430.dp else 460.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            modifier = Modifier.horizontalScroll(rememberScrollState())
                        ) {
                            listOf("all" to "Toutes langues", "vf" to "VF", "vostfr" to "VOSTFR").forEach { (id, lbl) ->
                                PirateFlixFocusPill(
                                    text = lbl,
                                    selected = srcLangFilter == id,
                                    onClick = { srcLangFilter = id },
                                    fontSize = 12.sp,
                                    horizontalPadding = 12.dp,
                                    verticalPadding = 6.dp
                                )
                            }
                            listOf("all" to "Toutes qualités", "2160" to "4K", "1080" to "1080p", "720" to "720p").forEach { (id, lbl) ->
                                PirateFlixFocusPill(
                                    text = lbl,
                                    selected = srcQualFilter == id,
                                    onClick = { srcQualFilter = id },
                                    fontSize = 12.sp,
                                    horizontalPadding = 12.dp,
                                    verticalPadding = 6.dp
                                )
                            }
                        }
                        if (filteredIndexed.isEmpty()) {
                            Text(
                                if (isLoading) "Recherche des flux en cours…" else "Aucun flux ne correspond à ce filtre.",
                                color = Color.White.copy(alpha = 0.72f),
                                fontSize = 13.sp,
                                modifier = Modifier.padding(vertical = 12.dp)
                            )
                        } else {
                            LazyColumn(
                                verticalArrangement = Arrangement.spacedBy(8.dp),
                                modifier = Modifier.weight(1f, fill = false)
                            ) {
                                itemsIndexed(filteredIndexed.take(24), key = { _, pair -> "${pair.first}_${pair.second.url}" }) { listPos, (origIdx, st) ->
                                    val isLast = appState.isLastUsedStream(preview, st, detail?.streamId)
                                    val qa = StremioClient.analyzeStreamQuality(st, screenCaps, appState.adaptToScreen, appState.maxQualityPref)
                                    PirateFlixFocusRow(
                                        onClick = {
                                            showSources = false
                                            launchPlayer(origIdx, resume = resumeSeconds >= 5.0)
                                        },
                                        modifier = Modifier
                                            .fillMaxWidth()
                                            .then(if (listPos == 0) Modifier.focusRequester(firstSourceFocus) else Modifier)
                                    ) { isFocused ->
                                        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                                                Text(
                                                    "#${origIdx + 1} • ${st.displayName}",
                                                    color = if (isFocused) Color.Black else Color.White,
                                                    fontWeight = FontWeight.Bold,
                                                    fontSize = 14.sp
                                                )
                                                if (isLast) {
                                                    Text(
                                                        "✓ Dernière utilisée",
                                                        color = if (isFocused) Color(0xFF065F46) else Color(0xFF4ADE80),
                                                        fontWeight = FontWeight.Bold,
                                                        fontSize = 11.sp
                                                    )
                                                }
                                                qa.incompatibleReason?.let { r ->
                                                    Text(
                                                        "⚠ $r",
                                                        color = if (isFocused) Color(0xFF92400E) else Color(0xFFFBBF24),
                                                        fontWeight = FontWeight.Bold,
                                                        fontSize = 11.sp
                                                    )
                                                }
                                            }
                                            if (st.displayDetails.isNotBlank()) {
                                                Text(
                                                    st.displayDetails,
                                                    color = if (isFocused) Color.Black.copy(alpha = 0.72f) else Color.White.copy(alpha = 0.68f),
                                                    fontSize = 12.sp,
                                                    maxLines = 2
                                                )
                                            }
                                        }
                                        Icon(
                                            Icons.Default.PlayCircle,
                                            contentDescription = null,
                                            tint = if (isFocused) Color.Black else PirateFlixAccent
                                        )
                                    }
                                }
                            }
                        }
                    }
                },
                confirmButton = {
                    PirateFlixFocusPill(
                        text = "Fermer",
                        onClick = {
                            showSources = false
                            runCatching { playFocusRequester.requestFocus() }
                        }
                    )
                }
            )
        }

        // Saisons & Carrousel horizontal linéaire multi-saisons (S1 → S2 → ... sur 1 seule ligne + accès direct 1 clic Bas aux suggestions !)
        if (seasons.isNotEmpty()) {
            run {
                val canonId = detail?.id ?: preview.id
                LazyRow(
                    state = seasonListState,
                    contentPadding = PaddingValues(horizontal = hPad),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    items(seasons, key = { "season_pill_$it" }) { s ->
                        var showSeasonMenu by remember(s) { mutableStateOf(false) }
                        val sEps = allEpisodes.filter { (it.season ?: 1) == s }
                        val allSeasonWatched = sEps.isNotEmpty() && sEps.all { appState.isEpisodeWatched(preview, it.season, it.episode, canonId) }
                        PirateFlixFocusPill(
                            text = (if (s == 0) "Spéciaux" else "Saison $s") + (if (allSeasonWatched) " ✓" else ""),
                            selected = selectedSeason == s,
                            onClick = {
                                selectedSeason = s
                                val jumpIdx = seasonFirstIndexMap[s] ?: 0
                                scope.launch {
                                    episodeRowState.animateScrollToItem(jumpIdx)
                                }
                            },
                            onLongClick = { showSeasonMenu = true },
                            modifier = (if (selectedSeason == s) Modifier.focusRequester(activeSeasonFocus) else Modifier)
                                .onPreviewKeyEvent { ev ->
                                    if (appState.isTV && ev.type == KeyEventType.KeyDown && ev.key == Key.DirectionDown && linearEpisodes.isNotEmpty()) {
                                        val curSelIdx = linearEpisodes.indexOfFirst { it.id == selectedEpisodeId && (it.season ?: 1) == selectedSeason }
                                        val targetIdx = if (curSelIdx >= 0) curSelIdx else (seasonFirstIndexMap[selectedSeason] ?: 0)
                                        episodeRegistry.launchMove(scope) {
                                            focusListItemSafely(
                                                targetIndex = targetIdx,
                                                listState = episodeRowState,
                                                registry = episodeRegistry,
                                                animate = false
                                            )
                                        }
                                        true
                                    } else false
                                },
                            fontSize = 14.sp,
                            horizontalPadding = 16.dp,
                            verticalPadding = 9.dp
                        )
                        if (showSeasonMenu) {
                            AlertDialog(
                                onDismissRequest = { showSeasonMenu = false },
                                containerColor = Color(0xFF14141D),
                                titleContentColor = Color.White,
                                textContentColor = Color.White,
                                title = { Text(if (s == 0) "Spéciaux" else "Saison $s", fontWeight = FontWeight.Bold) },
                                text = {
                                    Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                        PirateFlixFocusPill(
                                            text = if (allSeasonWatched) "Retirer la saison $s de « Déjà vu »" else "✓ Marquer toute la saison $s comme vue",
                                            selected = !allSeasonWatched,
                                            accentColor = Color(0xFF15803D),
                                            onClick = {
                                                if (allSeasonWatched) appState.unmarkSeasonWatched(preview, s, allEpisodes, canonId)
                                                else appState.markSeasonWatched(preview, s, allEpisodes, canonId)
                                                showSeasonMenu = false
                                            }
                                        )
                                        if (s > 1) {
                                            PirateFlixFocusPill(
                                                text = "Marquer cette saison et les précédentes comme vues",
                                                selected = false,
                                                onClick = {
                                                    appState.markSeasonsThroughWatched(preview, s, allEpisodes, canonId)
                                                    showSeasonMenu = false
                                                }
                                            )
                                        }
                                        PirateFlixFocusPill(
                                            text = "Marquer toute la série comme vue",
                                            selected = false,
                                            onClick = {
                                                appState.markSeriesWatched(preview, allEpisodes, canonId)
                                                showSeasonMenu = false
                                            }
                                        )
                                    }
                                },
                                confirmButton = {
                                    PirateFlixFocusPill(text = "Fermer", onClick = { showSeasonMenu = false })
                                }
                            )
                        }
                    }
                }
            }

            run {
                val canonId = detail?.id ?: preview.id
                val cardW = if (appState.isTV) 296.dp else 224.dp
                val thumbH = if (appState.isTV) 154.dp else 116.dp
                var epMenuTarget by remember(preview.uniqueKey) { mutableStateOf<VideoEpisode?>(null) }

                LazyRow(
                    state = episodeRowState,
                    contentPadding = PaddingValues(horizontal = hPad, vertical = 4.dp),
                    horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 16.dp else 12.dp)
                ) {
                    itemsIndexed(linearEpisodes, key = { _, it -> "ep_card_${it.id}" }, contentType = { _, _ -> "episode_card" }) { epIdx, ep ->
                        val isSelected = ep.id == selectedEpisodeId
                        val isWatched = appState.isEpisodeWatched(preview, ep.season, ep.episode, canonId)
                        val epSeason = ep.season ?: 1
                        val isSeasonStart = (seasonFirstIndexMap[epSeason] == epIdx) && seasons.size > 1
                        val epThumbUrl = ep.thumbnail ?: displayMeta.background ?: displayMeta.poster
                        val epThumbReq = remember(epThumbUrl) {
                            if (epThumbUrl.isNullOrBlank()) null
                            else ImageRequest.Builder(context)
                                .data(epThumbUrl)
                                .size(400, 225)
                                .precision(Precision.INEXACT)
                                .allowHardware(true)
                                .crossfade(false)
                                .build()
                        }

                        PirateFlixFocusRow(
                            onClick = {
                                selectedSeason = epSeason
                                selectedEpisodeId = ep.id
                                scope.launch {
                                    loadStreamsFor(ep.id, ep.season, ep.episode, autoPlayNow = appState.autoPlayFirstStream)
                                }
                            },
                            onLongClick = { epMenuTarget = ep },
                            onFocused = {
                                lastFocusedEpisodeIdx = epIdx
                                if (selectedSeason != epSeason) {
                                    selectedSeason = epSeason
                                }
                            },
                            selected = isSelected,
                            unfocusedBg = Color(0xFF14141D),
                            selectedBg = Color(0xFF261218),
                            contentPadding = PaddingValues(10.dp),
                            modifier = Modifier
                                .width(cardW)
                                .tvHorizontalRowItemDpad(
                                    isTV = appState.isTV,
                                    itemIndex = epIdx,
                                    itemCount = linearEpisodes.size,
                                    rowListState = episodeRowState,
                                    itemRegistry = episodeRegistry,
                                    scope = scope,
                                    onUp = { runCatching { activeSeasonFocus.requestFocus() } },
                                    onDown = {
                                        when {
                                            latestSagaItems.isNotEmpty() -> runCatching { sagaSortFocus.requestFocus() }.onFailure { jumpToSaga() }
                                            latestSimilarRecs.isNotEmpty() -> jumpToRecommendations()
                                        }
                                    }
                                )
                        ) { isFocused ->
                            Column(
                                modifier = Modifier.fillMaxWidth(),
                                verticalArrangement = Arrangement.spacedBy(7.dp)
                            ) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .height(thumbH)
                                        .clip(RoundedCornerShape(8.dp))
                                        .background(Color(0xFF20202C))
                                ) {
                                    if (epThumbReq != null) {
                                        AsyncImage(
                                            model = epThumbReq,
                                            contentDescription = null,
                                            contentScale = ContentScale.Crop,
                                            modifier = Modifier.fillMaxSize()
                                        )
                                    }
                                    // Pastille de saison/épisode en haut à gauche (rouge vif sur le 1er épisode de chaque saison !)
                                    val seasonBadgeText = if (isSeasonStart) {
                                        if (epSeason == 0) "▶ SPÉCIAUX" else "▶ SAISON $epSeason"
                                    } else {
                                        "S%02dE%02d".format(epSeason, ep.episode ?: 0)
                                    }
                                    Text(
                                        seasonBadgeText,
                                        color = Color.White,
                                        fontSize = 10.sp,
                                        fontWeight = FontWeight.Black,
                                        modifier = Modifier
                                            .align(Alignment.TopStart)
                                            .padding(6.dp)
                                            .clip(RoundedCornerShape(999.dp))
                                            .background(if (isSeasonStart) PirateFlixAccent else Color.Black.copy(alpha = 0.72f))
                                            .padding(horizontal = 8.dp, vertical = 2.dp)
                                    )
                                    if (isWatched) {
                                        Text(
                                            "✓ Vu",
                                            color = Color.White,
                                            fontSize = 10.sp,
                                            fontWeight = FontWeight.Bold,
                                            modifier = Modifier
                                                .align(Alignment.TopEnd)
                                                .padding(6.dp)
                                                .clip(RoundedCornerShape(999.dp))
                                                .background(Color(0xDD16A34A))
                                                .padding(horizontal = 7.dp, vertical = 2.dp)
                                        )
                                    }
                                    if (!appState.isTV) {
                                        IconButton(
                                            onClick = { epMenuTarget = ep },
                                            modifier = Modifier
                                                .align(Alignment.BottomEnd)
                                                .padding(2.dp)
                                                .size(30.dp)
                                                .clip(CircleShape)
                                                .background(Color.Black.copy(alpha = 0.62f))
                                        ) {
                                            Icon(
                                                Icons.Default.MoreVert,
                                                contentDescription = "Options Déjà vu pour ${ep.displayTitle}",
                                                tint = Color.White,
                                                modifier = Modifier.size(16.dp)
                                            )
                                        }
                                    }
                                }
                                Text(
                                    ep.displayTitle,
                                    color = when {
                                        isFocused -> Color.Black
                                        isSelected -> PirateFlixAccent
                                        else -> Color.White
                                    },
                                    fontWeight = FontWeight.Bold,
                                    fontSize = if (appState.isTV) 14.sp else 13.sp,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                                val epDate = StremioClient.formatFrenchDate(ep.released)
                                if (!epDate.isNullOrBlank()) {
                                    Text(
                                        epDate,
                                        color = if (isFocused) Color.Black.copy(alpha = 0.65f) else Color.White.copy(alpha = 0.58f),
                                        fontSize = 11.sp,
                                        fontWeight = FontWeight.SemiBold,
                                        maxLines = 1
                                    )
                                }
                                Text(
                                    ep.overview?.takeIf { it.isNotBlank() } ?: " ",
                                    color = if (isFocused) Color.Black.copy(alpha = 0.72f) else Color.White.copy(alpha = 0.68f),
                                    fontSize = 11.sp,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                        }
                    }
                }

                epMenuTarget?.let { ep ->
                    val isWatched = appState.isEpisodeWatched(preview, ep.season, ep.episode, canonId)
                    AlertDialog(
                        onDismissRequest = { if (!DpadLongPressGuard.shouldIgnoreResidualClick()) epMenuTarget = null },
                        containerColor = Color(0xFF14141D),
                        titleContentColor = Color.White,
                        textContentColor = Color.White,
                        title = { Text(ep.displayTitle, fontWeight = FontWeight.Bold, fontSize = 17.sp) },
                        text = {
                            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                PirateFlixFocusPill(
                                    text = if (isWatched) "Retirer de « Déjà vu »" else "✓ Marquer comme déjà vu",
                                    selected = !isWatched,
                                    accentColor = Color(0xFF15803D),
                                    onClick = {
                                        if (isWatched) appState.unmarkEpisodeWatched(preview, ep, canonId)
                                        else appState.markEpisodeWatched(preview, ep, allEpisodes, canonId)
                                        epMenuTarget = null
                                    }
                                )
                                PirateFlixFocusPill(
                                    text = "Marquer tous les épisodes précédents comme vus",
                                    selected = false,
                                    onClick = {
                                        appState.markEpisodesThroughWatched(preview, ep, allEpisodes, canonId)
                                        epMenuTarget = null
                                    }
                                )
                                if (ep.season != null) {
                                    PirateFlixFocusPill(
                                        text = "Marquer toute la saison ${ep.season} comme vue",
                                        selected = false,
                                        onClick = {
                                            appState.markSeasonWatched(preview, ep.season, allEpisodes, canonId)
                                            epMenuTarget = null
                                        }
                                    )
                                }
                                PirateFlixFocusPill(
                                    text = "Marquer toute la série comme vue",
                                    selected = false,
                                    onClick = {
                                        appState.markSeriesWatched(preview, allEpisodes, canonId)
                                        epMenuTarget = null
                                    }
                                )
                            }
                        },
                        confirmButton = {
                            PirateFlixFocusPill(text = "Fermer", onClick = { epMenuTarget = null })
                        }
                    )
                }
            }
        }

        // Ligne « Saga » juste AU-DESSUS de « Parce que vous avez regardé » (dates de sortie chronologiques + bascule ordre scénaristique)
        val activeSaga = sagaResult
        if (activeSaga != null && sortedSagaItems.size >= 2) {
            val curIds = remember(detail, preview) {
                listOfNotNull(detail?.streamId, detail?.id, preview.id)
                    .map { it.substringBefore(":").lowercase() }
                    .toSet()
            }
            val curNorm = remember(detail, preview) {
                com.pirateflix.app.data.CinephileAssistant.normTitle(detail?.name ?: preview.name)
            }
            Column(
                verticalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.padding(top = 8.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = hPad)
                ) {
                    Column(modifier = Modifier.weight(1f).padding(end = 12.dp)) {
                        Text(
                            "🎬 Saga « ${activeSaga.name} » (${sortedSagaItems.size})",
                            color = Color.White,
                            fontWeight = FontWeight.Bold,
                            fontSize = if (appState.isTV) 20.sp else 16.sp,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                        Text(
                            if (sagaStoryOrder) {
                                if (activeSaga.hasStoryOrder) "Ordre scénaristique (chronologie de l'histoire)"
                                else "Ordre scénaristique (identique aux dates de sortie)"
                            } else "Ordre chronologique des dates de sortie",
                            color = Color(0xFF93C5FD),
                            fontSize = if (appState.isTV) 13.sp else 11.sp,
                            fontWeight = FontWeight.SemiBold
                        )
                    }
                    PirateFlixFocusPill(
                        text = if (sagaStoryOrder) "🎬 Scénaristique ⇄ Dates" else "📅 Date de sortie ⇄ Scénario",
                        selected = sagaStoryOrder,
                        onClick = { sagaStoryOrder = !sagaStoryOrder },
                        modifier = Modifier
                            .focusRequester(sagaSortFocus)
                            .onPreviewKeyEvent { kev ->
                                if (appState.isTV && kev.type == KeyEventType.KeyDown) {
                                    when (kev.key) {
                                        Key.DirectionDown -> {
                                            jumpToSaga()
                                            true
                                        }
                                        Key.DirectionUp -> {
                                            val eps = latestLinearEpisodes
                                            when {
                                                eps.isNotEmpty() -> {
                                                    val tIdx = lastFocusedEpisodeIdx.coerceIn(0, eps.lastIndex)
                                                    episodeRegistry.launchMove(scope) {
                                                        focusListItemSafely(tIdx, episodeRowState, episodeRegistry, tIdx, animate = false)
                                                    }
                                                }
                                                latestCredits.isNotEmpty() -> {
                                                    castRegistry.launchMove(scope) {
                                                        focusListItemSafely(0, castRowState, castRegistry, 0, animate = false)
                                                    }
                                                }
                                                else -> runCatching { playFocusRequester.requestFocus() }
                                            }
                                            true
                                        }
                                        else -> false
                                    }
                                } else false
                            }
                    )
                }

                LazyRow(
                    state = sagaRowState,
                    contentPadding = PaddingValues(horizontal = hPad),
                    horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 18.dp else 12.dp)
                ) {
                    itemsIndexed(sortedSagaItems, key = { _, e -> "saga_${e.id}_${if (sagaStoryOrder) 1 else 0}" }) { idx, entry ->
                        val entryPreview = remember(entry, sagaStoryOrder) {
                            val dateDisp = StremioClient.formatSagaDateVisible(entry.releaseDate)
                            val metaDisp = buildString {
                                if (dateDisp.isNotBlank()) append("📅 $dateDisp")
                                if (sagaStoryOrder && entry.storyNote.isNotBlank()) {
                                    if (isNotEmpty()) append(" • ")
                                    append(entry.storyNote)
                                }
                            }
                            entry.toPreview().copy(releaseInfo = metaDisp.ifBlank { entry.releaseDate })
                        }
                        val isCurrent = entry.id.substringBefore(":").lowercase() in curIds ||
                            (curNorm.length >= 4 && com.pirateflix.app.data.CinephileAssistant.normTitle(entry.name) == curNorm)
                        Box {
                            PosterCard(
                                item = entryPreview,
                                isTV = appState.isTV,
                                posterSize = appState.posterCardSize,
                                modifier = Modifier
                                    .onFocusChanged { if (it.isFocused || it.hasFocus) lastFocusedSagaIdx = idx }
                                    .tvHorizontalRowItemDpad(
                                        isTV = appState.isTV,
                                        itemIndex = idx,
                                        itemCount = sortedSagaItems.size,
                                        rowListState = sagaRowState,
                                        itemRegistry = sagaRegistry,
                                        scope = scope,
                                        onUp = { runCatching { sagaSortFocus.requestFocus() } },
                                        onDown = {
                                            if (latestSimilarRecs.isNotEmpty()) jumpToRecommendations()
                                        }
                                    ),
                                onClick = { if (!isCurrent) appState.openDetail(entry.toPreview()) },
                                onLongClick = { similarMenuTarget = entry.toPreview() }
                            )
                            Text(
                                text = if (sagaStoryOrder) "🎬 #${idx + 1}" else "#${idx + 1}",
                                color = Color.White,
                                fontSize = if (appState.isTV) 12.sp else 10.sp,
                                fontWeight = FontWeight.Black,
                                modifier = Modifier
                                    .align(Alignment.TopStart)
                                    .padding(8.dp)
                                    .background(Color(0xD9080C14), RoundedCornerShape(6.dp))
                                    .border(1.dp, if (isCurrent) PirateFlixAccent else Color.White.copy(alpha = 0.25f), RoundedCornerShape(6.dp))
                                    .padding(horizontal = 6.dp, vertical = 2.dp)
                            )
                            if (isCurrent) {
                                Text(
                                    text = "EN COURS",
                                    color = Color.White,
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.ExtraBold,
                                    modifier = Modifier
                                        .align(Alignment.TopEnd)
                                        .padding(8.dp)
                                        .background(PirateFlixAccent, RoundedCornerShape(6.dp))
                                        .padding(horizontal = 6.dp, vertical = 2.dp)
                                )
                            }
                        }
                    }
                }
            }
        }

        // Section « Parce que vous avez regardé [Nom] » (toujours montée dans l'arbre focus -> accès instantané en 1 clic Bas !)
        if (similarRecs.isNotEmpty()) {
            val recTitle = detail?.name?.takeIf { it.isNotBlank() && !StremioClient.isPoisonedAddonTitle(it) }
                ?: preview.name.takeIf { it.isNotBlank() && !StremioClient.isPoisonedAddonTitle(it) }
                ?: "ce titre"
            Column(
                verticalArrangement = Arrangement.spacedBy(12.dp),
                modifier = Modifier.padding(top = 8.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier.padding(horizontal = hPad)
                ) {
                    Icon(
                        Icons.Default.AutoAwesome,
                        contentDescription = null,
                        tint = PirateFlixAccent,
                        modifier = Modifier.size(if (appState.isTV) 22.dp else 18.dp)
                    )
                    Text(
                        "Parce que vous avez regardé « $recTitle »",
                        color = Color.White,
                        fontWeight = FontWeight.Bold,
                        fontSize = if (appState.isTV) 20.sp else 16.sp,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                LazyRow(
                    state = recRowState,
                    contentPadding = PaddingValues(horizontal = hPad),
                    horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 18.dp else 12.dp)
                ) {
                    itemsIndexed(similarRecs, key = { _, m -> "sim_${m.uniqueKey}" }) { idx, rec ->
                        PosterCard(
                            item = rec,
                            isTV = appState.isTV,
                            posterSize = appState.posterCardSize,
                            modifier = Modifier
                                .onFocusChanged { if (it.isFocused || it.hasFocus) lastFocusedRecIdx = idx }
                                .tvHorizontalRowItemDpad(
                                    isTV = appState.isTV,
                                    itemIndex = idx,
                                    itemCount = similarRecs.size,
                                    rowListState = recRowState,
                                    itemRegistry = recRegistry,
                                    scope = scope,
                                    onUp = {
                                        val eps = latestLinearEpisodes
                                        when {
                                            latestSagaItems.isNotEmpty() -> jumpToSaga()
                                            eps.isNotEmpty() -> {
                                                val targetIdx = lastFocusedEpisodeIdx.coerceIn(0, eps.lastIndex)
                                                episodeRegistry.launchMove(scope) {
                                                    focusListItemSafely(
                                                        targetIndex = targetIdx,
                                                        listState = episodeRowState,
                                                        registry = episodeRegistry,
                                                        scrollTargetIndex = targetIdx,
                                                        animate = false
                                                    )
                                                }
                                            }
                                            latestCredits.isNotEmpty() -> {
                                                castRegistry.launchMove(scope) {
                                                    focusListItemSafely(
                                                        targetIndex = 0,
                                                        listState = castRowState,
                                                        registry = castRegistry,
                                                        scrollTargetIndex = 0,
                                                        animate = false
                                                    )
                                                }
                                            }
                                            else -> runCatching { playFocusRequester.requestFocus() }
                                        }
                                    }
                                ),
                            onClick = { appState.openDetail(rec) },
                            onLongClick = { similarMenuTarget = rec }
                        )
                    }
                }
            }
        }
    }
    similarMenuTarget?.let { target ->
        PosterCardActionDialog(appState = appState, item = target, onDismiss = { similarMenuTarget = null })
    }
    if (showWatchParty) {
        val wpMedia = com.pirateflix.app.data.WatchPartyMedia(
            id = (detail?.streamId ?: preview.id).substringBefore(":"),
            type = preview.type,
            name = detail?.name?.takeIf { it.isNotBlank() } ?: preview.name,
            poster = detail?.poster ?: preview.poster,
            episodeId = selectedEpisodeId
        )
        WatchPartyDialog(
            appState = appState,
            contextMedia = wpMedia,
            isCurrentlyPlaying = false,
            onStartPlayback = {
                if (streams.isNotEmpty()) launchPlayer(0, resume = false)
                else pendingAutoLaunch = true
            },
            onDismiss = { showWatchParty = false }
        )
    }
}

private fun formatShortMinSec(sec: Double): String {
    val total = sec.toInt().coerceAtLeast(0)
    return "%d:%02d".format(total / 60, total % 60)
}

@Composable
fun PersonDetailScreen(appState: AppState, person: CastMember) {
    var profile by remember(person.id) { mutableStateOf<PersonProfile?>(null) }
    var isLoading by remember(person.id) { mutableStateOf(true) }
    var filter by remember(person.id) { mutableStateOf("all") }
    var bioExpanded by remember(person.id) { mutableStateOf(false) }
    var bioOverflows by remember(person.id) { mutableStateOf(false) }
    var menuItem by remember { mutableStateOf<MetaPreview?>(null) }

    LaunchedEffect(person.id) {
        isLoading = true
        bioExpanded = false
        bioOverflows = false
        profile = StremioClient.fetchPersonDetail(person, appState.effectiveTmdbApiKey)
        isLoading = false
    }

    val hPad = if (appState.isTV) 48.dp else 16.dp
    val allCredits = profile?.filmography ?: emptyList()
    val moviesCount = remember(allCredits) { allCredits.count { it.preview.type == "movie" } }
    val seriesCount = remember(allCredits) { allCredits.count { it.preview.type != "movie" } }
    val visibleCredits = remember(allCredits, filter) {
        when (filter) {
            "movie" -> allCredits.filter { it.preview.type == "movie" }
            "series" -> allCredits.filter { it.preview.type != "movie" }
            else -> allCredits
        }
    }
    val minColDp = ((if (appState.isTV) appState.posterCardSize.tvWidthDp else appState.posterCardSize.mobileWidthDp) + 6).dp
    val scope = rememberCoroutineScope()
    val personGridState = rememberLazyGridState()
    val personGridRegistry = remember(person.id, filter) { TvFocusRegistry() }
    val backBtnFocus = remember { FocusRequester() }
    val hSpace = 14.dp

    LaunchedEffect(person.id) {
        if (appState.isTV) {
            runCatching { backBtnFocus.requestFocus() }
        }
    }

    val buckets = profile?.directorBuckets
    val dirSections = remember(buckets) {
        if (buckets == null) emptyList()
        else listOf(
            Triple("features", "🎬 Longs-métrages", buckets.features),
            Triple("mediums", "🎞️ Moyens-métrages (30–59 min)", buckets.mediums),
            Triple("shorts", "📽️ Courts-métrages (< 30 min)", buckets.shorts),
            Triple("series", "📺 Séries & Mini-séries réalisés", buckets.series)
        ).filter { it.third.isNotEmpty() }
    }
    fun fmtRt(mins: Int): String? {
        if (mins <= 0) return null
        if (mins < 60) return "$mins min"
        val h = mins / 60; val r = mins % 60
        return if (r > 0) "${h}h %02d".format(r) else "${h}h"
    }

    BoxWithConstraints(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF0B0B10))
    ) {
        val cols = ((maxWidth - hPad * 2 + hSpace) / (minColDp + hSpace)).toInt().coerceAtLeast(if (appState.isTV) 4 else 2)
        LazyVerticalGrid(
            state = personGridState,
            columns = GridCells.Fixed(cols),
            modifier = Modifier.fillMaxSize(),
            contentPadding = PaddingValues(start = hPad, end = hPad, top = if (appState.isTV) 20.dp else 12.dp, bottom = 48.dp),
            horizontalArrangement = Arrangement.spacedBy(hSpace),
            verticalArrangement = Arrangement.spacedBy(18.dp)
        ) {
            item(span = { GridItemSpan(cols) }) {
                val photo = profile?.photoUrl ?: person.photoUrl
                val displayName = profile?.name ?: person.name
                val profText = StremioClient.translateJobToFrench(
                    (profile?.professionFr ?: person.roleFr).ifBlank { if (buckets != null) "Réalisateur" else "" }
                )
                val worksTotal = if (buckets != null) {
                    buckets.features.size + buckets.mediums.size + buckets.shorts.size + buckets.series.size
                } else allCredits.size

                Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    // En-tête cinéma style fiche film/série (safe-area + fond portrait flouté + portrait centré + pilules + bio pliable 4 lignes)
                    Box(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(22.dp))
                            .background(Color(0xFF10131C))
                    ) {
                        if (!photo.isNullOrBlank()) {
                            AsyncImage(
                                model = photo,
                                contentDescription = null,
                                contentScale = ContentScale.Crop,
                                modifier = Modifier
                                    .matchParentSize()
                                    .graphicsLayer { alpha = 0.24f }
                            )
                        }
                        Box(
                            modifier = Modifier
                                .matchParentSize()
                                .background(
                                    Brush.verticalGradient(
                                        0.0f to Color(0x880B0B10),
                                        0.62f to Color(0xDD0B0B10),
                                        1.0f to Color(0xFF0B0B10)
                                    )
                                )
                        )

                        Column(
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.spacedBy(10.dp),
                            modifier = Modifier
                                .fillMaxWidth()
                                .statusBarsPadding()
                                .padding(horizontal = if (appState.isTV) 28.dp else 16.dp, vertical = 18.dp)
                        ) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(12.dp),
                                modifier = Modifier.fillMaxWidth()
                            ) {
                                PirateFlixFocusIconButton(
                                    icon = Icons.AutoMirrored.Filled.ArrowBack,
                                    contentDescription = "Retour",
                                    modifier = Modifier.focusRequester(backBtnFocus),
                                    onClick = { appState.closePerson() }
                                )
                                Text(
                                    if (buckets != null) "Alphanéma • Filmographie intégrale" else "Personnalité & Filmographie",
                                    color = Color.White.copy(alpha = 0.72f),
                                    fontSize = 13.sp,
                                    fontWeight = FontWeight.SemiBold
                                )
                            }

                            Box(
                                contentAlignment = Alignment.Center,
                                modifier = Modifier
                                    .width(if (appState.isTV) 156.dp else 128.dp)
                                    .height(if (appState.isTV) 196.dp else 162.dp)
                                    .clip(RoundedCornerShape(18.dp))
                                    .background(Color(0xFF1D2230))
                                    .border(1.5.dp, Color.White.copy(alpha = 0.24f), RoundedCornerShape(18.dp))
                            ) {
                                if (!photo.isNullOrBlank()) {
                                    AsyncImage(
                                        model = photo,
                                        contentDescription = displayName,
                                        contentScale = ContentScale.Crop,
                                        alignment = Alignment.TopCenter,
                                        modifier = Modifier.fillMaxSize()
                                    )
                                } else {
                                    Text(displayName.take(1).uppercase(), color = Color.White, fontSize = 46.sp, fontWeight = FontWeight.Black)
                                }
                            }

                            Text(
                                displayName,
                                color = Color.White,
                                fontSize = if (appState.isTV) 32.sp else 24.sp,
                                fontWeight = FontWeight.Black,
                                textAlign = androidx.compose.ui.text.style.TextAlign.Center
                            )

                            Row(
                                horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.CenterHorizontally),
                                verticalAlignment = Alignment.CenterVertically
                            ) {
                                if (profText.isNotBlank()) {
                                    Text(
                                        profText,
                                        color = Color.White,
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.ExtraBold,
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(999.dp))
                                            .background(AppBrandTheme.accent.copy(alpha = 0.24f))
                                            .border(1.dp, AppBrandTheme.accent.copy(alpha = 0.65f), RoundedCornerShape(999.dp))
                                            .padding(horizontal = 12.dp, vertical = 5.dp)
                                    )
                                }
                                if (worksTotal > 0) {
                                    Text(
                                        "🎬 $worksTotal ${if (worksTotal > 1) "œuvres" else "œuvre"}",
                                        color = Color.White.copy(alpha = 0.92f),
                                        fontSize = 12.sp,
                                        fontWeight = FontWeight.Bold,
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(999.dp))
                                            .background(Color.White.copy(alpha = 0.11f))
                                            .border(1.dp, Color.White.copy(alpha = 0.20f), RoundedCornerShape(999.dp))
                                            .padding(horizontal = 12.dp, vertical = 5.dp)
                                    )
                                }
                            }

                            if (!profile?.birthInfoFr.isNullOrBlank()) {
                                Text(
                                    profile?.birthInfoFr ?: "",
                                    color = Color.White.copy(alpha = 0.72f),
                                    fontSize = 12.sp,
                                    textAlign = androidx.compose.ui.text.style.TextAlign.Center
                                )
                            }

                            val bioTxt = profile?.biographyFr?.trim().orEmpty()
                            if (bioTxt.isNotEmpty()) {
                                Column(
                                    horizontalAlignment = Alignment.Start,
                                    verticalArrangement = Arrangement.spacedBy(6.dp),
                                    modifier = Modifier
                                        .fillMaxWidth()
                                        .widthIn(max = 760.dp)
                                        .padding(top = 4.dp)
                                ) {
                                    Text(
                                        bioTxt,
                                        color = Color.White.copy(alpha = 0.88f),
                                        fontSize = if (appState.isTV) 14.sp else 13.5.sp,
                                        lineHeight = 20.sp,
                                        maxLines = if (bioExpanded) Int.MAX_VALUE else 4,
                                        overflow = TextOverflow.Ellipsis,
                                        onTextLayout = { res ->
                                            if (!bioExpanded && res.hasVisualOverflow) {
                                                bioOverflows = true
                                            }
                                        }
                                    )
                                    if (bioOverflows || bioExpanded || bioTxt.length > 260) {
                                        PirateFlixFocusPill(
                                            text = if (bioExpanded) "Voir moins" else "Voir plus",
                                            selected = false,
                                            onClick = { bioExpanded = !bioExpanded },
                                            fontSize = 12.sp,
                                            horizontalPadding = 12.dp,
                                            verticalPadding = 5.dp
                                        )
                                    }
                                }
                            }
                        }
                    }

                    if (isLoading) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp, color = AppBrandTheme.accent)
                            Text("Chargement de la filmographie complète et des sagas associées...", color = Color.White.copy(alpha = 0.72f), fontSize = 13.sp)
                        }
                    } else if (buckets != null) {
                        Text(
                            "Filmographie complète (${allCredits.size})",
                            color = Color.White,
                            fontSize = if (appState.isTV) 22.sp else 17.sp,
                            fontWeight = FontWeight.Black
                        )
                        if (dirSections.size > 1) {
                            LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                item {
                                    PirateFlixFocusPill(
                                        text = "Tout (${allCredits.size})",
                                        selected = filter == "all",
                                        onClick = { filter = "all" },
                                        fontSize = 13.sp,
                                        horizontalPadding = 14.dp,
                                        verticalPadding = 7.dp
                                    )
                                }
                                items(dirSections) { (key, title, list) ->
                                    PirateFlixFocusPill(
                                        text = "${title.substringAfter(' ')} (${list.size})",
                                        selected = filter == key,
                                        onClick = { filter = key },
                                        fontSize = 13.sp,
                                        horizontalPadding = 14.dp,
                                        verticalPadding = 7.dp
                                    )
                                }
                            }
                        }
                    } else {
                        Text(
                            "Filmographie complète (${allCredits.size})",
                            color = Color.White,
                            fontSize = if (appState.isTV) 22.sp else 17.sp,
                            fontWeight = FontWeight.Black
                        )
                        if (allCredits.isNotEmpty()) {
                            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                PirateFlixFocusPill(
                                    text = "Tout (${allCredits.size})",
                                    selected = filter == "all",
                                    onClick = { filter = "all" },
                                    fontSize = 13.sp,
                                    horizontalPadding = 14.dp,
                                    verticalPadding = 7.dp
                                )
                                PirateFlixFocusPill(
                                    text = "Films ($moviesCount)",
                                    selected = filter == "movie",
                                    onClick = { filter = "movie" },
                                    fontSize = 13.sp,
                                    horizontalPadding = 14.dp,
                                    verticalPadding = 7.dp
                                )
                                PirateFlixFocusPill(
                                    text = "Séries ($seriesCount)",
                                    selected = filter == "series",
                                    onClick = { filter = "series" },
                                    fontSize = 13.sp,
                                    horizontalPadding = 14.dp,
                                    verticalPadding = 7.dp
                                )
                            }
                        } else {
                            Text("Aucune œuvre répertoriée pour cette personnalité.", color = Color.White.copy(alpha = 0.6f), fontSize = 13.sp)
                        }
                    }
                }
            }

            if (buckets != null) {
                val visibleSecs = if (filter == "all") dirSections else dirSections.filter { it.first == filter }
                visibleSecs.forEach { (secKey, secTitle, secItems) ->
                    item(key = "hdr_$secKey", span = { GridItemSpan(cols) }) {
                        Text(
                            "$secTitle (${secItems.size})",
                            color = Color.White,
                            fontSize = if (appState.isTV) 19.sp else 16.sp,
                            fontWeight = FontWeight.Black,
                            modifier = Modifier.padding(top = 6.dp)
                        )
                    }
                    itemsIndexed(secItems, key = { idx, it -> "d_${secKey}_${it.preview.uniqueKey}_$idx" }) { _, credit ->
                        PosterCard(
                            item = credit.preview,
                            isTV = appState.isTV,
                            posterSize = appState.posterCardSize,
                            subtitleNote = listOfNotNull(credit.year, fmtRt(credit.runtimeMinutes)).joinToString(" • ").takeIf { it.isNotBlank() },
                            onClick = { appState.openDetail(credit.preview) },
                            onLongClick = { menuItem = credit.preview }
                        )
                    }
                }
                if (filter == "all" && buckets.sagas.isNotEmpty()) {
                    buckets.sagas.forEachIndexed { sIdx, sg ->
                        item(key = "saga_hdr_$sIdx", span = { GridItemSpan(cols) }) {
                            Column(Modifier.padding(top = 10.dp)) {
                                Text(
                                    "🔗 Saga associée : ${sg.sagaName} (${sg.items.size})",
                                    color = Color.White,
                                    fontSize = if (appState.isTV) 19.sp else 16.sp,
                                    fontWeight = FontWeight.Black
                                )
                                Text(
                                    "Suggéré en lien avec « ${sg.viaTitle} » (autres films de la franchise)",
                                    color = Color.White.copy(alpha = 0.65f),
                                    fontSize = 12.sp
                                )
                            }
                        }
                        itemsIndexed(sg.items, key = { idx, it -> "saga_${sIdx}_${it.uniqueKey}_$idx" }) { _, mp ->
                            PosterCard(
                                item = mp,
                                isTV = appState.isTV,
                                posterSize = appState.posterCardSize,
                                subtitleNote = mp.releaseInfo,
                                onClick = { appState.openDetail(mp) },
                                onLongClick = { menuItem = mp }
                            )
                        }
                    }
                }
            } else {
                itemsIndexed(visibleCredits, key = { idx, it -> "${it.preview.uniqueKey}_${it.year ?: ""}_$idx" }) { idx, credit ->
                    PosterCard(
                        item = credit.preview,
                        isTV = appState.isTV,
                        posterSize = appState.posterCardSize,
                        subtitleNote = listOfNotNull(credit.year, credit.roleFr).joinToString(" • ").takeIf { it.isNotBlank() },
                        modifier = Modifier.tvGridDpad(
                            isTV = appState.isTV,
                            index = idx,
                            count = visibleCredits.size,
                            columns = cols,
                            gridState = personGridState,
                            registry = personGridRegistry,
                            scope = scope,
                            gridIndexOffset = 1,
                            onUpFromTopRow = {
                                scope.launch {
                                    runCatching { personGridState.animateScrollToItem(0) }
                                    runCatching { backBtnFocus.requestFocus() }
                                }
                            }
                        ),
                        onClick = { appState.openDetail(credit.preview) },
                        onLongClick = { menuItem = credit.preview }
                    )
                }
            }
        }
    }

    menuItem?.let { target ->
        PosterCardActionDialog(appState = appState, item = target, onDismiss = { menuItem = null })
    }
}
