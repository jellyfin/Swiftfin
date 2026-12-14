//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

enum DownloadState: String, Codable, SystemImageable {

    case notDownloaded
    case queued
    case downloading
    case paused
    case failed
    case completed

    enum Action: Displayable, Hashable, SystemImageable {

        case download
        case pause
        case resume
        case retry
        case delete

        var displayTitle: String {
            switch self {
            case .download:
                L10n.download
            case .pause:
                L10n.pause
            case .resume:
                L10n.resume
            case .retry:
                L10n.retry
            case .delete:
                L10n.delete
            }
        }

        var systemImage: String {
            switch self {
            case .download:
                "arrow.down"
            case .pause:
                "pause"
            case .resume:
                "play"
            case .retry:
                "arrow.clockwise"
            case .delete:
                "trash"
            }
        }
    }

    var actions: [Action] {
        switch self {
        case .notDownloaded:
            [.download]
        case .queued:
            [.pause, .delete]
        case .downloading:
            [.pause]
        case .paused:
            [.resume, .delete]
        case .failed:
            [.retry, .delete]
        case .completed:
            [.delete]
        }
    }

    var systemImage: String {
        switch self {
        case .notDownloaded, .downloading:
            "arrow.down.circle"
        case .queued:
            "clock"
        case .paused:
            "pause.circle"
        case .failed:
            "exclamationmark.circle"
        case .completed:
            "checkmark.circle"
        }
    }
}
