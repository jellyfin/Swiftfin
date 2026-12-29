//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import SwiftUI

extension EnvironmentValues {

    @Entry
    var videoPlayerRemoteCommands: VideoPlayer.RemoteCommands? = nil
}

extension VideoPlayer {

    struct RemoteCommands {

        enum PressResult {

            case handled
            case fallback
        }

        let handlePress: @MainActor (UIPress.PressType, UIPress.Phase) -> PressResult
        let handleTouch: @MainActor () -> Void
    }
}

struct VideoPlayerCommandsModifier: ViewModifier {

    @Default(.VideoPlayer.jumpBackwardInterval)
    private var jumpBackwardInterval
    @Default(.VideoPlayer.jumpForwardInterval)
    private var jumpForwardInterval

    @State
    private var seekingPress: SeekPress?
    @State
    private var lastTouchPokeTime: CFTimeInterval = 0

    let viewState: VideoPlayer.ViewState
    let mediaSession: MediaSession

    @ContentBuilder
    func body(content: Content) -> some View {
        content
            .environment(\.videoPlayerRemoteCommands, .init(handlePress: handlePress, handleTouch: handleTouch))
            .task(id: seekingPress) {
                await handleSeekHold()
            }
            .onDisappear {
                finishSeekPress()
                viewState.cancelScrub()
            }
            .onChange(of: mediaSession.playbackItem.map(ObjectIdentifier.init), initial: true) { _, _ in
                finishSeekPress()
            }
            .onReceive(mediaSession.playbackEvents) { event in
                if case .seekRequested = event, seekingPress?.status == .paused {
                    finishSeekPress()
                }
            }
            .onChange(of: mediaSession.can(.seek) && viewState.isPresentingProgress) { _, available in
                if !available {
                    finishSeekPress()
                }
            }
            .onChange(of: mediaSession.isActivelyPlaying) { _, active in
                if !active, !mediaSession.isRewinding, mediaSession.speedBoostRate == nil, seekingPress?.wasPlaying == true {
                    finishSeekPress()
                }
            }
            .onChange(of: viewState.isScrubbing && mediaSession.playbackRequestStatus == .playing) { _, previewing in
                if !previewing, mediaSession.isRewinding {
                    finishSeekPress()
                }
            }
            .onReceive(
                viewState.focusCoordinator
                    .$focusedIDs
                    .map { $0.contains(VideoPlayer.ViewState.Focus.progress) }
                    .removeDuplicates()
                    .dropFirst()
            ) { isFocused in
                guard !isFocused else { return }

                if let press = seekingPress,
                   ContinuousClock.now < press.holdDeadline,
                   viewState.presentation == .progress,
                   viewState.containerView?.hasFocusedItem == false {
                    viewState.focusCoordinator.focus(VideoPlayer.ViewState.Focus.progress)
                    return
                }

                finishSeekPress()
                viewState.cancelScrub()
            }
    }
}

private extension VideoPlayerCommandsModifier {

    func handleTouch() {
        guard viewState.overlayActions.isEmpty else { return }

        let now = CACurrentMediaTime()
        guard now - lastTouchPokeTime > 1.0 else { return }

        lastTouchPokeTime = now

        if mediaSession.can(.seek) {
            viewState.showProgress()
        } else {
            viewState.showControls()
        }
    }

    func handlePress(_ type: UIPress.PressType, phase: UIPress.Phase) -> VideoPlayer.RemoteCommands.PressResult {
        // A delayed arrow release must not override a newer remote command.
        if phase == .began, let press = seekingPress, press.status == .paused, press.type != type {
            finishSeekPress()
        }

        switch (type, phase) {
        case (.playPause, .began), (.playPause, .ended):
            guard mediaSession.can(.controlPlayback) else { return .fallback }

            if phase == .ended {
                handlePlayPause()
            }

            return .handled

        case (.select, .began), (.menu, .began):
            return .handled

        case (.select, .ended):
            return handleSelect()

        case (.menu, .ended):
            handleMenu()
            return .handled

        case (.upArrow, .began), (.downArrow, .began):
            if viewState.isScrubbing, mediaSession.playbackRequestStatus == .paused {
                viewState.cancelScrub()
                viewState.showControls()
                return .handled
            }

            return handleNavigationPress(type, phase: phase)

        default:
            return handleNavigationPress(type, phase: phase)
        }
    }

    func handlePlayPause() {
        if viewState.isScrubbing {
            viewState.cancelScrub()
            return
        }

        if viewState.presentation == .hidden {
            if mediaSession.playbackRequestStatus == .paused {
                mediaSession.setPlaybackRequestStatus(status: .playing)
            }

            viewState.showControls()
        } else {
            mediaSession.togglePlayPause()
        }

        viewState.refreshAutoDismiss()
    }

    func handleSelect() -> VideoPlayer.RemoteCommands.PressResult {
        guard !viewState.isOverlayActionFocused else { return .fallback }

        if viewState.presentation == .hidden {
            viewState.showControls()
        } else if viewState.isScrubbing {
            viewState.commitScrub(resumePlayback: true)
        } else if viewState.isProgressBarFocused, mediaSession.can(.controlPlayback) {
            mediaSession.togglePlayPause()
            viewState.refreshAutoDismiss()
        } else {
            return .fallback
        }

        return .handled
    }

    func handleMenu() {
        guard !viewState.isFocusOutsidePlayer ||
            viewState.presentation == .hidden ||
            viewState.containerView?.hasFocusedItem != true
        else { return }

        if viewState.isScrubbing {
            viewState.cancelScrub()
        } else if viewState.isPresentingSupplement {
            viewState.selectedSupplementID = nil
        } else if viewState.presentation != .hidden {
            viewState.hideControls()
        } else if Defaults[.confirmClose] {
            viewState.isPresentingCloseConfirmation = true
        } else {
            mediaSession.stop()
        }
    }

    func handleNavigationPress(_ type: UIPress.PressType, phase: UIPress.Phase) -> VideoPlayer.RemoteCommands.PressResult {
        let isSeekPress = type == .leftArrow || type == .rightArrow

        if seekingPress?.type == type {
            switch phase {
            case .ended:
                finishSeekPress(cancelled: false)
            case .cancelled:
                finishSeekPress()
            default:
                break
            }

            return .handled
        }

        if !viewState.overlayActions.isEmpty {
            if isSeekPress {
                return .fallback
            }

            if phase == .began {
                viewState.showControls()
                return .handled
            }
        }

        if phase == .began,
           isSeekPress,
           mediaSession.can(.seek),
           let item = mediaSession.playbackItem,
           !viewState.isPresentingSupplement,
           viewState.presentation == .hidden || viewState.presentation == .progress || viewState.isProgressBarFocused {
            finishSeekPress()
            seekingPress = SeekPress(
                type: type,
                itemID: ObjectIdentifier(item),
                status: mediaSession.playbackRequestStatus,
                wasPlaying: mediaSession.isActivelyPlaying,
                speed: Defaults[type == .leftArrow ? .VideoPlayer.holdLeftSpeed : .VideoPlayer.holdRightSpeed]
            )
            viewState.setInteraction(.seekPress, active: true)
            viewState.showProgress()
            return .handled
        }

        if !viewState.isPresentingControls, phase == .began {
            viewState.showControls()
            return .handled
        }

        viewState.refreshAutoDismiss()
        return .fallback
    }
}

private extension VideoPlayerCommandsModifier {

    struct SeekPress: Equatable {

        let type: UIPress.PressType
        let itemID: ObjectIdentifier
        let status: MediaSession.PlaybackRequestStatus
        let wasPlaying: Bool
        let speed: Double
        let holdDeadline = ContinuousClock.now + .milliseconds(500)
    }

    func handleSeekHold() async {
        guard let press = seekingPress, press.wasPlaying else { return }

        do {
            try await Task.sleep(until: press.holdDeadline, clock: .continuous)
        } catch {
            return
        }

        guard !Task.isCancelled,
              press == seekingPress,
              press.itemID == mediaSession.playbackItem.map(ObjectIdentifier.init),
              mediaSession.can(.seek),
              viewState.isPresentingProgress,
              !viewState.isScrubbing else { return }

        if press.type == .rightArrow {
            viewState.beginSpeedBoost(press.speed)
        } else {
            await rewind(press)
        }
    }

    func rewind(_ press: SeekPress) async {
        guard mediaSession.beginRewind(press.speed) else { return }

        viewState.beginScrub()
        guard let origin = viewState.scrubOriginSeconds else {
            mediaSession.endRewind()
            return
        }

        while !Task.isCancelled, seekingPress == press, viewState.isScrubbing {
            let elapsed = press.holdDeadline.duration(to: .now)
            viewState.scrubbedSeconds = max(.zero, origin - elapsed * press.speed)
            guard viewState.scrubbedSeconds > .zero else { return }

            do {
                try await Task.sleep(for: .milliseconds(100))
            } catch {
                return
            }
        }
    }

    func finishSeekPress(cancelled: Bool = true) {
        guard let press = seekingPress else { return }

        seekingPress = nil
        viewState.setInteraction(.seekPress, active: false)
        let sameItem = press.itemID == mediaSession.playbackItem.map(ObjectIdentifier.init)

        if mediaSession.isRewinding {
            if !cancelled, sameItem {
                viewState.commitScrub()
            } else {
                viewState.cancelScrub()
            }
            mediaSession.endRewind()
            return
        }

        mediaSession.endSpeedBoost()

        guard !cancelled,
              sameItem,
              mediaSession.playbackRequestStatus == press.status,
              ContinuousClock.now < press.holdDeadline else { return }

        let offset = press.type == .rightArrow ? jumpForwardInterval.rawValue : .zero - jumpBackwardInterval.rawValue
        // A jump at the start or end can leave the time unchanged and emit no seek event.
        viewState.cancelScrub()
        mediaSession.seek(by: offset)
    }
}
