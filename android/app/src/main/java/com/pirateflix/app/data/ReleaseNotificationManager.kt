package com.pirateflix.app.data

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.pirateflix.app.MainActivity
import com.pirateflix.app.R
import org.json.JSONObject
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

object ReleaseNotificationManager {
    private const val CHANNEL_ID = "pirateflix_releases"
    private const val PREF_NOTIFIED_KEY = "pf_notified_releases_v1"

    fun ensureChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "Sorties films & séries",
                    NotificationManager.IMPORTANCE_DEFAULT
                ).apply {
                    description = "Alertes dès la sortie d'un épisode, film ou série suivi dans PirateFlix."
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun canPostOsNotification(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            return ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        }
        return true
    }

    private fun postOsNotification(context: Context, id: Int, title: String, body: String) {
        if (!canPostOsNotification(context)) return
        ensureChannel(context)
        val intent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
        }
        val pi = PendingIntent.getActivity(
            context,
            id,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notif = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setAutoCancel(true)
            .setContentIntent(pi)
            .build()
        runCatching { NotificationManagerCompat.from(context).notify(id, notif) }
    }

    /**
     * Vérifie les sorties suivies (Ma liste + Reprendre / Historique) parues aujourd'hui ou dans les 48 dernières heures
     * (fuseau horaire France Europe/Paris), déduplique et envoie une notification OS + retourne un résumé pour bannière in-app.
     */
    fun checkAndNotify(
        context: Context,
        prefs: SharedPreferences,
        entries: List<CalendarEntry>,
        isTV: Boolean
    ): String? {
        if (entries.isEmpty()) return null
        val tz = TimeZone.getTimeZone("Europe/Paris")
        val fmt = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply { timeZone = tz }
        val todayIso = fmt.format(Date())
        val todayMs = runCatching { fmt.parse(todayIso)?.time ?: 0L }.getOrDefault(0L)
        if (todayMs <= 0L) return null
        val twoDaysAgoMs = todayMs - (48L * 3600L * 1000L)

        val sentObj = runCatching { JSONObject(prefs.getString(PREF_NOTIFIED_KEY, "{}") ?: "{}") }.getOrElse { JSONObject() }
        var sentCount = 0
        var firstBanner: String? = null

        for (e in entries) {
            if (!e.isFollowed || e.dateIso.isBlank()) continue
            val dMs = runCatching { fmt.parse(e.dateIso)?.time ?: 0L }.getOrDefault(0L)
            if (dMs < twoDaysAgoMs || dMs > todayMs) continue
            val key = "${e.kind}:${e.preview.id}:${e.episodeCode ?: "0"}:${e.dateIso}"
            if (sentObj.has(key)) continue
            sentObj.put(key, System.currentTimeMillis())

            val epPart = buildString {
                val sub = e.subtitle?.trim().orEmpty()
                val code = e.episodeCode?.trim().orEmpty()
                when {
                    sub.isNotEmpty() && code.isNotEmpty() && !sub.startsWith(code, ignoreCase = true) -> append("$code • $sub")
                    sub.isNotEmpty() -> append(sub)
                    code.isNotEmpty() -> append(code)
                    else -> append("Sortie officielle disponible")
                }
            }
            val whenTxt = if (e.dateIso == todayIso) {
                e.airTime?.takeIf { it.isNotBlank() }?.let { "Aujourd'hui à $it" } ?: "Aujourd'hui"
            } else "Nouvelle sortie"
            val title = "🎬 ${e.title}"
            val body = "$epPart ($whenTxt)"
            if (!isTV) {
                postOsNotification(context, key.hashCode(), title, body)
            }
            if (firstBanner == null) firstBanner = "$title • $body"
            sentCount++
            if (sentCount >= 3) break
        }

        if (sentCount > 0) {
            prefs.edit().putString(PREF_NOTIFIED_KEY, sentObj.toString()).apply()
        }
        return firstBanner
    }

    fun sendTestOrCheck(context: Context, prefs: SharedPreferences, entries: List<CalendarEntry>, isTV: Boolean): String {
        val found = checkAndNotify(context, prefs, entries, isTV)
        if (found != null) return found
        val msg = "Notifications actives ! Vous serez alerté dès la prochaine sortie de vos films et séries suivis."
        if (!isTV) {
            postOsNotification(context, 61001, "🔔 PirateFlix — Notifications actives", msg)
        }
        return "🔔 $msg"
    }
}
