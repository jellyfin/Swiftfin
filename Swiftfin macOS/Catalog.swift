//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import AppKit
import Foundation
import Get
import JellyfinAPI
import Observation

enum CatalogKind: String, Hashable {

    case movie = "Film"
    case series = "Série"
    case episode = "Épisode"

    var icon: String {
        switch self {
        case .movie: "film"
        case .series: "tv"
        case .episode: "play.rectangle"
        }
    }
}

struct CatalogItem: Identifiable, Hashable {

    let id: String
    let name: String
    let kind: CatalogKind
    var description = ""
    var genre = ""
    var year: Int?
    var suffix: String?
    var season: Int?
    var runtime: Double?
    var position: Double = 0
    var isFavorite = false
    var isPlayed = false
    var landscapeArtwork: CatalogArtworkReference?
    var posterArtwork: CatalogArtworkReference?
    var seriesName: String?
    var certification: String?
    var rating: Float?
    var playbackSourceID: String?
    var demoArtwork: String?

    var metadata: String {
        [
            MacText.tr(kind.rawValue),
            suffix,
            year.map(String.init),
            certification,
            genre.isEmpty ? nil : genre,
            runtime.flatMap { duration in
                guard duration > 0 else { return nil }

                return duration < 60 ? "\(Int(duration)) s" : "\(Int(duration / 60)) min"
            },
        ]
            .compactMap(\.self)
            .joined(separator: "  ·  ")
    }

    var progress: Double? {
        guard let runtime, runtime > 0, position > 0 else { return nil }

        return min(position / runtime, 1)
    }
}

struct CatalogLibrary: Identifiable, Hashable {

    let id: String
    let name: String
    let icon: String
}

enum Destination: Hashable {

    case home
    case movies
    case series
    case favorites
    case library(CatalogLibrary)

    var title: String {
        switch self {
        case .home: MacText.tr("Accueil")
        case .movies: MacText.tr("Films")
        case .series: MacText.tr("Séries")
        case .favorites: MacText.tr("Favoris")
        case let .library(library): library.name
        }
    }

    var icon: String {
        switch self {
        case .home: "house"
        case .movies: "film"
        case .series: "tv"
        case .favorites: "heart"
        case let .library(library): library.icon
        }
    }
}

struct CatalogPage {

    var items: [CatalogItem] = []
    var nextOffset: Int?
}

struct CatalogQuery: Hashable {

    var destination: Destination = .home
    var search = ""
    var sort = CatalogSort.title
    var watched = WatchedFilter.all
}

enum CatalogSort: String, CaseIterable {

    case title = "Titre"
    case recent = "Ajout récent"
    case year = "Année"
    case rating = "Note"
}

enum WatchedFilter: String, CaseIterable {

    case all = "Tous"
    case unwatched = "Non vus"
    case watched = "Vus"

    var isPlayed: Bool? {
        switch self {
        case .all: nil
        case .unwatched: false
        case .watched: true
        }
    }
}

struct CatalogDetails {

    var item: CatalogItem
    var tagline: String?
    var studios: [String] = []
    var people: [CatalogPerson] = []
    var chapters: [PlaybackChapter] = []
    var versions: [CatalogMediaVersion] = []
}

struct CatalogMediaVersion: Identifiable {

    let id: String
    let sourceID: String?
    let name: String
    let container: String?
    let tracks: [CatalogMediaTrack]
}

enum CatalogTrackKind: String, CaseIterable {

    case video = "Vidéo"
    case audio = "Audio"
    case subtitle = "Sous-titres"
}

struct CatalogMediaTrack: Identifiable {

    let id: Int
    let kind: CatalogTrackKind
    let title: String
    let specifications: String
}

struct CatalogArtworkReference: Hashable {

    let itemID: String
    let type: ImageType
    let tag: String
    let width: Int

    var cacheKey: NSString {
        "\(itemID)/\(type.rawValue)/\(width)/\(tag)" as NSString
    }
}

struct CatalogPerson: Identifiable {

    let id: String
    let name: String
    let role: String?
    let artwork: CatalogArtworkReference?
}

struct CatalogSeason: Identifiable {

    let id: String
    let name: String
}

struct PlaybackChapter: Identifiable {

    let id: Int
    let title: String
    let position: Double
}

struct ServerTrack: Identifiable {

    let id: Int
    let title: String
    let language: String?
    let deliveryMethod: SubtitleDeliveryMethod?
}

struct ServerTrackSelection: Equatable {

    var audio: Int?
    var subtitle: Int?
}

struct ServerTracks {

    let audio: [ServerTrack]
    let subtitles: [ServerTrack]
    let selection: ServerTrackSelection
    let resolve: @MainActor (ServerTrackSelection, Double) async throws -> PlaybackRequest
}

struct PlaybackRequest: Identifiable {

    let id = UUID()
    let title: String
    let url: URL
    var startAt: Double = 0
    var chapters: [PlaybackChapter] = []
    var serverTracks: ServerTracks?
    var reportingSession: JellyfinPlaybackSession?
}

@MainActor
@Observable
final class Catalog {

    enum Restoration {

        case loading
        case ready
        case needsKeychainAuthorization
        case failed
    }

    static let signOutCleanupTimeout = Duration.seconds(6)

    var libraries: [CatalogLibrary] = []
    var revision = UUID()
    var favoritesRevision = UUID()
    var playbackRevision = UUID()
    private(set) var restoration = Restoration.loading
    private var favorites: [String: Bool] = [:]
    @ObservationIgnored
    private var favoriteLoadOrder = 0
    @ObservationIgnored
    private var favoriteUpdates: [String: Int] = [:]
    private var updatingFavorites: Set<String> = []
    private var connection: JellyfinConnection?
    private let sessionStore: CatalogSessionStore
    @ObservationIgnored
    private var signOutTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored
    private let artworkCache: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 120
        cache.totalCostLimit = 64 * 1024 * 1024
        return cache
    }()

    var isDemo: Bool {
        connection == nil
    }

    var accountName: String? {
        connection?.username
    }

    var pendingSignOuts: [Task<Void, Never>] {
        Array(signOutTasks.values)
    }

    init(sessionStore: CatalogSessionStore = .init()) {
        self.sessionStore = sessionStore
    }

    func restore(allowKeychainPrompt: Bool = false) async {
        guard connection == nil else { return }

        restoration = .loading
        do {
            if let saved = try sessionStore.load(allowInteraction: allowKeychainPrompt) {
                let session = JellyfinConnection.restore(saved)
                let libraries = try await session.libraries()
                try Task.checkCancellation()
                apply(session, libraries: libraries)
            }
            restoration = .ready
        } catch CatalogSessionStore.StoreError.authorizationRequired {
            restoration = .needsKeychainAuthorization
        } catch {
            restoration = Task.isCancelled ? .ready : .failed
        }
    }

    func useDemo() {
        restoration = .ready
    }

    func connect(address: String, username: String, password: String) async throws {
        let session = try await JellyfinConnection.connect(address: address, username: username, password: password)
        do {
            let libraries = try await session.libraries()
            try Task.checkCancellation()
            try sessionStore.save(session.savedSession())
            restoration = .ready
            apply(session, libraries: libraries)
        } catch {
            Task { try? await session.client.signOut() }
            throw error
        }
    }

    func disconnect(after playbackReports: Task<Void, Never>?, pendingPlayback: Task<Void, Never>?) throws {
        try sessionStore.remove()
        let previous = connection
        restoration = .ready
        apply(nil, libraries: [])
        guard let previous else { return }

        let id = UUID()
        signOutTasks[id] = Task { [weak self] in
            let cleanup = Task {
                await playbackReports?.value
                await pendingPlayback?.value
            }
            await PlaybackReporting.wait(for: cleanup, timeout: Self.signOutCleanupTimeout)
            try? await previous.client.signOut()
            self?.signOutTasks[id] = nil
        }
    }

    private func apply(_ session: JellyfinConnection?, libraries: [CatalogLibrary]) {
        connection = session
        artworkCache.removeAllObjects()
        favorites = [:]
        favoriteUpdates = [:]
        self.libraries = libraries
        revision = UUID()
    }

    func image(for artwork: CatalogArtworkReference) async throws -> NSImage {
        if let cached = artworkCache.object(forKey: artwork.cacheKey) {
            return cached
        }
        guard let connection else { throw CancellationError() }

        let session = revision
        let data = try await connection.imageData(for: artwork)
        try Task.checkCancellation()
        guard session == revision else { throw CancellationError() }
        guard let image = NSImage(data: data) else { throw CocoaError(.fileReadCorruptFile) }

        let pixels = image.representations.first
        let cost = (pixels?.pixelsWide ?? artwork.width) * (pixels?.pixelsHigh ?? artwork.width) * 4
        artworkCache.setObject(image, forKey: artwork.cacheKey, cost: cost)
        return image
    }

    static func retryArtwork(after error: Error) -> Bool {
        switch error {
        case let APIError.unacceptableStatusCode(status): status == 429 || (500 ... 599).contains(status)
        case let error as URLError:
            [.timedOut, .cannotFindHost, .cannotConnectToHost, .networkConnectionLost, .notConnectedToInternet].contains(error.code)
        default: false
        }
    }

    func page(for query: CatalogQuery, offset: Int = 0) async throws -> CatalogPage {
        if let connection {
            return try await refreshingFavorites(items: \.items) {
                try await connection.page(for: query, offset: offset)
            }
        }

        let allItems = DemoCatalog.items
        let items: [CatalogItem] = if !query.search.isEmpty {
            (allItems + DemoCatalog.episodes).filter { $0.name.localizedStandardContains(query.search) }
        } else {
            switch query.destination {
            case .home, .library: allItems
            case .movies: allItems.filter { $0.kind == .movie }
            case .series: allItems.filter { $0.kind == .series }
            case .favorites: (allItems + DemoCatalog.episodes).filter { isFavorite($0) }
            }
        }

        let filtered = items.filter { query.watched.isPlayed == nil || query.watched.isPlayed == $0.isPlayed }
        if query.destination == .home || query.sort == .recent {
            return CatalogPage(items: filtered)
        }
        let sorted = filtered.sorted {
            switch query.sort {
            case .year: ($0.year ?? 0) > ($1.year ?? 0)
            case .rating: ($0.rating ?? 0) > ($1.rating ?? 0)
            case .title, .recent: $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
        }
        return CatalogPage(items: sorted)
    }

    func resumeItems() async throws -> [CatalogItem] {
        if let connection {
            return try await refreshingFavorites(items: { $0 }) { try await connection.resumeItems() }
        }
        return Array(DemoCatalog.episodes.prefix(1)) + DemoCatalog.items.filter { $0.progress != nil }
    }

    func nextUp() async throws -> [CatalogItem] {
        if let connection {
            return try await refreshingFavorites(items: { $0 }) { try await connection.nextUp() }
        }
        return Array(DemoCatalog.episodes.suffix(1))
    }

    func details(for item: CatalogItem) async throws -> CatalogDetails {
        if let connection {
            return try await refreshingFavorites(items: { [$0.item] }) { try await connection.details(for: item) }
        }
        return CatalogDetails(item: item)
    }

    func seasons(for series: CatalogItem) async throws -> [CatalogSeason] {
        if let connection {
            return try await connection.seasons(for: series)
        }
        return [CatalogSeason(id: "1", name: MacText.tr("Saison 1"))]
    }

    func episodes(for series: CatalogItem, seasonID: String?) async throws -> [CatalogItem] {
        if let connection {
            return try await refreshingFavorites(items: { $0 }) { try await connection.episodes(for: series, seasonID: seasonID) }
        }
        return DemoCatalog.episodes
    }

    func isFavorite(_ item: CatalogItem) -> Bool {
        favorites[item.id] ?? item.isFavorite
    }

    private func refreshingFavorites<Response>(
        items: (Response) -> [CatalogItem],
        load: () async throws -> Response
    ) async rethrows -> Response {
        let revision = revision
        favoriteLoadOrder += 1
        let loadOrder = favoriteLoadOrder
        let response = try await load()
        if !Task.isCancelled, self.revision == revision {
            for item in items(response) {
                guard let lastUpdate = favoriteUpdates[item.id], loadOrder > lastUpdate else { continue }

                favoriteUpdates[item.id] = loadOrder
                if favorites[item.id] != item.isFavorite {
                    favorites[item.id] = item.isFavorite
                }
            }
        }
        return response
    }

    func isUpdatingFavorite(_ item: CatalogItem) -> Bool {
        updatingFavorites.contains(item.id)
    }

    func toggleFavorite(_ item: CatalogItem) async throws {
        guard updatingFavorites.insert(item.id).inserted else { return }

        defer { updatingFavorites.remove(item.id) }
        let revision = revision
        let newValue = !isFavorite(item)
        if let connection {
            try await connection.setFavorite(newValue, itemID: item.id)
        }
        guard self.revision == revision else { return }

        favorites[item.id] = newValue
        favoriteUpdates[item.id] = favoriteLoadOrder
        favoritesRevision = UUID()
    }

    func playback(for item: CatalogItem, resume: Bool) async throws -> PlaybackRequest {
        if let connection {
            return try await connection.playback(for: item, resume: resume)
        }
        guard let name = item.demoArtwork,
              let url = Bundle.main.url(forResource: name, withExtension: "mp4", subdirectory: "Artwork")
        else { throw CatalogError.missingClip }

        let startAt = resume ? (item.progress ?? 0) * DemoCatalog.clipDuration : 0
        return PlaybackRequest(title: item.name, url: url, startAt: startAt)
    }
}

enum CatalogError: LocalizedError {

    case invalidAddress
    case loginRejected
    case noPlayableStream
    case missingClip

    var errorDescription: String? {
        switch self {
        case .invalidAddress: MacText.tr("Saisissez une adresse complète, par exemple https://jellyfin.example.com.")
        case .loginRejected: MacText.tr("Jellyfin n’a pas ouvert de session pour ce compte.")
        case .noPlayableStream: MacText.tr("Jellyfin ne propose aucun flux compatible avec ce lecteur.")
        case .missingClip: MacText.tr("Le fichier vidéo de démonstration est introuvable.")
        }
    }
}

enum DemoCatalog {

    static let clipDuration = 24.0

    static let items: [CatalogItem] = [
        .init(
            id: "orbital",
            name: "Orbital",
            kind: .movie,
            description: MacText
                .tr(
                    "Seule en orbite autour d’une géante gazeuse, une ingénieure intercepte un signal que personne n’était censé entendre."
                ),
            genre: MacText.tr("Science-fiction"),
            year: 2026,
            runtime: 6420,
            isFavorite: true,
            demoArtwork: "orbital"
        ),
        .init(
            id: "latitude",
            name: "Latitude Nord",
            kind: .series,
            description: MacText
                .tr("Une enquêtrice revient dans l’archipel de son enfance, où la disparition d’un pêcheur divise une communauté isolée."),
            genre: MacText.tr("Polar"),
            year: 2025,
            isFavorite: true,
            demoArtwork: "latitude"
        ),
        .init(
            id: "dunes",
            name: "Les Dunes rouges",
            kind: .movie,
            description: MacText.tr("Deux cartographes traversent un désert dont les chemins changent au gré du vent."),
            genre: MacText.tr("Aventure"),
            year: 2024,
            runtime: 5520,
            position: 1800,
            demoArtwork: "dunes"
        ),
    ]

    static let episodes: [CatalogItem] = [
        .init(
            id: "latitude-1",
            name: "Les feux du rivage",
            kind: .episode,
            description: MacText.tr("Un bateau rentre au port sans son capitaine."),
            suffix: "S1 E1",
            season: 1,
            runtime: 2700,
            position: 1370,
            demoArtwork: "latitude"
        ),
        .init(
            id: "latitude-2",
            name: "La renverse",
            kind: .episode,
            description: MacText.tr("À marée basse, une découverte bouleverse le récit des habitants."),
            suffix: "S1 E2",
            season: 1,
            runtime: 2880,
            demoArtwork: "latitude"
        ),
    ]
}
