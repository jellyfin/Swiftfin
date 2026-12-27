//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import MediaAccessibilityKit

/// Observes system preferences only for the lifetime of an attached item.
@MainActor
final class MediaPlayerItemPreferences {

    private weak var item: MediaPlayerItem?
    private var observations: Set<AnyCancellable> = []
    private var preferences = MediaPlaybackPreferences.current

    init(item: MediaPlayerItem) {
        self.item = item
    }

    isolated deinit {}

    func start() {
        Task { [weak self] in
            for await audio in AudibleMediaPreferences.updates {
                guard !Task.isCancelled, let self else { return }

                preferences.audio = audio
                apply()
            }
        }
        .asAnyCancellable()
        .store(in: &observations)

        if item?.baseItem.mediaType != .audio {
            Task { [weak self] in
                for await captions in CaptionPreferences.updates {
                    guard !Task.isCancelled, let self else { return }

                    preferences.captions = captions
                    apply()
                }
            }
            .asAnyCancellable()
            .store(in: &observations)
        }

        Notifications[.applicationWillEnterForeground]
            .publisher
            .sink { [weak self] _ in
                guard let self else { return }

                update(.current)
                item?.replaySubtitles?.refresh()
            }
            .store(in: &observations)

        apply()

        // Applying the initial preferences can replace the item synchronously.
        guard item?.mediaPreferences === self else { return }

        Task { [weak self, weak item] in
            let readiness = ObservableValues { [weak item] in
                item?.currentMediaSession?.can(.selectTracks) == true
            }

            for await ready in readiness {
                guard !Task.isCancelled, let self, item?.mediaPreferences === self else { return }

                if ready {
                    apply()
                }
            }
        }
        .store(in: &observations)
    }

    func apply() {
        guard let item, item.currentMediaSession?.can(.selectTracks) == true else { return }

        // Negotiated responses can call the requested track their new default.
        // Keep the original baseline across replacements of the same item.
        var source = item.mediaSource
        source.defaultAudioStreamIndex = item.configuration.automaticTrackDefaults?.audio
        source.defaultSubtitleStreamIndex = item.configuration.automaticTrackDefaults?.subtitle

        let selection = preferences.selection(
            in: source,
            audio: item.configuration.followsSystemAudioPreferences ? nil : item.selectedAudioStreamIndex,
            subtitle: item.configuration.followsSystemCaptionPreferences ? nil : (item.selectedSubtitleStreamIndex ?? -1)
        )

        let audio = selection.audio ?? item.selectedAudioStreamIndex
        let subtitle = item.baseItem.mediaType == .audio ? item.selectedSubtitleStreamIndex
            : selection.subtitle ?? item.selectedSubtitleStreamIndex

        guard audio != item.selectedAudioStreamIndex || subtitle != item.selectedSubtitleStreamIndex else { return }

        item.replaySubtitles?.end()
        item.selectTracks(audio: audio, subtitle: subtitle, preservingTrackPreferences: true)
    }

    func update(_ preferences: MediaPlaybackPreferences) {
        self.preferences = preferences
        apply()
    }
}
