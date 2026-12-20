//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import SwiftUI

extension VideoPlayer.UIContainerViewController {

    func checkGestureLock() -> Bool {
        if viewState.isGestureLocked {
            viewState.toastProxy.present(
                L10n.pressAndHoldToUnlock,
                systemName: VideoPlayerActionButton.gestureLock.systemImage
            )

            return false
        }

        return true
    }

    func handleTapGesture(
        doubleTouchGesture: DoubleTouchGestureAction,
        location: CGPoint,
        unitPoint: UnitPoint,
        count: Int
    ) {
        if count == 1 {
            guard checkGestureLock() else { return }

            handleSingleTapGesture(
                location: location,
                unitPoint: unitPoint
            )
        }

        if count == 2 {
            handleDoubleTouchGesture(doubleTouchGesture)
        }
    }

    private func handleSingleTapGesture(
        location: CGPoint,
        unitPoint: UnitPoint
    ) {
        guard Defaults[.VideoPlayer.Gesture.multiTapGesture] == .jump,
              let mediaSession = viewState.mediaSession,
              mediaSession.can(.seek) else {
            viewState.cancelTapGesture()
            performSingleTapGesture()
            return
        }

        let width = unitPoint.x > 0 ? location.x / unitPoint.x : view.bounds.width
        let isLeft = location.x < width / 2 - (viewState.isCompact ? 20 : 50)
        let now = ContinuousClock.now

        if let lastTap = viewState.lastTap, lastTap.isLeft == isLeft, now - lastTap.time < .milliseconds(350) {
            viewState.showProgress(keepingControls: false)
            let interval = Defaults[isLeft ? .VideoPlayer.jumpBackwardInterval : .VideoPlayer.jumpForwardInterval]
            mediaSession.seek(by: isLeft ? .zero - interval.rawValue : interval.rawValue)
        } else {
            performSingleTapGesture()
        }

        viewState.lastTap = (isLeft, now)
    }

    private func performSingleTapGesture() {
        if viewState.isPresentingSupplement {
            if viewState.isCompact {
                viewState.togglePlaybackButtons()
            } else {
                viewState.selectedSupplementID = nil
            }
        } else {
            viewState.toggleControls()
        }
    }

    private func handleDoubleTouchGesture(_ action: DoubleTouchGestureAction) {
        viewState.cancelTapGesture()

        switch action {
        case .none:
            ()

        case .aspectFill:
            viewState.toggleAspectFillBehavior()

        case .gestureLock:
            if viewState.isGestureLocked {
                viewState.isGestureLocked = false

                viewState.toastProxy.present(
                    L10n.gesturesUnlocked,
                    systemName: VideoPlayerActionButton.gestureLock.secondarySystemImage
                )
            } else {
                viewState.isGestureLocked = true

                viewState.toastProxy.present(
                    L10n.gesturesLocked,
                    systemName: VideoPlayerActionButton.gestureLock.systemImage
                )
            }

        case .pausePlay:
            viewState.mediaSession?.togglePlayPause()
        }
    }

    func handleLongPressGesture(
        action: LongPressGestureAction,
        location: CGPoint,
        unitPoint: UnitPoint,
        state: UILongPressGestureRecognizer.State
    ) {
        if state == .began {
            viewState.cancelTapGesture()
        }

        guard !viewState.isGestureLocked else {
            guard state == .began else { return }

            viewState.isGestureLocked = false

            viewState.toastProxy.present(
                L10n.gesturesUnlocked,
                systemName: VideoPlayerActionButton.gestureLock.secondarySystemImage
            )

            return
        }

        switch action {
        case .none:
            ()

        case .gestureLock:
            guard state == .began else { return }

            viewState.isGestureLocked = true

            viewState.toastProxy.present(
                L10n.gesturesLocked,
                systemName: VideoPlayerActionButton.gestureLock.systemImage
            )

        case .playbackSpeed:
            switch state {
            case .began:
                let multiplier = Defaults[.VideoPlayer.Gesture.longPressSpeedMultiplier]
                guard let mediaSession = viewState.mediaSession, viewState.beginSpeedBoost(multiplier.rawValue) else { return }

                viewState.toastProxy.present(
                    Text(mediaSession.effectiveRate, format: .playbackRate),
                    systemName: "forward.fill"
                )

            case .ended, .cancelled:
                guard let originalRate = viewState.mediaSession?.endSpeedBoost() else { return }

                viewState.toastProxy.present(
                    Text(originalRate, format: .playbackRate),
                    systemName: "forward.fill"
                )

            default:
                break
            }
        }
    }
}
