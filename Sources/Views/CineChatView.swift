import SwiftUI

struct CineChatView: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var voice = CinephileVoiceController()

    @State private var pickedItem: MetaPreview?
    @State private var pickedRuntime: Int = 0
    @State private var pickedAiPitch: String = ""
    @State private var pickedAlternatives: [CinephileAlternative] = []
    @State private var selectedItemForDetail: MetaPreview?
    @State private var isLoading = false
    @State private var queryGeneration: Int = 0

    @State private var aiCtx = CinephileQueryContext(type: "movie")
    @State private var aiExcludedIds: Set<String> = []
    @State private var aiExcludedTitles: Set<String> = []
    @State private var aiTranscript: String = ""
    @State private var aiStatus: String = "Parlez ou écrivez votre envie : CinéChat vous conseille à voix haute !"
    @State private var aiTextInput: String = ""

    #if os(tvOS)
    private enum CineChatTvFocus: Hashable {
        case autoVoice, another, dictation, voiceToggle, watch, fav, cardAnother, like, dislike
    }
    @FocusState private var tvFocus: CineChatTvFocus?
    #endif

    var body: some View {
        #if os(tvOS)
        content
            .navigationDestination(item: $selectedItemForDetail) { item in
                DetailView(preview: item)
            }
            .onDisappear { voice.stopSpeaking() }
        #else
        NavigationStack {
            content
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        TopBarProfileButton(compact: true)
                    }
                }
        }
        .onDisappear {
            voice.stopSpeaking()
            voice.stopListeningInternal()
        }
        #endif
    }

    private var content: some View {
        ZStack {
            AppBrandTheme.bg.ignoresSafeArea()

            #if os(tvOS)
            VStack(spacing: 16) {
                HStack(spacing: 14) {
                    HStack(spacing: 10) {
                        CineChatPopcornMicIcon(size: 24)
                            .foregroundStyle(AppBrandTheme.accentBright)
                        Text("CinéChat")
                            .font(.title2.weight(.black))
                            .foregroundStyle(.white)
                    }

                    Spacer(minLength: 10)

                    Button {
                        appState.cinechatAutoVoice.toggle()
                        appState.saveAccessibilitySettings()
                        if !appState.cinechatAutoVoice { voice.stopSpeaking() }
                        else if !voice.lastSpokenText.isEmpty {
                            voice.speak(voice.lastSpokenText, preferredVoice: appState.neuralTtsVoice, autoEnabled: true, force: true)
                        }
                    } label: {
                        Label(appState.cinechatAutoVoice ? "Voix auto : ON" : "Voix auto : OFF", systemImage: appState.cinechatAutoVoice ? "speaker.wave.2.fill" : "speaker.slash.fill")
                            .font(.callout.bold())
                    }
                    .focused($tvFocus, equals: .autoVoice)
                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: appState.cinechatAutoVoice, horizontalPadding: 18, verticalPadding: 10))

                    Button {
                        guard !isLoading else { return }
                        Task { await runAiQuery(aiCtx.lastQuery.isEmpty ? "Un excellent film culte surprenant" : "Un autre") }
                    } label: {
                        Label(isLoading ? "…" : "Autre proposition", systemImage: "shuffle")
                            .font(.callout.bold())
                    }
                    .focused($tvFocus, equals: .another)
                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: true, horizontalPadding: 20, verticalPadding: 10))
                }
                .padding(.horizontal, 44)
                .focusSection()

                HStack(spacing: 16) {
                    HStack(spacing: 10) {
                        Image(systemName: "mic.circle.fill")
                            .font(.title2)
                            .foregroundStyle(AppBrandTheme.accentBright)
                        TextField("Maintenez Micro Siri Remote et parlez (ex : film d'horreur < 2h classique niche)…", text: $aiTextInput)
                            .focused($tvFocus, equals: .dictation)
                            .onSubmit {
                                let q = aiTextInput.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !q.isEmpty {
                                    aiTextInput = ""
                                    Task { await runAiQuery(q) }
                                }
                            }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Color.white.opacity(0.09))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .frame(maxWidth: .infinity)

                    if !voice.lastSpokenText.isEmpty {
                        Button {
                            if voice.isSpeaking { voice.stopSpeaking() }
                            else { voice.speak(voice.lastSpokenText, preferredVoice: appState.neuralTtsVoice, autoEnabled: true, force: true) }
                        } label: {
                            Label(voice.isSpeaking ? "Couper" : "Réécouter", systemImage: voice.isSpeaking ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                .font(.callout.bold())
                        }
                        .focused($tvFocus, equals: .voiceToggle)
                        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: voice.isSpeaking, horizontalPadding: 18, verticalPadding: 10))
                    }
                }
                .padding(.horizontal, 44)
                .focusSection()

                tvRecommendationCard
                    .padding(.horizontal, 44)
                    .focusSection()

                Spacer(minLength: 6)
            }
            .padding(.top, 10)
            #else
            GeometryReader { geo in
                let isWide = geo.size.width >= 700
                VStack(spacing: 8) {
                    HStack(spacing: 8) {
                        HStack(spacing: 7) {
                            CineChatPopcornMicIcon(size: 20)
                                .foregroundStyle(AppBrandTheme.accentBright)
                            Text("CinéChat")
                                .font(.title3.bold())
                                .foregroundStyle(.white)
                        }
                        Spacer()
                        Button {
                            appState.cinechatAutoVoice.toggle()
                            appState.saveAccessibilitySettings()
                            if !appState.cinechatAutoVoice { voice.stopSpeaking() }
                            else if !voice.lastSpokenText.isEmpty {
                                voice.speak(voice.lastSpokenText, preferredVoice: appState.neuralTtsVoice, autoEnabled: true, force: true)
                            }
                        } label: {
                            Label(appState.cinechatAutoVoice ? "Voix auto" : "Voix off", systemImage: appState.cinechatAutoVoice ? "speaker.wave.2.fill" : "speaker.slash.fill")
                                .font(.caption.bold())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(appState.cinechatAutoVoice ? AppBrandTheme.accent.opacity(0.28) : Color.white.opacity(0.12))
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)

                        Button {
                            guard !isLoading else { return }
                            Task { await runAiQuery(aiCtx.lastQuery.isEmpty ? "Un excellent film culte surprenant" : "Un autre") }
                        } label: {
                            Label(isLoading ? "…" : "Autre", systemImage: "shuffle")
                                .font(.caption.bold())
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(AppBrandTheme.accent)
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 4)

                    mobileDock
                        .padding(.horizontal, 14)

                    mobileCard(availHeight: max(250, geo.size.height - 146), isWide: isWide)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 8)
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            }
            #endif
        }
    }

    #if os(iOS)
    private var mobileDock: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Button {
                    voice.toggleListening { spoken in
                        Task { await runAiQuery(spoken) }
                    }
                } label: {
                    Label(voice.isListening ? "Stop" : "Parler", systemImage: voice.isListening ? "waveform.circle.fill" : "mic.fill")
                        .font(.caption.bold())
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(voice.isListening ? Color.red : AppBrandTheme.accent)
                        .foregroundStyle(.white)
                        .clipShape(Capsule())
                }
                .buttonStyle(.plain)

                TextField("Ex : film d'horreur < 2h classique niche…", text: $aiTextInput)
                    .textFieldStyle(.plain)
                    .font(.caption)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color.white.opacity(0.08))
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .onSubmit {
                        let q = aiTextInput.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !q.isEmpty { aiTextInput = ""; Task { await runAiQuery(q) } }
                    }

                Button("OK") {
                    let q = aiTextInput.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !q.isEmpty { aiTextInput = ""; Task { await runAiQuery(q) } }
                }
                .font(.caption.bold())
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(AppBrandTheme.accent)
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 9))
                .buttonStyle(.plain)

                if !voice.lastSpokenText.isEmpty {
                    Button {
                        if voice.isSpeaking { voice.stopSpeaking() }
                        else { voice.speak(voice.lastSpokenText, preferredVoice: appState.neuralTtsVoice, autoEnabled: true, force: true) }
                    } label: {
                        Image(systemName: voice.isSpeaking ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.caption.bold())
                            .padding(8)
                            .background(Color.white.opacity(0.14))
                            .foregroundStyle(.white)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
            }

            let statusLine: String = {
                if let err = voice.voiceError { return err }
                if !voice.liveTranscript.isEmpty { return "« \(voice.liveTranscript) »" }
                if !aiTranscript.isEmpty { return "« \(aiTranscript) » • \(aiStatus)" }
                return aiStatus
            }()
            Text(statusLine)
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.76))
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(AppBrandTheme.accent.opacity(0.15))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppBrandTheme.accent.opacity(0.40), lineWidth: 1))
    }

    @ViewBuilder
    private func mobileCard(availHeight: CGFloat, isWide: Bool) -> some View {
        if isLoading && pickedItem == nil {
            ProgressView("CinéChat cherche la pépite idéale…")
                .tint(.white)
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let item = pickedItem {
            let heroH = max(120, min(availHeight * 0.44, isWide ? 240 : 195))
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topLeading) {
                    AsyncImage(url: URL(string: item.background ?? item.poster ?? "")) { phase in
                        if let img = phase.image { img.resizable().scaledToFill() }
                        else { Color.white.opacity(0.08) }
                    }
                    .frame(height: heroH)
                    .clipped()
                    .overlay(
                        LinearGradient(colors: [.clear, Color(red: 0.08, green: 0.09, blue: 0.13)], startPoint: .center, endPoint: .bottom)
                    )
                    Text("🍿 CINÉCHAT • \(item.type == "movie" ? "FILM" : "SÉRIE")")
                        .font(.caption2.weight(.black))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.black.opacity(0.72))
                        .clipShape(Capsule())
                        .padding(10)
                }

                VStack(alignment: .leading, spacing: 7) {
                    OfficialTitleLogoView(item: item, maxHeight: 40, maxWidth: 250, fallbackFont: .headline.bold(), alignment: .leading)
                    let rt = CinephileAssistant.formatDuration(pickedRuntime)
                    let parts = [item.releaseInfo, rt.isEmpty ? nil : rt, item.imdbRating.map { "★ \($0)" }].compactMap { $0 } + (item.genres ?? []).prefix(2)
                    if !parts.isEmpty {
                        Text(parts.joined(separator: " • "))
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.74))
                            .lineLimit(1)
                    }
                    Text(pickedAiPitch.isEmpty ? (item.description ?? "") : pickedAiPitch)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.90))
                        .lineLimit(4)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(AppBrandTheme.accent.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 10))

                    Spacer(minLength: 2)

                    HStack(spacing: 8) {
                        NavigationLink {
                            DetailView(preview: item)
                        } label: {
                            Label("Regarder", systemImage: "play.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.black)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color.white)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .simultaneousGesture(TapGesture().onEnded { voice.stopSpeaking() })

                        Button {
                            appState.toggleFavorite(item)
                        } label: {
                            Label(appState.isFavorite(item) ? "Liste ✓" : "Ma liste", systemImage: appState.isFavorite(item) ? "checkmark" : "plus")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 10)
                                .background(Color.white.opacity(0.14))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)

                        Button {
                            guard !isLoading else { return }
                            Task { await runAiQuery(aiCtx.lastQuery.isEmpty ? "Un excellent film culte surprenant" : "Un autre") }
                        } label: {
                            Image(systemName: "shuffle")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(Color.white.opacity(0.16))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Autre proposition")

                        Button {
                            voice.toggleListening { spoken in Task { await runAiQuery(spoken) } }
                        } label: {
                            Image(systemName: "mic.fill")
                                .font(.caption.bold())
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(AppBrandTheme.accent)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Répondre à la voix")

                        Button {
                            appState.setRating(.disliked, for: item)
                            if appState.isDisliked(item) { Task { await runAiQuery("Un autre") } }
                        } label: {
                            Image(systemName: "hand.thumbsdown.fill")
                                .font(.caption)
                                .foregroundStyle(.white)
                                .frame(width: 38, height: 38)
                                .background(Color.white.opacity(0.14))
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                    }

                    if !pickedAlternatives.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                Text("Autres choix :")
                                    .font(.caption2.bold())
                                    .foregroundStyle(.white.opacity(0.65))
                                ForEach(pickedAlternatives) { alt in
                                    Button {
                                        selectAlternative(alt)
                                    } label: {
                                        Text("\(alt.preview.name) (\(alt.preview.type == "series" ? "Série" : "Film"))")
                                            .font(.caption2.bold())
                                            .foregroundStyle(.white)
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 5)
                                            .background(Color.white.opacity(0.12))
                                            .clipShape(Capsule())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(12)
            }
            .frame(maxWidth: .infinity, maxHeight: availHeight)
            .background(Color(red: 0.08, green: 0.09, blue: 0.13))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        } else {
            VStack(spacing: 12) {
                Text("🍿🎙️").font(.largeTitle)
                Text("Que regardez-vous ce soir ?")
                    .font(.headline.bold())
                    .foregroundStyle(.white)
                Text("Appuyez sur Parler ou choisissez une idée ci-dessous :")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.74))
                    .multilineTextAlignment(.center)
                VStack(spacing: 8) {
                    ForEach([
                        ("👻 Horreur < 2h classique & niche", "Film d'horreur de moins de 2h classique et de niche"),
                        ("🥊 Boxe / Action culte 70s-80s", "Film de boxe culte des années 70 ou 80"),
                        ("🚀 Série SF culte", "Série de science-fiction culte"),
                        ("😂 Comédie culte < 1h45", "Comédie française culte de moins de 1h45")
                    ], id: \.0) { lbl, q in
                        Button(lbl) {
                            Task { await runAiQuery(q) }
                        }
                        .font(.caption.bold())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Color.white.opacity(0.12))
                        .clipShape(Capsule())
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: availHeight)
            .background(Color(red: 0.08, green: 0.09, blue: 0.13))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
    }
    #endif

    #if os(tvOS)
    private var tvRecommendationCard: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 22)
                .fill(Color(red: 0.08, green: 0.09, blue: 0.13))
            if isLoading && pickedItem == nil {
                ProgressView("CinéChat cherche la pépite idéale…")
                    .tint(.white)
                    .foregroundStyle(.white)
            } else if let item = pickedItem {
                HStack(spacing: 28) {
                    AsyncImage(url: URL(string: item.poster ?? item.background ?? "")) { phase in
                        if let img = phase.image { img.resizable().scaledToFill() }
                        else { Color.white.opacity(0.08) }
                    }
                    .frame(width: 280, height: 420)
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    VStack(alignment: .leading, spacing: 14) {
                        Text("🍿 CINÉCHAT • \(item.type == "movie" ? "FILM" : "SÉRIE")")
                            .font(.caption.weight(.black))
                            .foregroundStyle(AppBrandTheme.accentBright)
                        OfficialTitleLogoView(item: item, maxHeight: 68, maxWidth: 460, fallbackFont: .title.bold(), alignment: .leading)
                        let rt = CinephileAssistant.formatDuration(pickedRuntime)
                        let parts = [item.releaseInfo, rt.isEmpty ? nil : rt, item.imdbRating.map { "★ \($0)" }].compactMap { $0 } + (item.genres ?? []).prefix(3)
                        if !parts.isEmpty {
                            Text(parts.joined(separator: " • "))
                                .font(.callout)
                                .foregroundStyle(.white.opacity(0.74))
                                .lineLimit(1)
                        }
                        Text(pickedAiPitch.isEmpty ? (item.description ?? "") : pickedAiPitch)
                            .font(.body)
                            .foregroundStyle(.white.opacity(0.92))
                            .lineLimit(5)
                            .padding(14)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(AppBrandTheme.accent.opacity(0.16))
                            .clipShape(RoundedRectangle(cornerRadius: 14))

                        Spacer(minLength: 4)

                        HStack(spacing: 16) {
                            Button {
                                voice.stopSpeaking()
                                selectedItemForDetail = item
                            } label: {
                                Label("Regarder", systemImage: "play.fill").font(.callout.bold())
                            }
                            .focused($tvFocus, equals: .watch)
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: true, horizontalPadding: 24, verticalPadding: 12))

                            Button {
                                appState.toggleFavorite(item)
                            } label: {
                                Label(appState.isFavorite(item) ? "✓ Ma liste" : "+ Ma liste", systemImage: appState.isFavorite(item) ? "checkmark" : "plus")
                                    .font(.callout.bold())
                            }
                            .focused($tvFocus, equals: .fav)
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: appState.isFavorite(item), horizontalPadding: 20, verticalPadding: 12))

                            Button {
                                guard !isLoading else { return }
                                Task { await runAiQuery(aiCtx.lastQuery.isEmpty ? "Un excellent film culte surprenant" : "Un autre") }
                            } label: {
                                Label(isLoading ? "…" : "Autre", systemImage: "shuffle")
                                    .font(.callout.bold())
                            }
                            .focused($tvFocus, equals: .cardAnother)
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 18, verticalPadding: 12))

                            Button {
                                appState.setRating(.liked, for: item)
                            } label: {
                                Image(systemName: appState.isLiked(item) ? "hand.thumbsup.fill" : "hand.thumbsup")
                            }
                            .focused($tvFocus, equals: .like)
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: appState.isLiked(item), accentColor: .green, horizontalPadding: 18, verticalPadding: 12))

                            Button {
                                appState.setRating(.disliked, for: item)
                                if appState.isDisliked(item) { Task { await runAiQuery("Un autre") } }
                            } label: {
                                Image(systemName: appState.isDisliked(item) ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                            }
                            .focused($tvFocus, equals: .dislike)
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: appState.isDisliked(item), accentColor: .red, horizontalPadding: 18, verticalPadding: 12))
                        }

                        if !pickedAlternatives.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 12) {
                                    Text("Autres choix :")
                                        .font(.caption.bold())
                                        .foregroundStyle(.white.opacity(0.68))
                                    ForEach(pickedAlternatives) { alt in
                                        Button {
                                            selectAlternative(alt)
                                        } label: {
                                            Text("\(alt.preview.name) (\(alt.preview.type == "series" ? "Série" : "Film"))")
                                                .font(.caption.bold())
                                        }
                                        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 14, verticalPadding: 8))
                                    }
                                }
                            }
                            .focusSection()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(28)
            } else {
                VStack(spacing: 18) {
                    Text("🍿🎙️").font(.system(size: 56))
                    Text("Que regardez-vous ce soir ?")
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                    Text("Utilisez le micro de la Siri Remote dans la barre ci-dessus ou choisissez une envie :")
                        .font(.callout)
                        .foregroundStyle(.white.opacity(0.76))
                    HStack(spacing: 14) {
                        Button("👻 Horreur < 2h niche") { Task { await runAiQuery("Film d'horreur de moins de 2h classique et de niche") } }
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 18, verticalPadding: 12))
                        Button("🥊 Boxe / Action culte") { Task { await runAiQuery("Film de boxe culte des années 70 ou 80") } }
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 18, verticalPadding: 12))
                        Button("🚀 Série SF culte") { Task { await runAiQuery("Série de science-fiction culte") } }
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 18, verticalPadding: 12))
                    }
                }
                .padding(32)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 480, maxHeight: 520)
    }
    #endif

    private func selectAlternative(_ alt: CinephileAlternative) {
        voice.stopSpeaking()
        pickedItem = alt.preview
        pickedRuntime = alt.runtimeMinutes
        pickedAiPitch = alt.pitch
        pickedAlternatives.removeAll { $0.preview.uniqueKey == alt.preview.uniqueKey }
        aiExcludedIds.insert(alt.preview.uniqueKey)
        aiExcludedIds.insert(alt.preview.id)
        let nt = CinephileAssistant.normTitle(alt.preview.name)
        if !nt.isEmpty { aiExcludedTitles.insert(nt) }
        aiStatus = "Autre choix ciblé pour votre demande :"
        voice.speak(alt.pitch, preferredVoice: appState.neuralTtsVoice, autoEnabled: appState.cinechatAutoVoice, force: false)
    }

    private func runAiQuery(_ rawText: String) async {
        let q = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        let qNorm = CinephileAssistant.fold(q)
        let isJustNext = (qNorm == "un autre" || qNorm == "une autre" || qNorm == "autre chose" || qNorm == "suivant" || qNorm == "autre proposition")
        if isJustNext, let firstAlt = pickedAlternatives.first {
            selectAlternative(firstAlt)
            return
        }
        voice.stopSpeaking()
        aiTranscript = q
        aiStatus = "CinéChat fouille sa vidéothèque…"
        queryGeneration &+= 1
        let gen = queryGeneration
        isLoading = true
        defer { if gen == queryGeneration { isLoading = false } }

        let parsed = CinephileAssistant.parseFrenchVoiceQuery(q, previous: aiCtx, defaultType: aiCtx.type)
        aiCtx = parsed
        var excl = aiExcludedIds
        for entry in appState.contentRatings.values where entry.rating == .disliked { excl.insert(entry.key) }

        let res = await CinephileAssistant.findRecommendation(
            ctx: parsed,
            apiKey: appState.effectiveTmdbApiKey,
            excludedIds: excl,
            excludedTitles: aiExcludedTitles,
            kidsMode: appState.activeProfileIsKidsMode
        )
        guard gen == queryGeneration else { return }
        if let res {
            pickedItem = res.preview
            pickedRuntime = res.runtimeMinutes
            pickedAiPitch = res.pitch
            pickedAlternatives = res.alternatives
            aiStatus = res.criteriaSummary.isEmpty ? "Voici ma recommandation CinéChat :" : "Critères compris : \(res.criteriaSummary)"
            aiExcludedIds.insert(res.preview.uniqueKey)
            aiExcludedIds.insert(res.preview.id)
            let nt = CinephileAssistant.normTitle(res.preview.name)
            if !nt.isEmpty { aiExcludedTitles.insert(nt) }
            voice.speak(res.pitch, preferredVoice: appState.neuralTtsVoice, autoEnabled: appState.cinechatAutoVoice, force: false)
        } else {
            let msg = "Je n'ai pas trouvé de nouveau titre exact pour ces critères. Essayez d'élargir un peu le style ou la durée."
            aiStatus = msg
            pickedAlternatives = []
            voice.speak(msg, preferredVoice: appState.neuralTtsVoice, autoEnabled: appState.cinechatAutoVoice, force: false)
        }
    }
}
