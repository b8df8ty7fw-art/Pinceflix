package com.pirateflix.app.data

import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okio.ByteString
import java.io.ByteArrayOutputStream
import java.security.SecureRandom
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.floor
import kotlin.math.roundToInt

/**
 * Client natif direct Microsoft Edge Neural TTS v2 (0 serveur cloud, 0 quota, 100 % gratuit & illimité).
 * Implémente exactement le protocole Sec-MS-GEC v2 (CS64 + SHA-256 ajusté) + WebSocket WSS direct OkHttp.
 */
object EdgeNeuralTtsClient {
    private const val TRUSTED_CLIENT_TOKEN = "6A5AA1D4EAFF4E9FB37E23D68491D6F4"
    private const val CHROMIUM_FULL_VERSION = "143.0.3650.75"
    private const val CHROMIUM_MAJOR_VERSION = "143"
    private const val SEC_MS_GEC_VERSION = "2-$CHROMIUM_FULL_VERSION"
    private const val WSS_BASE =
        "wss://speech.platform.bing.com/consumer/speech/synthesize/readaloud/edge/v1?TrustedClientToken=$TRUSTED_CLIENT_TOKEN"
    private const val WIN_EPOCH_SEC = 11644473600L

    @Volatile
    private var clockSkewSeconds: Double = 0.0

    private val random = SecureRandom()

    private val wsClient: OkHttpClient = OkHttpClient.Builder()
        .connectTimeout(8, TimeUnit.SECONDS)
        .readTimeout(12, TimeUnit.SECONDS)
        .writeTimeout(8, TimeUnit.SECONDS)
        .build()

    private val SHA256_INITIAL = uintArrayOf(
        0x6A09E667u, 0xBB67AE85u, 0x3C6EF372u, 0xA54FF53Au,
        0x510E527Fu, 0x9B05688Cu, 0x1F83D9ABu, 0x5BE0CD19u
    )

    private val SHA256_STATE = uintArrayOf(
        0xFD9FBEA2u, 0x91243CE7u, 0xBE499094u, 0xCD2E1E0Au,
        0x6C006F49u, 0x04BD35ABu, 0xFEB0A7E4u, 0x03EFFBD2u
    )

    private val SHA256_SCHEDULE = uintArrayOf(
        0xEB24BF9Eu, 0x1558691Fu, 0xA0C09EE2u, 0x0CFA32BAu,
        0xA622EE8Cu, 0xD1DD9491u, 0xC0DD25A0u, 0xF9E70AB6u,
        0xF0C31573u, 0x7058CE4Eu, 0x7188E606u, 0x00E5AB33u,
        0xD258B060u, 0x72766564u
    )

    private val SHA256_K = uintArrayOf(
        0x428A2F98u, 0x71374491u, 0xB5C0FBCFu, 0xE9B5DBA5u, 0x3956C25Bu, 0x59F111F1u, 0x923F82A4u, 0xAB1C5ED5u,
        0xD807AA98u, 0x12835B01u, 0x243185BEu, 0x550C7DC3u, 0x72BE5D74u, 0x80DEB1FEu, 0x9BDC06A7u, 0xC19BF174u,
        0xE49B69C1u, 0xEFBE4786u, 0x0FC19DC6u, 0x240CA1CCu, 0x2DE92C6Fu, 0x4A7484AAu, 0x5CB0A9DCu, 0x76F988DAu,
        0x983E5152u, 0xA831C66Du, 0xB00327C8u, 0xBF597FC7u, 0xC6E00BF3u, 0xD5A79147u, 0x06CA6351u, 0x14292967u,
        0x27B70A85u, 0x2E1B2138u, 0x4D2C6DFCu, 0x53380D13u, 0x650A7354u, 0x766A0ABBu, 0x81C2C92Eu, 0x92722C85u,
        0xA2BFE8A1u, 0xA81A664Bu, 0xC24B8B70u, 0xC76C51A3u, 0xD192E819u, 0xD6990624u, 0xF40E3585u, 0x106AA070u,
        0x19A4C116u, 0x1E376C08u, 0x2748774Cu, 0x34B0BCB5u, 0x391C0CB3u, 0x4ED8AA4Au, 0x5B9CCA4Fu, 0x682E6FF3u,
        0x748F82EEu, 0x78A5636Fu, 0x84C87814u, 0x8CC70208u, 0x90BEFFFAu, 0xA4506CEBu, 0xBEF9A3F7u, 0xC67178F2u
    )

    private const val SHA256_ADJ: UInt = 0xC9DC06A7u
    private const val SHA256_S0_ADJ: UInt = 0x059C0B80u
    private const val SHA256_S1_ADJ: UInt = 0x000B92C0u

    private val CS64_COEFF = uintArrayOf(
        0xE82E91B1u, 0x44DE24C6u, 0x3BEB65BCu, 0xC89C5933u, 0x8D1EC211u, 0x314EF5D5u, 0xE92491B1u,
        0xF0A5B9D5u, 0x06064CF3u, 0xDA79FA60u, 0xBED20560u, 0x89F9C9F8u, 0x35FA38C6u, 0xCB49E3C6u
    )
    private val CS64_OFF = uintArrayOf(
        0xB32700D0u, 0x88DFF51Du, 0x29514038u, 0xB328CBDFu, 0xD405B4D5u, 0x26E55F3Cu, 0x607801C6u,
        0x82B2C1FBu, 0xFA51A3DAu, 0x207CC464u, 0x3C3C74F3u, 0xD2D14B61u, 0xBB04A2C1u, 0xC5626167u
    )

    private fun ror(v: UInt, n: Int): UInt = (v shr n) or (v shl (32 - n))
    private fun rol16(v: UInt): UInt = (v shl 16) or (v shr 16)
    private fun sigma0(v: UInt): UInt = ror(v, 7) xor ror(v, 18) xor (v shr 3)
    private fun sigma1(v: UInt): UInt = ror(v, 17) xor ror(v, 19) xor (v shr 10)

    private fun readBE(b: ByteArray, o: Int): UInt =
        ((b[o].toInt() and 0xFF).toUInt() shl 24) or
            ((b[o + 1].toInt() and 0xFF).toUInt() shl 16) or
            ((b[o + 2].toInt() and 0xFF).toUInt() shl 8) or
            (b[o + 3].toInt() and 0xFF).toUInt()

    private fun readLE(b: ByteArray, o: Int): UInt =
        (b[o].toInt() and 0xFF).toUInt() or
            ((b[o + 1].toInt() and 0xFF).toUInt() shl 8) or
            ((b[o + 2].toInt() and 0xFF).toUInt() shl 16) or
            ((b[o + 3].toInt() and 0xFF).toUInt() shl 24)

    private fun sha256Rounds(st: UIntArray, w: UIntArray, firstRound: Int): UIntArray {
        var a = st[0]; var b = st[1]; var c = st[2]; var d = st[3]
        var e = st[4]; var f = st[5]; var g = st[6]; var h = st[7]
        for (i in firstRound until 64) {
            val k = if (firstRound == 14 && i == 14) SHA256_ADJ else SHA256_K[i]
            val s1 = ror(e, 6) xor ror(e, 11) xor ror(e, 25)
            val ch = g xor (e and (f xor g))
            val t1 = h + s1 + ch + k + w[i]
            val s0 = ror(a, 2) xor ror(a, 13) xor ror(a, 22)
            val maj = (a and b) or (c and (a or b))
            val t2 = s0 + maj
            h = g; g = f; f = e; e = d + t1
            d = c; c = b; b = a; a = t1 + t2
        }
        return uintArrayOf(a, b, c, d, e, f, g, h)
    }

    private fun sha256Init(data: ByteArray): UIntArray {
        val w = UIntArray(64)
        w[14] = ((data[0].toInt() and 0xFF).toUInt() shl 16) or
            ((data[1].toInt() and 0xFF).toUInt() shl 8) or
            (data[2].toInt() and 0xFF).toUInt()
        w[15] = readBE(data, 3)
        for (i in 16 until 30) {
            var v = SHA256_SCHEDULE[i - 16]
            if (i - 2 >= 14) {
                val s1 = sigma1(w[i - 2])
                v += if (i == 16) (s1 xor SHA256_S1_ADJ) else s1
            }
            if (i - 7 >= 14) v += w[i - 7]
            if (i - 15 >= 14) {
                val s0 = sigma0(w[i - 15])
                v += if (i == 29) (s0 xor SHA256_S0_ADJ) else s0
            }
            w[i] = v
        }
        w[30] = sigma1(w[28]) + w[23] + sigma0(w[15]) + w[14] + SHA256_ADJ - SHA256_K[14]
        for (i in 31 until 64) {
            w[i] = sigma1(w[i - 2]) + w[i - 7] + sigma0(w[i - 15]) + w[i - 16]
        }
        val working = sha256Rounds(SHA256_STATE, w, 14)
        return UIntArray(8) { idx -> SHA256_INITIAL[idx] + working[idx] }
    }

    private fun tokenSha256Digest(data: ByteArray): ByteArray {
        val length = 57 + data.size
        val padZeros = (((55 - length) % 64) + 64) % 64
        val remLen = data.size - 7
        val padded = ByteArray(remLen + 1 + padZeros + 8)
        System.arraycopy(data, 7, padded, 0, remLen)
        padded[remLen] = 0x80.toByte()
        val bitLen = length.toLong() * 8L
        for (i in 0 until 8) {
            padded[padded.size - 1 - i] = ((bitLen ushr (i * 8)) and 0xFFL).toByte()
        }
        val state = sha256Init(data)
        val w = UIntArray(64)
        var off = 0
        while (off < padded.size) {
            for (i in 0 until 16) w[i] = readBE(padded, off + i * 4)
            for (i in 16 until 64) w[i] = sigma1(w[i - 2]) + w[i - 7] + sigma0(w[i - 15]) + w[i - 16]
            val working = sha256Rounds(state, w, 0)
            for (i in 0 until 8) state[i] = state[i] + working[i]
            off += 64
        }
        val out = ByteArray(32)
        for (i in 0 until 8) {
            val v = state[i]
            out[i * 4] = (v shr 24).toByte()
            out[i * 4 + 1] = (v shr 16).toByte()
            out[i * 4 + 2] = (v shr 8).toByte()
            out[i * 4 + 3] = v.toByte()
        }
        return out
    }

    private fun cs64Digest(data: ByteArray, digest: ByteArray): Pair<UInt, UInt> {
        val keyA = readLE(digest, 0) or 1u
        val keyB = readLE(digest, 4) or 1u
        val facA = keyA * 0x82893933u
        val facB = keyB * 0x82893933u

        val terms = ArrayList<UInt>(32)
        val offs = ArrayList<UInt>(32)
        for (i in 0 until 14) {
            terms.add(CS64_COEFF[i] * if (i % 2 == 0) facA else facB)
            offs.add(CS64_OFF[i])
        }

        val padLen = (1 + data.size + 3) and 3.inv()
        val buf = ByteArray(padLen)
        System.arraycopy(data, 0, buf, 1, data.size)
        val words = ArrayList<UInt>(padLen / 4 + 1)
        for (i in 0 until padLen / 4) words.add(readLE(buf, i * 4))
        if (words.size % 2 != 0) words.add(0u)

        for (i in words.indices) {
            val wd = words[i]
            var tm = wd * if (i % 2 == 0) keyA else keyB
            var of = rol16(wd) * if (i % 2 == 0) 0xEF0569FBu else 0xC31713DBu
            if (i == 0) {
                tm += 0xF2F90B1Au * facA
                of += 0x0B1A0000u
            }
            terms.add(tm)
            offs.add(of)
        }

        var swapAcc = 0u
        var swapLast = 0u
        var st = 0u
        var acc = 0u
        var i = 0
        while (i < terms.size) {
            val x = terms[i]
            val y = terms[i + 1]
            var t = rol16(offs[i] + x)
            var q = t * 0x76F50F34u
            swapAcc += rol16(q) * 0xC3EFEA97u + q

            t = rol16(offs[i + 1] + y)
            q = t * 0x1881CE3Cu
            swapLast = rol16(q) * 0x35BD1EC9u + q
            swapAcc += swapLast

            st = st * keyA + x
            st = rol16(st) * 0xCF98B111u
            st = rol16(st) * 0x87085B9Fu
            st = rol16(st) * 0x12CEB96Du
            st = rol16(st) * 0x257E1D83u
            acc += st

            t = st * keyB + y
            t = rol16(t) * 0xA27416F5u
            t = rol16(t) * 0xD38396FFu
            st = rol16(rol16(t) * 0x7C932B89u) * 0xBFA49F69u
            acc += st
            i += 2
        }
        return (swapLast xor st) to (swapAcc xor acc)
    }

    private fun toHexUpper(bytes: ByteArray): String {
        val hex = "0123456789ABCDEF"
        val sb = StringBuilder(bytes.size * 2)
        for (b in bytes) {
            val v = b.toInt() and 0xFF
            sb.append(hex[v ushr 4]).append(hex[v and 0x0F])
        }
        return sb.toString()
    }

    fun generateSecMsGecV2(unixSecondsOverride: Double? = null): String {
        val unix = unixSecondsOverride ?: (System.currentTimeMillis() / 1000.0 + clockSkewSeconds)
        var secs = floor(unix).toLong() + WIN_EPOCH_SEC
        secs -= secs % 300L
        val data = "${secs}0000000$TRUSTED_CLIENT_TOKEN".toByteArray(Charsets.US_ASCII)
        val digest = tokenSha256Digest(data)
        val (lo, hi) = cs64Digest(data, digest)
        val csBytes = byteArrayOf(
            lo.toByte(), (lo shr 8).toByte(), (lo shr 16).toByte(), (lo shr 24).toByte(),
            hi.toByte(), (hi shr 8).toByte(), (hi shr 16).toByte(), (hi shr 24).toByte()
        )
        return "${toHexUpper(csBytes)}-${toHexUpper(digest)}"
    }

    private fun randomMuid(): String {
        val b = ByteArray(16)
        random.nextBytes(b)
        return toHexUpper(b)
    }

    private fun jsUtcTimestamp(): String {
        val fmt = SimpleDateFormat("EEE MMM dd yyyy HH:mm:ss", Locale.US)
        fmt.timeZone = TimeZone.getTimeZone("UTC")
        return "${fmt.format(Date())} GMT+0000 (Coordinated Universal Time)"
    }

    private fun escapeXml(s: String): String = s
        .replace("&", "&amp;")
        .replace("<", "&lt;")
        .replace(">", "&gt;")
        .replace("\"", "&quot;")
        .replace("'", "&apos;")

    private fun adjustClockSkewFromHeader(dateHeader: String?) {
        if (dateHeader.isNullOrBlank()) return
        try {
            val fmt = SimpleDateFormat("EEE, dd MMM yyyy HH:mm:ss zzz", Locale.US)
            fmt.timeZone = TimeZone.getTimeZone("GMT")
            val parsed = fmt.parse(dateHeader) ?: return
            val serverSec = parsed.time / 1000.0
            val localSec = System.currentTimeMillis() / 1000.0
            clockSkewSeconds = serverSec - localSec
        } catch (_: Exception) {}
    }

    /**
     * Synthétise le texte en MP3 (24 kHz 48 kbps) directement via Microsoft Edge Neural TTS v2.
     * Retourne null uniquement si le réseau bloque Microsoft (bascule alors vers le repli).
     */
    fun synthesizeBlocking(text: String, voice: String = "fr-FR-HenriNeural", rate: Float = 1.0f): ByteArray? {
        val clean = text.trim().take(360)
        if (clean.isEmpty()) return null
        val safeVoice = voice.trim().ifEmpty { "fr-FR-HenriNeural" }
        val pct = ((rate.coerceIn(0.5f, 2.0f) - 1.0f) * 100f).roundToInt()
        val rateStr = if (pct >= 0) "+$pct%" else "$pct%"

        for (attempt in 0..1) {
            val connId = UUID.randomUUID().toString().replace("-", "")
            val gec = generateSecMsGecV2()
            val url = "$WSS_BASE&ConnectionId=$connId&Sec-MS-GEC=$gec&Sec-MS-GEC-Version=$SEC_MS_GEC_VERSION"
            val req = Request.Builder()
                .url(url)
                .header("Pragma", "no-cache")
                .header("Cache-Control", "no-cache")
                .header("Origin", "chrome-extension://jdiccldimpdaibmpdkjnbmckianbfold")
                .header(
                    "User-Agent",
                    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/$CHROMIUM_MAJOR_VERSION.0.0.0 Safari/537.36 Edg/$CHROMIUM_MAJOR_VERSION.0.0.0"
                )
                .header("Accept-Language", "en-US,en;q=0.9")
                .header("Cookie", "muid=${randomMuid()};")
                .build()

            val mp3 = ByteArrayOutputStream(16384)
            val latch = CountDownLatch(1)
            var shouldRetryClockSkew = false

            val ws = wsClient.newWebSocket(req, object : WebSocketListener() {
                override fun onOpen(webSocket: WebSocket, response: Response) {
                    val ts = jsUtcTimestamp()
                    val cfgMsg =
                        "X-Timestamp:$ts\r\n" +
                            "Content-Type:application/json; charset=utf-8\r\n" +
                            "Path:speech.config\r\n\r\n" +
                            "{\"context\":{\"synthesis\":{\"audio\":{\"metadataoptions\":{\"sentenceBoundaryEnabled\":\"false\",\"wordBoundaryEnabled\":\"false\"},\"outputFormat\":\"audio-24khz-48kbitrate-mono-mp3\"}}}}\r\n"
                    val reqId = UUID.randomUUID().toString().replace("-", "")
                    val ssml =
                        "<speak version='1.0' xmlns='http://www.w3.org/2001/10/synthesis' xml:lang='fr-FR'>" +
                            "<voice name='${escapeXml(safeVoice)}'>" +
                            "<prosody pitch='+0Hz' rate='$rateStr' volume='+0%'>${escapeXml(clean)}</prosody>" +
                            "</voice></speak>"
                    val ssmlMsg =
                        "X-RequestId:$reqId\r\n" +
                            "Content-Type:application/ssml+xml\r\n" +
                            "X-Timestamp:${ts}Z\r\n" +
                            "Path:ssml\r\n\r\n" +
                            ssml
                    webSocket.send(cfgMsg)
                    webSocket.send(ssmlMsg)
                }

                override fun onMessage(webSocket: WebSocket, text: String) {
                    if (text.contains("Path:turn.end", ignoreCase = true)) {
                        webSocket.close(1000, "done")
                        latch.countDown()
                    }
                }

                override fun onMessage(webSocket: WebSocket, bytes: ByteString) {
                    val raw = bytes.toByteArray()
                    if (raw.size < 2) return
                    val hdrLen = ((raw[0].toInt() and 0xFF) shl 8) or (raw[1].toInt() and 0xFF)
                    if (hdrLen + 2 <= raw.size) {
                        val hdr = String(raw, 2, hdrLen, Charsets.US_ASCII)
                        if (hdr.contains("Path:audio", ignoreCase = true)) {
                            val payloadLen = raw.size - (hdrLen + 2)
                            if (payloadLen > 0) {
                                synchronized(mp3) { mp3.write(raw, hdrLen + 2, payloadLen) }
                            }
                        }
                    }
                }

                override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                    if (response != null && response.code == 403 && attempt == 0) {
                        adjustClockSkewFromHeader(response.header("Date"))
                        shouldRetryClockSkew = true
                    }
                    latch.countDown()
                }

                override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                    latch.countDown()
                }
            })

            val completed = latch.await(10, TimeUnit.SECONDS)
            if (!completed) {
                try { ws.cancel() } catch (_: Exception) {}
            }
            val result = synchronized(mp3) { mp3.toByteArray() }
            if (result.size >= 128) return result
            if (!shouldRetryClockSkew) break
        }
        return null
    }
}
