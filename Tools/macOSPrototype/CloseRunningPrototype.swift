//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import AppKit

let bundleURL = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath()
if let identifier = Bundle(url: bundleURL)?.bundleIdentifier {
    let running = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).filter {
        $0.bundleURL?.resolvingSymlinksInPath().path == bundleURL.path
    }
    for app in running {
        app.terminate()
    }
    let deadline = Date().addingTimeInterval(20)
    while running.contains(where: { !$0.isTerminated }), Date() < deadline {
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
    }
    if running.contains(where: { !$0.isTerminated }) {
        FileHandle.standardError.write(Data("Swiftfin did not quit. Close it before launching the new build.\n".utf8))
        exit(EXIT_FAILURE)
    }
}
