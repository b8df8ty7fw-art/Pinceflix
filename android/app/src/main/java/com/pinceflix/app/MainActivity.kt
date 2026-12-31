package com.pinceflix.app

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
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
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
import com.pinceflix.app.store.AppState
import com.pinceflix.app.ui.*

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

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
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
                CompositionLocalProvider(LocalPinceflixAppState provides appState) {
                    PinceflixRoot(appState)
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        appState.isAppInForeground = true
        appState.recordUserActivity()
        if (appState.autoReadSubtitles) {
            com.pinceflix.app.data.TalkBackSubtitleEngine.warmUpNeuralServer()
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
private fun PinceflixRoot(appState: AppState) {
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
            durationMillis = 820,
            easing = androidx.compose.animation.core.FastOutSlowInEasing
        ),
        label = "shellIntroAlpha"
    )
    val shellIntroScale by androidx.compose.animation.core.animateFloatAsState(
        targetValue = if (appState.showIntroNow) 1.018f else 1f,
        animationSpec = androidx.compose.animation.core.tween(
            durationMillis = 820,
            easing = androidx.compose.animation.core.FastOutSlowInEasing
        ),
        label = "shellIntroScale"
    )

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF0A0A0F))
    ) {
        // Garder MainShell monté en arrière-plan dès le lancement :
        // 1) permet un fondu enchaîné cinéma fluide depuis l'intro vers l'accueil sans coupure sèche ;
        // 2) en quittant un film, une fiche détail ou une collection, on retrouve EXACTEMENT la ligne et l'affiche précise !
        if (appState.activeProfile != null) {
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .graphicsLayer {
                        alpha = shellIntroAlpha
                        scaleX = shellIntroScale
                        scaleY = shellIntroScale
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
            enter = androidx.compose.animation.fadeIn(androidx.compose.animation.core.tween(120)),
            exit = androidx.compose.animation.fadeOut(
                androidx.compose.animation.core.tween(820, easing = androidx.compose.animation.core.FastOutSlowInEasing)
            ) + androidx.compose.animation.scaleOut(
                targetScale = 1.035f,
                animationSpec = androidx.compose.animation.core.tween(820, easing = androidx.compose.animation.core.FastOutSlowInEasing)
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
                        "Mise à jour Pinceflix ${appState.availableUpdateVersion?.let { "v$it" } ?: ""}",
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
                                color = PinceflixRed,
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
                            PinceflixFocusButton(
                                text = "Relancer l'installation",
                                primary = true,
                                onClick = { appState.downloadAndInstallUpdate(ctx) }
                            )
                            if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O && !ctx.packageManager.canRequestPackageInstalls()) {
                                PinceflixFocusButton(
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
                        PinceflixFocusButton(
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
            Triple(6, "Alphanéma", Icons.Default.Movie),
            Triple(4, "Mon ${AppBrandTheme.brandName}", Icons.Default.Person)
        )
    }

    if (appState.isTV) {
        // Barre unique tout en haut sur Android TV / Google TV :
        // Ne force le focus sur l'onglet actif qu'au tout premier lancement (jamais de retour involontaire vers Accueil !)
        val tabRequesters = remember(tvProfile) { tabs.associate { it.first to FocusRequester() } }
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
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    modifier = Modifier
                        .fillMaxWidth()
                        .background(Color(0xFF08080D))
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
                        .padding(horizontal = 20.dp, vertical = 12.dp)
                ) {
                    Text(
                        if (tvProfile) "${AppBrandTheme.brandUpper} TV" else AppBrandTheme.brandUpper,
                        color = if (AppBrandTheme.isPirateFlix) AppBrandTheme.accentBright else PinceflixRed,
                        fontFamily = AppBrandTheme.brandFontFamily,
                        fontSize = 17.sp,
                        fontWeight = FontWeight.Black,
                        letterSpacing = 1.4.sp,
                        maxLines = 1,
                        softWrap = false
                    )
                    Spacer(Modifier.weight(1f))
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        tabs.forEachIndexed { pos, (idx, title, icon) ->
                            val tabReq = tabRequesters[idx]
                            val edgeMod = if (pos == 0) Modifier.focusProperties { left = FocusRequester.Cancel } else Modifier
                            PinceflixFocusPill(
                                text = title,
                                icon = icon,
                                selected = appState.selectedTab == idx,
                                onClick = {
                                    appState.recordUserActivity()
                                    if (idx == 0 && appState.selectedTab == 0) appState.homeScrollToTopNonce++
                                    appState.selectedTab = idx
                                },
                                modifier = (if (tabReq != null) Modifier.focusRequester(tabReq) else Modifier).then(edgeMod),
                                fontSize = 12.sp,
                                iconSize = 14.dp,
                                iconSpacing = 5.dp,
                                horizontalPadding = 10.dp,
                                verticalPadding = 8.dp
                            )
                        }
                    }
                    Spacer(Modifier.weight(1f))
                    ProfileTopRightAvatar(
                        appState = appState,
                        modifier = Modifier.focusProperties { right = FocusRequester.Cancel }
                    )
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
                        "Appuyez à nouveau sur Retour pour quitter Pinceflix",
                        color = Color.White,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                }
            }
        }
    } else {
        // Téléphone / Tablette Android : barre haute + barre basse 1 seule ligne (portrait & paysage)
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
                        color = if (AppBrandTheme.isPirateFlix) AppBrandTheme.accentBright else PinceflixRed,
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
                        horizontalArrangement = Arrangement.spacedBy(2.dp),
                        modifier = Modifier
                            .fillMaxWidth()
                            .navigationBarsPadding()
                            .padding(horizontal = 4.dp, vertical = 6.dp)
                    ) {
                        tabs.forEach { (idx, title, icon) ->
                            val selected = appState.selectedTab == idx
                            val shortTitle = if (idx == 4) AppBrandTheme.brandName else title
                            Column(
                                horizontalAlignment = Alignment.CenterHorizontally,
                                verticalArrangement = Arrangement.Center,
                                modifier = Modifier
                                    .weight(1f)
                                    .semantics(mergeDescendants = true) {
                                        contentDescription = shortTitle
                                        role = Role.Tab
                                        this.selected = selected
                                    }
                                    .clip(RoundedCornerShape(14.dp))
                                    .background(if (selected) AppBrandTheme.accent else Color.Transparent)
                                    .clickable {
                                        appState.recordUserActivity()
                                        if (idx == 0 && appState.selectedTab == 0) appState.homeScrollToTopNonce++
                                        appState.selectedTab = idx
                                    }
                                    .padding(vertical = 6.dp, horizontal = 2.dp)
                            ) {
                                Icon(
                                    icon,
                                    contentDescription = shortTitle,
                                    tint = if (selected) Color.White else Color(0xFF8E8E9D),
                                    modifier = Modifier.size(18.dp)
                                )
                                Spacer(Modifier.height(2.dp))
                                Text(
                                    shortTitle,
                                    color = if (selected) Color.White else Color(0xFF8E8E9D),
                                    fontSize = 8.5.sp,
                                    fontWeight = if (selected) FontWeight.Bold else FontWeight.SemiBold,
                                    maxLines = 1,
                                    softWrap = false,
                                    overflow = TextOverflow.Ellipsis
                                )
                            }
                        }
                    }
                }
            }
        ) { inner ->
            Box(Modifier.fillMaxSize().padding(inner)) {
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
                        6 -> AlphanemaScreen(appState)
                        else -> SettingsScreen(appState)
                    }
                }
            }
        }
    }
}

@Composable
private fun ProfileTopRightAvatar(appState: AppState, modifier: Modifier = Modifier) {
    val prof = appState.activeProfile
    val interactionSource = remember { MutableInteractionSource() }
    var isFocused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(
        targetValue = if (isFocused) 1.045f else 1.0f,
        animationSpec = tween(durationMillis = 115, easing = FastOutSlowInEasing),
        label = "profileTopFocusScale"
    )
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(7.dp),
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
            .padding(start = 5.dp, end = 12.dp, top = 5.dp, bottom = 5.dp)
    ) {
        ProfileAvatarContent(
            profile = prof,
            letterFontSize = 12.sp,
            modifier = Modifier
                .size(26.dp)
                .clip(CircleShape)
        )
        Text(
            prof?.name ?: "Profil",
            color = if (isFocused) Color.Black else Color.White,
            fontWeight = FontWeight.Bold,
            fontSize = 13.sp,
            maxLines = 1,
            softWrap = false
        )
    }
}
