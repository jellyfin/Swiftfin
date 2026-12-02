//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import AppKit
import AVFoundation
import SwiftUI

struct DesktopPlayer: View {

    let request: PlaybackRequest
    let engine: PlaybackEngine
    let saved: () -> Void

    @AppStorage("automaticPlayerControls")
    private var automaticControls = true
    @AppStorage("seekInterval")
    private var seekInterval = 10
    @Environment(\.accessibilityReduceMotion)
    private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled)
    private var voiceOver
    @State
    private var window = WindowReference()
    @State
    private var fullScreen = false
    @State
    private var visible = true
    @State
    private var controlsHovered = false
    @FocusState
    private var controlFocus: ControlFocus?
    @State
    private var lastInteraction = ContinuousClock.now
    @State
    private var scrubPosition: Double?
    @State
    private var volume: Float = 0.8
    @State
    private var muted = false
    @State
    private var speed: Float = 1
    @State
    private var fillsVideo = false
    @State
    private var switchedRequest: PlaybackRequest?
    @State
    private var switchAutoplays = true
    @State
    private var preparingStream = false
    @State
    private var streamError = false
    @State
    private var streamTask: Task<Void, Never>?

    private var currentRequest: PlaybackRequest {
        switchedRequest ?? request
    }

    @ContentBuilder
    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black
            MovieSurface(player: engine.player, fillsVideo: fillsVideo)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
            Color.clear
                .contentShape(.rect)
                .focusable()
                .focusEffectDisabled()
                .focused($controlFocus, equals: .video)
                .onTapGesture { controlFocus = .video }
                .highPriorityGesture(TapGesture(count: 2).onEnded {
                    controlFocus = .video
                    toggleFullScreen()
                })
                .accessibilityHidden(true)

            if engine.failed {
                ContentUnavailableView {
                    Label(MacText.tr("Impossible de lire la vidéo"), systemImage: "exclamationmark.triangle")
                } description: {
                    Text(MacText.tr("Vérifiez le flux Jellyfin ou essayez un autre fichier."))
                } actions: {
                    Button(MacText.tr("Réessayer"), action: retryPlayback)
                    .buttonStyle(.glass)
                    .disabled(preparingStream)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, 96)
            } else if engine.buffering {
                ProgressView()
                    .controlSize(.large)
                    .padding(22)
                    .background(.regularMaterial, in: Circle())
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel(MacText.tr("Mise en mémoire tampon"))
                    .allowsHitTesting(false)
            }

            playerControls
                .padding(.horizontal, 22)
                .padding(.bottom, 24)
                .opacity(visible ? 1 : 0)
                .allowsHitTesting(visible)
                .accessibilityHidden(!visible)
        }
        .background(WindowEvents(
            attach: { attached in
                window.value = attached
                fullScreen = attached.styleMask.contains(.fullScreen)
            },
            keyDown: handleKey
        ))
        .defaultFocus($controlFocus, .video)
        .onContinuousHover { phase in
            if case .active = phase {
                showControls()
            }
        }
        .onChange(of: automaticControls) { showControls() }
        .onChange(of: engine.wantsToPlay) { showControls() }
        .onChange(of: engine.failed) { showControls() }
        .onChange(of: voiceOver) { showControls() }
        .onChange(of: speed) { engine.setSpeed(speed) }
        .onChange(of: request.id) {
            streamTask?.cancel()
            preparingStream = false
            streamError = false
            switchedRequest = nil
        }
        .onDisappear { streamTask?.cancel() }
        .alert(
            engine.failed ? MacText.tr("Impossible de lire la vidéo") : MacText.tr("Impossible de changer de piste"),
            isPresented: $streamError
        ) {
            Button(MacText.tr("OK"), role: .cancel) {}
        } message: {
            Text(MacText.tr("Jellyfin n’a pas préparé le nouveau flux."))
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEnterFullScreenNotification)) { event in
            guard (event.object as? NSWindow) === window.value else { return }

            fullScreen = true
            showControls()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didExitFullScreenNotification)) { event in
            guard (event.object as? NSWindow) === window.value else { return }

            fullScreen = false
            showControls()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { event in
            if let item = event.object as? AVPlayerItem {
                engine.didReachEnd(item)
            }
        }
        .task(id: currentRequest.id) {
            await runPlayback(currentRequest, autoplay: switchedRequest == nil || switchAutoplays)
        }
        .task(id: autoHide) {
            guard autoHide else { return }

            repeat {
                try? await Task.sleep(until: lastInteraction + .seconds(3), clock: .continuous)
                guard !Task.isCancelled else { return }
            } while ContinuousClock.now < lastInteraction + .seconds(3)

            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                visible = false
            }
        }
        .environment(\.colorScheme, .dark)
    }

    @ContentBuilder
    private var playerControls: some View {
        VStack(spacing: 8) {
            timeLine
            HStack(spacing: 0) {
                HStack(spacing: 7) {
                    playerButton(muted ? MacText.tr("Activer le son") : MacText.tr("Couper le son"), icon: volumeIcon) {
                        muted.toggle()
                        engine.player.isMuted = muted
                    }

                    Slider(value: $volume, in: 0 ... 1)
                        .controlSize(.small)
                        .focused($controlFocus, equals: .volume)
                        .frame(maxWidth: 75)
                        .accessibilityLabel(MacText.tr("Volume"))
                        .onChange(of: volume) {
                            engine.player.volume = volume
                            if muted {
                                muted = false
                                engine.player.isMuted = false
                            }
                        }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                HStack(spacing: 6) {
                    playerButton(MacText.format("Reculer de %lld secondes", seekInterval), icon: "gobackward.\(seekInterval)") {
                        engine.seek(to: engine.position - Double(seekInterval))
                    }
                    .disabled(engine.duration <= 0)

                    playerButton(
                        engine.hasEnded ? MacText.tr("Relire") : (engine.wantsToPlay ? MacText.tr("Pause") : MacText.tr("Lecture")),
                        icon: engine.hasEnded ? "arrow.counterclockwise" : (engine.wantsToPlay ? "pause.fill" : "play.fill"),
                        prominent: true,
                        keyboardID: "play-pause",
                        action: engine.togglePlayback
                    )
                    .disabled(engine.failed)

                    playerButton(MacText.format("Avancer de %lld secondes", seekInterval), icon: "goforward.\(seekInterval)") {
                        engine.seek(to: engine.position + Double(seekInterval))
                    }
                    .disabled(engine.duration <= 0)
                }

                HStack(spacing: 6) {
                    tracksMenu
                    playbackMenu

                    playerButton(
                        fullScreen ? MacText.tr("Quitter le plein écran") : MacText.tr("Plein écran"),
                        icon: fullScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                        action: toggleFullScreen
                    )
                    .accessibilityIdentifier("player-fullscreen")
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .frame(maxWidth: 690)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
        .onHover { hovering in
            controlsHovered = hovering
            showControls()
        }
    }

    @ContentBuilder
    private var timeLine: some View {
        HStack(spacing: 11) {
            Text(timestamp(scrubPosition ?? engine.position))
                .frame(minWidth: 42, alignment: .leading)
                .accessibilityLabel(MacText.tr("Temps écoulé"))
                .accessibilityValue(timestamp(scrubPosition ?? engine.position))

            Slider(
                value: Binding(
                    get: { min(scrubPosition ?? engine.position, engine.duration) },
                    set: { value in
                        if scrubPosition != nil {
                            scrubPosition = value
                        } else {
                            engine.seek(to: value)
                        }
                    }
                ),
                in: 0 ... max(engine.duration, 1),
                onEditingChanged: { editing in
                    if editing {
                        scrubPosition = engine.position
                    } else if let value = scrubPosition {
                        engine.seek(to: value)
                        scrubPosition = nil
                    }
                    showControls()
                }
            )
            .controlSize(.small)
            .focused($controlFocus, equals: .timeline)
            .disabled(engine.duration <= 0)
            .accessibilityLabel(MacText.tr("Position de lecture"))
            .accessibilityValue(timestamp(scrubPosition ?? engine.position))
            .accessibilityIdentifier("player-seek")

            Text(engine.duration > 0 ? timestamp(engine.duration) : "–:––")
                .frame(minWidth: 42, alignment: .trailing)
                .accessibilityLabel(MacText.tr("Durée totale"))
                .accessibilityValue(timestamp(engine.duration))
        }
        .font(.system(.caption, design: .monospaced).weight(.medium))
    }

    @ContentBuilder
    private var tracksMenu: some View {
        Menu {
            if let server = currentRequest.serverTracks, currentRequest.reportingSession?.method == .transcode {
                serverTrackMenu(server)
            } else {
                localTrackMenu
                if let server = currentRequest.serverTracks {
                    serverSubtitleMenu(server, directPlay: true)
                }
            }
        } label: {
            if preparingStream {
                ProgressView().controlSize(.small).frame(width: 29, height: 28)
            } else {
                Image(systemName: "captions.bubble")
                    .font(.system(size: 16, weight: .medium))
                    .frame(width: 29, height: 28)
            }
        }
        .disabled(preparingStream)
        .menuIndicator(.hidden)
        .menuStyle(.borderlessButton)
        .accessibilityLabel(MacText.tr("Audio et sous-titres"))
        .accessibilityIdentifier("player-tracks")
        .focused($controlFocus, equals: .tracks)
        .help(MacText.tr("Audio et sous-titres"))
    }

    @ContentBuilder
    private var localTrackMenu: some View {
        if !engine.audioOptions.isEmpty {
            Section(MacText.tr("Audio")) {
                ForEach(Array(engine.audioOptions.enumerated()), id: \.offset) { _, option in
                    Button {
                        engine.selectAudio(option)
                    } label: {
                        trackLabel(option.displayName, selected: engine.selectedAudio == option)
                    }
                }
            }
        }

        if !engine.subtitleOptions.isEmpty {
            Section(MacText.tr("Sous-titres")) {
                Button {
                    engine.selectSubtitle(nil)
                } label: {
                    trackLabel(MacText.tr("Désactivés"), selected: engine.selectedSubtitle == nil)
                }

                ForEach(Array(engine.subtitleOptions.enumerated()), id: \.offset) { _, option in
                    Button {
                        engine.selectSubtitle(option)
                    } label: {
                        trackLabel(option.displayName, selected: engine.selectedSubtitle == option)
                    }
                }
            }
        }

        if engine.audioOptions.isEmpty, engine.subtitleOptions.isEmpty, currentRequest.serverTracks?.subtitles.isEmpty != false {
            Text(MacText.tr("Aucune piste supplémentaire"))
        }
    }

    @ContentBuilder
    private func serverTrackMenu(_ playback: ServerTracks) -> some View {
        if !playback.audio.isEmpty {
            Section(MacText.tr("Pistes audio Jellyfin")) {
                ForEach(playback.audio) { track in
                    Button {
                        changeTracks(ServerTrackSelection(audio: track.id, subtitle: playback.selection.subtitle))
                    } label: {
                        trackLabel(track.title, selected: playback.selection.audio == track.id)
                    }
                }
            }
        }
        serverSubtitleMenu(playback, directPlay: false)
        if playback.audio.isEmpty, playback.subtitles.isEmpty {
            Text(MacText.tr("Aucune piste supplémentaire"))
        }
    }

    @ContentBuilder
    private func serverSubtitleMenu(_ playback: ServerTracks, directPlay: Bool) -> some View {
        if !playback.subtitles.isEmpty {
            Section(MacText.tr("Sous-titres Jellyfin")) {
                if !directPlay {
                    Button {
                        changeTracks(ServerTrackSelection(audio: playback.selection.audio, subtitle: -1))
                    } label: {
                        trackLabel(MacText.tr("Désactivés"), selected: playback.selection.subtitle == -1)
                    }
                }
                ForEach(playback.subtitles) { track in
                    Button {
                        let audio = directPlay ? engine.audioStreamIndex(in: playback.audio) : playback.selection.audio
                        changeTracks(ServerTrackSelection(audio: audio, subtitle: track.id))
                    } label: {
                        trackLabel(track.title, selected: playback.selection.subtitle == track.id)
                    }
                }
            }
        }
    }

    @ContentBuilder
    private func trackLabel(_ title: String, selected: Bool) -> some View {
        if selected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }

    @ContentBuilder
    private var playbackMenu: some View {
        Menu {
            if let session = currentRequest.reportingSession {
                Text(session.method == .directPlay ? MacText.tr("Lecture directe") : MacText.tr("Flux HLS Jellyfin"))
            }
            Picker(MacText.tr("Vitesse"), selection: $speed) {
                ForEach([Float(0.5), 0.75, 1, 1.25, 1.5, 2], id: \.self) { value in
                    Text(verbatim: "\(value.formatted())×").tag(value)
                }
            }
            Toggle(MacText.tr("Remplir la fenêtre"), isOn: $fillsVideo)
            if !currentRequest.chapters.isEmpty {
                Menu(MacText.tr("Chapitres"), systemImage: "list.bullet.rectangle") {
                    ForEach(currentRequest.chapters) { chapter in
                        let label = "\(timestamp(chapter.position))  \(chapter.title)"
                        Button(label) {
                            engine.seek(to: chapter.position)
                            showControls()
                        }
                    }
                }
                .disabled(engine.duration <= 0)
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.system(size: 16, weight: .medium))
                .frame(width: 29, height: 28)
        }
        .menuIndicator(.hidden)
        .menuStyle(.borderlessButton)
        .accessibilityLabel(MacText.tr("Options de lecture"))
        .accessibilityIdentifier("player-options")
        .focused($controlFocus, equals: .options)
        .help(MacText.tr("Vitesse, cadre et chapitres"))
    }

    private func changeTracks(_ selection: ServerTrackSelection) {
        guard let server = currentRequest.serverTracks, server.selection != selection else { return }

        prepareStream(server, selection: selection, retrying: false)
    }

    private func retryPlayback() {
        if let server = currentRequest.serverTracks {
            prepareStream(server, selection: server.selection, retrying: true)
        } else {
            let current = currentRequest
            switchAutoplays = true
            switchedRequest = PlaybackRequest(title: current.title, url: current.url, startAt: engine.position, chapters: current.chapters)
        }
    }

    private func prepareStream(_ server: ServerTracks, selection: ServerTrackSelection, retrying: Bool) {
        guard !preparingStream else { return }

        let position = engine.position
        preparingStream = true
        showControls()
        streamTask = Task {
            defer {
                if !Task.isCancelled {
                    preparingStream = false
                }
            }
            do {
                var result = try await server.resolve(selection, position)
                guard !Task.isCancelled else {
                    await result.discard()
                    return
                }

                result.startAt = engine.position
                switchAutoplays = retrying || engine.wantsToPlay
                switchedRequest = result
            } catch {
                guard !Task.isCancelled else { return }

                streamError = true
            }
        }
    }

    private var volumeIcon: String {
        if muted || volume == 0 {
            return "speaker.slash"
        }
        return volume < 0.5 ? "speaker.wave.1" : "speaker.wave.2"
    }

    private var autoHide: Bool {
        automaticControls && !voiceOver && visible && engine.wantsToPlay && !engine.buffering && !preparingStream &&
            !controlsHovered && (controlFocus == nil || controlFocus == .video) && scrubPosition == nil
    }

    @ContentBuilder
    private func playerButton(
        _ title: String,
        icon: String,
        prominent: Bool = false,
        keyboardID: String? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            showControls()
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: prominent ? 20 : 15, weight: .medium))
                .frame(width: prominent ? 44 : 33, height: prominent ? 34 : 30)
                .contentShape(.rect)
                .background(.white.opacity(prominent ? 0.15 : 0), in: Capsule())
        }
        .buttonStyle(.plain)
        .focused($controlFocus, equals: .button(keyboardID ?? icon))
        .help(title)
        .accessibilityLabel(title)
    }

    private func runPlayback(_ request: PlaybackRequest, autoplay: Bool) async {
        guard !Task.isCancelled else { return }

        engine.open(request, autoplay: autoplay, saved: saved)
        engine.player.volume = volume
        engine.player.isMuted = muted
        engine.setSpeed(speed)
        scrubPosition = nil
        showControls()
        let tracksTask = Task { await engine.loadTracks(for: request.id) }
        defer {
            tracksTask.cancel()
            engine.close(request.id)
        }

        while !Task.isCancelled {
            engine.refresh()
            do {
                try await Task.sleep(for: .milliseconds(150))
            } catch {
                break
            }
        }
    }

    private func timestamp(_ seconds: Double) -> String {
        let total = Int(max(0, seconds))
        if total >= 3600 {
            return String(format: "%d:%02d:%02d", total / 3600, total / 60 % 60, total % 60)
        }
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private func showControls() {
        lastInteraction = .now
        if !visible {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { visible = true }
        }
    }

    private func toggleFullScreen() {
        window.value?.toggleFullScreen(nil)
        showControls()
    }

    private func handleKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if modifiers == [.command, .control], event.charactersIgnoringModifiers?.lowercased() == "f" {
            if !event.isARepeat {
                toggleFullScreen()
            }
            return true
        }

        if event.keyCode == 48, modifiers.isEmpty || modifiers == [.shift] {
            showControls()
            return false
        }

        guard modifiers.isEmpty else { return false }

        switch event.keyCode {
        case 53 where window.value?.styleMask.contains(.fullScreen) == true:
            if !event.isARepeat {
                toggleFullScreen()
            }

        case 49 where controlFocus == nil || controlFocus == .video:
            if !event.isARepeat {
                engine.togglePlayback()
            }

        case 123 where !hasArrowKeyControl:
            engine.seek(to: engine.position - Double(seekInterval))

        case 124 where !hasArrowKeyControl:
            engine.seek(to: engine.position + Double(seekInterval))

        default:
            return false
        }

        showControls()
        return true
    }

    private var hasArrowKeyControl: Bool {
        controlFocus == .timeline || controlFocus == .volume || controlFocus == .tracks || controlFocus == .options
    }

    private enum ControlFocus: Hashable {

        case video
        case timeline
        case volume
        case tracks
        case options
        case button(String)
    }
}

@MainActor
private final class WindowReference {

    weak var value: NSWindow?
}

private struct MovieSurface: NSViewRepresentable {

    let player: AVPlayer
    let fillsVideo: Bool

    func makeNSView(context: Context) -> Surface {
        let view = Surface()
        view.wantsLayer = true
        view.video.player = player
        view.video.videoGravity = fillsVideo ? .resizeAspectFill : .resizeAspect
        return view
    }

    func updateNSView(_ view: Surface, context: Context) {
        if view.video.player !== player {
            view.video.player = player
        }
        view.video.videoGravity = fillsVideo ? .resizeAspectFill : .resizeAspect
    }

    final class Surface: NSView {

        override func makeBackingLayer() -> CALayer {
            let layer = AVPlayerLayer()
            layer.videoGravity = .resizeAspect
            return layer
        }

        var video: AVPlayerLayer {
            layer as! AVPlayerLayer
        }
    }
}

private struct WindowEvents: NSViewRepresentable {

    let attach: (NSWindow) -> Void
    let keyDown: (NSEvent) -> Bool

    func makeNSView(context: Context) -> Anchor {
        let anchor = Anchor()
        anchor.attach = attach
        anchor.keyDown = keyDown
        return anchor
    }

    func updateNSView(_ view: Anchor, context: Context) {
        view.attach = attach
        view.keyDown = keyDown
    }

    static func dismantleNSView(_ view: Anchor, coordinator: ()) {
        view.removeMonitor()
    }

    final class Anchor: NSView {

        var attach: ((NSWindow) -> Void)?
        var keyDown: ((NSEvent) -> Bool)?
        private var monitor: Any?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            removeMonitor()
            guard let window else { return }

            DispatchQueue.main.async { [weak self, weak window] in
                guard let self, let window, self.window === window else { return }

                attach?(window)
            }

            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let window = self.window, event.window === window else { return event }

                return keyDown?(event) == true ? nil : event
            }
        }

        func removeMonitor() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }
    }
}
