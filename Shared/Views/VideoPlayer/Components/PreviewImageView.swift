//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

extension VideoPlayer.PlaybackControls {

    struct ScrubPreview: View {

        @Environment(ViewState.self)
        private var viewState
        @Environment(MediaSession.self)
        private var mediaSession

        let height: CGFloat
        let spacing: CGFloat
        let positionAnimation: PlaybackPositionAnimation

        private var videoSizeAspectRatio: CGFloat {
            guard let aspectRatio = (mediaSession.player as? any VideoMediaPlayer)?
                .videoState
                .videoSize
                .aspectRatio
            else {
                return 1.77
            }

            return clamp(aspectRatio, min: 0.25, max: 4)
        }

        @ContentBuilder
        var body: some View {
            if let provider = viewState.scrubPreviewImageProvider {
                let aspectRatio = videoSizeAspectRatio
                let width = height * aspectRatio
                let preview = PreviewImageView(previewImageProvider: provider)
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    .frame(height: height)
                    .posterBorder()
                    .cornerRadius(ratio: 1 / 30, of: \.width)

                GeometryReader { proxy in
                    let progress = (viewState.playbackPercentage(at: viewState.scrubPosition) ?? 0) / 100
                    let x = proxy.size.width * progress - width / 2
                    let offset = clamp(x, min: 0, max: max(0, proxy.size.width - width))

                    preview
                        .offset(x: offset, y: -(height + spacing))
                        .animation(positionAnimation.animation(at: progress), value: progress)
                }
            }
        }
    }

    struct PreviewImageView: View {

        @State
        private var image: UIImage?

        let previewImageProvider: PreviewImageProvider

        @ContentBuilder
        var body: some View {
            ZStack {
                Color.black

                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .id(image.hashValue)
                }
            }
            .modifier(PreviewImageLoader(image: $image, previewImageProvider: previewImageProvider))
        }
    }

    private struct PreviewImageLoader: ViewModifier {

        @Environment(ViewState.self)
        private var viewState

        @State
        private var requestedIndex: Int?

        @Binding
        var image: UIImage?

        let previewImageProvider: PreviewImageProvider

        @ContentBuilder
        func body(content: Content) -> some View {
            content
                .onChange(of: viewState.scrubPosition, initial: true) { _, seconds in
                    let index = previewImageProvider.imageIndex(for: seconds)
                    if requestedIndex != index {
                        requestedIndex = index
                    }
                }
                .task(id: requestedIndex, priority: .userInitiated) { [index = requestedIndex] in
                    guard let index else {
                        image = nil
                        return
                    }

                    let newImage = await previewImageProvider.image(at: index)
                    guard !Task.isCancelled, requestedIndex == index else { return }

                    image = newImage
                    if newImage == nil {
                        // Don't retry a missing thumbnail on every pan update. A new index cancels this wait.
                        do {
                            try await Task.sleep(for: .milliseconds(250))
                        } catch {
                            return
                        }
                        requestedIndex = nil
                    }
                }
        }
    }
}
