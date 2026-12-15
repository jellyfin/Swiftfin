//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import XCTest

/// Custom CA and client certificate checks against the local mTLS test proxy.
///
/// Needs `Tools/tls-test-proxy` running and a fresh app. Run it with `Tools/tls-test-proxy/ui-test.sh`.
/// Skipped unless `TLS_TEST` is set, so screenshot runs do not need the proxy.
final class TLSCertificateTests: XCTestCase {

    private let host = ProcessInfo.processInfo.environment["TLS_TEST_HOST"] ?? "localhost"

    private var caURL: String {
        "http://\(host):8930/ca.pem"
    }

    private var clientURL: String {
        "http://\(host):8930/client.p12"
    }

    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["TLS_TEST"] != nil, "Set TLS_TEST to run the certificate tests")
        continueAfterFailure = false
    }

    @MainActor
    private func launch() -> Robot {
        let app = XCUIApplication()
        app.launch()

        let robot = Robot(app: app)
        robot.tap(robot.button(L10n.connect))
        return robot
    }

    /// The playback tests start from the signed in app that testClientCertificate leaves behind.
    @MainActor
    private func launchSignedIn() throws -> Robot {
        let app = XCUIApplication()
        app.launch()

        let robot = Robot(app: app)

        guard robot.button(L10n.home).waitForExistence(timeout: 30) else {
            throw XCTSkip("Not signed in. Run testClientCertificate first.")
        }

        return robot
    }

    /// Ports with broken server certificates. Leaves nothing behind, each import of the CA is undone.
    @MainActor
    func testBrokenCertificates() {
        let robot = launch()

        robot.brokenServer("https://\(host):8922", expecting: "expired")
        robot.brokenServer("https://\(host):8923", expecting: "does not match")

        // The system refuses a certificate valid for more than 825 days before it looks at the CA, so importing cannot help
        robot.connectToServer("https://\(host):8924")
        robot.dismissCertificateAlert(containing: "refused by the system")
    }

    /// The CA and the client certificate for the mTLS port, then sign in.
    @MainActor
    func testClientCertificate() {
        let robot = launch()
        let app = robot.app

        XCTContext.runActivity(named: "Custom CA and client certificate") { _ in
            robot.connectToServer("https://\(host):8920")
            robot.answerCertificateAlert(containing: "not trusted")
            robot.importFromURL(caURL)
            // The CA is kept, the server still asks for a client certificate
            robot.waitForText(containing: "requires a client certificate")
            _ = robot.goBack()

            robot.connectToServer("https://\(host):8920")
            robot.answerCertificateAlert(containing: "requires a client certificate")
            robot.importFromURL(clientURL)

            // A wrong password asks again, without loading the file again
            robot.enterPassword("wrong")
            robot.waitForText(containing: L10n.certificatePasswordRetry)
            robot.enterPassword("jellyfin")
            // The file holds the client CA, which is not the CA of the server
            robot.answerTrustCA(containing: "Jellyfin Test Client CA", trust: false)

            robot.waitForText(containing: L10n.certificateSavedAndTested, timeout: 30)
            _ = robot.goBack()

            robot.connectToServer("https://\(host):8920")
        }

        XCTContext.runActivity(named: "Sign in") { _ in
            robot.tap(robot.largest(robot.buttons(containing: L10n.addUser)))
            robot.type("test", into: robot.waitFor(app.textFields[L10n.username]))
            robot.type("jellyfin", into: robot.waitFor(app.secureTextFields[L10n.password]))
            robot.tap(robot.button(L10n.signIn))
            robot.home()
        }
    }

    /// Both test movies with mpv, which loads media itself with the certificates.
    @MainActor
    func testPlaybackWithMPV() throws {
        let robot = try launchSignedIn()

        robot.selectPlayer(L10n.mpv)
        robot.playTestMovies()
    }

    /// Both test movies with AVPlayer, which loads media through the local proxy.
    @MainActor
    func testPlaybackWithAVPlayer() throws {
        let robot = try launchSignedIn()

        robot.selectPlayer(L10n.avPlayer)
        robot.playTestMovies()
    }

    /// Deleting the server removes the certificates of its addresses. It signs out, so it runs last.
    @MainActor
    func testRemoveServer() throws {
        let robot = try launchSignedIn()
        let app = robot.app

        robot.deleteServer()

        robot.tap(robot.button(L10n.connect))
        robot.connectToServer("https://\(host):8920")
        robot.answerCertificateAlert(containing: "not trusted")
        robot.waitFor(app.staticTexts[L10n.noCertificates])
        robot.waitFor(app.staticTexts[L10n.noClientCertificate])

        // One file with the client certificate and the server CA is enough
        robot.importFromURL("http://\(host):8930/client-with-ca.p12")
        robot.enterPassword("jellyfin")
        robot.answerTrustCA(containing: "Jellyfin Test Root CA", trust: true)
        robot.waitForText(containing: L10n.certificateSavedAndTested, timeout: 30)
        robot.waitFor(app.staticTexts["Jellyfin Test Root CA"])
    }

    #if os(iOS)
    /// The client certificate and the CA again, this time from the system file picker.
    @MainActor
    func testImportFromFile() throws {
        let robot = try launchSignedIn()

        robot.openCertificates(of: "\(host):8920")

        robot.removeCertificate("jellyfin-ios-test")
        robot.importFromFile("client.p12")
        robot.enterPassword("jellyfin")
        robot.answerTrustCA(containing: "Jellyfin Test Client CA", trust: false)
        robot.waitForText(containing: L10n.certificateSavedAndTested, timeout: 30)
        robot.waitFor(robot.buttons(containing: "jellyfin-ios-test").firstMatch)

        robot.removeCertificate("Jellyfin Test Root CA")
        robot.importFromFile("ca.pem")
        robot.waitForText(containing: L10n.certificateSavedAndTested, timeout: 30)
        robot.waitFor(robot.buttons(containing: "Jellyfin Test Root CA").firstMatch)
    }
    #endif
}

@MainActor
private extension Robot {

    func connectToServer(_ url: String) {
        let field = waitFor(app.textFields[L10n.url])

        #if os(tvOS)
        // The field keeps the last address. Typing adds to it, so delete it first.
        let value = field.value as? String ?? ""

        if value != url {
            let old = value == L10n.url ? "" : value
            type(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + url, into: field)
        }
        #else
        field.tap()

        if let value = field.value as? String, !value.isEmpty, value != L10n.url {
            field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: value.count))
        }

        field.typeText(url)
        #endif

        // Two Connect buttons can remain visible. Submit the one nearest the URL field.
        let center = CGPoint(x: field.frame.midX, y: field.frame.midY)

        let connect = buttons(labeled: L10n.connect)
            .allElementsBoundByIndex
            .filter(\.isUsable)
            .min { hypot($0.frame.midX - center.x, $0.frame.midY - center.y) < hypot($1.frame.midX - center.x, $1.frame.midY - center.y) }

        guard let connect else {
            XCTFail("Missing Connect button beside the server URL")
            return
        }

        tap(connect)
    }

    func answerCertificateAlert(containing text: String) {
        let alert = waitFor(app.alerts.firstMatch, timeout: 30)

        waitFor(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch)
        tap(alert.buttons[L10n.importCertificate].firstMatch)
        waitFor(button(L10n.importFromURL))
    }

    /// Switch user → the server menu → Edit Server → Delete.
    func deleteServer() {
        #if os(tvOS)
        selectTab(L10n.settings)
        #else
        home()
        tap(button(L10n.settings))
        #endif

        // The row reads "Server, <name>"
        let prefix = "\(L10n.server), "
        let name = String(waitFor(buttons(containing: prefix).firstMatch).label.dropFirst(prefix.count))

        tap(button(L10n.switchUser))

        #if os(tvOS)
        // The server menu and its options are not buttons on tvOS
        tap(app.staticTexts[name].firstMatch)
        selectInList(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", L10n.editServer)).firstMatch)
        #else
        tap(buttons(containing: name).firstMatch)
        tap(button(L10n.editServer))
        #endif

        let delete = buttons(labeled: L10n.delete).firstMatch
        reveal(delete)
        tap(delete)
        tap(app.alerts.buttons[L10n.delete].firstMatch)
    }

    func dismissCertificateAlert(containing text: String) {
        let alert = waitFor(app.alerts.firstMatch, timeout: 30)

        waitFor(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch)
        XCTAssertFalse(alert.buttons[L10n.importCertificate].exists, "Importing a certificate cannot fix this")
        tap(alert.buttons[L10n.ok].firstMatch)
    }

    /// The alert that offers the CA certificates of a client certificate file.
    func answerTrustCA(containing subject: String, trust: Bool) {
        let alert = waitFor(app.alerts.firstMatch, timeout: 20)

        waitFor(alert.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", subject)).firstMatch)
        tap(alert.buttons[trust ? L10n.trust : L10n.skip].firstMatch)
    }

    func enterPassword(_ password: String) {
        enter(password, into: waitFor(app.alerts.secureTextFields.firstMatch))
        tap(app.alerts.buttons[L10n.add].firstMatch)
    }

    func importFromURL(_ url: String) {
        tap(button(L10n.importFromURL))

        enter(url, into: waitFor(app.alerts.textFields.firstMatch))
        tap(app.alerts.buttons[L10n.download].firstMatch)
    }

    /// Text in an alert field. On tvOS the field opens the full screen keyboard.
    func enter(_ text: String, into field: XCUIElement) {
        #if os(tvOS)
        type(text, into: field)
        #else
        field.tap()
        field.typeText(text)
        #endif
    }

    func brokenServer(_ url: String, expecting text: String) {
        connectToServer(url)
        answerCertificateAlert(containing: "not trusted")
        importFromURL(caURL)
        waitForText(containing: text, timeout: 30)

        // The failed import was undone
        waitFor(app.staticTexts[L10n.noCertificates])
        _ = goBack()
    }

    #if os(iOS)
    /// Settings → Server → Certificates → the address.
    func openCertificates(of address: String) {
        home()
        tap(button(L10n.settings))
        tap(buttons(containing: L10n.server).firstMatch)

        let certificates = buttons(labeled: L10n.certificates).firstMatch
        reveal(certificates)
        tap(certificates)
        tap(buttons(containing: address).firstMatch)
        waitFor(button(L10n.importFromFile))
    }

    /// Does nothing when the certificate is not there, for example after a failed run.
    func removeCertificate(_ subject: String) {
        let row = buttons(containing: subject).firstMatch

        guard row.waitForExistence(timeout: 5) else { return }

        tap(row)
        tap(app.buttons[L10n.removeCertificate].firstMatch)
        XCTAssertTrue(waitForDisappearance(row, timeout: 10), "\(subject) was not removed")
    }

    /// ui-test.sh puts the file in the Documents folder of the app, where the picker opens.
    func importFromFile(_ name: String) {
        tap(button(L10n.importFromFile))

        let file = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", (name as NSString).deletingPathExtension))
            .matching(NSPredicate(format: "elementType IN %@", [XCUIElement.ElementType.cell, .button, .staticText].map(\.rawValue)))
            .firstMatch

        guard file.waitForExistence(timeout: 20) else {
            let tree = XCTAttachment(string: app.debugDescription)
            tree.lifetime = .keepAlways
            XCTContext.runActivity(named: "Screen tree") { $0.add(tree) }
            print(app.debugDescription)
            XCTFail("Missing \(name) in the file picker")
            return
        }

        file.tap()
    }
    #endif

    var caURL: String {
        "http://\(ProcessInfo.processInfo.environment["TLS_TEST_HOST"] ?? "localhost"):8930/ca.pem"
    }

    func waitForText(containing text: String, timeout: TimeInterval = 20) {
        waitFor(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS[c] %@", text)).firstMatch,
            timeout: timeout
        )
    }

    /// Plays both test movies from the home screen. check-log.sh then shows the media requests of each player.
    func playTestMovies() {
        for movie in ["TLS Test H264", "TLS Test HEVC"] {
            home()
            item(movie).play().waitForPlaybackProgress(movie)

            if closePlayer() {
                // Back from the movie page
                _ = goBack()
            }
        }
    }

    /// While a video plays the app never goes idle. A tap on an element waits for idle first,
    /// so the controls are hidden again when it lands. A tap on a screen point does not wait,
    /// so tap the point where the close button is, right after the controls are shown.
    /// Returns false when the app was restarted instead, it then shows the home screen.
    @discardableResult
    func closePlayer() -> Bool {
        #if os(tvOS)
        // The first Menu hides the controls, the next one leaves the player. A busy simulator can miss a press.
        // The movie page stays in the tree below the player, so check where the focus is.
        for _ in 0 ..< 6 {
            let label = focusedLabel

            XCTContext.runActivity(named: "Focus: \(label ?? "none")") { _ in }

            if label == L10n.play {
                return true
            }

            XCUIRemote.shared.press(.menu)
            sleep(2)
        }

        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.lifetime = .keepAlways
        XCTContext.runActivity(named: "Player did not close") { $0.add(screenshot) }
        XCTFail("The player did not close")
        return false
        #else
        let close = button("closePlayerButton")
        let origin = app.coordinate(withNormalizedOffset: .zero)

        for _ in 0 ..< 3 {
            // The button stays in the view tree while the controls are hidden
            guard close.waitForExistence(timeout: 3) else { return true }

            let frame = close.frame

            if !close.isHittable {
                // Show the controls
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.3)).tap()
            }
            origin.withOffset(CGVector(dx: frame.midX, dy: frame.midY)).tap()

            if waitForDisappearance(close, timeout: 10) {
                return true
            }
        }

        // The app is not at fault when the test cannot reach the button, so carry on from a restart
        XCTContext.runActivity(named: "Close button not reached, restarting the app") { _ in
            app.terminate()
            app.launch()
            waitFor(button(L10n.home), timeout: 30)
        }

        return false
        #endif
    }

    func waitForDisappearance(_ element: XCUIElement, timeout: TimeInterval) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter.wait(for: [gone], timeout: timeout) == .completed
    }

    /// Settings → Advanced → Video Player → Player.
    func selectPlayer(_ player: String) {
        #if os(tvOS)
        selectTab(L10n.settings)
        #else
        home()
        tap(button(L10n.settings))
        #endif

        let advanced = buttons(labeled: L10n.advanced).firstMatch
        reveal(advanced)
        tap(advanced)

        let videoPlayer = buttons(labeled: L10n.videoPlayer).firstMatch
        reveal(videoPlayer)
        tap(videoPlayer)

        #if os(tvOS)
        // The picker is a menu row. Focus moves to the row that holds its title.
        selectInList(app.staticTexts[L10n.player].firstMatch)
        #else
        // The picker is a menu button labeled with its title and value
        tap(buttons(containing: L10n.player).firstMatch)
        #endif
        #if os(tvOS)
        // The menu options are not buttons on tvOS
        selectInList(app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", player)).firstMatch)
        #else
        tap(app.buttons[player].firstMatch)
        #endif

        // Back to the top of Settings
        _ = goBack().goBack()

        #if os(iOS)
        tap(button(L10n.close))
        #endif
    }

    #if os(tvOS)
    /// Moves the focus up or down to the element, then presses Select.
    /// Containers report focus too, so this compares with the innermost focused element.
    func selectInList(_ element: XCUIElement) {
        guard element.waitForExistence(timeout: 20) else {
            // Keep the screen tree, to see what the test should look for
            let tree = XCTAttachment(string: app.debugDescription)
            tree.lifetime = .keepAlways
            XCTContext.runActivity(named: "Screen tree") { $0.add(tree) }
            print(app.debugDescription)
            XCTFail("Missing \(element)")
            return
        }

        for _ in 0 ..< 15 {
            let focused = snapshotElements().last(where: \.hasFocus)?.frame ?? .zero
            let target = element.frame

            if focused.contains(CGPoint(x: target.midX, y: target.midY)) {
                XCUIRemote.shared.press(.select)
                sleep(1)
                return
            }

            XCUIRemote.shared.press(focused.midY < target.midY ? .down : .up)
            sleep(1)
        }

        XCTFail("Unable to focus \(element)")
    }
    #endif

    /// Fails unless the elapsed time moves past a few seconds, which means media is loading.
    func waitForPlaybackProgress(_ movie: String) {
        let deadline = Date().addingTimeInterval(60)

        while Date() < deadline {
            #if os(tvOS)
            // Read the tree once, the hierarchy is slow to query while a video plays
            let elapsed = snapshotElements().first { $0.identifier == "playbackElapsedTime" }?.label

            if elapsed == nil {
                // Up shows the controls
                XCUIRemote.shared.press(.up)
            }
            #else
            let element = app.staticTexts["playbackElapsedTime"].firstMatch
            let elapsed = element.exists ? element.label : nil

            if elapsed == nil {
                // The player hides its controls, a tap shows them again
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.3)).tap()
            }
            #endif

            if let elapsed, seconds(elapsed) >= 3 {
                return
            }

            sleep(2)
        }

        XCTFail("\(movie) did not play")
    }

    private func seconds(_ timestamp: String) -> Double {
        timestamp
            .split(separator: ":")
            .compactMap { Double($0) }
            .reduce(0) { $0 * 60 + $1 }
    }
}

private extension XCUIElement {

    /// A button the test can press. iOS keeps hidden buttons in the tree, tvOS reports none as hittable.
    var isUsable: Bool {
        #if os(tvOS)
        frame.width > 0
        #else
        isHittable
        #endif
    }
}
