package com.pinceflix.app.ui

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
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
import com.pinceflix.app.data.*
import com.pinceflix.app.store.AppState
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
    var pendingAutoLaunch by remember(preview.uniqueKey) { mutableStateOf(false) }
    var unavailableLangMessage by remember(preview.uniqueKey) { mutableStateOf<String?>(null) }
    var showUnavailableDialog by remember(preview.uniqueKey) { mutableStateOf(false) }
    var credits by remember(preview.uniqueKey) { mutableStateOf<List<CastMember>>(emptyList()) }
    var similarRecs by remember(preview.uniqueKey) { mutableStateOf<List<MetaPreview>>(emptyList()) }
    var similarMenuTarget by remember(preview.uniqueKey) { mutableStateOf<MetaPreview?>(null) }
    var translatedByEpId by remember(preview.uniqueKey) { mutableStateOf<Map<String, VideoEpisode>>(emptyMap()) }

    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val detailListState = rememberLazyListState()
    val playFocusRequester = remember { FocusRequester() }
    val activeSeasonFocus = remember { FocusRequester() }
    val episodeRegistry = remember(preview.uniqueKey, selectedSeason) { TvFocusRegistry() }

    val allEpisodes = remember(detail) {
        (detail?.videos ?: emptyList()).sortedWith(compareBy<VideoEpisode>({ it.season ?: 999 }, { it.episode ?: 999 }))
    }
    val seasons = remember(allEpisodes) {
        allEpisodes.mapNotNull { it.season }.distinct().sorted()
    }
    val seasonEpisodes = remember(allEpisodes, selectedSeason, translatedByEpId) {
        allEpisodes
            .filter { (it.season ?: 1) == selectedSeason }
            .map { translatedByEpId[it.id] ?: it }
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
        val enriched = detail?.toPreview() ?: preview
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
            com.pinceflix.app.data.TalkBackSubtitleEngine.warmUpNeuralServer()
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
        val prefLang = appState.preferredLanguageMode(preview, detail?.streamId)
        val screenCaps = StremioClient.detectScreenCapabilities(context)
        val verifiedStreams = StremioClient.filterAndSortStreamsForEpisode(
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
            maxQualityPref = appState.maxQualityPref
        )
        streams = verifiedStreams
        val langSel = StremioClient.selectStreamForLanguage(verifiedStreams, foundSubs, prefLang, resolvedOrigLang)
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
            com.pinceflix.app.data.TalkBackSubtitleEngine.warmUpNeuralServer()
        }
        launch { appState.refreshWatchProgressQuick() }
        val base = appState.activeBaseURL
        isLoading = true
        val raw = StremioClient.fetchMeta(base, preview.type, preview.id)
            ?: MetaDetail(preview.id, preview.type, preview.name, preview.poster, preview.background, preview.description, preview.releaseInfo, preview.imdbRating, preview.genres)
        val enriched = StremioClient.enrichFrench(base, raw, appState.effectiveTmdbApiKey)
        detail = enriched

        // Charge la distribution (acteurs, doubleurs, réalisateurs) et les recommandations « Parce que vous avez regardé » en parallèle
        launch {
            credits = StremioClient.fetchCredits(preview.copy(genres = enriched.genres), appState.effectiveTmdbApiKey, enriched.streamId)
        }
        launch {
            val seedPreview = enriched.toPreview()
            val tmdbRecs = StremioClient.fetchRecommendations(seedPreview, appState.effectiveTmdbApiKey, enriched.streamId)
            val fallbackRecs = appState.relatedRecommendationsFromCatalog(seedPreview)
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

    // Traduit automatiquement en français tous les titres (`title` OU `name`) et résumés d'épisodes de la saison affichée
    LaunchedEffect(detail?.id, selectedSeason, allEpisodes.size) {
        val rawSeason = allEpisodes.filter { (it.season ?: 1) == selectedSeason }
        val needsTr = rawSeason.any { ep ->
            val t = ep.title?.takeIf { it.isNotBlank() } ?: ep.name
            StremioClient.needsFrenchTranslation(t) || StremioClient.needsFrenchTranslation(ep.overview)
        }
        if (rawSeason.isNotEmpty() && needsTr) {
            val translated = StremioClient.translateEpisodesToFrench(rawSeason)
            val merged = translatedByEpId.toMutableMap()
            translated.forEach { merged[it.id] = it }
            translatedByEpId = merged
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
    // Index exact dans LazyColumn où démarrent les épisodes (pour scroll déterministe fluide)
    val episodesScrollOffset = 2 +
        (if (credits.isNotEmpty()) 1 else 0) +
        (if (showSources && streams.isNotEmpty()) 1 else 0) +
        (if (seasons.isNotEmpty()) 1 else 0)

    LazyColumn(
        state = detailListState,
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF0B0B10)),
        contentPadding = PaddingValues(bottom = 48.dp),
        verticalArrangement = Arrangement.spacedBy(18.dp)
    ) {
        // Billboard supérieur
        item {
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
                PinceflixFocusIconButton(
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
        item {
            Column(
                modifier = Modifier.padding(horizontal = hPad),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                var showMediaWatchedDialog by remember { mutableStateOf(false) }
                Row(
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    PinceflixFocusButton(
                        text = playLabel,
                        icon = Icons.Default.PlayArrow,
                        primary = true,
                        onClick = {
                            if (streams.isNotEmpty()) {
                                val resolvedOrigLang = detail?.originalLanguage ?: preview.originalLanguage
                                val prefLang = appState.preferredLanguageMode(preview, detail?.streamId)
                                val langSel = StremioClient.selectStreamForLanguage(streams, subtitles, prefLang, resolvedOrigLang)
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
                        AlertDialog(
                            onDismissRequest = { showMediaWatchedDialog = false },
                            containerColor = Color(0xFF14141D),
                            titleContentColor = Color.White,
                            textContentColor = Color.White,
                            title = { Text(displayMeta.name, fontWeight = FontWeight.Bold) },
                            text = {
                                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                    if (isMovie) {
                                        PinceflixFocusPill(
                                            text = if (alreadySeen) "Retirer ce film de « Déjà vu »" else "✓ Marquer ce film comme déjà vu",
                                            selected = !alreadySeen,
                                            accentColor = Color(0xFF15803D),
                                            onClick = {
                                                if (alreadySeen) appState.unmarkMovieWatched(preview, canonId)
                                                else appState.markMovieWatched(preview, canonId)
                                                showMediaWatchedDialog = false
                                            }
                                        )
                                    } else {
                                        PinceflixFocusPill(
                                            text = "✓ Marquer toute la série comme vue",
                                            selected = true,
                                            accentColor = Color(0xFF15803D),
                                            onClick = {
                                                appState.markSeriesWatched(preview, allEpisodes, canonId)
                                                showMediaWatchedDialog = false
                                            }
                                        )
                                    }
                                }
                            },
                            confirmButton = {
                                PinceflixFocusPill(text = "Fermer", onClick = { showMediaWatchedDialog = false })
                            }
                        )
                    }

                    PinceflixFocusButton(
                        text = if (appState.isFavorite(displayMeta)) "✓ Ma liste" else "+ Ma liste",
                        onClick = { appState.toggleFavorite(displayMeta) }
                    )

                    PinceflixFocusIconButton(
                        icon = Icons.Default.ThumbUp,
                        contentDescription = "J'aime ce titre",
                        activeColor = if (appState.isLiked(displayMeta)) Color(0xFF16A34A) else null,
                        onClick = { appState.setRating(ContentRating.LIKED, displayMeta) }
                    )

                    PinceflixFocusIconButton(
                        icon = Icons.Default.ThumbDown,
                        contentDescription = "Je n'aime pas ce titre",
                        activeColor = if (appState.isDisliked(displayMeta)) Color(0xFFDC2626) else null,
                        onClick = { appState.setRating(ContentRating.DISLIKED, displayMeta) }
                    )

                    PinceflixFocusButton(
                        text = "Sources (${streams.size})",
                        onClick = { showSources = !showSources }
                    )

                    if (!appState.isTV) {
                        PinceflixFocusIconButton(
                            icon = Icons.Default.MoreVert,
                            contentDescription = "Options Déjà vu",
                            onClick = { showMediaWatchedDialog = true }
                        )
                    }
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
                        CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp, color = Color(0xFFE50914))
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
                            PinceflixFocusButton(
                                text = "Compris",
                                primary = true,
                                onClick = { showUnavailableDialog = false }
                            )
                        },
                        dismissButton = {
                            if (streams.isNotEmpty()) {
                                PinceflixFocusButton(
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
            item {
                Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                    Text(
                        "Distribution & Équipe",
                        color = Color.White,
                        fontWeight = FontWeight.Bold,
                        fontSize = if (appState.isTV) 20.sp else 16.sp,
                        modifier = Modifier.padding(horizontal = hPad)
                    )
                    LazyRow(
                        contentPadding = PaddingValues(horizontal = hPad),
                        horizontalArrangement = Arrangement.spacedBy(14.dp)
                    ) {
                        items(credits, key = { it.id }) { member ->
                            CastAvatarChip(
                                member = member,
                                isTV = appState.isTV,
                                onClick = { appState.openPerson(member) }
                            )
                        }
                    }
                }
            }
        }

        // Liste manuelle des sources si ouverte (filtres VF/VO/Qualité + badge Dernière utilisée + badge écran)
        if (showSources && streams.isNotEmpty()) {
            item {
                val screenCaps = remember { StremioClient.detectScreenCapabilities(context) }
                var srcLangFilter by remember { mutableStateOf("all") } // all, vf, vostfr
                var srcQualFilter by remember { mutableStateOf("all") } // all, 2160, 1080, 720
                val resolvedOrigLang = detail?.originalLanguage ?: preview.originalLanguage
                val hasExtFr = subtitles.any { it.isFrench }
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
                Column(
                    modifier = Modifier.padding(horizontal = hPad),
                    verticalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    Text(
                        "Sources disponibles (${filteredIndexed.size}/${streams.size}) • Écran : ${screenCaps.summaryLabel}",
                        color = Color.White,
                        fontWeight = FontWeight.Bold
                    )
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.horizontalScroll(rememberScrollState())
                    ) {
                        listOf("all" to "Toutes langues", "vf" to "VF", "vostfr" to "VOSTFR").forEach { (id, lbl) ->
                            PinceflixFocusPill(
                                text = lbl,
                                selected = srcLangFilter == id,
                                onClick = { srcLangFilter = id },
                                fontSize = 12.sp,
                                horizontalPadding = 12.dp,
                                verticalPadding = 6.dp
                            )
                        }
                        listOf("all" to "Toutes qualités", "2160" to "4K", "1080" to "1080p", "720" to "720p").forEach { (id, lbl) ->
                            PinceflixFocusPill(
                                text = lbl,
                                selected = srcQualFilter == id,
                                onClick = { srcQualFilter = id },
                                fontSize = 12.sp,
                                horizontalPadding = 12.dp,
                                verticalPadding = 6.dp
                            )
                        }
                    }
                    filteredIndexed.take(16).forEach { (origIdx, st) ->
                        val isLast = appState.isLastUsedStream(preview, st, detail?.streamId)
                        val qa = StremioClient.analyzeStreamQuality(st, screenCaps, appState.adaptToScreen, appState.maxQualityPref)
                        PinceflixFocusRow(
                            onClick = { launchPlayer(origIdx, resume = resumeSeconds >= 5.0) },
                            modifier = Modifier.fillMaxWidth()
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
                                tint = if (isFocused) Color.Black else Color(0xFFE50914)
                            )
                        }
                    }
                }
            }
        }

        // Saisons & Épisodes (maintenir OK sur une saison ou un épisode -> menu Déjà vu !)
        if (seasons.isNotEmpty()) {
            item {
                val canonId = detail?.id ?: preview.id
                LazyRow(
                    contentPadding = PaddingValues(horizontal = hPad),
                    horizontalArrangement = Arrangement.spacedBy(8.dp)
                ) {
                    items(seasons) { s ->
                        var showSeasonMenu by remember(s) { mutableStateOf(false) }
                        val sEps = allEpisodes.filter { (it.season ?: 1) == s }
                        val allSeasonWatched = sEps.isNotEmpty() && sEps.all { appState.isEpisodeWatched(preview, it.season, it.episode, canonId) }
                        PinceflixFocusPill(
                            text = (if (s == 0) "Spéciaux" else "Saison $s") + (if (allSeasonWatched) " ✓" else ""),
                            selected = selectedSeason == s,
                            onClick = { selectedSeason = s },
                            onLongClick = { showSeasonMenu = true },
                            modifier = (if (selectedSeason == s) Modifier.focusRequester(activeSeasonFocus) else Modifier)
                                .onPreviewKeyEvent { ev ->
                                    if (appState.isTV && ev.type == KeyEventType.KeyDown && ev.key == Key.DirectionDown && seasonEpisodes.isNotEmpty()) {
                                        episodeRegistry.launchMove(scope) {
                                            focusListItemSafely(
                                                targetIndex = 0,
                                                listState = detailListState,
                                                registry = episodeRegistry,
                                                scrollTargetIndex = episodesScrollOffset,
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
                                        PinceflixFocusPill(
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
                                            PinceflixFocusPill(
                                                text = "Marquer cette saison et les précédentes comme vues",
                                                selected = false,
                                                onClick = {
                                                    appState.markSeasonsThroughWatched(preview, s, allEpisodes, canonId)
                                                    showSeasonMenu = false
                                                }
                                            )
                                        }
                                        PinceflixFocusPill(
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
                                    PinceflixFocusPill(text = "Fermer", onClick = { showSeasonMenu = false })
                                }
                            )
                        }
                    }
                }
            }

            itemsIndexed(seasonEpisodes, key = { _, it -> it.id }, contentType = { _, _ -> "episode_row" }) { epIdx, ep ->
                val isSelected = ep.id == selectedEpisodeId
                val canonId = detail?.id ?: preview.id
                val isWatched = appState.isEpisodeWatched(preview, ep.season, ep.episode, canonId)
                var showWatchedMenu by remember(ep.id) { mutableStateOf(false) }
                val epThumbUrl = ep.thumbnail ?: displayMeta.background ?: displayMeta.poster
                val epThumbReq = remember(epThumbUrl) {
                    if (epThumbUrl.isNullOrBlank()) null
                    else ImageRequest.Builder(context)
                        .data(epThumbUrl)
                        .size(320, 180)
                        .precision(Precision.INEXACT)
                        .allowHardware(true)
                        .crossfade(false)
                        .build()
                }

                PinceflixFocusRow(
                    onClick = {
                        selectedEpisodeId = ep.id
                        scope.launch {
                            loadStreamsFor(ep.id, ep.season, ep.episode, autoPlayNow = appState.autoPlayFirstStream)
                        }
                    },
                    onLongClick = { showWatchedMenu = true },
                    selected = isSelected,
                    unfocusedBg = Color(0xFF14141D),
                    selectedBg = Color(0xFF261218),
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(horizontal = hPad)
                        .tvVerticalListDpad(
                            isTV = appState.isTV,
                            index = epIdx,
                            count = seasonEpisodes.size,
                            listState = detailListState,
                            registry = episodeRegistry,
                            scope = scope,
                            scrollIndexOffset = episodesScrollOffset,
                            onUpFromFirst = { runCatching { activeSeasonFocus.requestFocus() } }
                        )
                ) { isFocused ->
                    Box {
                        if (epThumbReq != null) {
                            AsyncImage(
                                model = epThumbReq,
                                contentDescription = null,
                                contentScale = ContentScale.Crop,
                                modifier = Modifier
                                    .width(if (appState.isTV) 180.dp else 120.dp)
                                    .height(if (appState.isTV) 102.dp else 68.dp)
                                    .clip(RoundedCornerShape(8.dp))
                            )
                        } else {
                            Box(
                                modifier = Modifier
                                    .width(if (appState.isTV) 180.dp else 120.dp)
                                    .height(if (appState.isTV) 102.dp else 68.dp)
                                    .clip(RoundedCornerShape(8.dp))
                                    .background(Color(0xFF20202C))
                            )
                        }
                        if (isWatched) {
                            Text(
                                "✓ Vu",
                                color = Color.White,
                                fontSize = 11.sp,
                                fontWeight = FontWeight.Bold,
                                modifier = Modifier
                                    .align(Alignment.TopEnd)
                                    .padding(6.dp)
                                    .clip(RoundedCornerShape(999.dp))
                                    .background(Color(0xDD16A34A))
                                    .padding(horizontal = 8.dp, vertical = 2.dp)
                            )
                        }
                    }
                    Spacer(Modifier.width(14.dp))
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                        Text(
                            ep.displayTitle,
                            color = when {
                                isFocused -> Color.Black
                                isSelected -> Color(0xFFE50914)
                                else -> Color.White
                            },
                            fontWeight = FontWeight.Bold,
                            fontSize = if (appState.isTV) 16.sp else 14.sp,
                            maxLines = 2
                        )
                        val epDate = StremioClient.formatFrenchDate(ep.released)
                        if (!epDate.isNullOrBlank()) {
                            Text(
                                "Sortie : $epDate",
                                color = if (isFocused) Color.Black.copy(alpha = 0.65f) else Color.White.copy(alpha = 0.58f),
                                fontSize = 11.sp,
                                fontWeight = FontWeight.SemiBold,
                                maxLines = 1
                            )
                        }
                        if (!ep.overview.isNullOrBlank()) {
                            Text(
                                ep.overview,
                                color = if (isFocused) Color.Black.copy(alpha = 0.72f) else Color.White.copy(alpha = 0.7f),
                                fontSize = 12.sp,
                                maxLines = 2,
                                overflow = TextOverflow.Ellipsis
                            )
                        }
                    }
                    if (appState.isTV) {
                        Icon(
                            Icons.Default.PlayArrow,
                            contentDescription = "Lire (maintenir OK pour Déjà vu)",
                            tint = if (isFocused) Color.Black else Color.White
                        )
                    } else {
                        IconButton(onClick = { showWatchedMenu = true }) {
                            Icon(
                                Icons.Default.MoreVert,
                                contentDescription = "Options Déjà vu pour ${ep.displayTitle}",
                                tint = Color.White
                            )
                        }
                    }
                }

                if (showWatchedMenu) {
                    AlertDialog(
                        onDismissRequest = { if (!DpadLongPressGuard.shouldIgnoreResidualClick()) showWatchedMenu = false },
                        containerColor = Color(0xFF14141D),
                        titleContentColor = Color.White,
                        textContentColor = Color.White,
                        title = { Text(ep.displayTitle, fontWeight = FontWeight.Bold, fontSize = 17.sp) },
                        text = {
                            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                                PinceflixFocusPill(
                                    text = if (isWatched) "Retirer de « Déjà vu »" else "✓ Marquer comme déjà vu",
                                    selected = !isWatched,
                                    accentColor = Color(0xFF15803D),
                                    onClick = {
                                        if (isWatched) appState.unmarkEpisodeWatched(preview, ep, canonId)
                                        else appState.markEpisodeWatched(preview, ep, allEpisodes, canonId)
                                        showWatchedMenu = false
                                    }
                                )
                                PinceflixFocusPill(
                                    text = "Marquer tous les épisodes précédents comme vus",
                                    selected = false,
                                    onClick = {
                                        appState.markEpisodesThroughWatched(preview, ep, allEpisodes, canonId)
                                        showWatchedMenu = false
                                    }
                                )
                                if (ep.season != null) {
                                    PinceflixFocusPill(
                                        text = "Marquer toute la saison ${ep.season} comme vue",
                                        selected = false,
                                        onClick = {
                                            appState.markSeasonWatched(preview, ep.season, allEpisodes, canonId)
                                            showWatchedMenu = false
                                        }
                                    )
                                }
                                PinceflixFocusPill(
                                    text = "Marquer toute la série comme vue",
                                    selected = false,
                                    onClick = {
                                        appState.markSeriesWatched(preview, allEpisodes, canonId)
                                        showWatchedMenu = false
                                    }
                                )
                            }
                        },
                        confirmButton = {
                            PinceflixFocusPill(text = "Fermer", onClick = { showWatchedMenu = false })
                        }
                    )
                }
            }
        }

        // Section « Parce que vous avez regardé [Nom] » (en dessous du casting et des épisodes)
        if (similarRecs.isNotEmpty()) {
            item(key = "detail_because_you_watched") {
                val recTitle = detail?.name?.takeIf { it.isNotBlank() } ?: preview.name
                val recRowState = rememberLazyListState()
                val recRegistry = remember(preview.uniqueKey) { TvFocusRegistry() }
                Column(
                    verticalArrangement = Arrangement.spacedBy(12.dp),
                    modifier = Modifier.padding(top = 12.dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.padding(horizontal = hPad)
                    ) {
                        Icon(
                            Icons.Default.AutoAwesome,
                            contentDescription = null,
                            tint = Color(0xFFE50914),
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
                                modifier = Modifier.tvHorizontalRowItemDpad(
                                    isTV = appState.isTV,
                                    itemIndex = idx,
                                    itemCount = similarRecs.size,
                                    rowListState = recRowState,
                                    itemRegistry = recRegistry,
                                    scope = scope
                                ),
                                onClick = { appState.openDetail(rec) },
                                onLongClick = { similarMenuTarget = rec }
                            )
                        }
                    }
                }
            }
        }
    }
    similarMenuTarget?.let { target ->
        PosterCardActionDialog(appState = appState, item = target, onDismiss = { similarMenuTarget = null })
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
    var menuItem by remember { mutableStateOf<MetaPreview?>(null) }

    LaunchedEffect(person.id) {
        isLoading = true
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
            contentPadding = PaddingValues(start = hPad, end = hPad, top = 16.dp, bottom = 48.dp),
            horizontalArrangement = Arrangement.spacedBy(hSpace),
            verticalArrangement = Arrangement.spacedBy(18.dp)
        ) {
            item(span = { GridItemSpan(cols) }) {
                Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        PinceflixFocusIconButton(
                            icon = Icons.AutoMirrored.Filled.ArrowBack,
                            contentDescription = "Retour",
                            modifier = Modifier.focusRequester(backBtnFocus),
                            onClick = { appState.closePerson() }
                        )
                    Text("Personnalité & Filmographie", color = Color.White.copy(alpha = 0.72f), fontSize = 14.sp, fontWeight = FontWeight.SemiBold)
                }

                Row(horizontalArrangement = Arrangement.spacedBy(18.dp), verticalAlignment = Alignment.Top) {
                    Box(
                        contentAlignment = Alignment.Center,
                        modifier = Modifier
                            .size(if (appState.isTV) 140.dp else 96.dp)
                            .clip(RoundedCornerShape(18.dp))
                            .background(Color(0xFF1D1D28))
                    ) {
                        val photo = profile?.photoUrl ?: person.photoUrl
                        if (!photo.isNullOrBlank()) {
                            AsyncImage(
                                model = photo,
                                contentDescription = profile?.name ?: person.name,
                                contentScale = ContentScale.Crop,
                                modifier = Modifier.fillMaxSize()
                            )
                        } else {
                            Text(person.name.take(1).uppercase(), color = Color.White, fontSize = 42.sp, fontWeight = FontWeight.Black)
                        }
                    }

                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Text(
                            profile?.name ?: person.name,
                            color = Color.White,
                            fontSize = if (appState.isTV) 32.sp else 22.sp,
                            fontWeight = FontWeight.Black
                        )
                        val profText = profile?.professionFr ?: person.roleFr
                        if (profText.isNotBlank()) {
                            Text(profText, color = Color(0xFFE50914), fontSize = 14.sp, fontWeight = FontWeight.Bold)
                        }
                        if (!profile?.birthInfoFr.isNullOrBlank()) {
                            Text(profile?.birthInfoFr ?: "", color = Color.White.copy(alpha = 0.72f), fontSize = 12.sp)
                        }
                        if (!profile?.biographyFr.isNullOrBlank()) {
                            Text(
                                profile?.biographyFr ?: "",
                                color = Color.White.copy(alpha = 0.88f),
                                fontSize = if (appState.isTV) 14.sp else 13.sp,
                                lineHeight = 19.sp
                            )
                        }
                    }
                }

                if (isLoading) {
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        CircularProgressIndicator(modifier = Modifier.size(18.dp), strokeWidth = 2.dp, color = Color(0xFFE50914))
                        Text("Chargement de la biographie et filmographie en français...", color = Color.White.copy(alpha = 0.72f), fontSize = 13.sp)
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
                            PinceflixFocusPill(
                                text = "Tout (${allCredits.size})",
                                selected = filter == "all",
                                onClick = { filter = "all" },
                                fontSize = 13.sp,
                                horizontalPadding = 14.dp,
                                verticalPadding = 7.dp
                            )
                            PinceflixFocusPill(
                                text = "Films ($moviesCount)",
                                selected = filter == "movie",
                                onClick = { filter = "movie" },
                                fontSize = 13.sp,
                                horizontalPadding = 14.dp,
                                verticalPadding = 7.dp
                            )
                            PinceflixFocusPill(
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

            itemsIndexed(visibleCredits, key = { _, it -> "${it.preview.uniqueKey}_${it.year ?: ""}" }) { idx, credit ->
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

    menuItem?.let { target ->
        PosterCardActionDialog(appState = appState, item = target, onDismiss = { menuItem = null })
    }
}
