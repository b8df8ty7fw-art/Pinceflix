import SwiftUI
import UIKit
import AVFoundation
import VLCKit

/// Bulle d'aperçu vidéo précis à la seconde près (extrait hors de PlayerView.body pour compilation Swift instantanée)
struct PlayerScrubPreviewOverlay: View {
    let previewSec: Double
    let duration: Double
    let thumbUrl: String?
    let streamUrl: URL?
    let isTrailer: Bool
    @ObservedObject var extractor: VideoFramePreviewExtractor
    let timeLabel: String
    let isTV: Bool

    private func triggerExtraction() {
        extractor.requestFrame(url: streamUrl, atSeconds: previewSec, duration: duration, isTrailer: isTrailer)
    }

    var body: some View {
        let frac = max(0.08, min(0.92, previewSec / max(duration, 1)))
        let cardW: CGFloat = isTV ? 210 : 148
        let cardH: CGFloat = isTV ? 118 : 84
        GeometryReader { geo in
            let rawX: CGFloat = geo.size.width * CGFloat(frac) - cardW / 2
            let pad: CGFloat = 12
            let maxOff: CGFloat = max(pad, geo.size.width - cardW - pad)
            let clampedX: CGFloat = max(pad, min(rawX, maxOff))
            ZStack(alignment: .bottom) {
                CachedAsyncImage(urlString: thumbUrl) {
                    Color(red: 0.08, green: 0.08, blue: 0.12)
                }
                .frame(width: cardW, height: cardH)
                .clipped()
                if let img = extractor.currentFrame {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: cardW, height: cardH)
                        .clipped()
                }
                Text(timeLabel)
                    .font(.caption.bold().monospacedDigit())
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 3)
                    .background(Color.black.opacity(0.78))
            }
            .frame(width: cardW, height: cardH)
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.white.opacity(0.85), lineWidth: 2))
            .offset(x: clampedX)
        }
        .frame(height: isTV ? 122 : 88)
        .allowsHitTesting(false)
        .onAppear { triggerExtraction() }
        .onChange(of: Int(previewSec.rounded())) { _, _ in triggerExtraction() }
    }
}

struct MediaTrackOption: Identifiable, Equatable {
    let id: Int32
    let name: String
}

/// Délégué bridge Objective-C léger pour VLCMediaThumbnailer (compatibilité stricte Swift 5.10 / VLCKit 3.6.6)
private final class VLCThumbDelegateProxy: NSObject, VLCMediaThumbnailerDelegate {
    let secKey: Int
    let onFinish: (Int, UIImage?) -> Void

    init(secKey: Int, onFinish: @escaping (Int, UIImage?) -> Void) {
        self.secKey = secKey
        self.onFinish = onFinish
    }

    func mediaThumbnailer(_ mediaThumbnailer: VLCMediaThumbnailer, didFinishThumbnail thumbnail: CGImage) {
        let img = UIImage(cgImage: thumbnail)
        onFinish(secKey, img)
    }

    func mediaThumbnailerDidTimeOut(_ mediaThumbnailer: VLCMediaThumbnailer) {
        onFinish(secKey, nil)
    }
}

/// Extracteur natif de miniatures vidéo à la seconde près (comme YouTube) :
/// - Voie rapide AVAssetImageGenerator pour MP4 / M4V / MOV / HLS (.m3u8, bandes-annonces)
/// - Voie native VLCMediaThumbnailer pour les flux MKV / Matroska
/// - Cache mémoire par seconde arrondie (zéro latence au retour sur une seconde déjà vue)
@MainActor
final class VideoFramePreviewExtractor: ObservableObject {
    @Published var currentFrame: UIImage? = nil

    private let cache = NSCache<NSNumber, UIImage>()
    private var currentUrlString: String = ""
    private var avGenerator: AVAssetImageGenerator?
    private var avUnsupportedForUrl: Bool = false
    private var activeTask: Task<Void, Never>?
    private var activeThumbnailer: VLCMediaThumbnailer?
    private var activeProxy: VLCThumbDelegateProxy?

    init() {
        cache.countLimit = 48
    }

    func reset() {
        activeTask?.cancel()
        activeTask = nil
        avGenerator?.cancelAllCGImageGeneration()
        avGenerator = nil
        avUnsupportedForUrl = false
        activeThumbnailer = nil
        activeProxy = nil
        currentUrlString = ""
        cache.removeAllObjects()
        currentFrame = nil
    }

    func requestFrame(url: URL?, atSeconds sec: Double, duration: Double, isTrailer: Bool) {
        guard let url, sec.isFinite, sec >= 0 else { return }
        let urlStr = url.absoluteString
        if currentUrlString != urlStr {
            reset()
            currentUrlString = urlStr
        }
        let secKey = max(0, Int(sec.rounded()))
        if let cached = cache.object(forKey: NSNumber(value: secKey)) {
            currentFrame = cached
            return
        }

        activeTask?.cancel()
        let lowPath = url.path.lowercased()
        let likelyMkv = lowPath.hasSuffix(".mkv") || lowPath.hasSuffix(".avi") || urlStr.lowercased().contains(".mkv")
        let safeDur = max(duration, 1.0)
        let frac = Float(max(0.01, min(0.99, sec / safeDur)))

        activeTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 90_000_000)
            guard let self, !Task.isCancelled, self.currentUrlString == urlStr else { return }

            // 1) Voie rapide AVAssetImageGenerator pour MP4 / MOV / M4V / HLS (.m3u8)
            if !likelyMkv && !self.avUnsupportedForUrl {
                let gen: AVAssetImageGenerator
                if let existing = self.avGenerator {
                    gen = existing
                } else {
                    let ua = isTrailer
                        ? "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_2 like Mac OS X; fr_FR)"
                        : "PirateFlix-Apple/7.1"
                    let asset = AVURLAsset(url: url, options: ["AVURLAssetHTTPHeaderFieldsKey": ["User-Agent": ua]])
                    let g = AVAssetImageGenerator(asset: asset)
                    g.appliesPreferredTrackTransform = true
                    g.maximumSize = CGSize(width: 320, height: 180)
                    g.requestedTimeToleranceBefore = CMTime(seconds: 1.0, preferredTimescale: 600)
                    g.requestedTimeToleranceAfter = CMTime(seconds: 1.0, preferredTimescale: 600)
                    self.avGenerator = g
                    gen = g
                }

                let targetTime = CMTime(seconds: sec, preferredTimescale: 600)
                let decodedImg: UIImage? = await withCheckedContinuation { cont in
                    DispatchQueue.global(qos: .userInitiated).async {
                        if let cg = try? gen.copyCGImage(at: targetTime, actualTime: nil) {
                            cont.resume(returning: UIImage(cgImage: cg))
                        } else {
                            cont.resume(returning: nil)
                        }
                    }
                }
                guard !Task.isCancelled, self.currentUrlString == urlStr else { return }
                if let img = decodedImg {
                    self.cache.setObject(img, forKey: NSNumber(value: secKey))
                    self.currentFrame = img
                    return
                } else {
                    self.avUnsupportedForUrl = true
                }
            }

            // 2) Voie native VLCMediaThumbnailer pour MKV / Matroska / formats étendus
            let media = VLCMedia(url: url)
            let proxy = VLCThumbDelegateProxy(secKey: secKey) { [weak self] key, img in
                Task { @MainActor [weak self] in
                    guard let self, self.currentUrlString == urlStr else { return }
                    if let img {
                        self.cache.setObject(img, forKey: NSNumber(value: key))
                        self.currentFrame = img
                    }
                }
            }
            let thumb = VLCMediaThumbnailer(media: media, andDelegate: proxy)
            thumb.thumbnailWidth = 320
            thumb.thumbnailHeight = 180
            thumb.snapshotPosition = frac
            self.activeProxy = proxy
            self.activeThumbnailer = thumb
            thumb.fetchThumbnail()
        }
    }
}

@MainActor
final class VLCPlayerController: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    let mediaPlayer = VLCMediaPlayer()

    @Published var isPlaying: Bool = false
    @Published var isBuffering: Bool = true
    @Published var didFail: Bool = false
    @Published var didReachEnd: Bool = false
    @Published var currentTimeSeconds: Double = 0
    @Published var durationSeconds: Double = 0
    @Published var audioTracks: [MediaTrackOption] = []
    @Published var currentAudioTrackId: Int32 = -1
    @Published var currentAudioTrackName: String = ""
    @Published var embeddedSubtitleTracks: [MediaTrackOption] = []
    @Published var currentEmbeddedSubId: Int32 = -1
    @Published var currentEmbeddedSubName: String = ""
    @Published var isHeadphoneOutputActive: Bool = AudioOutputRouteHelper.isHeadphoneRoute()
    @Published var chapterSkipSegments: [SkipSegment] = []

    var onTimeUpdate: ((Double, Double, Bool) -> Void)?
    /// Appelé dès que les pistes audio du fichier sont découvertes : (modeAppliqué, correspondanceExacteTrouvée).
    var onInitialLanguageApplied: ((PlaybackLanguageMode, Bool) -> Void)?
    @Published var lastLanguageMatchSucceeded: Bool = true

    private var pendingSeekSeconds: Double = 0
    private var pendingSeekAttempts: Int = 0
    private var lastValidTimeSeconds: Double = 0
    private var lastValidDurationSeconds: Double = 0
    private var hasAppliedInitialTrackPrefs = false

    var bestKnownTimeSeconds: Double {
        currentTimeSeconds >= 1 ? currentTimeSeconds : lastValidTimeSeconds
    }

    var bestKnownDurationSeconds: Double {
        durationSeconds > 30 ? durationSeconds : lastValidDurationSeconds
    }
    private var desiredLanguageMode: PlaybackLanguageMode = .vf
    private var preferredOriginalLanguage: String? = nil
    private var isAnimationContent: Bool = false
    private var disableEmbeddedSubsByDefault = true
    private var isShutDown = false
    private var lastPublishedTime: Double = -10
    private var lastUserToggleAt: Date = .distantPast
    private var lastPlayPauseCallAt: Date = .distantPast
    private var routeObserver: NSObjectProtocol?

    override init() {
        super.init()
        mediaPlayer.delegate = self
        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isShutDown else { return }
                // Lecture seule du statut casque (NE JAMAIS modifier AVAudioSession ni setPreferredOutputNumberOfChannels ici :
                // modifier CoreAudio en pleine initialisation VLCKit coupe VoiceOver sur tout tvOS jusqu'au redémarrage !)
                self.isHeadphoneOutputActive = AudioOutputRouteHelper.isHeadphoneRoute()
            }
        }
    }

    deinit {
        if let obs = routeObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func play(
        url: URL,
        startAtSeconds: Double = 0,
        languageMode: PlaybackLanguageMode = .vf,
        hasExternalSubtitles: Bool = true,
        audioDelayMs: Int = 0,
        headphoneMode: HeadphoneAudioMode = .auto,
        originalLanguage: String? = nil,
        isAnimation: Bool = false
    ) {
        isShutDown = false
        mediaPlayer.delegate = self
        mediaPlayer.stop()
        didFail = false
        didReachEnd = false
        isBuffering = true
        isPlaying = false
        currentTimeSeconds = 0
        durationSeconds = 0
        lastValidTimeSeconds = 0
        lastValidDurationSeconds = 0
        lastPublishedTime = -10
        audioTracks = []
        currentAudioTrackName = ""
        embeddedSubtitleTracks = []
        currentEmbeddedSubName = ""
        chapterSkipSegments = []
        pendingSeekSeconds = startAtSeconds >= 5 ? startAtSeconds : 0
        pendingSeekAttempts = 0
        hasAppliedInitialTrackPrefs = false
        self.desiredLanguageMode = languageMode
        self.preferredOriginalLanguage = originalLanguage?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        self.isAnimationContent = isAnimation
        self.disableEmbeddedSubsByDefault = hasExternalSubtitles || (languageMode == .vf)

        let detectedHeadphones = AudioOutputRouteHelper.isHeadphoneRoute()
        self.isHeadphoneOutputActive = detectedHeadphones
        // Sur tvOS / iOS (TV HDMI, HomePod AirPlay ET Casque) avec VoiceOver `.mixWithOthers` :
        // - TOUJOURS désactiver le passthrough S/PDIF brut (`spdif = false`) qui saccade sur HomePod/AirPlay et HP TV !
        // - Buffer réseau 1500 ms (anti-saccades Wi-Fi + AirPlay HomePod, démarrage ~1s) + pas de time-stretch audio.
        // - Downmix stéréo PCM propre (`stereo-mode = 1` + dynrng) actif sur Casque, HomePod et HP TV (sauf si l'utilisateur choisit explicitement `.off` pour un ampli 5.1 dédié).
        let useStereoPcmDownmix = (headphoneMode != .off)

        let media = VLCMedia(url: url)
        var mediaOptions: [String: Any] = [
            "network-caching": 550,
            "live-caching": 900,
            "file-caching": 350,
            "input-fast-seek": true,
            "http-reconnect": true,
            "mkv-preload-local-dir": false,
            "drop-late-frames": true,
            "skip-frames": true,
            "avcodec-hw": "any",
            "videotoolbox": true,
            "spdif": false,
            "audio-time-stretch": false
        ]
        if startAtSeconds >= 5 {
            // Reprise native dès l'ouverture HTTP (en plus du seek vérifié ci-dessous)
            mediaOptions["start-time"] = Int(startAtSeconds)
        }
        if useStereoPcmDownmix {
            // Downmix stéréo PCM pur (mixe proprement le canal central des dialogues dans G+D sur TV, HomePod et Casque, zéro saccade CoreAudio/AirPlay !)
            mediaOptions["stereo-mode"] = 1
            mediaOptions["a52-dynrng"] = true
            mediaOptions["dts-dynrng"] = true
        }
        media.addOptions(mediaOptions)
        mediaPlayer.media = media
        mediaPlayer.audio?.isMuted = false
        mediaPlayer.audio?.volume = 100
        mediaPlayer.currentAudioPlaybackDelay = audioDelayMs * 1000
        mediaPlayer.play()

        // Synchro Audio/Vidéo automatique native : si le flux est déjà synchro (< 90 ms) -> aucune action ;
        // si un décalage de conteneur MKV/MP4 est détecté (ex. Kaamelott S01E05), recalage automatique transparent !
        if audioDelayMs == 0 && !url.absoluteString.lowercased().contains(".m3u8") {
            let targetUrlStr = url.absoluteString
            let langParam = languageMode.rawValue
            Task.detached(priority: .utility) { [weak self] in
                guard let gw = await Self.resolveAutoAvSyncGateway(),
                      let encU = targetUrlStr.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                      let probeUrl = URL(string: "\(gw)/probe/av-sync?url=\(encU)&lang=\(langParam)") else { return }
                var req = URLRequest(url: probeUrl)
                req.timeoutInterval = 4.5
                guard let (data, resp) = try? await URLSession.shared.data(for: req),
                      let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let offMs = obj["avOffsetMs"] as? Int,
                      abs(offMs) >= 90, abs(offMs) <= 2200 else { return }
                await MainActor.run { [weak self] in
                    guard let self, !self.isShutDown,
                          self.mediaPlayer.media?.url?.absoluteString == targetUrlStr,
                          self.mediaPlayer.currentAudioPlaybackDelay == 0 else { return }
                    self.mediaPlayer.currentAudioPlaybackDelay = -offMs * 1000
                }
            }
        }
    }

    private static var cachedSyncGw: String = ""
    private static var cachedSyncGwAt: Date = .distantPast

    private static func resolveAutoAvSyncGateway() async -> String? {
        if !cachedSyncGw.isEmpty && Date().timeIntervalSince(cachedSyncGwAt) < 300 {
            return cachedSyncGw
        }
        let ts = Int(Date().timeIntervalSince1970)
        guard let u = URL(string: "https://gist.githubusercontent.com/b8df8ty7fw-art/e7a0f88b59d4d410e66be60768bfa6ba/raw/pirateflix-gateway.json?ts=\(ts)") else { return nil }
        var req = URLRequest(url: u)
        req.timeoutInterval = 3.0
        if let (data, resp) = try? await URLSession.shared.data(for: req),
           let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let cloud = (obj["cloudUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           cloud.hasPrefix("https://") {
            cachedSyncGw = cloud.hasSuffix("/") ? String(cloud.dropLast()) : cloud
            cachedSyncGwAt = Date()
            return cachedSyncGw
        }
        return cachedSyncGw.isEmpty ? nil : cachedSyncGw
    }

    /// Lecture / Pause instantané avec protection anti double-clic (télécommande Apple TV) et mise à jour UI optimiste.
    @discardableResult
    func togglePlayPause() -> Bool {
        let now = Date()
        guard now.timeIntervalSince(lastPlayPauseCallAt) > 0.22 else {
            return isPlaying
        }
        lastPlayPauseCallAt = now
        lastUserToggleAt = now

        if isPlaying || mediaPlayer.isPlaying {
            isPlaying = false
            mediaPlayer.pause()
            return false
        } else {
            isPlaying = true
            mediaPlayer.play()
            return true
        }
    }

    func seek(by deltaSeconds: Int32) {
        if deltaSeconds >= 0 {
            mediaPlayer.jumpForward(deltaSeconds)
        } else {
            mediaPlayer.jumpBackward(abs(deltaSeconds))
        }
    }

    func seek(toSeconds target: Double) {
        guard durationSeconds > 0 else { return }
        let clamped = max(0, min(target, durationSeconds))
        mediaPlayer.time = VLCTime(int: Int32(clamped * 1000))
        currentTimeSeconds = clamped
        lastPublishedTime = clamped
    }

    func setPlaybackRate(_ rate: Float) {
        let clamped = max(0.5, min(rate, 4.0))
        mediaPlayer.rate = clamped
    }

    func selectAudioTrack(_ trackId: Int32) {
        mediaPlayer.currentAudioTrackIndex = trackId
        currentAudioTrackId = trackId
        currentAudioTrackName = audioTracks.first(where: { $0.id == trackId })?.name ?? ""
    }

    /// Applique immédiatement le mode VF ou VOSTFR (toutes langues VO : japonais, coréen, anglais, espagnol, français...).
    /// Retourne `(applied, matchedRequested, audioName)` pour permettre la bascule de flux auto ou l'ouverture du sélecteur Netflix si impossible.
    @discardableResult
    func applyLanguageMode(_ mode: PlaybackLanguageMode) -> (applied: PlaybackLanguageMode, matchedRequested: Bool, audioName: String) {
        desiredLanguageMode = mode
        switch mode {
        case .vf:
            disableEmbeddedSubtitles()
            if let frTrack = findFrenchAudioTrack() {
                selectAudioTrack(frTrack.id)
                lastLanguageMatchSucceeded = true
                return (.vf, true, frTrack.name)
            }
            // Aucune piste française dans ce fichier : on reste en VOSTFR et on signale matchedRequested = false
            lastLanguageMatchSucceeded = false
            if let voTrack = findOriginalAudioTrackStrict() ?? audioTracks.first {
                selectAudioTrack(voTrack.id)
                return (.vostfr, false, voTrack.name)
            }
            return (.vostfr, false, "VO")

        case .vostfr:
            // Si le contenu est d'origine française (ex. Kaamelott, Lupin...) ou ne contient QUE du français :
            // forcer la VF sans sous-titres automatiques !
            let isFrOrig = preferredOriginalLanguage == "fr" || preferredOriginalLanguage == "fre" || preferredOriginalLanguage == "fra"
            if isFrOrig, let frTrack = findFrenchAudioTrack() ?? audioTracks.first {
                selectAudioTrack(frTrack.id)
                disableEmbeddedSubtitles()
                lastLanguageMatchSucceeded = true
                return (.vf, true, frTrack.name)
            }
            if let voTrack = findOriginalAudioTrackStrict() {
                // Si la langue originale est connue (japonais, coréen, espagnol, allemand, italien, chinois, etc.)
                // mais que la piste trouvée ne correspond PAS à cette langue (ex. doublage anglais EN) -> signaler matchedRequested = false
                let exactOk: Bool
                if let orig = preferredOriginalLanguage, !orig.isEmpty,
                   orig != "fr", orig != "fre", orig != "fra",
                   !matchesIsoLanguage(orig, trackName: voTrack.name) {
                    exactOk = false
                } else {
                    exactOk = true
                }
                selectAudioTrack(voTrack.id)
                lastLanguageMatchSucceeded = exactOk
                return (.vostfr, exactOk, voTrack.name)
            }
            // Si aucune langue originale n'est déclarée mais le fichier ne contient QUE du français : rester en VF sans ST !
            if preferredOriginalLanguage == nil, let frOnly = findFrenchAudioTrack() {
                selectAudioTrack(frOnly.id)
                disableEmbeddedSubtitles()
                lastLanguageMatchSucceeded = true
                return (.vf, true, frOnly.name)
            }
            // Aucune vraie piste VO (fichier 100 % VF) -> fallback sur 1re piste et signaler matchedRequested = false
            lastLanguageMatchSucceeded = audioTracks.isEmpty
            if let fallback = audioTracks.first {
                selectAudioTrack(fallback.id)
                return (.vostfr, false, fallback.name)
            }
            return (.vostfr, false, "VO")
        }
    }

    var hasFrenchAudioTrack: Bool {
        findFrenchAudioTrack() != nil
    }

    func isAudioDescriptionTrackName(_ name: String) -> Bool {
        let pattern = "(?i)(?:\\b(?:ad|audiodescription|audio[\\s._-]*description|audio[\\s._-]*desc|descriptive|dvs|malvoyant|visual(?:ly)?[\\s._-]*impaired|avec[\\s._-]*description)\\b|\\[\\s*ad\\s*\\]|\\(\\s*ad\\s*\\))"
        return name.range(of: pattern, options: .regularExpression) != nil
    }

    func findFrenchAudioDescriptionTrack() -> MediaTrackOption? {
        return audioTracks.first { isFrenchTrackName($0.name) && isAudioDescriptionTrackName($0.name) }
    }

    @discardableResult
    func selectFrenchAudioDescriptionIfAvailable() -> MediaTrackOption? {
        guard let ad = findFrenchAudioDescriptionTrack() else { return nil }
        disableEmbeddedSubtitles()
        selectAudioTrack(ad.id)
        desiredLanguageMode = .vf
        lastLanguageMatchSucceeded = true
        return ad
    }

    private func findFrenchAudioTrack() -> MediaTrackOption? {
        let frAll = audioTracks.filter { isFrenchTrackName($0.name) && !isCommentaryTrack($0.name) }
        let frNonAd = frAll.filter { !isAudioDescriptionTrackName($0.name) }
        let frClean = frNonAd.isEmpty ? frAll : frNonAd
        if let vff = frClean.first(where: { let l = $0.name.lowercased(); return l.contains("vff") || l.contains("truefrench") }) {
            return vff
        }
        if let nonVfq = frClean.first(where: { !$0.name.lowercased().contains("vfq") }) {
            return nonVfq
        }
        return frClean.first ?? audioTracks.first(where: { isFrenchTrackName($0.name) })
    }

    /// Trouve la VRAIE piste Version Originale (VO) — ex. Japonais pour un animé comme Dragon Ball Z / Hajime no Ippo,
    /// Français pour une œuvre française originale, jamais le doublage anglais US si la vraie VO existe !
    /// Retourne `nil` si le fichier ne contient qu'une piste VF pour un contenu non français.
    private func findOriginalAudioTrackStrict() -> MediaTrackOption? {
        let clean = audioTracks.filter { !isCommentaryTrack($0.name) }
        let pool = clean.isEmpty ? audioTracks : clean

        // 0) Si le contenu est d'origine française (Lupin, Intouchables...), la vraie VO EST le français !
        if let orig = preferredOriginalLanguage, orig == "fr" || orig == "fre" || orig == "fra" {
            return findFrenchAudioTrack() ?? pool.first
        }

        // 1) Correspondance exacte avec la langue originale TMDB/Cinemeta (ex. "ja", "ko", "es", "zh", "de", "it", "en", "tr", "hi"...)
        if let orig = preferredOriginalLanguage, !orig.isEmpty {
            if let exact = pool.first(where: { matchesIsoLanguage(orig, trackName: $0.name) }) {
                return exact
            }
        }

        // 2) Pour les animés ou MKV multi-audio (FR + EN doublage + JA/KO/ZH original) :
        //    privilégier la piste japonaise / coréenne / chinoise AVANT l'anglais !
        if let asianVO = pool.first(where: {
            matchesIsoLanguage("ja", trackName: $0.name)
                || matchesIsoLanguage("ko", trackName: $0.name)
                || matchesIsoLanguage("zh", trackName: $0.name)
        }) {
            if isAnimationContent || preferredOriginalLanguage == nil {
                return asianVO
            }
        }

        // 3) Si une autre langue originale non-FR / non-EN existe (ex. Espagnol, Italien, Allemand) et qu'on n'a pas orig="en"
        if preferredOriginalLanguage != "en",
           let nonEnVO = pool.first(where: { !isFrenchTrackName($0.name) && !isEnglishTrackName($0.name) }) {
            return nonEnVO
        }

        // 4) Piste anglaise (VO pour films/séries US/UK) ou toute piste non française (retourne nil si 100 % VF !)
        return pool.first(where: { !isFrenchTrackName($0.name) })
    }

    private func isEnglishTrackName(_ name: String) -> Bool {
        let l = name.lowercased()
        return l.contains("english") || l.contains("anglais") || l.contains("[en]") || l.contains("(en)")
            || l == "en" || l == "eng" || l.hasPrefix("en ") || l.hasPrefix("eng ") || l.contains(" eng")
    }

    private func matchesIsoLanguage(_ iso: String, trackName: String) -> Bool {
        let l = trackName.lowercased()
        switch iso {
        case "ja", "jp", "jpn":
            return l.contains("japan") || l.contains("japon") || l.contains("jpn") || l.contains("[ja]") || l.contains("(ja)") || l == "ja" || l == "jp"
        case "ko", "kor":
            return l.contains("korean") || l.contains("coréen") || l.contains("coreen") || l.contains("kor") || l == "ko"
        case "zh", "zho", "chi":
            return l.contains("chinese") || l.contains("chinois") || l.contains("mandarin") || l.contains("cantonese") || l.contains("zho") || l == "zh"
        case "es", "spa":
            return l.contains("spanish") || l.contains("espagnol") || l.contains("castellano") || l.contains("spa") || l == "es"
        case "de", "deu", "ger":
            return l.contains("german") || l.contains("allemand") || l.contains("deutsch") || l.contains("deu") || l == "de"
        case "it", "ita":
            return l.contains("italian") || l.contains("italien") || l.contains("ita") || l == "it"
        case "pt", "por":
            return l.contains("portug") || l.contains("por") || l == "pt"
        case "ru", "rus":
            return l.contains("russian") || l.contains("russe") || l.contains("rus") || l == "ru"
        case "tr", "tur":
            return l.contains("turk") || l.contains("turc") || l == "tr"
        case "hi", "hin":
            return l.contains("hindi") || l == "hi"
        case "th", "tha":
            return l.contains("thai") || l.contains("thaï") || l == "th"
        case "sv", "swe":
            return l.contains("swed") || l.contains("suédois") || l == "sv"
        case "da", "dan":
            return l.contains("danish") || l.contains("danois") || l == "da"
        case "no", "nor", "nob":
            return l.contains("norweg") || l.contains("norvégien") || l == "no"
        case "pl", "pol":
            return l.contains("polish") || l.contains("polonais") || l == "pl"
        case "nl", "nld", "dut":
            return l.contains("dutch") || l.contains("néerlandais") || l == "nl"
        case "ar", "ara", "arb":
            return l.contains("arab") || l == "ar" || l == "ara" || l == "arb" || l.hasPrefix("ar-") || trackName.range(of: #"[\u0600-\u06FF]"#, options: .regularExpression) != nil
        case "fr", "fre", "fra":
            return isFrenchTrackName(trackName)
        case "en", "eng":
            return isEnglishTrackName(trackName)
        default:
            return l == iso || l.contains("[\(iso)]") || l.contains("(\(iso))") || l.hasPrefix("\(iso) ")
        }
    }

    private func isCommentaryTrack(_ name: String) -> Bool {
        let l = name.lowercased()
        return l.contains("comment") || l.contains("director") || l.contains("réalisateur")
    }

    func selectEmbeddedSubtitle(_ trackId: Int32) {
        disableEmbeddedSubsByDefault = false
        mediaPlayer.currentVideoSubTitleIndex = trackId
        currentEmbeddedSubId = trackId
        currentEmbeddedSubName = embeddedSubtitleTracks.first(where: { $0.id == trackId })?.name ?? ""
    }

    func disableEmbeddedSubtitles() {
        disableEmbeddedSubsByDefault = true
        mediaPlayer.currentVideoSubTitleIndex = -1
        currentEmbeddedSubId = -1
        currentEmbeddedSubName = ""
    }

    func stop() {
        mediaPlayer.stop()
        isPlaying = false
    }

    /// Arrêt propre et non-bloquant à la fermeture du lecteur :
    /// détache delegate + surface Metal HDR immédiatement pour éviter tout crash EXC_BAD_ACCESS ou écran noir HDR différé.
    func shutdown() {
        guard !isShutDown else { return }
        isShutDown = true
        onTimeUpdate = nil
        onInitialLanguageApplied = nil
        isPlaying = false
        let player = mediaPlayer
        player.delegate = nil
        player.drawable = nil
        DispatchQueue.global(qos: .userInitiated).async {
            player.stop()
            player.media = nil
        }
    }

    private func refreshTracksAndApplyPrefs() {
        guard !isShutDown else { return }
        if let names = mediaPlayer.audioTrackNames as? [String],
           let indexes = mediaPlayer.audioTrackIndexes as? [NSNumber] {
            var list: [MediaTrackOption] = []
            for (i, num) in indexes.enumerated() {
                let idx = num.int32Value
                guard idx >= 0 else { continue }
                let label = i < names.count ? names[i] : "Piste \(idx)"
                list.append(MediaTrackOption(id: idx, name: label))
            }
            if audioTracks != list { audioTracks = list }
            currentAudioTrackId = mediaPlayer.currentAudioTrackIndex
            currentAudioTrackName = list.first(where: { $0.id == currentAudioTrackId })?.name ?? ""
        }

        if let subNames = mediaPlayer.videoSubTitlesNames as? [String],
           let subIndexes = mediaPlayer.videoSubTitlesIndexes as? [NSNumber] {
            var list: [MediaTrackOption] = []
            for (i, num) in subIndexes.enumerated() {
                let idx = num.int32Value
                guard idx >= 0 else { continue }
                let label = i < subNames.count ? subNames[i] : "Sous-titre \(idx)"
                list.append(MediaTrackOption(id: idx, name: label))
            }
            if embeddedSubtitleTracks != list { embeddedSubtitleTracks = list }
            currentEmbeddedSubId = mediaPlayer.currentVideoSubTitleIndex
            currentEmbeddedSubName = list.first(where: { $0.id == currentEmbeddedSubId })?.name ?? ""
        }

        if !hasAppliedInitialTrackPrefs && (!audioTracks.isEmpty || !embeddedSubtitleTracks.isEmpty) {
            hasAppliedInitialTrackPrefs = true
            let result = applyLanguageMode(desiredLanguageMode)
            if result.applied == .vf || disableEmbeddedSubsByDefault {
                disableEmbeddedSubtitles()
            }
            onInitialLanguageApplied?(result.applied, result.matchedRequested)
        }

        if chapterSkipSegments.isEmpty {
            extractMKVChapterSegments()
        }
    }

    /// Extrait automatiquement les chapitres MKV (Opening, Intro, Recap, Ending, Credits) via VLCKit.
    private func extractMKVChapterSegments() {
        let titleIdx = mediaPlayer.currentTitleIndex
        guard titleIdx >= 0 else { return }
        let rawChapters = mediaPlayer.chapterDescriptions(ofTitle: titleIdx)
        guard !rawChapters.isEmpty else { return }
        let totalDur = durationSeconds > 0 ? durationSeconds : Double(mediaPlayer.media?.length.intValue ?? 0) / 1000.0
        var extracted: [SkipSegment] = []
        for entry in rawChapters {
            guard let dict = entry as? [String: Any] else { continue }
            let name = (dict[VLCChapterDescriptionName] as? String) ?? ""
            let startMs = (dict[VLCChapterDescriptionTimeOffset] as? NSNumber)?.doubleValue ?? -1
            let durMs = (dict[VLCChapterDescriptionDuration] as? NSNumber)?.doubleValue ?? 0
            guard startMs >= 0, durMs > 4000 else { continue }
            let startSec = startMs / 1000.0
            let endSec = (startMs + durMs) / 1000.0
            if let kind = SkipSegmentService.classifyChapterName(name, startSeconds: startSec, durationSeconds: totalDur) {
                extracted.append(SkipSegment(kind: kind, startSeconds: startSec, endSeconds: endSec, source: "mkv_chapter"))
            }
        }
        if !extracted.isEmpty {
            chapterSkipSegments = extracted.sorted { $0.startSeconds < $1.startSeconds }
        }
    }

    private func isFrenchTrackName(_ name: String) -> Bool {
        let l = name.lowercased()
        return l.contains("french") || l.contains("français") || l.contains("francais")
            || l.contains("[fr]") || l.contains("(fr)") || l.contains("vff") || l.contains("truefrench")
            || l.contains("vfq") || l.contains("vf ") || l.hasSuffix(" vf") || l == "vf"
            || l == "fr" || l == "fre" || l == "fra" || l.hasPrefix("fr ") || l.hasPrefix("fre ") || l.hasPrefix("fra ")
    }

    nonisolated func mediaPlayerStateChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in
            guard let self, !self.isShutDown else { return }
            let st = self.mediaPlayer.state
            let withinUserGrace = Date().timeIntervalSince(self.lastUserToggleAt) < 0.42
            if !withinUserGrace {
                let nowPlaying = self.mediaPlayer.isPlaying
                if self.isPlaying != nowPlaying { self.isPlaying = nowPlaying }
            }
            switch st {
            case .playing:
                if self.isBuffering { self.isBuffering = false }
                if self.didFail { self.didFail = false }
                self.mediaPlayer.audio?.isMuted = false
                if (self.mediaPlayer.audio?.volume ?? 100) < 5 {
                    self.mediaPlayer.audio?.volume = 100
                }
                self.refreshTracksAndApplyPrefs()
                if self.mediaPlayer.currentAudioTrackIndex < 0, let firstAudio = self.audioTracks.first {
                    self.selectAudioTrack(firstAudio.id)
                }
                self.attemptPendingResumeSeekIfNeeded(currentSecs: self.currentTimeSeconds, durationSecs: self.durationSeconds)
            case .buffering, .opening:
                if self.currentTimeSeconds < 0.5 && !self.isBuffering {
                    self.isBuffering = true
                }
            case .error:
                self.isBuffering = false
                self.isPlaying = false
                self.didFail = true
            case .ended:
                self.isBuffering = false
                self.didReachEnd = true
                if !withinUserGrace {
                    self.isPlaying = false
                }
            case .paused, .stopped:
                self.isBuffering = false
                if !withinUserGrace {
                    self.isPlaying = false
                }
            default:
                break
            }
        }
    }

    nonisolated func mediaPlayerTimeChanged(_ aNotification: Notification) {
        Task { @MainActor [weak self] in
            guard let self, !self.isShutDown else { return }
            let ms = Double(self.mediaPlayer.time.intValue)
            let durMs = Double(self.mediaPlayer.media?.length.intValue ?? 0)
            let secs = max(0, ms / 1000.0)
            let dur = max(0, durMs / 1000.0)
            let withinUserGrace = Date().timeIntervalSince(self.lastUserToggleAt) < 0.42
            let playing = withinUserGrace ? self.isPlaying : self.mediaPlayer.isPlaying

            if secs >= 1.0 {
                self.lastValidTimeSeconds = secs
            }
            if dur > 30.0 {
                self.lastValidDurationSeconds = dur
            }
            if abs(secs - self.lastPublishedTime) >= 0.5 || secs < 1.0 {
                self.lastPublishedTime = secs
                self.currentTimeSeconds = secs
            }
            if dur > 0 && abs(dur - self.durationSeconds) >= 1.0 {
                self.durationSeconds = dur
            }
            if secs > 0.2 {
                if self.isBuffering { self.isBuffering = false }
                if !withinUserGrace && self.isPlaying != playing { self.isPlaying = playing }
                if !self.hasAppliedInitialTrackPrefs {
                    self.refreshTracksAndApplyPrefs()
                }
                self.attemptPendingResumeSeekIfNeeded(currentSecs: secs, durationSecs: dur)
            }
            self.onTimeUpdate?(secs, dur, playing)
        }
    }

    private func attemptPendingResumeSeekIfNeeded(currentSecs: Double, durationSecs: Double) {
        guard pendingSeekSeconds >= 5 else { return }
        let target = pendingSeekSeconds
        if abs(currentSecs - target) <= 8.0 {
            pendingSeekSeconds = 0
            pendingSeekAttempts = 0
            return
        }
        guard mediaPlayer.isSeekable || durationSecs > 30 else { return }
        guard pendingSeekAttempts < 5 else {
            pendingSeekSeconds = 0
            return
        }
        pendingSeekAttempts += 1
        mediaPlayer.time = VLCTime(int: Int32(target * 1000))
        currentTimeSeconds = target
        lastValidTimeSeconds = target
    }
}

struct VLCVideoSurface: UIViewRepresentable {
    let controller: VLCPlayerController

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        controller.mediaPlayer.drawable = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if (controller.mediaPlayer.drawable as? UIView) !== uiView {
            controller.mediaPlayer.drawable = uiView
        }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        uiView.removeFromSuperview()
    }
}
