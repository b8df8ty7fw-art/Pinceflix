package com.pinceflix.app.ui

import android.media.MediaPlayer
import android.net.Uri
import android.view.ViewGroup
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearOutSlowInEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import com.pinceflix.app.R
import com.pinceflix.app.data.IntroSoundMode
import com.pinceflix.app.store.AppState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

private val NetflixSpectrumColors = listOf(
    Color(0xFF7F1D1D),
    Color(0xFFE50914),
    Color(0xFFFF4D00),
    Color(0xFFFACC15),
    Color(0xFFFFFFFF),
    Color(0xFF22D3EE),
    Color(0xFF2563EB),
    Color(0xFF7C3AED),
    Color(0xFFEC4899),
    Color(0xFFE50914),
    Color(0xFFFB923C),
    Color(0xFFA855F7),
    Color(0xFFE50914),
    Color(0xFF991B1B)
)

@Composable
fun IntroScreen(appState: AppState, onFinish: () -> Unit) {
    if (appState.appTheme != "pinceflix") {
        PirateFlixVideoIntroScreen(appState = appState, onFinish = onFinish)
        return
    }
    PinceflixClassicIntroScreen(appState = appState, onFinish = onFinish)
}

@Composable
private fun PirateFlixVideoIntroScreen(appState: AppState, onFinish: () -> Unit) {
    val context = LocalContext.current
    var finished by remember { mutableStateOf(false) }
    val finishNow = {
        if (!finished) {
            finished = true
            onFinish()
        }
    }
    val voiceIndex = remember { appState.pickNextPirateIntroRawIndex() }
    val rawResId = remember(voiceIndex) {
        when (voiceIndex) {
            1 -> R.raw.intro_pirate_1
            2 -> R.raw.intro_pirate_2
            else -> R.raw.intro_pirate_3
        }
    }
    val exoPlayer = remember(rawResId) {
        ExoPlayer.Builder(context.applicationContext).build().apply {
            val uri = Uri.parse("android.resource://${context.packageName}/$rawResId")
            setMediaItem(MediaItem.fromUri(uri))
            volume = if (appState.introSoundMode == IntroSoundMode.MUTE) 0f else 1f
            repeatMode = Player.REPEAT_MODE_OFF
            playWhenReady = true
            prepare()
        }
    }
    DisposableEffect(exoPlayer) {
        val listener = object : Player.Listener {
            override fun onPlaybackStateChanged(playbackState: Int) {
                if (playbackState == Player.STATE_ENDED) finishNow()
            }
            override fun onPlayerError(error: androidx.media3.common.PlaybackException) {
                finishNow()
            }
        }
        exoPlayer.addListener(listener)
        onDispose {
            exoPlayer.removeListener(listener)
            runCatching { exoPlayer.stop() }
            runCatching { exoPlayer.release() }
        }
    }
    LaunchedEffect(Unit) {
        delay(11_800L)
        finishNow()
    }
    val skipInteraction = remember { MutableInteractionSource() }
    val tvFocusReq = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        if (appState.isTV) {
            delay(40L)
            runCatching { tvFocusReq.requestFocus() }
        }
    }
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
            .focusRequester(tvFocusReq)
            .focusable()
            .onPreviewKeyEvent { ev ->
                if (ev.type == KeyEventType.KeyDown && (ev.key == Key.DirectionCenter || ev.key == Key.Enter)) {
                    finishNow()
                    true
                } else false
            }
            .then(if (!appState.isTV) Modifier.clickable(interactionSource = skipInteraction, indication = null) { finishNow() } else Modifier),
        contentAlignment = Alignment.Center
    ) {
        AndroidView(
            factory = { ctx ->
                PlayerView(ctx).apply {
                    player = exoPlayer
                    useController = false
                    resizeMode = AspectRatioFrameLayout.RESIZE_MODE_FIT
                    setShutterBackgroundColor(android.graphics.Color.BLACK)
                    layoutParams = ViewGroup.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.MATCH_PARENT
                    )
                }
            },
            modifier = Modifier.fillMaxSize()
        )
    }
}

@Composable
private fun PinceflixClassicIntroScreen(appState: AppState, onFinish: () -> Unit) {
    val context = LocalContext.current
    var phase by remember { mutableIntStateOf(0) }
    var finished by remember { mutableStateOf(false) }

    val finishNow = {
        if (!finished) {
            finished = true
            onFinish()
        }
    }

    // Audio préparé STRICTEMENT sur Dispatchers.IO pour ne jamais bloquer la 1re frame de l'animation !
    val mediaPlayerRef = remember { mutableStateOf<MediaPlayer?>(null) }
    DisposableEffect(Unit) {
        onDispose {
            val mp = mediaPlayerRef.value
            mediaPlayerRef.value = null
            if (mp != null) {
                try { mp.stop() } catch (_: Exception) {}
                try { mp.release() } catch (_: Exception) {}
            }
        }
    }
    LaunchedEffect(Unit) {
        if (appState.introSoundMode == IntroSoundMode.CUSTOM) {
            launch(Dispatchers.IO) {
                val created = runCatching {
                    MediaPlayer.create(context.applicationContext, R.raw.intro_audio)?.apply {
                        setVolume(1.0f, 1.0f)
                    }
                }.getOrNull()
                if (created != null) {
                    withContext(Dispatchers.Main) {
                        if (!finished) {
                            mediaPlayerRef.value = created
                            runCatching { created.start() }
                        } else {
                            runCatching { created.release() }
                        }
                    }
                }
            }
        }
    }

    // Séquence Netflix 60 ips : 1=Apparition logo -> 2=Resserrement + Pince P + Spectre -> 3=Grand Zoom couleurs -> 4=Fondu noir pur
    LaunchedEffect(Unit) {
        delay(40)
        phase = 1
        delay(1080)
        phase = 2
        delay(400)
        phase = 3
        delay(560)
        phase = 4
        delay(360)
        finishNow()
    }

    val netflixZoomEase = remember { CubicBezierEasing(0.32f, 0.0f, 0.14f, 1.0f) }

    val bannerAlpha by animateFloatAsState(
        targetValue = when (phase) { 1 -> 1f; else -> 0f },
        animationSpec = tween(durationMillis = if (phase == 1) 460 else 360, easing = FastOutSlowInEasing),
        label = "bannerAlpha"
    )
    val bannerScaleX by animateFloatAsState(
        targetValue = when (phase) { 0 -> 0.86f; 1 -> 1.0f; else -> 0.14f },
        animationSpec = tween(durationMillis = if (phase == 1) 480 else 400, easing = FastOutSlowInEasing),
        label = "bannerScaleX"
    )
    val bannerScaleY by animateFloatAsState(
        targetValue = when (phase) { 0 -> 0.86f; 1 -> 1.0f; else -> 1.04f },
        animationSpec = tween(durationMillis = if (phase == 1) 480 else 400, easing = FastOutSlowInEasing),
        label = "bannerScaleY"
    )
    val clawAlpha by animateFloatAsState(
        targetValue = when (phase) { 2 -> 1f; else -> 0f },
        animationSpec = tween(durationMillis = if (phase == 2) 340 else 580, easing = FastOutSlowInEasing),
        label = "clawAlpha"
    )
    val clawScale by animateFloatAsState(
        targetValue = when (phase) { 0, 1 -> 0.78f; 2 -> 1.08f; else -> 6.4f },
        animationSpec = tween(durationMillis = if (phase >= 3) 840 else 380, easing = netflixZoomEase),
        label = "clawScale"
    )
    val ribbonAlpha by animateFloatAsState(
        targetValue = when (phase) { 2 -> 0.82f; 3 -> 0.94f; else -> 0f },
        animationSpec = tween(durationMillis = if (phase == 4) 360 else 420, easing = LinearOutSlowInEasing),
        label = "ribbonAlpha"
    )
    val ribbonSpread by animateFloatAsState(
        targetValue = when (phase) { 0, 1 -> 0.18f; 2 -> 1.35f; else -> 4.9f },
        animationSpec = tween(durationMillis = if (phase >= 3) 860 else 400, easing = netflixZoomEase),
        label = "ribbonSpread"
    )

    val classicSkipInteraction = remember { MutableInteractionSource() }
    val classicTvFocusReq = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        if (appState.isTV) {
            delay(40L)
            runCatching { classicTvFocusReq.requestFocus() }
        }
    }
    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(Color.Black)
            .focusRequester(classicTvFocusReq)
            .focusable()
            .onPreviewKeyEvent { ev ->
                if (ev.type == KeyEventType.KeyDown && (ev.key == Key.DirectionCenter || ev.key == Key.Enter)) {
                    finishNow()
                    true
                } else false
            }
            .then(if (!appState.isTV) Modifier.clickable(interactionSource = classicSkipInteraction, indication = null) { finishNow() } else Modifier),
        contentAlignment = Alignment.Center
    ) {
        // Spectre lumineux multicolore façon Netflix rendu sur un seul calque GPU (60 ips fluide en 4K)
        Row(
            horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 11.dp else 7.dp),
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier
                .fillMaxHeight()
                .graphicsLayer {
                    scaleX = ribbonSpread
                    scaleY = 1.08f
                    alpha = ribbonAlpha
                    compositingStrategy = CompositingStrategy.Offscreen
                }
        ) {
            NetflixSpectrumColors.forEach { beamColor ->
                Box(
                    modifier = Modifier
                        .width(if (appState.isTV) 13.dp else 9.dp)
                        .fillMaxHeight()
                        .background(
                            Brush.verticalGradient(
                                0.0f to Color.Transparent,
                                0.22f to beamColor.copy(alpha = 0.72f),
                                0.50f to beamColor,
                                0.78f to beamColor.copy(alpha = 0.72f),
                                1.0f to Color.Transparent
                            )
                        )
                )
            }
        }

        // Phase 1 & 2 : Logo PINCEFLIX fondu sans aucune bordure rectangulaire sur fond noir pur #000000
        Image(
            painter = painterResource(id = R.drawable.pinceflix_banner),
            contentDescription = "Pinceflix",
            contentScale = ContentScale.Fit,
            modifier = Modifier
                .fillMaxWidth(if (appState.isTV) 0.58f else 0.86f)
                .graphicsLayer {
                    scaleX = bannerScaleX
                    scaleY = bannerScaleY
                    alpha = bannerAlpha
                }
                .drawWithContent {
                    drawContent()
                    // Vignette radiale + fondu des 4 bords vers noir pur #000000 : 0 rectangle visible sur tout écran LCD/VA/OLED !
                    drawRect(
                        brush = Brush.radialGradient(
                            0.0f to Color.Transparent,
                            0.62f to Color.Transparent,
                            0.90f to Color.Black.copy(alpha = 0.88f),
                            1.0f to Color.Black,
                            center = Offset(size.width / 2f, size.height / 2f),
                            radius = maxOf(size.width, size.height) * 0.56f
                        )
                    )
                    drawRect(
                        brush = Brush.horizontalGradient(
                            0.0f to Color.Black,
                            0.10f to Color.Transparent,
                            0.90f to Color.Transparent,
                            1.0f to Color.Black
                        )
                    )
                    drawRect(
                        brush = Brush.verticalGradient(
                            0.0f to Color.Black,
                            0.14f to Color.Transparent,
                            0.86f to Color.Transparent,
                            1.0f to Color.Black
                        )
                    )
                }
        )

        // Phase 2 & 3 : Pince P avec grand zoom fluide GPU
        Image(
            painter = painterResource(id = R.drawable.pince_claw),
            contentDescription = null,
            contentScale = ContentScale.Fit,
            modifier = Modifier
                .height(if (appState.isTV) 210.dp else 130.dp)
                .graphicsLayer {
                    scaleX = clawScale
                    scaleY = clawScale
                    alpha = clawAlpha
                }
        )
    }
}
