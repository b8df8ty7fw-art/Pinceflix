package com.pirateflix.app.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.pirateflix.app.data.AlphanemaDirectorEntry
import com.pirateflix.app.data.CastMember
import com.pirateflix.app.data.StremioClient
import com.pirateflix.app.store.AppState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import org.json.JSONObject
import java.text.Normalizer

private val ALPHANEMA_LETTERS = listOf("Tous") + ('A'..'Z').map { it.toString() }

private fun normalizeAlphanemaKey(s: String): String =
    Normalizer.normalize(s, Normalizer.Form.NFD)
        .replace(Regex("[\\p{InCombiningDiacriticalMarks}]"), "")
        .lowercase()
        .trim()

private fun firstAlphanemaLetter(sk: String): String =
    sk.firstOrNull { it in 'a'..'z' }?.uppercaseChar()?.toString() ?: "#"

@Composable
fun AlphanemaScreen(appState: AppState) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var directors by remember { mutableStateOf<List<AlphanemaDirectorEntry>>(emptyList()) }
    var isLoadingIndex by remember { mutableStateOf(true) }
    var selectedLetter by remember { mutableStateOf("A") }
    var query by remember { mutableStateOf("") }
    var remoteHits by remember { mutableStateOf<List<AlphanemaDirectorEntry>>(emptyList()) }
    val listState = rememberLazyListState()
    val letterRowState = rememberLazyListState()
    val letterRequesters = remember { ALPHANEMA_LETTERS.associateWith { FocusRequester() } }
    val dirRegistry = remember { TvFocusRegistry() }

    LaunchedEffect(Unit) {
        val loaded = withContext(Dispatchers.IO) {
            runCatching {
                val raw = context.assets.open("alphanema-directors.json").bufferedReader(Charsets.UTF_8).use { it.readText() }
                val arr = JSONObject(raw).optJSONArray("directors")
                val out = ArrayList<Pair<Int, AlphanemaDirectorEntry>>(arr?.length() ?: 0)
                if (arr != null) {
                    for (i in 0 until arr.length()) {
                        val o = arr.optJSONObject(i) ?: continue
                        val nm = o.optString("n").trim()
                        if (nm.isBlank()) continue
                        val sk = normalizeAlphanemaKey(nm)
                        val score = o.optInt("s", 0)
                        out.add(
                            score to AlphanemaDirectorEntry(
                                name = nm,
                                tmdbId = o.optInt("t", 0),
                                wikidataId = o.optString("q", ""),
                                sortKey = sk,
                                letter = firstAlphanemaLetter(sk)
                            )
                        )
                    }
                }
                // Tri garanti par notoriété décroissante (du plus connu au plus méconnu), tie-break alphabétique
                out.sortedWith(compareByDescending<Pair<Int, AlphanemaDirectorEntry>> { it.first }.thenBy { it.second.sortKey })
                    .map { it.second }
            }.getOrDefault(emptyList())
        }
        directors = loaded
        isLoadingIndex = false
    }

    LaunchedEffect(appState.enterTabContentNonce) {
        if (appState.isTV && appState.selectedTab == 6 && appState.enterTabContentNonce > 0) {
            runCatching { (letterRequesters[selectedLetter] ?: letterRequesters["A"])?.requestFocus() }
        }
    }

    // Recherche distante TMDB + Wikidata pour les réalisateurs ultra-rares / niche non encore dans l'index local
    LaunchedEffect(query) {
        val q = query.trim()
        if (q.length < 2) {
            remoteHits = emptyList()
            return@LaunchedEffect
        }
        delay(320L)
        val hits = StremioClient.searchRemoteDirectors(q, appState.effectiveTmdbApiKey)
        if (query.trim() == q) {
            val localSks = directors.mapTo(HashSet()) { it.sortKey }
            remoteHits = hits.filter { !localSks.contains(it.sortKey) }
        }
    }

    val qNorm = remember(query) { normalizeAlphanemaKey(query) }
    val filtered = remember(directors, remoteHits, selectedLetter, qNorm) {
        if (qNorm.isNotEmpty()) {
            // Conserve l'ordre de notoriété (les plus connus en premier) + résultats distants ensuite
            directors.filter { it.sortKey.contains(qNorm) } + remoteHits
        } else if (selectedLetter == "Tous") {
            directors
        } else {
            directors.filter { it.letter == selectedLetter }
        }
    }

    fun jumpIntoDirectorList(targetIdx: Int = 0) {
        if (filtered.isEmpty()) return
        val clamped = targetIdx.coerceIn(0, filtered.lastIndex)
        dirRegistry.launchMove(scope) {
            focusListItemSafely(
                targetIndex = clamped,
                listState = listState,
                registry = dirRegistry,
                animate = false
            )
        }
    }

    val hPad = if (appState.isTV) 42.dp else 16.dp
    Column(
        modifier = Modifier
            .fillMaxSize()
            .padding(horizontal = hPad, vertical = 12.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp)
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.SpaceBetween,
            modifier = Modifier.fillMaxWidth()
        ) {
            Text(
                "Alphanéma",
                color = Color.White,
                fontSize = if (appState.isTV) 24.sp else 20.sp,
                fontWeight = FontWeight.Black
            )
            if (directors.isNotEmpty()) {
                Text(
                    "${directors.size} réalisateurs • Du plus connu au plus méconnu",
                    color = Color.White.copy(alpha = 0.62f),
                    fontSize = 12.sp,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }

        // Recherche compacte (sur TV, Flèche Bas descend directement vers la barre A-Z)
        OutlinedTextField(
            value = query,
            onValueChange = { query = it },
            singleLine = true,
            placeholder = { Text("Rechercher un réalisateur (connu, méconnu, niche)...", fontSize = 13.sp) },
            leadingIcon = { Icon(Icons.Default.Search, contentDescription = null) },
            trailingIcon = {
                if (query.isNotEmpty()) {
                    IconButton(onClick = { query = ""; remoteHits = emptyList() }) {
                        Icon(Icons.Default.Close, contentDescription = "Effacer")
                    }
                }
            },
            colors = OutlinedTextFieldDefaults.colors(
                focusedTextColor = Color.White,
                unfocusedTextColor = Color.White,
                focusedBorderColor = AppBrandTheme.accent,
                unfocusedBorderColor = Color.White.copy(alpha = 0.22f)
            ),
            modifier = Modifier
                .fillMaxWidth()
                .onPreviewKeyEvent { ev ->
                    if (appState.isTV && ev.type == KeyEventType.KeyDown && ev.key == Key.DirectionDown) {
                        runCatching { (letterRequesters[selectedLetter] ?: letterRequesters["A"])?.requestFocus() }
                        true
                    } else false
                }
        )

        // Barre alphabétique A-Z : sur TV, se poser sur une lettre la sélectionne intuitivement ET Flèche Bas descend directement dans la liste !
        LazyRow(
            state = letterRowState,
            horizontalArrangement = Arrangement.spacedBy(6.dp),
            modifier = Modifier.fillMaxWidth()
        ) {
            itemsIndexed(ALPHANEMA_LETTERS, key = { _, l -> "alpha_ltr_$l" }) { ltrIdx, ltr ->
                val req = letterRequesters[ltr] ?: remember { FocusRequester() }
                PirateFlixFocusPill(
                    text = ltr,
                    selected = qNorm.isEmpty() && selectedLetter == ltr,
                    onClick = {
                        selectedLetter = ltr
                        query = ""
                        remoteHits = emptyList()
                        scope.launch {
                            runCatching { listState.scrollToItem(0) }
                            if (appState.isTV) {
                                delay(45)
                                jumpIntoDirectorList(0)
                            }
                        }
                    },
                    modifier = Modifier
                        .focusRequester(req)
                        .onFocusChanged { st ->
                            if (appState.isTV && (st.isFocused || st.hasFocus) && qNorm.isEmpty() && selectedLetter != ltr) {
                                selectedLetter = ltr
                                scope.launch { runCatching { listState.scrollToItem(0) } }
                            }
                        }
                        .onPreviewKeyEvent { ev ->
                            if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                            when (ev.key) {
                                Key.DirectionDown -> {
                                    if (qNorm.isEmpty() && selectedLetter != ltr) selectedLetter = ltr
                                    jumpIntoDirectorList(0)
                                    true
                                }
                                Key.DirectionRight -> {
                                    val next = ALPHANEMA_LETTERS.getOrNull(ltrIdx + 1)
                                    if (next != null) {
                                        scope.launch {
                                            runCatching { letterRowState.animateScrollToItem((ltrIdx + 1).coerceAtLeast(0)) }
                                            runCatching { letterRequesters[next]?.requestFocus() }
                                        }
                                    }
                                    true
                                }
                                Key.DirectionLeft -> {
                                    val prev = ALPHANEMA_LETTERS.getOrNull(ltrIdx - 1)
                                    if (prev != null) {
                                        scope.launch {
                                            runCatching { letterRowState.animateScrollToItem((ltrIdx - 1).coerceAtLeast(0)) }
                                            runCatching { letterRequesters[prev]?.requestFocus() }
                                        }
                                    }
                                    true
                                }
                                else -> false
                            }
                        },
                    fontSize = 13.sp,
                    horizontalPadding = 12.dp,
                    verticalPadding = 7.dp
                )
            }
        }

        if (isLoadingIndex) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                CircularProgressIndicator(color = AppBrandTheme.accent)
            }
        } else if (filtered.isEmpty()) {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text("Aucun réalisateur trouvé pour cette sélection.", color = Color.White.copy(alpha = 0.6f))
            }
        } else {
            Text(
                if (qNorm.isNotEmpty()) "${filtered.size} réalisateur(s) trouvé(s) • Du plus connu au plus méconnu"
                else if (selectedLetter == "Tous") "${filtered.size} réalisateurs • Du plus connu au plus méconnu"
                else "Lettre $selectedLetter — ${filtered.size} réalisateur(s) • Du plus connu au plus méconnu",
                color = Color.White.copy(alpha = 0.62f),
                fontSize = 12.sp
            )
            // Liste simple, claire et précise : uniquement le nom des réalisateurs, défilement continu fluide !
            TvNoBringIntoView(enabled = appState.isTV) {
                LazyColumn(
                    state = listState,
                    verticalArrangement = Arrangement.spacedBy(2.dp),
                    contentPadding = PaddingValues(bottom = 36.dp),
                    modifier = Modifier.fillMaxSize()
                ) {
                    itemsIndexed(filtered, key = { _, it -> "${it.wikidataId}_${it.tmdbId}_${it.name}" }) { idx, dir ->
                        var focused by remember { mutableStateOf(false) }
                        val originKey = "alpha::${dir.wikidataId}_${dir.tmdbId}_${dir.name}"
                        Row(
                            verticalAlignment = Alignment.CenterVertically,
                            modifier = Modifier
                                .fillMaxWidth()
                                .focusRequester(dirRegistry.requester(idx))
                                .then(rememberCardRestoreFocusModifier(appState, originKey))
                                .onPreviewKeyEvent { ev ->
                                    if (!appState.isTV || ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                                    val isRepeat = ev.nativeKeyEvent.repeatCount > 0
                                    when (ev.key) {
                                        Key.DirectionDown -> {
                                            if (idx < filtered.lastIndex) {
                                                dirRegistry.launchMove(scope) {
                                                    focusListItemSafely(
                                                        targetIndex = idx + 1,
                                                        listState = listState,
                                                        registry = dirRegistry,
                                                        animate = !isRepeat
                                                    )
                                                }
                                            }
                                            true
                                        }
                                        Key.DirectionUp -> {
                                            if (idx == 0) {
                                                runCatching { (letterRequesters[selectedLetter] ?: letterRequesters["A"])?.requestFocus() }
                                            } else {
                                                dirRegistry.launchMove(scope) {
                                                    focusListItemSafely(
                                                        targetIndex = idx - 1,
                                                        listState = listState,
                                                        registry = dirRegistry,
                                                        animate = !isRepeat
                                                    )
                                                }
                                            }
                                            true
                                        }
                                        else -> false
                                    }
                                }
                                .clip(RoundedCornerShape(10.dp))
                                .background(if (focused) Color.White else Color.Transparent)
                                .border(
                                    width = if (focused) 2.dp else 0.5.dp,
                                    color = if (focused) Color.White else Color.White.copy(alpha = 0.08f),
                                    shape = RoundedCornerShape(10.dp)
                                )
                                .onFocusChanged { focused = it.isFocused || it.hasFocus }
                                .clickable {
                                    appState.lastOpenedOriginKey = originKey
                                    appState.openPerson(
                                        CastMember(
                                            id = "dir_${dir.tmdbId}_${dir.wikidataId}_${dir.name}",
                                            name = dir.name,
                                            roleFr = "Réalisateur",
                                            tmdbPersonId = dir.tmdbId.takeIf { it > 0 },
                                            wikidataId = dir.wikidataId.takeIf { it.isNotBlank() },
                                            isDirectorMode = true
                                        )
                                    )
                                }
                                .focusable()
                                .padding(horizontal = 14.dp, vertical = 12.dp)
                        ) {
                            Text(
                                dir.name,
                                color = if (focused) Color.Black else Color.White,
                                fontSize = if (appState.isTV) 17.sp else 15.sp,
                                fontWeight = FontWeight.SemiBold,
                                maxLines = 1
                            )
                        }
                    }
                }
            }
        }
    }
}
