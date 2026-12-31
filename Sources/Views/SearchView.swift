import SwiftUI

struct SearchView: View {
    @EnvironmentObject var appState: AppState
    @State private var searchError: String?

    private var isTV: Bool {
        #if os(tvOS)
        return true
        #else
        return false
        #endif
    }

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

    private var movieCount: Int {
        appState.searchResults.filter { isMovieItem($0) }.count
    }

    private var seriesCount: Int {
        appState.searchResults.filter { !isMovieItem($0) }.count
    }

    private var peopleCount: Int {
        appState.searchPeopleResults.count
    }

    private var filteredResults: [MetaPreview] {
        switch appState.searchFilter {
        case "movie": return appState.searchResults.filter { isMovieItem($0) }
        case "series": return appState.searchResults.filter { !isMovieItem($0) }
        case "people": return []
        default: return appState.searchResults
        }
    }

    private var visiblePeople: [CastMember] {
        switch appState.searchFilter {
        case "movie", "series": return []
        default: return appState.searchPeopleResults
        }
    }

    var body: some View {
        #if os(tvOS)
        searchContent
        #else
        NavigationStack {
            searchContent
                .navigationTitle("Rechercher")
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        TopBarProfileButton(compact: true)
                    }
                }
        }
        #endif
    }

    private var searchContent: some View {
        ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea()

            VStack(spacing: 12) {
                HStack(spacing: 10) {
                    TextField("Film, série, animé ou acteur / réalisateur / doubleur...", text: $appState.searchQuery)
                        #if os(iOS)
                        .textFieldStyle(.roundedBorder)
                        #endif
                        .submitLabel(.search)
                        .onSubmit {
                            Task { await runSearch() }
                        }

                    if !appState.searchQuery.isEmpty {
                        Button {
                            appState.searchQuery = ""
                            appState.searchResults = []
                            appState.searchPeopleResults = []
                            appState.searchFilter = "all"
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityLabel("Effacer la recherche")
                    }
                }
                .padding(.horizontal)
                .padding(.top, 10)
                #if os(tvOS)
                .focusSection()
                #endif

                // Historique de recherche toujours accessible
                if !appState.recentSearches.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Text("Historique :")
                                .font(.caption.bold())
                                .foregroundStyle(.secondary)
                            ForEach(appState.recentSearches, id: \.self) { term in
                                Button {
                                    appState.searchQuery = term
                                    Task { await runSearch() }
                                } label: {
                                    Label(term, systemImage: "clock.arrow.circlepath")
                                        .font(.caption.bold())
                                }
                                .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 14, verticalPadding: 8))
                            }
                            Button {
                                appState.clearRecentSearches()
                            } label: {
                                Label("Effacer", systemImage: "trash")
                                    .font(.caption.bold())
                            }
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: false, horizontalPadding: 12, verticalPadding: 8))
                        }
                        .padding(.horizontal)
                    }
                    #if os(tvOS)
                    .focusSection()
                    #endif
                }

                // Filtres Tout / Films / Séries / Personnalités dès que des résultats sont présents
                if !appState.searchResults.isEmpty || !appState.searchPeopleResults.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            Button("Tout (\(appState.searchResults.count + peopleCount))") { appState.searchFilter = "all" }
                                .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: appState.searchFilter == "all", horizontalPadding: 16, verticalPadding: 8))
                            Button("Films (\(movieCount))") { appState.searchFilter = "movie" }
                                .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: appState.searchFilter == "movie", horizontalPadding: 16, verticalPadding: 8))
                            Button("Séries (\(seriesCount))") { appState.searchFilter = "series" }
                                .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: appState.searchFilter == "series", horizontalPadding: 16, verticalPadding: 8))
                            Button("Personnalités (\(peopleCount))") { appState.searchFilter = "people" }
                                .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: appState.searchFilter == "people", horizontalPadding: 16, verticalPadding: 8))
                        }
                        .padding(.horizontal)
                    }
                    #if os(tvOS)
                    .focusSection()
                    #endif
                }

                if appState.isSearchingCatalog {
                    Spacer()
                    ProgressView("Recherche en cours...")
                        .tint(.red)
                        .foregroundStyle(.white)
                    Spacer()
                } else if let searchError {
                    Spacer()
                    Text(searchError)
                        .foregroundStyle(.secondary)
                    Spacer()
                } else if filteredResults.isEmpty && visiblePeople.isEmpty {
                    Spacer()
                    Text(appState.searchQuery.isEmpty
                         ? "Cliquez sur la barre ci-dessus, saisissez un titre ou une personnalité puis validez sur le clavier."
                         : "Aucun résultat trouvé pour ce filtre.")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    Spacer()
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 18) {
                                Color.clear.frame(height: 1).id("search_top")
                                // PRIORITÉ AU CONTENU (Films & Séries en premier !)
                                if !filteredResults.isEmpty {
                                    LazyVGrid(columns: columns, spacing: 20) {
                                        ForEach(filteredResults, id: \.uniqueKey) { item in
                                            NavigationLink(destination: DetailView(preview: item)) {
                                                PosterCardView(item: item)
                                            }
                                            #if os(tvOS)
                                            .buttonStyle(PirateFlixFocusCardButtonStyle(cornerRadius: 10))
                                            #else
                                            .buttonStyle(.plain)
                                            #endif
                                        }
                                    }
                                    .padding(.horizontal)
                                    #if os(tvOS)
                                    .focusSection()
                                    #endif
                                }

                                // PERSONNALITÉS EN DERNIER (ou seules si le filtre « Personnalités » est actif)
                                if !visiblePeople.isEmpty {
                                    VStack(alignment: .leading, spacing: 10) {
                                        Text("Personnalités (\(visiblePeople.count))")
                                            .font(.headline.bold())
                                            .foregroundStyle(.white)
                                            .padding(.horizontal)

                                        ScrollView(.horizontal, showsIndicators: false) {
                                            LazyHStack(alignment: .top, spacing: isTV ? 22 : 14) {
                                                ForEach(visiblePeople) { person in
                                                    NavigationLink(destination: PersonDetailView(person: person)) {
                                                        CastAvatarCardView(member: person, isTV: isTV)
                                                    }
                                                    #if os(tvOS)
                                                    .buttonStyle(PirateFlixFocusCardButtonStyle(cornerRadius: 16))
                                                    #else
                                                    .buttonStyle(.plain)
                                                    #endif
                                                }
                                            }
                                            .padding(.horizontal)
                                        }
                                        #if os(tvOS)
                                        .focusSection()
                                        #endif
                                    }
                                    .padding(.bottom, 32)
                                }
                            }
                            .padding(.top, 4)
                            .padding(.bottom, 24)
                        }
                        .onChange(of: appState.homeScrollToTopNonce) { _, _ in
                            withAnimation(.easeOut(duration: 0.25)) {
                                proxy.scrollTo("search_top", anchor: .top)
                            }
                        }
                    }
                }
            }
        }
    }

    private func runSearch() async {
        let q = appState.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let base = appState.activeBaseURL else { return }
        appState.isSearchingCatalog = true
        searchError = nil
        appState.addRecentSearch(q)
        defer { appState.isSearchingCatalog = false }

        async let peopleTask = StremioClient.shared.searchPeople(query: q, apiKey: appState.effectiveTmdbApiKey)

        var found: [MetaPreview] = []
        var seen = Set<String>()

        let lower = q.lowercased()
        if lower.hasPrefix("tt"), lower.dropFirst(2).allSatisfy(\.isNumber) {
            for type in ["movie", "series"] {
                if let meta = try? await StremioClient.shared.fetchMeta(base: base, type: type, id: lower) {
                    let preview = MetaPreview(
                        id: meta.id,
                        type: meta.type,
                        name: meta.name,
                        poster: meta.poster,
                        background: meta.background,
                        description: meta.description,
                        releaseInfo: meta.releaseInfo,
                        imdbRating: meta.imdbRating,
                        genres: meta.genres
                    )
                    if seen.insert(preview.uniqueKey).inserted {
                        found.append(preview)
                    }
                }
            }
        }

        let searchableCatalogs = (appState.manifest?.catalogs ?? [])
            .filter { $0.isSearchable && ($0.type == "movie" || $0.type == "series" || $0.type == "anime") }

        let batches: [[MetaPreview]] = await withTaskGroup(of: [MetaPreview].self) { group in
            for cat in searchableCatalogs {
                group.addTask {
                    (try? await StremioClient.shared.fetchCatalog(base: base, type: cat.type, catalogId: cat.id, search: q)) ?? []
                }
            }
            var all: [[MetaPreview]] = []
            for await batch in group { all.append(batch) }
            return all
        }

        for batch in batches {
            for m in batch {
                if seen.insert(m.uniqueKey).inserted {
                    found.append(m)
                }
            }
        }

        appState.searchResults = appState.activeProfileIsKidsMode
            ? found.filter { StremioClient.isAllowedInKidsMode($0) }
            : found
        appState.searchPeopleResults = await peopleTask
    }
}
