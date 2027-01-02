package com.pirateflix.app.ui

import android.content.Intent
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.focusable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.pirateflix.app.BuildConfig
import com.pirateflix.app.data.*
import com.pirateflix.app.store.AppState
import kotlinx.coroutines.launch

private enum class AndroidSettingsCat(val title: String, val icon: ImageVector, val color: Color) {
    PLAYBACK("Lecture & Audio", Icons.Default.PlayCircle, PirateFlixAccent),
    ACCOUNTS("Comptes & Synchro", Icons.Default.Sync, Color(0xFF2563EB)),
    ACCESSIBILITY("Voix HD & ST", Icons.Default.RecordVoiceOver, Color(0xFF9333EA)),
    PROFILES("Profils & Ma liste", Icons.Default.People, Color(0xFFEA580C)),
    METADATA("TMDB & Goûts", Icons.Default.AutoAwesome, Color(0xFF16A34A)),
    GUIDE("Guide & MàJ", Icons.Default.Info, Color(0xFF64748B))
}

@Composable
fun SettingsScreen(appState: AppState) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var selectedCat by remember { mutableStateOf(AndroidSettingsCat.PLAYBACK) }
    val voiceTester = remember { TalkBackSubtitleEngine(context) }

    var nuvioEmailIn by remember { mutableStateOf("") }
    var nuvioPassIn by remember { mutableStateOf("") }
    var traktIdIn by remember { mutableStateOf(appState.traktClientId) }
    var traktSecIn by remember { mutableStateOf(appState.traktClientSecret) }
    var simklIdIn by remember { mutableStateOf(appState.simklClientId) }
    var tmdbIn by remember(appState.activeProfileId, appState.activeProfile?.tmdbApiKey) {
        mutableStateOf(appState.activeProfile?.tmdbApiKey ?: "")
    }
    var newProfName by remember { mutableStateOf("") }
    var newProfUrl by remember { mutableStateOf("") }

    DisposableEffect(Unit) { onDispose { voiceTester.release() } }
    LaunchedEffect(Unit) { if (appState.updateStatus.isEmpty()) appState.checkForUpdate() }

    if (appState.isTV) {
        // Vue 2 colonnes Android TV / Google TV ultra-fluide :
        // - Flèche Droite ou OK sur une catégorie -> entre directement sur le 1er contrôle du panneau de droite
        // - Flèche Gauche ou Retour dans le panneau de droite -> revient directement sur la catégorie active à gauche (jamais vers Accueil !)
        val catRequesters = remember { AndroidSettingsCat.entries.associateWith { FocusRequester() } }
        val rightFirstFocus = remember(selectedCat) { FocusRequester() }
        val rightListState = rememberLazyListState()
        val activeCatFocus = catRequesters[selectedCat] ?: catRequesters.values.first()
        var rightPaneHasFocus by remember { mutableStateOf(false) }

        BackHandler(enabled = rightPaneHasFocus) {
            runCatching { activeCatFocus.requestFocus() }
        }
        OnNonceChange(appState.enterTabContentNonce) {
            if (appState.isTV && appState.selectedTab == 4) {
                runCatching { activeCatFocus.requestFocus() }
            }
        }

        val catEntries = AndroidSettingsCat.entries
        Row(
            modifier = Modifier
                .fillMaxSize()
                .padding(horizontal = 36.dp, vertical = 14.dp),
            horizontalArrangement = Arrangement.spacedBy(24.dp)
        ) {
            LazyColumn(
                modifier = Modifier
                    .width(330.dp)
                    .focusGroup()
                    .onPreviewKeyEvent { ev ->
                        // Empêche Flèche Gauche depuis la colonne des catégories de sortir vers Accueil
                        ev.type == KeyEventType.KeyDown && ev.key == Key.DirectionLeft
                    },
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                item { SettingsSummaryBanner(appState) }
                items(catEntries.size) { catIdx ->
                    val cat = catEntries[catIdx]
                    val sel = selectedCat == cat
                    val req = catRequesters[cat]!!
                    PirateFlixFocusRow(
                        onClick = {
                            selectedCat = cat
                            scope.launch {
                                rightListState.scrollToItem(0)
                                kotlinx.coroutines.delay(50)
                                runCatching { rightFirstFocus.requestFocus() }
                            }
                        },
                        onFocused = {
                            // Change automatiquement de section dès que le curseur blanc passe dessus
                            if (selectedCat != cat) {
                                selectedCat = cat
                                scope.launch { rightListState.scrollToItem(0) }
                            }
                        },
                        selected = sel,
                        unfocusedBg = Color(0xFF151520),
                        selectedBg = PirateFlixAccent,
                        modifier = Modifier
                            .fillMaxWidth()
                            .focusRequester(req)
                            .focusProperties { right = rightFirstFocus }
                            .onPreviewKeyEvent { ev ->
                                if (ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                                when (ev.key) {
                                    Key.DirectionUp -> {
                                        if (catIdx == 0) {
                                            appState.focusTopBarNonce++
                                            true
                                        } else {
                                            runCatching { catRequesters[catEntries[catIdx - 1]]?.requestFocus() }
                                            true
                                        }
                                    }
                                    Key.DirectionDown -> {
                                        if (catIdx + 1 < catEntries.size) {
                                            runCatching { catRequesters[catEntries[catIdx + 1]]?.requestFocus() }
                                        }
                                        true
                                    }
                                    else -> false
                                }
                            }
                    ) { isFocused ->
                        Box(
                            modifier = Modifier.size(36.dp).clip(RoundedCornerShape(9.dp)).background(if (isFocused) cat.color else if (sel) Color.Black.copy(alpha = 0.28f) else cat.color),
                            contentAlignment = Alignment.Center
                        ) { Icon(cat.icon, contentDescription = null, tint = Color.White, modifier = Modifier.size(20.dp)) }
                        Spacer(Modifier.width(12.dp))
                        Text(cat.title, color = if (isFocused) Color.Black else Color.White, fontWeight = FontWeight.Bold, fontSize = 16.sp)
                    }
                }
            }

            LazyColumn(
                state = rightListState,
                modifier = Modifier
                    .weight(1f)
                    .focusGroup()
                    .onFocusChanged { rightPaneHasFocus = it.hasFocus }
                    .focusProperties { left = activeCatFocus },
                verticalArrangement = Arrangement.spacedBy(14.dp),
                contentPadding = PaddingValues(bottom = 36.dp)
            ) {
                item(key = selectedCat.name) {
                    CategoryDetailContent(
                        cat = selectedCat, appState = appState, voiceTester = voiceTester,
                        nuvioEmailIn = nuvioEmailIn, onNuvioEmail = { nuvioEmailIn = it },
                        nuvioPassIn = nuvioPassIn, onNuvioPass = { nuvioPassIn = it },
                        traktIdIn = traktIdIn, onTraktId = { traktIdIn = it },
                        traktSecIn = traktSecIn, onTraktSec = { traktSecIn = it },
                        simklIdIn = simklIdIn, onSimklId = { simklIdIn = it },
                        tmdbIn = tmdbIn, onTmdb = { tmdbIn = it },
                        newProfName = newProfName, onNewProfName = { newProfName = it },
                        newProfUrl = newProfUrl, onNewProfUrl = { newProfUrl = it },
                        onOpenUrl = { u -> context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(u))) },
                        firstItemFocus = rightFirstFocus,
                        backToSidebarFocus = activeCatFocus
                    )
                }
            }
        }
    } else {
        // Vue Téléphone / Tablette : bandeau catégories FIXE tout en haut (plus besoin de remonter en haut pour changer de section !)
        Column(modifier = Modifier.fillMaxSize()) {
            LazyRow(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                contentPadding = PaddingValues(horizontal = 16.dp, vertical = 10.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .background(Color(0xFF0E0E15))
            ) {
                items(AndroidSettingsCat.entries) { cat ->
                    PirateFlixFocusPill(
                        text = cat.title,
                        icon = cat.icon,
                        selected = selectedCat == cat,
                        onClick = { selectedCat = cat },
                        fontSize = 13.sp,
                        horizontalPadding = 14.dp,
                        verticalPadding = 8.dp
                    )
                }
            }
            LazyColumn(
                modifier = Modifier.weight(1f).fillMaxWidth().padding(horizontal = 16.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
                contentPadding = PaddingValues(top = 10.dp, bottom = 36.dp)
            ) {
                item { SettingsSummaryBanner(appState) }
                item {
                    CategoryDetailContent(
                        cat = selectedCat, appState = appState, voiceTester = voiceTester,
                        nuvioEmailIn = nuvioEmailIn, onNuvioEmail = { nuvioEmailIn = it },
                        nuvioPassIn = nuvioPassIn, onNuvioPass = { nuvioPassIn = it },
                        traktIdIn = traktIdIn, onTraktId = { traktIdIn = it },
                        traktSecIn = traktSecIn, onTraktSec = { traktSecIn = it },
                        simklIdIn = simklIdIn, onSimklId = { simklIdIn = it },
                        tmdbIn = tmdbIn, onTmdb = { tmdbIn = it },
                        newProfName = newProfName, onNewProfName = { newProfName = it },
                        newProfUrl = newProfUrl, onNewProfUrl = { newProfUrl = it },
                        onOpenUrl = { u -> context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(u))) }
                    )
                }
            }
        }
    }
}

@Composable
private fun SettingsSummaryBanner(appState: AppState) {
    var showWpDialog by remember { mutableStateOf(false) }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(Color(0xFF151520))
            .padding(14.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(appState.activeProfile?.name ?: "PirateFlix", color = Color.White, fontWeight = FontWeight.Black, fontSize = 16.sp)
            Spacer(Modifier.weight(1f))
            Text("v${BuildConfig.VERSION_NAME}", color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Bold,
                modifier = Modifier.clip(RoundedCornerShape(999.dp)).background(PirateFlixAccent.copy(alpha = 0.35f)).padding(horizontal = 8.dp, vertical = 3.dp))
        }
        Text("Réglages indépendants propres à ce profil", color = Color.White.copy(alpha = 0.65f), fontSize = 11.sp)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            StatusChip("Nuvio", appState.nuvioEmail != null)
            StatusChip("Trakt", appState.traktUsername != null)
            StatusChip("Simkl", appState.simklUsername != null)
        }
        PirateFlixFocusButton(
            text = if (com.pirateflix.app.data.WatchPartyManager.isActive) "👥 Watch Party active (${com.pirateflix.app.data.WatchPartyManager.roomCode})" else "👥 Watch Party (Rejoindre / Partager)",
            primary = true,
            fontSize = 12.sp,
            horizontalPadding = 12.dp,
            verticalPadding = 8.dp,
            onClick = { showWpDialog = true }
        )
    }
    if (showWpDialog) {
        WatchPartyDialog(
            appState = appState,
            contextMedia = null,
            isCurrentlyPlaying = false,
            onDismiss = { showWpDialog = false }
        )
    }
}

@Composable
private fun StatusChip(label: String, active: Boolean) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(5.dp),
        modifier = Modifier
            .clip(RoundedCornerShape(999.dp))
            .background(if (active) Color(0xFF16A34A).copy(alpha = 0.25f) else Color.White.copy(alpha = 0.08f))
            .padding(horizontal = 8.dp, vertical = 4.dp)
    ) {
        Box(Modifier.size(7.dp).clip(CircleShape).background(if (active) Color(0xFF4ADE80) else Color.White.copy(alpha = 0.3f)))
        Text(label, color = if (active) Color(0xFF86EFAC) else Color.White.copy(alpha = 0.65f), fontSize = 11.sp, fontWeight = FontWeight.Bold)
    }
}

@Composable
private fun SettingsCard(title: String, content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(16.dp))
            .background(Color(0xFF14141F))
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Text(title, color = Color.White, fontWeight = FontWeight.Bold, fontSize = 16.sp)
        content()
    }
}

@Composable
private fun QRBlock(qr: QRLoginSession, waitingText: String, onRetry: () -> Unit, onCancel: () -> Unit) {
    val bmp = remember(qr.qrURL) { QRCodeHelper.generate(qr.qrURL, 360) }
    Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.fillMaxWidth().padding(vertical = 8.dp)) {
        if (bmp != null) {
            Image(
                bitmap = bmp.asImageBitmap(),
                contentDescription = "QR Code ${qr.userCode}",
                modifier = Modifier.size(180.dp).clip(RoundedCornerShape(12.dp)).background(Color.White).padding(8.dp)
            )
            Spacer(Modifier.height(8.dp))
        }
        Text(qr.userCode, color = Color.White, fontSize = 26.sp, fontWeight = FontWeight.Black, fontFamily = FontFamily.Monospace, letterSpacing = 4.sp)
        Text("Scannez ou ouvrez ${qr.verificationURI}", color = Color.White.copy(alpha = 0.72f), fontSize = 12.sp)
        Text(waitingText, color = Color(0xFFFBBF24), fontSize = 12.sp)
        Spacer(Modifier.height(8.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            PirateFlixFocusButton(text = "Nouveau QR", onClick = onRetry)
            PirateFlixFocusButton(text = "Annuler", onClick = onCancel)
        }
    }
}

@Composable
private fun CategoryDetailContent(
    cat: AndroidSettingsCat,
    appState: AppState,
    voiceTester: TalkBackSubtitleEngine,
    nuvioEmailIn: String, onNuvioEmail: (String) -> Unit,
    nuvioPassIn: String, onNuvioPass: (String) -> Unit,
    traktIdIn: String, onTraktId: (String) -> Unit,
    traktSecIn: String, onTraktSec: (String) -> Unit,
    simklIdIn: String, onSimklId: (String) -> Unit,
    tmdbIn: String, onTmdb: (String) -> Unit,
    newProfName: String, onNewProfName: (String) -> Unit,
    newProfUrl: String, onNewProfUrl: (String) -> Unit,
    onOpenUrl: (String) -> Unit,
    firstItemFocus: FocusRequester? = null,
    backToSidebarFocus: FocusRequester? = null
) {
    val scope = rememberCoroutineScope()
    val context = LocalContext.current
    val firstMod = if (firstItemFocus != null) Modifier.focusRequester(firstItemFocus) else Modifier
    val leftBackMod = if (backToSidebarFocus != null) Modifier.focusProperties { left = backToSidebarFocus } else Modifier

    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
        when (cat) {
            AndroidSettingsCat.PLAYBACK -> {
                SettingsCard("Fin d'épisode & Enchaînement") {
                    PirateFlixFocusSwitchRow(
                        title = "Enchaîner automatiquement les épisodes courts (< 10 min)",
                        subtitle = if (appState.autoPlayShortEpisodes)
                            "Activé par défaut : enchaîne automatiquement les séries à épisodes courts (ex. Kaamelott, Bref…) sans affecter les épisodes longs."
                        else
                            "Désactivé : les épisodes courts (< 10 min) ne s'enchaînent plus automatiquement.",
                        checked = appState.autoPlayShortEpisodes,
                        onCheckedChange = { appState.autoPlayShortEpisodes = it; appState.saveSettings() },
                        modifier = firstMod.then(leftBackMod)
                    )
                    PirateFlixFocusSwitchRow(
                        title = "Enchaîner automatiquement tous les épisodes (10 s)",
                        subtitle = if (appState.autoPlayNextEpisode) "Activé : lance automatiquement l'épisode suivant après 10 s sur toutes les séries."
                        else "Désactivé (recommandé pour les épisodes longs) : affiche « Lancer l'épisode suivant » ou « Revenir à l'accueil ».",
                        checked = appState.autoPlayNextEpisode,
                        onCheckedChange = { appState.autoPlayNextEpisode = it; appState.saveSettings() },
                        modifier = leftBackMod
                    )
                }

                SettingsCard("Langue par défaut (VF / VOSTFR) & Sources") {
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        PlaybackLanguageMode.entries.forEach { mode ->
                            PirateFlixFocusPill(
                                text = mode.shortLabel,
                                selected = appState.playbackLanguageMode == mode,
                                onClick = { appState.playbackLanguageMode = mode; appState.saveSettings() },
                                fontSize = 14.sp,
                                horizontalPadding = 16.dp,
                                verticalPadding = 9.dp
                            )
                        }
                    }
                    Text(appState.playbackLanguageMode.label, color = Color.White.copy(alpha = 0.7f), fontSize = 12.sp)
                    PirateFlixFocusSwitchRow(
                        title = "Lancer automatiquement la 1re source",
                        checked = appState.autoPlayFirstStream,
                        onCheckedChange = { appState.autoPlayFirstStream = it; appState.saveSettings() }
                    )
                }

                SettingsCard("Adaptation à l'écran (4K / HDR / Dolby Vision) & Lecture") {
                    val detectedCaps = remember { StremioClient.detectScreenCapabilities(context) }
                    Text(
                        "Écran détecté : ${detectedCaps.summaryLabel}",
                        color = Color(0xFF4ADE80),
                        fontSize = 12.sp,
                        fontWeight = FontWeight.SemiBold
                    )
                    PirateFlixFocusSwitchRow(
                        title = "Adapter automatiquement la qualité à l'écran",
                        subtitle = "Met en fin de liste (ou masque) les sources 4K, HDR ou Dolby Vision incompatibles avec votre écran pour lancer plus vite sans bug.",
                        checked = appState.adaptToScreen,
                        onCheckedChange = { appState.adaptToScreen = it; appState.saveSettings() },
                        modifier = leftBackMod
                    )
                    PirateFlixFocusSwitchRow(
                        title = "Masquer les flux au-delà de mon écran",
                        subtitle = if (appState.hideIncompatibleQuality) "Activé : masque les sources 4K/HDR/DV non supportées pour un démarrage ultra-rapide (sauf si aucune autre source n'existe)."
                        else "Désactivé : garde toutes les sources mais place les sources incompatibles en fin de liste avec un badge.",
                        checked = appState.hideIncompatibleQuality,
                        onCheckedChange = { appState.hideIncompatibleQuality = it; appState.saveSettings() },
                        modifier = leftBackMod
                    )
                    Text("Qualité maximale des flux", color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        listOf("auto" to "Auto écran", "2160" to "4K", "1080" to "1080p", "720" to "720p").forEach { (id, lbl) ->
                            PirateFlixFocusPill(
                                text = lbl,
                                selected = appState.maxQualityPref == id,
                                onClick = { appState.maxQualityPref = id; appState.saveSettings() },
                                fontSize = 13.sp,
                                horizontalPadding = 14.dp,
                                verticalPadding = 8.dp
                            )
                        }
                    }
                    Text(
                        "Maintenir OK pour accélérer la lecture (1,25× à 3×)",
                        color = Color.White,
                        fontSize = 13.sp,
                        fontWeight = FontWeight.Bold
                    )
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.horizontalScroll(rememberScrollState())
                    ) {
                        listOf(
                            1.0f to "Désactivé",
                            1.25f to "1,25×",
                            1.5f to "1,5×",
                            2.0f to "2× (défaut)",
                            2.5f to "2,5×",
                            3.0f to "3×"
                        ).forEach { (rate, lbl) ->
                            PirateFlixFocusPill(
                                text = lbl,
                                selected = kotlin.math.abs(appState.holdSpeedRate - rate) < 0.05f,
                                onClick = { appState.holdSpeedRate = rate; appState.saveSettings() },
                                fontSize = 13.sp,
                                horizontalPadding = 13.dp,
                                verticalPadding = 8.dp
                            )
                        }
                    }
                    PirateFlixFocusSwitchRow(
                        title = "Aperçus sur la barre de lecture",
                        subtitle = "Affiche une vignette de scène et le minutage précis pendant que vous avancez ou reculez.",
                        checked = appState.seekPreviewEnabled,
                        onCheckedChange = { appState.seekPreviewEnabled = it; appState.saveSettings() },
                        modifier = leftBackMod
                    )
                }

                SettingsCard("Thème & Identité (${AppBrandTheme.brandName})") {
                    Text(
                        "Choisissez votre thème complet (couleurs, typographie, logo et introduction vidéo/sonore) pour ce profil :",
                        color = Color.White.copy(alpha = 0.78f),
                        fontSize = 12.sp
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        PirateFlixFocusPill(
                            text = "☠️ PirateFlix (Bleu Océan)",
                            selected = appState.appTheme != "pinceflix",
                            onClick = { appState.setThemeChoice("pirateflix") },
                            fontSize = 13.sp,
                            horizontalPadding = 14.dp,
                            verticalPadding = 9.dp
                        )
                        PirateFlixFocusPill(
                            text = "🦀 Pinceflix (Rouge)",
                            selected = appState.appTheme == "pinceflix",
                            onClick = { appState.setThemeChoice("pinceflix") },
                            fontSize = 13.sp,
                            horizontalPadding = 14.dp,
                            verticalPadding = 9.dp
                        )
                    }
                    PirateFlixFocusButton(
                        text = "Rejouer l'introduction ${AppBrandTheme.brandUpper}",
                        icon = Icons.Default.Movie,
                        onClick = { appState.showIntroNow = true }
                    )
                }

                SettingsCard("Audio Casque / Bluetooth & Intro ${AppBrandTheme.brandUpper}") {
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        HeadphoneAudioMode.entries.forEach { m ->
                            PirateFlixFocusPill(
                                text = when (m) { HeadphoneAudioMode.AUTO -> "Auto"; HeadphoneAudioMode.ALWAYS -> "Toujours"; HeadphoneAudioMode.OFF -> "Off" },
                                selected = appState.headphoneAudioMode == m,
                                onClick = { appState.headphoneAudioMode = m; appState.saveSettings() },
                                fontSize = 14.sp,
                                horizontalPadding = 16.dp,
                                verticalPadding = 9.dp
                            )
                        }
                    }
                    Text("Sortie audio détectée : ${AudioOutputHelper.activeOutputSummary(context)}", color = Color.White.copy(alpha = 0.7f), fontSize = 12.sp)
                    PirateFlixFocusSwitchRow(
                        title = "Jouer l'intro ${AppBrandTheme.brandUpper} au démarrage",
                        checked = appState.playIntroOnLaunch,
                        onCheckedChange = { appState.playIntroOnLaunch = it; appState.saveSettings() }
                    )
                }

                SettingsCard("Écran de veille cinéma") {
                    Text(
                        if (appState.screensaverDelaySeconds <= 0) "Écran de veille désactivé."
                        else "Se lance après ${appState.screensaverDelaySeconds / 60} min d'inactivité (affiche HD + logo officiel).",
                        color = Color.White.copy(alpha = 0.74f),
                        fontSize = 12.sp
                    )
                    val delayChoices = listOf(
                        0 to "Désactivé",
                        120 to "2 min",
                        300 to "5 min",
                        600 to "10 min",
                        900 to "15 min",
                        1800 to "30 min"
                    )
                    LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        items(delayChoices) { (secs, lbl) ->
                            PirateFlixFocusPill(
                                text = lbl,
                                selected = appState.screensaverDelaySeconds == secs,
                                onClick = {
                                    appState.screensaverDelaySeconds = secs
                                    if (secs <= 0) appState.showScreensaverNow = false
                                    appState.recordUserActivity()
                                    appState.saveSettings()
                                },
                                fontSize = 13.sp,
                                horizontalPadding = 14.dp,
                                verticalPadding = 8.dp
                            )
                        }
                    }
                    PirateFlixFocusButton(
                        text = "Lancer l'écran de veille maintenant",
                        icon = Icons.Default.Slideshow,
                        onClick = { appState.showScreensaverNow = true }
                    )
                }

                SettingsCard("Taille des affiches (Accueil, Recherche & Ma liste)") {
                    Text(
                        "Par défaut réglé sur Standard (format Netflix / Disney+ / Prime Video). Agrandissez ou réduisez selon votre écran.",
                        color = Color.White.copy(alpha = 0.74f),
                        fontSize = 12.sp
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        PosterCardSize.entries.forEach { sz ->
                            PirateFlixFocusPill(
                                text = if (sz == PosterCardSize.STANDARD) "${sz.label} (défaut)" else sz.label,
                                selected = appState.posterCardSize == sz,
                                onClick = {
                                    appState.posterCardSize = sz
                                    appState.saveSettings()
                                },
                                fontSize = 14.sp,
                                horizontalPadding = 16.dp,
                                verticalPadding = 9.dp
                            )
                        }
                    }
                }
            }

            AndroidSettingsCat.ACCOUNTS -> {
                SettingsCard("Compte Nuvio (Profils, Catalogues & Historique)") {
                    if (appState.nuvioEmail != null) {
                        Text("✅ Connecté : ${appState.nuvioEmail}", color = Color(0xFF4ADE80), fontWeight = FontWeight.Bold)
                        if (appState.nuvioStatus.isNotBlank()) Text(appState.nuvioStatus, color = Color.White.copy(alpha = 0.72f), fontSize = 12.sp)
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            PirateFlixFocusButton(
                                text = if (appState.isSyncingNuvio) "Synchronisation…" else "Synchroniser",
                                primary = true,
                                modifier = firstMod.then(leftBackMod),
                                onClick = { if (!appState.isSyncingNuvio) scope.launch { appState.syncWithNuvio(true) } }
                            )
                            PirateFlixFocusButton(text = "Déconnecter", onClick = { appState.signOutNuvio() })
                        }
                    } else {
                        var nuvioLoginMethod by remember { mutableStateOf("qr") } // "qr" prioritaire | "email"
                        Text(
                            "Choisissez votre méthode de connexion : QR Code en priorité (recommandé) ou adresse e-mail & mot de passe.",
                            color = Color.White.copy(alpha = 0.72f),
                            fontSize = 12.sp
                        )
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            PirateFlixFocusPill(
                                text = "QR Code (Recommandé)",
                                icon = Icons.Default.QrCode2,
                                selected = nuvioLoginMethod == "qr",
                                onClick = { nuvioLoginMethod = "qr" },
                                modifier = firstMod.then(leftBackMod),
                                fontSize = 13.sp,
                                horizontalPadding = 14.dp,
                                verticalPadding = 8.dp
                            )
                            PirateFlixFocusPill(
                                text = "E-mail & mot de passe",
                                icon = Icons.Default.Email,
                                selected = nuvioLoginMethod == "email",
                                onClick = {
                                    appState.cancelNuvioQR()
                                    nuvioLoginMethod = "email"
                                },
                                fontSize = 13.sp,
                                horizontalPadding = 14.dp,
                                verticalPadding = 8.dp
                            )
                        }
                        if (appState.nuvioStatus.isNotBlank()) {
                            Text(appState.nuvioStatus, color = Color(0xFFFBBF24), fontSize = 12.sp)
                        }
                        if (nuvioLoginMethod == "qr") {
                            val qr = appState.nuvioQR
                            if (qr != null) {
                                QRBlock(qr, "En attente sur Nuvio...", { appState.startNuvioQRLogin() }, { appState.cancelNuvioQR() })
                                if (!appState.isTV) {
                                    PirateFlixFocusButton(
                                        text = "Ouvrir nuvio.tv/link sur cet appareil",
                                        icon = Icons.Default.Language,
                                        primary = true,
                                        onClick = {
                                            runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(qr.qrURL))) }
                                        }
                                    )
                                }
                            } else {
                                PirateFlixFocusButton(
                                    text = "Se connecter par QR Code Nuvio",
                                    icon = Icons.Default.QrCode2,
                                    primary = true,
                                    modifier = leftBackMod,
                                    onClick = { appState.startNuvioQRLogin() }
                                )
                            }
                        } else {
                            PirateFlixTvTextField(value = nuvioEmailIn, onValueChange = onNuvioEmail, label = "Adresse e-mail Nuvio", isTV = appState.isTV, modifier = Modifier.fillMaxWidth())
                            PirateFlixTvTextField(value = nuvioPassIn, onValueChange = onNuvioPass, label = "Mot de passe Nuvio", isTV = appState.isTV, isPassword = true, modifier = Modifier.fillMaxWidth())
                            PirateFlixFocusButton(
                                text = if (appState.isSyncingNuvio) "Connexion..." else "Se connecter par e-mail",
                                icon = Icons.Default.Email,
                                primary = true,
                                modifier = leftBackMod,
                                onClick = {
                                    if (nuvioEmailIn.isNotBlank() && nuvioPassIn.isNotBlank()) {
                                        appState.signInNuvio(nuvioEmailIn, nuvioPassIn)
                                        onNuvioPass("")
                                    }
                                }
                            )
                        }
                    }
                }

                SettingsCard("Liaison Trakt par QR Code") {
                    if (appState.traktUsername != null) {
                        Text("✅ Connecté : @${appState.traktUsername}", color = Color(0xFF4ADE80), fontWeight = FontWeight.Bold)
                        if (appState.traktStatus.isNotBlank()) Text(appState.traktStatus, color = Color.White.copy(alpha = 0.72f), fontSize = 12.sp)
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            PirateFlixFocusButton(text = "Synchroniser Trakt", primary = true, onClick = { scope.launch { appState.syncTraktNow() } })
                            PirateFlixFocusButton(text = "Déconnecter", onClick = { appState.signOutTrakt() })
                        }
                    } else {
                        appState.traktQR?.let { QRBlock(it, "En attente sur Trakt...", { appState.startTraktQRLogin() }, { appState.cancelTraktQR() }) }
                        if (appState.traktStatus.isNotBlank()) Text(appState.traktStatus, color = Color(0xFFFBBF24), fontSize = 12.sp)
                        PirateFlixTvTextField(value = traktIdIn, onValueChange = onTraktId, label = "Trakt Client ID", isTV = appState.isTV, modifier = Modifier.fillMaxWidth())
                        PirateFlixTvTextField(value = traktSecIn, onValueChange = onTraktSec, label = "Trakt Client Secret", isTV = appState.isTV, isPassword = true, modifier = Modifier.fillMaxWidth())
                        PirateFlixFocusButton(text = "Enregistrer & Générer QR Code Trakt", primary = true, onClick = {
                            appState.saveTrackerCredentials(traktId = traktIdIn, traktSecret = traktSecIn, pushToNuvio = true)
                            appState.startTraktQRLogin()
                        })
                    }
                }

                SettingsCard("Liaison Simkl par QR Code (Films, Séries & Animés)") {
                    if (appState.simklUsername != null) {
                        Text("✅ Connecté : @${appState.simklUsername}", color = Color(0xFF4ADE80), fontWeight = FontWeight.Bold)
                        if (appState.simklStatus.isNotBlank()) Text(appState.simklStatus, color = Color.White.copy(alpha = 0.72f), fontSize = 12.sp)
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            PirateFlixFocusButton(text = "Synchroniser Simkl", primary = true, onClick = { scope.launch { appState.syncSimklNow() } })
                            PirateFlixFocusButton(text = "Déconnecter", onClick = { appState.signOutSimkl() })
                        }
                    } else {
                        appState.simklQR?.let { QRBlock(it, "En attente sur Simkl...", { appState.startSimklQRLogin() }, { appState.cancelSimklQR() }) }
                        if (appState.simklStatus.isNotBlank()) Text(appState.simklStatus, color = Color(0xFFFBBF24), fontSize = 12.sp)
                        PirateFlixTvTextField(value = simklIdIn, onValueChange = onSimklId, label = "Simkl Client ID", isTV = appState.isTV, modifier = Modifier.fillMaxWidth())
                        PirateFlixFocusButton(text = "Enregistrer & Générer QR Code Simkl", primary = true, onClick = {
                            appState.saveTrackerCredentials(simklId = simklIdIn, pushToNuvio = true)
                            appState.startSimklQRLogin()
                        })
                    }
                }
            }

            AndroidSettingsCat.ACCESSIBILITY -> {
                SettingsCard("Voix Française HD intégrée & TalkBack") {
                    Text(
                        if (appState.subtitleReadMode == SubtitleReadMode.NEURAL) "✅ Voix Française HD intégrée active : ultra-fluide sur Chromecast 4K (fonctionne même TalkBack désactivé, 13 voix HD, volume & vitesse réglables)."
                        else if (appState.isTalkBackActive || voiceTester.isTalkBackRunning()) "✅ TalkBack détecté actif : lecture directe sur votre voix TalkBack française."
                        else "ℹ️ TalkBack inactif : activez la Voix Française HD intégrée (recommandé) ou TalkBack.",
                        color = Color(0xFF4ADE80), fontSize = 12.sp
                    )
                    PirateFlixFocusSwitchRow(
                        title = "Lire automatiquement les sous-titres FR en VOSTFR",
                        checked = appState.autoReadSubtitles,
                        onCheckedChange = { appState.autoReadSubtitles = it; appState.saveSettings() },
                        modifier = firstMod.then(leftBackMod)
                    )
                    PirateFlixFocusSwitchRow(
                        title = "🍿 Lecture vocale automatique de CinéChat (voix naturelle HD)",
                        checked = appState.cinechatAutoVoice,
                        onCheckedChange = { appState.cinechatAutoVoice = it; appState.saveSettings() },
                        modifier = leftBackMod
                    )
                    PirateFlixFocusSwitchRow(
                        title = "🔔 Notifications de sorties (Ma liste & Reprendre la lecture)",
                        checked = appState.releaseNotificationsEnabled,
                        onCheckedChange = { enabled ->
                            appState.releaseNotificationsEnabled = enabled
                            appState.saveSettings()
                            if (enabled) appState.testOrCheckReleaseNotifications()
                        },
                        modifier = leftBackMod
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        SubtitleReadMode.entries.forEach { m ->
                            PirateFlixFocusPill(
                                text = when (m) {
                                    SubtitleReadMode.NEURAL -> "Voix HD intégrée (recommandé)"
                                    SubtitleReadMode.TALKBACK -> "TalkBack"
                                    SubtitleReadMode.TTS_FR -> "Synthèse FR"
                                },
                                selected = appState.subtitleReadMode == m,
                                onClick = { appState.subtitleReadMode = m; appState.saveSettings() },
                                fontSize = 13.sp,
                                horizontalPadding = 14.dp,
                                verticalPadding = 9.dp
                            )
                        }
                    }
                    if (appState.subtitleReadMode == SubtitleReadMode.NEURAL) {
                        val curOpt = NEURAL_FRENCH_VOICES.firstOrNull { it.id == appState.neuralTtsVoice } ?: NEURAL_FRENCH_VOICES.first()
                        Text("Voix française HD : ${curOpt.label}", color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                            modifier = Modifier.horizontalScroll(rememberScrollState())
                        ) {
                            NEURAL_FRENCH_VOICES.forEach { opt ->
                                val shortName = opt.label.substringBefore("—").trim()
                                PirateFlixFocusPill(
                                    text = shortName,
                                    selected = appState.neuralTtsVoice == opt.id,
                                    onClick = {
                                        appState.neuralTtsVoice = opt.id
                                        appState.saveSettings()
                                        voiceTester.readMode = SubtitleReadMode.NEURAL
                                        voiceTester.neuralVoiceId = opt.id
                                        voiceTester.neuralVolume = appState.neuralTtsVolume
                                        voiceTester.neuralRate = appState.neuralTtsRate
                                        voiceTester.clearNeuralCache()
                                        voiceTester.testFrenchVoice()
                                    },
                                    fontSize = 12.sp,
                                    horizontalPadding = 12.dp,
                                    verticalPadding = 8.dp
                                )
                            }
                        }
                        Text("Volume voix / animé : ${(appState.neuralTtsVolume * 100).toInt()} %", color = Color.White, fontSize = 13.sp)
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            listOf(0.30f, 0.50f, 0.65f, 0.85f, 1.00f, 1.25f, 1.50f).forEach { v ->
                                PirateFlixFocusPill(
                                    text = "${(v * 100).toInt()} %",
                                    selected = kotlin.math.abs(appState.neuralTtsVolume - v) < 0.04f,
                                    onClick = {
                                        appState.neuralTtsVolume = v
                                        appState.saveSettings()
                                        voiceTester.applyNeuralVolume(v)
                                    },
                                    fontSize = 12.sp,
                                    horizontalPadding = 12.dp,
                                    verticalPadding = 8.dp
                                )
                            }
                        }
                        Text("Vitesse voix HD : %.2fx".format(appState.neuralTtsRate), color = Color.White, fontSize = 13.sp)
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            listOf(0.75f, 0.85f, 1.00f, 1.15f, 1.30f, 1.50f).forEach { r ->
                                PirateFlixFocusPill(
                                    text = "%.2fx".format(r),
                                    selected = kotlin.math.abs(appState.neuralTtsRate - r) < 0.03f,
                                    onClick = {
                                        appState.neuralTtsRate = r
                                        appState.saveSettings()
                                        voiceTester.readMode = SubtitleReadMode.NEURAL
                                        voiceTester.neuralVoiceId = appState.neuralTtsVoice
                                        voiceTester.neuralVolume = appState.neuralTtsVolume
                                        voiceTester.neuralRate = r
                                        voiceTester.clearNeuralCache()
                                        voiceTester.testFrenchVoice()
                                    },
                                    fontSize = 12.sp,
                                    horizontalPadding = 12.dp,
                                    verticalPadding = 8.dp
                                )
                            }
                        }
                    } else {
                        Text("Vitesse vocale : %.2fx".format(appState.subtitleSpeechRate), color = Color.White, fontSize = 13.sp)
                        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            listOf(0.85f to "Lente", 1.05f to "Normale", 1.25f to "Rapide", 1.45f to "Très rapide").forEach { (r, lbl) ->
                                PirateFlixFocusPill(
                                    text = lbl,
                                    selected = kotlin.math.abs(appState.subtitleSpeechRate - r) < 0.05f,
                                    onClick = { appState.subtitleSpeechRate = r; appState.saveSettings() },
                                    fontSize = 13.sp,
                                    horizontalPadding = 14.dp,
                                    verticalPadding = 8.dp
                                )
                            }
                        }
                    }
                    Text("Taille des sous-titres à l'écran", color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                    Row(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        modifier = Modifier.horizontalScroll(rememberScrollState())
                    ) {
                        listOf(
                            0.85f to "Petit",
                            1.0f to "Standard (défaut)",
                            1.15f to "Grand",
                            1.35f to "Très grand",
                            1.6f to "Géant"
                        ).forEach { (sc, lbl) ->
                            PirateFlixFocusPill(
                                text = lbl,
                                selected = kotlin.math.abs(appState.subtitleFontScale - sc) < 0.05f,
                                onClick = { appState.subtitleFontScale = sc; appState.saveSettings() },
                                fontSize = 13.sp,
                                horizontalPadding = 13.dp,
                                verticalPadding = 8.dp
                            )
                        }
                    }
                    Text("Opacité des sous-titres (texte)", color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        listOf(
                            1.0f to "100% (défaut)",
                            0.85f to "85%",
                            0.70f to "70%",
                            0.55f to "55%"
                        ).forEach { (op, lbl) ->
                            PirateFlixFocusPill(
                                text = lbl,
                                selected = kotlin.math.abs(appState.subtitleTextOpacity - op) < 0.05f,
                                onClick = { appState.subtitleTextOpacity = op; appState.saveSettings() },
                                fontSize = 13.sp,
                                horizontalPadding = 13.dp,
                                verticalPadding = 8.dp
                            )
                        }
                    }
                    Text("Opacité de l'arrière-plan des sous-titres", color = Color.White, fontSize = 13.sp, fontWeight = FontWeight.Bold)
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        listOf(
                            0.0f to "0% (défaut)",
                            0.25f to "25%",
                            0.50f to "50%",
                            0.75f to "75%",
                            0.90f to "90%"
                        ).forEach { (op, lbl) ->
                            PirateFlixFocusPill(
                                text = lbl,
                                selected = kotlin.math.abs(appState.subtitleBgOpacity - op) < 0.05f,
                                onClick = { appState.subtitleBgOpacity = op; appState.saveSettings() },
                                fontSize = 13.sp,
                                horizontalPadding = 12.dp,
                                verticalPadding = 8.dp
                            )
                        }
                    }
                    PirateFlixFocusButton(
                        text = "Tester la voix française maintenant",
                        primary = true,
                        accentColor = Color(0xFF9333EA),
                        onClick = {
                            voiceTester.readMode = appState.subtitleReadMode
                            voiceTester.speechRate = appState.subtitleSpeechRate
                            voiceTester.neuralVoiceId = appState.neuralTtsVoice
                            voiceTester.neuralVolume = appState.neuralTtsVolume
                            voiceTester.neuralRate = appState.neuralTtsRate
                            voiceTester.testFrenchVoice()
                        }
                    )
                }
            }

            AndroidSettingsCat.PROFILES -> {
                var showAdvancedManual by remember { mutableStateOf(false) }
                val activeProf = appState.activeProfile
                val isTvProf = appState.activeProfileIsTvMode
                var avatarUrlIn by remember(activeProf?.id, activeProf?.avatarImageUrl) { mutableStateOf(activeProf?.avatarImageUrl ?: "") }
                var avatarMsg by remember { mutableStateOf("") }
                val settingsPhotoPicker = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
                    val target = appState.activeProfile ?: return@rememberLauncherForActivityResult
                    if (uri != null) {
                        val b64 = ProfilePhotoUtils.encodeUriToSquareBase64(context, uri)
                        if (b64 != null) {
                            appState.updateProfileAvatar(target, base64 = b64, imageUrl = null)
                            avatarUrlIn = ""
                            avatarMsg = "Photo enregistrée pour « ${target.name} » !"
                        } else {
                            avatarMsg = "Impossible de lire cette photo."
                        }
                    }
                }

                if (activeProf != null) {
                    SettingsCard("Photo & Icône du profil « ${activeProf.name} »") {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                            ProfileAvatarContent(
                                profile = activeProf,
                                letterFontSize = 28.sp,
                                modifier = Modifier
                                    .size(64.dp)
                                    .clip(RoundedCornerShape(12.dp))
                            )
                            Column(Modifier.weight(1f)) {
                                Text(activeProf.name, color = Color.White, fontWeight = FontWeight.Bold, fontSize = 16.sp)
                                Text("Profil enregistré : rouvert automatiquement au lancement.", color = Color(0xFF4ADE80), fontSize = 12.sp)
                            }
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            PirateFlixFocusButton(
                                text = "Choisir dans ma médiathèque",
                                icon = Icons.Default.PhotoLibrary,
                                primary = true,
                                modifier = firstMod.then(leftBackMod),
                                onClick = {
                                    runCatching { settingsPhotoPicker.launch("image/*") }
                                        .onFailure { avatarMsg = "Aucune galerie photo sur cet appareil TV — collez un lien image ci-dessous." }
                                }
                            )
                            if (!activeProf.avatarImageBase64.isNullOrBlank() || !activeProf.avatarImageUrl.isNullOrBlank()) {
                                PirateFlixFocusButton(
                                    text = "Supprimer la photo",
                                    icon = Icons.Default.Delete,
                                    onClick = {
                                        appState.updateProfileAvatar(activeProf, base64 = null, imageUrl = null)
                                        avatarUrlIn = ""
                                        avatarMsg = "Photo supprimée."
                                    }
                                )
                            }
                        }
                        PirateFlixTvTextField(
                            value = avatarUrlIn,
                            onValueChange = { avatarUrlIn = it },
                            label = "Ou coller un lien URL d'image (photo de profil)",
                            isTV = appState.isTV,
                            modifier = Modifier.fillMaxWidth()
                        )
                        if (avatarUrlIn.trim().isNotEmpty() && avatarUrlIn.trim() != (activeProf.avatarImageUrl ?: "")) {
                            PirateFlixFocusButton(
                                text = "Appliquer cette photo URL",
                                primary = true,
                                onClick = {
                                    appState.updateProfileAvatar(activeProf, base64 = null, imageUrl = avatarUrlIn.trim())
                                    avatarMsg = "Photo URL appliquée !"
                                }
                            )
                        }
                        if (avatarMsg.isNotBlank()) {
                            Text(avatarMsg, color = Color(0xFF4ADE80), fontSize = 12.sp)
                        }
                    }
                }

                SettingsCard("Mode d'interface de ce profil (indépendant)") {
                    PirateFlixFocusSwitchRow(
                        title = "Mode TV en direct (interface type Freebox)",
                        subtitle = "Actif uniquement sur « ${activeProf?.name ?: "ce profil"} » : transforme l'accueil et la recherche en guide TV en direct (chaînes, numéros, catégories, favoris TV — zéro film ni série). Les autres profils streaming restent 100 % intacts.",
                        checked = isTvProf,
                        onCheckedChange = { enabled ->
                            appState.setProfileTvMode(activeProf, enabled)
                        }
                    )
                    PirateFlixFocusSwitchRow(
                        title = "Mode Enfant (Jeunesse — contenus adaptés uniquement)",
                        subtitle = "Actif uniquement sur « ${activeProf?.name ?: "ce profil"} » : n'affiche que des dessins animés pour enfants, films Famille/Disney et séries Jeunesse (filtre strict sur l'accueil, la recherche, le calendrier et Au hasard, synchronisé sur tous vos appareils).",
                        checked = appState.isProfileKidsMode(activeProf),
                        onCheckedChange = { enabled ->
                            appState.setProfileKidsMode(activeProf, enabled)
                        }
                    )
                }

                SettingsCard(if (isTvProf) "Favoris TV (${appState.tvFavorites.size}) & Profils" else "Ma liste (${appState.favorites.size}) & Profils") {
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        PirateFlixFocusButton(text = "Changer de profil", primary = true, onClick = { appState.showProfilePicker = true })
                        PirateFlixFocusButton(text = if (isTvProf) "Actualiser chaînes" else "Actualiser catalogues", onClick = { scope.launch { appState.refreshHome() } })
                        if (!isTvProf && appState.watchHistory.isNotEmpty()) {
                            PirateFlixFocusButton(text = "Effacer historique", onClick = { appState.clearWatchHistory() })
                        }
                    }
                    if (!isTvProf && appState.favorites.isNotEmpty()) {
                        LazyRow(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                            items(appState.favorites, key = { it.uniqueKey }) { m ->
                                PosterCard(item = m, isTV = appState.isTV, posterSize = appState.posterCardSize, onClick = { appState.openDetail(m) })
                            }
                        }
                    }
                }
            }

            AndroidSettingsCat.METADATA -> {
                val profName = appState.activeProfile?.name ?: "ce profil"
                var tmdbSavedMsg by remember(appState.activeProfileId) { mutableStateOf("") }
                SettingsCard("Algorithme de goûts & Clé TMDB (« $profName »)") {
                    val likes = appState.contentRatings.values.count { it.rating == ContentRating.LIKED }
                    val dislikes = appState.contentRatings.values.count { it.rating == ContentRating.DISLIKED }
                    Text("Vos votes : $likes J'aime 👍 • $dislikes Je n'aime pas 👎. Vos votes et recommandations sont strictement propres à « $profName ».", color = Color.White.copy(alpha = 0.78f), fontSize = 13.sp)
                    Text("Clé TMDB strictement isolée à « $profName » : elle ne sortira jamais de ce profil. Un autre profil devra saisir sa propre clé s'il en souhaite une.", color = Color(0xFF93C5FD), fontSize = 12.sp)
                    PirateFlixTvTextField(value = tmdbIn, onValueChange = onTmdb, label = "Clé API TMDB de « $profName » (isolée à ce profil)", isTV = appState.isTV, modifier = Modifier.fillMaxWidth().then(firstMod).then(leftBackMod))
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        PirateFlixFocusButton(
                            text = "Enregistrer pour ce profil",
                            primary = true,
                            modifier = leftBackMod,
                            onClick = {
                                appState.saveActiveProfileTmdbKey(tmdbIn)
                                tmdbSavedMsg = if (tmdbIn.trim().isNotEmpty()) "Clé TMDB enregistrée uniquement pour « $profName »." else "Clé TMDB effacée pour « $profName »."
                            }
                        )
                        if (!appState.activeProfile?.tmdbApiKey.isNullOrBlank()) {
                            PirateFlixFocusButton(
                                text = "Effacer la clé",
                                onClick = {
                                    onTmdb("")
                                    appState.saveActiveProfileTmdbKey("")
                                    tmdbSavedMsg = "Clé TMDB supprimée de « $profName »."
                                }
                            )
                        }
                    }
                    if (tmdbSavedMsg.isNotBlank()) {
                        Text(tmdbSavedMsg, color = Color(0xFF4ADE80), fontSize = 12.sp)
                    }
                }
            }

            AndroidSettingsCat.GUIDE -> {
                val checkBtnFocus = remember { FocusRequester() }
                SettingsCard("Mises à jour de PirateFlix Android") {
                    Text(appState.updateStatus.ifBlank { "Version installée : v${BuildConfig.VERSION_NAME}" }, color = Color.White.copy(alpha = 0.85f), fontSize = 13.sp)
                    if (appState.isDownloadingUpdate) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            LinearProgressIndicator(
                                progress = { (appState.updateDownloadProgress / 100f).coerceIn(0f, 1f) },
                                color = PirateFlixAccent,
                                trackColor = Color.White.copy(alpha = 0.2f),
                                modifier = Modifier.weight(1f).height(6.dp).clip(RoundedCornerShape(999.dp))
                            )
                            Text("${appState.updateDownloadProgress} %", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 12.sp)
                        }
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        // Toujours enabled = true : ne perd JAMAIS le focus vers Accueil pendant la vérification !
                        PirateFlixFocusButton(
                            text = if (appState.isCheckingUpdate) "Vérification en cours…" else "Vérifier les mises à jour",
                            primary = appState.availableUpdateVersion == null,
                            modifier = firstMod.then(Modifier.focusRequester(checkBtnFocus)).then(leftBackMod),
                            onClick = {
                                if (!appState.isCheckingUpdate) {
                                    appState.checkForUpdate()
                                    runCatching { checkBtnFocus.requestFocus() }
                                }
                            }
                        )
                        if (appState.availableUpdateVersion != null || appState.updateDownloadUrl != null) {
                            PirateFlixFocusButton(
                                text = if (appState.isDownloadingUpdate) "Téléchargement (${appState.updateDownloadProgress} %)…" else "Installer la mise à jour",
                                primary = appState.availableUpdateVersion != null,
                                onClick = { if (!appState.isDownloadingUpdate) appState.downloadAndInstallUpdate(context) }
                            )
                        }
                        PirateFlixFocusButton(text = "Rejouer l'intro", onClick = { appState.showIntroNow = true })
                    }
                }

                SettingsCard("Guide rapide PirateFlix Android & Android TV") {
                    Text("1. Synchronisation Nuvio : Scannez le QR Code Nuvio dans « Comptes & Synchro » pour retrouver instantanément tous vos profils, catalogues et votre historique. Liez Trakt et/ou Simkl par QR Code.", color = Color.White.copy(alpha = 0.8f), fontSize = 13.sp)
                    Text("2. TalkBack FR : En mode VOSTFR, TalkBack lit instantanément chaque sous-titre français (MKV intégré ou externe) sans jamais couper l'audio du film ou de l'anime.", color = Color.White.copy(alpha = 0.8f), fontSize = 13.sp)
                    Text("3. Intro / Outro & Fin d'épisode : Boutons « Passer l'intro / l'outro » 100 % cliquables (zéro saut auto). À la fin d'un épisode, choisissez « Lancer l'épisode suivant » ou « Revenir à l'accueil ».", color = Color.White.copy(alpha = 0.8f), fontSize = 13.sp)
                    Text("4. Télécommande Android TV : Play/Pause instantané, Gauche/Droite (-10s/+10s), OK/Haut/Bas pour afficher le HUD (masqué seul après 4,5 s).", color = Color.White.copy(alpha = 0.8f), fontSize = 13.sp)
                }
            }
        }
    }
}
