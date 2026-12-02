//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct CatalogBrowser: View {

    let catalog: Catalog
    let play: (PlaybackRequest) -> Void
    let openFile: () -> Void
    let disconnect: (Task<Void, Never>?) throws -> Void

    @State
    private var visibility = NavigationSplitViewVisibility.all
    @State
    private var selection: Destination? = .home
    @State
    private var path: [CatalogItem] = []
    @State
    private var search = ""
    @State
    private var sort = CatalogSort.title
    @State
    private var watched = WatchedFilter.all
    @AppStorage("catalogListView")
    private var listView = false
    @State
    private var page = CatalogPage()
    @State
    private var resumeItems: [CatalogItem] = []
    @State
    private var nextItems: [CatalogItem] = []
    @State
    private var loading = true
    @State
    private var loadingMore = false
    @State
    private var pagingTask: Task<Void, Never>?
    @State
    private var error: String?
    @State
    private var playbackError: String?
    @State
    private var favoriteError = false
    @State
    private var disconnectError = false
    @State
    private var pendingPlayback: Task<Void, Never>?
    @State
    private var resolvingItemID: String?
    @State
    private var connectionPresented = false
    @State
    private var reload = UUID()

    private var query: CatalogQuery {
        let term = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return CatalogQuery(
            destination: selection ?? .home,
            search: term,
            sort: sort,
            watched: selection == .home || !term.isEmpty ? .all : watched
        )
    }

    @ContentBuilder
    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            List(selection: $selection) {
                Section(MacText.tr("Catalogue")) {
                    ForEach([Destination.home, .movies, .series, .favorites], id: \.self) { destination in
                        Label(destination.title, systemImage: destination.icon)
                            .tag(destination)
                    }
                }

                if !catalog.libraries.isEmpty {
                    Section(MacText.tr("Bibliothèques")) {
                        ForEach(catalog.libraries) { library in
                            Label(library.name, systemImage: library.icon)
                                .tag(Destination.library(library))
                        }
                    }
                }
            }
            .listStyle(.sidebar)
            .navigationTitle("Swiftfin")
            .navigationSplitViewColumnWidth(min: 168, ideal: 198, max: 265)
        } detail: {
            NavigationStack(path: $path) {
                destinationContent
                    .navigationTitle(query.search.isEmpty ? query.destination.title : MacText.tr("Recherche"))
                    .navigationDestination(for: CatalogItem.self) { item in
                        CatalogDetail(item: item, catalog: catalog, play: requestPlayback)
                    }
            }
        }
        .searchable(text: $search, placement: .toolbar, prompt: MacText.tr("Rechercher dans le catalogue"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                accountMenu
            }

            if path.isEmpty, query.destination != .home, query.search.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Menu(MacText.tr("Présentation"), systemImage: "line.3.horizontal.decrease") {
                        Picker(MacText.tr("Affichage"), selection: $listView) {
                            Label(MacText.tr("Grille d’affiches"), systemImage: "square.grid.2x2").tag(false)
                            Label(MacText.tr("Liste"), systemImage: "list.bullet").tag(true)
                        }
                        Divider()
                        Picker(MacText.tr("Trier par"), selection: $sort) {
                            ForEach(CatalogSort.allCases, id: \.self) { value in
                                Text(MacText.tr(value.rawValue))
                            }
                        }
                        Picker(MacText.tr("État de lecture"), selection: $watched) {
                            ForEach(WatchedFilter.allCases, id: \.self) { value in
                                Text(MacText.tr(value.rawValue))
                            }
                        }
                    }
                    .help(MacText.tr("Affichage, tri et filtres"))
                    .accessibilityIdentifier("catalog-presentation")
                }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .sheet(isPresented: $connectionPresented) {
            ServerConnection(catalog: catalog)
        }
        .alert(MacText.tr("Lecture impossible"), isPresented: Binding(
            get: { playbackError != nil },
            set: {
                if !$0 {
                    playbackError = nil
                }
            }
        )) {
            Button(MacText.tr("OK"), role: .cancel) {}
        } message: {
            Text(playbackError ?? "")
        }
        .alert(MacText.tr("Le favori n’a pas pu être modifié"), isPresented: $favoriteError) {
            Button(MacText.tr("OK"), role: .cancel) {}
        }
        .alert(MacText.tr("Impossible d’effacer la session du Trousseau"), isPresented: $disconnectError) {
            Button(MacText.tr("OK"), role: .cancel) {}
        }
        .onChange(of: selection) {
            path.removeAll()
            search = ""
        }
        .onChange(of: query.search) {
            if !query.search.isEmpty {
                path.removeAll()
            }
        }
        .onChange(of: catalog.revision) {
            pendingPlayback?.cancel()
            resolvingItemID = nil
            selection = .home
            search = ""
            path.removeAll()
        }
        .task(id: LoadKey(
            query: query,
            revision: catalog.revision,
            reload: reload,
            playback: catalog.playbackRevision,
            favorites: query.destination == .favorites ? catalog.favoritesRevision : nil
        )) {
            await load(query)
        }
        .task { await catalog.restore() }
        .environment(catalog)
    }

    @ContentBuilder
    private var accountMenu: some View {
        Menu {
            if let name = catalog.accountName {
                Text(name)
                Button(MacText.tr("Se déconnecter"), systemImage: "rectangle.portrait.and.arrow.right", action: requestDisconnect)
            } else {
                Button(MacText.tr("Connecter un serveur Jellyfin…"), systemImage: "server.rack") {
                    connectionPresented = true
                }
                .disabled(catalog.restoration == .loading)
            }

            Divider()
            Button(MacText.tr("Ouvrir une vidéo…"), systemImage: "folder", action: openFile)
            SettingsLink {
                Label(MacText.tr("Réglages…"), systemImage: "gearshape")
            }
        } label: {
            Label(catalog.accountName ?? MacText.tr("Serveur et compte"), systemImage: "person.crop.circle")
        }
        .menuIndicator(.hidden)
        .accessibilityLabel(MacText.tr("Serveur et compte"))
        .help(MacText.tr("Serveur et compte"))
        .accessibilityIdentifier("account-menu")
    }

    @ContentBuilder
    private var destinationContent: some View {
        if catalog.restoration == .loading {
            ProgressView(MacText.tr("Rétablissement de la session…"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if catalog.restoration == .failed || catalog.restoration == .needsKeychainAuthorization {
            let needsAuthorization = catalog.restoration == .needsKeychainAuthorization
            ContentUnavailableView {
                Label(MacText.tr("Session indisponible"), systemImage: "person.crop.circle.badge.exclamationmark")
            } description: {
                Text(needsAuthorization
                    ? MacText.tr("Le Trousseau demande une autorisation pour restaurer cette session Jellyfin.")
                    : MacText.tr("Le serveur Jellyfin ou le Trousseau est indisponible."))
            } actions: {
                Button(needsAuthorization ? MacText.tr("Autoriser l’accès au trousseau") : MacText.tr("Réessayer")) {
                    Task { await catalog.restore(allowKeychainPrompt: needsAuthorization) }
                }
                Button(MacText.tr("Se reconnecter")) { connectionPresented = true }
                Button(MacText.tr("Utiliser la démo"), action: catalog.useDemo)
            }
        } else if loading {
            ProgressView(query.search.isEmpty ? MacText.tr("Chargement…") : MacText.tr("Recherche…"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error {
            ContentUnavailableView {
                Label(MacText.tr("Catalogue indisponible"), systemImage: "exclamationmark.triangle")
            } description: {
                Text(error)
            } actions: {
                Button(MacText.tr("Réessayer")) { reload = UUID() }
            }
        } else if query.search.isEmpty, query.destination == .home {
            home
        } else if page.items.isEmpty {
            ContentUnavailableView {
                Label(
                    query.search.isEmpty ? MacText.tr("Aucun titre") : MacText.tr("Aucun résultat"),
                    systemImage: query.search.isEmpty ? query.destination.icon : "magnifyingglass"
                )
            } description: {
                if query.destination == .favorites, query.search.isEmpty, query.watched == .all {
                    Text(MacText.tr("Ajoutez des titres depuis leur fiche ou le menu contextuel."))
                }
            } actions: {
                if query.watched != .all {
                    Button(MacText.tr("Afficher tous les titres")) { watched = .all }
                }
            }
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    if listView {
                        catalogList(page.items)
                    } else {
                        posterGrid(page.items)
                    }

                    if page.nextOffset != nil {
                        Button(loadingMore ? MacText.tr("Chargement…") : MacText.tr("Charger la suite"), action: loadMore)
                            .disabled(loadingMore)
                    }
                }
                .padding(26)
            }
        }
    }

    @ContentBuilder
    private var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 30) {
                if let featured = page.items.first(where: { $0.kind == .movie && $0.landscapeArtwork != nil }) ?? page.items.first {
                    CinematicHeader(item: featured, isDemo: catalog.isDemo) {
                        if featured.kind != .series {
                            playButton(for: featured)
                        }
                        NavigationLink(value: featured) {
                            Label(MacText.tr("Voir la fiche"), systemImage: "info.circle")
                        }
                        .buttonStyle(.glass)
                    }
                }

                playShelf(MacText.tr("Reprendre la lecture"), items: resumeItems, resume: true)
                playShelf(MacText.tr("À suivre"), items: nextItems, resume: true)

                if !page.items.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(MacText.tr("Ajouts récents"))
                            .font(.title2.weight(.semibold))
                            .accessibilityAddTraits(.isHeader)
                        posterGrid(Array(page.items.prefix(12)))
                    }
                }

                if page.items.isEmpty, resumeItems.isEmpty, nextItems.isEmpty {
                    ContentUnavailableView(MacText.tr("Votre catalogue est vide"), systemImage: "film")
                }
            }
            .padding(26)
        }
    }

    @ContentBuilder
    private func playShelf(_ title: String, items: [CatalogItem], resume: Bool) -> some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                Text(title)
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 16) {
                        ForEach(items) { item in
                            Button { requestPlayback(item, resume) } label: {
                                CatalogCard(item: item, resume: resume, favorite: catalog.isFavorite(item))
                                    .frame(width: 218)
                            }
                            .buttonStyle(CardButtonStyle())
                            .help(item.position > 0 ? MacText.format("Reprendre %@", item.name) : MacText.format("Lire %@", item.name))
                            .contextMenu { itemMenu(item, showDetails: true) }
                        }
                    }
                    .padding(3)
                }
            }
        }
    }

    @ContentBuilder
    private func posterGrid(_ items: [CatalogItem]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 136, maximum: 219), spacing: 16, alignment: .top)], spacing: 22) {
            ForEach(items) { item in
                NavigationLink(value: item) {
                    CatalogCard(item: item, resume: false, portrait: true, favorite: catalog.isFavorite(item))
                }
                .buttonStyle(CardButtonStyle())
                .contextMenu { itemMenu(item) }
            }
        }
    }

    @ContentBuilder
    private func catalogList(_ items: [CatalogItem]) -> some View {
        LazyVStack(spacing: 5) {
            ForEach(items) { item in
                NavigationLink(value: item) {
                    HStack(spacing: 12) {
                        CatalogArtwork(item: item)
                            .frame(width: 98, height: 55)
                            .clipShape(.rect(cornerRadius: 7))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.name).font(.headline)
                            Text(item.metadata).font(.callout).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if catalog.isFavorite(item) {
                            Image(systemName: "heart.fill").accessibilityLabel(MacText.tr("Favori"))
                        }
                        if item.isPlayed {
                            Image(systemName: "checkmark.circle.fill").accessibilityLabel(MacText.tr("Vu"))
                        }
                        Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                    }
                    .padding(.trailing, 10)
                }
                .buttonStyle(CardButtonStyle())
                .contextMenu { itemMenu(item) }
            }
        }
    }

    @ContentBuilder
    private func itemMenu(_ item: CatalogItem, showDetails: Bool = false) -> some View {
        if showDetails {
            Button(MacText.tr("Voir la fiche"), systemImage: "info.circle") { path.append(item) }
        }
        if item.kind != .series {
            Button(item.position > 0 ? MacText.tr("Reprendre") : MacText.tr("Lire"), systemImage: "play") {
                requestPlayback(item, item.position > 0)
            }
            if item.position > 0 {
                Button(MacText.tr("Lire depuis le début"), systemImage: "arrow.counterclockwise") { requestPlayback(item, false) }
            }
        }
        Button(
            catalog.isFavorite(item) ? MacText.tr("Retirer des favoris") : MacText.tr("Ajouter aux favoris"),
            systemImage: catalog.isFavorite(item) ? "heart.slash" : "heart"
        ) {
            Task {
                do { try await catalog.toggleFavorite(item) } catch { favoriteError = true }
            }
        }
        .disabled(catalog.isUpdatingFavorite(item))
    }

    @ContentBuilder
    private func playButton(for item: CatalogItem) -> some View {
        Button { requestPlayback(item, item.position > 0) } label: {
            if resolvingItemID == item.id {
                ProgressView().controlSize(.small)
            } else {
                Label(
                    catalog.isDemo ? MacText.tr("Lire l’extrait") : (item.position > 0 ? MacText.tr("Reprendre") : MacText.tr("Lire")),
                    systemImage: "play.fill"
                )
            }
        }
        .buttonStyle(.glassProminent)
        .disabled(resolvingItemID == item.id)
        .accessibilityIdentifier("play-featured")
    }

    private func load(_ query: CatalogQuery) async {
        pagingTask?.cancel()
        loadingMore = false
        loading = true
        error = nil

        do {
            if !query.search.isEmpty {
                try await Task.sleep(for: .milliseconds(260))
            }
            let home = query.destination == .home && query.search.isEmpty
            async let fetchedPage = catalog.page(for: query)
            async let resumed = await home ? (try? catalog.resumeItems()) ?? [] : []
            async let next = await home ? (try? catalog.nextUp()) ?? [] : []
            let (fetched, inProgress, upcoming) = try await (fetchedPage, resumed, next)
            try Task.checkCancellation()
            page = fetched
            resumeItems = inProgress
            let inProgressIDs = Set(inProgress.map(\.id))
            nextItems = upcoming.filter { !inProgressIDs.contains($0.id) }
            loading = false
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }

            self.error = error.localizedDescription
            loading = false
        }
    }

    private func loadMore() {
        guard let offset = page.nextOffset else { return }

        let query = query
        loadingMore = true
        pagingTask = Task {
            do {
                let more = try await catalog.page(for: query, offset: offset)
                try Task.checkCancellation()
                let existing = Set(page.items.map(\.id))
                page.items += more.items.filter { !existing.contains($0.id) }
                page.nextOffset = more.nextOffset
                loadingMore = false
            } catch {
                guard !Task.isCancelled else { return }

                self.error = error.localizedDescription
                loadingMore = false
            }
        }
    }

    private func requestPlayback(_ item: CatalogItem, _ resume: Bool) {
        pendingPlayback?.cancel()
        resolvingItemID = item.id
        pendingPlayback = Task {
            do {
                let request = try await catalog.playback(for: item, resume: resume)
                guard !Task.isCancelled else {
                    await request.discard()
                    return
                }

                play(request)
            } catch {
                guard !Task.isCancelled else { return }

                playbackError = error is CatalogError ? error.localizedDescription : MacText.tr("Le flux vidéo n’a pas pu être préparé.")
            }
            resolvingItemID = nil
        }
    }

    private func requestDisconnect() {
        let pending = pendingPlayback
        pending?.cancel()
        pendingPlayback = nil
        resolvingItemID = nil
        do { try disconnect(pending) } catch { disconnectError = true }
    }

    private struct LoadKey: Hashable {

        let query: CatalogQuery
        let revision: UUID
        let reload: UUID
        let playback: UUID
        let favorites: UUID?
    }
}

private struct ServerConnection: View {

    let catalog: Catalog
    @Environment(\.dismiss)
    private var dismiss
    @State
    private var address = ""
    @State
    private var username = ""
    @State
    private var password = ""
    @State
    private var connecting = false
    @State
    private var error: String?
    @State
    private var connectionTask: Task<Void, Never>?

    @ContentBuilder
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Label(MacText.tr("Connecter Jellyfin"), systemImage: "server.rack")
                .font(.title2.weight(.semibold))
            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text(MacText.tr("Serveur"))
                    TextField("https://jellyfin.example.com", text: $address)
                        .accessibilityLabel(MacText.tr("Adresse du serveur"))
                        .autocorrectionDisabled()
                }
                GridRow {
                    Text(MacText.tr("Compte"))
                    TextField(MacText.tr("Nom d’utilisateur"), text: $username)
                        .accessibilityLabel(MacText.tr("Nom d’utilisateur"))
                        .autocorrectionDisabled()
                }
                GridRow {
                    Text(MacText.tr("Mot de passe"))
                    SecureField(MacText.tr("Mot de passe"), text: $password)
                        .accessibilityLabel(MacText.tr("Mot de passe"))
                }
            }
            .disabled(connecting)

            if let error {
                Text(error).foregroundStyle(.red)
            }

            HStack {
                if connecting {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                Button(MacText.tr("Annuler"), role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button(MacText.tr("Se connecter"), action: connect)
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(connecting || address.isEmpty || username.isEmpty)
            }
        }
        .padding(24)
        .frame(width: 460)
        .onDisappear {
            connectionTask?.cancel()
            password = ""
        }
    }

    private func connect() {
        connecting = true
        error = nil
        connectionTask = Task {
            do {
                try await catalog.connect(address: address, username: username, password: password)
                dismiss()
            } catch {
                guard !Task.isCancelled else { return }

                connecting = false
                self.error = error is CatalogError ? error.localizedDescription : MacText
                    .tr("Connexion impossible. Vérifiez l’adresse, vos identifiants et l’accès au serveur.")
            }
        }
    }
}
