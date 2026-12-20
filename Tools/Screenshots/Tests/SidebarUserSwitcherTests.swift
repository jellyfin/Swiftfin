//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

#if os(tvOS)
import XCTest

final class SidebarUserSwitcherTests: XCTestCase {

    override func setUp() {
        continueAfterFailure = false
    }

    @MainActor
    func testSwitchUserFromSidebar() throws {
        let server = try XCTUnwrap(ProcessInfo.processInfo.environment["SWIFTFIN_TEST_SERVER"])
        let app = XCUIApplication()
        app.launch()

        let robot = Robot(app: app)

        robot.signIn(to: server, username: "alice", password: "test")
        _ = robot.switchUser()
        robot.addUser(username: "bob")

        let switcher = app.descendants(matching: .any)["sidebarUserSwitcher"].firstMatch
        robot.waitFor(switcher)

        for _ in 0 ..< 6 where switcher.frame.width < 10 {
            XCUIRemote.shared.press(.menu)
            sleep(2)
        }

        robot.waitFor(switcher.staticTexts["bob"])

        func isHeaderFocused() -> Bool {
            let focused = robot.focusedElement.frame
            return focused.contains(switcher.frame) && focused.height < switcher.frame.height * 3
        }

        for _ in 0 ..< 6 where !isHeaderFocused() {
            XCUIRemote.shared.press(.up)
        }

        XCTAssertTrue(isHeaderFocused(), "Focused: \(robot.focusedElement.debugDescription)")
        XCUIRemote.shared.press(.select)

        robot.waitFor(app.descendants(matching: .any)["alice"].firstMatch)
        XCUIRemote.shared.press(.select)

        robot.waitFor(switcher.staticTexts["alice"])
        XCTAssertFalse(switcher.staticTexts["bob"].exists)
    }
}
#endif
