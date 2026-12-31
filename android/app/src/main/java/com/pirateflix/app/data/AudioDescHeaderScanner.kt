package com.pirateflix.app.data

import okhttp3.OkHttpClient
import okhttp3.Request
import java.util.concurrent.Callable
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

data class AudioDescMatch(
    val streamIndex: Int,
    val audioIndex: Int,
    val label: String
)

/**
 * Scanner natif direct d'Audiodescription FR sur les flux AllDebrid (Range: bytes=0-262143).
 * Parse les entêtes Matroska/EBML (TrackEntry: Language, Name, FlagVisualImpaired) et MP4 (moov/trak)
 * localement sur l'appareil (0 serveur cloud, 0 quota, 100 % gratuit & illimité).
 */
object AudioDescHeaderScanner {
    private val http = OkHttpClient.Builder()
        .connectTimeout(5, TimeUnit.SECONDS)
        .readTimeout(6, TimeUnit.SECONDS)
        .followRedirects(true)
        .build()

    private val scanPool = Executors.newFixedThreadPool(6) { r ->
        Thread(r, "PirateFlix-AdScan").apply { isDaemon = true }
    }

    // Cache en mémoire des résultats par URL (évite tout re-sondage inutile)
    private val urlCache = ConcurrentHashMap<String, Pair<Int, String>>()
    private val negativeCache = ConcurrentHashMap<String, Long>()

    private val adRegex = Regex(
        "(?:\\baudiodesc\\w*|\\baudio[\\s._-]*desc\\w*|\\bdescription[\\s._-]*audio|\\bvisual[\\s._-]*impair\\w*|\\bmalvoyant\\w*|\\bnon[\\s._-]*voyant\\w*|\\bdvs\\b|\\bvf[\\s._-]*ad\\b|\\bfrench[\\s._-]*ad\\b|\\bfr[\\s._-]*ad\\b|\\bad[\\s._-]*(?:fr|vf|vff|fre|fra)\\b|\\(ad\\)|\\[ad\\]|\\b-\\s*ad\\b|\\bad\\s*-)",
        RegexOption.IGNORE_CASE
    )

    private val frRegex = Regex(
        "(?:\\bfr\\b|\\bfre\\b|\\bfra\\b|\\bfrench\\b|\\bfran[cç]ais\\b|\\bvf\\b|\\bvff\\b|\\bvfi\\b|\\bvfb\\b|\\btruefrench\\b|\\bquebec\\b|\\bvq\\b)",
        RegexOption.IGNORE_CASE
    )

    fun prewarmFrenchAudioDescAsync(urls: List<String>) {
        if (urls.isEmpty()) return
        val targets = urls.take(10)
        scanPool.execute {
            for (u in targets) {
                if (urlCache.containsKey(u) || negativeCache.containsKey(u)) continue
                try {
                    probeSingleUrl(u)
                } catch (_: Exception) {}
            }
        }
    }

    fun findFrenchAudioDescBlocking(urls: List<String>): AudioDescMatch? {
        if (urls.isEmpty()) return null
        val list = urls.take(14)
        // Vérification instantanée du cache local d'abord
        for (i in list.indices) {
            urlCache[list[i]]?.let { (audioIdx, lbl) ->
                return AudioDescMatch(i, audioIdx, lbl)
            }
        }

        val tasks = list.mapIndexed { idx, u ->
            Callable {
                val res = probeSingleUrl(u)
                if (res != null) AudioDescMatch(idx, res.first, res.second) else null
            }
        }
        return try {
            val futures = scanPool.invokeAll(tasks, 14, TimeUnit.SECONDS)
            for (f in futures) {
                if (!f.isCancelled) {
                    val m = try { f.get() } catch (_: Exception) { null }
                    if (m != null) return m
                }
            }
            null
        } catch (_: Exception) {
            null
        }
    }

    private fun probeSingleUrl(url: String): Pair<Int, String>? {
        urlCache[url]?.let { return it }
        negativeCache[url]?.let { ts ->
            if (System.currentTimeMillis() - ts < 600_000L) return null
        }
        val req = Request.Builder()
            .url(url)
            .header("User-Agent", "Mozilla/5.0")
            .header("Range", "bytes=0-262143")
            .build()
        val data = try {
            http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return null
                resp.body?.bytes()
            }
        } catch (_: Exception) {
            null
        } ?: return null

        if (data.size < 64) return null
        val match = if (
            (data[0].toInt() and 0xFF) == 0x1A &&
            (data[1].toInt() and 0xFF) == 0x45 &&
            (data[2].toInt() and 0xFF) == 0xDF &&
            (data[3].toInt() and 0xFF) == 0xA3
        ) {
            scanEbmlTracksForFrenchAd(data)
        } else {
            scanMp4TracksForFrenchAd(data)
        }

        if (match != null) {
            urlCache[url] = match
        } else {
            negativeCache[url] = System.currentTimeMillis()
        }
        return match
    }

    private class Cursor(var pos: Int)

    private fun readEbmlId(buf: ByteArray, cur: Cursor, end: Int): Long {
        if (cur.pos >= end) return -1L
        val first = buf[cur.pos].toInt() and 0xFF
        var len = 0
        var mask = 0x80
        while (mask > 0 && len < 4) {
            len++
            if ((first and mask) != 0) break
            mask = mask shr 1
        }
        if (len == 0 || cur.pos + len > end) return -1L
        var v = 0L
        for (i in 0 until len) v = (v shl 8) or (buf[cur.pos + i].toInt() and 0xFF).toLong()
        cur.pos += len
        return v
    }

    private fun readEbmlSize(buf: ByteArray, cur: Cursor, end: Int): Long {
        if (cur.pos >= end) return -1L
        val first = buf[cur.pos].toInt() and 0xFF
        var len = 0
        var mask = 0x80
        while (mask > 0 && len < 8) {
            len++
            if ((first and mask) != 0) break
            mask = mask shr 1
        }
        if (len == 0 || cur.pos + len > end) return -1L
        var v = (first and (mask - 1)).toLong()
        for (i in 1 until len) v = (v shl 8) or (buf[cur.pos + i].toInt() and 0xFF).toLong()
        cur.pos += len
        return v
    }

    private fun scanEbmlTracksForFrenchAd(data: ByteArray): Pair<Int, String>? {
        var tracksPos = -1
        for (i in 0 until data.size - 4) {
            if ((data[i].toInt() and 0xFF) == 0x16 &&
                (data[i + 1].toInt() and 0xFF) == 0x54 &&
                (data[i + 2].toInt() and 0xFF) == 0xAE &&
                (data[i + 3].toInt() and 0xFF) == 0x6B
            ) {
                tracksPos = i + 4
                break
            }
        }
        if (tracksPos < 0) return null
        val cur = Cursor(tracksPos)
        val tracksSize = readEbmlSize(data, cur, data.size)
        if (tracksSize < 0) return null
        val tracksEnd = minOf(data.size.toLong(), cur.pos.toLong() + tracksSize).toInt()

        var audioIdx = 0
        while (cur.pos < tracksEnd) {
            val id = readEbmlId(data, cur, tracksEnd)
            if (id < 0) break
            val sz = readEbmlSize(data, cur, tracksEnd)
            if (sz < 0) break
            val childEnd = minOf(tracksEnd.toLong(), cur.pos.toLong() + sz).toInt()
            if (id == 0xAEL) { // TrackEntry
                var trackType = 0
                var lang = ""
                var name = ""
                var visualImpaired = false
                val tc = Cursor(cur.pos)
                while (tc.pos < childEnd) {
                    val cid = readEbmlId(data, tc, childEnd)
                    if (cid < 0) break
                    val csz = readEbmlSize(data, tc, childEnd)
                    if (csz < 0) break
                    val valEnd = minOf(childEnd.toLong(), tc.pos.toLong() + csz).toInt()
                    val valLen = valEnd - tc.pos
                    when (cid) {
                        0x83L -> if (valLen in 1..4) {
                            var v = 0
                            for (k in tc.pos until valEnd) v = (v shl 8) or (data[k].toInt() and 0xFF)
                            trackType = v
                        }
                        0x22B59CL, 0x22B59DL -> if (valLen in 1..63) {
                            val s = String(data, tc.pos, valLen, Charsets.UTF_8).trim('\u0000', ' ')
                            if (s.isNotEmpty()) lang = s
                        }
                        0x536EL -> if (valLen in 1..255) {
                            name = String(data, tc.pos, valLen, Charsets.UTF_8).trim('\u0000', ' ')
                        }
                        0x55ADL -> {
                            for (k in tc.pos until valEnd) if (data[k].toInt() != 0) visualImpaired = true
                        }
                    }
                    tc.pos = valEnd
                }
                if (trackType == 2) { // Audio
                    val meta = "$lang $name"
                    val isFr = frRegex.containsMatchIn(meta)
                    val isAd = visualImpaired || adRegex.containsMatchIn(name)
                    if (isFr && isAd) {
                        return audioIdx to (name.ifBlank { "Français (AD)" })
                    }
                    audioIdx++
                }
            }
            cur.pos = childEnd
        }
        return null
    }

    private fun scanMp4TracksForFrenchAd(data: ByteArray): Pair<Int, String>? {
        val ascii = String(data, Charsets.ISO_8859_1)
        var idx = ascii.indexOf("trak")
        var audioIdx = 0
        while (idx >= 0) {
            val next = ascii.indexOf("trak", idx + 4)
            val end = if (next > 0) minOf(next, idx + 8192) else minOf(ascii.length, idx + 8192)
            val chunk = ascii.substring(idx, end)
            if (chunk.contains("soun")) {
                val isAd = adRegex.containsMatchIn(chunk) || chunk.contains("describes-video", ignoreCase = true)
                val isFr = frRegex.containsMatchIn(chunk)
                if (isAd && isFr) return audioIdx to "Français (AD)"
                audioIdx++
            }
            idx = ascii.indexOf("trak", idx + 4)
        }
        return null
    }
}
