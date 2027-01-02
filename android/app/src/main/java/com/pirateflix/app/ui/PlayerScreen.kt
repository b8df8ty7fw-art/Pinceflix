@file:kotlin.OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
package com.pirateflix.app.ui

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.content.pm.ActivityInfo
import android.media.MediaMetadataRetriever
import android.os.Build
import android.util.LruCache
import android.view.KeyEvent
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.TextView
import androidx.activity.compose.BackHandler
import androidx.annotation.OptIn
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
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
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.common.Tracks
import androidx.media3.common.text.CueGroup
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.SeekParameters
import androidx.media3.exoplayer.audio.AudioCapabilities
import androidx.media3.exoplayer.audio.AudioSink
import androidx.media3.exoplayer.audio.DefaultAudioSink
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.PlayerView
import coil.Coil
import coil.compose.AsyncImage
import com.pirateflix.app.data.*
import com.pirateflix.app.store.AppState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

@OptIn(UnstableApi::class)
@Composable
fun PlayerScreen(appState: AppState, request: PlaybackRequest, onExit: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()

    var activeStreams by remember { mutableStateOf(request.streams) }
    var currentIdx by remember { mutableIntStateOf(request.startIndex) }
    val failedSourceIndices = remember { mutableStateListOf<Int>() }
    var lastRequestedStartSec by remember { mutableDoubleStateOf(request.startAtSeconds) }
    var hasRenderedFirstFrameForSource by remember { mutableStateOf(false) }
    var activeSubtitles by remember { mutableStateOf(request.subtitles) }
    var activeEpId by remember { mutableStateOf(request.episodeId) }
    var activeEpTitle by remember { mutableStateOf(request.episodeTitle) }
    var activeTitle by remember { mutableStateOf(request.title) }
    var activeAdMode by remember { mutableStateOf(appState.preferredAudioDesc(request.preview, request.canonicalContentId)) }
    var isSearchingAd by remember { mutableStateOf(false) }
    var pendingAdAudioIndex by remember { mutableStateOf<Int?>(null) }
    val isFrenchOriginalContent = remember(request.preview.originalLanguage) {
        StremioClient.isFrenchOriginalIso(request.preview.originalLanguage)
    }
    var activeLangMode by remember {
        mutableStateOf(
            if (request.isTrailer) {
                val firstBlob = "${request.streams.getOrNull(request.startIndex)?.name.orEmpty()} ${request.streams.getOrNull(request.startIndex)?.title.orEmpty()}".uppercase()
                if (firstBlob.contains("VF")) PlaybackLanguageMode.VF else PlaybackLanguageMode.VOSTFR
            } else if (activeAdMode || isFrenchOriginalContent) PlaybackLanguageMode.VF
            else appState.preferredLanguageMode(request.preview, request.canonicalContentId)
        )
    }

    val subEngine = remember {
        TalkBackSubtitleEngine(context).apply {
            isReadingEnabled = appState.autoReadSubtitles && (activeLangMode == PlaybackLanguageMode.VOSTFR) && !activeAdMode && !isFrenchOriginalContent
            readMode = appState.subtitleReadMode
            speechRate = appState.subtitleSpeechRate
            neuralVoiceId = appState.neuralTtsVoice
            neuralVolume = appState.neuralTtsVolume
            neuralRate = appState.neuralTtsRate
        }
    }

    fun scoreAdCandidate(st: StremioStream): Int {
        val txt = "${st.name ?: ""} ${st.title ?: ""} ${st.description ?: ""}".lowercase()
        var s = 0
        if (Regex("(?i)(?:\\b(?:ad|audiodescription|audio[\\s._-]*description)\\b|\\[\\s*ad\\s*\\])").containsMatchIn(txt)) s += 200
        if (Regex("\\b(nf|netflix|dsnp|disney|amzn|web-dl|webdl)\\b").containsMatchIn(txt)) s += 70
        if (Regex("\\b(multi|vff|truefrench|french|vf)\\b").containsMatchIn(txt)) s += 45
        if (Regex("\\b(1080p|720p)\\b").containsMatchIn(txt)) s += 20
        if (txt.contains("vostfr") && !txt.contains("multi")) s -= 40
        return s
    }

    // Pré-scan silencieux Audiodescription 100 % DIRECT sur l'appareil (0 serveur cloud, illimité)
    LaunchedEffect(activeStreams) {
        if (activeStreams.size >= 2 && !activeAdMode) {
            val prewarmUrls = activeStreams.mapNotNull { st ->
                val u = st.url?.takeIf { it.startsWith("http") } ?: return@mapNotNull null
                val sc = scoreAdCandidate(st)
                if (sc >= 40) u to sc else null
            }.sortedByDescending { it.second }.take(10).map { it.first }
            if (prewarmUrls.isNotEmpty()) {
                AudioDescHeaderScanner.prewarmFrenchAudioDescAsync(prewarmUrls)
            }
        }
    }

    var isVoiceReadingOn by remember { mutableStateOf(appState.autoReadSubtitles) }
    var isPlaying by remember { mutableStateOf(false) }
    var isBuffering by remember { mutableStateOf(true) }
    var currentPosMs by remember { mutableLongStateOf(0L) }
    var durationMs by remember { mutableLongStateOf(0L) }
    var currentSubtitleText by remember { mutableStateOf("") }
    var useExternalSubs by remember { mutableStateOf(false) }
    var showControls by remember { mutableStateOf(true) }
    var showSourcesModal by remember { mutableStateOf(false) }
    var showWatchPartyModal by remember { mutableStateOf(false) }
    var wpFloatingReactText by remember { mutableStateOf<String?>(null) }
    var showAudioSubModal by remember { mutableStateOf(false) }
    var audioSubFallbackNotice by remember { mutableStateOf<String?>(null) }
    var selectedAudioKey by remember { mutableStateOf<String?>(null) }
    var selectedSubKey by remember { mutableStateOf<String?>("auto") }
    var tracksRevision by remember { mutableIntStateOf(0) }
    var triedAutoStreamSwitchModes by remember { mutableStateOf<Set<PlaybackLanguageMode>>(emptySet()) }
    var appliedInitialTracks by remember { mutableStateOf(false) }
    var showSubOffsetBar by remember { mutableStateOf(false) }
    var subOffsetSec by remember { mutableFloatStateOf(0f) }
    var toastMsg by remember { mutableStateOf("") }
    var lastInteractionMs by remember { mutableLongStateOf(System.currentTimeMillis()) }
    var isHoldSpeedActive by remember { mutableStateOf(false) }
    var holdOkDownActive by remember { mutableStateOf(false) }
    var holdOkJob by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }
    var seekPreviewMs by remember { mutableLongStateOf(-1L) }
    var doubleTapSeekDeltaSec by remember { mutableIntStateOf(0) }
    var doubleTapSeekSide by remember { mutableStateOf("") }
    var doubleTapSeekJob by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }

    // Verrouillage automatique au format paysage dès le lancement vidéo sur mobile/tablette (rotation gauche/droite libre !)
    DisposableEffect(appState.isTV) {
        var act: Activity? = null
        var c: Context? = context
        while (c is ContextWrapper) {
            if (c is Activity) { act = c; break }
            c = c.baseContext
        }
        val prevOrientation = act?.requestedOrientation ?: ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
        if (!appState.isTV && act != null) {
            runCatching { act.requestedOrientation = ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE }
        }
        onDispose {
            if (!appState.isTV && act != null) {
                runCatching { act.requestedOrientation = prevOrientation }
            }
        }
    }
    var seekPreviewHideJob by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }
    val screenCaps = remember { StremioClient.detectScreenCapabilities(context) }

    // Skip Intro/Outro (100 % cliquable, ZERO saut auto) + Fin d'épisode + Suggestions fin
    var skipSegments by remember { mutableStateOf<List<SkipSegment>>(emptyList()) }
    var dismissedSkipIds by remember { mutableStateOf<Set<String>>(emptySet()) }
    var activeSkipSegment by remember { mutableStateOf<SkipSegment?>(null) }
    var showNextEpOverlay by remember { mutableStateOf(false) }
    var isEpisodeEndedFullScreen by remember { mutableStateOf(false) }
    var hasQueuedNextEpisode by remember { mutableStateOf(false) }
    var dismissedEndCard by remember { mutableStateOf(false) }
    var nextEpCountdown by remember { mutableIntStateOf(10) }
    var showEndSuggestions by remember { mutableStateOf(false) }
    var endSuggestions by remember { mutableStateOf<List<MetaPreview>>(emptyList()) }
    var isLoadingNextEpisode by remember { mutableStateOf(false) }
    var nextEpTransitionGuardUntilMs by remember { mutableLongStateOf(0L) }
    val playedEpisodeUrls = remember { mutableStateMapOf<String, String>() }

    // CRITIQUE : fonction dynamique (jamais une val locale capturée une seule fois par DisposableEffect(exoPlayer) !)
    // Empêche 100 % la boucle où S01E02 rejouait 3 fois de suite au lieu d'avancer vers S01E03, S01E04...
    fun currentNextEpisode(): VideoEpisode? {
        val id = activeEpId ?: return null
        val i = request.allEpisodes.indexOfFirst { it.id == id }
        return if (i >= 0 && i + 1 < request.allEpisodes.size) request.allEpisodes[i + 1] else null
    }
    val nextEpisode = currentNextEpisode()

    val isHeadphones = remember { AudioOutputHelper.isHeadphoneConnected(context) }
    val backBtnFocus = remember { FocusRequester() }
    val replayFocus = remember { FocusRequester() }
    val playFocus = remember { FocusRequester() }
    val forwardFocus = remember { FocusRequester() }
    val timelineFocus = remember { FocusRequester() }
    val langBtnFocus = remember { FocusRequester() }
    val adBtnFocus = remember { FocusRequester() }
    val voiceBtnFocus = remember { FocusRequester() }
    val avBtnFocus = remember { FocusRequester() }
    val nextBtnFocus = remember { FocusRequester() }
    val sourcesBtnFocus = remember { FocusRequester() }
    val wpBtnFocus = remember { FocusRequester() }
    val hiddenPlayerFocus = remember { FocusRequester() }
    val nextEpFocus = remember { FocusRequester() }
    val endSuggestionsFocus = remember { FocusRequester() }
    val audioSubModalFocus = remember { FocusRequester() }
    val sourcesModalFocus = remember { FocusRequester() }
    val skipBtnFocus = remember { FocusRequester() }
    var lastBackHandledMs by remember { mutableLongStateOf(0L) }
    var ignoreNextCenterUp by remember { mutableStateOf(false) }
    var hudInitialFocusTarget by remember { mutableStateOf("play") }
    var avModalTab by remember { mutableIntStateOf(0) } // 0 = Audio & AD, 1 = Sous-titres, 2 = Voix HD & Vitesse
    var isTimelineFocused by remember { mutableStateOf(false) }
    var lastTimelineSeekMs by remember { mutableLongStateOf(0L) }
    var timelineSeekBurst by remember { mutableIntStateOf(0) }
    // État exclusif Mode Box TV OQEE / Freebox Pop (Photo 1 tiroir gauche, Photo 2 programmes à venir, Photo 3 HUD minimaliste) — 0 impact sur le streaming !
    val isLiveTv = request.isLiveTv
    val isTrailer = request.isTrailer
    val currentTvChannel = request.tvChannel
    var showTvEpgDrawer by remember { mutableStateOf(false) }
    var tvDrawerTab by remember { mutableStateOf("all") } // "all" = Toutes les chaînes FR, "favs" = Favoris
    var tvDrawerHighlightedIdx by remember { mutableIntStateOf(0) }
    var tvDrawerProgramStripOpen by remember { mutableStateOf(false) }
    var tvDrawerProgramIdx by remember { mutableIntStateOf(0) }
    var showTvProgramInfo by remember { mutableStateOf(false) }
    var tvTimeshiftBehindSec by remember { mutableLongStateOf(0L) }
    var tvClockLabel by remember { mutableStateOf(SimpleDateFormat("HH:mm", Locale.FRANCE).format(Date())) }
    val tvEpgDrawerFocus = remember { FocusRequester() }
    val tvGuideBtnFocus = remember { FocusRequester() }
    val tvRestartBtnFocus = remember { FocusRequester() }
    val tvRewind10Focus = remember { FocusRequester() }
    val tvForward10Focus = remember { FocusRequester() }
    val tvLiveEdgeFocus = remember { FocusRequester() }
    val tvInfoBtnFocus = remember { FocusRequester() }
    val tvFavBtnFocus = remember { FocusRequester() }
    val tvDrawerListState = rememberLazyListState()
    val tvProgramRowState = rememberLazyListState()

    val tvDrawerChannels = remember(appState.tvChannels, appState.tvFavorites, tvDrawerTab, currentTvChannel?.uniqueKey) {
        if (tvDrawerTab == "favs" && appState.tvFavorites.isNotEmpty()) {
            appState.tvFavorites
        } else {
            val frOnly = appState.tvChannels.filter { TvCatalogOrganizer.isFrenchHomeChannel(it) }
            val base = if (frOnly.isNotEmpty()) frOnly else appState.tvChannels
            if (currentTvChannel != null && base.none { it.uniqueKey == currentTvChannel.uniqueKey }) {
                listOf(currentTvChannel) + base
            } else {
                base
            }
        }
    }

    fun openTvDrawer() {
        lastInteractionMs = System.currentTimeMillis()
        showControls = false
        showTvProgramInfo = false
        tvDrawerProgramStripOpen = false
        tvDrawerProgramIdx = 0
        if (appState.tvEpgMap.isEmpty()) appState.refreshTvEpg(forceFull = true)
        val curKey = currentTvChannel?.uniqueKey
        val list = if (tvDrawerTab == "favs" && appState.tvFavorites.isNotEmpty()) appState.tvFavorites else {
            val frOnly = appState.tvChannels.filter { TvCatalogOrganizer.isFrenchHomeChannel(it) }
            val base = if (frOnly.isNotEmpty()) frOnly else appState.tvChannels
            if (currentTvChannel != null && base.none { it.uniqueKey == currentTvChannel.uniqueKey }) listOf(currentTvChannel) + base else base
        }
        val idx = list.indexOfFirst { it.uniqueKey == curKey }.let { if (it >= 0) it else 0 }
        tvDrawerHighlightedIdx = idx
        showTvEpgDrawer = true
    }

    LaunchedEffect(showTvEpgDrawer, tvDrawerHighlightedIdx, tvDrawerChannels.size) {
        if (showTvEpgDrawer && tvDrawerChannels.isNotEmpty()) {
            val clamped = tvDrawerHighlightedIdx.coerceIn(0, tvDrawerChannels.lastIndex)
            if (clamped != tvDrawerHighlightedIdx) tvDrawerHighlightedIdx = clamped
            try { tvDrawerListState.animateScrollToItem(clamped) } catch (_: Exception) {}
        }
    }

    LaunchedEffect(tvDrawerProgramStripOpen, tvDrawerProgramIdx) {
        if (tvDrawerProgramStripOpen) {
            try { tvProgramRowState.animateScrollToItem(tvDrawerProgramIdx.coerceAtLeast(0)) } catch (_: Exception) {}
        }
    }

    val exoPlayer = remember {
        // Libérer la RAM du cache d'affiches avant d'ouvrir le décodeur 4K (crucial sur Chromecast 4K / Thomson 2 Go RAM !)
        try { Coil.imageLoader(context).memoryCache?.clear() } catch (_: Exception) {}

        // DÉCODEUR AUDIO UNIVERSEL 4K (Anti-Silence TrueHD / Atmos / DTS / DTS-HD / E-AC-3 / AC-3) :
        // 1) EXTENSION_RENDERER_MODE_PREFER : place Jellyfin FfmpegAudioRenderer EN PRIORITÉ devant MediaCodecAudioRenderer
        //    (les vidéos 4K HEVC/H.264 restent 100 % matérielles car media3-ffmpeg-decoder ne gère que l'audio !).
        // 2) AudioCapabilities.DEFAULT_AUDIO_CAPABILITIES : désactive le passthrough HDMI brut buggé sur les TV/Chromecast/Box
        //    pour décoder 100 % des pistes 4K (TrueHD, Atmos, DTS-HD, EAC3, AC3) en PCM propre garanti avec du son !
        val renderersFactory = object : DefaultRenderersFactory(context) {
            override fun buildAudioSink(
                ctx: Context,
                enableFloatOutput: Boolean,
                enableAudioTrackPlaybackParams: Boolean
            ): AudioSink {
                return DefaultAudioSink.Builder(ctx)
                    .setAudioCapabilities(AudioCapabilities.DEFAULT_AUDIO_CAPABILITIES)
                    .setEnableFloatOutput(enableFloatOutput)
                    .setEnableAudioTrackPlaybackParams(enableAudioTrackPlaybackParams)
                    .build()
            }
        }
            .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_PREFER)
            .setEnableDecoderFallback(true)
            .setAllowedVideoJoiningTimeMs(5000L)
        val dsFactory = OkHttpDataSource.Factory(StremioClient.http)
            .setUserAgent(
                if (isTrailer) "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X; fr_FR)"
                else "PirateFlix-Android/5.4.0"
            )
        val audioAttrs = AudioAttributes.Builder()
            .setUsage(C.USAGE_MEDIA)
            .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
            .build()
        // Démarrage quasi-instantané (style Nuvio Direct Play AllDebrid CDN) + Seek ultra-rapide + ZÉRO écran noir :
        // - Buffer de démarrage réduit à 250 ms et reprise seek à 500 ms
        // - setPrioritizeTimeOverSizeThresholds(true) : un gros MKV 4K HDR ne bloque jamais sur le seuil octets !
        val loadControl = DefaultLoadControl.Builder()
            .setBufferDurationsMs(8_000, 30_000, 250, 500)
            .setBackBuffer(if (isLiveTv) 180_000 else 45_000, true)
            .setTargetBufferBytes(if (isLiveTv) 40 * 1024 * 1024 else 32 * 1024 * 1024)
            .setPrioritizeTimeOverSizeThresholds(true)
            .build()

        ExoPlayer.Builder(context, renderersFactory)
            .setLoadControl(loadControl)
            .setSeekParameters(SeekParameters.CLOSEST_SYNC)
            .setMediaSourceFactory(DefaultMediaSourceFactory(dsFactory))
            .setAudioAttributes(audioAttrs, true)
            .setHandleAudioBecomingNoisy(true)
            .build().apply {
                playWhenReady = true
                // Synchro Audio/Vidéo automatique native : si le flux est fluide -> rien à faire ;
                // si une rafale d'images sautées désynchronise le son et l'image, recalage automatique en 1 clic invisible !
                addAnalyticsListener(object : androidx.media3.exoplayer.analytics.AnalyticsListener {
                    private var droppedAccum = 0
                    private var windowStartMs = 0L
                    private var lastAutoResyncMs = 0L
                    override fun onDroppedVideoFrames(
                        eventTime: androidx.media3.exoplayer.analytics.AnalyticsListener.EventTime,
                        droppedFrames: Int,
                        elapsedMs: Long
                    ) {
                        val now = android.os.SystemClock.elapsedRealtime()
                        if (now - windowStartMs > 3500L) {
                            windowStartMs = now
                            droppedAccum = 0
                        }
                        droppedAccum += droppedFrames
                        if (droppedAccum >= 22 && (now - lastAutoResyncMs) > 18_000L && isPlaying && currentPosition > 3000L && !isLiveTv) {
                            lastAutoResyncMs = now
                            droppedAccum = 0
                            seekTo(currentPosition)
                        }
                    }
                })
            }
    }

    fun showToast(msg: String) {
        toastMsg = msg
        scope.launch {
            delay(1800)
            if (toastMsg == msg) toastMsg = ""
        }
    }

    fun persistProgressNow() {
        // Mode TV en direct ou Bande-annonce : ne jamais enregistrer dans « Reprendre la lecture » !
        if (isLiveTv || isTrailer) return
        if (activeEpId != null) {
            appState.activeDetailResumeEpId = activeEpId
        }
        // CRITIQUE : si l'épisode suivant a déjà été placé dans « Reprendre la lecture », NE JAMAIS l'écraser
        // lors du onDispose() du lecteur avec l'épisode terminé à 99 % !
        if (hasQueuedNextEpisode) return
        val pos = exoPlayer.currentPosition / 1000.0
        val dur = exoPlayer.duration / 1000.0
        if (dur > 30.0) {
            val nextEp = currentNextEpisode()
            val reachedEnd = (pos / dur >= 0.90) || isEpisodeEndedFullScreen || showNextEpOverlay
            if (nextEp != null && reachedEnd) {
                hasQueuedNextEpisode = true
                val curEp = request.allEpisodes.firstOrNull { it.id == activeEpId }
                if (curEp != null) {
                    appState.markEpisodeWatched(request.preview, curEp, request.allEpisodes, request.canonicalContentId)
                } else {
                    appState.queueNextEpisodeInContinueWatching(request.preview, nextEp, request.canonicalContentId)
                }
                return
            }
            if (pos >= 5.0) {
                appState.saveProgress(request.preview, activeEpId, activeEpTitle, pos, dur, request.canonicalContentId)
            }
        }
    }

    fun friendlyLangLabel(lang: String?, label: String?, fallbackIdx: Int): String {
        val cleanLbl = (label ?: "").trim()
        val code = (lang ?: "").lowercase().substringBefore("-")
        val base = when (code) {
            "fr", "fre", "fra" -> "Français"
            "ja", "jp", "jpn", "jap" -> "Japonais"
            "en", "eng" -> "Anglais"
            "ko", "kor" -> "Coréen"
            "es", "spa" -> "Espagnol"
            "de", "deu", "ger" -> "Allemand"
            "it", "ita" -> "Italien"
            "zh", "zho", "chi" -> "Chinois"
            "pt", "por" -> "Portugais"
            "ru", "rus" -> "Russe"
            "tr", "tur" -> "Turc"
            "hi", "hin" -> "Hindi"
            "ar", "ara" -> "Arabe"
            "th", "tha" -> "Thaï"
            "pl", "pol" -> "Polonais"
            "nl", "nld", "dut" -> "Néerlandais"
            "sv", "swe" -> "Suédois"
            "da", "dan" -> "Danois"
            "no", "nor", "nob" -> "Norvégien"
            "und", "" -> if (cleanLbl.isNotBlank()) cleanLbl else "Piste ${fallbackIdx + 1}"
            else -> code.uppercase()
        }
        return if (cleanLbl.isNotBlank() && !cleanLbl.equals(base, ignoreCase = true) && !cleanLbl.equals(code, ignoreCase = true)) {
            "$base ($cleanLbl)"
        } else base
    }

    fun findAlternativeStreamForMode(mode: PlaybackLanguageMode): Int? {
        val orig = request.preview.originalLanguage?.lowercase()?.takeIf { it.isNotBlank() }
        return StremioClient.findAlternativeStreamIndex(
            streams = activeStreams,
            currentIdx = currentIdx,
            mode = mode,
            originalLanguage = orig,
            hasExternalFrenchSubs = activeSubtitles.any { it.isFrench }
        )
    }

    fun applyLanguageMode(mode: PlaybackLanguageMode, announceToast: Boolean = false, allowStreamFallback: Boolean = false) {
        // Mode Bande-annonce : bascule fluide entre les flux « Bande-annonce VF » (sans ST) et « Bande-annonce VO » (VOSTFR + ST FR / Voix ST) !
        if (isTrailer) {
            val targetIdx = activeStreams.indexOfFirst { st ->
                val blob = "${st.name.orEmpty()} ${st.title.orEmpty()} ${st.description.orEmpty()}".uppercase()
                if (mode == PlaybackLanguageMode.VF) blob.contains("VF") else (blob.contains("VO") && !blob.contains("VF"))
            }
            if (targetIdx < 0) {
                if (announceToast) {
                    showToast(
                        if (mode == PlaybackLanguageMode.VF) "Aucune bande-annonce VF publiée — VOSTFR actif"
                        else "Aucune bande-annonce VO séparée disponible"
                    )
                }
                return
            }
            activeLangMode = mode
            appState.setPreferredLanguageMode(request.preview, mode, request.canonicalContentId)
            val pbTr = exoPlayer.trackSelectionParameters.buildUpon()
            pbTr.clearOverridesOfType(C.TRACK_TYPE_TEXT)
            pbTr.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
            exoPlayer.trackSelectionParameters = pbTr.build()
            if (mode == PlaybackLanguageMode.VF) {
                useExternalSubs = false
                selectedSubKey = "off"
                subEngine.isReadingEnabled = false
                subEngine.stopSpeaking()
                currentSubtitleText = ""
            } else {
                useExternalSubs = true
                selectedSubKey = "ext:0"
                subEngine.isReadingEnabled = appState.autoReadSubtitles
                val frSub = activeSubtitles.firstOrNull { it.isFrench } ?: activeSubtitles.firstOrNull()
                if (frSub != null && subEngine.externalCuesCount == 0) {
                    scope.launch { subEngine.loadExternalSubtitles(frSub.url) }
                }
            }
            if (targetIdx != currentIdx) {
                currentIdx = targetIdx
                isBuffering = true
                appliedInitialTracks = true
                activeStreams.getOrNull(targetIdx)?.url?.let { u ->
                    exoPlayer.setMediaItem(MediaItem.fromUri(u), 0L)
                    exoPlayer.prepare()
                    exoPlayer.playWhenReady = true
                }
            }
            if (announceToast) {
                showToast(
                    if (mode == PlaybackLanguageMode.VF) "Bande-annonce VF (sans sous-titres)"
                    else "Bande-annonce VOSTFR (sous-titres FR)"
                )
            }
            return
        }

        val tracks = exoPlayer.currentTracks
        val audioGroups = tracks.groups.filter { it.type == C.TRACK_TYPE_AUDIO }
        val textGroups = tracks.groups.filter { it.type == C.TRACK_TYPE_TEXT }

        fun isFrTrack(lang: String?, label: String?): Boolean {
            val l = (lang ?: "").lowercase()
            val n = (label ?: "").lowercase()
            return l == "fr" || l == "fre" || l == "fra" || l.startsWith("fr-")
                || n.contains("french") || n.contains("français") || n.contains("francais")
                || n.contains("vff") || n.contains("vfq") || n.contains("vfi") || n.contains("truefrench")
                || n == "vf" || n.endsWith(" vf") || n.startsWith("vf ") || n.contains("[fr]") || n.contains("(fr)")
        }

        fun isEnTrack(lang: String?, label: String?): Boolean {
            val l = (lang ?: "").lowercase()
            val n = (label ?: "").lowercase()
            return l == "en" || l == "eng" || l.startsWith("en-")
                || n.contains("english") || n.contains("anglais") || n.contains("[en]") || n.contains("(en)")
        }

        fun isCommentaryTrack(label: String?): Boolean {
            val n = (label ?: "").lowercase()
            return n.contains("comment") || n.contains("director") || n.contains("réalisateur")
        }

        val adRegex = Regex("(?i)(?:\\b(?:ad|audiodescription|audio[\\s._-]*description|audio[\\s._-]*desc|descriptive|dvs|malvoyant|visual(?:ly)?[\\s._-]*impaired|avec[\\s._-]*description)\\b|\\[\\s*ad\\s*\\]|\\(\\s*ad\\s*\\))")
        fun isAdTrack(roleFlags: Int, label: String?): Boolean {
            if ((roleFlags and C.ROLE_FLAG_DESCRIBES_VIDEO) != 0) return true
            val n = label ?: ""
            return n.isNotBlank() && adRegex.containsMatchIn(n)
        }

        fun matchesIsoLang(iso: String, lang: String?, label: String?): Boolean {
            val code = iso.lowercase().trim()
            val l = (lang ?: "").lowercase()
            val n = (label ?: "").lowercase()
            return when (code) {
                "ja", "jp", "jpn" -> l == "ja" || l == "jpn" || l == "jap" || l.startsWith("ja-") || n.contains("japan") || n.contains("japon") || n.contains("jpn") || n.contains("[ja]") || n.contains("(ja)")
                "ko", "kor" -> l == "ko" || l == "kor" || l.startsWith("ko-") || n.contains("korean") || n.contains("coréen") || n.contains("coreen")
                "zh", "zho", "chi" -> l == "zh" || l == "zho" || l == "chi" || l.startsWith("zh-") || n.contains("chinese") || n.contains("chinois") || n.contains("mandarin") || n.contains("cantonese")
                "es", "spa" -> l == "es" || l == "spa" || l.startsWith("es-") || n.contains("spanish") || n.contains("espagnol") || n.contains("castellano")
                "de", "deu", "ger" -> l == "de" || l == "deu" || l == "ger" || l.startsWith("de-") || n.contains("german") || n.contains("allemand") || n.contains("deutsch")
                "it", "ita" -> l == "it" || l == "ita" || l.startsWith("it-") || n.contains("italian") || n.contains("italien")
                "pt", "por" -> l == "pt" || l == "por" || l.startsWith("pt-") || n.contains("portug")
                "ru", "rus" -> l == "ru" || l == "rus" || l.startsWith("ru-") || n.contains("russian") || n.contains("russe")
                "tr", "tur" -> l == "tr" || l == "tur" || l.startsWith("tr-") || n.contains("turk") || n.contains("turc")
                "hi", "hin" -> l == "hi" || l == "hin" || l.startsWith("hi-") || n.contains("hindi")
                "th", "tha" -> l == "th" || l == "tha" || l.startsWith("th-") || n.contains("thai") || n.contains("thaï")
                "sv", "swe" -> l == "sv" || l == "swe" || l.startsWith("sv-") || n.contains("swed") || n.contains("suédois")
                "da", "dan" -> l == "da" || l == "dan" || l.startsWith("da-") || n.contains("danish") || n.contains("danois")
                "no", "nor", "nob" -> l == "no" || l == "nor" || l == "nob" || l.startsWith("no-") || n.contains("norweg") || n.contains("norvégien")
                "pl", "pol" -> l == "pl" || l == "pol" || l.startsWith("pl-") || n.contains("polish") || n.contains("polonais")
                "nl", "nld", "dut" -> l == "nl" || l == "nld" || l == "dut" || l.startsWith("nl-") || n.contains("dutch") || n.contains("néerlandais")
                "ar", "ara", "arb" -> l == "ar" || l == "ara" || l == "arb" || l.startsWith("ar-") || n.contains("arab") || Regex("[\\u0600-\\u06FF]").containsMatchIn(n)
                "fr", "fre", "fra" -> isFrTrack(lang, label)
                "en", "eng" -> isEnTrack(lang, label)
                else -> l == code || l.startsWith("$code-") || n.contains(code)
            }
        }

        data class AudioCandidate(
            val group: Tracks.Group,
            val groupIdx: Int,
            val idx: Int,
            val lang: String?,
            val label: String?,
            val roleFlags: Int,
            val supported: Boolean,
            val mime: String?
        )
        val allAudio = audioGroups.flatMapIndexed { gi, g ->
            (0 until g.length).map { i ->
                val f = g.getTrackFormat(i)
                AudioCandidate(g, gi, i, f.language, f.label, f.roleFlags, g.isTrackSupported(i), f.sampleMimeType)
            }
        }
        val playableAudio = allAudio.filter { it.supported }.ifEmpty { allAudio }
        val cleanAudio = playableAudio.filterNot { isCommentaryTrack(it.label) }.ifEmpty { playableAudio }

        val rawOrigLang = request.preview.originalLanguage?.lowercase()?.takeIf { it.isNotBlank() }
        val isFrenchOriginal = rawOrigLang == "fr" || rawOrigLang == "fre" || rawOrigLang == "fra"
        val isAnime = request.preview.type.equals("anime", ignoreCase = true) ||
            request.preview.id.lowercase().startsWith("kitsu:") ||
            request.preview.id.lowercase().startsWith("mal:") ||
            request.preview.genres.any { it.contains("anim", ignoreCase = true) }

        fun pickBestFrenchAudio(wantAd: Boolean = false): AudioCandidate? {
            val frAll = cleanAudio.filter { isFrTrack(it.lang, it.label) }
            if (wantAd) {
                return frAll.firstOrNull { isAdTrack(it.roleFlags, it.label) }
            }
            val frNonAd = frAll.filterNot { isAdTrack(it.roleFlags, it.label) }.ifEmpty { frAll }
            return frNonAd.firstOrNull { (it.label ?: "").lowercase().let { n -> n.contains("vff") || n.contains("truefrench") } }
                ?: frNonAd.firstOrNull { !(it.label ?: "").lowercase().contains("vfq") }
                ?: frNonAd.firstOrNull()
        }

        // Retourne null si le fichier ne contient AUCUNE vraie piste VO (ex. fichier VF uniquement pour un contenu non-FR !)
        fun pickTrueOriginalAudioStrict(): AudioCandidate? {
            if (isFrenchOriginal) {
                return pickBestFrenchAudio() ?: cleanAudio.firstOrNull()
            }
            // 1) Correspondance exacte avec la langue originale TMDB/Cinemeta (ex. "ja" DBZ/Ippo, "ko" K-drama, "es", "de", "en"...)
            if (rawOrigLang != null) {
                cleanAudio.firstOrNull { matchesIsoLang(rawOrigLang, it.lang, it.label) }?.let { return it }
            }
            // 2) Pour les animés ou MKV multi-audio : Japonais / Coréen / Chinois TOUJOURS prioritaire avant le doublage anglais !
            val asianVO = cleanAudio.firstOrNull {
                matchesIsoLang("ja", it.lang, it.label) ||
                    matchesIsoLang("ko", it.lang, it.label) ||
                    matchesIsoLang("zh", it.lang, it.label)
            }
            if (asianVO != null && (isAnime || rawOrigLang == null)) return asianVO
            // 3) Si une piste non-FR / non-EN existe (ex. Espagnol, Italien, Allemand, ou "und" VO face à une piste FR)
            if (rawOrigLang != "en") {
                val taggedNonFrEn = cleanAudio.firstOrNull {
                    !isFrTrack(it.lang, it.label) && !isEnTrack(it.lang, it.label) &&
                        !it.lang.isNullOrBlank() && it.lang != "und"
                }
                if (taggedNonFrEn != null) return taggedNonFrEn
            }
            // 4) Toute piste non française (Anglais VO US/UK ou piste "und" accompagnant une VF)
            return cleanAudio.firstOrNull { !isFrTrack(it.lang, it.label) }
        }

        val frAudio = if (activeAdMode) {
            pickBestFrenchAudio(wantAd = true)
                ?: pendingAdAudioIndex?.let { idx -> allAudio.getOrNull(idx) }
                ?: pickBestFrenchAudio(wantAd = false)
        } else {
            pickBestFrenchAudio(wantAd = false)
        }
        if (activeAdMode && pendingAdAudioIndex != null && allAudio.isNotEmpty()) {
            pendingAdAudioIndex = null
        }
        val voAudio = pickTrueOriginalAudioStrict()

        // Vérifier si la langue demandée est réellement absente du fichier courant -> tenter un autre flux MULTI/VOSTFR/VF !
        // Couvre TOUTES les langues originales (ja, ko, es, de, it, zh, tr, hi, ru, pt, en...) et pas seulement le japonais !
        val missingRequestedAudio = when (mode) {
            PlaybackLanguageMode.VF -> frAudio == null && cleanAudio.isNotEmpty()
            PlaybackLanguageMode.VOSTFR -> (
                voAudio == null ||
                    (rawOrigLang != null && !isFrenchOriginal && !matchesIsoLang(rawOrigLang, voAudio.lang, voAudio.label))
                ) && cleanAudio.isNotEmpty()
        }

        if (missingRequestedAudio && allowStreamFallback && !triedAutoStreamSwitchModes.contains(mode)) {
            val altIdx = findAlternativeStreamForMode(mode)
            if (altIdx != null) {
                triedAutoStreamSwitchModes = triedAutoStreamSwitchModes + mode
                activeLangMode = mode
                showToast(
                    if (mode == PlaybackLanguageMode.VOSTFR) "Piste VO absente → bascule auto sur flux MULTI/VOSTFR..."
                    else "Piste VF absente → bascule auto sur flux MULTI/VF..."
                )
                val resumeSec = (exoPlayer.currentPosition / 1000.0).coerceAtLeast(0.0)
                appliedInitialTracks = false
                currentIdx = altIdx
                isBuffering = true
                currentSubtitleText = ""
                activeStreams.getOrNull(altIdx)?.url?.let { u ->
                    exoPlayer.setMediaItem(MediaItem.fromUri(u), (resumeSec * 1000.0).toLong())
                    exoPlayer.prepare()
                    exoPlayer.playWhenReady = true
                }
                return
            }
        }

        val pb = exoPlayer.trackSelectionParameters.buildUpon()
        pb.clearOverridesOfType(C.TRACK_TYPE_AUDIO)
        pb.setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, false)
        pb.clearOverridesOfType(C.TRACK_TYPE_TEXT)
        exoPlayer.volume = 1.0f

        val allTracksFrenchOnly = cleanAudio.isNotEmpty() && frAudio != null && voAudio == null && rawOrigLang == null
        val forceFrenchNoSubs = isFrenchOriginal || allTracksFrenchOnly
        val effectiveMode = if ((mode == PlaybackLanguageMode.VF || forceFrenchNoSubs) && frAudio != null) {
            PlaybackLanguageMode.VF
        } else {
            PlaybackLanguageMode.VOSTFR
        }
        var openManualFallback = false

        if (effectiveMode == PlaybackLanguageMode.VF && frAudio != null) {
            pb.setOverrideForType(TrackSelectionOverride(frAudio.group.mediaTrackGroup, frAudio.idx))
            selectedAudioKey = "${frAudio.groupIdx}:${frAudio.idx}"
            pb.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
            useExternalSubs = false
            selectedSubKey = "off"
            subEngine.isReadingEnabled = false
            subEngine.stopSpeaking()
            currentSubtitleText = ""
        } else {
            val chosenVo = voAudio ?: cleanAudio.firstOrNull()
            if (chosenVo != null) {
                pb.setOverrideForType(TrackSelectionOverride(chosenVo.group.mediaTrackGroup, chosenVo.idx))
                selectedAudioKey = "${chosenVo.groupIdx}:${chosenVo.idx}"
            }
            data class SubCandidate(val group: Tracks.Group, val groupIdx: Int, val idx: Int, val lang: String?, val label: String?, val mime: String?)
            fun isBitmapSub(mime: String?): Boolean {
                val m = (mime ?: "").lowercase()
                return m.contains("pgs") || m.contains("vobsub") || m.contains("dvb")
            }
            val allSubs = textGroups.flatMapIndexed { gi, g ->
                (0 until g.length).map { i -> val f = g.getTrackFormat(i); SubCandidate(g, gi, i, f.language, f.label, f.sampleMimeType) }
            }
            // CRITIQUE TalkBack : privilégier STRICTEMENT les pistes TEXTE (SRT/ASS/SSA/VTT/TTML) lisibles par TalkBack !
            // Les pistes image (PGS/VOBSUB Blu-ray) ont Cue.text == null -> si seules des pistes bitmap existent, utiliser OpenSubtitles FR texte !
            val textOnlySubs = allSubs.filterNot { isBitmapSub(it.mime) }
            val frFullTextSub = textOnlySubs.firstOrNull {
                isFrTrack(it.lang, it.label) &&
                    !(it.label ?: "").lowercase().let { n -> n.contains("forc") || n.contains("sign") || n.contains("song") || n.contains("panneau") }
            } ?: textOnlySubs.firstOrNull { isFrTrack(it.lang, it.label) }
            val frAnySub = frFullTextSub ?: allSubs.firstOrNull { isFrTrack(it.lang, it.label) }

            if (frFullTextSub != null) {
                useExternalSubs = false
                pb.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
                pb.setOverrideForType(TrackSelectionOverride(frFullTextSub.group.mediaTrackGroup, frFullTextSub.idx))
                selectedSubKey = "emb:${frFullTextSub.groupIdx}:${frFullTextSub.idx}"
            } else if (subEngine.externalCuesCount > 0) {
                useExternalSubs = true
                pb.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
                selectedSubKey = "ext:0"
            } else if (frAnySub != null) {
                // Dernier recours si aucun OpenSubtitles FR disponible : garder la piste embarquée
                useExternalSubs = false
                pb.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
                pb.setOverrideForType(TrackSelectionOverride(frAnySub.group.mediaTrackGroup, frAnySub.idx))
                selectedSubKey = "emb:${frAnySub.groupIdx}:${frAnySub.idx}"
            } else {
                useExternalSubs = false
                pb.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
                selectedSubKey = "off"
            }
            subEngine.isReadingEnabled = isVoiceReadingOn
            if (missingRequestedAudio && announceToast) {
                openManualFallback = true
            }
        }

        // Optimisation audio anti-saccades : force stéréo PCM propre (max 2 canaux) sur HP TV & Casque
        // sauf si l'utilisateur choisit explicitement OFF (ampli 5.1 home-cinéma dédié)
        val forceStereoPcm = appState.headphoneAudioMode != HeadphoneAudioMode.OFF
        if (forceStereoPcm) pb.setMaxAudioChannelCount(2) else pb.setMaxAudioChannelCount(Int.MAX_VALUE)

        exoPlayer.trackSelectionParameters = pb.build()
        activeLangMode = effectiveMode
        if (announceToast) {
            appState.setPreferredLanguageMode(request.preview, mode, request.canonicalContentId)
        }

        if (openManualFallback) {
            audioSubFallbackNotice = if (mode == PlaybackLanguageMode.VF) {
                "Aucune piste VF détectée automatiquement sur cette source. Sélectionnez votre audio et vos sous-titres manuellement (ou changez de source) :"
            } else {
                "La piste VO exacte (${rawOrigLang?.uppercase() ?: "VO"}) n'a pas été trouvée automatiquement sur cette source. Choisissez votre piste Audio & Sous-titres ci-dessous :"
            }
            showControls = true
            showAudioSubModal = true
        } else if (announceToast) {
            val voName = (voAudio ?: cleanAudio.firstOrNull())?.let { friendlyLangLabel(it.lang, it.label, it.idx) } ?: "VO"
            showToast(
                when {
                    effectiveMode == PlaybackLanguageMode.VF -> "VF — Français (sous-titres coupés)"
                    else -> "VOSTFR — $voName + Sous-titres FR TalkBack"
                }
            )
        }
    }

    fun toggleAudioDescriptionMode() {
        if (isSearchingAd) return
        if (activeAdMode) {
            activeAdMode = false
            pendingAdAudioIndex = null
            appState.setPreferredAudioDesc(request.preview, false, request.canonicalContentId)
            val pref = appState.preferredLanguageMode(request.preview, request.canonicalContentId)
            applyLanguageMode(pref, announceToast = false, allowStreamFallback = true)
            showToast("Audiodescription désactivée")
            return
        }
        activeAdMode = true
        activeLangMode = PlaybackLanguageMode.VF
        appState.setPreferredAudioDesc(request.preview, true, request.canonicalContentId)
        appState.setPreferredLanguageMode(request.preview, PlaybackLanguageMode.VF, request.canonicalContentId)

        val adRegex = Regex("(?i)(?:\\b(?:ad|audiodescription|audio[\\s._-]*description|audio[\\s._-]*desc|descriptive|dvs|malvoyant|visual(?:ly)?[\\s._-]*impaired|avec[\\s._-]*description)\\b|\\[\\s*ad\\s*\\]|\\(\\s*ad\\s*\\))")
        val audioGroups = exoPlayer.currentTracks.groups.filter { it.type == C.TRACK_TYPE_AUDIO }
        var foundLocal = false
        for ((gi, g) in audioGroups.withIndex()) {
            for (i in 0 until g.length) {
                val f = g.getTrackFormat(i)
                val l = (f.language ?: "").lowercase()
                val n = (f.label ?: "").lowercase()
                val isFr = l == "fr" || l == "fre" || l == "fra" || l.startsWith("fr-") || n.contains("french") || n.contains("français") || n.contains("vf")
                val isAd = ((f.roleFlags and C.ROLE_FLAG_DESCRIBES_VIDEO) != 0) || adRegex.containsMatchIn(f.label ?: "")
                if (isFr && isAd) {
                    val pb = exoPlayer.trackSelectionParameters.buildUpon()
                    pb.clearOverridesOfType(C.TRACK_TYPE_AUDIO)
                    pb.setOverrideForType(TrackSelectionOverride(g.mediaTrackGroup, i))
                    pb.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
                    exoPlayer.trackSelectionParameters = pb.build()
                    selectedAudioKey = "$gi:$i"
                    selectedSubKey = "off"
                    subEngine.isReadingEnabled = false
                    subEngine.stopSpeaking()
                    currentSubtitleText = ""
                    showToast("Audiodescription FR activée")
                    foundLocal = true
                    break
                }
            }
            if (foundLocal) break
        }
        if (foundLocal) return

        val candidates = activeStreams.mapIndexedNotNull { idx, st ->
            val u = st.url?.takeIf { it.startsWith("http") } ?: return@mapIndexedNotNull null
            Triple(idx, u, scoreAdCandidate(st))
        }.sortedByDescending { it.third }.take(14)

        if (candidates.isEmpty()) {
            activeAdMode = false
            appState.setPreferredAudioDesc(request.preview, false, request.canonicalContentId)
            showToast("Aucune source disponible pour l'audiodescription")
            return
        }

        isSearchingAd = true
        showToast("Recherche directe Audiodescription FR (${candidates.size} sources)…")
        scope.launch {
            // 1) Scanner natif direct sur l'appareil (Range: 0-262143 EBML/MP4 — 0 serveur cloud, illimité !)
            val directMatch = withContext(Dispatchers.IO) {
                AudioDescHeaderScanner.findFrenchAudioDescBlocking(candidates.map { it.second })
            }
            var foundRelIdx = directMatch?.streamIndex ?: -1
            var foundAudioIdx = directMatch?.audioIndex ?: -1

            // 2) Repli passerelle cloud uniquement si le scan direct n'a rien trouvé
            if (foundRelIdx < 0) {
                val res = withContext(Dispatchers.IO) {
                    try {
                        val conn = (URL("https://pinceflix-edge-gateway.pinceflix-ezio.workers.dev/hls/find-ad").openConnection() as HttpURLConnection).apply {
                            requestMethod = "POST"
                            connectTimeout = 4500
                            readTimeout = 8000
                            doOutput = true
                            setRequestProperty("Content-Type", "application/json")
                        }
                        val body = JSONObject().apply {
                            put("urls", JSONArray(candidates.map { it.second }))
                            put("lang", "fr")
                        }.toString()
                        conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }
                        val txt = conn.inputStream.bufferedReader().use { it.readText() }
                        JSONObject(txt)
                    } catch (_: Exception) { null }
                }
                if (res != null && res.optBoolean("found", false)) {
                    foundRelIdx = res.optInt("streamIndex", -1)
                    foundAudioIdx = res.optInt("audioIndex", -1)
                }
            }

            isSearchingAd = false
            if (foundRelIdx in candidates.indices) {
                val winIdx = candidates[foundRelIdx].first
                pendingAdAudioIndex = foundAudioIdx.takeIf { it >= 0 }
                val resumeMs = exoPlayer.currentPosition.coerceAtLeast(0L)
                showToast("Audiodescription FR trouvée (source #${winIdx + 1}) — bascule…")
                appliedInitialTracks = false
                currentIdx = winIdx
                isBuffering = true
                currentSubtitleText = ""
                activeStreams.getOrNull(winIdx)?.url?.let { u ->
                    exoPlayer.setMediaItem(MediaItem.fromUri(u), resumeMs)
                    exoPlayer.prepare()
                    exoPlayer.playWhenReady = true
                }
                return@launch
            }
            activeAdMode = false
            appState.setPreferredAudioDesc(request.preview, false, request.canonicalContentId)
            showToast("Aucune audiodescription FR trouvée parmi ${candidates.size} sources")
        }
    }

    fun selectManualAudioTrack(groupIdx: Int, trackIdx: Int, label: String) {
        val audioGroups = exoPlayer.currentTracks.groups.filter { it.type == C.TRACK_TYPE_AUDIO }
        val g = audioGroups.getOrNull(groupIdx) ?: return
        val pb = exoPlayer.trackSelectionParameters.buildUpon()
        pb.clearOverridesOfType(C.TRACK_TYPE_AUDIO)
        pb.setOverrideForType(TrackSelectionOverride(g.mediaTrackGroup, trackIdx))
        exoPlayer.trackSelectionParameters = pb.build()
        selectedAudioKey = "$groupIdx:$trackIdx"
        showToast("Audio : $label")
    }

    fun selectManualSubtitleOff() {
        val pb = exoPlayer.trackSelectionParameters.buildUpon()
        pb.clearOverridesOfType(C.TRACK_TYPE_TEXT)
        pb.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
        exoPlayer.trackSelectionParameters = pb.build()
        useExternalSubs = false
        selectedSubKey = "off"
        subEngine.isReadingEnabled = false
        subEngine.stopSpeaking()
        currentSubtitleText = ""
        showToast("Sous-titres désactivés")
    }

    fun selectManualEmbeddedSubtitle(groupIdx: Int, trackIdx: Int, label: String) {
        val textGroups = exoPlayer.currentTracks.groups.filter { it.type == C.TRACK_TYPE_TEXT }
        val g = textGroups.getOrNull(groupIdx) ?: return
        val pb = exoPlayer.trackSelectionParameters.buildUpon()
        pb.clearOverridesOfType(C.TRACK_TYPE_TEXT)
        pb.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, false)
        pb.setOverrideForType(TrackSelectionOverride(g.mediaTrackGroup, trackIdx))
        exoPlayer.trackSelectionParameters = pb.build()
        useExternalSubs = false
        selectedSubKey = "emb:$groupIdx:$trackIdx"
        subEngine.isReadingEnabled = isVoiceReadingOn
        showToast("Sous-titres : $label")
    }

    fun selectManualExternalSubtitle(extIdx: Int, sub: StremioSubtitle) {
        val pb = exoPlayer.trackSelectionParameters.buildUpon()
        pb.clearOverridesOfType(C.TRACK_TYPE_TEXT)
        pb.setTrackTypeDisabled(C.TRACK_TYPE_TEXT, true)
        exoPlayer.trackSelectionParameters = pb.build()
        selectedSubKey = "ext:$extIdx"
        subEngine.isReadingEnabled = isVoiceReadingOn
        scope.launch {
            val loaded = subEngine.loadExternalSubtitles(sub.url)
            useExternalSubs = loaded > 0
            showToast(if (loaded > 0) "Sous-titres externes chargés ($loaded lignes)" else "Sous-titres externes indisponibles")
        }
    }

    fun playSourceAt(idx: Int, startSec: Double = 0.0) {
        val stream = activeStreams.getOrNull(idx) ?: return
        val url = stream.url ?: return
        if (!StremioClient.isSafeDirectStreamUrl(url, allowHttpLiveTv = isLiveTv)) {
            if (!failedSourceIndices.contains(idx)) failedSourceIndices.add(idx)
            val nextSafe = StremioClient.pickNextCompatibleStreamIndex(
                streams = activeStreams,
                excludedIndices = failedSourceIndices.toSet(),
                mode = activeLangMode,
                originalLanguage = request.preview.originalLanguage,
                hasExternalFrenchSubs = activeSubtitles.any { it.isFrench },
                wantAudioDesc = activeAdMode
            )
            if (nextSafe != null && nextSafe != idx) {
                showToast("🛡️ Flux #${idx + 1} bloqué (Anti-P2P/HTTPS) → essai #${nextSafe + 1}...")
                playSourceAt(nextSafe, startSec)
            } else {
                showToast("🛡️ Flux bloqué par le Bouclier Anti-P2P & HTTPS.")
                isBuffering = false
            }
            return
        }
        currentIdx = idx
        lastRequestedStartSec = startSec
        // Toujours masquer l'encart fin d'épisode / générique dès qu'une nouvelle source ou épisode démarre + garde anti-réapparition 6,5 s !
        showNextEpOverlay = false
        isEpisodeEndedFullScreen = false
        showEndSuggestions = false
        dismissedEndCard = false
        activeSkipSegment = null
        currentPosMs = 0L
        durationMs = 0L
        nextEpTransitionGuardUntilMs = System.currentTimeMillis() + 6_500L
        activeEpId?.let { epKey -> playedEpisodeUrls[url] = epKey }
        if (!isLiveTv && !isTrailer) {
            appState.saveLastUsedStream(request.preview, stream, request.canonicalContentId)
        }
        hasRenderedFirstFrameForSource = false
        appliedInitialTracks = false
        isBuffering = true
        currentSubtitleText = ""
        subEngine.stopSpeaking()
        subEngine.resetSpokenTracking()
        val startMs = (startSec * 1000.0).toLong().coerceAtLeast(0L)
        if (isVoiceReadingOn && !isLiveTv && !isFrenchOriginalContent) {
            TalkBackSubtitleEngine.warmUpNeuralServer()
        }
        // Direct Play AllDebrid CDN (URL déjà pré-résolue sans sauts 302 !) — 100 % bande passante pour ExoPlayer
        val directUrl = if (isLiveTv || isTrailer) url else StremioClient.getCachedDirectUrl(url)
        exoPlayer.setMediaItem(MediaItem.fromUri(directUrl), startMs)
        exoPlayer.prepare()
        exoPlayer.playWhenReady = true
        // Décaler le lookahead MKV de 450 ms et utiliser l'URL directe AllDebrid CDN (Voix HD FR intacte, 0 latence au démarrage !)
        if (!isLiveTv && !isTrailer && (!isFrenchOriginalContent || selectedSubKey != "off")) {
            scope.launch {
                val resolvedForSubs = StremioClient.resolveDirectAllDebridUrl(url, allowHttpLiveTv = false)
                delay(450L)
                if (activeStreams.getOrNull(currentIdx)?.url == url &&
                    (activeLangMode == PlaybackLanguageMode.VOSTFR || (selectedSubKey != "off" && selectedSubKey != "auto"))
                ) {
                    subEngine.startNativeMkvLookahead(resolvedForSubs, startMs)
                }
            }
        }
    }

    fun loadSkipSegmentsNow() {
        scope.launch {
            skipSegments = SkipSegmentService.fetchSegments(
                contentId = request.preview.id,
                contentType = request.preview.type,
                episodeId = activeEpId,
                durationSeconds = (durationMs / 1000.0).coerceAtLeast(0.0)
            )
        }
    }

    fun switchToNextCompatibleSource(reason: String) {
        val curStream = activeStreams.getOrNull(currentIdx)
        StremioClient.reportStreamFailure(curStream?.url, reason, curStream)
        if (activeStreams.size <= 1) return
        if (!failedSourceIndices.contains(currentIdx)) failedSourceIndices.add(currentIdx)
        val maxTries = activeStreams.size.coerceAtMost(10)
        if (failedSourceIndices.size >= maxTries) {
            showToast("Aucune autre source compatible disponible ($maxTries testées).")
            isBuffering = false
            return
        }
        val nextIdx = StremioClient.pickNextCompatibleStreamIndex(
            streams = activeStreams,
            excludedIndices = failedSourceIndices.toSet(),
            mode = activeLangMode,
            originalLanguage = request.preview.originalLanguage,
            hasExternalFrenchSubs = activeSubtitles.any { it.isFrench },
            wantAudioDesc = activeAdMode
        )
        val modeTag = when {
            activeAdMode -> "AD"
            activeLangMode == PlaybackLanguageMode.VOSTFR -> if (request.preview.originalLanguage.equals("ar", ignoreCase = true)) "VO Arabe" else "VOSTFR"
            else -> "VF"
        }
        if (nextIdx != null) {
            val curPosSec = (exoPlayer.currentPosition / 1000.0).takeIf { it > 5.0 } ?: lastRequestedStartSec
            showToast("Flux #${currentIdx + 1} $reason → essai #${nextIdx + 1} ($modeTag)...")
            appliedInitialTracks = false
            playSourceAt(nextIdx, curPosSec)
        } else {
            showToast("Aucun autre flux $modeTag disponible.")
            isBuffering = false
        }
    }

    fun loadNextEpisodeNow(ep: VideoEpisode) {
        val base = appState.activeBaseURL ?: return
        if (isLoadingNextEpisode || ep.id == activeEpId) return
        isLoadingNextEpisode = true
        nextEpTransitionGuardUntilMs = System.currentTimeMillis() + 10_000L
        persistProgressNow()
        // Fermer immédiatement l'encart fin d'épisode et arrêter l'ancien flux AVANT le fetch réseau
        // (sinon ExoPlayer reste bloqué en fin d'épisode et la boucle 250ms ré-affiche l'encart par-dessus l'épisode suivant !)
        showNextEpOverlay = false
        isEpisodeEndedFullScreen = false
        showEndSuggestions = false
        hasQueuedNextEpisode = false
        dismissedEndCard = false
        dismissedSkipIds = emptySet()
        activeSkipSegment = null
        skipSegments = emptyList()
        currentPosMs = 0L
        durationMs = 0L
        try {
            exoPlayer.stop()
            exoPlayer.clearMediaItems()
        } catch (_: Exception) {}
        subEngine.clearExternalSubtitles()
        subEngine.stopSpeaking()
        currentSubtitleText = ""
        isBuffering = true
        scope.launch {
            try {
                val rawStreams = StremioClient.fetchStreams(base, request.preview.type, ep.id)
                val newSubs = StremioClient.fetchSubtitles(base, request.preview.type, ep.id)
                val seasonPeers = request.allEpisodes.filter { (it.season ?: 1) == (ep.season ?: 1) }
                val effectivePrefLang = if (isFrenchOriginalContent || activeAdMode) PlaybackLanguageMode.VF else activeLangMode
                val seriesContId = request.canonicalContentId ?: request.preview.id
                val matchedNextStreams = StremioClient.filterAndSortStreamsForEpisode(
                    streams = rawStreams,
                    targetSeason = ep.season,
                    targetEpisode = ep.episode,
                    targetTitle = ep.title ?: ep.name,
                    seasonPeers = seasonPeers,
                    preferredMode = effectivePrefLang,
                    originalLanguage = request.preview.originalLanguage,
                    subtitles = newSubs,
                    screenCaps = screenCaps,
                    adaptToScreen = appState.adaptToScreen,
                    hideIncompatibleQuality = appState.hideIncompatibleQuality,
                    maxQualityPref = appState.maxQualityPref,
                    mediaTitle = request.preview.name,
                    mediaType = request.preview.type,
                    mediaYear = Regex("\\b(19|20)\\d{2}\\b").find(request.preview.releaseInfo ?: "")?.value?.toIntOrNull(),
                    seriesId = seriesContId
                )
                val sortedStreams = StremioClient.filterHealthyStreamsRealtime(
                    streams = matchedNextStreams,
                    isLiveTv = false,
                    maxProbe = 6
                )
                // Garde anti-doublon stricte : ne JAMAIS rejouer une URL vidéo déjà jouée pour un épisode précédent !
                val nonDuplicateStreams = sortedStreams.filter { st ->
                    val u = st.url ?: return@filter false
                    val prevEp = playedEpisodeUrls[u]
                    prevEp == null || prevEp == ep.id
                }.ifEmpty { sortedStreams }
                if (nonDuplicateStreams.isEmpty()) {
                    showToast("Aucun flux disponible pour ${ep.displayTitle}")
                    isBuffering = false
                    return@launch
                }
                activeEpId = ep.id
                activeEpTitle = ep.displayTitle
                activeTitle = "${request.preview.name} — ${ep.displayTitle}"
                activeStreams = nonDuplicateStreams
                activeSubtitles = newSubs
                failedSourceIndices.clear()
                triedAutoStreamSwitchModes = emptySet()
                if (isFrenchOriginalContent) {
                    activeLangMode = PlaybackLanguageMode.VF
                    useExternalSubs = false
                    selectedSubKey = "off"
                    subEngine.isReadingEnabled = false
                } else {
                    subEngine.isReadingEnabled = (activeLangMode == PlaybackLanguageMode.VOSTFR) && isVoiceReadingOn
                }
                val bestNextIdx = StremioClient.pickPreferredStreamIndex(
                    nonDuplicateStreams,
                    activeLangMode,
                    request.preview.originalLanguage,
                    newSubs.any { it.isFrench },
                    seriesContId
                )
                playSourceAt(bestNextIdx, 0.0)
                if (activeLangMode == PlaybackLanguageMode.VOSTFR && !isFrenchOriginalContent) {
                    launch {
                        newSubs.firstOrNull { it.isFrench }?.let { sub ->
                            val loaded = subEngine.loadExternalSubtitles(sub.url)
                            if (loaded > 0 && selectedSubKey == "off") {
                                useExternalSubs = true
                                selectedSubKey = "ext:0"
                            }
                        }
                    }
                }
                loadSkipSegmentsNow()
            } finally {
                isLoadingNextEpisode = false
            }
        }
    }

    // Listener ExoPlayer (cues MKV temps réel pour TalkBack + bascule source auto + fin d'épisode)
    DisposableEffect(exoPlayer) {
        val listener = object : Player.Listener {
            override fun onIsPlayingChanged(playing: Boolean) {
                isPlaying = playing
                if (!playing) {
                    subEngine.stopSpeaking()
                    persistProgressNow()
                } else {
                    subEngine.prefetchAround(exoPlayer.currentPosition.coerceAtLeast(0L), useExternalSubs)
                }
                val pos = exoPlayer.currentPosition / 1000.0
                val dur = exoPlayer.duration / 1000.0
                if (dur > 30.0) appState.scrobble(if (playing) "start" else "pause", request.preview, activeEpId, pos, dur, request.canonicalContentId)
                if (!isLiveTv && !request.isTrailer && com.pirateflix.app.data.WatchPartyManager.isActive) {
                    com.pirateflix.app.data.WatchPartyManager.lastKnownHostPosSec = pos.coerceAtLeast(0.0)
                    com.pirateflix.app.data.WatchPartyManager.lastKnownHostPlaying = playing
                    com.pirateflix.app.data.WatchPartyManager.sendControl(if (playing) "play" else "pause", pos, playing)
                }
            }

            override fun onPlaybackStateChanged(playbackState: Int) {
                isBuffering = playbackState == Player.STATE_BUFFERING
                if (playbackState == Player.STATE_READY) {
                    hasRenderedFirstFrameForSource = true
                    val okStream = activeStreams.getOrNull(currentIdx)
                    StremioClient.reportStreamSuccess(okStream?.url, 120L, okStream)
                    if (!isLiveTv && request.preview.type != "movie") {
                        StremioClient.saveWorkingSeriesStream(request.canonicalContentId ?: request.preview.id, okStream)
                    }
                }
                if (playbackState == Player.STATE_ENDED) {
                    if (isLoadingNextEpisode || System.currentTimeMillis() < nextEpTransitionGuardUntilMs) return
                    persistProgressNow()
                    val epNext = currentNextEpisode()
                    val realDurSec = (if (durationMs > 0L) durationMs else exoPlayer.duration.coerceAtLeast(0L)) / 1000.0
                    val isShortNow = !isLiveTv && epNext != null && realDurSec > 15.0 && realDurSec < 600.0
                    val autoNextNow = appState.autoPlayNextEpisode || (appState.autoPlayShortEpisodes && isShortNow)
                    if (epNext != null) {
                        if (autoNextNow) {
                            // Fin complète du flux atteinte -> lancement automatique de l'épisode suivant linéaire (même si « Regarder le générique » avait été cliqué) !
                            loadNextEpisodeNow(epNext)
                        } else {
                            showControls = false
                            isEpisodeEndedFullScreen = true
                            showNextEpOverlay = true
                        }
                    } else {
                        showControls = false
                        showEndSuggestions = true
                    }
                }
            }

            override fun onTracksChanged(tracks: Tracks) {
                tracksRevision++
                if (!appliedInitialTracks && tracks.groups.isNotEmpty()) {
                    appliedInitialTracks = true
                    applyLanguageMode(activeLangMode, announceToast = false, allowStreamFallback = true)
                }
            }

            override fun onCues(cueGroup: CueGroup) {
                // Sous-titres intégrés MKV : si MKVSubtitleStreamer est déjà en avance (mode Voix HD),
                // le lookahead 50 ms gère déjà la Voix HD sans latence -> évite toute double lecture !
                if (selectedSubKey == "off" || useExternalSubs) return
                val posMs = exoPlayer.currentPosition.coerceAtLeast(0L)
                val handledByLookahead = (subEngine.readMode == SubtitleReadMode.NEURAL) && subEngine.hasMkvLookaheadCoverage(posMs)
                val joined = cueGroup.cues.mapNotNull { it.text?.toString() }.joinToString(" ").trim()
                if (!handledByLookahead) {
                    currentSubtitleText = if (joined.isNotEmpty()) {
                        subEngine.onEmbeddedCueText(joined, exoPlayer.isPlaying, suppressSpeechIfLookahead = false)
                    } else ""
                } else if (joined.isNotEmpty()) {
                    // Garde le texte visuel parfaitement synchro avec ExoPlayer sans re-déclencher la voix
                    val clean = subEngine.onEmbeddedCueText(joined, exoPlayer.isPlaying, suppressSpeechIfLookahead = true)
                    if (clean.isNotEmpty() && clean != currentSubtitleText) {
                        currentSubtitleText = clean
                    }
                }
            }

            override fun onPlayerError(error: PlaybackException) {
                switchToNextCompatibleSource("en échec")
            }
        }
        exoPlayer.addListener(listener)
        onDispose {
            persistProgressNow()
            val pos = exoPlayer.currentPosition / 1000.0
            val dur = exoPlayer.duration / 1000.0
            if (dur > 30.0) appState.scrobble("stop", request.preview, activeEpId, pos, dur, request.canonicalContentId)
            exoPlayer.removeListener(listener)
            exoPlayer.release()
            subEngine.release()
        }
    }

    // Watchdog anti-silence 4K : si la vidéo tourne > 2,2 s mais qu'aucune piste audio n'est active/décodable,
    // force immédiatement une piste audio supportée (PCM FFmpeg) ou bascule sur la source suivante !
    LaunchedEffect(currentIdx, isPlaying, tracksRevision) {
        if (!isPlaying || isLiveTv) return@LaunchedEffect
        delay(2200)
        if (!exoPlayer.isPlaying || exoPlayer.currentPosition < 1200L) return@LaunchedEffect
        val audioGroups = exoPlayer.currentTracks.groups.filter { it.type == C.TRACK_TYPE_AUDIO }
        if (audioGroups.isNotEmpty() && audioGroups.none { it.isSelected }) {
            val firstSupported = audioGroups.firstNotNullOfOrNull { g ->
                (0 until g.length).firstOrNull { g.isTrackSupported(it) }?.let { idx -> g to idx }
            }
            if (firstSupported != null) {
                val (g, idx) = firstSupported
                val pb = exoPlayer.trackSelectionParameters.buildUpon()
                pb.setTrackTypeDisabled(C.TRACK_TYPE_AUDIO, false)
                pb.clearOverridesOfType(C.TRACK_TYPE_AUDIO)
                pb.setOverrideForType(TrackSelectionOverride(g.mediaTrackGroup, idx))
                exoPlayer.trackSelectionParameters = pb.build()
                exoPlayer.volume = 1.0f
            } else {
                switchToNextCompatibleSource("piste audio 4K incompatible")
            }
        }
    }

    // Démarrage IMMÉDIAT de la vidéo (0 attente réseau avant ExoPlayer !) + chargement sous-titres / skip / recs en parallèle !
    LaunchedEffect(Unit) {
        playSourceAt(request.startIndex, request.startAtSeconds)
        launch {
            var subsList = activeSubtitles
            if (subsList.isEmpty()) {
                val base = appState.activeBaseURL
                val cid = activeEpId ?: request.canonicalContentId ?: request.preview.id
                if (base != null) {
                    val fetched = StremioClient.fetchSubtitles(base, request.preview.type, cid)
                    if (fetched.isNotEmpty()) {
                        activeSubtitles = fetched
                        subsList = fetched
                    }
                }
            }
            val chosenSub = request.selectedSubtitle?.takeIf { it.isFrench } ?: subsList.firstOrNull { it.isFrench }
            if (chosenSub != null && activeLangMode == PlaybackLanguageMode.VOSTFR && !isFrenchOriginalContent) {
                val targetStartMs = maxOf(
                    exoPlayer.currentPosition.coerceAtLeast(0L),
                    (request.startAtSeconds * 1000.0).toLong().coerceAtLeast(0L)
                )
                val count = subEngine.loadExternalSubtitles(chosenSub.url, aroundMs = targetStartMs)
                if (count > 0 && activeLangMode == PlaybackLanguageMode.VOSTFR && (selectedSubKey == "auto" || selectedSubKey == "off")) {
                    useExternalSubs = true
                    selectedSubKey = "ext:0"
                    subEngine.isReadingEnabled = isVoiceReadingOn
                    if (isVoiceReadingOn) {
                        subEngine.prefetchAround(targetStartMs, true)
                    }
                }
            }
        }
        loadSkipSegmentsNow()
        launch {
            val rawRecs = StremioClient.fetchRecommendations(request.preview, appState.effectiveTmdbApiKey)
            val ranked = appState.rankByUserTaste(rawRecs, setOf(request.preview.uniqueKey))
            endSuggestions = if (ranked.isNotEmpty()) ranked.take(8)
            else appState.rankByUserTaste(appState.homeRows.flatMap { it.items }, setOf(request.preview.uniqueKey)).take(8)
        }
    }

    // Boucle haute-précision 50 ms dédiée UNIQUEMENT à la synchro Voix HD / Sous-titres (0 recomposition HUD) :
    // Précharge 6 répliques en avance (PCM pré-décodé) et déclenche avec +65 ms d'avance pour une synchro parfaite Apple TV / Web App !
    LaunchedEffect(exoPlayer) {
        while (true) {
            delay(50)
            if (selectedSubKey != "off") {
                val pos = exoPlayer.currentPosition.coerceAtLeast(0L)
                val (nextSub, handled) = subEngine.resolveSubtitleAt(pos, exoPlayer.isPlaying, useExternal = useExternalSubs)
                if (handled && nextSub != currentSubtitleText) {
                    currentSubtitleText = nextSub
                }
            }
        }
    }

    // Boucle économe CPU/RAM (optimisée Chromecast 4K + TalkBack !) :
    // - ZÉRO recomposition Compose quand le HUD est masqué (ne met à jour currentPosMs QUE quand showControls == true, à 1 Hz)
    LaunchedEffect(exoPlayer) {
        var lastSaveAt = System.currentTimeMillis()
        var lastHudSyncAt = 0L
        while (true) {
            delay(250)
            val pos = exoPlayer.currentPosition.coerceAtLeast(0L)
            val dur = exoPlayer.duration.coerceAtLeast(0L)
            val now = System.currentTimeMillis()

            if (showControls && now - lastHudSyncAt >= 900L) {
                lastHudSyncAt = now
                currentPosMs = pos
                if (dur > 0L) durationMs = dur
            } else if (dur > 0L && durationMs == 0L) {
                durationMs = dur
            }

            // Bouton cliquable Passer Intro/Récap/Outro : ne recompose QUE sur transition entrée/sortie de segment !
            val sec = pos / 1000.0
            val nextSkip = if (showNextEpOverlay || showEndSuggestions || sec < 0.5) null
            else skipSegments.firstOrNull { seg ->
                !dismissedSkipIds.contains(seg.id) && sec >= seg.startSeconds && sec < maxOf(seg.startSeconds + 2.0, seg.endSeconds - 1.5)
            }
            if (nextSkip?.id != activeSkipSegment?.id) {
                activeSkipSegment = nextSkip
            }

            if (exoPlayer.isPlaying && now - lastSaveAt >= 10_000L) {
                lastSaveAt = now
                persistProgressNow()
            }

            // Masquage automatique HUD après 7,5 s d'inactivité (réinitialisé à chaque mouvement D-Pad !)
            if (showControls && exoPlayer.isPlaying && !showSourcesModal && !showAudioSubModal && !showNextEpOverlay && !showEndSuggestions && now - lastInteractionMs >= 7500L) {
                showControls = false
            }

            // Détection fin d'épisode / fin de film pendant le générique (y compris épisodes courts < 10 min ex. Kaamelott)
            if (!isLoadingNextEpisode && now >= nextEpTransitionGuardUntilMs && !dismissedEndCard && !showNextEpOverlay && !showEndSuggestions && dur > 15_000L) {
                val liveNextEp = currentNextEpisode()
                val durSec = dur / 1000.0
                val isShortEp = liveNextEp != null && durSec in 15.0..599.9
                val rem = durSec - sec
                val outro = skipSegments.firstOrNull { it.kind == SkipSegmentKind.OUTRO }
                val trigger = when {
                    isShortEp -> if (outro != null) (sec >= outro.startSeconds || rem <= 6.0) else (rem <= 6.0 && sec > 10.0)
                    durSec <= 120.0 -> false
                    outro != null -> if (outro.endSeconds < durSec - 12.0) (sec >= outro.endSeconds || rem <= 20.0) else (sec >= outro.startSeconds)
                    liveNextEp != null -> rem <= 45.0 && sec > 60.0
                    else -> rem <= (if (request.preview.type == "movie") 75.0 else 40.0) && sec > 60.0
                }
                if (trigger) {
                    showControls = false
                    if (liveNextEp != null) {
                        isEpisodeEndedFullScreen = false
                        showNextEpOverlay = true
                    } else {
                        showEndSuggestions = true
                    }
                }
            }
        }
    }

    val currentDurSec = (if (durationMs > 0L) durationMs else exoPlayer.duration.coerceAtLeast(0L)) / 1000.0
    val isCurrentShortEpisode = !isLiveTv && nextEpisode != null && currentDurSec > 15.0 && currentDurSec < 600.0
    val shouldAutoAdvanceNext = appState.autoPlayNextEpisode || (appState.autoPlayShortEpisodes && isCurrentShortEpisode)

    // Chien de garde délai de démarrage rapide : si un flux n'affiche aucune image / n'avance pas au bout de 6,5 s,
    // passe automatiquement au flux suivant en respectant VF / VOSTFR / AD et la position de reprise !
    LaunchedEffect(currentIdx, activeEpId, activeStreams.size) {
        if (isLiveTv || activeStreams.size <= 1) return@LaunchedEffect
        val startIdxSnap = currentIdx
        delay(6500L)
        if (currentIdx == startIdxSnap && (!hasRenderedFirstFrameForSource || (!exoPlayer.isPlaying && exoPlayer.currentPosition < 300L)) && !showNextEpOverlay && !showEndSuggestions) {
            switchToNextCompatibleSource("trop lent")
        }
    }

    // RÈGLE UNIVERSELLE : aucun lancement automatique anticipé avant la fin COMPLÈTE du flux (STATE_ENDED).
    // L'encart pendant le générique reste strictement manuel ; à STATE_ENDED, si auto-enchaînement actif, l'épisode suivant démarre immédiatement.
    LaunchedEffect(showNextEpOverlay) {
        if (showNextEpOverlay) {
            delay(80)
            try { nextEpFocus.requestFocus() } catch (_: Exception) {}
        }
    }

    // Horloge + décalage Timeshift Mode Box TV (uniquement quand isLiveTv == true)
    LaunchedEffect(isLiveTv) {
        if (!isLiveTv) return@LaunchedEffect
        if (appState.tvEpgMap.isEmpty()) appState.refreshTvEpg(forceFull = true)
        while (true) {
            tvClockLabel = SimpleDateFormat("HH:mm", Locale.FRANCE).format(Date())
            val liveOff = exoPlayer.currentLiveOffset
            val behind = when {
                liveOff != C.TIME_UNSET && liveOff > 4_000L -> liveOff / 1000L
                exoPlayer.duration > 10_000L && exoPlayer.currentPosition >= 0L ->
                    ((exoPlayer.duration - exoPlayer.currentPosition).coerceAtLeast(0L)) / 1000L
                else -> 0L
            }
            tvTimeshiftBehindSec = if (behind >= 4L) behind else 0L
            delay(1_000)
        }
    }

    fun seekLiveTimeshift(deltaMs: Long) {
        lastInteractionMs = System.currentTimeMillis()
        val cur = exoPlayer.currentPosition.coerceAtLeast(0L)
        val dur = exoPlayer.duration
        val maxPos = if (dur > 0L && dur != C.TIME_UNSET) dur else (cur + 60_000L)
        val target = (cur + deltaMs).coerceIn(0L, maxPos)
        exoPlayer.seekTo(target)
        currentPosMs = target
        val sec = (deltaMs / 1000L)
        val label = when {
            sec <= -60L -> "${sec / 60L} min"
            sec >= 60L -> "+${sec / 60L} min"
            sec > 0L -> "+${sec}s"
            else -> "${sec}s"
        }
        showToast("⏪ Contrôle du direct : $label")
    }

    fun restartLiveFromStart() {
        lastInteractionMs = System.currentTimeMillis()
        exoPlayer.seekTo(0L)
        exoPlayer.play()
        currentPosMs = 0L
        showToast("↺ Reprise au début du tampon")
    }

    fun returnToLiveEdge() {
        lastInteractionMs = System.currentTimeMillis()
        exoPlayer.seekToDefaultPosition()
        exoPlayer.play()
        tvTimeshiftBehindSec = 0L
        showToast("🔴 Retour au direct")
    }

    // Focus télécommande GARANTI dès l'ouverture ou fermeture du HUD et des modales (bulle blanche mobile immédiate !)
    LaunchedEffect(appState.isTalkBackActive) {
        if (appState.isTalkBackActive) {
            // Si TalkBack est activé PENDANT la lecture vidéo : affiche immédiatement les contrôles accessibles !
            showControls = true
        }
    }
    LaunchedEffect(showControls, showAudioSubModal, showSourcesModal, showNextEpOverlay, showEndSuggestions, showTvEpgDrawer) {
        if (showTvEpgDrawer) {
            delay(80)
            try { tvEpgDrawerFocus.requestFocus() } catch (_: Exception) {}
        } else if (showAudioSubModal) {
            delay(80)
            try { audioSubModalFocus.requestFocus() } catch (_: Exception) {}
        } else if (showSourcesModal) {
            delay(80)
            try { sourcesModalFocus.requestFocus() } catch (_: Exception) {}
        } else if (showEndSuggestions) {
            delay(80)
            try { endSuggestionsFocus.requestFocus() } catch (_: Exception) {}
        } else if (showControls && !showNextEpOverlay) {
            currentPosMs = exoPlayer.currentPosition.coerceAtLeast(0L)
            val d = exoPlayer.duration
            if (d > 0L) durationMs = d
            delay(80)
            val target = when (hudInitialFocusTarget) {
                "epg" -> if (isLiveTv) tvGuideBtnFocus else playFocus
                "bottom" -> if (isLiveTv) tvGuideBtnFocus else langBtnFocus
                "av" -> avBtnFocus
                "sources" -> if (isLiveTv || activeStreams.size > 1) sourcesBtnFocus else playFocus
                "timeline" -> if (durationMs > 1000L) timelineFocus else playFocus
                else -> playFocus
            }
            hudInitialFocusTarget = "play"
            try { target.requestFocus() } catch (_: Exception) {
                try { playFocus.requestFocus() } catch (_: Exception) {}
            }
        } else if (!showControls && !showNextEpOverlay && activeSkipSegment == null) {
            delay(80)
            try { hiddenPlayerFocus.requestFocus() } catch (_: Exception) {}
        }
    }

    LaunchedEffect(activeSkipSegment?.id, showControls) {
        if (activeSkipSegment != null && !showControls && !showNextEpOverlay && !showEndSuggestions && !showAudioSubModal && !showSourcesModal) {
            delay(60)
            try { skipBtnFocus.requestFocus() } catch (_: Exception) {}
        }
    }

    // Gestion unifiée du bouton Retour (télécommande TV + geste système) :
    // Ferme d'abord les modales -> puis masque le HUD -> puis quitte l'épisode !
    fun handleBackAction() {
        val now = System.currentTimeMillis()
        if (now - lastBackHandledMs < 220L) return
        lastBackHandledMs = now
        when {
            showTvEpgDrawer && tvDrawerProgramStripOpen -> {
                tvDrawerProgramStripOpen = false
                tvDrawerProgramIdx = 0
            }
            showTvEpgDrawer -> {
                showTvEpgDrawer = false
                tvDrawerProgramStripOpen = false
            }
            showTvProgramInfo -> {
                showTvProgramInfo = false
            }
            showAudioSubModal -> {
                showAudioSubModal = false
                audioSubFallbackNotice = null
                hudInitialFocusTarget = "av"
                showControls = true
            }
            showSourcesModal -> {
                showSourcesModal = false
                hudInitialFocusTarget = "sources"
                showControls = true
            }
            showNextEpOverlay && !isEpisodeEndedFullScreen -> { dismissedEndCard = true; showNextEpOverlay = false }
            showEndSuggestions -> { dismissedEndCard = true; showEndSuggestions = false }
            showControls -> { showControls = false }
            else -> { persistProgressNow(); onExit() }
        }
    }

    BackHandler(enabled = true) {
        handleBackAction()
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
            .onPreviewKeyEvent { ev ->
                val code = ev.nativeKeyEvent.keyCode
                val act = ev.nativeKeyEvent.action
                // CRITIQUE Chromecast 4K / Google TV : avaler le ACTION_UP du bouton OK qui a réveillé le HUD
                // ou relâcher l'accélération maintenue (1,25× à 3×) !
                if (act == KeyEvent.ACTION_UP && (code == KeyEvent.KEYCODE_DPAD_CENTER || code == KeyEvent.KEYCODE_ENTER)) {
                    if (holdOkDownActive) {
                        holdOkJob?.cancel()
                        holdOkJob = null
                        holdOkDownActive = false
                        if (isHoldSpeedActive) {
                            isHoldSpeedActive = false
                            exoPlayer.setPlaybackSpeed(1.0f)
                        } else {
                            hudInitialFocusTarget = "play"
                            showControls = true
                        }
                        return@onPreviewKeyEvent true
                    }
                    if (ignoreNextCenterUp) {
                        ignoreNextCenterUp = false
                        return@onPreviewKeyEvent true
                    }
                }
                if (act == KeyEvent.ACTION_DOWN) {
                    lastInteractionMs = System.currentTimeMillis()
                    // NAVIGATION TIROIR OQEE LIVE TV (Photo 1 ↑/↓ chaînes + ← Favoris/Toutes + → Photo 2 programmes à venir + OK zapping)
                    if (isLiveTv && showTvEpgDrawer) {
                        val listSize = tvDrawerChannels.size
                        val curCh = tvDrawerChannels.getOrNull(tvDrawerHighlightedIdx)
                        val curUpcoming = curCh?.let { appState.epgForChannel(it)?.upcomingPrograms() }.orEmpty()
                        when (code) {
                            KeyEvent.KEYCODE_DPAD_UP -> {
                                if (tvDrawerProgramStripOpen) {
                                    tvDrawerProgramStripOpen = false
                                    tvDrawerProgramIdx = 0
                                } else if (listSize > 0) {
                                    tvDrawerHighlightedIdx = (tvDrawerHighlightedIdx + 1) % listSize
                                }
                                return@onPreviewKeyEvent true
                            }
                            KeyEvent.KEYCODE_DPAD_DOWN -> {
                                if (tvDrawerProgramStripOpen) {
                                    tvDrawerProgramStripOpen = false
                                    tvDrawerProgramIdx = 0
                                } else if (listSize > 0) {
                                    tvDrawerHighlightedIdx = if (tvDrawerHighlightedIdx > 0) tvDrawerHighlightedIdx - 1 else listSize - 1
                                }
                                return@onPreviewKeyEvent true
                            }
                            KeyEvent.KEYCODE_DPAD_RIGHT -> {
                                if (!tvDrawerProgramStripOpen) {
                                    tvDrawerProgramStripOpen = true
                                    tvDrawerProgramIdx = 0
                                } else if (curUpcoming.isNotEmpty()) {
                                    tvDrawerProgramIdx = (tvDrawerProgramIdx + 1).coerceAtMost(curUpcoming.lastIndex)
                                }
                                return@onPreviewKeyEvent true
                            }
                            KeyEvent.KEYCODE_DPAD_LEFT -> {
                                if (tvDrawerProgramStripOpen) {
                                    if (tvDrawerProgramIdx > 0) {
                                        tvDrawerProgramIdx--
                                    } else {
                                        tvDrawerProgramStripOpen = false
                                    }
                                } else {
                                    if (tvDrawerTab == "all") {
                                        if (appState.tvFavorites.isNotEmpty()) {
                                            tvDrawerTab = "favs"
                                            val fIdx = appState.tvFavorites.indexOfFirst { it.uniqueKey == currentTvChannel?.uniqueKey }
                                            tvDrawerHighlightedIdx = if (fIdx >= 0) fIdx else 0
                                        } else {
                                            showToast("Aucun favori TV — ajoutez des chaînes avec ★")
                                        }
                                    } else {
                                        tvDrawerTab = "all"
                                        val frOnly = appState.tvChannels.filter { TvCatalogOrganizer.isFrenchHomeChannel(it) }.ifEmpty { appState.tvChannels }
                                        val aIdx = frOnly.indexOfFirst { it.uniqueKey == currentTvChannel?.uniqueKey }
                                        tvDrawerHighlightedIdx = if (aIdx >= 0) aIdx else 0
                                    }
                                }
                                return@onPreviewKeyEvent true
                            }
                            KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER -> {
                                ignoreNextCenterUp = true
                                val targetCh = tvDrawerChannels.getOrNull(tvDrawerHighlightedIdx)
                                showTvEpgDrawer = false
                                tvDrawerProgramStripOpen = false
                                if (targetCh != null && targetCh.uniqueKey != currentTvChannel?.uniqueKey) {
                                    appState.openTvChannel(targetCh)
                                }
                                return@onPreviewKeyEvent true
                            }
                            KeyEvent.KEYCODE_BACK -> {
                                handleBackAction()
                                return@onPreviewKeyEvent true
                            }
                        }
                        return@onPreviewKeyEvent true
                    }

                    val noOverlayOpen = !showNextEpOverlay && !showEndSuggestions && !showAudioSubModal && !showSourcesModal && !showTvEpgDrawer
                    when (code) {
                        KeyEvent.KEYCODE_CHANNEL_UP -> if (isLiveTv && noOverlayOpen) {
                            appState.zapTvChannel(+1)
                            return@onPreviewKeyEvent true
                        }
                        KeyEvent.KEYCODE_CHANNEL_DOWN -> if (isLiveTv && noOverlayOpen) {
                            appState.zapTvChannel(-1)
                            return@onPreviewKeyEvent true
                        }
                        KeyEvent.KEYCODE_GUIDE, KeyEvent.KEYCODE_TV_CONTENTS_MENU -> if (isLiveTv) {
                            if (showTvEpgDrawer) showTvEpgDrawer = false else openTvDrawer()
                            return@onPreviewKeyEvent true
                        }
                        KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE, KeyEvent.KEYCODE_SPACE -> {
                            if (exoPlayer.isPlaying) exoPlayer.pause() else exoPlayer.play()
                            hudInitialFocusTarget = "play"
                            showControls = true
                            return@onPreviewKeyEvent true
                        }
                        KeyEvent.KEYCODE_MEDIA_FAST_FORWARD -> {
                            val target = (exoPlayer.currentPosition + 15_000L).coerceAtMost((exoPlayer.duration - 1000L).coerceAtLeast(0L))
                            exoPlayer.seekTo(target)
                            subEngine.stopSpeaking()
                            subEngine.resetSpokenTracking()
                            subEngine.prefetchAround(target, useExternalSubs)
                            currentPosMs = target
                            showToast("+15 s (${formatMs(target)})")
                            return@onPreviewKeyEvent true
                        }
                        KeyEvent.KEYCODE_MEDIA_REWIND -> {
                            val target = (exoPlayer.currentPosition - 15_000L).coerceAtLeast(0L)
                            exoPlayer.seekTo(target)
                            subEngine.stopSpeaking()
                            subEngine.resetSpokenTracking()
                            subEngine.prefetchAround(target, useExternalSubs)
                            currentPosMs = target
                            showToast("-15 s (${formatMs(target)})")
                            return@onPreviewKeyEvent true
                        }
                        KeyEvent.KEYCODE_DPAD_LEFT -> if (!showControls && noOverlayOpen) {
                            if (isLiveTv) {
                                seekLiveTimeshift(-10_000L)
                                return@onPreviewKeyEvent true
                            }
                            val target = (exoPlayer.currentPosition - 10_000L).coerceAtLeast(0L)
                            exoPlayer.seekTo(target)
                            subEngine.stopSpeaking()
                            subEngine.resetSpokenTracking()
                            subEngine.prefetchAround(target, useExternalSubs)
                            currentPosMs = target
                            showToast("-10 s (${formatMs(target)})")
                            return@onPreviewKeyEvent true
                        }
                        KeyEvent.KEYCODE_DPAD_RIGHT -> if (!showControls && noOverlayOpen) {
                            if (isLiveTv) {
                                seekLiveTimeshift(+10_000L)
                                return@onPreviewKeyEvent true
                            }
                            val maxPos = if (exoPlayer.duration > 1000L) exoPlayer.duration - 1000L else exoPlayer.currentPosition + 10_000L
                            val target = (exoPlayer.currentPosition + 10_000L).coerceAtMost(maxPos)
                            exoPlayer.seekTo(target)
                            subEngine.stopSpeaking()
                            subEngine.resetSpokenTracking()
                            subEngine.prefetchAround(target, useExternalSubs)
                            currentPosMs = target
                            showToast("+10 s (${formatMs(target)})")
                            return@onPreviewKeyEvent true
                        }
                        KeyEvent.KEYCODE_DPAD_DOWN -> if (!showControls && noOverlayOpen) {
                            if (isLiveTv) {
                                openTvDrawer()
                                return@onPreviewKeyEvent true
                            }
                            // 1 clic Flèche Bas quand HUD masqué -> ouvre directement le HUD sur la barre du bas (VF/VOSTFR, AD, Audio & ST) comme sur Apple TV !
                            hudInitialFocusTarget = "bottom"
                            showControls = true
                            return@onPreviewKeyEvent true
                        }
                        KeyEvent.KEYCODE_DPAD_UP -> if (!showControls && noOverlayOpen) {
                            if (isLiveTv) {
                                openTvDrawer()
                                return@onPreviewKeyEvent true
                            }
                            hudInitialFocusTarget = "play"
                            showControls = true
                            return@onPreviewKeyEvent true
                        }
                        KeyEvent.KEYCODE_DPAD_CENTER, KeyEvent.KEYCODE_ENTER -> {
                            if (!showControls && noOverlayOpen && activeSkipSegment == null) {
                                if (!isLiveTv && appState.holdSpeedRate > 1.05f) {
                                    if (!holdOkDownActive) {
                                        holdOkDownActive = true
                                        holdOkJob?.cancel()
                                        holdOkJob = scope.launch {
                                            delay(340L)
                                            if (holdOkDownActive) {
                                                isHoldSpeedActive = true
                                                exoPlayer.setPlaybackSpeed(appState.holdSpeedRate)
                                            }
                                        }
                                    }
                                    return@onPreviewKeyEvent true
                                }
                                ignoreNextCenterUp = true
                                hudInitialFocusTarget = "play"
                                showControls = true
                                return@onPreviewKeyEvent true
                            }
                        }
                        KeyEvent.KEYCODE_BACK -> {
                            handleBackAction()
                            return@onPreviewKeyEvent true
                        }
                    }
                }
                false
            }
            .pointerInput(isLiveTv, appState.holdSpeedRate) {
                detectTapGestures(
                    onPress = {
                        if (!isLiveTv && appState.holdSpeedRate > 1.05f && !showNextEpOverlay && !showEndSuggestions && !showAudioSubModal && !showSourcesModal && !showTvEpgDrawer) {
                            var boosted = false
                            val job = scope.launch {
                                delay(380L)
                                boosted = true
                                isHoldSpeedActive = true
                                exoPlayer.setPlaybackSpeed(appState.holdSpeedRate)
                            }
                            tryAwaitRelease()
                            job.cancel()
                            if (boosted) {
                                isHoldSpeedActive = false
                                exoPlayer.setPlaybackSpeed(1.0f)
                            }
                        } else {
                            tryAwaitRelease()
                        }
                    },
                    onTap = {
                        lastInteractionMs = System.currentTimeMillis()
                        if (!isHoldSpeedActive && !showNextEpOverlay && !showEndSuggestions && !showAudioSubModal && !showSourcesModal && !showTvEpgDrawer) {
                            showControls = !showControls
                        }
                    },
                    onDoubleTap = { offset ->
                        lastInteractionMs = System.currentTimeMillis()
                        if (!isLiveTv && !showNextEpOverlay && !showEndSuggestions && !showAudioSubModal && !showSourcesModal && !showTvEpgDrawer && size.width > 0) {
                            val ratio = offset.x / size.width.toFloat()
                            val deltaSec = when {
                                ratio < 0.35f -> -10
                                ratio > 0.65f -> 10
                                else -> 0
                            }
                            if (deltaSec != 0) {
                                val maxDur = exoPlayer.duration.takeIf { it > 0L } ?: Long.MAX_VALUE
                                val target = (exoPlayer.currentPosition + deltaSec * 1000L).coerceIn(0L, maxDur)
                                exoPlayer.seekTo(target)
                                subEngine.stopSpeaking()
                                subEngine.resetSpokenTracking()
                                subEngine.prefetchAround(target, useExternalSubs)
                                currentPosMs = target
                                val side = if (deltaSec < 0) "left" else "right"
                                doubleTapSeekDeltaSec = if (doubleTapSeekSide == side) doubleTapSeekDeltaSec + deltaSec else deltaSec
                                doubleTapSeekSide = side
                                doubleTapSeekJob?.cancel()
                                doubleTapSeekJob = scope.launch {
                                    delay(700L)
                                    doubleTapSeekDeltaSec = 0
                                    doubleTapSeekSide = ""
                                }
                            } else {
                                if (exoPlayer.isPlaying) exoPlayer.pause() else exoPlayer.play()
                            }
                        }
                    }
                )
            }
    ) {
        // Surface ExoPlayer plein écran (subtitleView natif MASQUÉ pour éviter le double affichage de sous-titres !)
        AndroidView(
            factory = { ctx ->
                PlayerView(ctx).apply {
                    useController = false
                    player = exoPlayer
                    keepScreenOn = true
                    setKeepContentOnPlayerReset(true)
                    setShutterBackgroundColor(android.graphics.Color.TRANSPARENT)
                    isFocusable = false
                    isFocusableInTouchMode = false
                    importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
                    subtitleView?.visibility = View.GONE
                    layoutParams = FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT)
                }
            },
            modifier = Modifier.fillMaxSize()
        )

        // Capteur de focus invisible quand le HUD est masqué : garantit que OK / Flèches / Retour réveillent toujours le lecteur TV !
        if (!showControls && !showAudioSubModal && !showSourcesModal && !showNextEpOverlay && !showEndSuggestions && !showTvEpgDrawer && activeSkipSegment == null) {
            Box(
                modifier = Modifier
                    .size(1.dp)
                    .focusRequester(hiddenPlayerFocus)
                    .focusable()
            )
        }

        // Vue invisible dédiée à l'annonce TalkBack FR unique (sans LIVE_REGION_ASSERTIVE -> zéro double lecture !)
        AndroidView(
            factory = { ctx ->
                TextView(ctx).apply {
                    alpha = 0.01f
                    importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_YES
                    layoutParams = FrameLayout.LayoutParams(1, 1)
                    subEngine.attachAnnounceView(this)
                }
            },
            modifier = Modifier.size(1.dp)
        )

        if (isBuffering) {
            CircularProgressIndicator(
                color = PirateFlixAccent,
                modifier = Modifier.align(Alignment.Center)
            )
        }

        if (doubleTapSeekDeltaSec != 0 && doubleTapSeekSide.isNotEmpty()) {
            val isLeft = doubleTapSeekSide == "left"
            Box(
                modifier = Modifier
                    .align(if (isLeft) Alignment.CenterStart else Alignment.CenterEnd)
                    .padding(horizontal = 42.dp)
                    .size(88.dp)
                    .clip(CircleShape)
                    .background(Color.Black.copy(alpha = 0.66f))
                    .border(1.5.dp, Color.White.copy(alpha = 0.35f), CircleShape),
                contentAlignment = Alignment.Center
            ) {
                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                    Icon(
                        if (isLeft) Icons.Default.FastRewind else Icons.Default.FastForward,
                        contentDescription = null,
                        tint = Color.White,
                        modifier = Modifier.size(28.dp)
                    )
                    Text(
                        "${if (doubleTapSeekDeltaSec > 0) "+" else ""}${doubleTapSeekDeltaSec}s",
                        color = Color.White,
                        fontWeight = FontWeight.Black,
                        fontSize = 15.sp
                    )
                }
            }
        }

        if (isHoldSpeedActive) {
            val rateTxt = if (appState.holdSpeedRate % 1f == 0f) "${appState.holdSpeedRate.toInt()}×" else "%.2f×".format(appState.holdSpeedRate).replace(".", ",")
            Text(
                "⏩ Accélération $rateTxt",
                color = Color.White,
                fontWeight = FontWeight.Black,
                fontSize = 15.sp,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .padding(top = 24.dp)
                    .clip(RoundedCornerShape(999.dp))
                    .background(PirateFlixAccent.copy(alpha = 0.92f))
                    .padding(horizontal = 20.dp, vertical = 9.dp)
            )
        } else if (toastMsg.isNotEmpty()) {
            Text(
                toastMsg,
                color = Color.White,
                fontWeight = FontWeight.Bold,
                modifier = Modifier
                    .align(Alignment.TopCenter)
                    .padding(top = 28.dp)
                    .clip(RoundedCornerShape(999.dp))
                    .background(Color.Black.copy(alpha = 0.85f))
                    .padding(horizontal = 18.dp, vertical = 10.dp)
            )
        }

        // Sous-titres visuels uniques haute lisibilité (strictement exclus de TalkBack via clearAndSetSemantics -> zéro double lecture !)
        if (currentSubtitleText.isNotEmpty() && selectedSubKey != "off") {
            val bgOp = appState.subtitleBgOpacity.coerceIn(0f, 1f)
            val txtOp = appState.subtitleTextOpacity.coerceIn(0.3f, 1f)
            Text(
                text = currentSubtitleText,
                color = Color.White.copy(alpha = txtOp),
                fontSize = ((if (appState.isTV) 28f else 18f) * appState.subtitleFontScale).sp,
                fontWeight = FontWeight.Bold,
                textAlign = TextAlign.Center,
                style = androidx.compose.ui.text.TextStyle(
                    shadow = androidx.compose.ui.graphics.Shadow(
                        color = Color.Black,
                        offset = androidx.compose.ui.geometry.Offset(0f, 2f),
                        blurRadius = 6f
                    )
                ),
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .clearAndSetSemantics { }
                    .padding(horizontal = 28.dp, vertical = if (showControls) 136.dp else 44.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(if (bgOp > 0.01f) Color.Black.copy(alpha = bgOp) else Color.Transparent)
                    .padding(horizontal = if (bgOp > 0.01f) 18.dp else 8.dp, vertical = if (bgOp > 0.01f) 8.dp else 3.dp)
            )
        }

        // BOUTON STRICTEMENT CLIQUABLE « PASSER L'INTRO / LE RÉCAP / L'OUTRO » (ZÉRO SAUT AUTO !)
        val currentSkip = activeSkipSegment
        if (currentSkip != null) {
            PirateFlixFocusButton(
                text = currentSkip.kind.buttonTitle,
                icon = Icons.Default.FastForward,
                primary = true,
                onClick = {
                    dismissedSkipIds = dismissedSkipIds + currentSkip.id
                    activeSkipSegment = null
                    val targetMs = (currentSkip.endSeconds * 1000.0).toLong().coerceAtMost((durationMs - 2000L).coerceAtLeast(0L))
                    exoPlayer.seekTo(targetMs)
                },
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(end = if (appState.isTV) 48.dp else 18.dp, bottom = if (showControls) 150.dp else 56.dp)
                    .focusRequester(skipBtnFocus)
            )
        }

        // HUD BOX TV OQEE / FREEBOX POP (PHOTO 3 — STRICTEMENT EXCLUSIF AU MODE TV, ZÉRO IMPACT FILMS/SÉRIES !)
        if (isLiveTv && showControls && !showTvEpgDrawer && !showSourcesModal && !showAudioSubModal) {
            val touchHud = { lastInteractionMs = System.currentTimeMillis() }
            val chEpg = appState.epgForChannel(currentTvChannel)
            val curP = chEpg?.current
            val chBadge = appState.oqeeBadgeForChannel(currentTvChannel)
            val chLogo = chBadge.logoUrl ?: request.preview.poster
            val isFav = currentTvChannel?.let { appState.isTvFavorite(it) } == true
            val isTimeshifted = tvTimeshiftBehindSec >= 5L
            val baseProgress = curP?.progressFraction() ?: 0.88f
            val dotProgress = if (isTimeshifted) (baseProgress - (tvTimeshiftBehindSec / 3600f).coerceAtMost(0.35f)).coerceIn(0.08f, 0.96f) else baseProgress.coerceIn(0.06f, 0.96f)

            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(
                            0.0f to Color.Black.copy(alpha = 0.70f),
                            0.28f to Color.Transparent,
                            0.55f to Color.Transparent,
                            1.0f to Color.Black.copy(alpha = 0.88f)
                        )
                    )
            ) {
                // HAUT GAUCHE : Logo rond blanc + Titre du programme + Sous-titre | HAUT DROITE : Heure (Photo 3)
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .fillMaxWidth()
                        .padding(horizontal = if (appState.isTV) 38.dp else 16.dp, vertical = if (appState.isTV) 28.dp else 16.dp)
                ) {
                    OqeeChannelCircleBadge(
                        logoUrl = chLogo,
                        channelName = activeTitle,
                        isLightBg = chBadge.isLightBg,
                        ringColor = Color(chBadge.ringColorHex),
                        sizeDp = if (appState.isTV) 56.dp else 44.dp
                    )
                    Spacer(Modifier.width(14.dp))
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(
                            curP?.title ?: activeTitle,
                            color = Color.White,
                            fontWeight = FontWeight.Bold,
                            fontSize = if (appState.isTV) 23.sp else 17.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                        val subLine = when {
                            !curP?.subTitle.isNullOrBlank() -> curP!!.subTitle
                            curP != null -> activeTitle
                            else -> currentTvChannel?.category?.ifBlank { "TV en direct" } ?: "TV en direct"
                        }
                        Text(
                            subLine,
                            color = Color.White.copy(alpha = 0.82f),
                            fontWeight = FontWeight.Medium,
                            fontSize = if (appState.isTV) 15.sp else 12.sp,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    Text(
                        tvClockLabel,
                        color = Color.White,
                        fontWeight = FontWeight.SemiBold,
                        fontSize = if (appState.isTV) 20.sp else 15.sp
                    )
                }

                // PANNEAU INFOS PROGRAMME (optionnel sur clic ℹ️ Infos)
                if (showTvProgramInfo) {
                    Column(
                        modifier = Modifier
                            .align(Alignment.CenterStart)
                            .padding(horizontal = if (appState.isTV) 42.dp else 16.dp)
                            .widthIn(max = 560.dp)
                            .clip(RoundedCornerShape(16.dp))
                            .background(Color(0xFF0E111B).copy(alpha = 0.90f))
                            .border(1.dp, Color.White.copy(alpha = 0.18f), RoundedCornerShape(16.dp))
                            .padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(6.dp)
                    ) {
                        Text(
                            curP?.let { "${it.title} • ${it.shortRangeLabel()}" } ?: activeTitle,
                            color = Color.White,
                            fontWeight = FontWeight.Black,
                            fontSize = 15.sp
                        )
                        if (!curP?.description.isNullOrBlank()) {
                            Text(curP!!.description, color = Color.White.copy(alpha = 0.84f), fontSize = 13.sp, maxLines = 4, overflow = TextOverflow.Ellipsis)
                        } else {
                            Text("Chaîne : $activeTitle • Diffusion en direct", color = Color.White.copy(alpha = 0.72f), fontSize = 13.sp)
                        }
                        chEpg?.next?.let { nxt ->
                            Text("À suivre (${nxt.startTimeLabel()}) : ${nxt.title}", color = Color(0xFF93C5FD), fontWeight = FontWeight.SemiBold, fontSize = 12.sp)
                        }
                    }
                }

                // BAS DE L'ÉCRAN STYLE OQEE (Photo 3) : Transport -> Timeline En direct -> Icônes centrées (Chaînes, Flux, Infos, Favori, Quitter)
                Column(
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .fillMaxWidth()
                        .padding(horizontal = if (appState.isTV) 38.dp else 14.dp, vertical = if (appState.isTV) 22.dp else 12.dp),
                    verticalArrangement = Arrangement.spacedBy(if (appState.isTV) 14.dp else 10.dp)
                ) {
                    // Ligne 1 : Reprendre du début | -10s  (⏸)  +10s | Revenir au direct
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween,
                        modifier = Modifier.fillMaxWidth()
                    ) {
                        OqeeHudTextButton(
                            text = if (appState.isTV) "Reprendre du début" else "Début",
                            leadingIcon = Icons.Default.Replay,
                            onFocused = touchHud,
                            onClick = { restartLiveFromStart() },
                            modifier = Modifier
                                .focusRequester(tvRestartBtnFocus)
                                .focusProperties {
                                    right = tvRewind10Focus
                                    down = tvGuideBtnFocus
                                }
                        )

                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 18.dp else 10.dp)
                        ) {
                            OqeeHudCircleIconButton(
                                icon = Icons.Default.Replay10,
                                contentDescription = "Reculer de 10 secondes",
                                sizeDp = if (appState.isTV) 42.dp else 36.dp,
                                filledWhite = false,
                                onFocused = touchHud,
                                onClick = { seekLiveTimeshift(-10_000L) },
                                modifier = Modifier
                                    .focusRequester(tvRewind10Focus)
                                    .focusProperties {
                                        left = tvRestartBtnFocus
                                        right = playFocus
                                        down = sourcesBtnFocus
                                    }
                            )
                            OqeeHudCircleIconButton(
                                icon = if (isPlaying) Icons.Default.Pause else Icons.Default.PlayArrow,
                                contentDescription = if (isPlaying) "Pause" else "Lecture",
                                sizeDp = if (appState.isTV) 56.dp else 48.dp,
                                filledWhite = true,
                                onFocused = touchHud,
                                onClick = {
                                    touchHud()
                                    if (exoPlayer.isPlaying) exoPlayer.pause() else exoPlayer.play()
                                },
                                modifier = Modifier
                                    .focusRequester(playFocus)
                                    .focusProperties {
                                        left = tvRewind10Focus
                                        right = tvForward10Focus
                                        down = sourcesBtnFocus
                                    }
                            )
                            OqeeHudCircleIconButton(
                                icon = Icons.Default.Forward10,
                                contentDescription = "Avancer de 10 secondes",
                                sizeDp = if (appState.isTV) 42.dp else 36.dp,
                                filledWhite = false,
                                onFocused = touchHud,
                                onClick = { seekLiveTimeshift(+10_000L) },
                                modifier = Modifier
                                    .focusRequester(tvForward10Focus)
                                    .focusProperties {
                                        left = playFocus
                                        right = tvLiveEdgeFocus
                                        down = tvInfoBtnFocus
                                    }
                            )
                        }

                        OqeeHudTextButton(
                            text = if (appState.isTV) "Revenir au direct" else "Direct",
                            trailingIcon = Icons.Default.Refresh,
                            onFocused = touchHud,
                            onClick = { returnToLiveEdge() },
                            modifier = Modifier
                                .focusRequester(tvLiveEdgeFocus)
                                .focusProperties {
                                    left = tvForward10Focus
                                    down = tvFavBtnFocus
                                }
                        )
                    }

                    // Ligne 2 : Barre de progression pleine largeur + Pastille rouge "En direct" au-dessus du curseur blanc + Horaires (Photo 3)
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.fillMaxWidth()) {
                        BoxWithConstraints(modifier = Modifier.fillMaxWidth().height(34.dp)) {
                            val totalW = maxWidth
                            val dotX = (totalW * dotProgress).coerceIn(18.dp, (totalW - 18.dp).coerceAtLeast(18.dp))
                            val badgeHalfW = if (isTimeshifted) 56.dp else 32.dp
                            val badgeX = (dotX - badgeHalfW).coerceIn(0.dp, (totalW - badgeHalfW * 2).coerceAtLeast(0.dp))

                            // Pastille "En direct" ou "Différé -MM:SS" flottant au-dessus du point blanc
                            Box(
                                modifier = Modifier
                                    .offset(x = badgeX, y = 0.dp)
                                    .clip(RoundedCornerShape(4.dp))
                                    .background(if (isTimeshifted) Color(0xFFD97706) else PirateFlixAccent)
                                    .padding(horizontal = 7.dp, vertical = 2.dp)
                            ) {
                                Text(
                                    if (isTimeshifted) "Différé -%02d:%02d".format(tvTimeshiftBehindSec / 60, tvTimeshiftBehindSec % 60)
                                    else "En direct",
                                    color = Color.White,
                                    fontSize = 10.sp,
                                    fontWeight = FontWeight.Bold
                                )
                            }

                            // Trait horizontal fin blanc/gris
                            Box(
                                modifier = Modifier
                                    .align(Alignment.BottomStart)
                                    .padding(bottom = 5.dp)
                                    .fillMaxWidth()
                                    .height(4.dp)
                                    .clip(RoundedCornerShape(999.dp))
                                    .background(Color.White.copy(alpha = 0.28f))
                            ) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxHeight()
                                        .fillMaxWidth(dotProgress)
                                        .background(Color.White)
                                )
                            }

                            // Point blanc curseur direct
                            Box(
                                modifier = Modifier
                                    .align(Alignment.BottomStart)
                                    .offset(x = (dotX - 6.dp).coerceAtLeast(0.dp), y = (-1).dp)
                                    .size(12.dp)
                                    .clip(CircleShape)
                                    .background(Color.White)
                            )
                        }

                        // Horaires gauche / droite + Rangée d'icônes centrée (Chaînes, Flux TOUJOURS visible, Infos, Favori, Quitter)
                        Box(modifier = Modifier.fillMaxWidth()) {
                            Text(
                                curP?.startTimeLabel() ?: "Direct",
                                color = Color.White,
                                fontWeight = FontWeight.Bold,
                                fontSize = if (appState.isTV) 16.sp else 13.sp,
                                modifier = Modifier.align(Alignment.CenterStart)
                            )

                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 14.dp else 8.dp),
                                modifier = Modifier.align(Alignment.Center)
                            ) {
                                OqeeHudMiniAction(
                                    icon = Icons.Default.LiveTv,
                                    label = "Chaînes",
                                    active = false,
                                    onFocused = touchHud,
                                    onClick = { openTvDrawer() },
                                    modifier = Modifier
                                        .focusRequester(tvGuideBtnFocus)
                                        .focusProperties {
                                            up = tvRewind10Focus
                                            right = sourcesBtnFocus
                                        }
                                )
                                OqeeHudMiniAction(
                                    icon = Icons.Default.Tune,
                                    label = if (activeStreams.size > 1) "Flux (${activeStreams.size})" else "Flux",
                                    active = false,
                                    onFocused = touchHud,
                                    onClick = { touchHud(); showSourcesModal = true },
                                    modifier = Modifier
                                        .focusRequester(sourcesBtnFocus)
                                        .focusProperties {
                                            up = playFocus
                                            left = tvGuideBtnFocus
                                            right = tvInfoBtnFocus
                                        }
                                )
                                OqeeHudMiniAction(
                                    icon = Icons.Default.Info,
                                    label = "Infos",
                                    active = showTvProgramInfo,
                                    onFocused = touchHud,
                                    onClick = { touchHud(); showTvProgramInfo = !showTvProgramInfo },
                                    modifier = Modifier
                                        .focusRequester(tvInfoBtnFocus)
                                        .focusProperties {
                                            up = tvForward10Focus
                                            left = sourcesBtnFocus
                                            right = tvFavBtnFocus
                                        }
                                )
                                OqeeHudMiniAction(
                                    icon = if (isFav) Icons.Default.Star else Icons.Default.StarBorder,
                                    label = "Favori",
                                    active = isFav,
                                    activeColor = Color(0xFFEAB308),
                                    onFocused = touchHud,
                                    onClick = {
                                        touchHud()
                                        if (currentTvChannel != null) {
                                            appState.toggleTvFavorite(currentTvChannel)
                                            showToast(if (appState.isTvFavorite(currentTvChannel)) "⭐ Ajouté aux Favoris" else "Retiré des Favoris")
                                        }
                                    },
                                    modifier = Modifier
                                        .focusRequester(tvFavBtnFocus)
                                        .focusProperties {
                                            up = tvLiveEdgeFocus
                                            left = tvInfoBtnFocus
                                            right = backBtnFocus
                                        }
                                )
                                OqeeHudMiniAction(
                                    icon = Icons.Default.Close,
                                    label = "Quitter",
                                    active = false,
                                    onFocused = touchHud,
                                    onClick = { onExit() },
                                    modifier = Modifier
                                        .focusRequester(backBtnFocus)
                                        .focusProperties {
                                            up = tvLiveEdgeFocus
                                            left = tvFavBtnFocus
                                        }
                                )
                            }

                            Text(
                                curP?.endTimeLabel() ?: tvClockLabel,
                                color = Color.White,
                                fontWeight = FontWeight.Bold,
                                fontSize = if (appState.isTV) 16.sp else 13.sp,
                                modifier = Modifier.align(Alignment.CenterEnd)
                            )
                        }
                    }
                }
            }
        }

        // TIROIR GAUCHE CHAÎNES OQEE (PHOTO 1 : ↑/↓ chaînes + ← Favoris/Toutes) + BANDEAU BAS PROGRAMMES À VENIR (PHOTO 2 : →/← programmes)
        if (isLiveTv && showTvEpgDrawer) {
            val highlightedCh = tvDrawerChannels.getOrNull(tvDrawerHighlightedIdx)
            val highlightedEpg = appState.epgForChannel(highlightedCh)
            val highlightedUpcoming = remember(highlightedCh?.uniqueKey, highlightedEpg?.schedule?.size) {
                highlightedEpg?.upcomingPrograms() ?: emptyList()
            }
            val focusedProg = highlightedUpcoming.getOrNull(tvDrawerProgramIdx) ?: highlightedEpg?.current

            Box(modifier = Modifier.fillMaxSize()) {
                // Ancre de focus télécommande pour capter ↑ ↓ ← → OK Retour en continu
                Box(
                    modifier = Modifier
                        .size(1.dp)
                        .focusRequester(tvEpgDrawerFocus)
                        .focusable()
                )

                // Clic sur la vidéo à droite ferme le tiroir sur tactile
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .clickable {
                            showTvEpgDrawer = false
                            tvDrawerProgramStripOpen = false
                        }
                )

                // PANNEAU GAUCHE TRANSLUCIDE STYLE OQEE (Photo 1 & haut-gauche Photo 2)
                Column(
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .fillMaxWidth(if (appState.isTV) 0.44f else 0.88f)
                        .fillMaxHeight(if (tvDrawerProgramStripOpen) 0.68f else 1f)
                        .background(
                            Brush.horizontalGradient(
                                listOf(Color(0xFF141720).copy(alpha = 0.94f), Color(0xFF181C26).copy(alpha = 0.88f))
                            )
                        )
                        .clickable(enabled = false) {}
                        .padding(
                            start = if (appState.isTV) 26.dp else 14.dp,
                            end = if (appState.isTV) 22.dp else 12.dp,
                            top = if (appState.isTV) 22.dp else 14.dp,
                            bottom = if (tvDrawerProgramStripOpen) 8.dp else 18.dp
                        )
                ) {
                    // En-tête : Favoris  ←  [ Toutes les chaînes ] (exact Photo 1)
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        modifier = Modifier.fillMaxWidth().padding(bottom = 14.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(999.dp))
                                .background(if (tvDrawerTab == "favs") Color.White.copy(alpha = 0.22f) else Color.Transparent)
                                .clickable {
                                    if (appState.tvFavorites.isNotEmpty()) {
                                        tvDrawerTab = "favs"
                                        tvDrawerHighlightedIdx = 0
                                        tvDrawerProgramStripOpen = false
                                    } else {
                                        showToast("Aucun favori TV — ajoutez des chaînes avec ★")
                                    }
                                }
                                .padding(horizontal = 12.dp, vertical = 6.dp)
                        ) {
                            Text(
                                "Favoris",
                                color = if (tvDrawerTab == "favs") Color.White else Color.White.copy(alpha = 0.72f),
                                fontWeight = if (tvDrawerTab == "favs") FontWeight.Bold else FontWeight.SemiBold,
                                fontSize = if (appState.isTV) 15.sp else 13.sp
                            )
                        }

                        Text(
                            if (tvDrawerTab == "all") "←" else "→",
                            color = Color.White.copy(alpha = 0.85f),
                            fontWeight = FontWeight.Bold,
                            fontSize = 16.sp
                        )

                        Box(
                            modifier = Modifier
                                .clip(RoundedCornerShape(999.dp))
                                .background(if (tvDrawerTab == "all") Color.White.copy(alpha = 0.22f) else Color.Transparent)
                                .clickable {
                                    tvDrawerTab = "all"
                                    tvDrawerProgramStripOpen = false
                                    val frIdx = tvDrawerChannels.indexOfFirst { it.uniqueKey == currentTvChannel?.uniqueKey }
                                    tvDrawerHighlightedIdx = if (frIdx >= 0) frIdx else 0
                                }
                                .padding(horizontal = 14.dp, vertical = 6.dp)
                        ) {
                            Text(
                                "Toutes les chaînes",
                                color = if (tvDrawerTab == "all") Color.White else Color.White.copy(alpha = 0.72f),
                                fontWeight = if (tvDrawerTab == "all") FontWeight.Bold else FontWeight.SemiBold,
                                fontSize = if (appState.isTV) 15.sp else 13.sp
                            )
                        }

                        Spacer(Modifier.weight(1f))
                        if (!appState.isTV) {
                            IconButton(
                                onClick = { showTvEpgDrawer = false; tvDrawerProgramStripOpen = false },
                                modifier = Modifier.size(30.dp)
                            ) {
                                Icon(Icons.Default.Close, contentDescription = "Fermer", tint = Color.White)
                            }
                        }
                    }

                    // Liste verticale des chaînes en ordre ascendant vers le haut (001 en bas, 002 au-dessus, 003, 004... EXACT Photo 1 & 2 !)
                    LazyColumn(
                        state = tvDrawerListState,
                        reverseLayout = true,
                        modifier = Modifier.weight(1f).fillMaxWidth(),
                        verticalArrangement = Arrangement.spacedBy(2.dp)
                    ) {
                        itemsIndexed(tvDrawerChannels, key = { idx, ch -> "oqee_${tvDrawerTab}_${ch.uniqueKey}_$idx" }) { idx, ch ->
                            val isSelected = idx == tvDrawerHighlightedIdx
                            val chNum = if (ch.channelNumber > 0) ch.channelNumber else (idx + 1)
                            val chNumLabel = "%03d - %s".format(chNum, ch.name)
                            val itemEpg = appState.epgForChannel(ch)
                            val itemProg = itemEpg?.current
                            val itemBadge = appState.oqeeBadgeForChannel(ch)
                            val itemLogo = itemBadge.logoUrl

                            Column(
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(12.dp))
                                    .background(if (isSelected) Color.White.copy(alpha = 0.12f) else Color.Transparent)
                                    .clickable {
                                        if (isSelected && !appState.isTV) {
                                            showTvEpgDrawer = false
                                            tvDrawerProgramStripOpen = false
                                            if (ch.uniqueKey != currentTvChannel?.uniqueKey) appState.openTvChannel(ch)
                                        } else if (appState.isTV) {
                                            showTvEpgDrawer = false
                                            tvDrawerProgramStripOpen = false
                                            if (ch.uniqueKey != currentTvChannel?.uniqueKey) appState.openTvChannel(ch)
                                        } else {
                                            tvDrawerHighlightedIdx = idx
                                            tvDrawerProgramIdx = 0
                                        }
                                    }
                                    .padding(horizontal = 8.dp, vertical = 10.dp)
                            ) {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                                    modifier = Modifier.fillMaxWidth()
                                ) {
                                    // Logo circulaire officiel style OQEE / Freebox Pop (TF1 bleu, .2 rouge, .3 bleu ciel, .4 violet...)
                                    OqeeChannelCircleBadge(
                                        logoUrl = itemLogo,
                                        channelName = ch.name,
                                        isLightBg = itemBadge.isLightBg,
                                        ringColor = Color(itemBadge.ringColorHex),
                                        highlighted = isSelected,
                                        sizeDp = if (appState.isTV) 50.dp else 42.dp
                                    )

                                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                        Text(
                                            itemProg?.title ?: ch.name,
                                            color = Color.White,
                                            fontWeight = FontWeight.Bold,
                                            fontSize = if (appState.isTV) 17.sp else 14.sp,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                        Text(
                                            chNumLabel,
                                            color = Color.White.copy(alpha = 0.72f),
                                            fontWeight = FontWeight.Medium,
                                            fontSize = if (appState.isTV) 14.sp else 12.sp,
                                            maxLines = 1,
                                            overflow = TextOverflow.Ellipsis
                                        )
                                    }

                                    if (!appState.isTV && isSelected) {
                                        Box(
                                            modifier = Modifier
                                                .clip(RoundedCornerShape(999.dp))
                                                .background(PirateFlixAccent)
                                                .clickable {
                                                    showTvEpgDrawer = false
                                                    tvDrawerProgramStripOpen = false
                                                    if (ch.uniqueKey != currentTvChannel?.uniqueKey) appState.openTvChannel(ch)
                                                }
                                                .padding(horizontal = 10.dp, vertical = 5.dp)
                                        ) {
                                            Text("Voir", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 11.sp)
                                        }
                                    }
                                }

                                // Photo 1 : Vignette 16:9 du programme en cours sous la chaîne sélectionnée + flèche → pour déplier les programmes à venir !
                                if (isSelected && !tvDrawerProgramStripOpen) {
                                    Spacer(Modifier.height(10.dp))
                                    Row(
                                        verticalAlignment = Alignment.CenterVertically,
                                        modifier = Modifier.fillMaxWidth()
                                    ) {
                                        Spacer(Modifier.width(if (appState.isTV) 64.dp else 56.dp))
                                        OqeeProgramCard(
                                            program = itemProg,
                                            channel = ch,
                                            logoUrl = itemLogo,
                                            isCurrent = true,
                                            isFocused = true,
                                            cardWidth = if (appState.isTV) 210.dp else 175.dp,
                                            cardHeight = if (appState.isTV) 118.dp else 98.dp,
                                            onClick = {
                                                tvDrawerProgramStripOpen = true
                                                tvDrawerProgramIdx = 0
                                            }
                                        )
                                        Spacer(Modifier.weight(1f))
                                        Box(
                                            modifier = Modifier
                                                .size(36.dp)
                                                .clip(CircleShape)
                                                .background(Color.White.copy(alpha = 0.14f))
                                                .clickable {
                                                    tvDrawerProgramStripOpen = true
                                                    tvDrawerProgramIdx = 0
                                                },
                                            contentAlignment = Alignment.Center
                                        ) {
                                            Icon(
                                                Icons.Default.ArrowForward,
                                                contentDescription = "Programmes à venir",
                                                tint = Color.White,
                                                modifier = Modifier.size(20.dp)
                                            )
                                        }
                                    }
                                }

                                Spacer(Modifier.height(8.dp))
                                HorizontalDivider(color = Color.White.copy(alpha = 0.16f), thickness = 0.7.dp)
                            }
                        }
                    }
                }

                // PHOTO 2 : BANDEAU HORIZONTAL PLEINE LARGEUR EN BAS AVEC LES PROGRAMMES EN COURS & À VENIR (flèche droite → / gauche ←)
                if (tvDrawerProgramStripOpen && highlightedCh != null) {
                    val hLogo = appState.bestLogoForChannel(highlightedCh)
                    Column(
                        modifier = Modifier
                            .align(Alignment.BottomStart)
                            .fillMaxWidth()
                            .background(
                                Brush.verticalGradient(
                                    listOf(Color(0xFF10131C).copy(alpha = 0.86f), Color(0xFF0A0C12).copy(alpha = 0.97f))
                                )
                            )
                            .clickable(enabled = false) {}
                            .padding(horizontal = if (appState.isTV) 28.dp else 14.dp, vertical = if (appState.isTV) 16.dp else 12.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        // Ligne de détail du programme sélectionné dans le carrousel
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Text(
                                focusedProg?.let {
                                    val prefix = if (tvDrawerProgramIdx == 0) "EN COURS" else "À SUIVRE"
                                    "$prefix • ${it.shortRangeLabel()} • ${it.title}"
                                } ?: "${highlightedCh.name} • Programmes à venir",
                                color = Color.White,
                                fontWeight = FontWeight.Bold,
                                fontSize = if (appState.isTV) 15.sp else 13.sp,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                                modifier = Modifier.weight(1f)
                            )
                            if (!focusedProg?.subTitle.isNullOrBlank()) {
                                Text(
                                    focusedProg!!.subTitle,
                                    color = Color.White.copy(alpha = 0.7f),
                                    fontSize = 12.sp,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                            if (!appState.isTV) {
                                Box(
                                    modifier = Modifier
                                        .clip(RoundedCornerShape(999.dp))
                                        .background(Color.White.copy(alpha = 0.16f))
                                        .clickable { tvDrawerProgramStripOpen = false }
                                        .padding(horizontal = 10.dp, vertical = 4.dp)
                                ) {
                                    Text("← Chaînes", color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Bold)
                                }
                            }
                        }

                        // Carrousel horizontal des vignettes 16:9 (En cours + suivants) — EXACT Photo 2 !
                        LazyRow(
                            state = tvProgramRowState,
                            horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 14.dp else 10.dp),
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            if (highlightedUpcoming.isNotEmpty()) {
                                itemsIndexed(highlightedUpcoming, key = { i, p -> "prog_${highlightedCh.uniqueKey}_${p.startMs}_$i" }) { pIdx, prog ->
                                    OqeeProgramCard(
                                        program = prog,
                                        channel = highlightedCh,
                                        logoUrl = hLogo,
                                        isCurrent = pIdx == 0,
                                        isFocused = pIdx == tvDrawerProgramIdx,
                                        cardWidth = if (appState.isTV) 224.dp else 172.dp,
                                        cardHeight = if (appState.isTV) 126.dp else 98.dp,
                                        onClick = {
                                            if (pIdx == tvDrawerProgramIdx || pIdx == 0) {
                                                showTvEpgDrawer = false
                                                tvDrawerProgramStripOpen = false
                                                if (highlightedCh.uniqueKey != currentTvChannel?.uniqueKey) {
                                                    appState.openTvChannel(highlightedCh)
                                                }
                                            } else {
                                                tvDrawerProgramIdx = pIdx
                                            }
                                        }
                                    )
                                }
                            } else {
                                item {
                                    OqeeProgramCard(
                                        program = null,
                                        channel = highlightedCh,
                                        logoUrl = hLogo,
                                        isCurrent = true,
                                        isFocused = true,
                                        cardWidth = if (appState.isTV) 224.dp else 172.dp,
                                        cardHeight = if (appState.isTV) 126.dp else 98.dp,
                                        onClick = {
                                            showTvEpgDrawer = false
                                            tvDrawerProgramStripOpen = false
                                            if (highlightedCh.uniqueKey != currentTvChannel?.uniqueKey) {
                                                appState.openTvChannel(highlightedCh)
                                            }
                                        }
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }

        // HUD NETFLIX / APPLE TV : STRICTEMENT MASQUÉ quand une modale est ouverte OU en Mode Box TV (zéro vol de focus derrière !)
        if (!isLiveTv && showControls && !showAudioSubModal && !showSourcesModal && !showNextEpOverlay && !showEndSuggestions) {
            val hasTimeline = durationMs > 1000L
            val hasVoiceBtn = activeLangMode == PlaybackLanguageMode.VOSTFR
            val hasNextBtn = nextEpisode != null
            val hasSourcesBtn = activeStreams.size > 1
            val downFromCenter = if (hasTimeline) timelineFocus else langBtnFocus
            val upFromBottom = if (hasTimeline) timelineFocus else playFocus
            val touchHud = { lastInteractionMs = System.currentTimeMillis() }

            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.78f), Color.Transparent, Color.Black.copy(alpha = 0.88f))))
            ) {
                // Barre haute (Niveau 1)
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .fillMaxWidth()
                        .padding(horizontal = 24.dp, vertical = 18.dp)
                ) {
                    PirateFlixFocusIconButton(
                        icon = Icons.AutoMirrored.Filled.ArrowBack,
                        contentDescription = "Quitter le lecteur",
                        unfocusedBg = Color.Black.copy(alpha = 0.62f),
                        onClick = { persistProgressNow(); onExit() },
                        onFocused = touchHud,
                        modifier = Modifier
                            .focusRequester(backBtnFocus)
                            .focusProperties {
                                up = FocusRequester.Cancel
                                left = FocusRequester.Cancel
                                right = FocusRequester.Cancel
                                down = playFocus
                            }
                    )
                    Spacer(Modifier.width(12.dp))
                    Column(Modifier.weight(1f)) {
                        Text(activeTitle, color = Color.White, fontWeight = FontWeight.Bold, fontSize = if (appState.isTV) 20.sp else 16.sp, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        val voiceLabel = when (appState.subtitleReadMode) {
                            SubtitleReadMode.NEURAL -> "Voix HD FR"
                            SubtitleReadMode.TALKBACK -> "TalkBack FR"
                            SubtitleReadMode.TTS_FR -> "Synthèse FR"
                        }
                        val subInfo = buildString {
                            if (activeAdMode) append("Audiodescription FR (AD)")
                            else {
                                append(activeLangMode.shortLabel)
                                append(if (activeLangMode == PlaybackLanguageMode.VF) " • Français (ST coupés)" else " • VO + $voiceLabel")
                            }
                            if (isHeadphones) append(" • Casque optimisé")
                        }
                        Text(subInfo, color = Color.White.copy(alpha = 0.78f), fontSize = 13.sp)
                    }
                }

                // Contrôles centraux (Niveau 2 : -10s <-> Play/Pause <-> +10s)
                Row(
                    horizontalArrangement = Arrangement.spacedBy(28.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.align(Alignment.Center)
                ) {
                    PirateFlixFocusIconButton(
                        icon = Icons.Default.Replay10,
                        contentDescription = "Reculer de 10 secondes",
                        size = 58.dp,
                        iconSize = 28.dp,
                        unfocusedBg = Color.Black.copy(alpha = 0.62f),
                        onClick = {
                            touchHud()
                            val t = (exoPlayer.currentPosition - 10_000L).coerceAtLeast(0L)
                            exoPlayer.seekTo(t)
                            currentPosMs = t
                        },
                        onFocused = touchHud,
                        modifier = Modifier
                            .focusRequester(replayFocus)
                            .focusProperties {
                                up = backBtnFocus
                                down = downFromCenter
                                left = FocusRequester.Cancel
                                right = playFocus
                            }
                    )

                    PirateFlixFocusIconButton(
                        icon = if (isPlaying) Icons.Default.Pause else Icons.Default.PlayArrow,
                        contentDescription = if (isPlaying) "Pause" else "Lecture",
                        size = 78.dp,
                        iconSize = 40.dp,
                        activeColor = PirateFlixAccent,
                        onClick = {
                            touchHud()
                            if (exoPlayer.isPlaying) exoPlayer.pause() else exoPlayer.play()
                        },
                        onFocused = touchHud,
                        modifier = Modifier
                            .focusRequester(playFocus)
                            .focusProperties {
                                up = backBtnFocus
                                down = downFromCenter
                                left = replayFocus
                                right = forwardFocus
                            }
                    )

                    PirateFlixFocusIconButton(
                        icon = Icons.Default.Forward10,
                        contentDescription = "Avancer de 10 secondes",
                        size = 58.dp,
                        iconSize = 28.dp,
                        unfocusedBg = Color.Black.copy(alpha = 0.62f),
                        onClick = {
                            touchHud()
                            val maxPos = if (exoPlayer.duration > 1000L) exoPlayer.duration - 1000L else exoPlayer.currentPosition + 10_000L
                            val t = (exoPlayer.currentPosition + 10_000L).coerceAtMost(maxPos)
                            exoPlayer.seekTo(t)
                            currentPosMs = t
                        },
                        onFocused = touchHud,
                        modifier = Modifier
                            .focusRequester(forwardFocus)
                            .focusProperties {
                                up = backBtnFocus
                                down = downFromCenter
                                left = playFocus
                                right = FocusRequester.Cancel
                            }
                    )
                }

                // Barre basse : Niveau 3 (Timeline TV navigable à la télécommande) + Niveau 4 (Actions principales)
                Column(
                    modifier = Modifier
                        .align(Alignment.BottomStart)
                        .fillMaxWidth()
                        .padding(horizontal = 28.dp, vertical = 18.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    if (hasTimeline) {
                        val frac = (currentPosMs.toFloat() / durationMs.toFloat()).coerceIn(0f, 1f)
                        // Aperçu de scène précis à la seconde près (comme YouTube) au-dessus de la barre de lecture
                        if (appState.seekPreviewEnabled && seekPreviewMs >= 0L) {
                            val activeStreamRawUrl = activeStreams.getOrNull(currentIdx)?.url
                            val activeStreamDirectUrl = remember(activeStreamRawUrl, isTrailer) {
                                if (activeStreamRawUrl.isNullOrBlank()) null
                                else if (isTrailer) activeStreamRawUrl
                                else StremioClient.getCachedDirectUrl(activeStreamRawUrl)
                            }
                            PlayerSeekPreviewBar(
                                seekPreviewMs = seekPreviewMs,
                                durationMs = durationMs,
                                streamUrl = activeStreamDirectUrl,
                                isTrailer = isTrailer,
                                previewImgUrl = request.allEpisodes.firstOrNull { it.id == activeEpId }?.thumbnail
                                    ?: request.preview.background ?: request.preview.poster,
                                isTV = appState.isTV
                            )
                        }
                        if (appState.isTV) {
                            // Timeline TV navigable style Apple TV : Gauche/Droite = -10s/+10s (-30s/+30s en rafale), OK = Pause/Lecture, Bas = boutons d'action !
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(12.dp),
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .clip(RoundedCornerShape(12.dp))
                                    .background(if (isTimelineFocused) Color.White.copy(alpha = 0.16f) else Color.Transparent)
                                    .border(
                                        width = if (isTimelineFocused) 3.dp else 0.dp,
                                        color = if (isTimelineFocused) Color.White else Color.Transparent,
                                        shape = RoundedCornerShape(12.dp)
                                    )
                                    .padding(horizontal = 10.dp, vertical = 8.dp)
                                    .focusRequester(timelineFocus)
                                    .focusProperties {
                                        up = playFocus
                                        down = langBtnFocus
                                        left = FocusRequester.Cancel
                                        right = FocusRequester.Cancel
                                    }
                                    .onFocusChanged {
                                        val f = it.isFocused || it.hasFocus
                                        if (f && !isTimelineFocused) touchHud()
                                        isTimelineFocused = f
                                        if (!f) seekPreviewMs = -1L
                                    }
                                    .onPreviewKeyEvent { kev ->
                                        if (kev.nativeKeyEvent.action == KeyEvent.ACTION_DOWN) {
                                            val kc = kev.nativeKeyEvent.keyCode
                                            if (kc == KeyEvent.KEYCODE_DPAD_LEFT || kc == KeyEvent.KEYCODE_DPAD_RIGHT) {
                                                touchHud()
                                                val now = System.currentTimeMillis()
                                                timelineSeekBurst = if (now - lastTimelineSeekMs < 450L) (timelineSeekBurst + 1).coerceAtMost(10) else 0
                                                lastTimelineSeekMs = now
                                                val stepMs = if (timelineSeekBurst >= 4) 30_000L else 10_000L
                                                val delta = if (kc == KeyEvent.KEYCODE_DPAD_LEFT) -stepMs else stepMs
                                                val target = (exoPlayer.currentPosition + delta).coerceIn(0L, (durationMs - 1000L).coerceAtLeast(0L))
                                                exoPlayer.seekTo(target)
                                                currentPosMs = target
                                                if (appState.seekPreviewEnabled) {
                                                    seekPreviewMs = target
                                                    seekPreviewHideJob?.cancel()
                                                    seekPreviewHideJob = scope.launch {
                                                        delay(1400L)
                                                        seekPreviewMs = -1L
                                                    }
                                                }
                                                showToast("${if (delta > 0) "+" else ""}${delta / 1000}s • ${formatMs(target)}")
                                                return@onPreviewKeyEvent true
                                            }
                                            if (kc == KeyEvent.KEYCODE_DPAD_CENTER || kc == KeyEvent.KEYCODE_ENTER) {
                                                touchHud()
                                                if (exoPlayer.isPlaying) exoPlayer.pause() else exoPlayer.play()
                                                return@onPreviewKeyEvent true
                                            }
                                        }
                                        false
                                    }
                                    .focusable()
                            ) {
                                Text(
                                    formatMs(currentPosMs),
                                    color = if (isTimelineFocused) Color.White else Color.White.copy(alpha = 0.9f),
                                    fontWeight = if (isTimelineFocused) FontWeight.Black else FontWeight.SemiBold,
                                    fontSize = 13.sp
                                )
                                Box(
                                    modifier = Modifier
                                        .weight(1f)
                                        .height(if (isTimelineFocused) 10.dp else 6.dp)
                                        .clip(RoundedCornerShape(999.dp))
                                        .background(Color.White.copy(alpha = 0.28f))
                                ) {
                                    Box(
                                        modifier = Modifier
                                            .fillMaxHeight()
                                            .fillMaxWidth(frac)
                                            .background(if (isTimelineFocused) Color.White else PirateFlixAccent)
                                    )
                                }
                                Text(
                                    formatMs(durationMs),
                                    color = Color.White.copy(alpha = 0.85f),
                                    fontSize = 13.sp
                                )
                            }
                        } else {
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                Text(formatMs(currentPosMs), color = Color.White, fontSize = 12.sp)
                                Slider(
                                    value = currentPosMs.toFloat().coerceIn(0f, durationMs.toFloat()),
                                    onValueChange = {
                                        touchHud()
                                        val t = it.toLong()
                                        exoPlayer.seekTo(t)
                                        currentPosMs = t
                                        if (appState.seekPreviewEnabled) seekPreviewMs = t
                                    },
                                    onValueChangeFinished = {
                                        seekPreviewMs = -1L
                                    },
                                    valueRange = 0f..durationMs.toFloat(),
                                    colors = SliderDefaults.colors(thumbColor = PirateFlixAccent, activeTrackColor = PirateFlixAccent),
                                    modifier = Modifier.weight(1f)
                                )
                                Text(formatMs(durationMs), color = Color.White, fontSize = 12.sp)
                            }
                        }
                    }

                    // Niveau 4 : Barre d'actions compacte avec liaisons D-Pad 100 % explicites (zéro saut aléatoire !)
                    val rightOfAd = if (hasVoiceBtn) voiceBtnFocus else avBtnFocus
                    val leftOfAv = if (hasVoiceBtn) voiceBtnFocus else adBtnFocus
                    val rightOfAv = when {
                        hasNextBtn -> nextBtnFocus
                        hasSourcesBtn -> sourcesBtnFocus
                        else -> FocusRequester.Cancel
                    }
                    val leftOfSources = if (hasNextBtn) nextBtnFocus else avBtnFocus

                    Row(
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .fillMaxWidth()
                            .padding(vertical = 2.dp)
                    ) {
                        val voBtnLabel = if (request.preview.originalLanguage.equals("ar", ignoreCase = true)) "VO Arabe" else "VOSTFR"
                        PirateFlixFocusButton(
                            text = if (activeLangMode == PlaybackLanguageMode.VF) "VF → $voBtnLabel" else "$voBtnLabel → VF",
                            primary = true,
                            fontSize = 13.sp,
                            horizontalPadding = 15.dp,
                            verticalPadding = 10.dp,
                            onFocused = touchHud,
                            onClick = {
                                touchHud()
                                val next = if (activeLangMode == PlaybackLanguageMode.VF) PlaybackLanguageMode.VOSTFR else PlaybackLanguageMode.VF
                                if (activeAdMode) {
                                    activeAdMode = false
                                    pendingAdAudioIndex = null
                                    appState.setPreferredAudioDesc(request.preview, false, request.canonicalContentId)
                                }
                                appState.setPreferredLanguageMode(request.preview, next, request.canonicalContentId)
                                applyLanguageMode(next, announceToast = true, allowStreamFallback = true)
                            },
                            modifier = Modifier
                                .focusRequester(langBtnFocus)
                                .focusProperties {
                                    up = upFromBottom
                                    down = FocusRequester.Cancel
                                    left = FocusRequester.Cancel
                                    right = adBtnFocus
                                }
                        )

                        PirateFlixFocusPill(
                            text = if (isSearchingAd) "AD : …" else if (activeAdMode) "AD : ON" else "AD : OFF",
                            icon = Icons.Default.Hearing,
                            selected = activeAdMode,
                            accentColor = Color(0xFF2563EB),
                            fontSize = 13.sp,
                            horizontalPadding = 14.dp,
                            verticalPadding = 10.dp,
                            onFocused = touchHud,
                            onClick = {
                                touchHud()
                                toggleAudioDescriptionMode()
                            },
                            modifier = Modifier
                                .focusRequester(adBtnFocus)
                                .focusProperties {
                                    up = upFromBottom
                                    down = FocusRequester.Cancel
                                    left = langBtnFocus
                                    right = rightOfAd
                                }
                        )

                        if (hasVoiceBtn) {
                            PirateFlixFocusPill(
                                text = if (isVoiceReadingOn) "Voix ST : ON" else "Voix ST : OFF",
                                icon = if (isVoiceReadingOn) Icons.Default.RecordVoiceOver else Icons.Default.VoiceOverOff,
                                selected = isVoiceReadingOn,
                                accentColor = Color(0xFF9333EA),
                                fontSize = 13.sp,
                                horizontalPadding = 14.dp,
                                verticalPadding = 10.dp,
                                onFocused = touchHud,
                                onClick = {
                                    touchHud()
                                    isVoiceReadingOn = !isVoiceReadingOn
                                    subEngine.isReadingEnabled = isVoiceReadingOn
                                    if (isVoiceReadingOn) subEngine.resetSpokenTracking() else subEngine.stopSpeaking()
                                    appState.autoReadSubtitles = isVoiceReadingOn
                                    appState.saveSettings()
                                    showToast(if (isVoiceReadingOn) "Voix ST activée" else "Voix ST coupée")
                                },
                                modifier = Modifier
                                    .focusRequester(voiceBtnFocus)
                                    .focusProperties {
                                        up = upFromBottom
                                        down = FocusRequester.Cancel
                                        left = adBtnFocus
                                        right = avBtnFocus
                                    }
                            )
                        }

                        PirateFlixFocusButton(
                            text = "Audio & ST",
                            icon = Icons.Default.Subtitles,
                            fontSize = 13.sp,
                            horizontalPadding = 14.dp,
                            verticalPadding = 10.dp,
                            onFocused = touchHud,
                            onClick = {
                                touchHud()
                                audioSubFallbackNotice = null
                                avModalTab = 0
                                showAudioSubModal = true
                            },
                            modifier = Modifier
                                .focusRequester(avBtnFocus)
                                .focusProperties {
                                    up = upFromBottom
                                    down = FocusRequester.Cancel
                                    left = leftOfAv
                                    right = rightOfAv
                                }
                        )

                        if (hasNextBtn) {
                            PirateFlixFocusButton(
                                text = "Suivant",
                                icon = Icons.Default.SkipNext,
                                fontSize = 13.sp,
                                horizontalPadding = 14.dp,
                                verticalPadding = 10.dp,
                                onFocused = touchHud,
                                onClick = { loadNextEpisodeNow(nextEpisode!!) },
                                modifier = Modifier
                                    .focusRequester(nextBtnFocus)
                                    .focusProperties {
                                        up = upFromBottom
                                        down = FocusRequester.Cancel
                                        left = avBtnFocus
                                        right = if (hasSourcesBtn) sourcesBtnFocus else FocusRequester.Cancel
                                    }
                            )
                        }

                        if (hasSourcesBtn) {
                            PirateFlixFocusButton(
                                text = "Sources (${activeStreams.size})",
                                icon = Icons.Default.Tune,
                                fontSize = 13.sp,
                                horizontalPadding = 14.dp,
                                verticalPadding = 10.dp,
                                onFocused = touchHud,
                                onClick = { touchHud(); showSourcesModal = true },
                                modifier = Modifier
                                    .focusRequester(sourcesBtnFocus)
                                    .focusProperties {
                                        up = upFromBottom
                                        down = FocusRequester.Cancel
                                        left = leftOfSources
                                        right = wpBtnFocus
                                    }
                            )
                        }

                        if (!isLiveTv && !request.isTrailer) {
                            val wpOn = com.pirateflix.app.data.WatchPartyManager.isActive
                            val wpCount = com.pirateflix.app.data.WatchPartyManager.members.size.coerceAtLeast(1)
                            PirateFlixFocusButton(
                                text = if (wpOn) "Party ($wpCount)" else "Party",
                                icon = Icons.Default.Groups,
                                primary = wpOn,
                                fontSize = 13.sp,
                                horizontalPadding = 14.dp,
                                verticalPadding = 10.dp,
                                onFocused = touchHud,
                                onClick = {
                                    touchHud()
                                    if (!wpOn) {
                                        val myNm = appState.activeProfile?.name?.takeIf { it.isNotBlank() } ?: "Ami"
                                        com.pirateflix.app.data.WatchPartyManager.createRoom(
                                            com.pirateflix.app.data.WatchPartyMedia(
                                                id = (request.canonicalContentId ?: request.preview.id).substringBefore(":"),
                                                type = request.preview.type,
                                                name = request.preview.name,
                                                poster = request.preview.poster,
                                                episodeId = activeEpId
                                            ),
                                            myNm
                                        )
                                    }
                                    showWatchPartyModal = true
                                },
                                modifier = Modifier
                                    .focusRequester(wpBtnFocus)
                                    .focusProperties {
                                        up = upFromBottom
                                        down = FocusRequester.Cancel
                                        left = if (hasSourcesBtn) sourcesBtnFocus else leftOfSources
                                        right = FocusRequester.Cancel
                                    }
                            )
                        }
                    }
                }
            }
        }

        // Synchronisation Watch Party bidirectionnelle ExoPlayer + Heartbeat 10s + Réactions flottantes
        val wpRemote = com.pirateflix.app.data.WatchPartyManager.remoteControl
        LaunchedEffect(wpRemote?.nonce) {
            val rc = wpRemote ?: return@LaunchedEffect
            if (isLiveTv || request.isTrailer || !com.pirateflix.app.data.WatchPartyManager.isActive) return@LaunchedEffect
            val curSec = (exoPlayer.currentPosition / 1000.0).coerceAtLeast(0.0)
            val threshold = if (rc.forceSeek) 0.9 else 2.1
            com.pirateflix.app.data.WatchPartyManager.suppressLocalUntilMs = System.currentTimeMillis() + 1800L
            if (kotlin.math.abs(curSec - rc.positionSec) > threshold) {
                exoPlayer.seekTo((rc.positionSec * 1000.0).toLong().coerceAtLeast(0L))
            }
            if (rc.playing && !exoPlayer.isPlaying) exoPlayer.play()
            else if (!rc.playing && exoPlayer.isPlaying) exoPlayer.pause()
        }
        val wpToast = com.pirateflix.app.data.WatchPartyManager.lastToast
        LaunchedEffect(wpToast?.first) {
            val msg = wpToast?.second ?: return@LaunchedEffect
            showToast(msg)
        }
        val wpReact = com.pirateflix.app.data.WatchPartyManager.floatingReaction
        LaunchedEffect(wpReact?.nonce) {
            val r = wpReact ?: return@LaunchedEffect
            wpFloatingReactText = "${r.emoji} ${r.author}".trim()
            kotlinx.coroutines.delay(2600)
            wpFloatingReactText = null
        }
        LaunchedEffect(com.pirateflix.app.data.WatchPartyManager.roomCode, activeEpId) {
            if (isLiveTv || request.isTrailer || !com.pirateflix.app.data.WatchPartyManager.isActive) return@LaunchedEffect
            val m = com.pirateflix.app.data.WatchPartyMedia(
                id = (request.canonicalContentId ?: request.preview.id).substringBefore(":"),
                type = request.preview.type,
                name = request.preview.name,
                poster = request.preview.poster,
                episodeId = activeEpId
            )
            while (com.pirateflix.app.data.WatchPartyManager.isActive) {
                val pSec = (exoPlayer.currentPosition / 1000.0).coerceAtLeast(0.0)
                val playingNow = exoPlayer.isPlaying
                com.pirateflix.app.data.WatchPartyManager.lastKnownHostPosSec = pSec
                com.pirateflix.app.data.WatchPartyManager.lastKnownHostPlaying = playingNow
                com.pirateflix.app.data.WatchPartyManager.sendStateHeartbeat(m, pSec, playingNow)
                kotlinx.coroutines.delay(10_000L)
            }
        }
        if (!isLiveTv && !request.isTrailer && com.pirateflix.app.data.WatchPartyManager.isActive) {
            val wpCode = com.pirateflix.app.data.WatchPartyManager.roomCode
            val wpCnt = com.pirateflix.app.data.WatchPartyManager.members.size.coerceAtLeast(1)
            Box(
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(top = 14.dp, end = 16.dp)
                    .clip(RoundedCornerShape(999.dp))
                    .background(Color(0xD208101C))
                    .border(1.dp, PirateFlixAccent.copy(alpha = 0.75f), RoundedCornerShape(999.dp))
                    .clickable { showWatchPartyModal = true }
                    .padding(horizontal = 12.dp, vertical = 6.dp)
            ) {
                Text("👥 $wpCode • $wpCnt", color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.ExtraBold)
            }
        }
        wpFloatingReactText?.let { rTxt ->
            Box(
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(end = 24.dp, bottom = 96.dp)
                    .clip(RoundedCornerShape(999.dp))
                    .background(Color(0xDC080E18))
                    .border(1.dp, Color.White.copy(alpha = 0.25f), RoundedCornerShape(999.dp))
                    .padding(horizontal = 14.dp, vertical = 7.dp)
            ) {
                Text(rTxt, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold)
            }
        }
        if (showWatchPartyModal) {
            WatchPartyDialog(
                appState = appState,
                contextMedia = com.pirateflix.app.data.WatchPartyMedia(
                    id = (request.canonicalContentId ?: request.preview.id).substringBefore(":"),
                    type = request.preview.type,
                    name = request.preview.name,
                    poster = request.preview.poster,
                    episodeId = activeEpId
                ),
                isCurrentlyPlaying = true,
                onDismiss = { showWatchPartyModal = false }
            )
        }

        // ÉCRAN / CARTE « ÉPISODE SUIVANT » (traduit 100 % en français + arrière-plan raccord avec la série à la fin !)
        if (showNextEpOverlay && nextEpisode != null) {
            PlayerNextEpisodeOverlay(
                appState = appState,
                request = request,
                activeEpId = activeEpId,
                nextEpisode = nextEpisode,
                isEpisodeEndedFullScreen = isEpisodeEndedFullScreen,
                shouldAutoAdvanceNext = shouldAutoAdvanceNext,
                nextEpFocus = nextEpFocus,
                onPlayNext = { ep -> loadNextEpisodeNow(ep) },
                onGoHome = { ep ->
                    hasQueuedNextEpisode = true
                    val curEp = request.allEpisodes.firstOrNull { it.id == activeEpId }
                    if (curEp != null) {
                        appState.markEpisodeWatched(request.preview, curEp, request.allEpisodes, request.canonicalContentId)
                    } else {
                        appState.queueNextEpisodeInContinueWatching(request.preview, ep, request.canonicalContentId)
                    }
                    appState.returnToHome()
                },
                onWatchCredits = { dismissedEndCard = true; showNextEpOverlay = false }
            )
        }

        // ÉCRAN FIN DE FILM / FIN DE SÉRIE : ARRIÈRE-PLAN RACCORD + « À REGARDER ENSUITE » + J'AIME / J'AIME PAS + RETOUR ACCUEIL
        if (showEndSuggestions) {
            PlayerEndSuggestionsOverlay(
                appState = appState,
                request = request,
                endSuggestions = endSuggestions,
                endSuggestionsFocus = endSuggestionsFocus,
                onWatchCredits = { dismissedEndCard = true; showEndSuggestions = false },
                onGoHome = { persistProgressNow(); appState.returnToHome() },
                onOpenSuggestion = { sug ->
                    persistProgressNow()
                    appState.activePlayback = null
                    appState.openDetail(sug)
                }
            )
        }

        // Modale style Apple TV / Web App : Audio, Sous-titres & Voix HD en 3 onglets ultra-clairs à la télécommande TV !
        if (showAudioSubModal) {
            val _rev = tracksRevision
            val curTracks = exoPlayer.currentTracks
            val audioGroups = curTracks.groups.filter { it.type == C.TRACK_TYPE_AUDIO }
            val textGroups = curTracks.groups.filter { it.type == C.TRACK_TYPE_TEXT }
            val adDetectRe = Regex("(?i)(?:\\b(?:ad|audiodescription|audio[\\s._-]*description|descriptive|dvs|malvoyant)\\b|\\[\\s*ad\\s*\\])")
            val audioEntries = audioGroups.flatMapIndexed { gi, g ->
                (0 until g.length).map { i ->
                    val f = g.getTrackFormat(i)
                    val baseLbl = friendlyLangLabel(f.language, f.label, i)
                    val isAdTr = ((f.roleFlags and C.ROLE_FLAG_DESCRIBES_VIDEO) != 0) || adDetectRe.containsMatchIn(f.label ?: "")
                    val adTag = if (isAdTr && !baseLbl.contains("AD", ignoreCase = true) && !baseLbl.contains("desc", ignoreCase = true)) " — Audiodescription (AD)" else ""
                    val ch = if (f.channelCount > 0) " • ${f.channelCount}.0" else ""
                    Triple("$gi:$i", "$baseLbl$adTag$ch", gi to i)
                }
            }
            val embSubEntries = textGroups.flatMapIndexed { gi, g ->
                (0 until g.length).map { i ->
                    val f = g.getTrackFormat(i)
                    val lbl = friendlyLangLabel(f.language, f.label, i)
                    Triple("emb:$gi:$i", lbl, gi to i)
                }
            }
            val frExtSubs = activeSubtitles.filter { it.isFrench }.take(6)

            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(Color.Black.copy(alpha = 0.90f))
                    .padding(if (appState.isTV) 32.dp else 14.dp),
                contentAlignment = Alignment.Center
            ) {
                Column(
                    modifier = Modifier
                        .widthIn(max = 820.dp)
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(20.dp))
                        .background(Color(0xFF14141F))
                        .border(1.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(20.dp))
                        .padding(20.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp)
                ) {
                    // En-tête + onglets 100 % D-Pad
                    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        PirateFlixFocusPill(
                            text = "Audio & AD",
                            icon = Icons.Default.VolumeUp,
                            selected = avModalTab == 0,
                            onClick = { avModalTab = 0 },
                            fontSize = 13.sp,
                            horizontalPadding = 14.dp,
                            verticalPadding = 9.dp,
                            modifier = Modifier.focusRequester(audioSubModalFocus)
                        )
                        PirateFlixFocusPill(
                            text = "Sous-titres",
                            icon = Icons.Default.Subtitles,
                            selected = avModalTab == 1,
                            onClick = { avModalTab = 1 },
                            fontSize = 13.sp,
                            horizontalPadding = 14.dp,
                            verticalPadding = 9.dp
                        )
                        PirateFlixFocusPill(
                            text = "Voix HD & Vitesse",
                            icon = Icons.Default.RecordVoiceOver,
                            selected = avModalTab == 2,
                            accentColor = Color(0xFF9333EA),
                            onClick = { avModalTab = 2 },
                            fontSize = 13.sp,
                            horizontalPadding = 14.dp,
                            verticalPadding = 9.dp
                        )
                        Spacer(Modifier.weight(1f))
                        if (activeStreams.size > 1) {
                            PirateFlixFocusButton(
                                text = "Sources",
                                fontSize = 12.sp,
                                horizontalPadding = 12.dp,
                                verticalPadding = 8.dp,
                                onClick = { showAudioSubModal = false; showSourcesModal = true }
                            )
                        }
                        PirateFlixFocusButton(
                            text = "Fermer",
                            fontSize = 12.sp,
                            horizontalPadding = 14.dp,
                            verticalPadding = 8.dp,
                            onClick = {
                                showAudioSubModal = false
                                audioSubFallbackNotice = null
                                hudInitialFocusTarget = "av"
                                showControls = true
                            }
                        )
                    }

                    audioSubFallbackNotice?.let { notice ->
                        Text(
                            notice,
                            color = Color(0xFFFBBF24),
                            fontSize = 13.sp,
                            modifier = Modifier
                                .fillMaxWidth()
                                .clip(RoundedCornerShape(10.dp))
                                .background(Color(0xFF2B2110))
                                .padding(10.dp)
                        )
                    }

                    when (avModalTab) {
                        0 -> {
                            // ONGLET 1 : AUDIO & AUDIODESCRIPTION
                            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                                PirateFlixFocusPill(
                                    text = "Auto VOSTFR (VO + ST FR)",
                                    selected = activeLangMode == PlaybackLanguageMode.VOSTFR && !activeAdMode,
                                    onClick = {
                                        if (activeAdMode) {
                                            activeAdMode = false
                                            appState.setPreferredAudioDesc(request.preview, false, request.canonicalContentId)
                                        }
                                        appState.setPreferredLanguageMode(request.preview, PlaybackLanguageMode.VOSTFR, request.canonicalContentId)
                                        showAudioSubModal = false
                                        audioSubFallbackNotice = null
                                        applyLanguageMode(PlaybackLanguageMode.VOSTFR, announceToast = true, allowStreamFallback = true)
                                    },
                                    fontSize = 13.sp
                                )
                                PirateFlixFocusPill(
                                    text = "Auto VF (Français)",
                                    selected = activeLangMode == PlaybackLanguageMode.VF && !activeAdMode,
                                    onClick = {
                                        if (activeAdMode) {
                                            activeAdMode = false
                                            appState.setPreferredAudioDesc(request.preview, false, request.canonicalContentId)
                                        }
                                        appState.setPreferredLanguageMode(request.preview, PlaybackLanguageMode.VF, request.canonicalContentId)
                                        showAudioSubModal = false
                                        audioSubFallbackNotice = null
                                        applyLanguageMode(PlaybackLanguageMode.VF, announceToast = true, allowStreamFallback = true)
                                    },
                                    fontSize = 13.sp
                                )
                                PirateFlixFocusPill(
                                    text = if (isSearchingAd) "AD : Recherche…" else if (activeAdMode) "AD FR : ON" else "AD FR : OFF",
                                    icon = Icons.Default.Hearing,
                                    selected = activeAdMode,
                                    accentColor = Color(0xFF2563EB),
                                    onClick = {
                                        showAudioSubModal = false
                                        toggleAudioDescriptionMode()
                                    },
                                    fontSize = 13.sp
                                )
                            }

                            Text("PISTES AUDIO DU FLUX (${audioEntries.size})", color = PirateFlixAccent, fontSize = 12.sp, fontWeight = FontWeight.Black, letterSpacing = 1.sp)
                            LazyColumn(
                                modifier = Modifier.fillMaxWidth().heightIn(max = 280.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                if (audioEntries.isEmpty()) {
                                    item { Text("Aucune piste audio détectée", color = Color.White.copy(alpha = 0.6f), fontSize = 13.sp) }
                                }
                                itemsIndexed(audioEntries) { _, entry ->
                                    val isSel = selectedAudioKey == entry.first
                                    PirateFlixFocusRow(
                                        selected = isSel,
                                        unfocusedBg = Color(0xFF1E1E2B),
                                        selectedBg = Color(0xFF2B141A),
                                        onClick = {
                                            selectManualAudioTrack(entry.third.first, entry.third.second, entry.second)
                                            showAudioSubModal = false
                                            audioSubFallbackNotice = null
                                            hudInitialFocusTarget = "av"
                                        },
                                        modifier = Modifier.fillMaxWidth()
                                    ) { isFocused ->
                                        Text(
                                            (if (isSel) "✓ " else "") + entry.second,
                                            color = when { isFocused -> Color.Black; isSel -> PirateFlixAccent; else -> Color.White },
                                            fontWeight = if (isFocused || isSel) FontWeight.Bold else FontWeight.Normal,
                                            fontSize = 14.sp
                                        )
                                    }
                                }
                            }
                        }

                        1 -> {
                            // ONGLET 2 : SOUS-TITRES + SYNCHRO + TAILLE + OPACITÉ + FOND
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                modifier = Modifier.horizontalScroll(rememberScrollState())
                            ) {
                                Text("Décalage : %+.1fs".format(subOffsetSec), color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                                listOf(-1.0f, -0.5f, 0f, 0.5f, 1.0f).forEach { d ->
                                    PirateFlixFocusPill(
                                        text = if (d == 0f) "0s" else "%+.1fs".format(d),
                                        fontSize = 12.sp,
                                        horizontalPadding = 10.dp,
                                        verticalPadding = 6.dp,
                                        onClick = {
                                            subOffsetSec = if (d == 0f) 0f else (subOffsetSec + d)
                                            subEngine.offsetMs = (subOffsetSec * 1000f).toLong()
                                        }
                                    )
                                }
                                Spacer(Modifier.width(6.dp))
                                Text("Taille :", color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                                listOf(0.85f to "Petit", 1.0f to "Std", 1.15f to "Grand", 1.35f to "XL").forEach { (sc, lbl) ->
                                    PirateFlixFocusPill(
                                        text = lbl,
                                        selected = kotlin.math.abs(appState.subtitleFontScale - sc) < 0.05f,
                                        fontSize = 12.sp,
                                        horizontalPadding = 9.dp,
                                        verticalPadding = 6.dp,
                                        onClick = { appState.subtitleFontScale = sc; appState.saveSettings() }
                                    )
                                }
                            }
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                modifier = Modifier.horizontalScroll(rememberScrollState())
                            ) {
                                Text("Opacité :", color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                                listOf(1.0f to "100%", 0.85f to "85%", 0.70f to "70%", 0.55f to "55%").forEach { (op, lbl) ->
                                    PirateFlixFocusPill(
                                        text = lbl,
                                        selected = kotlin.math.abs(appState.subtitleTextOpacity - op) < 0.05f,
                                        fontSize = 12.sp,
                                        horizontalPadding = 9.dp,
                                        verticalPadding = 6.dp,
                                        onClick = { appState.subtitleTextOpacity = op; appState.saveSettings() }
                                    )
                                }
                                Spacer(Modifier.width(6.dp))
                                Text("Fond :", color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                                listOf(0f to "0%", 0.25f to "25%", 0.5f to "50%", 0.75f to "75%").forEach { (op, lbl) ->
                                    PirateFlixFocusPill(
                                        text = lbl,
                                        selected = kotlin.math.abs(appState.subtitleBgOpacity - op) < 0.05f,
                                        fontSize = 12.sp,
                                        horizontalPadding = 9.dp,
                                        verticalPadding = 6.dp,
                                        onClick = { appState.subtitleBgOpacity = op; appState.saveSettings() }
                                    )
                                }
                            }

                            LazyColumn(
                                modifier = Modifier.fillMaxWidth().heightIn(max = 280.dp),
                                verticalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                item {
                                    val isOff = selectedSubKey == "off"
                                    PirateFlixFocusRow(
                                        selected = isOff,
                                        unfocusedBg = Color(0xFF1E1E2B),
                                        selectedBg = Color(0xFF2B141A),
                                        onClick = {
                                            selectManualSubtitleOff()
                                            showAudioSubModal = false
                                            hudInitialFocusTarget = "av"
                                        },
                                        modifier = Modifier.fillMaxWidth()
                                    ) { isFocused ->
                                        Text(
                                            (if (isOff) "✓ " else "") + "Désactivés",
                                            color = when { isFocused -> Color.Black; isOff -> PirateFlixAccent; else -> Color.White },
                                            fontWeight = if (isFocused || isOff) FontWeight.Bold else FontWeight.Normal,
                                            fontSize = 14.sp
                                        )
                                    }
                                }
                                itemsIndexed(embSubEntries) { _, entry ->
                                    val isSel = selectedSubKey == entry.first
                                    PirateFlixFocusRow(
                                        selected = isSel,
                                        unfocusedBg = Color(0xFF1E1E2B),
                                        selectedBg = Color(0xFF2B141A),
                                        onClick = {
                                            selectManualEmbeddedSubtitle(entry.third.first, entry.third.second, entry.second)
                                            showAudioSubModal = false
                                            hudInitialFocusTarget = "av"
                                        },
                                        modifier = Modifier.fillMaxWidth()
                                    ) { isFocused ->
                                        Text(
                                            (if (isSel) "✓ " else "") + "${entry.second} (intégré)",
                                            color = when { isFocused -> Color.Black; isSel -> PirateFlixAccent; else -> Color.White },
                                            fontWeight = if (isFocused || isSel) FontWeight.Bold else FontWeight.Normal,
                                            fontSize = 14.sp
                                        )
                                    }
                                }
                                itemsIndexed(frExtSubs) { idx, sub ->
                                    val key = "ext:$idx"
                                    val isSel = selectedSubKey == key
                                    PirateFlixFocusRow(
                                        selected = isSel,
                                        unfocusedBg = Color(0xFF1E1E2B),
                                        selectedBg = Color(0xFF2B141A),
                                        onClick = {
                                            selectManualExternalSubtitle(idx, sub)
                                            showAudioSubModal = false
                                            hudInitialFocusTarget = "av"
                                        },
                                        modifier = Modifier.fillMaxWidth()
                                    ) { isFocused ->
                                        Text(
                                            (if (isSel) "✓ " else "") + "Français #${idx + 1} (externe)",
                                            color = when { isFocused -> Color.Black; isSel -> PirateFlixAccent; else -> Color.White },
                                            fontWeight = if (isFocused || isSel) FontWeight.Bold else FontWeight.Normal,
                                            fontSize = 14.sp
                                        )
                                    }
                                }
                            }
                        }

                        else -> {
                            // ONGLET 3 : VOIX HD, VOLUME & VITESSE (identique à la Web App !)
                            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                PirateFlixFocusPill(
                                    text = if (isVoiceReadingOn) "Voix ST : ON" else "Voix ST : OFF",
                                    icon = if (isVoiceReadingOn) Icons.Default.RecordVoiceOver else Icons.Default.VoiceOverOff,
                                    selected = isVoiceReadingOn,
                                    accentColor = Color(0xFF9333EA),
                                    fontSize = 13.sp,
                                    onClick = {
                                        isVoiceReadingOn = !isVoiceReadingOn
                                        subEngine.isReadingEnabled = isVoiceReadingOn && activeLangMode == PlaybackLanguageMode.VOSTFR
                                        if (isVoiceReadingOn) subEngine.resetSpokenTracking() else subEngine.stopSpeaking()
                                        appState.autoReadSubtitles = isVoiceReadingOn
                                        appState.saveSettings()
                                    }
                                )
                                SubtitleReadMode.entries.forEach { m ->
                                    PirateFlixFocusPill(
                                        text = when (m) {
                                            SubtitleReadMode.NEURAL -> "Voix HD"
                                            SubtitleReadMode.TALKBACK -> "TalkBack"
                                            SubtitleReadMode.TTS_FR -> "Synthèse"
                                        },
                                        selected = appState.subtitleReadMode == m,
                                        fontSize = 12.sp,
                                        horizontalPadding = 12.dp,
                                        verticalPadding = 8.dp,
                                        onClick = {
                                            appState.subtitleReadMode = m
                                            appState.saveSettings()
                                            subEngine.readMode = m
                                            subEngine.resetSpokenTracking()
                                        }
                                    )
                                }
                            }

                            if (appState.subtitleReadMode == SubtitleReadMode.NEURAL) {
                                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Text("Volume voix : ${(appState.neuralTtsVolume * 100).toInt()} %", color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                                    listOf(0.30f, 0.50f, 0.65f, 0.85f, 1.00f, 1.25f, 1.50f).forEach { v ->
                                        PirateFlixFocusPill(
                                            text = "${(v * 100).toInt()}%",
                                            selected = kotlin.math.abs(appState.neuralTtsVolume - v) < 0.04f,
                                            fontSize = 12.sp,
                                            horizontalPadding = 10.dp,
                                            verticalPadding = 6.dp,
                                            onClick = {
                                                appState.neuralTtsVolume = v
                                                appState.saveSettings()
                                                subEngine.applyNeuralVolume(v)
                                                showToast("Volume voix : ${(v * 100).toInt()} %")
                                            }
                                        )
                                    }
                                }

                                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Text("Vitesse : %.2fx".format(appState.neuralTtsRate), color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.Bold)
                                    listOf(0.75f, 0.85f, 1.00f, 1.15f, 1.30f, 1.50f).forEach { r ->
                                        PirateFlixFocusPill(
                                            text = "%.2fx".format(r),
                                            selected = kotlin.math.abs(appState.neuralTtsRate - r) < 0.03f,
                                            fontSize = 12.sp,
                                            horizontalPadding = 10.dp,
                                            verticalPadding = 6.dp,
                                            onClick = {
                                                appState.neuralTtsRate = r
                                                appState.saveSettings()
                                                subEngine.neuralRate = r
                                                subEngine.clearNeuralCache()
                                                subEngine.prefetchAround(exoPlayer.currentPosition.coerceAtLeast(0L), useExternalSubs)
                                                showToast("Vitesse voix : %.2fx".format(r))
                                            }
                                        )
                                    }
                                }

                                Text("CHOIX DE LA VOIX FRANÇAISE HD (13 VOIX)", color = Color(0xFF9333EA), fontSize = 12.sp, fontWeight = FontWeight.Black, letterSpacing = 1.sp)
                                LazyColumn(
                                    modifier = Modifier.fillMaxWidth().heightIn(max = 195.dp),
                                    verticalArrangement = Arrangement.spacedBy(6.dp)
                                ) {
                                    items(NEURAL_FRENCH_VOICES, key = { it.id }) { opt ->
                                        val isSel = appState.neuralTtsVoice == opt.id
                                        PirateFlixFocusRow(
                                            selected = isSel,
                                            unfocusedBg = Color(0xFF1E1E2B),
                                            selectedBg = Color(0xFF28173A),
                                            onClick = {
                                                appState.neuralTtsVoice = opt.id
                                                appState.saveSettings()
                                                subEngine.neuralVoiceId = opt.id
                                                subEngine.clearNeuralCache()
                                                subEngine.prefetchAround(exoPlayer.currentPosition.coerceAtLeast(0L), useExternalSubs)
                                                showToast("Voix HD : ${opt.label.substringBefore("—").trim()}")
                                            },
                                            modifier = Modifier.fillMaxWidth()
                                        ) { isFocused ->
                                            Text(
                                                (if (isSel) "✓ " else "") + opt.label,
                                                color = when { isFocused -> Color.Black; isSel -> Color(0xFFC084FC); else -> Color.White },
                                                fontWeight = if (isFocused || isSel) FontWeight.Bold else FontWeight.Normal,
                                                fontSize = 14.sp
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

        // Modale choix manuel de source
        if (showSourcesModal) {
            PlayerSourcesModalOverlay(
                appState = appState,
                request = request,
                isLiveTv = isLiveTv,
                activeStreams = activeStreams,
                currentIdx = currentIdx,
                screenCaps = screenCaps,
                sourcesModalFocus = sourcesModalFocus,
                onRelancerLive = {
                    showSourcesModal = false
                    playSourceAt(currentIdx.coerceIn(0, activeStreams.lastIndex), 0.0)
                },
                onClose = {
                    showSourcesModal = false
                    hudInitialFocusTarget = "sources"
                    showControls = true
                },
                onSelectSource = { idx ->
                    showSourcesModal = false
                    playSourceAt(idx, currentPosMs / 1000.0)
                }
            )
        }
    }
}

private class ScrubFrameExtractor {
    private val lock = Any()
    private val cache = LruCache<Int, ImageBitmap>(48)
    private var retriever: MediaMetadataRetriever? = null
    private var loadedUrl: String = ""

    fun cachedFrame(secKey: Int): ImageBitmap? = cache.get(secKey)

    suspend fun getFrameAt(url: String, timeMs: Long, isTrailer: Boolean): ImageBitmap? {
        val secKey = (timeMs / 1000L).toInt().coerceAtLeast(0)
        cache.get(secKey)?.let { return it }
        return kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) {
            synchronized(lock) {
                cache.get(secKey)?.let { return@withContext it }
                runCatching {
                    if (loadedUrl != url || retriever == null) {
                        runCatching { retriever?.release() }
                        cache.evictAll()
                        val mmr = MediaMetadataRetriever()
                        val ua = if (isTrailer) {
                            "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X; fr_FR)"
                        } else {
                            "PirateFlix-Android/7.1.0"
                        }
                        mmr.setDataSource(url, mapOf("User-Agent" to ua))
                        retriever = mmr
                        loadedUrl = url
                    }
                    val mmr = retriever ?: return@runCatching null
                    val timeUs = (timeMs.coerceAtLeast(0L)) * 1000L
                    val bmp = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                        mmr.getScaledFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 320, 180)
                    } else {
                        mmr.getFrameAtTime(timeUs, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
                    }
                    bmp?.asImageBitmap()?.also { img -> cache.put(secKey, img) }
                }.getOrNull()
            }
        }
    }

    fun release() {
        synchronized(lock) {
            runCatching { retriever?.release() }
            retriever = null
            loadedUrl = ""
            cache.evictAll()
        }
    }
}

@Composable
private fun PlayerSeekPreviewBar(
    seekPreviewMs: Long,
    durationMs: Long,
    streamUrl: String?,
    isTrailer: Boolean,
    previewImgUrl: String?,
    isTV: Boolean
) {
    val extractor = remember { ScrubFrameExtractor() }
    var liveFrame by remember(streamUrl) { mutableStateOf<ImageBitmap?>(null) }
    DisposableEffect(Unit) {
        onDispose { extractor.release() }
    }
    val secKey = (seekPreviewMs / 1000L).toInt().coerceAtLeast(0)
    LaunchedEffect(streamUrl, secKey) {
        if (streamUrl.isNullOrBlank()) return@LaunchedEffect
        val instant = extractor.cachedFrame(secKey)
        if (instant != null) {
            liveFrame = instant
            return@LaunchedEffect
        }
        delay(95L)
        val decoded = extractor.getFrameAt(streamUrl, seekPreviewMs, isTrailer)
        if (decoded != null) {
            liveFrame = decoded
        }
    }

    val prevFrac = (seekPreviewMs.toFloat() / durationMs.toFloat().coerceAtLeast(1f)).coerceIn(0.08f, 0.92f)
    BoxWithConstraints(modifier = Modifier.fillMaxWidth().height(if (isTV) 118.dp else 94.dp)) {
        val cardW = if (isTV) 188.dp else 148.dp
        val cardH = if (isTV) 106.dp else 84.dp
        val xOff = (maxWidth * prevFrac - cardW / 2).coerceIn(0.dp, (maxWidth - cardW).coerceAtLeast(0.dp))
        Box(
            modifier = Modifier
                .offset(x = xOff)
                .width(cardW)
                .height(cardH)
                .clip(RoundedCornerShape(10.dp))
                .background(Color(0xFF14141F))
                .border(2.dp, Color.White.copy(alpha = 0.85f), RoundedCornerShape(10.dp))
        ) {
            if (!previewImgUrl.isNullOrBlank()) {
                AsyncImage(
                    model = previewImgUrl,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize()
                )
            }
            liveFrame?.let { bmp ->
                Image(
                    bitmap = bmp,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize()
                )
            }
            Box(
                modifier = Modifier
                    .align(Alignment.BottomCenter)
                    .fillMaxWidth()
                    .background(Color.Black.copy(alpha = 0.78f))
                    .padding(vertical = 3.dp),
                contentAlignment = Alignment.Center
            ) {
                Text(
                    formatMs(seekPreviewMs),
                    color = Color.White,
                    fontWeight = FontWeight.Black,
                    fontSize = 12.sp
                )
            }
        }
    }
}

@Composable
private fun PlayerNextEpisodeOverlay(
    appState: AppState,
    request: PlaybackRequest,
    activeEpId: String?,
    nextEpisode: VideoEpisode,
    isEpisodeEndedFullScreen: Boolean,
    shouldAutoAdvanceNext: Boolean,
    nextEpFocus: FocusRequester,
    onPlayNext: (VideoEpisode) -> Unit,
    onGoHome: (VideoEpisode) -> Unit,
    onWatchCredits: () -> Unit
) {
    var nextEpFr by remember(nextEpisode.id) { mutableStateOf(nextEpisode) }
    LaunchedEffect(nextEpisode.id) {
        val rawT = nextEpisode.title?.takeIf { it.isNotBlank() } ?: nextEpisode.name
        val needsT = StremioClient.needsFrenchTranslation(rawT)
        val needsO = StremioClient.needsFrenchTranslation(nextEpisode.overview)
        if (needsT || needsO) {
            val trList = StremioClient.translateEpisodesToFrench(listOf(nextEpisode))
            trList.firstOrNull()?.let { nextEpFr = it }
        }
    }
    val endBackdropUrl = request.preview.background ?: nextEpFr.thumbnail ?: request.preview.poster
    Box(
        modifier = Modifier.fillMaxSize(),
        contentAlignment = if (isEpisodeEndedFullScreen) Alignment.Center else Alignment.BottomEnd
    ) {
        if (isEpisodeEndedFullScreen) {
            if (!endBackdropUrl.isNullOrBlank()) {
                AsyncImage(
                    model = endBackdropUrl,
                    contentDescription = null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize()
                )
            }
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .background(
                        Brush.verticalGradient(listOf(Color(0xA608080F), Color(0xCC0A0A12), Color(0xEB08080E)))
                    )
            )
        }

        Column(
            modifier = Modifier
                .padding(if (isEpisodeEndedFullScreen) 24.dp else 28.dp)
                .widthIn(max = if (isEpisodeEndedFullScreen) 660.dp else 540.dp)
                .clip(RoundedCornerShape(20.dp))
                .background(Color(if (isEpisodeEndedFullScreen) 0xDD12121C else 0xF014141E))
                .border(1.dp, Color.White.copy(alpha = 0.16f), RoundedCornerShape(20.dp))
                .padding(24.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            if (isEpisodeEndedFullScreen) {
                OfficialTitleLogo(
                    item = request.preview,
                    apiKey = appState.effectiveTmdbApiKey,
                    maxHeight = if (appState.isTV) 72.dp else 48.dp,
                    maxWidth = if (appState.isTV) 360.dp else 240.dp,
                    fallbackFontSize = if (appState.isTV) 24.sp else 18.sp
                )
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    if (isEpisodeEndedFullScreen) "ÉPISODE TERMINÉ" else "ÉPISODE SUIVANT",
                    color = PirateFlixAccent,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Black,
                    letterSpacing = 1.2.sp
                )
                Spacer(Modifier.weight(1f))
                Text(
                    if (shouldAutoAdvanceNext && !isEpisodeEndedFullScreen) "Lancement auto à la fin" else "Enchaînement manuel",
                    color = Color.White.copy(alpha = 0.72f),
                    fontSize = 12.sp
                )
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                if (isEpisodeEndedFullScreen && !nextEpFr.thumbnail.isNullOrBlank()) {
                    AsyncImage(
                        model = nextEpFr.thumbnail,
                        contentDescription = nextEpFr.displayTitle,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier
                            .size(width = if (appState.isTV) 176.dp else 118.dp, height = if (appState.isTV) 100.dp else 68.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .border(1.dp, Color.White.copy(alpha = 0.22f), RoundedCornerShape(10.dp))
                    )
                }
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        nextEpFr.displayTitle,
                        color = Color.White,
                        fontSize = if (isEpisodeEndedFullScreen) 19.sp else 17.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                    if (isEpisodeEndedFullScreen && !nextEpFr.overview.isNullOrBlank()) {
                        Text(
                            nextEpFr.overview!!,
                            color = Color.White.copy(alpha = 0.72f),
                            fontSize = 13.sp,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                PirateFlixFocusButton(
                    text = "▶ Lancer l'épisode suivant",
                    primary = true,
                    onClick = { onPlayNext(nextEpFr) },
                    modifier = Modifier.focusRequester(nextEpFocus)
                )
                PirateFlixFocusButton(
                    text = "🏠 Accueil",
                    onClick = { onGoHome(nextEpFr) }
                )
            }
            if (!isEpisodeEndedFullScreen) {
                PirateFlixFocusButton(text = "Regarder le générique", onClick = onWatchCredits)
            }
        }
    }
}

@Composable
private fun PlayerEndSuggestionsOverlay(
    appState: AppState,
    request: PlaybackRequest,
    endSuggestions: List<MetaPreview>,
    endSuggestionsFocus: FocusRequester,
    onWatchCredits: () -> Unit,
    onGoHome: () -> Unit,
    onOpenSuggestion: (MetaPreview) -> Unit
) {
    val sugBgUrl = request.preview.background ?: request.preview.poster
    Box(modifier = Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        if (!sugBgUrl.isNullOrBlank()) {
            AsyncImage(
                model = sugBgUrl,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize()
            )
        }
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(Brush.verticalGradient(listOf(Color(0xB808080F), Color(0xE00A0A12), Color(0xF508080E))))
                .padding(if (appState.isTV) 42.dp else 18.dp),
            contentAlignment = Alignment.Center
        ) {
            Column(verticalArrangement = Arrangement.spacedBy(16.dp), modifier = Modifier.fillMaxWidth()) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Column(Modifier.weight(1f)) {
                        Text("À regarder ensuite", color = Color.White, fontSize = 22.sp, fontWeight = FontWeight.Black)
                        Text("Sélectionné selon vos goûts après « ${request.preview.name} »", color = Color.White.copy(alpha = 0.72f), fontSize = 13.sp)
                    }
                    PirateFlixFocusIconButton(
                        icon = Icons.Default.ThumbUp,
                        contentDescription = "J'aime",
                        activeColor = if (appState.isLiked(request.preview)) Color(0xFF16A34A) else null,
                        onClick = { appState.setRating(ContentRating.LIKED, request.preview) }
                    )
                    PirateFlixFocusIconButton(
                        icon = Icons.Default.ThumbDown,
                        contentDescription = "Je n'aime pas",
                        activeColor = if (appState.isDisliked(request.preview)) Color(0xFFDC2626) else null,
                        onClick = { appState.setRating(ContentRating.DISLIKED, request.preview) }
                    )
                    PirateFlixFocusButton(text = "Générique", onClick = onWatchCredits)
                    PirateFlixFocusButton(
                        text = "🏠 Accueil",
                        primary = true,
                        onClick = onGoHome,
                        modifier = Modifier.focusRequester(endSuggestionsFocus)
                    )
                }

                LazyRow(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                    items(endSuggestions, key = { it.uniqueKey }) { sug ->
                        PosterCard(item = sug, isTV = appState.isTV, posterSize = appState.posterCardSize, onClick = {
                            onOpenSuggestion(sug)
                        })
                    }
                }
            }
        }
    }
}

@Composable
private fun PlayerSourcesModalOverlay(
    appState: AppState,
    request: PlaybackRequest,
    isLiveTv: Boolean,
    activeStreams: List<StremioStream>,
    currentIdx: Int,
    screenCaps: StremioClient.ScreenCapabilities,
    sourcesModalFocus: FocusRequester,
    onRelancerLive: () -> Unit,
    onClose: () -> Unit,
    onSelectSource: (Int) -> Unit
) {
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black.copy(alpha = 0.85f))
            .padding(24.dp),
        contentAlignment = Alignment.Center
    ) {
        Column(
            modifier = Modifier
                .widthIn(max = 560.dp)
                .fillMaxWidth()
                .clip(RoundedCornerShape(16.dp))
                .background(Color(0xFF151520))
                .padding(18.dp)
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    if (isLiveTv) "Choisir un flux TV (${activeStreams.size})" else "Choisir une source (${activeStreams.size})",
                    color = Color.White,
                    fontWeight = FontWeight.Bold,
                    fontSize = 18.sp
                )
                Spacer(Modifier.weight(1f))
                if (isLiveTv && activeStreams.isNotEmpty()) {
                    PirateFlixFocusButton(
                        text = "Relancer",
                        icon = Icons.Default.Refresh,
                        fontSize = 12.sp,
                        horizontalPadding = 10.dp,
                        verticalPadding = 7.dp,
                        onClick = onRelancerLive
                    )
                }
                PirateFlixFocusButton(
                    text = "Fermer",
                    fontSize = 13.sp,
                    onClick = onClose,
                    modifier = Modifier.focusRequester(sourcesModalFocus)
                )
            }
            LazyColumn(
                modifier = Modifier.heightIn(max = 360.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                itemsIndexed(activeStreams) { idx, st ->
                    val isLast = !isLiveTv && appState.isLastUsedStream(request.preview, st, request.canonicalContentId)
                    val qa = if (!isLiveTv) StremioClient.analyzeStreamQuality(st, screenCaps, appState.adaptToScreen, appState.maxQualityPref) else null
                    PirateFlixFocusRow(
                        selected = idx == currentIdx,
                        unfocusedBg = Color(0xFF1E1E2B),
                        selectedBg = Color(0xFF2B141A),
                        onClick = { onSelectSource(idx) },
                        modifier = Modifier.fillMaxWidth()
                    ) { isFocused ->
                        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically) {
                                Text(
                                    "#${idx + 1} • ${st.displayName}",
                                    color = when { isFocused -> Color.Black; idx == currentIdx -> PirateFlixAccent; else -> Color.White },
                                    fontWeight = FontWeight.Bold
                                )
                                if (isLast) {
                                    Text(
                                        "✓ Dernière utilisée",
                                        color = if (isFocused) Color(0xFF065F46) else Color(0xFF4ADE80),
                                        fontWeight = FontWeight.Bold,
                                        fontSize = 11.sp
                                    )
                                }
                                qa?.incompatibleReason?.let { r ->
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
                                    color = if (isFocused) Color.Black.copy(alpha = 0.72f) else Color.White.copy(alpha = 0.7f),
                                    fontSize = 12.sp,
                                    maxLines = 2
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

private fun formatMs(ms: Long): String {
    val total = (ms / 1000L).coerceAtLeast(0L)
    val h = total / 3600
    val m = (total % 3600) / 60
    val s = total % 60
    return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%02d:%02d".format(m, s)
}

@Composable
private fun OqeeHudTextButton(
    text: String,
    leadingIcon: androidx.compose.ui.graphics.vector.ImageVector? = null,
    trailingIcon: androidx.compose.ui.graphics.vector.ImageVector? = null,
    onFocused: () -> Unit = {},
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    var focused by remember { mutableStateOf(false) }
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        modifier = modifier
            .clip(RoundedCornerShape(999.dp))
            .background(if (focused) Color.White else Color.Transparent)
            .border(
                width = if (focused) 2.dp else 0.dp,
                color = if (focused) Color.White else Color.Transparent,
                shape = RoundedCornerShape(999.dp)
            )
            .onFocusChanged {
                focused = it.isFocused
                if (it.isFocused) onFocused()
            }
            .clickable(onClick = onClick)
            .focusable()
            .padding(horizontal = 14.dp, vertical = 9.dp)
    ) {
        if (leadingIcon != null) {
            Icon(
                imageVector = leadingIcon,
                contentDescription = null,
                tint = if (focused) Color.Black else Color.White,
                modifier = Modifier.size(18.dp)
            )
        }
        Text(
            text = text,
            color = if (focused) Color.Black else Color.White,
            fontWeight = FontWeight.SemiBold,
            fontSize = 14.sp
        )
        if (trailingIcon != null) {
            Icon(
                imageVector = trailingIcon,
                contentDescription = null,
                tint = if (focused) Color.Black else Color.White,
                modifier = Modifier.size(18.dp)
            )
        }
    }
}

@Composable
private fun OqeeHudCircleIconButton(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    contentDescription: String,
    sizeDp: androidx.compose.ui.unit.Dp,
    filledWhite: Boolean,
    onFocused: () -> Unit = {},
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    var focused by remember { mutableStateOf(false) }
    val bg = when {
        focused -> Color.White
        filledWhite -> Color.White.copy(alpha = 0.88f)
        else -> Color.White.copy(alpha = 0.14f)
    }
    val tint = if (focused || filledWhite) Color(0xFF111827) else Color.White
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .size(sizeDp)
            .clip(CircleShape)
            .background(bg)
            .border(
                width = if (focused) 3.dp else 0.dp,
                color = if (focused) PirateFlixAccent else Color.Transparent,
                shape = CircleShape
            )
            .onFocusChanged {
                focused = it.isFocused
                if (it.isFocused) onFocused()
            }
            .clickable(onClick = onClick)
            .focusable()
    ) {
        Icon(
            imageVector = icon,
            contentDescription = contentDescription,
            tint = tint,
            modifier = Modifier.size(sizeDp * 0.54f)
        )
    }
}

@Composable
private fun OqeeHudMiniAction(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    label: String,
    active: Boolean,
    activeColor: Color = PirateFlixAccent,
    onFocused: () -> Unit = {},
    onClick: () -> Unit,
    modifier: Modifier = Modifier
) {
    var focused by remember { mutableStateOf(false) }
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        modifier = modifier
            .clip(RoundedCornerShape(999.dp))
            .background(
                when {
                    focused -> Color.White
                    active -> activeColor.copy(alpha = 0.88f)
                    else -> Color.White.copy(alpha = 0.14f)
                }
            )
            .border(
                width = if (focused) 2.dp else 1.dp,
                color = if (focused) Color.White else Color.White.copy(alpha = 0.22f),
                shape = RoundedCornerShape(999.dp)
            )
            .onFocusChanged {
                focused = it.isFocused
                if (it.isFocused) onFocused()
            }
            .clickable(onClick = onClick)
            .focusable()
            .padding(horizontal = 12.dp, vertical = 7.dp)
    ) {
        Icon(
            imageVector = icon,
            contentDescription = label,
            tint = if (focused) Color.Black else Color.White,
            modifier = Modifier.size(16.dp)
        )
        Text(
            text = label,
            color = if (focused) Color.Black else Color.White,
            fontWeight = FontWeight.Bold,
            fontSize = 12.sp
        )
    }
}

@Composable
private fun OqeeChannelCircleBadge(
    logoUrl: String?,
    channelName: String,
    isLightBg: Boolean,
    ringColor: Color,
    highlighted: Boolean = false,
    sizeDp: androidx.compose.ui.unit.Dp
) {
    var imgFailed by remember(logoUrl) { mutableStateOf(false) }
    Box(
        modifier = Modifier
            .size(sizeDp)
            .clip(CircleShape)
            .background(if (isLightBg) Color.White else Color(0xFF1B2030))
            .border(
                width = if (highlighted) 3.dp else 2.2.dp,
                color = ringColor,
                shape = CircleShape
            ),
        contentAlignment = Alignment.Center
    ) {
        if (!logoUrl.isNullOrBlank() && !imgFailed) {
            AsyncImage(
                model = logoUrl,
                contentDescription = channelName,
                contentScale = ContentScale.Fit,
                onError = { imgFailed = true },
                modifier = Modifier.fillMaxSize().padding(5.dp)
            )
        } else {
            Text(
                channelName.take(3).uppercase(),
                color = if (isLightBg) Color(0xFF111827) else Color.White,
                fontWeight = FontWeight.Black,
                fontSize = 12.sp
            )
        }
    }
}

@Composable
private fun OqeeProgramCard(
    program: TvEpgProgram?,
    channel: TvChannelItem,
    logoUrl: String?,
    isCurrent: Boolean,
    isFocused: Boolean,
    cardWidth: androidx.compose.ui.unit.Dp,
    cardHeight: androidx.compose.ui.unit.Dp,
    onClick: () -> Unit
) {
    val shape = RoundedCornerShape(10.dp)
    Box(
        modifier = Modifier
            .size(width = cardWidth, height = cardHeight)
            .clip(shape)
            .background(
                Brush.linearGradient(
                    listOf(Color(0xFF1D2948), Color(0xFF111827), Color(0xFF2B1424))
                )
            )
            .border(
                width = if (isFocused) 2.5.dp else 1.dp,
                color = if (isFocused) Color.White else Color.White.copy(alpha = 0.18f),
                shape = shape
            )
            .clickable(onClick = onClick)
    ) {
        val art = program?.iconUrl?.takeIf { it.isNotBlank() }
        if (art != null) {
            AsyncImage(
                model = art,
                contentDescription = program.title,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize()
            )
        } else if (!logoUrl.isNullOrBlank()) {
            AsyncImage(
                model = logoUrl,
                contentDescription = channel.name,
                contentScale = ContentScale.Fit,
                modifier = Modifier
                    .align(Alignment.Center)
                    .size(width = cardWidth * 0.48f, height = cardHeight * 0.44f)
            )
        }

        // Dégradé bas lisible pour le titre et l'horaire
        Box(
            modifier = Modifier
                .fillMaxSize()
                .background(
                    Brush.verticalGradient(
                        0.0f to Color.Transparent,
                        0.45f to Color.Black.copy(alpha = 0.25f),
                        1.0f to Color.Black.copy(alpha = 0.88f)
                    )
                )
        )

        // Badge horaire en haut à gauche
        Box(
            modifier = Modifier
                .align(Alignment.TopStart)
                .padding(7.dp)
                .clip(RoundedCornerShape(5.dp))
                .background(if (isCurrent) PirateFlixAccent else Color.Black.copy(alpha = 0.68f))
                .padding(horizontal = 6.dp, vertical = 2.dp)
        ) {
            Text(
                if (isCurrent) "EN DIRECT" else (program?.startTimeLabel() ?: "À suivre"),
                color = Color.White,
                fontWeight = FontWeight.Black,
                fontSize = 9.sp
            )
        }

        Column(
            modifier = Modifier
                .align(Alignment.BottomStart)
                .fillMaxWidth()
                .padding(horizontal = 9.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(3.dp)
        ) {
            Text(
                program?.title ?: channel.name,
                color = Color.White,
                fontWeight = FontWeight.Bold,
                fontSize = 12.sp,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis
            )
            if (program != null) {
                Text(
                    program.shortRangeLabel(),
                    color = Color.White.copy(alpha = 0.78f),
                    fontSize = 10.sp
                )
            }
            if (isCurrent && program != null) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(3.dp)
                        .clip(RoundedCornerShape(999.dp))
                        .background(Color.White.copy(alpha = 0.28f))
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxHeight()
                            .fillMaxWidth(program.progressFraction())
                            .background(PirateFlixAccent)
                    )
                }
            }
        }
    }
}
