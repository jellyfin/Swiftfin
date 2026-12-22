//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI

/// Spotify-inspired circular download state & progress ring.
struct DownloadStatusRing: View {

    @AppTheme
    private var theme

    let state: DownloadTaskState?
    let liveProgress: DownloadTransferProgress?
    let isPinned: Bool
    let size: CGFloat
    let animateProgress: Bool

    init(
        state: DownloadTaskState?,
        liveProgress: DownloadTransferProgress? = nil,
        isPinned: Bool = false,
        size: CGFloat = 24,
        animateProgress: Bool = true
    ) {
        self.state = state
        self.liveProgress = liveProgress
        self.isPinned = isPinned
        self.size = size
        self.animateProgress = animateProgress
    }

    @ContentBuilder
    var body: some View {
        ZStack {
            switch state {
            case nil:
                Image(systemName: "arrow.down.circle")
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(.primary)

            case .queued:
                Circle()
                    .strokeBorder(Color.secondary.opacity(0.45), style: StrokeStyle(lineWidth: 2, dash: [3, 2]))
                Image(systemName: "arrow.down")
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.secondary)

            case let .waiting(reason):
                Circle()
                    .strokeBorder(Color.orange.opacity(0.7), lineWidth: 2)
                Image(systemName: reason.systemImage)
                    .font(.system(size: size * 0.42, weight: .semibold))
                    .foregroundStyle(.orange)

            case let .downloading(fallbackProgress, _, _):
                let displayProgress = liveProgress?.progress ?? fallbackProgress
                Circle()
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: max(0.05, displayProgress))
                    .stroke(
                        theme.accentColor,
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(animateProgress ? .linear(duration: 0.25) : nil, value: displayProgress)
                Image(systemName: "pause.fill")
                    .font(.system(size: size * 0.36, weight: .bold))
                    .foregroundStyle(theme.accentColor)

            case let .paused(progress, _, _):
                Circle()
                    .stroke(Color.secondary.opacity(0.25), lineWidth: 2.5)
                Circle()
                    .trim(from: 0, to: max(0.02, progress))
                    .stroke(
                        Color.secondary,
                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                Image(systemName: "play.fill")
                    .font(.system(size: size * 0.36, weight: .bold))
                    .foregroundStyle(.secondary)
                    .offset(x: size * 0.03)

            case .processing:
                ProgressView()
                    .controlSize(.small)

            case .completed:
                Circle()
                    .fill(theme.accentColor)
                Image(systemName: isPinned ? "pin.fill" : "checkmark")
                    .font(.system(size: size * 0.46, weight: .bold))
                    .foregroundStyle(theme.accentColor.overlayColor)

            case .missing, .failed:
                Circle()
                    .strokeBorder(Color.red, lineWidth: 2)
                Image(systemName: "exclamationmark")
                    .font(.system(size: size * 0.46, weight: .bold))
                    .foregroundStyle(.red)
            }
        }
        .frame(width: size, height: size)
        .accessibilityLabel(accessibilityLabel)
    }

    private var accessibilityLabel: String {
        state?.statusDisplayTitle ?? L10n.download
    }
}
