//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import AVFoundation
import Observation

@MainActor
@Observable
final class PlaybackEngine {

    private(set) var player = AVPlayer()
    private(set) var position = 0.0
    private(set) var duration = 0.0
    private(set) var wantsToPlay = false
    private(set) var buffering = true
    private(set) var failed = false
    private(set) var hasEnded = false
    private var request: PlaybackRequest?
    private var initialPosition = 0.0
    private var observedPosition = 0.0
    private var seekGeneration = 0
    private var seeking = false
    @ObservationIgnored
    private let reports = PlaybackReporting()

    @ObservationIgnored
    private var audioGroup: AVMediaSelectionGroup?
    @ObservationIgnored
    private var subtitleGroup: AVMediaSelectionGroup?
    private(set) var audioOptions: [AVMediaSelectionOption] = []
    private(set) var subtitleOptions: [AVMediaSelectionOption] = []
    private(set) var selectedAudio: AVMediaSelectionOption?
    private(set) var selectedSubtitle: AVMediaSelectionOption?

    func open(_ request: PlaybackRequest, autoplay: Bool = true, saved: @escaping () -> Void) {
        closeCurrent()
        self.request = request
        reports.open(request.reportingSession, saved: saved)
        position = max(request.startAt, 0)
        observedPosition = 0
        duration = 0
        failed = false
        hasEnded = false
        buffering = true
        wantsToPlay = autoplay
        initialPosition = request.startAt
        seekGeneration += 1
        seeking = false
        audioGroup = nil
        subtitleGroup = nil
        audioOptions = []
        subtitleOptions = []
        selectedAudio = nil
        selectedSubtitle = nil

        if player.status == .failed {
            player = AVPlayer()
        }
        player.pause()
        player.replaceCurrentItem(with: AVPlayerItem(url: request.url))
        if autoplay, initialPosition <= 0 {
            player.play()
        }
    }

    func close(_ id: PlaybackRequest.ID) {
        guard request?.id == id else { return }

        closeCurrent()
    }

    func closeCurrent() {
        guard request != nil else { return }

        let currentTime = player.currentTime().seconds
        let currentPosition = !seeking && initialPosition <= 0 && currentTime.isFinite ? currentTime : observedPosition
        request = nil
        seekGeneration += 1
        seeking = false
        player.pause()
        player.replaceCurrentItem(with: nil)
        reports.finish(position: currentPosition, failed: failed)
    }

    var pendingReports: Task<Void, Never>? {
        reports.queue
    }

    func refresh() {
        guard let item = player.currentItem else { return }

        let length = item.duration.seconds
        if length.isFinite, length > 0, duration != length {
            duration = length
        }

        if initialPosition > 0, item.status == .readyToPlay, duration > 0 {
            let startAt = initialPosition
            initialPosition = 0
            seek(to: startAt < duration ? startAt : 0)
            if wantsToPlay {
                player.play()
            }
        }

        let position = player.currentTime().seconds
        if initialPosition <= 0, !seeking, position.isFinite {
            observedPosition = position
            if abs(self.position - position) > 0.05 {
                self.position = position
            }
        }

        let failed = item.status == .failed || player.status == .failed
        if self.failed != failed {
            self.failed = failed
            if failed {
                wantsToPlay = false
            }
        }

        let buffering = !failed && wantsToPlay &&
            (initialPosition > 0 || item.status == .unknown || player.timeControlStatus == .waitingToPlayAtSpecifiedRate)
        if self.buffering != buffering {
            self.buffering = buffering
        }
        if !failed {
            reports.observe(
                position: observedPosition,
                isPlaying: player.timeControlStatus == .playing && initialPosition <= 0 && !seeking,
                paused: !wantsToPlay
            )
        }
    }

    func togglePlayback() {
        guard !failed else { return }

        wantsToPlay.toggle()
        if wantsToPlay {
            if hasEnded {
                seek(to: 0)
            }
            if initialPosition <= 0 {
                player.play()
            }
        } else {
            player.pause()
        }
    }

    func setSpeed(_ speed: Float) {
        player.defaultRate = speed
        if player.timeControlStatus == .playing {
            player.rate = speed
        }
    }

    func seek(to seconds: Double) {
        guard duration > 0, seconds.isFinite else { return }

        let target = min(max(seconds, 0), duration)
        let currentTime = player.currentTime().seconds
        if !seeking, currentTime.isFinite {
            observedPosition = currentTime
        }
        initialPosition = 0
        hasEnded = false
        position = target
        seekGeneration += 1
        let generation = seekGeneration
        seeking = true
        let tolerance = CMTime(seconds: 0.1, preferredTimescale: 600)
        player.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: tolerance, toleranceAfter: tolerance) { finished in
            Task { @MainActor in
                guard self.seekGeneration == generation else { return }

                let position = self.player.currentTime().seconds
                if finished, position.isFinite {
                    self.observedPosition = position
                }
                self.seeking = false
            }
        }
    }

    func didReachEnd(_ item: AVPlayerItem) {
        guard player.currentItem === item else { return }

        hasEnded = true
        wantsToPlay = false
        buffering = false
    }

    func loadTracks(for id: PlaybackRequest.ID) async {
        guard let item = player.currentItem else { return }

        let audioGroup = try? await item.asset.loadMediaSelectionGroup(for: .audible)
        let subtitleGroup = try? await item.asset.loadMediaSelectionGroup(for: .legible)
        guard !Task.isCancelled, let request, request.id == id else { return }

        self.audioGroup = audioGroup
        self.subtitleGroup = subtitleGroup
        audioOptions = audioGroup?.options ?? []
        subtitleOptions = subtitleGroup?.options ?? []
        selectedAudio = audioGroup.flatMap { item.currentMediaSelection.selectedMediaOption(in: $0) }
        if let subtitleGroup, request.reportingSession?.method == .transcode,
           let server = request.serverTracks, let subtitle = server.selection.subtitle {
            let track = server.subtitles.first { $0.id == subtitle }
            if subtitle == -1 || track?.deliveryMethod == .encode {
                item.select(nil, in: subtitleGroup)
            } else if let track, track.deliveryMethod == .hls || track.deliveryMethod == .embed {
                let option = subtitleGroup.options.first { $0.displayName == track.title } ?? subtitleGroup.defaultOption
                if let option {
                    item.select(option, in: subtitleGroup)
                }
            }
        }
        selectedSubtitle = subtitleGroup.flatMap { item.currentMediaSelection.selectedMediaOption(in: $0) }
    }

    func audioStreamIndex(in tracks: [ServerTrack]) -> Int? {
        guard let selectedAudio else { return nil }
        if audioOptions.count == tracks.count, let index = audioOptions.firstIndex(of: selectedAudio) {
            return tracks[index].id
        }

        let matches = tracks.filter { track in
            guard let language = track.language else { return false }

            return AVMediaSelectionGroup.mediaSelectionOptions(from: [selectedAudio], filteredAndSortedAccordingToPreferredLanguages: [language])
                .contains(selectedAudio)
        }
        return matches.count == 1 ? matches.first?.id : nil
    }

    func selectAudio(_ option: AVMediaSelectionOption) {
        guard let audioGroup else { return }

        player.currentItem?.select(option, in: audioGroup)
        selectedAudio = option
    }

    func selectSubtitle(_ option: AVMediaSelectionOption?) {
        guard let subtitleGroup else { return }

        player.currentItem?.select(option, in: subtitleGroup)
        selectedSubtitle = option
    }
}
