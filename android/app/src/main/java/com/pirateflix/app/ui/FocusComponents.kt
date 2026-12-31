package com.pirateflix.app.ui

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.BringIntoViewSpec
import androidx.compose.foundation.gestures.LocalBringIntoViewSpec
import androidx.compose.foundation.gestures.animateScrollBy
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.grid.LazyGridState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.composed
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.input.VisualTransformation
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/**
 * Thème global réactif (PirateFlix Bleu Océan par défaut <-> Pinceflix Rouge Cinéma au choix dans Réglages).
 * En modifiant [activeTheme], toute l'interface, les couleurs d'accent, le fond, la typographie et l'intro basculent en direct !
 */
object AppBrandTheme {
    var activeTheme by mutableStateOf("pirateflix")
    val isPirateFlix: Boolean get() = activeTheme != "pinceflix"
    val accent: Color get() = if (isPirateFlix) Color(0xFF3B82A6) else Color(0xFFE50914)
    val accentBright: Color get() = if (isPirateFlix) Color(0xFF8BBBD2) else Color(0xFFFF1E27)
    val accentSelectedBg: Color get() = if (isPirateFlix) Color(0xFF102636) else Color(0xFF2E1218)
    val bg: Color get() = if (isPirateFlix) Color(0xFF060B11) else Color(0xFF0A0A0F)
    val surface: Color get() = if (isPirateFlix) Color(0xFF0E1722) else Color(0xFF12121A)
    val brandName: String get() = if (isPirateFlix) "PirateFlix" else "Pinceflix"
    val brandUpper: String get() = if (isPirateFlix) "PIRATEFLIX" else "PINCEFLIX"
    val brandFontFamily: FontFamily get() = if (isPirateFlix) FontFamily.Serif else FontFamily.SansSerif
}

val PirateFlixAccent: Color get() = AppBrandTheme.accent

/**
 * Exécute [block] UNIQUEMENT quand [nonce] change réellement après le montage du composable :
 * empêche un nonce résiduel (> 0) de voler le focus hors de la barre supérieure lors d'un changement d'onglet !
 */
@Composable
fun OnNonceChange(nonce: Int, block: suspend () -> Unit) {
    var lastHandled by remember { mutableIntStateOf(nonce) }
    LaunchedEffect(nonce) {
        if (nonce != lastHandled) {
            lastHandled = nonce
            block()
        }
    }
}

/**
 * Supprime le BringIntoView automatique de Compose sur les listes TV déjà pilotées de façon déterministe :
 * - Empêche 100 % le saut/glitch d'une frame où la fiche Hero bondit au milieu de l'écran en descendant d'Accueil vers Lecture.
 * - Supprime les double-scrolls saccadés entre Compose et notre moteur de navigation D-Pad !
 */
@OptIn(ExperimentalFoundationApi::class)
val NoOpTvBringIntoViewSpec: BringIntoViewSpec = object : BringIntoViewSpec {
    override fun calculateScrollDistance(offset: Float, size: Float, containerSize: Float): Float = 0f
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun TvNoBringIntoView(enabled: Boolean, content: @Composable () -> Unit) {
    if (enabled) {
        CompositionLocalProvider(LocalBringIntoViewSpec provides NoOpTvBringIntoViewSpec, content = content)
    } else {
        content()
    }
}

/**
 * Coordinateur global de fluidité D-Pad TV :
 * - Détecte le défilement rapide (appuis enchaînés ou touche maintenue) pour supprimer les animations concurrentes.
 * - Signale les transitions de scroll en cours afin que le chien de garde de focus ne vole JAMAIS la bulle blanche.
 */
object TvFocusCoordinator {
    @Volatile private var lastDpadMoveMs: Long = 0L
    @Volatile private var prevDpadMoveMs: Long = 0L
    @Volatile private var transitionUntilMs: Long = 0L

    fun markMove() {
        val now = android.os.SystemClock.uptimeMillis()
        prevDpadMoveMs = lastDpadMoveMs
        lastDpadMoveMs = now
        transitionUntilMs = maxOf(transitionUntilMs, now + 380L)
    }

    fun markTransition(durationMs: Long = 420L) {
        val until = android.os.SystemClock.uptimeMillis() + durationMs
        if (until > transitionUntilMs) transitionUntilMs = until
    }

    fun isRapidScrolling(windowMs: Long = 220L): Boolean {
        val now = android.os.SystemClock.uptimeMillis()
        return (now - prevDpadMoveMs) < windowMs
    }

    fun isTransitioning(): Boolean {
        return android.os.SystemClock.uptimeMillis() < transitionUntilMs
    }
}

/**
 * Protection globale Chromecast / Android TV contre le relâchement de la touche OK :
 * lorsqu'un menu s'ouvre sur maintien OK, le KeyUp qui suit quelques millisecondes plus tard
 * ne peut JAMAIS fermer la modale ni valider accidentellement le 1er bouton !
 */
object DpadLongPressGuard {
    @Volatile var lastTriggeredAtMs: Long = 0L

    fun markTriggered() {
        lastTriggeredAtMs = System.currentTimeMillis()
    }

    fun shouldIgnoreResidualClick(windowMs: Long = 750L): Boolean {
        return (System.currentTimeMillis() - lastTriggeredAtMs) < windowMs
    }
}

/**
 * Détecteur fiable d'appui long OK / Entrée sur télécommande Android TV / Chromecast / Google TV :
 * déclenche [onLongClick] dès que OK est maintenu (~450ms / repeatCount >= 3 / isLongPress),
 * arme [DpadLongPressGuard] et absorbe le KeyUp correspondant !
 */
fun Modifier.onDpadLongPress(onLongClick: (() -> Unit)?): Modifier {
    if (onLongClick == null) return this
    return composed {
        var longPressHandled by remember { mutableStateOf(false) }
        this.onPreviewKeyEvent { ev ->
            val isOk = ev.key == Key.DirectionCenter || ev.key == Key.Enter || ev.key == Key.NumPadEnter
            if (!isOk) return@onPreviewKeyEvent false
            when (ev.type) {
                KeyEventType.KeyDown -> {
                    val native = ev.nativeKeyEvent
                    if (!longPressHandled && (native.isLongPress || native.repeatCount >= 3)) {
                        longPressHandled = true
                        DpadLongPressGuard.markTriggered()
                        onLongClick()
                        true
                    } else if (longPressHandled) {
                        DpadLongPressGuard.markTriggered()
                        true
                    } else {
                        false
                    }
                }
                KeyEventType.KeyUp -> {
                    if (longPressHandled) {
                        longPressHandled = false
                        true
                    } else {
                        false
                    }
                }
                else -> false
            }
        }
    }
}

/**
 * Champ texte respectueux sur Android TV / Chromecast :
 * - Sur TV : passer le curseur dessus n'ouvre JAMAIS le clavier virtuel automatiquement !
 *   Le clavier s'ouvre UNIQUEMENT quand l'utilisateur clique volontairement sur OK dans la zone de texte.
 * - Valider sur le clavier natif ferme le clavier et déclenche [onSubmit] directement.
 */
@Composable
fun PirateFlixTvTextField(
    value: String,
    onValueChange: (String) -> Unit,
    label: String,
    isTV: Boolean,
    modifier: Modifier = Modifier,
    placeholder: String = "",
    isPassword: Boolean = false,
    imeAction: ImeAction = ImeAction.Done,
    onSubmit: (() -> Unit)? = null
) {
    val keyboardController = LocalSoftwareKeyboardController.current
    if (!isTV) {
        OutlinedTextField(
            value = value,
            onValueChange = onValueChange,
            label = { Text(label) },
            placeholder = if (placeholder.isNotBlank()) ({ Text(placeholder) }) else null,
            singleLine = true,
            visualTransformation = if (isPassword) PasswordVisualTransformation() else VisualTransformation.None,
            keyboardOptions = KeyboardOptions(imeAction = imeAction),
            keyboardActions = KeyboardActions(
                onSearch = { keyboardController?.hide(); onSubmit?.invoke() },
                onDone = { keyboardController?.hide(); onSubmit?.invoke() }
            ),
            colors = OutlinedTextFieldDefaults.colors(
                focusedTextColor = Color.White,
                unfocusedTextColor = Color.White,
                focusedBorderColor = Color.White,
                unfocusedBorderColor = Color.White.copy(alpha = 0.28f)
            ),
            modifier = modifier
        )
        return
    }

    var isEditing by remember { mutableStateOf(false) }
    var wasEditing by remember { mutableStateOf(false) }
    val editFieldFocus = remember { FocusRequester() }
    val shellFocus = remember { FocusRequester() }

    LaunchedEffect(isEditing) {
        if (isEditing) {
            wasEditing = true
        } else if (wasEditing) {
            wasEditing = false
            // Restaure immédiatement la bulle blanche sur le champ dès la fermeture du clavier virtuel
            // (évite que le focus ne passe à null et ne remonte sur la barre supérieure / Accueil !).
            withFrameNanos {}
            runCatching { shellFocus.requestFocus() }
        }
    }

    if (!isEditing) {
        val displayVal = when {
            value.isEmpty() -> placeholder.ifBlank { label }
            isPassword -> "•".repeat(value.length.coerceAtMost(24))
            else -> value
        }
        PirateFlixFocusRow(
            onClick = { isEditing = true },
            unfocusedBg = Color(0xFF171724),
            shape = RoundedCornerShape(12.dp),
            contentPadding = PaddingValues(horizontal = 16.dp, vertical = 14.dp),
            modifier = modifier.focusRequester(shellFocus)
        ) { isFocused ->
            Column(Modifier.weight(1f)) {
                Text(
                    label,
                    color = if (isFocused) Color(0xFF374151) else Color.White.copy(alpha = 0.62f),
                    fontSize = 11.sp,
                    fontWeight = FontWeight.Bold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                Text(
                    displayVal,
                    color = when {
                        isFocused -> Color.Black
                        value.isEmpty() -> Color.White.copy(alpha = 0.48f)
                        else -> Color.White
                    },
                    fontSize = 15.sp,
                    fontWeight = if (value.isNotEmpty()) FontWeight.Bold else FontWeight.Normal,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            }
            Spacer(Modifier.width(10.dp))
            Icon(
                Icons.Default.Edit,
                contentDescription = "Appuyer sur OK pour saisir",
                tint = if (isFocused) Color.Black else Color.White.copy(alpha = 0.65f),
                modifier = Modifier.size(18.dp)
            )
        }
    } else {
        LaunchedEffect(Unit) {
            delay(50)
            runCatching { editFieldFocus.requestFocus() }
            keyboardController?.show()
        }
        OutlinedTextField(
            value = value,
            onValueChange = onValueChange,
            label = { Text(label) },
            placeholder = if (placeholder.isNotBlank()) ({ Text(placeholder) }) else null,
            singleLine = true,
            visualTransformation = if (isPassword) PasswordVisualTransformation() else VisualTransformation.None,
            keyboardOptions = KeyboardOptions(imeAction = imeAction),
            keyboardActions = KeyboardActions(
                onSearch = {
                    keyboardController?.hide()
                    isEditing = false
                    onSubmit?.invoke()
                },
                onDone = {
                    keyboardController?.hide()
                    isEditing = false
                    onSubmit?.invoke()
                }
            ),
            colors = OutlinedTextFieldDefaults.colors(
                focusedTextColor = Color.White,
                unfocusedTextColor = Color.White,
                focusedBorderColor = Color.White,
                unfocusedBorderColor = Color.White.copy(alpha = 0.4f)
            ),
            modifier = modifier
                .focusRequester(editFieldFocus)
                .onFocusChanged { st ->
                    if (!st.isFocused && !st.hasFocus && isEditing) {
                        keyboardController?.hide()
                    }
                }
                .onPreviewKeyEvent { ev ->
                    if (ev.type == KeyEventType.KeyDown) {
                        when (ev.key) {
                            Key.Enter, Key.NumPadEnter -> {
                                keyboardController?.hide()
                                isEditing = false
                                onSubmit?.invoke()
                                true
                            }
                            Key.Back, Key.Escape -> {
                                keyboardController?.hide()
                                isEditing = false
                                true
                            }
                            else -> false
                        }
                    } else false
                }
        )
    }
}

/**
 * Bulle de focus BLANCHE MOBILE haute-visibilité (accessibilité déficience visuelle & télécommande Android TV / Chromecast / Thomson) :
 * - Utilise `onFocusChanged` directement avant `.clickable(...)` (100 % fiable sur Android TV D-Pad + TalkBack, zéro double focusable !).
 * - Quand l'élément a le curseur (FOCUS) : GROSSE BULLE BLANCHE PURE (#FFFFFF) + texte/icône NOIR PUR (#000000) + cadre blanc 4dp + halo + zoom 1.08x !
 * - Quand sélectionné mais SANS le curseur : fond rouge Pinceflix (#E50914) + texte blanc (la bulle blanche suit EXCLUSIVEMENT le curseur !).
 * - Quand normal et sans curseur : fond sombre opaque (#1B1B26) + texte blanc (plus aucun bouton translucide gris/bleu).
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun PirateFlixFocusPill(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    onLongClick: (() -> Unit)? = null,
    icon: ImageVector? = null,
    selected: Boolean = false,
    accentColor: Color = PirateFlixAccent,
    unfocusedBg: Color = Color(0xFF1B1B26),
    unfocusedText: Color = Color.White,
    enabled: Boolean = true,
    fontSize: TextUnit = 15.sp,
    iconSize: Dp = 18.dp,
    iconSpacing: Dp = 8.dp,
    horizontalPadding: Dp = 18.dp,
    verticalPadding: Dp = 10.dp,
    shape: Shape = RoundedCornerShape(999.dp),
    onFocused: (() -> Unit)? = null
) {
    val interactionSource = remember { MutableInteractionSource() }
    var isFocused by remember { mutableStateOf(false) }
    val isRapid = TvFocusCoordinator.isRapidScrolling()
    val scale by animateFloatAsState(
        targetValue = if (isFocused) 1.045f else 1.0f,
        animationSpec = tween(durationMillis = if (isRapid) 0 else 75, easing = FastOutSlowInEasing),
        label = "pillFocusScale"
    )

    val targetBg = when {
        isFocused -> Color.White
        selected -> accentColor
        else -> unfocusedBg
    }
    val bg by animateColorAsState(
        targetValue = targetBg,
        animationSpec = tween(durationMillis = if (isRapid) 0 else 65, easing = FastOutSlowInEasing),
        label = "pillFocusBg"
    )
    val fg = when {
        isFocused -> Color.Black
        selected -> Color.White
        else -> unfocusedText
    }
    val borderStroke = when {
        isFocused -> BorderStroke(3.dp, Color.White)
        selected -> BorderStroke(1.5.dp, Color.White.copy(alpha = 0.45f))
        else -> BorderStroke(1.dp, Color.White.copy(alpha = 0.20f))
    }

    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(iconSpacing),
        modifier = modifier
            .zIndex(if (isFocused) 10f else 0f)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .clip(shape)
            .background(bg)
            .border(borderStroke, shape)
            .onFocusChanged {
                val f = it.isFocused || it.hasFocus
                if (f && !isFocused) onFocused?.invoke()
                isFocused = f
            }
            .onDpadLongPress(onLongClick)
            .combinedClickable(
                enabled = enabled,
                interactionSource = interactionSource,
                indication = null,
                onClick = { if (!DpadLongPressGuard.shouldIgnoreResidualClick()) onClick() },
                onLongClick = onLongClick
            )
            .padding(horizontal = horizontalPadding, vertical = verticalPadding)
    ) {
        if (icon != null) {
            Icon(
                imageVector = icon,
                contentDescription = null,
                tint = if (enabled) fg else fg.copy(alpha = 0.45f),
                modifier = Modifier.size(iconSize)
            )
        }
        Text(
            text = text,
            color = if (enabled) fg else fg.copy(alpha = 0.45f),
            fontWeight = FontWeight.Bold,
            fontSize = fontSize,
            maxLines = 1,
            softWrap = false,
            overflow = TextOverflow.Ellipsis
        )
    }
}

/**
 * Bouton d'action principal / secondaire avec GROSSE BULLE BLANCHE MOBILE au focus.
 */
@Composable
fun PirateFlixFocusButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    onLongClick: (() -> Unit)? = null,
    icon: ImageVector? = null,
    primary: Boolean = false,
    accentColor: Color = PirateFlixAccent,
    enabled: Boolean = true,
    fontSize: TextUnit = 14.sp,
    horizontalPadding: Dp = 18.dp,
    verticalPadding: Dp = 11.dp,
    onFocused: (() -> Unit)? = null
) {
    PirateFlixFocusPill(
        text = text,
        onClick = onClick,
        modifier = modifier,
        onLongClick = onLongClick,
        icon = icon,
        selected = primary,
        accentColor = accentColor,
        unfocusedBg = Color(0xFF1E1E2B),
        unfocusedText = Color.White,
        enabled = enabled,
        fontSize = fontSize,
        horizontalPadding = horizontalPadding,
        verticalPadding = verticalPadding,
        onFocused = onFocused
    )
}

/**
 * Bouton icône circulaire (J'aime, Je n'aime pas, Retour, Lecture/Pause, -10s, +10s)
 * avec bulle circulaire BLANCHE pure + icône NOIRE + zoom 1.14x au focus.
 */
@Composable
fun PirateFlixFocusIconButton(
    icon: ImageVector,
    contentDescription: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    size: Dp = 44.dp,
    iconSize: Dp = 22.dp,
    activeColor: Color? = null,
    unfocusedBg: Color = Color(0xFF1E1E2B),
    onFocused: (() -> Unit)? = null
) {
    val interactionSource = remember { MutableInteractionSource() }
    var isFocused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(
        targetValue = if (isFocused) 1.08f else 1.0f,
        animationSpec = tween(durationMillis = 115, easing = FastOutSlowInEasing),
        label = "iconFocusScale"
    )
    val bg by animateColorAsState(
        targetValue = when {
            isFocused -> Color.White
            activeColor != null -> activeColor
            else -> unfocusedBg
        },
        animationSpec = tween(durationMillis = 95, easing = FastOutSlowInEasing),
        label = "iconFocusBg"
    )
    val tint = if (isFocused) Color.Black else Color.White

    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier
            .zIndex(if (isFocused) 10f else 0f)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .size(size)
            .clip(CircleShape)
            .background(bg)
            .border(
                width = if (isFocused) 3.5.dp else 1.dp,
                color = if (isFocused) Color.White else Color.White.copy(alpha = 0.24f),
                shape = CircleShape
            )
            .onFocusChanged {
                val f = it.isFocused || it.hasFocus
                if (f && !isFocused) onFocused?.invoke()
                isFocused = f
            }
            .clickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = { if (!DpadLongPressGuard.shouldIgnoreResidualClick()) onClick() }
            )
    ) {
        Icon(
            imageVector = icon,
            contentDescription = contentDescription,
            tint = tint,
            modifier = Modifier.size(iconSize)
        )
    }
}

/**
 * Ligne cliquable (catégorie Réglages, source vidéo, piste Audio/ST, épisode, option de modale)
 * qui devient une GROSSE BULLE BLANCHE pure (texte noir) dès qu'elle reçoit le curseur !
 */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun PirateFlixFocusRow(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    onLongClick: (() -> Unit)? = null,
    selected: Boolean = false,
    shape: Shape = RoundedCornerShape(14.dp),
    unfocusedBg: Color = Color(0xFF171722),
    selectedBg: Color = AppBrandTheme.accentSelectedBg,
    contentPadding: PaddingValues = PaddingValues(horizontal = 14.dp, vertical = 12.dp),
    onFocused: (() -> Unit)? = null,
    content: @Composable RowScope.(isFocused: Boolean) -> Unit
) {
    val interactionSource = remember { MutableInteractionSource() }
    var isFocused by remember { mutableStateOf(false) }
    val scale by animateFloatAsState(
        targetValue = if (isFocused) 1.02f else 1.0f,
        animationSpec = tween(durationMillis = 115, easing = FastOutSlowInEasing),
        label = "rowFocusScale"
    )
    val bg by animateColorAsState(
        targetValue = when {
            isFocused -> Color.White
            selected -> selectedBg
            else -> unfocusedBg
        },
        animationSpec = tween(durationMillis = 95, easing = FastOutSlowInEasing),
        label = "rowFocusBg"
    )
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = modifier
            .zIndex(if (isFocused) 10f else 0f)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .clip(shape)
            .background(bg)
            .border(
                width = if (isFocused) 3.dp else if (selected) 1.5.dp else 1.dp,
                color = if (isFocused) Color.White else if (selected) PirateFlixAccent else Color.White.copy(alpha = 0.14f),
                shape = shape
            )
            .onFocusChanged {
                val f = it.isFocused || it.hasFocus
                if (f && !isFocused) onFocused?.invoke()
                isFocused = f
            }
            .onDpadLongPress(onLongClick)
            .combinedClickable(
                interactionSource = interactionSource,
                indication = null,
                onClick = { if (!DpadLongPressGuard.shouldIgnoreResidualClick()) onClick() },
                onLongClick = onLongClick
            )
            .padding(contentPadding)
    ) {
        content(isFocused)
    }
}

/**
 * Ligne de réglage avec interrupteur (Switch) entièrement navigable au curseur TV avec bulle blanche.
 */
@Composable
fun PirateFlixFocusSwitchRow(
    title: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    modifier: Modifier = Modifier,
    subtitle: String? = null
) {
    PirateFlixFocusRow(
        onClick = { onCheckedChange(!checked) },
        selected = false,
        unfocusedBg = Color(0xFF1B1B26),
        modifier = modifier.fillMaxWidth()
    ) { isFocused ->
        Column(Modifier.weight(1f)) {
            Text(
                title,
                color = if (isFocused) Color.Black else Color.White,
                fontWeight = FontWeight.SemiBold,
                fontSize = 14.sp
            )
            if (!subtitle.isNullOrBlank()) {
                Text(
                    subtitle,
                    color = if (isFocused) Color.Black.copy(alpha = 0.72f) else Color.White.copy(alpha = 0.68f),
                    fontSize = 12.sp
                )
            }
        }
        Spacer(Modifier.width(12.dp))
        Switch(
            checked = checked,
            onCheckedChange = null,
            colors = SwitchDefaults.colors(
                checkedThumbColor = Color.White,
                checkedTrackColor = PirateFlixAccent,
                uncheckedThumbColor = if (isFocused) Color.Black else Color.White,
                uncheckedTrackColor = if (isFocused) Color.Black.copy(alpha = 0.2f) else Color.White.copy(alpha = 0.25f)
            )
        )
    }
}

/**
 * Registre stable de FocusRequester par index + file de déplacement unique (1 seul Job actif à la fois)
 * pour navigation D-Pad TV 100 % déterministe dans les LazyColumn, LazyRow et LazyVerticalGrid :
 * - Annule instantanément tout scroll/focus précédent quand une nouvelle touche arrive (zéro saccade, zéro retour arrière).
 * - Transfère la bulle blanche immédiatement avant d'ajuster le scroll quand l'item est déjà monté.
 */
@Stable
class TvFocusRegistry {
    private val map = mutableMapOf<Int, FocusRequester>()
    private var activeMoveJob: Job? = null

    fun requester(index: Int): FocusRequester = map.getOrPut(index) { FocusRequester() }

    fun launchMove(scope: CoroutineScope, block: suspend CoroutineScope.() -> Unit) {
        TvFocusCoordinator.markTransition(420L)
        activeMoveJob?.cancel()
        activeMoveJob = scope.launch(block = block)
    }

    fun cancelPendingMoves() {
        activeMoveJob?.cancel()
        activeMoveJob = null
    }
}

/**
 * Fait défiler proprement une LazyListState puis donne le focus à l'item cible :
 * - Si l'item cible est déjà monté : focus IMMÉDIAT (bulle blanche 0 ms) puis léger ajustement dans la zone de confort.
 * - Si l'item cible est hors écran : scroll direct vers une position de confort (~12 % du viewport) puis focus dès la frame suivante.
 */
suspend fun focusListItemSafely(
    targetIndex: Int,
    listState: LazyListState,
    registry: TvFocusRegistry,
    scrollTargetIndex: Int = targetIndex,
    animate: Boolean = false
): Boolean {
    if (targetIndex < 0) return false
    TvFocusCoordinator.markTransition(420L)
    val info = listState.layoutInfo
    val vpStart = info.viewportStartOffset
    val vpEnd = info.viewportEndOffset
    val vpSize = (vpEnd - vpStart).coerceAtLeast(1)
    val visible = info.visibleItemsInfo.firstOrNull { it.index == scrollTargetIndex }
    val safeScroll = scrollTargetIndex.coerceAtLeast(0)
    val useAnim = animate && !TvFocusCoordinator.isRapidScrolling()

    // Si l'item cible est déjà composé dans le viewport : on donne le focus D'ABORD pour que la bulle blanche ne clignote jamais,
    // puis on ajuste UNIQUEMENT du delta minimal nécessaire (zéro téléportation d'un bord à l'autre !).
    if (visible != null) {
        val focusedNow = runCatching { registry.requester(targetIndex).requestFocus() }.isSuccess
        val itemStart = visible.offset
        val itemEnd = visible.offset + visible.size
        val margin = (vpSize * 0.08f).toInt().coerceIn(16, 84)
        if (safeScroll == 0) {
            if (listState.firstVisibleItemIndex != 0 || listState.firstVisibleItemScrollOffset != 0) {
                runCatching {
                    if (useAnim) listState.animateScrollToItem(0, 0)
                    else listState.scrollToItem(0, 0)
                }
            }
        } else if (itemEnd > vpEnd - margin) {
            val delta = (itemEnd - (vpEnd - margin)).toFloat()
            runCatching {
                if (useAnim) listState.animateScrollBy(delta)
                else listState.scrollBy(delta)
            }
        } else if (itemStart < vpStart + margin) {
            val delta = (itemStart - (vpStart + margin)).toFloat()
            runCatching {
                if (useAnim) listState.animateScrollBy(delta)
                else listState.scrollBy(delta)
            }
        }
        if (focusedNow) return true
    } else {
        val comfortOffset = if (safeScroll == 0) 0 else -(vpSize * 0.12f).toInt().coerceIn(0, 96)
        runCatching {
            if (useAnim) listState.animateScrollToItem(safeScroll, comfortOffset)
            else listState.scrollToItem(safeScroll, comfortOffset)
        }
    }

    repeat(12) { attempt ->
        if (attempt > 0) withFrameNanos {}
        val ok = runCatching { registry.requester(targetIndex).requestFocus() }.isSuccess
        if (ok) return true
    }
    return false
}

/**
 * Fait défiler proprement une LazyGridState puis donne le focus à la cellule cible
 * (gère les lignes hors écran et les dernières lignes incomplètes sans jamais perdre la bulle blanche ni saccader).
 */
suspend fun focusGridItemSafely(
    targetIndex: Int,
    gridState: LazyGridState,
    registry: TvFocusRegistry,
    animate: Boolean = false
): Boolean {
    if (targetIndex < 0) return false
    TvFocusCoordinator.markTransition(420L)
    val info = gridState.layoutInfo
    val vpStart = info.viewportStartOffset
    val vpEnd = info.viewportEndOffset
    val vpHeight = (vpEnd - vpStart).coerceAtLeast(1)
    val visible = info.visibleItemsInfo.firstOrNull { it.index == targetIndex }
    val useAnim = animate && !TvFocusCoordinator.isRapidScrolling()

    if (visible != null) {
        val focusedNow = runCatching { registry.requester(targetIndex).requestFocus() }.isSuccess
        val itemTop = visible.offset.y
        val itemBottom = visible.offset.y + visible.size.height
        val margin = (vpHeight * 0.08f).toInt().coerceIn(16, 72)
        if (targetIndex == 0) {
            if (gridState.firstVisibleItemIndex != 0 || gridState.firstVisibleItemScrollOffset != 0) {
                runCatching {
                    if (useAnim) gridState.animateScrollToItem(0, 0)
                    else gridState.scrollToItem(0, 0)
                }
            }
        } else if (itemBottom > vpEnd - margin) {
            val delta = (itemBottom - (vpEnd - margin)).toFloat()
            runCatching {
                if (useAnim) gridState.animateScrollBy(delta)
                else gridState.scrollBy(delta)
            }
        } else if (itemTop < vpStart + margin) {
            val delta = (itemTop - (vpStart + margin)).toFloat()
            runCatching {
                if (useAnim) gridState.animateScrollBy(delta)
                else gridState.scrollBy(delta)
            }
        }
        if (focusedNow) return true
    } else {
        val comfortOffset = if (targetIndex == 0) 0 else -(vpHeight * 0.12f).toInt().coerceIn(0, 96)
        runCatching {
            if (useAnim) gridState.animateScrollToItem(targetIndex, comfortOffset)
            else gridState.scrollToItem(targetIndex, comfortOffset)
        }
    }

    repeat(12) { attempt ->
        if (attempt > 0) withFrameNanos {}
        val ok = runCatching { registry.requester(targetIndex).requestFocus() }.isSuccess
        if (ok) return true
    }
    return false
}

/**
 * Navigation D-Pad verticale déterministe pour LazyColumn pleine largeur (ex. Calendrier, Épisodes).
 */
fun Modifier.tvVerticalListDpad(
    isTV: Boolean,
    index: Int,
    count: Int,
    listState: LazyListState,
    registry: TvFocusRegistry,
    scope: CoroutineScope,
    scrollIndexOffset: Int = 0,
    onUpFromFirst: (() -> Unit)? = null
): Modifier {
    if (!isTV) return this
    return this
        .focusRequester(registry.requester(index))
        .onPreviewKeyEvent { ev ->
            if (ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
            val isRepeat = ev.nativeKeyEvent.repeatCount > 0
            when (ev.key) {
                Key.DirectionDown -> {
                    if (index + 1 < count) {
                        val nextIdx = index + 1
                        registry.launchMove(scope) {
                            focusListItemSafely(
                                targetIndex = nextIdx,
                                listState = listState,
                                registry = registry,
                                scrollTargetIndex = nextIdx + scrollIndexOffset,
                                animate = !isRepeat
                            )
                        }
                    }
                    true
                }
                Key.DirectionUp -> {
                    if (index > 0) {
                        val prevIdx = index - 1
                        registry.launchMove(scope) {
                            focusListItemSafely(
                                targetIndex = prevIdx,
                                listState = listState,
                                registry = registry,
                                scrollTargetIndex = prevIdx + scrollIndexOffset,
                                animate = !isRepeat
                            )
                        }
                        true
                    } else if (onUpFromFirst != null) {
                        registry.cancelPendingMoves()
                        onUpFromFirst()
                        true
                    } else {
                        false
                    }
                }
                Key.DirectionLeft, Key.DirectionRight -> true
                else -> false
            }
        }
}

/**
 * Navigation D-Pad 2D déterministe pour LazyVerticalGrid (Ma liste, Collection complète, Recherche, Mode TV, Filmographie).
 * - Gère la descente vers une dernière ligne incomplète (atterrit sur le dernier élément au lieu de bloquer).
 * - Supporte [gridIndexOffset] lorsque la grille contient des en-têtes pleine largeur avant les cartes !
 * - Annule automatiquement tout scroll précédent via [TvFocusRegistry.launchMove] pour un défilement sans saccade.
 */
fun Modifier.tvGridDpad(
    isTV: Boolean,
    index: Int,
    count: Int,
    columns: Int,
    gridState: LazyGridState,
    registry: TvFocusRegistry,
    scope: CoroutineScope,
    gridIndexOffset: Int = 0,
    onUpFromTopRow: (() -> Unit)? = null,
    onDownFromBottomRow: (() -> Unit)? = null
): Modifier {
    if (!isTV || columns <= 0) return this
    return this
        .focusRequester(registry.requester(index))
        .onPreviewKeyEvent { ev ->
            if (ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
            val isRepeat = ev.nativeKeyEvent.repeatCount > 0
            val col = index % columns
            val row = index / columns
            val lastRow = ((count - 1).coerceAtLeast(0)) / columns
            when (ev.key) {
                Key.DirectionDown -> {
                    val target = when {
                        index + columns < count -> index + columns
                        row < lastRow -> count - 1
                        else -> -1
                    }
                    if (target >= 0) {
                        registry.launchMove(scope) {
                            focusGridItemWithOffset(target, gridIndexOffset, gridState, registry, animate = !isRepeat)
                        }
                        true
                    } else if (onDownFromBottomRow != null) {
                        registry.cancelPendingMoves()
                        onDownFromBottomRow()
                        true
                    } else {
                        true
                    }
                }
                Key.DirectionUp -> {
                    if (index - columns >= 0) {
                        val target = index - columns
                        registry.launchMove(scope) {
                            focusGridItemWithOffset(target, gridIndexOffset, gridState, registry, animate = !isRepeat)
                        }
                        true
                    } else if (onUpFromTopRow != null) {
                        registry.cancelPendingMoves()
                        onUpFromTopRow()
                        true
                    } else {
                        false
                    }
                }
                Key.DirectionRight -> {
                    if (col < columns - 1 && index + 1 < count) {
                        val target = index + 1
                        registry.launchMove(scope) {
                            focusGridItemWithOffset(target, gridIndexOffset, gridState, registry, animate = !isRepeat)
                        }
                    }
                    true
                }
                Key.DirectionLeft -> {
                    if (col > 0) {
                        val target = index - 1
                        registry.launchMove(scope) {
                            focusGridItemWithOffset(target, gridIndexOffset, gridState, registry, animate = !isRepeat)
                        }
                    }
                    true
                }
                else -> false
            }
        }
}

suspend fun focusGridItemWithOffset(
    itemIndex: Int,
    gridIndexOffset: Int,
    gridState: LazyGridState,
    registry: TvFocusRegistry,
    animate: Boolean = false
): Boolean {
    if (itemIndex < 0) return false
    val gridIndex = (itemIndex + gridIndexOffset).coerceAtLeast(0)
    TvFocusCoordinator.markTransition(420L)
    val info = gridState.layoutInfo
    val vpStart = info.viewportStartOffset
    val vpEnd = info.viewportEndOffset
    val vpHeight = (vpEnd - vpStart).coerceAtLeast(1)
    val visible = info.visibleItemsInfo.firstOrNull { it.index == gridIndex }
    val useAnim = animate && !TvFocusCoordinator.isRapidScrolling()

    if (visible != null) {
        val focusedNow = runCatching { registry.requester(itemIndex).requestFocus() }.isSuccess
        val itemTop = visible.offset.y
        val itemBottom = visible.offset.y + visible.size.height
        val margin = (vpHeight * 0.08f).toInt().coerceIn(16, 72)
        if (gridIndex == 0) {
            if (gridState.firstVisibleItemIndex != 0 || gridState.firstVisibleItemScrollOffset != 0) {
                runCatching {
                    if (useAnim) gridState.animateScrollToItem(0, 0)
                    else gridState.scrollToItem(0, 0)
                }
            }
        } else if (itemBottom > vpEnd - margin) {
            val delta = (itemBottom - (vpEnd - margin)).toFloat()
            runCatching {
                if (useAnim) gridState.animateScrollBy(delta)
                else gridState.scrollBy(delta)
            }
        } else if (itemTop < vpStart + margin) {
            val delta = (itemTop - (vpStart + margin)).toFloat()
            runCatching {
                if (useAnim) gridState.animateScrollBy(delta)
                else gridState.scrollBy(delta)
            }
        }
        if (focusedNow) return true
    } else {
        val comfortOffset = if (gridIndex == 0) 0 else -(vpHeight * 0.12f).toInt().coerceIn(0, 96)
        runCatching {
            if (useAnim) gridState.animateScrollToItem(gridIndex, comfortOffset)
            else gridState.scrollToItem(gridIndex, comfortOffset)
        }
    }

    repeat(12) { attempt ->
        if (attempt > 0) withFrameNanos {}
        val ok = runCatching { registry.requester(itemIndex).requestFocus() }.isSuccess
        if (ok) return true
    }
    return false
}

/**
 * Navigation D-Pad déterministe pour un élément de ligne horizontale (LazyRow de l'Accueil) :
 * - Bloque proprement les bords gauche/droite (ne remonte JAMAIS vers la barre supérieure).
 * - Annule tout scroll horizontal concurrent via [TvFocusRegistry.launchMove].
 * - Pilote proprement Bas/Haut entre les lignes successives sans jamais bloquer ni perdre la bulle blanche.
 */
fun Modifier.tvHorizontalRowItemDpad(
    isTV: Boolean,
    itemIndex: Int,
    itemCount: Int,
    rowListState: LazyListState,
    itemRegistry: TvFocusRegistry,
    scope: CoroutineScope,
    onRightAtEnd: ((repeatCount: Int) -> Unit)? = null,
    onDown: ((isRepeat: Boolean) -> Unit)? = null,
    onUp: ((isRepeat: Boolean) -> Unit)? = null
): Modifier {
    if (!isTV) return this
    return this
        .focusRequester(itemRegistry.requester(itemIndex))
        .onPreviewKeyEvent { ev ->
            if (ev.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
            val rep = ev.nativeKeyEvent.repeatCount
            val isRepeat = rep > 0
            when (ev.key) {
                Key.DirectionRight -> {
                    if (itemIndex + 1 < itemCount) {
                        val nextIdx = itemIndex + 1
                        itemRegistry.launchMove(scope) {
                            focusListItemSafely(
                                targetIndex = nextIdx,
                                listState = rowListState,
                                registry = itemRegistry,
                                scrollTargetIndex = nextIdx,
                                animate = !isRepeat
                            )
                        }
                    } else {
                        onRightAtEnd?.invoke(rep)
                    }
                    true
                }
                Key.DirectionLeft -> {
                    if (itemIndex > 0) {
                        val prevIdx = itemIndex - 1
                        itemRegistry.launchMove(scope) {
                            focusListItemSafely(
                                targetIndex = prevIdx,
                                listState = rowListState,
                                registry = itemRegistry,
                                scrollTargetIndex = prevIdx,
                                animate = !isRepeat
                            )
                        }
                    }
                    true
                }
                Key.DirectionDown -> {
                    if (onDown != null) {
                        itemRegistry.cancelPendingMoves()
                        onDown(isRepeat)
                        true
                    } else false
                }
                Key.DirectionUp -> {
                    if (onUp != null) {
                        itemRegistry.cancelPendingMoves()
                        onUp(isRepeat)
                        true
                    } else false
                }
                else -> false
            }
        }
}

/**
 * Zones tactiles/souris sur les extrémités gauche et droite d'une fiche (mobile / tablette uniquement, inactif sur TV) :
 * permet aux personnes malvoyantes ou sur grand écran tactile de quitter facilement la page sans devoir viser la croix.
 */
@Composable
fun BoxScope.TouchEdgeExitZones(
    isTV: Boolean,
    onClose: () -> Unit
) {
    if (isTV) return
    val leftInteraction = remember { MutableInteractionSource() }
    val rightInteraction = remember { MutableInteractionSource() }
    Box(
        modifier = Modifier
            .align(Alignment.CenterStart)
            .fillMaxHeight()
            .width(26.dp)
            .zIndex(50f)
            .clickable(interactionSource = leftInteraction, indication = null, onClick = onClose)
    )
    Box(
        modifier = Modifier
            .align(Alignment.CenterEnd)
            .fillMaxHeight()
            .width(26.dp)
            .zIndex(50f)
            .clickable(interactionSource = rightInteraction, indication = null, onClick = onClose)
    )
}
