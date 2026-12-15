//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Combine
import Foundation
import Logging
import Security

/// Custom CA certificates and one client certificate (PKCS#12) per TLS endpoint.
///
/// - The configuration is kept in `UserDefaults` (suite `org.jellyfin.swiftfin.tls`), keyed by the endpoint.
/// - CA certificates are DER files in `Application Support/tls/ca`, named by their SHA-256.
/// - The PKCS#12 file and its password are kept in the Keychain, on this device only.
///
/// Imported CAs are trusted in addition to the system CAs, and only for their own endpoint.
/// Host name and expiry are still checked. Endpoints without configuration are not changed.
final class ServerCertificateStore: @unchecked Sendable {

    static let shared = ServerCertificateStore()

    enum ImportError: LocalizedError {

        case noCertificate
        case wrongPassword
        case unrecognized
        case noPrivateKey
        case keychain(OSStatus)

        var errorDescription: String? {
            switch self {
            case .noCertificate:
                L10n.certificateFileHasNoCertificate
            case .wrongPassword:
                L10n.certificateWrongPassword
            case .unrecognized:
                L10n.certificateFileUnrecognized
            case .noPrivateKey:
                L10n.certificateFileHasNoPrivateKey
            case let .keychain(status):
                L10n.certificateKeychainError(Int(status))
            }
        }
    }

    /// What a file contains.
    enum FileType {

        case certificates
        case pkcs12
        case unknown
    }

    /// The configuration of an endpoint, as shown.
    struct Configuration: Hashable {

        var ca: [CertificateInfo] = []
        var client: CertificateInfo?

        var isEmpty: Bool {
            ca.isEmpty && client == nil
        }
    }

    /// An imported client certificate with the certificates of its chain (without the leaf).
    struct ClientIdentity {

        let identity: SecIdentity
        let leaf: SecCertificate
        let chain: [SecCertificate]
    }

    /// An opaque copy of the configuration of an endpoint, to undo an import that did not work.
    struct Snapshot {

        fileprivate let config: [String: Any]?
        fileprivate let keychainItem: Data?
    }

    /// Stored per endpoint: `ca` is a list of SHA-256 fingerprints, `client` the subject of the client certificate.
    private struct StoredConfig {

        var ca: [String] = []
        var client: String?

        init(_ dictionary: [String: Any]?) {
            ca = dictionary?["ca"] as? [String] ?? []
            client = dictionary?["client"] as? String
        }

        var dictionary: [String: Any]? {
            guard ca.isNotEmpty || client != nil else { return nil }

            var dictionary: [String: Any] = ["ca": ca]
            dictionary["client"] = client
            return dictionary
        }
    }

    private struct ProblemRecord {

        let problem: TLSProblem
        let time: Date
    }

    private static let suiteName = "org.jellyfin.swiftfin.tls"
    private static let keychainService = "org.jellyfin.swiftfin.tls"

    /// Seconds after sending a client certificate in which a lost connection means that the server rejected it.
    private static let rejectionDelay: TimeInterval = 10

    private let logger = Logger.swiftfin()
    private let lock = NSRecursiveLock()
    private let defaults = UserDefaults(suiteName: ServerCertificateStore.suiteName)!
    private let caDirectory = URL.applicationSupportDirectory.appending(path: "tls/ca", directoryHint: .isDirectory)

    private var caCache: [String: SecCertificate] = [:]
    private var identityCache: [String: ClientIdentity] = [:]
    private var problems: [TLSEndpoint: ProblemRecord] = [:]
    private var logged: [String: Date] = [:]
    private var generation = 0

    private let changesSubject = PassthroughSubject<TLSEndpoint, Never>()

    /// Sends the endpoint whose certificates changed.
    var changes: AnyPublisher<TLSEndpoint, Never> {
        changesSubject.eraseToAnyPublisher()
    }

    /// Changes each time `renewConnections()` is called. Sessions that are kept compare it
    /// before a request and replace themselves when it changed, because resetting a session
    /// does not close its open connections.
    var connectionGeneration: Int {
        lock.withLock { generation }
    }

    private init() {}

    /// The stored configurations by endpoint key, without the values of other domains.
    private var storedDomain: [String: [String: Any]] {
        (defaults.persistentDomain(forName: Self.suiteName) ?? [:]).compactMapValues { $0 as? [String: Any] }
    }

    // MARK: - Endpoints

    var endpoints: [TLSEndpoint] {
        lock.withLock {
            storedDomain.keys
                .compactMap(TLSEndpoint.init(key:))
                .sorted { $0.key < $1.key }
        }
    }

    func hasConfiguration(for endpoint: TLSEndpoint) -> Bool {
        lock.withLock { storedConfig(endpoint).dictionary != nil }
    }

    func hasConfiguration(for url: URL?) -> Bool {
        guard let endpoint = TLSEndpoint(url: url) else { return false }

        return hasConfiguration(for: endpoint)
    }

    func configuration(for endpoint: TLSEndpoint) -> Configuration {
        lock.withLock {
            Configuration(
                ca: caCertificates(for: endpoint).map(CertificateInfo.init),
                client: identity(for: endpoint).map { CertificateInfo($0.leaf) }
            )
        }
    }

    // MARK: - CA certificates

    static func fileType(of data: Data) -> FileType {
        if PEM.parseCertificates(data).isNotEmpty {
            return .certificates
        }

        // Without the password a PKCS#12 file fails the integrity check, other files fail to decode
        var items: CFArray?
        let options = [kSecImportExportPassphrase: "", kSecImportToMemoryOnly: true] as CFDictionary
        let status = SecPKCS12Import(data as CFData, options, &items)

        switch status {
        case errSecSuccess, errSecAuthFailed, errSecPkcs12VerifyFailure:
            return .pkcs12
        default:
            return .unknown
        }
    }

    func caCertificates(for endpoint: TLSEndpoint) -> [SecCertificate] {
        lock.withLock {
            storedConfig(endpoint).ca.compactMap(certificate(fingerprint:))
        }
    }

    /// Adds the CA certificates (PEM, possibly several, or DER) to the endpoint.
    func importCA(_ data: Data, for endpoint: TLSEndpoint) throws {
        let certificates = PEM.parseCertificates(data)

        guard certificates.isNotEmpty else {
            throw ImportError.noCertificate
        }

        try lock.withLock {
            var config = storedConfig(endpoint)

            for certificate in certificates {
                let fingerprint = try add(certificate)

                if !config.ca.contains(fingerprint) {
                    config.ca.append(fingerprint)
                }
            }

            setStoredConfig(config, for: endpoint)
        }

        didChange(endpoint)
    }

    func removeCA(_ sha256: String, from endpoint: TLSEndpoint) {
        lock.withLock {
            var config = storedConfig(endpoint)
            config.ca.removeAll { $0 == sha256 }
            setStoredConfig(config, for: endpoint)
        }

        didChange(endpoint)
    }

    private func caFile(fingerprint: String) -> URL {
        caDirectory.appending(path: "\(fingerprint).der", directoryHint: .notDirectory)
    }

    private func add(_ certificate: SecCertificate) throws -> String {
        let der = SecCertificateCopyData(certificate) as Data
        let fingerprint = CertificateInfo.sha256(der)

        try FileManager.default.createDirectory(at: caDirectory, withIntermediateDirectories: true)
        try der.write(to: caFile(fingerprint: fingerprint), options: .atomic)

        caCache[fingerprint] = certificate
        return fingerprint
    }

    private func certificate(fingerprint: String) -> SecCertificate? {
        if let cached = caCache[fingerprint] {
            return cached
        }

        guard let der = try? Data(contentsOf: caFile(fingerprint: fingerprint)),
              let certificate = SecCertificateCreateWithData(nil, der as CFData)
        else {
            logger.error("Unable to read stored CA certificate \(fingerprint)")
            return nil
        }

        caCache[fingerprint] = certificate
        return certificate
    }

    private func removeUnusedCertificates() {
        let used = Set(
            storedDomain.values
                .flatMap { StoredConfig($0).ca }
        )

        let files = (try? FileManager.default.contentsOfDirectory(at: caDirectory, includingPropertiesForKeys: nil)) ?? []

        for file in files {
            let fingerprint = file.deletingPathExtension().lastPathComponent

            if !used.contains(fingerprint) {
                try? FileManager.default.removeItem(at: file)
                caCache[fingerprint] = nil
            }
        }
    }

    // MARK: - Client certificates

    /// Reads a PKCS#12 file.
    static func readPKCS12(_ data: Data, password: String) throws -> ClientIdentity {
        var items: CFArray?
        let status = SecPKCS12Import(
            data as CFData,
            [kSecImportExportPassphrase: password, kSecImportToMemoryOnly: true] as CFDictionary,
            &items
        )

        guard status == errSecSuccess else {
            // Files with AES encryption fail their integrity check with a wrong password
            if status == errSecAuthFailed || status == errSecPkcs12VerifyFailure {
                throw ImportError.wrongPassword
            }
            throw ImportError.unrecognized
        }

        for item in (items as? [[CFString: Any]]) ?? [] {
            guard let value = item[kSecImportItemIdentity] else { continue }

            // swiftlint:disable:next force_cast
            let identity = value as! SecIdentity

            var leaf: SecCertificate?
            SecIdentityCopyCertificate(identity, &leaf)

            guard let leaf else { continue }

            let leafDER = SecCertificateCopyData(leaf) as Data
            let chain = ((item[kSecImportItemCertChain] as? [SecCertificate]) ?? [])
                .filter { SecCertificateCopyData($0) as Data != leafDER }

            return ClientIdentity(identity: identity, leaf: leaf, chain: chain)
        }

        throw ImportError.noPrivateKey
    }

    /// Whether a client certificate is configured, even when it can no longer be loaded.
    func hasClientCertificate(for endpoint: TLSEndpoint) -> Bool {
        lock.withLock { storedConfig(endpoint).client != nil }
    }

    func identity(for endpoint: TLSEndpoint) -> ClientIdentity? {
        lock.withLock {
            guard storedConfig(endpoint).client != nil else { return nil }

            if let cached = identityCache[endpoint.key] {
                return cached
            }

            guard let item = keychainItem(endpoint),
                  let stored = try? JSONDecoder().decode(StoredClientCertificate.self, from: item)
            else {
                logRepeated("Client certificate of \(endpoint) is no longer available")
                return nil
            }

            do {
                let identity = try Self.readPKCS12(stored.p12, password: stored.password)
                identityCache[endpoint.key] = identity
                return identity
            } catch {
                logger.error("Unable to load the client certificate of \(endpoint): \(error.localizedDescription)")
                return nil
            }
        }
    }

    /// Imports a PKCS#12 file as the client certificate of the endpoint.
    func importClientCertificate(_ data: Data, password: String, for endpoint: TLSEndpoint) throws {
        let identity = try Self.readPKCS12(data, password: password)
        let item = try JSONEncoder().encode(StoredClientCertificate(p12: data, password: password))
        let info = CertificateInfo(identity.leaf)

        try lock.withLock {
            let status = setKeychainItem(item, for: endpoint)

            guard status == errSecSuccess else {
                throw ImportError.keychain(status)
            }

            var config = storedConfig(endpoint)
            config.client = info.subject
            setStoredConfig(config, for: endpoint)
            identityCache[endpoint.key] = identity
        }

        didChange(endpoint)
    }

    func removeClientCertificate(from endpoint: TLSEndpoint) {
        lock.withLock {
            setKeychainItem(nil, for: endpoint)

            var config = storedConfig(endpoint)
            config.client = nil
            setStoredConfig(config, for: endpoint)
        }

        didChange(endpoint)
    }

    // MARK: - Keychain

    private struct StoredClientCertificate: Codable {

        let p12: Data
        let password: String
    }

    private func keychainQuery(_ endpoint: TLSEndpoint) -> [CFString: Any] {
        [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: Self.keychainService,
            kSecAttrAccount: endpoint.key,
        ]
    }

    private func keychainItem(_ endpoint: TLSEndpoint) -> Data? {
        var query = keychainQuery(endpoint)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne

        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }

        return result as? Data
    }

    /// Replaces the item in place, so a failed write keeps the previous client certificate.
    @discardableResult
    private func setKeychainItem(_ value: Data?, for endpoint: TLSEndpoint) -> OSStatus {
        let query = keychainQuery(endpoint)
        var status: OSStatus

        if let value {
            let attributes: [CFString: Any] = [
                kSecValueData: value,
                kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ]

            status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)

            if status == errSecItemNotFound {
                status = SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
            }
        } else {
            status = SecItemDelete(query as CFDictionary)

            if status == errSecItemNotFound {
                status = errSecSuccess
            }
        }

        if status == errSecSuccess {
            identityCache[endpoint.key] = nil
        } else {
            logger.error("Unable to store the client certificate of \(endpoint): \(status)")
        }

        return status
    }

    // MARK: - Configuration

    private func storedConfig(_ endpoint: TLSEndpoint) -> StoredConfig {
        StoredConfig(defaults.dictionary(forKey: endpoint.key))
    }

    private func setStoredConfig(_ config: StoredConfig, for endpoint: TLSEndpoint) {
        if let dictionary = config.dictionary {
            defaults.set(dictionary, forKey: endpoint.key)
        } else {
            defaults.removeObject(forKey: endpoint.key)
        }

        removeUnusedCertificates()
    }

    func snapshot(of endpoint: TLSEndpoint) -> Snapshot {
        lock.withLock {
            Snapshot(
                config: defaults.dictionary(forKey: endpoint.key),
                keychainItem: keychainItem(endpoint)
            )
        }
    }

    func restore(_ snapshot: Snapshot, to endpoint: TLSEndpoint) {
        lock.withLock {
            setKeychainItem(snapshot.keychainItem, for: endpoint)
            setStoredConfig(StoredConfig(snapshot.config), for: endpoint)
        }

        didChange(endpoint)
    }

    /// Removes the CA certificates and the client certificate of each endpoint.
    func remove(_ endpoints: some Sequence<TLSEndpoint>) {
        for endpoint in endpoints where hasConfiguration(for: endpoint) {
            lock.withLock {
                setKeychainItem(nil, for: endpoint)
                setStoredConfig(StoredConfig(nil), for: endpoint)
                problems[endpoint] = nil
            }

            didChange(endpoint)
        }
    }

    // MARK: - Problems

    func report(_ problem: TLSProblem, for endpoint: TLSEndpoint) {
        lock.withLock {
            problems[endpoint] = ProblemRecord(problem: problem, time: .now)
        }
    }

    private func lastProblem(for endpoint: TLSEndpoint) -> TLSProblem? {
        lock.withLock { problems[endpoint]?.problem }
    }

    func clearProblem(for endpoint: TLSEndpoint) {
        lock.withLock {
            problems[endpoint] = nil
        }
    }

    /// Call when a request failed. A TLS error after a client certificate was sent means the server
    /// rejected it. A lost connection or a cancelled authentication only counts right after the
    /// certificate was sent and before any response, otherwise it is a network problem.
    func reportFailure(_ error: Error?, url: URL?, responded: Bool) {
        guard let error = error as? URLError, let endpoint = TLSEndpoint(url: url) else { return }

        // Failed handshakes are -1200 to -1206
        let handshake = (URLError.Code.clientCertificateRequired.rawValue ... URLError.Code.secureConnectionFailed.rawValue)
            .contains(error.code.rawValue)
        // Servers can also close the connection or cancel the authentication after
        // rejecting a certificate, but networks drop connections too
        let closed = error.code == .networkConnectionLost || error.code == .userCancelledAuthentication

        guard handshake || (closed && !responded) else { return }

        lock.withLock {
            guard let record = problems[endpoint] else { return }

            if closed, -record.time.timeIntervalSinceNow > Self.rejectionDelay {
                return
            }

            switch record.problem {
            case .clientCertificateSent:
                problems[endpoint] = ProblemRecord(problem: .clientCertificateSent(rejected: true), time: record.time)
            case let .clientCertificateExpired(date, _):
                problems[endpoint] = ProblemRecord(problem: .clientCertificateExpired(date, rejected: true), time: record.time)
            default:
                return
            }

            logger.warning("Client certificate rejected by \(endpoint) (\(error.code.rawValue))")
        }
    }

    /// The problem that explains a failed request to the URL, if any.
    func failure(for error: Error, url: URL) -> TLSProblemError? {
        guard let endpoint = TLSEndpoint(url: url) else { return nil }

        reportFailure(error, url: url, responded: false)

        guard let problem = lastProblem(for: endpoint), problem.isFailure else { return nil }

        return TLSProblemError(endpoint: endpoint, problem: problem, url: url)
    }

    /// Logs a message repeated on every connection at most once a minute.
    func logRepeated(_ message: String) {
        let shouldLog = lock.withLock {
            if let last = logged[message], -last.timeIntervalSinceNow < 60 {
                return false
            }

            if logged.count > 100 {
                logged.removeAll()
            }

            logged[message] = .now
            return true
        }

        if shouldLog {
            logger.warning("\(message)")
        }
    }

    // MARK: - Connections

    /// Makes kept sessions use new connections, so changed certificates are used.
    func renewConnections() {
        lock.withLock {
            generation += 1
        }
    }

    private func didChange(_ endpoint: TLSEndpoint) {
        renewConnections()
        changesSubject.send(endpoint)
    }
}
