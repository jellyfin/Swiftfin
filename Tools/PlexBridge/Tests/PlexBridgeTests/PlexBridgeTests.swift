//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
@testable import PlexBridge
import XCTest

final class PlexBridgeTests: XCTestCase {

    private let translator = PlexTranslator(serverID: "server")

    private func node(_ json: String) throws -> PlexNode {
        try PlexNode(JSONSerialization.jsonObject(with: Data(json.utf8)))
    }

    // MARK: URLs

    func testBridgeURLs() throws {
        let server = try XCTUnwrap(URL(string: "https://example.com:32400/base"))
        let bridge = PlexBridge.bridgeURL(forPlexServer: server)

        XCTAssertTrue(PlexBridge.isPlex(bridge))
        XCTAssertFalse(PlexBridge.isPlex(server))
        XCTAssertEqual(PlexBridge.bridgeURL(forPlexServer: bridge), bridge)
        XCTAssertEqual(PlexBridge.plexBaseURL(from: bridge.appendingPathComponent("Items/1")), server)
        XCTAssertEqual(PlexBridge.bridgePath(of: bridge.appendingPathComponent("Items/1")), ["Items", "1"])
    }

    func testPlayerURLs() throws {
        let server = try XCTUnwrap(URL(string: "http://player-url-test:32400"))
        PlexCredentials.register(.init(token: "secret", userID: "1", userName: "A"), for: server)

        let tag = PlexEncoding.encode("/library/parts/9/123/file.mkv")
        let stream = try XCTUnwrap(URL(string: "http://player-url-test:32400/plex-bridge/Videos/5/stream?static=true&tag=\(tag)&ApiKey=x"))
        XCTAssertEqual(
            PlexBridge.playerURL(for: stream).absoluteString,
            "http://player-url-test:32400/library/parts/9/123/file.mkv?X-Plex-Token=secret"
        )

        let subtitle = try XCTUnwrap(URL(string: "http://player-url-test:32400/plex-bridge/library/streams/7"))
        XCTAssertEqual(
            PlexBridge.playerURL(for: subtitle).absoluteString,
            "http://player-url-test:32400/library/streams/7?X-Plex-Token=secret"
        )

        let jellyfin = try XCTUnwrap(URL(string: "http://jellyfin/Videos/5/stream?ApiKey=x"))
        XCTAssertEqual(PlexBridge.playerURL(for: jellyfin), jellyfin)
    }

    // MARK: Identity

    func testCredentialsRoundTrip() {
        let credentials = PlexCredentials(token: "abc", userID: "7", userName: "Zoë, \"Z\"")
        XCTAssertEqual(PlexCredentials(accessToken: credentials.accessToken), credentials)
        XCTAssertNil(PlexCredentials(accessToken: "a Jellyfin token"))
    }

    func testAuthorizationFields() {
        let fields = PlexDevice.fields(ofAuthorization: "MediaBrowser Device=\"Living%20Room\", DeviceId=\"id\", Token=\"plex1.abc\"")
        XCTAssertEqual(fields, ["Device": "Living Room", "DeviceId": "id", "Token": "plex1.abc"])
    }

    func testPersonRoundTrip() {
        let person = PlexPerson(field: "actor", tagID: "12", name: "J. Doe", thumb: "https://example.com/a.jpg")
        XCTAssertEqual(PlexPerson(id: person.id), person)
        XCTAssertNil(PlexPerson(id: "12"))
        XCTAssertEqual(PlexPerson.studioName(PlexPerson.studioID("A & B, Inc.")), "A & B, Inc.")
    }

    // MARK: Items

    func testEpisode() throws {
        let item = try XCTUnwrap(translator.item(node("""
        {"ratingKey":"6","type":"episode","title":"Two","index":2,"parentIndex":1,"parentRatingKey":"4",
         "grandparentRatingKey":"3","grandparentTitle":"Show","duration":90000,"viewOffset":45000,"thumb":"/t"}
        """)))

        XCTAssertEqual(item["Type"] as? String, "Episode")
        XCTAssertEqual(item["SeriesId"] as? String, "3")
        XCTAssertEqual(item["SeasonId"] as? String, "4")
        XCTAssertEqual(item["RunTimeTicks"] as? Int, 900_000_000)

        let userData = try XCTUnwrap(item["UserData"] as? [String: Any])
        XCTAssertEqual(userData["PlaybackPositionTicks"] as? Int, 450_000_000)
        XCTAssertEqual(userData["PlayedPercentage"] as? Double, 50)
        XCTAssertEqual(userData["Played"] as? Bool, false)
    }

    func testShowProgress() throws {
        let userData = try translator.userData(node(#"{"ratingKey":"3","type":"show","leafCount":6,"viewedLeafCount":2}"#))
        XCTAssertEqual(userData["UnplayedItemCount"] as? Int, 4)
        XCTAssertEqual(userData["Played"] as? Bool, false)
    }

    func testRatingsPreferIMDb() throws {
        let item = try XCTUnwrap(translator.item(node("""
        {"ratingKey":"1","type":"movie","title":"M","rating":9.1,"audienceRating":8.0,
         "ratingImage":"rottentomatoes://image.rating.ripe",
         "Rating":[{"image":"imdb://image.rating","type":"audience","value":7.4}]}
        """)))
        XCTAssertEqual(item["CommunityRating"] as? Double, 7.4)
        XCTAssertEqual(try XCTUnwrap(item["CriticRating"] as? Double), 91, accuracy: 0.001)
    }

    func testMusicLibrariesAreHidden() throws {
        XCTAssertNil(try translator.library(node(#"{"key":"4","type":"artist","title":"Music"}"#)))
        XCTAssertNotNil(try translator.library(node(#"{"key":"1","type":"movie","title":"Movies"}"#)))
    }

    func testMarkers() throws {
        let segments = try translator.segments(node("""
        {"Marker":[{"type":"intro","startTimeOffset":1000,"endTimeOffset":31000},{"type":"credits","startTimeOffset":50000,"endTimeOffset":60000}]}
        """), itemID: "5")
        XCTAssertEqual(segments.map { $0["Type"] as? String }, ["Intro", "Outro"])
        XCTAssertEqual(segments.first?["EndTicks"] as? Int, 310_000_000)
    }

    // MARK: Playback

    private func source() throws -> [String: Any] {
        let item = try node("""
        {"ratingKey":"2","duration":60000,"Media":[{"id":1,"bitrate":8000,"container":"mkv","Part":[{"id":1,"key":"/library/parts/1/2/file.mkv",
         "Stream":[{"id":1,"streamType":1,"codec":"hevc","index":0,"colorTrc":"smpte2084"},
                   {"id":2,"streamType":2,"codec":"dca","index":1,"selected":true},
                   {"id":3,"streamType":3,"codec":"pgs","index":2},
                   {"id":4,"streamType":3,"codec":"srt","key":"/library/streams/4"}]}]}]}
        """)
        return try XCTUnwrap(PlexPlayback.mediaSources(for: item).first)
    }

    func testMediaStreams() throws {
        let streams = try XCTUnwrap(source()["MediaStreams"] as? [[String: Any]])
        XCTAssertEqual(streams.map { $0["Index"] as? Int }, [0, 1, 2, 3])
        XCTAssertEqual(streams.map { $0["Codec"] as? String }, ["hevc", "dts", "pgssub", "srt"])
        XCTAssertEqual(streams[0]["VideoRangeType"] as? String, "HDR10")
        XCTAssertEqual(streams[2]["DeliveryMethod"] as? String, "Embed")
        XCTAssertEqual(streams[3]["DeliveryUrl"] as? String, "/library/streams/4")
    }

    private func canDirectPlay(_ request: String, subtitle: Int = -1) throws -> Bool {
        try PlexPlayback.canDirectPlay(source(), request: node(request), audioIndex: 1, subtitleIndex: subtitle)
    }

    func testDirectPlayDecision() throws {
        XCTAssertTrue(try canDirectPlay("{}"))
        XCTAssertFalse(try canDirectPlay(#"{"EnableDirectPlay":false}"#))
        XCTAssertFalse(try canDirectPlay(#"{"MaxStreamingBitrate":4000000}"#))
        XCTAssertTrue(try canDirectPlay(#"{"DeviceProfile":{"DirectPlayProfiles":[{"Type":"Video"}]}}"#))
        XCTAssertFalse(try canDirectPlay(#"{"DeviceProfile":{"DirectPlayProfiles":[{"Type":"Video","Container":"mp4,mov"}]}}"#))
        XCTAssertFalse(try canDirectPlay(#"{"DeviceProfile":{"DirectPlayProfiles":[{"Type":"Video"}]}}"#, subtitle: 2))

        let sdrOnly = """
        {"DeviceProfile":{"DirectPlayProfiles":[{"Type":"Video"}],"CodecProfiles":[{"Type":"Video","Codec":"hevc",
         "Conditions":[{"Condition":"EqualsAny","Property":"VideoRangeType","Value":"SDR"}]}]}}
        """
        XCTAssertFalse(try canDirectPlay(sdrOnly))
    }

    func testSessionKeepsDuration() {
        XCTAssertEqual(PlexPlayback.duration(ofSession: PlexPlayback.makeSessionID(duration: 1234)), 1234)
        XCTAssertNil(PlexPlayback.duration(ofSession: UUID().uuidString))
    }
}
