//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import AppKit
import SwiftUI

struct CinematicHeader<Actions: View>: View {

    let item: CatalogItem
    let isDemo: Bool
    var showsDescription = true
    @ContentBuilder
    let actions: () -> Actions

    @ContentBuilder
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if isDemo {
                Text(MacText.tr("CATALOGUE DE DÉMONSTRATION"))
                    .font(.caption2.weight(.semibold))
                    .tracking(1.7)
                    .foregroundStyle(.white.opacity(0.82))
            }

            Text(item.name)
                .font(.system(size: 45, weight: .semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.65)
                .accessibilityAddTraits(.isHeader)

            Text(item.metadata)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.84))

            if showsDescription && !item.description.isEmpty {
                Text(item.description)
                    .font(.body)
                    .lineSpacing(3)
                    .lineLimit(3)
                    .foregroundStyle(.white.opacity(0.94))
                    .frame(maxWidth: 405, alignment: .leading)
            }

            HStack(spacing: 10, content: actions)
                .controlSize(.large)
                .padding(.top, 5)
                .tint(Color(red: 0.24, green: 0.34, blue: 0.78))
        }
        .padding(28)
        .frame(maxWidth: .infinity, minHeight: 338, alignment: .bottomLeading)
        .foregroundStyle(.white)
        .background {
            CatalogArtwork(item: item)
                .background(Color(red: 0.06, green: 0.08, blue: 0.15))
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .black.opacity(0.84), location: 0),
                            .init(color: .black.opacity(0.58), location: 0.43),
                            .init(color: .clear, location: 1),
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                }
                .overlay {
                    LinearGradient(colors: [.clear, .black.opacity(0.57)], startPoint: .center, endPoint: .bottom)
                }
        }
        .environment(\.colorScheme, .dark)
        .clipShape(.rect(cornerRadius: 22))
    }
}

struct CatalogArtwork: View {

    let item: CatalogItem
    var portrait = false

    @ContentBuilder
    var body: some View {
        GeometryReader { bounds in
            let size = bounds.size
            Group {
                if let name = item.demoArtwork, let image = Self.demoImages[name] {
                    picture(Image(nsImage: image), size: size)
                } else {
                    let preferred = portrait ? item.posterArtwork : item.landscapeArtwork
                    let alternate = portrait ? item.landscapeArtwork : item.posterArtwork
                    let sources = [preferred, alternate == preferred ? nil : alternate].compactMap(\.self)
                    CatalogRemoteImage(sources: sources) { loaded in
                        if let image = loaded {
                            picture(image, size: size)
                        } else {
                            fallback
                        }
                    }
                }
            }
            .frame(width: size.width, height: size.height)
            .clipped()
        }
        .accessibilityHidden(true)
    }

    @ContentBuilder
    private func picture(_ image: Image, size: CGSize) -> some View {
        image.resizable().scaledToFill().frame(width: size.width, height: size.height)
    }

    @ContentBuilder
    private var fallback: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.12, green: 0.16, blue: 0.26), Color(red: 0.20, green: 0.28, blue: 0.42)],
                startPoint: .bottomLeading,
                endPoint: .topTrailing
            )
            Image(systemName: item.kind.icon)
                .font(.system(size: 31, weight: .light))
                .foregroundStyle(.white.opacity(0.7))
        }
    }

    @MainActor
    private static let demoImages: [String: NSImage] = {
        Dictionary(uniqueKeysWithValues: ["orbital", "latitude", "dunes"].compactMap { name in
            guard let url = PrototypeResources.bundle.url(forResource: name, withExtension: "jpg", subdirectory: "Artwork"),
                  let image = NSImage(contentsOf: url) else { return nil }

            return (name, image)
        })
    }()
}

struct CatalogRemoteImage<Content: View>: View {

    let sources: [CatalogArtworkReference]
    @ContentBuilder
    let content: (Image?) -> Content
    @Environment(Catalog.self)
    private var catalog
    @State
    private var loaded: (request: Request, image: Image)?

    @ContentBuilder
    var body: some View {
        let request = Request(sources: sources, session: catalog.revision)
        content(loaded?.request == request ? loaded?.image : nil)
            .task(id: request) {
                guard let preferred = request.sources.first else { return }

                var fallback = request.sources.dropFirst().first
                for interval in [0, 1, 3, 8] {
                    do {
                        try await Task.sleep(for: .seconds(interval))
                        let image = try await catalog.image(for: preferred)
                        try Task.checkCancellation()
                        loaded = (request, Image(nsImage: image))
                        return
                    } catch {
                        guard !Task.isCancelled else { return }

                        if let alternate = fallback {
                            do {
                                let image = try await catalog.image(for: alternate)
                                try Task.checkCancellation()
                                loaded = (request, Image(nsImage: image))
                                fallback = nil
                            } catch {
                                if !Catalog.retryArtwork(after: error) {
                                    fallback = nil
                                }
                            }
                        }
                        guard Catalog.retryArtwork(after: error) else { return }
                    }
                }
            }
    }

    private struct Request: Equatable {

        let sources: [CatalogArtworkReference]
        let session: UUID
    }
}

struct CatalogCard: View {

    let item: CatalogItem
    let resume: Bool
    var portrait = false
    var favorite = false

    @ContentBuilder
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Color.clear
                .aspectRatio(portrait ? 2 / 3 : 16 / 9, contentMode: .fit)
                .overlay { CatalogArtwork(item: item, portrait: portrait) }
                .overlay(alignment: .topTrailing) {
                    if favorite || item.isPlayed {
                        HStack(spacing: 5) {
                            if favorite {
                                Image(systemName: "heart.fill")
                            }
                            if item.isPlayed {
                                Image(systemName: "checkmark")
                            }
                        }
                        .font(.caption.weight(.semibold))
                        .padding(6)
                        .foregroundStyle(.white)
                        .background(.black.opacity(0.65), in: Capsule())
                        .padding(8)
                        .accessibilityHidden(true)
                    }
                }
                .overlay(alignment: .bottom) {
                    if resume, let played = item.progress {
                        GeometryReader { track in
                            Capsule()
                                .fill(.white)
                                .frame(width: max(4, track.size.width * played))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(height: 3)
                        .background(.black.opacity(0.5), in: Capsule())
                        .padding(8)
                        .accessibilityHidden(true)
                    }
                }
                .clipShape(.rect(cornerRadius: 12))

            Text(item.name)
                .font(.callout.weight(.semibold))
                .lineLimit(1)
                .padding(.top, 2)

            Text([item.seriesName, item.suffix, item.genre.isEmpty ? nil : item.genre, item.year.map(String.init)]
                .compactMap(\.self)
                .joined(separator: "  ·  ")
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .multilineTextAlignment(.leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.name)
        .accessibilityValue([item.metadata, favorite ? MacText.tr("Favori") : nil, item.isPlayed ? MacText.tr("Vu") : nil]
            .compactMap(\.self)
            .joined(separator: ", "))
    }
}

struct CardButtonStyle: ButtonStyle {

    @Environment(\.isFocused)
    private var focused
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    @State
    private var hovered = false

    @ContentBuilder
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(4)
            .background(.primary.opacity(hovered || focused ? 0.09 : 0), in: .rect(cornerRadius: 15))
            .opacity(configuration.isPressed ? 0.76 : 1)
            .contentShape(.rect)
            .onHover { hovering in
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.13)) {
                    hovered = hovering
                }
            }
    }
}
