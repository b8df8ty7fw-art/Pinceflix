package com.pirateflix.app.ui

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.util.Base64
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CameraAlt
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Email
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.Language
import androidx.compose.material.icons.filled.PhotoLibrary
import androidx.compose.material.icons.filled.QrCode2
import androidx.compose.material.icons.filled.Tune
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
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import coil.compose.AsyncImage
import com.pirateflix.app.data.AddonProfile
import com.pirateflix.app.data.QRCodeHelper
import com.pirateflix.app.store.AppState
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import java.io.ByteArrayOutputStream

fun parseHexColor(hex: String): Color = try {
    Color(android.graphics.Color.parseColor(hex))
} catch (_: Exception) {
    Color(0xFFB91C1C)
}

object ProfilePhotoUtils {
    fun encodeUriToSquareBase64(context: Context, uri: Uri, maxDim: Int = 256): String? {
        return try {
            val rawBytes = context.contentResolver.openInputStream(uri)?.use { it.readBytes() } ?: return null
            val opts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, opts)
            var sample = 1
            while (opts.outWidth / sample > maxDim * 2 && opts.outHeight / sample > maxDim * 2) {
                sample *= 2
            }
            val decOpts = BitmapFactory.Options().apply { inSampleSize = sample }
            val bmp = BitmapFactory.decodeByteArray(rawBytes, 0, rawBytes.size, decOpts) ?: return null
            val side = minOf(bmp.width, bmp.height).coerceAtLeast(1)
            val x = (bmp.width - side) / 2
            val y = (bmp.height - side) / 2
            val cropped = Bitmap.createBitmap(bmp, x, y, side, side)
            val scaled = if (side > maxDim) Bitmap.createScaledBitmap(cropped, maxDim, maxDim, true) else cropped
            val baos = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, 82, baos)
            Base64.encodeToString(baos.toByteArray(), Base64.NO_WRAP)
        } catch (_: Exception) {
            null
        }
    }

    fun encodeBitmapToSquareBase64(bmp: Bitmap, maxDim: Int = 256): String? {
        return try {
            val side = minOf(bmp.width, bmp.height).coerceAtLeast(1)
            val x = (bmp.width - side) / 2
            val y = (bmp.height - side) / 2
            val cropped = Bitmap.createBitmap(bmp, x, y, side, side)
            val scaled = if (side > maxDim) Bitmap.createScaledBitmap(cropped, maxDim, maxDim, true) else cropped
            val baos = ByteArrayOutputStream()
            scaled.compress(Bitmap.CompressFormat.JPEG, 82, baos)
            Base64.encodeToString(baos.toByteArray(), Base64.NO_WRAP)
        } catch (_: Exception) {
            null
        }
    }

    fun decodeBase64Bitmap(raw: String?): Bitmap? {
        val clean = raw?.trim()?.takeIf { it.isNotEmpty() } ?: return null
        return try {
            val pure = if (clean.startsWith("data:") && clean.contains(",")) clean.substringAfter(",") else clean
            val bytes = Base64.decode(pure, Base64.DEFAULT)
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
        } catch (_: Exception) {
            null
        }
    }
}

@Composable
fun ProfileAvatarContent(
    profile: AddonProfile?,
    letterFontSize: TextUnit,
    modifier: Modifier = Modifier
) {
    val bmp = remember(profile?.avatarImageBase64) {
        ProfilePhotoUtils.decodeBase64Bitmap(profile?.avatarImageBase64)
    }
    Box(
        modifier = modifier.background(parseHexColor(profile?.colorHex ?: "#B91C1C")),
        contentAlignment = Alignment.Center
    ) {
        when {
            bmp != null -> {
                Image(
                    bitmap = bmp.asImageBitmap(),
                    contentDescription = profile?.name ?: "Profil",
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize()
                )
            }
            !profile?.avatarImageUrl.isNullOrBlank() -> {
                AsyncImage(
                    model = profile?.avatarImageUrl,
                    contentDescription = profile?.name ?: "Profil",
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.fillMaxSize()
                )
            }
            else -> {
                Text(
                    text = (profile?.name ?: "P").take(1).uppercase(),
                    color = Color.White,
                    fontSize = letterFontSize,
                    fontWeight = FontWeight.Black
                )
            }
        }
    }
}

@Composable
fun ProfilePickerScreen(appState: AppState) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var showAddForm by remember { mutableStateOf(false) }
    var showNuvioEmailForm by remember { mutableStateOf(false) }
    var nuvioEmailIn by remember { mutableStateOf("") }
    var nuvioPassIn by remember { mutableStateOf("") }
    var isManaging by remember { mutableStateOf(false) }
    var editingProfileId by remember { mutableStateOf<String?>(null) }
    var draftName by remember { mutableStateOf("") }
    var draftTmdbKey by remember { mutableStateOf("") }
    var draftColor by remember { mutableStateOf("#1D4ED8") }
    var draftAvatarB64 by remember { mutableStateOf<String?>(null) }
    var draftAvatarUrl by remember { mutableStateOf("") }
    var draftSelectedSourceIds by remember { mutableStateOf<Set<String>>(emptySet()) }
    var draftKidsMode by remember { mutableStateOf(false) }
    var showAdvancedOptions by remember { mutableStateOf(false) }
    var photoStatusMsg by remember { mutableStateOf("") }
    val scroll = rememberScrollState()
    val rowListState = rememberLazyListState()
    val palette = listOf("#B91C1C", "#1D4ED8", "#15803D", "#B45309", "#7E22CE", "#334155")
    val editingProfile = appState.profiles.firstOrNull { it.id == editingProfileId }
    val catalogSources = remember(appState.profiles) { appState.availableCatalogSources() }
    val profileFocusRequesters = remember(appState.profiles.map { it.id }) {
        appState.profiles.map { FocusRequester() }
    }

    fun openCreateProfileForm() {
        editingProfileId = null
        draftName = ""
        draftTmdbKey = ""
        draftColor = palette[appState.profiles.size % palette.size]
        draftAvatarB64 = null
        draftAvatarUrl = ""
        draftKidsMode = false
        showAdvancedOptions = false
        photoStatusMsg = ""
        val defaultSrc = catalogSources.firstOrNull { !it.isTvSource } ?: catalogSources.firstOrNull()
        draftSelectedSourceIds = if (defaultSrc != null) setOf(defaultSrc.id) else emptySet()
        showNuvioEmailForm = false
        appState.cancelNuvioQR()
        showAddForm = true
    }

    fun openEditProfileForm(profile: AddonProfile) {
        editingProfileId = profile.id
        draftName = profile.name
        draftTmdbKey = profile.tmdbApiKey ?: ""
        draftColor = profile.colorHex
        draftAvatarB64 = profile.avatarImageBase64
        draftAvatarUrl = profile.avatarImageUrl ?: ""
        draftKidsMode = appState.isProfileKidsMode(profile)
        showAdvancedOptions = false
        photoStatusMsg = ""
        val profUrls = (listOf(profile.manifestURL) + profile.extraManifestURLs).map { it.trim().lowercase() }.toSet()
        val matched = catalogSources.filter { src ->
            if (appState.isProfileTvMode(profile)) src.isTvSource
            else (!src.isTvSource && profUrls.contains(src.manifestUrl.trim().lowercase()))
        }.map { it.id }.toSet()
        draftSelectedSourceIds = matched.ifEmpty {
            val fb = catalogSources.firstOrNull { it.isTvSource == appState.isProfileTvMode(profile) }
            if (fb != null) setOf(fb.id) else emptySet()
        }
        showAddForm = true
    }

    // Focus automatique DIRECTEMENT sur le dernier profil sélectionné (profil #1, #2, #3, #4...) dès l'ouverture !
    LaunchedEffect(appState.profiles.map { it.id }, appState.activeProfileId, showAddForm, showNuvioEmailForm, isManaging) {
        if (!showAddForm && !showNuvioEmailForm && appState.profiles.isNotEmpty() && profileFocusRequesters.size == appState.profiles.size) {
            val targetIdx = appState.profiles.indexOfFirst { it.id == appState.activeProfileId }.takeIf { it >= 0 } ?: 0
            rowListState.scrollToItem(targetIdx)
            delay(50)
            runCatching { profileFocusRequesters[targetIdx].requestFocus() }
        }
    }

    val photoPickerLauncher = rememberLauncherForActivityResult(ActivityResultContracts.GetContent()) { uri ->
        if (uri != null) {
            val b64 = ProfilePhotoUtils.encodeUriToSquareBase64(context, uri)
            if (b64 != null) {
                draftAvatarB64 = b64
                draftAvatarUrl = ""
                photoStatusMsg = "Photo sélectionnée depuis la photothèque !"
            } else {
                photoStatusMsg = "Impossible de lire cette image."
            }
        }
    }
    val cameraLauncher = rememberLauncherForActivityResult(ActivityResultContracts.TakePicturePreview()) { bmp ->
        if (bmp != null) {
            val b64 = ProfilePhotoUtils.encodeBitmapToSquareBase64(bmp)
            if (b64 != null) {
                draftAvatarB64 = b64
                draftAvatarUrl = ""
                photoStatusMsg = "Photo prise avec l'appareil photo !"
            } else {
                photoStatusMsg = "Impossible d'enregistrer la photo."
            }
        }
    }

    Column(
        modifier = Modifier
            .fillMaxSize()
            .background(AppBrandTheme.bg)
            .verticalScroll(scroll)
            .padding(horizontal = if (appState.isTV) 56.dp else 20.dp, vertical = 32.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        if (AppBrandTheme.isPirateFlix) {
            Image(
                painter = androidx.compose.ui.res.painterResource(id = com.pirateflix.app.R.drawable.pirateflix_banner),
                contentDescription = "PirateFlix",
                contentScale = ContentScale.Fit,
                modifier = Modifier
                    .height(if (appState.isTV) 104.dp else 78.dp)
                    .clip(RoundedCornerShape(14.dp))
            )
        } else {
            Text(
                AppBrandTheme.brandUpper,
                color = PirateFlixAccent,
                fontFamily = AppBrandTheme.brandFontFamily,
                fontSize = if (appState.isTV) 38.sp else 28.sp,
                fontWeight = FontWeight.Black,
                letterSpacing = 3.sp
            )
        }
        Spacer(Modifier.height(12.dp))
        Text(
            if (isManaging) "Gérer les profils" else "Qui est-ce ?",
            color = Color.White,
            fontSize = if (appState.isTV) 30.sp else 24.sp,
            fontWeight = FontWeight.Bold,
            maxLines = 1
        )
        Spacer(Modifier.height(28.dp))

        if (appState.profiles.isNotEmpty()) {
            LazyRow(
                state = rowListState,
                horizontalArrangement = Arrangement.spacedBy(if (appState.isTV) 28.dp else 16.dp),
                contentPadding = PaddingValues(horizontal = 12.dp)
            ) {
                itemsIndexed(appState.profiles, key = { _, p -> p.id }) { idx, profile ->
                    val interactionSource = remember { MutableInteractionSource() }
                    var focused by remember { mutableStateOf(false) }
                    val isLastActive = profile.id == appState.activeProfileId
                    val scale by animateFloatAsState(
                        targetValue = if (focused) 1.08f else 1.0f,
                        animationSpec = tween(durationMillis = 85),
                        label = "profileCardFocus"
                    )
                    val boxSize = if (appState.isTV) 168.dp else 112.dp
                    val req = profileFocusRequesters.getOrNull(idx)
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        modifier = Modifier
                            .then(if (req != null) Modifier.focusRequester(req) else Modifier)
                            .zIndex(if (focused) 10f else 0f)
                            .scale(scale)
                            .onFocusChanged { focused = it.isFocused || it.hasFocus }
                            .clickable(interactionSource = interactionSource, indication = null) {
                                if (isManaging) {
                                    openEditProfileForm(profile)
                                } else {
                                    appState.selectProfile(profile)
                                }
                            }
                            .padding(6.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(boxSize)
                                .then(if (focused) Modifier.shadow(18.dp, RoundedCornerShape(18.dp), ambientColor = Color.White, spotColor = Color.White) else Modifier)
                                .clip(RoundedCornerShape(18.dp))
                                .border(
                                    width = if (focused) 5.dp else if (isLastActive) 3.dp else 2.dp,
                                    color = if (focused) Color.White else if (isLastActive) PirateFlixAccent else Color.White.copy(alpha = 0.22f),
                                    shape = RoundedCornerShape(18.dp)
                                ),
                            contentAlignment = Alignment.Center
                        ) {
                            ProfileAvatarContent(
                                profile = profile,
                                letterFontSize = if (appState.isTV) 62.sp else 44.sp,
                                modifier = Modifier.fillMaxSize()
                            )
                            if (isManaging) {
                                Box(
                                    modifier = Modifier
                                        .fillMaxSize()
                                        .background(Color.Black.copy(alpha = 0.45f)),
                                    contentAlignment = Alignment.Center
                                ) {
                                    Icon(Icons.Default.Edit, contentDescription = "Modifier", tint = Color.White, modifier = Modifier.size(38.dp))
                                }
                            }
                            if (appState.isProfileTvMode(profile)) {
                                Box(
                                    modifier = Modifier
                                        .align(Alignment.TopEnd)
                                        .padding(8.dp)
                                        .clip(RoundedCornerShape(6.dp))
                                        .background(PirateFlixAccent)
                                        .padding(horizontal = 7.dp, vertical = 2.dp)
                                ) {
                                    Text("TV", color = Color.White, fontSize = 11.sp, fontWeight = FontWeight.Black)
                                }
                            } else if (appState.isProfileKidsMode(profile)) {
                                Box(
                                    modifier = Modifier
                                        .align(Alignment.TopEnd)
                                        .padding(8.dp)
                                        .clip(RoundedCornerShape(6.dp))
                                        .background(Color(0xFF16A34A))
                                        .padding(horizontal = 7.dp, vertical = 2.dp)
                                ) {
                                    Text("ENFANT", color = Color.White, fontSize = 10.sp, fontWeight = FontWeight.Black)
                                }
                            }
                        }
                        Spacer(Modifier.height(10.dp))
                        Text(
                            text = profile.name,
                            color = if (focused) Color.Black else Color.White.copy(alpha = 0.88f),
                            fontSize = if (appState.isTV) 20.sp else 15.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier
                                .clip(RoundedCornerShape(999.dp))
                                .background(if (focused) Color.White else Color.Transparent)
                                .padding(horizontal = 14.dp, vertical = 4.dp)
                        )
                    }
                }

                // Tuile « + Ajouter un profil » toujours accessible à droite des profils
                item(key = "__add_profile_tile__") {
                    val addInteraction = remember { MutableInteractionSource() }
                    var addFocused by remember { mutableStateOf(false) }
                    val addScale by animateFloatAsState(
                        targetValue = if (addFocused) 1.08f else 1.0f,
                        animationSpec = tween(durationMillis = 85),
                        label = "addProfileFocus"
                    )
                    val boxSize = if (appState.isTV) 168.dp else 112.dp
                    Column(
                        horizontalAlignment = Alignment.CenterHorizontally,
                        modifier = Modifier
                            .zIndex(if (addFocused) 10f else 0f)
                            .scale(addScale)
                            .onFocusChanged { addFocused = it.isFocused || it.hasFocus }
                            .clickable(interactionSource = addInteraction, indication = null) {
                                openCreateProfileForm()
                            }
                            .padding(6.dp)
                    ) {
                        Box(
                            modifier = Modifier
                                .size(boxSize)
                                .clip(RoundedCornerShape(18.dp))
                                .background(if (addFocused) Color.White.copy(alpha = 0.16f) else Color(0xFF161622))
                                .border(
                                    width = if (addFocused) 5.dp else 2.dp,
                                    color = if (addFocused) Color.White else Color.White.copy(alpha = 0.30f),
                                    shape = RoundedCornerShape(18.dp)
                                ),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                Icons.Default.Add,
                                contentDescription = "Ajouter un profil",
                                tint = Color.White,
                                modifier = Modifier.size(if (appState.isTV) 62.dp else 44.dp)
                            )
                        }
                        Spacer(Modifier.height(10.dp))
                        Text(
                            text = "Ajouter",
                            color = if (addFocused) Color.Black else Color.White.copy(alpha = 0.85f),
                            fontSize = if (appState.isTV) 20.sp else 15.sp,
                            fontWeight = FontWeight.Bold,
                            modifier = Modifier
                                .clip(RoundedCornerShape(999.dp))
                                .background(if (addFocused) Color.White else Color.Transparent)
                                .padding(horizontal = 14.dp, vertical = 4.dp)
                        )
                    }
                }
            }
            Spacer(Modifier.height(28.dp))
        } else {
            Text(
                if (appState.isTV)
                    "Connectez votre compte Nuvio par QR Code (recommandé sur TV) ou par e-mail pour retrouver automatiquement tous vos profils, réglages et votre historique."
                else
                    "Connectez votre compte Nuvio par QR Code (recommandé) ou par e-mail et mot de passe pour retrouver automatiquement tous vos profils, réglages et votre historique.",
                color = Color.White.copy(alpha = 0.72f),
                textAlign = TextAlign.Center,
                modifier = Modifier.widthIn(max = 560.dp)
            )
            Spacer(Modifier.height(20.dp))
        }

        // QR Code Nuvio en priorité dès l'écran « Qui est-ce ? » (avec lien direct sur mobile/tablette + bascule e-mail)
        val qr = appState.nuvioQR
        if (qr != null) {
            val bmp = remember(qr.qrURL) { QRCodeHelper.generate(qr.qrURL, 380) }
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                modifier = Modifier
                    .widthIn(max = 520.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(18.dp))
                    .background(Color(0xFF14141C))
                    .border(1.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(18.dp))
                    .padding(20.dp)
            ) {
                if (bmp != null) {
                    Image(
                        bitmap = bmp.asImageBitmap(),
                        contentDescription = "QR code Nuvio ${qr.userCode}",
                        modifier = Modifier
                            .size(190.dp)
                            .clip(RoundedCornerShape(12.dp))
                            .background(Color.White)
                            .padding(8.dp)
                    )
                    Spacer(Modifier.height(10.dp))
                }
                Text(
                    qr.userCode,
                    color = Color.White,
                    fontSize = 28.sp,
                    fontWeight = FontWeight.Black,
                    fontFamily = FontFamily.Monospace,
                    letterSpacing = 4.sp
                )
                Spacer(Modifier.height(6.dp))
                Text(
                    if (appState.isTV)
                        "Scannez avec votre téléphone ou ouvrez ${qr.verificationURI}"
                    else
                        "Scannez ce QR code ou ouvrez le lien directement sur cet appareil :",
                    color = Color.White.copy(alpha = 0.75f),
                    fontSize = 13.sp,
                    textAlign = TextAlign.Center
                )
                if (!appState.isTV) {
                    Spacer(Modifier.height(10.dp))
                    PirateFlixFocusButton(
                        text = "Ouvrir nuvio.tv/link sur cet appareil",
                        icon = Icons.Default.Language,
                        primary = true,
                        onClick = {
                            runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(qr.qrURL))) }
                        }
                    )
                }
                Spacer(Modifier.height(10.dp))
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    PirateFlixFocusButton(text = "Nouveau QR", onClick = { appState.startNuvioQRLogin() })
                    PirateFlixFocusButton(
                        text = "Par e-mail",
                        icon = Icons.Default.Email,
                        onClick = {
                            appState.cancelNuvioQR()
                            showNuvioEmailForm = true
                        }
                    )
                    PirateFlixFocusButton(text = "Annuler", onClick = { appState.cancelNuvioQR() })
                }
            }
            Spacer(Modifier.height(16.dp))
        }

        // Option directe par e-mail & mot de passe (idéal sur smartphone & tablette Android)
        if (showNuvioEmailForm && appState.nuvioEmail == null) {
            Column(
                modifier = Modifier
                    .widthIn(max = 520.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(18.dp))
                    .background(Color(0xFF14141C))
                    .border(1.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(18.dp))
                    .padding(18.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Text("Connexion Nuvio par e-mail et mot de passe", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 15.sp)
                PirateFlixTvTextField(
                    value = nuvioEmailIn,
                    onValueChange = { nuvioEmailIn = it },
                    label = "Adresse e-mail Nuvio",
                    isTV = appState.isTV,
                    modifier = Modifier.fillMaxWidth()
                )
                PirateFlixTvTextField(
                    value = nuvioPassIn,
                    onValueChange = { nuvioPassIn = it },
                    label = "Mot de passe Nuvio",
                    isTV = appState.isTV,
                    isPassword = true,
                    modifier = Modifier.fillMaxWidth()
                )
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    PirateFlixFocusButton(
                        text = if (appState.isSyncingNuvio) "Connexion..." else "Se connecter",
                        icon = Icons.Default.Email,
                        primary = true,
                        onClick = {
                            if (nuvioEmailIn.isNotBlank() && nuvioPassIn.isNotBlank()) {
                                val e = nuvioEmailIn
                                val p = nuvioPassIn
                                nuvioPassIn = ""
                                appState.signInNuvio(e, p)
                            }
                        }
                    )
                    PirateFlixFocusButton(
                        text = "QR Code",
                        icon = Icons.Default.QrCode2,
                        onClick = {
                            showNuvioEmailForm = false
                            appState.startNuvioQRLogin()
                        }
                    )
                    PirateFlixFocusButton(text = "Fermer", onClick = { showNuvioEmailForm = false })
                }
            }
            Spacer(Modifier.height(16.dp))
        }

        if (appState.nuvioStatus.isNotBlank()) {
            Text(
                appState.nuvioStatus,
                color = Color(0xFFFBBF24),
                fontSize = 13.sp,
                textAlign = TextAlign.Center
            )
            Spacer(Modifier.height(12.dp))
        }

        // Formulaire complet de création / édition de profil (avec choix des catalogues, Mode Enfant, photo et couleur)
        if (showAddForm) {
            val previewObj = AddonProfile(
                id = editingProfile?.id ?: "draft",
                name = draftName.ifBlank { "P" },
                manifestURL = "",
                colorHex = draftColor,
                avatarImageBase64 = draftAvatarB64,
                avatarImageUrl = draftAvatarUrl.trim().takeIf { it.isNotEmpty() }
            )
            val chosenSources = catalogSources.filter { draftSelectedSourceIds.contains(it.id) }
            val hasStreamingSelected = chosenSources.any { !it.isTvSource }
            val hasTvOnlySelected = chosenSources.isNotEmpty() && chosenSources.all { it.isTvSource }
            val canSave = chosenSources.isNotEmpty() || (editingProfile?.manifestURL?.isNotBlank() == true)

            Column(
                modifier = Modifier
                    .widthIn(max = 600.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(18.dp))
                    .background(Color(0xFF15151E))
                    .border(1.dp, Color.White.copy(alpha = 0.14f), RoundedCornerShape(18.dp))
                    .padding(18.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                    ProfileAvatarContent(
                        profile = previewObj,
                        letterFontSize = 32.sp,
                        modifier = Modifier
                            .size(76.dp)
                            .clip(RoundedCornerShape(16.dp))
                    )
                    Column(Modifier.weight(1f)) {
                        Text(
                            if (editingProfile != null) "Modifier « ${editingProfile.name} »" else "Créer un nouveau profil",
                            color = Color.White,
                            fontWeight = FontWeight.Black,
                            fontSize = 18.sp
                        )
                        Text(
                            "Nom, photo, couleur et modes d'affichage.",
                            color = Color.White.copy(alpha = 0.70f),
                            fontSize = 12.sp
                        )
                    }
                }

                // Section 1 : Identité & Photo
                Column(
                    modifier = Modifier
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(14.dp))
                        .background(Color.White.copy(alpha = 0.04f))
                        .border(1.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(14.dp))
                        .padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Text(
                        "IDENTITÉ & PHOTO",
                        color = AppBrandTheme.accentBright,
                        fontWeight = FontWeight.ExtraBold,
                        fontSize = 11.sp,
                        letterSpacing = 1.sp
                    )
                    PirateFlixTvTextField(
                        value = draftName,
                        onValueChange = { draftName = it },
                        label = "Nom du profil",
                        isTV = appState.isTV,
                        modifier = Modifier.fillMaxWidth()
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                        PirateFlixFocusButton(
                            text = "Photothèque",
                            icon = Icons.Default.PhotoLibrary,
                            onClick = {
                                runCatching { photoPickerLauncher.launch("image/*") }
                                    .onFailure { photoStatusMsg = "Aucune galerie sur cet appareil TV — ouvrez Options avancées pour coller une URL." }
                            },
                            modifier = Modifier.weight(1f)
                        )
                        if (!appState.isTV) {
                            PirateFlixFocusButton(
                                text = "Appareil photo",
                                icon = Icons.Default.CameraAlt,
                                onClick = {
                                    runCatching { cameraLauncher.launch(null) }
                                        .onFailure { photoStatusMsg = "Appareil photo indisponible sur cet appareil." }
                                },
                                modifier = Modifier.weight(1f)
                            )
                        }
                    }
                    if (!draftAvatarB64.isNullOrBlank() || draftAvatarUrl.isNotBlank()) {
                        PirateFlixFocusButton(
                            text = "Retirer la photo",
                            icon = Icons.Default.Delete,
                            onClick = {
                                draftAvatarB64 = null
                                draftAvatarUrl = ""
                                photoStatusMsg = "Photo retirée."
                            }
                        )
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
                        Text("Couleur :", color = Color.White.copy(alpha = 0.78f), fontSize = 13.sp)
                        palette.forEach { hex ->
                            Box(
                                modifier = Modifier
                                    .size(30.dp)
                                    .clip(CircleShape)
                                    .background(parseHexColor(hex))
                                    .border(
                                        width = if (draftColor.equals(hex, true)) 3.dp else 1.dp,
                                        color = if (draftColor.equals(hex, true)) Color.White else Color.White.copy(alpha = 0.3f),
                                        shape = CircleShape
                                    )
                                    .clickable { draftColor = hex }
                            )
                        }
                    }
                }

                // Section 2 : Mode Enfant (si streaming sélectionné)
                if (hasStreamingSelected && !hasTvOnlySelected) {
                    PirateFlixFocusButton(
                        text = if (draftKidsMode) "✓ Mode Enfant (Jeunesse filtrée) : ACTIVÉ" else "🧸 Mode Enfant (Jeunesse filtrée) : Désactivé",
                        primary = draftKidsMode,
                        onClick = { draftKidsMode = !draftKidsMode },
                        modifier = Modifier.fillMaxWidth()
                    )
                }

                // Section 3 : Options avancées repliables (Lien URL, Catalogues, Clé TMDB)
                PirateFlixFocusButton(
                    text = if (showAdvancedOptions) "Masquer les options avancées" else "Options avancées (URL photo, Catalogues, Clé TMDB)",
                    icon = if (showAdvancedOptions) Icons.Default.ExpandLess else Icons.Default.Tune,
                    onClick = { showAdvancedOptions = !showAdvancedOptions },
                    modifier = Modifier.fillMaxWidth()
                )

                if (showAdvancedOptions) {
                    Column(
                        modifier = Modifier
                            .fillMaxWidth()
                            .clip(RoundedCornerShape(14.dp))
                            .background(Color.White.copy(alpha = 0.03f))
                            .border(1.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(14.dp))
                            .padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        PirateFlixTvTextField(
                            value = draftAvatarUrl,
                            onValueChange = {
                                draftAvatarUrl = it
                                if (it.trim().isNotEmpty()) draftAvatarB64 = null
                            },
                            label = "Lien URL d'une photo (optionnel)",
                            isTV = appState.isTV,
                            modifier = Modifier.fillMaxWidth()
                        )
                        if (catalogSources.isNotEmpty()) {
                            Text("Catalogues & sources à activer", color = Color.White, fontWeight = FontWeight.Bold, fontSize = 13.sp)
                            catalogSources.forEach { src ->
                                val checked = draftSelectedSourceIds.contains(src.id)
                                PirateFlixFocusButton(
                                    text = "${if (checked) "✓ " else ""}${src.label}",
                                    icon = if (checked) Icons.Default.Check else Icons.Default.Add,
                                    primary = checked,
                                    onClick = {
                                        draftSelectedSourceIds = if (checked) draftSelectedSourceIds - src.id else draftSelectedSourceIds + src.id
                                    },
                                    modifier = Modifier.fillMaxWidth()
                                )
                            }
                        }
                        PirateFlixTvTextField(
                            value = draftTmdbKey,
                            onValueChange = { draftTmdbKey = it },
                            label = "Clé API TMDB isolée à ce profil (optionnel)",
                            isTV = appState.isTV,
                            modifier = Modifier.fillMaxWidth()
                        )
                    }
                }

                if (catalogSources.isEmpty()) {
                    Text(
                        "Connectez d'abord votre compte Nuvio (QR Code ou e-mail) pour activer automatiquement vos catalogues.",
                        color = Color(0xFFFBBF24),
                        fontSize = 13.sp
                    )
                    PirateFlixFocusButton(
                        text = "Connexion Nuvio (QR Code)",
                        icon = Icons.Default.QrCode2,
                        primary = true,
                        onClick = {
                            showAddForm = false
                            appState.startNuvioQRLogin()
                        }
                    )
                }

                if (photoStatusMsg.isNotBlank()) {
                    Text(photoStatusMsg, color = Color(0xFF4ADE80), fontSize = 12.sp)
                }

                Row(horizontalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.fillMaxWidth()) {
                    PirateFlixFocusButton(
                        text = if (editingProfile != null) "Enregistrer" else "Créer le profil",
                        primary = true,
                        enabled = canSave,
                        onClick = {
                            val primarySrc = chosenSources.firstOrNull { !it.isTvSource } ?: chosenSources.firstOrNull()
                            val finalUrl = primarySrc?.manifestUrl ?: editingProfile?.manifestURL ?: ""
                            val finalExtras = buildList {
                                chosenSources.forEach { s ->
                                    add(s.manifestUrl)
                                    addAll(s.extraUrls)
                                }
                            }.distinct().filter { it != finalUrl }
                            val tvFlag = hasTvOnlySelected
                            val kidsFlag = if (tvFlag) false else draftKidsMode

                            if (editingProfile != null) {
                                appState.updateProfileDetails(
                                    profile = editingProfile,
                                    name = draftName,
                                    manifestUrl = finalUrl,
                                    extraManifestUrls = finalExtras,
                                    colorHex = draftColor,
                                    tmdbApiKey = draftTmdbKey,
                                    isTvMode = tvFlag,
                                    isKidsMode = kidsFlag,
                                    avatarImageBase64 = draftAvatarB64,
                                    avatarImageUrl = draftAvatarUrl
                                )
                            } else {
                                appState.addProfile(
                                    name = draftName.ifBlank { if (tvFlag) "TV" else if (kidsFlag) "Enfant" else "Profil ${appState.profiles.size + 1}" },
                                    manifestUrl = finalUrl,
                                    colorHex = draftColor,
                                    extraManifestUrls = finalExtras,
                                    tmdbApiKey = draftTmdbKey,
                                    isTvMode = tvFlag,
                                    isKidsMode = kidsFlag,
                                    avatarImageBase64 = draftAvatarB64,
                                    avatarImageUrl = draftAvatarUrl
                                )
                            }
                            showAddForm = false
                            editingProfileId = null
                            isManaging = false
                        }
                    )
                    if (editingProfile != null && editingProfile.nuvioProfileIndex == null) {
                        PirateFlixFocusButton(
                            text = "Supprimer",
                            icon = Icons.Default.Delete,
                            onClick = {
                                appState.deleteProfile(editingProfile)
                                showAddForm = false
                                editingProfileId = null
                            }
                        )
                    }
                    PirateFlixFocusButton(
                        text = "Annuler",
                        onClick = {
                            showAddForm = false
                            editingProfileId = null
                        }
                    )
                }
            }
            Spacer(Modifier.height(18.dp))
        }

        Row(
            horizontalArrangement = Arrangement.spacedBy(14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            if (appState.profiles.isNotEmpty()) {
                PirateFlixFocusButton(
                    text = if (isManaging) "Terminer" else "Gérer les profils",
                    icon = Icons.Default.Edit,
                    primary = isManaging,
                    onClick = {
                        isManaging = !isManaging
                        if (!isManaging) {
                            editingProfileId = null
                            showAddForm = false
                        }
                    }
                )
            }
            PirateFlixFocusButton(
                text = if (appState.nuvioEmail != null) "Synchroniser Nuvio" else "Connexion Nuvio (QR Code)",
                icon = Icons.Default.QrCode2,
                primary = !isManaging && !showNuvioEmailForm && !showAddForm,
                onClick = {
                    if (appState.nuvioEmail != null) {
                        scope.launch { appState.syncWithNuvio(true) }
                    } else {
                        showAddForm = false
                        showNuvioEmailForm = false
                        appState.startNuvioQRLogin()
                    }
                }
            )
            if (appState.nuvioEmail == null) {
                PirateFlixFocusButton(
                    text = "E-mail & mot de passe",
                    icon = Icons.Default.Email,
                    primary = showNuvioEmailForm,
                    onClick = {
                        showAddForm = false
                        appState.cancelNuvioQR()
                        showNuvioEmailForm = !showNuvioEmailForm
                    }
                )
            }
        }
    }
}
