//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

// swiftc Shared/Views/VideoPlayer/Container/VideoPlayerFoldLayout.swift Tools/DuoChecks/main.swift -o /tmp/check && /tmp/check

import Foundation

typealias Fold = VideoPlayerFoldLayout
var count = 0
for (width, height) in [(466, 678), (678, 466), (951, 678), (678, 951)] {
    let bounds = CGRect(x: 0, y: 0, width: width, height: height)
    precondition(Fold.make(bounds: bounds, divisions: []) == .none)
    count += 1
    for vertical in [true, false] {
        for delta in [-12, 0, 12] {
            let crease = vertical
                ? CGRect(x: bounds.midX - 10 + CGFloat(delta), y: 0, width: 20, height: bounds.height)
                : CGRect(x: 0, y: bounds.midY - 10 + CGFloat(delta), width: bounds.width, height: 20)
            precondition(Fold.make(bounds: bounds, divisions: [.init(frame: crease, isActive: false)]) == .none)
            count += 1
            let layout = Fold.make(bounds: bounds, divisions: [.init(frame: crease, isActive: true)])
            if vertical && width < 540 {
                precondition(layout == .none)
                continue
            }
            guard let video = layout.videoFrame, let controls = layout.controlsFrame else { fatalError("No split") }

            for rect in [video, controls] {
                precondition(bounds.contains(rect) && rect.intersection(crease).isEmpty)
            }
            precondition(video.intersection(controls).isEmpty)
            if vertical {
                precondition(video.width >= controls.width)
            } else {
                precondition(video.maxY <= controls.minY)
            }
            let mapped = Fold.videoPoint(
                fromControls: CGPoint(x: controls.width / 2, y: controls.height / 2),
                controlsSize: controls.size,
                videoSize: video.size
            )
            precondition(mapped == CGPoint(x: video.width / 2, y: video.height / 2))
            count += 1
        }
    }
}

print("Passed \(count) fold geometry cases")
