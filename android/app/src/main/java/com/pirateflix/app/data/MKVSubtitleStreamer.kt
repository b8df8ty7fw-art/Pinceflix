package com.pirateflix.app.data

import android.os.Handler
import android.os.Looper
import okhttp3.Call
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.ByteArrayOutputStream
import java.nio.charset.Charset
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.zip.Inflater

data class MkvSubtitleTrackInfo(
    val trackNumber: Int,
    val codecId: String,
    val language: String,
    val name: String,
    val isForced: Boolean,
    val compAlgo: Int?,
    val compPrefix: ByteArray
) {
    val isFrench: Boolean
        get() {
            val l = language.lowercase()
            val n = name.lowercase()
            val frLang = l == "fr" || l == "fre" || l == "fra" || l.startsWith("fr-")
            val frName = n.contains("french") || n.contains("français") || n.contains("francais") ||
                n.contains("vff") || n.contains("truefrench") || n.contains("vf")
            return (frLang || frName) && !n.contains("comment")
        }

    val isEffectivelyForced: Boolean
        get() {
            if (isForced) return true
            val n = name.lowercase()
            return listOf("forced", "forc", "signs", "songs", "panneau", "chanson", "texte", "ecrit", "écrit")
                .any { n.contains(it) }
        }
}

/**
 * Extracteur Matroska/MKV en streaming pur Kotlin (portage exact de MKVSubtitleStreamer.swift) :
 * - Tourne directement sur le Chromecast/Android (zéro blocage IP AllDebrid, < 2 Mo RAM)
 * - Extrait les pistes sous-titres texte (S_TEXT/UTF8, S_TEXT/ASS, S_TEXT/SSA, S_TEXT/WEBVTT)
 *   plusieurs minutes EN AVANCE sur la lecture ExoPlayer pour précharger et pré-décoder la Voix HD !
 */
class MKVSubtitleStreamer {
    private val mainHandler = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor { r ->
        Thread(r, "PirateFlix-MKVSubStreamer").apply {
            priority = Thread.NORM_PRIORITY - 1
            isDaemon = true
        }
    }
    private val client = OkHttpClient.Builder()
        .connectTimeout(15, TimeUnit.SECONDS)
        .readTimeout(30, TimeUnit.SECONDS)
        .followRedirects(true)
        .followSslRedirects(true)
        .build()

    @Volatile
    private var isStopped = true
    @Volatile
    private var activeCall: Call? = null

    private var buf = ByteArray(131072)
    private var bufLen = 0
    private var skipBytesRemaining = 0L
    private var enteredSegment = false
    private var timecodeScale = 1_000_000L
    private var currentClusterTimecode = 0L
    private var subTracksByNumber: Map<Int, MkvSubtitleTrackInfo> = emptyMap()
    private var nextCueId = 0
    private val pendingBatches = HashMap<Int, MutableList<SubtitleCue>>()
    private var lastFlushMs = 0L
    private var totalDecodedCues = 0

    private var onTracksCb: ((List<MkvSubtitleTrackInfo>) -> Unit)? = null
    private var onBatchCb: ((Int, List<SubtitleCue>) -> Unit)? = null
    private var onFinishedCb: ((Int) -> Unit)? = null

    fun start(
        url: String,
        onTracks: (List<MkvSubtitleTrackInfo>) -> Unit,
        onBatch: (Int, List<SubtitleCue>) -> Unit,
        onFinished: (Int) -> Unit
    ) {
        stop()
        if (!url.startsWith("http://") && !url.startsWith("https://")) return
        isStopped = false
        onTracksCb = onTracks
        onBatchCb = onBatch
        onFinishedCb = onFinished

        worker.execute {
            resetParserState()
            val req = Request.Builder()
                .url(url)
                .header("User-Agent", "Mozilla/5.0")
                .build()
            val call = client.newCall(req)
            activeCall = call
            try {
                call.execute().use { resp ->
                    if (!resp.isSuccessful || isStopped) return@use
                    val body = resp.body ?: return@use
                    val stream = body.byteStream()
                    val chunk = ByteArray(65536)
                    while (!isStopped) {
                        val n = stream.read(chunk)
                        if (n <= 0) break
                        feedBytes(chunk, n)
                    }
                    if (!isStopped) {
                        processBuffer()
                        flushBatches(force = true)
                    }
                }
            } catch (_: Exception) {
                // Annulé ou flux non-MKV
            } finally {
                if (!isStopped) {
                    val total = totalDecodedCues
                    val cb = onFinishedCb
                    mainHandler.post { cb?.invoke(total) }
                }
            }
        }
    }

    fun stop() {
        isStopped = true
        try { activeCall?.cancel() } catch (_: Exception) {}
        activeCall = null
        onTracksCb = null
        onBatchCb = null
        onFinishedCb = null
    }

    fun release() {
        stop()
        try { worker.shutdownNow() } catch (_: Exception) {}
    }

    private fun resetParserState() {
        bufLen = 0
        skipBytesRemaining = 0L
        enteredSegment = false
        timecodeScale = 1_000_000L
        currentClusterTimecode = 0L
        subTracksByNumber = emptyMap()
        nextCueId = 0
        pendingBatches.clear()
        lastFlushMs = System.currentTimeMillis()
        totalDecodedCues = 0
    }

    private fun feedBytes(src: ByteArray, count: Int) {
        var off = 0
        var len = count
        if (skipBytesRemaining > 0L) {
            val drop = minOf(len.toLong(), skipBytesRemaining).toInt()
            skipBytesRemaining -= drop.toLong()
            off += drop
            len -= drop
            if (len <= 0) return
        }
        ensureCapacity(bufLen + len)
        System.arraycopy(src, off, buf, bufLen, len)
        bufLen += len
        processBuffer()
        flushBatches(force = false)
    }

    private fun ensureCapacity(needed: Int) {
        if (needed <= buf.size) return
        var newCap = buf.size
        while (newCap < needed) newCap = maxOf(newCap * 2, needed)
        // Garde-fou RAM (max 10 Mo)
        if (newCap > 10_000_000) {
            bufLen = 0
            return
        }
        buf = buf.copyOf(newCap)
    }

    private fun processBuffer() {
        var offset = 0
        val count = bufLen

        // Vérifier la magie EBML (0x1A 0x45 0xDF 0xA3) au tout début : si c'est un MP4/HLS, arrêter immédiatement
        if (!enteredSegment && count >= 4 && offset == 0) {
            if (!(buf[0] == 0x1A.toByte() && buf[1] == 0x45.toByte() && buf[2] == 0xDF.toByte() && buf[3] == 0xA3.toByte())) {
                isStopped = true
                try { activeCall?.cancel() } catch (_: Exception) {}
                return
            }
        }

        while (offset + 2 <= count && !isStopped) {
            val idRes = readVInt(buf, offset, count, keepMarker = true) ?: break
            val eid = idRes.first
            val afterId = idRes.second
            val sizeRes = readDataSize(buf, afterId, count) ?: break
            val elemSize = sizeRes.first
            val afterSize = sizeRes.second
            val isUnknown = sizeRes.third

            // Conteneurs Segment & Cluster : on descend directement dedans
            if (eid == 0x18538067L) { // Segment
                enteredSegment = true
                offset = afterSize
                continue
            }
            if (eid == 0x1F43B675L) { // Cluster
                offset = afterSize
                continue
            }
            if (isUnknown) {
                offset = afterSize
                continue
            }

            val available = (count - afterSize).toLong()
            val isUseful =
                eid == 0x1549A966L || // Info
                eid == 0x1654AE6BL || // Tracks
                eid == 0xE7L ||       // Cluster Timecode
                eid == 0xA0L ||       // BlockGroup
                (eid == 0xA3L && subTracksByNumber.isNotEmpty() && elemSize <= 65536L)

            if (!isUseful || elemSize > 8_000_000L || elemSize < 0L) {
                if (available >= elemSize) {
                    offset = afterSize + elemSize.toInt()
                    continue
                } else {
                    skipBytesRemaining = elemSize - available
                    offset = count
                    break
                }
            }

            // Pour SimpleBlock, sauter immédiatement la vidéo/audio dès 2 octets lus
            if (eid == 0xA3L && available >= 2L) {
                val trRes = readVInt(buf, afterSize, count, keepMarker = false)
                if (trRes != null && !subTracksByNumber.containsKey(trRes.first.toInt())) {
                    if (available >= elemSize) {
                        offset = afterSize + elemSize.toInt()
                        continue
                    } else {
                        skipBytesRemaining = elemSize - available
                        offset = count
                        break
                    }
                }
            }

            if (available < elemSize) break

            val elemEnd = afterSize + elemSize.toInt()
            when (eid) {
                0x1549A966L -> parseInfo(buf, afterSize, elemEnd)
                0x1654AE6BL -> parseTracks(buf, afterSize, elemEnd)
                0xE7L -> currentClusterTimecode = readUInt(buf, afterSize, elemEnd - afterSize)
                0xA0L -> parseBlockGroup(buf, afterSize, elemEnd)
                0xA3L -> parseBlockPayload(buf, afterSize, elemEnd, durationTicks = null)
            }
            offset = elemEnd
        }

        if (offset > 0) {
            val remaining = bufLen - offset
            if (remaining > 0) {
                System.arraycopy(buf, offset, buf, 0, remaining)
                bufLen = remaining
            } else {
                bufLen = 0
            }
        }
    }

    private fun parseInfo(data: ByteArray, start: Int, end: Int) {
        var p = start
        while (p < end) {
            val idR = readVInt(data, p, end, keepMarker = true) ?: break
            val szR = readDataSize(data, idR.second, end) ?: break
            val elemEnd = minOf(end, szR.second + szR.first.toInt())
            if (idR.first == 0x2AD7B1L) {
                val scale = readUInt(data, szR.second, elemEnd - szR.second)
                if (scale > 0L) timecodeScale = scale
            }
            p = elemEnd
        }
    }

    private fun parseTracks(data: ByteArray, start: Int, end: Int) {
        val discovered = mutableListOf<MkvSubtitleTrackInfo>()
        var p = start
        while (p < end) {
            val idR = readVInt(data, p, end, keepMarker = true) ?: break
            val szR = readDataSize(data, idR.second, end) ?: break
            val elemEnd = minOf(end, szR.second + szR.first.toInt())
            if (idR.first == 0xAEL) {
                parseTrackEntry(data, szR.second, elemEnd)?.let { discovered.add(it) }
            }
            p = elemEnd
        }

        discovered.sortWith(compareBy<MkvSubtitleTrackInfo> {
            when {
                it.isFrench && !it.isEffectivelyForced -> 0
                it.isFrench -> 1
                !it.isEffectivelyForced -> 2
                else -> 3
            }
        }.thenBy { it.trackNumber })

        subTracksByNumber = discovered.associateBy { it.trackNumber }
        if (discovered.isEmpty()) {
            // Aucune piste sous-titre texte dans ce MKV -> inutile de continuer à télécharger
            isStopped = true
            try { activeCall?.cancel() } catch (_: Exception) {}
            return
        }
        val cb = onTracksCb
        val snap = discovered.toList()
        mainHandler.post { cb?.invoke(snap) }
    }

    private fun parseTrackEntry(data: ByteArray, start: Int, end: Int): MkvSubtitleTrackInfo? {
        var num = 0
        var type = 0
        var codec = ""
        var lang = "und"
        var name = ""
        var forced = false
        var compAlgo: Int? = null
        var compPrefix = ByteArray(0)

        var p = start
        while (p < end) {
            val idR = readVInt(data, p, end, keepMarker = true) ?: break
            val szR = readDataSize(data, idR.second, end) ?: break
            val te = minOf(end, szR.second + szR.first.toInt())
            when (idR.first) {
                0xD7L -> num = readUInt(data, szR.second, te - szR.second).toInt()
                0x83L -> type = readUInt(data, szR.second, te - szR.second).toInt()
                0x86L -> codec = String(data, szR.second, te - szR.second, Charsets.UTF_8)
                0x22B59CL, 0x22B59DL -> {
                    val s = String(data, szR.second, te - szR.second, Charsets.UTF_8).trim().lowercase()
                    if (s.isNotEmpty()) lang = s
                }
                0x536EL -> name = String(data, szR.second, te - szR.second, Charsets.UTF_8)
                0x55AAL -> forced = readUInt(data, szR.second, te - szR.second) != 0L
                0x6D80L -> { // ContentEncodings
                    var q = szR.second
                    while (q < te) {
                        val cidR = readVInt(data, q, te, keepMarker = true) ?: break
                        val cszR = readDataSize(data, cidR.second, te) ?: break
                        val ce = minOf(te, cszR.second + cszR.first.toInt())
                        if (cidR.first == 0x6240L) {
                            var r = cszR.second
                            while (r < ce) {
                                val xidR = readVInt(data, r, ce, keepMarker = true) ?: break
                                val xszR = readDataSize(data, xidR.second, ce) ?: break
                                val xe = minOf(ce, xszR.second + xszR.first.toInt())
                                if (xidR.first == 0x5034L) {
                                    compAlgo = 0
                                    var k = xszR.second
                                    while (k < xe) {
                                        val yidR = readVInt(data, k, xe, keepMarker = true) ?: break
                                        val yszR = readDataSize(data, yidR.second, xe) ?: break
                                        val ke = minOf(xe, yszR.second + yszR.first.toInt())
                                        if (yidR.first == 0x4254L) {
                                            compAlgo = readUInt(data, yszR.second, ke - yszR.second).toInt()
                                        } else if (yidR.first == 0x4255L) {
                                            compPrefix = data.copyOfRange(yszR.second, ke)
                                        }
                                        k = ke
                                    }
                                }
                                r = xe
                            }
                        }
                        q = ce
                    }
                }
            }
            p = te
        }

        if (type != 17) return null
        val upper = codec.uppercase()
        if (!upper.startsWith("S_TEXT/") && upper != "S_UTF8" && upper != "S_ASS" && upper != "S_SSA") {
            return null
        }
        return MkvSubtitleTrackInfo(num, codec, lang, name, forced, compAlgo, compPrefix)
    }

    private fun parseBlockGroup(data: ByteArray, start: Int, end: Int) {
        var blockStart = -1
        var blockEnd = -1
        var durationTicks: Long? = null
        var p = start
        while (p < end) {
            val idR = readVInt(data, p, end, keepMarker = true) ?: break
            val szR = readDataSize(data, idR.second, end) ?: break
            val be = minOf(end, szR.second + szR.first.toInt())
            if (idR.first == 0xA1L) {
                blockStart = szR.second
                blockEnd = be
            } else if (idR.first == 0x9BL) {
                durationTicks = readUInt(data, szR.second, be - szR.second)
            }
            p = be
        }
        if (blockStart >= 0 && blockEnd > blockStart) {
            parseBlockPayload(data, blockStart, blockEnd, durationTicks)
        }
    }

    private fun parseBlockPayload(data: ByteArray, start: Int, end: Int, durationTicks: Long?) {
        if (end - start < 4) return
        val trRes = readVInt(data, start, end, keepMarker = false) ?: return
        val trackNum = trRes.first.toInt()
        val afterTrack = trRes.second
        val track = subTracksByNumber[trackNum] ?: return
        if (afterTrack + 3 > end) return

        val hi = data[afterTrack].toInt() and 0xFF
        val lo = data[afterTrack + 1].toInt() and 0xFF
        val relTc = ((hi shl 8) or lo).toShort().toLong()
        var payload = data.copyOfRange(afterTrack + 3, end)

        when (track.compAlgo) {
            0 -> decompressZlib(payload)?.let { payload = it }
            3 -> if (track.compPrefix.isNotEmpty()) {
                val combined = ByteArray(track.compPrefix.size + payload.size)
                System.arraycopy(track.compPrefix, 0, combined, 0, track.compPrefix.size)
                System.arraycopy(payload, 0, combined, track.compPrefix.size, payload.size)
                payload = combined
            }
        }

        val rawText = try {
            String(payload, Charsets.UTF_8)
        } catch (_: Exception) {
            String(payload, Charset.forName("windows-1252"))
        }

        val upperCodec = track.codecId.uppercase()
        val isAss = upperCodec.contains("ASS") || upperCodec.contains("SSA")
        val cleaned = cleanMkvText(rawText, isAss)
        if (cleaned.isEmpty()) return

        val scaleMs = timecodeScale.toDouble() / 1_000_000.0
        val absTicks = maxOf(0L, currentClusterTimecode + relTc)
        val startMs = (absTicks * scaleMs).toLong()
        val durMs = if (durationTicks != null) maxOf(500L, (durationTicks * scaleMs).toLong()) else 3500L

        val cue = SubtitleCue(nextCueId++, startMs, startMs + durMs, cleaned)
        totalDecodedCues++
        pendingBatches.getOrPut(trackNum) { mutableListOf() }.add(cue)
    }

    private fun flushBatches(force: Boolean) {
        if (pendingBatches.isEmpty()) return
        val now = System.currentTimeMillis()
        if (!force && (now - lastFlushMs) < 250L) return
        lastFlushMs = now
        val snapshot = pendingBatches.mapValues { it.value.toList() }
        pendingBatches.clear()
        val cb = onBatchCb ?: return
        mainHandler.post {
            for ((trackNum, batch) in snapshot) {
                cb.invoke(trackNum, batch)
            }
        }
    }

    private fun cleanMkvText(raw: String, isAss: Boolean): String {
        var s = raw
        if (isAss) {
            val parts = s.split(",", limit = 9)
            if (parts.size == 9) s = parts[8]
        }
        return SubtitleParser.cleanSubtitleText(s.replace("\\h", " "))
    }

    private fun decompressZlib(input: ByteArray): ByteArray? {
        if (input.size <= 2) return null
        val inflater = Inflater()
        return try {
            inflater.setInput(input)
            val out = ByteArrayOutputStream(input.size * 4)
            val tmp = ByteArray(2048)
            while (!inflater.finished()) {
                val n = inflater.inflate(tmp)
                if (n == 0) {
                    if (inflater.needsInput() || inflater.needsDictionary()) break
                } else {
                    out.write(tmp, 0, n)
                }
            }
            out.toByteArray().takeIf { it.isNotEmpty() }
        } catch (_: Exception) {
            null
        } finally {
            inflater.end()
        }
    }

    private fun readVInt(data: ByteArray, pos: Int, end: Int, keepMarker: Boolean): Pair<Long, Int>? {
        if (pos >= end) return null
        val b0 = data[pos].toInt() and 0xFF
        if (b0 == 0) return null
        var length = 1
        var mask = 0x80
        while ((b0 and mask) == 0 && length <= 8) {
            mask = mask ushr 1
            length++
        }
        if (length > 8 || pos + length > end) return null
        var value = if (keepMarker) b0.toLong() else (b0 and (mask - 1)).toLong()
        for (i in 1 until length) {
            value = (value shl 8) or (data[pos + i].toInt() and 0xFF).toLong()
        }
        return value to (pos + length)
    }

    private fun readDataSize(data: ByteArray, pos: Int, end: Int): Triple<Long, Int, Boolean>? {
        if (pos >= end) return null
        val b0 = data[pos].toInt() and 0xFF
        if (b0 == 0) return null
        var length = 1
        var mask = 0x80
        while ((b0 and mask) == 0 && length <= 8) {
            mask = mask ushr 1
            length++
        }
        if (length > 8 || pos + length > end) return null
        var value = (b0 and (mask - 1)).toLong()
        for (i in 1 until length) {
            value = (value shl 8) or (data[pos + i].toInt() and 0xFF).toLong()
        }
        val allOnes = (1L shl (7 * length)) - 1L
        val isUnknown = (value == allOnes)
        return Triple(value, pos + length, isUnknown)
    }

    private fun readUInt(data: ByteArray, start: Int, length: Int): Long {
        if (length <= 0 || start + length > data.size) return 0L
        var v = 0L
        for (i in 0 until minOf(length, 8)) {
            v = (v shl 8) or (data[start + i].toInt() and 0xFF).toLong()
        }
        return v
    }
}
