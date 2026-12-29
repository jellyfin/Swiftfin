//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Media sources, and the choice between playing a file as it is and asking Plex to convert it.
enum PlexPlayback {

    typealias JSON = [String: Any]

    // MARK: Media sources

    static func mediaSources(for item: PlexNode) -> [JSON] {
        item["Media"].array.enumerated().compactMap { mediaSource($1, index: $0, item: item) }
    }

    private static func mediaSource(_ media: PlexNode, index: Int, item: PlexNode) -> JSON? {
        guard let part = media["Part"].array.first, let key = part["key"].string else { return nil }

        let streams = mediaStreams(part["Stream"].array)
        let container = part["container"].string ?? media["container"].string
        let name = media["title"].string
            ?? media["videoResolution"].string.map { Int($0) == nil ? $0.uppercased() : $0 + "p" }

        var result: JSON = [
            "Id": media["id"].string ?? "\(index)",
            "ETag": PlexEncoding.encode(key),
            "Protocol": "File",
            "Type": "Default",
            "IsRemote": false,
            "SupportsDirectPlay": true,
            "SupportsDirectStream": true,
            "SupportsTranscoding": true,
            "RequiresOpening": false,
            "RequiresClosing": false,
            "MediaStreams": streams,
        ]
        result["Name"] = name
        result["Container"] = container
        result["Size"] = part["size"].int
        result["Bitrate"] = media["bitrate"].int.map { $0 * 1000 }
        result["RunTimeTicks"] = (part["duration"].int ?? media["duration"].int ?? item["duration"].int).map(PlexTranslator.ticks)
        result["DefaultAudioStreamIndex"] = defaultIndex(of: "Audio", in: streams)
        result["DefaultSubtitleStreamIndex"] = streams
            .first { $0["Type"] as? String == "Subtitle" && $0["PlexSelected"] as? Bool == true }?["Index"] as? Int
        return result
    }

    private static func defaultIndex(of type: String, in streams: [JSON]) -> Int? {
        let matches = streams.filter { $0["Type"] as? String == type }
        let match = matches.first { $0["PlexSelected"] as? Bool == true }
            ?? matches.first { $0["IsDefault"] as? Bool == true }
            ?? matches.first
        return match?["Index"] as? Int
    }

    /// Embedded streams keep their position in the file, which the player matches on. Plex gives separate
    /// subtitle files no position, so they are numbered after the embedded ones.
    static func mediaStreams(_ streams: [PlexNode]) -> [JSON] {
        var nextIndex = (streams.compactMap { $0["key"].string == nil ? $0["index"].int : nil }.max() ?? -1) + 1

        return streams.compactMap { stream in
            let isExternal = stream["key"].string != nil
            let index: Int
            if !isExternal, let position = stream["index"].int {
                index = position
            } else {
                index = nextIndex
                nextIndex += 1
            }

            var result: JSON = [
                "Index": index,
                "IsExternal": isExternal,
                "IsDefault": stream["default"].bool,
                "IsForced": stream["forced"].bool,
                // Read back when a conversion is requested. Jellyfin's decoder ignores unknown keys.
                "PlexSelected": stream["selected"].bool,
                "PlexStreamID": stream["id"].string ?? "",
            ]
            result["Codec"] = stream["codec"].string
            result["Language"] = stream["languageCode"].string
            result["Title"] = stream["title"].string
            result["DisplayTitle"] = stream["extendedDisplayTitle"].string ?? stream["displayTitle"].string
            result["BitRate"] = stream["bitrate"].int.map { $0 * 1000 }
            result["Profile"] = stream["profile"].string

            switch stream["streamType"].int {
            case 1:
                result["Type"] = "Video"
                result["Width"] = stream["width"].int
                result["Height"] = stream["height"].int
                result["BitDepth"] = stream["bitDepth"].int
                result["Level"] = stream["level"].double
                result["RefFrames"] = stream["refFrames"].int
                result["RealFrameRate"] = stream["frameRate"].double
                result["AverageFrameRate"] = stream["frameRate"].double
                result["IsInterlaced"] = stream["scanType"].string == "interlaced"
                result["IsAnamorphic"] = stream["anamorphic"].bool
                result["ColorSpace"] = stream["colorSpace"].string
                result["ColorTransfer"] = stream["colorTrc"].string
                result["ColorPrimaries"] = stream["colorPrimaries"].string
                let range = videoRange(stream)
                result["VideoRangeType"] = range
                result["VideoRange"] = range == "SDR" ? "SDR" : "HDR"
                if stream["DOVIPresent"].bool {
                    result["DvProfile"] = stream["DOVIProfile"].int
                    result["DvLevel"] = stream["DOVILevel"].int
                    result["DvBlSignalCompatibilityId"] = stream["DOVIBLCompatID"].int
                }
            case 2:
                result["Type"] = "Audio"
                result["Channels"] = stream["channels"].int
                result["ChannelLayout"] = stream["audioChannelLayout"].string
                result["SampleRate"] = stream["samplingRate"].int
                // Plex calls DTS "dca", as FFmpeg does.
                if result["Codec"] as? String == "dca" {
                    result["Codec"] = "dts"
                }
            case 3:
                result["Type"] = "Subtitle"
                let codec = stream["codec"].string ?? ""
                let isText = !["pgs", "hdmv_pgs_subtitle", "vobsub", "dvd_subtitle", "dvb_subtitle", "dvbsub"].contains(codec)
                result["Codec"] = ["pgs": "pgssub", "vobsub": "dvdsub"][codec] ?? codec
                result["IsTextSubtitleStream"] = isText
                result["IsHearingImpaired"] = stream["hearingImpaired"].bool
                result["SupportsExternalStream"] = isExternal
                if isExternal, let key = stream["key"].string {
                    result["DeliveryMethod"] = "External"
                    result["DeliveryUrl"] = key
                } else {
                    result["DeliveryMethod"] = "Embed"
                }
            default:
                return nil
            }
            return result
        }
    }

    static func videoRange(_ stream: PlexNode) -> String {
        if stream["DOVIPresent"].bool {
            if stream["DOVIELPresent"].bool || stream["DOVIProfile"].int == 7 { return "DOVIWithEL" }
            switch stream["DOVIBLCompatID"].int {
            case 1, 6: return "DOVIWithHDR10"
            case 2: return "DOVIWithSDR"
            case 4: return "DOVIWithHLG"
            default: return "DOVI"
            }
        }
        switch stream["colorTrc"].string {
        case "smpte2084": return "HDR10"
        case "arib-std-b67": return "HLG"
        default: return "SDR"
        }
    }

    // MARK: Direct play

    /// Whether the player described by a Jellyfin device profile can play a source without conversion.
    static func canDirectPlay(_ source: JSON, request: PlexNode, audioIndex: Int?, subtitleIndex: Int?) -> Bool {
        // `false` turns direct play off. An absent value leaves it on.
        if request["EnableDirectPlay"].value != nil, !request["EnableDirectPlay"].bool { return false }

        if let limit = request["MaxStreamingBitrate"].int, let bitrate = source["Bitrate"] as? Int, bitrate > limit {
            return false
        }

        let profile = request["DeviceProfile"]
        guard profile.value != nil else { return true }

        let streams = source["MediaStreams"] as? [JSON] ?? []
        let video = streams.first { $0["Type"] as? String == "Video" }
        let audio = streams.first { $0["Type"] as? String == "Audio" && $0["Index"] as? Int == audioIndex }
            ?? streams.first { $0["Type"] as? String == "Audio" }

        let isFormatSupported = profile["DirectPlayProfiles"].array.contains { entry in
            guard entry["Type"].string == nil || entry["Type"].string == "Video" else { return false }
            return list(entry["Container"], allows: source["Container"] as? String)
                && list(entry["VideoCodec"], allows: video?["Codec"] as? String)
                && list(entry["AudioCodec"], allows: audio?["Codec"] as? String)
        }
        guard isFormatSupported else { return false }
        guard meetsRangeConditions(video, profile: profile) else { return false }

        if let subtitleIndex, subtitleIndex >= 0,
           let subtitle = streams.first(where: { $0["Type"] as? String == "Subtitle" && $0["Index"] as? Int == subtitleIndex }) {
            let method = subtitle["IsExternal"] as? Bool == true ? "External" : "Embed"
            return profile["SubtitleProfiles"].array.contains { entry in
                entry["Method"].string == method && list(entry["Format"], allows: subtitle["Codec"] as? String)
            }
        }
        return true
    }

    /// Aliases for formats that Plex and Jellyfin name differently.
    private static let aliases: [String: Set<String>] = [
        "srt": ["srt", "subrip"],
        "subrip": ["srt", "subrip"],
        "ass": ["ass", "ssa"],
        "ssa": ["ass", "ssa"],
        "h265": ["h265", "hevc"],
        "hevc": ["h265", "hevc"],
        "mpegts": ["mpegts", "ts"],
        "ts": ["mpegts", "ts"],
        "mkv": ["mkv", "matroska"],
        "dts": ["dts", "dca"],
        "pgssub": ["pgssub", "pgs"],
        "dvdsub": ["dvdsub", "vobsub"],
    ]

    /// Jellyfin profiles hold comma-separated lists, where an empty list allows everything.
    private static func list(_ node: PlexNode, allows value: String?) -> Bool {
        guard let list = node.string, let value = value?.lowercased() else { return true }
        let allowed = Set(list.lowercased().components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) })
        return !allowed.isDisjoint(with: aliases[value] ?? [value])
    }

    private static func meetsRangeConditions(_ video: JSON?, profile: PlexNode) -> Bool {
        guard let video, let range = video["VideoRangeType"] as? String else { return true }

        return profile["CodecProfiles"].array
            .filter { $0["Type"].string == "Video" && list($0["Codec"], allows: video["Codec"] as? String) }
            .flatMap { $0["Conditions"].array }
            .filter { $0["Property"].string == "VideoRangeType" }
            .allSatisfy { condition in
                let values = (condition["Value"].string ?? "").components(separatedBy: "|")
                switch condition["Condition"].string {
                case "EqualsAny", "Equals": return values.contains(range)
                case "NotEquals": return !values.contains(range)
                default: return true
                }
            }
    }

    // MARK: Conversion

    /// Query for Plex's transcoder. The same values are sent to its decision and playlist endpoints.
    static func transcodeQuery(
        itemID: String,
        mediaIndex: Int,
        sessionID: String,
        maxBitrate: Int?,
        burnsSubtitle: Bool,
        device: PlexDevice
    ) -> [(String, String)] {
        var query: [(String, String)] = [
            ("path", "/library/metadata/\(itemID)"),
            ("mediaIndex", "\(mediaIndex)"),
            ("partIndex", "0"),
            ("protocol", "hls"),
            ("fastSeek", "1"),
            ("directPlay", "0"),
            ("directStream", "1"),
            ("directStreamAudio", "1"),
            ("subtitles", burnsSubtitle ? "burn" : "none"),
            ("session", sessionID),
            ("X-Plex-Session-Identifier", sessionID),
            (
                "X-Plex-Client-Profile-Extra",
                "add-transcode-target(type=videoProfile&context=streaming&protocol=hls&container=mpegts"
                    // Plex drops the whole entry if it doesn't replace the one its own iOS profile already has.
                    + "&videoCodec=h264&audioCodec=aac,ac3,eac3&replace=true)"
            ),
        ]
        // Plex counts in kilobits. The upper bound is what the app sends for "no limit".
        if let maxBitrate, maxBitrate < 200_000_000 {
            query.append(("maxVideoBitrate", "\(max(maxBitrate / 1000, 200))"))
        }
        return query + device.headers
    }

    // MARK: Session

    /// Plex wants the length of the video in each progress report, and Jellyfin's reports don't hold it.
    static func makeSessionID(duration: Int) -> String {
        "plex-\(duration)-\(UUID().uuidString)"
    }

    static func duration(ofSession id: String) -> Int? {
        let parts = id.components(separatedBy: "-")
        return parts.count > 2 && parts[0] == "plex" ? Int(parts[1]) : nil
    }
}
