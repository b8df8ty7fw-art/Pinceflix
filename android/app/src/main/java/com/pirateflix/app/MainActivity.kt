package com.pirateflix.app

import android.graphics.Bitmap
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.viewModels
import androidx.lifecycle.lifecycleScope
import coil.Coil
import kotlinx.coroutines.launch
import coil.ImageLoader
import coil.disk.DiskCache
import coil.memory.MemoryCache
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.path
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import com.pirateflix.app.store.AppState
import com.pirateflix.app.ui.*

@Composable
private fun rememberBrandColorScheme() = darkColorScheme(
    primary = AppBrandTheme.accent,
    onPrimary = Color.White,
    background = AppBrandTheme.bg,
    surface = AppBrandTheme.surface,
    onBackground = Color.White,
    onSurface = Color.White
)

class MainActivity : ComponentActivity() {
    private val appState: AppState by viewModels()
    private var lastDpadRepeatAcceptedMs: Long = 0L

    override fun onUserInteraction() {
        super.onUserInteraction()
        appState.recordUserActivity()
    }

    override fun dispatchTouchEvent(ev: android.view.MotionEvent): Boolean {
        appState.recordUserActivity()
        return super.dispatchTouchEvent(ev)
    }

    override fun dispatchGenericMotionEvent(ev: android.view.MotionEvent): Boolean {
        appState.recordUserActivity()
        return super.dispatchGenericMotionEvent(ev)
    }

    override fun dispatchKeyEvent(event: android.view.KeyEvent): Boolean {
        appState.recordUserActivity()
        // Cadencement fluide de l'appui maintenu D-Pad (haut/bas/gauche/droite) sur Android TV / Chromecast :
        // - Appui simple (repeatCount == 0) : 0 ms de latence, immédiat.
        // - Appui maintenu (repeatCount > 0) : rythme régulier (115 ms vertical / 80 ms horizontal) pour
        //   éviter la saturation du FocusManager, les saccades et les plantages pendant le défilement rapide.
        if (appState.isTV && appState.activePlayback == null) {
            val code = event.keyCode
            val isVertical = code == android.view.KeyEvent.KEYCODE_DPAD_UP || code == android.view.KeyEvent.KEYCODE_DPAD_DOWN
            val isHorizontal = code == android.view.KeyEvent.KEYCODE_DPAD_LEFT || code == android.view.KeyEvent.KEYCODE_DPAD_RIGHT
            if (isVertical || isHorizontal) {
                when (event.action) {
                    android.view.KeyEvent.ACTION_DOWN -> {
                        val now = android.os.SystemClock.uptimeMillis()
                        if (event.repeatCount == 0) {
                            lastDpadRepeatAcceptedMs = now
                            TvFocusCoordinator.markMove()
                        } else {
                            val minIntervalMs = if (isVertical) 100L else 70L
                            if (now - lastDpadRepeatAcceptedMs < minIntervalMs) {
                                return true
                            }
                            lastDpadRepeatAcceptedMs = now
                            TvFocusCoordinator.markMove()
                        }
                    }
                    android.view.KeyEvent.ACTION_UP -> {
                        lastDpadRepeatAcceptedMs = 0L
                    }
                }
            }
        }
        return super.dispatchKeyEvent(event)
    }

    override fun onNewIntent(intent: android.content.Intent) {
        super.onNewIntent(intent)
        handleWatchPartyIntent(intent)
    }

    private fun handleWatchPartyIntent(intent: android.content.Intent?) {
        val dataStr = intent?.dataString ?: return
        if (dataStr.contains("wp=") || dataStr.startsWith("pirateflix://wp/", ignoreCase = true)) {
            val myName = appState.activeProfile?.name?.takeIf { it.isNotBlank() } ?: "Ami"
            com.pirateflix.app.data.WatchPartyManager.joinRoom(dataStr, myName)
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleWatchPartyIntent(intent)
        com.pirateflix.app.data.StremioClient.initHealthPersistence(applicationContext)
        com.pirateflix.app.data.ReleaseNotificationManager.ensureChannel(applicationContext)
        if (!appState.isTV && android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.TIRAMISU) {
            if (androidx.core.content.ContextCompat.checkSelfPermission(this, android.Manifest.permission.POST_NOTIFICATIONS) != android.content.pm.PackageManager.PERMISSION_GRANTED) {
                runCatching { requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS), 6101) }
            }
        }
        // Optimisation RAM Chromecast 4K / Android TV (2 Go RAM) :
        // Bitmaps RGB_565 (-50 % RAM), cache mémoire plafonné à 14 % (TV) / 22 % (mobile), zéro crossfade lourd sur TV !
        val tvMode = appState.isTV
        Coil.setImageLoader(
            ImageLoader.Builder(applicationContext)
                .bitmapConfig(Bitmap.Config.RGB_565)
                .allowHardware(true)
                .crossfade(!tvMode)
                .memoryCache {
                    MemoryCache.Builder(applicationContext)
                        .maxSizePercent(if (tvMode) 0.14 else 0.22)
                        .build()
                }
                .diskCache {
                    DiskCache.Builder()
                        .directory(cacheDir.resolve("coil_posters"))
                        .maxSizeBytes(80L * 1024L * 1024L)
                        .build()
                }
                .build()
        )
        setContent {
            MaterialTheme(colorScheme = rememberBrandColorScheme()) {
                CompositionLocalProvider(LocalPirateFlixAppState provides appState) {
                    PirateFlixRoot(appState)
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        appState.isAppInForeground = true
        appState.recordUserActivity()
        if (appState.autoReadSubtitles) {
            com.pirateflix.app.data.TalkBackSubtitleEngine.warmUpNeuralServer()
        }
        lifecycleScope.launch {
            appState.refreshWatchProgressQuick()
            appState.refreshTop10FranceIfNewDay()
            appState.syncProfileConfigsQuickIfNeeded()
        }
        // Si l'utilisateur vient d'autoriser « Sources inconnues » pour Pinceflix, relance immédiatement la mise à jour !
        if (appState.pendingAutoInstallAfterPermission) {
            if (android.os.Build.VERSION.SDK_INT < android.os.Build.VERSION_CODES.O || packageManager.canRequestPackageInstalls()) {
                appState.pendingAutoInstallAfterPermission = false
                appState.downloadAndInstallUpdate(this)
            }
        }
    }

    override fun onPause() {
        appState.isAppInForeground = false
        super.onPause()
    }
}

@Composable
private fun PirateFlixRoot(appState: AppState) {
    val wpOpen = com.pirateflix.app.data.WatchPartyManager.pendingOpenMedia
    LaunchedEffect(wpOpen?.first) {
        val media = wpOpen?.second ?: return@LaunchedEffect
        if (appState.activeProfile != null) {
            com.pirateflix.app.data.WatchPartyManager.clearPendingOpenMedia()
            appState.showProfilePicker = false
            appState.showIntroNow = false
            appState.openDetail(media.toPreview(), resumeEpId = media.episodeId)
        }
    }
    BackHandler(enabled = appState.activePlayback != null || appState.activeDetailPreview != null || appState.activePerson != null || (appState.showProfilePicker && appState.activeProfile != null)) {
        when {
            appState.activePlayback != null -> {
                val pb = appState.activePlayback!!
                appState.exitPlaybackToDetail(
                    preview = pb.preview,
                    episodeId = appState.activeDetailResumeEpId ?: pb.episodeId,
                    isLiveTv = pb.tvChannel != null
                )
            }
            appState.activeDetailPreview != null -> appState.closeDetail()
            appState.activePerson != null -> appState.closePerson()
            appState.showProfilePicker && appState.activeProfile != null -> {
                appState.showProfilePicker = false
                appState.triggerRestoreFocus()
            }
        }
    }

    val hasFullscreenOverlay = appState.showIntroNow ||
        appState.showProfilePicker ||
        appState.activePlayback != null ||
        appState.activeDetailPreview != null ||
        appState.activePerson != null ||
        appState.activeCollectionRow != null

    val shellIntroAlpha by androidx.compose.animation.core.animateFloatAsState(
        targetValue = if (appState.showIntroNow) 0f else 1f,
        animationSpec = androidx.compose.animation.core.tween(
            durationMillis = if (appState.isTV) 360 else 720,
            easing = androidx.compose.animation.core.FastOutSlowInEasing
        ),
        label = "shellIntroAlpha"
    )

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF0A0A0F))
    ) {
        // Optimisation Freebox Pop / Android TV (ARM 2 Go RAM) :
        // Ne pas monter MainShell + décoder 50 affiches Coil PENDANT l'intro vidéo sur TV -> intro 100 % fluide 60 FPS !
        // Sur mobile/tablette, MainShell reste monté pour un fondu enchaîné instantané.
        if (appState.activeProfile != null && (!appState.isTV || !appState.showIntroNow)) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .graphicsLayer {
                        alpha = shellIntroAlpha
                    }
                    .focusProperties { canFocus = !hasFullscreenOverlay }
            ) {
                MainShell(appState = appState, isOccluded = hasFullscreenOverlay)
            }
        }

        if (!appState.showIntroNow) {
            when {
                appState.showProfilePicker || appState.activeProfile == null -> {
                    Box(Modifier.fillMaxSize().background(Color(0xFF0A0A0F))) {
                        ProfilePickerScreen(appState = appState)
                    }
                }
                appState.activePlayback != null -> {
                    val pb = appState.activePlayback!!
                    Box(Modifier.fillMaxSize().background(Color.Black)) {
                        key(pb.tvChannel?.uniqueKey ?: "${pb.preview.id}_${pb.episodeId}_${pb.title}") {
                            PlayerScreen(
                                appState = appState,
                                request = pb,
                                onExit = {
                                    appState.exitPlaybackToDetail(
                                        preview = pb.preview,
                                        episodeId = appState.activeDetailResumeEpId ?: pb.episodeId,
                                        isLiveTv = pb.tvChannel != null
                                    )
                                }
                            )
                        }
                    }
                }
                appState.activeDetailPreview != null -> {
                    val detailPrev = appState.activeDetailPreview!!
                    Box(Modifier.fillMaxSize().background(Color(0xFF0A0A0F))) {
                        key(detailPrev.uniqueKey) {
                            DetailScreen(
                                appState = appState,
                                preview = detailPrev,
                                autoResumeEpId = appState.activeDetailResumeEpId
                            )
                        }
                        TouchEdgeExitZones(isTV = appState.isTV, onClose = { appState.closeDetail() })
                    }
                }
                appState.activePerson != null -> {
                    Box(Modifier.fillMaxSize().background(Color(0xFF0A0A0F))) {
                        PersonDetailScreen(
                            appState = appState,
                            person = appState.activePerson!!
                        )
                        TouchEdgeExitZones(isTV = appState.isTV, onClose = { appState.closePerson() })
                    }
                }
                appState.activeCollectionRow != null -> {
                    Box(Modifier.fillMaxSize().background(Color(0xFF0A0A0F))) {
                        CollectionScreen(
                            appState = appState,
                            row = appState.activeCollectionRow!!
                        )
                        TouchEdgeExitZones(isTV = appState.isTV, onClose = { appState.closeCollection() })
                    }
                }
            }
        }

        androidx.compose.animation.AnimatedVisibility(
            visible = appState.showIntroNow,
            enter = androidx.compose.animation.fadeIn(androidx.compose.animation.core.tween(100)),
            exit = androidx.compose.animation.fadeOut(
                androidx.compose.animation.core.tween(if (appState.isTV) 380 else 760, easing = androidx.compose.animation.core.FastOutSlowInEasing)
            )
        ) {
            IntroScreen(appState = appState) {
                appState.showIntroNow = false
            }
        }
        if (appState.showScreensaverNow && appState.activePlayback == null && !appState.showIntroNow && !appState.activeProfileIsTvMode) {
            NetflixScreensaverOverlay(
                appState = appState,
                onDismiss = {
                    appState.showScreensaverNow = false
                    appState.recordUserActivity()
                },
                onOpenItem = { item ->
                    appState.showScreensaverNow = false
                    appState.recordUserActivity()
                    appState.openDetail(item)
                }
            )
        }
        if (appState.showUpdateModal) {
            val ctx = androidx.compose.ui.platform.LocalContext.current
            AlertDialog(
                onDismissRequest = { if (!appState.isDownloadingUpdate) appState.showUpdateModal = false },
                containerColor = Color(0xFF14141D),
                titleContentColor = Color.White,
                textContentColor = Color.White,
                title = {
                    Text(
                        "Mise à jour PirateFlix ${appState.availableUpdateVersion?.let { "v$it" } ?: ""}",
                        fontWeight = FontWeight.Black
                    )
                },
                text = {
                    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                        Text(
                            appState.updateStatus.ifBlank { "Préparation de la mise à jour..." },
                            color = Color.White.copy(alpha = 0.9f),
                            fontSize = 14.sp
                        )
                        if (appState.isDownloadingUpdate) {
                            LinearProgressIndicator(
                                progress = { (appState.updateDownloadProgress / 100f).coerceIn(0f, 1f) },
                                color = PirateFlixAccent,
                                trackColor = Color.White.copy(alpha = 0.2f),
                                modifier = Modifier.fillMaxWidth().height(8.dp).clip(RoundedCornerShape(999.dp))
                            )
                            Text(
                                "${appState.updateDownloadProgress} %",
                                color = Color.White,
                                fontWeight = FontWeight.Bold,
                                fontSize = 14.sp
                            )
                        }
                    }
                },
                confirmButton = {
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        if (!appState.isDownloadingUpdate) {
                            PirateFlixFocusButton(
                                text = "Relancer l'installation",
                                primary = true,
                                onClick = { appState.downloadAndInstallUpdate(ctx) }
                            )
                            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O && !ctx.packageManager.canRequestPackageInstalls()) {
                                PirateFlixFocusButton(
                                    text = "Sources inconnues",
                                    onClick = {
                                        appState.pendingAutoInstallAfterPermission = true
                                        runCatching {
                                            ctx.startActivity(
                                                android.content.Intent(
                                                    android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                                    android.net.Uri.parse("package:${ctx.packageName}")
                                                ).addFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK)
                                            )
                                        }
                                    }
                                )
                            }
                        }
                        PirateFlixFocusButton(
                            text = if (appState.isDownloadingUpdate) "Masquer" else "Fermer",
                            onClick = { appState.showUpdateModal = false }
                        )
                    }
                }
            )
        }
        LaunchedEffect(Unit) {
            while (true) {
                kotlinx.coroutines.delay(2_000L)
                val d = appState.screensaverDelaySeconds
                if (d > 0 && appState.isAppInForeground && !appState.showScreensaverNow && !appState.activeProfileIsTvMode && appState.activePlayback == null && !appState.showIntroNow && !appState.showProfilePicker && appState.activeProfile != null) {
                    if (android.os.SystemClock.elapsedRealtime() - appState.lastUserActivityMs >= d * 1000L) {
                        appState.showScreensaverNow = true
                    }
                }
            }
        }
    }
}

private val CineChatPopcornMicIcon: ImageVector by lazy {
    ImageVector.Builder(
        name = "CineChatPopcornMic",
        defaultWidth = 24.dp,
        defaultHeight = 24.dp,
        viewportWidth = 24f,
        viewportHeight = 24f
    ).apply {
        // Capsule micro qui dépasse au centre
        path(
            fill = null,
            stroke = SolidColor(Color.White),
            strokeLineWidth = 1.9f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round
        ) {
            moveTo(9.5f, 4.7f)
            arcTo(2.5f, 2.5f, 0f, false, true, 14.5f, 4.7f)
            verticalLineTo(7.2f)
            arcTo(2.5f, 2.5f, 0f, false, true, 9.5f, 7.2f)
            close()
        }
        // Arceau micro + nuages pop-corn
        path(
            fill = null,
            stroke = SolidColor(Color.White),
            strokeLineWidth = 1.8f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round
        ) {
            moveTo(7.4f, 7.5f)
            arcTo(4.6f, 4.4f, 0f, false, false, 16.6f, 7.5f)
            moveTo(5.6f, 11.4f)
            curveTo(4.9f, 9.9f, 6.0f, 8.6f, 7.5f, 8.7f)
            moveTo(18.4f, 11.4f)
            curveTo(19.1f, 9.9f, 18.0f, 8.6f, 16.5f, 8.7f)
        }
        // Seau pop-corn rayé
        path(
            fill = null,
            stroke = SolidColor(Color.White),
            strokeLineWidth = 1.9f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round,
            pathFillType = PathFillType.NonZero
        ) {
            moveTo(5.5f, 11.5f)
            horizontalLineTo(18.5f)
            lineTo(17.0f, 21.0f)
            quadTo(16.8f, 22.0f, 15.6f, 22.0f)
            horizontalLineTo(8.4f)
            quadTo(7.2f, 22.0f, 7.0f, 21.0f)
            close()
            moveTo(9.5f, 11.5f)
            lineTo(10.2f, 22.0f)
            moveTo(14.5f, 11.5f)
            lineTo(13.8f, 22.0f)
        }
    }.build()
}

@OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
@Composable
private fun MainShell(appState: AppState, isOccluded: Boolean = false) {
    val tvProfile = appState.activeProfileIsTvMode
    val tabs = if (tvProfile) {
        listOf(
            Triple(0, "TV en direct", Icons.Default.LiveTv),
            Triple(1, "Favoris TV", Icons.Default.Star),
            Triple(2, "Chaînes", Icons.Default.Search),
            Triple(4, "Mon ${AppBrandTheme.brandName}", Icons.Default.Person)
        )
    } else {
        listOf(
            Triple(0, "Accueil", Icons.Default.Home),
            Triple(1, "Ma liste", Icons.Default.Bookmark),
            Triple(5, "Calendrier", Icons.Default.CalendarMonth),
            Triple(2, "Recherche", Icons.Default.Search),
            Triple(3, "Au hasard", Icons.Default.Shuffle),
            Triple(7, "CinéChat", CineChatPopcornMicIcon),
            Triple(6, "Alphanéma", Icons.Default.Movie),
            Triple(4, "Mon ${AppBrandTheme.brandName}", Icons.Default.Person)
        )
    }

    if (appState.isTV) {
        // Barre unique tout en haut sur Android TV / Google TV :
        // Ne force le focus sur l'onglet actif qu'au tout premier lancement (jamais de retour involontaire vers Accueil !)
        val tabRequesters = remember(tvProfile) { tabs.associate { it.first to FocusRequester() } }
        val profileFocusRequester = remember { FocusRequester() }
        var didInitialTabFocus by remember { mutableStateOf(false) }
        var topBarHasFocus by remember { mutableStateOf(false) }
        var anyFocusInShell by remember { mutableStateOf(true) }
        var returnedToTopBarAtMs by remember { mutableLongStateOf(0L) }
        var lastExitPromptMs by remember { mutableLongStateOf(0L) }
        var showExitHint by remember { mutableStateOf(false) }
        val context = androidx.compose.ui.platform.LocalContext.current
        val activity = remember(context) { context as? ComponentActivity }
        val scope = rememberCoroutineScope()

        LaunchedEffect(Unit) {
            if (!didInitialTabFocus) {
                didInitialTabFocus = true
                kotlinx.coroutines.delay(140)
                val targetReq = tabRequesters[appState.selectedTab] ?: tabRequesters[0]
                runCatching { targetReq?.requestFocus() }
            }
        }
        LaunchedEffect(appState.focusTopBarNonce) {
            if (appState.focusTopBarNonce > 0 && !isOccluded) {
                val targetReq = tabRequesters[appState.selectedTab] ?: tabRequesters[0]
                runCatching { targetReq?.requestFocus() }
            }
        }
        // Chien de garde anti-disparition de la bulle blanche sur TV :
        // ne vole JAMAIS le focus pendant un scroll/transition D-Pad, mais le récupère immédiatement s'il disparaît vraiment !
        LaunchedEffect(anyFocusInShell, isOccluded, appState.selectedTab) {
            if (!isOccluded && !anyFocusInShell) {
                kotlinx.coroutines.delay(460)
                if (!isOccluded && !anyFocusInShell && !TvFocusCoordinator.isTransitioning()) {
                    val targetReq = tabRequesters[appState.selectedTab] ?: tabRequesters[0]
                    runCatching { targetReq?.requestFocus() }
                }
            }
        }
        LaunchedEffect(showExitHint) {
            if (showExitHint) {
                kotlinx.coroutines.delay(2500L)
                showExitHint = false
            }
        }

        // Retour télécommande (Chromecast / Android TV / Google TV) :
        // 1) Si on est descendu dans le contenu -> remonte en haut et renvoie le focus sur la barre supérieure (sans quitter l'app !)
        // 2) Si on est déjà dans la barre supérieure sur un autre onglet -> revient sur Accueil / TV en direct tout en haut
        // 3) Si on est déjà tout en haut sur Accueil / TV en direct -> 2e appui Retour sous 2,5 s pour quitter proprement
        BackHandler(enabled = !isOccluded) {
            appState.recordUserActivity()
            val now = System.currentTimeMillis()
            when {
                !topBarHasFocus -> {
                    showExitHint = false
                    appState.lastOpenedOriginKey = null
                    appState.homeScrollToTopNonce++
                    returnedToTopBarAtMs = now
                    scope.launch {
                        kotlinx.coroutines.delay(45)
                        val req = tabRequesters[appState.selectedTab] ?: tabRequesters[0]
                        runCatching { req?.requestFocus() }
                    }
                }
                appState.selectedTab != 0 -> {
                    showExitHint = false
                    appState.lastOpenedOriginKey = null
                    appState.selectedTab = 0
                    appState.homeScrollToTopNonce++
                    returnedToTopBarAtMs = now
                    scope.launch {
                        kotlinx.coroutines.delay(45)
                        runCatching { tabRequesters[0]?.requestFocus() }
                    }
                }
                else -> {
                    if (now - returnedToTopBarAtMs < 450L) return@BackHandler
                    if (showExitHint && (now - lastExitPromptMs) <= 2600L) {
                        activity?.finish()
                    } else {
                        lastExitPromptMs = now
                        showExitHint = true
                    }
                }
            }
        }

        var lastTopBarLRMs by remember { mutableLongStateOf(0L) }
        Box(
            Modifier
                .fillMaxSize()
                .onFocusChanged { anyFocusInShell = it.hasFocus }
        ) {
            Column(Modifier.fillMaxSize()) {
                val tabsHandledByEnterNonce = true
                BoxWithConstraints(
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(Color(0xFF08080D))
                ) {
                    val isUltraCompactTv = maxWidth < 920.dp && !tvProfile
                    val isCompactTv = maxWidth < 1080.dp && !tvProfile
                    val pillFont = if (isCompactTv) 10.5.sp else 12.sp
                    val pillIcon = if (isUltraCompactTv) 16.dp else if (isCompactTv) 13.dp else 14.dp
                    val pillPadH = if (isUltraCompactTv) 9.dp else if (isCompactTv) 7.dp else 10.dp
                    val pillPadV = if (isCompactTv) 6.dp else 8.dp
                    val pillGap = if (isCompactTv) 4.dp else 6.dp
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(if (isCompactTv) 6.dp else 10.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .onFocusChanged {
                                val wasInTop = topBarHasFocus
                                topBarHasFocus = it.hasFocus
                                // Ne remonte l'Accueil en haut qu'en entrant dans la barre haute depuis le contenu (pas en naviguant d'un onglet à l'autre !)
                                if (!wasInTop && it.hasFocus && appState.selectedTab == 0) {
                                    appState.homeScrollToTopNonce++
                                }
                            }
                            .onPreviewKeyEvent { ev ->
                                if (ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                                when (ev.key) {
                                    Key.DirectionLeft, Key.DirectionRight -> {
                                        // Anti-saut télécommande : 1 appui = exactement 1 case (absorbe les rebonds < 110 ms)
                                        val now = android.os.SystemClock.uptimeMillis()
                                        if (now - lastTopBarLRMs < 110L) true
                                        else {
                                            lastTopBarLRMs = now
                                            false
                                        }
                                    }
                                    Key.DirectionUp -> true // Verrouille le bord supérieur : jamais de perte de bulle blanche !
                                    Key.DirectionDown -> {
                                        if (tabsHandledByEnterNonce) {
                                            appState.enterTabContentNonce++
                                            true
                                        } else false
                                    }
                                    else -> false
                                }
                            }
                            .padding(horizontal = if (isCompactTv) 12.dp else 20.dp, vertical = 10.dp)
                    ) {
                        Text(
                            if (tvProfile) "${AppBrandTheme.brandUpper} TV" else AppBrandTheme.brandUpper,
                            color = if (AppBrandTheme.isPirateFlix) AppBrandTheme.accentBright else PirateFlixAccent,
                            fontFamily = AppBrandTheme.brandFontFamily,
                            fontSize = if (isCompactTv) 13.5.sp else 17.sp,
                            fontWeight = FontWeight.Black,
                            letterSpacing = if (isCompactTv) 0.8.sp else 1.4.sp,
                            maxLines = 1,
                            softWrap = false
                        )
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(pillGap, Alignment.CenterHorizontally),
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier.weight(1f)
                        ) {
                            tabs.forEachIndexed { pos, (idx, title, icon) ->
                                val tabReq = tabRequesters[idx]
                                val prevReq = if (pos > 0) tabRequesters[tabs[pos - 1].first] else null
                                val nextReq = if (pos < tabs.lastIndex) tabRequesters[tabs[pos + 1].first] else profileFocusRequester
                                val shortLabel = if (idx == 4) AppBrandTheme.brandName else title
                                val isSelTab = appState.selectedTab == idx
                                val displayTitle = if (isUltraCompactTv && !isSelTab) "" else shortLabel
                                val navMod = Modifier.focusProperties {
                                    left = prevReq ?: FocusRequester.Cancel
                                    if (nextReq != null) right = nextReq
                                }
                                PirateFlixFocusPill(
                                    text = displayTitle,
                                    icon = icon,
                                    selected = isSelTab,
                                    onClick = {
                                        appState.recordUserActivity()
                                        if (idx == 0 && appState.selectedTab == 0) appState.homeScrollToTopNonce++
                                        appState.selectedTab = idx
                                    },
                                    modifier = (if (tabReq != null) Modifier.focusRequester(tabReq) else Modifier).then(navMod),
                                    fontSize = pillFont,
                                    iconSize = pillIcon,
                                    iconSpacing = if (displayTitle.isEmpty()) 0.dp else if (isCompactTv) 4.dp else 5.dp,
                                    horizontalPadding = if (displayTitle.isEmpty()) 8.dp else pillPadH,
                                    verticalPadding = pillPadV
                                )
                            }
                        }
                        val lastTabReq = tabRequesters[tabs.last().first]
                        ProfileTopRightAvatar(
                            appState = appState,
                            compact = isCompactTv,
                            modifier = Modifier
                                .focusRequester(profileFocusRequester)
                                .focusProperties {
                                    if (lastTabReq != null) left = lastTabReq
                                    right = FocusRequester.Cancel
                                    up = FocusRequester.Cancel
                                }
                        )
                    }
                }
                HorizontalDivider(color = Color.White.copy(alpha = 0.08f), thickness = 1.dp)
                Box(Modifier.weight(1f)) {
                    if (tvProfile) {
                        when (appState.selectedTab) {
                            0 -> TvFreeboxHomeScreen(appState)
                            1 -> TvFavoritesScreen(appState)
                            2 -> TvSearchScreen(appState)
                            else -> SettingsScreen(appState)
                        }
                    } else {
                        when (appState.selectedTab) {
                            0 -> HomeScreen(appState)
                            1 -> FavoritesScreen(appState)
                            5 -> CalendarScreen(appState)
                            2 -> SearchScreen(appState)
                            3 -> RandomPickerScreen(appState)
                            7 -> CineChatScreen(appState)
                            6 -> AlphanemaScreen(appState)
                            else -> SettingsScreen(appState)
                        }
                    }
                }
            }
            if (showExitHint) {
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .padding(bottom = 28.dp)
                        .clip(RoundedCornerShape(999.dp))
                        .background(Color(0xE614141D))
                        .border(1.dp, Color.White.copy(alpha = 0.25f), RoundedCornerShape(999.dp))
                        .padding(horizontal = 20.dp, vertical = 10.dp)
                ) {
                    Text(
                        "Appuyez à nouveau sur Retour pour quitter PirateFlix",
                        color = Color.White,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }
            val relBanner = appState.releaseAlertBanner
            if (!relBanner.isNullOrBlank()) {
                LaunchedEffect(relBanner) {
                    kotlinx.coroutines.delay(5500L)
                    if (appState.releaseAlertBanner == relBanner) appState.releaseAlertBanner = null
                }
                Box(
                    modifier = Modifier
                        .align(Alignment.TopCenter)
                        .padding(top = 66.dp, start = 24.dp, end = 24.dp)
                        .clip(RoundedCornerShape(999.dp))
                        .background(Color(0xF0121B28))
                        .border(1.5.dp, AppBrandTheme.accentBright, RoundedCornerShape(999.dp))
                        .padding(horizontal = 20.dp, vertical = 10.dp)
                ) {
                    Text(
                        relBanner,
                        color = Color.White,
                        fontSize = 13.5.sp,
                        fontWeight = FontWeight.Bold,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
        }
    } else {
        // Téléphone / Tablette Android : barre haute + barre basse tactile avec glissement du doigt (scrubbing) & bascule automatique au relâchement !
        val haptic = LocalHapticFeedback.current
        val density = LocalDensity.current
        var scrubHoveredIdx by remember(tvProfile) { mutableStateOf<Int?>(null) }
        var scrubPointerX by remember { mutableFloatStateOf(0f) }
        var bottomBarWidthPx by remember { mutableFloatStateOf(1f) }
        var pageSwipeTarget by remember(tvProfile) { mutableStateOf<Triple<Int, String, ImageVector>?>(null) }
        var pageSwipeDirLeft by remember { mutableStateOf(false) }

        Scaffold(
            containerColor = AppBrandTheme.bg,
            topBar = {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .statusBarsPadding()
                        .padding(horizontal = 16.dp, vertical = 10.dp)
                ) {
                    Text(
                        if (tvProfile) "${AppBrandTheme.brandUpper} TV" else AppBrandTheme.brandUpper,
                        color = if (AppBrandTheme.isPirateFlix) AppBrandTheme.accentBright else PirateFlixAccent,
                        fontFamily = AppBrandTheme.brandFontFamily,
                        fontSize = 22.sp,
                        fontWeight = FontWeight.Black,
                        letterSpacing = 1.6.sp
                    )
                    Spacer(Modifier.weight(1f))
                    ProfileTopRightAvatar(appState)
                }
            },
            bottomBar = {
                Surface(
                    color = AppBrandTheme.surface,
                    tonalElevation = 0.dp
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(4.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .navigationBarsPadding()
                            .padding(horizontal = 6.dp, vertical = 7.dp)
                            .onSizeChanged { bottomBarWidthPx = it.width.coerceAtLeast(1).toFloat() }
                            .pointerInput(tabs) {
                                val touchSlop = viewConfiguration.touchSlop
                                awaitEachGesture {
                                    val down = awaitFirstDown(requireUnconsumed = false)
                                    val startX = down.position.x
                                    var isScrubbing = false
                                    var lastTabId: Int? = null
                                    while (true) {
                                        val ev = awaitPointerEvent()
                                        val ch = ev.changes.firstOrNull { it.id == down.id } ?: break
                                        if (!ch.pressed) {
                                            if (isScrubbing && lastTabId != null) {
                                                appState.recordUserActivity()
                                                if (lastTabId == 0 && appState.selectedTab == 0) appState.homeScrollToTopNonce++
                                                appState.selectedTab = lastTabId!!
                                                ch.consume()
                                            }
                                            scrubHoveredIdx = null
                                            break
                                        }
                                        val curX = ch.position.x
                                        if (!isScrubbing && kotlin.math.abs(curX - startX) >= touchSlop * 0.7f) {
                                            isScrubbing = true
                                        }
                                        if (isScrubbing) {
                                            ch.consume()
                                            val frac = (curX / bottomBarWidthPx).coerceIn(0f, 0.9999f)
                                            val tabPos = (frac * tabs.size).toInt().coerceIn(0, tabs.lastIndex)
                                            val tabId = tabs[tabPos].first
                                            scrubPointerX = curX
                                            if (tabId != lastTabId) {
                                                lastTabId = tabId
                                                scrubHoveredIdx = tabId
                                                runCatching { haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove) }
                                            }
                                        }
                                    }
                                    scrubHoveredIdx = null
                                }
                            }
                    ) {
                        tabs.forEach { (idx, title, icon) ->
                            val isScrubTarget = scrubHoveredIdx == idx
                            val selected = if (scrubHoveredIdx != null) isScrubTarget else (appState.selectedTab == idx)
                            val shortTitle = if (idx == 4) AppBrandTheme.brandName else title
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.Center,
                                modifier = Modifier
                                    .then(if (selected) Modifier.wrapContentWidth() else Modifier.weight(1f))
                                    .heightIn(min = 42.dp)
                                    .semantics(mergeDescendants = true) {
                                        contentDescription = shortTitle
                                        role = Role.Tab
                                        this.selected = appState.selectedTab == idx
                                    }
                                    .clip(RoundedCornerShape(999.dp))
                                    .background(
                                        when {
                                            isScrubTarget -> AppBrandTheme.accent.copy(alpha = 0.45f)
                                            selected -> AppBrandTheme.accent.copy(alpha = 0.28f)
                                            else -> Color.Transparent
                                        }
                                    )
                                    .border(
                                        width = if (isScrubTarget) 1.5.dp else if (selected) 1.dp else 0.dp,
                                        color = if (isScrubTarget) Color.White.copy(alpha = 0.85f) else if (selected) AppBrandTheme.accentBright.copy(alpha = 0.6f) else Color.Transparent,
                                        shape = RoundedCornerShape(999.dp)
                                    )
                                    .clickable {
                                        appState.recordUserActivity()
                                        if (idx == 0 && appState.selectedTab == 0) appState.homeScrollToTopNonce++
                                        appState.selectedTab = idx
                                    }
                                    .padding(horizontal = if (selected) 12.dp else 4.dp, vertical = 8.dp)
                            ) {
                                Icon(
                                    icon,
                                    contentDescription = shortTitle,
                                    tint = if (selected) Color.White else Color(0xFF8E96A8),
                                    modifier = Modifier.size(19.dp)
                                )
                                if (selected) {
                                    Spacer(Modifier.width(5.dp))
                                    Text(
                                        shortTitle,
                                        color = Color.White,
                                        fontSize = 11.5.sp,
                                        fontWeight = FontWeight.Bold,
                                        maxLines = 1,
                                        softWrap = false,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                            }
                        }
                    }
                }
            }
        ) { inner ->
            Box(
                Modifier
                    .fillMaxSize()
                    .padding(inner)
                    .pointerInput(tabs, appState.selectedTab) {
                        val thresholdPx = with(density) { 64.dp.toPx() }
                        awaitEachGesture {
                            val down = awaitFirstDown(requireUnconsumed = false)
                            val startX = down.position.x
                            val startY = down.position.y
                            var lockedH = false
                            var aborted = false
                            var chosenTarget: Triple<Int, String, ImageVector>? = null
                            while (true) {
                                val ev = awaitPointerEvent(PointerEventPass.Final)
                                val ch = ev.changes.firstOrNull { it.id == down.id } ?: break
                                if (!ch.pressed) {
                                    if (chosenTarget != null && !aborted) {
                                        appState.recordUserActivity()
                                        appState.selectedTab = chosenTarget.first
                                    }
                                    pageSwipeTarget = null
                                    break
                                }
                                // Si un carrousel horizontal (LazyRow) a déjà consommé le geste, on n'interfère JAMAIS !
                                if (ch.isConsumed) {
                                    aborted = true
                                    pageSwipeTarget = null
                                    continue
                                }
                                if (aborted) continue
                                val dx = ch.position.x - startX
                                val dy = ch.position.y - startY
                                if (!lockedH) {
                                    if (kotlin.math.abs(dx) < 22f && kotlin.math.abs(dy) < 22f) continue
                                    if (kotlin.math.abs(dx) > kotlin.math.abs(dy) * 1.6f) lockedH = true
                                    else { aborted = true; continue }
                                }
                                val curPos = tabs.indexOfFirst { it.first == appState.selectedTab }.coerceAtLeast(0)
                                val nextPos = if (dx < 0f) curPos + 1 else curPos - 1
                                if (nextPos in tabs.indices && kotlin.math.abs(dx) >= thresholdPx) {
                                    val cand = tabs[nextPos]
                                    if (chosenTarget?.first != cand.first) {
                                        chosenTarget = cand
                                        pageSwipeDirLeft = dx < 0f
                                        pageSwipeTarget = cand
                                        runCatching { haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove) }
                                    }
                                } else {
                                    chosenTarget = null
                                    pageSwipeTarget = null
                                }
                            }
                            pageSwipeTarget = null
                        }
                    }
            ) {
                if (tvProfile) {
                    when (appState.selectedTab) {
                        0 -> TvFreeboxHomeScreen(appState)
                        1 -> TvFavoritesScreen(appState)
                        2 -> TvSearchScreen(appState)
                        else -> SettingsScreen(appState)
                    }
                } else {
                    when (appState.selectedTab) {
                        0 -> HomeScreen(appState)
                        1 -> FavoritesScreen(appState)
                        5 -> CalendarScreen(appState)
                        2 -> SearchScreen(appState)
                        3 -> RandomPickerScreen(appState)
                        7 -> CineChatScreen(appState)
                        6 -> AlphanemaScreen(appState)
                        else -> SettingsScreen(appState)
                    }
                }
                // Bulle flottante d'aperçu pendant le glissement tactile (barre basse ou balayage page)
                val previewTab = scrubHoveredIdx?.let { id -> tabs.firstOrNull { it.first == id } } ?: pageSwipeTarget
                if (previewTab != null) {
                    val pLabel = if (previewTab.first == 4) AppBrandTheme.brandName else previewTab.second
                    val displayTxt = if (scrubHoveredIdx == null && pageSwipeTarget != null) {
                        if (pageSwipeDirLeft) "$pLabel →" else "← $pLabel"
                    } else pLabel
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .padding(bottom = 14.dp)
                            .clip(RoundedCornerShape(999.dp))
                            .background(Color(0xF50B1522))
                            .border(1.5.dp, AppBrandTheme.accentBright, RoundedCornerShape(999.dp))
                            .padding(horizontal = 18.dp, vertical = 9.dp)
                    ) {
                        Icon(previewTab.third, contentDescription = null, tint = Color.White, modifier = Modifier.size(18.dp))
                        Text(displayTxt, color = Color.White, fontSize = 14.sp, fontWeight = FontWeight.Black)
                    }
                }
                val mobRelBanner = appState.releaseAlertBanner
                if (!mobRelBanner.isNullOrBlank()) {
                    LaunchedEffect(mobRelBanner) {
                        kotlinx.coroutines.delay(5500L)
                        if (appState.releaseAlertBanner == mobRelBanner) appState.releaseAlertBanner = null
                    }
                    Box(
                        modifier = Modifier
                            .align(Alignment.TopCenter)
                            .padding(top = 10.dp, start = 16.dp, end = 16.dp)
                            .clip(RoundedCornerShape(18.dp))
                            .background(Color(0xF0121B28))
                            .border(1.5.dp, AppBrandTheme.accentBright, RoundedCornerShape(18.dp))
                            .padding(horizontal = 16.dp, vertical = 10.dp)
                    ) {
                        Text(
                            mobRelBanner,
                            color = Color.White,
                            fontSize = 13.sp,
                            fontWeight = FontWeight.Bold,
                            maxLines = 3,
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun ProfileTopRightAvatar(appState: AppState, modifier: Modifier = Modifier, compact: Boolean = false) {
    val prof = appState.activeProfile
    val interactionSource = remember { MutableInteractionSource() }
    var isFocused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(
        targetValue = if (isFocused) 1.06f else 1.0f,
        animationSpec = tween(durationMillis = 115, easing = FastOutSlowInEasing),
        label = "profileTopFocusScale"
    )
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(if (compact) 5.dp else 7.dp),
        modifier = modifier
            .wrapContentWidth(unbounded = false)
            .zIndex(if (isFocused) 10f else 0f)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .clip(RoundedCornerShape(999.dp))
            .background(if (isFocused) Color.White else Color(0xFF1B1B26))
            .border(
                width = if (isFocused) 3.dp else 1.dp,
                color = if (isFocused) Color.White else Color.White.copy(alpha = 0.22f),
                shape = RoundedCornerShape(999.dp)
            )
            .onFocusChanged { isFocused = it.isFocused || it.hasFocus }
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = { appState.showProfilePicker = true }
            )
            .padding(start = 4.dp, end = if (compact) 9.dp else 12.dp, top = 4.dp, bottom = 4.dp)
    ) {
        ProfileAvatarContent(
            profile = prof,
            letterFontSize = if (compact) 11.sp else 12.sp,
            modifier = Modifier
                .size(if (compact) 23.dp else 26.dp)
                .clip(CircleShape)
        )
        Text(
            prof?.name ?: "Profil",
            color = if (isFocused) Color.Black else Color.White,
            fontWeight = FontWeight.Bold,
            fontSize = if (compact) 11.5.sp else 13.sp,
            maxLines = 1,
            softWrap = false,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.widthIn(max = if (compact) 74.dp else 110.dp)
        )
    }
}
