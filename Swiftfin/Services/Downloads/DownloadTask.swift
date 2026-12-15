//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// A foreground file transfer. The completion handler owns the temporary file
/// until it moves it to the staging location.
@MainActor
final class DownloadTask {

    struct Progress: Equatable {

        let received: Int64
        let expected: Int64?

        var fraction: Double? {
            expected.map { min(1, Double(received) / Double($0)) }
        }
    }

    private var task: URLSessionDownloadTask?
    private var observation: NSKeyValueObservation?

    func download(
        using session: URLSession,
        request: URLRequest,
        resumeData: Data?,
        to destination: URL,
        onProgress: @escaping @MainActor (Progress) -> Void
    ) async throws -> Int64 {
        try Task.checkCancellation()
        defer {
            observation = nil
            task = nil
        }

        return try await withCheckedThrowingContinuation { continuation in
            let completion: @Sendable (URL?, URLResponse?, Error?) -> Void = { url, response, error in
                do {
                    if let error {
                        throw error
                    }
                    guard let url,
                          let response = response as? HTTPURLResponse,
                          [200, 206].contains(response.statusCode)
                    else {
                        if let response = response as? HTTPURLResponse {
                            throw ErrorMessage(HTTPURLResponse.localizedString(forStatusCode: response.statusCode))
                        }
                        throw URLError(.badServerResponse)
                    }

                    let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                    guard size > 0 else { throw URLError(.zeroByteResource) }

                    try FileManager.default.moveItem(at: url, to: destination)
                    continuation.resume(returning: Int64(size))
                } catch {
                    continuation.resume(throwing: error)
                }
            }

            let task = if let resumeData {
                session.downloadTask(withResumeData: resumeData, completionHandler: completion)
            } else {
                session.downloadTask(with: request, completionHandler: completion)
            }
            self.task = task
            observation = task.observe(\.countOfBytesReceived, options: [.new]) { task, _ in
                let expected = task.countOfBytesExpectedToReceive
                let update = Progress(
                    received: task.countOfBytesReceived,
                    expected: expected > 0 ? expected : nil
                )
                Task { @MainActor in onProgress(update) }
            }
            task.resume()
        }
    }

    func cancel(producingResumeData completion: (@MainActor (Data?) -> Void)? = nil) {
        guard let task else {
            completion?(nil)
            return
        }

        if let completion {
            task.cancel(byProducingResumeData: { data in
                Task { @MainActor in completion(data) }
            })
        } else {
            task.cancel()
        }
    }
}
