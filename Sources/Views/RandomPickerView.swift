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

    @State private var filter: RandomMediaFilter = .movie
    @State private var pickedItem: MetaPreview?
    @State private var pickedIsPersonalized: Bool = false
    @State private var selectedItemForDetail: MetaPreview?
    @State private var isRolling = false
    @State private var recentKeys: [String] = []
    @State private var rollGeneration: Int = 0
    #if os(tvOS)
    private enum RandomTvFocus: Hashable {
        case movie, series, roll, watch, fav, like, dislike
    }
    @FocusState private var tvFocus: RandomTvFocus?
    #endif

    private var isTV: Bool {
        #if os(tvOS)
        return true
        #else
        return false
        #endif
    }

    var body: some View {
        #if os(tvOS)
        randomContent
            .navigationDestination(item: $selectedItemForDetail) { item in
                DetailView(preview: item)
            }
        #else
        NavigationStack {
            randomContent
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        TopBarProfileButton(compact: true)
                    }
                }
        }
        #endif
    }

    private var randomContent: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea()

            #if os(tvOS)
            // Mise en page Apple TV 4K 100 % fixe (sans scroll, zéro saut de position, focus toujours stable !)
            VStack(spacing: 24) {
                // Barre de contrôle fixe en haut : Titre + Filtres + Bouton « Autre tirage » alignés vers la gauche/centre (juste au-dessus de Regarder !)
                HStack(spacing: 24) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Au hasard")
                            .font(.title2.bold())
                            .foregroundStyle(.white)
                        Text("Découverte hors de votre liste et de vos habitudes.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }

                    HStack(spacing: 12) {
                        ForEach(RandomMediaFilter.allCases) { f in
                            let fTarget: RandomTvFocus = (f == .movie) ? .movie : .series
                            Button {
                                filter = f
                                Task { await rollRandom() }
                            } label: {
                                Text(f.rawValue)
                                    .font(.headline.bold())
                            }
                            .focused($tvFocus, equals: fTarget)
                            .onMoveCommand { dir in
                                if dir == .down && pickedItem != nil {
                                    tvFocus = .watch
                                }
                            }
                            .buttonStyle(PinceflixFocusPillButtonStyle(isSelected: filter == f, horizontalPadding: 22, verticalPadding: 12))
                        }
                    }

                    // Pousse le bouton « Nouveau tirage » à l'extrémité droite de la barre
                    Spacer(minLength: 16)

                    // Jamais .disabled(isRolling) sur tvOS : sinon le focus quitte le bouton et remonte sur « Accueil » !
                    Button {
                        guard !isRolling else { return }
                        Task { await rollRandom(keepRollFocus: true) }
                    } label: {
                        Label(isRolling ? "Tirage..." : "Nouveau tirage", systemImage: "shuffle")
                            .font(.headline.bold())
                    }
                    .focused($tvFocus, equals: .roll)
                    .onMoveCommand { dir in
                        if dir == .down && pickedItem != nil {
                            tvFocus = .watch
                        }
                    }
                    .buttonStyle(PinceflixFocusPillButtonStyle(isSelected: true, horizontalPadding: 28, verticalPadding: 14))
                }
                .padding(.horizontal, 48)
                .focusSection()

                // Carte cinéma horizontale à hauteur STRICTEMENT FIXE (ne disparaît et ne bouge jamais pendant le tirage)
                tvFixedCinemaCard
                    .padding(.horizontal, 48)
                    .focusSection()

                Spacer(minLength: 10)
            }
            .padding(.top, 12)
            #else
            // Mise en page iPhone / iPad / Mac à hauteur de carte fixe (aucun décalage du bouton « Autre tirage »)
            ScrollView {
                VStack(spacing: 16) {
                    VStack(spacing: 4) {
                        Text("Au hasard")
                            .font(.title2.bold())
                            .foregroundStyle(.white)
                        Text("Découvrez un film ou une série hors de votre liste.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 8)

                    HStack(spacing: 8) {
                        ForEach(RandomMediaFilter.allCases) { f in
                            Button(f.rawValue) {
                                filter = f
                                Task { await rollRandom() }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(filter == f ? AppBrandTheme.accent : Color.white.opacity(0.14))
                            .foregroundStyle(.white)
                        }

                        Spacer(minLength: 8)

                        Button {
                            guard !isRolling else { return }
                            Task { await rollRandom() }
                        } label: {
                            Label(isRolling ? "Tirage..." : "Nouveau tirage", systemImage: "shuffle")
                                .font(.subheadline.bold())
                                .lineLimit(1)
                                .padding(.horizontal, 16)
                                .padding(.vertical, 10)
                                .background(AppBrandTheme.accent)
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal)

                    mobileFixedCard
                        .padding(.horizontal)
                        .padding(.bottom, 24)
                }
            }
            #endif
        }
        .task {
            if pickedItem == nil {
                await rollRandom()
            }
        }
    }

    #if os(tvOS)
    // MARK: - Carte Apple TV 4K horizontale à hauteur fixe (zéro saut)
    private var tvFixedCinemaCard: some View {
        ZStack {
            HStack(spacing: 0) {
                // Visuel HD fixe à gauche
                ZStack(alignment: .topLeading) {
                    if let item = pickedItem {
                        let visualURL = item.background ?? item.poster ?? ""
                        CachedAsyncImage(urlString: visualURL) {
                            Rectangle().fill(Color.white.opacity(0.08))
                        }
                        .frame(width: 720, height: 540)
                        .clipped()
                    } else {
                        Rectangle()
                            .fill(Color.white.opacity(0.06))
                            .frame(width: 720, height: 540)
                    }

                    LinearGradient(
                        colors: [.clear, Color(red: 0.10, green: 0.10, blue: 0.13).opacity(0.95)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: 720, height: 540)

                    if let item = pickedItem {
                        Text((pickedIsPersonalized ? "✨ POUR VOUS • " : "DÉCOUVERTE • ") + (item.type == "movie" ? "FILM" : "SÉRIE"))
                            .font(.caption.bold())
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .background(Color.black.opacity(0.78))
                            .foregroundStyle(.white)
                            .clipShape(Capsule())
                            .padding(22)
                    }
                }
                .frame(width: 720, height: 540)

                // Infos + synopsis FR + actions fixes à droite
                VStack(alignment: .leading, spacing: 14) {
                    if let item = pickedItem {
                        OfficialTitleLogoView(
                            item: item,
                            maxHeight: 110,
                            maxWidth: 460,
                            fallbackFont: .system(size: 40, weight: .black),
                            alignment: .leading
                        )
                        .frame(maxWidth: .infinity, alignment: .leading)

                        HStack(spacing: 12) {
                            if let year = item.releaseInfo, !year.isEmpty {
                                Text(year)
                            }
                            if let rating = item.imdbRating, !rating.isEmpty {
                                Text("★ \(rating)")
                                    .foregroundStyle(.green)
                            }
                            if let genres = item.genres, !genres.isEmpty {
                                Text(StremioClient.translateGenres(genres)?.prefix(3).joined(separator: " • ") ?? "")
                                    .lineLimit(1)
                            }
                        }
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.secondary)

                        Text((item.description?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                             ? item.description!
                             : "Aucun résumé disponible pour ce titre.")
                            .font(.callout)
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(6)
                            .frame(maxWidth: .infinity, alignment: .topLeading)

                        Spacer(minLength: 8)

                        HStack(spacing: 16) {
                            Button {
                                selectedItemForDetail = item
                            } label: {
                                Label("Regarder", systemImage: "play.fill")
                                    .font(.headline.bold())
                            }
                            .focused($tvFocus, equals: .watch)
                            .onMoveCommand { dir in
                                if dir == .up { tvFocus = .movie }
                            }
                            .buttonStyle(PinceflixFocusPillButtonStyle(
                                isSelected: true,
                                accentColor: AppBrandTheme.accent,
                                cornerRadius: 12,
                                horizontalPadding: 28,
                                verticalPadding: 16
                            ))

                            Button {
                                appState.toggleFavorite(item)
                            } label: {
                                Label(
                                    "Ma liste",
                                    systemImage: appState.isFavorite(item) ? "checkmark" : "plus"
                                )
                                .font(.headline.bold())
                            }
                            .focused($tvFocus, equals: .fav)
                            .onMoveCommand { dir in
                                if dir == .up { tvFocus = .movie }
                            }
                            .buttonStyle(PinceflixFocusPillButtonStyle(isSelected: appState.isFavorite(item), cornerRadius: 12, horizontalPadding: 24, verticalPadding: 16))

                            Button {
                                appState.setRating(.liked, for: item)
                            } label: {
                                Image(systemName: appState.isLiked(item) ? "hand.thumbsup.fill" : "hand.thumbsup")
                                    .font(.headline.bold())
                            }
                            .focused($tvFocus, equals: .like)
                            .onMoveCommand { dir in
                                if dir == .up { tvFocus = .movie }
                            }
                            .buttonStyle(PinceflixFocusPillButtonStyle(isSelected: appState.isLiked(item), accentColor: Color.green.opacity(0.85), cornerRadius: 12, horizontalPadding: 20, verticalPadding: 16))
                            .accessibilityLabel(appState.isLiked(item) ? "Retirer J'aime" : "J'aime ce titre")

                            Button {
                                appState.setRating(.disliked, for: item)
                                if appState.isDisliked(item) {
                                    Task { await rollRandom() }
                                }
                            } label: {
                                Image(systemName: appState.isDisliked(item) ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                                    .font(.headline.bold())
                            }
                            .focused($tvFocus, equals: .dislike)
                            .onMoveCommand { dir in
                                if dir == .up { tvFocus = .movie }
                            }
                            .buttonStyle(PinceflixFocusPillButtonStyle(isSelected: appState.isDisliked(item), accentColor: Color.red.opacity(0.85), cornerRadius: 12, horizontalPadding: 20, verticalPadding: 16))
                            .accessibilityLabel("Je n'aime pas, passer à une autre proposition")
                        }
                    } else {
                        Spacer()
                        Text("Appuyez sur « Autre tirage » pour lancer une découverte.")
                            .font(.headline)
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
                .padding(36)
                .frame(maxWidth: .infinity, maxHeight: 540, alignment: .topLeading)
            }
            .frame(maxWidth: .infinity, minHeight: 540, maxHeight: 540)
            .background(Color(red: 0.10, green: 0.10, blue: 0.13))
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .overlay(
                RoundedRectangle(cornerRadius: 22)
                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
            )
            .opacity(isRolling ? 0.55 : 1.0)
            .animation(.easeInOut(duration: 0.18), value: isRolling)

            if isRolling {
                ProgressView("Recherche d'une découverte en français...")
                    .tint(.red)
                    .foregroundStyle(.white)
                    .padding(24)
                    .background(Color.black.opacity(0.82))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
            }
        }
        .frame(height: 540)
    }
    #else
    // MARK: - Carte Mobile / iPad à hauteur fixe (zéro saut)
    private var mobileFixedCard: some View {
        let imgH = cardImageHeight
        let totalH = imgH + 250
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
                        Rectangle()
                            .fill(Color.white.opacity(0.06))
                            .frame(height: imgH)
                    }

                    LinearGradient(
                        colors: [.clear, Color.black.opacity(0.35), Color(red: 0.10, green: 0.10, blue: 0.13)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: imgH)

                    if let item = pickedItem {
                        Text((pickedIsPersonalized ? "✨ POUR VOUS • " : "DÉCOUVERTE • ") + (item.type == "movie" ? "FILM" : "SÉRIE"))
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
                            if let year = item.releaseInfo, !year.isEmpty {
                                Text(year)
                            }
                            if let rating = item.imdbRating, !rating.isEmpty {
                                Text("★ \(rating)")
                                    .foregroundStyle(.green)
                            }
                            if let genres = item.genres, !genres.isEmpty {
                                Text(StremioClient.translateGenres(genres)?.prefix(3).joined(separator: " • ") ?? "")
                                    .lineLimit(1)
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                        Text((item.description?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                             ? item.description!
                             : "Aucun résumé disponible.")
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.86))
                            .lineLimit(4)

                        Spacer(minLength: 4)

                        HStack(spacing: 12) {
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

                            Button {
                                appState.toggleFavorite(item)
                            } label: {
                                Label(
                                    "Ma liste",
                                    systemImage: appState.isFavorite(item) ? "checkmark" : "plus"
                                )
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
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    .background(appState.isLiked(item) ? Color.green.opacity(0.85) : Color.white.opacity(0.16))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(appState.isLiked(item) ? "Retirer J'aime" : "J'aime ce titre")

                            Button {
                                appState.setRating(.disliked, for: item)
                                if appState.isDisliked(item) {
                                    Task { await rollRandom() }
                                }
                            } label: {
                                Image(systemName: appState.isDisliked(item) ? "hand.thumbsdown.fill" : "hand.thumbsdown")
                                    .font(.subheadline.bold())
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 12)
                                    .background(appState.isDisliked(item) ? Color.red.opacity(0.85) : Color.white.opacity(0.16))
                                    .foregroundStyle(.white)
                                    .clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Je n'aime pas, passer à une autre proposition")
                        }
                    } else {
                        Spacer()
                        Text("Chargement d'une découverte aléatoire...")
                            .foregroundStyle(.secondary)
                        Spacer()
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, maxHeight: 250, alignment: .topLeading)
            }
            .frame(maxWidth: 620, minHeight: totalH, maxHeight: totalH)
            .background(Color(red: 0.10, green: 0.10, blue: 0.13))
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(Color.white.opacity(0.10), lineWidth: 1)
            )
            .opacity(isRolling ? 0.55 : 1.0)
            .animation(.easeInOut(duration: 0.18), value: isRolling)

            if isRolling {
                ProgressView()
                    .tint(.red)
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
        return 540
        #else
        return hSizeClass == .regular ? 300 : 210
        #endif
    }

    private func rollRandom(keepRollFocus: Bool = false) async {
        rollGeneration &+= 1
        let gen = rollGeneration
        isRolling = true
        defer {
            if gen == rollGeneration {
                isRolling = false
                #if os(tvOS)
                if keepRollFocus {
                    DispatchQueue.main.async {
                        tvFocus = .roll
                    }
                }
                #endif
            }
        }

        let targetType: String = (filter == .series) ? "series" : "movie"

        // Exclure Ma liste, l'historique, les derniers tirages et TOUS les titres dislikés
        var hardExcluded = Set(recentKeys)
        for fav in appState.favorites { hardExcluded.insert(fav.uniqueKey) }
        for hist in appState.watchHistory { hardExcluded.insert(hist.item.uniqueKey) }
        for entry in appState.contentRatings.values where entry.rating == .disliked {
            hardExcluded.insert(entry.key)
        }
        let weights = appState.genreAffinityWeights()

        // 1) Pool personnalisé basé sur les contenus visionnés, aimés (👍) et Ma liste
        let precomputed = (targetType == "movie" ? appState.recommendedMoviesForYou : appState.recommendedSeriesForYou)
            .filter { !hardExcluded.contains($0.uniqueKey) }

        var tasteSeeds: [MetaPreview] = []
        var seedSeen = Set<String>()
        func addSeed(_ m: MetaPreview) {
            let match = (targetType == "movie") ? (m.type == "movie") : (m.type != "movie")
            if match && seedSeen.insert(m.uniqueKey).inserted { tasteSeeds.append(m) }
        }
        for e in appState.contentRatings.values.filter({ $0.rating == .liked }).sorted(by: { $0.updatedAt > $1.updatedAt }) {
            addSeed(MetaPreview(id: e.itemId, type: e.type, name: e.name, poster: nil, background: nil, description: nil, releaseInfo: nil, imdbRating: nil, genres: e.genres))
        }
        for h in appState.watchHistory { addSeed(h.item) }
        for f in appState.favorites { addSeed(f) }

        var seedRecs: [MetaPreview] = []
        if precomputed.count < 6 && !tasteSeeds.isEmpty {
            for s in tasteSeeds.prefix(2) {
                let batch = await StremioClient.shared.fetchRecommendations(for: s, apiKey: appState.effectiveTmdbApiKey)
                seedRecs.append(contentsOf: batch.filter {
                    ((targetType == "movie") ? ($0.type == "movie") : ($0.type != "movie")) && !hardExcluded.contains($0.uniqueKey)
                })
            }
        }
        guard gen == rollGeneration else { return }

        var pSeen = Set<String>()
        let personalizedPool = (precomputed + seedRecs)
            .filter { pSeen.insert($0.uniqueKey).inserted }
            .sorted { appState.tasteScore(for: $0, weights: weights) > appState.tasteScore(for: $1, weights: weights) }

        var rawChoice: MetaPreview? = nil
        var fromTaste = false
        if !personalizedPool.isEmpty && Double.random(in: 0...1) < 0.72 {
            rawChoice = Array(personalizedPool.prefix(min(10, personalizedPool.count))).randomElement()
            fromTaste = (rawChoice != nil)
        }

        if rawChoice == nil {
            let homeKeys = Set(appState.homeRows.flatMap(\.items).map(\.uniqueKey))
            let discovered = await StremioClient.shared.fetchRandomDiscovery(
                type: targetType,
                apiKey: appState.effectiveTmdbApiKey
            )
            guard gen == rollGeneration else { return }

            var pool = discovered.filter { !hardExcluded.contains($0.uniqueKey) && !homeKeys.contains($0.uniqueKey) }
            if pool.isEmpty {
                pool = discovered.filter { !hardExcluded.contains($0.uniqueKey) }
            }
            if pool.isEmpty {
                pool = appState.homeRows.flatMap(\.items).filter { item in
                    let isSeries = item.type == "series" || item.type == "anime"
                    if targetType == "movie" && isSeries { return false }
                    if targetType == "series" && !isSeries { return false }
                    return !recentKeys.contains(item.uniqueKey) && !appState.isDisliked(item)
                }
            }
            if pool.isEmpty {
                recentKeys = []
                pool = (discovered.isEmpty ? appState.homeRows.flatMap(\.items) : discovered).filter { !appState.isDisliked($0) }
            }

            if !weights.isEmpty && Double.random(in: 0...1) < 0.75 {
                let topRanked = pool.sorted { appState.tasteScore(for: $0, weights: weights) > appState.tasteScore(for: $1, weights: weights) }
                rawChoice = Array(topRanked.prefix(max(1, min(6, topRanked.count)))).randomElement()
                fromTaste = (rawChoice != nil)
            } else {
                rawChoice = pool.randomElement()
            }
        }

        if let rawChoice {
            // Enrichir systématiquement en français (titre + synopsis + genres FR) avant affichage !
            let frenchChoice = await StremioClient.shared.enrichPreviewFrench(
                rawChoice,
                apiKey: appState.effectiveTmdbApiKey
            )
            guard gen == rollGeneration else { return }
            pickedItem = frenchChoice
            pickedIsPersonalized = fromTaste
            recentKeys.append(frenchChoice.uniqueKey)
            if recentKeys.count > 40 { recentKeys.removeFirst(recentKeys.count - 40) }
        }
    }
}
