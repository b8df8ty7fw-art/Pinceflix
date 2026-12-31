package com.pirateflix.app.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed
import androidx.compose.foundation.lazy.grid.rememberLazyGridState
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AddCircleOutline
import androidx.compose.material.icons.filled.ArrowBack
import androidx.compose.material.icons.filled.VerticalAlignTop
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.pirateflix.app.data.HomeRow
import com.pirateflix.app.data.MetaPreview
import com.pirateflix.app.data.StremioClient
import com.pirateflix.app.store.AppState
import kotlinx.coroutines.launch

@Composable
fun CollectionScreen(appState: AppState, row: HomeRow) {
    BackHandler { appState.closeCollection() }
    val scope = rememberCoroutineScope()
    val gridState = rememberLazyGridState()
    val gridRegistry = remember(row.id) { TvFocusRegistry() }
    val backBtnFocus = remember { FocusRequester() }
    val topBtnFocus = remember { FocusRequester() }
    val loadMoreBtnFocus = remember { FocusRequester() }
    val hPad = if (appState.isTV) 42.dp else 16.dp
    val cols = if (appState.isTV) 6 else 3

    val initialItems = remember(row.id) {
        row.items.filterNot { appState.isDisliked(it) }
            .let { l -> if (appState.activeProfileIsKidsMode) l.filter { StremioClient.isAllowedInKidsMode(it) } else l }
    }
    val initialCount = initialItems.size

    var items by remember(row.id) { mutableStateOf(initialItems) }
    var nextPage by remember(row.id) { mutableIntStateOf(3) }
    var isLoadingMore by remember(row.id) { mutableStateOf(false) }
    var reachedEnd by remember(row.id) { mutableStateOf(false) }
    var didJumpToContinuation by remember(row.id) { mutableStateOf(false) }
    var posterMenuTarget by remember { mutableStateOf<MetaPreview?>(null) }

    fun loadMorePages() {
        if (isLoadingMore || reachedEnd || nextPage > 30) return
        isLoadingMore = true
        scope.launch {
            try {
                val pA = StremioClient.fetchCollectionPage(
                    rowId = row.id,
                    type = row.type,
                    page = nextPage,
                    apiKey = appState.effectiveTmdbApiKey,
                    addonBaseUrl = appState.activeBaseURL,
                    kidsMode = appState.activeProfileIsKidsMode
                )
                val pB = StremioClient.fetchCollectionPage(
                    rowId = row.id,
                    type = row.type,
                    page = nextPage + 1,
                    apiKey = appState.effectiveTmdbApiKey,
                    addonBaseUrl = appState.activeBaseURL,
                    kidsMode = appState.activeProfileIsKidsMode
                )
                nextPage += 2
                val existing = items.map { it.uniqueKey }.toHashSet()
                val fresh = (pA + pB).filter {
                    (it.poster != null || it.background != null) &&
                        !appState.isDisliked(it) &&
                        existing.add(it.uniqueKey)
                }
                if (fresh.isEmpty()) reachedEnd = true
                else items = items + fresh
            } finally {
                isLoadingMore = false
            }
        }
    }

    // Pré-charge immédiatement la suite dès l'ouverture pour positionner le curseur directement sur les nouveaux titres non vus !
    LaunchedEffect(row.id) {
        loadMorePages()
    }

    // Une fois la suite chargée (ou fin atteinte), positionne et focus directement après la dernière affiche de l'accueil
    LaunchedEffect(row.id, items.size, isLoadingMore, reachedEnd) {
        if (!didJumpToContinuation && (!isLoadingMore || items.size > initialCount)) {
            if (items.size > initialCount) {
                didJumpToContinuation = true
                focusGridItemSafely(initialCount, gridState, gridRegistry, animate = false)
            } else if (reachedEnd && items.isNotEmpty()) {
                didJumpToContinuation = true
                val target = (items.size - 1).coerceAtLeast(0)
                focusGridItemSafely(target, gridState, gridRegistry, animate = false)
            }
        }
    }

    // Chargement automatique continu dès qu'on approche du bas de la grille
    val shouldAutoLoad by remember {
        derivedStateOf {
            val total = gridState.layoutInfo.totalItemsCount
            val lastVis = gridState.layoutInfo.visibleItemsInfo.lastOrNull()?.index ?: 0
            total > 0 && lastVis >= total - 8
        }
    }
    LaunchedEffect(shouldAutoLoad, items.size) {
        if (shouldAutoLoad && !isLoadingMore && !reachedEnd) {
            loadMorePages()
        }
    }

    posterMenuTarget?.let { target ->
        PosterCardActionDialog(appState = appState, item = target, onDismiss = { posterMenuTarget = null })
    }

    val headerDownMod = Modifier.onPreviewKeyEvent { ev ->
        if (ev.type == KeyEventType.KeyDown && ev.key == Key.DirectionDown && items.isNotEmpty()) {
            val firstVis = gridState.firstVisibleItemIndex.coerceIn(0, items.lastIndex)
            scope.launch { focusGridItemSafely(firstVis, gridState, gridRegistry, animate = false) }
            true
        } else if (ev.type == KeyEventType.KeyDown && ev.key == Key.DirectionUp) {
            true
        } else false
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(Color(0xFF0A0A0F))
            .padding(horizontal = hPad, vertical = 14.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            PirateFlixFocusButton(
                text = "Retour",
                icon = Icons.Default.ArrowBack,
                primary = false,
                modifier = Modifier.focusRequester(backBtnFocus).then(headerDownMod),
                onClick = { appState.closeCollection() }
            )
            if (initialCount > 0 && items.size > initialCount) {
                PirateFlixFocusButton(
                    text = "Début",
                    icon = Icons.Default.VerticalAlignTop,
                    primary = false,
                    modifier = Modifier.focusRequester(topBtnFocus).then(headerDownMod),
                    onClick = {
                        scope.launch { focusGridItemSafely(0, gridState, gridRegistry, animate = true) }
                    }
                )
            }
            Column(Modifier.weight(1f)) {
                Text(
                    row.title,
                    color = Color.White,
                    fontSize = if (appState.isTV) 24.sp else 19.sp,
                    fontWeight = FontWeight.Black,
                    maxLines = 1
                )
                val suiteNote = if (items.size > initialCount) " • Positionné sur la suite (dès le n° ${initialCount + 1})" else ""
                Text(
                    "${items.size} titres chargés$suiteNote${if (!reachedEnd) " • Défilement infini" else " • Collection complète"}",
                    color = Color.White.copy(alpha = 0.68f),
                    fontSize = 12.sp
                )
            }
        }

        LazyVerticalGrid(
            columns = GridCells.Fixed(cols),
            state = gridState,
            modifier = Modifier.weight(1f).fillMaxWidth(),
            verticalArrangement = Arrangement.spacedBy(16.dp),
            horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 16.dp else 10.dp),
            contentPadding = PaddingValues(bottom = 36.dp)
        ) {
            itemsIndexed(items, key = { _, m -> m.uniqueKey }) { idx, m ->
                PosterCard(
                    item = m,
                    isTV = appState.isTV,
                    posterSize = appState.posterCardSize,
                    modifier = Modifier.tvGridDpad(
                        isTV = appState.isTV,
                        index = idx,
                        count = items.size,
                        columns = cols,
                        gridState = gridState,
                        registry = gridRegistry,
                        scope = scope,
                        onUpFromTopRow = { runCatching { backBtnFocus.requestFocus() } },
                        onDownFromBottomRow = {
                            if (!reachedEnd && !isLoadingMore) {
                                loadMorePages()
                                runCatching { loadMoreBtnFocus.requestFocus() }
                            }
                        }
                    ),
                    onClick = { appState.openDetail(m) },
                    onLongClick = { posterMenuTarget = m }
                )
            }
            item(span = { GridItemSpan(cols) }) {
                Box(
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(vertical = 16.dp),
                    contentAlignment = Alignment.Center
                ) {
                    if (isLoadingMore) {
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            CircularProgressIndicator(color = PirateFlixAccent, modifier = Modifier.size(22.dp), strokeWidth = 2.5.dp)
                            Text("Chargement de titres supplémentaires...", color = Color.White.copy(alpha = 0.78f), fontSize = 13.sp)
                        }
                    } else if (!reachedEnd) {
                        PirateFlixFocusButton(
                            text = "Charger plus de titres",
                            icon = Icons.Default.AddCircleOutline,
                            primary = true,
                            modifier = Modifier
                                .focusRequester(loadMoreBtnFocus)
                                .onPreviewKeyEvent { ev ->
                                    if (ev.type == KeyEventType.KeyDown && ev.key == Key.DirectionUp && items.isNotEmpty()) {
                                        scope.launch { focusGridItemSafely(items.lastIndex, gridState, gridRegistry, animate = false) }
                                        true
                                    } else if (ev.type == KeyEventType.KeyDown && (ev.key == Key.DirectionDown || ev.key == Key.DirectionLeft || ev.key == Key.DirectionRight)) {
                                        true
                                    } else false
                                },
                            onClick = { loadMorePages() }
                        )
                    } else {
                        Text("Fin de la collection (${items.size} titres)", color = Color.White.copy(alpha = 0.55f), fontSize = 12.sp)
                    }
                }
            }
        }
    }
}
