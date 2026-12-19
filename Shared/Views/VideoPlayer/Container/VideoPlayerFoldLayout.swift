//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// Where the video and the playback controls go on an iPhone Duo's inner
/// screen, from its division region (iOS 27.1).
///
/// Half open, the crease is an active division region: held like a laptop
/// it runs side to side, and the video keeps above it with the controls
/// below; held like a book it runs top to bottom, and the video takes the
/// wider half with the controls in the other. Nothing a finger uses sits
/// on the crease. Fully open the region is inactive and the player spans
/// it as it always did; closed, on any other device or an older iOS there
/// is no region, and the player is unchanged.
///
/// Layout reads the region, never the hinge angle. Pure geometry: the
/// container moves the same player and controls views, so playback is
/// never rebuilt as the posture changes.
enum VideoPlayerFoldLayout: Equatable {

    /// A division region as the view sees it, in the view's coordinates.
    struct Division: Equatable {

        let frame: CGRect
        let isActive: Bool

        init(frame: CGRect, isActive: Bool) {
            self.frame = frame
            self.isActive = isActive
        }
    }

    /// The player spans the view.
    case none
    /// Held like a laptop: the video above the crease, controls below.
    case laptop(video: CGRect, crease: CGRect, controls: CGRect)
    /// Held like a book: the video in one half, controls in the other.
    case book(video: CGRect, crease: CGRect, controls: CGRect)

    /// The least height the video keeps above a laptop's crease.
    static let minimumLaptopVideoHeight: CGFloat = 120
    /// The least height the controls get below a laptop's crease.
    static let minimumLaptopControlsHeight: CGFloat = 120
    /// The least width either half of a book gets; narrower, the fold sits
    /// near an edge and the player lays out as if there were none.
    static let minimumBookHalfWidth: CGFloat = 240
    /// Slack for a region that stops a rounding short of the view's edges.
    static let edgeTolerance: CGFloat = 1

    var isSplit: Bool { self != .none }

    var videoFrame: CGRect? {
        switch self {
        case .none: nil
        case let .laptop(video, _, _), let .book(video, _, _): video
        }
    }

    var controlsFrame: CGRect? {
        switch self {
        case .none: nil
        case let .laptop(_, _, controls), let .book(_, _, controls): controls
        }
    }

    var creaseFrame: CGRect? {
        switch self {
        case .none: nil
        case let .laptop(_, crease, _), let .book(_, crease, _): crease
        }
    }

    /// The layout for a view with `bounds` that `divisions` cross.
    static func make(bounds: CGRect, divisions: [Division]) -> VideoPlayerFoldLayout {
        guard bounds.width > 0, bounds.height > 0 else { return .none }

        let active = divisions
            .filter(\.isActive)
            .map { bounds.intersection($0.frame) }
            .filter { !$0.isNull && !$0.isEmpty }

        for crease in active {
            if crease.width > crease.height, let layout = laptop(bounds: bounds, crease: crease) {
                return layout
            }
            if crease.height > crease.width, let layout = book(bounds: bounds, crease: crease) {
                return layout
            }
        }

        return .none
    }

    private static func laptop(bounds: CGRect, crease: CGRect) -> VideoPlayerFoldLayout? {
        guard crease.minX <= bounds.minX + edgeTolerance,
              crease.maxX >= bounds.maxX - edgeTolerance else { return nil }

        let upper = (crease.minY - bounds.minY).rounded(.down)
        let lower = (bounds.maxY - crease.maxY).rounded(.down)
        guard upper >= minimumLaptopVideoHeight, lower >= minimumLaptopControlsHeight else { return nil }

        let video = CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: upper)
        let controls = CGRect(x: bounds.minX, y: bounds.maxY - lower, width: bounds.width, height: lower)
        let creaseFrame = CGRect(x: bounds.minX, y: video.maxY, width: bounds.width, height: controls.minY - video.maxY)
        return .laptop(video: video, crease: creaseFrame, controls: controls)
    }

    private static func book(bounds: CGRect, crease: CGRect) -> VideoPlayerFoldLayout? {
        guard crease.minY <= bounds.minY + edgeTolerance,
              crease.maxY >= bounds.maxY - edgeTolerance else { return nil }

        let leading = (crease.minX - bounds.minX).rounded(.down)
        let trailing = (bounds.maxX - crease.maxX).rounded(.down)
        guard leading >= minimumBookHalfWidth, trailing >= minimumBookHalfWidth else { return nil }

        let left = CGRect(x: bounds.minX, y: bounds.minY, width: leading, height: bounds.height)
        let right = CGRect(x: bounds.maxX - trailing, y: bounds.minY, width: trailing, height: bounds.height)
        let creaseFrame = CGRect(x: left.maxX, y: bounds.minY, width: right.minX - left.maxX, height: bounds.height)

        // The video takes the wider half; on a tie, the left one.
        return trailing > leading ?
            .book(video: right, crease: creaseFrame, controls: left) :
            .book(video: left, crease: creaseFrame, controls: right)
    }

    /// How far `frame` sits in from each of `bounds`' edges.
    static func insets(of frame: CGRect?, in bounds: CGRect) -> (top: CGFloat, left: CGFloat, bottom: CGFloat, right: CGFloat) {
        guard let frame else { return (0, 0, 0, 0) }

        return (
            frame.minY - bounds.minY,
            frame.minX - bounds.minX,
            bounds.maxY - frame.maxY,
            bounds.maxX - frame.maxX
        )
    }

    /// A point in the controls' coordinates, as the same place in the
    /// video's: the controls stand for the video, scaled to it.
    static func videoPoint(fromControls point: CGPoint, controlsSize: CGSize, videoSize: CGSize) -> CGPoint {
        guard controlsSize.width > 0, controlsSize.height > 0 else { return point }

        return CGPoint(
            x: point.x * videoSize.width / controlsSize.width,
            y: point.y * videoSize.height / controlsSize.height
        )
    }
}
