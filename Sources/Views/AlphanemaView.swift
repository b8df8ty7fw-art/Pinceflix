import SwiftUI

/// Cache partagé en mémoire pour l'index A–Z Alphanéma (classé par notoriété décroissante, du plus connu au plus méconnu).
final class AlphanemaIndexStore {
    static let shared = AlphanemaIndexStore()
    private let lock = NSLock()
    private var cached: [AlphanemaDirectorEntry]?

    func loadAll() async -> [AlphanemaDirectorEntry] {
        lock.lock()
        if let hit = cached {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let loaded: [AlphanemaDirectorEntry] = await Task.detached(priority: .userInitiated) {
            guard let url = Bundle.main.url(forResource: "alphanema-directors", withExtension: "json"),
                  let data = try? Data(contentsOf: url),
                  let parsed = try? JSONSerialization.jsonObject(with: data) else {
                return []
            }
            let raw: [[String: Any]]
            if let dict = parsed as? [String: Any], let arr = dict["directors"] as? [[String: Any]] {
                raw = arr
            } else if let arr = parsed as? [[String: Any]] {
                raw = arr
            } else {
                return []
            }
            var list: [AlphanemaDirectorEntry] = []
            list.reserveCapacity(raw.count)
            for item in raw {
                guard let name = (item["n"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !name.isEmpty else { continue }
                let tmdbId = (item["t"] as? Int).flatMap { $0 > 0 ? $0 : nil }
                let qid = (item["q"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let score = item["s"] as? Int ?? 0
                list.append(AlphanemaDirectorEntry(
                    name: name,
                    tmdbId: tmdbId,
                    wikidataId: qid?.isEmpty == true ? nil : qid,
                    score: score
                ))
            }
            // Garantie d'ordre par notoriété décroissante (du plus connu au plus méconnu)
            list.sort { a, b in
                if a.score != b.score { return a.score > b.score }
                return a.name.localizedCaseInsensitiveCompare(b.name) == .orderedAscending
            }
            return list
        }.value

        lock.lock()
        cached = loaded
        lock.unlock()
        return loaded
    }
}

/// Section « Alphanéma » : répertoire cinéphile A–Z des réalisateurs classés du plus connu au plus méconnu (navigation télécommande fluide).
struct AlphanemaView: View {
    @EnvironmentObject var appState: AppState
    @State private var allDirectors: [AlphanemaDirectorEntry] = []
    @State private var isLoadingIndex: Bool = true
    @State private var selectedLetter: String = "A"
    @State private var searchQuery: String = ""
    @State private var remoteResults: [AlphanemaDirectorEntry] = []
    @State private var isSearchingRemote: Bool = false
    @State private var visibleLimit: Int = 260
    @State private var lastSelectedDirectorId: String? = nil
    @State private var scrollToTopNonce: Int = 0
    #if os(tvOS)
    @FocusState private var focusedLetter: String?
    @FocusState private var focusedDirectorId: String?
    #endif

    private let letters: [String] = ["ALL"] + (65...90).map { String(UnicodeScalar($0)!) }

    private var isTV: Bool {
        #if os(tvOS)
        return true
        #else
        return false
        #endif
    }

    private func fold(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "fr_FR"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var filteredDirectors: [AlphanemaDirectorEntry] {
        let q = fold(searchQuery)
        var base: [AlphanemaDirectorEntry]
        if !q.isEmpty {
            // Préserve l'ordre de notoriété (du plus connu au plus méconnu)
            base = allDirectors.filter { fold($0.name).contains(q) }
            if !remoteResults.isEmpty {
                var seen = Set(base.map { fold($0.name) })
                for r in remoteResults {
                    if seen.insert(fold(r.name)).inserted {
                        base.append(r)
                    }
                }
            }
        } else if selectedLetter == "ALL" {
            base = allDirectors
        } else {
            base = allDirectors.filter { $0.letter == selectedLetter }
        }
        return base
    }

    var body: some View {
        #if os(tvOS)
        alphanemaBody
        #else
        NavigationStack {
            alphanemaBody
        }
        #endif
    }

    private var alphanemaBody: some View {
        let hPad: CGFloat = isTV ? 42 : 16
        let list = filteredDirectors
        let displayed = Array(list.prefix(visibleLimit))

        return ZStack {
            Color(red: 0.05, green: 0.05, blue: 0.07).ignoresSafeArea()

            VStack(alignment: .leading, spacing: 12) {
                #if os(iOS)
                HStack {
                    PirateFlixBrandView(height: 26)
                    Spacer()
                    TopBarProfileButton()
                }
                .padding(.horizontal, hPad)
                .padding(.top, 8)
                #endif

                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("Alphanéma")
                        .font(isTV ? .largeTitle.weight(.black) : .title2.weight(.black))
                        .foregroundStyle(.white)
                    Spacer()
                    if !isLoadingIndex {
                        Text("\(list.count) réalisateur\(list.count > 1 ? "s" : "") • Du plus connu au plus méconnu")
                            .font(.caption.bold())
                            .foregroundStyle(AppBrandTheme.accent)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, hPad)
                .padding(.top, isTV ? 14 : 2)

                // Champ de recherche rapide (filtre local instantané + recherche mondiale TMDB/Wikidata)
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Rechercher un réalisateur (connu, culte, niche…)", text: $searchQuery)
                        .foregroundStyle(.white)
                        .autocorrectionDisabled()
                    if isSearchingRemote {
                        ProgressView().scaleEffect(0.75).tint(AppBrandTheme.accent)
                    } else if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                            remoteResults = []
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, isTV ? 12 : 9)
                .background(Color.white.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
                .padding(.horizontal, hPad)

                // Barre alphabétique A–Z : sur Apple TV, se poser sur une lettre la sélectionne intuitivement
                // ET appuyer sur Flèche Bas descend directement dans la liste des réalisateurs (sans besoin de cliquer OK !)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: isTV ? 8 : 6) {
                        ForEach(letters, id: \.self) { ltr in
                            let isSel = (searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && selectedLetter == ltr)
                            Button(ltr == "ALL" ? "Tous" : ltr) {
                                appState.recordUserActivity()
                                searchQuery = ""
                                remoteResults = []
                                selectedLetter = ltr
                                visibleLimit = 260
                                scrollToTopNonce &+= 1
                                #if os(tvOS)
                                let nextList = (ltr == "ALL") ? allDirectors : allDirectors.filter { $0.letter == ltr }
                                if let firstId = nextList.first?.id {
                                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
                                        focusedDirectorId = firstId
                                    }
                                }
                                #endif
                            }
                            #if os(tvOS)
                            .focused($focusedLetter, equals: ltr)
                            #endif
                            .buttonStyle(PirateFlixFocusPillButtonStyle(isSelected: isSel, horizontalPadding: isTV ? 14 : 11, verticalPadding: isTV ? 8 : 6))
                        }
                    }
                    .padding(.horizontal, hPad)
                    .padding(.vertical, 4)
                }
                #if os(tvOS)
                .focusSection()
                .onChange(of: focusedLetter) { _, newLtr in
                    guard let newLtr, searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
                    if selectedLetter != newLtr {
                        selectedLetter = newLtr
                        visibleLimit = 260
                        scrollToTopNonce &+= 1
                    }
                }
                .onMoveCommand { dir in
                    if dir == .down {
                        if let ltr = focusedLetter, searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, selectedLetter != ltr {
                            selectedLetter = ltr
                            visibleLimit = 260
                        }
                        if let firstId = displayed.first?.id {
                            focusedDirectorId = firstId
                        }
                    }
                }
                #endif

                if isLoadingIndex {
                    Spacer()
                    HStack(spacing: 12) {
                        ProgressView().tint(AppBrandTheme.accent)
                        Text("Chargement du répertoire Alphanéma...")
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                    Spacer()
                } else if displayed.isEmpty {
                    Spacer()
                    Text(isSearchingRemote ? "Recherche mondiale en cours..." : "Aucun réalisateur trouvé.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                    Spacer()
                } else {
                    ScrollViewReader { listProxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: isTV ? 6 : 2) {
                                ForEach(Array(displayed.enumerated()), id: \.element.id) { idx, entry in
                                    let member = CastMember(
                                        id: "alpha_\(entry.id)",
                                        name: entry.name,
                                        roleFr: "Réalisateur",
                                        character: nil,
                                        photoUrl: nil,
                                        tmdbPersonId: entry.tmdbId,
                                        wikidataId: entry.wikidataId,
                                        isDirectorMode: true
                                    )
                                    NavigationLink(destination: PersonDetailView(person: member)) {
                                        HStack {
                                            Text(entry.name)
                                                .font(isTV ? .headline.weight(.semibold) : .body.weight(.medium))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Spacer()
                                            Image(systemName: "chevron.right")
                                                .font(.caption.bold())
                                                .foregroundStyle(.white.opacity(0.35))
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.horizontal, isTV ? 18 : 14)
                                        .padding(.vertical, isTV ? 13 : 12)
                                        .background(Color.white.opacity(0.035))
                                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    }
                                    .id(entry.id)
                                    #if os(tvOS)
                                    .focused($focusedDirectorId, equals: entry.id)
                                    .buttonStyle(PirateFlixFocusCardButtonStyle(cornerRadius: 10))
                                    .onMoveCommand { dir in
                                        if dir == .up && idx == 0 {
                                            focusedLetter = selectedLetter
                                        } else if dir == .down && idx + 1 < displayed.count {
                                            let nextId = displayed[idx + 1].id
                                            if idx >= displayed.count - 20 && visibleLimit < list.count {
                                                visibleLimit += 260
                                            }
                                            focusedDirectorId = nextId
                                            withAnimation(.easeOut(duration: 0.14)) {
                                                listProxy.scrollTo(nextId, anchor: .center)
                                            }
                                        } else if dir == .up && idx > 0 {
                                            let prevId = displayed[idx - 1].id
                                            focusedDirectorId = prevId
                                            withAnimation(.easeOut(duration: 0.14)) {
                                                listProxy.scrollTo(prevId, anchor: .center)
                                            }
                                        }
                                    }
                                    #else
                                    .buttonStyle(.plain)
                                    #endif
                                    .simultaneousGesture(TapGesture().onEnded {
                                        lastSelectedDirectorId = entry.id
                                    })
                                    .onAppear {
                                        if idx >= displayed.count - 20 && visibleLimit < list.count {
                                            visibleLimit += 260
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.horizontal, hPad)
                            .padding(.bottom, 36)
                        }
                        #if os(tvOS)
                        .focusSection()
                        #endif
                        .onChange(of: scrollToTopNonce) { _, _ in
                            if let firstId = displayed.first?.id {
                                listProxy.scrollTo(firstId, anchor: .top)
                            }
                        }
                        .onAppear {
                            if let targetId = lastSelectedDirectorId {
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                                    listProxy.scrollTo(targetId, anchor: .center)
                                    #if os(tvOS)
                                    focusedDirectorId = targetId
                                    #endif
                                }
                            }
                        }
                    }
                }
            }
        }
        .task {
            if allDirectors.isEmpty {
                isLoadingIndex = true
                allDirectors = await AlphanemaIndexStore.shared.loadAll()
                isLoadingIndex = false
            }
        }
        .task(id: searchQuery) {
            let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 2 else {
                remoteResults = []
                isSearchingRemote = false
                return
            }
            visibleLimit = 260
            try? await Task.sleep(nanoseconds: 380_000_000)
            guard !Task.isCancelled else { return }
            isSearchingRemote = true
            let res = await StremioClient.shared.searchRemoteDirectors(query: trimmed, apiKey: appState.effectiveTmdbApiKey)
            guard !Task.isCancelled else { return }
            remoteResults = res
            isSearchingRemote = false
        }
    }
}
