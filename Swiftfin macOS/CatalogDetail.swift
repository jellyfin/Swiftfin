//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

struct CatalogDetail: View {

    let item: CatalogItem
    let catalog: Catalog
    let play: (CatalogItem, Bool) -> Void

    @State
    private var details: CatalogDetails?
    @State
    private var seasons: [CatalogSeason]?
    @State
    private var seasonsFailed = false
    @State
    private var seasonRetry = UUID()
    @State
    private var selectedSeason: String?
    @State
    private var selectedVersionID: String?
    @State
    private var episodes = Episodes.loading
    @State
    private var detailsError = false
    @State
    private var favoriteError = false
    @State
    private var retry = UUID()
    @State
    private var episodeRetry = UUID()

    private var selectedVersion: CatalogMediaVersion? {
        details?.versions.first { $0.id == selectedVersionID } ?? details?.versions.first
    }

    private var current: CatalogItem {
        var current = details?.item ?? item
        current.playbackSourceID = selectedVersion?.sourceID
        return current
    }

    private var loadingVersions: Bool {
        details == nil && !catalog.isDemo && !detailsError
    }

    @ContentBuilder
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                CinematicHeader(item: current, isDemo: false, showsDescription: false) {
                    if current.kind != .series {
                        Button {
                            play(current, current.position > 0)
                        } label: {
                            Label(
                                catalog.isDemo ? MacText
                                    .tr("Lire l’extrait") : (current.position > 0 ? MacText.tr("Reprendre") : MacText.tr("Lire")),
                                systemImage: "play.fill"
                            )
                        }
                        .buttonStyle(.glassProminent)
                        .disabled(loadingVersions)
                        .accessibilityIdentifier("detail-play")

                        if current.position > 0 {
                            Button(MacText.tr("Depuis le début"), systemImage: "arrow.counterclockwise") { play(current, false) }
                                .buttonStyle(.glass)
                                .disabled(loadingVersions)
                        }
                    }

                    Button {
                        Task {
                            do { try await catalog.toggleFavorite(current) } catch { favoriteError = true }
                        }
                    } label: {
                        Label(
                            catalog.isFavorite(current) ? MacText.tr("Retirer des favoris") : MacText.tr("Ajouter aux favoris"),
                            systemImage: catalog.isFavorite(current) ? "heart.fill" : "heart"
                        )
                        .labelStyle(.iconOnly)
                    }
                    .buttonStyle(.glass)
                    .help(catalog.isFavorite(current) ? MacText.tr("Retirer des favoris") : MacText.tr("Ajouter aux favoris"))
                    .disabled(catalog.isUpdatingFavorite(current))
                    .accessibilityIdentifier("detail-favorite")
                }

                if let versions = details?.versions, versions.count > 1 {
                    Picker(MacText.tr("Version du média"), selection: Binding(
                        get: { selectedVersion?.id },
                        set: { selectedVersionID = $0 }
                    )) {
                        ForEach(versions) { version in
                            Text(version.name).tag(Optional(version.id))
                        }
                    }
                    .accessibilityIdentifier("detail-media-version")
                }

                if current.kind == .series {
                    episodeList
                } else if let progress = current.progress {
                    LabeledContent(MacText.tr("Progression")) {
                        ProgressView(value: progress).frame(width: 170)
                    }
                }

                synopsis
                if let details {
                    cast(details.people)
                    extraInformation(details)
                } else if detailsError {
                    Button(MacText.tr("Recharger la fiche"), systemImage: "arrow.clockwise") { retry = UUID() }
                }
            }
            .padding(26)
        }
        .navigationTitle(item.name)
        .alert(MacText.tr("Le favori n’a pas pu être modifié"), isPresented: $favoriteError) {
            Button(MacText.tr("OK"), role: .cancel) {}
        }
        .task(id: DetailLoadKey(retry: retry, playback: catalog.playbackRevision)) {
            detailsError = false
            do {
                let updated = try await catalog.details(for: item)
                try Task.checkCancellation()
                details = updated
            } catch {
                if !Task.isCancelled {
                    detailsError = true
                }
            }
        }
        .task(id: SeasonLoadKey(itemID: item.id, retry: seasonRetry)) {
            guard item.kind == .series else { return }

            seasons = nil
            seasonsFailed = false
            episodes = .loading
            do {
                let available = try await catalog.seasons(for: item)
                try Task.checkCancellation()
                selectedSeason = available.first?.id
                seasons = available
            } catch {
                if !Task.isCancelled {
                    seasonsFailed = true
                }
            }
        }
        .task(id: episodeLoadKey) {
            guard let key = episodeLoadKey else { return }

            await loadEpisodes(key)
        }
    }

    private var episodeLoadKey: EpisodeLoadKey? {
        seasons.map { _ in EpisodeLoadKey(seasonID: selectedSeason, retry: episodeRetry, playback: catalog.playbackRevision) }
    }

    @ContentBuilder
    private var episodeList: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                heading(MacText.tr("Épisodes"))
                Spacer()
                if let seasons, !seasons.isEmpty {
                    Picker(MacText.tr("Saison"), selection: $selectedSeason) {
                        ForEach(seasons) { season in Text(season.name).tag(Optional(season.id)) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .accessibilityLabel(MacText.tr("Saison"))
                    .accessibilityIdentifier("episode-season")
                }
            }

            switch (seasonsFailed, episodes) {
            case (true, _):
                Button(MacText.tr("Recharger les épisodes"), systemImage: "arrow.clockwise") { seasonRetry = UUID() }

            case (false, .loading):
                ProgressView(MacText.tr("Chargement des épisodes…"))

            case (false, .failed):
                Button(MacText.tr("Recharger les épisodes"), systemImage: "arrow.clockwise") { episodeRetry = UUID() }

            case let (false, .loaded(items)) where items.isEmpty:
                ContentUnavailableView(MacText.tr("Aucun épisode"), systemImage: "tv")

            case let (false, .loaded(items)):
                LazyVStack(spacing: 8) {
                    ForEach(items) { episode in episodeRow(episode) }
                }
            }
        }
    }

    @ContentBuilder
    private func episodeRow(_ episode: CatalogItem) -> some View {
        HStack(spacing: 12) {
            CatalogArtwork(item: episode)
                .frame(width: 119, height: 67)
                .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 4) {
                Text(episode.name).font(.headline)
                Text(episode.metadata).font(.caption).foregroundStyle(.secondary)
                if !episode.description.isEmpty {
                    Text(episode.description).lineLimit(2).foregroundStyle(.secondary)
                }
                if let progress = episode.progress, !episode.isPlayed {
                    ProgressView(value: progress)
                        .frame(width: 130)
                        .accessibilityLabel(MacText.tr("Progression"))
                }
            }
            Spacer()
            if episode.isPlayed {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel(MacText.tr("Vu"))
            }
            Button {
                play(episode, episode.position > 0)
            } label: {
                Image(systemName: "play.fill")
            }
            .buttonStyle(.glass)
            .accessibilityLabel(episode.position > 0 ? MacText.format("Reprendre %@", episode.name) : MacText.format(
                "Lire %@",
                episode.name
            ))
        }
        .padding(8)
        .background(.primary.opacity(0.055), in: .rect(cornerRadius: 12))
    }

    @ContentBuilder
    private var synopsis: some View {
        if !current.description.isEmpty || details?.tagline != nil {
            VStack(alignment: .leading, spacing: 8) {
                heading(MacText.tr("Synopsis"))
                if let tagline = details?.tagline, !tagline.isEmpty {
                    Text(tagline).italic().foregroundStyle(.secondary)
                }
                if !current.description.isEmpty {
                    Text(current.description).textSelection(.enabled).lineSpacing(3)
                }
            }
        }
    }

    @ContentBuilder
    private func cast(_ people: [CatalogPerson]) -> some View {
        if !people.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                heading(MacText.tr("Distribution et équipe"))
                ScrollView(.horizontal) {
                    LazyHStack(alignment: .top, spacing: 14) {
                        ForEach(people) { person in
                            VStack(spacing: 6) {
                                CatalogRemoteImage(sources: [person.artwork].compactMap(\.self)) { loaded in
                                    if let image = loaded {
                                        image.resizable().scaledToFill()
                                    } else {
                                        Image(systemName: "person.fill")
                                            .font(.system(size: 26))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .frame(width: 68, height: 68)
                                .background(.quaternary)
                                .clipShape(Circle())
                                .accessibilityHidden(true)

                                Text(person.name).font(.caption.weight(.semibold)).lineLimit(2)
                                if let role = person.role {
                                    Text(role).font(.caption2).foregroundStyle(.secondary).lineLimit(2)
                                }
                            }
                            .frame(width: 102)
                            .multilineTextAlignment(.center)
                            .accessibilityElement(children: .combine)
                        }
                    }
                    .padding(.bottom, 6)
                }
            }
        }
    }

    @ContentBuilder
    private func extraInformation(_ details: CatalogDetails) -> some View {
        if selectedVersion != nil || !details.chapters.isEmpty ||
            !details.studios.isEmpty || current.rating != nil {
            MediaInformation(details: details, version: selectedVersion)
        }
    }

    @ContentBuilder
    private func heading(_ title: String) -> some View {
        Text(title).font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
    }

    private func loadEpisodes(_ key: EpisodeLoadKey) async {
        guard !Task.isCancelled, key == episodeLoadKey else { return }

        episodes = .loading
        do {
            let result = try await catalog.episodes(for: item, seasonID: key.seasonID)
            guard !Task.isCancelled, key == episodeLoadKey else { return }

            episodes = .loaded(result)
        } catch {
            guard !Task.isCancelled, key == episodeLoadKey else { return }

            episodes = .failed
        }
    }

    private enum Episodes {

        case loading
        case loaded([CatalogItem])
        case failed
    }

    private struct DetailLoadKey: Equatable {

        let retry: UUID
        let playback: UUID
    }

    private struct SeasonLoadKey: Equatable {

        let itemID: String
        let retry: UUID
    }

    private struct EpisodeLoadKey: Equatable {

        let seasonID: String?
        let retry: UUID
        let playback: UUID
    }
}

private struct MediaInformation: View {

    let details: CatalogDetails
    let version: CatalogMediaVersion?
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    @State
    private var expanded = false

    @ContentBuilder
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { expanded.toggle() }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "info.circle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text(MacText.tr("Informations sur le média"))
                        .font(.headline)
                    Spacer(minLength: 10)
                    Image(systemName: expanded ? "chevron.up" : "chevron.down")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(CardButtonStyle())
            .accessibilityLabel(MacText.tr("Informations sur le média"))
            .accessibilityValue(expanded ? MacText.tr("Développé") : MacText.tr("Réduit"))
            .accessibilityIdentifier("detail-media-info")

            if expanded {
                Divider().padding(.horizontal, 16)
                information
                    .padding(16)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.055), in: .rect(cornerRadius: 14))
        .overlay {
            RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.08)).allowsHitTesting(false)
        }
    }

    @ContentBuilder
    private var information: some View {
        VStack(alignment: .leading, spacing: 18) {
            if version?.container != nil || details.item.rating != nil || !details.chapters.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 112), spacing: 12)], alignment: .leading, spacing: 12) {
                    if let container = version?.container {
                        metadata(MacText.tr("Conteneur"), value: container)
                    }
                    if let rating = details.item.rating {
                        metadata(MacText.tr("Note du public"), value: "\(rating.formatted(.number.precision(.fractionLength(1)))) / 10")
                    }
                    if !details.chapters.isEmpty {
                        metadata(MacText.tr("Chapitres"), value: details.chapters.count.formatted())
                    }
                }
            }

            ForEach(CatalogTrackKind.allCases, id: \.self) { kind in
                let tracks = (version?.tracks ?? []).filter { $0.kind == kind }
                if !tracks.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(MacText.tr(kind.rawValue)).font(.headline).accessibilityAddTraits(.isHeader)
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(tracks) { track in
                                if track.id != tracks.first?.id {
                                    Divider()
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(track.title).font(.callout.weight(.medium))
                                    if !track.specifications.isEmpty {
                                        Text(track.specifications).font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 7)
                            }
                        }
                    }
                }
            }

            if !details.studios.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(MacText.tr("Studios")).font(.headline).accessibilityAddTraits(.isHeader)
                    Text(details.studios.joined(separator: ", "))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .textSelection(.enabled)
    }

    @ContentBuilder
    private func metadata(_ title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.semibold)).monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}
