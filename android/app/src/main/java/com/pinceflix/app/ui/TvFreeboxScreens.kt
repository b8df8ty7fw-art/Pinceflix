@file:OptIn(ExperimentalFoundationApi::class)
package com.pinceflix.app.ui

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.MarqueeAnimationMode
import androidx.compose.foundation.background
import androidx.compose.foundation.basicMarquee
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil.compose.AsyncImage
import coil.request.ImageRequest
import coil.size.Precision
import com.pinceflix.app.data.TvCatalogOrganizer
import com.pinceflix.app.data.TvChannelEpg
import com.pinceflix.app.data.TvChannelItem
import com.pinceflix.app.store.AppState
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

private val tvInitialsStripRe = Regex("[^A-Za-z0-9+]")
private val tvInitialsSpaceRe = Regex("\\s+")

private fun formatTvClockNow(): String {
    val fmt = SimpleDateFormat("EEE dd MMM • HH:mm", Locale.FRANCE)
    return fmt.format(Date())
}

@Composable
private fun TvChannelActionMenuDialog(
    channel: TvChannelItem,
    isFavorite: Boolean,
    epg: TvChannelEpg?,
    onWatch: () -> Unit,
    onToggleFavorite: () -> Unit,
    onDismiss: () -> Unit
) {
    val firstFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        delay(50)
        try { firstFocus.requestFocus() } catch (_: Exception) {}
    }

    AlertDialog(
        onDismissRequest = { if (!DpadLongPressGuard.shouldIgnoreResidualClick()) onDismiss() },
        containerColor = Color(0xFF14141F),
        titleContentColor = Color.White,
        textContentColor = Color.White,
        title = {
            Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(
                    "${if (channel.channelNumber > 0) "${channel.channelNumber} • " else ""}${channel.name}",
                    fontWeight = FontWeight.Black,
                    fontSize = 18.sp,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
                epg?.current?.let { cur ->
                    Text(
                        "En cours : ${cur.title} (${cur.timeRangeLabel()})",
                        color = Color.White.copy(alpha = 0.72f),
                        fontSize = 12.sp,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis
                    )
                }
            }
        },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
                PinceflixFocusButton(
                    text = "Regarder en direct",
                    icon = Icons.Default.PlayArrow,
                    primary = true,
                    onClick = { onDismiss(); onWatch() },
                    modifier = Modifier.fillMaxWidth().focusRequester(firstFocus)
                )
                PinceflixFocusButton(
                    text = if (isFavorite) "Retirer des Favoris TV" else "Ajouter aux Favoris TV",
                    icon = if (isFavorite) Icons.Default.Star else Icons.Default.StarBorder,
                    primary = false,
                    onClick = { onToggleFavorite(); onDismiss() },
                    modifier = Modifier.fillMaxWidth()
                )
            }
        },
        confirmButton = {
            PinceflixFocusButton(
                text = "Fermer",
                primary = false,
                onClick = onDismiss
            )
        }
    )
}

@Composable
fun TvFreeboxChannelCard(
    channel: TvChannelItem,
    displayNumber: Int,
    logoUrl: String?,
    epg: TvChannelEpg?,
    isFavorite: Boolean,
    isTV: Boolean,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
    onLongPress: () -> Unit,
    onToggleFavorite: () -> Unit
) {
    var focused by remember { mutableStateOf(false) }
    val scale = if (focused) 1.035f else 1f
    val bgColor = if (focused) Color.White else Color(0xFF141521)
    val titleColor = if (focused) Color(0xFF0A0A0F) else Color.White
    val subColor = if (focused) Color(0xFF333344) else Color.White.copy(alpha = 0.72f)
    val borderColor = if (focused) Color.White else Color.White.copy(alpha = 0.14f)

    val initials = remember(channel.name) {
        tvInitialsStripRe.replace(channel.name, " ").trim()
            .split(tvInitialsSpaceRe).take(2).joinToString(" ") { it.take(3) }.uppercase().ifBlank { "TV" }
    }
    val curProg = epg?.current

    val context = LocalContext.current
    val logoReq = remember(logoUrl) {
        if (logoUrl.isNullOrBlank()) null
        else ImageRequest.Builder(context)
            .data(logoUrl)
            .size(280, 180)
            .precision(Precision.INEXACT)
            .allowHardware(true)
            .crossfade(false)
            .build()
    }
    Column(
        modifier = modifier
            .fillMaxWidth()
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .clip(RoundedCornerShape(16.dp))
            .background(bgColor)
            .border(if (focused) 3.dp else 1.dp, borderColor, RoundedCornerShape(16.dp))
            .onFocusChanged { focused = it.isFocused || it.hasFocus }
            .onDpadLongPress(onLongClick = onLongPress)
            .combinedClickable(
                onClick = onClick,
                onLongClick = onLongPress
            )
            .padding(if (isTV) 10.dp else 8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        // Grand encadré logo plein écran avec numéro + badge DIRECT + étoile favori en superposition discrète
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .height(if (isTV) 118.dp else 94.dp)
                .clip(RoundedCornerShape(12.dp))
                .background(
                    if (focused) Color(0xFFECEFF6)
                    else Color(0xFF1F2233)
                )
        ) {
            if (logoReq != null) {
                AsyncImage(
                    model = logoReq,
                    contentDescription = channel.name,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier
                        .fillMaxSize()
                        .padding(6.dp)
                )
            } else {
                Text(
                    initials,
                    color = if (focused) Color(0xFF11111A) else Color.White,
                    fontSize = if (isTV) 26.sp else 20.sp,
                    fontWeight = FontWeight.Black,
                    maxLines = 1,
                    modifier = Modifier.align(Alignment.Center)
                )
            }

            // Numéro de chaîne en haut à gauche
            Box(
                modifier = Modifier
                    .align(Alignment.TopStart)
                    .padding(6.dp)
                    .clip(RoundedCornerShape(7.dp))
                    .background(Color.Black.copy(alpha = 0.72f))
                    .padding(horizontal = 7.dp, vertical = 2.dp)
            ) {
                Text(
                    "$displayNumber",
                    color = Color.White,
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Black
                )
            }

            // Badge DIRECT + Étoile favori en haut à droite
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
                modifier = Modifier
                    .align(Alignment.TopEnd)
                    .padding(6.dp)
            ) {
                Box(
                    modifier = Modifier
                        .clip(RoundedCornerShape(999.dp))
                        .background(Color(0xFFE50914))
                        .padding(horizontal = 6.dp, vertical = 2.dp)
                ) {
                    Text("DIRECT", color = Color.White, fontSize = 9.sp, fontWeight = FontWeight.Black)
                }
                if (isFavorite) {
                    Box(
                        modifier = Modifier
                            .size(22.dp)
                            .clip(CircleShape)
                            .background(Color.Black.copy(alpha = 0.72f)),
                        contentAlignment = Alignment.Center
                    ) {
                        Icon(
                            Icons.Default.Star,
                            contentDescription = "Favori TV",
                            tint = Color(0xFFFACC15),
                            modifier = Modifier.size(14.dp)
                        )
                    }
                } else if (!isTV) {
                    IconButton(
                        onClick = onToggleFavorite,
                        modifier = Modifier
                            .size(24.dp)
                            .clip(CircleShape)
                            .background(Color.Black.copy(alpha = 0.55f))
                    ) {
                        Icon(
                            Icons.Default.StarBorder,
                            contentDescription = "Ajouter aux favoris TV",
                            tint = Color.White,
                            modifier = Modifier.size(15.dp)
                        )
                    }
                }
            }

            // Barre de progression EPG discrète en bas de l'encadré logo
            if (curProg != null) {
                Box(
                    modifier = Modifier
                        .align(Alignment.BottomStart)
                        .fillMaxWidth()
                        .height(3.dp)
                        .background(Color.Black.copy(alpha = 0.35f))
                ) {
                    Box(
                        modifier = Modifier
                            .fillMaxHeight()
                            .fillMaxWidth(curProg.progressFraction())
                            .background(Color(0xFFE50914))
                    )
                }
            }
        }

        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                text = channel.name,
                color = titleColor,
                fontSize = if (isTV) 15.sp else 13.sp,
                fontWeight = FontWeight.Bold,
                maxLines = 1,
                softWrap = false,
                overflow = TextOverflow.Ellipsis,
                modifier = if (focused || (!isTV && channel.name.length > 18)) {
                    Modifier.basicMarquee(
                        iterations = Int.MAX_VALUE,
                        animationMode = MarqueeAnimationMode.Immediately,
                        initialDelayMillis = if (focused) 700 else 1500,
                        repeatDelayMillis = 1500,
                        velocity = 28.dp
                    )
                } else {
                    Modifier
                }
            )
            Text(
                text = curProg?.title ?: channel.category.ifBlank { "TV en direct" },
                color = subColor,
                fontSize = 11.sp,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis
            )
        }
    }
}

@Composable
fun TvFreeboxHomeScreen(appState: AppState) {
    val context = LocalContext.current
    val activity = remember(context) { context as? android.app.Activity }
    val scope = rememberCoroutineScope()
    var clockText by remember { mutableStateOf(formatTvClockNow()) }
    var actionMenuChannel by remember { mutableStateOf<TvChannelItem?>(null) }

    LaunchedEffect(Unit) {
        while (true) {
            clockText = formatTvClockNow()
            delay(30_000)
        }
    }

    val selCat = appState.tvSelectedCategory
    val selSport = appState.tvSelectedSportDiscipline
    val isSportSelected = selCat == TvCatalogOrganizer.CAT_SPORT

    val frenchChannels = remember(appState.tvChannels) {
        val fr = appState.tvChannels.filter { TvCatalogOrganizer.isFrenchHomeChannel(it) }
        fr.ifEmpty { appState.tvChannels }
    }

    val visibleChannels = remember(appState.tvChannels, frenchChannels, appState.tvFavorites, selCat, selSport) {
        when (selCat) {
            "__favs__" -> appState.tvFavorites
            "__all__" -> frenchChannels
            TvCatalogOrganizer.CAT_SPORT -> {
                val sportAll = frenchChannels.filter {
                    it.category == TvCatalogOrganizer.CAT_SPORT || it.genres.contains(TvCatalogOrganizer.CAT_SPORT)
                }
                if (selSport == TvCatalogOrganizer.SPORT_ALL) sportAll
                else sportAll.filter { it.genres.contains(selSport) }
            }
            else -> appState.tvChannels.filter { it.category == selCat || it.genres.contains(selCat) }
        }
    }

    LaunchedEffect(appState.activeProfileId) {
        if (appState.tvChannels.isEmpty() && !appState.isLoadingTvHome) {
            appState.refreshHome()
        } else if (appState.tvEpgMap.isEmpty()) {
            appState.refreshTvEpg(forceFull = true)
        }
    }

    actionMenuChannel?.let { ch ->
        TvChannelActionMenuDialog(
            channel = ch,
            isFavorite = appState.isTvFavorite(ch),
            epg = appState.epgForChannel(ch),
            onWatch = { appState.openTvChannel(ch) },
            onToggleFavorite = { appState.toggleTvFavorite(ch) },
            onDismiss = { actionMenuChannel = null }
        )
    }

    if (appState.isLoadingTvHome && appState.tvChannels.isEmpty()) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                CircularProgressIndicator(color = Color(0xFFE50914))
                Text("Chargement des chaînes TV en direct...", color = Color.White.copy(alpha = 0.8f))
            }
        }
        return
    }

    val colCount = if (appState.isTV) 4 else 2
    val gridState = rememberLazyGridState()
    val tvHomeGridRegistry = remember(selCat, selSport) { TvFocusRegistry() }
    val tvHeaderFocus = remember { FocusRequester() }
    val hasUpdateBanner = appState.availableUpdateVersion != null && !appState.updateDismissedForSession
    val hasSportBar = appState.tvSportDisciplines.size > 1 && (isSportSelected || selCat == "__all__")
    val gridHeaderCount = (if (hasUpdateBanner) 1 else 0) + 2 + (if (hasSportBar) 1 else 0)
    LaunchedEffect(appState.homeScrollToTopNonce) {
        if (appState.homeScrollToTopNonce > 0) {
            runCatching { gridState.animateScrollToItem(0) }
        }
    }
    LaunchedEffect(appState.enterTabContentNonce) {
        if (appState.isTV && appState.enterTabContentNonce > 0 && appState.selectedTab == 0) {
            runCatching { tvHeaderFocus.requestFocus() }
        }
    }
    LazyVerticalGrid(
        state = gridState,
        columns = GridCells.Fixed(colCount),
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF0A0A0F)),
        contentPadding = PaddingValues(
            start = if (appState.isTV) 28.dp else 14.dp,
            end = if (appState.isTV) 28.dp else 14.dp,
            top = 12.dp,
            bottom = 44.dp
        ),
        horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 16.dp else 10.dp),
        verticalArrangement = Arrangement.spacedBy(if (appState.isTV) 16.dp else 10.dp)
    ) {
        // Bannière de mise à jour directement sur l'accueil TV
        if (appState.availableUpdateVersion != null && !appState.updateDismissedForSession) {
            item(span = { GridItemSpan(colCount) }) {
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(16.dp))
                        .background(
                            Brush.horizontalGradient(
                                listOf(Color(0xFF2B0A10), Color(0xFF171324))
                            )
                        )
                        .border(1.5.dp, Color(0xFFE50914).copy(alpha = 0.7f), RoundedCornerShape(16.dp))
                        .padding(16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Text(
                        "Mise à jour Pinceflix v${appState.availableUpdateVersion} disponible",
                        color = Color.White,
                        fontWeight = FontWeight.Black,
                        fontSize = 16.sp
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        PinceflixFocusButton(
                            text = if (appState.isDownloadingUpdate) "Téléchargement ${appState.updateDownloadProgress}%..." else "Mettre à jour maintenant",
                            icon = Icons.Default.SystemUpdate,
                            primary = true,
                            onClick = { appState.downloadAndInstallUpdate(activity ?: context) }
                        )
                        PinceflixFocusButton(
                            text = "Plus tard",
                            primary = false,
                            onClick = { appState.updateDismissedForSession = true }
                        )
                    }
                }
            }
        }

        // En-tête Box TV style Freebox Pop
        item(span = { GridItemSpan(colCount) }) {
            Column(
                modifier = Modifier
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(18.dp))
                    .background(
                        Brush.linearGradient(
                            listOf(Color(0xFF141522), Color(0xFF280D14))
                        )
                    )
                    .border(1.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(18.dp))
                    .padding(if (appState.isTV) 20.dp else 14.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                        modifier = Modifier
                            .clip(RoundedCornerShape(999.dp))
                            .background(Color(0xFFE50914))
                            .padding(horizontal = 10.dp, vertical = 4.dp)
                    ) {
                        Box(Modifier.size(7.dp).clip(CircleShape).background(Color.White))
                        Text("BOX TV EN DIRECT", color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Black)
                    }
                    Text(clockText, color = Color.White.copy(alpha = 0.85f), fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                    Text("•", color = Color.White.copy(alpha = 0.45f))
                    Text("${frenchChannels.size} chaînes FR", color = Color.White.copy(alpha = 0.86f), fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                    if (appState.tvEpgMap.isNotEmpty()) {
                        Text("• Guide EPG actif", color = Color(0xFF4ADE80), fontSize = 12.sp, fontWeight = FontWeight.Bold)
                    }
                }

                Text(
                    "Pinceflix TV — ${appState.activeProfile?.name ?: "Chaînes TV"}",
                    color = Color.White,
                    fontSize = if (appState.isTV) 24.sp else 19.sp,
                    fontWeight = FontWeight.Black
                )
                Text(
                    "Chaînes françaises prioritaires, sports par discipline, guide TV EPG et retour en arrière • Maintenez OK sur une chaîne pour l'ajouter aux Favoris TV.",
                    color = Color.White.copy(alpha = 0.76f),
                    fontSize = 12.sp
                )

                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    val last = appState.lastTvChannel
                    if (last != null) {
                        PinceflixFocusButton(
                            text = "Reprendre : ${last.name}",
                            icon = Icons.Default.PlayArrow,
                            primary = true,
                            modifier = Modifier.focusRequester(tvHeaderFocus),
                            onClick = { appState.openTvChannel(last) }
                        )
                    }
                    PinceflixFocusButton(
                        text = "Actualiser",
                        icon = Icons.Default.Refresh,
                        primary = false,
                        modifier = if (last == null) Modifier.focusRequester(tvHeaderFocus) else Modifier,
                        onClick = { scope.launch { appState.refreshHome() }; appState.refreshTvEpg(forceFull = true) }
                    )
                }

                if (appState.tvStatusMessage.isNotBlank()) {
                    Text(appState.tvStatusMessage, color = Color(0xFFFCA5A5), fontSize = 12.sp, fontWeight = FontWeight.SemiBold)
                }
            }
        }

        // Barre des genres (Essentielles FR, TNT, Sport, Cinéma, Info, Docs, Jeunesse, Musique…)
        item(span = { GridItemSpan(colCount) }) {
            LazyRow(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                contentPadding = PaddingValues(vertical = 2.dp)
            ) {
                item {
                    PinceflixFocusPill(
                        text = "Toutes FR (${frenchChannels.size})",
                        icon = Icons.Default.LiveTv,
                        selected = selCat == "__all__",
                        onClick = { appState.tvSelectedCategory = "__all__" }
                    )
                }
                if (appState.tvFavorites.isNotEmpty()) {
                    item {
                        PinceflixFocusPill(
                            text = "Favoris (${appState.tvFavorites.size})",
                            icon = Icons.Default.Star,
                            selected = selCat == "__favs__",
                            onClick = { appState.tvSelectedCategory = "__favs__" }
                        )
                    }
                }
                items(appState.tvCategories, key = { it }) { cat ->
                    PinceflixFocusPill(
                        text = cat,
                        selected = selCat == cat,
                        onClick = {
                            appState.tvSelectedCategory = cat
                            if (cat == TvCatalogOrganizer.CAT_SPORT) {
                                appState.tvSelectedSportDiscipline = TvCatalogOrganizer.SPORT_ALL
                            }
                        }
                    )
                }
            }
        }

        // Sous-barre des disciplines sportives (affichée sur "⚽ Sport" ou en accès rapide !)
        if (appState.tvSportDisciplines.size > 1 && (isSportSelected || selCat == "__all__")) {
            item(span = { GridItemSpan(colCount) }) {
                Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(
                        if (isSportSelected) "Disciplines sportives :" else "Accès direct par discipline sportive :",
                        color = Color.White.copy(alpha = 0.72f),
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold
                    )
                    LazyRow(
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                        contentPadding = PaddingValues(vertical = 2.dp)
                    ) {
                        items(appState.tvSportDisciplines, key = { it }) { disc ->
                            val isSelectedDisc = isSportSelected && selSport == disc
                            PinceflixFocusPill(
                                text = disc,
                                selected = isSelectedDisc,
                                accentColor = Color(0xFF16A34A),
                                fontSize = 12.sp,
                                horizontalPadding = 13.dp,
                                verticalPadding = 7.dp,
                                onClick = {
                                    appState.tvSelectedCategory = TvCatalogOrganizer.CAT_SPORT
                                    appState.tvSelectedSportDiscipline = disc
                                }
                            )
                        }
                    }
                }
            }
        }

        if (visibleChannels.isEmpty()) {
            item(span = { GridItemSpan(colCount) }) {
                Text(
                    if (selCat == "__favs__") "Aucune chaîne favorite. Maintenez OK sur une chaîne pour l'ajouter aux favoris TV."
                    else "Aucune chaîne disponible dans cette catégorie pour ce profil TV.",
                    color = Color.White.copy(alpha = 0.7f),
                    fontSize = 14.sp,
                    modifier = Modifier.padding(vertical = 18.dp)
                )
            }
        } else {
            val epgVersion = appState.tvEpgMap.size
            itemsIndexed(
                items = visibleChannels,
                key = { idx, ch -> "${ch.uniqueKey}_$idx" },
                contentType = { _, _ -> "tv_card" }
            ) { idx, ch ->
                val logo = remember(ch.uniqueKey, epgVersion) { appState.bestLogoForChannel(ch) }
                val epg = remember(ch.uniqueKey, epgVersion) { appState.epgForChannel(ch) }
                val isFav = remember(ch.uniqueKey, appState.tvFavorites) { appState.isTvFavorite(ch) }
                val originKey = "tv_home::${ch.uniqueKey}"
                TvFreeboxChannelCard(
                    channel = ch,
                    displayNumber = if (ch.channelNumber > 0) ch.channelNumber else (idx + 1),
                    logoUrl = logo,
                    epg = epg,
                    isFavorite = isFav,
                    isTV = appState.isTV,
                    modifier = rememberCardRestoreFocusModifier(appState, originKey)
                        .tvGridDpad(
                            isTV = appState.isTV,
                            index = idx,
                            count = visibleChannels.size,
                            columns = colCount,
                            gridState = gridState,
                            registry = tvHomeGridRegistry,
                            scope = scope,
                            gridIndexOffset = gridHeaderCount,
                            onUpFromTopRow = {
                                scope.launch {
                                    runCatching { gridState.animateScrollToItem(0) }
                                    runCatching { tvHeaderFocus.requestFocus() }
                                }
                            }
                        ),
                    onClick = {
                        appState.lastOpenedOriginKey = originKey
                        appState.openTvChannel(ch)
                    },
                    onLongPress = { actionMenuChannel = ch },
                    onToggleFavorite = { appState.toggleTvFavorite(ch) }
                )
            }
        }
    }
}

@Composable
fun TvFavoritesScreen(appState: AppState) {
    val favs = appState.tvFavorites
    var actionMenuChannel by remember { mutableStateOf<TvChannelItem?>(null) }

    actionMenuChannel?.let { ch ->
        TvChannelActionMenuDialog(
            channel = ch,
            isFavorite = appState.isTvFavorite(ch),
            epg = appState.epgForChannel(ch),
            onWatch = { appState.openTvChannel(ch) },
            onToggleFavorite = { appState.toggleTvFavorite(ch) },
            onDismiss = { actionMenuChannel = null }
        )
    }

    if (favs.isEmpty()) {
        Box(Modifier.fillMaxSize().background(Color(0xFF0A0A0F)), contentAlignment = Alignment.Center) {
            Text(
                "Aucune chaîne favorite.\nMaintenez OK sur une chaîne dans « TV en direct » pour l'épingler ici.",
                color = Color.White.copy(alpha = 0.72f),
                fontSize = 15.sp,
                modifier = Modifier.padding(24.dp)
            )
        }
        return
    }
    val colCount = if (appState.isTV) 4 else 2
    val scope = rememberCoroutineScope()
    val favGridState = rememberLazyGridState()
    val tvFavGridRegistry = remember { TvFocusRegistry() }
    LaunchedEffect(appState.homeScrollToTopNonce) {
        if (appState.homeScrollToTopNonce > 0) {
            runCatching { favGridState.animateScrollToItem(0) }
        }
    }
    LaunchedEffect(appState.enterTabContentNonce) {
        if (appState.isTV && appState.enterTabContentNonce > 0 && appState.selectedTab == 1 && favs.isNotEmpty()) {
            tvFavGridRegistry.launchMove(scope) {
                focusGridItemWithOffset(0, 1, favGridState, tvFavGridRegistry, animate = false)
            }
        }
    }
    LazyVerticalGrid(
        state = favGridState,
        columns = GridCells.Fixed(colCount),
        modifier = Modifier.fillMaxSize().background(Color(0xFF0A0A0F)),
        contentPadding = PaddingValues(if (appState.isTV) 28.dp else 14.dp),
        horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 16.dp else 10.dp),
        verticalArrangement = Arrangement.spacedBy(if (appState.isTV) 16.dp else 10.dp)
    ) {
        item(span = { GridItemSpan(colCount) }) {
            Text(
                "Favoris TV (${favs.size})",
                color = Color.White,
                fontSize = if (appState.isTV) 24.sp else 19.sp,
                fontWeight = FontWeight.Black,
                modifier = Modifier.padding(bottom = 8.dp)
            )
        }
        itemsIndexed(favs, key = { idx, ch -> "${ch.uniqueKey}_$idx" }) { idx, ch ->
            val originKey = "tv_fav::${ch.uniqueKey}"
            TvFreeboxChannelCard(
                channel = ch,
                displayNumber = if (ch.channelNumber > 0) ch.channelNumber else (idx + 1),
                logoUrl = appState.bestLogoForChannel(ch),
                epg = appState.epgForChannel(ch),
                isFavorite = true,
                isTV = appState.isTV,
                modifier = rememberCardRestoreFocusModifier(appState, originKey)
                    .tvGridDpad(
                        isTV = appState.isTV,
                        index = idx,
                        count = favs.size,
                        columns = colCount,
                        gridState = favGridState,
                        registry = tvFavGridRegistry,
                        scope = scope,
                        gridIndexOffset = 1,
                        onUpFromTopRow = { appState.focusTopBarNonce++ }
                    ),
                onClick = {
                    appState.lastOpenedOriginKey = originKey
                    appState.openTvChannel(ch)
                },
                onLongPress = { actionMenuChannel = ch },
                onToggleFavorite = { appState.toggleTvFavorite(ch) }
            )
        }
    }
}

@Composable
fun TvSearchScreen(appState: AppState) {
    val scope = rememberCoroutineScope()
    val query = appState.tvSearchQuery
    val remoteResults = appState.tvSearchRemoteResults
    val isSearching = appState.isSearchingTv
    var actionMenuChannel by remember { mutableStateOf<TvChannelItem?>(null) }

    fun runSearchNow(qRaw: String) {
        val clean = qRaw.trim()
        appState.tvSearchQuery = qRaw
        if (clean.isEmpty()) {
            appState.tvSearchRemoteResults = emptyList()
            appState.isSearchingTv = false
            return
        }
        appState.addTvRecentSearch(clean)
        scope.launch {
            appState.isSearchingTv = true
            val remote = appState.searchTvChannels(clean)
            if (appState.tvSearchQuery.trim() == clean) {
                appState.tvSearchRemoteResults = remote
            }
            appState.isSearchingTv = false
        }
    }

    // Recherche distante automatique fluide avec léger debounce (280 ms) dès 2 caractères (résultats locaux = 0 ms !)
    LaunchedEffect(query) {
        val clean = query.trim()
        if (clean.length < 2) {
            appState.tvSearchRemoteResults = emptyList()
            appState.isSearchingTv = false
            return@LaunchedEffect
        }
        delay(280)
        appState.isSearchingTv = true
        val remote = appState.searchTvChannels(clean)
        if (appState.tvSearchQuery.trim() == clean) {
            appState.tvSearchRemoteResults = remote
        }
        appState.isSearchingTv = false
    }

    val localMatches = remember(query, appState.tvChannels) {
        val q = query.trim()
        if (q.isEmpty()) appState.tvChannels.take(48)
        else appState.tvChannels.filter { TvCatalogOrganizer.matchesSearch(it, q) }
    }

    val combined = remember(localMatches, remoteResults) {
        val seen = HashSet<String>()
        buildList {
            for (ch in localMatches) if (seen.add(ch.uniqueKey)) add(ch)
            for (ch in remoteResults) if (seen.add(ch.uniqueKey)) add(ch)
        }
    }

    actionMenuChannel?.let { ch ->
        TvChannelActionMenuDialog(
            channel = ch,
            isFavorite = appState.isTvFavorite(ch),
            epg = appState.epgForChannel(ch),
            onWatch = { appState.openTvChannel(ch) },
            onToggleFavorite = { appState.toggleTvFavorite(ch) },
            onDismiss = { actionMenuChannel = null }
        )
    }

    val colCount = if (appState.isTV) 4 else 2
    val tvSearchFieldFocus = remember { FocusRequester() }
    val firstTvTagFocus = remember { FocusRequester() }
    val searchGridState = rememberLazyGridState()
    val tvSearchGridRegistry = remember { TvFocusRegistry() }
    LaunchedEffect(appState.enterTabContentNonce) {
        if (appState.isTV && appState.enterTabContentNonce > 0 && appState.selectedTab == 2) {
            runCatching { tvSearchFieldFocus.requestFocus() }
        }
    }
    fun focusFirstTvResult() {
        if (combined.isNotEmpty()) {
            tvSearchGridRegistry.launchMove(scope) {
                focusGridItemSafely(0, searchGridState, tvSearchGridRegistry, animate = false)
            }
        }
    }
    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF0A0A0F))
            .padding(horizontal = if (appState.isTV) 28.dp else 14.dp, vertical = 14.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Text(
            "Rechercher une chaîne TV",
            color = Color.White,
            fontSize = if (appState.isTV) 24.sp else 19.sp,
            fontWeight = FontWeight.Black
        )

        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            PinceflixTvTextField(
                value = query,
                onValueChange = { appState.tvSearchQuery = it },
                label = "Rechercher une chaîne TV",
                placeholder = if (appState.isTV) "Appuyez sur OK pour saisir (TF1, Canal+, beIN, Foot, F1, UFC...)" else "Ex. TF1, Canal+, beIN, Foot, F1, UFC, Ciné...",
                isTV = appState.isTV,
                imeAction = ImeAction.Search,
                onSubmit = { runSearchNow(query) },
                modifier = Modifier
                    .weight(1f)
                    .focusRequester(tvSearchFieldFocus)
                    .onPreviewKeyEvent { ev ->
                        if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                        when (ev.key) {
                            Key.DirectionUp -> { appState.focusTopBarNonce++; true }
                            Key.DirectionDown -> {
                                if (!runCatching { firstTvTagFocus.requestFocus() }.isSuccess) focusFirstTvResult()
                                true
                            }
                            else -> false
                        }
                    }
            )
            if (query.isNotEmpty()) {
                PinceflixFocusIconButton(
                    icon = Icons.Default.Clear,
                    contentDescription = "Effacer la recherche",
                    modifier = Modifier.onPreviewKeyEvent { ev ->
                        if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                        when (ev.key) {
                            Key.DirectionUp -> { appState.focusTopBarNonce++; true }
                            Key.DirectionDown -> {
                                if (!runCatching { firstTvTagFocus.requestFocus() }.isSuccess) focusFirstTvResult()
                                true
                            }
                            else -> false
                        }
                    },
                    onClick = {
                        appState.clearTvSearch()
                        runCatching { tvSearchFieldFocus.requestFocus() }
                    }
                )
            }
        }

        // Raccourcis rapides + Historique de recherche TV (navigation Haut/Bas verrouillée vers la grille de résultats)
        val tvTagKeyMod = Modifier.onPreviewKeyEvent { ev ->
            if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
            when (ev.key) {
                Key.DirectionUp -> { runCatching { tvSearchFieldFocus.requestFocus() }; true }
                Key.DirectionDown -> { focusFirstTvResult(); true }
                else -> false
            }
        }
        LazyRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (appState.tvRecentSearches.isNotEmpty()) {
                itemsIndexed(appState.tvRecentSearches, key = { _, recent -> "hist_$recent" }) { rIdx, recent ->
                    PinceflixFocusPill(
                        text = recent,
                        icon = Icons.Default.History,
                        selected = query.equals(recent, ignoreCase = true),
                        fontSize = 12.sp,
                        horizontalPadding = 12.dp,
                        verticalPadding = 6.dp,
                        modifier = (if (rIdx == 0) Modifier.focusRequester(firstTvTagFocus) else Modifier).then(tvTagKeyMod),
                        onClick = { runSearchNow(recent) }
                    )
                }
            }
            val quickTags = listOf("TF1", "Canal+", "beIN", "RMC Sport", "Eurosport", "Foot", "F1", "UFC", "Cinéma", "Info")
            itemsIndexed(quickTags, key = { _, tag -> "q_$tag" }) { tIdx, tag ->
                PinceflixFocusPill(
                    text = tag,
                    selected = query.equals(tag, ignoreCase = true),
                    accentColor = Color(0xFF2563EB),
                    fontSize = 12.sp,
                    horizontalPadding = 12.dp,
                    verticalPadding = 6.dp,
                    modifier = (if (appState.tvRecentSearches.isEmpty() && tIdx == 0) Modifier.focusRequester(firstTvTagFocus) else Modifier).then(tvTagKeyMod),
                    onClick = { runSearchNow(tag) }
                )
            }
        }

        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(
                if (query.isBlank()) "${combined.size} chaînes populaires FR • Tapez un nom ou un sport"
                else "${combined.size} chaîne(s) pour « ${query.trim()} »",
                color = Color.White.copy(alpha = 0.72f),
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold
            )
            if (isSearching) {
                CircularProgressIndicator(color = Color(0xFFE50914), strokeWidth = 2.dp, modifier = Modifier.size(16.dp))
            }
        }

        LaunchedEffect(appState.homeScrollToTopNonce) {
            if (appState.homeScrollToTopNonce > 0) {
                runCatching { searchGridState.animateScrollToItem(0) }
            }
        }
        LazyVerticalGrid(
            state = searchGridState,
            columns = GridCells.Fixed(colCount),
            modifier = Modifier.weight(1f),
            horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 16.dp else 10.dp),
            verticalArrangement = Arrangement.spacedBy(if (appState.isTV) 16.dp else 10.dp),
            contentPadding = PaddingValues(bottom = 24.dp)
        ) {
            itemsIndexed(combined, key = { idx, ch -> "${ch.uniqueKey}_$idx" }) { idx, ch ->
                val originKey = "tv_search::${ch.uniqueKey}"
                TvFreeboxChannelCard(
                    channel = ch,
                    displayNumber = if (ch.channelNumber > 0) ch.channelNumber else (idx + 1),
                    logoUrl = appState.bestLogoForChannel(ch),
                    epg = appState.epgForChannel(ch),
                    isFavorite = appState.isTvFavorite(ch),
                    isTV = appState.isTV,
                    modifier = rememberCardRestoreFocusModifier(appState, originKey)
                        .tvGridDpad(
                            isTV = appState.isTV,
                            index = idx,
                            count = combined.size,
                            columns = colCount,
                            gridState = searchGridState,
                            registry = tvSearchGridRegistry,
                            scope = scope,
                            onUpFromTopRow = {
                                if (!runCatching { firstTvTagFocus.requestFocus() }.isSuccess) {
                                    runCatching { tvSearchFieldFocus.requestFocus() }
                                }
                            }
                        ),
                    onClick = {
                        appState.lastOpenedOriginKey = originKey
                        if (query.isNotBlank()) appState.addTvRecentSearch(query)
                        appState.openTvChannel(ch)
                    },
                    onLongPress = { actionMenuChannel = ch },
                    onToggleFavorite = { appState.toggleTvFavorite(ch) }
                )
            }
        }
    }
}
