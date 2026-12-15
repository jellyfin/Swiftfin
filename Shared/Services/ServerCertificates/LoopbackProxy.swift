//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Logging
import Network
import Security

/// A local HTTP proxy for AVPlayer.
///
/// AVFoundation does not pass the TLS challenges of `https` URLs to the app, so AVPlayer
/// cannot use imported CA or client certificates. The proxy listens on 127.0.0.1 only and
/// forwards requests with a `URLSession` that answers the challenges.
///
/// Proxy URLs look like `http://127.0.0.1:<port>/<secret>/<origin>/<path and query>`.
/// Requests without the random secret are refused. Relative URLs, as in the HLS playlists
/// of Jellyfin, resolve to the proxy as well.
final class LoopbackProxy: NSObject, URLSessionDataDelegate, @unchecked Sendable {

    static let shared = LoopbackProxy()

    private static let maxHeaderBytes = 64 * 1024
    /// Reading from the server pauses while this much data waits to be sent to the player.
    private static let highWater = 4 * 1024 * 1024
    private static let lowWater = 1024 * 1024

    /// One request of the player: the local connection and the request to the server.
    /// Only used on the queue of the proxy.
    private final class Exchange {

        let connection: NWConnection
        var task: URLSessionDataTask?
        var pending = 0
        var suspended = false
        var responded = false
        var closed = false

        init(connection: NWConnection) {
            self.connection = connection
        }
    }

    private let logger = Logger.swiftfin()
    private let queue = DispatchQueue(label: "org.jellyfin.swiftfin.tls.proxy")
    private let delegateQueue: OperationQueue
    private let secret: String
    private let store = ServerCertificateStore.shared

    private let lock = NSLock()
    private var listener: NWListener?
    private var port: UInt16 = 0
    /// Index in the proxy URL -> `https://host:port`
    private var origins: [String] = []

    // Only used on the queue
    private var session: URLSession!
    private var sessionGeneration = 0
    private var exchanges: [ObjectIdentifier: Exchange] = [:]

    override private init() {
        var bytes = [UInt8](repeating: 0, count: 16)
        if SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) != errSecSuccess {
            bytes = (0 ..< 16).map { _ in UInt8.random(in: .min ... .max) }
        }
        secret = bytes.map { String(format: "%02x", $0) }.joined()

        delegateQueue = OperationQueue()
        delegateQueue.maxConcurrentOperationCount = 1
        delegateQueue.underlyingQueue = queue

        super.init()

        session = makeSession()
        sessionGeneration = store.connectionGeneration
    }

    private func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.default
        configuration.urlCache = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 60

        return URLSession(configuration: configuration, delegate: self, delegateQueue: delegateQueue)
    }

    // MARK: - Listener

    /// Must not be called on the queue of the proxy.
    private func startIfNeeded() -> UInt16? {
        lock.lock()
        defer { lock.unlock() }

        if port != 0 {
            return port
        }

        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)

        guard let listener = try? NWListener(using: parameters) else { return nil }

        let settled = DispatchSemaphore(value: 0)
        var signalled = false

        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self else { return }

            switch state {
            case .ready:
                lock.withLock { self.port = listener?.port?.rawValue ?? 0 }

            case let .failed(error):
                logger.error("Loopback proxy stopped: \(error.localizedDescription)")
                lock.withLock {
                    self.port = 0
                    self.listener = nil
                }

            case .cancelled:
                lock.withLock {
                    self.port = 0
                    self.listener = nil
                }

            default:
                return
            }

            if !signalled {
                signalled = true
                settled.signal()
            }
        }

        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }

        self.listener = listener

        // The state handler takes the lock, so wait without it
        lock.unlock()
        listener.start(queue: queue)
        _ = settled.wait(timeout: .now() + 3)
        lock.lock()

        guard port != 0 else {
            listener.cancel()
            return nil
        }

        logger.info("Loopback proxy for the player on 127.0.0.1:\(port)")
        return port
    }

    /// The proxy URL for an `https` URL, or `nil` when the proxy is not available.
    func proxyURL(for url: URL) -> URL? {
        guard url.scheme?.lowercased() == "https",
              let host = url.host,
              host.isNotEmpty,
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let port = startIfNeeded()
        else { return nil }

        let origin = "https://\(host.contains(":") ? "[\(host)]" : host):\(url.port ?? 443)"

        let index = lock.withLock {
            if let index = origins.firstIndex(of: origin) {
                return index
            }

            origins.append(origin)
            return origins.count - 1
        }

        let path = components.percentEncodedPath.isEmpty ? "/" : components.percentEncodedPath
        let query = components.percentEncodedQuery.map { "?\($0)" } ?? ""

        return URL(string: "http://127.0.0.1:\(port)/\(secret)/\(index)\(path)\(query)")
    }

    // MARK: - Local connections

    private func accept(_ connection: NWConnection) {
        let exchange = Exchange(connection: connection)

        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.finish(exchange)
            default: ()
            }
        }

        connection.start(queue: queue)
        receiveHeader(of: exchange, into: Data())
    }

    private func receiveHeader(of exchange: Exchange, into buffer: Data) {
        exchange.connection
            .receive(minimumIncompleteLength: 1, maximumLength: Self.maxHeaderBytes) { [weak self] content, _, isComplete, error in
                guard let self else { return }

                var buffer = buffer
                if let content {
                    buffer.append(content)
                }

                if let end = buffer.range(of: Data("\r\n\r\n".utf8)) {
                    let header = String(decoding: buffer[..<end.lowerBound], as: UTF8.self)
                    handleRequest(header, exchange: exchange)
                } else if error != nil || isComplete || buffer.count > Self.maxHeaderBytes {
                    finish(exchange)
                } else {
                    receiveHeader(of: exchange, into: buffer)
                }
            }
    }

    private func handleRequest(_ header: String, exchange: Exchange) {
        let lines = header.components(separatedBy: "\r\n")
        let requestLine = lines.first?.components(separatedBy: " ") ?? []

        guard requestLine.count >= 3 else { return respond(status: 400, exchange: exchange) }

        let method = requestLine[0]

        guard method == "GET" || method == "HEAD" else { return respond(status: 405, exchange: exchange) }

        // /<secret>/<origin index>/<path and query of the server>
        let prefix = "/\(secret)/"
        let target = requestLine[1]

        guard target.hasPrefix(prefix) else { return respond(status: 404, exchange: exchange) }

        let rest = target.dropFirst(prefix.count)

        guard let slash = rest.firstIndex(of: "/"),
              let index = Int(rest[..<slash]),
              let origin = lock.withLock({ origins.indices.contains(index) ? origins[index] : nil }),
              let url = URL(string: origin + rest[slash...])
        else { return respond(status: 404, exchange: exchange) }

        var request = URLRequest(url: url)
        request.httpMethod = method

        let skipped: Set<String> = [
            "host",
            "connection",
            "keep-alive",
            "proxy-connection",
            "accept-encoding",
            "upgrade",
            "te",
            "transfer-encoding",
            "content-length",
        ]

        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }

            let name = line[..<colon].trimmingCharacters(in: .whitespaces)
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)

            guard name.isNotEmpty, !skipped.contains(name.lowercased()) else { continue }

            request.addValue(value, forHTTPHeaderField: name)
        }

        // Byte ranges must match what the server sends
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")

        renewSessionIfNeeded()

        let task = session.dataTask(with: request)
        exchange.task = task
        exchanges[ObjectIdentifier(task)] = exchange
        task.resume()
    }

    /// Changed certificates need new connections. Running requests finish on the old session.
    private func renewSessionIfNeeded() {
        let generation = store.connectionGeneration

        guard generation != sessionGeneration else { return }

        let old = session
        session = makeSession()
        sessionGeneration = generation
        old?.finishTasksAndInvalidate()
    }

    private func respond(status: Int, exchange: Exchange) {
        exchange.responded = true

        let response = "HTTP/1.1 \(status) \(Self.reason(for: status))\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        send(Data(response.utf8), exchange: exchange)
        complete(exchange)
    }

    private static func reason(for status: Int) -> String {
        switch status {
        case 200: "OK"
        case 206: "Partial Content"
        case 400: "Bad Request"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 502: "Bad Gateway"
        default: HTTPURLResponse.localizedString(forStatusCode: status).capitalized
        }
    }

    private func send(_ data: Data, exchange: Exchange) {
        guard !exchange.closed, data.isNotEmpty else { return }

        let length = data.count
        exchange.pending += length

        exchange.connection.send(content: data, completion: .contentProcessed { [weak self] error in
            exchange.pending -= length

            if error != nil {
                self?.finish(exchange)
            } else if exchange.suspended, exchange.pending < Self.lowWater {
                exchange.suspended = false
                exchange.task?.resume()
            }
        })
    }

    /// Ends the response after the data sent so far.
    private func complete(_ exchange: Exchange) {
        guard !exchange.closed else { return }

        exchange.connection.send(content: nil, isComplete: true, completion: .contentProcessed { [weak self] _ in
            self?.finish(exchange)
        })
    }

    private func finish(_ exchange: Exchange) {
        guard !exchange.closed else { return }

        exchange.closed = true

        if let task = exchange.task {
            exchanges[ObjectIdentifier(task)] = nil
            task.cancel()
        }

        exchange.connection.cancel()
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let answer = TLSChallengeHandler.answer(challenge)
        completionHandler(answer.disposition, answer.credential)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let exchange = exchanges[ObjectIdentifier(dataTask)],
              !exchange.closed,
              let http = response as? HTTPURLResponse
        else {
            completionHandler(.cancel)
            return
        }

        let headers = http.allHeaderFields.compactMap { name, value -> (String, String)? in
            guard let name = name as? String else { return nil }

            return (name, "\(value)")
        }

        let encoding = headers.first { $0.0.caseInsensitiveCompare("Content-Encoding") == .orderedSame }?.1

        // URLSession decodes compressed bodies, then the length of the server no longer applies
        let decoded = encoding.map { $0.isNotEmpty && $0.caseInsensitiveCompare("identity") != .orderedSame } ?? false
        let skipped: Set<String> = ["connection", "keep-alive", "transfer-encoding", "content-encoding"]

        var head = "HTTP/1.1 \(http.statusCode) \(Self.reason(for: http.statusCode))\r\n"

        for (name, value) in headers {
            let lowercased = name.lowercased()

            guard !skipped.contains(lowercased), !(decoded && lowercased == "content-length") else { continue }

            head += "\(name): \(value)\r\n"
        }

        head += "Connection: close\r\n\r\n"

        exchange.responded = true
        send(Data(head.utf8), exchange: exchange)
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard let exchange = exchanges[ObjectIdentifier(dataTask)], !exchange.closed else { return }

        send(data, exchange: exchange)

        if exchange.pending > Self.highWater, !exchange.suspended {
            exchange.suspended = true
            dataTask.suspend()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let exchange = exchanges.removeValue(forKey: ObjectIdentifier(task)) else { return }

        exchange.task = nil

        if let error {
            // Host only, the query contains the access token
            logger.warning("Player request to \(task.originalRequest?.url?.host ?? "") failed: \(error.localizedDescription)")
            store.reportFailure(error, url: task.originalRequest?.url, responded: task.response != nil)
        }

        if !exchange.responded {
            respond(status: 502, exchange: exchange)
        } else if error != nil {
            finish(exchange)
        } else {
            complete(exchange)
        }
    }
}
