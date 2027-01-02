import SwiftUI
#if os(iOS)
import PhotosUI
#endif

struct FavoritesView: View {
    @EnvironmentObject var appState: AppState
    @State private var favFilter: String = "all"

    private var columns: [GridItem] {
        #if os(tvOS)
        return [GridItem(.adaptive(minimum: appState.posterCardSize.tvWidth), spacing: 26)]
        #else
        return [GridItem(.adaptive(minimum: appState.posterCardSize.iphoneWidth), spacing: 14)]
        #endif
    }

    private func isMovieItem(_ item: MetaPreview) -> Bool {
        let t = item.type.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return t == "movie" || t == "movies" || t == "film"
    }

    private var movieCount: Int { appState.favorites.filter { isMovieItem($0) }.count }
    private var seriesCount: Int { appState.favorites.filter { !isMovieItem($0) }.count }
    private var filteredFavorites: [MetaPreview] {
        switch favFilter {
        case "movie": return appState.favorites.filter { isMovieItem($0) }
        case "series": return appState.favorites.filter { !isMovieItem($0) }
        default: return appState.favorites
        }
    }

    var body: some View {
        #if os(tvOS)
        favoritesBody
        #else
        NavigationStack {
            favoritesBody
                .navigationTitle("Ma liste")
        }
        #endif
    }

    private var favoritesBody: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea()

            if appState.favorites.isEmpty {
                Text("Votre liste est vide.")
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 10) {
                        Button("Tout (\(appState.favorites.count))") { favFilter = "all" }
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: favFilter == "all", horizontalPadding: 16, verticalPadding: 8))
                        Button("Films (\(movieCount))") { favFilter = "movie" }
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: favFilter == "movie", horizontalPadding: 16, verticalPadding: 8))
                        Button("Séries (\(seriesCount))") { favFilter = "series" }
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: favFilter == "series", horizontalPadding: 16, verticalPadding: 8))
                        Spacer()
                    }
                    .padding(.horizontal)
                    .padding(.top, 8)
                    #if os(tvOS)
                    .focusSection()
                    #endif

                    if filteredFavorites.isEmpty {
                        Spacer()
                        Text("Aucun élément dans cette catégorie de Ma liste.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                        Spacer()
                    } else {
                        ScrollViewReader { proxy in
                            ScrollView {
                                VStack(spacing: 0) {
                                    Color.clear.frame(height: 1).id("favorites_top")
                                    LazyVGrid(columns: columns, spacing: 20) {
                                        ForEach(filteredFavorites, id: \.uniqueKey) { item in
                                            NavigationLink(destination: DetailView(preview: item)) {
                                                PosterCardView(item: item)
                                            }
                                            #if os(tvOS)
                                            .buttonStyle(PirateFlixFocusCardButtonStyle(cornerRadius: 12))
                                            #else
                                            .buttonStyle(.plain)
                                            #endif
                                        }
                                    }
                                    .padding()
                                }
                            }
                            #if os(tvOS)
                            .focusSection()
                            #endif
                            .onChange(of: appState.homeScrollToTopNonce) { _, _ in
                                withAnimation(.easeOut(duration: 0.25)) {
                                    proxy.scrollTo("favorites_top", anchor: .top)
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

private enum SettingsCategory: String, CaseIterable, Identifiable {
    case accounts
    case playback
    case accessibility
    case profiles
    case metadata
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .accounts: return "Comptes & Synchro"
        case .playback: return "Lecture & Audio"
        case .accessibility: return "Voix HD & Sous-titres"
        case .profiles: return "Profils & Sources"
        case .metadata: return "Affiches, Liste & Goûts"
        case .system: return "Guide & Mises à jour"
        }
    }

    var icon: String {
        switch self {
        case .accounts: return "person.2.wave.2.fill"
        case .playback: return "play.tv.fill"
        case .accessibility: return "accessibility"
        case .profiles: return "person.crop.rectangle.stack.fill"
        case .metadata: return "sparkles.rectangle.stack.fill"
        case .system: return "info.circle.fill"
        }
    }

    var accentColor: Color {
        switch self {
        case .accounts: return .blue
        case .playback: return AppBrandTheme.accent
        case .accessibility: return .purple
        case .profiles: return .orange
        case .metadata: return .green
        case .system: return .gray
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var updateService = UpdateService()
    @StateObject private var voiceTester = SubtitleVoiceController()
    @Environment(\.openURL) private var openURL
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var hSizeClass
    #endif

    @State private var selectedCategory: SettingsCategory = .playback
    #if os(tvOS)
    @FocusState private var focusedSidebarCat: SettingsCategory?
    #endif
    @State private var newName = ""
    @State private var newURL = ""
    @State private var showManualSourceForm = false
    @State private var nuvioLoginMode = "qr" // "qr" (prioritaire) | "email"
    @State private var nuvioEmailInput = ""
    @State private var nuvioPasswordInput = ""
    @State private var tmdbKeyInput = ""
    @State private var traktIdInput = ""
    @State private var traktSecretInput = ""
    @State private var simklIdInput = ""
    @State private var profileAvatarUrlInput = ""
    #if os(iOS)
    @State private var settingsPickedPhoto: PhotosPickerItem? = nil
    #endif

    private var useSplitLayout: Bool {
        #if os(tvOS)
        return true
        #else
        return hSizeClass == .regular
        #endif
    }

    var body: some View {
        Group {
            if useSplitLayout {
                splitSettingsLayout
            } else {
                compactMobileHubLayout
            }
        }
        .onAppear {
            syncInputFieldsFromState()
        }
        .onChange(of: appState.activeProfileId) { _, _ in
            tmdbKeyInput = appState.activeProfile?.tmdbApiKey ?? ""
            profileAvatarUrlInput = appState.activeProfile?.avatarImageUrl ?? ""
        }
        #if os(iOS)
        .onChange(of: settingsPickedPhoto) { _, newItem in
            guard let newItem, let active = appState.activeProfile else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let b64 = ProfilePhotoHelper.compressToSquareBase64(data) {
                    await MainActor.run {
                        appState.updateProfileAvatar(active, base64: b64, imageUrl: nil)
                        profileAvatarUrlInput = ""
                        settingsPickedPhoto = nil
                    }
                }
            }
        }
        #endif
        .task {
            if updateService.statusText.isEmpty {
                await updateService.check()
            }
        }
    }

    private func syncInputFieldsFromState() {
        tmdbKeyInput = appState.activeProfile?.tmdbApiKey ?? ""
        if traktIdInput.isEmpty { traktIdInput = appState.traktClientId }
        if traktSecretInput.isEmpty { traktSecretInput = appState.traktClientSecret }
        if simklIdInput.isEmpty { simklIdInput = appState.simklClientId }
        profileAvatarUrlInput = appState.activeProfile?.avatarImageUrl ?? ""
    }

    private func subtitle(for category: SettingsCategory) -> String {
        switch category {
        case .accounts:
            var active: [String] = []
            if appState.nuvioEmail != nil { active.append("Nuvio") }
            if appState.traktUsername != nil { active.append("Trakt") }
            if appState.simklUsername != nil { active.append("Simkl") }
            return active.isEmpty ? "Nuvio, Trakt, Simkl (QR Code)" : "Lié : \(active.joined(separator: " • "))"
        case .playback:
            let nextStr = appState.autoPlayNextEpisode ? "Auto-suivant ON" : "Fin d'épisode manuelle"
            return "\(appState.playbackLanguageMode.shortLabel) • \(nextStr)"
        case .accessibility:
            if !appState.autoReadSubtitles { return "Lecture vocale coupée" }
            return appState.subtitleReadMode == .neural ? "Voix HD FR active" : "VoiceOver FR actif"
        case .profiles:
            let name = appState.activeProfile?.name ?? "Aucun profil"
            return "\(name) (\(appState.profiles.count) profil\(appState.profiles.count > 1 ? "s" : ""))"
        case .metadata:
            let likes = appState.contentRatings.values.filter { $0.rating == .liked }.count
            return "\(appState.favorites.count) liste • \(likes) J'aime"
        case .system:
            return "v\(updateService.currentVersion) • Aide & raccourcis"
        }
    }

    // MARK: - Mise en page 2 colonnes (Apple TV 4K, iPad & Mac) : impossible de s'y perdre !

    private var splitSettingsLayout: some View {
        #if os(tvOS)
        splitColumnsBody
        #else
        NavigationStack {
            splitColumnsBody
                .navigationTitle("Mon PirateFlix")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        TopBarProfileButton(compact: true)
                    }
                }
        }
        #endif
    }

    private var splitColumnsBody: some View {
        HStack(alignment: .top, spacing: 0) {
            // Colonne gauche : 6 catégories nettes avec état en direct
            ScrollView {
                VStack(alignment: .leading, spacing: sidebarRowSpacing) {
                    statusSummaryCard
                        .padding(.bottom, 6)

                    ForEach(SettingsCategory.allCases) { cat in
                        let isSelected = (selectedCategory == cat)
                        Button {
                            selectedCategory = cat
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: cat.icon)
                                    .font(.headline.bold())
                                    .foregroundStyle(.white)
                                    .frame(width: 40, height: 40)
                                    .background(cat.accentColor)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(cat.title)
                                        .font(.headline.bold())
                                        .lineLimit(1)
                                    Text(subtitle(for: cat))
                                        .font(.caption)
                                        .opacity(0.78)
                                        .lineLimit(1)
                                }
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.right")
                                    .font(.caption.bold())
                                    .opacity(0.65)
                            }
                        }
                        .buttonStyle(PirateFlixFocusRowButtonStyle(isSelected: isSelected))
                        #if os(tvOS)
                        .focused($focusedSidebarCat, equals: cat)
                        #endif
                        .accessibilityLabel("\(cat.title), \(subtitle(for: cat))")
                    }
                }
                .padding(sidebarPadding)
                #if os(tvOS)
                .onChange(of: focusedSidebarCat) { _, newCat in
                    if let newCat { selectedCategory = newCat }
                }
                #endif
            }
            .frame(width: sidebarWidth)
            #if os(tvOS)
            .focusSection()
            #endif

            Divider().background(Color.white.opacity(0.10))

            // Colonne droite : uniquement la catégorie choisie (courte, aérée, claire)
            Form {
                categoryContent(for: selectedCategory)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            #if os(tvOS)
            .focusSection()
            #endif
        }
        .background(Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea())
    }

    private var sidebarWidth: CGFloat {
        #if os(tvOS)
        return 490
        #else
        return 320
        #endif
    }

    private var sidebarPadding: CGFloat {
        #if os(tvOS)
        return 32
        #else
        return 16
        #endif
    }

    private var sidebarRowSpacing: CGFloat {
        #if os(tvOS)
        return 14
        #else
        return 10
        #endif
    }

    // MARK: - Mise en page iPhone (Hub par catégories + sous-pages dédiées)

    private var compactMobileHubLayout: some View {
        NavigationStack {
            List {
                Section {
                    statusSummaryCard
                        .listRowBackground(Color.white.opacity(0.06))
                }

                Section("Catégories de réglages") {
                    ForEach(SettingsCategory.allCases) { cat in
                        NavigationLink {
                            Form {
                                categoryContent(for: cat)
                            }
                            .navigationTitle(cat.title)
                        } label: {
                            HStack(spacing: 14) {
                                Image(systemName: cat.icon)
                                    .font(.subheadline.bold())
                                    .foregroundStyle(.white)
                                    .frame(width: 34, height: 34)
                                    .background(cat.accentColor)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cat.title)
                                        .font(.headline)
                                    Text(subtitle(for: cat))
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                            .padding(.vertical, 3)
                        }
                    }
                }

                Section("Accès rapides") {
                    NavigationLink(destination: FavoritesView()) {
                        Label("Ma liste (\(appState.favorites.count))", systemImage: "bookmark.fill")
                    }
                    Button {
                        appState.showProfilePicker = true
                    } label: {
                        Label("Changer / Gérer les profils", systemImage: "person.2.fill")
                    }
                }
            }
            .navigationTitle("Mon PirateFlix")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    TopBarProfileButton(compact: true)
                }
            }
        }
    }

    // MARK: - Carte d'état synthétique (vue d'ensemble en 1 coup d'œil)

    @State private var showWatchPartySheet = false

    private var statusSummaryCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Circle()
                    .fill(AppBrandTheme.accent)
                    .frame(width: 10, height: 10)
                Text(appState.activeProfile?.name ?? "PirateFlix")
                    .font(.headline.bold())
                    .foregroundStyle(.white)
                Spacer()
                Text("v\(updateService.currentVersion)")
                    .font(.caption.bold())
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.12))
                    .foregroundStyle(.white.opacity(0.85))
                    .clipShape(Capsule())
            }

            HStack(spacing: 8) {
                statusPill("Nuvio", connected: appState.nuvioEmail != nil)
                statusPill("Trakt", connected: appState.traktUsername != nil)
                statusPill("Simkl", connected: appState.simklUsername != nil)
            }

            Button {
                showWatchPartySheet = true
            } label: {
                Label(
                    WatchPartyManager.shared.isActive ? "Watch Party (\(WatchPartyManager.shared.roomCode))" : "Watch Party (Rejoindre / Partager)",
                    systemImage: "person.2.fill"
                )
                .font(.subheadline.bold())
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: true, horizontalPadding: 14, verticalPadding: 9))
            .sheet(isPresented: $showWatchPartySheet) {
                WatchPartySheetView(contextMedia: nil, isCurrentlyPlaying: false)
                    .environmentObject(appState)
            }
        }
        .padding(14)
        .background(Color.white.opacity(0.06))
        .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private func statusPill(_ name: String, connected: Bool) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(connected ? Color.green : Color.white.opacity(0.28))
                .frame(width: 7, height: 7)
            Text(name)
                .font(.caption2.bold())
                .foregroundStyle(connected ? .white : .white.opacity(0.6))
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(connected ? Color.green.opacity(0.18) : Color.white.opacity(0.07))
        .clipShape(Capsule())
    }

    // MARK: - Contenu détaillé de chaque catégorie

    @ViewBuilder
    private func categoryContent(for category: SettingsCategory) -> some View {
        switch category {
        case .accounts:
            accountsSections
        case .playback:
            playbackSections
        case .accessibility:
            accessibilitySections
        case .profiles:
            profilesSections
        case .metadata:
            metadataSections
        case .system:
            systemAndGuideSections
        }
    }

    // 1) COMPTES & SYNCHRO (Nuvio + Trakt QR + Simkl QR)
    @ViewBuilder
    private var accountsSections: some View {
        Section("Compte Nuvio (Profils, Catalogues & Historique)") {
            if let email = appState.nuvioEmail {
                HStack {
                    Label(email, systemImage: "checkmark.icloud.fill")
                        .foregroundStyle(.green)
                    Spacer()
                    if appState.isSyncingNuvio { ProgressView() }
                }
                if !appState.nuvioSyncStatus.isEmpty {
                    Text(appState.nuvioSyncStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button(appState.isSyncingNuvio ? "Synchronisation en cours…" : "Synchroniser profils, historique et liste maintenant") {
                    guard !appState.isSyncingNuvio else { return }
                    Task { await appState.syncWithNuvio(pullProfiles: true) }
                }

                Button("Déconnecter le compte Nuvio", role: .destructive) {
                    appState.signOutNuvio()
                }
            } else {
                Text("Connectez-vous par QR Code (recommandé en priorité) ou par e-mail et mot de passe pour synchroniser tous vos profils, réglages, Mode TV et votre historique.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                #if os(tvOS)
                HStack(spacing: 12) {
                    Button {
                        nuvioLoginMode = "qr"
                    } label: {
                        Label("QR Code (Prioritaire)", systemImage: "qrcode")
                    }
                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: nuvioLoginMode == "qr", horizontalPadding: 14, verticalPadding: 8))

                    Button {
                        nuvioLoginMode = "email"
                        appState.cancelNuvioQRLogin()
                    } label: {
                        Label("E-mail & mot de passe", systemImage: "envelope.fill")
                    }
                    .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: nuvioLoginMode == "email", horizontalPadding: 14, verticalPadding: 8))
                }
                #else
                Picker("Méthode de connexion", selection: $nuvioLoginMode) {
                    Text("QR Code (Recommandé)").tag("qr")
                    Text("E-mail & mot de passe").tag("email")
                }
                .pickerStyle(.segmented)
                .onChange(of: nuvioLoginMode) { _, newMode in
                    if newMode == "email" { appState.cancelNuvioQRLogin() }
                }
                #endif

                if nuvioLoginMode == "qr" {
                    if let qr = appState.nuvioQRSession {
                        qrDisplayBlock(
                            qrURL: qr.verificationURIComplete,
                            userCode: qr.userCode,
                            verifyURI: qr.verificationURI,
                            waitingText: "En attente de validation sur Nuvio..."
                        )
                        #if !os(tvOS)
                        if let directUrl = URL(string: qr.verificationURIComplete) {
                            Link(destination: directUrl) {
                                Label("Ouvrir nuvio.tv/link sur cet appareil", systemImage: "safari.fill")
                            }
                        }
                        #endif
                        Button("Générer un nouveau QR Code") { appState.startNuvioQRLogin() }
                        Button("Annuler le QR Code", role: .destructive) { appState.cancelNuvioQRLogin() }
                    } else {
                        if !appState.nuvioQRStatus.isEmpty {
                            Text(appState.nuvioQRStatus).font(.caption).foregroundStyle(.orange)
                        }
                        Button {
                            appState.startNuvioQRLogin()
                        } label: {
                            Label("Se connecter par QR Code Nuvio", systemImage: "qrcode")
                        }
                    }
                } else {
                    TextField("Adresse e-mail Nuvio", text: $nuvioEmailInput)
                        #if os(iOS)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        #endif
                    SecureField("Mot de passe Nuvio", text: $nuvioPasswordInput)
                        #if os(iOS)
                        .textContentType(.password)
                        #endif
                    if !appState.nuvioSyncStatus.isEmpty {
                        Text(appState.nuvioSyncStatus).font(.caption).foregroundStyle(.orange)
                    }
                    Button(appState.isSyncingNuvio ? "Connexion..." : "Se connecter par e-mail") {
                        let e = nuvioEmailInput
                        let p = nuvioPasswordInput
                        nuvioPasswordInput = ""
                        Task { await appState.signInNuvio(email: e, password: p) }
                    }
                    .disabled(appState.isSyncingNuvio || nuvioEmailInput.trimmingCharacters(in: .whitespaces).isEmpty || nuvioPasswordInput.isEmpty)
                }
            }
        }

        Section("Liaison Trakt par QR Code (Films & Séries)") {
            if let user = appState.traktUsername {
                HStack {
                    Label("Connecté : @\(user)", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    Spacer()
                    if appState.isSyncingTrakt { ProgressView() }
                }
                if !appState.traktStatus.isEmpty {
                    Text(appState.traktStatus).font(.caption).foregroundStyle(.secondary)
                }
                Button(appState.isSyncingTrakt ? "Synchronisation Trakt…" : "Synchroniser Trakt maintenant") {
                    guard !appState.isSyncingTrakt else { return }
                    Task { await appState.syncWithTrakt() }
                }
                Button("Déconnecter Trakt", role: .destructive) { appState.signOutTrakt() }
            } else {
                Text("Synchronise votre progression et Ma liste sur iPhone, iPad, Apple TV, Mac et Web. Vos clés enregistrées sur iPhone/Web se synchronisent automatiquement sur Apple TV via Nuvio.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let qr = appState.traktQRSession {
                    qrDisplayBlock(
                        qrURL: qr.qrURL,
                        userCode: qr.userCode,
                        verifyURI: qr.verificationURI,
                        waitingText: "En attente de validation sur Trakt..."
                    )
                    Button("Générer un nouveau QR Code Trakt") { appState.startTraktQRLogin() }
                    Button("Annuler la liaison Trakt", role: .destructive) { appState.cancelTraktQRLogin() }
                } else {
                    if !appState.traktStatus.isEmpty {
                        Text(appState.traktStatus).font(.caption).foregroundStyle(.orange)
                    }
                    if !appState.traktClientId.isEmpty && !appState.traktClientSecret.isEmpty {
                        Button {
                            appState.startTraktQRLogin()
                        } label: {
                            Label("Lier Trakt par QR Code", systemImage: "qrcode")
                        }
                    }
                }

                TextField("Trakt Client ID (trakt.tv/oauth/applications)", text: $traktIdInput)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    #endif
                SecureField("Trakt Client Secret", text: $traktSecretInput)

                Button("Enregistrer les clés Trakt et générer le QR Code") {
                    appState.saveTrackerCredentials(traktId: traktIdInput, traktSecret: traktSecretInput, pushToNuvio: true)
                    if !appState.traktClientId.isEmpty && !appState.traktClientSecret.isEmpty {
                        appState.startTraktQRLogin()
                    }
                }
                .disabled(traktIdInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || traktSecretInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }

        Section("Liaison Simkl par QR Code (Films, Séries & Animés)") {
            if let user = appState.simklUsername {
                HStack {
                    Label("Connecté : @\(user)", systemImage: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    Spacer()
                    if appState.isSyncingSimkl { ProgressView() }
                }
                if !appState.simklStatus.isEmpty {
                    Text(appState.simklStatus).font(.caption).foregroundStyle(.secondary)
                }
                Button(appState.isSyncingSimkl ? "Synchronisation Simkl…" : "Synchroniser Simkl maintenant") {
                    guard !appState.isSyncingSimkl else { return }
                    Task { await appState.syncWithSimkl() }
                }
                Button("Déconnecter Simkl", role: .destructive) { appState.signOutSimkl() }
            } else {
                Text("Suivi universel films, séries et animés (IMDb, TMDB, MAL, Kitsu) sur tous vos appareils.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                if let qr = appState.simklQRSession {
                    qrDisplayBlock(
                        qrURL: qr.qrURL,
                        userCode: qr.userCode,
                        verifyURI: qr.verificationURI,
                        waitingText: "En attente de validation sur Simkl..."
                    )
                    Button("Générer un nouveau QR Code Simkl") { appState.startSimklQRLogin() }
                    Button("Annuler la liaison Simkl", role: .destructive) { appState.cancelSimklQRLogin() }
                } else {
                    if !appState.simklStatus.isEmpty {
                        Text(appState.simklStatus).font(.caption).foregroundStyle(.orange)
                    }
                    if !appState.simklClientId.isEmpty {
                        Button {
                            appState.startSimklQRLogin()
                        } label: {
                            Label("Lier Simkl par QR Code", systemImage: "qrcode")
                        }
                    }
                }

                TextField("Simkl Client ID (simkl.com/settings/developer)", text: $simklIdInput)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    #endif

                Button("Enregistrer la clé Simkl et générer le QR Code") {
                    appState.saveTrackerCredentials(simklId: simklIdInput, pushToNuvio: true)
                    if !appState.simklClientId.isEmpty {
                        appState.startSimklQRLogin()
                    }
                }
                .disabled(simklIdInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
    }

    // 2) LECTURE & AUDIO
    @ViewBuilder
    private var playbackSections: some View {
        Section("Fin d'épisode & Enchaînement") {
            Toggle("Enchaîner automatiquement les épisodes courts (< 10 min)", isOn: $appState.autoPlayShortEpisodes)
                .onChange(of: appState.autoPlayShortEpisodes) { _, _ in
                    appState.saveAccessibilitySettings()
                }
            Text(appState.autoPlayShortEpisodes
                 ? "Activé par défaut : enchaîne automatiquement les séries à épisodes courts de moins de 10 min (ex. Kaamelott, Bref…) sans toucher aux séries longues."
                 : "Désactivé : les épisodes courts (< 10 min) ne s'enchaînent plus automatiquement.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Toggle("Enchaîner automatiquement tous les épisodes (10 s)", isOn: $appState.autoPlayNextEpisode)
                .onChange(of: appState.autoPlayNextEpisode) { _, _ in
                    appState.saveAccessibilitySettings()
                }
            Text(appState.autoPlayNextEpisode
                 ? "Activé : un compte à rebours de 10 secondes lance automatiquement l'épisode suivant sur toutes les séries."
                 : "Désactivé (recommandé pour les épisodes longs) : à la fin d'un épisode, PirateFlix affiche « Lancer l'épisode suivant » ou « Revenir à l'accueil ».")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section("Langue & Sources vidéo") {
            Picker("Mode langue par défaut", selection: $appState.playbackLanguageMode) {
                ForEach(PlaybackLanguageMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .onChange(of: appState.playbackLanguageMode) { _, _ in
                appState.saveAccessibilitySettings()
            }

            Toggle("Lancer automatiquement la 1re source", isOn: $appState.autoPlayFirstStream)
                .onChange(of: appState.autoPlayFirstStream) { _, _ in
                    appState.saveAccessibilitySettings()
                }
        }

        Section("Adaptation à l'écran (4K / HDR / Dolby Vision) & Lecture") {
            let caps = StremioClient.DisplayScreenCapabilities.detect()
            Text("Écran détecté : \(caps.summaryLabel)")
                .font(.caption.bold())
                .foregroundStyle(.green)

            Toggle("Adapter automatiquement la qualité à l'écran", isOn: $appState.adaptToScreen)
                .onChange(of: appState.adaptToScreen) { _, _ in
                    appState.saveAccessibilitySettings()
                }

            Toggle("Masquer les flux incompatibles (4K / HDR / DV)", isOn: $appState.hideIncompatibleQuality)
                .onChange(of: appState.hideIncompatibleQuality) { _, _ in
                    appState.saveAccessibilitySettings()
                }
            Text(appState.hideIncompatibleQuality
                 ? "Activé : masque les sources au-delà de votre écran pour démarrer plus vite (sauf si aucune autre source n'existe)."
                 : "Désactivé : garde toutes les sources mais place les flux incompatibles en fin de liste avec un badge.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Picker("Qualité maximale des flux", selection: $appState.maxQualityPref) {
                Text("Auto écran (recommandé)").tag("auto")
                Text("4K (2160p)").tag("2160")
                Text("Full HD (1080p)").tag("1080")
                Text("HD (720p)").tag("720")
            }
            .onChange(of: appState.maxQualityPref) { _, _ in
                appState.saveAccessibilitySettings()
            }

            Picker("Maintenir OK pour accélérer la lecture", selection: $appState.holdSpeedRate) {
                Text("Désactivé (1×)").tag(1.0)
                Text("1,25×").tag(1.25)
                Text("1,5×").tag(1.5)
                Text("2× (défaut)").tag(2.0)
                Text("2,5×").tag(2.5)
                Text("3×").tag(3.0)
            }
            .onChange(of: appState.holdSpeedRate) { _, _ in
                appState.saveAccessibilitySettings()
            }

            Toggle("Aperçus sur la barre de lecture", isOn: $appState.seekPreviewEnabled)
                .onChange(of: appState.seekPreviewEnabled) { _, _ in
                    appState.saveAccessibilitySettings()
                }
            Text("Affiche une vignette de scène et le minutage précis lorsque vous avancez ou reculez.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section("Audio Casque / AirPods & Synchro A/V") {
            Picker("Mode Casque / AirPods", selection: $appState.headphoneAudioMode) {
                ForEach(HeadphoneAudioMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .onChange(of: appState.headphoneAudioMode) { _, _ in
                appState.saveAccessibilitySettings()
            }

            Text("Sortie audio détectée : \(AudioOutputRouteHelper.activeOutputSummary())")
                .font(.caption)
                .foregroundStyle(.secondary)

            Picker("Calibration synchro audio/vidéo", selection: $appState.audioDelayMs) {
                Text("-200 ms").tag(-200)
                Text("-150 ms").tag(-150)
                Text("-100 ms").tag(-100)
                Text("-50 ms").tag(-50)
                Text("0 ms (Calibré — recommandé)").tag(0)
                Text("+50 ms").tag(50)
                Text("+100 ms").tag(100)
                Text("+150 ms").tag(150)
                Text("+200 ms").tag(200)
            }
            .onChange(of: appState.audioDelayMs) { _, _ in
                appState.saveAccessibilitySettings()
            }
        }

        Section("Thème & Identité (\(appState.brandName))") {
            Picker("Thème complet (logo, couleurs, typo & intro)", selection: $appState.appTheme) {
                Text("☠️ PirateFlix — Bleu Océan & Galion (défaut)").tag("pirateflix")
                Text("🦀 Pinceflix — Rouge Cinéma & Pince").tag("pinceflix")
            }
            .onChange(of: appState.appTheme) { _, _ in
                appState.saveAccessibilitySettings()
            }

            Button {
                appState.showIntroNow = true
            } label: {
                Label("Rejouer l'introduction \(appState.brandUpper)", systemImage: "film")
            }
        }

        Section("Intro \(appState.brandUpper) au démarrage") {
            Toggle("Jouer l'intro \(appState.brandUpper) au démarrage", isOn: $appState.playIntroOnLaunch)
                .onChange(of: appState.playIntroOnLaunch) { _, _ in
                    appState.saveAccessibilitySettings()
                }

            Picker("Son de l'intro", selection: $appState.introSoundMode) {
                ForEach(IntroSoundMode.allCases) { m in
                    Text(m.label).tag(m)
                }
            }
            .onChange(of: appState.introSoundMode) { _, _ in
                appState.saveAccessibilitySettings()
            }
        }

        Section("Écran de veille cinéma") {
            Picker("Déclenchement après inactivité", selection: $appState.screensaverDelaySeconds) {
                Text("Désactivé").tag(0)
                Text("2 minutes").tag(120)
                Text("5 minutes (recommandé)").tag(300)
                Text("10 minutes").tag(600)
                Text("15 minutes").tag(900)
                Text("30 minutes").tag(1800)
            }
            .onChange(of: appState.screensaverDelaySeconds) { _, newDelay in
                if newDelay <= 0 { appState.showScreensaverNow = false }
                appState.recordUserActivity()
                appState.saveAccessibilitySettings()
            }

            Button {
                appState.showScreensaverNow = true
            } label: {
                Label("Lancer l'écran de veille maintenant", systemImage: "sparkles.tv")
            }
        }

        Section("Taille des affiches") {
            Picker("Format des fiches (Accueil, Recherche & Ma liste)", selection: $appState.posterCardSize) {
                ForEach(PosterCardSize.allCases) { sz in
                    Text(sz.label).tag(sz)
                }
            }
            .onChange(of: appState.posterCardSize) { _, _ in
                appState.saveAccessibilitySettings()
            }
        }
    }

    // 3) ACCESSIBILITÉ & VOICEOVER
    @ViewBuilder
    private var accessibilitySections: some View {
        Section("Lecture vocale des sous-titres FR") {
            Toggle("Lire automatiquement les sous-titres FR en VOSTFR", isOn: $appState.autoReadSubtitles)
                .onChange(of: appState.autoReadSubtitles) { _, _ in
                    appState.saveAccessibilitySettings()
                }

            Toggle("🍿 Lecture vocale automatique de CinéChat (voix naturelle HD)", isOn: $appState.cinechatAutoVoice)
                .onChange(of: appState.cinechatAutoVoice) { _, _ in
                    appState.saveAccessibilitySettings()
                }

            Toggle("🔔 Notifications de sorties (Ma liste & Reprendre la lecture)", isOn: $appState.releaseNotificationsEnabled)
                .onChange(of: appState.releaseNotificationsEnabled) { _, enabled in
                    appState.saveAccessibilitySettings()
                    if enabled {
                        ReleaseNotificationManager.shared.requestPermissionIfNeeded()
                        Task { await appState.testOrCheckReleaseNotifications() }
                    }
                }

            Button("🔔 Vérifier / Tester les sorties maintenant") {
                appState.releaseNotificationsEnabled = true
                appState.saveAccessibilitySettings()
                Task { await appState.testOrCheckReleaseNotifications() }
            }

            Picker("Moteur de lecture vocale", selection: $appState.subtitleReadMode) {
                ForEach(SubtitleReadMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .onChange(of: appState.subtitleReadMode) { _, _ in
                appState.saveAccessibilitySettings()
            }

            if appState.subtitleReadMode == .neural {
                Picker("Voix française HD", selection: $appState.neuralTtsVoice) {
                    ForEach(NeuralFrenchVoiceOption.all) { opt in
                        Text(opt.label).tag(opt.id)
                    }
                }
                .onChange(of: appState.neuralTtsVoice) { _, _ in
                    appState.saveAccessibilitySettings()
                }

                Picker("Volume voix / animé", selection: $appState.neuralTtsVolume) {
                    Text("30 % (Très discret)").tag(Float(0.30))
                    Text("50 % (Discret)").tag(Float(0.50))
                    Text("65 % (Équilibré — défaut)").tag(Float(0.65))
                    Text("85 % (Fort)").tag(Float(0.85))
                    Text("100 % (Maximum normal)").tag(Float(1.00))
                    Text("125 % (Amplifié)").tag(Float(1.25))
                    Text("150 % (Très fort)").tag(Float(1.50))
                }
                .onChange(of: appState.neuralTtsVolume) { _, _ in
                    appState.saveAccessibilitySettings()
                }

                Picker("Vitesse de la voix HD", selection: $appState.neuralTtsRate) {
                    Text("0,75x (Très lente)").tag(Float(0.75))
                    Text("0,85x (Lente)").tag(Float(0.85))
                    Text("1,00x (Normale)").tag(Float(1.00))
                    Text("1,15x (Rapide)").tag(Float(1.15))
                    Text("1,30x (Très rapide)").tag(Float(1.30))
                    Text("1,50x (Ultra rapide)").tag(Float(1.50))
                }
                .onChange(of: appState.neuralTtsRate) { _, _ in
                    appState.saveAccessibilitySettings()
                }
            } else {
                Picker("Vitesse de lecture vocale", selection: $appState.subtitleSpeechRate) {
                    Text("Lente").tag(Float(0.46))
                    Text("Normale").tag(Float(0.54))
                    Text("Rapide").tag(Float(0.60))
                    Text("Très rapide").tag(Float(0.66))
                }
                .onChange(of: appState.subtitleSpeechRate) { _, _ in
                    appState.saveAccessibilitySettings()
                }
            }

            Picker("Taille des sous-titres à l'écran", selection: $appState.subtitleFontScale) {
                Text("Petit (85 %)").tag(0.85)
                Text("Standard (défaut)").tag(1.0)
                Text("Grand").tag(1.15)
                Text("Très grand").tag(1.35)
                Text("Géant (malvoyant)").tag(1.6)
            }
            .onChange(of: appState.subtitleFontScale) { _, _ in
                appState.saveAccessibilitySettings()
            }

            Picker("Opacité des sous-titres (texte)", selection: $appState.subtitleTextOpacity) {
                Text("100 % (défaut)").tag(1.0)
                Text("85 %").tag(0.85)
                Text("70 %").tag(0.70)
                Text("55 %").tag(0.55)
            }
            .onChange(of: appState.subtitleTextOpacity) { _, _ in
                appState.saveAccessibilitySettings()
            }

            Picker("Opacité de l'arrière-plan des sous-titres", selection: $appState.subtitleBackgroundOpacity) {
                Text("0 % (Sans arrière-plan — défaut)").tag(0.0)
                Text("25 % (Très léger)").tag(0.25)
                Text("50 % (Moyen)").tag(0.50)
                Text("75 % (Foncé)").tag(0.75)
                Text("90 % (Opaque)").tag(0.90)
            }
            .onChange(of: appState.subtitleBackgroundOpacity) { _, _ in
                appState.saveAccessibilitySettings()
            }

            Button("Tester la voix française maintenant") {
                voiceTester.configure(
                    enabled: true,
                    mode: appState.subtitleReadMode,
                    rate: appState.subtitleSpeechRate,
                    neuralVoice: appState.neuralTtsVoice,
                    neuralVolume: appState.neuralTtsVolume,
                    neuralRate: appState.neuralTtsRate
                )
                voiceTester.testFrenchVoice()
            }
        }

        Section("Fonctionnement dans le lecteur") {
            Text("• En mode VOSTFR : VoiceOver lit automatiquement chaque sous-titre français sans couper le son du film ou de l'anime.\n• En mode VF : les sous-titres et la lecture vocale sont coupés automatiquement.\n• Les boutons -10 s / +10 s s'affichent automatiquement quand VoiceOver est activé.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // 4) PROFILS & MODE D'INTERFACE (STREAMING / TV FREEBOX)
    @ViewBuilder
    private var profilesSections: some View {
        if let active = appState.activeProfile {
            Section("Interface de ce profil (indépendant)") {
                Toggle(isOn: Binding(
                    get: { appState.isProfileTvMode(active) },
                    set: { appState.setProfileTvMode(active, enabled: $0) }
                )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Mode TV en direct (interface type Freebox)")
                            .font(.headline)
                        Text("Actif uniquement sur « \(active.name) » : transforme l'accueil et la recherche en guide TV (chaînes, numéros, catégories, favoris TV — zéro film ni série). Les autres profils restent 100 % intacts.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                Toggle(isOn: Binding(
                    get: { appState.isProfileKidsMode(active) },
                    set: { appState.setProfileKidsMode(active, enabled: $0) }
                )) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Mode Enfant (Jeunesse)")
                            .font(.headline)
                        Text("Actif uniquement sur « \(active.name) » (synchronisé sur tous vos appareils) : filtre l'accueil, la recherche, le calendrier et les collections pour n'afficher que des dessins animés et films/séries jeunesse adaptés aux enfants.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }

        Section("Profil actif & Photo personnalisée") {
            if let active = appState.activeProfile {
                HStack(spacing: 14) {
                    ProfileAvatarView(
                        colorHex: active.colorHex ?? "#B91C1C",
                        avatarImageBase64: active.avatarImageBase64,
                        avatarImageUrl: active.avatarImageUrl,
                        size: 56,
                        isEditing: false
                    )
                    VStack(alignment: .leading, spacing: 3) {
                        Text(active.name)
                            .font(.headline)
                        Text(appState.isProfileTvMode(active) ? "Mode TV en direct" : "Profil actif (rouvert automatiquement)")
                            .font(.caption)
                            .foregroundStyle(appState.isProfileTvMode(active) ? .red : .green)
                    }
                    Spacer()
                }
                .padding(.vertical, 4)

                #if os(iOS)
                PhotosPicker(selection: $settingsPickedPhoto, matching: .images, photoLibrary: .shared()) {
                    Label("Choisir une photo de ma médiathèque", systemImage: "photo.on.rectangle.angled")
                }
                #endif

                TextField("Ou coller un lien URL d'image (photo de profil)", text: $profileAvatarUrlInput)
                    #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    #endif
                if !profileAvatarUrlInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && profileAvatarUrlInput.trimmingCharacters(in: .whitespacesAndNewlines) != (active.avatarImageUrl ?? "") {
                    Button("Appliquer cette photo URL") {
                        appState.updateProfileAvatar(active, base64: nil, imageUrl: profileAvatarUrlInput)
                    }
                }
                if active.avatarImageBase64 != nil || (active.avatarImageUrl?.isEmpty == false) {
                    Button("Supprimer la photo de profil", role: .destructive) {
                        appState.updateProfileAvatar(active, base64: nil, imageUrl: nil)
                        profileAvatarUrlInput = ""
                    }
                }
            }
            Button("Changer / Gérer les profils") {
                appState.showProfilePicker = true
            }
            Button(appState.activeProfileIsTvMode ? "Actualiser les chaînes TV" : "Actualiser les catalogues") {
                Task { await appState.refreshHome() }
            }
            if !appState.activeProfileIsTvMode && !appState.watchHistory.isEmpty {
                Button("Effacer l'historique « Reprendre la lecture »", role: .destructive) {
                    appState.clearWatchHistory()
                }
            }
        }

        if !appState.profiles.isEmpty {
            Section("Profils synchronisés (\(appState.profiles.count))") {
                ForEach(appState.profiles) { profile in
                    HStack(spacing: 12) {
                        ProfileAvatarView(
                            colorHex: profile.colorHex ?? "#B91C1C",
                            avatarImageBase64: profile.avatarImageBase64,
                            avatarImageUrl: profile.avatarImageUrl,
                            size: 38,
                            isEditing: false
                        )
                        Button {
                            Task { await appState.selectProfile(profile) }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(profile.name).font(.headline)
                                    if appState.isProfileTvMode(profile) {
                                        Text("TV")
                                            .font(.caption2.weight(.black))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.red)
                                            .foregroundStyle(.white)
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                    }
                                    if appState.isProfileKidsMode(profile) {
                                        Text("ENFANT")
                                            .font(.caption2.weight(.black))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Color.green)
                                            .foregroundStyle(.white)
                                            .clipShape(RoundedRectangle(cornerRadius: 4))
                                    }
                                }
                                Text(appState.isProfileTvMode(profile)
                                     ? "Interface TV en direct (Freebox)"
                                     : (appState.isProfileKidsMode(profile) ? "Profil Enfant (Jeunesse filtrée)" : "Interface Streaming Films & Séries"))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer()
                        if appState.activeProfileId == profile.id {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.red)
                        }
                    }
                }
                .onDelete { offsets in
                    for idx in offsets {
                        appState.deleteProfile(appState.profiles[idx])
                    }
                }
            }
        }
    }

    // 5) AFFICHES, MA LISTE & ALGORITHME DE GOÛTS
    @ViewBuilder
    private var metadataSections: some View {
        Section("Ma liste & Recommandations personnalisées") {
            NavigationLink(destination: FavoritesView()) {
                Label("Ouvrir Ma liste (\(appState.favorites.count) titre\(appState.favorites.count > 1 ? "s" : ""))", systemImage: "bookmark.fill")
            }

            let likedCount = appState.contentRatings.values.filter { $0.rating == .liked }.count
            let dislikedCount = appState.contentRatings.values.filter { $0.rating == .disliked }.count
            Text("Vos votes : \(likedCount) J'aime 👍 • \(dislikedCount) Je n'aime pas 👎.\nChaque vote améliore automatiquement « Sélectionné pour vous », les suggestions de fin de film et « Au hasard ».")
                .font(.caption)
                .foregroundStyle(.secondary)
        }

        Section("Affiches & Métadonnées françaises — Clé TMDB (« \(appState.activeProfile?.name ?? "ce profil") »)") {
            let profName = appState.activeProfile?.name ?? "ce profil"
            Text(appState.effectiveTmdbApiKey != nil
                 ? "Clé TMDB active uniquement pour « \(profName) » : jamais partagée ni mélangée avec les autres profils."
                 : "Clé TMDB strictement isolée à « \(profName) » : si un autre profil souhaite une clé, il devra ajouter la sienne.")
                .font(.caption)
                .foregroundStyle(.secondary)

            TextField("Clé API TMDB de « \(profName) » (isolée à ce profil)", text: $tmdbKeyInput)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                #endif

            Button("Enregistrer pour « \(profName) » et actualiser") {
                appState.saveActiveProfileTmdbApiKey(tmdbKeyInput)
                Task { await appState.repairWatchHistoryMetadata(force: true) }
            }

            if appState.effectiveTmdbApiKey != nil {
                Button("Supprimer la clé TMDB de « \(profName) »", role: .destructive) {
                    tmdbKeyInput = ""
                    appState.saveActiveProfileTmdbApiKey("")
                }
            }

            Button(appState.isRepairingMetadata ? "Actualisation des affiches..." : "Actualiser les affiches et titres (Reprendre la lecture)") {
                guard !appState.isRepairingMetadata else { return }
                Task { await appState.repairWatchHistoryMetadata(force: true) }
            }

            if !appState.metadataRepairStatus.isEmpty {
                Text(appState.metadataRepairStatus)
                    .font(.caption)
                    .foregroundStyle(.green)
            }
        }
    }

    // 6) GUIDE RAPIDE & MISES À JOUR
    @ViewBuilder
    private var systemAndGuideSections: some View {
        Section("Mises à jour de PirateFlix") {
            Text(updateService.statusText.isEmpty ? "Version installée : v\(updateService.currentVersion)" : updateService.statusText)
                .font(.caption)
                .foregroundStyle(.secondary)

            Button(updateService.isChecking ? "Vérification en cours..." : "Vérifier les mises à jour") {
                guard !updateService.isChecking else { return }
                Task {
                    await updateService.check()
                    await appState.checkForAppUpdateInBackground()
                }
            }

            if updateService.isUpdateAvailable, let dlURL = updateService.downloadURL {
                Button("Télécharger la mise à jour (.ipa)") {
                    openURL(dlURL)
                }
            }

            Button("Rejouer l'intro PINCEFLIX") {
                appState.showIntroNow = true
            }
        }

        Section("Guide rapide de configuration PirateFlix") {
            guideRow(
                title: "1. Synchronisation multi-appareils",
                detail: "Ouvrez « Comptes & Synchro » : scannez le QR Code Nuvio pour importer automatiquement vos profils, vos catalogues et votre historique. Liez Trakt et/ou Simkl par QR Code pour retrouver votre suivi sur tous vos appareils."
            )
            guideRow(
                title: "2. Lecture VF / VOSTFR & VoiceOver",
                detail: "Dans le lecteur, un seul bouton bascule entre VF (audio français, sous-titres coupés) et VOSTFR (VO japonaise/coréenne/anglaise + sous-titres FR lus par votre VoiceOver Apple)."
            )
            guideRow(
                title: "3. Son optimisé au casque / AirPods",
                detail: "En mode Auto, PirateFlix détecte automatiquement vos AirPods ou votre casque Bluetooth et active le downmix stéréo voix claires (sans compression mains-libres)."
            )
            guideRow(
                title: "4. Passer Intro/Outro & Fin d'épisode",
                detail: "Les boutons « Passer l'intro » et « Passer l'outro » sont toujours cliquables (jamais automatiques). À la fin d'un épisode, choisissez librement « Lancer l'épisode suivant » ou « Revenir à l'accueil »."
            )
            guideRow(
                title: "5. Contrôles rapides dans le lecteur",
                detail: "Apple TV : Play/Pause instantané, Gauche/Droite (-10s/+10s), Clic/Haut/Bas pour afficher le HUD (qui disparaît seul après 4,5 s). iPhone/iPad : double-tap gauche/droite (-10s/+10s)."
            )
        }
    }

    private func guideRow(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.subheadline.bold())
                .foregroundStyle(.primary)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func qrDisplayBlock(qrURL: String, userCode: String, verifyURI: String, waitingText: String) -> some View {
        VStack(spacing: 12) {
            if let uiImg = NuvioQRCodeGenerator.image(for: qrURL) {
                Image(uiImage: uiImg)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 200, height: 200)
                    .padding(12)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .accessibilityLabel("QR code de connexion. Ouvrez \(verifyURI) avec le code \(userCode)")
            }
            Text(userCode)
                .font(.system(size: 30, weight: .black, design: .monospaced))
                .kerning(4)
            Text("Scannez avec votre téléphone ou ouvrez \(verifyURI)")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(spacing: 8) {
                ProgressView()
                Text(waitingText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }
}
