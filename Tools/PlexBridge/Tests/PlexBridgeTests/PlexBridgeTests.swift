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

    // MARK: Account

    private func resources() throws -> [PlexServer] {
        try PlexServer.servers(from: node("""
        [{"name":"Player","provides":"player","clientIdentifier":"p","accessToken":"t"},
         {"name":"Tower","provides":"server","clientIdentifier":"abc","accessToken":"t","httpsRequired":false,"connections":[
          {"protocol":"https","address":"1.2.3.4","port":8443,"uri":"https://relay.plex.direct:8443","local":false,"relay":true},
          {"protocol":"https","address":"9.9.9.9","port":32400,"uri":"https://remote.plex.direct:32400","local":false,"relay":false},
          {"protocol":"https","address":"192.168.0.5","port":32400,"uri":"https://home.plex.direct:32400","local":true,"relay":false},
          {"protocol":"https","address":"172.17.0.2","port":32400,"uri":"https://docker.plex.direct:32400","local":true,"relay":false}]}]
        """))
    }

    func testServersFromAccount() throws {
        let servers = try resources()
        XCTAssertEqual(servers.map(\.name), ["Tower"])
        XCTAssertEqual(servers[0].connections.map { $0.url.host }, [
            "home.plex.direct", "docker.plex.direct", "192.168.0.5", "172.17.0.2", "remote.plex.direct", "relay.plex.direct",
        ])
    }

    func testConnectionOrder() throws {
        let connections = try resources()[0].connections
        func hosts(_ answered: Set<Int>) -> [String?] {
            PlexServer.ordered(connections, answered: answered).map { $0.url.host }
        }
        XCTAssertEqual(hosts([]), [])
        // At home, with and without the secure local address.
        XCTAssertEqual(hosts([0, 2, 4, 5]), ["home.plex.direct", "remote.plex.direct", "relay.plex.direct"])
        XCTAssertEqual(hosts([2, 5]), ["192.168.0.5", "remote.plex.direct", "relay.plex.direct"])
        // Away from home.
        XCTAssertEqual(hosts([4]), ["remote.plex.direct", "home.plex.direct", "docker.plex.direct", "relay.plex.direct"])
    }

    func testSignInURL() throws {
        let device = PlexDevice(clientID: "id 1", name: "My iPhone", version: "1")
        let pin = PlexAccount.Pin(id: "1", code: "a+b", expiration: Date())
        let url = try XCTUnwrap(PlexAccount(device: device).signInURL(for: pin)).absoluteString
        XCTAssertTrue(url.hasPrefix("https://app.plex.tv/auth#?clientID=id%201&code=a%2Bb&context%5Bdevice%5D%5Bproduct%5D=Samazon%20Prime"), url)
    }

    func testUsableConnectionsIgnoresOtherServers() async {
        let url = URL(string: "http://127.0.0.1:1")!
        let server = PlexServer(id: "abc", name: "Tower", connections: [.init(url: url, reach: .local)])
        let usable = await server.usableConnections(device: PlexDevice(clientID: "x", name: "x", version: "1"))
        XCTAssertEqual(usable, [])
    }

    /// The app hides the play button from users who lack this permission.
    func testUserMayPlay() throws {
        let user = PlexRouter.user(PlexCredentials(token: "t", userID: "u", userName: "n"))
        let policy = try XCTUnwrap(user["Policy"] as? [String: Any])
        XCTAssertEqual(policy["EnableMediaPlayback"] as? Bool, true)
        // The app's models can't be read without these two.
        XCTAssertNotNil(policy["AuthenticationProviderId"])
        XCTAssertNotNil(policy["PasswordResetProviderId"])
    }

    // MARK: Watchlist

    func testWatchlistTitles() {
        XCTAssertEqual(PlexWatchlist.titleID(guid: "plex://movie/5d776"), "5d776")
        XCTAssertEqual(PlexWatchlist.titleID(guid: "plex://show/5d9c0"), "5d9c0")
        XCTAssertNil(PlexWatchlist.titleID(guid: "plex://episode/5d9c1"))
        XCTAssertNil(PlexWatchlist.titleID(guid: "local://1"))
        XCTAssertNil(PlexWatchlist.titleID(guid: nil))
    }

    func testWatchlistIsShownAsFavorites() throws {
        let translator = PlexTranslator(serverID: "s", watchlist: ["plex://movie/1"])
        XCTAssertEqual(try translator.userData(node(#"{"ratingKey":"1","guid":"plex://movie/1"}"#))["IsFavorite"] as? Bool, true)
        XCTAssertEqual(try translator.userData(node(#"{"ratingKey":"2","guid":"plex://movie/2"}"#))["IsFavorite"] as? Bool, false)
        XCTAssertEqual(try translator.userData(node(#"{"ratingKey":"3"}"#))["IsFavorite"] as? Bool, false)
    }

    func testSignInsWithoutAnAccountTokenStillWork() throws {
        let saved = "plex1." + PlexEncoding.encode(#"{"token":"t","userID":"u","userName":"n"}"#)
        XCTAssertEqual(try XCTUnwrap(PlexCredentials(accessToken: saved)).watchlistToken, "t")

        let current = PlexCredentials(token: "t", userID: "u", userName: "n", accountToken: "a")
        XCTAssertEqual(try XCTUnwrap(PlexCredentials(accessToken: current.accessToken)).watchlistToken, "a")
    }
}
