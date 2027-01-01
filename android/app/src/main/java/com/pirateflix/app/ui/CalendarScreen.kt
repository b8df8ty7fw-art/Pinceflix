package com.pirateflix.app.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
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
import androidx.compose.ui.zIndex
import coil.compose.AsyncImage
import coil.request.ImageRequest
import coil.size.Precision
import com.pirateflix.app.data.CalendarEntry
import com.pirateflix.app.data.MetaPreview
import com.pirateflix.app.data.StremioClient
import com.pirateflix.app.store.AppState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.math.roundToInt

object CalendarService {
    private const val PUBLIC_TMDB_FR = "https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D"

    private fun getString(url: String): String? {
        return try {
            val req = Request.Builder()
                .url(url)
                .header("User-Agent", "PirateFlix-Android/3.60.0")
                .build()
            StremioClient.http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return null
                resp.body?.string()
            }
        } catch (_: Exception) {
            null
        }
    }

    private val PARIS_TZ: TimeZone = TimeZone.getTimeZone("Europe/Paris")

    private fun todayMidnightMs(): Long {
        val cal = Calendar.getInstance(PARIS_TZ)
        cal.set(Calendar.HOUR_OF_DAY, 0)
        cal.set(Calendar.MINUTE, 0)
        cal.set(Calendar.SECOND, 0)
        cal.set(Calendar.MILLISECOND, 0)
        return cal.timeInMillis
    }

    fun parseIsoDateToMs(iso: String?): Long {
        val clean = iso?.trim()?.take(10) ?: return 0L
        if (!Regex("^\\d{4}-\\d{2}-\\d{2}$").matches(clean)) return 0L
        return try {
            val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
            fmt.timeZone = PARIS_TZ
            fmt.parse(clean)?.time ?: 0L
        } catch (_: Exception) {
            0L
        }
    }

    private fun todayIso(): String {
        val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        fmt.timeZone = PARIS_TZ
        return fmt.format(Date())
    }

    /** Convertit un timestamp ISO-8601 (ex. TVMaze airstamp `2026-12-28T01:00:00+00:00`) en (dateIso, heure) STRICTEMENT en heure de Paris (Europe/Paris, été/hiver auto). */
    private fun parisDateTimeFromIso(rawIso: String?): Pair<String, String>? {
        val s = rawIso?.trim() ?: return null
        if (!s.contains("T")) return null
        val tPart = s.substringAfter("T")
        // Ignore uniquement les dates-seules TMDB/Cinemeta encodées en minuit UTC (T00:00:00Z / T00:00:00.000Z)
        if (tPart.equals("00:00:00Z", true) || tPart.equals("00:00:00.000Z", true)) return null
        val patterns = listOf(
            "yyyy-MM-dd'T'HH:mm:ssXXX",
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXX",
            "yyyy-MM-dd'T'HH:mm:ss'Z'",
            "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
        )
        for (pat in patterns) {
            try {
                val parser = SimpleDateFormat(pat, Locale.US)
                if (pat.endsWith("'Z'")) parser.timeZone = TimeZone.getTimeZone("UTC")
                val d = parser.parse(s) ?: continue
                val dateFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply { timeZone = PARIS_TZ }
                val timeFmt = SimpleDateFormat("HH'h'mm", Locale.FRANCE).apply { timeZone = PARIS_TZ }
                return dateFmt.format(d) to timeFmt.format(d)
            } catch (_: Exception) {}
        }
        return null
    }

    /** Convertit une date + heure locale d'origine (ex. 2026-12-27 20:00 America/New_York) en (dateIso, heure) exacte en France (ex. 2026-12-28, 02h00). */
    private fun convertOriginToParis(airDateIso: String, originTimeHm: String, originTzId: String): Pair<String, String> {
        val cleanDate = airDateIso.trim().take(10)
        val cleanTime = originTimeHm.trim().replace("h", ":").take(5)
        if (!Regex("^\\d{4}-\\d{2}-\\d{2}$").matches(cleanDate) || !Regex("^\\d{2}:\\d{2}$").matches(cleanTime)) {
            return cleanDate to cleanTime.replace(":", "h")
        }
        return try {
            val tz = TimeZone.getTimeZone(originTzId.ifBlank { "America/New_York" })
            val parser = SimpleDateFormat("yyyy-MM-dd HH:mm", Locale.US).apply { timeZone = tz }
            val d = parser.parse("$cleanDate $cleanTime") ?: return cleanDate to cleanTime.replace(":", "h")
            val dateFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply { timeZone = PARIS_TZ }
            val timeFmt = SimpleDateFormat("HH'h'mm", Locale.FRANCE).apply { timeZone = PARIS_TZ }
            dateFmt.format(d) to timeFmt.format(d)
        } catch (_: Exception) {
            cleanDate to cleanTime.replace(":", "h")
        }
    }

    /** Déduit l'heure + fuseau horaire d'origine réel d'une chaîne/plateforme pour conversion exacte vers Europe/Paris. */
    private fun inferOriginSchedule(networkNames: List<String>, originCountries: List<String> = emptyList(), origLang: String? = null): Pair<String, String> {
        val joined = networkNames.joinToString(" ").lowercase()
        val countries = originCountries.map { it.uppercase() }.toSet()
        return when {
            joined.contains("netflix") || joined.contains("disney") || joined.contains("apple") || joined.contains("paramount") || joined.contains("hulu") || joined.contains("peacock") -> "00:00" to "America/Los_Angeles"
            joined.contains("prime") || joined.contains("amazon") -> "00:00" to "UTC"
            joined.contains("fox") || joined.contains("abc") || joined.contains("cbs") || joined.contains("nbc") || joined.contains("cw") || joined.contains("comedy central") -> "20:00" to "America/New_York"
            joined.contains("hbo") || joined.contains("max") || joined.contains("amc") || joined.contains("showtime") || joined.contains("fx") || joined.contains("starz") || joined.contains("syfy") || joined.contains("usa network") -> "21:00" to "America/New_York"
            joined.contains("tf1") || joined.contains("france") || joined.contains("m6") || joined.contains("canal") || joined.contains("arte") || joined.contains("ocs") || joined.contains("w9") || joined.contains("tmc") || "FR" in countries || origLang.equals("fr", true) -> "21:10" to "Europe/Paris"
            joined.contains("bbc") || joined.contains("itv") || joined.contains("channel 4") || joined.contains("sky") || "GB" in countries -> "21:00" to "Europe/London"
            joined.contains("crunchyroll") || joined.contains("tokyo") || joined.contains("fuji") || joined.contains("mbs") || joined.contains("nhk") || "JP" in countries || origLang.equals("ja", true) -> "23:30" to "Asia/Tokyo"
            "KR" in countries || origLang.equals("ko", true) -> "22:00" to "Asia/Seoul"
            "US" in countries -> "20:00" to "America/New_York"
            else -> "00:00" to "America/Los_Angeles"
        }
    }

    private data class TvMazeEpInfo(
        val season: Int,
        val episode: Int,
        val code: String,
        val name: String,
        val parisDateIso: String,
        val parisTime: String,
        val summary: String?
    )

    private data class TvMazeShowSchedule(
        val showName: String,
        val scheduleTime: String?,
        val originTimezone: String?,
        val networkNames: List<String>,
        val episodesByCode: Map<String, TvMazeEpInfo>,
        val allFutureEpisodes: List<TvMazeEpInfo>
    )

    private fun stripHtmlTags(raw: String?): String =
        raw?.replace(Regex("<[^>]+>"), " ")?.replace(Regex("\\s+"), " ")?.trim().orEmpty()

    private fun fetchTvMazeSchedule(imdbId: String?, showName: String, recentCutoffMs: Long): TvMazeShowSchedule? {
        var showObj: JSONObject? = null
        if (!imdbId.isNullOrBlank() && imdbId.startsWith("tt")) {
            val txt = getString("https://api.tvmaze.com/lookup/shows?imdb=$imdbId")
            if (!txt.isNullOrBlank()) showObj = try { JSONObject(txt) } catch (_: Exception) { null }
        }
        if (showObj == null && showName.isNotBlank()) {
            val q = URLEncoder.encode(showName, "UTF-8")
            val txt = getString("https://api.tvmaze.com/singlesearch/shows?q=$q")
            if (!txt.isNullOrBlank()) showObj = try { JSONObject(txt) } catch (_: Exception) { null }
        }
        val show = showObj ?: return null
        val tvmId = show.optInt("id", 0)
        if (tvmId <= 0) return null

        val netObj = show.optJSONObject("network")
        val webObj = show.optJSONObject("webChannel")
        val netNames = listOfNotNull(netObj?.optString("name")?.takeIf { it.isNotBlank() }, webObj?.optString("name")?.takeIf { it.isNotBlank() })
        val tzId = netObj?.optJSONObject("country")?.optString("timezone")?.takeIf { it.isNotBlank() }
            ?: webObj?.optJSONObject("country")?.optString("timezone")?.takeIf { it.isNotBlank() }
        val schedTime = show.optJSONObject("schedule")?.optString("time")?.takeIf { Regex("^\\d{2}:\\d{2}").matches(it) }

        val epsTxt = getString("https://api.tvmaze.com/shows/$tvmId/episodes") ?: return null
        val arr = try { JSONArray(epsTxt) } catch (_: Exception) { return null }
        val byCode = LinkedHashMap<String, TvMazeEpInfo>()
        val future = mutableListOf<TvMazeEpInfo>()

        for (i in 0 until arr.length()) {
            val ep = arr.optJSONObject(i) ?: continue
            val sNum = ep.optInt("season", 0)
            val eNum = ep.optInt("number", 0)
            if (sNum <= 0 || eNum <= 0) continue
            val airstamp = ep.optString("airstamp").trim()
            val airdate = ep.optString("airdate").trim().take(10)
            val airtime = ep.optString("airtime").trim().take(5)
            val parisPair = parisDateTimeFromIso(airstamp) ?: run {
                if (airdate.length < 10) return@run null
                val (defTime, defTz) = inferOriginSchedule(netNames)
                val useTime = if (Regex("^\\d{2}:\\d{2}$").matches(airtime)) airtime else (schedTime ?: defTime)
                val useTz = tzId ?: defTz
                convertOriginToParis(airdate, useTime, useTz)
            } ?: continue
            if (parseIsoDateToMs(parisPair.first) < recentCutoffMs) continue
            val code = "S%02dE%02d".format(sNum, eNum)
            val info = TvMazeEpInfo(
                season = sNum,
                episode = eNum,
                code = code,
                name = ep.optString("name").trim(),
                parisDateIso = parisPair.first,
                parisTime = parisPair.second,
                summary = stripHtmlTags(ep.optString("summary")).takeIf { it.isNotBlank() }
            )
            byCode[code] = info
            future.add(info)
        }
        return TvMazeShowSchedule(
            showName = show.optString("name").ifBlank { showName },
            scheduleTime = schedTime,
            originTimezone = tzId,
            networkNames = netNames,
            episodesByCode = byCode,
            allFutureEpisodes = future
        )
    }

    fun formatFrenchDateHeader(iso: String): String {
        val ms = parseIsoDateToMs(iso)
        if (ms <= 0L) return iso
        val today = todayMidnightMs()
        val diffDays = ((ms - today).toDouble() / 86_400_000.0).roundToInt()
        val full = SimpleDateFormat("EEEE d MMMM yyyy", Locale.FRANCE).apply { timeZone = PARIS_TZ }.format(Date(ms))
            .replaceFirstChar { it.uppercase(Locale.FRANCE) }
        return when (diffDays) {
            0 -> "Aujourd'hui • $full"
            1 -> "Demain • $full"
            -1 -> "Hier • $full"
            else -> full
        }
    }

    fun countdownLabel(iso: String): String {
        val ms = parseIsoDateToMs(iso)
        if (ms <= 0L) return ""
        val diffDays = ((ms - todayMidnightMs()).toDouble() / 86_400_000.0).roundToInt()
        return when {
            diffDays == 0 -> "Aujourd'hui"
            diffDays == 1 -> "Demain"
            diffDays in 2..13 -> "Dans $diffDays jours"
            diffDays in 14..55 -> "Dans ${diffDays / 7} semaines"
            diffDays > 55 -> "Dans ${(diffDays / 30).coerceAtLeast(2)} mois"
            diffDays == -1 -> "Hier"
            else -> "Il y a ${-diffDays} j"
        }
    }

    fun formatShortFrenchDate(iso: String): String {
        val ms = parseIsoDateToMs(iso)
        if (ms <= 0L) return iso
        return SimpleDateFormat("d MMM", Locale.FRANCE).apply { timeZone = PARIS_TZ }.format(Date(ms))
    }

    suspend fun loadCalendar(
        followedSeries: List<MetaPreview>,
        followedMovies: List<MetaPreview>,
        tmdbApiKey: String?,
        genreWeights: Map<String, Double> = emptyMap(),
        kidsMode: Boolean = false
    ): List<CalendarEntry> = withContext(Dispatchers.IO) {
        val todayMs = todayMidnightMs()
        val recentCutoffMs = todayMs - 7L * 86_400_000L
        val maxFutureMs = todayMs + 730L * 86_400_000L
        val followedIds = (followedSeries + followedMovies).map { it.id.substringBefore(":").lowercase() }.toSet()
        val followedNames = (followedSeries + followedMovies).map { it.name.trim().lowercase() }.toSet()
        val key = tmdbApiKey?.trim()?.takeIf { it.isNotEmpty() }

        val entries = mutableListOf<CalendarEntry>()
        val seenKeys = HashSet<String>()
        val lock = Any()

        fun isEntryRecommended(preview: MetaPreview, isFollowed: Boolean): Boolean {
            if (isFollowed) return true
            if (genreWeights.isEmpty()) return false
            val score = StremioClient.translateGenres(preview.genres).sumOf { g -> genreWeights[g.lowercase()] ?: 0.0 }
            return score >= 1.5
        }

        fun addEntry(e: CalendarEntry) {
            if (kidsMode && !StremioClient.isAllowedInKidsMode(e.preview)) return
            val ms = parseIsoDateToMs(e.dateIso)
            if (ms < recentCutoffMs || ms > maxFutureMs) return
            val enriched = if (e.isRecommended) e else e.copy(isRecommended = isEntryRecommended(e.preview, e.isFollowed))
            val dedup = if (enriched.kind == "episode" && !enriched.episodeCode.isNullOrBlank()) {
                "episode:${enriched.title.lowercase().trim()}:${enriched.episodeCode}"
            } else {
                "${enriched.kind}:${enriched.title.lowercase().trim()}:${enriched.dateIso}"
            }
            synchronized(lock) {
                if (seenKeys.add(dedup)) entries.add(enriched)
            }
        }

        coroutineScope {
            // 1) TOUS LES ÉPISODES PLANIFIÉS DES SÉRIES SUIVIES (jusqu'à la fin de la saison + saisons suivantes, fuseau exact Europe/Paris !)
            val followedJobs = followedSeries.distinctBy { it.id.substringBefore(":") }.take(24).map { ser ->
                async {
                    val baseId = ser.id.substringBefore(":")
                    val tvmDeferred = async { fetchTvMazeSchedule(baseId.takeIf { it.startsWith("tt") }, ser.name, recentCutoffMs) }
                    var displayTitle = ser.name
                    var displayPoster = ser.poster
                    var showPreview = ser
                    var addedFromTmdbOrMeta = 0
                    val tvm = tvmDeferred.await()

                    // 1a) TMDB API directe : récupère TOUTE la saison en cours + la saison suivante si planifiée
                    if (key != null) {
                        val tid = resolveTmdbTvId(baseId, key)
                        if (tid != null) {
                            val txt = getString("https://api.themoviedb.org/3/tv/$tid?api_key=$key&language=fr-FR")
                            if (!txt.isNullOrBlank()) {
                                try {
                                    val obj = JSONObject(txt)
                                    displayTitle = obj.optString("name").ifBlank { ser.name }
                                    displayPoster = obj.optString("poster_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w500$it" } ?: ser.poster
                                    val showOv = obj.optString("overview").trim()
                                    val nets = mutableListOf<String>()
                                    obj.optJSONArray("networks")?.let { na -> for (ni in 0 until na.length()) na.optJSONObject(ni)?.optString("name")?.let(nets::add) }
                                    val originC = mutableListOf<String>()
                                    obj.optJSONArray("origin_country")?.let { ca -> for (ci in 0 until ca.length()) ca.optString(ci)?.takeIf { it.isNotBlank() }?.let(originC::add) }
                                    val origLang = obj.optString("original_language").takeIf { it.isNotBlank() }
                                    val (defTime, defTz) = inferOriginSchedule(nets + (tvm?.networkNames ?: emptyList()), originC, origLang)
                                    val useTime = tvm?.scheduleTime ?: defTime
                                    val useTz = tvm?.originTimezone ?: defTz
                                    showPreview = ser.copy(name = displayTitle, poster = displayPoster ?: ser.poster)

                                    val seasonNums = linkedSetOf<Int>()
                                    val nxtS = obj.optJSONObject("next_episode_to_air")?.optInt("season_number", 0) ?: 0
                                    val lastS = obj.optJSONObject("last_episode_to_air")?.optInt("season_number", 0) ?: 0
                                    val maxS = obj.optInt("number_of_seasons", 0)
                                    if (nxtS > 0) seasonNums.add(nxtS)
                                    if (lastS > 0) seasonNums.add(lastS)
                                    if (maxS > 0) seasonNums.add(maxS)
                                    obj.optJSONArray("seasons")?.let { sa ->
                                        for (si in 0 until sa.length()) {
                                            val so = sa.optJSONObject(si) ?: continue
                                            val sn = so.optInt("season_number", 0)
                                            val sAir = so.optString("air_date").take(10)
                                            if (sn > 0 && (sn >= maxOf(nxtS, lastS, 1) || parseIsoDateToMs(sAir) >= recentCutoffMs)) {
                                                seasonNums.add(sn)
                                            }
                                        }
                                    }

                                    for (sNumTarget in seasonNums.sorted().takeLast(3)) {
                                        val sTxt = getString("https://api.themoviedb.org/3/tv/$tid/season/$sNumTarget?api_key=$key&language=fr-FR") ?: continue
                                        val sObj = try { JSONObject(sTxt) } catch (_: Exception) { continue }
                                        val epsArr = sObj.optJSONArray("episodes") ?: continue
                                        for (ei in 0 until epsArr.length()) {
                                            val ep = epsArr.optJSONObject(ei) ?: continue
                                            val air = ep.optString("air_date").take(10)
                                            if (air.length < 10) continue
                                            val sNum = ep.optInt("season_number", sNumTarget)
                                            val eNum = ep.optInt("episode_number", ei + 1)
                                            if (sNum <= 0 || eNum <= 0) continue
                                            val code = "S%02dE%02d".format(sNum, eNum)
                                            val tvmEp = tvm?.episodesByCode?.get(code)
                                            val (parisDate, parisTime) = if (tvmEp != null) {
                                                tvmEp.parisDateIso to tvmEp.parisTime
                                            } else {
                                                convertOriginToParis(air, useTime, useTz)
                                            }
                                            if (parseIsoDateToMs(parisDate) < recentCutoffMs) continue
                                            val rawEpName = ep.optString("name").trim().ifBlank { tvmEp?.name.orEmpty() }
                                            val epName = if (rawEpName.isNotEmpty() && StremioClient.needsFrenchTranslation(rawEpName)) {
                                                StremioClient.translateToFrench(rawEpName)
                                            } else rawEpName
                                            val rawOv = ep.optString("overview").trim().ifBlank { tvmEp?.summary ?: showOv }
                                            val ov = if (rawOv.isNotEmpty() && StremioClient.needsFrenchTranslation(rawOv)) {
                                                StremioClient.translateToFrench(rawOv)
                                            } else rawOv
                                            addEntry(
                                                CalendarEntry(
                                                    id = "fep_${baseId}_$code",
                                                    kind = "episode",
                                                    dateIso = parisDate,
                                                    airTime = parisTime,
                                                    title = displayTitle,
                                                    subtitle = if (epName.isNotBlank()) "$code • $epName" else code,
                                                    episodeCode = code,
                                                    overview = ov.takeIf { it.isNotBlank() },
                                                    poster = displayPoster,
                                                    isFollowed = true,
                                                    isRecommended = true,
                                                    preview = showPreview
                                                )
                                            )
                                            addedFromTmdbOrMeta++
                                        }
                                    }
                                } catch (_: Exception) {}
                            }
                        }
                    }

                    // 1b) Source gratuite TMDB FR (Elfhosted) — TOUS les épisodes planifiés jusqu'à la fin de saison (ZÉRO limite à 3 !)
                    if (addedFromTmdbOrMeta == 0 && (baseId.startsWith("tt") || baseId.startsWith("tmdb:"))) {
                        val enc = URLEncoder.encode(baseId, "UTF-8").replace("+", "%20")
                        val txt = getString("$PUBLIC_TMDB_FR/meta/series/$enc.json")
                        if (!txt.isNullOrBlank()) {
                            try {
                                val meta = JSONObject(txt).optJSONObject("meta")
                                val videos = meta?.optJSONArray("videos")
                                if (videos != null) {
                                    displayPoster = meta.optString("poster").takeIf { it.startsWith("http") } ?: ser.poster
                                    displayTitle = meta.optString("name").ifBlank { ser.name }
                                    showPreview = ser.copy(name = displayTitle, poster = displayPoster ?: ser.poster)
                                    val metaCountry = meta.optString("country").trim()
                                    val (defTime, defTz) = inferOriginSchedule(tvm?.networkNames ?: listOfNotNull(metaCountry.takeIf { it.isNotBlank() }))
                                    val useTime = tvm?.scheduleTime ?: defTime
                                    val useTz = tvm?.originTimezone ?: defTz
                                    for (i in 0 until videos.length()) {
                                        val v = videos.optJSONObject(i) ?: continue
                                        val relRaw = v.optString("released")
                                        val rel = relRaw.take(10)
                                        if (rel.length < 10) continue
                                        val sNum = v.optInt("season", 1)
                                        val eNum = v.optInt("episode", 1)
                                        if (sNum <= 0 || eNum <= 0) continue
                                        val code = "S%02dE%02d".format(sNum, eNum)
                                        val tvmEp = tvm?.episodesByCode?.get(code)
                                        val (parisDate, parisTime) = when {
                                            tvmEp != null -> tvmEp.parisDateIso to tvmEp.parisTime
                                            else -> parisDateTimeFromIso(relRaw) ?: convertOriginToParis(rel, useTime, useTz)
                                        }
                                        if (parseIsoDateToMs(parisDate) < recentCutoffMs) continue
                                        val rawT = v.optString("title").ifBlank { v.optString("name") }.trim().ifBlank { tvmEp?.name.orEmpty() }
                                        val epT = if (rawT.isNotEmpty() && StremioClient.needsFrenchTranslation(rawT)) StremioClient.translateToFrench(rawT) else rawT
                                        val rawOv = v.optString("overview").trim().ifBlank { tvmEp?.summary.orEmpty() }
                                        val ov = if (rawOv.isNotEmpty() && StremioClient.needsFrenchTranslation(rawOv)) StremioClient.translateToFrench(rawOv) else rawOv
                                        addEntry(
                                            CalendarEntry(
                                                id = "efep_${baseId}_$code",
                                                kind = "episode",
                                                dateIso = parisDate,
                                                airTime = parisTime,
                                                title = displayTitle,
                                                subtitle = if (epT.isNotBlank()) "$code • $epT" else code,
                                                episodeCode = code,
                                                overview = ov.takeIf { it.isNotBlank() },
                                                poster = displayPoster,
                                                isFollowed = true,
                                                isRecommended = true,
                                                preview = showPreview
                                            )
                                        )
                                        addedFromTmdbOrMeta++
                                    }
                                }
                            } catch (_: Exception) {}
                        }
                    }

                    // 1c) Complément TVMaze complet : ajoute TOUS les épisodes planifiés restants de la saison / saisons suivantes (fuseau exact Europe/Paris !)
                    if (tvm != null) {
                        for (ep in tvm.allFutureEpisodes) {
                            val rawT = ep.name.trim()
                            val epT = if (rawT.isNotEmpty() && StremioClient.needsFrenchTranslation(rawT)) StremioClient.translateToFrench(rawT) else rawT
                            val rawOv = ep.summary.orEmpty()
                            val ov = if (rawOv.isNotEmpty() && StremioClient.needsFrenchTranslation(rawOv)) StremioClient.translateToFrench(rawOv) else rawOv
                            addEntry(
                                CalendarEntry(
                                    id = "tvm_${baseId}_${ep.code}",
                                    kind = "episode",
                                    dateIso = ep.parisDateIso,
                                    airTime = ep.parisTime,
                                    title = displayTitle,
                                    subtitle = if (epT.isNotBlank()) "${ep.code} • $epT" else ep.code,
                                    episodeCode = ep.code,
                                    overview = ov.takeIf { it.isNotBlank() },
                                    poster = displayPoster,
                                    isFollowed = true,
                                    isRecommended = true,
                                    preview = showPreview
                                )
                            )
                        }
                    }
                }
            }

            // 1b) FILMS SUIVIS (Ma liste + Reprendre la lecture) : date de sortie officielle + suites de saga !
            val followedMoviesJobs = followedMovies.distinctBy { it.id.substringBefore(":") }.take(16).map { mov ->
                async {
                    val baseId = mov.id.substringBefore(":")
                    if (key != null) {
                        var tid: Int? = if (baseId.startsWith("tmdb:", true)) baseId.drop(5).toIntOrNull() else null
                        if (tid == null && baseId.startsWith("tt")) {
                            val txt = getString("https://api.themoviedb.org/3/find/$baseId?api_key=$key&external_source=imdb_id&language=fr-FR")
                            if (!txt.isNullOrBlank()) {
                                tid = runCatching { JSONObject(txt).optJSONArray("movie_results")?.optJSONObject(0)?.optInt("id")?.takeIf { it > 0 } }.getOrNull()
                            }
                        }
                        if (tid != null) {
                            val mTxt = getString("https://api.themoviedb.org/3/movie/$tid?api_key=$key&language=fr-FR")
                            if (!mTxt.isNullOrBlank()) {
                                runCatching {
                                    val mv = JSONObject(mTxt)
                                    val title = mv.optString("title").trim().ifBlank { mov.name }
                                    val poster = mv.optString("poster_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w500$it" } ?: mov.poster
                                    val bg = mv.optString("backdrop_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w1280$it" } ?: mov.background
                                    val ov = mv.optString("overview").trim().ifBlank { mov.description.orEmpty() }
                                    val rel = mv.optString("release_date").take(10)
                                    if (rel.length >= 10 && parseIsoDateToMs(rel) >= recentCutoffMs) {
                                        addEntry(
                                            CalendarEntry(
                                                id = "fmov_$tid",
                                                kind = "movie",
                                                dateIso = rel,
                                                airTime = null,
                                                title = title,
                                                subtitle = "Sortie officielle • Suivi",
                                                episodeCode = null,
                                                overview = ov.takeIf { it.isNotBlank() },
                                                poster = poster,
                                                isFollowed = true,
                                                isRecommended = true,
                                                preview = mov.copy(name = title, poster = poster, background = bg)
                                            )
                                        )
                                    }
                                    val colId = mv.optJSONObject("belongs_to_collection")?.optInt("id", 0) ?: 0
                                    if (colId > 0) {
                                        val cTxt = getString("https://api.themoviedb.org/3/collection/$colId?api_key=$key&language=fr-FR")
                                        val parts = if (!cTxt.isNullOrBlank()) JSONObject(cTxt).optJSONArray("parts") else null
                                        if (parts != null) {
                                            for (pi in 0 until parts.length()) {
                                                val part = parts.optJSONObject(pi) ?: continue
                                                val pid = part.optInt("id", 0)
                                                val pRel = part.optString("release_date").take(10)
                                                if (pid <= 0 || pid == tid || pRel.length < 10 || parseIsoDateToMs(pRel) < recentCutoffMs) continue
                                                val pTitle = part.optString("title").trim().ifBlank { part.optString("original_title").trim() }
                                                if (pTitle.isBlank()) continue
                                                val pPoster = part.optString("poster_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w500$it" }
                                                val pBg = part.optString("backdrop_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w1280$it" }
                                                val pOv = part.optString("overview").trim()
                                                val prev = MetaPreview(
                                                    id = "tmdb:$pid",
                                                    type = "movie",
                                                    name = pTitle,
                                                    poster = pPoster,
                                                    background = pBg,
                                                    description = pOv.takeIf { it.isNotBlank() },
                                                    releaseInfo = pRel.take(4)
                                                )
                                                addEntry(
                                                    CalendarEntry(
                                                        id = "fcol_$pid",
                                                        kind = "movie",
                                                        dateIso = pRel,
                                                        airTime = null,
                                                        title = pTitle,
                                                        subtitle = "Suite de $title",
                                                        episodeCode = null,
                                                        overview = pOv.takeIf { it.isNotBlank() },
                                                        poster = pPoster,
                                                        isFollowed = true,
                                                        isRecommended = true,
                                                        preview = prev
                                                    )
                                                )
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    } else if (baseId.startsWith("tt") || baseId.startsWith("tmdb:", true)) {
                        val enc = URLEncoder.encode(baseId, "UTF-8").replace("+", "%20")
                        val mTxt = getString("$PUBLIC_TMDB_FR/meta/movie/$enc.json")
                        if (!mTxt.isNullOrBlank()) {
                            runCatching {
                                val meta = JSONObject(mTxt).optJSONObject("meta") ?: return@runCatching
                                val rel = meta.optString("released").take(10)
                                if (rel.length >= 10 && parseIsoDateToMs(rel) >= recentCutoffMs) {
                                    val title = meta.optString("name").trim().ifBlank { mov.name }
                                    val poster = meta.optString("poster").takeIf { it.startsWith("http") } ?: mov.poster
                                    val ov = meta.optString("description").trim()
                                    addEntry(
                                        CalendarEntry(
                                            id = "efmov_$baseId",
                                            kind = "movie",
                                            dateIso = rel,
                                            airTime = null,
                                            title = title,
                                            subtitle = "Sortie officielle • Suivi",
                                            episodeCode = null,
                                            overview = ov.takeIf { it.isNotBlank() },
                                            poster = poster,
                                            isFollowed = true,
                                            isRecommended = true,
                                            preview = mov.copy(name = title, poster = poster)
                                        )
                                    )
                                }
                            }
                        }
                    }
                }
            }

            // 2) FILMS ANNONCÉS / SORTIES CINÉMA EN FRANCE
            val moviesJob = async {
                if (key != null) {
                    val urls = listOf(
                        "https://api.themoviedb.org/3/movie/upcoming?api_key=$key&language=fr-FR&region=FR&page=1",
                        "https://api.themoviedb.org/3/movie/upcoming?api_key=$key&language=fr-FR&region=FR&page=2",
                        "https://api.themoviedb.org/3/discover/movie?api_key=$key&language=fr-FR&region=FR&primary_release_date.gte=${todayIso()}&sort_by=popularity.desc&page=1"
                    )
                    urls.map { u ->
                        async {
                            val txt = getString(u) ?: return@async
                            try {
                                val arr = JSONObject(txt).optJSONArray("results") ?: return@async
                                for (i in 0 until arr.length()) {
                                    val o = arr.optJSONObject(i) ?: continue
                                    val rel = o.optString("release_date").take(10)
                                    if (parseIsoDateToMs(rel) < recentCutoffMs) continue
                                    val tid = o.optInt("id", 0)
                                    if (tid <= 0) continue
                                    val title = o.optString("title").trim().ifBlank { o.optString("original_title").trim() }
                                    if (title.isBlank()) continue
                                    val poster = o.optString("poster_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w500$it" }
                                    val bg = o.optString("backdrop_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w1280$it" }
                                    val rawOv = o.optString("overview").trim()
                                    val ov = if (rawOv.isNotEmpty() && StremioClient.needsFrenchTranslation(rawOv)) StremioClient.translateToFrench(rawOv) else rawOv
                                    val idStr = "tmdb:$tid"
                                    val isFol = idStr in followedIds || title.lowercase() in followedNames
                                    val prev = MetaPreview(
                                        id = idStr,
                                        type = "movie",
                                        name = title,
                                        poster = poster,
                                        background = bg,
                                        description = ov.takeIf { it.isNotBlank() },
                                        releaseInfo = rel.take(4)
                                    )
                                    addEntry(
                                        CalendarEntry(
                                            id = "mov_$tid",
                                            kind = "movie",
                                            dateIso = rel,
                                            title = title,
                                            subtitle = "Sortie cinéma en France",
                                            episodeCode = null,
                                            overview = ov.takeIf { it.isNotBlank() },
                                            poster = poster,
                                            isFollowed = isFol,
                                            preview = prev
                                        )
                                    )
                                }
                            } catch (_: Exception) {}
                        }
                    }.awaitAll()
                }

                // Secours gratuit TMDB Elfhosted FR (marche 100 % sans clé API !)
                if (entries.count { it.kind == "movie" } < 8) {
                    val yNow = Calendar.getInstance().get(Calendar.YEAR)
                    val catUrls = listOf(
                        "$PUBLIC_TMDB_FR/catalog/movie/tmdb.latest.json",
                        "$PUBLIC_TMDB_FR/catalog/movie/tmdb.year/genre=$yNow.json",
                        "$PUBLIC_TMDB_FR/catalog/movie/tmdb.year/genre=${yNow + 1}.json"
                    )
                    val candidates = mutableListOf<JSONObject>()
                    val seenCand = HashSet<String>()
                    catUrls.map { u -> async { getString(u) } }.awaitAll().forEach { txt ->
                        if (txt.isNullOrBlank()) return@forEach
                        try {
                            val metas = JSONObject(txt).optJSONArray("metas") ?: return@forEach
                            for (i in 0 until metas.length()) {
                                val m = metas.optJSONObject(i) ?: continue
                                val id = m.optString("id")
                                if (id.isBlank() || id == "tmdb:no-content" || !seenCand.add(id)) continue
                                candidates.add(m)
                            }
                        } catch (_: Exception) {}
                    }
                    candidates.take(22).map { cand ->
                        async {
                            val id = cand.optString("id")
                            val enc = URLEncoder.encode(id, "UTF-8").replace("+", "%20")
                            val mTxt = getString("$PUBLIC_TMDB_FR/meta/movie/$enc.json") ?: return@async
                            try {
                                val meta = JSONObject(mTxt).optJSONObject("meta") ?: return@async
                                val rel = meta.optString("released").take(10)
                                if (parseIsoDateToMs(rel) < recentCutoffMs) return@async
                                val title = meta.optString("name").trim()
                                if (title.isBlank()) return@async
                                val poster = meta.optString("poster").takeIf { it.startsWith("http") } ?: cand.optString("poster").takeIf { it.startsWith("http") }
                                val bg = meta.optString("background").takeIf { it.startsWith("http") }
                                val rawOv = meta.optString("description").trim()
                                val ov = if (rawOv.isNotEmpty() && StremioClient.needsFrenchTranslation(rawOv)) StremioClient.translateToFrench(rawOv) else rawOv
                                val imdb = meta.optString("imdb_id").takeIf { it.startsWith("tt") }
                                val finalId = imdb ?: id
                                val isFol = finalId.lowercase() in followedIds || id.lowercase() in followedIds || title.lowercase() in followedNames
                                val prev = MetaPreview(
                                    id = finalId,
                                    type = "movie",
                                    name = title,
                                    poster = poster,
                                    background = bg,
                                    description = ov.takeIf { it.isNotBlank() },
                                    releaseInfo = rel.take(4)
                                )
                                addEntry(
                                    CalendarEntry(
                                        id = "emov_$id",
                                        kind = "movie",
                                        dateIso = rel,
                                        title = title,
                                        subtitle = "Sortie cinéma",
                                        episodeCode = null,
                                        overview = ov.takeIf { it.isNotBlank() },
                                        poster = poster,
                                        isFollowed = isFol,
                                        preview = prev
                                    )
                                )
                            } catch (_: Exception) {}
                        }
                    }.awaitAll()
                }
            }

            // 3) Séries tendances / nouveautés avec prochains épisodes (complète les séries suivies)
            val trendingSeriesJob = async {
                val txt = getString("$PUBLIC_TMDB_FR/catalog/series/tmdb.latest.json")
                if (!txt.isNullOrBlank()) {
                    try {
                        val metas = JSONObject(txt).optJSONArray("metas") ?: JSONArray()
                        val list = (0 until minOf(metas.length(), 10)).mapNotNull { metas.optJSONObject(it) }
                        list.map { cand ->
                            async {
                                val id = cand.optString("id")
                                if (id.isBlank() || id == "tmdb:no-content") return@async
                                val enc = URLEncoder.encode(id, "UTF-8").replace("+", "%20")
                                val mTxt = getString("$PUBLIC_TMDB_FR/meta/series/$enc.json") ?: return@async
                                val meta = JSONObject(mTxt).optJSONObject("meta") ?: return@async
                                val videos = meta.optJSONArray("videos") ?: return@async
                                val sName = meta.optString("name").trim()
                                val poster = meta.optString("poster").takeIf { it.startsWith("http") } ?: cand.optString("poster").takeIf { it.startsWith("http") }
                                val imdb = meta.optString("imdb_id").takeIf { it.startsWith("tt") }
                                val finalId = imdb ?: id
                                val isFol = finalId.lowercase() in followedIds || id.lowercase() in followedIds || sName.lowercase() in followedNames
                                val tvmTrend = fetchTvMazeSchedule(imdb, sName, todayMs)
                                val metaCountry = meta.optString("country").trim()
                                val (defTime, defTz) = inferOriginSchedule(tvmTrend?.networkNames ?: listOfNotNull(metaCountry.takeIf { it.isNotBlank() }))
                                val useTime = tvmTrend?.scheduleTime ?: defTime
                                val useTz = tvmTrend?.originTimezone ?: defTz
                                var added = 0
                                for (i in 0 until videos.length()) {
                                    val v = videos.optJSONObject(i) ?: continue
                                    val relRaw = v.optString("released")
                                    val rel = relRaw.take(10)
                                    if (rel.length < 10) continue
                                    val sNum = v.optInt("season", 1)
                                    val eNum = v.optInt("episode", 1)
                                    if (sNum <= 0 || eNum <= 0) continue
                                    val code = "S%02dE%02d".format(sNum, eNum)
                                    val tvmEp = tvmTrend?.episodesByCode?.get(code)
                                    val (parisDate, parisTime) = when {
                                        tvmEp != null -> tvmEp.parisDateIso to tvmEp.parisTime
                                        else -> parisDateTimeFromIso(relRaw) ?: convertOriginToParis(rel, useTime, useTz)
                                    }
                                    if (parseIsoDateToMs(parisDate) < todayMs) continue
                                    val rawT = v.optString("title").ifBlank { v.optString("name") }.trim()
                                    val epT = if (rawT.isNotEmpty() && StremioClient.needsFrenchTranslation(rawT)) StremioClient.translateToFrench(rawT) else rawT
                                    val prev = MetaPreview(
                                        id = finalId,
                                        type = "series",
                                        name = sName,
                                        poster = poster,
                                        background = meta.optString("background").takeIf { it.startsWith("http") },
                                        description = meta.optString("description").takeIf { it.isNotBlank() }
                                    )
                                    addEntry(
                                        CalendarEntry(
                                            id = "tep_${id}_$code",
                                            kind = "episode",
                                            dateIso = parisDate,
                                            airTime = parisTime,
                                            title = sName,
                                            subtitle = if (epT.isNotBlank()) "$code • $epT" else code,
                                            episodeCode = code,
                                            overview = v.optString("overview").takeIf { it.isNotBlank() },
                                            poster = poster,
                                            isFollowed = isFol,
                                            preview = prev
                                        )
                                    )
                                    added++
                                    if (!isFol && added >= 4) break
                                }
                            }
                        }.awaitAll()
                    } catch (_: Exception) {}
                }
            }

            followedJobs.awaitAll()
            followedMoviesJobs.awaitAll()
            moviesJob.await()
            trendingSeriesJob.await()
        }

        // Tri chronologique propre : dates à venir (>= aujourd'hui) d'abord par ordre croissant,
        // avec les séries suivies mises en avant pour une même date, puis sorties de la semaine passée en bas.
        entries.sortedWith(
            compareBy<CalendarEntry> { parseIsoDateToMs(it.dateIso) < todayMs }
                .thenBy { parseIsoDateToMs(it.dateIso) }
                .thenBy { it.airTime?.replace("h", ":") ?: "99:99" }
                .thenByDescending { it.isFollowed }
                .thenBy { it.title.lowercase() }
        )
    }

    private fun resolveTmdbTvId(baseId: String, apiKey: String): Int? {
        if (baseId.startsWith("tmdb:", true)) return baseId.drop(5).toIntOrNull()
        if (!baseId.startsWith("tt")) return null
        val txt = getString("https://api.themoviedb.org/3/find/$baseId?api_key=$apiKey&external_source=imdb_id&language=fr-FR") ?: return null
        return try {
            JSONObject(txt).optJSONArray("tv_results")?.optJSONObject(0)?.optInt("id")?.takeIf { it > 0 }
        } catch (_: Exception) {
            null
        }
    }
}

@Composable
fun CalendarScreen(appState: AppState) {
    val scope = rememberCoroutineScope()
    val hPad = if (appState.isTV) 42.dp else 16.dp
    var filter by remember { mutableStateOf("all") } // all | followed | episode | movie
    var menuItem by remember { mutableStateOf<MetaPreview?>(null) }

    LaunchedEffect(appState.activeProfileId) {
        if (appState.calendarEntries.isEmpty() && !appState.isLoadingCalendar) {
            appState.refreshCalendar()
        }
    }

    val all = appState.calendarEntries
    val followedCount = remember(all) { all.count { it.isFollowed } }
    val forYouCount = remember(all) { all.count { it.isRecommended } }
    val epCount = remember(all) { all.count { it.kind == "episode" } }
    val movCount = remember(all) { all.count { it.kind == "movie" } }

    val visible = remember(all, filter) {
        when (filter) {
            "followed" -> all.filter { it.isFollowed }
            "foryou" -> all.filter { it.isRecommended }
            "episode" -> all.filter { it.kind == "episode" }
            "movie" -> all.filter { it.kind == "movie" }
            else -> all
        }
    }

    val filterKeys = remember { listOf("all", "followed", "foryou", "episode", "movie") }
    val filterRequesters = remember { filterKeys.associateWith { FocusRequester() } }
    val refreshBtnFocus = remember { FocusRequester() }
    val calListState = rememberLazyListState()
    val calRegistry = remember { TvFocusRegistry() }

    LaunchedEffect(filter) {
        runCatching { calListState.scrollToItem(0) }
    }
    OnNonceChange(appState.homeScrollToTopNonce) {
        runCatching { calListState.animateScrollToItem(0) }
    }
    OnNonceChange(appState.enterTabContentNonce) {
        if (appState.isTV && appState.selectedTab == 5) {
            runCatching { filterRequesters[filter]?.requestFocus() }
        }
    }

    fun filterKeyMod(pos: Int): Modifier {
        if (!appState.isTV) return Modifier
        return Modifier.onPreviewKeyEvent { ev ->
            if (ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
            when (ev.key) {
                Key.DirectionDown -> {
                    if (visible.isNotEmpty()) {
                        scope.launch { focusListItemSafely(0, calListState, calRegistry, animate = false) }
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
                    else runCatching { refreshBtnFocus.requestFocus() }
                    true
                }
                else -> false
            }
        }
    }

    menuItem?.let { target ->
        PosterCardActionDialog(appState = appState, item = target, onDismiss = { menuItem = null })
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF0A0A0F))
            .padding(horizontal = if (appState.isTV) 32.dp else 14.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                modifier = Modifier.weight(1f)
            ) {
                Text(
                    "Calendrier des sorties",
                    color = Color.White,
                    fontSize = if (appState.isTV) 20.sp else 18.sp,
                    fontWeight = FontWeight.Black,
                    maxLines = 1
                )
                if (appState.isTV) {
                    Text(
                        "• Séries suivies & cinéma (heure FR)",
                        color = Color.White.copy(alpha = 0.62f),
                        fontSize = 12.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
            PirateFlixFocusButton(
                text = if (appState.isLoadingCalendar) "Mise à jour..." else "Actualiser",
                icon = Icons.Default.Refresh,
                primary = false,
                fontSize = 12.sp,
                horizontalPadding = 12.dp,
                verticalPadding = 7.dp,
                modifier = Modifier
                    .focusRequester(refreshBtnFocus)
                    .onPreviewKeyEvent { ev ->
                        if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                        when (ev.key) {
                            Key.DirectionDown -> {
                                runCatching { filterRequesters[filter]?.requestFocus() }
                                true
                            }
                            Key.DirectionUp -> {
                                appState.focusTopBarNonce++
                                true
                            }
                            Key.DirectionLeft -> {
                                runCatching { filterRequesters[filterKeys.last()]?.requestFocus() }
                                true
                            }
                            Key.DirectionRight -> true
                            else -> false
                        }
                    },
                onClick = { if (!appState.isLoadingCalendar) scope.launch { appState.refreshCalendar(force = true) } }
            )
        }

        // Filtres compacts avec navigation D-Pad déterministe vers la liste complète des sorties (zéro blocage !)
        Row(
            horizontalArrangement = Arrangement.spacedBy(8.dp),
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier
                .fillMaxWidth()
                .horizontalScroll(rememberScrollState())
                .padding(vertical = 1.dp)
        ) {
            PirateFlixFocusPill(
                text = "Tout (${all.size})",
                icon = Icons.Default.CalendarMonth,
                selected = filter == "all",
                onClick = { filter = "all" },
                modifier = Modifier.focusRequester(filterRequesters["all"]!!).then(filterKeyMod(0)),
                fontSize = 12.sp,
                iconSize = 15.dp,
                horizontalPadding = 12.dp,
                verticalPadding = 6.dp
            )
            PirateFlixFocusPill(
                text = "Mes suivis ($followedCount)",
                icon = Icons.Default.Star,
                selected = filter == "followed",
                accentColor = Color(0xFFCA8A04),
                onClick = { filter = "followed" },
                modifier = Modifier.focusRequester(filterRequesters["followed"]!!).then(filterKeyMod(1)),
                fontSize = 12.sp,
                iconSize = 15.dp,
                horizontalPadding = 12.dp,
                verticalPadding = 6.dp
            )
            PirateFlixFocusPill(
                text = "Pour vous ($forYouCount)",
                icon = Icons.Default.AutoAwesome,
                selected = filter == "foryou",
                accentColor = Color(0xFF9333EA),
                onClick = { filter = "foryou" },
                modifier = Modifier.focusRequester(filterRequesters["foryou"]!!).then(filterKeyMod(2)),
                fontSize = 12.sp,
                iconSize = 15.dp,
                horizontalPadding = 12.dp,
                verticalPadding = 6.dp
            )
            PirateFlixFocusPill(
                text = "Séries ($epCount)",
                icon = Icons.Default.Tv,
                selected = filter == "episode",
                accentColor = Color(0xFF2563EB),
                onClick = { filter = "episode" },
                modifier = Modifier.focusRequester(filterRequesters["episode"]!!).then(filterKeyMod(3)),
                fontSize = 12.sp,
                iconSize = 15.dp,
                horizontalPadding = 12.dp,
                verticalPadding = 6.dp
            )
            PirateFlixFocusPill(
                text = "Films cinéma ($movCount)",
                icon = Icons.Default.Movie,
                selected = filter == "movie",
                accentColor = Color(0xFF16A34A),
                onClick = { filter = "movie" },
                modifier = Modifier.focusRequester(filterRequesters["movie"]!!).then(filterKeyMod(4)),
                fontSize = 12.sp,
                iconSize = 15.dp,
                horizontalPadding = 12.dp,
                verticalPadding = 6.dp
            )
        }

        if (appState.isLoadingCalendar && all.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    CircularProgressIndicator(color = PirateFlixAccent)
                    Text("Chargement du calendrier des séries et sorties cinéma...", color = Color.White.copy(alpha = 0.78f))
                }
            }
        } else if (visible.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text(
                    when (filter) {
                        "followed" -> "Aucun prochain épisode ou sortie cinéma détecté pour vos séries/films suivis. Ajoutez vos séries en cours dans Ma liste pour les suivre ici !"
                        "foryou" -> "Aucune sortie personnalisée pour l'instant. Regardez ou ajoutez des titres à Ma liste."
                        "episode" -> "Aucun épisode à venir trouvé pour le moment."
                        "movie" -> "Aucune sortie cinéma trouvée pour le moment."
                        else -> "Aucune sortie trouvée pour le moment."
                    },
                    color = Color.White.copy(alpha = 0.7f),
                    fontSize = 14.sp
                )
            }
        } else {
            // Navigation D-Pad déterministe item par item — mise en page compacte et haute lisibilité (3 à 4 sorties visibles à la fois !)
            LazyColumn(
                state = calListState,
                modifier = Modifier.weight(1f).fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(6.dp),
                contentPadding = PaddingValues(top = 2.dp, bottom = 36.dp)
            ) {
                itemsIndexed(visible, key = { _, e -> e.id }, contentType = { _, _ -> "cal_entry" }) { idx, entry ->
                    val showDateHeader = idx == 0 || visible[idx - 1].dateIso != entry.dateIso
                    val originKey = "cal::${entry.id}"
                    val cardModifier = rememberCardRestoreFocusModifier(appState, originKey)
                        .tvVerticalListDpad(
                            isTV = appState.isTV,
                            index = idx,
                            count = visible.size,
                            listState = calListState,
                            registry = calRegistry,
                            scope = scope,
                            onUpFromFirst = { runCatching { filterRequesters[filter]?.requestFocus() } }
                        )
                    Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                        if (showDateHeader) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp),
                                modifier = Modifier.padding(top = if (idx == 0) 2.dp else 8.dp, bottom = 1.dp)
                            ) {
                                Text(
                                    CalendarService.formatFrenchDateHeader(entry.dateIso),
                                    color = Color.White,
                                    fontWeight = FontWeight.Black,
                                    fontSize = if (appState.isTV) 14.sp else 13.sp
                                )
                                val cd = CalendarService.countdownLabel(entry.dateIso)
                                if (cd.isNotBlank()) {
                                    Text(
                                        cd,
                                        color = Color(0xFFFECACA),
                                        fontSize = 10.sp,
                                        fontWeight = FontWeight.Bold,
                                        modifier = Modifier
                                            .clip(RoundedCornerShape(999.dp))
                                            .background(Color(0xFF7F1D1D))
                                            .padding(horizontal = 8.dp, vertical = 2.dp)
                                    )
                                }
                            }
                        }
                        CalendarEntryRow(
                            entry = entry,
                            isTV = appState.isTV,
                            modifier = cardModifier,
                            onClick = { appState.openDetail(entry.preview, originKey = originKey) },
                            onLongClick = { menuItem = entry.preview }
                        )
                    }
                }
            }
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun CalendarEntryRow(
    entry: CalendarEntry,
    isTV: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
    onLongClick: () -> Unit
) {
    val badgeBg = when {
        entry.isFollowed -> PirateFlixAccent
        entry.kind == "movie" -> Color(0xFF15803D)
        else -> Color(0xFF1D4ED8)
    }
    val badgeLabel = when {
        entry.isFollowed && entry.kind == "episode" -> "★ MA SÉRIE"
        entry.isFollowed && entry.kind == "movie" -> "★ MON FILM"
        entry.kind == "movie" -> "🎬 CINÉMA"
        else -> "📺 SÉRIE"
    }

    val interactionSource = remember { MutableInteractionSource() }
    val interactionFocused by interactionSource.collectIsFocusedAsState()
    var rawFocused by remember { mutableStateOf(false) }
    val isFocused = rawFocused || interactionFocused
    val shape = RoundedCornerShape(12.dp)
    // Fond sombre à fort contraste même au focus (fini le bloc blanc aveuglant !),
    // identifié nettement par un contour blanc net 3dp + barre rouge gauche + chevron lumineux.
    val bgColor = if (isFocused) Color(0xFF1F2338) else Color(0xFF121420)
    val borderColor = if (isFocused) Color.White else Color.White.copy(alpha = 0.11f)
    val borderWidth = if (isFocused) 3.dp else 1.dp

    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = modifier
            .fillMaxWidth()
            .zIndex(if (isFocused) 10f else 0f)
            .clip(shape)
            .background(bgColor)
            .border(borderWidth, borderColor, shape)
            .onFocusChanged { rawFocused = it.isFocused || it.hasFocus }
            .onDpadLongPress(onLongClick)
            .combinedClickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = { if (!DpadLongPressGuard.shouldIgnoreResidualClick()) onClick() },
                onLongClick = onLongClick
            )
            .padding(horizontal = if (isTV) 10.dp else 9.dp, vertical = if (isTV) 8.dp else 7.dp)
    ) {
        // Repère vertical rouge vif sur la carte sélectionnée (lisible sans éblouir)
        Box(
            modifier = Modifier
                .width(if (isFocused) 4.dp else 0.dp)
                .height(if (isTV) 58.dp else 52.dp)
                .clip(RoundedCornerShape(999.dp))
                .background(if (isFocused) PirateFlixAccent else Color.Transparent)
        )
        if (isFocused) Spacer(Modifier.width(8.dp))

        Box(
            modifier = Modifier
                .size(width = if (isTV) 44.dp else 40.dp, height = if (isTV) 64.dp else 58.dp)
                .clip(RoundedCornerShape(8.dp))
                .background(Color(0xFF222538))
        ) {
            val ctx = LocalContext.current
            val posterReq = remember(entry.poster) {
                if (entry.poster.isNullOrBlank()) null
                else ImageRequest.Builder(ctx)
                    .data(entry.poster)
                    .size(120, 180)
                    .precision(Precision.INEXACT)
                    .allowHardware(true)
                    .crossfade(false)
                    .build()
            }
            if (posterReq != null) {
                AsyncImage(
                    model = posterReq,
                    contentDescription = entry.title,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize()
                )
            } else {
                Icon(
                    if (entry.kind == "movie") Icons.Default.Movie else Icons.Default.Tv,
                    contentDescription = null,
                    tint = Color.White.copy(alpha = 0.5f),
                    modifier = Modifier.align(Alignment.Center)
                )
            }
        }
        Spacer(Modifier.width(12.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(7.dp)) {
                Text(
                    badgeLabel,
                    color = Color.White,
                    fontSize = 10.sp,
                    fontWeight = FontWeight.Black,
                    modifier = Modifier
                        .clip(RoundedCornerShape(5.dp))
                        .background(badgeBg)
                        .padding(horizontal = 6.dp, vertical = 2.dp)
                )
                Text(
                    entry.title,
                    color = Color.White,
                    fontWeight = FontWeight.Black,
                    fontSize = if (isTV) 15.sp else 14.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false)
                )
            }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (!entry.subtitle.isNullOrBlank()) {
                    Text(
                        entry.subtitle,
                        color = Color(0xFFBAE6FD),
                        fontWeight = FontWeight.SemiBold,
                        fontSize = if (isTV) 12.5.sp else 12.sp,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.weight(1f, fill = false)
                    )
                }
                Text(
                    CalendarService.formatShortFrenchDate(entry.dateIso),
                    color = Color(0xFFE2E8F0),
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1
                )
                if (entry.kind == "episode" && !entry.airTime.isNullOrBlank()) {
                    Text(
                        "🕒 ${entry.airTime}",
                        color = Color(0xFFFDE047),
                        fontSize = 11.sp,
                        fontWeight = FontWeight.Black,
                        maxLines = 1,
                        modifier = Modifier
                            .clip(RoundedCornerShape(6.dp))
                            .background(Color(0xFF2C2308))
                            .border(1.dp, Color(0xFFFACC15).copy(alpha = 0.72f), RoundedCornerShape(6.dp))
                            .padding(horizontal = 6.dp, vertical = 1.dp)
                    )
                }
                val rowCd = CalendarService.countdownLabel(entry.dateIso)
                if (rowCd.isNotBlank()) {
                    Text(
                        rowCd,
                        color = Color(0xFFFECACA),
                        fontSize = 10.5.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        modifier = Modifier
                            .clip(RoundedCornerShape(6.dp))
                            .background(Color(0xFF45121A))
                            .padding(horizontal = 6.dp, vertical = 1.dp)
                    )
                }
            }
            if (!entry.overview.isNullOrBlank()) {
                Text(
                    entry.overview,
                    color = Color.White.copy(alpha = 0.72f),
                    fontSize = 11.5.sp,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
        }
        Spacer(Modifier.width(8.dp))
        Box(
            contentAlignment = Alignment.Center,
            modifier = Modifier
                .size(if (isTV) 28.dp else 24.dp)
                .clip(CircleShape)
                .background(if (isFocused) Color.White else Color.White.copy(alpha = 0.08f))
        ) {
            Icon(
                Icons.Default.ChevronRight,
                contentDescription = null,
                tint = if (isFocused) Color.Black else Color.White.copy(alpha = 0.7f),
                modifier = Modifier.size(18.dp)
            )
        }
    }
}
