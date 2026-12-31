package com.pirateflix.app.data

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Color
import com.google.zxing.BarcodeFormat
import com.google.zxing.EncodeHintType
import com.google.zxing.qrcode.QRCodeWriter
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.net.URLEncoder

object QRCodeHelper {
    fun generate(text: String, sizePx: Int = 420): Bitmap? = try {
        val hints = mapOf(EncodeHintType.MARGIN to 2)
        val matrix = QRCodeWriter().encode(text, BarcodeFormat.QR_CODE, sizePx, sizePx, hints)
        val bmp = Bitmap.createBitmap(sizePx, sizePx, Bitmap.Config.ARGB_8888)
        for (x in 0 until sizePx) {
            for (y in 0 until sizePx) {
                bmp.setPixel(x, y, if (matrix[x, y]) Color.BLACK else Color.WHITE)
            }
        }
        bmp
    } catch (_: Exception) { null }
}

data class TrackerPlaybackItem(
    val contentId: String,
    val contentType: String,
    val title: String,
    val season: Int?,
    val episode: Int?,
    val progressPercent: Double,
    val updatedAtMs: Long
)

class TrackerSyncService(context: Context) {
    private val prefs = context.getSharedPreferences("pinceflix_trackers_v1", Context.MODE_PRIVATE)
    private val jsonType = "application/json; charset=utf-8".toMediaType()
    private val traktAuth = "https://auth.trakt.tv"
    private val traktApi = "https://api.trakt.tv"
    private val simklApi = "https://api.simkl.com"

    fun loadTraktUsername(profileId: String?): String? = prefs.getString("trakt_user_${profileId ?: "default"}", null)
    fun loadTraktToken(profileId: String?): String? = prefs.getString("trakt_tok_${profileId ?: "default"}", null)
    fun saveTraktSession(profileId: String?, accessToken: String?, username: String?) {
        val k = profileId ?: "default"
        if (accessToken == null) prefs.edit().remove("trakt_tok_$k").remove("trakt_user_$k").apply()
        else prefs.edit().putString("trakt_tok_$k", accessToken).putString("trakt_user_$k", username ?: "Trakt").apply()
    }

    fun loadSimklUsername(profileId: String?): String? = prefs.getString("simkl_user_${profileId ?: "default"}", null)
    fun loadSimklToken(profileId: String?): String? = prefs.getString("simkl_tok_${profileId ?: "default"}", null)
    fun saveSimklSession(profileId: String?, accessToken: String?, username: String?) {
        val k = profileId ?: "default"
        if (accessToken == null) prefs.edit().remove("simkl_tok_$k").remove("simkl_user_$k").apply()
        else prefs.edit().putString("simkl_tok_$k", accessToken).putString("simkl_user_$k", username ?: "Simkl").apply()
    }

    suspend fun startTraktQR(clientId: String): Result<QRLoginSession> = withContext(Dispatchers.IO) {
        try {
            val cid = clientId.trim()
            if (cid.isEmpty()) throw Exception("Client ID Trakt manquant.")
            val req = Request.Builder()
                .url("$traktAuth/oauth/device/code")
                .header("trakt-api-version", "2")
                .header("trakt-api-key", cid)
                .post(JSONObject().put("client_id", cid).toString().toRequestBody(jsonType))
                .build()
            StremioClient.http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) throw Exception("Trakt refusé (HTTP ${resp.code})")
                val o = JSONObject(resp.body?.string().orEmpty())
                val uc = o.getString("user_code")
                val vu = o.optString("verification_url", "https://trakt.tv/activate")
                val sep = if (vu.contains("?")) "&" else "?"
                Result.success(
                    QRLoginSession(
                        provider = "trakt",
                        deviceCode = o.getString("device_code"),
                        userCode = uc,
                        verificationURI = vu,
                        qrURL = "$vu${sep}code=${URLEncoder.encode(uc, "UTF-8")}",
                        intervalSeconds = maxOf(4, o.optInt("interval", 5)),
                        expiresAtMs = System.currentTimeMillis() + o.optLong("expires_in", 600L) * 1000L
                    )
                )
            }
        } catch (e: Exception) { Result.failure(e) }
    }

    suspend fun pollTraktQR(qr: QRLoginSession, clientId: String, clientSecret: String, profileId: String?): String = withContext(Dispatchers.IO) {
        try {
            val cid = clientId.trim(); val csec = clientSecret.trim()
            val req = Request.Builder()
                .url("$traktAuth/oauth/device/token")
                .header("trakt-api-version", "2")
                .header("trakt-api-key", cid)
                .post(JSONObject().put("code", qr.deviceCode).put("client_id", cid).put("client_secret", csec).toString().toRequestBody(jsonType))
                .build()
            StremioClient.http.newCall(req).execute().use { resp ->
                when (resp.code) {
                    in 200..299 -> {
                        val tok = JSONObject(resp.body?.string().orEmpty()).getString("access_token")
                        var uname = "Compte Trakt"
                        try {
                            val uReq = Request.Builder().url("$traktApi/users/settings")
                                .header("trakt-api-version", "2").header("trakt-api-key", cid)
                                .header("Authorization", "Bearer $tok").build()
                            StremioClient.http.newCall(uReq).execute().use { ur ->
                                if (ur.isSuccessful) {
                                    val u = JSONObject(ur.body?.string().orEmpty()).optJSONObject("user")
                                    uname = u?.optString("username")?.takeIf { it.isNotBlank() } ?: u?.optString("name")?.takeIf { it.isNotBlank() } ?: uname
                                }
                            }
                        } catch (_: Exception) {}
                        saveTraktSession(profileId, tok, uname)
                        "approved:$uname"
                    }
                    404, 410 -> "expired"
                    418 -> "denied"
                    else -> "pending"
                }
            }
        } catch (_: Exception) { "pending" }
    }

    suspend fun startSimklQR(clientId: String): Result<QRLoginSession> = withContext(Dispatchers.IO) {
        try {
            val cid = clientId.trim()
            if (cid.isEmpty()) throw Exception("Client ID Simkl manquant.")
            val formType = "application/x-www-form-urlencoded".toMediaType()
            // 1) Simkl OAuth 2.0 Device Flow (RFC 8628 — apps Simkl 2025/2026)
            val v2Body = "client_id=${URLEncoder.encode(cid, "UTF-8")}&scope=${URLEncoder.encode("media:read media:write", "UTF-8")}"
            val v2Req = Request.Builder()
                .url("$simklApi/oauth2/device")
                .header("Accept", "application/json")
                .header("Cache-Control", "no-cache, no-store")
                .header("User-Agent", "PirateFlix/6.0.0")
                .post(v2Body.toRequestBody(formType))
                .build()
            StremioClient.http.newCall(v2Req).execute().use { v2Resp ->
                if (v2Resp.isSuccessful) {
                    val o = JSONObject(v2Resp.body?.string().orEmpty())
                    val uc = o.optString("user_code")
                    if (uc.isNotBlank()) {
                        val dc = o.optString("device_code", uc)
                        val vu = o.optString("verification_uri").ifBlank { o.optString("verification_url", "https://simkl.com/pin") }
                        val complete = o.optString("verification_uri_complete")
                        val sep = if (vu.contains("?")) "&" else "?"
                        return@withContext Result.success(
                            QRLoginSession(
                                provider = "simkl_v2",
                                deviceCode = dc,
                                userCode = uc,
                                verificationURI = vu,
                                qrURL = complete.ifBlank { "$vu${sep}code=${URLEncoder.encode(uc, "UTF-8")}" },
                                intervalSeconds = maxOf(5, o.optInt("interval", 5)),
                                expiresAtMs = System.currentTimeMillis() + o.optLong("expires_in", 900L) * 1000L
                            )
                        )
                    }
                }
            }
            // 2) Repli automatique vers Simkl PIN V1 pour anciens Client ID
            val u = "$simklApi/oauth/pin?client_id=${URLEncoder.encode(cid, "UTF-8")}&redirect=urn:ietf:wg:oauth:2.0:oob&app-name=pinceflix&app-version=3.21.0"
            val req = Request.Builder().url(u).header("User-Agent", "PirateFlix/6.0.0").build()
            StremioClient.http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) throw Exception("Simkl refusé (HTTP ${resp.code}) — vérifiez votre Client ID sur simkl.com/settings/developer")
                val o = JSONObject(resp.body?.string().orEmpty())
                val uc = o.getString("user_code")
                val vu = o.optString("verification_url").ifBlank { o.optString("verification_uri", "https://simkl.com/pin") }
                val sep = if (vu.contains("?")) "&" else "?"
                Result.success(
                    QRLoginSession(
                        provider = "simkl",
                        deviceCode = o.optString("device_code", uc),
                        userCode = uc,
                        verificationURI = vu,
                        qrURL = "$vu${sep}code=${URLEncoder.encode(uc, "UTF-8")}",
                        intervalSeconds = maxOf(4, o.optInt("interval", 5)),
                        expiresAtMs = System.currentTimeMillis() + o.optLong("expires_in", 900L) * 1000L
                    )
                )
            }
        } catch (e: Exception) { Result.failure(e) }
    }

    suspend fun pollSimklQR(qr: QRLoginSession, clientId: String, profileId: String?): String = withContext(Dispatchers.IO) {
        try {
            val cid = clientId.trim()
            if (qr.provider == "simkl_v2") {
                val formType = "application/x-www-form-urlencoded".toMediaType()
                val body = "grant_type=${URLEncoder.encode("urn:ietf:params:oauth:grant-type:device_code", "UTF-8")}&client_id=${URLEncoder.encode(cid, "UTF-8")}&device_code=${URLEncoder.encode(qr.deviceCode, "UTF-8")}"
                val req = Request.Builder()
                    .url("$simklApi/oauth2/token")
                    .header("Accept", "application/json")
                    .header("User-Agent", "PirateFlix/6.0.0")
                    .post(body.toRequestBody(formType))
                    .build()
                StremioClient.http.newCall(req).execute().use { resp ->
                    val txt = resp.body?.string().orEmpty()
                    val o = try { JSONObject(txt) } catch (_: Exception) { JSONObject() }
                    if (resp.isSuccessful && o.optString("access_token").isNotBlank()) {
                        val tok = o.getString("access_token")
                        var uname = "Compte Simkl"
                        try {
                            val uReq = Request.Builder()
                                .url("$simklApi/users/settings?client_id=${URLEncoder.encode(cid, "UTF-8")}&app-name=pinceflix&app-version=3.21.0")
                                .header("simkl-api-key", cid).header("Authorization", "Bearer $tok")
                                .header("Accept", "application/json")
                                .post("{}".toRequestBody(jsonType)).build()
                            StremioClient.http.newCall(uReq).execute().use { ur ->
                                if (ur.isSuccessful) {
                                    uname = JSONObject(ur.body?.string().orEmpty()).optJSONObject("user")?.optString("name")?.takeIf { it.isNotBlank() } ?: uname
                                }
                            }
                        } catch (_: Exception) {}
                        saveSimklSession(profileId, tok, uname)
                        return@withContext "approved:$uname"
                    }
                    val err = o.optString("error").lowercase()
                    return@withContext when (err) {
                        "expired_token" -> "expired"
                        "access_denied" -> "denied"
                        else -> "pending"
                    }
                }
            }
            val u = "$simklApi/oauth/pin/${URLEncoder.encode(qr.userCode, "UTF-8")}?client_id=${URLEncoder.encode(cid, "UTF-8")}&app-name=pinceflix&app-version=3.21.0"
            val req = Request.Builder().url(u).header("User-Agent", "PirateFlix/6.0.0").build()
            StremioClient.http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@withContext "pending"
                val o = JSONObject(resp.body?.string().orEmpty())
                if (o.optString("result").equals("OK", ignoreCase = true) && o.optString("access_token").isNotBlank()) {
                    val tok = o.getString("access_token")
                    var uname = "Compte Simkl"
                    try {
                        val uReq = Request.Builder()
                            .url("$simklApi/users/settings?client_id=${URLEncoder.encode(cid, "UTF-8")}&app-name=pinceflix&app-version=3.21.0")
                            .header("simkl-api-key", cid).header("Authorization", "Bearer $tok")
                            .post("{}".toRequestBody(jsonType)).build()
                        StremioClient.http.newCall(uReq).execute().use { ur ->
                            if (ur.isSuccessful) {
                                uname = JSONObject(ur.body?.string().orEmpty()).optJSONObject("user")?.optString("name")?.takeIf { it.isNotBlank() } ?: uname
                            }
                        }
                    } catch (_: Exception) {}
                    saveSimklSession(profileId, tok, uname)
                    "approved:$uname"
                } else {
                    val msg = o.optString("message").lowercase()
                    if (msg.contains("expired") || msg.contains("not found")) "expired" else "pending"
                }
            }
        } catch (_: Exception) { "pending" }
    }

    suspend fun scrobble(
        action: String,
        item: MetaPreview,
        episodeId: String?,
        progressPercent: Double,
        traktClientId: String,
        simklClientId: String,
        profileId: String?
    ) = withContext(Dispatchers.IO) {
        val ids = buildIds(item.id) ?: return@withContext
        val parts = episodeId?.split(":") ?: emptyList()
        val s = if (parts.size >= 3) parts[parts.size - 2].toIntOrNull() else null
        val e = if (parts.size >= 3) parts[parts.size - 1].toIntOrNull() else null
        val pct = ((progressPercent.coerceIn(0.0, 100.0) * 10.0).toInt()) / 10.0

        val tTok = loadTraktToken(profileId)
        if (!tTok.isNullOrBlank() && traktClientId.isNotBlank()) {
            try {
                val payload = JSONObject().put("progress", pct).put("app_version", "3.11.0")
                if (s != null && e != null && item.type != "movie") {
                    payload.put("show", JSONObject().put("title", item.name).put("ids", ids))
                    payload.put("episode", JSONObject().put("season", s).put("number", e))
                } else {
                    payload.put("movie", JSONObject().put("title", item.name).put("ids", ids))
                }
                val req = Request.Builder().url("$traktApi/scrobble/$action")
                    .header("trakt-api-version", "2").header("trakt-api-key", traktClientId.trim())
                    .header("Authorization", "Bearer $tTok")
                    .post(payload.toString().toRequestBody(jsonType)).build()
                StremioClient.http.newCall(req).execute().close()
            } catch (_: Exception) {}
        }

        val sTok = loadSimklToken(profileId)
        if (!sTok.isNullOrBlank() && simklClientId.isNotBlank()) {
            try {
                val payload = JSONObject().put("progress", pct)
                if (s != null && e != null && item.type != "movie") {
                    payload.put("show", JSONObject().put("title", item.name).put("ids", ids))
                    payload.put("episode", JSONObject().put("season", s).put("episode", e))
                } else {
                    payload.put("movie", JSONObject().put("title", item.name).put("ids", ids))
                }
                val req = Request.Builder()
                    .url("$simklApi/scrobble/$action?client_id=${URLEncoder.encode(simklClientId.trim(), "UTF-8")}&app-name=pinceflix&app-version=3.11.0")
                    .header("simkl-api-key", simklClientId.trim()).header("Authorization", "Bearer $sTok")
                    .post(payload.toString().toRequestBody(jsonType)).build()
                StremioClient.http.newCall(req).execute().close()
            } catch (_: Exception) {}
        }
    }

    suspend fun pullTraktPlayback(clientId: String, profileId: String?): List<TrackerPlaybackItem> = withContext(Dispatchers.IO) {
        val tok = loadTraktToken(profileId) ?: return@withContext emptyList()
        if (clientId.isBlank()) return@withContext emptyList()
        try {
            val req = Request.Builder().url("$traktApi/sync/playback?limit=30")
                .header("trakt-api-version", "2").header("trakt-api-key", clientId.trim())
                .header("Authorization", "Bearer $tok").build()
            StremioClient.http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@withContext emptyList()
                parsePlaybackArray(JSONArray(resp.body?.string().orEmpty()))
            }
        } catch (_: Exception) { emptyList() }
    }

    suspend fun pullSimklPlayback(clientId: String, profileId: String?): List<TrackerPlaybackItem> = withContext(Dispatchers.IO) {
        val tok = loadSimklToken(profileId) ?: return@withContext emptyList()
        if (clientId.isBlank()) return@withContext emptyList()
        try {
            val req = Request.Builder()
                .url("$simklApi/sync/playback?client_id=${URLEncoder.encode(clientId.trim(), "UTF-8")}&app-name=pinceflix&app-version=3.11.0")
                .header("simkl-api-key", clientId.trim()).header("Authorization", "Bearer $tok").build()
            StremioClient.http.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@withContext emptyList()
                parsePlaybackArray(JSONArray(resp.body?.string().orEmpty()))
            }
        } catch (_: Exception) { emptyList() }
    }

    private fun parsePlaybackArray(arr: JSONArray): List<TrackerPlaybackItem> {
        val out = mutableListOf<TrackerPlaybackItem>()
        for (i in 0 until arr.length()) {
            val row = arr.optJSONObject(i) ?: continue
            val pct = row.optDouble("progress", 0.0)
            if (pct < 1.0 || pct >= 94.0) continue
            val type = row.optString("type").lowercase()
            if (type == "movie") {
                val m = row.optJSONObject("movie") ?: continue
                val cid = extractId(m.optJSONObject("ids")) ?: continue
                out.add(TrackerPlaybackItem(cid, "movie", m.optString("title", cid), null, null, pct, System.currentTimeMillis()))
            } else {
                val sh = row.optJSONObject("show") ?: row.optJSONObject("anime") ?: continue
                val ep = row.optJSONObject("episode") ?: continue
                val cid = extractId(sh.optJSONObject("ids")) ?: continue
                val s = ep.optInt("season", 1)
                val e = if (ep.has("episode")) ep.optInt("episode") else ep.optInt("number", 1)
                out.add(TrackerPlaybackItem(cid, "series", sh.optString("title", cid), s, e, pct, System.currentTimeMillis()))
            }
        }
        return out
    }

    private fun buildIds(rawId: String): JSONObject? {
        val clean = rawId.trim()
        return when {
            clean.startsWith("tt") -> JSONObject().put("imdb", clean.substringBefore(":"))
            clean.lowercase().startsWith("tmdb:") -> clean.drop(5).substringBefore(":").toIntOrNull()?.let { JSONObject().put("tmdb", it) }
            clean.lowercase().startsWith("kitsu:") -> clean.drop(6).substringBefore(":").toIntOrNull()?.let { JSONObject().put("kitsu", it) }
            clean.lowercase().startsWith("mal:") -> clean.drop(4).substringBefore(":").toIntOrNull()?.let { JSONObject().put("mal", it) }
            else -> null
        }
    }

    private fun extractId(ids: JSONObject?): String? {
        if (ids == null) return null
        ids.optString("imdb").takeIf { it.startsWith("tt") }?.let { return it }
        ids.optInt("tmdb", 0).takeIf { it > 0 }?.let { return "tmdb:$it" }
        ids.optInt("kitsu", 0).takeIf { it > 0 }?.let { return "kitsu:$it" }
        ids.optInt("mal", 0).takeIf { it > 0 }?.let { return "mal:$it" }
        return null
    }
}
