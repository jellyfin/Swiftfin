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

/// Serves requests for bridge URLs from `PlexRouter` instead of the network.
final class PlexURLProtocol: URLProtocol, @unchecked Sendable {

    private var loadingTask: Task<Void, Never>?

    override class func canInit(with request: URLRequest) -> Bool {
        // Web sockets can't be translated.
        PlexBridge.isPlex(request.url) && request.url?.scheme?.hasPrefix("http") == true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        request
    }

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }

        let bridgeRequest = PlexBridgeRequest(
            method: request.httpMethod ?? "GET",
            url: url,
            authorization: request.value(forHTTPHeaderField: "Authorization"),
            body: request.httpBody ?? request.httpBodyStream.map(Self.read)
        )

        loadingTask = Task { [weak self] in
            do {
                let response: PlexBridgeResponse
                do {
                    response = try await PlexRouter.respond(to: bridgeRequest)
                } catch let error as PlexError {
                    response = PlexBridgeResponse(statusCode: error.statusCode)
                }
                try Task.checkCancellation()
                self?.finish(response, url: url)
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.client?.urlProtocol(self, didFailWithError: error)
            }
        }
    }

    override func stopLoading() {
        loadingTask?.cancel()
        loadingTask = nil
    }

    private func finish(_ response: PlexBridgeResponse, url: URL) {
        guard let reply = HTTPURLResponse(
            url: url,
            statusCode: response.statusCode,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": response.contentType, "Content-Length": "\(response.data.count)"]
        ) else { return }

        client?.urlProtocol(self, didReceive: reply, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: response.data)
        client?.urlProtocolDidFinishLoading(self)
    }

    /// URLSession hands request bodies to protocols as a stream.
    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16384)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { return data }
            data.append(buffer, count: count)
        }
    }
}

extension URLSessionConfiguration {

    /// Adds Plex support to sessions made from this configuration.
    func withPlexBridge() -> URLSessionConfiguration {
        protocolClasses = [PlexURLProtocol.self] + (protocolClasses ?? [])
        return self
    }
}
