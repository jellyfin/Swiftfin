//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import JellyfinAPI
import Logging
import Pulse

/// Imports and removes the certificates of one server address (host and port).
///
/// When the address of a server is known, each import is tested by connecting to the server.
/// An import that makes the connection fail because of a certificate is undone.
@MainActor
@Observable
final class EndpointCertificatesViewModel {

    /// What the user is told after an action.
    struct Message: Identifiable {

        let id = UUID()
        let text: String
        let isError: Bool
    }

    /// A client certificate file with the right password, that also holds CA certificates.
    /// It waits until the user decides whether to trust them.
    struct PendingClient {

        let data: Data
        let password: String
        let caCertificates: [SecCertificate]

        var subjects: String {
            caCertificates
                .map { CertificateInfo($0).subject }
                .joined(separator: ", ")
        }
    }

    private enum ImportKind {

        case ca
        case client
    }

    private enum TestResult {

        case success
        case problem(TLSProblem)
        case unreachable(String)
    }

    let endpoint: TLSEndpoint
    let testURL: URL?

    private(set) var configuration: ServerCertificateStore.Configuration
    private(set) var isWorking = false

    /// A PKCS#12 file that waits for its password.
    private(set) var pendingPKCS12: Data?
    /// The last password for the pending file was wrong.
    private(set) var isPasswordRetry = false
    /// A client certificate that waits for the user to trust the CA certificates of its file, or not.
    private(set) var pendingClient: PendingClient?
    var message: Message?

    @ObservationIgnored
    private let store = ServerCertificateStore.shared
    @ObservationIgnored
    private let logger = Logger.swiftfin()

    /// Files larger than this are no certificates.
    private static let maxFileSize = 1024 * 1024

    init(endpoint: TLSEndpoint, testURL: URL? = nil) {
        self.endpoint = endpoint
        self.testURL = testURL.flatMap { TLSEndpoint(url: $0) == endpoint ? $0 : nil }
        self.configuration = ServerCertificateStore.shared.configuration(for: endpoint)
    }

    func refresh() {
        configuration = store.configuration(for: endpoint)
    }

    // MARK: - Import

    func importFile(at url: URL) async {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer {
            if isScoped {
                url.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let data = try Data(contentsOf: url)
            await importData(data)
        } catch {
            message = Message(text: error.localizedDescription, isError: true)
        }
    }

    func importFile(from urlString: String) async {
        guard let url = URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || scheme == "http"
        else {
            message = Message(text: L10n.invalidURL, isError: true)
            return
        }

        isWorking = true
        defer { isWorking = false }

        do {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 20

            let session = URLSession(configuration: configuration, delegate: CertificateSessionDelegate.shared, delegateQueue: nil)
            defer { session.finishTasksAndInvalidate() }

            let (data, response) = try await session.data(from: url)

            if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
                throw ErrorMessage(HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
            }

            guard data.count <= Self.maxFileSize else {
                throw ServerCertificateStore.ImportError.unrecognized
            }

            await importData(data)
        } catch {
            message = Message(text: L10n.certificateDownloadFailed(error.localizedDescription), isError: true)
        }
    }

    /// Imports CA certificates directly. A PKCS#12 file waits for its password.
    func importData(_ data: Data) async {
        switch ServerCertificateStore.fileType(of: data) {
        case .certificates:
            await perform(.ca) {
                try self.store.importCA(data, for: self.endpoint)
            }

        case .pkcs12:
            isPasswordRetry = false
            pendingPKCS12 = data

        case .unknown:
            message = Message(text: ServerCertificateStore.ImportError.unrecognized.localizedDescription, isError: true)
        }
    }

    /// Takes the pending file at once: the password alert clears it when it closes, before a task would run.
    func importPendingPKCS12(password: String) {
        guard let data = pendingPKCS12 else { return }

        pendingPKCS12 = nil

        let identity: ServerCertificateStore.ClientIdentity

        // Ask again for a wrong password, without loading the file again
        do {
            identity = try ServerCertificateStore.readPKCS12(data, password: password)
        } catch ServerCertificateStore.ImportError.wrongPassword {
            Task {
                // Wait until the closed alert is gone, or it is not shown again
                try? await Task.sleep(for: .milliseconds(500))
                isPasswordRetry = true
                pendingPKCS12 = data
            }
            return
        } catch {
            message = Message(text: error.localizedDescription, isError: true)
            return
        }

        isPasswordRetry = false

        // The file can also hold the CA that issued the server certificate. Only trust it when the user says so.
        let trusted = Set(configuration.ca.map(\.sha256))
        let caCertificates = identity.chain.filter { !trusted.contains(CertificateInfo($0).sha256) }

        guard caCertificates.isEmpty else {
            Task {
                // Wait until the password alert is gone, or the next alert is not shown
                try? await Task.sleep(for: .milliseconds(500))
                pendingClient = PendingClient(data: data, password: password, caCertificates: caCertificates)
            }
            return
        }

        importClient(data, password: password, caCertificates: [])
    }

    /// Takes the pending client certificate at once, like the password alert.
    func importPendingClient(trustingCA: Bool) {
        guard let pending = pendingClient else { return }

        pendingClient = nil
        importClient(pending.data, password: pending.password, caCertificates: trustingCA ? pending.caCertificates : [])
    }

    /// The client certificate and the trusted CA certificates are tested together, and undone together.
    private func importClient(_ data: Data, password: String, caCertificates: [SecCertificate]) {
        Task {
            await perform(.client) {
                for certificate in caCertificates {
                    try self.store.importCA(SecCertificateCopyData(certificate) as Data, for: self.endpoint)
                }

                try self.store.importClientCertificate(data, password: password, for: self.endpoint)
            }
        }
    }

    func cancelPendingPKCS12() {
        pendingPKCS12 = nil
        isPasswordRetry = false
    }

    // MARK: - Remove

    func removeCA(_ sha256: String) {
        store.removeCA(sha256, from: endpoint)
        refresh()
    }

    func removeClientCertificate() {
        store.removeClientCertificate(from: endpoint)
        refresh()
    }

    // MARK: - Test

    /// Imports, then tests the connection. Undoes the import when a certificate makes it fail.
    private func perform(_ kind: ImportKind, _ action: @escaping () throws -> Void) async {
        isWorking = true
        defer {
            isWorking = false
            refresh()
        }

        let snapshot = store.snapshot(of: endpoint)

        do {
            try action()
        } catch {
            message = Message(text: error.localizedDescription, isError: true)
            return
        }

        guard let testURL else {
            message = Message(text: L10n.certificateSaved, isError: false)
            return
        }

        switch await test(testURL) {
        case .success:
            message = Message(text: L10n.certificateSavedAndTested, isError: false)

        case let .problem(problem) where kind == .ca && problem.needsClientCertificate:
            // The CA works, the server also wants a client certificate
            message = Message(text: problem.message, isError: false)

        case let .problem(problem):
            store.restore(snapshot, to: endpoint)
            message = Message(text: problem.message, isError: true)

        case let .unreachable(reason):
            message = Message(text: L10n.certificateSavedNotTested(reason), isError: false)
        }
    }

    private func test(_ url: URL) async -> TestResult {
        store.clearProblem(for: endpoint)

        let sessionConfiguration = URLSessionConfiguration.swiftfin.copy() as! URLSessionConfiguration
        sessionConfiguration.timeoutIntervalForRequest = 10
        sessionConfiguration.timeoutIntervalForResource = 15
        sessionConfiguration.waitsForConnectivity = false

        let client = JellyfinClient(
            configuration: .swiftfinConfiguration(url: url),
            sessionConfiguration: sessionConfiguration,
            sessionDelegate: URLSessionProxyDelegate.swiftfin()
        )

        do {
            _ = try await client.send(Paths.getPublicSystemInfo)
            return .success
        } catch {
            if let failure = store.failure(for: error, url: url) {
                return .problem(failure.problem)
            }

            logger.info("Certificate test of \(endpoint) could not reach the server: \(error.localizedDescription)")
            return .unreachable(error.localizedDescription)
        }
    }
}
