import Foundation
import AVFoundation
import UIKit

enum SubtitleReadMode: String, Codable, CaseIterable, Identifiable {
    case neural = "neural"
    case voiceOver = "voiceover"
    case frenchSpeech = "speech"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .neural: return "Voix Française HD intégrée (13 voix, volume/vitesse, marche sans VoiceOver — recommandé)"
        case .voiceOver: return "VoiceOver Apple uniquement"
        case .frenchSpeech: return "Synthèse vocale Apple (secours)"
        }
    }
}

struct NeuralFrenchVoiceOption: Identifiable, Hashable {
    let id: String
    let label: String

    static let all: [NeuralFrenchVoiceOption] = [
        .init(id: "fr-FR-HenriNeural", label: "Henri — France (Masculin naturel)"),
        .init(id: "fr-FR-DeniseNeural", label: "Denise — France (Féminin naturel)"),
        .init(id: "fr-FR-RemyMultilingualNeural", label: "Rémy — France (Masculin dynamique)"),
        .init(id: "fr-FR-VivienneMultilingualNeural", label: "Vivienne — France (Féminin chaleureux)"),
        .init(id: "fr-FR-EloiseNeural", label: "Éloïse — France (Féminin doux)"),
        .init(id: "fr-FR-YvesNeural", label: "Yves — France (Masculin posé)"),
        .init(id: "fr-FR-YvetteNeural", label: "Yvette — France (Féminin clair)"),
        .init(id: "fr-BE-GerardNeural", label: "Gérard — Belgique (Masculin)"),
        .init(id: "fr-BE-CharlineNeural", label: "Charline — Belgique (Féminin)"),
        .init(id: "fr-CH-FabriceNeural", label: "Fabrice — Suisse (Masculin)"),
        .init(id: "fr-CH-ArianeNeural", label: "Ariane — Suisse (Féminin)"),
        .init(id: "fr-CA-AntoineNeural", label: "Antoine — Québec (Masculin)"),
        .init(id: "fr-CA-SylvieNeural", label: "Sylvie — Québec (Féminin)")
    ]
}

struct SubtitleCue: Identifiable, Equatable {
    let id: Int
    let startTime: Double
    let endTime: Double
    let text: String
}

enum SubtitleParser {
    static func parse(_ raw: String) -> [SubtitleCue] {
        let normalized = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{FEFF}", with: "")

        // Détection ASS/SSA (très fréquent sur les animes type Hajime no Ippo)
        if normalized.contains("[Events]") || normalized.contains("Dialogue:") {
            let assCues = parseASS(normalized)
            if !assCues.isEmpty { return assCues }
        }

        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [SubtitleCue] = []
        var nextId = 0

        for block in blocks {
            let lines = block
                .split(separator: "\n", omittingEmptySubsequences: true)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
            guard !lines.isEmpty else { continue }

            guard let timeIdx = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let timeLine = lines[timeIdx]
            let parts = timeLine.components(separatedBy: "-->")
            guard parts.count >= 2,
                  let start = parseTimestamp(parts[0]),
                  let end = parseTimestamp(parts[1]) else { continue }

            let textLines = lines.dropFirst(timeIdx + 1)
            let cleaned = cleanText(textLines.joined(separator: " "))
            guard !cleaned.isEmpty else { continue }

            cues.append(SubtitleCue(id: nextId, startTime: start, endTime: end, text: cleaned))
            nextId += 1
        }
        return cues.sorted { $0.startTime < $1.startTime }
    }

    private static func parseASS(_ text: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        var nextId = 0
        for rawLine in text.split(separator: "\n") {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("Dialogue:") else { continue }
            let payload = String(line.dropFirst("Dialogue:".count))
            // Format ASS standard : Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text (9 virgules avant le texte)
            let parts = payload.split(separator: ",", maxSplits: 9, omittingEmptySubsequences: false)
            guard parts.count >= 10,
                  let start = parseTimestamp(String(parts[1])),
                  let end = parseTimestamp(String(parts[2])) else { continue }
            let rawDialogue = String(parts[9])
                .replacingOccurrences(of: "\\N", with: " ")
                .replacingOccurrences(of: "\\n", with: " ")
                .replacingOccurrences(of: "\\h", with: " ")
            let cleaned = cleanText(rawDialogue)
            guard !cleaned.isEmpty else { continue }
            cues.append(SubtitleCue(id: nextId, startTime: start, endTime: end, text: cleaned))
            nextId += 1
        }
        return cues.sorted { $0.startTime < $1.startTime }
    }

    private static func parseTimestamp(_ raw: String) -> Double? {
        let token = raw.trimmingCharacters(in: .whitespaces).split(separator: " ").first.map(String.init) ?? ""
        let fixed = token.replacingOccurrences(of: ",", with: ".")
        let comps = fixed.split(separator: ":")
        if comps.count == 3,
           let h = Double(comps[0]),
           let m = Double(comps[1]),
           let s = Double(comps[2]) {
            return h * 3600 + m * 60 + s
        } else if comps.count == 2,
                  let m = Double(comps[0]),
                  let s = Double(comps[1]) {
            return m * 60 + s
        }
        return nil
    }

    private static func cleanText(_ text: String) -> String {
        var s = text
        s = s.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "\\{[^}]+\\}", with: "", options: .regularExpression)
        s = s.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&nbsp;", with: " ")
        s = s.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Détecte la sortie audio active (Casque filaire, AirPods, Bluetooth A2DP/LE, USB, ou TV/HDMI)
/// pour adapter automatiquement la session audio et le downmix stéréo VLCKit.
enum AudioOutputRouteHelper {
    static func isHeadphoneRoute() -> Bool {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        for out in outputs {
            switch out.portType {
            case .headphones, .bluetoothA2DP, .bluetoothHFP, .bluetoothLE, .usbAudio:
                return true
            default:
                let n = out.portName.lowercased()
                if n.contains("airpods") || n.contains("beats") || n.contains("headphone")
                    || n.contains("casque") || n.contains("écouteur") || n.contains("ecouteur")
                    || n.contains("buds") || n.contains("bose") || n.contains("sony")
                    || n.contains("wh-") || n.contains("wf-") || n.contains("jbl")
                    || n.contains("sennheiser") || n.contains("marshall") {
                    return true
                }
            }
        }
        return false
    }

    static func activeOutputSummary() -> String {
        let outputs = AVAudioSession.sharedInstance().currentRoute.outputs
        let names = outputs.map(\.portName).filter { !$0.isEmpty }
        let nameStr = names.isEmpty ? "Sortie système" : names.joined(separator: ", ")
        if isHeadphoneRoute() {
            return "\(nameStr) (Casque détecté — stéréo PCM & voix claires)"
        }
        return "\(nameStr) (TV / HomePod — stéréo PCM anti-saccades)"
    }
}

@MainActor
final class SubtitleVoiceController: ObservableObject {
    @Published var currentText: String = ""
    @Published var cuesCount: Int = 0
    @Published var isLoadingSubtitles: Bool = false
    @Published var statusMessage: String = ""
    @Published var isReadingEnabled: Bool = true
    @Published var readMode: SubtitleReadMode = .neural
    @Published var speechRate: Float = 0.54
    @Published var neuralVoiceId: String = "fr-FR-HenriNeural"
    @Published var neuralVolume: Float = 0.65
    @Published var neuralRate: Float = 1.0
    @Published var timeOffset: Double = 0.0
    @Published var nativeMKVTracks: [MKVSubtitleTrackInfo] = []
    @Published var selectedNativeMKVTrackNumber: Int? = nil

    private var cues: [SubtitleCue] = []
    private var nativeMKVCuesByTrack: [Int: [SubtitleCue]] = [:]
    private let mkvStreamer = MKVSubtitleStreamer()
    private var lastSpokenCueId: Int?
    private var lastSpokenCueStart: Double = -1000
    private var lastSpokenAt: Date = .distantPast
    private var lastSpokenText: String = ""
    private var lastSpokenNormText: String = ""
    private var hasConfiguredAudioSession: Bool = false
    private let synthesizer = AVSpeechSynthesizer()
    private var neuralAudioPlayer: AVAudioPlayer?
    private var neuralCache: [String: Data] = [:]
    private var neuralCacheOrder: [String] = []
    private var neuralInFlight: Set<String> = []
    private var neuralPlayGen: Int = 0
    private var timeObserver: Any?
    private weak var observedPlayer: AVPlayer?
    private var growingRefreshTask: Task<Void, Never>?

    init() {}

    deinit {}

    func configure(
        enabled: Bool,
        mode: SubtitleReadMode,
        rate: Float,
        offset: Double = 0.0,
        neuralVoice: String = "fr-FR-HenriNeural",
        neuralVolume: Float = 0.65,
        neuralRate: Float = 1.0
    ) {
        self.isReadingEnabled = enabled
        self.readMode = mode
        self.speechRate = rate
        self.timeOffset = offset
        let cleanVoice = neuralVoice.isEmpty ? "fr-FR-HenriNeural" : neuralVoice
        let clampedRate = min(max(neuralRate, 0.75), 1.50)
        if self.neuralVoiceId != cleanVoice || abs(self.neuralRate - clampedRate) > 0.01 {
            clearNeuralCache()
        }
        self.neuralVoiceId = cleanVoice
        self.neuralRate = clampedRate
        applyNeuralVolume(neuralVolume)
    }

    func applyNeuralVolume(_ vol: Float) {
        let clamped = min(max(vol, 0.10), 1.50)
        self.neuralVolume = clamped
        self.neuralAudioPlayer?.volume = clamped
    }

    func clearNeuralCache() {
        neuralCache.removeAll()
        neuralCacheOrder.removeAll()
        neuralInFlight.removeAll()
    }

    func clearSubtitles() {
        growingRefreshTask?.cancel()
        growingRefreshTask = nil
        selectedNativeMKVTrackNumber = nil
        cues = []
        cuesCount = 0
        currentText = ""
        lastSpokenCueId = nil
        statusMessage = ""
        stopSpeaking()
    }

    func stopNativeMKVStream() {
        mkvStreamer.stop()
        nativeMKVTracks = []
        nativeMKVCuesByTrack = [:]
        selectedNativeMKVTrackNumber = nil
    }

    func startNativeMKVStream(url: URL, autoSelectIfNoExternalFR: Bool, onAutoSelected: @escaping () -> Void) {
        mkvStreamer.stop()
        nativeMKVTracks = []
        nativeMKVCuesByTrack = [:]
        selectedNativeMKVTrackNumber = nil

        if autoSelectIfNoExternalFR {
            statusMessage = "Analyse sous-titres MKV..."
        }

        mkvStreamer.start(
            url: url,
            onTracks: { [weak self] tracks in
                guard let self else { return }
                self.nativeMKVTracks = tracks
                let bestFrenchFull = tracks.first(where: { $0.isFrench && !$0.isEffectivelyForced })
                    ?? tracks.first(where: \.isFrench)
                if autoSelectIfNoExternalFR, let best = bestFrenchFull ?? (self.cues.isEmpty ? tracks.first : nil) {
                    self.selectedNativeMKVTrackNumber = best.trackNumber
                    self.lastSpokenCueId = nil
                    self.currentText = ""
                    let existing = self.nativeMKVCuesByTrack[best.trackNumber] ?? []
                    if !existing.isEmpty {
                        self.cues = existing
                        self.cuesCount = existing.count
                        self.statusMessage = "\(best.displayLabel) • \(existing.count) lignes"
                    } else {
                        self.statusMessage = "\(best.displayLabel) (chargement...)"
                    }
                    onAutoSelected()
                }
            },
            onBatch: { [weak self] trackNum, batch in
                guard let self, !batch.isEmpty else { return }
                var list = self.nativeMKVCuesByTrack[trackNum] ?? []
                list.append(contentsOf: batch)
                if list.count > 1 {
                    list.sort { $0.startTime < $1.startTime }
                }
                self.nativeMKVCuesByTrack[trackNum] = list

                if self.selectedNativeMKVTrackNumber == trackNum {
                    self.cues = list
                    self.cuesCount = list.count
                    let lbl = self.nativeMKVTracks.first(where: { $0.trackNumber == trackNum })?.displayLabel ?? "MKV"
                    self.statusMessage = "\(lbl) • \(list.count) lignes"
                }
            },
            onFinished: { [weak self] total in
                guard let self else { return }
                if let sel = self.selectedNativeMKVTrackNumber {
                    let cnt = self.nativeMKVCuesByTrack[sel]?.count ?? 0
                    if cnt > 0 {
                        let lbl = self.nativeMKVTracks.first(where: { $0.trackNumber == sel })?.displayLabel ?? "MKV"
                        self.statusMessage = "\(lbl) • \(cnt) lignes (complet)"
                    }
                } else if total == 0 && self.cues.isEmpty {
                    self.statusMessage = ""
                }
            }
        )
    }

    func selectNativeMKVTrack(_ trackNumber: Int) {
        growingRefreshTask?.cancel()
        growingRefreshTask = nil
        selectedNativeMKVTrackNumber = trackNumber
        lastSpokenCueId = nil
        currentText = ""
        let list = nativeMKVCuesByTrack[trackNumber] ?? []
        cues = list
        cuesCount = list.count
        let lbl = nativeMKVTracks.first(where: { $0.trackNumber == trackNumber })?.displayLabel ?? "MKV"
        statusMessage = list.isEmpty ? "\(lbl) (chargement...)" : "\(lbl) • \(list.count) lignes"
    }

    private static var lastWarmUpAt: Date = .distantPast

    /// Le moteur Voix HD Apple se connecte directement à Microsoft Edge Neural TTS v2 (0 serveur cloud, illimité).
    static func warmUpNeuralServer() {
        // Plus besoin de réveiller Render : connexion directe native à Microsoft Edge TTS !
    }

    func load(from urlString: String, isGrowingVTT: Bool = false, aroundTime: Double = 0) async {
        growingRefreshTask?.cancel()
        growingRefreshTask = nil
        isLoadingSubtitles = true
        statusMessage = "Chargement des sous-titres..."
        defer { isLoadingSubtitles = false }

        do {
            let raw = try await StremioClient.shared.downloadSubtitleText(from: urlString)
            let parsed = SubtitleParser.parse(raw)
            self.cues = parsed
            self.cuesCount = parsed.count
            self.currentText = ""
            self.lastSpokenCueId = nil
            self.statusMessage = parsed.isEmpty ? "Sous-titres en cours d'extraction..." : "\(parsed.count) lignes chargées"
            if !parsed.isEmpty && isReadingEnabled && readMode == .neural {
                prefetchUpcomingNeuralTts(aroundTime: max(0, aroundTime + timeOffset))
            }

            if isGrowingVTT || (urlString.contains("/hls/") && urlString.hasSuffix(".vtt")) {
                growingRefreshTask = Task { [weak self] in
                    let delays: [UInt64] = [
                        1_500_000_000, 2_500_000_000, 3_500_000_000, 4_500_000_000,
                        5_000_000_000, 5_000_000_000, 6_000_000_000, 6_000_000_000,
                        8_000_000_000, 8_000_000_000, 10_000_000_000, 10_000_000_000
                    ]
                    for ns in delays {
                        try? await Task.sleep(nanoseconds: ns)
                        guard !Task.isCancelled, let self else { return }
                        if let updatedRaw = try? await StremioClient.shared.downloadSubtitleText(from: urlString) {
                            let updated = SubtitleParser.parse(updatedRaw)
                            if updated.count > self.cues.count {
                                self.cues = updated
                                self.cuesCount = updated.count
                                self.statusMessage = "\(updated.count) lignes chargées"
                            }
                        }
                    }
                }
            }
        } catch {
            self.cues = []
            self.cuesCount = 0
            self.currentText = ""
            self.statusMessage = "Erreur sous-titres"
        }
    }

    func attach(to player: AVPlayer) {
        detach()
        configureAudioSession()
        observedPlayer = player
        let interval = CMTime(seconds: 0.25, preferredTimescale: 600)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                self?.handleTimeUpdate(seconds: time.seconds, isPlaying: player.rate > 0)
            }
        }
    }

    func detach() {
        growingRefreshTask?.cancel()
        growingRefreshTask = nil
        mkvStreamer.stop()
        nativeMKVTracks = []
        nativeMKVCuesByTrack = [:]
        selectedNativeMKVTrackNumber = nil
        if let obs = timeObserver, let player = observedPlayer {
            player.removeTimeObserver(obs)
        }
        timeObserver = nil
        observedPlayer = nil
        currentText = ""
        stopSpeaking()
    }

    func prepareAudioSession() {
        guard !hasConfiguredAudioSession else { return }
        hasConfiguredAudioSession = true
        configureAudioSession()
    }

    func resetSpokenTracking() {
        lastSpokenCueId = nil
        lastSpokenCueStart = -1000
        lastSpokenText = ""
        lastSpokenNormText = ""
    }

    private func normalizeForDedup(_ raw: String) -> String {
        let folded = raw
            .lowercased()
            .replacingOccurrences(of: #"[^\p{L}\p{N}]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return folded
    }

    func updateExternalTime(seconds: Double, isPlaying: Bool) {
        handleTimeUpdate(seconds: seconds, isPlaying: isPlaying)
    }

    func testFrenchVoice() {
        configureAudioSession()
        lastSpokenText = ""
        lastSpokenAt = .distantPast
        speak("Bonjour, la voix française HD PirateFlix est prête.", force: true)
    }

    func stopSpeaking() {
        neuralPlayGen += 1
        neuralAudioPlayer?.stop()
        neuralAudioPlayer = nil
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func configureAudioSession() {
        // CRITIQUE STABILITÉ VOICEOVER APPLE TV (tvOS + HomePod / HDMI / AirPods) :
        // 1) Ne JAMAIS appeler `setPreferredOutputNumberOfChannels(...)` : forcer le nombre de canaux CoreAudio
        //    pendant l'ouverture de VLCKit corrompt le bus audio `audiomxd` et coupe VoiceOver dans TOUT tvOS jusqu'au redémarrage !
        // 2) Ne JAMAIS rappeler `setCategory`/`setActive` depuis `routeChangeNotification` ni en cours de lecture VLCKit.
        // 3) Toujours utiliser `.playback` + `.moviePlayback` + `[.mixWithOthers]` (jamais `.duckOthers`, jamais de reconfiguration concurrente) :
        //    exactement la configuration saine et stable de v3.4–v3.8 où VoiceOver lisait parfaitement sans jamais se couper !
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .moviePlayback, options: [.mixWithOthers])
            try session.setActive(true)
        } catch {
            // Non-fatal
        }
    }

    private func handleTimeUpdate(seconds: Double, isPlaying: Bool) {
        guard seconds.isFinite, !cues.isEmpty else { return }

        if !isPlaying {
            stopSpeaking()
            return
        }

        let targetTime = seconds + timeOffset
        if isReadingEnabled && readMode == .neural {
            prefetchUpcomingNeuralTts(aroundTime: targetTime)
        }
        if let cue = findCue(at: targetTime) {
            if currentText != cue.text {
                currentText = cue.text
            }
            let norm = normalizeForDedup(cue.text)
            let isSameCueTime = abs(cue.startTime - lastSpokenCueStart) < 2.2
            let isRecentSameText = !norm.isEmpty && norm == lastSpokenNormText && Date().timeIntervalSince(lastSpokenAt) < 15.0
            if isReadingEnabled && lastSpokenCueId != cue.id && !isRecentSameText && !(isSameCueTime && norm == lastSpokenNormText) {
                lastSpokenCueId = cue.id
                lastSpokenCueStart = cue.startTime
                speak(cue.text)
            }
        } else {
            if !currentText.isEmpty {
                currentText = ""
            }
        }
    }

    private func findCue(at time: Double) -> SubtitleCue? {
        // Recherche binaire rapide (O(log n)) pour des fichiers de 1500+ lignes
        var low = 0
        var high = cues.count - 1
        var candidate = -1
        while low <= high {
            let mid = (low + high) / 2
            if cues[mid].startTime <= time {
                candidate = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        guard candidate >= 0 else { return nil }
        // Vérifie la ligne candidate et jusqu'à 2 précédentes en cas de chevauchement
        for idx in stride(from: candidate, through: max(0, candidate - 2), by: -1) {
            let c = cues[idx]
            if time >= c.startTime && time <= c.endTime {
                return c
            }
        }
        return nil
    }

    private func neuralCacheKey(text: String, voice: String, rate: Float) -> String {
        return "\(voice)|\(String(format: "%.2f", rate))|\(text)"
    }

    private func fetchNeuralMp3(text: String, voice: String, rate: Float) async -> Data? {
        let key = neuralCacheKey(text: text, voice: voice, rate: rate)
        if let cached = neuralCache[key] { return cached }

        // 1) Moteur DIRECT natif Microsoft Edge Neural TTS v2 (0 serveur cloud, 100 % gratuit & illimité)
        var mp3Data = await EdgeNeuralTtsClient.shared.synthesize(text: text, voice: voice, rate: rate)

        // 2) Repli passerelle cloud uniquement si le direct échoue
        if mp3Data == nil || (mp3Data?.count ?? 0) < 128 {
            var comps = URLComponents(string: "https://pinceflix-edge-gateway.pinceflix-ezio.workers.dev/tts")
            comps?.queryItems = [
                URLQueryItem(name: "text", value: text),
                URLQueryItem(name: "voice", value: voice),
                URLQueryItem(name: "rate", value: String(format: "%.2f", rate))
            ]
            if let url = comps?.url {
                var req = URLRequest(url: url)
                req.timeoutInterval = 8
                if let (data, resp) = try? await URLSession.shared.data(for: req),
                   let http = resp as? HTTPURLResponse, http.statusCode == 200, data.count > 128 {
                    mp3Data = data
                }
            }
        }

        guard let data = mp3Data, data.count >= 128 else { return nil }
        neuralCache[key] = data
        neuralCacheOrder.append(key)
        while neuralCacheOrder.count > 80 {
            let oldest = neuralCacheOrder.removeFirst()
            neuralCache.removeValue(forKey: oldest)
        }
        return data
    }

    private func prefetchUpcomingNeuralTts(aroundTime targetTime: Double) {
        guard !cues.isEmpty, neuralInFlight.count < 4 else { return }
        var lo = 0
        var hi = cues.count - 1
        var ans = cues.count
        while lo <= hi {
            let mid = (lo + hi) / 2
            if cues[mid].endTime >= targetTime {
                ans = mid
                hi = mid - 1
            } else {
                lo = mid + 1
            }
        }
        guard ans < cues.count else { return }
        let voice = neuralVoiceId
        let rate = neuralRate
        let upper = min(cues.count - 1, ans + 4)
        for i in ans...upper {
            if neuralInFlight.count >= 4 { break }
            let txt = cues[i].text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !txt.isEmpty, txt.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            let key = neuralCacheKey(text: txt, voice: voice, rate: rate)
            if neuralCache[key] != nil || neuralInFlight.contains(key) { continue }
            neuralInFlight.insert(key)
            Task { [weak self] in
                _ = await self?.fetchNeuralMp3(text: txt, voice: voice, rate: rate)
                self?.neuralInFlight.remove(key)
            }
        }
    }

    private func startNeuralAudioPlayer(data: Data) {
        do {
            neuralAudioPlayer?.stop()
            let player = try AVAudioPlayer(data: data)
            player.volume = min(max(neuralVolume, 0.10), 1.50)
            player.prepareToPlay()
            player.play()
            neuralAudioPlayer = player
        } catch {
            // Repli silencieux si decode échoue
        }
    }

    private func playNeuralTts(_ text: String, force: Bool = false) {
        neuralPlayGen += 1
        let myGen = neuralPlayGen
        let voice = neuralVoiceId
        let rate = neuralRate
        let key = neuralCacheKey(text: text, voice: voice, rate: rate)
        if let cached = neuralCache[key] {
            startNeuralAudioPlayer(data: cached)
            return
        }
        // Secours instantané sur cold-start serveur Render :
        // si la Voix HD met > 700 ms (réveil du serveur), lit la 1re réplique immédiatement avec la voix FR locale
        // afin d'éviter tout délai silencieux au démarrage de l'épisode !
        var fallbackFired = false
        let fallbackTask: Task<Void, Never>? = force ? nil : Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled, let self, myGen == self.neuralPlayGen, self.isReadingEnabled, !fallbackFired else { return }
            fallbackFired = true
            self.speakWithSynthesizer(text)
        }
        Task { [weak self] in
            guard let self else { return }
            let data = await self.fetchNeuralMp3(text: text, voice: voice, rate: rate)
            fallbackTask?.cancel()
            if let data,
               !fallbackFired,
               myGen == self.neuralPlayGen,
               (force || self.isReadingEnabled) {
                self.startNeuralAudioPlayer(data: data)
            } else if data == nil,
                      !fallbackFired,
                      myGen == self.neuralPlayGen,
                      (force || self.isReadingEnabled) {
                fallbackFired = true
                self.speakWithSynthesizer(text)
            }
        }
    }

    private func speak(_ text: String, force: Bool = false) {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, cleaned.contains(where: { $0.isLetter || $0.isNumber }) else { return }
        let norm = normalizeForDedup(cleaned)
        guard !norm.isEmpty else { return }
        let now = Date()
        if !force {
            if norm == lastSpokenNormText && now.timeIntervalSince(lastSpokenAt) < 15.0 {
                return
            }
            if readMode == .voiceOver && now.timeIntervalSince(lastSpokenAt) < 0.25 {
                return
            }
        }
        lastSpokenAt = now
        lastSpokenText = cleaned
        lastSpokenNormText = norm

        switch readMode {
        case .neural:
            playNeuralTts(cleaned, force: force)
        case .voiceOver:
            // Utilise EXCLUSIVEMENT le vrai VoiceOver Apple forcé en français (fr-FR), sans file bloquante ni latence
            if UIAccessibility.isVoiceOverRunning {
                let attributed = NSAttributedString(
                    string: cleaned,
                    attributes: [
                        .accessibilitySpeechLanguage: "fr-FR",
                        .accessibilitySpeechQueueAnnouncement: false
                    ]
                )
                UIAccessibility.post(notification: .announcement, argument: attributed)
            }
        case .frenchSpeech:
            speakWithSynthesizer(cleaned)
        }
    }

    private func speakWithSynthesizer(_ text: String) {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = bestFrenchVoice()
        utterance.rate = min(max(speechRate, AVSpeechUtteranceMinimumSpeechRate), AVSpeechUtteranceMaximumSpeechRate)
        utterance.volume = 1.0
        synthesizer.speak(utterance)
    }

    private func bestFrenchVoice() -> AVSpeechSynthesisVoice? {
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.lowercased().hasPrefix("fr") }
        if let premium = voices.first(where: { $0.quality == .premium }) { return premium }
        if let enhanced = voices.first(where: { $0.quality == .enhanced }) { return enhanced }
        return AVSpeechSynthesisVoice(language: "fr-FR")
    }
}
