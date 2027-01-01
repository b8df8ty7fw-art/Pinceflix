import SwiftUI
import AVFoundation
import CoreMedia
import UIKit

enum IntroSoundMode: String, Codable, CaseIterable, Identifiable {
    case custom = "custom"
    case tudum = "tudum"
    case mute = "mute"

    var id: String { rawValue }
    var label: String {
        switch self {
        case .custom: return "Audio PINCEFLIX (« J'aime l'argent »)"
        case .tudum: return "Tu-dum Cinéma"
        case .mute: return "Muet"
        }
    }
}

/// Pré-charge l'audio d'intro une seule fois en mémoire pour éviter tout gel au démarrage.
private enum IntroAudioCache {
    static let customMp3Data: Data? = {
        guard let url = Bundle.main.url(forResource: "intro-audio", withExtension: "mp3") else { return nil }
        return try? Data(contentsOf: url)
    }()

    static let tudumWavData: Data = {
        let sampleRate = 44100
        let totalSamples = Int(Double(sampleRate) * 1.85)
        var pcm = [Int16](repeating: 0, count: totalSamples)
        for i in 0..<totalSamples {
            let t = Double(i) / Double(sampleRate)
            var sample = 0.0
            if t >= 0.05 && t <= 0.36 {
                let dt = t - 0.05
                let env = min(dt / 0.018, 1.0) * exp(-dt * 9.0)
                let freq = 122.0 - 58.0 * min(dt / 0.25, 1.0)
                sample += sin(2.0 * .pi * freq * dt) * env * 0.62
                sample += sin(2.0 * .pi * 58.0 * dt) * env * 0.32
            }
            if t >= 0.35 {
                let dt = t - 0.35
                let env1 = min(dt / 0.022, 1.0) * exp(-dt * 2.5)
                let freq1 = 96.0 - 48.0 * min(dt / 0.85, 1.0)
                sample += sin(2.0 * .pi * freq1 * dt) * env1 * 0.78
                let env2 = min(dt / 0.05, 1.0) * exp(-dt * 1.7)
                sample += sin(2.0 * .pi * 138.6 * dt) * env2 * 0.22
                sample += sin(2.0 * .pi * 207.6 * dt) * env2 * 0.14
            }
            pcm[i] = Int16(max(-1.0, min(1.0, sample)) * 32000.0)
        }
        var data = Data()
        let byteRate = UInt32(sampleRate * 2)
        let dataSize = UInt32(pcm.count * 2)
        let chunkSize = UInt32(36 + dataSize)
        data.append("RIFF".data(using: .ascii)!)
        data.append(withUnsafeBytes(of: chunkSize.littleEndian) { Data($0) })
        data.append("WAVE".data(using: .ascii)!)
        data.append("fmt ".data(using: .ascii)!)
        data.append(withUnsafeBytes(of: UInt32(16).littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: UInt16(1).littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: UInt16(1).littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: UInt32(sampleRate).littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: byteRate.littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: UInt16(2).littleEndian) { Data($0) })
        data.append(withUnsafeBytes(of: UInt16(16).littleEndian) { Data($0) })
        data.append("data".data(using: .ascii)!)
        data.append(withUnsafeBytes(of: dataSize.littleEndian) { Data($0) })
        pcm.withUnsafeBytes { data.append(contentsOf: $0) }
        return data
    }()
}

struct IntroView: View {
    @EnvironmentObject var appState: AppState
    let onFinish: () -> Void

    var body: some View {
        if appState.isPirateFlixTheme {
            PirateFlixVideoIntroView(onFinish: onFinish)
        } else {
            PinceflixClassicIntroView(onFinish: onFinish)
        }
    }
}

private struct PirateAVPlayerLayerView: UIViewRepresentable {
    let player: AVPlayer

    final class PlayerHostView: UIView {
        override static var layerClass: AnyClass { AVPlayerLayer.self }
        var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
    }

    func makeUIView(context: Context) -> PlayerHostView {
        let v = PlayerHostView()
        v.backgroundColor = .black
        v.playerLayer.videoGravity = .resizeAspect
        v.playerLayer.player = player
        return v
    }

    func updateUIView(_ uiView: PlayerHostView, context: Context) {
        if uiView.playerLayer.player !== player {
            uiView.playerLayer.player = player
        }
    }
}

private struct IntroInvisibleButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}

private struct PirateFlixVideoIntroView: View {
    @EnvironmentObject var appState: AppState
    let onFinish: () -> Void

    @State private var player: AVPlayer? = nil
    @State private var endObserver: NSObjectProtocol? = nil
    @State private var timeObserver: Any? = nil
    @State private var finished = false
    @State private var appearedUptime: TimeInterval = 0
    #if os(tvOS)
    @FocusState private var okSkipFocused: Bool
    #endif

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.black.ignoresSafeArea()
            if let player {
                PirateAVPlayerLayerView(player: player)
                    .ignoresSafeArea()
            }
            #if os(tvOS)
            // Ancre invisible sans texte : seul l'appui sur OK de la télécommande saute l'intro proprement en fondu
            Button(action: { completeNow(userSkipped: true) }) {
                Color.clear
                    .frame(width: 2, height: 2)
                    .opacity(0.001)
            }
            .buttonStyle(IntroInvisibleButtonStyle())
            .focused($okSkipFocused)
            .accessibilityLabel("Introduction PirateFlix")
            #endif
        }
        .contentShape(Rectangle())
        #if !os(tvOS)
        .onTapGesture { completeNow(userSkipped: true) }
        #endif
        .onAppear {
            appearedUptime = ProcessInfo.processInfo.systemUptime
            #if canImport(AVFoundation)
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
            try? AVAudioSession.sharedInstance().setActive(true)
            #endif
            #if os(tvOS)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) {
                okSkipFocused = true
            }
            #endif
            let voiceIdx = appState.pickNextPirateIntroIndex()
            guard let url = Bundle.main.url(forResource: "intro-pirate-\(voiceIdx)", withExtension: "mp4")
                ?? Bundle.main.url(forResource: "intro-pirate-1", withExtension: "mp4") else {
                completeNow()
                return
            }
            let item = AVPlayerItem(url: url)
            let p = AVPlayer(playerItem: item)
            p.isMuted = (appState.introSoundMode == .mute)
            p.volume = 1.0
            player = p
            // Amorcer le fondu enchaîné ~0.72 s avant la fin de la vidéo pour une entrée cinéma 100 % fluide
            let interval = CMTime(seconds: 0.05, preferredTimescale: 600)
            timeObserver = p.addPeriodicTimeObserver(forInterval: interval, queue: .main) { currentTime in
                guard !finished else { return }
                let dur = item.duration.seconds
                let cur = currentTime.seconds
                if dur.isFinite && dur > 1.5 && cur.isFinite && (dur - cur) <= 0.72 {
                    completeNow()
                }
            }
            endObserver = NotificationCenter.default.addObserver(
                forName: .AVPlayerItemDidPlayToEndTime,
                object: item,
                queue: .main
            ) { _ in
                completeNow()
            }
            p.play()
        }
        .task {
            try? await Task.sleep(nanoseconds: 11_800_000_000)
            if !Task.isCancelled {
                await MainActor.run { completeNow() }
            }
        }
        .onDisappear {
            cleanup()
        }
    }

    private func cleanup() {
        if let obs = timeObserver, let p = player {
            p.removeTimeObserver(obs)
            timeObserver = nil
        }
        if let obs = endObserver {
            NotificationCenter.default.removeObserver(obs)
            endObserver = nil
        }
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
    }

    private func fadeOutPlayerAudio(_ p: AVPlayer?) {
        guard let p, !p.isMuted, p.volume > 0.01 else { return }
        let startVol = p.volume
        Task { @MainActor in
            let steps = 12
            for i in 1...steps {
                p.volume = max(0, startVol * (1.0 - Float(i) / Float(steps)))
                try? await Task.sleep(nanoseconds: 38_000_000)
            }
        }
    }

    private func completeNow(userSkipped: Bool = false) {
        guard !finished else { return }
        if userSkipped && (ProcessInfo.processInfo.systemUptime - appearedUptime) < 0.55 { return }
        finished = true
        // Ne PAS détruire la couche vidéo avant la fin du fondu SwiftUI (évite le flash noir sec !) — cleanup() se fait dans onDisappear.
        fadeOutPlayerAudio(player)
        onFinish()
    }
}

private struct PinceflixClassicIntroView: View {
    @EnvironmentObject var appState: AppState
    let onFinish: () -> Void

    @State private var bannerOpacity: Double = 0.0
    @State private var bannerScaleX: CGFloat = 0.86
    @State private var bannerScaleY: CGFloat = 0.86
    @State private var clawOpacity: Double = 0.0
    @State private var clawScale: CGFloat = 0.78
    @State private var ribbonSpread: CGFloat = 0.20
    @State private var ribbonOpacity: Double = 0.0
    @State private var audioPlayer: AVAudioPlayer?
    @State private var finished = false
    #if os(tvOS)
    @FocusState private var okSkipFocused: Bool
    #endif

    private let spectrumColors: [Color] = [
        Color(red: 0.6, green: 0.1, blue: 0.1),
        Color(red: 0.9, green: 0.04, blue: 0.08),
        .orange, .yellow, .white, .cyan, .blue, .purple, .pink,
        Color(red: 0.9, green: 0.04, blue: 0.08), .orange, .purple
    ]

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            // Spectre lumineux façon Netflix rendu sur un seul calque GPU Metal (60 ips fluide en 4K)
            HStack(spacing: 10) {
                ForEach(Array(spectrumColors.enumerated()), id: \.offset) { _, color in
                    LinearGradient(colors: [.clear, color, .clear], startPoint: .top, endPoint: .bottom)
                        .frame(width: 12)
                        .ignoresSafeArea()
                }
            }
            .drawingGroup()
            .scaleEffect(x: ribbonSpread, y: 1.05)
            .opacity(ribbonOpacity)
            .accessibilityHidden(true)

            // Phase 1 & 2 : Logo PINCEFLIX pré-décodé en cache avec fondu sans bordure vers le noir pur #000000
            if let banner = ImageAssetCache.bannerImage {
                Image(uiImage: banner)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .overlay(
                        RadialGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .clear, location: 0.62),
                                .init(color: .black.opacity(0.88), location: 0.90),
                                .init(color: .black, location: 1.0)
                            ],
                            center: .center,
                            startRadius: 20,
                            endRadius: bannerMaxWidth * 0.56
                        )
                    )
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.0),
                                .init(color: .white, location: 0.10),
                                .init(color: .white, location: 0.90),
                                .init(color: .clear, location: 1.0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(maxWidth: bannerMaxWidth)
                    .scaleEffect(x: bannerScaleX, y: bannerScaleY)
                    .opacity(bannerOpacity)
                    .accessibilityLabel("Pinceflix")
            }

            // Phase 2 & 3 : Pince P pré-décodée avec zoom fluide maîtrisé (pas d'explosion texture GPU 4K)
            if let img = ImageAssetCache.clawImage {
                Image(uiImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: clawHeight)
                    .scaleEffect(clawScale)
                    .opacity(clawOpacity)
                    .accessibilityHidden(true)
            }
            #if os(tvOS)
            Button(action: completeIntro) {
                Color.clear
                    .frame(width: 2, height: 2)
                    .opacity(0.001)
            }
            .buttonStyle(IntroInvisibleButtonStyle())
            .focused($okSkipFocused)
            .accessibilityLabel("Introduction Pinceflix")
            #endif
        }
        .contentShape(Rectangle())
        #if !os(tvOS)
        .onTapGesture { completeIntro() }
        #endif
        .onAppear {
            #if os(tvOS)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                okSkipFocused = true
            }
            #endif
        }
        .task {
            // Audio préparé hors thread UI avec catégorie .ambient (ne déclenche JAMAIS de bascule HDR/HDMI moviePlayback au lancement !)
            startIntroSoundAsync(mode: appState.introSoundMode)

            // Laisse 1 frame au rendu initial avant de démarrer l'animation 60 ips
            try? await Task.sleep(nanoseconds: 40_000_000)
            guard !Task.isCancelled, !finished else { return }

            // Phase 1 : Apparition fluide du vrai logo PINCEFLIX
            withAnimation(.easeOut(duration: 0.50)) {
                bannerOpacity = 1.0
                bannerScaleX = 1.0
                bannerScaleY = 1.0
            }

            try? await Task.sleep(nanoseconds: 1_100_000_000)
            guard !Task.isCancelled, !finished else { return }

            // Phase 2 : Resserrement horizontal vers le centre + apparition de la pince P
            withAnimation(.easeInOut(duration: 0.40)) {
                bannerScaleX = 0.14
                bannerScaleY = 1.03
                bannerOpacity = 0.0
                clawOpacity = 1.0
                clawScale = 1.08
                ribbonOpacity = 0.78
                ribbonSpread = 1.35
            }

            try? await Task.sleep(nanoseconds: 380_000_000)
            guard !Task.isCancelled, !finished else { return }

            // Phase 3 : Grand zoom fluide sur la pince P + spectre lumineux
            withAnimation(.timingCurve(0.32, 0.0, 0.14, 1.0, duration: 0.90)) {
                clawScale = 6.5
                clawOpacity = 0.0
                ribbonSpread = 4.6
                ribbonOpacity = 0.90
            }

            try? await Task.sleep(nanoseconds: 550_000_000)
            guard !Task.isCancelled, !finished else { return }

            withAnimation(.easeOut(duration: 0.38)) {
                ribbonOpacity = 0.0
            }

            try? await Task.sleep(nanoseconds: 400_000_000)
            guard !Task.isCancelled, !finished else { return }
            completeIntro()
        }
        .onDisappear {
            audioPlayer?.stop()
            audioPlayer = nil
        }
    }

    private var bannerMaxWidth: CGFloat {
        #if os(tvOS)
        return 920
        #else
        return 460
        #endif
    }

    private var clawHeight: CGFloat {
        #if os(tvOS)
        return 220
        #else
        return 130
        #endif
    }

    private func completeIntro() {
        guard !finished else { return }
        finished = true
        audioPlayer?.setVolume(0, fadeDuration: 0.42)
        onFinish()
    }

    private func startIntroSoundAsync(mode: IntroSoundMode) {
        guard mode != .mute else { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let data: Data
            switch mode {
            case .custom:
                data = IntroAudioCache.customMp3Data ?? IntroAudioCache.tudumWavData
            case .tudum:
                data = IntroAudioCache.tudumWavData
            case .mute:
                return
            }
            do {
                let session = AVAudioSession.sharedInstance()
                #if os(tvOS)
                // IMPORTANT tvOS 4K HDR : .ambient pour ne pas provoquer d'écran noir / bascule HDMI au lancement !
                try session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
                #else
                // iPhone / iPad : .playback joue le son d'intro même si le bouton silencieux matériel est activé !
                try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
                #endif
                try session.setActive(true)
                let player = try AVAudioPlayer(data: data)
                player.volume = 0.95
                player.prepareToPlay()
                DispatchQueue.main.async {
                    guard !self.finished else { return }
                    player.play()
                    self.audioPlayer = player
                }
            } catch {}
        }
    }
}
