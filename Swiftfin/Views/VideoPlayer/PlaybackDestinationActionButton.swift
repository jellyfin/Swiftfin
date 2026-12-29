//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

#if os(iOS)
import Defaults
import SwiftUI

extension VideoPlayer.PlaybackControls.Toolbar.ActionButtons {

    struct PlaybackDestination: View {

        @Environment(MediaSession.self)
        private var mediaSession

        @State
        private var controller: ChromecastController?

        private var selectedDeviceID: String? {
            (mediaSession.player as? ChromecastMediaPlayer)?.session.device.uniqueID
        }

        @ContentBuilder
        var body: some View {
            Menu(L10n.cast, systemImage: VideoPlayerActionButton.playbackDestination.systemImage) {
                if mediaSession.can(.returnToLocalPlayback) {
                    Button(L10n.playOnThisDevice, systemImage: "iphone") {
                        mediaSession.returnToLocalPlayback()
                    }
                } else if selectedDeviceID == nil {
                    Label(L10n.playOnThisDevice, systemImage: "checkmark")
                }

                if mediaSession.can(.cast) {
                    Divider()

                    if let controller, controller.devices.isNotEmpty {
                        ForEach(controller.devices, id: \.uniqueID) { device in
                            let name = device.friendlyName ?? L10n.cast
                            if selectedDeviceID == device.uniqueID {
                                Label(name, systemImage: "checkmark")
                            } else {
                                Button(name, systemImage: "tv") {
                                    controller.select(device, for: mediaSession)
                                }
                            }
                        }
                    } else {
                        Text(L10n.noCastDevicesFound)
                    }
                }
            }
            .onAppear {
                guard Defaults[.Experimental.chromecast] else { return }

                let controller = ChromecastController.shared
                self.controller = controller
                controller.startDiscovery()
            }
            .onDisappear {
                controller?.stopDiscovery()
            }
        }
    }
}
#endif
