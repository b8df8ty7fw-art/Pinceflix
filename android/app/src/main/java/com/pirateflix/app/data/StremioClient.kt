package com.pirateflix.app.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import okhttp3.ConnectionPool
import okhttp3.OkHttpClient
import okhttp3.Request
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

object StremioClient {
    const val PUBLIC_TMDB_FR_BASE = "https://tmdb.elfhosted.com/%7B%22language%22%3A%22fr-FR%22%7D"

    val http: OkHttpClient = OkHttpClient.Builder()
        .connectionPool(ConnectionPool(8, 5, TimeUnit.MINUTES))
        .retryOnConnectionFailure(true)
        .connectTimeout(12, TimeUnit.SECONDS)
        .readTimeout(25, TimeUnit.SECONDS)
        .followRedirects(true)
        .followSslRedirects(true)
        .build()

    // Cache 5 min des URLs AllDebrid CDN directes pré-résolues (supprime les 302 en série au clic Lecture !)
    private val directUrlCache = ConcurrentHashMap<String, Pair<Long, String>>()
    private val directUrlInFlight = ConcurrentHashMap.newKeySet<String>()

    fun getCachedDirectUrl(rawUrl: String): String {
        val hit = directUrlCache[rawUrl]
        if (hit != null && (System.currentTimeMillis() - hit.first) < 300_000L) {
            return hit.second
        }
        return rawUrl
    }

    suspend fun resolveDirectAllDebridUrl(rawUrl: String, allowHttpLiveTv: Boolean = false): String = withContext(Dispatchers.IO) {
        if (!isSafeDirectStreamUrl(rawUrl, allowHttpLiveTv = allowHttpLiveTv)) return@withContext rawUrl
        val cached = directUrlCache[rawUrl]
        if (cached != null && (System.currentTimeMillis() - cached.first) < 300_000L) {
            return@withContext cached.second
        }
        try {
            val req = Request.Builder()
                .url(rawUrl)
                .header("User-Agent", "PirateFlix-Android/4.1.0")
                .header("Range", "bytes=0-0")
                .build()
            http.newCall(req).execute().use { resp ->
                val finalUrl = resp.request.url.toString()
                if (finalUrl.isNotBlank() && isSafeDirectStreamUrl(finalUrl, allowHttpLiveTv = allowHttpLiveTv)) {
                    directUrlCache[rawUrl] = System.currentTimeMillis() to finalUrl
                    return@withContext finalUrl
                }
            }
        } catch (_: Exception) {}
        rawUrl
    }

    suspend fun preResolveTopStreamUrls(urls: List<String>) = withContext(Dispatchers.IO) {
        urls.distinct().take(2).forEach { u ->
            if (!isSafeDirectStreamUrl(u, allowHttpLiveTv = false)) return@forEach
            val hit = directUrlCache[u]
            if (hit != null && (System.currentTimeMillis() - hit.first) < 240_000L) return@forEach
            if (!directUrlInFlight.add(u)) return@forEach
            try {
                resolveDirectAllDebridUrl(u, allowHttpLiveTv = false)
            } finally {
                directUrlInFlight.remove(u)
            }
        }
    }

    private val genreFrMap = mapOf(
        "action" to "Action",
        "adventure" to "Aventure",
        "action & adventure" to "Action & Aventure",
        "animation" to "Animation",
        "biography" to "Biographie",
        "comedy" to "Comédie",
        "crime" to "Policier",
        "documentary" to "Documentaire",
        "drama" to "Drame",
        "family" to "Familial",
        "fantasy" to "Fantastique",
        "history" to "Histoire",
        "horror" to "Horreur",
        "kids" to "Enfants",
        "music" to "Musique",
        "mystery" to "Mystère",
        "romance" to "Romance",
        "sci-fi" to "Science-Fiction",
        "science fiction" to "Science-Fiction",
        "sci-fi & fantasy" to "Science-Fiction & Fantastique",
        "thriller" to "Thriller",
        "war" to "Guerre",
        "war & politics" to "Guerre & Politique",
        "western" to "Western"
    )

    fun translateGenres(genres: List<String>): List<String> =
        genres.map { g -> genreFrMap[g.trim().lowercase()] ?: g.trim() }.filter { it.isNotEmpty() }

    fun translateCatalogTitle(raw: String, type: String): String {
        val low = raw.trim().lowercase()
        return when (low) {
            "popular" -> if (type == "series") "Séries populaires" else "Films populaires"
            "top" -> if (type == "series") "Séries les mieux notées" else "Films les mieux notés"
            "featured" -> if (type == "series") "Séries à la une" else "Films à la une"
            "trending" -> if (type == "series") "Séries tendances" else "Films tendances"
            "new" -> if (type == "series") "Nouvelles séries" else "Nouveaux films"
            else -> raw
                .replace("Popular", "Populaires")
                .replace("Trending", "Tendances")
                .replace("Featured", "À la une")
                .replace("Top Rated", "Mieux notés")
                .replace("Movies", "Films")
                .replace("Movie", "Film")
                .replace("Series", "Séries")
        }
    }

    fun baseURL(manifestURL: String): String {
        val clean = manifestURL.trim()
        return if (clean.endsWith("/manifest.json")) clean.removeSuffix("/manifest.json") else clean.trimEnd('/')
    }

    suspend fun getString(url: String, headers: Map<String, String> = emptyMap()): String? = withContext(Dispatchers.IO) {
        try {
            val builder = Request.Builder()
                .url(url)
                .header("User-Agent", "PirateFlix/5.2.1 (https://github.com/b8df8ty7fw-art/PirateFlix)")
            headers.forEach { (k, v) -> builder.header(k, v) }
            http.newCall(builder.build()).execute().use { resp ->
                if (!resp.isSuccessful) return@withContext null
                resp.body?.string()
            }
        } catch (_: Exception) {
            null
        }
    }

    suspend fun fetchManifest(manifestURL: String): StremioManifest? {
        val url = if (manifestURL.trim().endsWith("/manifest.json")) manifestURL.trim()
        else "${manifestURL.trim().trimEnd('/')}/manifest.json"
        val txt = getString(url) ?: return null
        return try {
            val obj = JSONObject(txt)
            val cats = mutableListOf<StremioCatalogDef>()
            val arr = obj.optJSONArray("catalogs") ?: JSONArray()
            for (i in 0 until arr.length()) {
                val c = arr.optJSONObject(i) ?: continue
                val type = c.optString("type")
                val id = c.optString("id")
                val name = c.optString("name", id)
                val extras = c.optJSONArray("extra") ?: JSONArray()
                var hasRequired = false
                var hasSearch = false
                var hasOtherRequired = false
                for (j in 0 until extras.length()) {
                    val ex = extras.optJSONObject(j) ?: continue
                    val exName = ex.optString("name", "").lowercase()
                    val req = ex.optBoolean("isRequired", false)
                    if (req) hasRequired = true
                    if (exName == "search") hasSearch = true
                    else if (req) hasOtherRequired = true
                }
                if (type.isNotBlank() && id.isNotBlank()) {
                    cats.add(StremioCatalogDef(type, id, name, !hasRequired, hasSearch && !hasOtherRequired))
                }
            }
            StremioManifest(
                id = obj.optString("id", "addon"),
                name = obj.optString("name", "AIOStreams"),
                catalogs = cats
            )
        } catch (_: Exception) {
            null
        }
    }

    suspend fun fetchCatalog(base: String, type: String, catalogId: String): List<MetaPreview> {
        val enc = URLEncoder.encode(catalogId, "UTF-8").replace("+", "%20")
        val txt = getString("$base/catalog/$type/$enc.json") ?: return emptyList()
        return parseMetasArray(txt, type)
    }

    fun isTvCatalog(cat: StremioCatalogDef): Boolean {
        val t = cat.type.lowercase()
        val n = "${cat.name} ${cat.id}".lowercase()
        if (t in setOf("tv", "channel", "channels", "live", "iptv", "radio", "events", "sports")) return true
        if (t == "movie" || t == "series" || t == "anime") {
            return Regex("\\b(tv|tnt|cha[îi]ne|live|direct|iptv|canal\\+|bein|rmc|tf1|france\\s*tv)\\b").containsMatchIn(n)
        }
        return true
    }

    suspend fun searchTvCatalogs(manifestUrls: List<String>, query: String): List<TvChannelItem> = coroutineScope {
        val q = URLEncoder.encode(query.trim(), "UTF-8").replace("+", "%20")
        val seen = HashSet<String>()
        val out = mutableListOf<TvChannelItem>()
        val jobs = mutableListOf<kotlinx.coroutines.Deferred<List<TvChannelItem>>>()
        for (mUrl in manifestUrls.distinct()) {
            val base = baseURL(mUrl)
            val mf = fetchManifest(mUrl) ?: continue
            val tvCats = mf.catalogs.filter { it.isSearchable && isTvCatalog(it) }.take(8)
            for (cat in tvCats) {
                val enc = URLEncoder.encode(cat.id, "UTF-8").replace("+", "%20")
                jobs.add(async {
                    val txt = getString("$base/catalog/${cat.type}/$enc/search=$q.json") ?: return@async emptyList()
                    parseMetasArray(txt, cat.type).mapNotNull { m ->
                        if (Regex("^(tt\\d+|tmdb:\\d+)$", RegexOption.IGNORE_CASE).matches(m.id) && (m.type == "movie" || m.type == "series")) {
                            return@mapNotNull null
                        }
                        TvChannelItem(
                            id = m.id,
                            type = m.type,
                            name = m.name,
                            logo = m.poster ?: m.background,
                            category = cat.name.ifBlank { "TV en direct" },
                            genres = m.genres,
                            sourceBaseUrl = base
                        )
                    }
                })
            }
        }
        for (j in jobs) {
            for (ch in j.await()) {
                if (seen.add(ch.uniqueKey)) out.add(ch.copy(channelNumber = out.size + 1))
            }
        }
        out
    }

    suspend fun search(base: String, manifest: StremioManifest?, query: String): List<MetaPreview> = coroutineScope {
        val q = URLEncoder.encode(query.trim(), "UTF-8").replace("+", "%20")
        val urls = mutableListOf(
            "https://v3-cinemeta.strem.io/catalog/movie/top/search=$q.json" to "movie",
            "https://v3-cinemeta.strem.io/catalog/series/top/search=$q.json" to "series",
            "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/search=$q.json" to "movie",
            "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/search=$q.json" to "series"
        )
        manifest?.catalogs?.take(4)?.forEach { cat ->
            val enc = URLEncoder.encode(cat.id, "UTF-8").replace("+", "%20")
            urls.add("$base/catalog/${cat.type}/$enc/search=$q.json" to cat.type)
        }
        val batches = urls.map { (u, t) -> async { getString(u)?.let { parseMetasArray(it, t) } ?: emptyList() } }
        val seen = HashSet<String>()
        val out = mutableListOf<MetaPreview>()
        for (b in batches) {
            for (m in b.await()) {
                if (seen.add(m.uniqueKey)) out.add(m)
            }
        }
        out.take(40)
    }

    suspend fun fetchMeta(base: String?, type: String, id: String): MetaDetail? {
        val encId = URLEncoder.encode(id, "UTF-8").replace("+", "%20")
        val urls = mutableListOf<String>()
        if (!base.isNullOrBlank()) urls.add("$base/meta/$type/$encId.json")
        urls.add("$PUBLIC_TMDB_FR_BASE/meta/$type/$encId.json")
        if (id.startsWith("tt")) urls.add("https://v3-cinemeta.strem.io/meta/$type/$encId.json")
        for (u in urls) {
            val txt = getString(u) ?: continue
            val parsed = parseMetaDetail(txt, type, id)
            if (parsed != null) return parsed
        }
        return null
    }

    suspend fun enrichFrench(base: String?, meta: MetaDetail, apiKey: String?): MetaDetail = coroutineScope {
        val isMovie = meta.type == "movie"
        val endpoint = if (isMovie) "movie" else "tv"
        var name = meta.name
        var desc = meta.description
        var poster = meta.poster
        var bg = meta.background
        var genres = translateGenres(meta.genres)
        var rating = meta.imdbRating
        var release = meta.releaseInfo
        var rawRelease = meta.rawReleaseInfo ?: meta.releaseInfo
        var runtime = meta.runtime
        var status = meta.status
        var numberOfSeasons = meta.numberOfSeasons
        var numberOfEpisodes = meta.numberOfEpisodes
        var videos = meta.videos
        var streamId = meta.id
        var origLang = meta.originalLanguage

        // 1. TMDB API FR si clé disponible
        val key = apiKey?.trim()
        var tmdbId: Int? = if (meta.id.lowercase().startsWith("tmdb:")) {
            meta.id.drop(5).substringBefore(":").toIntOrNull()
        } else null

        if (!key.isNullOrEmpty()) {
            if (tmdbId == null && meta.id.startsWith("tt")) {
                val findTxt = getString("https://api.themoviedb.org/3/find/${meta.id}?api_key=$key&external_source=imdb_id&language=fr-FR")
                if (findTxt != null) {
                    val fObj = JSONObject(findTxt)
                    val arr = fObj.optJSONArray(if (isMovie) "movie_results" else "tv_results")
                    tmdbId = arr?.optJSONObject(0)?.optInt("id")?.takeIf { it > 0 }
                }
            }
            if (tmdbId != null) {
                val dTxt = getString("https://api.themoviedb.org/3/$endpoint/$tmdbId?api_key=$key&language=fr-FR&append_to_response=external_ids")
                if (dTxt != null) {
                    val d = JSONObject(dTxt)
                    d.optString(if (isMovie) "title" else "name").takeIf { it.isNotBlank() }?.let { name = it }
                    d.optString("overview").takeIf { it.isNotBlank() }?.let { desc = it }
                    d.optString("poster_path").takeIf { it.isNotBlank() }?.let { poster = "https://image.tmdb.org/t/p/w500$it" }
                    d.optString("backdrop_path").takeIf { it.isNotBlank() }?.let { bg = "https://image.tmdb.org/t/p/w1280$it" }
                    val vote = d.optDouble("vote_average", 0.0)
                    if (vote > 0 && rating.isNullOrBlank()) rating = "%.1f".format(vote)
                    val rawDate = d.optString(if (isMovie) "release_date" else "first_air_date").trim()
                    formatFrenchDate(rawDate)?.let { release = it }
                    if (isMovie) {
                        val rt = d.optInt("runtime", 0)
                        if (rt > 0) runtime = "$rt min"
                    } else {
                        val ns = d.optInt("number_of_seasons", 0)
                        val ne = d.optInt("number_of_episodes", 0)
                        if (ns > 0) numberOfSeasons = ns
                        if (ne > 0) numberOfEpisodes = ne
                    }
                    d.optString("status").takeIf { it.isNotBlank() }?.let { status = it }
                    val gArr = d.optJSONArray("genres")
                    if (gArr != null && gArr.length() > 0) {
                        val gs = mutableListOf<String>()
                        for (i in 0 until gArr.length()) gArr.optJSONObject(i)?.optString("name")?.takeIf { it.isNotBlank() }?.let(gs::add)
                        if (gs.isNotEmpty()) genres = translateGenres(gs)
                    }
                    val imdb = d.optJSONObject("external_ids")?.optString("imdb_id")?.takeIf { it.startsWith("tt") }
                        ?: d.optString("imdb_id").takeIf { it.startsWith("tt") }
                    if (imdb != null) streamId = imdb
                    d.optString("original_language").takeIf { it.isNotBlank() }?.let { origLang = it.lowercase() }
                    if (origLang.isNullOrBlank()) {
                        val oc = d.optJSONArray("origin_country")?.optString(0)
                        inferOriginalLanguage(null, oc, null, meta.id)?.let { origLang = it }
                    }
                }
            }
        }

        // 2. Public TMDB FR addon (gratuit, fonctionne sans clé API !)
        val encId = URLEncoder.encode(meta.id, "UTF-8").replace("+", "%20")
        val frTxt = getString("$PUBLIC_TMDB_FR_BASE/meta/${meta.type}/$encId.json")
        if (frTxt != null) {
            val frMeta = parseMetaDetail(frTxt, meta.type, meta.id)
            if (frMeta != null) {
                if (MetaPreview.looksLikeRawId(name, meta.id) || name == meta.name) {
                    if (!MetaPreview.looksLikeRawId(frMeta.name, meta.id)) name = frMeta.name
                }
                if (desc.isNullOrBlank() || desc == meta.description) {
                    if (!frMeta.description.isNullOrBlank()) desc = frMeta.description
                }
                if (poster.isNullOrBlank()) poster = frMeta.poster
                if (bg.isNullOrBlank()) bg = frMeta.background
                if (genres.isEmpty()) genres = translateGenres(frMeta.genres)
                if (videos.isEmpty() && frMeta.videos.isNotEmpty()) {
                    videos = frMeta.videos
                } else if (videos.isNotEmpty() && frMeta.videos.isNotEmpty()) {
                    val frMap = frMeta.videos.associateBy { "${it.season}:${it.episode}" }
                    videos = videos.map { ep ->
                        val fr = frMap["${ep.season}:${ep.episode}"]
                        if (fr != null) ep.copy(
                            title = fr.title?.takeIf { it.isNotBlank() } ?: ep.title,
                            overview = fr.overview?.takeIf { it.isNotBlank() } ?: ep.overview,
                            thumbnail = fr.thumbnail?.takeIf { it.startsWith("http") } ?: ep.thumbnail,
                            released = ep.released?.takeIf { it.isNotBlank() } ?: fr.released
                        ) else ep
                    }
                }
                if (release.isNullOrBlank() && !frMeta.releaseInfo.isNullOrBlank()) {
                    release = formatFrenchDate(frMeta.releaseInfo) ?: frMeta.releaseInfo
                }
                if (rawRelease.isNullOrBlank() && !frMeta.rawReleaseInfo.isNullOrBlank()) {
                    rawRelease = frMeta.rawReleaseInfo
                }
                if (formatMovieRuntimeFr(runtime) == null && !frMeta.runtime.isNullOrBlank()) {
                    runtime = frMeta.runtime
                }
                if (status.isNullOrBlank() && !frMeta.status.isNullOrBlank()) {
                    status = frMeta.status
                }
                if (origLang.isNullOrBlank() && !frMeta.originalLanguage.isNullOrBlank()) {
                    origLang = frMeta.originalLanguage
                }
                if (streamId.lowercase().startsWith("tmdb:")) {
                    val imdbFromFr = try {
                        JSONObject(frTxt).optJSONObject("meta")?.optString("imdb_id")?.takeIf { it.startsWith("tt") }
                    } catch (_: Exception) { null }
                    if (imdbFromFr != null) streamId = imdbFromFr
                }
            }
        }

        // Si série sans épisodes via tmdb:..., charger épisodes via IMDb tt...
        if (!isMovie && videos.isEmpty() && streamId != meta.id && !base.isNullOrBlank()) {
            fetchMeta(base, meta.type, streamId)?.let { imdbMeta ->
                if (imdbMeta.videos.isNotEmpty()) videos = imdbMeta.videos
            }
        }
        // Enrichissement automatique des miniatures 16:9, dates de sortie & statut via Cinemeta (fonctionne sans clé TMDB !)
        if (!isMovie && streamId.startsWith("tt") && (videos.isEmpty() || status.isNullOrBlank() || videos.any { it.thumbnail.isNullOrBlank() || it.released.isNullOrBlank() })) {
            val cmTxt = getString("https://v3-cinemeta.strem.io/meta/series/${URLEncoder.encode(streamId, "UTF-8")}.json")
            val cmMeta = cmTxt?.let { parseMetaDetail(it, "series", streamId) }
            if (cmMeta != null) {
                if (status.isNullOrBlank() && !cmMeta.status.isNullOrBlank()) status = cmMeta.status
                if (rawRelease.isNullOrBlank() && !cmMeta.rawReleaseInfo.isNullOrBlank()) rawRelease = cmMeta.rawReleaseInfo
                if (cmMeta.videos.isNotEmpty()) {
                    if (videos.isEmpty()) {
                        videos = cmMeta.videos
                    } else {
                        val cmMap = cmMeta.videos.associateBy { "${it.season}:${it.episode}" }
                        videos = videos.map { ep ->
                            val cm = cmMap["${ep.season}:${ep.episode}"]
                            if (cm != null) ep.copy(
                                thumbnail = ep.thumbnail?.takeIf { it.startsWith("http") } ?: cm.thumbnail,
                                released = ep.released?.takeIf { it.isNotBlank() } ?: cm.released,
                                overview = ep.overview?.takeIf { it.isNotBlank() } ?: cm.overview
                            ) else ep
                        }
                    }
                }
            }
        }
        // Secours durée film via Cinemeta si non fournie par l'addon principal
        if (isMovie && formatMovieRuntimeFr(runtime) == null && streamId.startsWith("tt")) {
            val cmTxt = getString("https://v3-cinemeta.strem.io/meta/movie/${URLEncoder.encode(streamId, "UTF-8")}.json")
            val cmMeta = cmTxt?.let { parseMetaDetail(it, "movie", streamId) }
            if (!cmMeta?.runtime.isNullOrBlank()) runtime = cmMeta?.runtime
        }
        // Secours statut série via TVMaze si toujours absent
        if (!isMovie && status.isNullOrBlank() && streamId.startsWith("tt")) {
            val imdbBase = streamId.substringBefore(":")
            val tvmTxt = getString("https://api.tvmaze.com/lookup/shows?imdb=${URLEncoder.encode(imdbBase, "UTF-8")}")
            if (!tvmTxt.isNullOrBlank()) {
                try {
                    JSONObject(tvmTxt).optString("status").takeIf { it.isNotBlank() }?.let { status = it }
                } catch (_: Exception) {}
            }
        }
        // Enrichissement TMDB saison 1 (miniatures w500 + dates exactes + titres FR) si clé TMDB disponible
        if (!isMovie && tmdbId != null && !key.isNullOrEmpty() && videos.any { it.thumbnail.isNullOrBlank() || it.released.isNullOrBlank() }) {
            val seasonsToEnrich = videos.mapNotNull { it.season }.filter { it > 0 }.distinct().take(4)
            val seasonMaps = coroutineScope {
                seasonsToEnrich.map { s -> async { s to fetchSeasonFrench(tmdbId!!, s, key) } }.awaitAll().toMap()
            }
            videos = videos.map { ep ->
                val fr = seasonMaps[ep.season ?: 1]?.get(ep.episode ?: -1)
                if (fr != null) ep.copy(
                    title = fr.title?.takeIf { it.isNotBlank() } ?: ep.title,
                    overview = fr.overview?.takeIf { it.isNotBlank() } ?: ep.overview,
                    thumbnail = fr.thumbnail?.takeIf { it.startsWith("http") } ?: ep.thumbnail,
                    released = fr.released?.takeIf { it.isNotBlank() } ?: ep.released
                ) else ep
            }
        }

        // Secours gratuit sans clé API (TVMaze par IMDb, ex. Kaamelott tt0441059) quand Cinemeta/TMDB laisse les titres d'épisodes vides !
        if (!isMovie && videos.isNotEmpty() && videos.count { it.title.isNullOrBlank() && it.name.isNullOrBlank() } >= (videos.size / 2).coerceAtLeast(1)) {
            val imdbBase = listOf(streamId, meta.id).firstOrNull { it.startsWith("tt") }?.substringBefore(":")
            if (!imdbBase.isNullOrBlank()) {
                val tvMazeMap = fetchTvMazeEpisodesByImdb(imdbBase)
                if (tvMazeMap.isNotEmpty()) {
                    videos = videos.map { ep ->
                        val hit = tvMazeMap[(ep.season ?: 1) to (ep.episode ?: -1)]
                        if (hit != null) ep.copy(
                            title = ep.title?.takeIf { it.isNotBlank() } ?: hit.title,
                            name = ep.name?.takeIf { it.isNotBlank() } ?: hit.title,
                            overview = ep.overview?.takeIf { it.isNotBlank() } ?: hit.overview,
                            thumbnail = ep.thumbnail?.takeIf { it.startsWith("http") } ?: hit.thumbnail,
                            released = ep.released?.takeIf { it.isNotBlank() } ?: hit.released
                        ) else ep
                    }
                }
            }
        }

        // Garantit que le synopsis du film/série est toujours en français (traduction auto si source EN uniquement)
        val finalDesc = if (!desc.isNullOrBlank() && needsFrenchTranslation(desc)) {
            translateToFrench(desc)
        } else desc

        MetaDetail(
            id = meta.id,
            type = meta.type,
            name = name,
            poster = poster,
            background = bg,
            description = finalDesc,
            releaseInfo = release,
            imdbRating = rating,
            genres = genres,
            runtime = runtime,
            videos = videos,
            streamId = streamId,
            originalLanguage = origLang,
            status = status,
            numberOfSeasons = numberOfSeasons,
            numberOfEpisodes = numberOfEpisodes,
            rawReleaseInfo = rawRelease
        )
    }

    suspend fun resolveMetaPreview(base: String?, type: String, id: String, apiKey: String?): MetaPreview? {
        val baseMeta = fetchMeta(base, type, id) ?: MetaDetail(id = id, type = type, name = id)
        val enriched = enrichFrench(base, baseMeta, apiKey)
        val prev = enriched.toPreview().takeIf { !it.needsMetadataRepair || !it.poster.isNullOrBlank() } ?: return null
        val canonId = enriched.streamId.takeIf { it.startsWith("tt") } ?: prev.id
        return if (canonId != prev.id) prev.copy(id = canonId) else prev
    }

    private val streamsCache = java.util.concurrent.ConcurrentHashMap<String, Pair<Long, List<StremioStream>>>()
    private val subsCache = java.util.concurrent.ConcurrentHashMap<String, Pair<Long, List<StremioSubtitle>>>()

    private val blockedDangerousExtRe = Regex("\\.(?:torrent|exe|msi|apk|dmg|pkg|bat|cmd|sh|scr|vbs|jar|iso|dll|com|zip|rar|7z|tar|gz|php|html|htm|svg)(?:$|[?#])", RegexOption.IGNORE_CASE)
    private val privateHostRe = Regex("^(?:localhost|0\\.0\\.0\\.0|127\\.|10\\.|192\\.168\\.|169\\.254\\.|172\\.(?:1[6-9]|2\\d|3[01])\\.|\\[?::1\\]?|\\[?::ffff:|\\[?fc[0-9a-f]{2}:|\\[?fd[0-9a-f]{2}:|\\[?fe80:|metadata\\.google\\.internal$|.*\\.local$|.*\\.internal$|\\d+$|0x[0-9a-f]+$)", RegexOption.IGNORE_CASE)
    private val p2pLabelRe = Regex("(?:\\[\\s*p2p\\s*\\]|\\bp2p\\b|direct[\\s._-]*torrent|uncached[\\s._-]*p2p|⚡\\s*p2p|bittorrent|magnet:)", RegexOption.IGNORE_CASE)

    fun isTrustedUpdateUrl(rawUrl: String?): Boolean {
        val u = rawUrl?.trim() ?: return false
        val uri = try { java.net.URI(u) } catch (_: Exception) { return false }
        val scheme = uri.scheme?.lowercase() ?: return false
        val host = uri.host?.lowercase() ?: return false
        val path = uri.rawPath ?: ""
        return scheme == "https" && host == "github.com" && path.startsWith("/b8df8ty7fw-art/PirateFlix/releases/", ignoreCase = true)
    }

    // ==================== FIABILITÉ DES FLUX EN TEMPS RÉEL (PERSISTANCE + MASQUAGE HS + RENVOI EN DERNIÈRE POSITION) ====================
    data class StreamHealthRecord(
        val alive: Boolean,
        val latencyMs: Long,
        val checkedAtMs: Long,
        val failures: Int,
        val reason: String
    )

    private val streamHealthCache = java.util.concurrent.ConcurrentHashMap<String, StreamHealthRecord>()
    @Volatile private var healthPrefs: android.content.SharedPreferences? = null
    private val hardDeadReasons = setOf("http_404", "http_410", "http_451", "empty_body", "invalid_m3u8", "blocked_url", "html_error", "error_page")

    fun initHealthPersistence(context: android.content.Context) {
        if (healthPrefs != null) return
        val prefs = context.applicationContext.getSharedPreferences("pirateflix_stream_health_v2", android.content.Context.MODE_PRIVATE)
        healthPrefs = prefs
        runCatching {
            val raw = prefs.getString("records", null) ?: return@runCatching
            val obj = JSONObject(raw)
            val cutoff = System.currentTimeMillis() - 86_400_000L
            val keys = obj.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                val rec = obj.optJSONObject(k) ?: continue
                val ts = rec.optLong("t", 0L)
                if (ts < cutoff) continue
                streamHealthCache[k] = StreamHealthRecord(
                    alive = rec.optBoolean("a", false),
                    latencyMs = rec.optLong("l", 500L),
                    checkedAtMs = ts,
                    failures = rec.optInt("f", 0).coerceIn(0, 8),
                    reason = rec.optString("r", "")
                )
            }
        }
        loadPersistedSeriesWorkingStreams(prefs)
    }

    // ==================== CONTINUITÉ AUTOMATIQUE DU FLUX FONCTIONNEL SUR LES ÉPISODES SUIVANTS ====================
    data class SeriesWorkingStreamProfile(
        val bingeGroup: String,
        val filenameTemplate: String,
        val releaseGroup: String,
        val provider: String,
        val resolution: String,
        val codec: String,
        val sourceType: String,
        val langTag: String,
        val tsMs: Long
    )

    private val seriesWorkingStreamsCache = java.util.concurrent.ConcurrentHashMap<String, SeriesWorkingStreamProfile>()

    private fun canonicalSeriesContinuityKey(rawSeriesId: String?): String? {
        val raw = rawSeriesId?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        val base = raw.substringBefore(":").let { prefix ->
            if (prefix.equals("tmdb", ignoreCase = true) || prefix.equals("kitsu", ignoreCase = true) || prefix.equals("mal", ignoreCase = true)) {
                val parts = raw.split(":")
                if (parts.size >= 2) "${parts[0].lowercase()}:${parts[1]}" else raw.lowercase()
            } else {
                prefix.lowercase()
            }
        }
        return if (base.isNotEmpty()) "series:$base" else null
    }

    private fun loadPersistedSeriesWorkingStreams(prefs: android.content.SharedPreferences) {
        runCatching {
            val raw = prefs.getString("series_working_streams_v1", null) ?: return@runCatching
            val obj = JSONObject(raw)
            val cutoff = System.currentTimeMillis() - 14L * 86_400_000L
            val keys = obj.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                val rec = obj.optJSONObject(k) ?: continue
                val ts = rec.optLong("ts", 0L)
                if (ts < cutoff) continue
                seriesWorkingStreamsCache[k] = SeriesWorkingStreamProfile(
                    bingeGroup = rec.optString("bg", ""),
                    filenameTemplate = rec.optString("ft", ""),
                    releaseGroup = rec.optString("rg", ""),
                    provider = rec.optString("pr", ""),
                    resolution = rec.optString("res", ""),
                    codec = rec.optString("cod", ""),
                    sourceType = rec.optString("src", ""),
                    langTag = rec.optString("lng", ""),
                    tsMs = ts
                )
            }
        }
    }

    private fun persistSeriesWorkingStreams() {
        val prefs = healthPrefs ?: return
        runCatching {
            val cutoff = System.currentTimeMillis() - 14L * 86_400_000L
            val out = JSONObject()
            seriesWorkingStreamsCache.entries
                .filter { it.value.tsMs >= cutoff }
                .sortedByDescending { it.value.tsMs }
                .take(120)
                .forEach { (k, v) ->
                    out.put(k, JSONObject().apply {
                        put("bg", v.bingeGroup)
                        put("ft", v.filenameTemplate)
                        put("rg", v.releaseGroup)
                        put("pr", v.provider)
                        put("res", v.resolution)
                        put("cod", v.codec)
                        put("src", v.sourceType)
                        put("lng", v.langTag)
                        put("ts", v.tsMs)
                    })
                }
            prefs.edit().putString("series_working_streams_v1", out.toString()).apply()
        }
    }

    private fun extractSeriesStreamProfile(st: StremioStream): SeriesWorkingStreamProfile {
        val bg = st.bingeGroup?.trim().orEmpty()
        val rawName = st.name?.replace(Regex("\\s+"), " ")?.trim().orEmpty()
        val provider = java.text.Normalizer.normalize(rawName, java.text.Normalizer.Form.NFD)
            .replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "")
            .replace(Regex("[^\\w\\s|+.-]"), " ")
            .replace(Regex("\\s+"), " ").trim().lowercase().take(70)
        val fn = st.filename?.trim().orEmpty()
        val firstLine = (st.description ?: st.title).orEmpty().lineSequence().firstOrNull()?.trim().orEmpty()
        val fileSrc = if (fn.length >= 6) fn else firstLine
        val lowFile = java.text.Normalizer.normalize(fileSrc, java.text.Normalizer.Form.NFD)
            .replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "").lowercase()
        val ft = lowFile
            .replace(Regex("\\bs\\d{1,2}[\\s._-]*e\\d{1,3}(?:[\\s._-]*e?\\d{1,3})?\\b"), "")
            .replace(Regex("\\b\\d{1,2}x\\d{1,3}\\b"), "")
            .replace(Regex("\\b(?:ep(?:isode)?|e)[\\s._-]*0*\\d{1,3}\\b"), "")
            .replace(Regex("\\b(?:saison|season|livre)[\\s._-]*(?:[ivx]+|\\d{1,2})\\b"), "")
            .replace(Regex("[^a-z0-9]+"), ".")
            .trim('.').take(120)
        val noExt = fileSrc.replace(Regex("\\.[a-z0-9]{2,4}$", RegexOption.IGNORE_CASE), "")
        val rawRg = Regex("[-–\\[](?:([A-Za-z0-9]{2,20}))\\]?$").find(noExt)?.groupValues?.getOrNull(1)?.lowercase().orEmpty()
        val ignoreRg = Regex("^(x264|x265|h264|h265|hevc|avc|av1|1080p|2160p|720p|480p|webdl|dl|web|bluray|bdrip|brrip|hdtv|aac|ac3|eac3|dts|ddp|multi|vff|vfq|vf|vostfr|french|truefrench|10bit|hdr|dv)$")
        val rg = if (rawRg.isNotEmpty() && !ignoreRg.matches(rawRg)) rawRg else ""
        val blob = "$rawName ${st.title.orEmpty()} ${st.description.orEmpty()} $fn".lowercase()
        val res = when {
            Regex("\\b(2160p|4k|uhd)\\b").containsMatchIn(blob) -> "2160p"
            Regex("\\b1080p\\b").containsMatchIn(blob) -> "1080p"
            Regex("\\b720p\\b").containsMatchIn(blob) -> "720p"
            Regex("\\b(480p|576p)\\b").containsMatchIn(blob) -> "480p"
            else -> ""
        }
        val codec = when {
            Regex("\\b(x265|h\\.?265|hevc)\\b").containsMatchIn(blob) -> "hevc"
            Regex("\\b(x264|h\\.?264|avc)\\b").containsMatchIn(blob) -> "x264"
            Regex("\\bav1\\b").containsMatchIn(blob) -> "av1"
            else -> ""
        }
        val src = when {
            Regex("\\bremux\\b").containsMatchIn(blob) -> "remux"
            Regex("\\b(blu[- ]?ray|bdrip|brrip)\\b").containsMatchIn(blob) -> "bluray"
            Regex("\\bweb[- .]?dl\\b").containsMatchIn(blob) -> "webdl"
            Regex("\\bweb[- .]?rip\\b").containsMatchIn(blob) -> "webrip"
            Regex("\\bhdtv\\b").containsMatchIn(blob) -> "hdtv"
            else -> ""
        }
        val lng = when {
            Regex("\\b(truefrench|vff)\\b").containsMatchIn(blob) -> "vff"
            Regex("\\b(multi|dual)\\b").containsMatchIn(blob) -> "multi"
            Regex("\\bvfq\\b").containsMatchIn(blob) -> "vfq"
            Regex("\\bvostfr\\b").containsMatchIn(blob) -> "vostfr"
            Regex("\\b(french|vf|fr)\\b").containsMatchIn(blob) -> "french"
            else -> ""
        }
        return SeriesWorkingStreamProfile(bg, ft, rg, provider, res, codec, src, lng, System.currentTimeMillis())
    }

    fun saveWorkingSeriesStream(seriesId: String?, stream: StremioStream?) {
        val k = canonicalSeriesContinuityKey(seriesId) ?: return
        if (stream == null || stream.url.isNullOrBlank()) return
        seriesWorkingStreamsCache[k] = extractSeriesStreamProfile(stream)
        persistSeriesWorkingStreams()
    }

    fun getWorkingSeriesStream(seriesId: String?): SeriesWorkingStreamProfile? {
        val k = canonicalSeriesContinuityKey(seriesId) ?: return null
        val rec = seriesWorkingStreamsCache[k] ?: return null
        if (System.currentTimeMillis() - rec.tsMs > 14L * 86_400_000L) return null
        return rec
    }

    fun scoreStreamContinuity(stream: StremioStream, saved: SeriesWorkingStreamProfile?): Int {
        if (saved == null || getStreamFailureTier(stream) >= 1) return 0
        val cur = extractSeriesStreamProfile(stream)
        var sc = 0
        if (saved.bingeGroup.isNotEmpty() && cur.bingeGroup.isNotEmpty()) {
            sc += if (cur.bingeGroup == saved.bingeGroup) 520 else -120
        }
        val sameOrUnknownRg = saved.releaseGroup.isEmpty() || cur.releaseGroup.isEmpty() || cur.releaseGroup == saved.releaseGroup
        if (saved.filenameTemplate.length >= 10 && cur.filenameTemplate.isNotEmpty() && sameOrUnknownRg) {
            if (cur.filenameTemplate == saved.filenameTemplate) {
                sc += 440
            } else {
                val aToks = saved.filenameTemplate.split('.').filter { it.length >= 2 }.toSet()
                val bToks = cur.filenameTemplate.split('.').filter { it.length >= 2 }.toSet()
                if (aToks.size >= 3 && bToks.size >= 3) {
                    val inter = aToks.intersect(bToks).size
                    val jaccard = inter.toDouble() / (aToks.size + bToks.size - inter).toDouble()
                    if (jaccard >= 0.72) sc += (jaccard * 340.0).toInt()
                }
            }
        }
        if (saved.releaseGroup.isNotEmpty() && cur.releaseGroup.isNotEmpty()) {
            sc += if (cur.releaseGroup == saved.releaseGroup) 210 else -100
        }
        if (saved.provider.isNotEmpty() && cur.provider == saved.provider) sc += 120
        if (saved.resolution.isNotEmpty() && cur.resolution == saved.resolution) sc += 45
        if (saved.sourceType.isNotEmpty() && cur.sourceType == saved.sourceType) sc += 35
        if (saved.codec.isNotEmpty() && cur.codec == saved.codec) sc += 30
        if (saved.langTag.isNotEmpty() && cur.langTag == saved.langTag) sc += 45
        return sc.coerceAtLeast(0)
    }

    private fun persistHealthStore() {
        val prefs = healthPrefs ?: return
        runCatching {
            val cutoff = System.currentTimeMillis() - 86_400_000L
            val out = JSONObject()
            streamHealthCache.entries
                .filter { !it.value.alive && it.value.checkedAtMs >= cutoff }
                .sortedByDescending { it.value.checkedAtMs }
                .take(300)
                .forEach { (k, v) ->
                    out.put(k, JSONObject().apply {
                        put("a", v.alive)
                        put("l", v.latencyMs)
                        put("t", v.checkedAtMs)
                        put("f", v.failures)
                        put("r", v.reason)
                    })
                }
            prefs.edit().putString("records", out.toString()).apply()
        }
    }

    private val streamProbeClient = OkHttpClient.Builder()
        .connectTimeout(2200, TimeUnit.MILLISECONDS)
        .readTimeout(2400, TimeUnit.MILLISECONDS)
        .followRedirects(true)
        .followSslRedirects(true)
        .build()

    private fun healthKeyForUrl(rawUrl: String?): String? {
        val u = rawUrl?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        return try {
            val uri = java.net.URI(u)
            val host = uri.host?.lowercase() ?: return u
            val path = uri.rawPath ?: ""
            val q = uri.rawQuery?.takeIf { it.length <= 160 }
            if (q != null) "$host$path?$q" else "$host$path"
        } catch (_: Exception) {
            u
        }
    }

    private fun healthFingerprintForStream(stream: StremioStream?): String? {
        if (stream == null) return null
        val raw = (stream.filename?.takeIf { it.trim().length >= 6 }
            ?: stream.description?.lineSequence()?.firstOrNull()?.trim()?.takeIf { it.length >= 6 }
            ?: stream.title?.lineSequence()?.firstOrNull()?.trim()?.takeIf { it.length >= 6 })
            ?: return null
        return "fp:" + raw.lowercase().replace(Regex("\\s+"), " ").take(140)
    }

    private fun cooldownMsForFailures(failures: Int, reason: String = ""): Long = when {
        reason in hardDeadReasons || failures >= 2 -> 86_400_000L // 24 h (masqué si d'autres flux sains existent)
        else -> 21_600_000L                                       // 6 h (renvoyé en toute dernière position dès le 1er échec !)
    }

    private fun getHealthRecord(rawUrl: String?, stream: StremioStream? = null): StreamHealthRecord? {
        val r1 = healthKeyForUrl(rawUrl ?: stream?.url)?.let { streamHealthCache[it] }
        val r2 = healthFingerprintForStream(stream)?.let { streamHealthCache[it] }
        if (r1 != null && !r1.alive && r2 != null && !r2.alive) return if (r1.failures >= r2.failures) r1 else r2
        if (r1 != null && !r1.alive) return r1
        if (r2 != null && !r2.alive) return r2
        return r1 ?: r2
    }

    fun reportStreamSuccess(rawUrl: String?, latencyMs: Long = 120L, stream: StremioStream? = null) {
        val rec = StreamHealthRecord(
            alive = true,
            latencyMs = latencyMs.coerceAtLeast(1L),
            checkedAtMs = System.currentTimeMillis(),
            failures = 0,
            reason = "runtime_ok"
        )
        healthKeyForUrl(rawUrl ?: stream?.url)?.let { streamHealthCache[it] = rec }
        healthFingerprintForStream(stream)?.let { streamHealthCache[it] = rec }
        persistHealthStore()
    }

    fun reportStreamFailure(rawUrl: String?, reason: String = "runtime_error", stream: StremioStream? = null) {
        val uk = healthKeyForUrl(rawUrl ?: stream?.url)
        val fk = healthFingerprintForStream(stream)
        if (uk == null && fk == null) return
        val prev = getHealthRecord(rawUrl, stream)
        val fails = ((prev?.failures ?: 0) + 1).coerceAtMost(8)
        val rec = StreamHealthRecord(
            alive = false,
            latencyMs = 9999L,
            checkedAtMs = System.currentTimeMillis(),
            failures = fails,
            reason = reason
        )
        if (uk != null) streamHealthCache[uk] = rec
        if (fk != null) streamHealthCache[fk] = rec
        persistHealthStore()
    }

    fun getStreamFailureTier(stream: StremioStream): Int {
        // 0 = sain, 1 = échec récent (renvoyé en dernière position), 2 = HS / échecs répétés (masqué si d'autres flux sains existent)
        val rec = getHealthRecord(stream.url, stream) ?: return 0
        if (rec.alive) return 0
        val elapsed = System.currentTimeMillis() - rec.checkedAtMs
        if (elapsed >= cooldownMsForFailures(rec.failures, rec.reason)) return 0
        return if (rec.failures >= 2 || rec.reason in hardDeadReasons) 2 else 1
    }

    fun isStreamCurrentlyQuarantined(rawUrl: String?, stream: StremioStream? = null): Boolean {
        val rec = getHealthRecord(rawUrl, stream) ?: return false
        if (rec.alive) return false
        val elapsed = System.currentTimeMillis() - rec.checkedAtMs
        return elapsed < cooldownMsForFailures(rec.failures, rec.reason) && (rec.failures >= 2 || rec.reason in hardDeadReasons)
    }

    suspend fun probeStreamHealth(rawUrl: String, isLiveTv: Boolean): StreamHealthRecord = withContext(Dispatchers.IO) {
        val k = healthKeyForUrl(rawUrl)
        val now = System.currentTimeMillis()
        if (k != null) {
            val cached = streamHealthCache[k]
            if (cached != null) {
                val ttl = if (cached.alive) 180_000L else cooldownMsForFailures(cached.failures)
                if (now - cached.checkedAtMs < ttl) return@withContext cached
            }
        }
        if (!isSafeDirectStreamUrl(rawUrl, allowHttpLiveTv = isLiveTv)) {
            val rec = StreamHealthRecord(false, 0L, now, 3, "blocked_url")
            if (k != null) streamHealthCache[k] = rec
            return@withContext rec
        }
        val t0 = android.os.SystemClock.elapsedRealtime()
        val isHls = isLiveTv || rawUrl.lowercase().contains(".m3u8")
        val rangeVal = if (isHls) "bytes=0-4095" else "bytes=0-1023"
        val req = Request.Builder()
            .url(rawUrl)
            .header("User-Agent", "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/134.0.0.0 Safari/537.36")
            .header("Range", rangeVal)
            .header("Accept", "*/*")
            .removeHeader("Referer")
            .removeHeader("Origin")
            .removeHeader("Cookie")
            .get()
            .build()
        val result: StreamHealthRecord = try {
            streamProbeClient.newCall(req).execute().use { resp ->
                val ms = (android.os.SystemClock.elapsedRealtime() - t0).coerceAtLeast(1L)
                val code = resp.code
                val ct = (resp.header("Content-Type") ?: "").lowercase()
                val isHardDeadHttp = (code == 404 || code == 410 || code == 451) || (isLiveTv && code >= 500)
                val isAmbiguousHttp = (code == 401 || code == 403 || code == 405 || code == 416 || code == 429 || (!isLiveTv && code >= 500))
                if (isHardDeadHttp) {
                    val prevFails = k?.let { streamHealthCache[it]?.failures } ?: 0
                    StreamHealthRecord(false, ms, System.currentTimeMillis(), (prevFails + 1).coerceAtMost(6), "http_$code")
                } else if (isAmbiguousHttp || code !in 200..299) {
                    // 401/403/405/429 (anti-bot/Range refusé/débrideur) : ne JAMAIS masquer un flux potentiellement fonctionnel !
                    StreamHealthRecord(true, ms + 600L, System.currentTimeMillis(), 0, "uncertain_keep_$code")
                } else {
                    val buf = ByteArray(4096)
                    val read = resp.body?.byteStream()?.use { ins ->
                        var total = 0
                        while (total < buf.size) {
                            val n = ins.read(buf, total, buf.size - total)
                            if (n <= 0) break
                            total += n
                            if (total >= 256 && !isHls) break
                        }
                        total
                    } ?: 0
                    if (read < 16) {
                        val prevFails = k?.let { streamHealthCache[it]?.failures } ?: 0
                        StreamHealthRecord(false, ms, System.currentTimeMillis(), (prevFails + 1).coerceAtMost(6), "empty_body")
                    } else {
                        val headStr = String(buf, 0, read.coerceAtMost(512), Charsets.UTF_8).trimStart()
                        val lowHead = headStr.lowercase()
                        val isHtmlOrJson = ct.contains("text/html") || ct.contains("application/xhtml") || ct.contains("application/json")
                        val explicitDead = lowHead.contains("not found") || lowHead.contains("expired") || lowHead.contains("deleted") || lowHead.contains("404") || lowHead.contains("no longer")
                        val invalidM3u8 = isHls && (ct.contains("mpegurl") || rawUrl.lowercase().contains(".m3u8")) && !headStr.contains("#EXTM3U")
                        if (invalidM3u8 || (isHtmlOrJson && (explicitDead || isLiveTv))) {
                            val prevFails = k?.let { streamHealthCache[it]?.failures } ?: 0
                            StreamHealthRecord(false, ms, System.currentTimeMillis(), (prevFails + 1).coerceAtMost(6), if (invalidM3u8) "invalid_m3u8" else "html_error")
                        } else if (isHtmlOrJson) {
                            StreamHealthRecord(true, ms + 500L, System.currentTimeMillis(), 0, "uncertain_html_keep")
                        } else {
                            // Flux vivant et valide : ré-activé automatiquement même s'il était HS auparavant !
                            StreamHealthRecord(true, ms, System.currentTimeMillis(), 0, "ok")
                        }
                    }
                }
            }
        } catch (_: Exception) {
            val ms = (android.os.SystemClock.elapsedRealtime() - t0).coerceAtLeast(1L)
            if (isLiveTv) {
                val prevFails = k?.let { streamHealthCache[it]?.failures } ?: 0
                StreamHealthRecord(false, ms, System.currentTimeMillis(), (prevFails + 1).coerceAtMost(6), "network_timeout")
            } else {
                // Un timeout sur première résolution débrideur (AllDebrid) n'est pas un flux mort -> garder visible !
                StreamHealthRecord(true, ms + 1200L, System.currentTimeMillis(), 0, "timeout_keep")
            }
        }
        if (k != null) streamHealthCache[k] = result
        result
    }

    /**
     * Sonde en temps réel (en parallèle, timeout court ~2,4 s) les meilleurs flux candidats :
     * - Masque automatiquement les flux HS / down / page HTML / timeout.
     * - Ré-intègre automatiquement tout flux précédemment HS dès qu'il répond à nouveau !
     * - Conserve un filet de sécurité si 100 % des sondes échouent (ex. micro-coupure réseau).
     */
    suspend fun filterHealthyStreamsRealtime(
        streams: List<StremioStream>,
        isLiveTv: Boolean,
        maxProbe: Int = 8
    ): List<StremioStream> = coroutineScope {
        if (streams.isEmpty()) return@coroutineScope streams
        val safeOnly = streams.filter { isSafeDirectStream(null, it.url, it.name, it.title, it.description, allowHttpLiveTv = isLiveTv) }
        if (safeOnly.isEmpty()) return@coroutineScope emptyList()

        // Partition stricte : Sains d'abord, Échec récent (1×) renvoyés en DERNIÈRE position, HS/échecs répétés (2×+) MASQUÉS !
        val healthyPool = mutableListOf<StremioStream>()
        val demotedPool = mutableListOf<StremioStream>()
        val hiddenPool = mutableListOf<StremioStream>()
        for (st in safeOnly) {
            when (getStreamFailureTier(st)) {
                0 -> healthyPool.add(st)
                1 -> demotedPool.add(st)
                else -> hiddenPool.add(st)
            }
        }
        val pool = when {
            healthyPool.isNotEmpty() -> healthyPool
            demotedPool.isNotEmpty() -> demotedPool
            else -> hiddenPool
        }
        val tailDemoted = if (healthyPool.isNotEmpty()) demotedPool else emptyList()

        val toProbe = pool.take(maxProbe)
        val remainder = if (pool.size > maxProbe) pool.drop(maxProbe) else emptyList()

        val probeResults = withTimeoutOrNull(3200L) {
            toProbe.map { st ->
                async {
                    val u = st.url ?: return@async st to StreamHealthRecord(false, 9999L, System.currentTimeMillis(), 1, "no_url")
                    st to probeStreamHealth(u, isLiveTv)
                }
            }.awaitAll()
        }

        if (probeResults == null) {
            return@coroutineScope pool + tailDemoted
        }

        val aliveProbed = probeResults
            .filter { it.second.alive }
            .sortedBy { it.second.latencyMs }
            .map { it.first }

        if (aliveProbed.isNotEmpty()) {
            return@coroutineScope aliveProbed + remainder + tailDemoted
        }

        if (remainder.isNotEmpty()) return@coroutineScope remainder + tailDemoted

        val softFallback = probeResults.filter {
            it.second.reason !in hardDeadReasons
        }.map { it.first }
        (softFallback + tailDemoted).ifEmpty { safeOnly }
    }

    /**
     * Bouclier Anti-P2P & HTTPS strict :
     * - Bloque 100 % des flux P2P / BitTorrent (infoHash, magnet:, .torrent, trackers, marqueurs [P2P])
     * - Exige HTTPS chiffré pour tous les films & séries (autorise HTTP uniquement en Live TV légitime)
     * - Bloque les IP privées/locales (anti-SSRF) et toute extension exécutable/non-média.
     */
    fun isSafeDirectStreamUrl(rawUrl: String?, allowHttpLiveTv: Boolean = false): Boolean {
        val u = rawUrl?.trim() ?: return false
        if (u.isEmpty()) return false
        val low = u.lowercase()
        if (low.startsWith("magnet:") || low.startsWith("bittorrent:") || low.startsWith("udp:") ||
            low.startsWith("dht:") || low.startsWith("file:") || low.startsWith("javascript:") || low.startsWith("data:")
        ) return false
        if (low.contains("btih:")) return false
        val uri = try { java.net.URI(u) } catch (_: Exception) { return false }
        val scheme = uri.scheme?.lowercase() ?: return false
        if (allowHttpLiveTv) {
            if (scheme != "https" && scheme != "http") return false
        } else {
            if (scheme != "https") return false
        }
        val host = uri.host?.lowercase() ?: return false
        if (host.isEmpty() || privateHostRe.containsMatchIn(host)) return false
        val path = uri.rawPath ?: ""
        if (blockedDangerousExtRe.containsMatchIn(path)) return false
        return true
    }

    fun isSafeDirectStream(
        rawObj: JSONObject?,
        url: String?,
        name: String?,
        title: String?,
        desc: String?,
        allowHttpLiveTv: Boolean = false
    ): Boolean {
        if (rawObj != null) {
            if (rawObj.optString("infoHash").isNotBlank()) return false
            val sources = rawObj.optJSONArray("sources")
            if (sources != null) {
                for (si in 0 until sources.length()) {
                    val s = sources.optString(si).trim().lowercase()
                    if (s.startsWith("tracker:") || s.startsWith("dht:")) return false
                }
            }
        }
        if (!isSafeDirectStreamUrl(url, allowHttpLiveTv)) return false
        if (!allowHttpLiveTv) {
            val blob = "${name.orEmpty()} ${title.orEmpty()} ${desc.orEmpty()}"
            if (p2pLabelRe.containsMatchIn(blob)) return false
        }
        return true
    }

    suspend fun fetchStreams(base: String, type: String, id: String): List<StremioStream> {
        val cacheKey = "$base|$type|$id"
        val now = System.currentTimeMillis()
        streamsCache[cacheKey]?.let { (ts, cached) ->
            if (now - ts < 300_000L && cached.isNotEmpty()) return cached
        }
        val allowHttpLiveTv = type.equals("tv", ignoreCase = true)
        val encId = URLEncoder.encode(id, "UTF-8").replace("+", "%20")
        val txt = getString("$base/stream/$type/$encId.json") ?: return emptyList()
        val parsed = try {
            val arr = JSONObject(txt).optJSONArray("streams") ?: return emptyList()
            val out = mutableListOf<StremioStream>()
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val url = o.optString("url").takeIf { it.startsWith("http", ignoreCase = true) } ?: continue
                val rawName = o.optString("name").takeIf { it.isNotBlank() }
                val rawDesc = o.optString("description").takeIf { it.isNotBlank() }
                val rawTitle = o.optString("title").takeIf { it.isNotBlank() }
                val bhObj = o.optJSONObject("behaviorHints")
                val bhFile = bhObj?.optString("filename")?.takeIf { it.isNotBlank() }
                val bhBinge = bhObj?.optString("bingeGroup")?.takeIf { it.isNotBlank() }
                val mergedDesc = when {
                    rawDesc != null && bhFile != null && !rawDesc.contains(bhFile, ignoreCase = true) -> "$rawDesc\n$bhFile"
                    rawDesc != null -> rawDesc
                    rawTitle != null && bhFile != null && !rawTitle.contains(bhFile, ignoreCase = true) -> "$rawTitle\n$bhFile"
                    else -> bhFile
                }
                if (!isSafeDirectStream(o, url, rawName, rawTitle, mergedDesc, allowHttpLiveTv)) continue
                out.add(
                    StremioStream(
                        name = rawName,
                        title = rawTitle,
                        description = mergedDesc,
                        url = url,
                        filename = bhFile,
                        bingeGroup = bhBinge
                    )
                )
            }
            out
        } catch (_: Exception) {
            emptyList()
        }
        if (parsed.isNotEmpty()) streamsCache[cacheKey] = now to parsed
        return parsed
    }

    suspend fun fetchSubtitles(base: String, type: String, id: String): List<StremioSubtitle> = coroutineScope {
        val cacheKey = "$base|$type|$id"
        val now = System.currentTimeMillis()
        subsCache[cacheKey]?.let { (ts, cached) ->
            if (now - ts < 300_000L) return@coroutineScope cached
        }
        val encId = URLEncoder.encode(id, "UTF-8").replace("+", "%20")
        val urls = listOf(
            "$base/subtitles/$type/$encId.json",
            "https://opensubtitles-v3.strem.io/subtitles/$type/$encId.json"
        )
        val batches = urls.map { u -> async { parseSubtitles(getString(u)) } }
        val seen = HashSet<String>()
        val all = mutableListOf<StremioSubtitle>()
        for (b in batches) {
            for (sub in b.await()) {
                if (seen.add(sub.url)) all.add(sub)
            }
        }
        val sorted = all.sortedByDescending { it.isFrench }
        subsCache[cacheKey] = now to sorted
        sorted
    }

    private val logoCache = java.util.concurrent.ConcurrentHashMap<String, String>()

    suspend fun fetchOfficialLogo(item: MetaPreview, apiKey: String?): String? {
        item.logo?.trim()?.takeIf { it.startsWith("http") }?.let {
            logoCache[item.uniqueKey] = it
            return it
        }
        logoCache[item.uniqueKey]?.let { cached -> return cached.ifEmpty { null } }

        val key = apiKey?.trim().orEmpty()
        val isMovie = item.type.equals("movie", ignoreCase = true)
        val endpoint = if (isMovie) "movie" else "tv"

        suspend fun fetchTmdbLogoForId(tmdbId: Int): String? {
            if (key.isEmpty()) return null
            val txt = getString("https://api.themoviedb.org/3/$endpoint/$tmdbId/images?api_key=$key&include_image_language=fr,en,null") ?: return null
            return try {
                val arr = JSONObject(txt).optJSONArray("logos") ?: return null
                var bestFr: String? = null
                var bestEn: String? = null
                var bestAny: String? = null
                for (i in 0 until arr.length()) {
                    val o = arr.optJSONObject(i) ?: continue
                    val fp = o.optString("file_path").takeIf { it.isNotBlank() && !it.endsWith(".svg", ignoreCase = true) } ?: continue
                    val iso = o.optString("iso_639_1", "").lowercase()
                    val full = "https://image.tmdb.org/t/p/w500$fp"
                    if (iso == "fr" && bestFr == null) bestFr = full
                    else if (iso == "en" && bestEn == null) bestEn = full
                    else if (bestAny == null) bestAny = full
                }
                bestFr ?: bestEn ?: bestAny
            } catch (_: Exception) { null }
        }

        var resolved: String? = null
        val idLow = item.id.trim().lowercase()
        if (idLow.startsWith("tmdb:")) {
            val tid = idLow.removePrefix("tmdb:").substringBefore(":").toIntOrNull()
            if (tid != null) {
                resolved = fetchTmdbLogoForId(tid)
                if (resolved == null) {
                    val enc = URLEncoder.encode(item.id, "UTF-8").replace("+", "%20")
                    val mTxt = getString("$PUBLIC_TMDB_FR_BASE/meta/${if (isMovie) "movie" else "series"}/$enc.json")
                    if (!mTxt.isNullOrBlank()) {
                        try {
                            val mo = JSONObject(mTxt).optJSONObject("meta")
                            val directLogo = mo?.optString("logo")?.takeIf { it.startsWith("http") }
                            val imdb = mo?.optString("imdb_id")?.takeIf { it.startsWith("tt") }
                            resolved = directLogo ?: imdb?.let { "https://images.metahub.space/logo/medium/$it/img" }
                        } catch (_: Exception) {}
                    }
                }
            }
        } else if (idLow.startsWith("tt")) {
            if (key.isNotEmpty()) {
                val fTxt = getString("https://api.themoviedb.org/3/find/${item.id}?api_key=$key&external_source=imdb_id&language=fr-FR")
                val tid = try {
                    val fObj = fTxt?.let { JSONObject(it) }
                    val arr = fObj?.optJSONArray(if (isMovie) "movie_results" else "tv_results")
                    arr?.optJSONObject(0)?.optInt("id")?.takeIf { it > 0 }
                } catch (_: Exception) { null }
                if (tid != null) resolved = fetchTmdbLogoForId(tid)
            }
            if (resolved == null) {
                resolved = "https://images.metahub.space/logo/medium/${item.id}/img"
            }
        }

        logoCache[item.uniqueKey] = resolved ?: ""
        return resolved
    }

    fun formatFrenchDate(raw: String?): String? {
        val clean = raw?.trim().orEmpty()
        if (clean.isEmpty()) return null
        val m = Regex("^(\\d{4})-(\\d{2})-(\\d{2})").find(clean)
        if (m != null) {
            val y = m.groupValues[1]
            val mo = m.groupValues[2].toIntOrNull() ?: 0
            val d = m.groupValues[3].toIntOrNull() ?: 0
            val months = arrayOf("", "janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc.")
            if (mo in 1..12 && d in 1..31) return "$d ${months[mo]} $y"
            return y
        }
        val yr = Regex("(\\d{4})").find(clean)?.groupValues?.get(1)
        return yr ?: clean.take(24)
    }

    suspend fun fetchSeasonFrench(tmdbId: Int, season: Int, apiKey: String?): Map<Int, VideoEpisode> = withContext(Dispatchers.IO) {
        val key = apiKey?.trim().orEmpty()
        if (key.isEmpty() || tmdbId <= 0) return@withContext emptyMap()
        val txt = getString("https://api.themoviedb.org/3/tv/$tmdbId/season/$season?api_key=${URLEncoder.encode(key, "UTF-8")}&language=fr-FR")
            ?: return@withContext emptyMap()
        try {
            val arr = JSONObject(txt).optJSONArray("episodes") ?: return@withContext emptyMap()
            val out = mutableMapOf<Int, VideoEpisode>()
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val num = o.optInt("episode_number", -1)
                if (num <= 0) continue
                val still = o.optString("still_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w500$it" }
                out[num] = VideoEpisode(
                    id = "tmdb:$tmdbId:$season:$num",
                    title = o.optString("name").takeIf { it.isNotBlank() },
                    name = o.optString("name").takeIf { it.isNotBlank() },
                    season = season,
                    episode = num,
                    released = o.optString("air_date").takeIf { it.isNotBlank() },
                    overview = o.optString("overview").takeIf { it.isNotBlank() },
                    thumbnail = still
                )
            }
            out
        } catch (_: Exception) { emptyMap() }
    }

    const val STREAMING_CATALOGS_BASE = "https://7a82163c306e-stremio-netflix-catalog-addon.baby-beamup.club"

    fun shouldExcludeHomeCatalog(title: String, id: String = ""): Boolean {
        val blob = "$title $id".lowercase()
        val banned = listOf(
            "vf cor", "vostfr cor", "bollywood", "hindi", "indien", "indian", "turc", "turkish",
            "russe", "russian", "polonais", "polish", "latino", "dublado",
            "adult", "xxx", "18+", "erotic", "hentai",
            "calendar", "last videos", "watchlist", "cinemeta search", "tmdb.search", "tmdb.year", "tmdb.language"
        )
        return banned.any { blob.contains(it) }
    }

    private val KIDS_BLOCKED_GENRES = setOf(
        "horreur", "horror", "thriller", "crime", "policier", "guerre", "war", "war & politics",
        "adult", "erotic", "18+"
    )
    private val KIDS_BLOCKED_TITLE_PATTERNS = listOf(
        "simpson", "south park", "rick and morty", "rick et morty", "family guy", "les griffin",
        "american dad", "bojack", "futurama", "invincible", "hazbin", "helluva", "archer",
        "big mouth", "solar opposites", "deadpool", "squid game", "game of thrones", "walking dead",
        "breaking bad", "euphoria", "the boys", "dexter", "dahmer", "saw ", "conjuring",
        "chainsaw man", "berserk", "attack on titan", "l'attaque des titans", "tokyo ghoul",
        "elfen lied", "goblin slayer", "vinland saga", "cyberpunk", "castlevania", "arcane",
        "hazbin hotel", "sausage party", "ted ", "american pie", "hangover", "very bad trip",
        "joker", "terrifier", "scream", "halloween", "exorcist", "hannibal", "narcos", "peaky blinders"
    )
    private val ADULT_ANIMATION_PATTERNS = listOf(
        "simpson", "south park", "rick and morty", "rick et morty", "family guy", "les griffin",
        "american dad", "bojack", "futurama", "invincible", "hazbin", "helluva", "archer",
        "big mouth", "solar opposites", "disenchantment", "désenchantée", "bob's burgers",
        "king of the hill", "beavis", "robot chicken", "love, death", "arcane", "blue eye samurai",
        "castlevania", "harley quinn", "velma", "smiling friends", "primal", "scavengers reign",
        "vox machina", "creature commandos", "f is for family", "paradise pd", "final space",
        "sausage party", "fritz the cat", "heavy metal", "akira"
    )
    private val JAPANESE_ANIME_HINTS = listOf(
        "dragon ball", "one piece", "naruto", "bleach", "jujutsu", "demon slayer", "kimetsu",
        "my hero academia", "boku no hero", "attack on titan", "attaque des titans", "shingeki",
        "frieren", "sousou", "chainsaw man", "hunter x hunter", "death note", "fullmetal",
        "solo leveling", "dandadan", "kaiju", "spy x family", "oshi no ko", "blue lock",
        "haikyu", "ippo", "jojo", "gintama", "evangelion", "cowboy bebop", "ghibli",
        "chihiro", "totoro", "mononoke", "your name", "suzume", "akira", "pokemon", "pokémon",
        "doraemon", "detective conan", "détective conan", "sailor moon", "saint seiya",
        "chevaliers du zodiaque", "sword art", "tokyo revengers", "dr. stone", "black clover",
        "fairy tail", "boruto", "vinland saga", "mob psycho", "one punch man", "overlord",
        "re:zero", "mushoku", "apothecary", "kusuriya", "sakamoto", "mashle", "wind breaker"
    )

    fun isAllowedInKidsMode(item: MetaPreview): Boolean {
        val lowName = item.name.lowercase()
        if (KIDS_BLOCKED_TITLE_PATTERNS.any { lowName.contains(it) }) return false
        val lowGenres = item.genres.map { it.lowercase().trim() }
        if (lowGenres.any { g -> KIDS_BLOCKED_GENRES.any { b -> g.contains(b) } }) return false
        return true
    }

    private fun isLikelyJapaneseAnime(item: MetaPreview): Boolean {
        if (item.id.startsWith("kitsu:", true) || item.id.startsWith("mal:", true)) return true
        val lowName = item.name.lowercase()
        if (JAPANESE_ANIME_HINTS.any { lowName.contains(it) }) return true
        // Caractères japonais dans le titre
        return item.name.any { ch ->
            val code = ch.code
            (code in 0x3040..0x30FF) || (code in 0x4E00..0x9FFF)
        }
    }

    private fun isLikelyAdultWesternCartoon(item: MetaPreview): Boolean {
        val lowName = item.name.lowercase()
        return ADULT_ANIMATION_PATTERNS.any { lowName.contains(it) }
    }

    private data class BuiltInTmdbSpec(val id: String, val title: String, val type: String, val baseUrl: String)
    private data class BuiltInPubSpec(val id: String, val title: String, val type: String, val baseCatalogUrl: String, val filterKind: String = "none")

    private fun builtInTmdbSpecs(apiKey: String, kidsMode: Boolean): List<BuiltInTmdbSpec> {
        val k = URLEncoder.encode(apiKey.trim(), "UTF-8")
        if (kidsMode) {
            return listOf(
                BuiltInTmdbSpec("kids_anim_s", "Dessins animés pour enfants — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=16,10762&without_original_language=ja&without_genres=80,9648,10768&sort_by=popularity.desc"),
                BuiltInTmdbSpec("kids_anim_m", "Dessins animés pour enfants — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=16,10751&without_original_language=ja&certification_country=FR&certification.lte=U&sort_by=popularity.desc"),
                BuiltInTmdbSpec("kids_disney_m", "Disney+ — Films Jeunesse & Famille", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&watch_region=FR&with_watch_providers=337&with_genres=10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc"),
                BuiltInTmdbSpec("kids_series_all", "Séries Jeunesse & Aventures", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=10762&without_genres=80,9648&sort_by=popularity.desc"),
                BuiltInTmdbSpec("kids_family_m", "Films Famille & Aventure", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=10751&without_genres=27,53,80,10752&certification_country=FR&certification.lte=U&sort_by=popularity.desc"),
                BuiltInTmdbSpec("kids_anime_m", "Animés japonais Jeunesse — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=16,10751&with_original_language=ja&certification_country=FR&certification.lte=U&sort_by=popularity.desc"),
                BuiltInTmdbSpec("kids_anime_s", "Animés japonais Jeunesse — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=16,10762&with_original_language=ja&sort_by=popularity.desc"),
                BuiltInTmdbSpec("kids_comedy_m", "Comédies Famille", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=35,10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc"),
                BuiltInTmdbSpec("kids_doc_m", "Documentaires Nature & Animaux", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=99,10751&sort_by=popularity.desc")
            )
        }
        return listOf(
            BuiltInTmdbSpec("builtin_trend_m", "Tendances — Films", "movie", "https://api.themoviedb.org/3/trending/movie/week?api_key=$k&language=fr-FR"),
            BuiltInTmdbSpec("builtin_trend_s", "Tendances — Séries", "series", "https://api.themoviedb.org/3/trending/tv/week?api_key=$k&language=fr-FR"),
            BuiltInTmdbSpec("builtin_toprated_m", "Les mieux notés — Films", "movie", "https://api.themoviedb.org/3/movie/top_rated?api_key=$k&language=fr-FR"),
            BuiltInTmdbSpec("builtin_toprated_s", "Les mieux notées — Séries", "series", "https://api.themoviedb.org/3/tv/top_rated?api_key=$k&language=fr-FR"),
            BuiltInTmdbSpec("builtin_nfx_m", "Netflix — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&watch_region=FR&with_watch_providers=8&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_nfx_s", "Netflix — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&watch_region=FR&with_watch_providers=8&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_amp_m", "Prime Video — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&watch_region=FR&with_watch_providers=119&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_amp_s", "Prime Video — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&watch_region=FR&with_watch_providers=119&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_dnp_m", "Disney+ — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&watch_region=FR&with_watch_providers=337&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_dnp_s", "Disney+ — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&watch_region=FR&with_watch_providers=337&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_atp_m", "Apple TV+ — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&watch_region=FR&with_watch_providers=350&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_atp_s", "Apple TV+ — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&watch_region=FR&with_watch_providers=350&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_hbm_m", "Max (HBO) — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&watch_region=FR&with_watch_providers=1899&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_hbm_s", "Max (HBO) — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&watch_region=FR&with_watch_providers=1899&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_cnp_m", "Canal+ — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&watch_region=FR&with_watch_providers=381&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_cnp_s", "Canal+ — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&watch_region=FR&with_watch_providers=381&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_pmp_m", "Paramount+ — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&watch_region=FR&with_watch_providers=531&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_pmp_s", "Paramount+ — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&watch_region=FR&with_watch_providers=531&sort_by=popularity.desc"),
            // GENRES COMPLETS FILMS & SÉRIES (Horreur dédié + tous les thèmes !)
            BuiltInTmdbSpec("builtin_horror_m", "Horreur — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=27&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_horror_s", "Horreur — Séries", "series", "https://v3-cinemeta.strem.io/catalog/series/top/genre=Horror"),
            BuiltInTmdbSpec("builtin_mystery_m", "Mystère & Suspense — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=9648&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_mystery_s", "Mystère & Suspense — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=9648&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_action_m", "Action — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=28&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_adventure_m", "Aventure — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=12&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_action_s", "Action & Aventure — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=10759&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_thriller_m", "Thriller — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=53&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_thriller_s", "Thriller — Séries", "series", "https://v3-cinemeta.strem.io/catalog/series/top/genre=Thriller"),
            BuiltInTmdbSpec("builtin_crime_m", "Policier & Crime — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=80&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_crime_s", "Policier & Crime — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=80&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_scifi_m", "Science-Fiction — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=878&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_fantasy_m", "Fantastique — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=14&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_scifi_s", "Science-Fiction & Fantastique — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=10765&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_comedy_m", "Comédie — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=35&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_comedy_s", "Comédie — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=35&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_drama_m", "Drame — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=18&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_drama_s", "Drame — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=18&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_romance_m", "Romance — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=10749&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_romance_s", "Romance — Séries", "series", "https://v3-cinemeta.strem.io/catalog/series/top/genre=Romance"),
            BuiltInTmdbSpec("builtin_kdrama_m", "K-Drama — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_original_language=ko&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_kdrama_s", "K-Drama — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_original_language=ko&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_arabic_s", "🌙 Séries Arabes & Ramadan (VO / VF)", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_original_language=ar&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_arabic_m", "🌙 Films Arabes (VO / VF)", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_original_language=ar&sort_by=popularity.desc"),
            // ANIMÉS 100 % JAPONAIS UNIQUEMENT (with_original_language=ja) !
            BuiltInTmdbSpec("builtin_anime_m", "Animés japonais — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=16&with_original_language=ja&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_anime_s", "Animés japonais — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=16&with_original_language=ja&sort_by=popularity.desc"),
            // DESSINS ANIMÉS SÉPARÉS : ENFANTS vs ADULTES vs TOUT PUBLIC (hors anime japonais)
            BuiltInTmdbSpec("builtin_kids_anim_m", "Dessins animés pour enfants — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=16,10751&without_original_language=ja&certification_country=FR&certification.lte=U&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_kids_anim_s", "Dessins animés pour enfants — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=16,10762&without_original_language=ja&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_adult_anim_s", "Dessins animés pour adultes — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=16&without_genres=10762&without_original_language=ja&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_adult_anim_m", "Dessins animés pour adultes — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=16&without_genres=10751&without_original_language=ja&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_cartoon_m", "Dessins animés — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=16&without_original_language=ja&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_cartoon_s", "Dessins animés — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=16&without_original_language=ja&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_french_m", "Cinéma Français — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_original_language=fr&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_french_s", "Séries Françaises", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_original_language=fr&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_family_m", "Famille — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=10751&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_family_s", "Famille — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=10751&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_history_m", "Histoire & Biopic — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=36&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_war_m", "Guerre — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=10752&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_war_s", "Guerre & Politique — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=10768&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_western_m", "Western — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=37&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_western_s", "Western — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=37&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_music_m", "Musique — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=10402&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_doc_m", "Documentaires — Films", "movie", "https://api.themoviedb.org/3/discover/movie?api_key=$k&language=fr-FR&with_genres=99&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_doc_s", "Documentaires — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=99&sort_by=popularity.desc"),
            BuiltInTmdbSpec("builtin_reality_s", "Téléréalité — Séries", "series", "https://api.themoviedb.org/3/discover/tv?api_key=$k&language=fr-FR&with_genres=10764&sort_by=popularity.desc")
        )
    }

    private fun builtInPublicSpecs(kidsMode: Boolean): List<BuiltInPubSpec> {
        if (kidsMode) {
            return listOf(
                BuiltInPubSpec("kids_anim_s", "Dessins animés pour enfants — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Kids", "kids_safe"),
                BuiltInPubSpec("kids_anim_m", "Dessins animés pour enfants — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Familial", "kids_safe"),
                BuiltInPubSpec("kids_disney_m", "Disney+ — Films Jeunesse & Famille", "movie", "$STREAMING_CATALOGS_BASE/catalog/movie/dnp", "kids_safe"),
                BuiltInPubSpec("kids_series_all", "Séries Jeunesse & Famille", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Familial", "kids_safe"),
                BuiltInPubSpec("kids_anime_m", "Animés japonais Jeunesse — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.language/genre=Japanese", "kids_anime"),
                BuiltInPubSpec("kids_comedy_m", "Comédies Famille", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Com%C3%A9die", "kids_safe"),
                BuiltInPubSpec("kids_doc_m", "Documentaires Nature & Découverte", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Documentaire", "kids_safe")
            )
        }
        return listOf(
            BuiltInPubSpec("builtin_trend_m", "Tendances — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.trending"),
            BuiltInPubSpec("builtin_trend_s", "Tendances — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.trending"),
            BuiltInPubSpec("builtin_toprated_m", "Les mieux notés — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top"),
            BuiltInPubSpec("builtin_toprated_s", "Les mieux notées — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top"),
            BuiltInPubSpec("builtin_nfx_m", "Netflix — Films", "movie", "$STREAMING_CATALOGS_BASE/catalog/movie/nfx"),
            BuiltInPubSpec("builtin_nfx_s", "Netflix — Séries", "series", "$STREAMING_CATALOGS_BASE/catalog/series/nfx"),
            BuiltInPubSpec("builtin_amp_m", "Prime Video — Films", "movie", "$STREAMING_CATALOGS_BASE/catalog/movie/amp"),
            BuiltInPubSpec("builtin_amp_s", "Prime Video — Séries", "series", "$STREAMING_CATALOGS_BASE/catalog/series/amp"),
            BuiltInPubSpec("builtin_dnp_m", "Disney+ — Films", "movie", "$STREAMING_CATALOGS_BASE/catalog/movie/dnp"),
            BuiltInPubSpec("builtin_dnp_s", "Disney+ — Séries", "series", "$STREAMING_CATALOGS_BASE/catalog/series/dnp"),
            BuiltInPubSpec("builtin_atp_m", "Apple TV+ — Films", "movie", "$STREAMING_CATALOGS_BASE/catalog/movie/atp"),
            BuiltInPubSpec("builtin_atp_s", "Apple TV+ — Séries", "series", "$STREAMING_CATALOGS_BASE/catalog/series/atp"),
            BuiltInPubSpec("builtin_hbm_m", "Max (HBO) — Films", "movie", "$STREAMING_CATALOGS_BASE/catalog/movie/hbm"),
            BuiltInPubSpec("builtin_hbm_s", "Max (HBO) — Séries", "series", "$STREAMING_CATALOGS_BASE/catalog/series/hbm"),
            // GENRES COMPLETS FILMS & SÉRIES (Horreur dédié + tous les thèmes !)
            BuiltInPubSpec("builtin_horror_m", "Horreur — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Horreur"),
            BuiltInPubSpec("builtin_horror_s", "Horreur — Séries", "series", "https://v3-cinemeta.strem.io/catalog/series/top/genre=Horror"),
            BuiltInPubSpec("builtin_mystery_m", "Mystère & Suspense — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Myst%C3%A8re"),
            BuiltInPubSpec("builtin_mystery_s", "Mystère & Suspense — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Myst%C3%A8re"),
            BuiltInPubSpec("builtin_action_m", "Action — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Action"),
            BuiltInPubSpec("builtin_adventure_m", "Aventure — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Aventure"),
            BuiltInPubSpec("builtin_action_s", "Action & Aventure — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Action%20%26%20Adventure"),
            BuiltInPubSpec("builtin_thriller_m", "Thriller — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Thriller"),
            BuiltInPubSpec("builtin_thriller_s", "Thriller — Séries", "series", "https://v3-cinemeta.strem.io/catalog/series/top/genre=Thriller"),
            BuiltInPubSpec("builtin_crime_m", "Policier & Crime — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Crime"),
            BuiltInPubSpec("builtin_crime_s", "Policier & Crime — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Crime"),
            BuiltInPubSpec("builtin_scifi_m", "Science-Fiction — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Science-Fiction"),
            BuiltInPubSpec("builtin_fantasy_m", "Fantastique — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Fantastique"),
            BuiltInPubSpec("builtin_scifi_s", "Science-Fiction & Fantastique — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Science-Fiction%20%26%20Fantastique"),
            BuiltInPubSpec("builtin_comedy_m", "Comédie — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Com%C3%A9die"),
            BuiltInPubSpec("builtin_comedy_s", "Comédie — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Com%C3%A9die"),
            BuiltInPubSpec("builtin_drama_m", "Drame — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Drame"),
            BuiltInPubSpec("builtin_drama_s", "Drame — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Drame"),
            BuiltInPubSpec("builtin_romance_m", "Romance — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Romance"),
            BuiltInPubSpec("builtin_romance_s", "Romance — Séries", "series", "https://v3-cinemeta.strem.io/catalog/series/top/genre=Romance"),
            BuiltInPubSpec("builtin_kdrama_m", "K-Drama — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.language/genre=Korean"),
            BuiltInPubSpec("builtin_kdrama_s", "K-Drama — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.language/genre=Korean"),
            BuiltInPubSpec("builtin_arabic_s", "🌙 Séries Arabes & Ramadan (VO / VF)", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.language/genre=Arabic"),
            BuiltInPubSpec("builtin_arabic_m", "🌙 Films Arabes (VO / VF)", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.language/genre=Arabic"),
            // ANIMÉS 100 % JAPONAIS UNIQUEMENT (Kitsu + TMDB Japanese) !
            BuiltInPubSpec("builtin_anime_m", "Animés japonais — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.language/genre=Japanese", "jp_anime"),
            BuiltInPubSpec("builtin_anime_s", "Animés japonais — Séries", "series", "https://anime-kitsu.strem.fun/catalog/anime/kitsu-anime-trending"),
            // DESSINS ANIMÉS SÉPARÉS : ENFANTS vs ADULTES vs TOUT PUBLIC
            BuiltInPubSpec("builtin_kids_anim_m", "Dessins animés pour enfants — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Familial", "kids_safe"),
            BuiltInPubSpec("builtin_kids_anim_s", "Dessins animés pour enfants — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Kids", "kids_safe"),
            BuiltInPubSpec("builtin_adult_anim_s", "Dessins animés pour adultes — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Animation", "adult_cartoon"),
            BuiltInPubSpec("builtin_adult_anim_m", "Dessins animés pour adultes — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Animation", "adult_cartoon"),
            BuiltInPubSpec("builtin_cartoon_m", "Dessins animés — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Animation", "non_jp_cartoon"),
            BuiltInPubSpec("builtin_cartoon_s", "Dessins animés — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Animation", "non_jp_cartoon"),
            BuiltInPubSpec("builtin_french_m", "Cinéma Français — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.language/genre=French"),
            BuiltInPubSpec("builtin_french_s", "Séries Françaises", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.language/genre=French"),
            BuiltInPubSpec("builtin_family_m", "Famille — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Familial"),
            BuiltInPubSpec("builtin_family_s", "Famille — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Familial"),
            BuiltInPubSpec("builtin_history_m", "Histoire & Biopic — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Histoire"),
            BuiltInPubSpec("builtin_war_m", "Guerre — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Guerre"),
            BuiltInPubSpec("builtin_war_s", "Guerre & Politique — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=War%20%26%20Politics"),
            BuiltInPubSpec("builtin_western_m", "Western — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Western"),
            BuiltInPubSpec("builtin_western_s", "Western — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Western"),
            BuiltInPubSpec("builtin_music_m", "Musique — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Musique"),
            BuiltInPubSpec("builtin_doc_m", "Documentaires — Films", "movie", "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Documentaire"),
            BuiltInPubSpec("builtin_doc_s", "Documentaires — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Documentaire"),
            BuiltInPubSpec("builtin_reality_s", "Téléréalité — Séries", "series", "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Reality")
        )
    }

    private fun applyPublicCatalogFilter(items: List<MetaPreview>, filterKind: String, kidsMode: Boolean): List<MetaPreview> {
        var list = items
        when (filterKind) {
            "kids_safe" -> list = list.filter { isAllowedInKidsMode(it) }
            "kids_anime" -> list = list.filter { isAllowedInKidsMode(it) && (isLikelyJapaneseAnime(it) || it.genres.any { g -> g.contains("anim", true) || g.contains("famil", true) }) }
            "jp_anime" -> list = list.filter { !isLikelyAdultWesternCartoon(it) && (isLikelyJapaneseAnime(it) || it.genres.any { g -> g.contains("anim", true) }) }
            "non_jp_cartoon" -> list = list.filter { !isLikelyJapaneseAnime(it) }
            "adult_cartoon" -> {
                val strict = list.filter { !isLikelyJapaneseAnime(it) && (isLikelyAdultWesternCartoon(it) || it.genres.none { g -> g.contains("famil", true) || g.contains("kids", true) || g.contains("enfant", true) }) }
                list = if (strict.size >= 4) strict else list.filter { !isLikelyJapaneseAnime(it) }
            }
        }
        if (kidsMode) list = list.filter { isAllowedInKidsMode(it) }
        return list
    }

    private fun buildPaginatedPublicUrl(baseCatalogUrl: String, skip: Int): String {
        if (skip <= 0) return "$baseCatalogUrl.json"
        return if (baseCatalogUrl.contains("/genre=") || baseCatalogUrl.contains("skip=")) {
            "$baseCatalogUrl&skip=$skip.json"
        } else {
            "$baseCatalogUrl/skip=$skip.json"
        }
    }

    suspend fun fetchBuiltInHomeRows(apiKey: String?, maxItems: Int = 42, kidsMode: Boolean = false): List<HomeRow> = withContext(Dispatchers.IO) {
        val key = apiKey?.trim().orEmpty()
        fun dedupeLimit(items: List<MetaPreview>, limit: Int): List<MetaPreview> {
            val seen = HashSet<String>()
            return items.filter {
                (it.poster != null || it.background != null) && (!kidsMode || isAllowedInKidsMode(it)) && seen.add(it.uniqueKey)
            }.take(limit)
        }

        if (key.isNotEmpty()) {
            val specs = builtInTmdbSpecs(key, kidsMode)
            return@withContext coroutineScope {
                specs.mapIndexed { idx, spec ->
                    async {
                        val isStremioCat = !spec.baseUrl.contains("api.themoviedb.org")
                        val rawItems = if (isStremioCat) {
                            val p1 = async { getString(buildPaginatedPublicUrl(spec.baseUrl, 0))?.let { parseMetasArray(it, spec.type) }.orEmpty() }
                            val p2 = async { getString(buildPaginatedPublicUrl(spec.baseUrl, 20))?.let { parseMetasArray(it, spec.type) }.orEmpty() }
                            dedupeLimit(p1.await() + p2.await(), maxItems)
                        } else {
                            val p1 = async { parseTmdbList(getString("${spec.baseUrl}&page=1"), spec.type) }
                            val p2 = async { parseTmdbList(getString("${spec.baseUrl}&page=2"), spec.type) }
                            dedupeLimit(p1.await() + p2.await(), maxItems)
                        }
                        val items = if ((spec.id == "builtin_arabic_s" || spec.id == "builtin_arabic_m") && rawItems.size < 10) {
                            val pool = if (spec.id == "builtin_arabic_s") CinephileAssistant.arabicSeriesPool else CinephileAssistant.arabicMoviesPool
                            val fb = pool.map { (id, nm, yr) ->
                                MetaPreview(id, spec.type, nm, "https://images.metahub.space/poster/medium/$id/img", "https://images.metahub.space/background/medium/$id/img", null, yr.first, yr.second, listOf("Arabe & Ramadan"), originalLanguage = "ar")
                            }
                            dedupeLimit(rawItems + fb, maxItems)
                        } else rawItems
                        if (items.isNotEmpty()) idx to HomeRow(spec.id, spec.title, spec.type, items) else null
                    }
                }.awaitAll().filterNotNull().sortedBy { it.first }.map { it.second }
            }
        }

        val pubSpecs = builtInPublicSpecs(kidsMode)
        coroutineScope {
            pubSpecs.mapIndexed { idx, spec ->
                async {
                    val p1 = async { getString(buildPaginatedPublicUrl(spec.baseCatalogUrl, 0))?.let { parseMetasArray(it, spec.type) }.orEmpty() }
                    val p2 = async {
                        if (spec.baseCatalogUrl.contains(STREAMING_CATALOGS_BASE)) emptyList()
                        else getString(buildPaginatedPublicUrl(spec.baseCatalogUrl, 20))?.let { parseMetasArray(it, spec.type) }.orEmpty()
                    }
                    val filtered = applyPublicCatalogFilter(p1.await() + p2.await(), spec.filterKind, kidsMode)
                    val baseItems = dedupeLimit(filtered, maxItems)
                    val items = if ((spec.id == "builtin_arabic_s" || spec.id == "builtin_arabic_m") && baseItems.size < 10) {
                        val pool = if (spec.id == "builtin_arabic_s") CinephileAssistant.arabicSeriesPool else CinephileAssistant.arabicMoviesPool
                        val fb = pool.map { (id, nm, yr) ->
                            MetaPreview(id, spec.type, nm, "https://images.metahub.space/poster/medium/$id/img", "https://images.metahub.space/background/medium/$id/img", null, yr.first, yr.second, listOf("Arabe & Ramadan"), originalLanguage = "ar")
                        }
                        dedupeLimit(baseItems + fb, maxItems)
                    } else baseItems
                    if (items.isNotEmpty()) idx to HomeRow(spec.id, spec.title, spec.type, items) else null
                }
            }.awaitAll().filterNotNull().sortedBy { it.first }.map { it.second }
        }
    }

    /**
     * Charge une page supplémentaire (pagination quasi infinie) pour l'écran « Voir toute la collection ».
     */
    suspend fun fetchCollectionPage(
        rowId: String,
        type: String,
        page: Int,
        apiKey: String?,
        addonBaseUrl: String?,
        kidsMode: Boolean = false
    ): List<MetaPreview> = withContext(Dispatchers.IO) {
        val safePage = page.coerceAtLeast(1)
        val key = apiKey?.trim().orEmpty()
        if (key.isNotEmpty()) {
            val spec = builtInTmdbSpecs(key, kidsMode).firstOrNull { it.id == rowId }
                ?: builtInTmdbSpecs(key, false).firstOrNull { it.id == rowId }
            if (spec != null) {
                val raw = if (!spec.baseUrl.contains("api.themoviedb.org")) {
                    val skip = (safePage - 1) * 20
                    getString(buildPaginatedPublicUrl(spec.baseUrl, skip))?.let { parseMetasArray(it, spec.type) }.orEmpty()
                } else {
                    parseTmdbList(getString("${spec.baseUrl}&page=$safePage"), spec.type)
                }
                return@withContext if (kidsMode) raw.filter { isAllowedInKidsMode(it) } else raw
            }
        }
        val pubSpec = builtInPublicSpecs(kidsMode).firstOrNull { it.id == rowId }
            ?: builtInPublicSpecs(false).firstOrNull { it.id == rowId }
        if (pubSpec != null) {
            val skip = (safePage - 1) * 20
            val raw = getString(buildPaginatedPublicUrl(pubSpec.baseCatalogUrl, skip))?.let { parseMetasArray(it, pubSpec.type) }.orEmpty()
            return@withContext applyPublicCatalogFilter(raw, pubSpec.filterKind, kidsMode)
        }
        // Fallback catalogues AIOStreams (pagination skip=...) ou TMDB top par type
        if (!addonBaseUrl.isNullOrBlank() && rowId.contains(":")) {
            val catId = rowId.substringAfter(":")
            val skip = (safePage - 1) * 20
            val u = if (skip > 0) "$addonBaseUrl/catalog/$type/${URLEncoder.encode(catId, "UTF-8")}/skip=$skip.json"
            else "$addonBaseUrl/catalog/$type/${URLEncoder.encode(catId, "UTF-8")}.json"
            val raw = getString(u)?.let { parseMetasArray(it, type) }.orEmpty()
            if (raw.isNotEmpty()) return@withContext if (kidsMode) raw.filter { isAllowedInKidsMode(it) } else raw
        }
        // Fallback universel paginé TMDB FR pour ne jamais tomber à court
        val fallbackSkip = (safePage - 1) * 20
        val fbBase = if (kidsMode) {
            if (type == "movie") "$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.top/genre=Familial"
            else "$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.top/genre=Kids"
        } else {
            "$PUBLIC_TMDB_FR_BASE/catalog/$type/tmdb.top"
        }
        val raw = getString(buildPaginatedPublicUrl(fbBase, fallbackSkip))?.let { parseMetasArray(it, type) }.orEmpty()
        if (kidsMode) raw.filter { isAllowedInKidsMode(it) } else raw
    }

    fun todayParisIso(): String {
        val sdf = java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.US)
        sdf.timeZone = java.util.TimeZone.getTimeZone("Europe/Paris")
        return sdf.format(java.util.Date())
    }

    /**
     * Top 10 Films / Top 10 Séries en France aujourd'hui, toutes plateformes confondues
     * (Netflix, Prime Video, Disney+, Apple TV+, Max, Canal+, Paramount+, Crunchyroll, OCS/Ciné+ & cinéma),
     * actualisé automatiquement chaque jour (fuseau Europe/Paris).
     */
    suspend fun fetchTop10France(type: String, apiKey: String?, kidsMode: Boolean = false): List<MetaPreview> = withContext(Dispatchers.IO) {
        val isMovie = (type == "movie")
        val ep = if (isMovie) "movie" else "tv"
        val providers = "8|119|337|350|1899|381|531|283|56"
        val key = apiKey?.trim().orEmpty()

        val scoreMap = LinkedHashMap<String, Pair<MetaPreview, Double>>()
        fun addRanked(list: List<MetaPreview>, weight: Double) {
            list.forEachIndexed { idx, raw ->
                if (raw.poster.isNullOrBlank() && raw.background.isNullOrBlank()) return@forEachIndexed
                if (kidsMode && !isAllowedInKidsMode(raw)) return@forEachIndexed
                val rankScore = ((25 - idx).coerceAtLeast(1)) * weight
                val ratingVal = raw.imdbRating?.replace(',', '.')?.toDoubleOrNull() ?: 0.0
                val qualityBonus = when {
                    ratingVal >= 7.6 -> 10.0
                    ratingVal >= 6.8 -> 6.0
                    ratingVal >= 6.0 -> 2.0
                    ratingVal in 0.1..5.3 -> -7.0
                    else -> 0.0
                }
                val hasLatin = raw.name.any { it in 'A'..'Z' || it in 'a'..'z' }
                val langPenalty = if (hasLatin) 0.0 else -18.0
                val k = raw.uniqueKey
                val prev = scoreMap[k]
                if (prev == null) {
                    scoreMap[k] = raw to (rankScore + qualityBonus + langPenalty)
                } else {
                    val bestMeta = if (prev.first.poster.isNullOrBlank() && !raw.poster.isNullOrBlank()) raw else prev.first
                    scoreMap[k] = bestMeta to (prev.second + rankScore)
                }
            }
        }

        coroutineScope {
            if (key.isNotEmpty()) {
                val trendUrl = if (kidsMode) {
                    if (isMovie) "https://api.themoviedb.org/3/discover/movie?api_key=$key&language=fr-FR&region=FR&with_genres=16,10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc"
                    else "https://api.themoviedb.org/3/discover/tv?api_key=$key&language=fr-FR&with_genres=10762&sort_by=popularity.desc"
                } else {
                    "https://api.themoviedb.org/3/trending/$ep/day?api_key=$key&language=fr-FR"
                }
                val frAllUrl = if (kidsMode) {
                    if (isMovie) "https://api.themoviedb.org/3/discover/movie?api_key=$key&language=fr-FR&region=FR&watch_region=FR&with_watch_providers=$providers&with_genres=10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc"
                    else "https://api.themoviedb.org/3/discover/tv?api_key=$key&language=fr-FR&watch_region=FR&with_watch_providers=$providers&with_genres=16,10762&sort_by=popularity.desc"
                } else {
                    "https://api.themoviedb.org/3/discover/$ep?api_key=$key&language=fr-FR&region=FR&watch_region=FR&with_watch_providers=$providers&with_watch_monetization_types=flatrate|free|ads&sort_by=popularity.desc&vote_count.gte=40"
                }
                val ratedUrl = if (kidsMode) {
                    if (isMovie) "https://api.themoviedb.org/3/discover/movie?api_key=$key&language=fr-FR&region=FR&with_genres=10751&certification_country=FR&certification.lte=U&sort_by=vote_average.desc&vote_count.gte=150"
                    else "https://api.themoviedb.org/3/discover/tv?api_key=$key&language=fr-FR&with_genres=10762&sort_by=vote_average.desc&vote_count.gte=80"
                } else {
                    "https://api.themoviedb.org/3/discover/$ep?api_key=$key&language=fr-FR&region=FR&watch_region=FR&with_watch_providers=$providers&with_watch_monetization_types=flatrate|free|ads&sort_by=vote_average.desc&vote_count.gte=300"
                }
                val d1 = async { parseTmdbList(getString(trendUrl), type) }
                val d2 = async { parseTmdbList(getString(frAllUrl), type) }
                val d3 = async { parseTmdbList(getString(ratedUrl), type) }
                addRanked(d1.await(), 2.6)
                addRanked(d2.await(), 2.1)
                addRanked(d3.await(), 0.9)
            }

            if (scoreMap.size < 10) {
                val p1 = async { getString("$PUBLIC_TMDB_FR_BASE/catalog/$type/tmdb.trending.json")?.let { parseMetasArray(it, type) } ?: emptyList() }
                val p2 = async { getString("$PUBLIC_TMDB_FR_BASE/catalog/$type/tmdb.popular.json")?.let { parseMetasArray(it, type) } ?: emptyList() }
                val p3 = async { getString("$PUBLIC_TMDB_FR_BASE/catalog/$type/tmdb.top.json")?.let { parseMetasArray(it, type) } ?: emptyList() }
                addRanked(p1.await(), 2.6)
                addRanked(p2.await(), 2.0)
                addRanked(p3.await(), 0.8)
            }
        }

        scoreMap.values
            .sortedByDescending { it.second }
            .map { it.first }
            .distinctBy { it.name.lowercase().trim() }
            .take(10)
    }

    suspend fun fetchHeroReleases(apiKey: String?, kidsMode: Boolean = false): List<HeroSlide> = coroutineScope {
        val slides = mutableListOf<HeroSlide>()
        val seen = HashSet<String>()
        fun addIfNew(s: HeroSlide) {
            if (s.item.poster.isNullOrBlank() && s.item.background.isNullOrBlank()) return
            if (kidsMode && !isAllowedInKidsMode(s.item)) return
            if (seen.add(s.item.uniqueKey)) slides.add(s)
        }
        val key = apiKey?.trim()
        if (!key.isNullOrEmpty()) {
            val mUrl = if (kidsMode) "https://api.themoviedb.org/3/discover/movie?api_key=$key&language=fr-FR&with_genres=16,10751&certification_country=FR&certification.lte=U&sort_by=popularity.desc"
            else "https://api.themoviedb.org/3/trending/movie/week?api_key=$key&language=fr-FR"
            val sUrl = if (kidsMode) "https://api.themoviedb.org/3/discover/tv?api_key=$key&language=fr-FR&with_genres=16,10762&sort_by=popularity.desc"
            else "https://api.themoviedb.org/3/trending/tv/week?api_key=$key&language=fr-FR"
            val m1 = async { parseTmdbList(getString(mUrl), "movie") }
            val s1 = async { parseTmdbList(getString(sUrl), "series") }
            val a = m1.await(); val b = s1.await()
            val badge = if (kidsMode) "Jeunesse • Famille" else "Tendance • Streaming & Ciné"
            for (i in 0 until 5) {
                if (i < a.size) addIfNew(HeroSlide(a[i], badge))
                if (i < b.size) addIfNew(HeroSlide(b[i], "Série tendance • Streaming"))
                if (slides.size >= 8) break
            }
        }
        if (slides.size < 6) {
            val pm = async { getString("$PUBLIC_TMDB_FR_BASE/catalog/movie/tmdb.trending.json")?.let { parseMetasArray(it, "movie") } ?: emptyList() }
            val ps = async { getString("$PUBLIC_TMDB_FR_BASE/catalog/series/tmdb.trending.json")?.let { parseMetasArray(it, "series") } ?: emptyList() }
            val a = pm.await(); val b = ps.await()
            for (i in 0 until 5) {
                if (i < a.size) addIfNew(HeroSlide(a[i], "Tendance • Streaming & Ciné"))
                if (i < b.size) addIfNew(HeroSlide(b[i], "Série tendance • Streaming"))
                if (slides.size >= 8) break
            }
        }
        val top = slides.take(8)
        top.map { s ->
            async {
                val logo = fetchOfficialLogo(s.item, apiKey)
                if (!logo.isNullOrBlank()) s.copy(item = s.item.copy(logo = logo)) else s
            }
        }.awaitAll()
    }

    suspend fun fetchRandomDiscovery(type: String, apiKey: String?): List<MetaPreview> = coroutineScope {
        val genres = listOf("Action", "Adventure", "Animation", "Comedy", "Crime", "Drama", "Fantasy", "Horror", "Mystery", "Romance", "Sci-Fi", "Thriller")
        val g = genres.random()
        val skip1 = (0..12).random() * 20
        val skip2 = (0..20).random() * 20
        val r1 = async { getString("https://v3-cinemeta.strem.io/catalog/$type/top/genre=$g&skip=$skip1.json")?.let { parseMetasArray(it, type) } ?: emptyList() }
        val r2 = async { getString("https://v3-cinemeta.strem.io/catalog/$type/imdbRating/skip=$skip2.json")?.let { parseMetasArray(it, type) } ?: emptyList() }
        val key = apiKey?.trim()
        val r3 = async {
            if (!key.isNullOrEmpty()) {
                val ep = if (type == "movie") "movie" else "tv"
                val page = (1..35).random()
                parseTmdbList(getString("https://api.themoviedb.org/3/discover/$ep?api_key=$key&language=fr-FR&sort_by=vote_average.desc&vote_count.gte=40&page=$page"), type)
            } else emptyList()
        }
        (r1.await() + r2.await() + r3.await()).filter { !it.poster.isNullOrBlank() || !it.background.isNullOrBlank() }
    }

    fun toCinemetaEnglishGenre(g: String): String {
        val k = java.text.Normalizer.normalize(g, java.text.Normalizer.Form.NFD)
            .replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "").lowercase().trim()
        return when {
            k.contains("science") || k == "sf" || k.contains("sci-fi") || k.contains("scifi") -> "Sci-Fi"
            k.contains("policier") || k.contains("crime") || k.contains("polar") -> "Crime"
            k.contains("horreur") || k.contains("epouvante") || k.contains("horror") -> "Horror"
            k.contains("fantastique") || k.contains("fantasy") -> "Fantasy"
            k.contains("comedie") || k.contains("comedy") -> "Comedy"
            k.contains("animation") || k.contains("anime") || k.contains("dessin") -> "Animation"
            k.contains("romance") || k.contains("amour") -> "Romance"
            k.contains("thriller") || k.contains("suspense") -> "Thriller"
            k.contains("mystere") || k.contains("mystery") -> "Mystery"
            k.contains("aventure") || k.contains("adventure") -> "Adventure"
            k.contains("action") -> "Action"
            k.contains("famille") || k.contains("family") || k.contains("jeunesse") -> "Family"
            k.contains("guerre") || k.contains("war") -> "War"
            k.contains("histoire") || k.contains("historique") || k.contains("history") -> "History"
            k.contains("western") -> "Western"
            k.contains("documentaire") || k.contains("documentary") -> "Documentary"
            k.contains("musique") || k.contains("music") -> "Music"
            k.contains("drame") || k.contains("drama") || k.contains("kdrama") -> "Drama"
            else -> ""
        }
    }

    private fun detectCoherenceFlags(item: MetaPreview): Triple<Boolean, Boolean, Set<String>> {
        val genresEn = item.genres.map(::toCinemetaEnglishGenre).filter(String::isNotBlank).toSet()
        val blob = java.text.Normalizer.normalize("${item.name} ${item.description.orEmpty()} ${item.genres.joinToString(" ")}", java.text.Normalizer.Form.NFD)
            .replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "").lowercase()
        val isAnim = "Animation" in genresEn || Regex("\\b(anime|animation|dessin anime|shonen|seinen)\\b").containsMatchIn(blob)
        val isKor = item.originalLanguage.equals("ko", ignoreCase = true) ||
            Regex("\\b(korea|coree|coreen|seoul|kdrama|k-drama|joseon|chaebol)\\b").containsMatchIn(blob)
        return Triple(isAnim, isKor, genresEn)
    }

    suspend fun fetchRecommendations(forItem: MetaPreview, apiKey: String?, canonicalId: String? = null): List<MetaPreview> = coroutineScope {
        val isMovie = forItem.type == "movie"
        val ep = if (isMovie) "movie" else "tv"
        val mType = if (isMovie) "movie" else "series"
        val out = mutableListOf<MetaPreview>()
        fun normKey(s: String): String = java.text.Normalizer.normalize(s, java.text.Normalizer.Form.NFD)
            .replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "")
            .lowercase()
            .filter { it.isLetterOrDigit() }
        val seedNorm = normKey(forItem.name)
        val seedYear = Regex("\\d{4}").find(forItem.releaseInfo.orEmpty())?.value?.toIntOrNull() ?: 0
        var (seedIsAnim, seedIsKorean, seedGenresEn) = detectCoherenceFlags(forItem)
        var seedLang = forItem.originalLanguage?.lowercase().orEmpty()
        val seedGenreIds = HashSet<Int>()
        val seenKeys = HashSet<String>().apply { add(forItem.uniqueKey) }
        val seenTitles = HashSet<String>().apply { if (seedNorm.isNotBlank()) add(seedNorm) }

        fun tryAdd(m: MetaPreview, strict: Boolean = false, mGenreIds: Set<Int> = emptySet()) {
            if (m.poster.isNullOrBlank() && m.background.isNullOrBlank()) return
            if (isPoisonedAddonTitle(m.name)) return
            val nt = normKey(m.name)
            if (nt.isNotBlank() && nt in seenTitles) return
            if (m.uniqueKey in seenKeys) return
            if (strict) {
                val (mAnim, mKor, mGenresEn) = detectCoherenceFlags(m)
                val isAnimCand = mAnim || (16 in mGenreIds)
                if (seedIsAnim != isAnimCand) return
                if ((seedIsKorean || seedLang == "ko") && !mKor && !m.originalLanguage.isNullOrBlank() && m.originalLanguage != "ko" && m.originalLanguage != "ja") {
                    val specOv = seedGenresEn.count { it != "Drama" && it in mGenresEn }
                    if (specOv < 2) return
                }
                if (seedGenreIds.isNotEmpty() && mGenreIds.isNotEmpty()) {
                    val ov = mGenreIds.intersect(seedGenreIds)
                    if (ov.isEmpty()) return
                    if (seedGenreIds.size >= 2 && ov.size == 1 && 18 in ov) return
                } else if (seedGenresEn.isNotEmpty() && mGenresEn.isNotEmpty()) {
                    val ov = mGenresEn.intersect(seedGenresEn)
                    if (ov.isEmpty()) return
                    if (seedGenresEn.size >= 2 && ov.size == 1 && "Drama" in ov) return
                }
            }
            if (nt.isNotBlank()) seenTitles.add(nt)
            seenKeys.add(m.uniqueKey)
            out.add(m)
        }

        val key = apiKey?.trim()
        if (!key.isNullOrEmpty()) {
            val lookupId = canonicalId?.trim()?.takeIf { it.isNotBlank() } ?: forItem.id
            var tid: Int? = when {
                forItem.id.lowercase().startsWith("tmdb:") -> forItem.id.drop(5).substringBefore(":").toIntOrNull()
                lookupId.lowercase().startsWith("tmdb:") -> lookupId.drop(5).substringBefore(":").toIntOrNull()
                else -> null
            }
            if (tid == null && (lookupId.startsWith("tt") || forItem.id.startsWith("tt"))) {
                val imdb = if (lookupId.startsWith("tt")) lookupId else forItem.id
                getString("https://api.themoviedb.org/3/find/$imdb?api_key=$key&external_source=imdb_id&language=fr-FR")?.let { txt ->
                    tid = runCatching {
                        JSONObject(txt).optJSONArray(if (isMovie) "movie_results" else "tv_results")?.optJSONObject(0)?.optInt("id")?.takeIf { it > 0 }
                    }.getOrNull()
                }
            }
            if (tid == null && forItem.name.isNotBlank()) {
                val q = URLEncoder.encode(forItem.name.trim(), "UTF-8")
                getString("https://api.themoviedb.org/3/search/$ep?api_key=$key&language=fr-FR&query=$q&page=1")?.let { txt ->
                    tid = runCatching {
                        val arr = JSONObject(txt).optJSONArray("results") ?: return@runCatching null
                        var bestId: Int? = null
                        for (i in 0 until minOf(5, arr.length())) {
                            val o = arr.optJSONObject(i) ?: continue
                            val ry = o.optString(if (isMovie) "release_date" else "first_air_date").take(4).toIntOrNull() ?: 0
                            if (seedYear > 0 && ry > 0 && kotlin.math.abs(ry - seedYear) <= 1) { bestId = o.optInt("id"); break }
                        }
                        bestId ?: arr.optJSONObject(0)?.optInt("id")?.takeIf { it > 0 }
                    }.getOrNull()
                }
            }
            if (tid != null) {
                val detTxt = getString("https://api.themoviedb.org/3/$ep/$tid?api_key=$key&language=fr-FR&append_to_response=keywords")
                var collId: Int? = null
                val kwIds = mutableListOf<Int>()
                if (!detTxt.isNullOrBlank()) {
                    runCatching {
                        val det = JSONObject(detTxt)
                        val ol = det.optString("original_language").lowercase().trim()
                        if (ol.isNotBlank()) seedLang = ol
                        if (seedLang == "ko") seedIsKorean = true
                        det.optJSONArray("genres")?.let { ga ->
                            for (i in 0 until ga.length()) {
                                val gid = ga.optJSONObject(i)?.optInt("id", 0) ?: 0
                                if (gid > 0) seedGenreIds.add(gid)
                            }
                        }
                        if (16 in seedGenreIds) seedIsAnim = true
                        collId = det.optJSONObject("belongs_to_collection")?.optInt("id")?.takeIf { it > 0 }
                        val kwObj = det.optJSONObject("keywords")
                        val kwArr = kwObj?.optJSONArray("keywords") ?: kwObj?.optJSONArray("results")
                        if (kwArr != null) {
                            for (i in 0 until minOf(4, kwArr.length())) {
                                kwArr.optJSONObject(i)?.optInt("id", 0)?.takeIf { it > 0 }?.let(kwIds::add)
                            }
                        }
                    }
                }
                val collDef = if (isMovie && collId != null) async<List<MetaPreview>> {
                    val cTxt = getString("https://api.themoviedb.org/3/collection/$collId?api_key=$key&language=fr-FR") ?: return@async emptyList()
                    runCatching {
                        val parts = JSONObject(cTxt).optJSONArray("parts") ?: return@runCatching emptyList()
                        val list = mutableListOf<MetaPreview>()
                        for (i in 0 until parts.length()) {
                            val o = parts.optJSONObject(i) ?: continue
                            val pid = o.optInt("id", 0)
                            if (pid <= 0 || pid == tid) continue
                            val posterPath = o.optString("poster_path").takeIf { it.isNotBlank() && it != "null" }
                            val bgPath = o.optString("backdrop_path").takeIf { it.isNotBlank() && it != "null" }
                            val title = o.optString("title").ifBlank { o.optString("original_title") }
                            if (title.isBlank()) continue
                            val vote = o.optDouble("vote_average", 0.0)
                            list.add(MetaPreview(
                                id = "tmdb:$pid", type = "movie", name = title,
                                poster = posterPath?.let { "https://image.tmdb.org/t/p/w500$it" },
                                background = bgPath?.let { "https://image.tmdb.org/t/p/w1280$it" },
                                description = o.optString("overview").takeIf { it.isNotBlank() },
                                releaseInfo = o.optString("release_date").take(4).takeIf { it.isNotBlank() },
                                imdbRating = if (vote > 0.0) "%.1f".format(java.util.Locale.US, vote) else null,
                                genres = forItem.genres, originalLanguage = seedLang.ifBlank { null }
                            ))
                        }
                        list
                    }.getOrDefault(emptyList())
                } else null

                val specGids = seedGenreIds.filter { it != 18 }.take(2)
                val discGids = if (specGids.isNotEmpty()) specGids else seedGenreIds.take(2)
                val discDef = if (discGids.isNotEmpty()) async<List<Pair<MetaPreview, Set<Int>>>> {
                    val sb = StringBuilder("https://api.themoviedb.org/3/discover/$ep?api_key=$key&language=fr-FR&include_adult=false&sort_by=vote_count.desc&vote_average.gte=6.2&with_genres=${discGids.joinToString(",")}")
                    if (!seedIsAnim) sb.append("&without_genres=16")
                    if (seedLang in listOf("ko","ja","fr","es","tr","hi","it")) sb.append("&with_original_language=$seedLang")
                    else if (kwIds.isNotEmpty()) sb.append("&with_keywords=${URLEncoder.encode(kwIds.joinToString("|"), "UTF-8")}")
                    parseTmdbListWithGenreIds(getString(sb.toString()), mType)
                } else null

                val recDef = async { parseTmdbListWithGenreIds(getString("https://api.themoviedb.org/3/$ep/$tid/recommendations?api_key=$key&language=fr-FR&page=1"), mType) }
                val simDef = async { parseTmdbListWithGenreIds(getString("https://api.themoviedb.org/3/$ep/$tid/similar?api_key=$key&language=fr-FR&page=1"), mType) }

                for (m in collDef?.await().orEmpty()) { tryAdd(m); if (out.size >= 18) break }
                for ((m, gids) in recDef.await()) {
                    if (seedIsAnim == (16 in gids)) tryAdd(m)
                    if (out.size >= 18) break
                }
                for ((m, gids) in discDef?.await().orEmpty()) {
                    tryAdd(m, strict = true, mGenreIds = gids)
                    if (out.size >= 18) break
                }
                if (out.size < 14) {
                    for ((m, gids) in simDef.await()) {
                        tryAdd(m, strict = true, mGenreIds = gids)
                        if (out.size >= 18) break
                    }
                }
            }
        }

        // Repli 100 % cohérent SANS clé TMDB (JAMAIS tmdb.trending.json hors-sujet, JAMAIS de genre français envoyé à Cinemeta !)
        if (out.size < 10) {
            if (seedIsKorean || seedLang == "ko") {
                val kPool = CinephileAssistant.fetchDeepRandomPool(mType, "kdrama", null)
                for (m in kPool) { tryAdd(m); if (out.size >= 16) break }
            }
            val specificCm = seedGenresEn.filter { it != "Drama" }
            val queryGenre = if (seedIsAnim) "Animation" else (specificCm.firstOrNull() ?: seedGenresEn.firstOrNull().orEmpty())
            if (out.size < 12 && queryGenre.isNotBlank() && !(seedIsKorean && out.size >= 6)) {
                val encGenre = URLEncoder.encode(queryGenre, "UTF-8")
                val cmList = getString("https://v3-cinemeta.strem.io/catalog/$mType/top/genre=$encGenre.json")?.let { parseMetasArray(it, mType) } ?: emptyList()
                val scoredCm = cmList.mapNotNull { m ->
                    val (mAnim, _, mG) = detectCoherenceFlags(m)
                    if (seedIsAnim != mAnim) return@mapNotNull null
                    val ov = seedGenresEn.intersect(mG)
                    if (seedGenresEn.size >= 2 && ov.size < 2 && !(ov.size == 1 && "Drama" !in ov)) return@mapNotNull null
                    val sc = ov.size * 10.0 + ov.count { it != "Drama" } * 8.0 + (m.imdbRating?.toDoubleOrNull() ?: 0.0) * 0.15
                    m to sc
                }.sortedByDescending { it.second }
                for ((m, _) in scoredCm) { tryAdd(m); if (out.size >= 18) break }
            }
        }
        out
    }

    private fun parseTmdbListWithGenreIds(jsonText: String?, type: String): List<Pair<MetaPreview, Set<Int>>> {
        if (jsonText.isNullOrBlank()) return emptyList()
        return runCatching {
            val arr = JSONObject(jsonText).optJSONArray("results") ?: return emptyList()
            val list = ArrayList<Pair<MetaPreview, Set<Int>>>(arr.length())
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val id = o.optInt("id", 0)
                if (id <= 0) continue
                val title = o.optString(if (type == "movie") "title" else "name").trim()
                if (title.isBlank()) continue
                val gids = HashSet<Int>()
                o.optJSONArray("genre_ids")?.let { ga -> for (j in 0 until ga.length()) ga.optInt(j, 0).takeIf { it > 0 }?.let(gids::add) }
                val poster = o.optString("poster_path").takeIf { it.isNotBlank() && it != "null" }?.let { "https://image.tmdb.org/t/p/w500$it" }
                val bg = o.optString("backdrop_path").takeIf { it.isNotBlank() && it != "null" }?.let { "https://image.tmdb.org/t/p/w1280$it" }
                val vote = o.optDouble("vote_average", 0.0)
                val meta = MetaPreview(
                    id = "tmdb:$id", type = type, name = title, poster = poster, background = bg,
                    description = o.optString("overview").takeIf { it.isNotBlank() },
                    releaseInfo = o.optString(if (type == "movie") "release_date" else "first_air_date").take(4).takeIf { it.length == 4 },
                    imdbRating = if (vote > 0.0) "%.1f".format(java.util.Locale.US, vote) else null,
                    originalLanguage = o.optString("original_language").takeIf { it.isNotBlank() }
                )
                list.add(meta to gids)
            }
            list
        }.getOrDefault(emptyList())
    }

    private val POISON_TITLE_REGEX = Regex(
        """(\b(?:aiostreams|noplay|stremthru|mediafusion|torrentio|elfhosted|ratelimit|rate[\s_-]*limit|überschritten|uberschritten|too\s+many\s+requests|quota\s+exceeded|addon\s+error|service\s+unavailable|bad\s+gateway|gateway\s+timeout)\b|^\[\s*(?:error|err|erreur|warning|warn|⚠️)\s*\]|\s+[-–—]\s+(?:error|erreur|failed|timeout|unavailable)\s*$)""",
        RegexOption.IGNORE_CASE
    )
    private val POISON_DESC_REGEX = Regex(
        """\b(?:ratelimit|rate[\s_-]*limit|überschritten|uberschritten|too\s+many\s+requests|quota\s+exceeded|aiostreams|noplay|addon\s+error|failed\s+to\s+fetch|service\s+unavailable|bad\s+gateway|gateway\s+timeout|http\s*(?:429|500|502|503|504)|please\s+try\s+again\s+later)\b""",
        RegexOption.IGNORE_CASE
    )

    fun isPoisonedAddonTitle(raw: String?): Boolean {
        val s = raw?.trim().orEmpty()
        if (s.isEmpty()) return false
        if (s.contains("❌") || s.contains("⛔") || s.contains("🚫")) return true
        return POISON_TITLE_REGEX.containsMatchIn(s)
    }

    fun isPoisonedAddonDescription(raw: String?): Boolean {
        val s = raw?.trim().orEmpty()
        if (s.isEmpty() || s.length > 340) return false
        if (s.contains("❌") || s.contains("⛔") || s.contains("🚫")) return true
        return POISON_DESC_REGEX.containsMatchIn(s)
    }

    private fun parseMetasArray(jsonText: String, defaultType: String): List<MetaPreview> = try {
        val arr = JSONObject(jsonText).optJSONArray("metas") ?: return emptyList()
        val list = mutableListOf<MetaPreview>()
        for (i in 0 until arr.length()) {
            val o = arr.optJSONObject(i) ?: continue
            val id = o.optString("id").takeIf { it.isNotBlank() } ?: continue
            val type = o.optString("type").takeIf { it.isNotBlank() } ?: defaultType
            val rawName = o.optString("name", id)
            if (isPoisonedAddonTitle(rawName)) continue
            val rawDesc = o.optString("description").takeIf { it.isNotBlank() }
            val cleanDesc = if (isPoisonedAddonDescription(rawDesc)) null else rawDesc
            val genres = mutableListOf<String>()
            val ga = o.optJSONArray("genres") ?: JSONArray()
            for (j in 0 until ga.length()) ga.optString(j).takeIf { it.isNotBlank() }?.let(genres::add)
            list.add(
                MetaPreview(
                    id = id,
                    type = type,
                    name = rawName,
                    poster = o.optString("poster").takeIf { it.isNotBlank() },
                    background = o.optString("background").takeIf { it.isNotBlank() },
                    description = cleanDesc,
                    releaseInfo = o.optString("releaseInfo").takeIf { it.isNotBlank() },
                    imdbRating = o.optString("imdbRating").takeIf { it.isNotBlank() },
                    genres = translateGenres(genres),
                    logo = o.optString("logo").takeIf { it.startsWith("http") }
                )
            )
        }
        list
    } catch (_: Exception) { emptyList() }

    private fun parseMetaDetail(jsonText: String, fallbackType: String, fallbackId: String): MetaDetail? {
        return try {
            val m = JSONObject(jsonText).optJSONObject("meta") ?: return null
        val id = m.optString("id").takeIf { it.isNotBlank() } ?: fallbackId
        val type = m.optString("type").takeIf { it.isNotBlank() } ?: fallbackType
        val parsedName = m.optString("name", id)
        val rawDesc = m.optString("description").takeIf { it.isNotBlank() }
        val genres = mutableListOf<String>()
        val ga = m.optJSONArray("genres") ?: JSONArray()
        for (j in 0 until ga.length()) ga.optString(j).takeIf { it.isNotBlank() }?.let(genres::add)
        val videos = mutableListOf<VideoEpisode>()
        val va = m.optJSONArray("videos") ?: JSONArray()
        for (j in 0 until va.length()) {
            val v = va.optJSONObject(j) ?: continue
            val vid = v.optString("id").takeIf { it.isNotBlank() } ?: continue
            videos.add(
                VideoEpisode(
                    id = vid,
                    title = v.optString("title").takeIf { it.isNotBlank() },
                    name = v.optString("name").takeIf { it.isNotBlank() },
                    season = if (v.has("season")) v.optInt("season") else null,
                    episode = if (v.has("episode")) v.optInt("episode") else if (v.has("number")) v.optInt("number") else null,
                    released = v.optString("released").takeIf { it.isNotBlank() },
                    overview = v.optString("overview").takeIf { it.isNotBlank() },
                    thumbnail = v.optString("thumbnail").takeIf { it.isNotBlank() }
                )
            )
        }
        // Rejeter toute fiche d'erreur renvoyée par un addon (ex. "[❌] AIOStreams - Noplay - Error" / "ratelimit überschritten")
        // afin de basculer immédiatement sur TMDB Public FR / Cinemeta !
        if (isPoisonedAddonTitle(parsedName) || (videos.isEmpty() && isPoisonedAddonDescription(rawDesc))) {
            return null
        }
        val cleanDesc = if (isPoisonedAddonDescription(rawDesc)) null else rawDesc
        val inferredOrig = inferOriginalLanguage(
            m.optString("original_language").takeIf { it.isNotBlank() },
            m.optString("country").takeIf { it.isNotBlank() },
            m.optString("language").takeIf { it.isNotBlank() },
            id
        )
        val rawRel = m.optString("releaseInfo").takeIf { it.isNotBlank() }
        MetaDetail(
            id = id,
            type = type,
            name = parsedName,
            poster = m.optString("poster").takeIf { it.isNotBlank() },
            background = m.optString("background").takeIf { it.isNotBlank() },
            description = cleanDesc,
            releaseInfo = rawRel,
            imdbRating = m.optString("imdbRating").takeIf { it.isNotBlank() },
            genres = translateGenres(genres),
            runtime = m.optString("runtime").takeIf { it.isNotBlank() },
            videos = videos,
            originalLanguage = inferredOrig,
            status = m.optString("status").takeIf { it.isNotBlank() },
            rawReleaseInfo = rawRel
        )
        } catch (_: Exception) { null }
    }

    fun formatMovieRuntimeFr(raw: String?): String? {
        val s = raw?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        val hm = Regex("""(\d+)\s*h(?:\s*0*(\d+))?""", RegexOption.IGNORE_CASE).find(s)
        if (hm != null) {
            val h = hm.groupValues[1].toIntOrNull() ?: 0
            val m = hm.groupValues.getOrNull(2)?.toIntOrNull() ?: 0
            if (h > 0 && m > 0) return "${h}h %02dmin".format(java.util.Locale.US, m)
            if (h > 0) return "${h}h"
            if (m > 0) return "$m min"
        }
        val mins = Regex("""(\d+)\s*(?:min|m\b)?""", RegexOption.IGNORE_CASE).find(s)?.groupValues?.getOrNull(1)?.toIntOrNull()
        if (mins != null && mins in 1..1199) {
            val h = mins / 60
            val m = mins % 60
            if (h > 0 && m > 0) return "${h}h %02dmin".format(java.util.Locale.US, m)
            if (h > 0) return "${h}h"
            return "$m min"
        }
        return null
    }

    /** Retourne Pair(libellé FR, kind = "ongoing" | "ended" | "canceled") ou null */
    fun normalizeSeriesStatusFr(rawStatus: String?, releaseInfo: String? = null): Pair<String, String>? {
        val low = rawStatus?.trim()?.lowercase().orEmpty()
        if (low.isNotEmpty()) {
            if (low.contains("cancel") || low.contains("annul")) return "Annulée" to "canceled"
            if (low.contains("return") || low.contains("continu") || low.contains("running") ||
                low.contains("in production") || low.contains("planned") || low.contains("development") ||
                low.contains("to be determined") || low.contains("ongoing") || low.contains("en cours")
            ) return "En cours" to "ongoing"
            if (low.contains("ended") || low.contains("finish") || low.contains("complet") || low.contains("termin")) {
                return "Terminée" to "ended"
            }
        }
        val rel = releaseInfo?.trim().orEmpty()
        if (Regex("""^\d{4}\s*[–-]\s*$""").matches(rel)) return "En cours" to "ongoing"
        return null
    }

    fun inferOriginalLanguage(origLang: String?, country: String?, language: String?, id: String): String? {
        origLang?.trim()?.lowercase()?.takeIf { it.length in 2..3 && it != "und" }?.let {
            return if (it == "ara" || it == "arb") "ar" else it
        }
        val lid = id.lowercase()
        if (lid.startsWith("kitsu:") || lid.startsWith("mal:")) return "ja"
        val langStr = (language ?: "").lowercase()
        val countryStr = (country ?: "").lowercase()
        val combined = "$langStr $countryStr"
        return when {
            combined.contains("arabic") || combined.contains("arabe") || combined.contains("egypt") || combined.contains("égypte") ||
                combined.contains("leban") || combined.contains("liban") || combined.contains("syria") || combined.contains("syrie") ||
                combined.contains("moroc") || combined.contains("maroc") || combined.contains("tunis") || combined.contains("alger") ||
                combined.contains("algér") || combined.contains("saudi") || combined.contains("arabie") || combined.contains("emirat") ||
                combined.contains("émirat") || combined.contains("kuwait") || combined.contains("koweït") || combined.contains("jordan") ||
                combined.contains("qatar") || combined.contains("iraq") || combined.contains("irak") || combined.contains("palestin") ||
                countryStr in listOf("eg", "lb", "sy", "ma", "tn", "dz", "sa", "ae", "kw", "jo", "qa", "iq", "ps", "om", "bh", "ye", "ly", "sd") -> "ar"
            combined.contains("japan") || combined.contains("japon") || countryStr == "jp" -> "ja"
            combined.contains("korea") || combined.contains("corée") || combined.contains("coree") || countryStr == "kr" -> "ko"
            combined.contains("china") || combined.contains("chine") || combined.contains("mandarin") || combined.contains("cantonese") || combined.contains("taiwan") || combined.contains("hong kong") || countryStr in listOf("cn", "tw", "hk") -> "zh"
            combined.contains("spain") || combined.contains("espagne") || combined.contains("spanish") || combined.contains("mexico") || combined.contains("mexique") || countryStr in listOf("es", "mx", "co") -> "es"
            combined.contains("german") || combined.contains("allemagne") || countryStr in listOf("de", "at") -> "de"
            combined.contains("ital") || countryStr == "it" -> "it"
            combined.contains("turkey") || combined.contains("turquie") || combined.contains("turkish") || countryStr == "tr" -> "tr"
            combined.contains("india") || combined.contains("inde") || combined.contains("hindi") || countryStr == "in" -> "hi"
            combined.contains("brazil") || combined.contains("brésil") || combined.contains("portug") || countryStr in listOf("br", "pt") -> "pt"
            combined.contains("russia") || combined.contains("russie") || countryStr == "ru" -> "ru"
            combined.contains("thailand") || combined.contains("thaïland") || countryStr == "th" -> "th"
            combined.contains("sweden") || combined.contains("suède") || countryStr == "se" -> "sv"
            combined.contains("denmark") || combined.contains("danemark") || countryStr == "dk" -> "da"
            combined.contains("norway") || combined.contains("norvège") || countryStr == "no" -> "no"
            combined.contains("poland") || combined.contains("pologne") || countryStr == "pl" -> "pl"
            combined.contains("netherlands") || combined.contains("pays-bas") || combined.contains("dutch") || countryStr == "nl" -> "nl"
            combined.contains("france") || combined.contains("french") || combined.contains("français") || countryStr == "fr" -> "fr"
            combined.contains("united states") || combined.contains("usa") || combined.contains("united kingdom") || combined.contains("uk") || combined.contains("english") || countryStr in listOf("us", "gb", "au", "nz", "ie") -> "en"
            else -> null
        }
    }

    fun originalLanguageLabel(iso: String?): String = when (iso?.trim()?.lowercase()) {
        "ja", "jpn" -> "japonaise"
        "ko", "kor" -> "coréenne"
        "en", "eng" -> "anglaise"
        "es", "spa" -> "espagnole"
        "de", "deu", "ger" -> "allemande"
        "it", "ita" -> "italienne"
        "zh", "zho", "chi" -> "chinoise"
        "fr", "fre", "fra" -> "française"
        "pt", "por" -> "portugaise"
        "tr", "tur" -> "turque"
        "hi", "hin" -> "hindi"
        "ru", "rus" -> "russe"
        "th", "tha" -> "thaïlandaise"
        "sv", "swe" -> "suédoise"
        "da", "dan" -> "danoise"
        "no", "nor" -> "norvégienne"
        "pl", "pol" -> "polonaise"
        "nl", "nld", "dut" -> "néerlandaise"
        "ar", "ara" -> "arabe"
        else -> "originale"
    }

    data class StreamLanguageSelection(
        val streamIndex: Int,
        val hasVf: Boolean,
        val hasVostfr: Boolean,
        val matchedRequested: Boolean,
        val unavailableMessage: String?
    )

    private fun streamBlob(s: StremioStream): String =
        "${s.name.orEmpty()} ${s.title.orEmpty()} ${s.description.orEmpty()} ${s.filename.orEmpty()}".lowercase()

    private fun streamMatchesCountryTag(b: String, iso: String?): Boolean {
        val c = iso?.trim()?.lowercase() ?: return false
        return when (c) {
            "ja", "jpn" -> Regex("\\b(jap|jpn|japanese|japonais|japon)\\b").containsMatchIn(b) || b.contains("🇯🇵")
            "ko", "kor" -> Regex("\\b(kor|korean|coréen|coreen|kr)\\b").containsMatchIn(b) || b.contains("🇰🇷")
            "en", "eng" -> Regex("\\b(eng|english|anglais|us|uk)\\b").containsMatchIn(b) || b.contains("🇺🇸") || b.contains("🇬🇧")
            "es", "spa" -> Regex("\\b(spa|esp|spanish|espagnol|castellano|latino)\\b").containsMatchIn(b) || b.contains("🇪🇸") || b.contains("🇲🇽")
            "de", "deu", "ger" -> Regex("\\b(ger|deu|german|allemand)\\b").containsMatchIn(b) || b.contains("🇩🇪")
            "it", "ita" -> Regex("\\b(ita|italian|italien)\\b").containsMatchIn(b) || b.contains("🇮🇹")
            "zh", "zho", "chi" -> Regex("\\b(chi|zho|chinese|chinois|mandarin|cantonese)\\b").containsMatchIn(b) || b.contains("🇨🇳") || b.contains("🇹🇼")
            "pt", "por" -> Regex("\\b(por|pt-br|portuguese|portugais|dublado)\\b").containsMatchIn(b) || b.contains("🇧🇷") || b.contains("🇵🇹")
            "tr", "tur" -> Regex("\\b(tur|turkish|turc)\\b").containsMatchIn(b) || b.contains("🇹🇷")
            "hi", "hin" -> Regex("\\b(hin|hindi)\\b").containsMatchIn(b) || b.contains("🇮🇳")
            "ru", "rus" -> Regex("\\b(rus|russian|russe)\\b").containsMatchIn(b) || b.contains("🇷🇺")
            "th", "tha" -> Regex("\\b(tha|thai|thaï)\\b").containsMatchIn(b) || b.contains("🇹🇭")
            "sv", "swe" -> Regex("\\b(swe|swedish|suédois)\\b").containsMatchIn(b) || b.contains("🇸🇪")
            "da", "dan" -> Regex("\\b(dan|danish|danois)\\b").containsMatchIn(b) || b.contains("🇩🇰")
            "no", "nor" -> Regex("\\b(nor|norwegian|norvégien)\\b").containsMatchIn(b) || b.contains("🇳🇴")
            "pl", "pol" -> Regex("\\b(pol|polish|polonais)\\b").containsMatchIn(b) || b.contains("🇵🇱")
            "nl", "nld", "dut" -> Regex("\\b(dut|nld|dutch|néerlandais)\\b").containsMatchIn(b) || b.contains("🇳🇱")
            "ar", "ara", "arb" -> Regex("\\b(ar|ara|arb|arab|arabic|arabe|egypt|egyptian|shahid|mbc|osn|watchit|ramadan)\\b|[\\u0600-\\u06FF]").containsMatchIn(b) ||
                b.contains("🇸🇦") || b.contains("🇪🇬") || b.contains("🇱🇧") || b.contains("🇲🇦") || b.contains("🇹🇳") || b.contains("🇩🇿") || b.contains("🇦🇪") || b.contains("🇸🇾")
            "fr", "fre", "fra" -> Regex("\\b(vff|vfq|vfi|vf2|vf|truefrench|french|fre|fra|français|francais)\\b").containsMatchIn(b) || b.contains("🇫🇷")
            else -> Regex("\\b${Regex.escape(c)}\\b").containsMatchIn(b)
        }
    }

    private fun streamHasOtherForeignDubOnly(b: String, origIso: String?): Boolean {
        if (b.contains("multi") || b.contains("dual") || b.contains("vostfr") || b.contains("subfr") || b.contains("subfrench")) return false
        val orig = origIso?.trim()?.lowercase()
        if (orig != null && streamMatchesCountryTag(b, orig)) return false
        val otherIsos = listOf("de", "es", "it", "ru", "pt", "pl", "tr", "hi", "zh", "ja", "ko", "ar", "en")
            .filter { it != orig }
        // Pour une série non-anglophone (ex. coréenne ou japonaise), un flux marqué "english/eng dub" sans VO ni MULTI est un doublage étranger
        return otherIsos.any { iso ->
            if (iso == "en") {
                (orig != null && orig != "en") && Regex("\\b(eng|english|dub|dubbed)\\b").containsMatchIn(b)
            } else if (iso == "ar") {
                (orig != null && orig != "ar") && Regex("\\b(arabic|arabe)\\b").containsMatchIn(b)
            } else {
                streamMatchesCountryTag(b, iso)
            }
        }
    }

    private val tvMazeEpisodesCache = java.util.concurrent.ConcurrentHashMap<String, Map<Pair<Int, Int>, VideoEpisode>>()

    private suspend fun fetchTvMazeEpisodesByImdb(imdbId: String): Map<Pair<Int, Int>, VideoEpisode> {
        val clean = imdbId.substringBefore(":").trim()
        if (!clean.startsWith("tt")) return emptyMap()
        tvMazeEpisodesCache[clean]?.let { return it }
        val result = try {
            val showTxt = getString("https://api.tvmaze.com/lookup/shows?imdb=${URLEncoder.encode(clean, "UTF-8")}")
            val showId = if (!showTxt.isNullOrBlank()) JSONObject(showTxt).optInt("id", -1) else -1
            if (showId <= 0) emptyMap()
            else {
                val epsTxt = getString("https://api.tvmaze.com/shows/$showId/episodes")
                if (epsTxt.isNullOrBlank()) emptyMap()
                else {
                    val arr = JSONArray(epsTxt)
                    val map = HashMap<Pair<Int, Int>, VideoEpisode>()
                    for (i in 0 until arr.length()) {
                        val o = arr.optJSONObject(i) ?: continue
                        val s = o.optInt("season", -1)
                        val e = o.optInt("number", -1)
                        if (s < 0 || e <= 0) continue
                        val nm = o.optString("name").trim().takeIf { it.isNotEmpty() }
                        val sum = o.optString("summary").replace(Regex("<[^>]+>"), " ").replace(Regex("\\s+"), " ").trim().takeIf { it.isNotEmpty() }
                        val imgObj = o.optJSONObject("image")
                        val thumb = (imgObj?.optString("original")?.takeIf { it.startsWith("http") }
                            ?: imgObj?.optString("medium")?.takeIf { it.startsWith("http") })
                        val air = o.optString("airdate").trim().takeIf { it.isNotEmpty() }
                        map[s to e] = VideoEpisode(
                            id = "$clean:$s:$e",
                            title = nm,
                            name = nm,
                            season = s,
                            episode = e,
                            released = air,
                            overview = sum,
                            thumbnail = thumb
                        )
                    }
                    map
                }
            }
        } catch (_: Exception) {
            emptyMap()
        }
        tvMazeEpisodesCache[clean] = result
        return result
    }

    private fun normalizeTitleForEpMatch(raw: String?): String {
        if (raw.isNullOrBlank()) return ""
        val decomposed = java.text.Normalizer.normalize(raw, java.text.Normalizer.Form.NFD)
        return decomposed
            .replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "")
            .lowercase()
            .replace(Regex("['’`._\\-:/\\\\|()\\[\\]]+"), " ")
            .replace(Regex("\\s+"), " ")
            .trim()
    }

    private fun extractStreamFileLine(s: StremioStream): String {
        val bh = s.filename?.trim().orEmpty()
        if (bh.isNotEmpty()) return bh
        val raw = (s.description ?: s.title ?: s.name ?: "").trim()
        if (raw.isNotEmpty()) {
            val lines = raw.lines().map { it.trim() }.filter { it.isNotEmpty() }
            val mediaLine = lines.firstOrNull {
                Regex("\\.(mkv|mp4|avi|m4v|mov|ts|webm)\\b", RegexOption.IGNORE_CASE).containsMatchIn(it) ||
                    it.contains("📁") ||
                    Regex("livre\\s+[ivx1-9]|s\\d{1,2}e\\d{1,3}", RegexOption.IGNORE_CASE).containsMatchIn(it)
            }
            if (mediaLine != null) return mediaLine
            val fallbackLine = if (lines.size >= 2) lines[1] else lines[0]
            if (fallbackLine.isNotEmpty()) return fallbackLine
        }
        val urlTail = s.url?.substringBefore('?')?.substringAfterLast('/')?.let {
            try { java.net.URLDecoder.decode(it, "UTF-8") } catch (_: Exception) { it }
        }.orEmpty()
        return urlTail
    }

    private fun parseRomanOrArabicLivre(text: String): Int? {
        val cleaned = text
            .replace(Regex("livres?\\s+[ivx1-9]+\\s*(?:[àa]|-|–)\\s*[ivx1-9]+", RegexOption.IGNORE_CASE), " ")
            .replace(Regex("saisons?\\s+\\d+\\s*(?:[àa]|-|–)\\s*\\d+", RegexOption.IGNORE_CASE), " ")
            .replace(Regex("seasons?\\s+\\d+\\s*(?:to|-|–)\\s*\\d+", RegexOption.IGNORE_CASE), " ")
        val m = Regex("\\b(?:livre|book|saison|season)[\\s._-]*(vi|iv|iii|ii|v|i|10|\\d)\\b", RegexOption.IGNORE_CASE).find(cleaned)
            ?: return null
        return when (m.groupValues[1].uppercase()) {
            "I" -> 1; "II" -> 2; "III" -> 3; "IV" -> 4; "V" -> 5; "VI" -> 6
            else -> m.groupValues[1].toIntOrNull()
        }
    }

    fun isFrenchOriginalIso(iso: String?): Boolean {
        val c = iso?.trim()?.lowercase() ?: return false
        return c == "fr" || c == "fre" || c == "fra" || c.startsWith("fr-")
    }

    fun scoreStreamEpisodeMatch(
        s: StremioStream,
        targetSeason: Int?,
        targetEpisode: Int?,
        targetTitle: String? = null,
        seasonPeers: List<VideoEpisode> = emptyList()
    ): Int {
        if (targetSeason == null || targetEpisode == null) return 0
        val fileLine = extractStreamFileLine(s)
        val leafName = fileLine
            .substringAfterLast('/')
            .substringAfterLast('\\')
            .substringAfterLast(',')
            .trim()
            .ifEmpty { fileLine }
        var score = 0

        // 1) Bonus / Making-of / Extras : vérifiés sur le fichier final (jamais sur le nom de dossier intégrale "(Livres I a VI + Bonus)")
        if (Regex("\\b(bonus|aux\\s+sources|making[\\s._-]*of|b[eê]tisier|featurette|interview|trailer|teaser|bande[\\s._-]*annonce|extras?|addendum)\\b", RegexOption.IGNORE_CASE).containsMatchIn(leafName)) {
            score -= 1400
        }
        // Compilations « Tome » (y compris collé : "S01tome2", "Tome 1", "tome_3") et multi-épisodes
        if (Regex("(?:^|[^a-z])tome[\\s._-]*\\d+\\b", RegexOption.IGNORE_CASE).containsMatchIn(fileLine)) {
            score -= 1600
        }
        if (Regex("s0*\\d{1,2}e0*\\d{1,3}\\s*[-–]\\s*e?0*\\d{1,3}\\b", RegexOption.IGNORE_CASE).containsMatchIn(leafName)) {
            score -= 1400
        }

        // 2) Vérification explicite Livre / Saison (ex. Kaamelott Livre III / Livre 5 / Livre 6 -> rejet STRICT pour Saison 1 !)
        val livreNum = parseRomanOrArabicLivre(leafName) ?: parseRomanOrArabicLivre(fileLine)
        if (livreNum != null && livreNum != targetSeason) {
            score -= 2000
        }

        // 3) Vérification explicite SxxEyyy / 1x01 sur le fichier final puis sur la ligne complète
        val seMatch = Regex("(?:^|[^a-z0-9])s0*(\\d{1,2})[\\s._-]*e0*(\\d{1,3})(?:[^0-9]|$)", RegexOption.IGNORE_CASE).find(leafName)
            ?: Regex("(?:^|[^a-z0-9])(\\d{1,2})x0*(\\d{1,3})(?:[^0-9]|$)", RegexOption.IGNORE_CASE).find(leafName)
            ?: Regex("(?:^|[^a-z0-9])s0*(\\d{1,2})[\\s._-]*e0*(\\d{1,3})(?:[^0-9]|$)", RegexOption.IGNORE_CASE).find(fileLine)
            ?: Regex("(?:^|[^a-z0-9])(\\d{1,2})x0*(\\d{1,3})(?:[^0-9]|$)", RegexOption.IGNORE_CASE).find(fileLine)

        if (seMatch != null) {
            val fS = seMatch.groupValues[1].toIntOrNull()
            val fE = seMatch.groupValues[2].toIntOrNull()
            if (fS == targetSeason && fE == targetEpisode) score += 520 else score -= 2000
        } else {
            if (livreNum != null && livreNum == targetSeason) {
                score += 260
            } else if (livreNum == null) {
                // Rejet d'une saison isolée explicite (ex. "S03" hors plage "S01-S06")
                val strippedRanges = fileLine.replace(Regex("s0*\\d{1,2}\\s*[-–àa]\\s*s?0*\\d{1,2}", RegexOption.IGNORE_CASE), " ")
                val soloSeason = Regex("(?:^|[^a-z0-9])s0*(\\d{1,2})(?:[^a-z0-9]|$)", RegexOption.IGNORE_CASE).find(strippedRanges)
                val fS = soloSeason?.groupValues?.get(1)?.toIntOrNull()
                if (fS != null && fS != targetSeason) score -= 2000
            }
            val baseNoExt = leafName.replace(Regex("\\.[a-z0-9]{2,4}$", RegexOption.IGNORE_CASE), "")
            val epOnly = Regex("^(?:ep(?:isode)?[\\s._-]*)?0*(\\d{1,3})(?:[\\s._-]+|$)", RegexOption.IGNORE_CASE).find(baseNoExt)
                ?: Regex("(?:^|[\\s._-])(?:ep(?:isode)?|e)[\\s._-]*0*(\\d{1,3})(?:[^0-9]|$)", RegexOption.IGNORE_CASE).find(baseNoExt)
            if (epOnly != null) {
                val fE = epOnly.groupValues[1].toIntOrNull()
                if (fE == targetEpisode) score += 240 else score -= 1800
            }
        }

        // 4) Vérification par titre exact de l'épisode vs titres des autres épisodes de la même saison
        val normFile = normalizeTitleForEpMatch(leafName)
        val normTarget = normalizeTitleForEpMatch(targetTitle)
        if (normTarget.length >= 3 && !Regex("^episode \\d+$").matches(normTarget)) {
            if (normFile.contains(normTarget)) {
                score += 360
            } else if (seasonPeers.size > 1) {
                for (peer in seasonPeers) {
                    if (peer.episode == targetEpisode) continue
                    val pNorm = normalizeTitleForEpMatch(peer.title ?: peer.name)
                    if (pNorm.length >= 6 && pNorm != normTarget && normFile.contains(pNorm)) {
                        score -= 2000
                        break
                    }
                }
            }
        }
        return score
    }

    data class ScreenCapabilities(
        val maxHeight: Int,
        val supportsHdr: Boolean,
        val supportsDolbyVision: Boolean,
        val summaryLabel: String
    )

    data class StreamQualityAnalysis(
        val height: Int,
        val isHdr: Boolean,
        val isDolbyVision: Boolean,
        val incompatibleReason: String?
    )

    fun detectScreenCapabilities(context: android.content.Context): ScreenCapabilities {
        var maxH = 1080
        var hdr = false
        var dv = false
        try {
            val dm = context.getSystemService(android.content.Context.DISPLAY_SERVICE) as? android.hardware.display.DisplayManager
            val disp = dm?.getDisplay(android.view.Display.DEFAULT_DISPLAY)
            if (disp != null) {
                val modes = disp.supportedModes
                var bestH = 0
                if (modes != null && modes.isNotEmpty()) {
                    for (m in modes) {
                        val minDim = minOf(m.physicalWidth, m.physicalHeight)
                        val maxDim = maxOf(m.physicalWidth, m.physicalHeight)
                        val effH = if (maxDim >= 3600) 2160 else minDim
                        if (effH > bestH) bestH = effH
                    }
                } else {
                    val cur = disp.mode
                    val maxDim = maxOf(cur.physicalWidth, cur.physicalHeight)
                    bestH = if (maxDim >= 3600) 2160 else minOf(cur.physicalWidth, cur.physicalHeight)
                }
                maxH = when {
                    bestH >= 2000 -> 2160
                    bestH >= 1000 -> 1080
                    bestH >= 700 -> 720
                    else -> 1080
                }
                val hdrCaps = disp.hdrCapabilities
                val types = hdrCaps?.supportedHdrTypes ?: IntArray(0)
                if (types.isNotEmpty()) {
                    for (t in types) {
                        if (t == android.view.Display.HdrCapabilities.HDR_TYPE_DOLBY_VISION) {
                            dv = true
                            hdr = true
                        } else if (
                            t == android.view.Display.HdrCapabilities.HDR_TYPE_HDR10 ||
                            t == android.view.Display.HdrCapabilities.HDR_TYPE_HLG ||
                            t == android.view.Display.HdrCapabilities.HDR_TYPE_HDR10_PLUS
                        ) {
                            hdr = true
                        }
                    }
                }
            }
        } catch (_: Exception) {}
        val parts = mutableListOf<String>()
        parts.add(if (maxH >= 2160) "4K (2160p)" else "${maxH}p")
        if (dv) parts.add("Dolby Vision")
        if (hdr) parts.add("HDR")
        else parts.add("SDR (sans HDR)")
        return ScreenCapabilities(
            maxHeight = maxH,
            supportsHdr = hdr,
            supportsDolbyVision = dv,
            summaryLabel = parts.joinToString(" • ")
        )
    }

    fun analyzeStreamQuality(
        stream: StremioStream,
        caps: ScreenCapabilities?,
        adaptToScreen: Boolean = true,
        maxQualityPref: String = "auto"
    ): StreamQualityAnalysis {
        val b = streamBlob(stream)
        val height = when {
            Regex("\\b(2160p|4k|uhd)\\b").containsMatchIn(b) -> 2160
            Regex("\\b1080p\\b").containsMatchIn(b) -> 1080
            Regex("\\b720p\\b").containsMatchIn(b) -> 720
            Regex("\\b(480p|576p|sd)\\b").containsMatchIn(b) -> 480
            else -> 0
        }
        val isDv = Regex("\\b(dolby[\\s._-]*vision|dovi|dv)\\b").containsMatchIn(b)
        val isHdr = isDv || Regex("\\b(hdr10\\+|hdr10|hdr|hlg)\\b").containsMatchIn(b)
        val prefLimit = maxQualityPref.toIntOrNull()
        val effectiveMaxH = when {
            prefLimit != null && prefLimit > 0 -> prefLimit
            adaptToScreen && caps != null -> caps.maxHeight
            else -> 2160
        }
        val reason = when {
            height > effectiveMaxH -> if (height >= 2160) "4K" else "${height}p"
            adaptToScreen && caps != null && isDv && !caps.supportsDolbyVision -> "Dolby Vision"
            adaptToScreen && caps != null && isHdr && !caps.supportsHdr -> "HDR"
            else -> null
        }
        return StreamQualityAnalysis(height = height, isHdr = isHdr, isDolbyVision = isDv, incompatibleReason = reason)
    }

    fun streamMatchesPreferredLanguage(
        stream: StremioStream,
        mode: PlaybackLanguageMode,
        originalLanguage: String? = null,
        hasExternalFrenchSubs: Boolean = false
    ): Boolean {
        val b = streamBlob(stream)
        val orig = originalLanguage?.trim()?.lowercase()?.takeIf { it.isNotBlank() }
        val isMulti = b.contains("multi") || b.contains("dual")
        val isExpVost = b.contains("vostfr") || b.contains("subfr") || b.contains("subfrench") || Regex("\\bstfr\\b").containsMatchIn(b)
        val hasFr = b.contains("truefrench") || b.contains("french") || b.contains("français") || b.contains("francais") || b.contains("🇫🇷") ||
            Regex("\\b(vff|vfq|vfi|vf2|vfb|vf|fre|fra|fr)\\b").containsMatchIn(b)
        val isVf = when {
            isExpVost && !isMulti && !Regex("\\b(vff|vfq|vfi|truefrench|vf)\\b").containsMatchIn(b) -> false
            isMulti || hasFr -> true
            else -> orig == "fr" && !streamHasOtherForeignDubOnly(b, "fr")
        }
        if (mode == PlaybackLanguageMode.VF) return isVf
        if (orig == "fr") return isVf
        if (streamHasOtherForeignDubOnly(b, orig)) return false
        if (isExpVost || isMulti) return true
        val isVfOnly = isVf && !isMulti && !isExpVost && !streamMatchesCountryTag(b, orig)
        return (orig != null && streamMatchesCountryTag(b, orig)) || (hasExternalFrenchSubs && !isVfOnly)
    }

    private val sampleTrailerRe = Regex("(?:\\bsample\\b|\\btrailer\\b|\\bteaser\\b|\\bbande[\\s._-]*annonce\\b|\\bmaking[\\s._-]*of\\b|\\bdeleted[\\s._-]*scenes?\\b|\\bfeaturette\\b|\\bpreview\\b)", RegexOption.IGNORE_CASE)
    private val seriesTagInMovieRe = Regex("(?:\\bS\\d{1,2}[\\s._-]*E\\d{1,3}\\b|\\b\\d{1,2}x\\d{2}\\b|\\b(?:saison|season)[\\s._-]*\\d{1,2}\\b|\\bcomplete[\\s._-]*series\\b|\\bintegrale\\b)", RegexOption.IGNORE_CASE)
    private val releaseYearTokenRe = Regex("(?:^|[\\s._\\-\\(\\[])((?:19[2-9]\\d|20[0-3]\\d))(?:$|[\\s._\\-\\)\\]])")
    private val sequelMarkerRe = Regex("(?:\\b(?:part|partie|vol(?:ume)?|chapitre|chapter|tome|episode)[\\s._-]*([2-9]|ii|iii|iv|v|vi)\\b|\\b(ii|iii|iv)\\b)", RegexOption.IGNORE_CASE)
    private val titleStopWords = setOf(
        "the", "and", "for", "with", "from", "into", "that", "this", "les", "des", "une", "pour", "dans",
        "avec", "sur", "par", "aux", "que", "qui", "est", "sont", "film", "movie", "serie", "series"
    )

    private fun extractTitleTokens(raw: String?): Set<String> {
        if (raw.isNullOrBlank()) return emptySet()
        val norm = java.text.Normalizer.normalize(raw, java.text.Normalizer.Form.NFD)
            .replace(Regex("\\p{InCombiningDiacriticalMarks}+"), "")
            .lowercase()
            .replace(Regex("[^a-z0-9]+"), " ")
            .trim()
        return norm.split(Regex("\\s+"))
            .filter { it.length >= 3 && it !in titleStopWords && !it.all { c -> c.isDigit() } }
            .toSet()
    }

    private fun extractStreamTitleStem(stream: StremioStream): String {
        val raw = (stream.filename?.takeIf { it.isNotBlank() }
            ?: stream.title?.lineSequence()?.firstOrNull { it.isNotBlank() }
            ?: stream.description?.lineSequence()?.firstOrNull { it.isNotBlank() }
            ?: "").trim()
        if (raw.isEmpty()) return ""
        val cutRe = Regex("(?:\\b(?:19[2-9]\\d|20[0-3]\\d)\\b|\\bS\\d{1,2}E\\d{1,3}\\b|\\b(?:2160p|1080p|720p|480p|4k|uhd|hdr|dv|dolby|bluray|bdrip|brrip|web[-.]?dl|webrip|hdtv|remux|french|truefrench|vff|vfq|vfi|multi|vostfr|x264|x265|h264|h265|hevc|av1|aac|dts|ac3|ddp)\\b)", RegexOption.IGNORE_CASE)
        val m = cutRe.find(raw)
        return (if (m != null && m.range.first > 2) raw.substring(0, m.range.first) else raw)
            .replace(Regex("\\.[a-z0-9]{2,4}$", RegexOption.IGNORE_CASE), "")
            .trim()
    }

    /**
     * Vérifie l'adéquation réelle entre le titre/année/type demandé et le contenu du flux (films & séries) :
     * - Rejette les samples / trailers / bonus (-2200)
     * - Rejette un épisode de série sur une fiche Film (-2000)
     * - Rejette une mauvaise année (|Y2 - Y| >= 2 sur un film -> mauvais film / remake / suite) (-1800)
     * - Rejette une suite explicite non demandée (ex. Part II / 2 / III sur le film original) (-1700)
     * - Rejette un nom de fichier manifestement étranger au titre demandé (-1600)
     * - Bonus (+150 / +80) lorsque le flux correspond exactement au titre et à l'année !
     */
    fun scoreStreamContentMatch(
        stream: StremioStream,
        mediaTitle: String?,
        mediaType: String?,
        mediaYear: Int?,
        originalTitle: String? = null
    ): Int {
        val blob = "${stream.filename.orEmpty()} ${stream.title.orEmpty()} ${stream.description.orEmpty()}"
        if (blob.isBlank()) return 0

        if (sampleTrailerRe.containsMatchIn(blob)) return -2200

        val isMovie = mediaType.equals("movie", ignoreCase = true)
        if (isMovie && seriesTagInMovieRe.containsMatchIn(blob)) {
            return -2000
        }

        var score = 0
        // 1. Vérification année sur les films (détecte immédiatement les mauvais films / suites / remakes)
        if (isMovie && mediaYear != null && mediaYear in 1920..2035) {
            val yearsFound = releaseYearTokenRe.findAll(blob)
                .mapNotNull { it.groupValues.getOrNull(1)?.toIntOrNull() }
                .filter { it in 1920..2035 }
                .toSet()
            if (yearsFound.isNotEmpty()) {
                if (yearsFound.any { kotlin.math.abs(it - mediaYear) <= 1 }) {
                    score += 80
                } else {
                    return -1800
                }
            }
        }

        // 2. Vérification numéro de suite sur les films (ex. Hostel vs Hostel Part II)
        if (isMovie && !mediaTitle.isNullOrBlank()) {
            val wantedCombined = "${mediaTitle} ${originalTitle.orEmpty()}"
            val wantedHasSequel = sequelMarkerRe.containsMatchIn(wantedCombined) ||
                Regex("(?:^|\\s)([2-9])(?:\\s|$)").containsMatchIn(wantedCombined)
            if (!wantedHasSequel) {
                val stem = extractStreamTitleStem(stream)
                if (stem.isNotBlank() && sequelMarkerRe.containsMatchIn(stem)) {
                    return -1700
                }
            }
        }

        // 3. Vérification des mots significatifs du titre (contre titre FR + titre original)
        val wantedTokens = extractTitleTokens(mediaTitle) + extractTitleTokens(originalTitle)
        if (wantedTokens.isNotEmpty()) {
            val stem = extractStreamTitleStem(stream)
            val stemTokens = extractTitleTokens(stem)
            if (stemTokens.isNotEmpty()) {
                val overlap = wantedTokens.intersect(stemTokens).size
                if (overlap > 0) {
                    score += 150 + (overlap * 25).coerceAtMost(100)
                } else if (stemTokens.size >= 2) {
                    // Si le titre original est connu et aucun mot ne correspond aux deux titres, ou si l'année n'est même pas confirmée -> probable mauvais film
                    if (!originalTitle.isNullOrBlank() || score < 80) {
                        return -1600
                    }
                }
            }
        }

        return score
    }

    /**
     * Filtre et trie les sources d'un film ou épisode :
     * 1) Écarte les flux non sécurisés / P2P, en quarantaine HS, mauvais films/années/suites/samples et mauvais épisodes
     * 2) Adapte à l'écran (masque ou relègue en fin de liste 4K/HDR/Dolby Vision incompatibles, sans jamais vider la liste)
     * 3) Place les sources dans la langue audio préférée (VF ou VOSTFR) en premier !
     */
    fun filterAndSortStreamsForEpisode(
        streams: List<StremioStream>,
        targetSeason: Int?,
        targetEpisode: Int?,
        targetTitle: String? = null,
        seasonPeers: List<VideoEpisode> = emptyList(),
        preferredMode: PlaybackLanguageMode? = null,
        originalLanguage: String? = null,
        subtitles: List<StremioSubtitle> = emptyList(),
        screenCaps: ScreenCapabilities? = null,
        adaptToScreen: Boolean = true,
        hideIncompatibleQuality: Boolean = false,
        maxQualityPref: String = "auto",
        mediaTitle: String? = null,
        mediaType: String? = null,
        mediaYear: Int? = null,
        originalTitle: String? = null,
        seriesId: String? = null
    ): List<StremioStream> {
        if (streams.isEmpty()) return streams

        val savedSeriesProf = if (!seriesId.isNullOrBlank()) getWorkingSeriesStream(seriesId) else null
        // Étape 0 : écarte les flux HS / en échecs répétés (masqués tant qu'il existe au moins 1 flux sain/non masqué)
        val nonQuarantined = streams.filterNot { isStreamCurrentlyQuarantined(it.url, it) }.ifEmpty { streams }

        // Étape 1 : filtrage STRICT par contenu (titre/année/suite/sample) ET par épisode (séries)
        val annotatedAll = nonQuarantined.mapIndexed { idx, st ->
            val contentScore = scoreStreamContentMatch(st, mediaTitle, mediaType, mediaYear, originalTitle)
            val epScore = if (targetSeason != null && targetEpisode != null) {
                scoreStreamEpisodeMatch(st, targetSeason, targetEpisode, targetTitle, seasonPeers)
            } else 0
            val combined = if (contentScore <= -1500 || epScore <= -1500) {
                minOf(contentScore, epScore)
            } else {
                contentScore + epScore
            }
            Triple(st, idx, combined)
        }
        val hasVerified = annotatedAll.any { it.third >= 100 }
        val hasClean = annotatedAll.any { it.third >= 0 }
        val nonMismatch = annotatedAll.filter { it.third > -500 }
        val epFiltered: List<Pair<StremioStream, Int>> = when {
            hasVerified -> annotatedAll.filter { it.third > -300 }
            hasClean -> nonMismatch
            nonMismatch.isNotEmpty() -> nonMismatch
            else -> annotatedAll
        }.ifEmpty { annotatedAll }.map { it.first to it.third }

        // Étape 2 : filtrage adaptatif écran (4K / HDR / Dolby Vision / qualité max) avec filet de sécurité anti-liste vide
        val hasExtFr = subtitles.any { it.isFrench }
        val effectivePrefMode = if (isFrenchOriginalIso(originalLanguage)) PlaybackLanguageMode.VF else preferredMode
        val shouldFilter = (adaptToScreen && screenCaps != null) || (maxQualityPref != "auto" && maxQualityPref.toIntOrNull() != null)
        val analyzed = epFiltered.mapIndexed { idx, (st, epScore) ->
            val q = if (shouldFilter) analyzeStreamQuality(st, screenCaps, adaptToScreen, maxQualityPref)
            else StreamQualityAnalysis(0, false, false, null)
            val langMatch = effectivePrefMode?.let { streamMatchesPreferredLanguage(st, it, originalLanguage, hasExtFr) } ?: false
            Triple(st, idx, Triple(epScore, q, langMatch))
        }

        val compatible = analyzed.filter { it.third.second.incompatibleReason == null }
        val working = if (hideIncompatibleQuality && shouldFilter && compatible.isNotEmpty()) compatible else analyzed

        // Étape 3 : tri final (flux sains -> épisode exact -> compatibilité écran -> langue préférée -> CONTINUITÉ MÊME FLUX SÉRIE -> score)
        return working
            .sortedWith(
                compareBy<Triple<StremioStream, Int, Triple<Int, StreamQualityAnalysis, Boolean>>> {
                    getStreamFailureTier(it.first)
                }.thenByDescending {
                    when {
                        it.third.first >= 100 -> 2
                        it.third.first >= 0 -> 1
                        else -> 0
                    }
                }.thenByDescending {
                    if (it.third.second.incompatibleReason == null) 1 else 0
                }.thenByDescending {
                    if (it.third.third) 1 else 0
                }.thenByDescending {
                    val cs = scoreStreamContinuity(it.first, savedSeriesProf)
                    if (cs >= 220) cs else 0
                }.thenByDescending {
                    it.third.first
                }.thenBy {
                    it.second
                }
            )
            .map { it.first }
    }

    fun selectStreamForLanguage(
        streams: List<StremioStream>,
        subtitles: List<StremioSubtitle>,
        mode: PlaybackLanguageMode,
        originalLanguage: String? = null,
        seriesId: String? = null
    ): StreamLanguageSelection {
        val orig = originalLanguage?.trim()?.lowercase()?.takeIf { it.isNotBlank() }
        val voName = originalLanguageLabel(orig)
        if (streams.isEmpty()) {
            val msg = if (orig == "fr") {
                "Aucun flux VF n'a pu être trouvé pour ce contenu."
            } else {
                "Aucun flux VF ni VOSTFR (VO $voName sous-titrée français) n'a pu être trouvé pour ce contenu."
            }
            return StreamLanguageSelection(0, hasVf = false, hasVostfr = false, matchedRequested = false, unavailableMessage = msg)
        }

        val hasExtFrSubs = subtitles.any { it.isFrench }
        fun isMulti(b: String) = b.contains("multi") || b.contains("dual")
        fun isExplicitVostfr(b: String) =
            b.contains("vostfr") || b.contains("subfr") || b.contains("subfrench") || Regex("\\bstfr\\b").containsMatchIn(b)
        fun hasFrenchTag(b: String) =
            b.contains("truefrench") || b.contains("french") || b.contains("français") || b.contains("francais") || b.contains("🇫🇷") ||
                Regex("\\b(vff|vfq|vfi|vf2|vfb|vf|fre|fra|fr)\\b").containsMatchIn(b)
        fun isVfAudio(b: String): Boolean {
            if (isExplicitVostfr(b) && !isMulti(b) && !Regex("\\b(vff|vfq|vfi|truefrench|vf)\\b").containsMatchIn(b)) return false
            if (isMulti(b)) return true
            if (hasFrenchTag(b)) return true
            return orig == "fr" && !streamHasOtherForeignDubOnly(b, "fr")
        }
        fun isVfOnly(b: String): Boolean =
            isVfAudio(b) && !isMulti(b) && !isExplicitVostfr(b) && (orig != "fr") && !streamMatchesCountryTag(b, orig)
        fun isValidVostfr(b: String): Boolean {
            if (orig == "fr") return isVfAudio(b)
            if (streamHasOtherForeignDubOnly(b, orig)) return false
            if (orig == "ar") {
                // Pour les séries/films arabes (Ramadan, etc.), autoriser directement la VO Arabe même sans sous-titres FR externes !
                if (streamMatchesCountryTag(b, "ar") || isMulti(b) || isExplicitVostfr(b)) return true
                return !isVfOnly(b)
            }
            if (isExplicitVostfr(b)) return true
            if (isMulti(b)) return true
            if (hasExtFrSubs && !isVfOnly(b)) return true
            return false
        }

        val savedSeriesProf = if (!seriesId.isNullOrBlank()) getWorkingSeriesStream(seriesId) else null
        val scoredVf = streams.indices.mapNotNull { idx ->
            val st = streams[idx]
            val b = streamBlob(st)
            if (!isVfAudio(b)) return@mapNotNull null
            val contSc = scoreStreamContinuity(st, savedSeriesProf)
            var sc = -getStreamFailureTier(st) * 1500 + (if (contSc >= 220) contSc.coerceAtMost(720) else 0)
            if (b.contains("vff") || b.contains("truefrench")) sc += 45
            if (isMulti(b)) sc += 40
            if (hasFrenchTag(b)) sc += 25
            if (b.contains("vfq")) sc -= 5
            idx to sc
        }.sortedByDescending { it.second }

        val scoredVostfr = streams.indices.mapNotNull { idx ->
            val st = streams[idx]
            val b = streamBlob(st)
            if (!isValidVostfr(b)) return@mapNotNull null
            val contSc = scoreStreamContinuity(st, savedSeriesProf)
            var sc = -getStreamFailureTier(st) * 1500 + (if (contSc >= 220) contSc.coerceAtMost(720) else 0)
            if (orig != null && streamMatchesCountryTag(b, orig)) sc += 55
            if (isMulti(b)) sc += 45
            if (isExplicitVostfr(b)) sc += 40
            if (hasExtFrSubs && !isVfOnly(b)) sc += 20
            if (orig != null && orig != "en" && Regex("\\b(eng|english)\\b").containsMatchIn(b) && !isMulti(b) && !streamMatchesCountryTag(b, orig)) sc -= 35
            idx to sc
        }.sortedByDescending { it.second }

        val hasVf = scoredVf.isNotEmpty()
        val hasVostfr = scoredVostfr.isNotEmpty()
        if (!hasVf && !hasVostfr) {
            val msg = if (orig == "fr") {
                "Aucun flux en version française (VF) n'a pu être trouvé parmi les sources disponibles."
            } else {
                "Aucun flux VF ni VOSTFR (VO $voName sous-titrée français) n'a pu être trouvé parmi les sources disponibles."
            }
            return StreamLanguageSelection(0, hasVf = false, hasVostfr = false, matchedRequested = false, unavailableMessage = msg)
        }

        return when (mode) {
            PlaybackLanguageMode.VF -> {
                if (hasVf) StreamLanguageSelection(scoredVf.first().first, hasVf = true, hasVostfr = hasVostfr, matchedRequested = true, unavailableMessage = null)
                else StreamLanguageSelection(scoredVostfr.first().first, hasVf = false, hasVostfr = true, matchedRequested = false, unavailableMessage = null)
            }
            PlaybackLanguageMode.VOSTFR -> {
                if (hasVostfr) StreamLanguageSelection(scoredVostfr.first().first, hasVf = hasVf, hasVostfr = true, matchedRequested = true, unavailableMessage = null)
                else StreamLanguageSelection(scoredVf.first().first, hasVf = true, hasVostfr = false, matchedRequested = false, unavailableMessage = null)
            }
        }
    }

    fun pickNextCompatibleStreamIndex(
        streams: List<StremioStream>,
        excludedIndices: Set<Int>,
        mode: PlaybackLanguageMode,
        originalLanguage: String? = null,
        hasExternalFrenchSubs: Boolean = false,
        wantAudioDesc: Boolean = false
    ): Int? {
        if (streams.size <= 1) return null
        val remainingAll = streams.indices.filter { it !in excludedIndices }
        if (remainingAll.isEmpty()) return null
        val healthyRem = remainingAll.filter { getStreamFailureTier(streams[it]) == 0 }
        val nonHiddenRem = remainingAll.filter { getStreamFailureTier(streams[it]) < 2 }
        val remaining = when {
            healthyRem.isNotEmpty() -> healthyRem
            nonHiddenRem.isNotEmpty() -> nonHiddenRem
            else -> remainingAll
        }
        if (wantAudioDesc) {
            val adRe = Regex("(?i)(?:\\b(?:ad|audiodescription|audio[\\s._-]*description|descriptive|dvs|malvoyant)\\b|\\[\\s*ad\\s*\\])")
            val adHit = remaining.firstOrNull { idx ->
                val b = streamBlob(streams[idx])
                adRe.containsMatchIn(b)
            }
            if (adHit != null) return adHit
        }
        val mapped = remaining.map { streams[it] }
        val fakeSubs = if (hasExternalFrenchSubs) listOf(StremioSubtitle("ext_fr", "https://local", "fre")) else emptyList()
        val effectiveMode = if (wantAudioDesc) PlaybackLanguageMode.VF else mode
        val sel = selectStreamForLanguage(mapped, fakeSubs, effectiveMode, originalLanguage)
        if (sel.matchedRequested) return remaining.getOrNull(sel.streamIndex)
        return null
    }

    fun pickPreferredStreamIndex(
        streams: List<StremioStream>,
        mode: PlaybackLanguageMode,
        originalLanguage: String? = null,
        hasExternalFrenchSubs: Boolean = false,
        seriesId: String? = null
    ): Int {
        if (streams.size <= 1) return 0
        val fakeSubs = if (hasExternalFrenchSubs) listOf(StremioSubtitle("ext_fr", "https://local", "fre")) else emptyList()
        return selectStreamForLanguage(streams, fakeSubs, mode, originalLanguage, seriesId).streamIndex
    }

    fun findAlternativeStreamIndex(
        streams: List<StremioStream>,
        currentIdx: Int,
        mode: PlaybackLanguageMode,
        originalLanguage: String? = null,
        hasExternalFrenchSubs: Boolean = false
    ): Int? {
        if (streams.size <= 1) return null
        val others = streams.indices.filter { it != currentIdx }
        val mapped = others.map { streams[it] }
        val fakeSubs = if (hasExternalFrenchSubs) listOf(StremioSubtitle("ext_fr", "https://local", "fre")) else emptyList()
        val sel = selectStreamForLanguage(mapped, fakeSubs, mode, originalLanguage)
        if (!sel.matchedRequested) return null
        return others.getOrNull(sel.streamIndex)
    }

    private fun parseSubtitles(jsonText: String?): List<StremioSubtitle> {
        if (jsonText.isNullOrBlank()) return emptyList()
        return try {
            val arr = JSONObject(jsonText).optJSONArray("subtitles") ?: return emptyList()
            val out = mutableListOf<StremioSubtitle>()
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val url = o.optString("url").takeIf { it.startsWith("http") } ?: continue
                val lang = o.optString("lang", "und")
                out.add(StremioSubtitle(id = o.optString("id", "sub_$i"), url = url, lang = lang))
            }
            out
        } catch (_: Exception) { emptyList() }
    }

    // ==================== TRADUCTION FRANÇAISE AUTOMATIQUE (SYNOPSIS, ÉPISODES, BIOGRAPHIES) ====================

    private val frTranslationCache = java.util.concurrent.ConcurrentHashMap<String, String>()

    private val nonLatinScriptRegex = Regex("[\\u3040-\\u30FF\\u3400-\\u4DBF\\u4E00-\\u9FFF\\uAC00-\\uD7AF\\u0400-\\u04FF\\u0600-\\u06FF\\u0590-\\u05FF\\u0E00-\\u0E7F\\u0900-\\u097F\\u0370-\\u03FF]")

    fun hasNonLatinScript(text: String?): Boolean {
        val t = text?.trim() ?: return false
        return t.isNotEmpty() && nonLatinScriptRegex.containsMatchIn(t)
    }

    fun needsFrenchTranslation(text: String?): Boolean {
        val t = text?.trim() ?: return false
        if (t.length < 2) return false
        if (hasNonLatinScript(t)) return true
        if (t.length < 3) return false
        val low = " ${t.lowercase()} "
        val hasFrAccents = t.any { it in "éèêëàâäîïôöùûüçœÉÈÊËÀÂÄÎÏÔÖÙÛÜÇŒ" }
        val frWords = listOf(" le ", " la ", " les ", " des ", " une ", " dans ", " pour ", " avec ", " qui ", " est ", " sont ", " son ", " ses ", " mais ", " sur ", " aux ", " par ", " l'", " d'", " qu'", " n'", " c'", " au ", " du ")
        val enWords = listOf(" the ", " of ", " and ", " in ", " to ", " with ", " from ", " is ", " are ", " his ", " her ", " their ", " when ", " after ", " before ", " into ", " about ", " who ", " that ", " this ", " they ", " he ", " she ", " was ", " were ", " has ", " have ", " will ", " finds ", " must ", " life ", " world ", " death ", " battle ", " secret ", " episode ", " part ", " return ", " final ", " fight ", " attack ", " power ", " heaven ", " heavens ", " dark ", " night ", " day ", " king ", " war ", " appear", " android", " arrival", " awakens", " begins", " threat", " showdown", " warrior", " revenge", " shadow", " strike", " storm", " mystery", " legend", " destiny", " future", " enemy", " escape", " evil", " fear", " fury", " giant", " hero", " hidden", " journey", " killer", " monster", " planet", " prince", " queen", " rage", " rise", " soul", " spirit", " super", " sword", " terror", " trap", " truth", " ultimate", " victory", " wrath", "'s ")
        val frHits = frWords.count { low.contains(it) }
        val enHits = enWords.count { low.contains(it) }
        if (enHits >= 2 && frHits == 0 && !hasFrAccents) return true
        if (enHits >= 1 && frHits == 0 && !hasFrAccents && t.length <= 140) return true
        if (t.length <= 90 && !hasFrAccents && frHits == 0 && t.any { it in 'a'..'z' || it in 'A'..'Z' }) {
            val looksGeneric = Regex("^(Episode|Épisode|S\\d+E\\d+)\\s*\\d*$", RegexOption.IGNORE_CASE).matches(t)
            if (!looksGeneric) return true
        }
        return false
    }

    suspend fun translateToFrench(text: String): String {
        val clean = text.trim()
        if (clean.isEmpty()) return clean
        frTranslationCache[clean]?.let { return it }
        val q = URLEncoder.encode(clean.take(1400), "UTF-8")
        // 1) Google gtx (le plus fiable pour les titres d'épisodes courts et lots multi-lignes !)
        val gtxTxt = getString("https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=fr&dt=t&q=$q")
        val parsedGtx = parseGoogleTranslateGtx(gtxTxt ?: "")
        if (!parsedGtx.isNullOrBlank() && !parsedGtx.equals(clean, ignoreCase = true)) {
            frTranslationCache[clean] = parsedGtx
            return parsedGtx
        }
        // 1b) Si sl=auto a renvoyé le texte inchangé (ex. titre anglais court), forcer sl=en -> tl=fr
        if (needsFrenchTranslation(clean)) {
            val gtxEnTxt = getString("https://translate.googleapis.com/translate_a/single?client=gtx&sl=en&tl=fr&dt=t&q=$q")
            val parsedEn = parseGoogleTranslateGtx(gtxEnTxt ?: "")
            if (!parsedEn.isNullOrBlank() && !parsedEn.equals(clean, ignoreCase = true)) {
                frTranslationCache[clean] = parsedEn
                return parsedEn
            }
        }
        // 2) Secours Google dict-chrome-ex (excellent aussi pour romaniser japonais/coréen/chinois)
        val gTxt = getString("https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=auto&tl=fr&q=$q")
        if (!gTxt.isNullOrBlank()) {
            val parsed = parseGoogleTranslateT(gTxt)
            if (!parsed.isNullOrBlank() && !parsed.equals(clean, ignoreCase = true)) {
                frTranslationCache[clean] = parsed
                return parsed
            }
        }
        // 3) Secours MyMemory
        val mmTxt = getString("https://api.mymemory.translated.net/get?q=${URLEncoder.encode(clean.take(480), "UTF-8")}&langpair=en|fr")
        if (!mmTxt.isNullOrBlank()) {
            try {
                val tr = JSONObject(mmTxt).optJSONObject("responseData")?.optString("translatedText")?.trim()
                if (!tr.isNullOrBlank() && !tr.contains("MYMEMORY WARNING", true)) {
                    frTranslationCache[clean] = tr
                    return tr
                }
            } catch (_: Exception) {}
        }
        return parsedGtx ?: clean
    }

    private fun parseGoogleTranslateGtx(raw: String): String? {
        return try {
            val root = JSONArray(raw.trim())
            val sentences = root.optJSONArray(0) ?: return null
            val sb = StringBuilder()
            for (i in 0 until sentences.length()) {
                val part = sentences.optJSONArray(i)?.optString(0)
                if (!part.isNullOrEmpty()) sb.append(part)
            }
            sb.toString().trim().takeIf { it.isNotEmpty() }
        } catch (_: Exception) { null }
    }

    private fun parseGoogleTranslateT(raw: String): String? {
        return try {
            val trimmed = raw.trim()
            if (trimmed.startsWith("{")) {
                val obj = JSONObject(trimmed)
                val v = obj.optJSONArray("value")
                v?.optString(0)?.takeIf { it.isNotBlank() }
            } else if (trimmed.startsWith("[")) {
                val arr = JSONArray(trimmed)
                val first = arr.opt(0)
                when (first) {
                    is String -> first.takeIf { it.isNotBlank() }
                    is JSONArray -> first.optString(0).takeIf { it.isNotBlank() }
                    else -> null
                }
            } else null
        } catch (_: Exception) { null }
    }

    suspend fun translateEpisodesToFrench(episodes: List<VideoEpisode>): List<VideoEpisode> = coroutineScope {
        if (episodes.isEmpty()) return@coroutineScope episodes
        val titlesToTr = mutableMapOf<Int, String>()
        val overviewsToTr = mutableMapOf<Int, String>()
        episodes.forEachIndexed { idx, ep ->
            // CRITIQUE : Cinemeta et certains addons mettent le titre dans `ep.name` (avec `ep.title == null`) !
            val rawT = ep.title?.trim()?.takeIf { it.isNotEmpty() } ?: ep.name?.trim()?.takeIf { it.isNotEmpty() }
            if (!rawT.isNullOrBlank() && needsFrenchTranslation(rawT)) {
                titlesToTr[idx] = rawT
            }
            val rawO = ep.overview?.trim()
            if (!rawO.isNullOrBlank() && needsFrenchTranslation(rawO)) {
                overviewsToTr[idx] = rawO
            }
        }
        if (titlesToTr.isEmpty() && overviewsToTr.isEmpty()) return@coroutineScope episodes

        val trTitles = mutableMapOf<Int, String>()
        val trOverviews = mutableMapOf<Int, String>()

        // Traduction par lots de 10 titres en 1 seule requête HTTP (~150 ms par saison !)
        titlesToTr.entries.chunked(10).map { chunk ->
            async {
                val joined = chunk.joinToString("\n") { it.value.replace("\n", " ") }
                val translated = translateToFrench(joined)
                val parts = translated.split("\n").map { it.trim() }
                if (parts.size == chunk.size) {
                    chunk.forEachIndexed { i, entry ->
                        synchronized(trTitles) { trTitles[entry.key] = parts[i].ifBlank { entry.value } }
                    }
                } else {
                    chunk.forEach { entry ->
                        val single = translateToFrench(entry.value)
                        synchronized(trTitles) { trTitles[entry.key] = single }
                    }
                }
            }
        }.awaitAll()

        overviewsToTr.entries.take(24).chunked(4).map { chunk ->
            async {
                chunk.forEach { entry ->
                    val single = translateToFrench(entry.value)
                    synchronized(trOverviews) { trOverviews[entry.key] = single }
                }
            }
        }.awaitAll()

        episodes.mapIndexed { idx, ep ->
            val nt = trTitles[idx]
            val no = trOverviews[idx]
            if (nt != null || no != null) ep.copy(title = nt ?: ep.title, name = nt ?: ep.name, overview = no ?: ep.overview) else ep
        }
    }

    /**
     * Garantit que tous les noms de personnalités (acteurs, réalisateurs, doubleurs) sont en alphabet latin / français
     * (romanise automatiquement le japonais, coréen, chinois, cyrillique, arabe : ex. 上田芳裕 -> Yoshihiro Ueda)
     * et que leurs rôles / personnages sont bien traduits en français.
     */
    suspend fun localizeCastMembersToFrench(members: List<CastMember>): List<CastMember> = coroutineScope {
        if (members.isEmpty()) return@coroutineScope members
        val namesIdx = mutableListOf<Pair<Int, String>>()
        val charsIdx = mutableListOf<Pair<Int, String>>()
        members.forEachIndexed { idx, m ->
            if (hasNonLatinScript(m.name)) namesIdx.add(idx to m.name)
            val ch = m.character?.trim()
            if (!ch.isNullOrBlank() && (hasNonLatinScript(ch) || Regex("(?i)\\b(voice|narrator|himself|herself|young|various|additional|uncredited|mother|father|king|queen|doctor|soldier|guard)\\b").containsMatchIn(ch))) {
                charsIdx.add(idx to ch)
            }
        }
        val fixedNames = mutableMapOf<Int, String>()
        val fixedChars = mutableMapOf<Int, String>()

        if (namesIdx.isNotEmpty()) {
            namesIdx.chunked(12).map { chunk ->
                async {
                    val joined = chunk.joinToString("\n") { it.second }
                    val tr = translateToFrench(joined)
                    val parts = tr.split("\n").map { it.trim() }
                    if (parts.size == chunk.size) {
                        chunk.forEachIndexed { i, p ->
                            val v = parts[i].ifBlank { p.second }
                            synchronized(fixedNames) { fixedNames[p.first] = v }
                        }
                    } else {
                        chunk.forEach { p ->
                            val single = translateToFrench(p.second)
                            synchronized(fixedNames) { fixedNames[p.first] = single }
                        }
                    }
                }
            }.awaitAll()
        }
        if (charsIdx.isNotEmpty()) {
            charsIdx.chunked(12).map { chunk ->
                async {
                    val joined = chunk.joinToString("\n") { it.second }
                    val tr = translateToFrench(joined)
                    val parts = tr.split("\n").map { it.trim() }
                    if (parts.size == chunk.size) {
                        chunk.forEachIndexed { i, p ->
                            val v = parts[i].ifBlank { p.second }
                            synchronized(fixedChars) { fixedChars[p.first] = v }
                        }
                    } else {
                        chunk.forEach { p ->
                            val single = translateToFrench(p.second)
                            synchronized(fixedChars) { fixedChars[p.first] = single }
                        }
                    }
                }
            }.awaitAll()
        }
        members.mapIndexed { idx, m ->
            val nn = fixedNames[idx] ?: m.name
            val nc = fixedChars[idx] ?: m.character
            val nr = translateJobToFrench(m.roleFr)
            m.copy(name = nn, character = nc, roleFr = nr)
        }
    }

    // ==================== CASTING, ÉQUIPE & PAGE PERSONNALITÉ / FILMOGRAPHIE FR ====================

    fun translateJobToFrench(job: String?): String {
        val j = job?.trim()?.lowercase() ?: return "Acteur"
        return when {
            (j.contains("director") || j.contains("directing") || j.contains("réalisat") || j.contains("realisat")) && !j.contains("art") -> "Réalisateur"
            j.contains("creator") || j.contains("showrunner") -> "Créateur"
            j.contains("writer") || j.contains("writing") || j.contains("screenplay") || j.contains("story") -> "Scénariste"
            j.contains("voice") || j.contains("seiy") || j.contains("doubl") -> "Doubleur / Voix"
            j.contains("producer") || j.contains("production") -> "Producteur"
            j.contains("composer") || j.contains("music") || j.contains("sound") -> "Compositeur / Son"
            j.contains("editing") || j.contains("editor") -> "Monteur"
            j.contains("camera") || j.contains("cinematograph") -> "Directeur photo"
            j.contains("actress") -> "Actrice"
            j.contains("acting") || j.contains("actor") || j.contains("cast") -> "Acteur"
            else -> job.trim()
        }
    }

    suspend fun fetchCredits(item: MetaPreview, apiKey: String?, canonicalId: String? = null): List<CastMember> = coroutineScope {
        val isMovie = item.type == "movie"
        val endpoint = if (isMovie) "movie" else "tv"
        val targetId = canonicalId?.takeIf { it.startsWith("tt") || it.startsWith("tmdb:") } ?: item.id
        val out = mutableListOf<CastMember>()
        val seenNames = HashSet<String>()

        fun addMember(m: CastMember) {
            val k = m.name.trim().lowercase()
            if (k.isBlank() || !seenNames.add(k)) return
            out.add(m)
        }

        // 1) TMDB API directe (si clé profil configurée) : acteurs, doubleurs, réalisateurs, créateurs, scénaristes
        val key = apiKey?.trim()
        if (!key.isNullOrEmpty()) {
            var tmdbId: Int? = if (targetId.startsWith("tmdb:", true)) targetId.drop(5).substringBefore(":").toIntOrNull() else null
            if (tmdbId == null && targetId.startsWith("tt")) {
                val findTxt = getString("https://api.themoviedb.org/3/find/$targetId?api_key=$key&external_source=imdb_id&language=fr-FR")
                if (findTxt != null) {
                    val fObj = JSONObject(findTxt)
                    tmdbId = fObj.optJSONArray(if (isMovie) "movie_results" else "tv_results")?.optJSONObject(0)?.optInt("id")?.takeIf { it > 0 }
                }
            }
            if (tmdbId != null) {
                val cUrl = if (isMovie) {
                    "https://api.themoviedb.org/3/movie/$tmdbId/credits?api_key=$key&language=fr-FR"
                } else {
                    "https://api.themoviedb.org/3/tv/$tmdbId/aggregate_credits?api_key=$key&language=fr-FR"
                }
                val cTxt = getString(cUrl)
                if (!cTxt.isNullOrBlank()) {
                    try {
                        val obj = JSONObject(cTxt)
                        val crew = obj.optJSONArray("crew")
                        if (crew != null) {
                            for (i in 0 until crew.length()) {
                                val c = crew.optJSONObject(i) ?: continue
                                val rawJob = c.optString("job").ifBlank {
                                    c.optJSONArray("jobs")?.optJSONObject(0)?.optString("job") ?: ""
                                }
                                if (rawJob.equals("Director", true) || rawJob.equals("Creator", true) || rawJob.equals("Screenplay", true) || rawJob.equals("Writer", true)) {
                                    val nm = c.optString("name").trim()
                                    val pid = c.optInt("id", 0).takeIf { it > 0 }
                                    val photo = c.optString("profile_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w300$it" }
                                    addMember(CastMember(id = "tmdb_${pid ?: nm}", name = nm, roleFr = translateJobToFrench(rawJob), photoUrl = photo, tmdbPersonId = pid))
                                }
                                if (out.size >= 5) break
                            }
                        }
                        val cast = obj.optJSONArray("cast")
                        if (cast != null) {
                            for (i in 0 until minOf(cast.length(), 22)) {
                                val c = cast.optJSONObject(i) ?: continue
                                val nm = c.optString("name").trim()
                                val pid = c.optInt("id", 0).takeIf { it > 0 }
                                val charName = c.optString("character").ifBlank {
                                    c.optJSONArray("roles")?.optJSONObject(0)?.optString("character") ?: ""
                                }.trim().takeIf { it.isNotBlank() }
                                val photo = c.optString("profile_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w300$it" }
                                val isVoice = charName?.contains("voice", true) == true || item.genres.any { it.contains("Anim", true) }
                                val role = if (isVoice) "Doubleur / Voix" else "Acteur"
                                addMember(CastMember(id = "tmdb_${pid ?: nm}", name = nm, roleFr = role, character = charName?.replace(Regex("\\s*\\(voice\\)", RegexOption.IGNORE_CASE), "")?.trim(), photoUrl = photo, tmdbPersonId = pid))
                            }
                        }
                    } catch (_: Exception) {}
                }
            }
        }

        // 2) Source gratuite TMDB FR publique (tmdb.elfhosted.com) : app_extras.cast (avec photos HD!) + director + writer
        if (out.isEmpty() && (targetId.startsWith("tt") || targetId.startsWith("tmdb:"))) {
            val encId = URLEncoder.encode(targetId, "UTF-8").replace("+", "%20")
            val txt = getString("$PUBLIC_TMDB_FR_BASE/meta/${item.type}/$encId.json")
            if (!txt.isNullOrBlank()) {
                try {
                    val m = JSONObject(txt).optJSONObject("meta")
                    val dirs = m?.optJSONArray("director")
                    if (dirs != null) {
                        for (i in 0 until minOf(dirs.length(), 3)) {
                            val nm = dirs.optString(i).trim()
                            if (nm.isNotBlank()) addMember(CastMember(id = "dir_$nm", name = nm, roleFr = "Réalisateur"))
                        }
                    }
                    val writers = m?.optJSONArray("writer")
                    if (writers != null) {
                        for (i in 0 until minOf(writers.length(), 2)) {
                            val nm = writers.optString(i).trim()
                            if (nm.isNotBlank()) addMember(CastMember(id = "wr_$nm", name = nm, roleFr = "Scénariste"))
                        }
                    }
                    val extrasCast = m?.optJSONObject("app_extras")?.optJSONArray("cast")
                    val isAnim = item.genres.any { it.contains("Anim", true) }
                    if (extrasCast != null) {
                        for (i in 0 until minOf(extrasCast.length(), 20)) {
                            val c = extrasCast.optJSONObject(i) ?: continue
                            val nm = c.optString("name").trim()
                            val ch = c.optString("character").trim().takeIf { it.isNotBlank() }
                            val photo = c.optString("photo").takeIf { it.startsWith("http") }
                            val isVoice = isAnim || ch?.contains("voice", true) == true
                            addMember(CastMember(id = "cast_$nm", name = nm, roleFr = if (isVoice) "Doubleur / Voix" else "Acteur", character = ch?.replace(Regex("\\s*\\(voice\\)", RegexOption.IGNORE_CASE), "")?.trim(), photoUrl = photo))
                        }
                    }
                } catch (_: Exception) {}
            }
        }

        // 3) Secours TVMaze (séries/animés) + Cinemeta
        if (out.isEmpty() && !isMovie && targetId.startsWith("tt")) {
            val tvLookup = getString("https://api.tvmaze.com/lookup/shows?imdb=$targetId")
            val showId = try { tvLookup?.let { JSONObject(it).optInt("id", 0) } ?: 0 } catch (_: Exception) { 0 }
            if (showId > 0) {
                val cTxt = getString("https://api.tvmaze.com/shows/$showId/cast")
                if (!cTxt.isNullOrBlank()) {
                    try {
                        val arr = JSONArray(cTxt)
                        val isAnim = item.genres.any { it.contains("Anim", true) }
                        for (i in 0 until minOf(arr.length(), 18)) {
                            val o = arr.optJSONObject(i) ?: continue
                            val p = o.optJSONObject("person") ?: continue
                            val nm = p.optString("name").trim()
                            val ch = o.optJSONObject("character")?.optString("name")?.trim()?.takeIf { it.isNotBlank() }
                            val photo = p.optJSONObject("image")?.optString("medium")?.takeIf { it.startsWith("http") }
                            addMember(CastMember(id = "tvm_$nm", name = nm, roleFr = if (isAnim) "Doubleur / Voix" else "Acteur", character = ch, photoUrl = photo))
                        }
                    } catch (_: Exception) {}
                }
            }
        }
        if (out.isEmpty() && targetId.startsWith("tt")) {
            val cmTxt = getString("https://v3-cinemeta.strem.io/meta/${item.type}/$targetId.json")
            if (!cmTxt.isNullOrBlank()) {
                try {
                    val m = JSONObject(cmTxt).optJSONObject("meta")
                    m?.optJSONArray("director")?.let { arr ->
                        for (i in 0 until minOf(arr.length(), 3)) {
                            val nm = arr.optString(i).trim()
                            if (nm.isNotBlank()) addMember(CastMember(id = "cm_d_$nm", name = nm, roleFr = "Réalisateur"))
                        }
                    }
                    m?.optJSONArray("cast")?.let { arr ->
                        for (i in 0 until minOf(arr.length(), 14)) {
                            val nm = arr.optString(i).trim()
                            if (nm.isNotBlank()) addMember(CastMember(id = "cm_c_$nm", name = nm, roleFr = "Acteur"))
                        }
                    }
                } catch (_: Exception) {}
            }
        }
        localizeCastMembersToFrench(out)
    }

    suspend fun searchPeople(query: String, apiKey: String?): List<CastMember> = coroutineScope {
        val clean = query.trim()
        if (clean.length < 2) return@coroutineScope emptyList()
        val out = mutableListOf<CastMember>()
        val seen = HashSet<String>()
        val enc = URLEncoder.encode(clean, "UTF-8")

        // 1) TMDB Person Search si clé disponible
        val key = apiKey?.trim()
        if (!key.isNullOrEmpty()) {
            val txt = getString("https://api.themoviedb.org/3/search/person?api_key=$key&language=fr-FR&query=$enc&include_adult=false")
            if (!txt.isNullOrBlank()) {
                try {
                    val arr = JSONObject(txt).optJSONArray("results")
                    if (arr != null) {
                        for (i in 0 until minOf(arr.length(), 10)) {
                            val o = arr.optJSONObject(i) ?: continue
                            val nm = o.optString("name").trim()
                            val pid = o.optInt("id", 0).takeIf { it > 0 }
                            val dept = translateJobToFrench(o.optString("known_for_department"))
                            val photo = o.optString("profile_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w300$it" }
                            if (nm.isNotBlank() && seen.add(nm.lowercase())) {
                                out.add(CastMember(id = "tmdb_p_${pid ?: nm}", name = nm, roleFr = dept, photoUrl = photo, tmdbPersonId = pid))
                            }
                        }
                    }
                } catch (_: Exception) {}
            }
        }

        // 2) Wikipedia FR (zéro clé requise — couvre acteurs, réalisateurs, doubleurs VF et seiyū !)
        if (out.isEmpty()) {
            val wUrl = "https://fr.wikipedia.org/w/api.php?action=query&generator=search&gsrsearch=$enc&gsrlimit=8&prop=pageimages|pageprops|description&ppprop=wikibase_item&piprop=thumbnail&pithumbsize=300&format=json"
            val wTxt = getString(wUrl)
            if (!wTxt.isNullOrBlank()) {
                try {
                    val pages = JSONObject(wTxt).optJSONObject("query")?.optJSONObject("pages")
                    if (pages != null) {
                        val list = mutableListOf<Pair<Int, JSONObject>>()
                        val keys = pages.keys()
                        while (keys.hasNext()) {
                            val pObj = pages.optJSONObject(keys.next()) ?: continue
                            list.add(pObj.optInt("index", 99) to pObj)
                        }
                        list.sortBy { it.first }
                        val cinemaKw = listOf("acteur", "actrice", "comédien", "comédienne", "réalisateur", "réalisatrice", "cinéaste", "doubleur", "doubleuse", "doublage", "seiyū", "seiyu", "scénariste", "producteur", "productrice", "animateur", "humoriste", "voix")
                        for ((_, pObj) in list) {
                            val title = pObj.optString("title").trim()
                            val desc = pObj.optString("description").trim()
                            val lowDesc = desc.lowercase()
                            if (cinemaKw.none { lowDesc.contains(it) }) continue
                            val qid = pObj.optJSONObject("pageprops")?.optString("wikibase_item")?.takeIf { it.startsWith("Q") }
                            val photo = pObj.optJSONObject("thumbnail")?.optString("source")?.takeIf { it.startsWith("http") }
                            if (title.isNotBlank() && seen.add(title.lowercase())) {
                                out.add(
                                    CastMember(
                                        id = "wd_${qid ?: title}",
                                        name = title,
                                        roleFr = desc.replaceFirstChar { it.uppercase() }.ifBlank { "Personnalité" },
                                        photoUrl = photo,
                                        wikidataId = qid
                                    )
                                )
                            }
                            if (out.size >= 8) break
                        }
                    }
                } catch (_: Exception) {}
            }
        }
        localizeCastMembersToFrench(out)
    }

    private val directorMovieMetaCache = ConcurrentHashMap<Int, Triple<Int, Int?, String?>>() // runtime, collectionId, collectionName

    private fun alphaNormKey(s: String): String =
        java.text.Normalizer.normalize(s, java.text.Normalizer.Form.NFD)
            .replace(Regex("[\\p{InCombiningDiacriticalMarks}]"), "")
            .lowercase()
            .trim()

    private fun alphaLetter(sk: String): String =
        sk.firstOrNull { it in 'a'..'z' }?.uppercaseChar()?.toString() ?: "#"

    suspend fun searchRemoteDirectors(query: String, apiKey: String?): List<AlphanemaDirectorEntry> = coroutineScope {
        val q = query.trim()
        if (q.length < 2) return@coroutineScope emptyList()
        val enc = URLEncoder.encode(q, "UTF-8")
        val out = mutableListOf<AlphanemaDirectorEntry>()
        val seen = HashSet<String>()
        val key = apiKey?.trim()
        if (!key.isNullOrEmpty()) {
            try {
                val txt = getString("https://api.themoviedb.org/3/search/person?api_key=$key&language=fr-FR&query=$enc&page=1")
                val arr = txt?.let { JSONObject(it).optJSONArray("results") }
                if (arr != null) {
                    for (i in 0 until arr.length()) {
                        val p = arr.optJSONObject(i) ?: continue
                        val nm = p.optString("name").trim()
                        val dept = p.optString("known_for_department").trim()
                        val pid = p.optInt("id", 0)
                        if (nm.isBlank() || pid <= 0) continue
                        if (!dept.equals("Directing", ignoreCase = true) && !dept.equals("Writing", ignoreCase = true) && !dept.equals("Creator", ignoreCase = true)) continue
                        val sk = alphaNormKey(nm)
                        if (seen.add(sk)) {
                            out.add(AlphanemaDirectorEntry(name = nm, tmdbId = pid, wikidataId = "", sortKey = sk, letter = alphaLetter(sk)))
                        }
                    }
                }
            } catch (_: Exception) {}
        }
        try {
            val wdTxt = getString("https://www.wikidata.org/w/api.php?action=wbsearchentities&search=$enc&language=fr&uselang=fr&type=item&limit=12&format=json")
            val sr = wdTxt?.let { JSONObject(it).optJSONArray("search") }
            val candidates = mutableListOf<Pair<String, String>>()
            if (sr != null) {
                for (i in 0 until sr.length()) {
                    val item = sr.optJSONObject(i) ?: continue
                    val qid = item.optString("id").trim()
                    val label = item.optString("label").trim()
                    if (qid.startsWith("Q") && label.isNotBlank()) candidates.add(qid to label)
                }
            }
            if (candidates.isNotEmpty()) {
                val ids = candidates.joinToString("|") { it.first }
                val entTxt = getString("https://www.wikidata.org/w/api.php?action=wbgetentities&ids=$ids&props=claims&format=json")
                val ents = entTxt?.let { JSONObject(it).optJSONObject("entities") }
                if (ents != null) {
                    for ((qid, label) in candidates) {
                        val claims = ents.optJSONObject(qid)?.optJSONObject("claims") ?: continue
                        val p31 = claims.optJSONArray("P31")
                        var isHuman = false
                        if (p31 != null) {
                            for (j in 0 until p31.length()) {
                                val v = p31.optJSONObject(j)?.optJSONObject("mainsnak")?.optJSONObject("datavalue")?.optJSONObject("value")?.optString("id")
                                if (v == "Q5") { isHuman = true; break }
                            }
                        }
                        if (!isHuman) continue
                        val p106 = claims.optJSONArray("P106")
                        var isDir = false
                        if (p106 != null) {
                            for (j in 0 until p106.length()) {
                                val v = p106.optJSONObject(j)?.optJSONObject("mainsnak")?.optJSONObject("datavalue")?.optJSONObject("value")?.optString("id")
                                if (v == "Q2526255" || v == "Q3455803" || v == "Q2059704" || v == "Q19595175") { isDir = true; break }
                            }
                        }
                        if (!isDir) continue
                        val tmdbStr = claims.optJSONArray("P4985")?.optJSONObject(0)?.optJSONObject("mainsnak")?.optJSONObject("datavalue")?.optString("value")
                        val tmdbInt = tmdbStr?.toIntOrNull() ?: 0
                        val sk = alphaNormKey(label)
                        if (seen.add(sk)) {
                            out.add(AlphanemaDirectorEntry(name = label, tmdbId = tmdbInt, wikidataId = qid, sortKey = sk, letter = alphaLetter(sk)))
                        }
                    }
                }
            }
        } catch (_: Exception) {}
        out.sortedBy { it.sortKey }
    }

    suspend fun fetchPersonDetail(person: CastMember, apiKey: String?): PersonProfile = coroutineScope {
        val key = apiKey?.trim()
        var name = person.name
        var photo = person.photoUrl
        var professionFr: String? = person.roleFr
        var birthInfoFr: String? = null
        var bioFr: String? = null
        val credits = mutableListOf<PersonCredit>()
        val seenIds = HashSet<String>()
        var isDirectorProfile = person.isDirectorMode ||
            person.roleFr.contains("réalisat", ignoreCase = true) ||
            person.roleFr.contains("direct", ignoreCase = true)

        val features = mutableListOf<PersonCredit>()
        val mediumFilms = mutableListOf<PersonCredit>()
        val shortFilms = mutableListOf<PersonCredit>()
        val dirSeries = mutableListOf<PersonCredit>()
        val sagaSuggestions = mutableListOf<DirectorSagaSuggestion>()

        fun isStrictDirectorJob(job: String?): Boolean {
            val l = (job ?: "").trim().lowercase()
            return l == "director" || l == "co-director" || l == "series director" || l == "episode director" || l == "réalisateur" || l == "réalisatrice"
        }

        fun sortByYearDesc(list: List<PersonCredit>): List<PersonCredit> =
            list.sortedWith(compareByDescending<PersonCredit> { it.year?.toIntOrNull() ?: 0 }.thenBy { it.preview.name.lowercase() })

        fun directorNamesMatch(a: String, b: String): Boolean {
            val fa = alphaNormKey(a)
            val fb = alphaNormKey(b)
            if (fa.isBlank() || fb.isBlank()) return true
            if (fa == fb || fa.contains(fb) || fb.contains(fa)) return true
            val ta = fa.split(Regex("[\\s\\-'.]+")).filter { it.length >= 2 }
            val tb = fb.split(Regex("[\\s\\-'.]+")).filter { it.length >= 2 }
            if (ta.isEmpty() || tb.isEmpty()) return true
            return ta.any { tb.contains(it) } || fb.contains(ta.last())
        }

        fun isGenuineSagaLabel(lbl: String?): Boolean {
            val s = alphaNormKey(lbl ?: "")
            if (s.isBlank() || Regex("^q\\d+$").matches(s)) return false
            if (Regex("\\b(meilleurs? films?|best films?|top \\d+|100 |liste des|palmares|selection officielle|festival|cannes|oscar|cesar|bbc|sight & sound|national film registry)\\b").containsMatchIn(s)) return false
            return true
        }

        suspend fun resolveTmdbPidByName(apiKeyVal: String): Int? {
            val enc = URLEncoder.encode(person.name, "UTF-8")
            val sTxt = getString("https://api.themoviedb.org/3/search/person?api_key=$apiKeyVal&language=fr-FR&query=$enc")
            return try {
                val arr = sTxt?.let { JSONObject(it).optJSONArray("results") }
                var chosen: Int? = null
                if (arr != null) {
                    if (isDirectorProfile) {
                        for (i in 0 until arr.length()) {
                            val p = arr.optJSONObject(i) ?: continue
                            if (p.optString("known_for_department").equals("Directing", ignoreCase = true) && directorNamesMatch(person.name, p.optString("name"))) {
                                chosen = p.optInt("id", 0).takeIf { it > 0 }
                                break
                            }
                        }
                        if (chosen == null) {
                            for (i in 0 until arr.length()) {
                                val p = arr.optJSONObject(i) ?: continue
                                if (p.optString("known_for_department").equals("Directing", ignoreCase = true)) {
                                    chosen = p.optInt("id", 0).takeIf { it > 0 }
                                    break
                                }
                            }
                        }
                    }
                    if (chosen == null) chosen = arr.optJSONObject(0)?.optInt("id", 0)?.takeIf { it > 0 }
                }
                chosen
            } catch (_: Exception) { null }
        }

        // 1) TMDB Person + combined_credits si clé profil présente
        if (!key.isNullOrEmpty()) {
            var pid = person.tmdbPersonId ?: resolveTmdbPidByName(key)
            if (pid != null) {
                var dTxt = getString("https://api.themoviedb.org/3/person/$pid?api_key=$key&language=fr-FR&append_to_response=combined_credits")
                if (!dTxt.isNullOrBlank()) {
                    val chkName = runCatching { JSONObject(dTxt).optString("name") }.getOrNull()
                    if (!chkName.isNullOrBlank() && !directorNamesMatch(person.name, chkName)) {
                        val fixedPid = resolveTmdbPidByName(key)
                        if (fixedPid != null && fixedPid != pid) {
                            pid = fixedPid
                            dTxt = getString("https://api.themoviedb.org/3/person/$pid?api_key=$key&language=fr-FR&append_to_response=combined_credits")
                        }
                    }
                }
                if (!dTxt.isNullOrBlank()) {
                    try {
                        val d = JSONObject(dTxt)
                        d.optString("name").takeIf { it.isNotBlank() }?.let { name = it }
                        d.optString("profile_path").takeIf { it.isNotBlank() }?.let { photo = "https://image.tmdb.org/t/p/w300$it" }
                        val dept = d.optString("known_for_department").trim()
                        if (dept.equals("Directing", ignoreCase = true)) isDirectorProfile = true
                        dept.takeIf { it.isNotBlank() }?.let { professionFr = translateJobToFrench(it) }
                        val bday = formatFrenchDate(d.optString("birthday"))
                        val dday = formatFrenchDate(d.optString("deathday"))
                        val place = d.optString("place_of_birth").trim().takeIf { it.isNotBlank() }
                        birthInfoFr = listOfNotNull(
                            bday?.let { "Né(e) le $it" },
                            dday?.let { "Décédé(e) le $it" },
                            place
                        ).joinToString(" • ").takeIf { it.isNotBlank() }
                        val rawBio = d.optString("biography").trim()
                        if (rawBio.isNotBlank()) bioFr = rawBio

                        val comb = d.optJSONObject("combined_credits")
                        val crewArr = comb?.optJSONArray("crew")
                        val castArr = comb?.optJSONArray("cast")

                        // Si profil réalisateur : filmographie 100 % méticuleuse (uniquement réalisations, zéro pollution "Self" / caméo)
                        if (isDirectorProfile && crewArr != null) {
                            val dirMoviesRaw = mutableListOf<Triple<Int, JSONObject, PersonCredit>>()
                            val dirSeriesRaw = mutableListOf<PersonCredit>()
                            val seenDirKeys = HashSet<String>()
                            for (i in 0 until crewArr.length()) {
                                val c = crewArr.optJSONObject(i) ?: continue
                                if (!isStrictDirectorJob(c.optString("job"))) continue
                                val mt = c.optString("media_type")
                                if (mt != "movie" && mt != "tv") continue
                                val cid = c.optInt("id", 0)
                                if (cid <= 0) continue
                                val pType = if (mt == "movie") "movie" else "series"
                                val k = "$pType:tmdb:$cid"
                                if (!seenDirKeys.add(k)) continue
                                val title = c.optString(if (mt == "movie") "title" else "name").trim()
                                if (title.isBlank()) continue
                                val poster = c.optString("poster_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w500$it" }
                                val bg = c.optString("backdrop_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w1280$it" }
                                val relRaw = c.optString(if (mt == "movie") "release_date" else "first_air_date").trim()
                                val yr = relRaw.take(4).takeIf { it.length == 4 }
                                val vote = c.optDouble("vote_average", 0.0)
                                val credit = PersonCredit(
                                    preview = MetaPreview(
                                        id = "tmdb:$cid",
                                        type = pType,
                                        name = title,
                                        poster = poster,
                                        background = bg,
                                        releaseInfo = formatFrenchDate(relRaw) ?: yr,
                                        imdbRating = if (vote > 0) "%.1f".format(vote) else null
                                    ),
                                    roleFr = "Réalisateur",
                                    year = yr
                                )
                                if (mt == "movie") dirMoviesRaw.add(Triple(cid, c, credit))
                                else dirSeriesRaw.add(credit)
                            }

                            if (dirMoviesRaw.isNotEmpty() || dirSeriesRaw.isNotEmpty()) {
                                // Enrichissement parallèle des durées réelles (Long / Moyen / Court-métrage) + sagas/franchises (belongs_to_collection)
                                val metaMap = HashMap<Int, Triple<Int, Int?, String?>>()
                                val toFetch = dirMoviesRaw.map { it.first }.filter { !directorMovieMetaCache.containsKey(it) }.take(75)
                                for (chunk in toFetch.chunked(8)) {
                                    chunk.map { mid ->
                                        async(Dispatchers.IO) {
                                            val mTxt = getString("https://api.themoviedb.org/3/movie/$mid?api_key=$key&language=fr-FR")
                                            if (!mTxt.isNullOrBlank()) {
                                                try {
                                                    val mo = JSONObject(mTxt)
                                                    val rt = mo.optInt("runtime", 0)
                                                    val col = mo.optJSONObject("belongs_to_collection")
                                                    val colId = col?.optInt("id", 0)?.takeIf { it > 0 }
                                                    val colName = col?.optString("name")?.trim()?.takeIf { it.isNotBlank() }
                                                    directorMovieMetaCache[mid] = Triple(rt, colId, colName)
                                                } catch (_: Exception) {}
                                            }
                                        }
                                    }.awaitAll()
                                }
                                dirMoviesRaw.forEach { (mid, _, _) -> directorMovieMetaCache[mid]?.let { metaMap[mid] = it } }

                                val directedTmdbMovieIds = dirMoviesRaw.map { it.first }.toSet()
                                val collectionRefs = LinkedHashMap<Int, Pair<String, String>>() // colId -> (colName, sourceTitle)

                                for ((mid, rawObj, baseCredit) in dirMoviesRaw) {
                                    val info = metaMap[mid]
                                    val rt = info?.first ?: 0
                                    if (info?.second != null && !info.third.isNullOrBlank()) {
                                        collectionRefs.putIfAbsent(info.second!!, info.third!! to baseCredit.preview.name)
                                    }
                                    val gIds = rawObj.optJSONArray("genre_ids")
                                    var isDocOrTv = false
                                    if (gIds != null) {
                                        for (gi in 0 until gIds.length()) {
                                            if (gIds.optInt(gi) == 10770) isDocOrTv = true
                                        }
                                    }
                                    val enriched = baseCredit.copy(
                                        runtimeMinutes = rt,
                                        roleFr = if (rt > 0) "Réalisateur • ${rt} min" else "Réalisateur"
                                    )
                                    when {
                                        rt in 1..29 -> shortFilms.add(enriched)
                                        rt in 30..59 -> mediumFilms.add(enriched)
                                        rt >= 60 -> features.add(enriched)
                                        isDocOrTv -> features.add(enriched)
                                        else -> {
                                            val titleLow = baseCredit.preview.name.lowercase()
                                            if (titleLow.contains("short") || titleLow.contains("court")) shortFilms.add(enriched)
                                            else features.add(enriched)
                                        }
                                    }
                                }
                                dirSeries.addAll(sortByYearDesc(dirSeriesRaw))

                                // Récupère les sagas / franchises associées (ex : Alien³ -> toute la saga Alien !)
                                if (collectionRefs.isNotEmpty()) {
                                    val fetchedCols = collectionRefs.entries.take(6).map { (colId, pair) ->
                                        async(Dispatchers.IO) {
                                            val cTxt = getString("https://api.themoviedb.org/3/collection/$colId?api_key=$key&language=fr-FR")
                                            if (cTxt.isNullOrBlank()) return@async null
                                            try {
                                                val co = JSONObject(cTxt)
                                                val parts = co.optJSONArray("parts") ?: return@async null
                                                val colItems = mutableListOf<Pair<Int, MetaPreview>>()
                                                for (pi in 0 until parts.length()) {
                                                    val po = parts.optJSONObject(pi) ?: continue
                                                    val pmId = po.optInt("id", 0)
                                                    if (pmId <= 0 || directedTmdbMovieIds.contains(pmId)) continue
                                                    val pTitle = po.optString("title").trim()
                                                    if (pTitle.isBlank()) continue
                                                    val pPoster = po.optString("poster_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w500$it" }
                                                    val pBg = po.optString("backdrop_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w1280$it" }
                                                    val pRel = po.optString("release_date").trim()
                                                    val pYr = pRel.take(4).takeIf { it.length == 4 }
                                                    val pVote = po.optDouble("vote_average", 0.0)
                                                    colItems.add(
                                                        (pYr?.toIntOrNull() ?: 9999) to MetaPreview(
                                                            id = "tmdb:$pmId",
                                                            type = "movie",
                                                            name = pTitle,
                                                            poster = pPoster,
                                                            background = pBg,
                                                            releaseInfo = formatFrenchDate(pRel) ?: pYr,
                                                            imdbRating = if (pVote > 0) "%.1f".format(pVote) else null
                                                        )
                                                    )
                                                }
                                                if (colItems.isNotEmpty()) {
                                                    DirectorSagaSuggestion(
                                                        sagaName = co.optString("name").trim().ifBlank { pair.first },
                                                        viaTitle = pair.second,
                                                        items = colItems.sortedBy { it.first }.map { it.second }
                                                    )
                                                } else null
                                            } catch (_: Exception) { null }
                                        }
                                    }.awaitAll().filterNotNull()
                                    sagaSuggestions.addAll(fetchedCols)
                                }

                                val sortedF = sortByYearDesc(features)
                                val sortedM = sortByYearDesc(mediumFilms)
                                val sortedS = sortByYearDesc(shortFilms)
                                features.clear(); features.addAll(sortedF)
                                mediumFilms.clear(); mediumFilms.addAll(sortedM)
                                shortFilms.clear(); shortFilms.addAll(sortedS)
                                credits.addAll(features)
                                credits.addAll(mediumFilms)
                                credits.addAll(shortFilms)
                                credits.addAll(dirSeries)
                                credits.forEach { seenIds.add("${it.preview.type}:${it.preview.id}") }
                            }
                        }

                        // Profil non-réalisateur (ou réalisateur sans crédits crew TMDB) : collecte complète (plafond 180, crew prioritaire si réalisateur)
                        if (credits.isEmpty()) {
                            val rawList = mutableListOf<Pair<Double, PersonCredit>>()
                            fun collect(arr: JSONArray?, isCrew: Boolean) {
                                if (arr == null) return
                                for (i in 0 until arr.length()) {
                                    val c = arr.optJSONObject(i) ?: continue
                                    val mt = c.optString("media_type")
                                    if (mt != "movie" && mt != "tv") continue
                                    val cid = c.optInt("id", 0)
                                    if (cid <= 0) continue
                                    val pType = if (mt == "movie") "movie" else "series"
                                    val keyStr = "$pType:tmdb:$cid"
                                    if (!seenIds.add(keyStr)) continue
                                    val title = c.optString(if (mt == "movie") "title" else "name").trim()
                                    if (title.isBlank()) continue
                                    val poster = c.optString("poster_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w500$it" }
                                    val bg = c.optString("backdrop_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w1280$it" }
                                    val relRaw = c.optString(if (mt == "movie") "release_date" else "first_air_date").trim()
                                    val yr = relRaw.take(4).takeIf { it.length == 4 }
                                    val vote = c.optDouble("vote_average", 0.0)
                                    val pop = c.optDouble("popularity", 0.0) + (if (poster != null) 20.0 else 0.0)
                                    val role = if (isCrew) translateJobToFrench(c.optString("job")) else c.optString("character").trim().takeIf { it.isNotBlank() } ?: "Acteur"
                                    rawList.add(
                                        pop to PersonCredit(
                                            preview = MetaPreview(
                                                id = "tmdb:$cid",
                                                type = pType,
                                                name = title,
                                                poster = poster,
                                                background = bg,
                                                releaseInfo = formatFrenchDate(relRaw) ?: yr,
                                                imdbRating = if (vote > 0) "%.1f".format(vote) else null
                                            ),
                                            roleFr = role,
                                            year = yr
                                        )
                                    )
                                }
                            }
                            if (isDirectorProfile) {
                                collect(crewArr, true)
                                collect(castArr, false)
                            } else {
                                collect(castArr, false)
                                collect(crewArr, true)
                            }
                            rawList.sortedByDescending { it.first }.take(180).forEach { credits.add(it.second) }
                        }
                    } catch (_: Exception) {}
                }
            }
        }

        // 2) Wikipedia FR (biographie & carrière authentiques en français + photo + Wikidata QID)
        var qid = person.wikidataId
        if (bioFr.isNullOrBlank() || needsFrenchTranslation(bioFr) || qid == null || photo.isNullOrBlank()) {
            val enc = URLEncoder.encode(person.name, "UTF-8")
            val wUrl = "https://fr.wikipedia.org/w/api.php?action=query&generator=search&gsrsearch=$enc&gsrlimit=3&prop=pageimages|pageprops|description|extracts&ppprop=wikibase_item&exintro=1&explaintext=1&exsentences=6&piprop=thumbnail&pithumbsize=320&format=json"
            val wTxt = getString(wUrl)
            if (!wTxt.isNullOrBlank()) {
                try {
                    val pages = JSONObject(wTxt).optJSONObject("query")?.optJSONObject("pages")
                    if (pages != null) {
                        var best: JSONObject? = null
                        var bestIdx = 999
                        val keys = pages.keys()
                        while (keys.hasNext()) {
                            val pObj = pages.optJSONObject(keys.next()) ?: continue
                            val idx = pObj.optInt("index", 99)
                            if (idx < bestIdx) { bestIdx = idx; best = pObj }
                        }
                        if (best != null) {
                            if (photo.isNullOrBlank()) photo = best.optJSONObject("thumbnail")?.optString("source")?.takeIf { it.startsWith("http") }
                            val wDesc = best.optString("description").trim()
                            if (wDesc.isNotBlank() && (professionFr.isNullOrBlank() || professionFr == "Acteur")) {
                                professionFr = wDesc.replaceFirstChar { it.uppercase() }
                            }
                            val extract = best.optString("extract").trim()
                            if (extract.isNotBlank() && (bioFr.isNullOrBlank() || needsFrenchTranslation(bioFr))) {
                                bioFr = extract
                            }
                            if (qid == null) {
                                qid = best.optJSONObject("pageprops")?.optString("wikibase_item")?.takeIf { it.startsWith("Q") }
                            }
                        }
                    }
                } catch (_: Exception) {}
            }
        }
        if (!bioFr.isNullOrBlank() && needsFrenchTranslation(bioFr)) {
            bioFr = translateToFrench(bioFr!!)
        }

        // 3) Filmographie complète gratuite via Wikidata SPARQL (classée Long/Moyen/Court/Séries + Sagas filtrées si réalisateur !)
        if (credits.isEmpty()) {
            if (isDirectorProfile) {
                suspend fun queryDirSparql(targetQid: String?): JSONArray? {
                    if (targetQid.isNullOrBlank() || !Regex("^Q\\d+$").matches(targetQid)) return null
                    val sparql = """
                        SELECT DISTINCT ?imdb ?itemLabel ?year ?duration ?isSeries ?isShort ?saga ?sagaLabel WHERE {
                          ?item wdt:P57 wd:$targetQid .
                          ?item wdt:P345 ?imdb .
                          FILTER(STRSTARTS(?imdb, "tt"))
                          OPTIONAL { ?item wdt:P577 ?d . BIND(YEAR(?d) AS ?year) }
                          OPTIONAL { ?item wdt:P2047 ?duration . }
                          OPTIONAL { ?item wdt:P31 ?t . FILTER(?t IN (wd:Q5398426, wd:Q581714, wd:Q63952888, wd:Q1107, wd:Q1259759)) . BIND("1" AS ?isSeries) }
                          OPTIONAL { ?item wdt:P31 ?ts . FILTER(?ts IN (wd:Q24862, wd:Q17517379, wd:Q202866)) . BIND("1" AS ?isShort) }
                          OPTIONAL { ?item wdt:P179 ?saga . ?saga wdt:P31 ?st . FILTER(?st IN (wd:Q24856, wd:Q196600, wd:Q21191270, wd:Q5398426, wd:Q7725310, wd:Q277759)) }
                          SERVICE wikibase:label { bd:serviceParam wikibase:language "fr,en". }
                        } ORDER BY DESC(?year) LIMIT 200
                    """.trimIndent()
                    val spUrl = "https://query.wikidata.org/sparql?format=json&query=${URLEncoder.encode(sparql, "UTF-8")}"
                    val spTxt = getString(spUrl, mapOf("Accept" to "application/sparql-results+json"))
                    return runCatching { spTxt?.let { JSONObject(it).optJSONObject("results")?.optJSONArray("bindings") } }.getOrNull()
                }

                var bindings = queryDirSparql(qid)
                if (bindings == null || bindings.length() == 0) {
                    val enc = URLEncoder.encode(person.name, "UTF-8")
                    val wfTxt = getString("https://fr.wikipedia.org/w/api.php?action=query&titles=$enc&redirects=1&prop=pageprops&ppprop=wikibase_item&format=json")
                    val fixQid = runCatching {
                        val pgs = wfTxt?.let { JSONObject(it).optJSONObject("query")?.optJSONObject("pages") }
                        val firstKey = pgs?.keys()?.takeIf { it.hasNext() }?.next()
                        firstKey?.let { pgs.optJSONObject(it)?.optJSONObject("pageprops")?.optString("wikibase_item") }
                    }.getOrNull()
                    if (!fixQid.isNullOrBlank() && fixQid != qid && Regex("^Q\\d+$").matches(fixQid)) {
                        qid = fixQid
                        bindings = queryDirSparql(qid)
                    }
                }
                val wdSagas = LinkedHashMap<String, Pair<String, String>>() // sagaQid -> (sagaLabel, sourceTitle)
                if (bindings != null) {
                    try {
                        for (i in 0 until bindings.length()) {
                            val b = bindings.optJSONObject(i) ?: continue
                            val imdb = b.optJSONObject("imdb")?.optString("value")?.trim() ?: continue
                            val label = b.optJSONObject("itemLabel")?.optString("value")?.trim() ?: continue
                            if (Regex("^Q\\d+$").matches(label)) continue
                            val sagaUri = b.optJSONObject("saga")?.optString("value")?.trim()
                            val sagaLbl = b.optJSONObject("sagaLabel")?.optString("value")?.trim()
                            if (!sagaUri.isNullOrBlank() && isGenuineSagaLabel(sagaLbl)) {
                                val sqid = sagaUri.substringAfterLast('/')
                                if (sqid.startsWith("Q")) wdSagas.putIfAbsent(sqid, sagaLbl!! to label)
                            }
                            if (!seenIds.add(imdb)) continue
                            val isSer = b.optJSONObject("isSeries")?.optString("value") == "1"
                            val isSh = b.optJSONObject("isShort")?.optString("value") == "1"
                            val dur = b.optJSONObject("duration")?.optString("value")?.toDoubleOrNull()?.toInt() ?: 0
                            val yr = b.optJSONObject("year")?.optString("value")?.take(4)
                            val pType = if (isSer) "series" else "movie"
                            val credit = PersonCredit(
                                preview = MetaPreview(
                                    id = imdb,
                                    type = pType,
                                    name = label,
                                    poster = "https://images.metahub.space/poster/medium/$imdb/img",
                                    background = "https://images.metahub.space/background/medium/$imdb/img",
                                    releaseInfo = yr
                                ),
                                roleFr = if (dur > 0) "Réalisateur • $dur min" else "Réalisateur",
                                year = yr,
                                runtimeMinutes = dur
                            )
                            when {
                                isSer -> dirSeries.add(credit)
                                isSh || dur in 1..29 -> shortFilms.add(credit)
                                dur in 30..59 -> mediumFilms.add(credit)
                                else -> features.add(credit)
                            }
                        }
                    } catch (_: Exception) {}
                }
                // Suggestions de sagas associées via Wikidata (wdt:P179) si pas de clé TMDB
                for ((sqid, pair) in wdSagas.entries.take(4)) {
                    val sSp = """
                        SELECT DISTINCT ?imdb ?itemLabel ?year WHERE {
                          ?item wdt:P179 wd:$sqid .
                          ?item wdt:P345 ?imdb .
                          FILTER(STRSTARTS(?imdb, "tt"))
                          OPTIONAL { ?item wdt:P577 ?d . BIND(YEAR(?d) AS ?year) }
                          SERVICE wikibase:label { bd:serviceParam wikibase:language "fr,en". }
                        } ORDER BY ASC(?year) LIMIT 25
                    """.trimIndent()
                    val sTxt = getString("https://query.wikidata.org/sparql?format=json&query=${URLEncoder.encode(sSp, "UTF-8")}", mapOf("Accept" to "application/sparql-results+json"))
                    if (!sTxt.isNullOrBlank()) {
                        try {
                            val bs = JSONObject(sTxt).optJSONObject("results")?.optJSONArray("bindings")
                            val sItems = mutableListOf<MetaPreview>()
                            val sSeen = HashSet<String>()
                            if (bs != null) {
                                for (j in 0 until bs.length()) {
                                    val b = bs.optJSONObject(j) ?: continue
                                    val imdb = b.optJSONObject("imdb")?.optString("value")?.trim() ?: continue
                                    if (seenIds.contains(imdb) || !sSeen.add(imdb)) continue
                                    val lbl = b.optJSONObject("itemLabel")?.optString("value")?.trim() ?: continue
                                    if (Regex("^Q\\d+$").matches(lbl)) continue
                                    val yr = b.optJSONObject("year")?.optString("value")?.take(4)
                                    sItems.add(
                                        MetaPreview(
                                            id = imdb,
                                            type = "movie",
                                            name = lbl,
                                            poster = "https://images.metahub.space/poster/medium/$imdb/img",
                                            background = "https://images.metahub.space/background/medium/$imdb/img",
                                            releaseInfo = yr
                                        )
                                    )
                                }
                            }
                            if (sItems.isNotEmpty()) {
                                sagaSuggestions.add(DirectorSagaSuggestion(pair.first, pair.second, sItems))
                            }
                        } catch (_: Exception) {}
                    }
                }
                credits.addAll(sortByYearDesc(features))
                credits.addAll(sortByYearDesc(mediumFilms))
                credits.addAll(sortByYearDesc(shortFilms))
                credits.addAll(sortByYearDesc(dirSeries))
            } else if (!qid.isNullOrBlank()) {
                val sparql = """
                    SELECT DISTINCT ?imdb ?itemLabel ?year ?isSeries ?role WHERE {
                      { ?item wdt:P161 wd:$qid . BIND("Acteur" AS ?role) }
                      UNION { ?item wdt:P57 wd:$qid . BIND("Réalisateur" AS ?role) }
                      UNION { ?item wdt:P725 wd:$qid . BIND("Doubleur / Voix" AS ?role) }
                      UNION { ?item wdt:P58 wd:$qid . BIND("Scénariste" AS ?role) }
                      ?item wdt:P345 ?imdb .
                      FILTER(STRSTARTS(?imdb, "tt"))
                      OPTIONAL { ?item wdt:P577 ?d . BIND(YEAR(?d) AS ?year) }
                      OPTIONAL { ?item wdt:P31 ?t . FILTER(?t IN (wd:Q5398426, wd:Q581714, wd:Q63952888, wd:Q1107)) . BIND("1" AS ?isSeries) }
                      SERVICE wikibase:label { bd:serviceParam wikibase:language "fr,en". }
                    } ORDER BY DESC(?year) LIMIT 150
                """.trimIndent()
                val spUrl = "https://query.wikidata.org/sparql?format=json&query=${URLEncoder.encode(sparql, "UTF-8")}"
                val spTxt = getString(spUrl, mapOf("Accept" to "application/sparql-results+json"))
                if (!spTxt.isNullOrBlank()) {
                    try {
                        val bindings = JSONObject(spTxt).optJSONObject("results")?.optJSONArray("bindings")
                        if (bindings != null) {
                            for (i in 0 until bindings.length()) {
                                val b = bindings.optJSONObject(i) ?: continue
                                val imdb = b.optJSONObject("imdb")?.optString("value")?.trim() ?: continue
                                val label = b.optJSONObject("itemLabel")?.optString("value")?.trim() ?: continue
                                if (Regex("^Q\\d+$").matches(label)) continue
                                val isSer = b.optJSONObject("isSeries")?.optString("value") == "1"
                                val pType = if (isSer) "series" else "movie"
                                if (!seenIds.add(imdb)) continue
                                val yr = b.optJSONObject("year")?.optString("value")?.take(4)
                                val role = b.optJSONObject("role")?.optString("value") ?: professionFr
                                credits.add(
                                    PersonCredit(
                                        preview = MetaPreview(
                                            id = imdb,
                                            type = pType,
                                            name = label,
                                            poster = "https://images.metahub.space/poster/medium/$imdb/img",
                                            background = "https://images.metahub.space/background/medium/$imdb/img",
                                            releaseInfo = yr
                                        ),
                                        roleFr = role,
                                        year = yr
                                    )
                                )
                            }
                        }
                    } catch (_: Exception) {}
                }
            }
        }

        // 4) Secours TVMaze pour séries TV si filmographie non-réalisateur encore maigre
        if (!isDirectorProfile && credits.size < 6) {
            val tvSearch = getString("https://api.tvmaze.com/search/people?q=${URLEncoder.encode(person.name, "UTF-8")}")
            val tvPid = try { tvSearch?.let { JSONArray(it).optJSONObject(0)?.optJSONObject("person")?.optInt("id", 0) } ?: 0 } catch (_: Exception) { 0 }
            if (tvPid > 0) {
                val cTxt = getString("https://api.tvmaze.com/people/$tvPid/castcredits?embed=show")
                if (!cTxt.isNullOrBlank()) {
                    try {
                        val arr = JSONArray(cTxt)
                        for (i in 0 until minOf(arr.length(), 25)) {
                            val show = arr.optJSONObject(i)?.optJSONObject("_embedded")?.optJSONObject("show") ?: continue
                            val imdb = show.optJSONObject("externals")?.optString("imdb")?.takeIf { it.startsWith("tt") } ?: continue
                            if (!seenIds.add(imdb)) continue
                            val title = show.optString("name").trim()
                            val poster = show.optJSONObject("image")?.optString("medium")?.takeIf { it.startsWith("http") }
                                ?: "https://images.metahub.space/poster/medium/$imdb/img"
                            val yr = show.optString("premiered").take(4).takeIf { it.length == 4 }
                            credits.add(
                                PersonCredit(
                                    preview = MetaPreview(id = imdb, type = "series", name = title, poster = poster, releaseInfo = yr),
                                    roleFr = "Série TV",
                                    year = yr
                                )
                            )
                        }
                    } catch (_: Exception) {}
                }
            }
        }

        val buckets = if (isDirectorProfile && (features.isNotEmpty() || mediumFilms.isNotEmpty() || shortFilms.isNotEmpty() || dirSeries.isNotEmpty() || sagaSuggestions.isNotEmpty())) {
            DirectorFilmographyBuckets(
                features = sortByYearDesc(features),
                mediums = sortByYearDesc(mediumFilms),
                shorts = sortByYearDesc(shortFilms),
                series = sortByYearDesc(dirSeries),
                sagas = sagaSuggestions
            )
        } else null

        PersonProfile(
            name = name,
            photoUrl = photo,
            professionFr = professionFr,
            birthInfoFr = birthInfoFr,
            biographyFr = bioFr,
            filmography = credits,
            directorBuckets = buckets
        )
    }

    private fun parseTmdbList(jsonText: String?, type: String): List<MetaPreview> {
        if (jsonText.isNullOrBlank()) return emptyList()
        return try {
            val arr = JSONObject(jsonText).optJSONArray("results") ?: return emptyList()
            val out = mutableListOf<MetaPreview>()
            for (i in 0 until arr.length()) {
                val o = arr.optJSONObject(i) ?: continue
                val id = o.optInt("id", 0)
                if (id <= 0) continue
                val poster = o.optString("poster_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w500$it" }
                val bg = o.optString("backdrop_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w1280$it" }
                val vote = o.optDouble("vote_average", 0.0)
                val rel = o.optString(if (type == "movie") "release_date" else "first_air_date").take(4)
                out.add(
                    MetaPreview(
                        id = "tmdb:$id",
                        type = type,
                        name = o.optString(if (type == "movie") "title" else "name", "Sans titre"),
                        poster = poster,
                        background = bg,
                        description = o.optString("overview").takeIf { it.isNotBlank() },
                        releaseInfo = rel.takeIf { it.length == 4 },
                        imdbRating = if (vote > 0) "%.1f".format(vote) else null,
                        originalLanguage = o.optString("original_language").takeIf { it.isNotBlank() }?.lowercase()
                    )
                )
            }
            out
        } catch (_: Exception) { emptyList() }
    }

    // ==================== MOTEUR SAGA / FRANCHISE (DATES DE SORTIE + ORDRE SCÉNARISTIQUE) ====================
    data class SagaEntry(
        val id: String,
        val type: String,
        val name: String,
        val releaseDate: String,
        val storyOrder: Double,
        val storyNote: String = "",
        val poster: String? = null,
        val background: String? = null
    ) {
        fun toPreview(): MetaPreview = MetaPreview(
            id = id,
            type = type,
            name = name,
            poster = poster ?: "https://images.metahub.space/poster/medium/$id/img",
            background = background ?: "https://images.metahub.space/background/medium/$id/img",
            releaseInfo = releaseDate.ifBlank { null }
        )
    }

    data class SagaResult(
        val id: String,
        val name: String,
        val hasStoryOrder: Boolean,
        val items: List<SagaEntry>
    )

    private val sagaCache = java.util.concurrent.ConcurrentHashMap<String, SagaResult>()

    private val curatedSagaDb: List<SagaResult> = listOf(
        SagaResult("spiderman", "Spider-Man", true, listOf(
            SagaEntry("tt0145487", "movie", "Spider-Man", "2002-06-12", 1.0, "Tobey #1"),
            SagaEntry("tt0316654", "movie", "Spider-Man 2", "2004-07-14", 2.0, "Tobey #2"),
            SagaEntry("tt0413300", "movie", "Spider-Man 3", "2007-05-01", 3.0, "Tobey #3"),
            SagaEntry("tt0948470", "movie", "The Amazing Spider-Man", "2012-07-04", 4.0, "Andrew #1"),
            SagaEntry("tt1872181", "movie", "The Amazing Spider-Man : Le Destin d'un héros", "2014-04-30", 5.0, "Andrew #2"),
            SagaEntry("tt2250912", "movie", "Spider-Man: Homecoming", "2017-07-12", 6.0, "Tom #1"),
            SagaEntry("tt4633694", "movie", "Spider-Man: New Generation", "2018-12-12", 9.0, "Spider-Verse #1"),
            SagaEntry("tt6320628", "movie", "Spider-Man: Far From Home", "2019-07-03", 7.0, "Tom #2"),
            SagaEntry("tt10872600", "movie", "Spider-Man: No Way Home", "2021-12-15", 8.0, "Tom #3 (Multivers)"),
            SagaEntry("tt9362722", "movie", "Spider-Man: Across the Spider-Verse", "2023-05-31", 10.0, "Spider-Verse #2")
        )),
        SagaResult("starwars", "Star Wars", true, listOf(
            SagaEntry("tt0076759", "movie", "Star Wars : Épisode IV — Un nouvel espoir", "1977-10-19", 6.0, "Épisode IV"),
            SagaEntry("tt0080684", "movie", "Star Wars : Épisode V — L'Empire contre-attaque", "1980-08-20", 7.0, "Épisode V"),
            SagaEntry("tt0086190", "movie", "Star Wars : Épisode VI — Le Retour du Jedi", "1983-10-19", 8.0, "Épisode VI"),
            SagaEntry("tt0120915", "movie", "Star Wars : Épisode I — La Menace fantôme", "1999-10-13", 1.0, "Épisode I"),
            SagaEntry("tt0121765", "movie", "Star Wars : Épisode II — L'Attaque des clones", "2002-05-17", 2.0, "Épisode II"),
            SagaEntry("tt0121766", "movie", "Star Wars : Épisode III — La Revanche des Sith", "2005-05-18", 3.0, "Épisode III"),
            SagaEntry("tt2488496", "movie", "Star Wars : Épisode VII — Le Réveil de la Force", "2015-12-16", 9.0, "Épisode VII"),
            SagaEntry("tt3748528", "movie", "Rogue One: A Star Wars Story", "2016-12-14", 5.0, "Avant Ép. IV"),
            SagaEntry("tt2527336", "movie", "Star Wars : Épisode VIII — Les Derniers Jedi", "2017-12-13", 10.0, "Épisode VIII"),
            SagaEntry("tt3778644", "movie", "Solo: A Star Wars Story", "2018-05-23", 4.0, "Entre Ép. III & IV"),
            SagaEntry("tt2527338", "movie", "Star Wars : Épisode IX — L'Ascension de Skywalker", "2019-12-18", 11.0, "Épisode IX")
        )),
        SagaResult("middleearth", "Terre du Milieu (SdA & Le Hobbit)", true, listOf(
            SagaEntry("tt0120737", "movie", "Le Seigneur des anneaux : La Communauté de l'anneau", "2001-12-19", 4.0, "Tiers Âge 3018"),
            SagaEntry("tt0167261", "movie", "Le Seigneur des anneaux : Les Deux Tours", "2002-12-18", 5.0, "Tiers Âge 3019"),
            SagaEntry("tt0167260", "movie", "Le Seigneur des anneaux : Le Retour du roi", "2003-12-17", 6.0, "Tiers Âge 3019"),
            SagaEntry("tt0903624", "movie", "Le Hobbit : Un voyage inattendu", "2012-12-12", 1.0, "60 ans avant"),
            SagaEntry("tt1170358", "movie", "Le Hobbit : La Désolation de Smaug", "2013-12-11", 2.0, "Hobbit #2"),
            SagaEntry("tt2310332", "movie", "Le Hobbit : La Bataille des Cinq Armées", "2014-12-10", 3.0, "Hobbit #3")
        )),
        SagaResult("harrypotter", "Harry Potter & Animaux Fantastiques", true, listOf(
            SagaEntry("tt0241527", "movie", "Harry Potter à l'école des sorciers", "2001-12-05", 4.0, "Année 1"),
            SagaEntry("tt0295297", "movie", "Harry Potter et la Chambre des secrets", "2002-12-04", 5.0, "Année 2"),
            SagaEntry("tt0304141", "movie", "Harry Potter et le Prisonnier d'Azkaban", "2004-06-02", 6.0, "Année 3"),
            SagaEntry("tt0330373", "movie", "Harry Potter et la Coupe de feu", "2005-11-30", 7.0, "Année 4"),
            SagaEntry("tt0373889", "movie", "Harry Potter et l'Ordre du Phénix", "2007-07-11", 8.0, "Année 5"),
            SagaEntry("tt0417741", "movie", "Harry Potter et le Prince de sang-mêlé", "2009-07-15", 9.0, "Année 6"),
            SagaEntry("tt0926084", "movie", "Harry Potter et les Reliques de la Mort : P1", "2010-11-24", 10.0, "Année 7 (P1)"),
            SagaEntry("tt1201607", "movie", "Harry Potter et les Reliques de la Mort : P2", "2011-07-13", 11.0, "Année 7 (P2)"),
            SagaEntry("tt3183660", "movie", "Les Animaux fantastiques", "2016-11-16", 1.0, "1926"),
            SagaEntry("tt4123430", "movie", "Les Animaux fantastiques : Les Crimes de Grindelwald", "2018-11-14", 2.0, "1927"),
            SagaEntry("tt4123432", "movie", "Les Animaux fantastiques : Les Secrets de Dumbledore", "2022-04-13", 3.0, "1932")
        )),
        SagaResult("fastfurious", "Fast & Furious", true, listOf(
            SagaEntry("tt0232500", "movie", "Fast & Furious", "2001-09-26", 1.0),
            SagaEntry("tt0322259", "movie", "2 Fast 2 Furious", "2003-06-18", 2.0),
            SagaEntry("tt0463985", "movie", "Fast & Furious: Tokyo Drift", "2006-07-19", 6.0, "Après F&F 6"),
            SagaEntry("tt1013752", "movie", "Fast & Furious 4", "2009-04-08", 3.0),
            SagaEntry("tt1596343", "movie", "Fast & Furious 5", "2011-05-04", 4.0),
            SagaEntry("tt1905041", "movie", "Fast & Furious 6", "2013-05-22", 5.0),
            SagaEntry("tt2820852", "movie", "Fast & Furious 7", "2015-04-01", 7.0),
            SagaEntry("tt4630562", "movie", "Fast & Furious 8", "2017-04-12", 8.0),
            SagaEntry("tt6806448", "movie", "Fast & Furious: Hobbs & Shaw", "2019-08-07", 9.0),
            SagaEntry("tt5433138", "movie", "Fast & Furious 9", "2021-07-14", 10.0),
            SagaEntry("tt5433140", "movie", "Fast X", "2023-05-17", 11.0)
        )),
        SagaResult("conjuring", "Univers Conjuring", true, listOf(
            SagaEntry("tt1457767", "movie", "Conjuring : Les Dossiers Warren", "2013-08-21", 5.0, "1971"),
            SagaEntry("tt3322940", "movie", "Annabelle", "2014-10-08", 4.0, "1967"),
            SagaEntry("tt3065204", "movie", "Conjuring 2 : Le Cas Enfield", "2016-06-29", 8.0, "1977"),
            SagaEntry("tt5140878", "movie", "Annabelle 2 : La Création du mal", "2017-08-09", 2.0, "1955"),
            SagaEntry("tt5814060", "movie", "La Nonne", "2018-09-19", 1.0, "1952"),
            SagaEntry("tt4913966", "movie", "La Malédiction de la dame blanche", "2019-04-17", 7.0, "1973"),
            SagaEntry("tt8350360", "movie", "Annabelle : La Maison du mal", "2019-07-10", 6.0, "1972"),
            SagaEntry("tt7069210", "movie", "Conjuring : Sous l'emprise du diable", "2021-06-09", 9.0, "1981"),
            SagaEntry("tt10160976", "movie", "La Nonne 2", "2023-09-13", 3.0, "1956")
        )),
        SagaResult("alien", "Alien", true, listOf(
            SagaEntry("tt0078748", "movie", "Alien, le huitième passager", "1979-09-12", 3.0, "2122"),
            SagaEntry("tt0090605", "movie", "Aliens, le retour", "1986-10-08", 5.0, "2179"),
            SagaEntry("tt0103644", "movie", "Alien 3", "1992-08-26", 6.0, "2179"),
            SagaEntry("tt0118583", "movie", "Alien, la résurrection", "1997-11-12", 7.0, "2381"),
            SagaEntry("tt1446714", "movie", "Prometheus", "2012-05-30", 1.0, "2093"),
            SagaEntry("tt2316204", "movie", "Alien: Covenant", "2017-05-10", 2.0, "2104"),
            SagaEntry("tt18412256", "movie", "Alien: Romulus", "2024-08-14", 4.0, "2142")
        )),
        SagaResult("indianajones", "Indiana Jones", true, listOf(
            SagaEntry("tt0082971", "movie", "Les Aventuriers de l'arche perdue", "1981-09-16", 2.0, "1936"),
            SagaEntry("tt0087469", "movie", "Indiana Jones et le Temple maudit", "1984-09-12", 1.0, "1935"),
            SagaEntry("tt0097576", "movie", "Indiana Jones et la Dernière Croisade", "1989-10-18", 3.0, "1938"),
            SagaEntry("tt0367882", "movie", "Indiana Jones et le Royaume du crâne de cristal", "2008-05-21", 4.0, "1957"),
            SagaEntry("tt1462764", "movie", "Indiana Jones et le Cadran de la destinée", "2023-06-28", 5.0, "1969")
        )),
        SagaResult("xmen", "X-Men & Deadpool", true, listOf(
            SagaEntry("tt0120903", "movie", "X-Men", "2000-08-16", 6.0),
            SagaEntry("tt0290334", "movie", "X-Men 2", "2003-04-30", 7.0),
            SagaEntry("tt0376994", "movie", "X-Men : L'Affrontement final", "2006-05-24", 8.0),
            SagaEntry("tt0458525", "movie", "X-Men Origins: Wolverine", "2009-04-29", 3.0),
            SagaEntry("tt1270798", "movie", "X-Men : Le Commencement", "2011-06-01", 1.0, "1962"),
            SagaEntry("tt1430132", "movie", "Wolverine : Le Combat de l'immortel", "2013-07-24", 9.0),
            SagaEntry("tt1877832", "movie", "X-Men: Days of Future Past", "2014-05-21", 2.0, "1973"),
            SagaEntry("tt1431045", "movie", "Deadpool", "2016-02-10", 10.0),
            SagaEntry("tt3385516", "movie", "X-Men: Apocalypse", "2016-05-18", 4.0, "1983"),
            SagaEntry("tt3315342", "movie", "Logan", "2017-03-01", 12.0, "2029"),
            SagaEntry("tt5463162", "movie", "Deadpool 2", "2018-05-16", 11.0),
            SagaEntry("tt6565702", "movie", "X-Men: Dark Phoenix", "2019-06-05", 5.0, "1992"),
            SagaEntry("tt6263850", "movie", "Deadpool & Wolverine", "2024-07-24", 13.0)
        )),
        SagaResult("rocky", "Rocky & Creed", false, listOf(
            SagaEntry("tt0075148", "movie", "Rocky", "1976-12-03", 1.0),
            SagaEntry("tt0079817", "movie", "Rocky II", "1979-06-15", 2.0),
            SagaEntry("tt0084602", "movie", "Rocky III", "1982-05-28", 3.0),
            SagaEntry("tt0089927", "movie", "Rocky IV", "1985-11-27", 4.0),
            SagaEntry("tt0100507", "movie", "Rocky V", "1990-11-16", 5.0),
            SagaEntry("tt0479143", "movie", "Rocky Balboa", "2006-12-20", 6.0),
            SagaEntry("tt3076658", "movie", "Creed", "2015-11-25", 7.0),
            SagaEntry("tt6343314", "movie", "Creed II", "2018-11-21", 8.0),
            SagaEntry("tt11145118", "movie", "Creed III", "2023-03-01", 9.0)
        )),
        SagaResult("saw", "Saw", true, listOf(
            SagaEntry("tt0387564", "movie", "Saw", "2004-10-29", 1.0),
            SagaEntry("tt0432348", "movie", "Saw II", "2005-10-28", 3.0),
            SagaEntry("tt0489270", "movie", "Saw III", "2006-10-27", 4.0),
            SagaEntry("tt0890870", "movie", "Saw IV", "2007-10-26", 5.0),
            SagaEntry("tt1132626", "movie", "Saw V", "2008-10-24", 6.0),
            SagaEntry("tt1233227", "movie", "Saw VI", "2009-10-23", 7.0),
            SagaEntry("tt1477076", "movie", "Saw 3D", "2010-10-29", 8.0),
            SagaEntry("tt3348730", "movie", "Jigsaw", "2017-10-27", 9.0),
            SagaEntry("tt10342730", "movie", "Spirale", "2021-05-14", 10.0),
            SagaEntry("tt21807222", "movie", "Saw X", "2023-09-29", 2.0, "Entre Saw 1 & 2")
        )),
        SagaResult("batman", "Batman (Dark Knight & Films)", false, listOf(
            SagaEntry("tt0096895", "movie", "Batman", "1989-06-23", 1.0),
            SagaEntry("tt0103776", "movie", "Batman : Le Défi", "1992-06-19", 2.0),
            SagaEntry("tt0372784", "movie", "Batman Begins", "2005-06-15", 3.0),
            SagaEntry("tt0468569", "movie", "The Dark Knight", "2008-07-18", 4.0),
            SagaEntry("tt1345836", "movie", "The Dark Knight Rises", "2012-07-20", 5.0),
            SagaEntry("tt1877830", "movie", "The Batman", "2022-03-02", 6.0)
        )),
        SagaResult("avengers", "Marvel Avengers", true, listOf(
            SagaEntry("tt0371746", "movie", "Iron Man", "2008-04-30", 3.0),
            SagaEntry("tt0458339", "movie", "Captain America: First Avenger", "2011-08-17", 1.0, "1943"),
            SagaEntry("tt0848228", "movie", "Avengers", "2012-04-25", 4.0),
            SagaEntry("tt2395427", "movie", "Avengers : L'Ère d'Ultron", "2015-04-22", 5.0),
            SagaEntry("tt3498820", "movie", "Captain America: Civil War", "2016-04-27", 6.0),
            SagaEntry("tt4154756", "movie", "Avengers: Infinity War", "2018-04-25", 7.0),
            SagaEntry("tt4154664", "movie", "Captain Marvel", "2019-03-06", 2.0, "1995"),
            SagaEntry("tt4154796", "movie", "Avengers: Endgame", "2019-04-24", 8.0)
        )),
        SagaResult("matrix", "Matrix", false, listOf(
            SagaEntry("tt0133093", "movie", "Matrix", "1999-06-23", 1.0),
            SagaEntry("tt0234215", "movie", "Matrix Reloaded", "2003-05-16", 2.0),
            SagaEntry("tt0242653", "movie", "Matrix Revolutions", "2003-11-05", 3.0),
            SagaEntry("tt10838180", "movie", "Matrix Resurrections", "2021-12-22", 4.0)
        )),
        SagaResult("pirates", "Pirates des Caraïbes", false, listOf(
            SagaEntry("tt0325980", "movie", "Pirates des Caraïbes : La Malédiction du Black Pearl", "2003-08-13", 1.0),
            SagaEntry("tt0383574", "movie", "Pirates des Caraïbes : Le Secret du coffre maudit", "2006-08-02", 2.0),
            SagaEntry("tt0449088", "movie", "Pirates des Caraïbes : Jusqu'au bout du monde", "2007-05-23", 3.0),
            SagaEntry("tt1298650", "movie", "Pirates des Caraïbes : La Fontaine de jouvence", "2011-05-18", 4.0),
            SagaEntry("tt1790809", "movie", "Pirates des Caraïbes : La Vengeance de Salazar", "2017-05-24", 5.0)
        )),
        SagaResult("jurassic", "Jurassic Park & Jurassic World", false, listOf(
            SagaEntry("tt0107290", "movie", "Jurassic Park", "1993-10-20", 1.0),
            SagaEntry("tt0119567", "movie", "Le Monde perdu : Jurassic Park", "1997-10-22", 2.0),
            SagaEntry("tt0163025", "movie", "Jurassic Park III", "2001-08-08", 3.0),
            SagaEntry("tt0369610", "movie", "Jurassic World", "2015-06-10", 4.0),
            SagaEntry("tt4881806", "movie", "Jurassic World: Fallen Kingdom", "2018-06-06", 5.0),
            SagaEntry("tt8041270", "movie", "Jurassic World : Le Monde d'après", "2022-06-08", 6.0)
        )),
        SagaResult("bttf", "Retour vers le futur", false, listOf(
            SagaEntry("tt0088763", "movie", "Retour vers le futur", "1985-10-30", 1.0),
            SagaEntry("tt0096874", "movie", "Retour vers le futur II", "1989-12-20", 2.0),
            SagaEntry("tt0099088", "movie", "Retour vers le futur III", "1990-07-18", 3.0)
        )),
        SagaResult("godfather", "Le Parrain", false, listOf(
            SagaEntry("tt0068646", "movie", "Le Parrain", "1972-10-18", 1.0),
            SagaEntry("tt0071562", "movie", "Le Parrain, 2e partie", "1974-12-20", 2.0),
            SagaEntry("tt0099674", "movie", "Le Parrain, 3e partie", "1990-12-25", 3.0)
        )),
        SagaResult("johnwick", "John Wick", false, listOf(
            SagaEntry("tt2911666", "movie", "John Wick", "2014-10-29", 1.0),
            SagaEntry("tt4425200", "movie", "John Wick 2", "2017-02-22", 2.0),
            SagaEntry("tt6146586", "movie", "John Wick: Parabellum", "2019-05-22", 3.0),
            SagaEntry("tt10366206", "movie", "John Wick : Chapitre 4", "2023-03-22", 4.0)
        )),
        SagaResult("missionimpossible", "Mission: Impossible", false, listOf(
            SagaEntry("tt0117060", "movie", "Mission: Impossible", "1996-10-23", 1.0),
            SagaEntry("tt0120755", "movie", "Mission: Impossible 2", "2000-07-26", 2.0),
            SagaEntry("tt0317919", "movie", "Mission: Impossible 3", "2006-05-03", 3.0),
            SagaEntry("tt1229238", "movie", "Mission: Impossible — Protocole Fantôme", "2011-12-14", 4.0),
            SagaEntry("tt2381249", "movie", "Mission: Impossible — Rogue Nation", "2015-08-12", 5.0),
            SagaEntry("tt4912910", "movie", "Mission: Impossible — Fallout", "2018-08-01", 6.0),
            SagaEntry("tt9603212", "movie", "Mission: Impossible — Dead Reckoning", "2023-07-12", 7.0)
        )),
        SagaResult("terminator", "Terminator", false, listOf(
            SagaEntry("tt0088247", "movie", "Terminator", "1984-10-26", 1.0),
            SagaEntry("tt0103064", "movie", "Terminator 2", "1991-07-03", 2.0),
            SagaEntry("tt0181852", "movie", "Terminator 3", "2003-07-02", 3.0),
            SagaEntry("tt0438488", "movie", "Terminator Renaissance", "2009-05-21", 4.0),
            SagaEntry("tt1340138", "movie", "Terminator Genisys", "2015-07-01", 5.0),
            SagaEntry("tt6450804", "movie", "Terminator: Dark Fate", "2019-10-23", 6.0)
        )),
        SagaResult("scream", "Scream", false, listOf(
            SagaEntry("tt0117571", "movie", "Scream", "1996-12-20", 1.0),
            SagaEntry("tt0120082", "movie", "Scream 2", "1997-12-12", 2.0),
            SagaEntry("tt0134084", "movie", "Scream 3", "2000-02-04", 3.0),
            SagaEntry("tt1262416", "movie", "Scream 4", "2011-04-13", 4.0),
            SagaEntry("tt11245972", "movie", "Scream (V)", "2022-01-12", 5.0),
            SagaEntry("tt17663992", "movie", "Scream VI", "2023-03-08", 6.0)
        )),
        SagaResult("breakingbad", "Breaking Bad & Better Call Saul", true, listOf(
            SagaEntry("tt0903747", "series", "Breaking Bad", "2008-01-20", 2.0, "2008–2010"),
            SagaEntry("tt3032476", "series", "Better Call Saul", "2015-02-08", 1.0, "Préquelle"),
            SagaEntry("tt9243946", "movie", "El Camino : Un film Breaking Bad", "2019-10-11", 3.0, "Suite directe")
        )),
        SagaResult("dragonball", "Dragon Ball", true, listOf(
            SagaEntry("tt0088509", "series", "Dragon Ball", "1986-02-26", 1.0, "Enfance"),
            SagaEntry("tt0214341", "series", "Dragon Ball Z", "1989-04-26", 2.0, "Saiyans → Buu"),
            SagaEntry("tt0139774", "series", "Dragon Ball GT", "1996-02-07", 4.0, "Après Z"),
            SagaEntry("tt1409055", "series", "Dragon Ball Z Kai", "2009-04-05", 2.5, "Remasterisée"),
            SagaEntry("tt4644488", "series", "Dragon Ball Super", "2015-07-05", 3.0, "Avant fin Z")
        )),
        SagaResult("toystory", "Toy Story", false, listOf(
            SagaEntry("tt0114709", "movie", "Toy Story", "1995-11-22", 1.0),
            SagaEntry("tt0120363", "movie", "Toy Story 2", "1999-11-24", 2.0),
            SagaEntry("tt0435761", "movie", "Toy Story 3", "2010-06-18", 3.0),
            SagaEntry("tt1979376", "movie", "Toy Story 4", "2019-06-21", 4.0)
        )),
        SagaResult("shrek", "Shrek", false, listOf(
            SagaEntry("tt0126029", "movie", "Shrek", "2001-05-18", 1.0),
            SagaEntry("tt0298148", "movie", "Shrek 2", "2004-05-19", 2.0),
            SagaEntry("tt0413267", "movie", "Shrek le troisième", "2007-05-18", 3.0),
            SagaEntry("tt0892791", "movie", "Shrek 4", "2010-05-21", 4.0)
        ))
    )

    fun formatSagaDateVisible(raw: String?): String {
        val s = raw?.trim().orEmpty()
        if (s.isBlank()) return ""
        val m = Regex("""^(\d{4})-(\d{2})-(\d{2})""").find(s)
        if (m != null) {
            val y = m.groupValues[1]
            val mo = m.groupValues[2].toIntOrNull() ?: 0
            val d = m.groupValues[3].toIntOrNull() ?: 0
            val months = listOf("", "janv.", "févr.", "mars", "avr.", "mai", "juin", "juil.", "août", "sept.", "oct.", "nov.", "déc.")
            if (mo in 1..12 && d in 1..31) return "$d ${months[mo]} $y"
        }
        return Regex("""\b(19|20)\d{2}\b""").find(s)?.value ?: s
    }

    fun sortSagaEntries(items: List<SagaEntry>, storyOrderMode: Boolean): List<SagaEntry> {
        fun dateKey(e: SagaEntry): String {
            val r = e.releaseDate.trim()
            if (Regex("""^\d{4}-\d{2}-\d{2}""").containsMatchIn(r)) return r.take(10)
            val y = Regex("""\b(19|20)\d{2}\b""").find(r)?.value
            return if (y != null) "$y-12-31" else "9999-12-31"
        }
        return if (storyOrderMode) {
            items.sortedWith(compareBy<SagaEntry>({ it.storyOrder }, { dateKey(it) }))
        } else {
            items.sortedBy { dateKey(it) }
        }
    }

    suspend fun fetchSagaForItem(
        preview: MetaPreview,
        detail: MetaDetail?,
        apiKey: String?
    ): SagaResult? = withContext(Dispatchers.IO) {
        val idCands = listOfNotNull(detail?.streamId, detail?.id, preview.id)
            .map { it.substringBefore(":").trim().lowercase() }
            .filter { it.isNotBlank() }
        val normName = CinephileAssistant.normTitle(detail?.name ?: preview.name)
        val cacheKey = idCands.firstOrNull() ?: normName
        if (cacheKey.isNotBlank()) sagaCache[cacheKey]?.let { return@withContext it }

        val curated = curatedSagaDb.firstOrNull { saga ->
            saga.items.any { entry ->
                entry.id.lowercase() in idCands ||
                    (normName.length >= 4 && CinephileAssistant.normTitle(entry.name) == normName)
            }
        }
        if (curated != null) {
            if (cacheKey.isNotBlank()) sagaCache[cacheKey] = curated
            return@withContext curated
        }

        val key = apiKey?.trim().orEmpty()
        if (preview.type != "movie" || key.isBlank()) return@withContext null
        try {
            var tmdbId = idCands.firstOrNull { it.startsWith("tmdb:") }?.removePrefix("tmdb:")
            if (tmdbId == null) {
                val imdbId = idCands.firstOrNull { it.startsWith("tt") }
                if (imdbId != null) {
                    val fStr = getString("https://api.themoviedb.org/3/find/$imdbId?api_key=$key&external_source=imdb_id&language=fr-FR")
                    val arr = fStr?.let { JSONObject(it).optJSONArray("movie_results") }
                    if (arr != null && arr.length() > 0) tmdbId = arr.optJSONObject(0)?.optInt("id", 0)?.takeIf { it > 0 }?.toString()
                }
            }
            if (tmdbId == null) {
                val q = URLEncoder.encode(detail?.name ?: preview.name, "UTF-8")
                val sStr = getString("https://api.themoviedb.org/3/search/movie?api_key=$key&language=fr-FR&query=$q")
                val arr = sStr?.let { JSONObject(it).optJSONArray("results") }
                if (arr != null && arr.length() > 0) tmdbId = arr.optJSONObject(0)?.optInt("id", 0)?.takeIf { it > 0 }?.toString()
            }
            if (tmdbId == null) return@withContext null

            val detStr = getString("https://api.themoviedb.org/3/movie/$tmdbId?api_key=$key&language=fr-FR") ?: return@withContext null
            val colObj = JSONObject(detStr).optJSONObject("belongs_to_collection") ?: return@withContext null
            val colId = colObj.optInt("id", 0)
            if (colId <= 0) return@withContext null

            val colStr = getString("https://api.themoviedb.org/3/collection/$colId?api_key=$key&language=fr-FR") ?: return@withContext null
            val colJson = JSONObject(colStr)
            val parts = colJson.optJSONArray("parts") ?: return@withContext null
            val entries = mutableListOf<SagaEntry>()
            for (i in 0 until parts.length()) {
                val p = parts.optJSONObject(i) ?: continue
                val pid = p.optInt("id", 0)
                val rel = p.optString("release_date").trim()
                val pp = p.optString("poster_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w500$it" }
                val bp = p.optString("backdrop_path").takeIf { it.isNotBlank() }?.let { "https://image.tmdb.org/t/p/w1280$it" }
                if (pid <= 0 || rel.isBlank() || (pp == null && bp == null)) continue
                entries.add(
                    SagaEntry(
                        id = "tmdb:$pid",
                        type = "movie",
                        name = p.optString("title", "Sans titre"),
                        releaseDate = rel,
                        storyOrder = 0.0,
                        poster = pp,
                        background = bp
                    )
                )
            }
            if (entries.size < 2) return@withContext null
            val sorted = entries.sortedBy { it.releaseDate }.mapIndexed { idx, e -> e.copy(storyOrder = (idx + 1).toDouble()) }
            val sagaName = colJson.optString("name", colObj.optString("name", "Saga"))
                .replace(Regex("""\s*-\s*Saga\s*$""", RegexOption.IGNORE_CASE), "")
                .replace(Regex("""\s*Collection\s*$""", RegexOption.IGNORE_CASE), "")
                .trim()
            val res = SagaResult("tmdb_col_$colId", sagaName.ifBlank { "Saga" }, false, sorted)
            if (cacheKey.isNotBlank()) sagaCache[cacheKey] = res
            res
        } catch (_: Exception) {
            null
        }
    }
}
