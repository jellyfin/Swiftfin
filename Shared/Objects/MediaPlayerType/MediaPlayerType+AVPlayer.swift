//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI
import UIKit

extension MediaPlayerType {

    // MARK: - Direct Play

    @ArrayBuilder<DirectPlayProfile>
    static var _avPlayerDirectPlayProfiles: [DirectPlayProfile] {
        DirectPlayProfile(
            audioCodec: "aac,alac,ac3,eac3",
            container: "m4a,m4b,mp4,mov,aac,ac3,eac3",
            type: .audio
        )

        DirectPlayProfile(audioCodec: "mp3", container: "mp3", type: .audio)
        DirectPlayProfile(audioCodec: "flac", container: "flac", type: .audio)

        DirectPlayProfile(
            audioCodec: "pcm_s16le,pcm_s24le,pcm_s16be,pcm_s24be,pcm_u8,pcm_alaw,pcm_mulaw",
            container: "wav,aiff,aif,caf",
            type: .audio
        )

        DirectPlayProfile(type: .video) {
            AudioCodec.aac
            AudioCodec.ac3
            AudioCodec.alac
            AudioCodec.eac3
            AudioCodec.flac
        } videoCodecs: {
            VideoCodec.h264
            VideoCodec.mpeg4

            if UIDevice.PlaybackCapabilities.supportsAV1 {
                VideoCodec.av1
            }

            if UIDevice.PlaybackCapabilities.supportsHEVC {
                VideoCodec.hevc
            }

            if UIDevice.PlaybackCapabilities.supportsVP9 {
                VideoCodec.vp9
            }

        } containers: {
            MediaContainer.mp4
            MediaContainer.m4v
        }

        DirectPlayProfile(type: .video) {
            AudioCodec.aac
            AudioCodec.ac3
            AudioCodec.alac
            AudioCodec.eac3
            AudioCodec.mp3
            AudioCodec.pcm_s16be
            AudioCodec.pcm_s16le
            AudioCodec.pcm_s24be
            AudioCodec.pcm_s24le
        } videoCodecs: {
            VideoCodec.h264
            VideoCodec.mjpeg
            VideoCodec.mpeg4

            if UIDevice.PlaybackCapabilities.supportsHEVC {
                VideoCodec.hevc
            }

        } containers: {
            MediaContainer.mov
        }

        DirectPlayProfile(type: .video) {
            AudioCodec.aac
            AudioCodec.amr_nb
        } videoCodecs: {
            VideoCodec.h264
            VideoCodec.mpeg4
        } containers: {
            MediaContainer.threeG2
            MediaContainer.threeGP
        }

        DirectPlayProfile(type: .video) {
            AudioCodec.pcm_mulaw
            AudioCodec.pcm_s16le
        } videoCodecs: {
            VideoCodec.mjpeg
        } containers: {
            MediaContainer.avi
        }
    }

    // MARK: - Transcoding

    @ArrayBuilder<TranscodingProfile>
    static var _avPlayerTranscodingProfiles: [TranscodingProfile] {
        TranscodingProfile(
            protocol: .http,
            audioCodec: AudioCodec.mp3.rawValue,
            container: "mp3",
            context: .streaming,
            type: .audio
        )

        TranscodingProfile(
            isBreakOnNonKeyFrames: true,
            context: .streaming,
            enableSubtitlesInManifest: true,
            maxAudioChannels: "8",
            minSegments: 2,
            protocol: MediaStreamProtocol.hls,
            type: .video
        ) {
            AudioCodec.aac
            AudioCodec.ac3
            AudioCodec.alac
            AudioCodec.eac3
            AudioCodec.flac
        } videoCodecs: {
            // - Note: Transcode Profiles prioritizes codecs by order
            if UIDevice.PlaybackCapabilities.supportsAV1 {
                VideoCodec.av1
            }

            if UIDevice.PlaybackCapabilities.supportsHEVC {
                VideoCodec.hevc
            }

            VideoCodec.h264
            VideoCodec.mpeg4

        } containers: {
            MediaContainer.mp4
        }
    }

    // MARK: - Subtitle

    @ArrayBuilder<SubtitleProfile>
    static var _avPlayerSubtitleProfiles: [SubtitleProfile] {
        SubtitleProfile.build(method: .embed) {
            SubtitleFormat.cc_dec
            SubtitleFormat.ttml
        }

        SubtitleProfile.build(method: .encode) {
            SubtitleFormat.dvbsub
            SubtitleFormat.dvdsub
            SubtitleFormat.pgssub
            SubtitleFormat.xsub
        }

        SubtitleProfile.build(method: .hls) {
            SubtitleFormat.vtt
        }
    }

    // MARK: - Codec Profiles

    @MainActor
    @ArrayBuilder<CodecProfile>
    static func _avPlayerCodecProfiles(configuration: MediaPlaybackConfiguration) -> [CodecProfile] {
        CodecProfile(
            codec: VideoCodec.h264.rawValue,
            type: .video,
            conditions: {
                _h264BaseConditions

                ProfileCondition(
                    condition: .equalsAny,
                    isRequired: false,
                    property: .videoRangeType
                ) {
                    VideoRangeType.sdr
                    VideoRangeType.doviWithSDR
                }

                ProfileCondition(
                    condition: .notEquals,
                    isRequired: false,
                    property: .isInterlaced,
                    value: "true"
                )
            }
        )

        CodecProfile(
            codec: VideoCodec.hevc.rawValue,
            type: .video,
            conditions: {
                _hevcBaseConditions

                ProfileCondition(
                    condition: .equalsAny,
                    isRequired: false,
                    property: .videoRangeType
                ) {
                    avPlayerHDRProfiles(configuration: configuration)
                }

                ProfileCondition(
                    condition: .equalsAny,
                    isRequired: true,
                    property: .videoCodecTag
                ) {
                    "hvc1"
                    "dvh1"
                }

                ProfileCondition(
                    condition: .lessThanEqual,
                    isRequired: true,
                    property: .videoFramerate,
                    value: "60"
                )
            }
        )

        CodecProfile(
            codec: VideoCodec.av1.rawValue,
            type: .video,
            conditions: {
                ProfileCondition(
                    condition: .notEquals,
                    isRequired: false,
                    property: .isAnamorphic,
                    value: "true"
                )

                ProfileCondition(
                    condition: .notEquals,
                    isRequired: false,
                    property: .isInterlaced,
                    value: "true"
                )

                ProfileCondition(
                    condition: .equalsAny,
                    isRequired: false,
                    property: .videoRangeType
                ) {
                    avPlayerHDRProfiles(configuration: configuration)
                }
            }
        )
    }

    @MainActor
    @ArrayBuilder<VideoRangeType>
    private static func avPlayerHDRProfiles(configuration: MediaPlaybackConfiguration) -> [VideoRangeType] {
        let supportsHDR = UIDevice.PlaybackCapabilities.supportsHEVC && configuration.optionalPlayerFeatures.contains(.hdr)
        let supportsDolbyVision = UIDevice.PlaybackCapabilities.supportsDolbyVisionDecoding &&
            configuration.optionalPlayerFeatures.contains(.dolbyVision)

        VideoRangeType.sdr
        VideoRangeType.doviWithSDR

        if supportsHDR {
            VideoRangeType.hlg
            VideoRangeType.doviWithHLG
        }

        if supportsHDR {
            VideoRangeType.hdr10
            VideoRangeType.hdr10Plus
        }

        if supportsHDR || supportsDolbyVision {
            VideoRangeType.doviWithHDR10
            VideoRangeType.doviWithHDR10Plus
            VideoRangeType.doviWithEL
            VideoRangeType.doviWithELHDR10Plus
        }

        if supportsDolbyVision {
            VideoRangeType.dovi
        }
    }
}
