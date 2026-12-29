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

/// A Jellyfin API request, as sent by the app.
struct PlexBridgeRequest: Sendable {

    var method: String
    var url: URL
    var authorization: String?
    var body: Data?

    /// Query values keyed by lowercased name. Lists may repeat a name or be separated by commas.
    var query: [String: [String]] {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        return items.reduce(into: [:]) { result, item in
            guard let value = item.value, !value.isEmpty else { return }
            result[item.name.lowercased(), default: []].append(value)
        }
    }
}

struct PlexBridgeResponse: Sendable {

    var statusCode = 200
    var contentType = "application/json"
    var data = Data()

    static let noContent = PlexBridgeResponse(statusCode: 204)

    static func json(_ object: Any) throws -> PlexBridgeResponse {
        try PlexBridgeResponse(data: JSONSerialization.data(withJSONObject: object, options: .fragmentsAllowed))
    }

    static func list(_ items: [[String: Any]], total: Int? = nil, start: Int = 0) throws -> PlexBridgeResponse {
        try json(["Items": items, "TotalRecordCount": total ?? items.count, "StartIndex": start] as [String: Any])
    }
}

/// Answers Jellyfin API requests using a Plex server.
struct PlexRouter {

    typealias JSON = [String: Any]

    /// The Jellyfin version whose replies are imitated. It only has to satisfy the app's version check.
    static let imitatedVersion = "12.1.0"

    let client: PlexClient
    let account: PlexClient
    let request: PlexBridgeRequest
    let query: [String: [String]]
    let watchlist: Set<String>

    // MARK: Entry

    static func respond(to request: PlexBridgeRequest) async throws -> PlexBridgeResponse {
        guard let baseURL = PlexBridge.plexBaseURL(from: request.url) else { throw PlexError(statusCode: 400) }

        let fields = request.authorization.map(PlexDevice.fields(ofAuthorization:)) ?? [:]
        let device = fields.isEmpty ? PlexDevice.current : PlexDevice.update(from: fields)

        let credentials: PlexCredentials?
        if let provided = fields["Token"].flatMap(PlexCredentials.init(accessToken:)) {
            PlexCredentials.register(provided, for: baseURL)
            credentials = provided
        } else {
            credentials = PlexCredentials.registered(for: baseURL)
        }

        let path = PlexBridge.bridgePath(of: request.url)
        let router = await PlexRouter(
            client: PlexClient(baseURL: baseURL, credentials: credentials, device: device),
            account: PlexClient(baseURL: PlexClient.accountURL, credentials: nil, device: device),
            request: request,
            query: request.query,
            watchlist: watchlist(for: path, request: request, credentials: credentials, device: device)
        )
        return try await router.route(path)
    }

    /// Fetches the Watchlist for replies that hold items.
    private static func watchlist(
        for path: [String],
        request: PlexBridgeRequest,
        credentials: PlexCredentials?,
        device: PlexDevice
    ) async -> Set<String> {
        let path = path.map { $0.lowercased() }
        guard let first = path.first, ["items", "useritems", "shows", "userplayeditems"].contains(first) else { return [] }
        guard path.count < 3 || !["images", "playbackinfo"].contains(path[2]) else { return [] }

        // The item's own page and the list of favorites should show changes made in other Plex apps.
        let isItemPage = first == "items" && path.count == 2 && !["latest", "filters", "filters2"].contains(path[1])
        let isFavorites = first == "items" && isFavoritesOnly(request.query)
        return await PlexWatchlist.shared.guids(for: credentials, device: device, isCurrent: isItemPage || isFavorites)
    }

    private static func isFavoritesOnly(_ query: [String: [String]]) -> Bool {
        let filters = (query["filters"] ?? []).flatMap { $0.components(separatedBy: ",") }
        return filters.contains { $0.hasPrefix("IsFavorite") || $0 == "Likes" } || query["isfavorite"]?.first == "true"
    }

    // Server identifiers aren't shown or compared for single items, so replies use the address.
    private var translator: PlexTranslator {
        PlexTranslator(serverID: client.baseURL.absoluteString, watchlist: watchlist)
    }

    private func value(_ name: String) -> String? {
        query[name.lowercased()]?.first
    }

    private func values(_ name: String) -> [String] {
        (query[name.lowercased()] ?? []).flatMap { $0.components(separatedBy: ",") }.filter { !$0.isEmpty }
    }

    /// Names can hold commas, so these are only ever repeated.
    private func names(_ name: String) -> [String] {
        (query[name.lowercased()] ?? []).flatMap { $0.components(separatedBy: "|") }.filter { !$0.isEmpty }
    }

    private var body: PlexNode {
        PlexNode(request.body.flatMap { try? JSONSerialization.jsonObject(with: $0) })
    }

    private var start: Int {
        value("startIndex").flatMap(Int.init) ?? 0
    }

    private var limit: Int? {
        value("limit").flatMap(Int.init)
    }

    private func page(_ items: [PlexNode], total: Int? = nil) throws -> PlexBridgeResponse {
        let remaining = items.dropFirst(start)
        let slice = limit.map { Array(remaining.prefix($0)) } ?? Array(remaining)
        return try .list(translator.items(slice), total: total ?? items.count, start: start)
    }

    // MARK: Routes

    private func route(_ path: [String]) async throws -> PlexBridgeResponse {
        let lowercased = path.map { $0.lowercased() }
        let id = path.count > 1 ? path[1] : ""

        switch (request.method, lowercased.first ?? "", lowercased.dropFirst().first ?? "", lowercased.dropFirst(2).first ?? "") {

        // Server and account
        case ("GET", "system", "info", _): return try await systemInfo()
        case ("GET", "quickconnect", "enabled", _): return try .json(true)
        case ("POST", "quickconnect", "initiate", _): return try await startLinking()
        case ("GET", "quickconnect", "connect", _): return try await linkingState()
        case ("POST", "users", "authenticatewithquickconnect", _): return try await signInWithLink()
        case ("POST", "users", "authenticatebyname", _): return try await signInWithPassword()
        case ("GET", "users", "public", _): return try .json([Any]())
        case ("GET", "users", _, _): return try .json(user())
        case ("GET", "branding", "configuration", _): return try .json(JSON())
        case ("POST", "sessions", "logout", _), ("POST", "sessions", "capabilities", _): return .noContent

        // Browsing
        case ("GET", "userviews", _, _): return try await .list(libraries())
        case ("GET", "useritems", "resume", _): return try await resumeItems()
        case ("GET", "shows", "nextup", _): return try await nextUp()
        case ("GET", "shows", _, "seasons"): return try await children(of: id, type: "season")
        case ("GET", "shows", _, "episodes"): return try await episodes(seriesID: id)
        case ("GET", "items", "", _): return try await items()
        case ("GET", "items", "latest", _): return try await latest()
        case ("GET", "items", "filters", _): return try await filters()
        case ("GET", "items", "filters2", _): return try await genreFilters()
        case ("GET", "items", _, "images") where path.count > 3: return try await image()
        case ("GET", "items", _, "similar"): return try await similar(to: id)
        case ("GET", "items", _, "specialfeatures"): return try await extras(of: id, areTrailers: false)
        case ("GET", "items", _, "localtrailers"): return try await extras(of: id, areTrailers: true)
        case ("GET", "items", _, ""): return try await fullItem(id)
        case ("GET", "genres", _, _): return try await genres()

        // Playback
        case ("POST", "items", _, "playbackinfo"), ("GET", "items", _, "playbackinfo"): return try await playbackInfo(id)
        case ("GET", "playback", "bitratetest", _): return bitrateTest()
        case ("GET", "mediasegments", _, _): return try await segments(of: id)
        case ("POST", "sessions", "playing", "stopped"): return try await report(state: "stopped")
        case ("POST", "sessions", "playing", _): return try await report(state: body["IsPaused"].bool ? "paused" : "playing")
        case ("POST", "userplayeditems", _, _): return try await setPlayed(id, true)
        case ("DELETE", "userplayeditems", _, _): return try await setPlayed(id, false)

        case ("POST", "userfavoriteitems", _, _): return try await setFavorite(id, true)
        case ("DELETE", "userfavoriteitems", _, _): return try await setFavorite(id, false)

        // Parts of Jellyfin that Plex has no equivalent for, or that aren't supported yet. Rows the app
        // builds from these stay hidden when they are empty.
        case ("GET", "items", _, "collections"),
             ("GET", "videos", _, "additionalparts"),
             ("GET", "livetv", _, _),
             ("GET", "studios", _, _),
             ("GET", "persons", _, _):
            return try .list([])

        default:
            throw PlexError(statusCode: request.method == "GET" ? 404 : 501)
        }
    }

    // MARK: Server and account

    private func systemInfo() async throws -> PlexBridgeResponse {
        let identity = try await client.get("/identity")
        guard let id = identity["machineIdentifier"].string else { throw PlexError(statusCode: 502) }

        // Plex only gives its name to people who are signed in.
        var name = PlexServerName.stored(id: id)
        if client.credentials != nil, let current = try? await client.get("/")["friendlyName"].string {
            PlexServerName.store(current, id: id)
            name = current
        }
        return try .json([
            "Id": id,
            "ServerName": name ?? "Plex",
            "Version": Self.imitatedVersion,
            "ProductName": "Plex Media Server",
            "StartupWizardCompleted": true,
        ] as JSON)
    }

    private func user() throws -> JSON {
        guard let credentials = client.credentials else { throw PlexError(statusCode: 401) }
        return Self.user(credentials)
    }

    static func user(_ credentials: PlexCredentials) -> JSON {
        [
            "Id": credentials.userID,
            "Name": credentials.userName,
            "HasPassword": true,
            "Configuration": [
                "EnableNextEpisodeAutoPlay": true,
                "PlayDefaultAudioTrack": true,
                "RememberAudioSelections": true,
                "RememberSubtitleSelections": true,
                "SubtitleMode": "Default",
                "DisplayMissingEpisodes": false,
                "HidePlayedInLatest": false,
                "GroupedFolders": [String](),
                "LatestItemsExcludes": [String](),
                "MyMediaExcludes": [String](),
                "OrderedViews": [String](),
            ] as JSON,
            // Plex enforces its own permissions. The app hides the play button without this one.
            "Policy": [
                "AuthenticationProviderId": "Plex",
                "PasswordResetProviderId": "Plex",
                "EnableMediaPlayback": true,
                "EnableAudioPlaybackTranscoding": true,
                "EnableVideoPlaybackTranscoding": true,
                "EnablePlaybackRemuxing": true,
                "EnableRemoteAccess": true,
                "EnableAllFolders": true,
                "EnableUserPreferenceAccess": true,
                "EnableContentDownloading": false,
                "EnableLiveTvAccess": false,
                "EnableLiveTvManagement": false,
                "IsAdministrator": false,
                "IsDisabled": false,
                "IsHidden": false,
            ] as JSON,
        ]
    }

    /// Plex's short code, typed at plex.tv/link, works like Jellyfin's Quick Connect.
    private func startLinking() async throws -> PlexBridgeResponse {
        let pin = try await account.json("/api/v2/pins", method: "POST")
        guard let id = pin["id"].string, let code = pin["code"].string else { throw PlexError(statusCode: 502) }
        return try .json(["Secret": id, "Code": code, "Authenticated": false] as JSON)
    }

    private func linkedToken(pinID: String?) async throws -> String? {
        guard let pinID, Int(pinID) != nil else { throw PlexError(statusCode: 400) }
        if let token = PlexAccount.approvedToken(pinID: pinID) { return token }
        return try await account.get("/api/v2/pins/\(pinID)")["authToken"].string
    }

    private func linkingState() async throws -> PlexBridgeResponse {
        let secret = value("secret")
        let isLinked = try await linkedToken(pinID: secret) != nil
        return try .json(["Secret": secret ?? "", "Authenticated": isLinked] as JSON)
    }

    private func signInWithLink() async throws -> PlexBridgeResponse {
        guard let token = try await linkedToken(pinID: body["Secret"].string) else { throw PlexError(statusCode: 401) }
        return try await signIn(accountToken: token)
    }

    private func signInWithPassword() async throws -> PlexBridgeResponse {
        let reply = try await account.json("/api/v2/users/signin", method: "POST", form: [
            ("login", body["Username"].string ?? ""),
            ("password", body["Pw"].string ?? ""),
            ("rememberMe", "true"),
        ])
        guard let token = reply["authToken"].string else { throw PlexError(statusCode: 401) }
        return try await signIn(accountToken: token)
    }

    /// Swaps an account token for the one this server accepts. The two differ when a server is shared.
    private func signIn(accountToken: String) async throws -> PlexBridgeResponse {
        let signedIn = PlexClient(
            baseURL: PlexClient.accountURL,
            credentials: PlexCredentials(token: accountToken, userID: "", userName: ""),
            device: client.device
        )
        async let userReply = signedIn.get("/api/v2/user")
        async let resourcesReply = signedIn.get("/api/v2/resources", query: [("includeHttps", "1")])
        async let identityReply = client.get("/identity")

        let (user, resources, identity) = try await (userReply, resourcesReply, identityReply)
        let machineID = identity["machineIdentifier"].string

        guard let server = resources.array.first(where: { $0["clientIdentifier"].string == machineID }),
              let serverToken = server["accessToken"].string,
              let userID = user["uuid"].string ?? user["id"].string
        else {
            // This account can't use this server.
            throw PlexError(statusCode: 403)
        }

        let credentials = PlexCredentials(
            token: serverToken,
            // The app identifies people by this alone, and one account can use several servers.
            userID: userID + "-" + (machineID ?? "").prefix(8),
            userName: user["title"].string ?? user["username"].string ?? "Plex",
            accountToken: accountToken
        )
        PlexCredentials.register(credentials, for: client.baseURL)
        return try .json([
            "AccessToken": credentials.accessToken,
            "ServerId": machineID ?? "",
            "User": Self.user(credentials),
        ] as JSON)
    }

    // MARK: Libraries

    private struct Section {
        let key: String
        let type: String
    }

    private func sections() async throws -> [Section] {
        try await client.get("/library/sections")["Directory"].array.compactMap { directory in
            guard let key = directory["key"].string,
                  let type = directory["type"].string, ["movie", "show"].contains(type) else { return nil }
            return Section(key: key, type: type)
        }
    }

    private func libraries() async throws -> [JSON] {
        try await client.get("/library/sections")["Directory"].array.compactMap(translator.library)
    }

    /// The sections a request covers: its parent when that is a library, or otherwise all of them.
    private func requestedSections() async throws -> [Section] {
        let all = try await sections()
        guard let key = value("parentId").flatMap(PlexTranslator.sectionKey) else { return all }
        return all.filter { $0.key == key }
    }

    // MARK: Item queries

    private func metadata(_ id: String, query: [(String, String)] = []) async throws -> PlexNode {
        let reply = try await client.get("/library/metadata/\(id)", query: query)
        guard let item = reply["Metadata"].array.first else { throw PlexError(statusCode: 404) }
        return item
    }

    private func items() async throws -> PlexBridgeResponse {
        let ids = values("ids")
        if !ids.isEmpty {
            let sectionKeys = ids.compactMap(PlexTranslator.sectionKey)
            if !sectionKeys.isEmpty {
                let requested = Set(ids)
                return try await .list(libraries().filter { requested.contains($0["Id"] as? String ?? "") })
            }
            return try await page(client.get("/library/metadata/" + ids.joined(separator: ","))["Metadata"].array)
        }

        if let term = value("searchTerm") {
            return try await search(term)
        }

        if let parent = value("parentId"), PlexTranslator.sectionKey(parent) == nil {
            return try await items(inParent: parent)
        }
        return try await browse()
    }

    private static let typeNumbers = ["Movie": 1, "Series": 2, "Season": 3, "Episode": 4, "BoxSet": 18]

    private func typeNumbers(in section: Section) -> [Int] {
        let supported = section.type == "movie" ? [1, 18] : [2, 3, 4, 18]
        let requested = values("includeItemTypes")
        guard !requested.isEmpty else { return [supported[0]] }
        return requested.compactMap { Self.typeNumbers[$0] }.filter(supported.contains)
    }

    /// Plex answers for one library and one type at a time, so wider requests are merged here.
    private func browse() async throws -> PlexBridgeResponse {
        struct Query {
            let path: String
            let parameters: [(String, String)]
        }

        var queries: [Query] = []
        for section in try await requestedSections() {
            for type in typeNumbers(in: section) {
                guard let filters = try await plexFilters(section: section, type: type) else { continue }
                var parameters = [("type", "\(type)")] + filters
                if let sort = plexSort(type: type) {
                    parameters.append(("sort", sort))
                }
                // Names before "A" are the ones Plex files under "#".
                let list = value("nameLessThan") == nil ? "all" : "firstCharacter/%23"
                let path = "/library/sections/\(section.key)/\(list)"
                if Self.isFavoritesOnly(query) {
                    queries += watchlistFilters(type: type).map { Query(path: path, parameters: parameters + [$0]) }
                } else {
                    queries.append(Query(path: path, parameters: parameters))
                }
            }
        }

        let isSingle = queries.count == 1
        let offset = isSingle ? start : 0
        let size = limit.map { isSingle ? $0 : start + $0 }

        let replies = try await withThrowingTaskGroup(of: (Int, Data).self) { group in
            for (index, query) in queries.enumerated() {
                let requested = query.parameters + [
                    ("X-Plex-Container-Start", "\(offset)"),
                    ("X-Plex-Container-Size", "\(size ?? 10000)"),
                ]
                group.addTask { try await (index, client.data(query.path, query: requested).0) }
            }
            var results: [(Int, Data)] = []
            for try await result in group {
                results.append(result)
            }
            return results.sorted { $0.0 < $1.0 }
        }
        let containers = try replies.map { try PlexNode(JSONSerialization.jsonObject(with: $0.1))["MediaContainer"] }
        let total = containers.reduce(0) { $0 + ($1["totalSize"].int ?? $1["size"].int ?? 0) }

        if isSingle {
            return try .list(translator.items(containers[0]["Metadata"].array), total: total, start: start)
        }
        return try page(merge(containers.map { $0["Metadata"].array }), total: total)
    }

    /// Asks for the titles on the Watchlist, in groups that fit in a URL.
    private func watchlistFilters(type: Int) -> [(String, String)] {
        let prefix = [1: "plex://movie/", 2: "plex://show/"][type]
        let guids = watchlist.filter { prefix.map($0.hasPrefix) ?? false }.sorted()
        return stride(from: 0, to: guids.count, by: 100).map { start in
            ("guid", guids[start ..< min(start + 100, guids.count)].joined(separator: ","))
        }
    }

    /// Plex's filters for this request, or `nil` when nothing in the section could match them.
    private func plexFilters(section: Section, type: Int) async throws -> [(String, String)]? {
        var result: [(String, String)] = []
        let isTitle = type == 1 || type == 2

        let genres = names("genres")
        if !genres.isEmpty {
            guard isTitle else { return nil }
            let known = try await client.get("/library/sections/\(section.key)/genre")["Directory"].array
            let keys = known.filter { genres.contains($0["title"].string ?? "") }.compactMap { $0["key"].string }
            guard !keys.isEmpty else { return nil }
            result.append(("genre", keys.joined(separator: ",")))
        }

        if let person = values("personIds").first {
            guard isTitle, let person = PlexPerson(id: person) else { return nil }
            result.append((person.field, person.tagID))
        }
        if let studio = values("studioIds").first {
            guard isTitle, let name = PlexPerson.studioName(studio) else { return nil }
            result.append(("studio", name))
        }

        let years = values("years")
        if !years.isEmpty {
            guard type != 18 else { return nil }
            result.append(("year", years.joined(separator: ",")))
        }
        let ratings = names("officialRatings")
        if !ratings.isEmpty {
            guard isTitle else { return nil }
            result.append(("contentRating", ratings.joined(separator: ",")))
        }

        let traits = values("filters")
        if traits.contains("IsPlayed") || value("isPlayed") == "true" {
            guard type != 18 else { return nil }
            result.append((type == 2 ? "show.unwatchedLeaves" : "unwatched", "0"))
        }
        if traits.contains("IsUnplayed") || value("isPlayed") == "false" {
            guard type != 18 else { return nil }
            result.append((type == 2 ? "show.unwatchedLeaves" : "unwatched", "1"))
        }
        if traits.contains("IsResumable") {
            guard type == 1 || type == 4 else { return nil }
            result.append(("inProgress", "1"))
        }

        if let letter = value("nameStartsWith") {
            result.append(("title<", letter))
        }
        // Tags and languages have no dependable equivalent.
        guard names("tags").isEmpty, values("audioLanguages").isEmpty, values("subtitleLanguages").isEmpty else { return nil }
        return result
    }

    private var sortField: String {
        values("sortBy").first ?? "SortName"
    }

    private var isDescending: Bool {
        values("sortOrder").first == "Descending"
    }

    private func plexSort(type: Int) -> String? {
        let fields = [
            "SortName": "titleSort", "Name": "titleSort", "Default": "titleSort",
            "DateCreated": "addedAt", "DateLastContentAdded": type == 2 ? "episode.addedAt" : "addedAt",
            "DatePlayed": "lastViewedAt", "SeriesDatePlayed": "lastViewedAt",
            "PremiereDate": "originallyAvailableAt", "ProductionYear": "year",
            "CommunityRating": "audienceRating", "CriticRating": "rating",
            "Runtime": "duration", "PlayCount": "viewCount", "OfficialRating": "contentRating",
            "Random": "random",
        ]
        let field = fields[sortField] ?? "titleSort"
        if field == "random" { return field }
        // Collections can't be sorted by the fields of what they contain.
        if type == 18 { return isDescending ? "titleSort:desc" : "titleSort" }
        return field + (isDescending ? ":desc" : ":asc")
    }

    private func merge(_ lists: [[PlexNode]]) -> [PlexNode] {
        let all = lists.flatMap { $0 }
        if sortField == "Random" { return all.shuffled() }

        let numberFields = [
            "DateCreated": "addedAt", "DateLastContentAdded": "addedAt", "DatePlayed": "lastViewedAt",
            "SeriesDatePlayed": "lastViewedAt", "ProductionYear": "year", "CommunityRating": "audienceRating",
            "CriticRating": "rating", "Runtime": "duration", "PlayCount": "viewCount",
        ]

        // Offsets keep the order stable between pages when values are equal.
        let isDescending = isDescending
        return all.enumerated().sorted { lhs, rhs in
            let isAscending: Bool?
            if let field = numberFields[sortField] {
                let (left, right) = (lhs.element[field].double ?? 0, rhs.element[field].double ?? 0)
                isAscending = left == right ? nil : left < right
            } else {
                let field = sortField == "PremiereDate" ? "originallyAvailableAt" : "titleSort"
                let left = lhs.element[field].string ?? lhs.element["title"].string ?? ""
                let right = rhs.element[field].string ?? rhs.element["title"].string ?? ""
                let order = left.localizedStandardCompare(right)
                isAscending = order == .orderedSame ? nil : order == .orderedAscending
            }
            guard let isAscending else { return lhs.offset < rhs.offset }
            return isAscending != isDescending
        }
        .map(\.element)
    }

    /// Children of a show, season or collection.
    private func items(inParent parent: String) async throws -> PlexBridgeResponse {
        let types = values("includeItemTypes")
        let wantsEpisodesOnly = types == ["Episode"]

        var found: [PlexNode]
        if wantsEpisodesOnly, value("recursive") == "true" {
            found = try await (client.get("/library/metadata/\(parent)/allLeaves"))["Metadata"].array
            // A season has no leaves below its episodes.
            if found.isEmpty {
                found = try await (client.get("/library/metadata/\(parent)/children"))["Metadata"].array
            }
        } else {
            found = try await (client.get("/library/metadata/\(parent)/children"))["Metadata"].array
        }

        if !types.isEmpty {
            found = found.filter { PlexTranslator.kind($0).map(types.contains) ?? false }
        }
        let traits = values("filters")
        if traits.contains("IsUnplayed") {
            found = found.filter { translator.userData($0)["Played"] as? Bool == false }
        } else if traits.contains("IsPlayed") {
            found = found.filter { translator.userData($0)["Played"] as? Bool == true }
        }
        if sortField == "Random" {
            found.shuffle()
        }
        return try page(found)
    }

    private func search(_ term: String) async throws -> PlexBridgeResponse {
        let types = values("includeItemTypes")
        let count = start + (limit ?? 50)
        let hubs = try await client.get("/hubs/search", query: [("query", term), ("limit", "\(count)")])["Hub"].array

        let section = value("parentId").flatMap(PlexTranslator.sectionKey)
        var seen: Set<String> = []
        let matches = hubs.flatMap { $0["Metadata"].array }.filter { item in
            guard let id = item["ratingKey"].string, let kind = PlexTranslator.kind(item), !seen.contains(id) else { return false }
            guard types.isEmpty || types.contains(kind) else { return false }
            guard section == nil || item["librarySectionID"].string == section else { return false }
            seen.insert(id)
            return true
        }
        return try page(matches)
    }

    private func latest() async throws -> PlexBridgeResponse {
        let requested = try await requestedSections()
        let size = limit ?? 20
        var items: [PlexNode] = []
        for section in requested {
            let isShow = section.type == "show"
            items += try await client.get("/library/sections/\(section.key)/all", query: [
                ("type", isShow ? "2" : "1"),
                ("sort", isShow ? "episode.addedAt:desc" : "addedAt:desc"),
                ("X-Plex-Container-Start", "0"),
                ("X-Plex-Container-Size", "\(size)"),
            ])["Metadata"].array
        }
        return try .json(translator.items(Array(items.prefix(size))))
    }

    private func continueWatching() async throws -> [PlexNode] {
        try await client.get("/hubs/continueWatching/items")["Metadata"].array
    }

    private func resumeItems() async throws -> PlexBridgeResponse {
        let isStarted: (PlexNode) -> Bool = { ($0["viewOffset"].int ?? 0) > 0 }

        guard let parent = value("parentId") else {
            return try await page(continueWatching().filter(isStarted))
        }
        if let key = PlexTranslator.sectionKey(parent) {
            return try await page(continueWatching().filter { isStarted($0) && $0["librarySectionID"].string == key })
        }
        var found = try await client.get("/library/metadata/\(parent)/allLeaves")["Metadata"].array
        if found.isEmpty {
            found = try await client.get("/library/metadata/\(parent)/children")["Metadata"].array
        }
        return try page(found.filter(isStarted).sorted { ($0["lastViewedAt"].int ?? 0) > ($1["lastViewedAt"].int ?? 0) })
    }

    /// Plex mixes started and upcoming episodes in one list. Jellyfin keeps them apart.
    private func nextUp() async throws -> PlexBridgeResponse {
        if let series = value("seriesId") {
            let show = try await metadata(series, query: [("includeOnDeck", "1")])
            return try page(show["OnDeck"]["Metadata"].array)
        }
        return try await page(continueWatching().filter {
            $0["type"].string == "episode" && ($0["viewOffset"].int ?? 0) == 0
        })
    }

    private func children(of id: String, type: String) async throws -> PlexBridgeResponse {
        // Shows also list an "All episodes" entry, which has no identifier.
        let found = try await client.get("/library/metadata/\(id)/children")["Metadata"].array
        return try page(found.filter { $0["type"].string == type })
    }

    private func episodes(seriesID: String) async throws -> PlexBridgeResponse {
        if let season = value("seasonId") {
            return try await children(of: season, type: "episode")
        }
        var found = try await client.get("/library/metadata/\(seriesID)/allLeaves")["Metadata"].array
        if let season = value("season").flatMap(Int.init) {
            found = found.filter { $0["parentIndex"].int == season }
        }
        if let first = value("startItemId"), let index = found.firstIndex(where: { $0["ratingKey"].string == first }) {
            found = Array(found[index...])
        }
        if let id = value("adjacentTo"), let index = found.firstIndex(where: { $0["ratingKey"].string == id }) {
            found = Array(found[max(0, index - 1) ... min(found.count - 1, index + 1)])
        }
        return try page(found)
    }

    private func fullItem(_ id: String) async throws -> PlexBridgeResponse {
        if PlexTranslator.sectionKey(id) != nil {
            guard let library = try await libraries().first(where: { $0["Id"] as? String == id }) else {
                throw PlexError(statusCode: 404)
            }
            return try .json(library)
        }
        if let person = PlexPerson(id: id) {
            return try .json(translator.person(person))
        }
        if let studio = PlexPerson.studioName(id) {
            return try .json(["Id": id, "Name": studio, "Type": "Studio"] as JSON)
        }

        let item = try await metadata(id, query: [("includeChapters", "1"), ("includeMarkers", "1")])
        guard let result = translator.item(item, isFull: true) else { throw PlexError(statusCode: 404) }
        return try .json(result)
    }

    private func similar(to id: String) async throws -> PlexBridgeResponse {
        guard Int(id) != nil else { return try .list([]) }
        return try await page(client.get("/library/metadata/\(id)/similar")["Metadata"].array)
    }

    /// Only extras stored on the server are listed. Trailers streamed from the internet aren't files.
    private func extras(of id: String, areTrailers: Bool) async throws -> PlexBridgeResponse {
        guard Int(id) != nil else { return try .json([Any]()) }
        let extras = try await client.get("/library/metadata/\(id)/extras")["Metadata"].array.filter { extra in
            let key = extra["Media"].array.first?["Part"].array.first?["key"].string
            return key?.hasPrefix("/library/parts/") == true && (extra["subtype"].string == "trailer") == areTrailers
        }
        return try .json(translator.items(extras))
    }

    // MARK: Filters

    private func directory(_ name: String) async throws -> [PlexNode] {
        var result: [PlexNode] = []
        for section in try await requestedSections() {
            result += try await client.get("/library/sections/\(section.key)/\(name)")["Directory"].array
        }
        return result
    }

    private func filters() async throws -> PlexBridgeResponse {
        let years = try await Set(directory("year").compactMap { $0["key"].int })
        let ratings = try await Set(directory("contentRating").compactMap { $0["key"].string }).subtracting(["None"])
        return try .json(["Years": years.sorted(), "OfficialRatings": ratings.sorted()] as JSON)
    }

    private func genreItems() async throws -> [JSON] {
        let titles = try await Set(directory("genre").compactMap { $0["title"].string })
        return titles.sorted().map { ["Id": PlexEncoding.encode($0), "Name": $0] }
    }

    private func genreFilters() async throws -> PlexBridgeResponse {
        try await .json(["Genres": genreItems(), "Tags": [String]()] as JSON)
    }

    private func genres() async throws -> PlexBridgeResponse {
        try await .list(genreItems().map { $0.merging(["Type": "Genre"]) { $1 } })
    }

    // MARK: Images

    /// The image tag holds the Plex path of the picture.
    private func image() async throws -> PlexBridgeResponse {
        guard let path = value("tag").flatMap(PlexEncoding.decode) else { throw PlexError(statusCode: 404) }

        let width = (value("maxWidth") ?? value("width") ?? value("fillWidth")).flatMap(Int.init)
        let height = (value("maxHeight") ?? value("height") ?? value("fillHeight")).flatMap(Int.init)
        let reply: (Data, HTTPURLResponse)

        if width == nil, height == nil {
            reply = try await client.data(path)
        } else {
            // Plex needs both sides and fits the picture inside them, so leave the missing one roomy.
            var query = [
                ("url", path),
                ("width", "\(width ?? (height ?? 0) * 4)"),
                ("height", "\(height ?? (width ?? 0) * 4)"),
                ("minSize", "0"),
                ("upscale", "0"),
            ]
            if let quality = value("quality") {
                query.append(("quality", quality))
            }
            if value("format")?.lowercased() == "png" {
                query.append(("format", "png"))
            }
            reply = try await client.data("/photo/:/transcode", query: query)
        }
        return PlexBridgeResponse(
            contentType: reply.1.value(forHTTPHeaderField: "Content-Type") ?? "image/jpeg",
            data: reply.0
        )
    }

    // MARK: Playback

    private func playbackInfo(_ id: String) async throws -> PlexBridgeResponse {
        let request = body
        let item = try await metadata(id)
        let duration = item["duration"].int ?? 0
        let sessionID = PlexPlayback.makeSessionID(duration: duration)
        let selectedID = request["MediaSourceId"].string
        let maxBitrate = request["MaxStreamingBitrate"].int

        var sources = PlexPlayback.mediaSources(for: item)
        for index in sources.indices where selectedID == nil || sources[index]["Id"] as? String == selectedID {
            var source = sources[index]
            let audioIndex = request["AudioStreamIndex"].int ?? source["DefaultAudioStreamIndex"] as? Int
            let subtitleIndex = request["SubtitleStreamIndex"].int ?? source["DefaultSubtitleStreamIndex"] as? Int

            if !PlexPlayback.canDirectPlay(source, request: request, audioIndex: audioIndex, subtitleIndex: subtitleIndex) {
                source = try await convert(
                    source,
                    itemID: id,
                    mediaIndex: index,
                    sessionID: sessionID,
                    maxBitrate: maxBitrate,
                    audioIndex: audioIndex,
                    subtitleIndex: subtitleIndex,
                    part: item["Media"].array.first { $0["id"].string == source["Id"] as? String }?["Part"].array.first
                )
                sources[index] = source
            }
            // Preparing one conversion replaces another in the same session.
            break
        }
        return try .json(["MediaSources": sources, "PlaySessionId": sessionID] as JSON)
    }

    private func convert(
        _ source: JSON,
        itemID: String,
        mediaIndex: Int,
        sessionID: String,
        maxBitrate: Int?,
        audioIndex: Int?,
        subtitleIndex: Int?,
        part: PlexNode?
    ) async throws -> JSON {
        var source = source
        var streams = source["MediaStreams"] as? [JSON] ?? []

        func stream(_ type: String, _ index: Int?) -> JSON? {
            streams.first { $0["Type"] as? String == type && $0["Index"] as? Int == index }
        }
        let subtitle = stream("Subtitle", subtitleIndex)
        // Text files beside the video can still be loaded by the player.
        let isSidecar = subtitle?["IsExternal"] as? Bool == true && subtitle?["IsTextSubtitleStream"] as? Bool == true
        let burnsSubtitle = subtitle != nil && !isSidecar

        // Plex converts whichever streams are selected on the file, so select them first.
        if let partID = part?["id"].string {
            var selection = [("allParts", "1")]
            if let id = stream("Audio", audioIndex)?["PlexStreamID"] as? String {
                selection.append(("audioStreamID", id))
            }
            selection.append(("subtitleStreamID", burnsSubtitle ? subtitle?["PlexStreamID"] as? String ?? "0" : "0"))
            _ = try await client.data("/library/parts/\(partID)", method: "PUT", query: selection)
        }

        let query = PlexPlayback.transcodeQuery(
            itemID: itemID,
            mediaIndex: mediaIndex,
            sessionID: sessionID,
            maxBitrate: maxBitrate,
            burnsSubtitle: burnsSubtitle,
            device: client.device
        )
        let decision = try await client.get("/video/:/transcode/universal/decision", query: query)
        // Plex numbers its refusals from 2000.
        if let code = decision["generalDecisionCode"].int, code >= 2000 { throw PlexError(statusCode: 500) }

        guard let playlist = PlexClient.url(
            baseURL: client.baseURL,
            path: "/video/:/transcode/universal/start.m3u8",
            query: query
        ), let playlistQuery = URLComponents(url: playlist, resolvingAgainstBaseURL: false)?.percentEncodedQuery else {
            throw PlexError(statusCode: 500)
        }

        for index in streams.indices where streams[index]["Type"] as? String == "Subtitle" {
            if streams[index]["IsExternal"] as? Bool != true || streams[index]["IsTextSubtitleStream"] as? Bool != true {
                streams[index]["DeliveryMethod"] = "Encode"
                streams[index]["DeliveryUrl"] = nil
            }
        }
        source["MediaStreams"] = streams
        source["TranscodingUrl"] = "/video/:/transcode/universal/start.m3u8?" + playlistQuery
        source["TranscodingSubProtocol"] = "hls"
        source["TranscodingContainer"] = "ts"
        source["SupportsDirectPlay"] = false
        source["SupportsDirectStream"] = false
        return source
    }

    /// Plex has no speed test. Answering at once makes the app's "Auto" quality mean original quality.
    private func bitrateTest() -> PlexBridgeResponse {
        PlexBridgeResponse(contentType: "application/octet-stream", data: Data(count: 1024))
    }

    private func segments(of id: String) async throws -> PlexBridgeResponse {
        let item = try await metadata(id, query: [("includeMarkers", "1")])
        return try .list(translator.segments(item, itemID: id))
    }

    private func report(state: String) async throws -> PlexBridgeResponse {
        let info = body
        guard let id = info["ItemId"].string else { throw PlexError(statusCode: 400) }

        let session = info["PlaySessionId"].string ?? ""
        let duration = PlexPlayback.duration(ofSession: session) ?? 0
        let query = [
            ("ratingKey", id),
            ("key", "/library/metadata/\(id)"),
            ("state", state),
            ("time", "\(PlexTranslator.milliseconds(info["PositionTicks"].int ?? 0))"),
            ("duration", "\(duration)"),
            ("X-Plex-Session-Identifier", session),
        ]
        _ = try await client.data("/:/timeline", query: query)

        if state == "stopped" {
            // Ends a conversion if there was one. Plex replies with an error when there wasn't.
            _ = try? await client.data("/video/:/transcode/universal/stop", query: [("session", session)])
        }
        return .noContent
    }

    private func setPlayed(_ id: String, _ isPlayed: Bool) async throws -> PlexBridgeResponse {
        _ = try await client.data(isPlayed ? "/:/scrobble" : "/:/unscrobble", query: [
            ("identifier", "com.plexapp.plugins.library"),
            ("key", id),
        ])
        return try await .json(translator.userData(metadata(id)))
    }

    /// Favorites are kept on the person's Watchlist.
    private func setFavorite(_ id: String, _ isFavorite: Bool) async throws -> PlexBridgeResponse {
        guard let credentials = client.credentials else { throw PlexError(statusCode: 401) }

        let item = try await metadata(id)
        guard let guid = item["guid"].string else { throw PlexError(statusCode: 400) }
        try await PlexWatchlist.shared.set(guid, isListed: isFavorite, for: credentials, device: client.device)

        var userData = translator.userData(item)
        userData["IsFavorite"] = isFavorite
        return try .json(userData)
    }
}
