import SwiftUI

enum RandomMediaFilter: String, CaseIterable, Identifiable {
    case movie = "Films"
    case series = "Séries"
    var id: String { rawValue }
}

struct RandomPickerView: View {
    @EnvironmentObject var appState: AppState
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var hSizeClass
    #endif

    @StateObject private var voice = CinephileVoiceController()
    @State private var showStyleSheet: Bool = false
    @State private var aiMode: Bool = false

    @State private var selectedItemForDetail: MetaPreview?
    @State private var isRolling = false
    @State private var rollGeneration: Int = 0

    // État persistant stocké dans AppState -> conservé au retour d'une fiche / lecteur (Films/Séries + Style + dernier tirage) !
    private var filter: RandomMediaFilter {
        get { appState.randomFilterRaw == "series" ? .series : .movie }
        nonmutating set { appState.randomFilterRaw = (newValue == .series) ? "series" : "movie" }
    }
    private var selectedStyleKey: String {
        get { appState.randomSelectedStyleKey }
        nonmutating set { appState.randomSelectedStyleKey = newValue }
    }
    private var pickedItem: MetaPreview? {
        get { appState.randomPickedItem }
        nonmutating set { appState.randomPickedItem = newValue }
    }
    private var pickedRuntime: Int {
        get { appState.randomPickedRuntime }
        nonmutating set { appState.randomPickedRuntime = newValue }
    }
    private var pickedAiPitch: String {
        get { appState.randomPickedAiPitch }
        nonmutating set { appState.randomPickedAiPitch = newValue }
    }

    // État conversationnel Assistant Cinéphile IA
    @State private var aiCtx = CinephileQueryContext(type: "movie")
    @State private var aiExcludedIds: Set<String> = []
    @State private var aiExcludedTitles: Set<String> = []
    @State private var aiTranscript: String = ""
    @State private var aiStatus: String = "Décrivez à voix haute votre envie (ex. « film d'horreur de moins de 2h, classique et de niche »)."
    @State private var aiTextInput: String = ""

    #if os(tvOS)
    private enum RandomTvFocus: Hashable {
        case movie, series, style, aiToggle, roll, dictation, voiceToggle, watch, fav, like, dislike
    }
    @FocusState private var tvFocus: RandomTvFocus?
    #else
    @FocusState private var mobileRollFocused: Bool
    #endif

    private var isTV: Bool {
        #if os(tvOS)
        return true
        #else
        return false
        #endif
    }

    private var currentStyleLabel: String {
        CinephileAssistant.style(for: selectedStyleKey).label
    }

    var body: some View {
        #if os(tvOS)
        randomContent
            .navigationDestination(item: $selectedItemForDetail) { item in
                DetailView(preview: item)
            }
            .onChange(of: selectedItemForDetail) { oldVal, newVal in
                if oldVal != nil && newVal == nil {
                    appState.openedDetailFromRandom = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
                        tvFocus = .roll
                    }
                }
            }
            .onChange(of: appState.focusRandomRollNonce) { _, _ in
                if selectedItemForDetail == nil {
                    appState.openedDetailFromRandom = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
                        tvFocus = .roll
                    }
                }
            }
            .onAppear {
                if appState.openedDetailFromRandom && selectedItemForDetail == nil {
                    appState.openedDetailFromRandom = false
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
                        tvFocus = .roll
                    }
                }
            }
            .onDisappear { voice.stopSpeaking() }
        #else
        NavigationStack {
            randomContent
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        TopBarProfileButton(compact: true)
                    }
                }
        }
        .onChange(of: appState.focusRandomRollNonce) { _, _ in
            appState.openedDetailFromRandom = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.09) {
                mobileRollFocused = true
            }
        }
        .onDisappear {
            voice.stopSpeaking()
            voice.stopListeningInternal()
        }
        #endif
    }

    private var randomContent: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea()

            #if os(tvOS)
            VStack(spacing: 16) {
                // Barre de contrôle unifiée : Films | Séries | Style ▾ | 🎙️ IA | Nouveau tirage
                HStack(spacing: 14) {
                    Text("Au hasard")
                        .font(.title2.weight(.black))
                        .foregroundStyle(.white)

                    HStack(spacing: 10) {
                        ForEach(RandomMediaFilter.allCases) { f in
                            let fTarget: RandomTvFocus = (f == .movie) ? .movie : .series
                            Button {
                                filter = f
                                if aiMode {
                                    aiCtx.type = (f == .series) ? "series" : "movie"
                                    if !aiCtx.lastQuery.isEmpty { Task { await runAiQuery("Un autre") } }
                                } else {
                                    Task { await rollRandom() }
                                }
                            } label: {
                                Text(f.rawValue).font(.callout.bold())
                            }
                            .focused($tvFocus, equals: fTarget)
                            .onMoveCommand { dir in
                                if dir == .down { tvFocus = aiMode ? .dictation : (pickedItem != nil ? .watch : nil) }
                            }
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: filter == f, horizontalPadding: 18, verticalPadding: 10))
                        }

                        Button {
                            showStyleSheet = true
                        } label: {
                            Text(selectedStyleKey == "all" ? "Style ▾" : "\(currentStyleLabel) ▾")
                                .font(.callout.bold())
                                .lineLimit(1)
                        }
                        .focused($tvFocus, equals: .style)
                        .onMoveCommand { dir in
                            if dir == .down { tvFocus = pickedItem != nil ? .watch : nil }
                        }
                        .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: selectedStyleKey != "all", horizontalPadding: 18, verticalPadding: 10))
                    }

                    Spacer(minLength: 10)

                    Button {
                        guard !isRolling else { return }
                        Task { await rollRandom(keepRollFocus: true) }
                    } label: {
                        Label(isRolling ? "…" : (aiMode ? "Autre proposition" : "Nouveau tirage"), systemImage: "shuffle")
                            .font(.callout.bold())
                    }
                    .focused($tvFocus, equals: .roll)
                    .onMoveCommand { dir in
                        if dir == .down { tvFocus = aiMode ? .dictation : (pickedItem != nil ? .watch : nil) }
                    }
                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: true, horizontalPadding: 22, verticalPadding: 11))
                }
                .padding(.horizontal, 44)
                .focusSection()

                // Panneau Assistant Cinéphile vocal Apple TV (Dictée Micro Siri Remote native + réponse vocale automatique !)
                if aiMode {
                    HStack(spacing: 16) {
                        HStack(spacing: 10) {
                            Image(systemName: "mic.circle.fill")
                                .font(.title2)
                                .foregroundStyle(AppBrandTheme.accent)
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
                                else { voice.speak(voice.lastSpokenText) }
                            } label: {
                                Label(voice.isSpeaking ? "Couper voix" : "Réécouter", systemImage: voice.isSpeaking ? "speaker.slash.fill" : "speaker.wave.2.fill")
                                    .font(.callout.bold())
                            }
                            .focused($tvFocus, equals: .voiceToggle)
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: voice.isSpeaking, horizontalPadding: 18, verticalPadding: 11))
                        }
                    }
                    .padding(.horizontal, 44)
                    .focusSection()
                }

                tvFixedCinemaCard
                    .padding(.horizontal, 44)
                    .focusSection()

                Spacer(minLength: 6)
            }
            .padding(.top, 10)
            .sheet(isPresented: $showStyleSheet) {
                stylePickerSheet
            }
            #else
            GeometryReader { geo in
                let isWide = geo.size.width >= 700
                let availH = geo.size.height
                VStack(spacing: aiMode ? 8 : 10) {
                    if !aiMode {
                        HStack {
                            Text("Au hasard")
                                .font(.title3.bold())
                                .foregroundStyle(.white)
                            Spacer()
                        }
                        .padding(.horizontal, 14)
                        .padding(.top, 4)
                    }

                    // Barre compacte 1 ligne : Films | Séries | Style ▾ | 🎙️ IA | Tirage/Autre
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 7) {
                            ForEach(RandomMediaFilter.allCases) { f in
                                Button(f.rawValue) {
                                    filter = f
                                    if aiMode {
                                        aiCtx.type = (f == .series) ? "series" : "movie"
                                        if !aiCtx.lastQuery.isEmpty { Task { await runAiQuery("Un autre") } }
                                    } else {
                                        Task { await rollRandom() }
                                    }
                                }
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(filter == f ? AppBrandTheme.accent : Color.white.opacity(0.14))
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                                .buttonStyle(.plain)
                            }

                            Menu {
                                ForEach(CinephileAssistant.styles) { opt in
                                    Button {
                                        selectedStyleKey = opt.key
                                        if aiMode {
                                            aiCtx.styleKey = (opt.key == "all") ? nil : opt.key
                                            if !aiCtx.lastQuery.isEmpty { Task { await runAiQuery("Un autre") } }
                                        } else {
                                            Task { await rollRandom() }
                                        }
                                    } label: {
                                        if selectedStyleKey == opt.key {
                                            Label(opt.label, systemImage: "checkmark")
                                        } else {
                                            Text(opt.label)
                                        }
                                    }
                                }
                            } label: {
                                HStack(spacing: 4) {
                                    Text(selectedStyleKey == "all" ? "Style" : currentStyleLabel)
                                    Image(systemName: "chevron.down").font(.caption2)
                                }
                                .font(.caption.bold())
                                .padding(.horizontal, 11)
                                .padding(.vertical, 7)
                                .background(selectedStyleKey == "all" ? Color.white.opacity(0.14) : AppBrandTheme.accent)
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                            }

                            Button {
                                guard !isRolling else { return }
                                Task { await rollRandom() }
                            } label: {
                                Label(isRolling ? "…" : "Nouveau tirage", systemImage: "shuffle")
                                    .font(.caption.bold())
                                    .lineLimit(1)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(AppBrandTheme.accent)
                                    .foregroundStyle(.white)
                                    .clipShape(Capsule())
                            }
                            .focused($mobileRollFocused)
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 14)
                    }
                    .padding(.top, aiMode ? 4 : 0)

                    if aiMode {
                        mobileCinephilePanel
                            .padding(.horizontal, 14)
                    }

                    mobileFittedCard(availHeight: max(260, availH - (aiMode ? 148 : 92)), isWide: isWide)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 8)
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            }
            #endif
        }
        .task {
            if pickedItem == nil {
                await rollRandom()
            }
        }
    }

    #if os(iOS)
    private var mobileCinephilePanel: some View {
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

                TextField("Ex : horreur < 2h classique niche…", text: $aiTextInput)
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
                        else { voice.speak(voice.lastSpokenText) }
                    } label: {
                        Image(systemName: voice.isSpeaking ? "speaker.slash.fill" : "speaker.wave.2.fill")
                            .font(.caption.bold())
                            .padding(8)
                            .background(Color.white.opacity(0.14))
                            .foregroundStyle(.white)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(voice.isSpeaking ? "Couper la voix" : "Réécouter le conseil")
                }
            }

            let statusLine: String = {
                if let err = voice.voiceError { return err }
                if !voice.liveTranscript.isEmpty { return "« \(voice.liveTranscript) »" }
                if !aiTranscript.isEmpty { return "« \(aiTranscript) » • \(aiStatus)" }
                return aiStatus
            }()
            if !statusLine.isEmpty {
                Text(statusLine)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.76))
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(AppBrandTheme.accent.opacity(0.15))
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).stroke(AppBrandTheme.accent.opacity(0.40), lineWidth: 1))
    }
    #endif

    #if os(tvOS)
    private var stylePickerSheet: some View {
        NavigationStack {
            ZStack {
                Color(red: 0.05, green: 0.05, blue: 0.08).ignoresSafeArea()
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 18)], spacing: 18) {
                        ForEach(CinephileAssistant.styles) { opt in
                            Button {
                                selectedStyleKey = opt.key
                                showStyleSheet = false
                                if aiMode {
                                    aiCtx.styleKey = (opt.key == "all") ? nil : opt.key
                                    if !aiCtx.lastQuery.isEmpty { Task { await runAiQuery("Un autre") } }
                                } else {
                                    Task { await rollRandom() }
                                }
                            } label: {
                                Text(opt.label)
                                    .font(.headline.bold())
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: selectedStyleKey == opt.key, horizontalPadding: 20, verticalPadding: 14))
                        }
                    }
                    .padding(40)
                }
            }
            .navigationTitle("Choisir un style")
        }
    }

    private var tvFixedCinemaCard: some View {
        let cardH: CGFloat = aiMode ? 480 : 530
        return ZStack {
            HStack(spacing: 0) {
                ZStack(alignment: .topLeading) {
                    if let item = pickedItem {
                        let visualURL = item.background ?? item.poster ?? ""
                        CachedAsyncImage(urlString: visualURL) {
                            Rectangle().fill(Color.white.opacity(0.08))
                        }
                        .frame(width: 680, height: cardH)
                        .clipped()
                    } else {
                        Rectangle().fill(Color.white.opacity(0.06)).frame(width: 680, height: cardH)
                    }

                    LinearGradient(
                        colors: [.clear, Color(red: 0.10, green: 0.10, blue: 0.13).opacity(0.95)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 680, height: cardH)

                    if let item = pickedItem {
                        let badge: String = {
                            if !pickedAiPitch.isEmpty { return "🎙️ ASSISTANT CINÉPHILE • \(item.type == "movie" ? "FILM" : "SÉRIE")" }
                            if selectedStyleKey != "all" { return "\(currentStyleLabel.uppercased()) • \(item.type == "movie" ? "FILM" : "SÉRIE")" }
                            return "DÉCOUVERTE • \(item.type == "movie" ? "FILM" : "SÉRIE")"
                        }()
                        Text(badge)
                            .font(.caption.bold())
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color.black.opacity(0.78))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                            .padding(22)
                    }
                }
                .frame(width: 680, height: cardH)

                VStack(alignment: .leading, spacing: 12) {
                    if let item = pickedItem {
                        OfficialTitleLogoView(
                            item: item,
                            maxHeight: 96,
                            maxWidth: 460,
                            fallbackFont: .system(size: 38, weight: .black),
                            alignment: .leading
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 12) {
                            if let year = item.releaseInfo, !year.isEmpty { Text(year) }
                            let rt = CinephileAssistant.formatDuration(pickedRuntime)
                            if !rt.isEmpty { Text(rt) }
                            if let rating = item.imdbRating, !rating.isEmpty {
                                Text("★ \(rating)").foregroundStyle(.green)
                            }
                            if let genres = item.genres, !genres.isEmpty {
                                Text(StremioClient.translateGenres(genres)?.prefix(3).joined(separator: " • ") ?? "")
                                    .lineLimit(1)
                            }
                        }
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.secondary)

                        let bodyTxt = !pickedAiPitch.isEmpty
                            ? pickedAiPitch
                            : ((item.description?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                                ? item.description!
                                : "Aucun résumé disponible pour ce titre.")
                        Text(bodyTxt)
                            .font(.callout)
                            .foregroundStyle(.white.opacity(0.90))
                            .lineLimit(6)
                            .frame(maxWidth: .infinity, alignment: .topLeading)

                        Spacer(minLength: 6)

                        HStack(spacing: 14) {
                            Button {
                                voice.stopSpeaking()
                                appState.openedDetailFromRandom = true
                                selectedItemForDetail = item
                            } label: {
                                Label("Regarder", systemImage: "play.fill").font(.headline.bold())
                            }
                            .focused($tvFocus, equals: .watch)
                            .onMoveCommand { dir in
                                if dir == .up { tvFocus = aiMode ? .dictation : .movie }
                            }
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: true, accentColor: AppBrandTheme.accent, cornerRadius: 12, horizontalPadding: 26, verticalPadding: 15))

                            Button {
                                appState.toggleFavorite(item)
                            } label: {
                                Label("Ma liste", systemImage: appState.isFavorite(item) ? "checkmark" : "plus")
                                    .font(.headline.bold())
                            }
                            .focused($tvFocus, equals: .fav)
                            .onMoveCommand { dir in
                                if dir == .up { tvFocus = aiMode ? .dictation : .movie }
                            }
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: appState.isFavorite(item), cornerRadius: 12, horizontalPadding: 22, verticalPadding: 15))

                            Button {
                                appState.setRating(.liked, for: item)
                            } label: {
                                Image(systemName: appState.isLiked(item) ? "hand.thumbsup.fill" : "hand.thumbsup")
                                    .font(.headline.bold())
                            }
                            .focused($tvFocus, equals: .like)
                            .onMoveCommand { dir in
                                if dir == .up { tvFocus = aiMode ? .dictation : .movie }
                            }
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: appState.isLiked(item), accentColor: Color.green.opacity(0.85), cornerRadius: 12, horizontalPadding: 18, verticalPadding: 15))
                            .accessibilityLabel(appState.isLiked(item) ? "Retirer J'aime" : "J'aime ce titre")

                            Button {
                                appState.setRating(.disliked, for: item)
                                if appState.isDisliked(item) { Task { await rollRandom() } }
                            } label: {
                                Image(systemName: appState.isDisliked(item) ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                                    .font(.headline.bold())
                            }
                            .focused($tvFocus, equals: .dislike)
                            .onMoveCommand { dir in
                                if dir == .up { tvFocus = aiMode ? .dictation : .movie }
                            }
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: appState.isDisliked(item), accentColor: Color.red.opacity(0.85), cornerRadius: 12, horizontalPadding: 18, verticalPadding: 15))
                            .accessibilityLabel("Je n'aime pas, passer à une autre proposition")
                        }
                    } else {
                        Spacer()
                        Text("Appuyez sur « Nouveau tirage » ou parlez à l'Assistant Cinéphile.")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: cardH, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, minHeight: cardH, maxHeight: cardH)
            .background(Color(red: 0.10, green: 0.10, blue: 0.13))
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(Color.white.opacity(0.12), lineWidth: 1))
            .opacity(isRolling ? 0.55 : 1.0)
            .animation(.easeInOut(duration: 0.18), value: isRolling)

            if isRolling {
                ProgressView("Recherche d'une découverte en français...")
                    .tint(AppBrandTheme.accent)
                    .foregroundStyle(.white)
                    .padding(24)
                    .background(Color.black.opacity(0.82))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            }
        }
        .frame(height: cardH)
    }
    #else
    private func mobileFittedCard(availHeight: CGFloat, isWide: Bool) -> some View {
        let clampedH = max(280, min(availHeight, isWide ? 470 : 590))
        let imgH: CGFloat = isWide ? clampedH : max(112, min(230, clampedH * (aiMode ? 0.36 : 0.44)))
        return ZStack {
            Group {
                if isWide {
                    HStack(spacing: 0) {
                        mobileVisualBlock(height: clampedH, isWide: true)
                            .frame(width: 340, height: clampedH)
                        mobileBodyBlock(compact: aiMode)
                            .frame(maxWidth: .infinity, maxHeight: clampedH, alignment: .topLeading)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        mobileVisualBlock(height: imgH, isWide: false)
                        mobileBodyBlock(compact: aiMode)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
            }
            .frame(maxWidth: isWide ? 960 : 620, maxHeight: clampedH)
            .background(Color(red: 0.10, green: 0.10, blue: 0.13))
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.12), lineWidth: 1))
            .opacity(isRolling ? 0.55 : 1.0)
            .animation(.easeInOut(duration: 0.18), value: isRolling)

            if isRolling {
                ProgressView("Recherche...")
                    .tint(AppBrandTheme.accent)
                    .foregroundStyle(.white)
                    .padding(16)
                    .background(Color.black.opacity(0.8))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: clampedH)
    }

    private func mobileVisualBlock(height: CGFloat, isWide: Bool) -> some View {
        ZStack(alignment: .topLeading) {
            if let item = pickedItem {
                let visualURL = item.background ?? item.poster ?? ""
                CachedAsyncImage(urlString: visualURL) {
                    Rectangle().fill(Color.white.opacity(0.08))
                }
                .scaledToFill()
                .frame(maxWidth: .infinity, minHeight: height, maxHeight: height)
                .clipped()
            } else {
                Rectangle().fill(Color.white.opacity(0.06)).frame(height: height)
            }

            LinearGradient(
                colors: isWide
                    ? [.clear, Color(red: 0.10, green: 0.10, blue: 0.13).opacity(0.92)]
                    : [.clear, Color.black.opacity(0.32), Color(red: 0.10, green: 0.10, blue: 0.13)],
                startPoint: isWide ? .leading : .top,
                endPoint: isWide ? .trailing : .bottom
            )
            .frame(height: height)

            if let item = pickedItem {
                let badge: String = {
                    if !pickedAiPitch.isEmpty { return "🎙️ ASSISTANT CINÉPHILE • \(item.type == "movie" ? "FILM" : "SÉRIE")" }
                    if selectedStyleKey != "all" { return "\(currentStyleLabel.uppercased()) • \(item.type == "movie" ? "FILM" : "SÉRIE")" }
                    return "DÉCOUVERTE • \(item.type == "movie" ? "FILM" : "SÉRIE")"
                }()
                Text(badge)
                    .font(.caption2.bold())
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Color.black.opacity(0.76))
                    .foregroundStyle(.white)
                    .clipShape(Capsule())
                    .padding(10)
            }
        }
        .frame(height: height)
        .clipped()
    }

    private func mobileBodyBlock(compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 6 : 8) {
            if let item = pickedItem {
                Text(item.name)
                    .font(compact ? .headline.bold() : .title3.bold())
                    .foregroundStyle(.white)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    if let year = item.releaseInfo, !year.isEmpty { Text(year) }
                    let rt = CinephileAssistant.formatDuration(pickedRuntime)
                    if !rt.isEmpty { Text(rt) }
                    if let rating = item.imdbRating, !rating.isEmpty {
                        Text("★ \(rating)").foregroundStyle(.green)
                    }
                    if let genres = item.genres, !genres.isEmpty {
                        Text(StremioClient.translateGenres(genres)?.prefix(2).joined(separator: " • ") ?? "")
                            .lineLimit(1)
                    }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .lineLimit(1)

                let bodyTxt = !pickedAiPitch.isEmpty
                    ? pickedAiPitch
                    : ((item.description?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                        ? item.description!
                        : "Aucun résumé disponible.")
                Text(bodyTxt)
                    .font(compact ? .caption : .subheadline)
                    .foregroundStyle(.white.opacity(0.88))
                    .lineLimit(compact ? 3 : 4)

                Spacer(minLength: 2)

                HStack(spacing: 8) {
                    NavigationLink(destination: DetailView(preview: item)) {
                        Label("Regarder", systemImage: "play.fill")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(.white)
                            .foregroundStyle(.black)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .simultaneousGesture(TapGesture().onEnded {
                        voice.stopSpeaking()
                        appState.openedDetailFromRandom = true
                    })

                    Button {
                        appState.toggleFavorite(item)
                    } label: {
                        Label("Ma liste", systemImage: appState.isFavorite(item) ? "checkmark" : "plus")
                            .font(.caption.bold())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(Color.white.opacity(0.16))
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)

                    Button {
                        appState.setRating(.liked, for: item)
                    } label: {
                        Image(systemName: appState.isLiked(item) ? "hand.thumbsup.fill" : "hand.thumbsup")
                            .font(.caption.bold())
                            .padding(.horizontal, 11)
                            .padding(.vertical, 10)
                            .background(appState.isLiked(item) ? Color.green.opacity(0.85) : Color.white.opacity(0.16))
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)

                    Button {
                        appState.setRating(.disliked, for: item)
                        if appState.isDisliked(item) { Task { await rollRandom() } }
                    } label: {
                        Image(systemName: appState.isDisliked(item) ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                            .font(.caption.bold())
                            .padding(.horizontal, 11)
                            .padding(.vertical, 10)
                            .background(appState.isDisliked(item) ? Color.red.opacity(0.85) : Color.white.opacity(0.16))
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Spacer()
                Text("Appuyez sur « Nouveau tirage » ou parlez à l'Assistant Cinéphile.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(compact ? 12 : 14)
    }

    private var unusedLegacyPlaceholder: some View {
        EmptyView()
    }

    private var mobileFixedCard: some View {
        let imgH = cardImageHeight
        let bodyH: CGFloat = pickedAiPitch.isEmpty ? 250 : 300
        let totalH = imgH + bodyH
        return ZStack {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topLeading) {
                    if let item = pickedItem {
                        let visualURL = item.background ?? item.poster ?? ""
                        CachedAsyncImage(urlString: visualURL) {
                            Rectangle().fill(Color.white.opacity(0.08))
                        }
                        .frame(height: imgH)
                        .clipped()
                    } else {
                        Rectangle().fill(Color.white.opacity(0.06)).frame(height: imgH)
                    }

                    LinearGradient(
                        colors: [.clear, Color.black.opacity(0.35), Color(red: 0.10, green: 0.10, blue: 0.13)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: imgH)

                    if let item = pickedItem {
                        let badge: String = {
                            if !pickedAiPitch.isEmpty { return "🎙️ ASSISTANT CINÉPHILE • \(item.type == "movie" ? "FILM" : "SÉRIE")" }
                            if selectedStyleKey != "all" { return "\(currentStyleLabel.uppercased()) • \(item.type == "movie" ? "FILM" : "SÉRIE")" }
                            return "DÉCOUVERTE • \(item.type == "movie" ? "FILM" : "SÉRIE")"
                        }()
                        Text(badge)
                            .font(.caption2.bold())
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(Color.black.opacity(0.75))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                            .padding(14)
                    }
                }
                .frame(height: imgH)

                VStack(alignment: .leading, spacing: 10) {
                    if let item = pickedItem {
                        Text(item.name)
                            .font(.title3.bold())
                            .foregroundStyle(.white)
                            .lineLimit(1)

                        HStack(spacing: 10) {
                            if let year = item.releaseInfo, !year.isEmpty { Text(year) }
                            let rt = CinephileAssistant.formatDuration(pickedRuntime)
                            if !rt.isEmpty { Text(rt) }
                            if let rating = item.imdbRating, !rating.isEmpty {
                                Text("★ \(rating)").foregroundStyle(.green)
                            }
                            if let genres = item.genres, !genres.isEmpty {
                                Text(StremioClient.translateGenres(genres)?.prefix(3).joined(separator: " • ") ?? "")
                                    .lineLimit(1)
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                        let bodyTxt = !pickedAiPitch.isEmpty
                            ? pickedAiPitch
                            : ((item.description?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                                ? item.description!
                                : "Aucun résumé disponible.")
                        Text(bodyTxt)
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(pickedAiPitch.isEmpty ? 4 : 6)

                        Spacer(minLength: 4)

                        HStack(spacing: 10) {
                            NavigationLink(destination: DetailView(preview: item)) {
                                Label("Regarder", systemImage: "play.fill")
                                    .font(.subheadline.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(.white)
                                    .foregroundStyle(.black)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            .simultaneousGesture(TapGesture().onEnded { voice.stopSpeaking() })

                            Button {
                                appState.toggleFavorite(item)
                            } label: {
                                Label("Ma liste", systemImage: appState.isFavorite(item) ? "checkmark" : "plus")
                                    .font(.subheadline.bold())
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(Color.white.opacity(0.16))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)

                            Button {
                                appState.setRating(.liked, for: item)
                            } label: {
                                Image(systemName: appState.isLiked(item) ? "hand.thumbsup.fill" : "hand.thumbsup")
                                    .font(.subheadline.bold())
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 12)
                                    .background(appState.isLiked(item) ? Color.green.opacity(0.85) : Color.white.opacity(0.16))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)

                            Button {
                                appState.setRating(.disliked, for: item)
                                if appState.isDisliked(item) { Task { await rollRandom() } }
                            } label: {
                                Image(systemName: appState.isDisliked(item) ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                                    .font(.subheadline.bold())
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 12)
                                    .background(appState.isDisliked(item) ? Color.red.opacity(0.85) : Color.white.opacity(0.16))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        Spacer()
                        Text("Chargement d'une découverte aléatoire...")
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: bodyH, alignment: .topLeading)
            }
            .frame(maxWidth: 620, minHeight: totalH, maxHeight: totalH)
            .background(Color(red: 0.10, green: 0.10, blue: 0.13))
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(Color.white.opacity(0.10), lineWidth: 1))
            .opacity(isRolling ? 0.55 : 1.0)
            .animation(.easeInOut(duration: 0.18), value: isRolling)

            if isRolling {
                ProgressView()
                    .tint(AppBrandTheme.accent)
                    .scaleEffect(1.25)
                    .padding(18)
                    .background(Color.black.opacity(0.75))
                    .clipShape(Circle())
            }
        }
        .frame(height: totalH)
    }
    #endif

    private var cardImageHeight: CGFloat {
        #if os(tvOS)
        return 520
        #else
        return hSizeClass == .regular ? 290 : 200
        #endif
    }

    private func markSeen(raw: MetaPreview?, enriched: MetaPreview?) {
        for it in [raw, enriched].compactMap({ $0 }) {
            appState.randomSeenIds.insert(it.uniqueKey)
            appState.randomSeenIds.insert(it.id)
            let nt = CinephileAssistant.normTitle(it.name)
            if !nt.isEmpty { appState.randomSeenTitles.insert(nt) }
        }
    }

    private func runAiQuery(_ rawText: String) async {
        let q = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return }
        voice.stopSpeaking()
        aiTranscript = q
        aiStatus = "L'Assistant Cinéphile fouille sa vidéothèque…"
        rollGeneration &+= 1
        let gen = rollGeneration
        isRolling = true
        defer { if gen == rollGeneration { isRolling = false } }

        let parsed = CinephileAssistant.parseFrenchVoiceQuery(q, previous: aiCtx, defaultType: filter == .series ? "series" : "movie")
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
        guard gen == rollGeneration else { return }
        if let res {
            pickedItem = res.preview
            pickedRuntime = res.runtimeMinutes
            pickedAiPitch = res.pitch
            aiStatus = res.criteriaSummary.isEmpty ? "Voici ma proposition cinéphile :" : "Critères compris : \(res.criteriaSummary)"
            aiExcludedIds.insert(res.preview.uniqueKey)
            aiExcludedIds.insert(res.preview.id)
            let nt = CinephileAssistant.normTitle(res.preview.name)
            if !nt.isEmpty { aiExcludedTitles.insert(nt) }
            voice.speak(res.pitch)
        } else {
            let msg = "Je n'ai pas trouvé de nouveau titre exact pour ces critères. Essayez d'élargir un peu le style ou la durée."
            aiStatus = msg
            voice.speak(msg)
        }
    }

    private func rollRandom(keepRollFocus: Bool = false) async {
        if aiMode && !aiCtx.lastQuery.isEmpty {
            await runAiQuery("Un autre")
            return
        }
        voice.stopSpeaking()
        rollGeneration &+= 1
        let gen = rollGeneration
        isRolling = true
        defer {
            if gen == rollGeneration {
                isRolling = false
                #if os(tvOS)
                if keepRollFocus {
                    DispatchQueue.main.async { tvFocus = .roll }
                }
                #endif
            }
        }

        let targetType: String = (filter == .series) ? "series" : "movie"
        let styleKey = selectedStyleKey

        var hardExcluded = appState.randomSeenIds
        for fav in appState.favorites { hardExcluded.insert(fav.uniqueKey) }
        for hist in appState.watchHistory { hardExcluded.insert(hist.item.uniqueKey) }
        for entry in appState.contentRatings.values where entry.rating == .disliked { hardExcluded.insert(entry.key) }

        func isAlreadySeen(_ m: MetaPreview) -> Bool {
            let nt = CinephileAssistant.normTitle(m.name)
            return hardExcluded.contains(m.uniqueKey) || hardExcluded.contains(m.id) || (!nt.isEmpty && appState.randomSeenTitles.contains(nt))
        }

        // Vrai aléatoire profond par pages aléatoires + style sélectionné (zéro boucle !)
        let discovered = await CinephileAssistant.fetchDeepRandomPool(
            type: targetType,
            styleKey: styleKey,
            apiKey: appState.effectiveTmdbApiKey
        )
        guard gen == rollGeneration else { return }

        var pool = discovered.filter {
            !isAlreadySeen($0) && CinephileAssistant.matchesStyle($0, styleKey: styleKey) && (!appState.activeProfileIsKidsMode || StremioClient.isAllowedInKidsMode($0))
        }
        if pool.isEmpty {
            pool = appState.homeRows.flatMap(\.items).filter { item in
                let isSer = item.type == "series" || item.type == "anime"
                let typeOk = (targetType == "movie") ? !isSer : isSer
                return typeOk && !isAlreadySeen(item) && CinephileAssistant.matchesStyle(item, styleKey: styleKey) && !appState.isDisliked(item)
            }.shuffled()
        }
        if pool.isEmpty {
            appState.randomSeenIds.removeAll()
            appState.randomSeenTitles.removeAll()
            pool = discovered.filter { CinephileAssistant.matchesStyle($0, styleKey: styleKey) && !appState.isDisliked($0) }
        }

        if let rawChoice = pool.first {
            let frenchChoice = await StremioClient.shared.enrichPreviewFrench(rawChoice, apiKey: appState.effectiveTmdbApiKey)
            guard gen == rollGeneration else { return }
            pickedItem = frenchChoice
            pickedRuntime = 0
            pickedAiPitch = ""
            markSeen(raw: rawChoice, enriched: frenchChoice)
        }
    }
}
