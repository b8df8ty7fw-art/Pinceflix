package com.pirateflix.app.data

import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import org.json.JSONArray
import org.json.JSONObject

/**
 * Détection IntroDB + ARM/AniSkip pour boutons strictement cliquables « Passer l'intro / le récap / l'outro ».
 * Jamais de saut automatique.
 */
object SkipSegmentService {
    suspend fun fetchSegments(
        contentId: String,
        contentType: String,
        episodeId: String?,
        durationSeconds: Double
    ): List<SkipSegment> = coroutineScope {
        val parts = episodeId?.split(":") ?: emptyList()
        val season = if (parts.size >= 3) parts[parts.size - 2].toIntOrNull() else null
        val episode = if (parts.size >= 3) parts[parts.size - 1].toIntOrNull() else null
        val isMovie = contentType == "movie"
        val baseId = if (contentId.startsWith("tt")) contentId.substringBefore(":")
        else contentId.split(":").take(2).joinToString(":")

        var imdbId: String? = baseId.takeIf { it.startsWith("tt") }
        var malId: Int? = if (baseId.lowercase().startsWith("mal:")) baseId.drop(4).toIntOrNull() else null

        if (imdbId == null && baseId.lowercase().startsWith("tmdb:")) {
            StremioClient.getString("https://arm.haglund.dev/api/v2/themoviedb?id=${baseId.drop(5)}")?.let { txt ->
                val obj = firstJsonObject(txt)
                imdbId = obj?.optString("imdb")?.takeIf { it.startsWith("tt") }
                malId = obj?.optInt("myanimelist", 0)?.takeIf { it > 0 }
            }
        } else if (imdbId != null && malId == null && !isMovie) {
            StremioClient.getString("https://arm.haglund.dev/api/v2/imdb?id=$imdbId")?.let { txt ->
                malId = firstJsonObject(txt)?.optInt("myanimelist", 0)?.takeIf { it > 0 }
            }
        }

        val introDb = async { fetchIntroDB(imdbId, season, episode, isMovie) }
        val aniSkip = async { fetchAniSkip(malId, episode, durationSeconds, isMovie) }

        val out = mutableListOf<SkipSegment>()
        val seen = HashSet<SkipSegmentKind>()
        for (seg in introDb.await() + aniSkip.await()) {
            if (seg.endSeconds > seg.startSeconds + 3.0 && seen.add(seg.kind)) {
                out.add(seg)
            }
        }
        out.sortedBy { it.startSeconds }
    }

    private suspend fun fetchIntroDB(imdbId: String?, season: Int?, episode: Int?, isMovie: Boolean): List<SkipSegment> {
        if (imdbId.isNullOrBlank()) return emptyList()
        val q = if (isMovie || season == null || episode == null) "imdb_id=$imdbId"
        else "imdb_id=$imdbId&season=$season&episode=$episode"
        val txt = StremioClient.getString("https://api.introdb.app/segments?$q") ?: return emptyList()
        return try {
            val o = JSONObject(txt)
            val list = mutableListOf<SkipSegment>()
            listOf("recap" to SkipSegmentKind.RECAP, "intro" to SkipSegmentKind.INTRO, "outro" to SkipSegmentKind.OUTRO).forEach { (k, kind) ->
                val seg = o.optJSONObject(k)
                if (seg != null) {
                    val st = seg.optDouble("start_sec", -1.0)
                    val en = seg.optDouble("end_sec", -1.0)
                    if (st >= 0 && en > st + 3.0) list.add(SkipSegment(kind, st, en, "introdb"))
                }
            }
            list
        } catch (_: Exception) { emptyList() }
    }

    private suspend fun fetchAniSkip(malId: Int?, episode: Int?, durationSeconds: Double, isMovie: Boolean): List<SkipSegment> {
        if (isMovie || malId == null || episode == null || episode <= 0) return emptyList()
        val epLen = if (durationSeconds > 60) durationSeconds.toInt() else 0
        val txt = StremioClient.getString("https://api.aniskip.com/v2/skip-times/$malId/$episode?types=op&types=ed&types=recap&episodeLength=$epLen")
            ?: return emptyList()
        return try {
            val o = JSONObject(txt)
            if (!o.optBoolean("found", false)) return emptyList()
            val arr = o.optJSONArray("results") ?: return emptyList()
            val list = mutableListOf<SkipSegment>()
            for (i in 0 until arr.length()) {
                val r = arr.optJSONObject(i) ?: continue
                val iv = r.optJSONObject("interval") ?: continue
                val st = iv.optDouble("startTime", -1.0)
                val en = iv.optDouble("endTime", -1.0)
                if (st < 0 || en <= st + 3.0) continue
                val kind = when (r.optString("skipType").lowercase()) {
                    "op", "mixed-op" -> SkipSegmentKind.INTRO
                    "ed", "mixed-ed" -> SkipSegmentKind.OUTRO
                    "recap" -> SkipSegmentKind.RECAP
                    else -> null
                }
                if (kind != null) list.add(SkipSegment(kind, st, en, "aniskip"))
            }
            list
        } catch (_: Exception) { emptyList() }
    }

    private fun firstJsonObject(txt: String): JSONObject? = try {
        val t = txt.trim()
        if (t.startsWith("[")) JSONArray(t).optJSONObject(0) else JSONObject(t)
    } catch (_: Exception) { null }
}
