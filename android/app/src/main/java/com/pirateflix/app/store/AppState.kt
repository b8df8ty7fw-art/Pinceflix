package com.pirateflix.app.store

import android.accessibilityservice.AccessibilityServiceInfo
import android.app.Application
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.view.accessibility.AccessibilityManager
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.FileProvider
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.pirateflix.app.BuildConfig
import com.pirateflix.app.data.*
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

data class CatalogSourceOption(
    val id: String,
    val label: String,
    val subtitle: String,
    val manifestUrl: String,
    val extraUrls: List<String> = emptyList(),
    val isTvSource: Boolean = false
)

class AppState(application: Application) : AndroidViewModel(application) {
    private val appCtx: Context = application.applicationContext
    private val prefs = appCtx.getSharedPreferences("pinceflix_android_v1", Context.MODE_PRIVATE)
    val nuvio = NuvioSyncService(appCtx)
    val trackers = TrackerSyncService(appCtx)

    val isTV: Boolean = run {
        val uiMode = appCtx.resources.configuration.uiMode and Configuration.UI_MODE_TYPE_MASK
        uiMode == Configuration.UI_MODE_TYPE_TELEVISION ||
            appCtx.packageManager.hasSystemFeature(PackageManager.FEATURE_LEANBACK)
    }

    var profiles by mutableStateOf<List<AddonProfile>>(emptyList())
    var activeProfileId by mutableStateOf<String?>(null)
    var manifest by mutableStateOf<StremioManifest?>(null)
    var heroSlides by mutableStateOf<List<HeroSlide>>(emptyList())
    var homeRows by mutableStateOf<List<HomeRow>>(emptyList())
    var isLoadingHome by mutableStateOf(false)
    var errorMessage by mutableStateOf<String?>(null)
    var favorites by mutableStateOf<List<MetaPreview>>(emptyList())
    var watchHistory by mutableStateOf<List<WatchProgress>>(emptyList())
    var contentRatings by mutableStateOf<Map<String, RatedContentEntry>>(emptyMap())
    var recommendedForYou by mutableStateOf<List<MetaPreview>>(emptyList())
    var recommendedMoviesForYou by mutableStateOf<List<MetaPreview>>(emptyList())
    var recommendedSeriesForYou by mutableStateOf<List<MetaPreview>>(emptyList())
    var becauseYouWatchedTitle by mutableStateOf<String?>(null)
    var becauseYouWatchedItems by mutableStateOf<List<MetaPreview>>(emptyList())
    var top10FranceMovies by mutableStateOf<List<MetaPreview>>(emptyList())
    var top10FranceSeries by mutableStateOf<List<MetaPreview>>(emptyList())
    var top10FranceDateIso by mutableStateOf("")

    // Accessibilité temps réel (TalkBack / lecteur d'écran activé avant OU pendant l'utilisation)
    var isTalkBackActive by mutableStateOf(false)
    private var accessibilityMgr: AccessibilityManager? = null
    private var a11yStateListener: AccessibilityManager.AccessibilityStateChangeListener? = null
    private var a11yTouchListener: AccessibilityManager.TouchExplorationStateChangeListener? = null

    private fun refreshTalkBackStatusNow() {
        val am = accessibilityMgr ?: return
        isTalkBackActive = runCatching {
            if (!am.isEnabled) false
            else if (am.isTouchExplorationEnabled) true
            else am.getEnabledAccessibilityServiceList(AccessibilityServiceInfo.FEEDBACK_SPOKEN).isNotEmpty()
        }.getOrDefault(false)
    }

    // Navigation & overlays
    var showIntroNow by mutableStateOf(false)
    var showProfilePicker by mutableStateOf(true)
    var selectedTab by mutableIntStateOf(0) // 0=Accueil, 1=Recherche, 2=Au hasard, 3=Mon PirateFlix
    var activeDetailPreview by mutableStateOf<MetaPreview?>(null)
    var activeDetailResumeEpId by mutableStateOf<String?>(null)
    var activePerson by mutableStateOf<CastMember?>(null)
    var activePlayback by mutableStateOf<PlaybackRequest?>(null)
    var lastOpenedOriginKey by mutableStateOf<String?>(null)
    var restoreFocusNonce by mutableIntStateOf(0)
    var pendingReturnToContinueWatchingPreview by mutableStateOf<MetaPreview?>(null)
    var focusCwTargetNonce by mutableIntStateOf(0)
    var focusCwTargetIdx by mutableIntStateOf(0)

    // Recherche persistante (jamais réinitialisée au retour d'une fiche !) + historique + filtres + personnalités
    var searchQuery by mutableStateOf("")
    var searchResults by mutableStateOf<List<MetaPreview>>(emptyList())
    var searchPeopleResults by mutableStateOf<List<CastMember>>(emptyList())
    var searchFilter by mutableStateOf("all") // "all", "movie", "series"
    var isSearching by mutableStateOf(false)
    var recentSearches by mutableStateOf<List<String>>(emptyList())

    // État persistant « Au hasard » (jamais réinitialisé au retour d'une fiche ou d'un épisode !)
    var randomFilter by mutableStateOf("movie")
    var randomSelectedStyleKey by mutableStateOf("all")
    var randomPickedItem by mutableStateOf<MetaPreview?>(null)
    val randomSeenIds = mutableSetOf<String>()
    val randomSeenTitles = mutableSetOf<String>()
    var openedDetailFromRandom by mutableStateOf(false)
    var focusRandomRollNonce by mutableIntStateOf(0)

    // Réglages (alignés sur PirateFlix / Pinceflix v5.0.0)
    var appTheme by mutableStateOf("pirateflix")
    var playIntroOnLaunch by mutableStateOf(true)
    var introSoundMode by mutableStateOf(IntroSoundMode.CUSTOM)
    var autoPlayFirstStream by mutableStateOf(true)
    var autoPlayNextEpisode by mutableStateOf(false) // Désactivé par défaut pour les épisodes longs
    var autoPlayShortEpisodes by mutableStateOf(true) // Activé par défaut pour les séries < 10 min (ex. Kaamelott)
    var playbackLanguageMode by mutableStateOf(PlaybackLanguageMode.VF)
    var headphoneAudioMode by mutableStateOf(HeadphoneAudioMode.AUTO)
    var autoReadSubtitles by mutableStateOf(true)
    var cinechatAutoVoice by mutableStateOf(true)
    var releaseNotificationsEnabled by mutableStateOf(false)
    var releaseAlertBanner by mutableStateOf<String?>(null)
    var subtitleReadMode by mutableStateOf(SubtitleReadMode.NEURAL)
    var subtitleSpeechRate by mutableFloatStateOf(1.05f)
    var neuralTtsVoice by mutableStateOf("fr-FR-HenriNeural")
    var neuralTtsVolume by mutableFloatStateOf(0.65f)
    var neuralTtsRate by mutableFloatStateOf(1.0f)
    var subtitleFontScale by mutableFloatStateOf(1.0f)
    var subtitleTextOpacity by mutableFloatStateOf(1.0f)
    var subtitleBgOpacity by mutableFloatStateOf(0.0f)
    var adaptToScreen by mutableStateOf(true)
    var hideIncompatibleQuality by mutableStateOf(true)
    var maxQualityPref by mutableStateOf("auto")
    var holdSpeedRate by mutableFloatStateOf(2.0f)
    var seekPreviewEnabled by mutableStateOf(true)
    var screensaverDelaySeconds by mutableIntStateOf(300)
    var showScreensaverNow by mutableStateOf(false)
    var homeScrollToTopNonce by mutableIntStateOf(0)
    var enterTabContentNonce by mutableIntStateOf(0)
    var focusTopBarNonce by mutableIntStateOf(0)
    var posterCardSize by mutableStateOf(PosterCardSize.STANDARD)
    @Volatile
    var lastUserActivityMs: Long = android.os.SystemClock.elapsedRealtime()
    @Volatile
    var isAppInForeground: Boolean = true
    var watchedEpisodeKeys by mutableStateOf<Set<String>>(emptySet())
    var globalTmdbApiKey by mutableStateOf("")

    // Sync Nuvio / Trakt / Simkl
    var nuvioEmail by mutableStateOf<String?>(null)
    var isSyncingNuvio by mutableStateOf(false)
    var nuvioStatus by mutableStateOf("")
    var nuvioQR by mutableStateOf<QRLoginSession?>(null)

    var traktClientId by mutableStateOf("")
    var traktClientSecret by mutableStateOf("")
    var traktUsername by mutableStateOf<String?>(null)
    var traktQR by mutableStateOf<QRLoginSession?>(null)
    var traktStatus by mutableStateOf("")
    var isSyncingTrakt by mutableStateOf(false)

    var simklClientId by mutableStateOf("")
    var simklUsername by mutableStateOf<String?>(null)
    var simklQR by mutableStateOf<QRLoginSession?>(null)
    var simklStatus by mutableStateOf("")
    var isSyncingSimkl by mutableStateOf(false)

    // Mises à jour APK in-app (détectées dès l'ouverture et proposées sur l'Accueil !)
    var updateStatus by mutableStateOf("")
    var updateDownloadUrl by mutableStateOf<String?>(null)
    var availableUpdateVersion by mutableStateOf<String?>(null)
    var availableUpdateNotes by mutableStateOf("")
    var updateDismissedForSession by mutableStateOf(false)
    var isCheckingUpdate by mutableStateOf(false)
    var isDownloadingUpdate by mutableStateOf(false)
    var updateDownloadProgress by mutableIntStateOf(0)
    var pendingAutoInstallAfterPermission by mutableStateOf(false)
    var showUpdateModal by mutableStateOf(false)

    // Mode TV en direct type Freebox (strictement isolé par profil — 0 impact sur les profils Films/Séries)
    var tvChannels by mutableStateOf<List<TvChannelItem>>(emptyList())
    var tvCategories by mutableStateOf<List<String>>(emptyList())
    var tvSportDisciplines by mutableStateOf<List<String>>(emptyList())
    var tvSelectedCategory by mutableStateOf("__all__")
    var tvSelectedSportDiscipline by mutableStateOf(TvCatalogOrganizer.SPORT_ALL)
    var tvFavorites by mutableStateOf<List<TvChannelItem>>(emptyList())
    var lastTvChannel by mutableStateOf<TvChannelItem?>(null)
    var tvEpgMap by mutableStateOf<Map<String, TvChannelEpg>>(emptyMap())
    var isLoadingTvEpg by mutableStateOf(false)
    var tvSearchQuery by mutableStateOf("")
    var tvSearchRemoteResults by mutableStateOf<List<TvChannelItem>>(emptyList())
    var tvRecentSearches by mutableStateOf<List<String>>(emptyList())
    var isSearchingTv by mutableStateOf(false)
    var isLoadingTvHome by mutableStateOf(false)
    var tvStatusMessage by mutableStateOf("")

    // Calendrier des sorties (épisodes séries suivies + sorties cinéma FR)
    var calendarEntries by mutableStateOf<List<CalendarEntry>>(emptyList())
    var isLoadingCalendar by mutableStateOf(false)
    private var calendarLoadedAtMs: Long = 0L
    private var calendarLoadedForProfileId: String? = null

    // Vue « Voir toute la collection » (pagination infinie par catégorie)
    var activeCollectionRow by mutableStateOf<HomeRow?>(null)
    var lastCollectionOriginKey: String? = null

    fun openCollection(row: HomeRow, originKey: String? = null) {
        if (originKey != null) {
            lastOpenedOriginKey = originKey
            lastCollectionOriginKey = originKey
        }
        activeCollectionRow = row
    }

    fun closeCollection() {
        activeCollectionRow = null
        // Restaure STRICTEMENT la carte « Voir toute la collection » de la ligne d'origine (même après avoir ouvert un film dedans !)
        lastCollectionOriginKey?.let { lastOpenedOriginKey = it }
        restoreFocusNonce++
    }

    private var nuvioPollJob: Job? = null
    private var traktPollJob: Job? = null
    private var simklPollJob: Job? = null

    val activeProfile: AddonProfile?
        get() = profiles.firstOrNull { it.id == activeProfileId } ?: profiles.firstOrNull()

    val activeProfileIsTvMode: Boolean
        get() = isProfileTvMode(activeProfile)

    val activeProfileIsKidsMode: Boolean
        get() = !activeProfileIsTvMode && isProfileKidsMode(activeProfile)

    fun isProfileKidsMode(profile: AddonProfile?): Boolean {
        if (profile == null) return false
        if (prefs.contains("kids_mode_${profile.id}")) return prefs.getBoolean("kids_mode_${profile.id}", false)
        profile.nuvioProfileIndex?.let { idx ->
            if (prefs.contains("kids_mode_nuvio_$idx")) return prefs.getBoolean("kids_mode_nuvio_$idx", false)
        }
        return profile.isKidsMode
    }

    fun setProfileKidsMode(profile: AddonProfile?, enabled: Boolean, pushCloud: Boolean = true) {
        if (profile == null) return
        val now = System.currentTimeMillis()
        val ed = prefs.edit().putBoolean("kids_mode_${profile.id}", enabled)
        ed.putLong("kids_mode_ts_${profile.id}", now)
        profile.nuvioProfileIndex?.let { idx ->
            ed.putBoolean("kids_mode_nuvio_$idx", enabled)
            ed.putLong("kids_mode_ts_nuvio_$idx", now)
        }
        if (enabled) {
            ed.putBoolean("tv_mode_${profile.id}", false)
            ed.putLong("tv_mode_ts_${profile.id}", now)
            profile.nuvioProfileIndex?.let { idx ->
                ed.putBoolean("tv_mode_nuvio_$idx", false)
                ed.putLong("tv_mode_ts_nuvio_$idx", now)
            }
        }
        ed.apply()
        profiles = profiles.map {
            if (it.id == profile.id) it.copy(isKidsMode = enabled, isTvMode = if (enabled) false else it.isTvMode) else it
        }
        if (activeProfileId == profile.id) {
            homeRows = emptyList()
            heroSlides = emptyList()
            recommendedForYou = emptyList()
            recommendedMoviesForYou = emptyList()
            recommendedSeriesForYou = emptyList()
        becauseYouWatchedTitle = null
        becauseYouWatchedItems = emptyList()
            calendarEntries = emptyList()
            calendarLoadedAtMs = 0L
            activeCollectionRow = null
        }
        persistProfileScopedData()
        if (pushCloud) {
            schedulePushProfileConfig(profiles.firstOrNull { it.id == profile.id } ?: profile.copy(isKidsMode = enabled), immediate = true)
        }
        if (activeProfileId == profile.id) {
            viewModelScope.launch { refreshHome() }
        }
    }

    fun isProfileTvMode(profile: AddonProfile?): Boolean {
        if (profile == null) return false
        if (prefs.contains("tv_mode_${profile.id}")) return prefs.getBoolean("tv_mode_${profile.id}", false)
        profile.nuvioProfileIndex?.let { idx ->
            if (prefs.contains("tv_mode_nuvio_$idx")) return prefs.getBoolean("tv_mode_nuvio_$idx", false)
        }
        return profile.isTvMode
    }

    fun setProfileTvMode(profile: AddonProfile?, enabled: Boolean, pushCloud: Boolean = true) {
        if (profile == null) return
        val now = System.currentTimeMillis()
        val ed = prefs.edit().putBoolean("tv_mode_${profile.id}", enabled)
        ed.putLong("tv_mode_ts_${profile.id}", now)
        profile.nuvioProfileIndex?.let { idx ->
            ed.putBoolean("tv_mode_nuvio_$idx", enabled)
            ed.putLong("tv_mode_ts_nuvio_$idx", now)
        }
        ed.apply()
        profiles = profiles.map { if (it.id == profile.id) it.copy(isTvMode = enabled) else it }
        if (activeProfileId == profile.id) {
            if (enabled && (selectedTab == 3 || selectedTab == 5)) selectedTab = 0
            loadTvScopedData(profile)
            homeRows = emptyList()
            heroSlides = emptyList()
            recommendedForYou = emptyList()
            recommendedMoviesForYou = emptyList()
            recommendedSeriesForYou = emptyList()
        becauseYouWatchedTitle = null
        becauseYouWatchedItems = emptyList()
            tvChannels = emptyList()
            tvCategories = emptyList()
            tvSportDisciplines = emptyList()
            tvSelectedCategory = "__all__"
            tvSelectedSportDiscipline = TvCatalogOrganizer.SPORT_ALL
            tvSearchQuery = ""
            tvSearchRemoteResults = emptyList()
        }
        persistProfileScopedData()
        if (pushCloud) {
            schedulePushProfileConfig(profiles.firstOrNull { it.id == profile.id } ?: profile.copy(isTvMode = enabled), immediate = true)
        }
        if (activeProfileId == profile.id) {
            viewModelScope.launch { refreshHome() }
        }
    }

    private fun tvPrefKey(profile: AddonProfile?): String =
        profile?.nuvioProfileIndex?.let { "nuvio_$it" } ?: (profile?.id ?: "default")

    private fun loadTvScopedData(profile: AddonProfile?) {
        val tk = tvPrefKey(profile)
        tvFavorites = decodeTvChannels(prefs.getString("tv_favs_$tk", null))
        lastTvChannel = decodeTvChannels(prefs.getString("tv_last_$tk", null)).firstOrNull()
        val rawHist = prefs.getString("tv_search_hist_$tk", null)
        tvRecentSearches = rawHist?.split("\n")?.map { it.trim() }?.filter { it.isNotEmpty() }?.distinct()?.take(10) ?: emptyList()
    }

    fun addTvRecentSearch(q: String) {
        val clean = q.trim()
        if (clean.length < 2) return
        val next = (listOf(clean) + tvRecentSearches.filterNot { it.equals(clean, ignoreCase = true) }).take(10)
        tvRecentSearches = next
        val tk = tvPrefKey(activeProfile)
        prefs.edit().putString("tv_search_hist_$tk", next.joinToString("\n")).apply()
    }

    fun clearTvSearch() {
        tvSearchQuery = ""
        tvSearchRemoteResults = emptyList()
        isSearchingTv = false
    }

    fun epgForChannel(ch: TvChannelItem?): TvChannelEpg? {
        if (ch == null || tvEpgMap.isEmpty()) return null
        return TvEpgService.findEpgForChannel(ch.name, tvEpgMap)
    }

    fun bestLogoForChannel(ch: TvChannelItem): String? {
        TvEpgService.findBestLogoForChannel(ch.name)?.let { return it }
        return ch.logo?.trim()?.takeIf { it.isNotEmpty() }
    }

    fun oqeeBadgeForChannel(ch: TvChannelItem?): TvOqeeBadgeInfo =
        TvEpgService.resolveOqeeBadge(ch)

    fun refreshTvEpg(forceFull: Boolean = true) {
        if (isLoadingTvEpg) return
        viewModelScope.launch {
            isLoadingTvEpg = true
            try {
                // Phase 1 ultra-rapide (TNT FR ~0.2s) puis Phase 2 complète (toutes chaînes FR + Sport + Cinéma)
                if (tvEpgMap.isEmpty()) {
                    val fast = TvEpgService.loadEpg(includeFullCatalog = false)
                    if (fast.isNotEmpty()) tvEpgMap = fast
                }
                if (forceFull) {
                    val full = TvEpgService.loadEpg(includeFullCatalog = true)
                    if (full.isNotEmpty()) tvEpgMap = full
                }
            } finally {
                isLoadingTvEpg = false
            }
        }
    }

    fun zapTvChannel(delta: Int) {
        val list = tvChannels
        if (list.isEmpty()) return
        val cur = activePlayback?.tvChannel ?: lastTvChannel
        val curIdx = if (cur != null) list.indexOfFirst { it.uniqueKey == cur.uniqueKey } else -1
        val nextIdx = if (curIdx < 0) 0 else ((curIdx + delta) % list.size + list.size) % list.size
        openTvChannel(list[nextIdx])
    }

    fun isTvFavorite(ch: TvChannelItem): Boolean = tvFavorites.any { it.uniqueKey == ch.uniqueKey }

    fun toggleTvFavorite(ch: TvChannelItem) {
        val prof = activeProfile ?: return
        val exists = tvFavorites.any { it.uniqueKey == ch.uniqueKey }
        tvFavorites = if (exists) tvFavorites.filterNot { it.uniqueKey == ch.uniqueKey } else listOf(ch) + tvFavorites
        val tk = tvPrefKey(prof)
        prefs.edit().putString("tv_favs_$tk", encodeTvChannels(tvFavorites)).apply()
        schedulePushProfileConfig(prof)
    }

    fun openTvChannel(ch: TvChannelItem) {
        val prof = activeProfile ?: return
        lastTvChannel = ch
        val tk = tvPrefKey(prof)
        prefs.edit().putString("tv_last_$tk", encodeTvChannels(listOf(ch))).apply()
        tvStatusMessage = "Zapping vers ${ch.name}..."
        if (tvEpgMap.isEmpty()) refreshTvEpg(forceFull = true)
        viewModelScope.launch {
            val bases = mutableListOf<String>()
            if (ch.sourceBaseUrl.isNotBlank()) bases.add(ch.sourceBaseUrl)
            (listOf(prof.manifestURL) + prof.extraManifestURLs).forEach { u ->
                val b = StremioClient.baseURL(u)
                if (b.isNotBlank() && !bases.contains(b)) bases.add(b)
            }
            var foundStreams: List<StremioStream> = emptyList()
            for (b in bases) {
                val list = StremioClient.fetchStreams(b, ch.type, ch.id).filter { !it.url.isNullOrBlank() }
                if (list.isNotEmpty()) {
                    foundStreams = StremioClient.filterHealthyStreamsRealtime(list, isLiveTv = true, maxProbe = 8)
                    if (foundStreams.isNotEmpty()) break
                }
            }
            if (foundStreams.isEmpty()) {
                tvStatusMessage = "Aucun flux en direct disponible pour ${ch.name}."
                return@launch
            }
            tvStatusMessage = ""
            activePlayback = PlaybackRequest(
                preview = ch.toMetaPreview(),
                streams = foundStreams,
                startIndex = 0,
                title = ch.name,
                subtitles = emptyList(),
                selectedSubtitle = null,
                episodeId = null,
                episodeTitle = null,
                allEpisodes = emptyList(),
                startAtSeconds = 0.0,
                isLiveTv = true,
                tvChannel = ch
            )
        }
    }

    suspend fun searchTvChannels(query: String): List<TvChannelItem> {
        val prof = activeProfile ?: return emptyList()
        val urls = (listOf(prof.manifestURL) + prof.extraManifestURLs).distinct()
        return StremioClient.searchTvCatalogs(urls, query)
    }

    suspend fun refreshCalendar(force: Boolean = false) {
        val pid = activeProfileId
        val now = System.currentTimeMillis()
        if (!force && calendarEntries.isNotEmpty() && calendarLoadedForProfileId == pid && (now - calendarLoadedAtMs) < 15 * 60_000L) {
            return
        }
        if (isLoadingCalendar) return
        isLoadingCalendar = true
        try {
            val allHistoryItems = watchHistory.map { wp ->
                if (!wp.episodeId.isNullOrBlank() && wp.item.type.equals("movie", true)) {
                    wp.item.copy(type = "series")
                } else wp.item
            }
            val combined = (favorites + allHistoryItems).distinctBy {
                "${if (it.type.equals("movie", true)) "movie" else "series"}:${it.id.substringBefore(":").lowercase()}"
            }
            val followedSeries = combined.filter { !it.type.equals("movie", true) }
            val followedMovies = combined.filter { it.type.equals("movie", true) }
            val list = com.pirateflix.app.ui.CalendarService.loadCalendar(
                followedSeries = followedSeries,
                followedMovies = followedMovies,
                tmdbApiKey = effectiveTmdbApiKey,
                genreWeights = genreAffinityWeights(),
                kidsMode = activeProfileIsKidsMode
            )
            calendarEntries = list
            calendarLoadedAtMs = System.currentTimeMillis()
            calendarLoadedForProfileId = pid
            if (releaseNotificationsEnabled) {
                ReleaseNotificationManager.checkAndNotify(appCtx, prefs, list, isTV)?.let {
                    releaseAlertBanner = it
                }
            }
        } finally {
            isLoadingCalendar = false
        }
    }

    fun testOrCheckReleaseNotifications() {
        viewModelScope.launch {
            if (calendarEntries.isEmpty()) refreshCalendar(force = true)
            releaseAlertBanner = ReleaseNotificationManager.sendTestOrCheck(appCtx, prefs, calendarEntries, isTV)
        }
    }

    val activeBaseURL: String?
        get() = activeProfile?.let { StremioClient.baseURL(it.manifestURL) }

    val effectiveTmdbApiKey: String?
        get() = activeProfile?.tmdbApiKey?.trim()?.takeIf { it.isNotEmpty() }

    val continueWatchingItems: List<WatchProgress>
        get() = deduplicateWatchHistory(
            watchHistory.filter { it.isUpNext || (it.positionSeconds >= 15.0 && it.progressFraction < 0.94) }
        ).filterNot { it.item.needsMetadataRepair && it.item.poster.isNullOrBlank() }

    fun recordUserActivity() {
        lastUserActivityMs = android.os.SystemClock.elapsedRealtime()
    }

    init {
        loadSaved()
        runCatching {
            val am = appCtx.getSystemService(Context.ACCESSIBILITY_SERVICE) as? AccessibilityManager
            accessibilityMgr = am
            refreshTalkBackStatusNow()
            val stListener = AccessibilityManager.AccessibilityStateChangeListener { refreshTalkBackStatusNow() }
            val teListener = AccessibilityManager.TouchExplorationStateChangeListener { refreshTalkBackStatusNow() }
            a11yStateListener = stListener
            a11yTouchListener = teListener
            am?.addAccessibilityStateChangeListener(stListener)
            am?.addTouchExplorationStateChangeListener(teListener)
        }
        // Laisse l'intro animée 60 ips démarrer librement avant de lancer les tâches réseau/sync en arrière-plan !
        viewModelScope.launch {
            if (showIntroNow) delay(280L)
            checkForUpdate(silent = true)
            if (!showProfilePicker && activeProfile != null) {
                launch { refreshHome() }
            }
            if (nuvioEmail != null) {
                launch { syncWithNuvio(pullProfiles = true) }
            }
        }
    }

    private fun loadSaved() {
        profiles = decodeProfiles(prefs.getString("profiles", null)).map { p ->
            val b64 = p.avatarImageBase64
                ?: prefs.getString("avatar_b64_${p.id}", null)?.takeIf { it.isNotBlank() }
                ?: p.nuvioProfileIndex?.let { prefs.getString("avatar_b64_nuvio_$it", null)?.takeIf { s -> s.isNotBlank() } }
            val url = p.avatarImageUrl
                ?: prefs.getString("avatar_url_${p.id}", null)?.takeIf { it.isNotBlank() }
                ?: p.nuvioProfileIndex?.let { prefs.getString("avatar_url_nuvio_$it", null)?.takeIf { s -> s.isNotBlank() } }
            val scopedTmdb = p.tmdbApiKey?.trim()?.takeIf { it.isNotEmpty() }
                ?: prefs.getString("tmdb_key_${p.id}", null)?.trim()?.takeIf { it.isNotEmpty() }
                ?: p.nuvioProfileIndex?.let { prefs.getString("tmdb_key_nuvio_$it", null)?.trim()?.takeIf { s -> s.isNotEmpty() } }
            p.copy(avatarImageBase64 = b64, avatarImageUrl = url, tmdbApiKey = scopedTmdb)
        }
        // Processus inversé sur toutes les versions : d'abord sélection de profil (« Qui est-ce ? » pré-focalisé
        // sur le dernier profil utilisé), puis lancement de l'intro PINCEFLIX avec audio dès le clic sur le profil !
        val savedId = prefs.getString("active_profile_id", null)
        activeProfileId = if (savedId != null && profiles.any { it.id == savedId }) savedId else profiles.firstOrNull()?.id
        showProfilePicker = true
        globalTmdbApiKey = prefs.getString("global_tmdb", "") ?: ""
        traktClientId = prefs.getString("trakt_cid", "") ?: ""
        traktClientSecret = prefs.getString("trakt_csec", "") ?: ""
        simklClientId = prefs.getString("simkl_cid", "") ?: ""
        nuvioEmail = nuvio.loadSession()?.email
        migrateLegacyGlobalSettingsOnce()
        loadProfileScopedData(activeProfileId)
        showIntroNow = false
    }

    private fun profileSettingsKeys(profile: AddonProfile?): List<String> {
        if (profile == null) return listOf("profile_settings_default")
        val out = mutableListOf("profile_settings_${profile.id}")
        profile.nuvioProfileIndex?.let { out.add("profile_settings_nuvio_$it") }
        return out
    }

    private fun profileTitleLangKeys(profile: AddonProfile?): List<String> {
        if (profile == null) return listOf("title_lang_prefs_default")
        val out = mutableListOf("title_lang_prefs_${profile.id}")
        profile.nuvioProfileIndex?.let { out.add("title_lang_prefs_nuvio_$it") }
        return out
    }

    private fun profileTitleAdKeys(profile: AddonProfile?): List<String> {
        if (profile == null) return listOf("title_ad_prefs_default")
        val out = mutableListOf("title_ad_prefs_${profile.id}")
        profile.nuvioProfileIndex?.let { out.add("title_ad_prefs_nuvio_$it") }
        return out
    }

    /**
     * Migration douce unique (v3.57.0) : transfère les anciens réglages globaux UNIQUEMENT vers le profil actif
     * au moment de la mise à jour, afin que tous les autres profils partent sur leurs propres réglages neutres
     * sans jamais copier la langue ou l'accessibilité d'un autre profil !
     */
    private fun migrateLegacyGlobalSettingsOnce() {
        if (prefs.getBoolean("settings_per_profile_migrated_v357", false)) return
        val prof = activeProfile
        if (prof != null) {
            val hasExistingScoped = profileSettingsKeys(prof).any { prefs.contains(it) }
            if (!hasExistingScoped) {
                val obj = JSONObject()
                obj.put("play_intro", prefs.getBoolean("play_intro", true))
                obj.put("intro_sound", prefs.getString("intro_sound", "custom") ?: "custom")
                obj.put("auto_play_first", prefs.getBoolean("auto_play_first", true))
                obj.put("auto_play_next_ep", prefs.getBoolean("auto_play_next_ep", false))
                obj.put("auto_play_short_ep", prefs.getBoolean("auto_play_short_ep", true))
                obj.put("lang_mode", prefs.getString("lang_mode", "vf") ?: "vf")
                obj.put("hp_mode", prefs.getString("hp_mode", "auto") ?: "auto")
                val legacyAutoRead = if (prefs.contains("auto_read_subs_${prof.id}")) {
                    prefs.getBoolean("auto_read_subs_${prof.id}", true)
                } else {
                    prefs.getBoolean("auto_read_subs", true)
                }
                obj.put("auto_read_subs", legacyAutoRead)
                obj.put("sub_read_mode", prefs.getString("sub_read_mode", SubtitleReadMode.NEURAL.id) ?: SubtitleReadMode.NEURAL.id)
                obj.put("sub_speech_rate", prefs.getFloat("sub_speech_rate", 1.05f).toDouble())
                obj.put("neural_tts_voice", prefs.getString("neural_tts_voice", "fr-FR-HenriNeural") ?: "fr-FR-HenriNeural")
                obj.put("neural_tts_volume", prefs.getFloat("neural_tts_volume", 0.65f).coerceIn(0.10f, 1.50f).toDouble())
                obj.put("neural_tts_rate", prefs.getFloat("neural_tts_rate", 1.0f).coerceIn(0.75f, 1.50f).toDouble())
                obj.put("sub_font_scale", prefs.getFloat("sub_font_scale", 1.0f).toDouble())
                obj.put("sub_text_opacity", prefs.getFloat("sub_text_opacity", 1.0f).coerceIn(0.3f, 1.0f).toDouble())
                obj.put("sub_bg_opacity", prefs.getFloat("sub_bg_opacity", 0.0f).coerceIn(0.0f, 1.0f).toDouble())
                obj.put("adapt_to_screen", true)
                obj.put("hide_incompat_quality", true)
                obj.put("max_quality_pref", "auto")
                obj.put("hold_speed_rate", 2.0)
                obj.put("seek_preview_enabled", true)
                obj.put("screensaver_delay_sec", prefs.getInt("screensaver_delay_sec", 300))
                obj.put("poster_card_size", prefs.getString("poster_card_size", PosterCardSize.STANDARD.id) ?: PosterCardSize.STANDARD.id)
                val ed = prefs.edit()
                val rawJson = obj.toString()
                for (sk in profileSettingsKeys(prof)) ed.putString(sk, rawJson)
                prefs.getString("title_lang_prefs_v1", null)?.let { legacyTl ->
                    for (tk in profileTitleLangKeys(prof)) ed.putString(tk, legacyTl)
                }
                prefs.getString("title_ad_prefs_v1", null)?.let { legacyAd ->
                    for (ak in profileTitleAdKeys(prof)) ed.putString(ak, legacyAd)
                }
                ed.putBoolean("settings_per_profile_migrated_v357", true).apply()
                return
            }
        }
        prefs.edit().putBoolean("settings_per_profile_migrated_v357", true).apply()
    }

    fun setThemeChoice(theme: String) {
        val clean = if (theme == "pinceflix") "pinceflix" else "pirateflix"
        appTheme = clean
        com.pirateflix.app.ui.AppBrandTheme.activeTheme = clean
        saveSettings()
    }

    fun pickNextPirateIntroRawIndex(): Int {
        val last = prefs.getInt("pirate_last_intro_idx", 0)
        val pool = listOf(1, 2, 3).filter { it != last }
        val chosen = pool.randomOrNull() ?: 1
        prefs.edit().putInt("pirate_last_intro_idx", chosen).apply()
        return chosen
    }

    private fun loadProfileScopedSettings(profile: AddonProfile?) {
        val raw = profileSettingsKeys(profile).firstNotNullOfOrNull { k ->
            prefs.getString(k, null)?.takeIf { it.isNotBlank() }
        }
        if (raw != null) {
            try {
                val obj = JSONObject(raw)
                val loadedTheme = if (obj.optString("app_theme", "pirateflix") == "pinceflix") "pinceflix" else "pirateflix"
                appTheme = loadedTheme
                com.pirateflix.app.ui.AppBrandTheme.activeTheme = loadedTheme
                playIntroOnLaunch = obj.optBoolean("play_intro", true)
                introSoundMode = IntroSoundMode.fromId(obj.optString("intro_sound", "custom"))
                autoPlayFirstStream = obj.optBoolean("auto_play_first", true)
                autoPlayNextEpisode = obj.optBoolean("auto_play_next_ep", false)
                autoPlayShortEpisodes = obj.optBoolean("auto_play_short_ep", true)
                playbackLanguageMode = PlaybackLanguageMode.fromId(obj.optString("lang_mode", "vf"))
                headphoneAudioMode = HeadphoneAudioMode.fromId(obj.optString("hp_mode", "auto"))
                autoReadSubtitles = obj.optBoolean("auto_read_subs", false)
                cinechatAutoVoice = obj.optBoolean("cinechat_auto_voice", true)
                releaseNotificationsEnabled = obj.optBoolean("release_notifications", false)
                subtitleReadMode = SubtitleReadMode.fromId(obj.optString("sub_read_mode", SubtitleReadMode.NEURAL.id))
                subtitleSpeechRate = obj.optDouble("sub_speech_rate", 1.05).toFloat().coerceIn(0.6f, 2.0f)
                neuralTtsVoice = obj.optString("neural_tts_voice", "fr-FR-HenriNeural").ifBlank { "fr-FR-HenriNeural" }
                neuralTtsVolume = obj.optDouble("neural_tts_volume", 0.65).toFloat().coerceIn(0.10f, 1.50f)
                neuralTtsRate = obj.optDouble("neural_tts_rate", 1.0).toFloat().coerceIn(0.75f, 1.50f)
                subtitleFontScale = obj.optDouble("sub_font_scale", 1.0).toFloat().coerceIn(0.8f, 2.0f)
                subtitleTextOpacity = obj.optDouble("sub_text_opacity", 1.0).toFloat().coerceIn(0.3f, 1.0f)
                subtitleBgOpacity = obj.optDouble("sub_bg_opacity", 0.0).toFloat().coerceIn(0.0f, 1.0f)
                adaptToScreen = obj.optBoolean("adapt_to_screen", true)
                hideIncompatibleQuality = obj.optBoolean("hide_incompat_quality", true)
                maxQualityPref = obj.optString("max_quality_pref", "auto").ifBlank { "auto" }
                holdSpeedRate = obj.optDouble("hold_speed_rate", 2.0).toFloat().coerceIn(1.0f, 3.0f)
                seekPreviewEnabled = obj.optBoolean("seek_preview_enabled", true)
                screensaverDelaySeconds = obj.optInt("screensaver_delay_sec", 300)
                if (screensaverDelaySeconds <= 0) showScreensaverNow = false
                recordUserActivity()
                posterCardSize = PosterCardSize.fromId(obj.optString("poster_card_size", PosterCardSize.STANDARD.id))
                return
            } catch (_: Exception) {}
        }
        // Profil neuf / non configuré : réglages neutres par défaut (PirateFlix, VF, lecture vocale désactivée, standard)
        appTheme = "pirateflix"
        com.pirateflix.app.ui.AppBrandTheme.activeTheme = "pirateflix"
        playIntroOnLaunch = true
        introSoundMode = IntroSoundMode.CUSTOM
        autoPlayFirstStream = true
        autoPlayNextEpisode = false
        autoPlayShortEpisodes = true
        playbackLanguageMode = PlaybackLanguageMode.VF
        headphoneAudioMode = HeadphoneAudioMode.AUTO
        val k = profile?.id ?: "default"
        autoReadSubtitles = if (prefs.contains("auto_read_subs_$k")) prefs.getBoolean("auto_read_subs_$k", false) else false
        cinechatAutoVoice = true
        subtitleReadMode = SubtitleReadMode.NEURAL
        subtitleSpeechRate = 1.05f
        neuralTtsVoice = "fr-FR-HenriNeural"
        neuralTtsVolume = 0.65f
        neuralTtsRate = 1.0f
        subtitleFontScale = 1.0f
        subtitleTextOpacity = 1.0f
        subtitleBgOpacity = 0.0f
        adaptToScreen = true
        hideIncompatibleQuality = true
        maxQualityPref = "auto"
        holdSpeedRate = 2.0f
        seekPreviewEnabled = true
        screensaverDelaySeconds = 300
        posterCardSize = PosterCardSize.STANDARD
    }

    fun saveSettings(pushCloud: Boolean = true) {
        val prof = activeProfile
        val obj = JSONObject()
        obj.put("app_theme", appTheme)
        obj.put("play_intro", playIntroOnLaunch)
        obj.put("intro_sound", introSoundMode.id)
        obj.put("auto_play_first", autoPlayFirstStream)
        obj.put("auto_play_next_ep", autoPlayNextEpisode)
        obj.put("auto_play_short_ep", autoPlayShortEpisodes)
        obj.put("lang_mode", playbackLanguageMode.id)
        obj.put("hp_mode", headphoneAudioMode.id)
        obj.put("auto_read_subs", autoReadSubtitles)
        obj.put("cinechat_auto_voice", cinechatAutoVoice)
        obj.put("release_notifications", releaseNotificationsEnabled)
        obj.put("sub_read_mode", subtitleReadMode.id)
        obj.put("sub_speech_rate", subtitleSpeechRate.toDouble())
        obj.put("neural_tts_voice", neuralTtsVoice)
        obj.put("neural_tts_volume", neuralTtsVolume.toDouble())
        obj.put("neural_tts_rate", neuralTtsRate.toDouble())
        obj.put("sub_font_scale", subtitleFontScale.toDouble())
        obj.put("sub_text_opacity", subtitleTextOpacity.toDouble())
        obj.put("sub_bg_opacity", subtitleBgOpacity.toDouble())
        obj.put("adapt_to_screen", adaptToScreen)
        obj.put("hide_incompat_quality", hideIncompatibleQuality)
        obj.put("max_quality_pref", maxQualityPref)
        obj.put("hold_speed_rate", holdSpeedRate.toDouble())
        obj.put("seek_preview_enabled", seekPreviewEnabled)
        obj.put("screensaver_delay_sec", screensaverDelaySeconds)
        obj.put("poster_card_size", posterCardSize.id)
        val raw = obj.toString()
        val ed = prefs.edit()
        for (sk in profileSettingsKeys(prof)) ed.putString(sk, raw)
        val k = prof?.id ?: "default"
        ed.putBoolean("auto_read_subs_$k", autoReadSubtitles)
        ed.apply()
        if (pushCloud && prof != null) schedulePushProfileConfig(prof)
    }

    fun saveActiveProfileTmdbKey(key: String, pushCloud: Boolean = true) {
        val prof = activeProfile ?: return
        val clean = key.trim().takeIf { it.isNotEmpty() }
        val ed = prefs.edit()
        if (clean != null) {
            ed.putString("tmdb_key_${prof.id}", clean)
            prof.nuvioProfileIndex?.let { ed.putString("tmdb_key_nuvio_$it", clean) }
        } else {
            ed.remove("tmdb_key_${prof.id}")
            prof.nuvioProfileIndex?.let { ed.remove("tmdb_key_nuvio_$it") }
        }
        ed.apply()
        profiles = profiles.map { p -> if (p.id == prof.id) p.copy(tmdbApiKey = clean) else p }
        persistProfileScopedData()
        if (pushCloud) {
            schedulePushProfileConfig(profiles.firstOrNull { it.id == prof.id } ?: prof.copy(tmdbApiKey = clean))
        }
    }

    fun saveGlobalTmdbKey(key: String) {
        // Strictement redirigé vers le profil actif : la clé TMDB ne se mélange jamais entre profils !
        saveActiveProfileTmdbKey(key)
    }

    fun saveTrackerCredentials(traktId: String? = null, traktSecret: String? = null, simklId: String? = null, pushToNuvio: Boolean = true) {
        val ed = prefs.edit()
        if (traktId != null) { traktClientId = traktId.trim(); ed.putString("trakt_cid", traktClientId) }
        if (traktSecret != null) { traktClientSecret = traktSecret.trim(); ed.putString("trakt_csec", traktClientSecret) }
        if (simklId != null) { simklClientId = simklId.trim(); ed.putString("simkl_cid", simklClientId) }
        ed.apply()
        if (pushToNuvio && nuvioEmail != null) {
            val idx = activeProfile?.nuvioProfileIndex ?: 1
            viewModelScope.launch { nuvio.pushTrackerCredentials(idx, traktClientId, traktClientSecret, simklClientId) }
        }
    }

    private fun loadProfileScopedData(profileId: String?) {
        val k = profileId ?: "default"
        watchHistory = deduplicateWatchHistory(decodeHistory(prefs.getString("hist_$k", null)))
        favorites = decodeFavorites(prefs.getString("favs_$k", null))
        contentRatings = decodeRatings(prefs.getString("ratings_$k", null))
        watchedEpisodeKeys = prefs.getStringSet("watched_eps_$k", emptySet())?.toSet() ?: emptySet()
        val profObj = profiles.firstOrNull { it.id == profileId }
        // Charge TOUS les réglages propres à ce profil (langue VF/VOSTFR, voix HD, sous-titres, lecture, veille, taille d'affiches...)
        loadProfileScopedSettings(profObj)
        traktUsername = trackers.loadTraktUsername(profileId)
        simklUsername = trackers.loadSimklUsername(profileId)
        recommendedForYou = emptyList()
        recommendedMoviesForYou = emptyList()
        recommendedSeriesForYou = emptyList()
        becauseYouWatchedTitle = null
        becauseYouWatchedItems = emptyList()
        recentSearches = try {
            val raw = prefs.getString("recent_searches_$k", null)
            if (raw.isNullOrBlank()) emptyList() else {
                val arr = JSONArray(raw)
                (0 until arr.length()).mapNotNull { arr.optString(it).takeIf { s -> s.isNotBlank() } }
            }
        } catch (_: Exception) { emptyList() }
        loadTvScopedData(profObj)
    }

    private fun persistProfileScopedData() {
        val k = activeProfileId ?: "default"
        prefs.edit()
            .putString("profiles", encodeProfiles(profiles))
            .putString("active_profile_id", activeProfileId)
            .putString("hist_$k", encodeHistory(watchHistory))
            .putString("favs_$k", encodeFavorites(favorites))
            .putString("ratings_$k", encodeRatings(contentRatings))
            .putStringSet("watched_eps_$k", watchedEpisodeKeys)
            .apply()
    }

    private fun titlePrefKeys(item: MetaPreview, canonicalId: String? = null): List<String> {
        val out = mutableListOf<String>()
        fun add(k: String) { if (k.isNotBlank() && !out.contains(k)) out.add(k) }
        if (!canonicalId.isNullOrBlank()) add(canonicalBaseId(canonicalId))
        add(canonicalBaseId(item.id))
        val normTitle = item.name.trim().lowercase()
        if (normTitle.isNotBlank()) add("title:${item.type.lowercase()}:$normTitle")
        return out
    }

    fun preferredLanguageMode(item: MetaPreview, canonicalId: String? = null): PlaybackLanguageMode {
        val fallback = if (item.originalLanguage.equals("ar", ignoreCase = true)) PlaybackLanguageMode.VOSTFR else playbackLanguageMode
        val raw = profileTitleLangKeys(activeProfile).firstNotNullOfOrNull { k ->
            prefs.getString(k, null)?.takeIf { it.isNotBlank() }
        } ?: return fallback
        return try {
            val obj = JSONObject(raw)
            for (k in titlePrefKeys(item, canonicalId)) {
                val v = obj.optString(k, "")
                if (v.isNotBlank()) return PlaybackLanguageMode.fromId(v)
            }
            fallback
        } catch (_: Exception) { fallback }
    }

    fun setPreferredLanguageMode(item: MetaPreview, mode: PlaybackLanguageMode, canonicalId: String? = null) {
        try {
            val keys = profileTitleLangKeys(activeProfile)
            val existing = keys.firstNotNullOfOrNull { k -> prefs.getString(k, null)?.takeIf { it.isNotBlank() } }
            val obj = existing?.let { JSONObject(it) } ?: JSONObject()
            for (k in titlePrefKeys(item, canonicalId)) obj.put(k, mode.id)
            val json = obj.toString()
            val ed = prefs.edit()
            for (k in keys) ed.putString(k, json)
            ed.apply()
            activeProfile?.let { schedulePushProfileConfig(it) }
        } catch (_: Exception) {}
    }

    fun preferredAudioDesc(item: MetaPreview, canonicalId: String? = null): Boolean {
        val raw = profileTitleAdKeys(activeProfile).firstNotNullOfOrNull { k ->
            prefs.getString(k, null)?.takeIf { it.isNotBlank() }
        } ?: return false
        return try {
            val obj = JSONObject(raw)
            for (k in titlePrefKeys(item, canonicalId)) {
                if (obj.has(k)) return obj.optBoolean(k, false)
            }
            false
        } catch (_: Exception) { false }
    }

    fun setPreferredAudioDesc(item: MetaPreview, enabled: Boolean, canonicalId: String? = null) {
        try {
            val keys = profileTitleAdKeys(activeProfile)
            val existing = keys.firstNotNullOfOrNull { k -> prefs.getString(k, null)?.takeIf { it.isNotBlank() } }
            val obj = existing?.let { JSONObject(it) } ?: JSONObject()
            for (k in titlePrefKeys(item, canonicalId)) obj.put(k, enabled)
            val json = obj.toString()
            val ed = prefs.edit()
            for (k in keys) ed.putString(k, json)
            ed.apply()
            activeProfile?.let { schedulePushProfileConfig(it) }
        } catch (_: Exception) {}
    }

    private fun profileLastStreamKeys(profile: AddonProfile?): List<String> {
        if (profile == null) return listOf("last_used_streams_default")
        val out = mutableListOf("last_used_streams_${profile.id}")
        profile.nuvioProfileIndex?.let { out.add("last_used_streams_nuvio_$it") }
        return out
    }

    private fun streamFingerprint(stream: StremioStream): String {
        val u = stream.url?.trim().orEmpty()
        val sig = "${stream.displayName}|${stream.displayDetails}".trim().take(180)
        return if (u.isNotEmpty()) "$u||$sig" else sig
    }

    fun saveLastUsedStream(item: MetaPreview, stream: StremioStream, canonicalId: String? = null) {
        try {
            val keys = profileLastStreamKeys(activeProfile)
            val existing = keys.firstNotNullOfOrNull { k -> prefs.getString(k, null)?.takeIf { it.isNotBlank() } }
            val obj = existing?.let { JSONObject(it) } ?: JSONObject()
            val entry = JSONObject()
                .put("url", stream.url?.trim().orEmpty())
                .put("sig", "${stream.displayName}|${stream.displayDetails}".trim().take(180))
                .put("ts", System.currentTimeMillis())
            for (k in titlePrefKeys(item, canonicalId)) obj.put(k, entry)
            // Limiter à 120 entrées les plus récentes
            if (obj.length() > 140) {
                val allKeys = mutableListOf<Pair<String, Long>>()
                val it = obj.keys()
                while (it.hasNext()) {
                    val kk = it.next()
                    allKeys.add(kk to (obj.optJSONObject(kk)?.optLong("ts", 0L) ?: 0L))
                }
                allKeys.sortedBy { it.second }.take(obj.length() - 120).forEach { (kk, _) -> obj.remove(kk) }
            }
            val json = obj.toString()
            val ed = prefs.edit()
            for (k in keys) ed.putString(k, json)
            ed.apply()
        } catch (_: Exception) {}
    }

    fun isLastUsedStream(item: MetaPreview, stream: StremioStream, canonicalId: String? = null): Boolean {
        val raw = profileLastStreamKeys(activeProfile).firstNotNullOfOrNull { k ->
            prefs.getString(k, null)?.takeIf { it.isNotBlank() }
        } ?: return false
        return try {
            val obj = JSONObject(raw)
            val stUrl = stream.url?.trim().orEmpty()
            val stSig = "${stream.displayName}|${stream.displayDetails}".trim().take(180)
            for (k in titlePrefKeys(item, canonicalId)) {
                val e = obj.optJSONObject(k) ?: continue
                val savedUrl = e.optString("url", "")
                val savedSig = e.optString("sig", "")
                if (stUrl.isNotEmpty() && savedUrl == stUrl) return true
                if (stSig.isNotEmpty() && savedSig == stSig) return true
            }
            false
        } catch (_: Exception) { false }
    }

    // MARK: - Navigation

    fun openDetail(preview: MetaPreview, resumeEpId: String? = null, originKey: String? = null) {
        if (activeDetailPreview == null) {
            openedDetailFromRandom = (selectedTab == 3)
        }
        if (originKey != null) lastOpenedOriginKey = originKey
        pendingReturnToContinueWatchingPreview = null
        activeDetailPreview = preview
        activeDetailResumeEpId = resumeEpId
    }

    /** 1er Retour depuis le lecteur vidéo -> revient TOUJOURS sur la fiche détail du titre exact regardé (jamais un autre titre ni l'accueil). */
    fun exitPlaybackToDetail(preview: MetaPreview, episodeId: String?, isLiveTv: Boolean) {
        activePlayback = null
        recordUserActivity()
        if (!isLiveTv) {
            activeDetailPreview = preview
            activeDetailResumeEpId = episodeId
            pendingReturnToContinueWatchingPreview = preview
        } else {
            triggerRestoreFocus()
        }
    }

    private fun focusItemInContinueWatching(target: MetaPreview): Boolean {
        val cwList = continueWatchingItems
        if (cwList.isEmpty()) return false
        val targetBase = canonicalBaseId(target.id)
        val targetNorm = if (looksLikeRawId(target.name)) "" else normalizeTitle(target.name)
        val foundIdx = cwList.indexOfFirst { entry ->
            canonicalBaseId(entry.item.id) == targetBase ||
                (targetNorm.isNotEmpty() && !looksLikeRawId(entry.item.name) && normalizeTitle(entry.item.name) == targetNorm)
        }
        val idx = if (foundIdx >= 0) foundIdx else 0
        selectedTab = 0
        lastOpenedOriginKey = "cw::${cwList[idx].item.uniqueKey}"
        focusCwTargetIdx = idx
        focusCwTargetNonce++
        return true
    }

    fun closeDetail() {
        val fromRandom = openedDetailFromRandom || selectedTab == 3
        openedDetailFromRandom = false
        val watched = pendingReturnToContinueWatchingPreview
        pendingReturnToContinueWatchingPreview = null
        activeDetailPreview = null
        activeDetailResumeEpId = null
        if (fromRandom) {
            selectedTab = 3
            focusRandomRollNonce++
            return
        }
        if (watched != null && focusItemInContinueWatching(watched)) {
            return
        }
        restoreFocusNonce++
    }

    fun openPerson(person: CastMember, originKey: String? = null) {
        if (originKey != null) lastOpenedOriginKey = originKey
        activeDetailPreview = null
        activeDetailResumeEpId = null
        activePerson = person
    }

    fun closePerson() {
        activePerson = null
        restoreFocusNonce++
    }

    fun triggerRestoreFocus() {
        restoreFocusNonce++
    }

    fun returnToHome() {
        val playedPreview = activePlayback?.takeIf { it.tvChannel == null }?.preview ?: activeDetailPreview
        pendingReturnToContinueWatchingPreview = null
        activePlayback = null
        activeDetailPreview = null
        activeDetailResumeEpId = null
        activePerson = null
        activeCollectionRow = null
        selectedTab = 0
        if (playedPreview != null && focusItemInContinueWatching(playedPreview)) {
            return
        }
        restoreFocusNonce++
    }

    fun addRecentSearch(term: String) {
        val clean = term.trim()
        if (clean.length < 2) return
        val updated = (listOf(clean) + recentSearches.filterNot { it.equals(clean, ignoreCase = true) }).take(10)
        recentSearches = updated
        val k = activeProfileId ?: "default"
        prefs.edit().putString("recent_searches_$k", JSONArray(updated).toString()).apply()
        activeProfile?.let { schedulePushProfileConfig(it) }
    }

    fun clearRecentSearches() {
        recentSearches = emptyList()
        val k = activeProfileId ?: "default"
        prefs.edit().remove("recent_searches_$k").apply()
    }

    fun runSearch(explicitQuery: String? = null) {
        val q = (explicitQuery ?: searchQuery).trim()
        if (explicitQuery != null) searchQuery = q
        val base = activeBaseURL ?: return
        if (q.length < 2) return
        addRecentSearch(q)
        viewModelScope.launch {
            isSearching = true
            try {
                val kids = activeProfileIsKidsMode
                val mediaJob = async {
                    val raw = StremioClient.search(base, manifest, q)
                    if (kids) raw.filter { StremioClient.isAllowedInKidsMode(it) } else raw
                }
                val peopleJob = async { StremioClient.searchPeople(q, effectiveTmdbApiKey) }
                searchResults = mediaJob.await()
                searchPeopleResults = peopleJob.await()
            } finally {
                isSearching = false
            }
        }
    }

    // MARK: - Profils & Sources de catalogues

    fun availableCatalogSources(): List<CatalogSourceOption> {
        val out = mutableListOf<CatalogSourceOption>()
        val seenUrls = mutableSetOf<String>()

        // 1) Catalogue Streaming complet (AIOStreams / Films & Séries)
        val streamProf = profiles.firstOrNull { !isProfileTvMode(it) && it.manifestURL.isNotBlank() }
            ?: profiles.firstOrNull { it.manifestURL.isNotBlank() }
        if (streamProf != null) {
            val nonTvExtras = streamProf.extraManifestURLs.filterNot { isLikelyTvManifestUrl(it) }
            out.add(
                CatalogSourceOption(
                    id = "streaming_main",
                    label = "Streaming complet (Films & Séries)",
                    subtitle = "Catalogue principal (${streamProf.name})",
                    manifestUrl = streamProf.manifestURL,
                    extraUrls = nonTvExtras,
                    isTvSource = false
                )
            )
            seenUrls.add(streamProf.manifestURL.trim().lowercase())
        }

        // 2) Catalogue Chaînes TV en direct (profil TV ou addon TV existant)
        val tvProf = profiles.firstOrNull { isProfileTvMode(it) && it.manifestURL.isNotBlank() }
        if (tvProf != null) {
            out.add(
                CatalogSourceOption(
                    id = "tv_live_main",
                    label = "Chaînes TV en direct (Mode TV Freebox)",
                    subtitle = "Catalogue TV (${tvProf.name})",
                    manifestUrl = tvProf.manifestURL,
                    extraUrls = tvProf.extraManifestURLs,
                    isTvSource = true
                )
            )
            seenUrls.add(tvProf.manifestURL.trim().lowercase())
        } else {
            val tvExtraUrl = profiles.flatMap { it.extraManifestURLs }.firstOrNull { isLikelyTvManifestUrl(it) }
            if (tvExtraUrl != null) {
                out.add(
                    CatalogSourceOption(
                        id = "tv_live_main",
                        label = "Chaînes TV en direct (Mode TV Freebox)",
                        subtitle = "Source TV détectée",
                        manifestUrl = tvExtraUrl,
                        extraUrls = listOf(tvExtraUrl),
                        isTvSource = true
                    )
                )
                seenUrls.add(tvExtraUrl.trim().lowercase())
            }
        }

        // 3) Autres sources distinctes présentes sur le compte
        var extraIdx = 1
        for (prof in profiles) {
            val allUrls = listOf(prof.manifestURL) + prof.extraManifestURLs
            for (u in allUrls) {
                val clean = u.trim()
                if (clean.isEmpty() || !seenUrls.add(clean.lowercase())) continue
                val host = runCatching { URL(clean).host }.getOrNull() ?: "Source #$extraIdx"
                val tvLike = isLikelyTvManifestUrl(clean)
                out.add(
                    CatalogSourceOption(
                        id = "extra_$extraIdx",
                        label = if (tvLike) "Source TV ($host)" else "Catalogue additionnel ($host)",
                        subtitle = "Issu du profil ${prof.name}",
                        manifestUrl = clean,
                        extraUrls = listOf(clean),
                        isTvSource = tvLike
                    )
                )
                extraIdx++
            }
        }
        return out
    }

    private fun isLikelyTvManifestUrl(url: String): Boolean {
        val low = url.lowercase()
        return low.contains("iptv") || low.contains("tv") || low.contains("m3u") ||
            low.contains("xtream") || low.contains("live") || low.contains("tnt") || low.contains("freebox")
    }

    private fun getDeletedExtraProfileIds(): MutableSet<String> {
        val raw = prefs.getString("deleted_extra_profile_ids", null) ?: return mutableSetOf()
        return try {
            val a = JSONArray(raw)
            (0 until a.length()).mapNotNull { a.optString(it).takeIf(String::isNotBlank) }.toMutableSet()
        } catch (_: Exception) { mutableSetOf() }
    }

    private fun saveDeletedExtraProfileIds(ids: Set<String>) {
        prefs.edit().putString("deleted_extra_profile_ids", JSONArray(ids.toList()).toString()).apply()
    }

    private fun pushPrimaryExtraProfilesSync() {
        val primary = profiles.firstOrNull { it.nuvioProfileIndex == 1 } ?: return
        schedulePushProfileConfig(primary, immediate = true)
    }

    fun addProfile(
        name: String,
        manifestUrl: String,
        colorHex: String = "#B91C1C",
        extraManifestUrls: List<String> = emptyList(),
        tmdbApiKey: String? = null,
        isTvMode: Boolean = false,
        isKidsMode: Boolean = false,
        avatarImageBase64: String? = null,
        avatarImageUrl: String? = null
    ) {
        val cleanUrl = manifestUrl.trim()
        if (cleanUrl.isEmpty()) return
        val effKids = if (isTvMode) false else isKidsMode
        val cleanTmdb = tmdbApiKey?.trim()?.takeIf { it.isNotEmpty() }
        val cleanB64 = avatarImageBase64?.trim()?.takeIf { it.isNotEmpty() }
        val cleanImgUrl = avatarImageUrl?.trim()?.takeIf { it.isNotEmpty() }
        val p = AddonProfile(
            name = name.trim().ifEmpty { "Nouveau profil" },
            manifestURL = cleanUrl,
            colorHex = colorHex,
            tmdbApiKey = cleanTmdb,
            nuvioProfileIndex = null,
            isTvMode = isTvMode,
            isKidsMode = effKids,
            extraManifestURLs = extraManifestUrls.map { it.trim() }.filter { it.isNotEmpty() }.distinct(),
            avatarImageBase64 = cleanB64,
            avatarImageUrl = cleanImgUrl
        )
        val ed = prefs.edit()
            .putBoolean("tv_mode_${p.id}", isTvMode)
            .putBoolean("kids_mode_${p.id}", effKids)
        if (cleanTmdb != null) ed.putString("tmdb_key_${p.id}", cleanTmdb)
        if (cleanB64 != null) ed.putString("avatar_b64_${p.id}", cleanB64)
        if (cleanImgUrl != null) ed.putString("avatar_url_${p.id}", cleanImgUrl)
        ed.apply()

        profiles = profiles + p
        activeProfileId = p.id
        showProfilePicker = false
        selectedTab = 0
        homeRows = emptyList()
        heroSlides = emptyList()
        loadProfileScopedData(p.id)
        persistProfileScopedData()
        pushPrimaryExtraProfilesSync()
        viewModelScope.launch { refreshHome() }
    }

    fun updateProfileDetails(
        profile: AddonProfile,
        name: String,
        manifestUrl: String,
        extraManifestUrls: List<String>,
        colorHex: String,
        tmdbApiKey: String?,
        isTvMode: Boolean,
        isKidsMode: Boolean,
        avatarImageBase64: String?,
        avatarImageUrl: String?
    ) {
        val cleanName = name.trim().ifEmpty { profile.name }
        val cleanUrl = manifestUrl.trim().ifEmpty { profile.manifestURL }
        val effKids = if (isTvMode) false else isKidsMode
        val cleanTmdb = tmdbApiKey?.trim()?.takeIf { it.isNotEmpty() }
        val cleanB64 = avatarImageBase64?.trim()?.takeIf { it.isNotEmpty() }
        val cleanImgUrl = avatarImageUrl?.trim()?.takeIf { it.isNotEmpty() }
        val cleanExtras = extraManifestUrls.map { it.trim() }.filter { it.isNotEmpty() }.distinct()

        val ed = prefs.edit()
            .putString("custom_name_${profile.id}", cleanName)
            .putBoolean("tv_mode_${profile.id}", isTvMode)
            .putBoolean("kids_mode_${profile.id}", effKids)
        profile.nuvioProfileIndex?.let { idx ->
            ed.putString("custom_name_nuvio_$idx", cleanName)
            ed.putBoolean("tv_mode_nuvio_$idx", isTvMode)
            ed.putBoolean("kids_mode_nuvio_$idx", effKids)
        }
        if (cleanTmdb != null) {
            ed.putString("tmdb_key_${profile.id}", cleanTmdb)
            profile.nuvioProfileIndex?.let { ed.putString("tmdb_key_nuvio_$it", cleanTmdb) }
        } else {
            ed.remove("tmdb_key_${profile.id}")
            profile.nuvioProfileIndex?.let { ed.remove("tmdb_key_nuvio_$it") }
        }
        if (cleanB64 != null) {
            ed.putString("avatar_b64_${profile.id}", cleanB64)
            profile.nuvioProfileIndex?.let { ed.putString("avatar_b64_nuvio_$it", cleanB64) }
        } else {
            ed.remove("avatar_b64_${profile.id}")
            profile.nuvioProfileIndex?.let { ed.remove("avatar_b64_nuvio_$it") }
        }
        if (cleanImgUrl != null) {
            ed.putString("avatar_url_${profile.id}", cleanImgUrl)
            profile.nuvioProfileIndex?.let { ed.putString("avatar_url_nuvio_$it", cleanImgUrl) }
        } else {
            ed.remove("avatar_url_${profile.id}")
            profile.nuvioProfileIndex?.let { ed.remove("avatar_url_nuvio_$it") }
        }
        val isDeletingAvatar = cleanB64 == null && cleanImgUrl == null
        val ts = System.currentTimeMillis()
        ed.putBoolean("avatar_deleted_${profile.id}", isDeletingAvatar)
        ed.putLong("avatar_ts_${profile.id}", ts)
        profile.nuvioProfileIndex?.let {
            ed.putBoolean("avatar_deleted_nuvio_$it", isDeletingAvatar)
            ed.putLong("avatar_ts_nuvio_$it", ts)
        }
        ed.apply()

        val updated = profile.copy(
            name = cleanName,
            manifestURL = cleanUrl,
            extraManifestURLs = cleanExtras,
            colorHex = colorHex.ifBlank { profile.colorHex },
            tmdbApiKey = cleanTmdb,
            isTvMode = isTvMode,
            isKidsMode = effKids,
            avatarImageBase64 = cleanB64,
            avatarImageUrl = cleanImgUrl
        )
        profiles = profiles.map { if (it.id == profile.id) updated else it }
        persistProfileScopedData()
        if (profile.nuvioProfileIndex != null) {
            schedulePushProfileConfig(updated, immediate = true)
        } else {
            pushPrimaryExtraProfilesSync()
        }
        if (activeProfileId == profile.id) {
            homeRows = emptyList()
            heroSlides = emptyList()
            calendarEntries = emptyList()
            calendarLoadedAtMs = 0L
            viewModelScope.launch { refreshHome() }
        }
    }

    fun selectProfile(profile: AddonProfile) {
        val switched = activeProfileId != profile.id
        activeProfileId = profile.id
        loadProfileScopedData(profile.id)
        recordUserActivity()
        if (screensaverDelaySeconds <= 0) showScreensaverNow = false
        showProfilePicker = false
        selectedTab = 0
        if (switched) {
            homeRows = emptyList()
            heroSlides = emptyList()
            randomPickedItem = null
            randomSeenIds.clear()
            randomSeenTitles.clear()
            openedDetailFromRandom = false
        }
        showIntroNow = playIntroOnLaunch
        persistProfileScopedData()
        viewModelScope.launch {
            if (showIntroNow) delay(280L)
            if (nuvioEmail != null) syncAllProfileConfigsWithNuvio()
            refreshHome()
        }
    }

    fun deleteProfile(profile: AddonProfile) {
        profiles = profiles.filterNot { it.id == profile.id }
        if (profile.nuvioProfileIndex == null) {
            val del = getDeletedExtraProfileIds()
            del.add(profile.id)
            saveDeletedExtraProfileIds(del)
            pushPrimaryExtraProfilesSync()
        }
        if (activeProfileId == profile.id) {
            activeProfileId = profiles.firstOrNull()?.id
            loadProfileScopedData(activeProfileId)
        }
        persistProfileScopedData()
    }

    fun updateProfileAvatar(profile: AddonProfile, base64: String?, imageUrl: String? = null, colorHex: String? = null) {
        val cleanB64 = base64?.trim()?.takeIf { it.isNotEmpty() }
        val cleanUrl = imageUrl?.trim()?.takeIf { it.isNotEmpty() }
        val ed = prefs.edit()
        if (cleanB64 != null) {
            ed.putString("avatar_b64_${profile.id}", cleanB64)
            profile.nuvioProfileIndex?.let { ed.putString("avatar_b64_nuvio_$it", cleanB64) }
        } else {
            ed.remove("avatar_b64_${profile.id}")
            profile.nuvioProfileIndex?.let { ed.remove("avatar_b64_nuvio_$it") }
        }
        if (cleanUrl != null) {
            ed.putString("avatar_url_${profile.id}", cleanUrl)
            profile.nuvioProfileIndex?.let { ed.putString("avatar_url_nuvio_$it", cleanUrl) }
        } else {
            ed.remove("avatar_url_${profile.id}")
            profile.nuvioProfileIndex?.let { ed.remove("avatar_url_nuvio_$it") }
        }
        val isDeleting = cleanB64 == null && cleanUrl == null
        val avatarTs = System.currentTimeMillis()
        ed.putBoolean("avatar_deleted_${profile.id}", isDeleting)
        ed.putLong("avatar_ts_${profile.id}", avatarTs)
        profile.nuvioProfileIndex?.let {
            ed.putBoolean("avatar_deleted_nuvio_$it", isDeleting)
            ed.putLong("avatar_ts_nuvio_$it", avatarTs)
        }
        ed.apply()
        profiles = profiles.map { p ->
            if (p.id == profile.id) {
                p.copy(
                    colorHex = colorHex?.takeIf { it.isNotBlank() } ?: p.colorHex,
                    avatarImageBase64 = cleanB64,
                    avatarImageUrl = cleanUrl
                )
            } else p
        }
        persistProfileScopedData()
        schedulePushProfileConfig(profiles.firstOrNull { it.id == profile.id } ?: profile, immediate = true)
    }

    // MARK: - Favoris, Historique & Votes J'aime / Je n'aime pas

    fun isFavorite(item: MetaPreview): Boolean = favorites.any { it.uniqueKey == item.uniqueKey }

    fun toggleFavorite(item: MetaPreview) {
        favorites = if (isFavorite(item)) favorites.filterNot { it.uniqueKey == item.uniqueKey }
        else listOf(item) + favorites
        persistProfileScopedData()
        if (nuvioEmail != null) {
            val idx = activeProfile?.nuvioProfileIndex ?: 1
            val snap = favorites
            viewModelScope.launch { nuvio.pushLibrary(idx, snap) }
        }
    }

    fun ratingOf(item: MetaPreview): ContentRating? {
        contentRatings[item.uniqueKey]?.rating?.let { return it }
        val baseId = canonicalBaseId(item.id)
        val fam = mediaFamily(item.type)
        val norm = if (looksLikeRawId(item.name)) "" else normalizeTitle(item.name)
        return contentRatings.values.firstOrNull { entry ->
            mediaFamily(entry.type) == fam && (
                (baseId.isNotBlank() && canonicalBaseId(entry.itemId) == baseId) ||
                (norm.isNotBlank() && !looksLikeRawId(entry.name) && normalizeTitle(entry.name) == norm)
            )
        }?.rating
    }
    fun isLiked(item: MetaPreview): Boolean = ratingOf(item) == ContentRating.LIKED
    fun isDisliked(item: MetaPreview): Boolean = ratingOf(item) == ContentRating.DISLIKED

    fun setRating(newRating: ContentRating, item: MetaPreview) {
        val key = item.uniqueKey
        val mutable = contentRatings.toMutableMap()
        if (mutable[key]?.rating == newRating) {
            mutable.remove(key)
        } else {
            val g = StremioClient.translateGenres(item.genres).map { it.lowercase() }
            mutable[key] = RatedContentEntry(key, item.id, item.type, item.name, g, newRating)
        }
        contentRatings = mutable
        persistProfileScopedData()
        activeProfile?.let { schedulePushProfileConfig(it) }
        viewModelScope.launch { refreshRecommendations() }
    }

    fun genreAffinityWeights(): Map<String, Double> {
        val w = mutableMapOf<String, Double>()
        for (r in contentRatings.values) {
            val d = if (r.rating == ContentRating.LIKED) 3.5 else -4.0
            r.genres.forEach { w[it] = (w[it] ?: 0.0) + d }
        }
        favorites.forEach { f -> StremioClient.translateGenres(f.genres).forEach { g -> val k = g.lowercase(); w[k] = (w[k] ?: 0.0) + 1.5 } }
        watchHistory.forEach { h -> StremioClient.translateGenres(h.item.genres).forEach { g -> val k = g.lowercase(); w[k] = (w[k] ?: 0.0) + 1.0 } }
        return w
    }

    fun tasteScore(item: MetaPreview, weights: Map<String, Double> = genreAffinityWeights()): Double {
        contentRatings[item.uniqueKey]?.let {
            return if (it.rating == ContentRating.DISLIKED) -1000.0 else 20.0
        }
        var score = 0.0
        for (g in StremioClient.translateGenres(item.genres)) score += weights[g.lowercase()] ?: 0.0
        item.imdbRating?.toDoubleOrNull()?.let { score += (it - 6.0) * 0.7 }
        return score
    }

    fun rankByUserTaste(items: List<MetaPreview>, excludeKeys: Set<String> = emptySet()): List<MetaPreview> {
        val w = genreAffinityWeights()
        val seen = HashSet<String>()
        return items
            .filter { !excludeKeys.contains(it.uniqueKey) && !isDisliked(it) && seen.add(it.uniqueKey) }
            .sortedByDescending { tasteScore(it, w) }
    }

    fun relatedRecommendationsFromCatalog(seed: MetaPreview): List<MetaPreview> {
        val fam = mediaFamily(seed.type)
        val seedBase = canonicalBaseId(seed.id)
        val seedNorm = normalizeTitle(seed.name)
        val stopWords = setOf(
            "the","and","for","with","from","that","this","new","old","big","bad","good","one","two","last","first",
            "dark","king","queen","man","men","woman","girl","boy","day","night","world","life","love","dead","death",
            "war","game","house","home","city","time","story","les","des","une","pour","dans","avec","sans","sur","roi","reine"
        )
        val seedTokens = seed.name.lowercase().split(Regex("[^\\p{L}\\p{N}]+")).filter { it.length >= 4 && it !in stopWords }.toSet()
        val seedGenresEn = seed.genres.map { StremioClient.toCinemetaEnglishGenre(it) }.filter(String::isNotBlank).toSet()
        val seedAnim = "Animation" in seedGenresEn
        val seedKorean = seed.originalLanguage.equals("ko", ignoreCase = true) ||
            seed.genres.any { it.contains("k-drama", ignoreCase = true) || it.contains("kdrama", ignoreCase = true) }
        val kidsOnly = activeProfileIsKidsMode
        val seen = mutableSetOf(seed.uniqueKey)
        val scored = mutableListOf<Pair<MetaPreview, Double>>()
        for (m in homeRows.flatMap { it.items }) {
            if (mediaFamily(m.type) != fam) continue
            if (m.poster.isNullOrBlank() && m.background.isNullOrBlank()) continue
            if (StremioClient.isPoisonedAddonTitle(m.name)) continue
            if (canonicalBaseId(m.id) == seedBase) continue
            val mNorm = normalizeTitle(m.name)
            if (seedNorm.isNotBlank() && mNorm == seedNorm) continue
            if (isDisliked(m) || (kidsOnly && !StremioClient.isAllowedInKidsMode(m))) continue
            if (!seen.add(m.uniqueKey)) continue
            val mGenresEn = m.genres.map { StremioClient.toCinemetaEnglishGenre(it) }.filter(String::isNotBlank).toSet()
            val mAnim = "Animation" in mGenresEn
            if (seedAnim != mAnim) continue
            val mKorean = m.originalLanguage.equals("ko", ignoreCase = true) ||
                m.genres.any { it.contains("k-drama", ignoreCase = true) || it.contains("kdrama", ignoreCase = true) }
            val mTokens = m.name.lowercase().split(Regex("[^\\p{L}\\p{N}]+")).filter { it.length >= 4 && it !in stopWords }.toSet()
            val commonWords = seedTokens.intersect(mTokens).size
            val ovGenres = seedGenresEn.intersect(mGenresEn)
            val specOv = ovGenres.count { it != "Drama" }
            if (seedKorean && !mKorean && specOv < 2) continue
            val qualifies = commonWords > 0
                || (seedKorean && mKorean && ovGenres.isNotEmpty())
                || (seedGenresEn.size >= 2 && ovGenres.size >= 2)
                || (seedGenresEn.size == 1 && specOv >= 1)
            if (!qualifies) continue
            var sc = commonWords * 22.0 + specOv * 11.0 + ovGenres.size * 6.0 + (if (seedKorean && mKorean) 20.0 else 0.0)
            m.imdbRating?.toDoubleOrNull()?.let { sc += it * 0.1 }
            scored.add(m to sc)
        }
        return scored.sortedByDescending { it.second }.map { it.first }.take(16)
    }

    suspend fun refreshRecommendations() {
        val key = effectiveTmdbApiKey
        val liked = contentRatings.values.filter { it.rating == ContentRating.LIKED }.sortedByDescending { it.updatedAtMs }
        fun seedsFor(isMovie: Boolean): List<MetaPreview> {
            val out = mutableListOf<MetaPreview>()
            val seen = mutableSetOf<String>()
            fun addIfMatch(m: MetaPreview) {
                val match = if (isMovie) m.type == "movie" else (m.type == "series" || m.type == "anime")
                if (match && seen.add(m.uniqueKey)) out.add(m)
            }
            liked.forEach { addIfMatch(MetaPreview(it.itemId, it.type, it.name, genres = it.genres)) }
            watchHistory.forEach { addIfMatch(it.item) }
            favorites.forEach { addIfMatch(it) }
            return out.take(3)
        }
        val movieSeeds = seedsFor(isMovie = true)
        val seriesSeeds = seedsFor(isMovie = false)
        // Graine dédiée « Parce que vous avez regardé [Nom] » : dernier titre regardé/terminé, sinon dernier J'aime ou Ma liste
        val primarySeed: MetaPreview? = watchHistory.firstOrNull { !looksLikeRawId(it.item.name) && !StremioClient.isPoisonedAddonTitle(it.item.name) }?.item
            ?: liked.firstOrNull { !StremioClient.isPoisonedAddonTitle(it.name) }?.let { MetaPreview(it.itemId, it.type, it.name, genres = it.genres) }
            ?: favorites.firstOrNull { !looksLikeRawId(it.name) && !StremioClient.isPoisonedAddonTitle(it.name) }
        val (tmdbMovieRecs, tmdbSeriesRecs, primarySeedRecs) = coroutineScope {
            val mDef = async { movieSeeds.map { s -> async { StremioClient.fetchRecommendations(s, key) } }.awaitAll().flatten() }
            val sDef = async { seriesSeeds.map { s -> async { StremioClient.fetchRecommendations(s, key) } }.awaitAll().flatten() }
            val pDef = async { primarySeed?.let { StremioClient.fetchRecommendations(it, key) } ?: emptyList() }
            Triple(mDef.await(), sDef.await(), pDef.await())
        }
        if (primarySeed != null) {
            val kidsOnly = activeProfileIsKidsMode
            val seedBase = canonicalBaseId(primarySeed.id)
            val seedNorm = normalizeTitle(primarySeed.name)
            val seenP = mutableSetOf(primarySeed.uniqueKey)
            val mergedP = (primarySeedRecs + relatedRecommendationsFromCatalog(primarySeed)).filter { m ->
                canonicalBaseId(m.id) != seedBase &&
                    (seedNorm.isBlank() || normalizeTitle(m.name) != seedNorm) &&
                    !isDisliked(m) &&
                    (!kidsOnly || StremioClient.isAllowedInKidsMode(m)) &&
                    seenP.add(m.uniqueKey)
            }.take(18)
            if (mergedP.isNotEmpty()) {
                becauseYouWatchedTitle = primarySeed.name
                becauseYouWatchedItems = mergedP
            }
        }
        val excluded = (contentRatings.keys + watchHistory.map { it.item.uniqueKey }).toSet()
        val allHome = homeRows.flatMap { it.items }
        val moviePool = tmdbMovieRecs.filter { it.type == "movie" } + allHome.filter { it.type == "movie" }
        val seriesPool = tmdbSeriesRecs.filter { it.type != "movie" } + allHome.filter { it.type != "movie" }

        val rankedMovies = rankByUserTaste(moviePool, excluded).take(32)
        val rankedSeries = rankByUserTaste(seriesPool, excluded).take(32)
        if (rankedMovies.isNotEmpty()) recommendedMoviesForYou = rankedMovies
        if (rankedSeries.isNotEmpty()) recommendedSeriesForYou = rankedSeries

        val blended = mutableListOf<MetaPreview>()
        val n = maxOf(rankedMovies.size, rankedSeries.size)
        for (i in 0 until n) {
            if (i < rankedMovies.size) blended.add(rankedMovies[i])
            if (i < rankedSeries.size) blended.add(rankedSeries[i])
            if (blended.size >= 18) break
        }
        if (blended.isNotEmpty()) recommendedForYou = blended
    }

    private fun normalizeTitle(raw: String): String =
        java.text.Normalizer.normalize(raw, java.text.Normalizer.Form.NFD)
            .replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "")
            .lowercase()
            .filter { it.isLetterOrDigit() }

    private fun looksLikeRawId(raw: String): Boolean {
        val s = raw.trim().lowercase()
        if (s.isEmpty()) return true
        if (s.startsWith("tt") && s.drop(2).all { it.isDigit() }) return true
        if (s.startsWith("tmdb:") || s.startsWith("kitsu:") || s.startsWith("mal:") || s.startsWith("anilist:") || s.startsWith("imdb:")) return true
        if (s.all { it.isDigit() }) return true
        return false
    }

    private fun canonicalBaseId(rawId: String): String {
        val s = rawId.trim()
        val parts = s.split(":")
        if (parts.size >= 3 && parts.last().toIntOrNull() != null && parts[parts.size - 2].toIntOrNull() != null) {
            return parts.dropLast(2).joinToString(":").lowercase()
        }
        return s.lowercase()
    }

    private fun mediaFamily(type: String): String =
        if (type.equals("movie", ignoreCase = true)) "movie" else "series"

    private fun effectiveMediaFamily(entry: WatchProgress): String {
        if (!entry.episodeId.isNullOrBlank() || !entry.episodeTitle.isNullOrBlank()) return "series"
        return mediaFamily(entry.item.type)
    }

    private fun normalizePosterKey(raw: String?): String =
        raw?.substringBefore("?")?.trim()?.lowercase().orEmpty()

    private fun cleanTitleForDedup(raw: String): String {
        if (looksLikeRawId(raw)) return ""
        val stripped = raw.replace(Regex("\\s*[(\\[]\\d{4}[)\\]]"), "")
        return normalizeTitle(stripped)
    }

    private fun deduplicateWatchHistory(list: List<WatchProgress>): List<WatchProgress> {
        val sorted = list.sortedByDescending { it.updatedAtMs }
        val result = mutableListOf<WatchProgress>()
        for (entry in sorted) {
            val fam = effectiveMediaFamily(entry)
            val baseId = canonicalBaseId(entry.item.id)
            val normTitle = cleanTitleForDedup(entry.item.name)
            val posterKey = normalizePosterKey(entry.item.poster)

            val idx = result.indexOfFirst { existing ->
                if (baseId.isNotBlank() && canonicalBaseId(existing.item.id) == baseId) return@indexOfFirst true
                val exPoster = normalizePosterKey(existing.item.poster)
                if (posterKey.isNotBlank() && exPoster.isNotBlank() && posterKey == exPoster) return@indexOfFirst true
                val exTitle = cleanTitleForDedup(existing.item.name)
                effectiveMediaFamily(existing) == fam && normTitle.isNotBlank() && exTitle.isNotBlank() && exTitle == normTitle
            }

            if (idx >= 0) {
                val win = result[idx]
                val w = win.item
                val o = entry.item
                val bestName = if (!looksLikeRawId(w.name) && w.name.isNotBlank()) w.name else if (!looksLikeRawId(o.name)) o.name else w.name
                val bestId = if (w.id.startsWith("tt")) w.id else if (o.id.startsWith("tt")) o.id else w.id
                val metahubFallback = if (bestId.startsWith("tt")) "https://images.metahub.space/poster/medium/$bestId/img" else null
                val bestPoster = w.poster?.takeIf { it.isNotBlank() } ?: o.poster?.takeIf { it.isNotBlank() } ?: metahubFallback
                val bestBg = w.background?.takeIf { it.isNotBlank() } ?: o.background?.takeIf { it.isNotBlank() }
                val mergedItem = w.copy(
                    id = bestId,
                    name = bestName,
                    poster = bestPoster,
                    background = bestBg,
                    description = w.description?.takeIf { it.isNotBlank() } ?: o.description,
                    releaseInfo = w.releaseInfo?.takeIf { it.isNotBlank() } ?: o.releaseInfo,
                    imdbRating = w.imdbRating?.takeIf { it.isNotBlank() } ?: o.imdbRating,
                    genres = if (w.genres.isNotEmpty()) w.genres else o.genres
                )
                result[idx] = win.copy(
                    item = mergedItem,
                    episodeId = win.episodeId ?: entry.episodeId,
                    episodeTitle = win.episodeTitle ?: entry.episodeTitle
                )
            } else {
                val cleanItem = if (entry.item.poster.isNullOrBlank() && entry.item.id.startsWith("tt")) {
                    entry.item.copy(poster = "https://images.metahub.space/poster/medium/${entry.item.id}/img")
                } else entry.item
                result.add(entry.copy(item = cleanItem))
            }
        }
        return result
    }

    fun saveProgress(
        item: MetaPreview,
        episodeId: String?,
        episodeTitle: String?,
        positionSec: Double,
        durationSec: Double,
        canonicalContentId: String? = null
    ) {
        if (positionSec < 5.0 || durationSec < 30.0) return
        val canonId = canonicalContentId?.trim()?.takeIf { it.startsWith("tt") } ?: item.id
        val se = parseSE(episodeId)
        val normEpId = if (episodeId != null && canonId.startsWith("tt") && !episodeId.startsWith("tt") && se != null) {
            "$canonId:${se.first}:${se.second}"
        } else episodeId
        val canonItem = if (canonId != item.id) item.copy(id = canonId) else item
        val entry = WatchProgress(canonItem, normEpId, episodeTitle, positionSec, durationSec, System.currentTimeMillis())
        // Persistance indéfinie du statut « Vu » dès qu'un film ou un épisode atteint >= 90 % :
        // même si l'utilisateur relance ensuite le film depuis le début, la pastille « Vu » reste affichée !
        if (durationSec > 30.0 && (positionSec / durationSec) >= 0.90) {
            if (se != null) {
                watchedEpisodeKeys = watchedEpisodeKeys + watchedKeysFor(canonItem, se.first, se.second, canonId)
            } else if (item.type == "movie") {
                watchedEpisodeKeys = watchedEpisodeKeys + watchedKeysFor(canonItem, 0, 0, canonId)
            }
        }
        val normTitle = if (looksLikeRawId(item.name)) "" else normalizeTitle(item.name)
        val fam = mediaFamily(item.type)
        watchHistory = deduplicateWatchHistory(
            listOf(entry) + watchHistory.filterNot {
                it.item.uniqueKey == item.uniqueKey || it.item.uniqueKey == canonItem.uniqueKey ||
                    (mediaFamily(it.item.type) == fam && canonicalBaseId(it.item.id) == canonicalBaseId(canonItem.id)) ||
                    (normTitle.isNotBlank() && mediaFamily(it.item.type) == fam && !looksLikeRawId(it.item.name) && normalizeTitle(it.item.name) == normTitle)
            }
        ).take(25)
        persistProfileScopedData()
        if (nuvioEmail != null) {
            val idx = activeProfile?.nuvioProfileIndex ?: 1
            viewModelScope.launch { nuvio.pushWatchProgress(idx, entry) }
        }
    }

    fun savedPositionSeconds(
        itemKey: String,
        episodeId: String?,
        alternateIds: List<String> = emptyList(),
        titleHint: String? = null
    ): Double {
        val itemType = itemKey.substringBefore(":")
        val candidateKeys = buildSet {
            add(itemKey)
            alternateIds.filter { it.isNotBlank() }.forEach { alt ->
                add(if (alt.startsWith("movie:") || alt.startsWith("series:")) alt else "$itemType:$alt")
            }
        }
        val normHint = titleHint?.let(::normalizeTitle).orEmpty()
        fun matchesItem(w: WatchProgress): Boolean =
            candidateKeys.contains(w.item.uniqueKey) ||
                (normHint.isNotBlank() && w.item.type == itemType && normalizeTitle(w.item.name) == normHint)

        fun isResumable(w: WatchProgress): Boolean =
            !w.isUpNext &&
                w.positionSeconds > 20.0 &&
                w.progressFraction < 0.90 &&
                (w.durationSeconds <= 30.0 || w.positionSeconds < w.durationSeconds - 20.0)

        val targetSE = parseSE(episodeId)
        if (episodeId != null) {
            watchHistory.firstOrNull { it.episodeId == episodeId }?.let {
                return if (isResumable(it)) it.positionSeconds else 0.0
            }
            if (targetSE != null) {
                watchHistory.firstOrNull {
                    matchesItem(it) && parseSE(it.episodeId) == targetSE
                }?.let { return if (isResumable(it)) it.positionSeconds else 0.0 }
            }
        }
        val m = watchHistory.firstOrNull { matchesItem(it) && it.episodeId == episodeId }
        return if (m != null && isResumable(m)) m.positionSeconds else 0.0
    }

    private fun watchedKeysFor(item: MetaPreview, season: Int, episode: Int, canonicalId: String? = null): List<String> {
        val out = mutableListOf<String>()
        val base = canonicalBaseId(item.id)
        if (base.isNotBlank()) out.add("$base:$season:$episode")
        val c = canonicalId?.trim()?.takeIf { it.isNotBlank() }?.let(::canonicalBaseId)
        if (!c.isNullOrBlank() && c != base) out.add("$c:$season:$episode")
        val norm = cleanTitleForDedup(item.name)
        if (norm.isNotBlank()) out.add("title:$norm:$season:$episode")
        return out
    }

    fun isEpisodeWatched(item: MetaPreview, season: Int?, episode: Int?, canonicalId: String? = null): Boolean {
        if (season == null || episode == null) return false
        return watchedKeysFor(item, season, episode, canonicalId).any { watchedEpisodeKeys.contains(it) }
    }

    fun queueNextEpisodeInContinueWatching(item: MetaPreview, nextEp: VideoEpisode, canonicalContentId: String? = null) {
        val canonId = canonicalContentId?.trim()?.takeIf { it.startsWith("tt") } ?: item.id
        val s = nextEp.season ?: 1
        val e = nextEp.episode ?: 1
        val epId = if (canonId.startsWith("tt")) "$canonId:$s:$e" else nextEp.id
        val epLabel = "À suivre • S%02dE%02d".format(s, e)
        val canonItem = if (canonId != item.id) item.copy(id = canonId) else item
        val entry = WatchProgress(canonItem, epId, epLabel, 16.0, 1800.0, System.currentTimeMillis(), isUpNext = true)
        val normTitle = if (looksLikeRawId(item.name)) "" else normalizeTitle(item.name)
        val fam = mediaFamily(item.type)
        watchHistory = deduplicateWatchHistory(
            listOf(entry) + watchHistory.filterNot {
                it.item.uniqueKey == item.uniqueKey || it.item.uniqueKey == canonItem.uniqueKey ||
                    (mediaFamily(it.item.type) == fam && canonicalBaseId(it.item.id) == canonicalBaseId(canonItem.id)) ||
                    (normTitle.isNotBlank() && mediaFamily(it.item.type) == fam && !looksLikeRawId(it.item.name) && normalizeTitle(it.item.name) == normTitle)
            }
        ).take(25)
        persistProfileScopedData()
        if (nuvioEmail != null) {
            val idx = activeProfile?.nuvioProfileIndex ?: 1
            viewModelScope.launch { nuvio.pushWatchProgress(idx, entry) }
        }
    }

    fun markEpisodeWatched(item: MetaPreview, episode: VideoEpisode, allEpisodes: List<VideoEpisode>, canonicalContentId: String? = null) {
        val s = episode.season ?: 1
        val e = episode.episode ?: 1
        watchedEpisodeKeys = watchedEpisodeKeys + watchedKeysFor(item, s, e, canonicalContentId)
        val canonId = canonicalContentId?.trim()?.takeIf { it.startsWith("tt") } ?: item.id
        val epId = if (canonId.startsWith("tt")) "$canonId:$s:$e" else episode.id
        val canonItem = if (canonId != item.id) item.copy(id = canonId) else item
        val completed = WatchProgress(canonItem, epId, "S%02dE%02d".format(s, e), 1790.0, 1800.0, System.currentTimeMillis() - 1000L)
        scrobble("stop", canonItem, epId, 1790.0, 1800.0, canonId)
        if (nuvioEmail != null) {
            val idx = activeProfile?.nuvioProfileIndex ?: 1
            viewModelScope.launch { nuvio.pushWatchProgress(idx, completed) }
        }
        val pos = allEpisodes.indexOfFirst { it.id == episode.id }
        if (pos >= 0 && pos + 1 < allEpisodes.size) {
            queueNextEpisodeInContinueWatching(item, allEpisodes[pos + 1], canonicalContentId)
        } else {
            persistProfileScopedData()
        }
    }

    fun unmarkEpisodeWatched(item: MetaPreview, episode: VideoEpisode, canonicalContentId: String? = null) {
        val s = episode.season ?: 1
        val e = episode.episode ?: 1
        watchedEpisodeKeys = watchedEpisodeKeys - watchedKeysFor(item, s, e, canonicalContentId).toSet()
        persistProfileScopedData()
        if (nuvioEmail != null) {
            val idx = activeProfile?.nuvioProfileIndex ?: 1
            val canonId = canonicalContentId?.trim()?.takeIf { it.startsWith("tt") } ?: item.id
            val epId = if (canonId.startsWith("tt")) "$canonId:$s:$e" else episode.id
            val canonItem = if (canonId != item.id) item.copy(id = canonId) else item
            val reset = WatchProgress(canonItem, epId, "S%02dE%02d".format(s, e), 0.0, 1800.0, System.currentTimeMillis())
            viewModelScope.launch { nuvio.pushWatchProgress(idx, reset) }
        }
    }

    fun isInWatchHistory(item: MetaPreview): Boolean {
        val targetBase = canonicalBaseId(item.id)
        return watchHistory.any { canonicalBaseId(it.item.id) == targetBase }
    }

    fun removeFromWatchHistory(item: MetaPreview) {
        val targetBase = canonicalBaseId(item.id)
        val removedEntries = watchHistory.filter { canonicalBaseId(it.item.id) == targetBase }
        watchHistory = watchHistory.filterNot { canonicalBaseId(it.item.id) == targetBase }
        persistProfileScopedData()
        if (nuvioEmail != null && removedEntries.isNotEmpty()) {
            val idx = activeProfile?.nuvioProfileIndex ?: 1
            // durationSeconds = 500 (< 1000) efface uniquement la reprise en cours sans jamais effacer le badge permanent « Déjà vu » !
            val resets = removedEntries.map { entry ->
                entry.copy(positionSeconds = 0.0, durationSeconds = 500.0, updatedAtMs = System.currentTimeMillis(), isUpNext = false)
            }
            viewModelScope.launch { nuvio.pushWatchProgressBatch(idx, resets) }
        }
    }

    fun markSeasonsThroughWatched(item: MetaPreview, targetSeason: Int, allEpisodes: List<VideoEpisode>, canonicalContentId: String? = null) {
        val toMark = allEpisodes.filter { ep ->
            val s = ep.season ?: 1
            !(s == 0 && targetSeason > 0) && s <= targetSeason
        }
        val canonId = canonicalContentId?.trim()?.takeIf { it.startsWith("tt") } ?: item.id
        val canonItem = if (canonId != item.id) item.copy(id = canonId) else item
        val newKeys = watchedEpisodeKeys.toMutableSet()
        val batch = mutableListOf<WatchProgress>()
        val baseMs = System.currentTimeMillis() - (toMark.size + 2) * 1000L
        toMark.forEachIndexed { offset, ep ->
            val s = ep.season ?: 1
            val e = ep.episode ?: 1
            newKeys.addAll(watchedKeysFor(item, s, e, canonicalContentId))
            val epId = if (canonId.startsWith("tt")) "$canonId:$s:$e" else ep.id
            batch.add(WatchProgress(canonItem, epId, "S%02dE%02d".format(s, e), 1790.0, 1800.0, baseMs + offset * 1000L))
        }
        watchedEpisodeKeys = newKeys
        if (nuvioEmail != null && batch.isNotEmpty()) {
            val idx = activeProfile?.nuvioProfileIndex ?: 1
            viewModelScope.launch { nuvio.pushWatchProgressBatch(idx, batch) }
        }
        val nextEp = allEpisodes.firstOrNull { (it.season ?: 0) > targetSeason }
        if (nextEp != null) {
            queueNextEpisodeInContinueWatching(item, nextEp, canonicalContentId)
        } else {
            // Série terminée : marquer aussi la série complète (0:0) pour afficher la pastille « Vu » sur les affiches !
            watchedEpisodeKeys = watchedEpisodeKeys + watchedKeysFor(item, 0, 0, canonicalContentId)
            watchHistory = watchHistory.filterNot { canonicalBaseId(it.item.id) == canonicalBaseId(canonId) }
            persistProfileScopedData()
        }
    }

    fun isMediaWatched(item: MetaPreview, canonicalId: String? = null): Boolean {
        return watchedKeysFor(item, 0, 0, canonicalId).any { watchedEpisodeKeys.contains(it) }
    }

    fun markMovieWatched(item: MetaPreview, canonicalContentId: String? = null) {
        watchedEpisodeKeys = watchedEpisodeKeys + watchedKeysFor(item, 0, 0, canonicalContentId)
        val canonId = canonicalContentId?.trim()?.takeIf { it.startsWith("tt") } ?: item.id
        val canonItem = if (canonId != item.id) item.copy(id = canonId) else item
        val completed = WatchProgress(canonItem, null, null, 6500.0, 6600.0, System.currentTimeMillis())
        watchHistory = watchHistory.filterNot { canonicalBaseId(it.item.id) == canonicalBaseId(canonId) }
        scrobble("stop", canonItem, null, 6500.0, 6600.0, canonId)
        persistProfileScopedData()
        if (nuvioEmail != null) {
            val idx = activeProfile?.nuvioProfileIndex ?: 1
            viewModelScope.launch { nuvio.pushWatchProgress(idx, completed) }
        }
    }

    fun unmarkMovieWatched(item: MetaPreview, canonicalContentId: String? = null) {
        watchedEpisodeKeys = watchedEpisodeKeys - watchedKeysFor(item, 0, 0, canonicalContentId).toSet()
        persistProfileScopedData()
        if (nuvioEmail != null) {
            val idx = activeProfile?.nuvioProfileIndex ?: 1
            val canonId = canonicalContentId?.trim()?.takeIf { it.startsWith("tt") } ?: item.id
            val canonItem = if (canonId != item.id) item.copy(id = canonId) else item
            val reset = WatchProgress(canonItem, null, null, 0.0, 6600.0, System.currentTimeMillis())
            viewModelScope.launch { nuvio.pushWatchProgress(idx, reset) }
        }
    }

    fun markSeriesWatched(item: MetaPreview, allEpisodes: List<VideoEpisode>, canonicalContentId: String? = null) {
        val newKeys = watchedEpisodeKeys.toMutableSet()
        newKeys.addAll(watchedKeysFor(item, 0, 0, canonicalContentId))
        val canonId = canonicalContentId?.trim()?.takeIf { it.startsWith("tt") } ?: item.id
        val canonItem = if (canonId != item.id) item.copy(id = canonId) else item
        val batch = mutableListOf<WatchProgress>()
        val baseMs = System.currentTimeMillis() - (allEpisodes.size + 4) * 1000L
        allEpisodes.forEachIndexed { offset, ep ->
            val s = ep.season ?: 1
            val e = ep.episode ?: 1
            newKeys.addAll(watchedKeysFor(item, s, e, canonicalContentId))
            val epId = if (canonId.startsWith("tt")) "$canonId:$s:$e" else ep.id
            batch.add(WatchProgress(canonItem, epId, "S%02dE%02d".format(s, e), 1790.0, 1800.0, baseMs + offset * 1000L))
        }
        batch.add(WatchProgress(canonItem, null, null, 6500.0, 6600.0, System.currentTimeMillis()))
        watchedEpisodeKeys = newKeys
        watchHistory = watchHistory.filterNot { canonicalBaseId(it.item.id) == canonicalBaseId(canonId) }
        persistProfileScopedData()
        if (nuvioEmail != null && batch.isNotEmpty()) {
            val idx = activeProfile?.nuvioProfileIndex ?: 1
            viewModelScope.launch { nuvio.pushWatchProgressBatch(idx, batch) }
        }
    }

    fun unmarkSeasonWatched(item: MetaPreview, season: Int, allEpisodes: List<VideoEpisode>, canonicalContentId: String? = null) {
        val toRemove = mutableSetOf<String>()
        val canonId = canonicalContentId?.trim()?.takeIf { it.startsWith("tt") } ?: item.id
        val canonItem = if (canonId != item.id) item.copy(id = canonId) else item
        val batch = mutableListOf<WatchProgress>()
        allEpisodes.filter { (it.season ?: 1) == season }.forEach { ep ->
            val s = ep.season ?: season
            val e = ep.episode ?: 1
            toRemove.addAll(watchedKeysFor(item, s, e, canonicalContentId))
            val epId = if (canonId.startsWith("tt")) "$canonId:$s:$e" else ep.id
            batch.add(WatchProgress(canonItem, epId, "S%02dE%02d".format(s, e), 0.0, 1800.0, System.currentTimeMillis()))
        }
        watchedEpisodeKeys = watchedEpisodeKeys - toRemove
        persistProfileScopedData()
        if (nuvioEmail != null && batch.isNotEmpty()) {
            val idx = activeProfile?.nuvioProfileIndex ?: 1
            viewModelScope.launch { nuvio.pushWatchProgressBatch(idx, batch) }
        }
    }

    fun markEpisodesThroughWatched(item: MetaPreview, targetEp: VideoEpisode, allEpisodes: List<VideoEpisode>, canonicalContentId: String? = null) {
        val tS = targetEp.season ?: 1
        val tE = targetEp.episode ?: 1
        val toMark = allEpisodes.filter { ep ->
            val s = ep.season ?: 1
            val e = ep.episode ?: 0
            !(s == 0 && tS > 0) && (s < tS || (s == tS && e <= tE))
        }
        val canonId = canonicalContentId?.trim()?.takeIf { it.startsWith("tt") } ?: item.id
        val canonItem = if (canonId != item.id) item.copy(id = canonId) else item
        val newKeys = watchedEpisodeKeys.toMutableSet()
        val batch = mutableListOf<WatchProgress>()
        val baseMs = System.currentTimeMillis() - (toMark.size + 2) * 1000L
        toMark.forEachIndexed { offset, ep ->
            val s = ep.season ?: 1
            val e = ep.episode ?: 1
            newKeys.addAll(watchedKeysFor(item, s, e, canonicalContentId))
            val epId = if (canonId.startsWith("tt")) "$canonId:$s:$e" else ep.id
            batch.add(WatchProgress(canonItem, epId, "S%02dE%02d".format(s, e), 1790.0, 1800.0, baseMs + offset * 1000L))
        }
        watchedEpisodeKeys = newKeys
        if (nuvioEmail != null && batch.isNotEmpty()) {
            val idx = activeProfile?.nuvioProfileIndex ?: 1
            viewModelScope.launch { nuvio.pushWatchProgressBatch(idx, batch) }
        }
        val pos = allEpisodes.indexOfFirst { it.id == targetEp.id }
        if (pos >= 0 && pos + 1 < allEpisodes.size) {
            queueNextEpisodeInContinueWatching(item, allEpisodes[pos + 1], canonicalContentId)
        } else {
            watchedEpisodeKeys = watchedEpisodeKeys + watchedKeysFor(item, 0, 0, canonicalContentId)
            persistProfileScopedData()
        }
    }

    fun markSeasonWatched(item: MetaPreview, season: Int, allEpisodes: List<VideoEpisode>, canonicalContentId: String? = null) {
        val seasonEps = allEpisodes.filter { (it.season ?: 1) == season }
        val lastEp = seasonEps.lastOrNull() ?: return
        val canonId = canonicalContentId?.trim()?.takeIf { it.startsWith("tt") } ?: item.id
        val canonItem = if (canonId != item.id) item.copy(id = canonId) else item
        val newKeys = watchedEpisodeKeys.toMutableSet()
        val batch = mutableListOf<WatchProgress>()
        val baseMs = System.currentTimeMillis() - (seasonEps.size + 2) * 1000L
        seasonEps.forEachIndexed { offset, ep ->
            val s = ep.season ?: season
            val e = ep.episode ?: 1
            newKeys.addAll(watchedKeysFor(item, s, e, canonicalContentId))
            val epId = if (canonId.startsWith("tt")) "$canonId:$s:$e" else ep.id
            batch.add(WatchProgress(canonItem, epId, "S%02dE%02d".format(s, e), 1790.0, 1800.0, baseMs + offset * 1000L))
        }
        watchedEpisodeKeys = newKeys
        if (nuvioEmail != null && batch.isNotEmpty()) {
            val idx = activeProfile?.nuvioProfileIndex ?: 1
            viewModelScope.launch { nuvio.pushWatchProgressBatch(idx, batch) }
        }
        val pos = allEpisodes.indexOfFirst { it.id == lastEp.id }
        if (pos >= 0 && pos + 1 < allEpisodes.size) {
            queueNextEpisodeInContinueWatching(item, allEpisodes[pos + 1], canonicalContentId)
        } else {
            watchedEpisodeKeys = watchedEpisodeKeys + watchedKeysFor(item, 0, 0, canonicalContentId)
            persistProfileScopedData()
        }
    }

    suspend fun refreshWatchProgressQuick() {
        if (nuvioEmail == null) return
        val profIdx = activeProfile?.nuvioProfileIndex ?: 1
        val remote = nuvio.pullWatchProgress(profIdx)
        if (remote.isEmpty()) return
        val latest = mutableMapOf<String, NuvioProgressRow>()
        val watchedMutable = watchedEpisodeKeys.toMutableSet()
        var watchedChanged = false
        for (r in remote) {
            val pos = r.positionMs / 1000.0
            val dur = r.durationMs / 1000.0
            val baseCid = canonicalBaseId(r.contentId)
            val wk = if (r.season != null && r.episode != null) "$baseCid:${r.season}:${r.episode}" else "$baseCid:0:0"
            if (dur > 30.0 && pos / dur >= 0.90) {
                if (watchedMutable.add(wk)) watchedChanged = true
                continue
            }
            if (pos == 0.0 && dur >= 1000.0) {
                if (watchedMutable.remove(wk)) watchedChanged = true
                continue
            }
            if (pos < 5.0 || dur < 30.0 || pos / dur >= 0.95) continue
            val k = "${r.contentType}:${r.contentId}"
            val prev = latest[k]
            if (prev == null || r.lastWatchedMs > prev.lastWatchedMs) latest[k] = r
        }
        if (watchedChanged) {
            watchedEpisodeKeys = watchedMutable
            persistProfileScopedData()
        }
        val merged = watchHistory.toMutableList()
        var changed = false
        for ((key, r) in latest) {
            val pos = r.positionMs / 1000.0
            val dur = r.durationMs / 1000.0
            val epId = if (r.contentType == "series" || r.season != null || r.episode != null) {
                if (r.season != null && r.episode != null) {
                    if (r.videoId.contains(":")) r.videoId else "${r.contentId}:${r.season}:${r.episode}"
                } else r.videoId
            } else null
            val epTitle = if (r.season != null && r.episode != null) "S%02dE%02d".format(r.season, r.episode) else null
            val idx = merged.indexOfFirst { it.item.uniqueKey == key }
            if (idx >= 0) {
                if (r.lastWatchedMs > merged[idx].updatedAtMs + 2000L) {
                    val old = merged[idx]
                    merged[idx] = WatchProgress(old.item, epId ?: old.episodeId, epTitle ?: old.episodeTitle, pos, dur, r.lastWatchedMs)
                    changed = true
                }
            } else {
                val preview = homeRows.flatMap { it.items }.firstOrNull { it.uniqueKey == key }
                    ?: favorites.firstOrNull { it.uniqueKey == key }
                    ?: MetaPreview(id = r.contentId, type = r.contentType, name = r.contentId)
                merged.add(WatchProgress(preview, epId, epTitle, pos, dur, r.lastWatchedMs))
                changed = true
            }
        }
        if (changed) {
            val base = activeBaseURL
            val apiKey = effectiveTmdbApiKey
            val repaired = coroutineScope {
                deduplicateWatchHistory(merged).map { w ->
                    async {
                        if (w.item.needsMetadataRepair) {
                            val fixed = StremioClient.resolveMetaPreview(base, w.item.type, w.item.id, apiKey)
                            if (fixed != null && !fixed.needsMetadataRepair) w.copy(item = fixed) else w
                        } else w
                    }
                }.awaitAll()
            }
            watchHistory = deduplicateWatchHistory(repaired).take(25)
            persistProfileScopedData()
        }
    }

    fun clearWatchHistory() {
        watchHistory = emptyList()
        persistProfileScopedData()
    }

    fun scrobble(
        action: String,
        item: MetaPreview,
        episodeId: String?,
        posSec: Double,
        durSec: Double,
        canonicalContentId: String? = null
    ) {
        if (durSec < 30.0) return
        val pct = (posSec / durSec) * 100.0
        val pid = activeProfileId
        val canonId = canonicalContentId?.trim()?.takeIf { it.startsWith("tt") } ?: item.id
        val se = parseSE(episodeId)
        val normEpId = if (episodeId != null && canonId.startsWith("tt") && !episodeId.startsWith("tt") && se != null) {
            "$canonId:${se.first}:${se.second}"
        } else episodeId
        val canonItem = if (canonId != item.id) item.copy(id = canonId) else item
        viewModelScope.launch {
            trackers.scrobble(action, canonItem, normEpId, pct, traktClientId, simklClientId, pid)
        }
    }

    // MARK: - Accueil & Catalogues

    suspend fun refreshHome() {
        val prof = activeProfile ?: return
        if (isProfileTvMode(prof)) {
            refreshTvHome(prof)
            return
        }
        isLoadingHome = true
        errorMessage = null
        try {
            val loaded = StremioClient.fetchManifest(prof.manifestURL)
            if (loaded == null) {
                errorMessage = "Impossible de charger le manifeste AIOStreams."
                return
            }
            manifest = loaded
            val base = StremioClient.baseURL(prof.manifestURL)
            val maxAddonRows = if (isTV) 10 else 12
            val maxItems = 42
            val visibleCats = loaded.catalogs
                .filter { it.isHomeVisible && (it.type == "movie" || it.type == "series" || it.type == "anime") }
                .filterNot { StremioClient.shouldExcludeHomeCatalog(StremioClient.translateCatalogTitle(it.name, it.type), it.id) }
                .take(maxAddonRows)
            val kids = activeProfileIsKidsMode
            var builtInRows: List<HomeRow> = emptyList()
            var addonRows: List<HomeRow> = emptyList()
            var top10M: List<MetaPreview> = emptyList()
            var top10S: List<MetaPreview> = emptyList()
            coroutineScope {
                val builtInDeferred = async { StremioClient.fetchBuiltInHomeRows(effectiveTmdbApiKey, maxItems, kidsMode = kids) }
                val top10MDeferred = async { StremioClient.fetchTop10France("movie", effectiveTmdbApiKey, kidsMode = kids) }
                val top10SDeferred = async { StremioClient.fetchTop10France("series", effectiveTmdbApiKey, kidsMode = kids) }
                val addonDeferred = async {
                    if (kids) emptyList()
                    else visibleCats.mapIndexed { idx, cat ->
                        async {
                            val title = StremioClient.translateCatalogTitle(cat.name, cat.type)
                            if (StremioClient.shouldExcludeHomeCatalog(title, cat.id)) return@async null
                            val metas = StremioClient.fetchCatalog(base, cat.type, cat.id).take(maxItems)
                            if (metas.isNotEmpty()) idx to HomeRow(cat.uniqueKey, title, cat.type, metas)
                            else null
                        }
                    }.awaitAll().filterNotNull().sortedBy { it.first }.map { it.second }
                }
                builtInRows = builtInDeferred.await()
                addonRows = addonDeferred.await()
                top10M = top10MDeferred.await()
                top10S = top10SDeferred.await()
            }
            if (top10M.isNotEmpty()) top10FranceMovies = top10M
            if (top10S.isNotEmpty()) top10FranceSeries = top10S
            top10FranceDateIso = StremioClient.todayParisIso()
            val seenTitles = mutableSetOf<String>()
            val merged = mutableListOf<HomeRow>()
            for (r in builtInRows + addonRows) {
                val norm = r.title.lowercase().replace(Regex("[^a-z0-9]+"), "").trim()
                if (norm.isNotEmpty() && seenTitles.add(norm)) {
                    merged.add(r)
                }
            }
            homeRows = merged
            val slides = StremioClient.fetchHeroReleases(effectiveTmdbApiKey, kidsMode = kids)
            heroSlides = if (slides.size >= 4) slides else {
                val seen = slides.map { it.item.uniqueKey }.toMutableSet()
                val extra = merged.flatMap { it.items }.filter { seen.add(it.uniqueKey) }.take(8 - slides.size)
                    .map { HeroSlide(it, if (it.type == "series") "Série à la une" else "Film à la une") }
                slides + extra
            }
            if (nuvioEmail != null) syncWithNuvio(pullProfiles = false)
            if (traktUsername != null) syncTraktNow()
            if (simklUsername != null) syncSimklNow()
            refreshRecommendations()
            if (releaseNotificationsEnabled) {
                viewModelScope.launch { refreshCalendar(force = false) }
            }
        } catch (e: Exception) {
            errorMessage = e.message ?: "Erreur réseau"
        } finally {
            isLoadingHome = false
        }
    }

    suspend fun refreshTop10FranceIfNewDay() {
        val prof = activeProfile ?: return
        if (isProfileTvMode(prof)) return
        val today = StremioClient.todayParisIso()
        if (top10FranceDateIso == today && top10FranceMovies.isNotEmpty() && top10FranceSeries.isNotEmpty()) return
        val kids = activeProfileIsKidsMode
        coroutineScope {
            val dm = async { StremioClient.fetchTop10France("movie", effectiveTmdbApiKey, kidsMode = kids) }
            val ds = async { StremioClient.fetchTop10France("series", effectiveTmdbApiKey, kidsMode = kids) }
            val m = dm.await(); val s = ds.await()
            if (m.isNotEmpty()) top10FranceMovies = m
            if (s.isNotEmpty()) top10FranceSeries = s
            if (m.isNotEmpty() || s.isNotEmpty()) top10FranceDateIso = today
        }
    }

    private suspend fun refreshTvHome(prof: AddonProfile) {
        tvStatusMessage = ""
        errorMessage = null
        // Ne jamais afficher aucun film ni série sur un profil en Mode TV
        homeRows = emptyList()
        heroSlides = emptyList()
        recommendedForYou = emptyList()
        recommendedMoviesForYou = emptyList()
        recommendedSeriesForYou = emptyList()
        becauseYouWatchedTitle = null
        becauseYouWatchedItems = emptyList()
        top10FranceMovies = emptyList()
        top10FranceSeries = emptyList()

        // Affichage INSTANTANÉ (< 30 ms) depuis le cache local si déjà chargé pour ce profil TV !
        val tk = tvPrefKey(prof)
        if (tvChannels.isEmpty()) {
            val cached = withContext(Dispatchers.IO) {
                val raw = prefs.getString("tv_cache_channels_$tk", null) ?: return@withContext null
                val list = decodeTvChannels(raw)
                if (list.isEmpty()) null else TvCatalogOrganizer.organize(list)
            }
            if (cached != null) {
                tvChannels = cached.channels
                tvCategories = cached.categories
                tvSportDisciplines = cached.sportDisciplines
                loadTvScopedData(prof)
            }
        }
        isLoadingTvHome = tvChannels.isEmpty()

        try {
            val urls = (listOf(prof.manifestURL) + prof.extraManifestURLs).distinct()
            val (firstValid, organized) = withContext(Dispatchers.Default) {
                val loadedManifests = coroutineScope {
                    urls.map { u -> async(Dispatchers.IO) { u to StremioClient.fetchManifest(u) } }.awaitAll()
                }
                val firstMf = loadedManifests.firstOrNull { it.second != null }?.second

                val fetchJobs = coroutineScope {
                    val tasks = mutableListOf<kotlinx.coroutines.Deferred<Triple<String, StremioCatalogDef, List<MetaPreview>>>>()
                    for ((mUrl, mf) in loadedManifests) {
                        if (mf == null) continue
                        val base = StremioClient.baseURL(mUrl)
                        val homeVisible = mf.catalogs.filter { it.isHomeVisible }
                        var tvCats = homeVisible.filter { StremioClient.isTvCatalog(it) }
                        if (tvCats.isEmpty()) {
                            tvCats = homeVisible.filter { c ->
                                val low = c.id.lowercase()
                                !low.contains("tmdb") && !low.contains("cinemeta") && !low.contains("trakt")
                            }
                        }
                        tvCats.take(24).forEach { cat ->
                            tasks.add(async(Dispatchers.IO) { Triple(base, cat, StremioClient.fetchCatalog(base, cat.type, cat.id)) })
                        }
                    }
                    tasks.awaitAll()
                }

                val mediaIdRe = Regex("^(tt\\d+|tmdb:\\d+)$", RegexOption.IGNORE_CASE)
                val channelMap = LinkedHashMap<String, TvChannelItem>(512)
                var numCounter = 1

                for ((base, cat, metas) in fetchJobs) {
                    if (metas.isEmpty()) continue
                    val catLabel = cat.name.ifBlank { cat.id }.trim().ifEmpty { "TV en direct" }
                    for (m in metas) {
                        if ((m.type == "movie" || m.type == "series") && mediaIdRe.matches(m.id)) continue
                        val key = "${m.type}:${m.id}"
                        if (!channelMap.containsKey(key)) {
                            channelMap[key] = TvChannelItem(
                                id = m.id,
                                type = m.type,
                                name = m.name,
                                logo = m.poster ?: m.background,
                                category = catLabel,
                                genres = m.genres,
                                channelNumber = numCounter++,
                                sourceBaseUrl = base
                            )
                        }
                    }
                }
                val org = TvCatalogOrganizer.organize(channelMap.values.toList())
                firstMf to org
            }

            if (activeProfileId != prof.id) return
            if (firstValid != null) manifest = firstValid
            tvChannels = organized.channels
            tvCategories = organized.categories
            tvSportDisciplines = organized.sportDisciplines
            if (tvSelectedCategory != "__all__" && tvSelectedCategory != "__favs__" && !tvCategories.contains(tvSelectedCategory)) {
                tvSelectedCategory = "__all__"
            }
            loadTvScopedData(prof)
            if (organized.channels.isNotEmpty()) {
                val snapshot = organized.channels.take(500)
                viewModelScope.launch(Dispatchers.IO) {
                    prefs.edit().putString("tv_cache_channels_$tk", encodeTvChannels(snapshot)).apply()
                }
            }
            refreshTvEpg(forceFull = true)
        } catch (e: Exception) {
            if (tvChannels.isEmpty()) {
                tvStatusMessage = e.message ?: "Erreur lors du chargement des chaînes TV"
            }
        } finally {
            isLoadingTvHome = false
        }
    }

    // MARK: - Nuvio QR & Email Sync

    private fun clearNuvioAccountScopedLocalState() {
        val ed = prefs.edit()
        for (k in prefs.all.keys.toList()) {
            if (k.contains("_nuvio_") || k.startsWith("tv_mode_nuvio_") || k.startsWith("kids_mode_nuvio_") ||
                k.startsWith("tv_mode_ts_nuvio_") || k.startsWith("kids_mode_ts_nuvio_") ||
                k.startsWith("pf_cfg_ts_nuvio_") || k.startsWith("tmdb_key_nuvio_") ||
                k.startsWith("avatar_b64_nuvio_") || k.startsWith("avatar_url_nuvio_") ||
                k.startsWith("avatar_deleted_nuvio_") || k.startsWith("avatar_ts_nuvio_") ||
                k.startsWith("tv_favs_nuvio_") || k.startsWith("tv_last_nuvio_") || k.startsWith("tv_cache_channels_nuvio_")
            ) {
                ed.remove(k)
            }
        }
        // Purger aussi les drapeaux liés aux anciens IDs de profils Nuvio pour zéro fuite vers un autre compte (ex. Fato vs Yanis)
        for (p in profiles.filter { it.nuvioProfileIndex != null }) {
            ed.remove("tv_mode_${p.id}")
            ed.remove("tv_mode_ts_${p.id}")
            ed.remove("kids_mode_${p.id}")
            ed.remove("kids_mode_ts_${p.id}")
            ed.remove("pf_cfg_ts_${p.id}")
        }
        ed.apply()
        profiles = profiles.filter { it.nuvioProfileIndex == null }
        if (profiles.none { it.id == activeProfileId }) {
            activeProfileId = profiles.firstOrNull()?.id
        }
        persistProfileScopedData()
    }

    private fun prepareAccountSwitchIfNeeded(newEmail: String?) {
        val cleanNew = newEmail?.trim()?.lowercase().orEmpty()
        val prev = prefs.getString("last_nuvio_email", null)?.trim()?.lowercase().orEmpty()
        if (cleanNew.isNotEmpty() && prev.isNotEmpty() && prev != cleanNew) {
            clearNuvioAccountScopedLocalState()
        }
        if (cleanNew.isNotEmpty()) {
            prefs.edit().putString("last_nuvio_email", cleanNew).apply()
        }
    }

    fun signInNuvio(email: String, password: String) {
        viewModelScope.launch {
            isSyncingNuvio = true
            nuvioStatus = "Connexion à Nuvio..."
            val res = nuvio.signIn(email, password)
            if (res.isSuccess) {
                val signedEmail = res.getOrNull()?.email
                prepareAccountSwitchIfNeeded(signedEmail)
                nuvioEmail = signedEmail
                nuvioStatus = "Connecté ! Import des profils..."
                syncWithNuvio(pullProfiles = true)
                if (activeProfile != null) { showProfilePicker = false; refreshHome() }
            } else {
                nuvioStatus = "Erreur : ${res.exceptionOrNull()?.message}"
            }
            isSyncingNuvio = false
        }
    }

    fun startNuvioQRLogin() {
        nuvioPollJob?.cancel()
        nuvioStatus = "Génération du QR Code Nuvio..."
        nuvioPollJob = viewModelScope.launch {
            val res = nuvio.startQRLogin(if (isTV) "PirateFlix Android TV" else "PirateFlix Android")
            val qr = res.getOrNull()
            if (qr == null) {
                nuvioStatus = "Erreur QR : ${res.exceptionOrNull()?.message}"
                return@launch
            }
            nuvioQR = qr
            nuvioStatus = "Scannez le QR code ou ouvrez ${qr.verificationURI} (${qr.userCode})"
            repeat(120) {
                delay(maxOf(2, qr.intervalSeconds) * 1000L)
                when (nuvio.pollQRLogin(qr)) {
                    "approved" -> {
                        nuvioStatus = "Autorisation reçue ! Connexion..."
                        val ex = nuvio.exchangeQRLogin(qr)
                        if (ex.isSuccess) {
                            val signedEmail = ex.getOrNull()?.email
                            prepareAccountSwitchIfNeeded(signedEmail)
                            nuvioEmail = signedEmail
                            nuvioQR = null
                            syncWithNuvio(pullProfiles = true)
                            if (activeProfile != null) { showProfilePicker = false; refreshHome() }
                        } else {
                            nuvioStatus = "Échec échange : ${ex.exceptionOrNull()?.message}"
                        }
                        return@launch
                    }
                    "expired", "denied", "cancelled" -> {
                        nuvioQR = null
                        nuvioStatus = "Code Nuvio expiré ou refusé."
                        return@launch
                    }
                }
            }
            nuvioQR = null
            nuvioStatus = "Délai dépassé."
        }
    }

    fun cancelNuvioQR() { nuvioPollJob?.cancel(); nuvioQR = null }
    fun signOutNuvio() {
        cancelNuvioQR()
        nuvio.saveSession(null)
        nuvioEmail = null
        clearNuvioAccountScopedLocalState()
        prefs.edit().remove("last_nuvio_email").apply()
        nuvioStatus = "Déconnecté de Nuvio."
    }

    suspend fun syncWithNuvio(pullProfiles: Boolean) {
        if (nuvioEmail == null) return
        isSyncingNuvio = true
        try {
            if (pullProfiles) {
                val remote = nuvio.pullProfilesWithAddons()
                if (remote.isNotEmpty()) {
                    val palette = listOf("#B91C1C", "#1D4ED8", "#15803D", "#B45309", "#7E22CE", "#334155")
                    val current = profiles.toMutableList()
                    val wasMissingPrimary = current.none { it.nuvioProfileIndex == 1 }
                    for (rp in remote) {
                        val idxMatch = current.indexOfFirst { it.nuvioProfileIndex == rp.profileIndex }
                        val color = rp.avatarColorHex ?: palette[(rp.profileIndex - 1).coerceAtLeast(0) % palette.size]
                        if (idxMatch >= 0) {
                            val ex = current[idxMatch]
                            val keepAvatarUrl = ex.avatarImageUrl?.takeIf { it.isNotBlank() }
                                ?: if (ex.avatarImageBase64.isNullOrBlank()) rp.avatarUrl else null
                            val savedCustomName = prefs.getString("custom_name_nuvio_${rp.profileIndex}", null)?.trim()?.takeIf { it.isNotEmpty() }
                                ?: prefs.getString("custom_name_${ex.id}", null)?.trim()?.takeIf { it.isNotEmpty() }
                            current[idxMatch] = ex.copy(
                                name = savedCustomName ?: rp.name,
                                manifestURL = rp.manifestURL,
                                colorHex = ex.colorHex.takeIf { it.isNotBlank() } ?: color,
                                extraManifestURLs = rp.extraManifestURLs,
                                avatarImageUrl = keepAvatarUrl
                            )
                        } else {
                            val persistedTv = prefs.getBoolean("tv_mode_nuvio_${rp.profileIndex}", false)
                            val savedCustomName = prefs.getString("custom_name_nuvio_${rp.profileIndex}", null)?.trim()?.takeIf { it.isNotEmpty() }
                            val savedB64 = prefs.getString("avatar_b64_nuvio_${rp.profileIndex}", null)?.takeIf { it.isNotBlank() }
                            val savedUrl = prefs.getString("avatar_url_nuvio_${rp.profileIndex}", null)?.takeIf { it.isNotBlank() }
                                ?: if (savedB64.isNullOrBlank()) rp.avatarUrl else null
                            val savedTmdb = prefs.getString("tmdb_key_nuvio_${rp.profileIndex}", null)?.trim()?.takeIf { it.isNotEmpty() }
                            current.add(
                                AddonProfile(
                                    name = savedCustomName ?: rp.name,
                                    manifestURL = rp.manifestURL,
                                    colorHex = color,
                                    tmdbApiKey = savedTmdb,
                                    nuvioProfileIndex = rp.profileIndex,
                                    isTvMode = persistedTv,
                                    extraManifestURLs = rp.extraManifestURLs,
                                    avatarImageBase64 = savedB64,
                                    avatarImageUrl = savedUrl
                                )
                            )
                        }
                    }
                    current.sortBy { it.nuvioProfileIndex ?: 999 }
                    profiles = current
                    // Toujours préserver le dernier profil actif (y compris profils 2, 3 ou profils personnalisés 4+)
                    if (activeProfileId == null || profiles.none { it.id == activeProfileId }) {
                        activeProfileId = profiles.firstOrNull { it.nuvioProfileIndex == 1 }?.id ?: profiles.firstOrNull()?.id
                        loadProfileScopedData(activeProfileId)
                    }
                    persistProfileScopedData()
                }
            }
            // Synchronisation cloud complète de TOUS les profils (Mode TV, Mode Enfant, profils supplémentaires, réglages, avatar...)
            syncAllProfileConfigsWithNuvio()

            // Ne synchroniser l'historique & Ma liste Nuvio que si le profil actif est un profil Nuvio (#1..#3) :
            // les profils supplémentaires créés dans Pinceflix (#4, #5, Enfant, Invité...) gardent un historique 100 % isolé !
            val profIdx = activeProfile?.nuvioProfileIndex
            if (profIdx == null) {
                nuvioStatus = "Synchronisé avec Nuvio (${profiles.size} profils)"
                return
            }
            val creds = nuvio.pullProviderCredentials(profIdx)
            // Clé TMDB strictement isolée au profil actif (jamais partagée entre profils)
            if (activeProfile?.tmdbApiKey.isNullOrBlank() && !creds.tmdbKey.isNullOrBlank()) saveActiveProfileTmdbKey(creds.tmdbKey, pushCloud = false)
            if (traktClientId.isEmpty() && !creds.traktClientId.isNullOrBlank()) saveTrackerCredentials(traktId = creds.traktClientId, pushToNuvio = false)
            if (traktClientSecret.isEmpty() && !creds.traktClientSecret.isNullOrBlank()) saveTrackerCredentials(traktSecret = creds.traktClientSecret, pushToNuvio = false)
            if (simklClientId.isEmpty() && !creds.simklClientId.isNullOrBlank()) saveTrackerCredentials(simklId = creds.simklClientId, pushToNuvio = false)

            // Ma liste isolée par profil
            val remoteLib = nuvio.pullLibrary(profIdx)
            if (remoteLib.isNotEmpty()) favorites = remoteLib

            // Historique isolé par profil avec résolution affiches/titres FR + synchro complète Déjà vu
            val remoteProg = nuvio.pullWatchProgress(profIdx)
            val watchedMutable = watchedEpisodeKeys.toMutableSet()
            val latest = mutableMapOf<String, NuvioProgressRow>()
            val clearedOrFinishedTsByBase = mutableMapOf<String, Long>()
            for (r in remoteProg) {
                val pos = r.positionMs / 1000.0
                val dur = r.durationMs / 1000.0
                val baseCid = canonicalBaseId(r.contentId)
                val wk = if (r.season != null && r.episode != null) "$baseCid:${r.season}:${r.episode}" else "$baseCid:0:0"
                if (dur > 30.0 && pos / dur >= 0.90) {
                    watchedMutable.add(wk)
                    if (r.lastWatchedMs > (clearedOrFinishedTsByBase[baseCid] ?: 0L)) clearedOrFinishedTsByBase[baseCid] = r.lastWatchedMs
                    continue
                }
                if (pos == 0.0 && dur >= 1000.0) {
                    watchedMutable.remove(wk)
                    if (r.lastWatchedMs > (clearedOrFinishedTsByBase[baseCid] ?: 0L)) clearedOrFinishedTsByBase[baseCid] = r.lastWatchedMs
                    continue
                }
                if (pos == 0.0 && dur > 0.0) {
                    if (r.lastWatchedMs > (clearedOrFinishedTsByBase[baseCid] ?: 0L)) clearedOrFinishedTsByBase[baseCid] = r.lastWatchedMs
                    continue
                }
                if (pos < 1.0 || dur < 30.0 || pos / dur >= 0.95) continue
                val key = "${r.contentType}:${r.contentId}"
                val prev = latest[key]
                if (prev == null || r.lastWatchedMs > prev.lastWatchedMs) latest[key] = r
            }
            latest.entries.removeAll { (_, r) ->
                val baseCid = canonicalBaseId(r.contentId)
                (clearedOrFinishedTsByBase[baseCid] ?: 0L) > r.lastWatchedMs + 1500L
            }
            watchedEpisodeKeys = watchedMutable
            val localMap = watchHistory.associateBy { it.item.uniqueKey }
            val catalogMap = (homeRows.flatMap { it.items } + favorites).associateBy { it.uniqueKey }
            val base = activeBaseURL
            val apiKey = effectiveTmdbApiKey
            val resolvedHist = coroutineScope {
                latest.values.map { r ->
                    async {
                        val key = "${r.contentType}:${r.contentId}"
                        val cached = localMap[key]?.item?.takeIf { !it.needsMetadataRepair }
                            ?: catalogMap[key]?.takeIf { !it.needsMetadataRepair }
                            ?: StremioClient.resolveMetaPreview(base, r.contentType, r.contentId, apiKey)
                            ?: MetaPreview(r.contentId, r.contentType, r.contentId)
                        val epId = if (r.season != null && r.episode != null) {
                            if (r.videoId.contains(":")) r.videoId else "${r.contentId}:${r.season}:${r.episode}"
                        } else if (r.contentType == "series") r.videoId else null
                        val epTitle = if (r.season != null && r.episode != null) "S%02dE%02d".format(r.season, r.episode) else null
                        WatchProgress(cached, epId, epTitle, r.positionMs / 1000.0, r.durationMs / 1000.0, r.lastWatchedMs)
                    }
                }.awaitAll()
            }
            // Fusion intelligente : évince toute reprise locale terminée ou supprimée plus récemment sur un autre appareil !
            val keptLocal = watchHistory.filter { h ->
                val baseCid = canonicalBaseId(h.item.id)
                val clearedTs = clearedOrFinishedTsByBase[baseCid] ?: 0L
                if (clearedTs > h.updatedAtMs + 1500L) return@filter false
                h.isUpNext || (h.positionSeconds >= 1.0 && h.durationSeconds > 30.0 && h.progressFraction < 0.90)
            }
            watchHistory = deduplicateWatchHistory(resolvedHist + keptLocal).take(25)
            persistProfileScopedData()
            if (releaseNotificationsEnabled && !activeProfileIsTvMode) {
                viewModelScope.launch { refreshCalendar(force = true) }
            }
            val timeStr = SimpleDateFormat("HH:mm", Locale.FRANCE).format(Date())
            nuvioStatus = "Synchronisé avec Nuvio (${profiles.size} profils • $timeStr)"
        } catch (e: Exception) {
            nuvioStatus = "Synchro Nuvio : ${e.message}"
        } finally {
            isSyncingNuvio = false
        }
    }

    // MARK: - Synchronisation Cloud complète par profil (Mode TV + réglages + clé TMDB + avatar + favoris TV)

    private val profileConfigPushJobs = mutableMapOf<Int, Job>()

    private fun profileConfigUpdatedAtKey(profile: AddonProfile): String =
        profile.nuvioProfileIndex?.let { "pf_cfg_ts_nuvio_$it" } ?: "pf_cfg_ts_${profile.id}"

    private fun getProfileConfigUpdatedAt(profile: AddonProfile): Long =
        prefs.getLong(profileConfigUpdatedAtKey(profile), 0L)

    private fun setProfileConfigUpdatedAt(profile: AddonProfile, ts: Long) {
        val ed = prefs.edit().putLong(profileConfigUpdatedAtKey(profile), ts)
        ed.putLong("pf_cfg_ts_${profile.id}", ts)
        profile.nuvioProfileIndex?.let { ed.putLong("pf_cfg_ts_nuvio_$it", ts) }
        ed.apply()
    }

    private fun getProfileTvModeUpdatedAt(profile: AddonProfile): Long {
        val a = prefs.getLong("tv_mode_ts_${profile.id}", 0L)
        val b = profile.nuvioProfileIndex?.let { prefs.getLong("tv_mode_ts_nuvio_$it", 0L) } ?: 0L
        return maxOf(a, b)
    }

    private fun getProfileKidsModeUpdatedAt(profile: AddonProfile): Long {
        val a = prefs.getLong("kids_mode_ts_${profile.id}", 0L)
        val b = profile.nuvioProfileIndex?.let { prefs.getLong("kids_mode_ts_nuvio_$it", 0L) } ?: 0L
        return maxOf(a, b)
    }

    private fun buildProfileConfigJson(profile: AddonProfile, updatedAtMs: Long): JSONObject {
        val isActive = activeProfileId == profile.id
        val rawSettings = if (isActive) {
            JSONObject()
                .put("play_intro", playIntroOnLaunch)
                .put("intro_sound", introSoundMode.id)
                .put("auto_play_first", autoPlayFirstStream)
                .put("auto_play_next_ep", autoPlayNextEpisode)
                .put("auto_play_short_ep", autoPlayShortEpisodes)
                .put("lang_mode", playbackLanguageMode.id)
                .put("hp_mode", headphoneAudioMode.id)
                .put("auto_read_subs", autoReadSubtitles)
                .put("cinechat_auto_voice", cinechatAutoVoice)
                .put("release_notifications", releaseNotificationsEnabled)
                .put("sub_read_mode", subtitleReadMode.id)
                .put("sub_speech_rate", subtitleSpeechRate.toDouble())
                .put("neural_tts_voice", neuralTtsVoice)
                .put("neural_tts_volume", neuralTtsVolume.toDouble())
                .put("neural_tts_rate", neuralTtsRate.toDouble())
                .put("sub_font_scale", subtitleFontScale.toDouble())
                .put("sub_text_opacity", subtitleTextOpacity.toDouble())
                .put("sub_bg_opacity", subtitleBgOpacity.toDouble())
                .put("adapt_to_screen", adaptToScreen)
                .put("hide_incompat_quality", hideIncompatibleQuality)
                .put("max_quality_pref", maxQualityPref)
                .put("hold_speed_rate", holdSpeedRate.toDouble())
                .put("seek_preview_enabled", seekPreviewEnabled)
                .put("screensaver_delay_sec", screensaverDelaySeconds)
                .put("poster_card_size", posterCardSize.id)
        } else {
            val sStr = profileSettingsKeys(profile).firstNotNullOfOrNull { prefs.getString(it, null) }
            try { if (!sStr.isNullOrBlank()) JSONObject(sStr) else JSONObject() } catch (_: Exception) { JSONObject() }
        }

        val tlRaw = profileTitleLangKeys(profile).firstNotNullOfOrNull { prefs.getString(it, null) }
        val tlObj = try { if (!tlRaw.isNullOrBlank()) JSONObject(tlRaw) else JSONObject() } catch (_: Exception) { JSONObject() }
        val adRaw = profileTitleAdKeys(profile).firstNotNullOfOrNull { prefs.getString(it, null) }
        val adObj = try { if (!adRaw.isNullOrBlank()) JSONObject(adRaw) else JSONObject() } catch (_: Exception) { JSONObject() }

        val tk = tvPrefKey(profile)
        val tvFavList = if (isActive) tvFavorites else decodeTvChannels(prefs.getString("tv_favs_$tk", null))
        val tvFavArr = JSONArray()
        for (ch in tvFavList.take(60)) {
            tvFavArr.put(
                JSONObject()
                    .put("id", ch.id)
                    .put("type", ch.type)
                    .put("name", ch.name)
                    .put("logo", ch.logo ?: "")
                    .put("group", ch.category)
                    .put("sourceBaseUrl", ch.sourceBaseUrl)
            )
        }

        val searches = if (isActive) recentSearches else {
            val rawS = prefs.getString("recent_searches_${profile.id}", null)
            try {
                if (!rawS.isNullOrBlank()) JSONArray(rawS).let { a -> (0 until a.length()).mapNotNull { a.optString(it).takeIf(String::isNotBlank) } }
                else emptyList()
            } catch (_: Exception) { emptyList() }
        }

        val cfg = JSONObject()
        cfg.put("version", 1)
        cfg.put("updatedAtMs", updatedAtMs)
        cfg.put("isTvMode", isProfileTvMode(profile))
        cfg.put("tvModeUpdatedAtMs", getProfileTvModeUpdatedAt(profile).takeIf { it > 0L } ?: updatedAtMs)
        cfg.put("isKidsMode", isProfileKidsMode(profile))
        cfg.put("kidsModeUpdatedAtMs", getProfileKidsModeUpdatedAt(profile).takeIf { it > 0L } ?: updatedAtMs)
        cfg.put("appTheme", rawSettings.optString("app_theme", "pirateflix").ifBlank { "pirateflix" })
        cfg.put("playIntro", rawSettings.optBoolean("play_intro", true))
        cfg.put("introSound", rawSettings.optString("intro_sound", "custom"))
        cfg.put("autoPlayFirst", rawSettings.optBoolean("auto_play_first", true))
        cfg.put("autoPlayNextEpisode", rawSettings.optBoolean("auto_play_next_ep", false))
        cfg.put("autoPlayShortEpisodes", rawSettings.optBoolean("auto_play_short_ep", true))
        cfg.put("langMode", rawSettings.optString("lang_mode", "vf"))
        cfg.put("headphoneAudioMode", rawSettings.optString("hp_mode", "auto"))
        cfg.put("autoReadSubtitles", rawSettings.optBoolean("auto_read_subs", false))
        cfg.put("cinechatAutoVoice", rawSettings.optBoolean("cinechat_auto_voice", true))
        cfg.put("releaseNotifications", rawSettings.optBoolean("release_notifications", false))
        cfg.put("subtitleReadMode", rawSettings.optString("sub_read_mode", SubtitleReadMode.NEURAL.id))
        cfg.put("subtitleSpeechRate", rawSettings.optDouble("sub_speech_rate", 1.05))
        cfg.put("neuralTtsVoice", rawSettings.optString("neural_tts_voice", "fr-FR-HenriNeural"))
        cfg.put("neuralTtsVolume", rawSettings.optDouble("neural_tts_volume", 0.65))
        cfg.put("neuralTtsRate", rawSettings.optDouble("neural_tts_rate", 1.0))
        cfg.put("subtitleFontScale", rawSettings.optDouble("sub_font_scale", 1.0))
        cfg.put("subtitleTextOpacity", rawSettings.optDouble("sub_text_opacity", 1.0))
        cfg.put("subtitleBgOpacity", rawSettings.optDouble("sub_bg_opacity", 0.0))
        cfg.put("adaptToScreen", rawSettings.optBoolean("adapt_to_screen", true))
        cfg.put("hideIncompatibleQuality", rawSettings.optBoolean("hide_incompat_quality", true))
        cfg.put("maxQualityPref", rawSettings.optString("max_quality_pref", "auto"))
        cfg.put("holdSpeedRate", rawSettings.optDouble("hold_speed_rate", 2.0))
        cfg.put("seekPreviewEnabled", rawSettings.optBoolean("seek_preview_enabled", true))
        cfg.put("screensaverDelaySeconds", rawSettings.optInt("screensaver_delay_sec", 300))
        cfg.put("posterCardSize", rawSettings.optString("poster_card_size", PosterCardSize.STANDARD.id))
        cfg.put("tmdbApiKey", profile.tmdbApiKey ?: "")
        cfg.put("customDisplayName", profile.name)
        cfg.put("avatarColorHex", profile.colorHex)
        cfg.put("avatarImageUrl", profile.avatarImageUrl ?: "")
        val b64 = profile.avatarImageBase64?.takeIf { it.length <= 320_000 } ?: ""
        cfg.put("avatarImageBase64", b64)
        val avatarDeleted = profile.nuvioProfileIndex?.let { prefs.getBoolean("avatar_deleted_nuvio_$it", false) }
            ?: prefs.getBoolean("avatar_deleted_${profile.id}", false)
        val avatarTs = profile.nuvioProfileIndex?.let { prefs.getLong("avatar_ts_nuvio_$it", 0L) }
            ?.takeIf { it > 0L } ?: prefs.getLong("avatar_ts_${profile.id}", 0L)
        cfg.put("avatarDeleted", avatarDeleted && b64.isEmpty() && profile.avatarImageUrl.isNullOrBlank())
        cfg.put("avatarUpdatedAtMs", avatarTs)
        cfg.put("titleLangPrefs", tlObj)
        cfg.put("titleAdPrefs", adObj)
        cfg.put("tvFavorites", tvFavArr)
        cfg.put("searchHistory", JSONArray(searches.take(10)))
        val profRatings = if (isActive) contentRatings else decodeRatings(prefs.getString("ratings_${profile.id}", null))
        val ratingsArr = JSONArray()
        for (r in profRatings.values.sortedByDescending { it.updatedAtMs }.take(120)) {
            ratingsArr.put(
                JSONObject()
                    .put("key", r.key)
                    .put("id", r.itemId)
                    .put("type", r.type)
                    .put("name", r.name)
                    .put("genres", JSONArray(r.genres))
                    .put("rating", r.rating.id)
                    .put("ts", r.updatedAtMs)
            )
        }
        cfg.put("contentRatings", ratingsArr)
        if (profile.nuvioProfileIndex == 1) {
            val extrasArr = JSONArray()
            for (ep in profiles.filter { it.nuvioProfileIndex == null }.take(12)) {
                extrasArr.put(
                    JSONObject()
                        .put("id", ep.id)
                        .put("name", ep.name)
                        .put("manifestUrl", ep.manifestURL)
                        .put("extraManifestUrls", JSONArray(ep.extraManifestURLs))
                        .put("colorHex", ep.colorHex)
                        .put("tmdbApiKey", ep.tmdbApiKey ?: "")
                        .put("isTvMode", isProfileTvMode(ep))
                        .put("isKidsMode", isProfileKidsMode(ep))
                        .put("avatarImageUrl", ep.avatarImageUrl ?: "")
                        .put("avatarImageBase64", ep.avatarImageBase64?.takeIf { it.length <= 160_000 } ?: "")
                )
            }
            cfg.put("extraProfiles", extrasArr)
            cfg.put("deletedExtraProfileIds", JSONArray(getDeletedExtraProfileIds().toList()))
        }
        return cfg
    }

    private fun schedulePushProfileConfig(profile: AddonProfile, immediate: Boolean = false) {
        val now = System.currentTimeMillis()
        setProfileConfigUpdatedAt(profile, now)
        if (nuvioEmail == null) return
        val profIdx = profile.nuvioProfileIndex
        if (profIdx == null) {
            pushPrimaryExtraProfilesSync()
            return
        }
        val snapshot = buildProfileConfigJson(profile, now)
        profileConfigPushJobs[profIdx]?.cancel()
        profileConfigPushJobs[profIdx] = viewModelScope.launch {
            if (!immediate) delay(700L)
            try {
                nuvio.pushPirateFlixProfileConfig(profIdx, snapshot)
            } catch (_: Exception) {}
        }
    }

    private fun applyRemoteProfileConfig(profile: AddonProfile, cfg: JSONObject): Boolean {
        val remoteTs = cfg.optLong("updatedAtMs", 0L).takeIf { it > 0L } ?: System.currentTimeMillis()
        val isActive = activeProfileId == profile.id
        val prevTv = isProfileTvMode(profile)
        val prevKids = isProfileKidsMode(profile)
        var needsBackfillPush = false

        val remoteTv = if (cfg.has("isTvMode")) cfg.optBoolean("isTvMode", prevTv) else prevTv
        val remoteTvTs = cfg.optLong("tvModeUpdatedAtMs", remoteTs)
        val localTvTs = getProfileTvModeUpdatedAt(profile)
        val finalTv = if (cfg.has("isTvMode") && (remoteTvTs >= localTvTs || localTvTs == 0L)) remoteTv else prevTv
        if (localTvTs > remoteTvTs && prevTv != remoteTv) needsBackfillPush = true

        val remoteKids = if (cfg.has("isKidsMode")) cfg.optBoolean("isKidsMode", prevKids) else prevKids
        val remoteKidsTs = cfg.optLong("kidsModeUpdatedAtMs", remoteTs)
        val localKidsTs = getProfileKidsModeUpdatedAt(profile)
        val finalKids = if (finalTv) false else if (cfg.has("isKidsMode") && (remoteKidsTs >= localKidsTs || localKidsTs == 0L)) remoteKids else prevKids
        if (localKidsTs > remoteKidsTs && prevKids != remoteKids) needsBackfillPush = true

        val ed = prefs.edit()
        ed.putBoolean("tv_mode_${profile.id}", finalTv)
        ed.putLong("tv_mode_ts_${profile.id}", maxOf(localTvTs, remoteTvTs))
        profile.nuvioProfileIndex?.let {
            ed.putBoolean("tv_mode_nuvio_$it", finalTv)
            ed.putLong("tv_mode_ts_nuvio_$it", maxOf(localTvTs, remoteTvTs))
        }
        ed.putBoolean("kids_mode_${profile.id}", finalKids)
        ed.putLong("kids_mode_ts_${profile.id}", maxOf(localKidsTs, remoteKidsTs))
        profile.nuvioProfileIndex?.let {
            ed.putBoolean("kids_mode_nuvio_$it", finalKids)
            ed.putLong("kids_mode_ts_nuvio_$it", maxOf(localKidsTs, remoteKidsTs))
        }

        val sObj = JSONObject()
        val remoteTheme = cfg.optString("appTheme", "").trim()
        sObj.put("app_theme", if (remoteTheme == "pinceflix") "pinceflix" else "pirateflix")
        sObj.put("play_intro", cfg.optBoolean("playIntro", true))
        sObj.put("intro_sound", cfg.optString("introSound", "custom").ifBlank { "custom" })
        sObj.put("auto_play_first", cfg.optBoolean("autoPlayFirst", true))
        sObj.put("auto_play_next_ep", cfg.optBoolean("autoPlayNextEpisode", false))
        sObj.put("auto_play_short_ep", cfg.optBoolean("autoPlayShortEpisodes", true))
        sObj.put("lang_mode", cfg.optString("langMode", "vf").ifBlank { "vf" })
        sObj.put("hp_mode", cfg.optString("headphoneAudioMode", "auto").ifBlank { "auto" })
        sObj.put("auto_read_subs", cfg.optBoolean("autoReadSubtitles", false))
        sObj.put("cinechat_auto_voice", cfg.optBoolean("cinechatAutoVoice", true))
        sObj.put("release_notifications", cfg.optBoolean("releaseNotifications", false))
        sObj.put("sub_read_mode", cfg.optString("subtitleReadMode", SubtitleReadMode.NEURAL.id).ifBlank { SubtitleReadMode.NEURAL.id })
        sObj.put("sub_speech_rate", cfg.optDouble("subtitleSpeechRate", 1.05))
        sObj.put("neural_tts_voice", cfg.optString("neuralTtsVoice", "fr-FR-HenriNeural").ifBlank { "fr-FR-HenriNeural" })
        sObj.put("neural_tts_volume", cfg.optDouble("neuralTtsVolume", 0.65).coerceIn(0.10, 1.50))
        sObj.put("neural_tts_rate", cfg.optDouble("neuralTtsRate", 1.0).coerceIn(0.75, 1.50))
        sObj.put("sub_font_scale", cfg.optDouble("subtitleFontScale", 1.0).coerceIn(0.8, 2.0))
        sObj.put("sub_text_opacity", cfg.optDouble("subtitleTextOpacity", 1.0).coerceIn(0.3, 1.0))
        sObj.put("sub_bg_opacity", cfg.optDouble("subtitleBgOpacity", 0.0).coerceIn(0.0, 1.0))
        sObj.put("adapt_to_screen", cfg.optBoolean("adaptToScreen", true))
        sObj.put("hide_incompat_quality", cfg.optBoolean("hideIncompatibleQuality", true))
        sObj.put("max_quality_pref", cfg.optString("maxQualityPref", "auto").ifBlank { "auto" })
        sObj.put("hold_speed_rate", cfg.optDouble("holdSpeedRate", 2.0).coerceIn(1.0, 3.0))
        sObj.put("seek_preview_enabled", cfg.optBoolean("seekPreviewEnabled", true))
        sObj.put("screensaver_delay_sec", cfg.optInt("screensaverDelaySeconds", 300))
        sObj.put("poster_card_size", cfg.optString("posterCardSize", PosterCardSize.STANDARD.id).ifBlank { PosterCardSize.STANDARD.id })
        val rawS = sObj.toString()
        for (sk in profileSettingsKeys(profile)) ed.putString(sk, rawS)
        ed.putBoolean("auto_read_subs_${profile.id}", cfg.optBoolean("autoReadSubtitles", false))

        cfg.optJSONObject("titleLangPrefs")?.let { tl ->
            val raw = tl.toString()
            for (k in profileTitleLangKeys(profile)) ed.putString(k, raw)
        }
        cfg.optJSONObject("titleAdPrefs")?.let { ad ->
            val raw = ad.toString()
            for (k in profileTitleAdKeys(profile)) ed.putString(k, raw)
        }

        val remoteTmdb = if (cfg.has("tmdbApiKey")) cfg.optString("tmdbApiKey", "").trim().takeIf { it.isNotEmpty() } else profile.tmdbApiKey
        if (remoteTmdb != null) {
            ed.putString("tmdb_key_${profile.id}", remoteTmdb)
            profile.nuvioProfileIndex?.let { ed.putString("tmdb_key_nuvio_$it", remoteTmdb) }
        } else if (cfg.has("tmdbApiKey")) {
            ed.remove("tmdb_key_${profile.id}")
            profile.nuvioProfileIndex?.let { ed.remove("tmdb_key_nuvio_$it") }
        }

        val localHasAvatar = !profile.avatarImageBase64.isNullOrBlank() || !profile.avatarImageUrl.isNullOrBlank()
        val remoteUrlRaw = if (cfg.has("avatarImageUrl")) cfg.optString("avatarImageUrl", "").trim().takeIf { it.isNotEmpty() } else null
        val remoteB64Raw = if (cfg.has("avatarImageBase64")) cfg.optString("avatarImageBase64", "").trim().takeIf { it.isNotEmpty() } else null
        val remoteHasAvatar = remoteUrlRaw != null || remoteB64Raw != null
        val remoteAvatarDeleted = cfg.optBoolean("avatarDeleted", false)

        val finalAvatarUrl: String?
        val finalAvatarB64: String?
        if (remoteHasAvatar) {
            finalAvatarUrl = remoteUrlRaw
            finalAvatarB64 = remoteB64Raw
            ed.putBoolean("avatar_deleted_${profile.id}", false)
            profile.nuvioProfileIndex?.let { ed.putBoolean("avatar_deleted_nuvio_$it", false) }
        } else if (remoteAvatarDeleted) {
            finalAvatarUrl = null
            finalAvatarB64 = null
            ed.putBoolean("avatar_deleted_${profile.id}", true)
            profile.nuvioProfileIndex?.let { ed.putBoolean("avatar_deleted_nuvio_$it", true) }
        } else if (localHasAvatar) {
            // Protection anti-écrasement : un autre appareil sans photo ne doit JAMAIS effacer la photo choisie ici !
            finalAvatarUrl = profile.avatarImageUrl
            finalAvatarB64 = profile.avatarImageBase64
            needsBackfillPush = true
        } else {
            finalAvatarUrl = profile.avatarImageUrl
            finalAvatarB64 = profile.avatarImageBase64
        }

        if (finalAvatarUrl != null) {
            ed.putString("avatar_url_${profile.id}", finalAvatarUrl)
            profile.nuvioProfileIndex?.let { ed.putString("avatar_url_nuvio_$it", finalAvatarUrl) }
        } else if (remoteHasAvatar || remoteAvatarDeleted) {
            ed.remove("avatar_url_${profile.id}")
            profile.nuvioProfileIndex?.let { ed.remove("avatar_url_nuvio_$it") }
        }
        if (finalAvatarB64 != null) {
            ed.putString("avatar_b64_${profile.id}", finalAvatarB64)
            profile.nuvioProfileIndex?.let { ed.putString("avatar_b64_nuvio_$it", finalAvatarB64) }
        } else if (remoteHasAvatar || remoteAvatarDeleted) {
            ed.remove("avatar_b64_${profile.id}")
            profile.nuvioProfileIndex?.let { ed.remove("avatar_b64_nuvio_$it") }
        }
        val remoteColor = cfg.optString("avatarColorHex", "").trim().takeIf { it.startsWith("#") } ?: profile.colorHex
        val remoteCustomName = cfg.optString("customDisplayName", "").trim().takeIf { it.isNotEmpty() }
        if (remoteCustomName != null) {
            ed.putString("custom_name_${profile.id}", remoteCustomName)
            profile.nuvioProfileIndex?.let { ed.putString("custom_name_nuvio_$it", remoteCustomName) }
        }

        cfg.optJSONArray("contentRatings")?.let { arr ->
            val merged = (if (isActive) contentRatings else decodeRatings(prefs.getString("ratings_${profile.id}", null))).toMutableMap()
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val key = o.optString("key").takeIf { it.isNotBlank() } ?: continue
                val rt = ContentRating.fromId(o.optString("rating")) ?: continue
                val ts = o.optLong("ts", 0L)
                val existing = merged[key]
                if (existing == null || ts >= existing.updatedAtMs) {
                    val g = mutableListOf<String>()
                    val ga = o.optJSONArray("genres") ?: JSONArray()
                    for (j in 0 until ga.length()) ga.optString(j).takeIf { it.isNotBlank() }?.let(g::add)
                    merged[key] = RatedContentEntry(
                        key = key,
                        itemId = o.optString("id", key),
                        type = o.optString("type", "movie"),
                        name = o.optString("name", key),
                        genres = g,
                        rating = rt,
                        updatedAtMs = ts
                    )
                }
            }
            ed.putString("ratings_${profile.id}", encodeRatings(merged))
            if (isActive) contentRatings = merged
        }

        cfg.optJSONArray("tvFavorites")?.let { arr ->
            val list = mutableListOf<TvChannelItem>()
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val id = o.optString("id").takeIf { it.isNotBlank() } ?: continue
                list.add(
                    TvChannelItem(
                        id = id,
                        type = o.optString("type", "tv").ifBlank { "tv" },
                        name = o.optString("name", id).ifBlank { id },
                        logo = o.optString("logo").takeIf { it.isNotBlank() },
                        category = o.optString("group", "Chaînes TV").ifBlank { "Chaînes TV" },
                        sourceBaseUrl = o.optString("sourceBaseUrl", "")
                    )
                )
            }
            val tk = tvPrefKey(profile)
            ed.putString("tv_favs_$tk", encodeTvChannels(list))
            if (isActive) tvFavorites = list
        }

        cfg.optJSONArray("searchHistory")?.let { arr ->
            val list = (0 until arr.length()).mapNotNull { arr.optString(it).trim().takeIf(String::isNotBlank) }.take(10)
            ed.putString("recent_searches_${profile.id}", JSONArray(list).toString())
            if (isActive) recentSearches = list
        }

        ed.apply()
        setProfileConfigUpdatedAt(profile, remoteTs)

        profiles = profiles.map { p ->
            if (p.id == profile.id) {
                p.copy(
                    name = remoteCustomName ?: p.name,
                    colorHex = remoteColor,
                    isTvMode = finalTv,
                    isKidsMode = finalKids,
                    tmdbApiKey = remoteTmdb,
                    avatarImageUrl = finalAvatarUrl,
                    avatarImageBase64 = finalAvatarB64
                )
            } else p
        }

        if (isActive) {
            loadProfileScopedSettings(profiles.firstOrNull { it.id == profile.id } ?: profile)
            if (prevTv != finalTv || prevKids != finalKids) {
                if (finalTv && (selectedTab == 3 || selectedTab == 5)) selectedTab = 0
                homeRows = emptyList()
                heroSlides = emptyList()
                tvChannels = emptyList()
                calendarEntries = emptyList()
                viewModelScope.launch { refreshHome() }
            }
        }
        if (profile.nuvioProfileIndex == 1) {
            val remoteDel = cfg.optJSONArray("deletedExtraProfileIds")
            val delSet = getDeletedExtraProfileIds()
            if (remoteDel != null) {
                for (i in 0 until remoteDel.length()) {
                    remoteDel.optString(i).takeIf(String::isNotBlank)?.let { delSet.add(it) }
                }
                saveDeletedExtraProfileIds(delSet)
            }
            val remoteExtras = cfg.optJSONArray("extraProfiles")
            if (remoteExtras != null) {
                val mergedList = profiles.filterNot { it.nuvioProfileIndex == null && delSet.contains(it.id) }.toMutableList()
                for (i in 0 until remoteExtras.length()) {
                    val eo = remoteExtras.optJSONObject(i) ?: continue
                    val eid = eo.optString("id").trim()
                    val ename = eo.optString("name").trim()
                    val eurl = eo.optString("manifestUrl").trim()
                    if (eid.isEmpty() || ename.isEmpty() || eurl.isEmpty() || delSet.contains(eid)) continue
                    val exArr = eo.optJSONArray("extraManifestUrls")
                    val exList = if (exArr != null) (0 until exArr.length()).mapNotNull { exArr.optString(it).takeIf(String::isNotBlank) } else emptyList()
                    val eTv = eo.optBoolean("isTvMode", false)
                    val eKids = eo.optBoolean("isKidsMode", false)
                    val eTmdb = eo.optString("tmdbApiKey").trim().takeIf { it.isNotEmpty() }
                    val eColor = eo.optString("colorHex", "#1D4ED8").ifBlank { "#1D4ED8" }
                    val eImgUrl = eo.optString("avatarImageUrl").trim().takeIf { it.isNotEmpty() }
                    val eImgB64 = eo.optString("avatarImageBase64").trim().takeIf { it.isNotEmpty() }
                    ed.putBoolean("tv_mode_$eid", eTv)
                    ed.putBoolean("kids_mode_$eid", eKids)
                    if (eTmdb != null) ed.putString("tmdb_key_$eid", eTmdb)
                    if (eImgB64 != null) ed.putString("avatar_b64_$eid", eImgB64)
                    if (eImgUrl != null) ed.putString("avatar_url_$eid", eImgUrl)
                    val idxEx = mergedList.indexOfFirst { it.id == eid }
                    val newObj = AddonProfile(
                        id = eid, name = ename, manifestURL = eurl, colorHex = eColor,
                        tmdbApiKey = eTmdb, nuvioProfileIndex = null, isTvMode = eTv, isKidsMode = eKids,
                        extraManifestURLs = exList, avatarImageBase64 = eImgB64, avatarImageUrl = eImgUrl
                    )
                    if (idxEx >= 0) mergedList[idxEx] = newObj else mergedList.add(newObj)
                }
                ed.apply()
                profiles = mergedList
            }
        }
        return needsBackfillPush
    }

    @Volatile
    private var lastQuickConfigSyncMs: Long = 0L

    suspend fun syncProfileConfigsQuickIfNeeded() {
        if (nuvioEmail == null) return
        val now = System.currentTimeMillis()
        if (now - lastQuickConfigSyncMs < 25_000L) return
        lastQuickConfigSyncMs = now
        syncAllProfileConfigsWithNuvio()
    }

    suspend fun syncAllProfileConfigsWithNuvio() {
        if (nuvioEmail == null) return
        val nuvioProfiles = profiles.filter { it.nuvioProfileIndex != null }
        if (nuvioProfiles.isEmpty()) return
        val remoteMap = nuvio.pullAllPirateFlixProfileConfigs(nuvioProfiles.mapNotNull { it.nuvioProfileIndex })
        for (prof in nuvioProfiles) {
            val idx = prof.nuvioProfileIndex ?: continue
            val remote = remoteMap[idx]
            val localTs = getProfileConfigUpdatedAt(prof)
            val localTvTs = getProfileTvModeUpdatedAt(prof)
            val hasLocalCustom = !prof.avatarImageBase64.isNullOrBlank() ||
                !prof.avatarImageUrl.isNullOrBlank() ||
                isProfileTvMode(prof) ||
                isProfileKidsMode(prof) ||
                !prof.tmdbApiKey.isNullOrBlank() ||
                decodeRatings(prefs.getString("ratings_${prof.id}", null)).isNotEmpty() ||
                decodeTvChannels(prefs.getString("tv_favs_${tvPrefKey(prof)}", null)).isNotEmpty()
            if (remote != null) {
                val remoteTs = remote.optLong("updatedAtMs", 0L)
                val remoteTvTs = remote.optLong("tvModeUpdatedAtMs", remoteTs)
                val remoteTvFlagNewer = remote.has("isTvMode") &&
                    (remoteTvTs > localTvTs || (localTvTs == 0L && remote.optBoolean("isTvMode", false) != isProfileTvMode(prof)))
                if (remoteTs > localTs || localTs == 0L || remoteTvFlagNewer) {
                    val needsBackfill = applyRemoteProfileConfig(prof, remote)
                    if (needsBackfill || localTs > remoteTs) {
                        val updatedProf = profiles.firstOrNull { it.id == prof.id } ?: prof
                        val pushTs = maxOf(System.currentTimeMillis(), remoteTs + 1L)
                        setProfileConfigUpdatedAt(updatedProf, pushTs)
                        try { nuvio.pushPirateFlixProfileConfig(idx, buildProfileConfigJson(updatedProf, pushTs)) } catch (_: Exception) {}
                    }
                } else if (localTs > remoteTs || localTvTs > remoteTvTs) {
                    val pushTs = maxOf(localTs, localTvTs)
                    try { nuvio.pushPirateFlixProfileConfig(idx, buildProfileConfigJson(prof, pushTs)) } catch (_: Exception) {}
                }
            } else if (localTs > 0L || localTvTs > 0L || hasLocalCustom) {
                val pushTs = maxOf(localTs, localTvTs).takeIf { it > 0L } ?: System.currentTimeMillis()
                setProfileConfigUpdatedAt(prof, pushTs)
                try { nuvio.pushPirateFlixProfileConfig(idx, buildProfileConfigJson(prof, pushTs)) } catch (_: Exception) {}
            }
        }
        persistProfileScopedData()
    }

    // MARK: - Trakt & Simkl QR Code

    fun startTraktQRLogin() {
        traktPollJob?.cancel()
        if (traktClientId.isBlank() || traktClientSecret.isBlank()) {
            traktStatus = "Renseignez votre Client ID et Client Secret Trakt (ou synchronisez Nuvio)."
            return
        }
        val pid = activeProfileId
        traktStatus = "Génération du QR Code Trakt..."
        traktPollJob = viewModelScope.launch {
            val res = trackers.startTraktQR(traktClientId)
            val qr = res.getOrNull()
            if (qr == null) { traktStatus = res.exceptionOrNull()?.message ?: "Erreur Trakt"; return@launch }
            traktQR = qr
            traktStatus = "Scannez le QR code ou ouvrez ${qr.verificationURI} (${qr.userCode})"
            repeat(120) {
                delay(maxOf(4, qr.intervalSeconds) * 1000L)
                val st = trackers.pollTraktQR(qr, traktClientId, traktClientSecret, pid)
                when {
                    st.startsWith("approved:") -> {
                        traktUsername = st.removePrefix("approved:")
                        traktQR = null
                        traktStatus = "Connecté à Trakt (@$traktUsername) !"
                        syncTraktNow()
                        return@launch
                    }
                    st == "expired" || st == "denied" -> {
                        traktQR = null
                        traktStatus = "Code Trakt expiré ou refusé."
                        return@launch
                    }
                }
            }
            traktQR = null
        }
    }

    fun cancelTraktQR() { traktPollJob?.cancel(); traktQR = null }
    fun signOutTrakt() { cancelTraktQR(); trackers.saveTraktSession(activeProfileId, null, null); traktUsername = null; traktStatus = "Trakt déconnecté." }

    suspend fun syncTraktNow() {
        if (traktUsername == null || traktClientId.isBlank()) return
        isSyncingTrakt = true
        val items = trackers.pullTraktPlayback(traktClientId, activeProfileId)
        mergeTrackerPlayback(items)
        val t = SimpleDateFormat("HH:mm", Locale.FRANCE).format(Date())
        traktStatus = "Synchronisé avec Trakt (${items.size} en cours • $t)"
        isSyncingTrakt = false
    }

    fun startSimklQRLogin() {
        simklPollJob?.cancel()
        if (simklClientId.isBlank()) {
            simklStatus = "Renseignez votre Client ID Simkl (ou synchronisez Nuvio)."
            return
        }
        val pid = activeProfileId
        simklStatus = "Génération du QR Code Simkl..."
        simklPollJob = viewModelScope.launch {
            val res = trackers.startSimklQR(simklClientId)
            val qr = res.getOrNull()
            if (qr == null) { simklStatus = res.exceptionOrNull()?.message ?: "Erreur Simkl"; return@launch }
            simklQR = qr
            simklStatus = "Scannez le QR code ou ouvrez ${qr.verificationURI} (${qr.userCode})"
            repeat(140) {
                delay(maxOf(4, qr.intervalSeconds) * 1000L)
                val st = trackers.pollSimklQR(qr, simklClientId, pid)
                when {
                    st.startsWith("approved:") -> {
                        simklUsername = st.removePrefix("approved:")
                        simklQR = null
                        simklStatus = "Connecté à Simkl (@$simklUsername) !"
                        syncSimklNow()
                        return@launch
                    }
                    st == "expired" -> {
                        simklQR = null
                        simklStatus = "Code Simkl expiré."
                        return@launch
                    }
                }
            }
            simklQR = null
        }
    }

    fun cancelSimklQR() { simklPollJob?.cancel(); simklQR = null }
    fun signOutSimkl() { cancelSimklQR(); trackers.saveSimklSession(activeProfileId, null, null); simklUsername = null; simklStatus = "Simkl déconnecté." }

    suspend fun syncSimklNow() {
        if (simklUsername == null || simklClientId.isBlank()) return
        isSyncingSimkl = true
        val items = trackers.pullSimklPlayback(simklClientId, activeProfileId)
        mergeTrackerPlayback(items)
        val t = SimpleDateFormat("HH:mm", Locale.FRANCE).format(Date())
        simklStatus = "Synchronisé avec Simkl (${items.size} en cours • $t)"
        isSyncingSimkl = false
    }

    private suspend fun mergeTrackerPlayback(items: List<TrackerPlaybackItem>) {
        if (items.isEmpty()) return
        val base = activeBaseURL
        val key = effectiveTmdbApiKey
        val updated = watchHistory.toMutableList()
        var changed = false
        for (p in items.take(20)) {
            val k = "${p.contentType}:${p.contentId}"
            val existing = updated.firstOrNull { it.item.uniqueKey == k }
            if (existing != null && existing.updatedAtMs >= p.updatedAtMs) continue
            val dur = existing?.durationSeconds ?: if (p.contentType == "movie") 6600.0 else 1800.0
            val pos = maxOf(15.0, (p.progressPercent / 100.0) * dur)
            val meta = existing?.item ?: StremioClient.resolveMetaPreview(base, p.contentType, p.contentId, key)
                ?: MetaPreview(p.contentId, p.contentType, p.title)
            val epId = if (p.contentType != "movie" && p.season != null && p.episode != null) "${p.contentId}:${p.season}:${p.episode}" else null
            val epTitle = if (p.season != null && p.episode != null) "S%02dE%02d".format(p.season, p.episode) else null
            updated.removeAll { it.item.uniqueKey == k }
            updated.add(WatchProgress(meta, epId, epTitle, pos, dur, p.updatedAtMs))
            changed = true
        }
        if (changed) {
            watchHistory = deduplicateWatchHistory(updated).take(25)
            persistProfileScopedData()
        }
    }

    private fun isRemoteVersionNewer(remote: String, local: String): Boolean {
        val rParts = remote.trim().removePrefix("v").split(".").map { it.toIntOrNull() ?: 0 }
        val lParts = local.trim().removePrefix("v").split(".").map { it.toIntOrNull() ?: 0 }
        val n = maxOf(rParts.size, lParts.size)
        for (i in 0 until n) {
            val rv = rParts.getOrElse(i) { 0 }
            val lv = lParts.getOrElse(i) { 0 }
            if (rv != lv) return rv > lv
        }
        return false
    }

    fun checkForUpdate(silent: Boolean = false) {
        viewModelScope.launch {
            isCheckingUpdate = true
            val curVer = BuildConfig.VERSION_NAME
            if (!silent) updateStatus = "Vérification des mises à jour..."
            val txt = StremioClient.getString("https://b8df8ty7fw-art.github.io/PirateFlix/version.json?t=${System.currentTimeMillis()}")
            if (txt != null) {
                try {
                    val o = JSONObject(txt)
                    val remoteVer = o.optString("version", curVer)
                    val notes = o.optString("notes", "")
                    val apkUrl = o.optString("androidApkUrl", "https://github.com/b8df8ty7fw-art/PirateFlix/releases/latest/download/PirateFlix-Android-TV-Mobile.apk")
                    updateDownloadUrl = apkUrl
                    if (isRemoteVersionNewer(remoteVer, curVer)) {
                        availableUpdateVersion = remoteVer
                        availableUpdateNotes = notes
                        updateDismissedForSession = false
                        updateStatus = "Nouvelle version disponible : v$remoteVer (installée : v$curVer)"
                    } else {
                        availableUpdateVersion = null
                        availableUpdateNotes = ""
                        updateStatus = "PirateFlix est à jour (v$curVer)."
                    }
                } catch (_: Exception) {
                    if (!silent) updateStatus = "Version installée : v$curVer."
                }
            } else {
                if (!silent) updateStatus = "Version installée : v$curVer (vérification hors-ligne impossible)."
            }
            isCheckingUpdate = false
        }
    }

    fun downloadAndInstallUpdate(ctx: Context) {
        if (isDownloadingUpdate) {
            showUpdateModal = true
            return
        }
        val targetVer = availableUpdateVersion?.trim()?.takeIf { it.isNotEmpty() }
        val primaryUrl = updateDownloadUrl?.takeIf { StremioClient.isTrustedUpdateUrl(it) }
            ?: "https://github.com/b8df8ty7fw-art/PirateFlix/releases/latest/download/PirateFlix-Android-TV-Mobile.apk"
        val candidateUrls = buildList {
            add(primaryUrl)
            if (targetVer != null) {
                val tagUrl = "https://github.com/b8df8ty7fw-art/PirateFlix/releases/download/v$targetVer/PirateFlix-Android-TV-Mobile.apk"
                if (tagUrl != primaryUrl) add(tagUrl)
            }
            val latestUrl = "https://github.com/b8df8ty7fw-art/PirateFlix/releases/latest/download/PirateFlix-Android-TV-Mobile.apk"
            if (!contains(latestUrl)) add(latestUrl)
        }

        showUpdateModal = true

        // Sur Android 8+ / Google TV / Chromecast : vérifier d'abord l'autorisation d'installer des APK
        // et reprendre AUTOMATIQUEMENT le téléchargement + installation au retour dans l'application !
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !ctx.packageManager.canRequestPackageInstalls()) {
            pendingAutoInstallAfterPermission = true
            updateStatus = "Autorisez PirateFlix dans « Installer des applis inconnues » : la mise à jour démarrera automatiquement à votre retour."
            try {
                val permIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${ctx.packageName}")
                ).apply { addFlags(Intent.FLAG_ACTIVITY_NEW_TASK) }
                ctx.startActivity(permIntent)
                return
            } catch (_: Exception) {
                pendingAutoInstallAfterPermission = false
            }
        }
        pendingAutoInstallAfterPermission = false

        isDownloadingUpdate = true
        updateDownloadProgress = 0
        updateStatus = "Téléchargement de PirateFlix ${targetVer?.let { "v$it" } ?: ""} en cours..."
        viewModelScope.launch {
            var lastError = ""
            val apkFile = withContext(Dispatchers.IO) {
                try {
                    val dir = File(ctx.cacheDir, "updates").apply { mkdirs() }
                    val safeName = "pinceflix-${(targetVer ?: "latest").replace(Regex("[^A-Za-z0-9._-]"), "_")}.apk"
                    val out = File(dir, safeName)
                    dir.listFiles()?.filter { it.name != safeName && it.name.endsWith(".apk") }?.forEach { runCatching { it.delete() } }

                    fun isValidApk(f: File): Boolean {
                        if (!f.exists() || f.length() < 1_000_000L) return false
                        return try {
                            f.inputStream().use { ins ->
                                val magic = ByteArray(2)
                                ins.read(magic) == 2 && magic[0] == 0x50.toByte() && magic[1] == 0x4B.toByte()
                            }
                        } catch (_: Exception) { false }
                    }

                    if (isValidApk(out) && (System.currentTimeMillis() - out.lastModified()) < 600_000L) {
                        withContext(Dispatchers.Main) { updateDownloadProgress = 100 }
                        return@withContext out
                    }
                    if (out.exists()) out.delete()

                    val dlClient = StremioClient.http.newBuilder()
                        .connectTimeout(25, java.util.concurrent.TimeUnit.SECONDS)
                        .readTimeout(150, java.util.concurrent.TimeUnit.SECONDS)
                        .followRedirects(true)
                        .followSslRedirects(true)
                        .build()

                    for (tryUrl in candidateUrls) {
                        try {
                            if (out.exists()) out.delete()
                            val req = okhttp3.Request.Builder()
                                .url(tryUrl)
                                .header("User-Agent", "PirateFlixAndroid/${BuildConfig.VERSION_NAME}")
                                .header("Accept", "application/vnd.android.package-archive, application/octet-stream, */*")
                                .build()
                            dlClient.newCall(req).execute().use { resp ->
                                if (!resp.isSuccessful) {
                                    lastError = "HTTP ${resp.code}"
                                    return@use
                                }
                                val body = resp.body ?: return@use
                                val total = body.contentLength()
                                body.byteStream().use { input ->
                                    out.outputStream().use { output ->
                                        val buf = ByteArray(32 * 1024)
                                        var copied = 0L
                                        var lastPct = -1
                                        while (true) {
                                            val r = input.read(buf)
                                            if (r <= 0) break
                                            output.write(buf, 0, r)
                                            copied += r
                                            if (total > 0) {
                                                val pct = ((copied * 100L) / total).toInt().coerceIn(0, 100)
                                                if (pct != lastPct) {
                                                    lastPct = pct
                                                    withContext(Dispatchers.Main) { updateDownloadProgress = pct }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            if (isValidApk(out)) return@withContext out
                            lastError = "Fichier APK incomplet"
                        } catch (e: Exception) {
                            lastError = e.message ?: "Erreur réseau"
                        }
                    }
                    null
                } catch (e: Exception) {
                    lastError = e.message ?: "Erreur stockage"
                    null
                }
            }
            isDownloadingUpdate = false
            if (apkFile != null) {
                updateDownloadProgress = 100
                updateStatus = "Téléchargement terminé — ouverture de l'installeur Android..."
                try {
                    val uri = FileProvider.getUriForFile(ctx, "${ctx.packageName}.fileprovider", apkFile)
                    val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/vnd.android.package-archive")
                        clipData = android.content.ClipData.newRawUri("PirateFlix APK", uri)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    runCatching {
                        val resList = ctx.packageManager.queryIntentActivities(viewIntent, 0)
                        for (ri in resList) {
                            ctx.grantUriPermission(ri.activityInfo.packageName, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                    }
                    try {
                        ctx.startActivity(viewIntent)
                        return@launch
                    } catch (_: Exception) {
                        @Suppress("DEPRECATION")
                        val installIntent = Intent(Intent.ACTION_INSTALL_PACKAGE).apply {
                            data = uri
                            clipData = android.content.ClipData.newRawUri("PirateFlix APK", uri)
                            putExtra(Intent.EXTRA_NOT_UNKNOWN_SOURCE, true)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        ctx.startActivity(installIntent)
                        return@launch
                    }
                } catch (e: Exception) {
                    updateStatus = "Impossible d'ouvrir l'installeur (${e.message ?: "permission requise"}) — cliquez sur « Sources inconnues » ou utilisez Downloader (4584195)."
                    return@launch
                }
            }
            updateStatus = "Téléchargement échoué ($lastError) — réessayez ou ouvrez Downloader avec le code 4584195."
        }
    }

    // MARK: - Helpers JSON

    companion object {
        fun parseSE(episodeId: String?): Pair<Int, Int>? {
            val parts = episodeId?.split(":") ?: return null
            if (parts.size < 3) return null
            val s = parts[parts.size - 2].toIntOrNull() ?: return null
            val e = parts[parts.size - 1].toIntOrNull() ?: return null
            return s to e
        }

        private fun encodeProfiles(list: List<AddonProfile>): String {
            val arr = JSONArray()
            for (p in list) {
                arr.put(
                    JSONObject()
                        .put("id", p.id)
                        .put("name", p.name)
                        .put("url", p.manifestURL)
                        .put("color", p.colorHex)
                        .put("tmdb", p.tmdbApiKey ?: "")
                        .put("nIdx", p.nuvioProfileIndex ?: -1)
                        .put("isTv", p.isTvMode)
                        .put("extraUrls", JSONArray(p.extraManifestURLs))
                        .put("avatarB64", p.avatarImageBase64 ?: "")
                        .put("avatarUrl", p.avatarImageUrl ?: "")
                )
            }
            return arr.toString()
        }

        private fun decodeProfiles(raw: String?): List<AddonProfile> {
            if (raw.isNullOrBlank()) return emptyList()
            return try {
                val arr = JSONArray(raw)
                (0 until arr.length()).mapNotNull { i ->
                    val o = arr.optJSONObject(i) ?: return@mapNotNull null
                    val nIdx = o.optInt("nIdx", -1)
                    val extras = mutableListOf<String>()
                    val ea = o.optJSONArray("extraUrls")
                    if (ea != null) {
                        for (j in 0 until ea.length()) ea.optString(j).takeIf { it.isNotBlank() }?.let(extras::add)
                    }
                    AddonProfile(
                        id = o.getString("id"),
                        name = o.getString("name"),
                        manifestURL = o.getString("url"),
                        colorHex = o.optString("color", "#B91C1C"),
                        tmdbApiKey = o.optString("tmdb").takeIf { it.isNotBlank() },
                        nuvioProfileIndex = if (nIdx > 0) nIdx else null,
                        isTvMode = o.optBoolean("isTv", false),
                        extraManifestURLs = extras,
                        avatarImageBase64 = o.optString("avatarB64").takeIf { it.isNotBlank() },
                        avatarImageUrl = o.optString("avatarUrl").takeIf { it.isNotBlank() }
                    )
                }
            } catch (_: Exception) { emptyList() }
        }

        private fun encodeTvChannels(list: List<TvChannelItem>): String {
            val arr = JSONArray()
            for (c in list) {
                arr.put(
                    JSONObject()
                        .put("id", c.id)
                        .put("type", c.type)
                        .put("name", c.name)
                        .put("logo", c.logo ?: "")
                        .put("cat", c.category)
                        .put("genres", JSONArray(c.genres))
                        .put("num", c.channelNumber)
                        .put("base", c.sourceBaseUrl)
                )
            }
            return arr.toString()
        }

        private fun decodeTvChannels(raw: String?): List<TvChannelItem> {
            if (raw.isNullOrBlank()) return emptyList()
            return try {
                val arr = JSONArray(raw)
                (0 until arr.length()).mapNotNull { i ->
                    val o = arr.optJSONObject(i) ?: return@mapNotNull null
                    val g = mutableListOf<String>()
                    val ga = o.optJSONArray("genres")
                    if (ga != null) {
                        for (j in 0 until ga.length()) ga.optString(j).takeIf { it.isNotBlank() }?.let(g::add)
                    }
                    TvChannelItem(
                        id = o.getString("id"),
                        type = o.optString("type", "tv"),
                        name = o.getString("name"),
                        logo = o.optString("logo").takeIf { it.isNotBlank() },
                        category = o.optString("cat", "TV en direct"),
                        genres = g,
                        channelNumber = o.optInt("num", i + 1),
                        sourceBaseUrl = o.optString("base", "")
                    )
                }
            } catch (_: Exception) { emptyList() }
        }

        private fun encodeMeta(m: MetaPreview): JSONObject = JSONObject()
            .put("id", m.id).put("type", m.type).put("name", m.name)
            .put("poster", m.poster ?: "").put("bg", m.background ?: "")
            .put("desc", m.description ?: "").put("rel", m.releaseInfo ?: "")
            .put("rate", m.imdbRating ?: "").put("genres", JSONArray(m.genres))
            .put("logo", m.logo ?: "")

        private fun decodeMeta(o: JSONObject): MetaPreview {
            val g = mutableListOf<String>()
            val ga = o.optJSONArray("genres") ?: JSONArray()
            for (i in 0 until ga.length()) ga.optString(i).takeIf { it.isNotBlank() }?.let(g::add)
            return MetaPreview(
                id = o.getString("id"), type = o.getString("type"), name = o.getString("name"),
                poster = o.optString("poster").takeIf { it.isNotBlank() },
                background = o.optString("bg").takeIf { it.isNotBlank() },
                description = o.optString("desc").takeIf { it.isNotBlank() },
                releaseInfo = o.optString("rel").takeIf { it.isNotBlank() },
                imdbRating = o.optString("rate").takeIf { it.isNotBlank() },
                genres = g,
                logo = o.optString("logo").takeIf { it.isNotBlank() }
            )
        }

        private fun encodeFavorites(list: List<MetaPreview>): String = JSONArray().apply { list.forEach { put(encodeMeta(it)) } }.toString()
        private fun decodeFavorites(raw: String?): List<MetaPreview> = try {
            if (raw.isNullOrBlank()) emptyList() else JSONArray(raw).let { a -> (0 until a.length()).mapNotNull { a.optJSONObject(it)?.let(::decodeMeta) } }
        } catch (_: Exception) { emptyList() }

        private fun encodeHistory(list: List<WatchProgress>): String = JSONArray().apply {
            list.forEach { h ->
                put(JSONObject().put("item", encodeMeta(h.item)).put("epId", h.episodeId ?: "")
                    .put("epTitle", h.episodeTitle ?: "").put("pos", h.positionSeconds)
                    .put("dur", h.durationSeconds).put("ts", h.updatedAtMs)
                    .put("upNext", h.isUpNext))
            }
        }.toString()

        private fun decodeHistory(raw: String?): List<WatchProgress> = try {
            if (raw.isNullOrBlank()) emptyList() else JSONArray(raw).let { a ->
                (0 until a.length()).mapNotNull { i ->
                    val o = a.optJSONObject(i) ?: return@mapNotNull null
                    val item = o.optJSONObject("item")?.let(::decodeMeta) ?: return@mapNotNull null
                    WatchProgress(
                        item = item,
                        episodeId = o.optString("epId").takeIf { it.isNotBlank() },
                        episodeTitle = o.optString("epTitle").takeIf { it.isNotBlank() },
                        positionSeconds = o.optDouble("pos", 0.0),
                        durationSeconds = o.optDouble("dur", 0.0),
                        updatedAtMs = o.optLong("ts", 0L),
                        isUpNext = o.optBoolean("upNext", false)
                    )
                }
            }
        } catch (_: Exception) { emptyList() }

        private fun encodeRatings(map: Map<String, RatedContentEntry>): String = JSONArray().apply {
            map.values.forEach { r ->
                put(JSONObject().put("key", r.key).put("id", r.itemId).put("type", r.type)
                    .put("name", r.name).put("genres", JSONArray(r.genres)).put("rating", r.rating.id).put("ts", r.updatedAtMs))
            }
        }.toString()

        private fun decodeRatings(raw: String?): Map<String, RatedContentEntry> = try {
            if (raw.isNullOrBlank()) emptyMap() else {
                val out = mutableMapOf<String, RatedContentEntry>()
                val arr = JSONArray(raw)
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    val rt = ContentRating.fromId(o.optString("rating")) ?: continue
                    val g = mutableListOf<String>()
                    val ga = o.optJSONArray("genres") ?: JSONArray()
                    for (j in 0 until ga.length()) ga.optString(j).takeIf { it.isNotBlank() }?.let(g::add)
                    val entry = RatedContentEntry(o.getString("key"), o.getString("id"), o.getString("type"), o.getString("name"), g, rt, o.optLong("ts", 0L))
                    out[entry.key] = entry
                }
                out
            }
        } catch (_: Exception) { emptyMap() }
    }
}
