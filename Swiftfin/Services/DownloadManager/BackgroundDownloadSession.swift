//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Logging

protocol DownloadSessionTransport: AnyObject {

    var onProgress: (@MainActor @Sendable (String, Int64, Int64) -> Void)? { get set }
    var onFinished: (@MainActor @Sendable (String, URL, URLResponse?) -> Void)? { get set }
    var onFailed: (@MainActor @Sendable (String, Error, Data?) -> Void)? { get set }

    func startDownload(
        itemID: String,
        url: URL,
        allowCellular: Bool,
        resumeData: Data?,
        stagingURL: URL
    )

    func pauseDownload(itemID: String) async -> Data?
    func cancelDownload(itemID: String)
    func reattachPendingTasks() async -> [(itemID: String, bytesWritten: Int64, totalBytes: Int64)]
    func handleBackgroundSessionEvents(identifier: String, completionHandler: @escaping () -> Void)
}

/// Manages dual background URLSessions (Wi-Fi-only and Cellular-permitted) so iOS honors
/// cellular data rules natively even when Swiftfin is backgrounded.
final class BackgroundDownloadSession: NSObject, DownloadSessionTransport, @unchecked Sendable {

    static let wifiSessionIdentifier = "org.jellyfin.swiftfin.downloads.wifi"
    static let cellularSessionIdentifier = "org.jellyfin.swiftfin.downloads.cellular"

    var onProgress: (@MainActor @Sendable (String, Int64, Int64) -> Void)?
    var onFinished: (@MainActor @Sendable (String, URL, URLResponse?) -> Void)?
    var onFailed: (@MainActor @Sendable (String, Error, Data?) -> Void)?

    private let logger = Logger.swiftfin()
    private let lock = NSLock()

    private var activeTasks: [String: URLSessionDownloadTask] = [:]
    private var stagingURLs: [String: URL] = [:]
    private var lastProgressTimestamps: [String: TimeInterval] = [:]
    private var lastProgressBytes: [String: Int64] = [:]
    private var backgroundCompletionHandlers: [String: () -> Void] = [:]

    private let customSession: URLSession?
    private lazy var wifiSession: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.wifiSessionIdentifier)
        config.allowsCellularAccess = false
        config.allowsExpensiveNetworkAccess = false
        config.allowsConstrainedNetworkAccess = false
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    private lazy var cellularSession: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: Self.cellularSessionIdentifier)
        config.allowsCellularAccess = true
        config.allowsExpensiveNetworkAccess = true
        config.allowsConstrainedNetworkAccess = true
        config.isDiscretionary = false
        config.sessionSendsLaunchEvents = true
        return URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }()

    init(customSessionConfiguration: URLSessionConfiguration? = nil) {
        if let customSessionConfiguration {
            self.customSession = nil
            super.init()
            self.overrideSession = URLSession(configuration: customSessionConfiguration, delegate: self, delegateQueue: nil)
        } else {
            self.customSession = nil
            super.init()
        }
    }

    private var overrideSession: URLSession?

    private func session(allowCellular: Bool) -> URLSession {
        if let overrideSession {
            return overrideSession
        }

        return allowCellular ? cellularSession : wifiSession
    }

    func startDownload(
        itemID: String,
        url: URL,
        allowCellular: Bool,
        resumeData: Data?,
        stagingURL: URL
    ) {
        let targetSession = session(allowCellular: allowCellular)
        let task: URLSessionDownloadTask = if let resumeData, !resumeData.isEmpty {
            targetSession.downloadTask(withResumeData: resumeData)
        } else {
            targetSession.downloadTask(with: url)
        }

        task.taskDescription = itemID

        let previousTask: URLSessionDownloadTask? = lock.withLock {
            let old = activeTasks[itemID]
            activeTasks[itemID] = task
            stagingURLs[itemID] = stagingURL
            lastProgressTimestamps.removeValue(forKey: itemID)
            lastProgressBytes.removeValue(forKey: itemID)
            return old
        }
        previousTask?.cancel()

        task.resume()
    }

    func pauseDownload(itemID: String) async -> Data? {
        let task: URLSessionDownloadTask? = lock.withLock {
            let existing = activeTasks.removeValue(forKey: itemID)
            lastProgressTimestamps.removeValue(forKey: itemID)
            lastProgressBytes.removeValue(forKey: itemID)
            return existing
        }

        guard let task else { return nil }

        return await withCheckedContinuation { continuation in
            task.cancel { resumeData in
                continuation.resume(returning: resumeData)
            }
        }
    }

    func cancelDownload(itemID: String) {
        let task: URLSessionDownloadTask? = lock.withLock {
            stagingURLs.removeValue(forKey: itemID)
            lastProgressTimestamps.removeValue(forKey: itemID)
            lastProgressBytes.removeValue(forKey: itemID)
            return activeTasks.removeValue(forKey: itemID)
        }

        task?.cancel()
    }

    func reattachPendingTasks() async -> [(itemID: String, bytesWritten: Int64, totalBytes: Int64)] {
        var attached: [(String, Int64, Int64)] = []
        let sessions: [URLSession] = overrideSession.map { [$0] } ?? [wifiSession, cellularSession]

        for session in sessions {
            let tasks = await session.allTasks
            for case let downloadTask as URLSessionDownloadTask in tasks {
                guard let itemID = downloadTask.taskDescription, !itemID.isEmpty else { continue }

                lock.withLock {
                    activeTasks[itemID] = downloadTask
                }
                attached.append((
                    itemID,
                    downloadTask.countOfBytesReceived,
                    max(0, downloadTask.countOfBytesExpectedToReceive)
                ))
            }
        }

        return attached
    }

    func handleBackgroundSessionEvents(identifier: String, completionHandler: @escaping () -> Void) {
        lock.withLock {
            backgroundCompletionHandlers[identifier] = completionHandler
        }

        // Ensure the matching background session is instantiated so delegate callbacks fire.
        if identifier == Self.wifiSessionIdentifier {
            _ = wifiSession
        } else if identifier == Self.cellularSessionIdentifier {
            _ = cellularSession
        }
    }
}

extension BackgroundDownloadSession: URLSessionDownloadDelegate {

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let itemID = downloadTask.taskDescription, !itemID.isEmpty else { return }

        let now = Date().timeIntervalSinceReferenceDate
        let isComplete = totalBytesExpectedToWrite > 0 && totalBytesWritten >= totalBytesExpectedToWrite
        let shouldEmit: Bool = lock.withLock {
            let lastBytes = lastProgressBytes[itemID] ?? -1
            if totalBytesWritten == lastBytes, !isComplete {
                return false
            }
            let last = lastProgressTimestamps[itemID] ?? 0
            if now - last >= 0.25 || isComplete {
                lastProgressTimestamps[itemID] = now
                lastProgressBytes[itemID] = totalBytesWritten
                return true
            }
            return false
        }

        guard shouldEmit else { return }

        let expected = max(0, totalBytesExpectedToWrite)
        let callback = onProgress
        Task { @MainActor in
            callback?(itemID, totalBytesWritten, expected)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let itemID = downloadTask.taskDescription, !itemID.isEmpty else { return }

        let destinationURL: URL = lock.withLock {
            if let existing = stagingURLs.removeValue(forKey: itemID) {
                return existing
            }
            return FileManager.default
                .temporaryDirectory
                .appendingPathComponent("swiftfin-download-\(itemID)-\(UUID().uuidString).tmp")
        }

        let fileManager = FileManager.default
        do {
            try fileManager.createDirectory(
                at: destinationURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if fileManager.fileExists(atPath: destinationURL.path) {
                try fileManager.removeItem(at: destinationURL)
            }
            try fileManager.moveItem(at: location, to: destinationURL)
        } catch {
            logger.error("Failed moving finished download \(itemID): \(error.localizedDescription)")
            let failCallback = onFailed
            Task { @MainActor in
                failCallback?(itemID, error, nil)
            }
            return
        }

        let response = downloadTask.response
        let finishCallback = onFinished
        Task { @MainActor in
            finishCallback?(itemID, destinationURL, response)
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let itemID = task.taskDescription, !itemID.isEmpty else { return }

        lock.withLock {
            activeTasks.removeValue(forKey: itemID)
            lastProgressTimestamps.removeValue(forKey: itemID)
            lastProgressBytes.removeValue(forKey: itemID)
        }

        guard let error else { return }

        let nsError = error as NSError
        // Ignore explicit cancellations initiated by pauseDownload/cancelDownload.
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
            return
        }

        let resumeData = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
        let failCallback = onFailed
        Task { @MainActor in
            failCallback?(itemID, error, resumeData)
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        guard let identifier = session.configuration.identifier else { return }

        let handler: (() -> Void)? = lock.withLock {
            backgroundCompletionHandlers.removeValue(forKey: identifier)
        }

        guard let handler else { return }

        DispatchQueue.main.async {
            handler()
        }
    }
}
