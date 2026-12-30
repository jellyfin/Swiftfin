//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

struct MediaSourceInfoView: PresentationView {

    @FocusState
    private var focusedStream: MediaStream?

    @Router
    private var router

    @State
    private var selectedStream: MediaStream?

    let source: MediaSourceInfo

    @ContentBuilder
    private func streamRow(_ stream: MediaStream) -> some View {
        ChevronButton(stream.titleText ?? Text(verbatim: .emptyDash)) {
            router.route(to: .mediaStreamInfo(mediaStream: stream))
        }
        .focused($focusedStream, equals: stream)
        .onChange(of: focusedStream) {
            if let focusedStream {
                selectedStream = focusedStream
            }
        }
    }

    @ContentBuilder
    private var contentView: some View {
        Form {
            if source.videoType?.isDisc == true {
                #if os(iOS)
                ListTitleSection(
                    L10n.notice,
                    description: L10n.unsupportedDiscPlayback
                )
                #else
                Section(L10n.notice) {
                    Text(L10n.unsupportedDiscPlayback)
                }
                #endif
            }

            if let videoStreams = source.videoStreams,
               videoStreams.isNotEmpty {
                Section(L10n.video) {
                    ForEach(videoStreams, id: \.self) { stream in
                        streamRow(stream)
                    }
                }
            }

            if let audioStreams = source.audioStreams,
               audioStreams.isNotEmpty {
                Section(L10n.audio) {
                    ForEach(audioStreams, id: \.self) { stream in
                        streamRow(stream)
                    }
                }
            }

            if let subtitleStreams = source.subtitleStreams,
               subtitleStreams.isNotEmpty {
                Section(L10n.subtitle) {
                    ForEach(subtitleStreams, id: \.self) { stream in
                        streamRow(stream)
                    }
                }
            }
        }
    }

    @ContentBuilder
    var standardView: some View {
        contentView
            .navigationTitle(source.displayText)
            .toolbarTitleDisplayMode(.inline)
            .navigationBarCloseButton {
                router.dismiss()
            }
            #if os(iOS)
            .topBarTrailing {
                source.shareLink
            }
            #endif
    }

    @ContentBuilder
    var largeView: some View {
        HStack {
            contentView

            AlternateLayoutView {
                Color.clear
            } content: {
                if let selectedStream {
                    MediaStreamInfoView(mediaStream: selectedStream)
                }
            }
        }
        .scrollClipDisabled()
        .navigationTitle(source.displayText)
    }
}
