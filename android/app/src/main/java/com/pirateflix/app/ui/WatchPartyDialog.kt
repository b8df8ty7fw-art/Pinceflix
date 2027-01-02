package com.pirateflix.app.ui

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.media3.exoplayer.ExoPlayer
import coil.compose.AsyncImage
import com.pirateflix.app.data.WatchPartyManager
import com.pirateflix.app.data.WatchPartyMedia
import com.pirateflix.app.store.AppState
import kotlinx.coroutines.delay
import java.net.URLEncoder

@Composable
fun WatchPartyDialog(
    appState: AppState,
    contextMedia: WatchPartyMedia?,
    isCurrentlyPlaying: Boolean = false,
    onStartPlayback: (() -> Unit)? = null,
    onDismiss: () -> Unit
) {
    val context = LocalContext.current
    val myName = appState.activeProfile?.name?.takeIf { it.isNotBlank() } ?: "Ami"
    var joinInput by remember { mutableStateOf("") }
    var joinError by remember { mutableStateOf<String?>(null) }
    var chatInput by remember { mutableStateOf("") }
    var copyBanner by remember { mutableStateOf<String?>(null) }

    LaunchedEffect(copyBanner) {
        if (copyBanner != null) {
            kotlinx.coroutines.delay(2200)
            copyBanner = null
        }
    }

    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = Color(0xFF101622),
        titleContentColor = Color.White,
        textContentColor = Color(0xFFE2E8F0),
        title = {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Icon(Icons.Default.Groups, contentDescription = null, tint = PirateFlixAccent)
                Text("Watch Party", fontWeight = FontWeight.Black, fontSize = 19.sp)
            }
        },
        text = {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                if (WatchPartyManager.isActive) {
                    val code = WatchPartyManager.roomCode
                    val shareUrl = WatchPartyManager.buildShareUrl()
                    val qrUrl = remember(shareUrl) {
                        "https://api.qrserver.com/v1/create-qr-code/?size=200x200&data=${URLEncoder.encode(shareUrl, "UTF-8")}"
                    }

                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(12.dp))
                            .background(Color(0xFF172538))
                            .border(1.dp, PirateFlixAccent.copy(alpha = 0.5f), RoundedCornerShape(12.dp))
                            .padding(12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.SpaceBetween
                    ) {
                        Column(verticalArrangement = Arrangement.spacedBy(3.dp), modifier = Modifier.weight(1f)) {
                            Text("CODE DE LA SALLE", color = Color(0xFF93C5FD), fontSize = 11.sp, fontWeight = FontWeight.Bold)
                            Text(code, color = Color.White, fontSize = 26.sp, fontWeight = FontWeight.Black, fontFamily = FontFamily.Monospace)
                            Text(WatchPartyManager.statusText, color = Color(0xFF86EFAC), fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                        }
                        AsyncImage(
                            model = qrUrl,
                            contentDescription = "QR Code Watch Party",
                            contentScale = ContentScale.Fit,
                            modifier = Modifier
                                .size(86.dp)
                                .clip(RoundedCornerShape(8.dp))
                                .background(Color.White)
                                .padding(4.dp)
                        )
                    }

                    Text(shareUrl, color = Color(0xFF94A3B8), fontSize = 11.sp, maxLines = 2)

                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                        PirateFlixFocusButton(
                            text = "📋 Copier lien",
                            primary = true,
                            fontSize = 12.sp,
                            horizontalPadding = 12.dp,
                            verticalPadding = 8.dp,
                            onClick = {
                                val cm = context.getSystemService(Context.CLIPBOARD_SERVICE) as? ClipboardManager
                                cm?.setPrimaryClip(ClipData.newPlainText("Watch Party PirateFlix", shareUrl))
                                copyBanner = "Lien Watch Party copié !"
                            }
                        )
                        if (!appState.isTV) {
                            PirateFlixFocusButton(
                                text = "📤 Partager",
                                fontSize = 12.sp,
                                horizontalPadding = 12.dp,
                                verticalPadding = 8.dp,
                                onClick = {
                                    val send = Intent(Intent.ACTION_SEND).apply {
                                        type = "text/plain"
                                        putExtra(Intent.EXTRA_SUBJECT, "Watch Party PirateFlix ($code)")
                                        putExtra(Intent.EXTRA_TEXT, "Rejoins ma Watch Party PirateFlix (code $code) :\n$shareUrl")
                                    }
                                    runCatching { context.startActivity(Intent.createChooser(send, "Partager la Watch Party")) }
                                }
                            )
                        }
                    }

                    copyBanner?.let { msg ->
                        Text("✓ $msg", color = Color(0xFF86EFAC), fontSize = 12.sp, fontWeight = FontWeight.Bold)
                    }

                    // Membres connectés
                    Text(
                        "👥 ${WatchPartyManager.members.size.coerceAtLeast(1)} connecté(s) : " +
                            WatchPartyManager.members.joinToString(", ") { (if (it.isHost) "👑 " else "") + it.name },
                        color = Color(0xFFE2E8F0),
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold
                    )

                    if (WatchPartyManager.isHost) {
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.SpaceBetween,
                            modifier = Modifier.fillMaxWidth()
                        ) {
                            Text("🔒 Contrôle hôte seul", color = Color.White, fontSize = 13.sp)
                            Switch(
                                checked = WatchPartyManager.hostOnly,
                                onCheckedChange = { WatchPartyManager.setHostOnlyMode(it) }
                            )
                        }
                    }

                    // Réactions rapides
                    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), modifier = Modifier.fillMaxWidth()) {
                        listOf("😂", "🔥", "😱", "❤️", "👏", "🍿").forEach { em ->
                            PirateFlixFocusPill(
                                text = em,
                                selected = false,
                                fontSize = 15.sp,
                                horizontalPadding = 8.dp,
                                verticalPadding = 6.dp,
                                onClick = { WatchPartyManager.sendReaction(em) }
                            )
                        }
                    }

                    // Mini-chat
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .heightIn(min = 48.dp, max = 120.dp)
                            .clip(RoundedCornerShape(10.dp))
                            .background(Color(0x66000000))
                            .padding(8.dp),
                        verticalArrangement = Arrangement.spacedBy(4.dp)
                    ) {
                        WatchPartyManager.chatMessages.takeLast(8).forEach { msg ->
                            Text(
                                text = if (msg.isSystem) msg.text else "${msg.author} : ${msg.text}",
                                color = if (msg.isSystem) Color(0xFF94A3B8) else Color(0xFFE2E8F0),
                                fontSize = 12.sp
                            )
                        }
                    }

                    if (!appState.isTV) {
                        Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
                            OutlinedTextField(
                                value = chatInput,
                                onValueChange = { chatInput = it },
                                singleLine = true,
                                placeholder = { Text("Message...", fontSize = 12.sp) },
                                modifier = Modifier.weight(1f)
                            )
                            PirateFlixFocusButton(
                                text = "Envoyer",
                                primary = true,
                                fontSize = 12.sp,
                                horizontalPadding = 10.dp,
                                verticalPadding = 8.dp,
                                onClick = {
                                    if (chatInput.isNotBlank()) {
                                        WatchPartyManager.sendChat(chatInput)
                                        chatInput = ""
                                    }
                                }
                            )
                        }
                    }

                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                        if (!isCurrentlyPlaying && onStartPlayback != null) {
                            PirateFlixFocusButton(
                                text = "▶ Lancer",
                                primary = true,
                                fontSize = 12.sp,
                                horizontalPadding = 12.dp,
                                verticalPadding = 8.dp,
                                onClick = {
                                    onDismiss()
                                    onStartPlayback()
                                }
                            )
                        }
                        PirateFlixFocusButton(
                            text = "🔄 Resynchro",
                            fontSize = 12.sp,
                            horizontalPadding = 10.dp,
                            verticalPadding = 8.dp,
                            onClick = { WatchPartyManager.requestResync() }
                        )
                        PirateFlixFocusButton(
                            text = "🚪 Quitter",
                            fontSize = 12.sp,
                            horizontalPadding = 10.dp,
                            verticalPadding = 8.dp,
                            onClick = {
                                WatchPartyManager.leaveRoom()
                                onDismiss()
                            }
                        )
                    }
                } else {
                    if (contextMedia != null) {
                        Text(
                            "Créez une salle sur « ${contextMedia.name} » et partagez le lien ou le code à vos amis.",
                            color = Color(0xFFCBD5E1),
                            fontSize = 13.sp
                        )
                        PirateFlixFocusButton(
                            text = "✨ Créer la Watch Party",
                            primary = true,
                            onClick = { WatchPartyManager.createRoom(contextMedia, myName) }
                        )
                        HorizontalDivider(color = Color.White.copy(alpha = 0.12f))
                    }

                    Text("Rejoindre une Watch Party", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 14.sp)
                    OutlinedTextField(
                        value = joinInput,
                        onValueChange = { joinInput = it; joinError = null },
                        singleLine = true,
                        placeholder = { Text("Lien partagé ou code (ex. PF4K9M)", fontSize = 12.sp) },
                        modifier = Modifier.fillMaxWidth()
                    )
                    joinError?.let { Text(it, color = Color(0xFFFCA5A5), fontSize = 12.sp) }
                    PirateFlixFocusButton(
                        text = "🚀 Rejoindre la salle",
                        primary = true,
                        onClick = {
                            if (WatchPartyManager.joinRoom(joinInput, myName)) {
                                joinInput = ""
                                joinError = null
                            } else {
                                joinError = "Code ou lien Watch Party invalide."
                            }
                        }
                    )
                }
            }
        },
        confirmButton = {
            PirateFlixFocusPill(text = "Fermer", selected = false, onClick = onDismiss)
        }
    )
}

@Composable
fun BoxScope.PlayerWatchPartyOverlay(
    appState: AppState,
    exoPlayer: ExoPlayer,
    media: WatchPartyMedia,
    enabled: Boolean,
    showModal: Boolean,
    onOpenModal: () -> Unit,
    onDismissModal: () -> Unit,
    showToast: (String) -> Unit
) {
    var floatingReactText by remember { mutableStateOf<String?>(null) }

    val wpRemote = WatchPartyManager.remoteControl
    LaunchedEffect(wpRemote?.nonce) {
        val rc = wpRemote ?: return@LaunchedEffect
        if (!enabled || !WatchPartyManager.isActive) return@LaunchedEffect
        val curSec = (exoPlayer.currentPosition / 1000.0).coerceAtLeast(0.0)
        val threshold = if (rc.forceSeek) 0.9 else 2.1
        WatchPartyManager.suppressLocalUntilMs = System.currentTimeMillis() + 1800L
        if (kotlin.math.abs(curSec - rc.positionSec) > threshold) {
            exoPlayer.seekTo((rc.positionSec * 1000.0).toLong().coerceAtLeast(0L))
        }
        if (rc.playing && !exoPlayer.isPlaying) exoPlayer.play()
        else if (!rc.playing && exoPlayer.isPlaying) exoPlayer.pause()
    }

    val wpToast = WatchPartyManager.lastToast
    LaunchedEffect(wpToast?.first) {
        val msg = wpToast?.second ?: return@LaunchedEffect
        showToast(msg)
    }

    val wpReact = WatchPartyManager.floatingReaction
    LaunchedEffect(wpReact?.nonce) {
        val r = wpReact ?: return@LaunchedEffect
        floatingReactText = "${r.emoji} ${r.author}".trim()
        delay(2600L)
        floatingReactText = null
    }

    LaunchedEffect(WatchPartyManager.roomCode, media.episodeId, enabled) {
        if (!enabled || !WatchPartyManager.isActive) return@LaunchedEffect
        while (WatchPartyManager.isActive) {
            val pSec = (exoPlayer.currentPosition / 1000.0).coerceAtLeast(0.0)
            val playingNow = exoPlayer.isPlaying
            WatchPartyManager.lastKnownHostPosSec = pSec
            WatchPartyManager.lastKnownHostPlaying = playingNow
            WatchPartyManager.sendStateHeartbeat(media, pSec, playingNow)
            delay(10_000L)
        }
    }

    if (enabled && WatchPartyManager.isActive) {
        val wpCode = WatchPartyManager.roomCode
        val wpCnt = WatchPartyManager.members.size.coerceAtLeast(1)
        Box(
            modifier = Modifier
                .align(Alignment.TopEnd)
                .padding(top = 14.dp, end = 16.dp)
                .clip(RoundedCornerShape(999.dp))
                .background(Color(0xD208101C))
                .border(1.dp, PirateFlixAccent.copy(alpha = 0.75f), RoundedCornerShape(999.dp))
                .clickable { onOpenModal() }
                .padding(horizontal = 12.dp, vertical = 6.dp)
        ) {
            Text("👥 $wpCode • $wpCnt", color = Color.White, fontSize = 12.sp, fontWeight = FontWeight.ExtraBold)
        }
    }

    floatingReactText?.let { rTxt ->
        Box(
            modifier = Modifier
                .align(Alignment.BottomEnd)
                .padding(end = 24.dp, bottom = 96.dp)
                .clip(RoundedCornerShape(999.dp))
                .background(Color(0xDC080E18))
                .border(1.dp, Color.White.copy(alpha = 0.25f), RoundedCornerShape(999.dp))
                .padding(horizontal = 14.dp, vertical = 7.dp)
        ) {
            Text(rTxt, color = Color.White, fontSize = 15.sp, fontWeight = FontWeight.Bold)
        }
    }

    if (showModal) {
        WatchPartyDialog(
            appState = appState,
            contextMedia = media,
            isCurrentlyPlaying = true,
            onDismiss = onDismissModal
        )
    }
}
