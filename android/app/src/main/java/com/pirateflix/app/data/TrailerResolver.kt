package com.pirateflix.app.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONObject
import java.net.URLEncoder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

data class ResolvedTrailerTrack(
    val videoId: String,
    val langTag: String, // "VF" or "VO"
    val title: String,
    val hlsUrl: String,
    val durationSec: Int,
    val captions: List<StremioSubtitle>
)

data class TrailerBundle(
    val vf: ResolvedTrailerTrack?,
    val vo: ResolvedTrailerTrack?
) {
    val hasAny: Boolean get() = vf != null || vo != null
}

/**
 * Résolveur natif 100 % autonome des bandes-annonces officielles (VF en priorité -> VO en secours) :
 * - Découverte VF via TMDB API (fr-FR) + TMDB Public FR (tmdb.elfhosted.com)
 * - Découverte VO via TMDB API (en-US) + Cinemeta (v3-cinemeta.strem.io)
 * - Résolution directe du flux HLS (.m3u8) + sous-titres WebVTT via YouTube Innertube IOS
 *   (lecture 100 % native dans ExoPlayer avec VF/VO, ST, Voix ST HD et AD !)
 */
object TrailerResolver {
    private val http = OkHttpClient.Builder()
        .connectTimeout(7, TimeUnit.SECONDS)
        .readTimeout(9, TimeUnit.SECONDS)
        .followRedirects(true)
        .build()

    private val cache = ConcurrentHashMap<String, Pair<Long, TrailerBundle>>()
    private val resolveCache = ConcurrentHashMap<String, Pair<Long, ResolvedTrailerTrack?>>()
    private const val IOS_UA = "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X; fr_FR)"
    private val JSON_MT = "application/json; charset=utf-8".toMediaType()

    private fun fetchJson(url: String): JSONObject? = runCatching {
        val req = Request.Builder()
            .url(url)
            .header("User-Agent", "Mozilla/5.0")
            .header("Accept", "application/json")
            .build()
        http.newCall(req).execute().use { resp ->
            if (!resp.isSuccessful) return null
            val body = resp.body?.string().orEmpty()
            if (body.isBlank()) null else JSONObject(body)
        }
    }.getOrNull()

    private fun extractTmdbCandidates(obj: JSONObject?): List<String> {
        val arr = obj?.optJSONArray("results") ?: return emptyList()
        val scored = mutableListOf<Pair<Int, String>>()
        for (i in 0 until arr.length()) {
            val v = arr.optJSONObject(i) ?: continue
            if (!v.optString("site").equals("YouTube", ignoreCase = true)) continue
            val key = v.optString("key").replace(Regex("[^A-Za-z0-9_-]"), "")
            if (key.length < 6) continue
            val type = v.optString("type").lowercase()
            val name = v.optString("name").lowercase()
            var sc = 0
            if (type == "trailer") sc += 40 else if (type == "teaser") sc += 15
            if (v.optBoolean("official", false)) sc += 20
            if (name.contains("vf") || name.contains("français") || name.contains("francais") || name.contains("bande-annonce") || name.contains("bande annonce")) sc += 15
            if (name.contains("vost")) sc -= 10
            scored.add(Pair(-sc, key))
        }
        return scored.sortedBy { it.first }.map { it.second }.distinct()
    }

    private fun extractStremioTrailers(obj: JSONObject?): List<String> {
        val arr = obj?.optJSONObject("meta")?.optJSONArray("trailers") ?: return emptyList()
        val out = mutableListOf<String>()
        for (i in 0 until arr.length()) {
            val s = arr.optJSONObject(i)?.optString("source")?.replace(Regex("[^A-Za-z0-9_-]"), "").orEmpty()
            if (s.length >= 6 && !out.contains(s)) out.add(s)
        }
        return out
    }

    private fun resolveVideoIos(videoId: String, langTag: String): ResolvedTrailerTrack? {
        val vid = videoId.replace(Regex("[^A-Za-z0-9_-]"), "").take(16)
        if (vid.length < 6) return null
        val key = "$vid:$langTag"
        val now = System.currentTimeMillis()
        resolveCache[key]?.let { (ts, cached) ->
            if (now - ts < 20 * 60_000L) return cached
        }
        val payload = JSONObject()
            .put("videoId", vid)
            .put(
                "context",
                JSONObject().put(
                    "client",
                    JSONObject()
                        .put("clientName", "IOS")
                        .put("clientVersion", "20.10.4")
                        .put("deviceMake", "Apple")
                        .put("deviceModel", "iPhone16,2")
                        .put("hl", "fr")
                        .put("gl", "FR")
                )
            ).toString()

        val result = runCatching {
            val req = Request.Builder()
                .url("https://www.youtube.com/youtubei/v1/player?prettyPrint=false")
                .header("Content-Type", "application/json")
                .header("User-Agent", IOS_UA)
                .post(payload.toRequestBody(JSON_MT))
                .build()
            http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@use null
                val d = JSONObject(resp.body?.string().orEmpty())
                val status = d.optJSONObject("playabilityStatus")?.optString("status").orEmpty()
                val hlsUrl = d.optJSONObject("streamingData")?.optString("hlsManifestUrl").orEmpty()
                if (status != "OK" || hlsUrl.isBlank()) return@use null
                val vd = d.optJSONObject("videoDetails")
                val title = vd?.optString("title").orEmpty()
                val dur = vd?.optString("lengthSeconds")?.toIntOrNull() ?: 0
                val capsArr = d.optJSONObject("captions")
                    ?.optJSONObject("playerCaptionsTracklistRenderer")
                    ?.optJSONArray("captionTracks")
                val subs = mutableListOf<StremioSubtitle>()
                if (capsArr != null) {
                    var enBaseUrl = ""
                    var firstBaseUrl = ""
                    for (i in 0 until capsArr.length()) {
                        val c = capsArr.optJSONObject(i) ?: continue
                        val baseU = c.optString("baseUrl").trim()
                        if (baseU.isBlank()) continue
                        val lc = c.optString("languageCode").lowercase()
                        if (firstBaseUrl.isBlank()) firstBaseUrl = baseU
                        if (enBaseUrl.isBlank() && lc.startsWith("en")) enBaseUrl = baseU
                        val vttUrl = if (baseU.contains("fmt=")) baseU else "$baseU${if (baseU.contains("?")) "&" else "?"}fmt=vtt"
                        subs.add(
                            StremioSubtitle(
                                id = "yt_cap_${vid}_$i",
                                url = vttUrl,
                                lang = if (lc.startsWith("fr")) "fra" else lc.ifBlank { "und" }
                            )
                        )
                    }
                    // Si aucune piste FR native n'est fournie par YouTube, ajouter la traduction FR officielle YouTube (&tlang=fr&fmt=vtt) pour VOSTFR + Voix ST !
                    if (subs.none { it.lang.startsWith("fr") }) {
                        val srcBase = enBaseUrl.ifBlank { firstBaseUrl }
                        if (srcBase.isNotBlank()) {
                            val sep = if (srcBase.contains("?")) "&" else "?"
                            val trUrl = "$srcBase${sep}tlang=fr&fmt=vtt"
                            subs.add(0, StremioSubtitle(id = "yt_cap_${vid}_fr_tr", url = trUrl, lang = "fra"))
                        }
                    }
                }
                subs.sortBy { if (it.lang.startsWith("fr")) 0 else 1 }
                ResolvedTrailerTrack(
                    videoId = vid,
                    langTag = langTag,
                    title = title,
                    hlsUrl = hlsUrl,
                    durationSec = dur,
                    captions = subs
                )
            }
        }.getOrNull()

        resolveCache[key] = Pair(now, result)
        return result
    }

    suspend fun discover(itemId: String, itemType: String, tmdbKey: String? = null): TrailerBundle = withContext(Dispatchers.IO) {
        val normType = if (itemType == "movie") "movie" else "series"
        val cleanId = itemId.trim()
        if (cleanId.isBlank()) return@withContext TrailerBundle(null, null)
        val cacheKey = "$normType:$cleanId:${!tmdbKey.isNullOrBlank()}"
        val now = System.currentTimeMillis()
        cache[cacheKey]?.let { (ts, cached) ->
            if (now - ts < 20 * 60_000L) return@withContext cached
        }

        val encId = URLEncoder.encode(cleanId, "UTF-8")
        val tmdbEp = if (normType == "movie") "movie" else "tv"
        val key = tmdbKey?.trim().orEmpty()

        val (vfIds, voIds) = coroutineScope {
            val tmdbJob = async {
                if (key.isBlank()) return@async Pair(emptyList<String>(), emptyList<String>())
                var tid = ""
                if (cleanId.startsWith("tmdb:")) {
                    tid = cleanId.removePrefix("tmdb:").substringBefore(":")
                } else if (cleanId.startsWith("tt")) {
                    val fd = fetchJson("https://api.themoviedb.org/3/find/$encId?api_key=${URLEncoder.encode(key, "UTF-8")}&external_source=imdb_id")
                    val arr = fd?.optJSONArray(if (normType == "movie") "movie_results" else "tv_results")
                        ?: fd?.optJSONArray("movie_results")
                        ?: fd?.optJSONArray("tv_results")
                    if (arr != null && arr.length() > 0) {
                        tid = arr.optJSONObject(0)?.optInt("id", 0)?.takeIf { it > 0 }?.toString().orEmpty()
                    }
                }
                if (tid.isBlank()) return@async Pair(emptyList<String>(), emptyList<String>())
                val frD = fetchJson("https://api.themoviedb.org/3/$tmdbEp/$tid/videos?api_key=${URLEncoder.encode(key, "UTF-8")}&language=fr-FR")
                val enD = fetchJson("https://api.themoviedb.org/3/$tmdbEp/$tid/videos?api_key=${URLEncoder.encode(key, "UTF-8")}&language=en-US")
                Pair(extractTmdbCandidates(frD), extractTmdbCandidates(enD))
            }
            val frPublicJob = async {
                val d = fetchJson("https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D/meta/$normType/$encId.json")
                extractStremioTrailers(d)
            }
            val voCinemetaJob = async {
                val d = fetchJson("https://v3-cinemeta.strem.io/meta/$normType/$encId.json")
                extractStremioTrailers(d)
            }
            val (apiVf, apiVo) = tmdbJob.await()
            val pubFr = frPublicJob.await()
            val cmVo = voCinemetaJob.await()
            Pair((apiVf + pubFr).distinct(), (apiVo + cmVo).distinct())
        }

        val vfDistinct = vfIds.filterNot { voIds.contains(it) }.ifEmpty { vfIds }
        val voDistinct = voIds.filterNot { vfDistinct.contains(it) }.ifEmpty { voIds }

        val (vfTrack, voTrack) = coroutineScope {
            val vfJob = async {
                vfDistinct.take(3).firstNotNullOfOrNull { resolveVideoIos(it, "VF") }
            }
            val voJob = async {
                voDistinct.take(3).firstNotNullOfOrNull { resolveVideoIos(it, "VO") }
            }
            Pair(vfJob.await(), voJob.await())
        }

        val same = vfTrack != null && voTrack != null && vfTrack.videoId == voTrack.videoId && vfIds.none { !voIds.contains(it) }
        val bundle = TrailerBundle(
            vf = if (same) null else vfTrack,
            vo = voTrack ?: vfTrack
        )
        if (bundle.hasAny) {
            cache[cacheKey] = Pair(now, bundle)
        }
        bundle
    }
}
