//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

@main
struct SwiftfinApp: App {

    @NSApplicationDelegateAdaptor(DesktopAppDelegate.self)
    private var appDelegate
    @State
    private var catalog = Catalog()
    @State
    private var playerWindow = PlayerWindow()

    private var isTesting: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["SWIFTFIN_TEST_HOST"] == "1"
        #else
        false
        #endif
    }

    var body: some Scene {
        Window("Swiftfin", id: "catalog") {
            if !isTesting {
                CatalogBrowser(catalog: catalog, play: openPlayer, openFile: openFile, disconnect: disconnect)
                    .frame(minWidth: 620, minHeight: 470)
                    .task {
                        appDelegate.finishPlayback = { [playerWindow, catalog] in
                            await playerWindow.finish(signOuts: catalog.pendingSignOuts)
                        }
                    }
            }
        }
        .defaultSize(width: 1140, height: 800)
        .commands {
            CommandGroup(after: .newItem) {
                Button(MacText.tr("Ouvrir une vidéo…"), action: openFile)
                    .keyboardShortcut("o")
            }
        }

        Settings {
            PlaybackSettings()
        }
    }

    private func openPlayer(_ request: PlaybackRequest) {
        let revision = catalog.revision
        playerWindow.present(request) {
            if catalog.revision == revision {
                catalog.playbackRevision = UUID()
            }
        }
    }

    private func disconnect(_ pendingPlayback: Task<Void, Never>?) throws {
        try catalog.disconnect(after: playerWindow.closePlayback(), pendingPlayback: pendingPlayback)
    }

    private func openFile() {
        let picker = NSOpenPanel()
        picker.title = MacText.tr("Ouvrir une vidéo")
        picker.allowedContentTypes = [.movie, .audiovisualContent]
        picker.canChooseDirectories = false
        picker.begin { response in
            guard response == .OK, let url = picker.url else { return }

            openPlayer(PlaybackRequest(title: url.deletingPathExtension().lastPathComponent, url: url))
        }
    }
}

@MainActor
private final class DesktopAppDelegate: NSObject, NSApplicationDelegate {

    var finishPlayback: (() async -> Void)?
    private var terminating = false

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let finishPlayback else { return .terminateNow }
        guard !terminating else { return .terminateLater }

        terminating = true
        Task {
            await finishPlayback()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

@MainActor
private final class PlayerWindow: NSWindowController, NSWindowDelegate {

    private let engine = PlaybackEngine()
    init() {
        super.init(window: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        nil
    }

    func present(_ request: PlaybackRequest, saved: @escaping () -> Void) {
        let view = DesktopPlayer(request: request, engine: engine, saved: saved)
        if let window, let host = window.contentViewController as? NSHostingController<DesktopPlayer> {
            host.rootView = view
        } else {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 1080, height: 670),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.identifier = NSUserInterfaceItemIdentifier("player")
            window.contentViewController = NSHostingController(rootView: view)
            window.setContentSize(NSSize(width: 1080, height: 670))
            window.contentMinSize = NSSize(width: 480, height: 300)
            window.collectionBehavior = [.fullScreenPrimary]
            window.isRestorable = false
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.center()
            self.window = window
        }

        window?.title = request.title
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        engine.closeCurrent()
        window?.contentViewController = nil
        window = nil
    }

    func closePlayback() -> Task<Void, Never>? {
        window?.close()
        engine.closeCurrent()
        return engine.pendingReports
    }

    func finish(signOuts: [Task<Void, Never>]) async {
        let reports = closePlayback()
        let completion = Task {
            await reports?.value
            for signOut in signOuts {
                await signOut.value
            }
        }
        let timeout = signOuts.isEmpty ? .seconds(3) : Catalog.signOutCleanupTimeout + .seconds(2)
        await PlaybackReporting.wait(for: completion, timeout: timeout)
    }
}

private struct PlaybackSettings: View {

    @AppStorage("automaticPlayerControls")
    private var automaticControls = true
    @AppStorage("seekInterval")
    private var seekInterval = 10

    @ContentBuilder
    var body: some View {
        Form {
            Section(MacText.tr("Lecture")) {
                Toggle(MacText.tr("Masquer les commandes pendant la lecture"), isOn: $automaticControls)
                Picker(MacText.tr("Saut avant et arrière"), selection: $seekInterval) {
                    Text(MacText.tr("5 secondes")).tag(5)
                    Text(MacText.tr("10 secondes")).tag(10)
                    Text(MacText.tr("30 secondes")).tag(30)
                }
            }

            Section(MacText.tr("Raccourcis du lecteur")) {
                LabeledContent(MacText.tr("Lecture ou pause"), value: MacText.tr("Espace"))
                LabeledContent(MacText.tr("Reculer ou avancer"), value: "←  /  →")
                LabeledContent(MacText.tr("Plein écran"), value: MacText.tr("Double-clic  /  ⌃⌘F"))
                LabeledContent(MacText.tr("Quitter le plein écran"), value: MacText.tr("Échap"))
            }
        }
        .formStyle(.grouped)
        .frame(width: 470)
        .padding(.bottom, 12)
    }
}
