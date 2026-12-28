//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Defaults
import FactoryKit
import JellyfinAPI
import SwiftUI

struct VideoPlayerSettingsView: View {

    #if os(tvOS)
    typealias PlatformPicker = ListRowMenu
    #else
    typealias PlatformPicker = Picker
    #endif

    @Default(.VideoPlayer.mediaPlayerType)
    private var mediaPlayerType

    // MARK: - Button Defaults

    @Default(.VideoPlayer.jumpBackwardInterval)
    private var jumpBackwardLength
    @Default(.VideoPlayer.jumpForwardInterval)
    private var jumpForwardLength
    #if os(tvOS)
    @Default(.VideoPlayer.holdLeftSpeed)
    private var holdLeftSpeed
    @Default(.VideoPlayer.holdRightSpeed)
    private var holdRightSpeed
    #endif
    @Default(.VideoPlayer.barActionButtons)
    private var barActionButtons
    @Default(.VideoPlayer.menuActionButtons)
    private var menuActionButtons

    // MARK: - Resume Defaults

    @Default(.VideoPlayer.resumeOffset)
    private var resumeOffset

    // MARK: - Sleep Timer Defaults

    @Default(.VideoPlayer.sleepTimerAction)
    private var sleepTimerAction

    // MARK: - Slider Defaults

    @Default(.VideoPlayer.Overlay.chapterSlider)
    private var chapterSlider
    @StoredValue(.User.previewImageScrubbing)
    private var previewImageScrubbing: PreviewImageScrubbingOption

    // MARK: - Supplement Defaults

    @Default(.VideoPlayer.supplements)
    private var supplements

    // MARK: - Subtitle Defaults

    @StoredValue(.User.forceSubtitleBurnIn)
    private var forceSubtitleBurnIn

    #if os(iOS)
    @Default(.VideoPlayer.Transition.automaticPictureInPicture)
    private var automaticPictureInPicture
    @Default(.VideoPlayer.playOnExternalDisplay)
    private var playOnExternalDisplay
    @Default(.VideoPlayer.startInLandscape)
    private var startInLandscape
    #endif

    // MARK: - Timestamp Defaults

    @Default(.VideoPlayer.Overlay.trailingTimestampType)
    private var trailingTimestampType

    @Router
    private var router

    @State
    private var viewModel = ServerUserAdminViewModel(user: Container.shared.currentUserSession()?.userData ?? UserDto())

    private func updateConfiguration(_ modify: (inout UserConfiguration) -> Void) {
        guard viewModel.user.id != nil, var configuration = viewModel.user.configuration else { return }

        modify(&configuration)
        viewModel.updateConfiguration(configuration)
    }

    // MARK: - Body

    @ContentBuilder
    var body: some View {
        Form(systemImage: "tv") {
            playbackSettings

            #if os(iOS)
            gestureSettings
            #endif

            buttonSettings

            resumeSettings

            sleepTimerSettings

            mediaSegmentSettings

            sliderSettings

            supplementSettings

            timestampSettings

            audioSettings

            subtitleSettings
        }
        .onFirstAppear {
            viewModel.refresh()
        }
        .toolbarTitleDisplayMode(.inline)
        .navigationTitle(L10n.videoPlayer.localizedCapitalized)
        .topBarTrailing {
            if viewModel.background.is(.updating) || viewModel.background.is(.refreshing) {
                ProgressView()
            }
        }
    }

    // MARK: - Playback Settings

    @ContentBuilder
    private var playbackSettings: some View {
        Section(L10n.playback) {
            PlatformPicker(L10n.player, selection: $mediaPlayerType)

            ChevronButton(L10n.playbackQuality) {
                router.route(to: .playbackQualitySettings)
            }

            #if os(iOS)
            Toggle(L10n.automaticPictureInPicture, isOn: $automaticPictureInPicture)

            Toggle(L10n.playOnExternalDisplay, isOn: $playOnExternalDisplay)

            if UIDevice.isPhone {
                Toggle(L10n.startInLandscape, isOn: $startInLandscape)
            }
            #endif
        }
    }

    // MARK: - Gesture Settings

    #if os(iOS)
    @ContentBuilder
    private var gestureSettings: some View {
        Section(L10n.gestures) {
            ChevronButton(L10n.gestures) {
                router.route(to: .gestureSettings)
            }
        }
    }
    #endif

    // MARK: - Button Settings

    @ContentBuilder
    private func jumpIntervalPicker(title: String, selection: Binding<MediaJumpInterval>) -> some View {
        CustomAlertPicker(
            title: title,
            selection: selection,
            customTitle: L10n.jump,
            customDescription: L10n.customJumpIntervalDescription
        ) { value in
            TextField(
                L10n.duration,
                value: value
                    .map(
                        getter: { Int($0.rawValue.seconds) },
                        setter: { MediaJumpInterval(rawValue: .seconds($0)) }
                    )
                    .clamp(min: 1, max: 600),
                format: .number
            )
            .keyboardType(.numberPad)
        }
    }

    #if os(tvOS)
    @ContentBuilder
    private func holdSpeedPicker(title: String, selection: Binding<Double>) -> some View {
        ListRowMenu(title, subtitle: selection.wrappedValue.formatted(.playbackRate)) {
            Picker(title, selection: selection) {
                ForEach([1.25, 1.5, 1.75, 2, 2.5, 3, 4, 5], id: \.self) { rate in
                    Text(rate, format: .playbackRate)
                }
            }
        }
    }
    #endif

    @ContentBuilder
    private var buttonSettings: some View {
        Section(L10n.buttons) {
            jumpIntervalPicker(
                title: L10n.jumpBackwardLength,
                selection: $jumpBackwardLength
            )

            jumpIntervalPicker(
                title: L10n.jumpForwardLength,
                selection: $jumpForwardLength
            )

            #if os(tvOS)
            holdSpeedPicker(title: L10n.holdLeftSpeed, selection: $holdLeftSpeed)
            holdSpeedPicker(title: L10n.holdRightSpeed, selection: $holdRightSpeed)
            #endif

            ChevronButton(L10n.barButtons) {
                router.route(to: .actionBarButtonSelector(
                    selectedButtonsBinding: $barActionButtons
                ))
            }

            ChevronButton(L10n.menuButtons) {
                router.route(to: .actionMenuButtonSelector(
                    selectedButtonsBinding: $menuActionButtons
                ))
            }
        }
        .onChange(of: barActionButtons) {
            let enabled = barActionButtons.contains(.autoPlay) || menuActionButtons.contains(.autoPlay)
            updateConfiguration { $0.enableNextEpisodeAutoPlay = enabled }
        }
        .onChange(of: menuActionButtons) {
            let enabled = menuActionButtons.contains(.autoPlay) || barActionButtons.contains(.autoPlay)
            updateConfiguration { $0.enableNextEpisodeAutoPlay = enabled }
        }
    }

    // MARK: - Resume Settings

    @ContentBuilder
    private var resumeSettings: some View {
        Section {
            Stepper(L10n.resumeOffset, value: $resumeOffset, in: 0 ... 30) {
                Text(Duration.seconds($0), format: .units(allowed: [.seconds], width: .narrow))
            }

            Toggle(L10n.autoPlay, isOn: Binding(
                get: { viewModel.user.configuration?.enableNextEpisodeAutoPlay == true },
                set: { newValue in
                    updateConfiguration { $0.enableNextEpisodeAutoPlay = newValue }
                }
            ))
        } header: {
            Text(L10n.resume)
        } footer: {
            Text(L10n.resumeOffsetDescription)
        }
    }

    // MARK: - Sleep Timer Settings

    @ContentBuilder
    private var sleepTimerSettings: some View {
        Section(L10n.sleepTimer) {
            PlatformPicker(L10n.whenTimerEnds, selection: $sleepTimerAction)
        }
    }

    // MARK: - Media Segment Settings

    @ContentBuilder
    private var mediaSegmentSettings: some View {
        Section(L10n.mediaSegments) {
            ChevronButton(L10n.mediaSegments) {
                router.route(to: .mediaSegmentSettings)
            }
        }
    }

    // MARK: - Slider Settings

    @ContentBuilder
    private var sliderSettings: some View {
        Section(L10n.slider) {
            Toggle(L10n.chapterSlider, isOn: $chapterSlider)

            PlatformPicker(L10n.previewImage, selection: $previewImageScrubbing.map(
                getter: { option -> PreviewImageScrubbingOption in
                    // The picker selects the preview source, not the chapter fallback behavior.
                    if case .trickplay = option {
                        return .trickplay()
                    }

                    return option
                },
                setter: { option in
                    if case .trickplay = option,
                       case .trickplay = previewImageScrubbing {
                        return previewImageScrubbing
                    }

                    return option
                }
            ))
        }
    }

    // MARK: - Supplement Settings

    @ContentBuilder
    private var supplementSettings: some View {
        Section(L10n.supplements) {
            ChevronButton(L10n.supplements) {
                router.route(to: .supplementSelector(
                    selectedSupplementsBinding: $supplements
                ))
            }
        }
    }

    // MARK: - Timestamp Settings

    @ContentBuilder
    private var timestampSettings: some View {
        Section(L10n.timestamp) {
            PlatformPicker(L10n.trailingValue, selection: $trailingTimestampType)
        }
    }

    // MARK: - Audio Settings

    @ContentBuilder
    private var audioSettings: some View {
        Section(L10n.audio) {
            CulturePicker(L10n.preferredLanguage, threeLetterISOLanguageName: Binding(
                get: { viewModel.user.configuration?.audioLanguagePreference },
                set: { newValue in
                    updateConfiguration { $0.audioLanguagePreference = newValue }
                }
            ))

            Toggle(L10n.playDefaultTrack, isOn: Binding(
                get: { viewModel.user.configuration?.isPlayDefaultAudioTrack == true },
                set: { newValue in
                    updateConfiguration { $0.isPlayDefaultAudioTrack = newValue }
                }
            ))

            Toggle(L10n.rememberTrackSelection, isOn: Binding(
                get: { viewModel.user.configuration?.isRememberAudioSelections == true },
                set: { newValue in
                    updateConfiguration { $0.isRememberAudioSelections = newValue }
                }
            ))
        } learnMore: {
            LabeledContent(
                L10n.playDefault,
                value: L10n.playDefaultTrackDescription
            )

            LabeledContent(
                L10n.rememberTrackSelection,
                value: L10n.rememberTrackSelectionDescription
            )
        }
    }

    // MARK: - Subtitle Settings

    @ContentBuilder
    private var subtitleSettings: some View {
        Section(L10n.subtitles) {
            CulturePicker(L10n.preferredLanguage, threeLetterISOLanguageName: Binding(
                get: { viewModel.user.configuration?.subtitleLanguagePreference },
                set: { newValue in
                    updateConfiguration { $0.subtitleLanguagePreference = newValue }
                }
            ))

            PlatformPicker(L10n.subtitleMode, selection: Binding(
                get: { viewModel.user.configuration?.subtitleMode ?? .default },
                set: { newValue in
                    updateConfiguration { $0.subtitleMode = newValue }
                }
            ))

            Toggle(L10n.rememberTrackSelection, isOn: Binding(
                get: { viewModel.user.configuration?.isRememberSubtitleSelections == true },
                set: { newValue in
                    updateConfiguration { $0.isRememberSubtitleSelections = newValue }
                }
            ))

            Toggle(
                L10n.forceSubtitleBurnIn,
                isOn: $forceSubtitleBurnIn
            )
        } footer: {
            Text(L10n.forceSubtitleBurnInMessage)
        } learnMore: {
            LabeledContent(
                SubtitlePlaybackMode.default,
                value: SubtitlePlaybackMode.default.description
            )

            LabeledContent(
                SubtitlePlaybackMode.always,
                value: SubtitlePlaybackMode.always.description
            )

            LabeledContent(
                SubtitlePlaybackMode.onlyForced,
                value: SubtitlePlaybackMode.onlyForced.description
            )

            LabeledContent(
                SubtitlePlaybackMode.none,
                value: SubtitlePlaybackMode.none.description
            )

            LabeledContent(
                SubtitlePlaybackMode.smart,
                value: SubtitlePlaybackMode.smart.description
            )
        }

        Section {
            SystemSettingsButton(title: L10n.captionStyleSettings, destination: .captionStyles)
        } header: {
            Text(L10n.textStyle)
        } footer: {
            Text(L10n.captionStyleSettingsDescription)
        }
    }
}
