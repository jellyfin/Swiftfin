//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Security

/// Answers server trust and client certificate challenges with the certificates of the endpoint.
///
/// Used by every `URLSession` and by the web view.
enum TLSChallengeHandler {

    typealias Answer = (disposition: URLSession.AuthChallengeDisposition, credential: URLCredential?)

    private static var store: ServerCertificateStore {
        .shared
    }

    /// The answer to a challenge. Other than TLS challenges get the default handling.
    static func answer(_ challenge: URLAuthenticationChallenge) -> Answer {
        let space = challenge.protectionSpace

        switch space.authenticationMethod {
        case NSURLAuthenticationMethodServerTrust:
            guard let endpoint = TLSEndpoint(host: space.host, port: space.port),
                  let trust = space.serverTrust
            else { return (.performDefaultHandling, nil) }

            return answerServerTrust(trust, endpoint: endpoint)

        case NSURLAuthenticationMethodClientCertificate:
            guard let endpoint = TLSEndpoint(host: space.host, port: space.port) else { return (.performDefaultHandling, nil) }

            return answerClientCertificate(endpoint: endpoint)

        default:
            return (.performDefaultHandling, nil)
        }
    }

    // MARK: - Server trust

    private static func answerServerTrust(_ trust: SecTrust, endpoint: TLSEndpoint) -> Answer {
        let ca = store.caCertificates(for: endpoint)

        if ca.isNotEmpty {
            // Imported CAs in addition to the system ones, host name and expiry are still checked
            SecTrustSetAnchorCertificates(trust, ca as CFArray)
            SecTrustSetAnchorCertificatesOnly(trust, false)
        }

        var error: CFError?
        if SecTrustEvaluateWithError(trust, &error) {
            return ca.isEmpty ? (.performDefaultHandling, nil) : (.useCredential, URLCredential(trust: trust))
        }

        let problem = problem(of: trust, error: error)
        store.logRepeated("Server certificate of \(endpoint) not trusted: \(problem) \(error.map { CFErrorGetCode($0) } ?? 0)")
        store.report(problem, for: endpoint)

        // Without imported CAs the system decides as before
        return ca.isEmpty ? (.performDefaultHandling, nil) : (.cancelAuthenticationChallenge, nil)
    }

    /// The problem of a server certificate that the system refused.
    private static func problem(of trust: SecTrust, error: CFError?) -> TLSProblem {
        let code = error.map { OSStatus(CFErrorGetCode($0)) } ?? 0
        let chain = (SecTrustCopyCertificateChain(trust) as? [SecCertificate]) ?? []

        switch code {
        case errSecCertificateExpired, errSecCertificateNotValidYet:
            // The first certificate of the chain that is not valid now
            for certificate in chain {
                let info = CertificateInfo(certificate)

                if let notAfter = info.notAfter, notAfter < .now {
                    return .expired(notAfter)
                }

                if let notBefore = info.notBefore, notBefore > .now {
                    return .notYetValid(notBefore)
                }
            }

            return code == errSecCertificateExpired ? .expired(nil) : .notYetValid(nil)

        case errSecHostNameMismatch:
            return .hostnameMismatch

        case errSecNotTrusted, errSecCreateChainFailed, errSecMissingRequiredExtension, 0:
            return .untrusted(issuer: chain.first.map(CertificateInfo.init)?.issuer)

        default:
            // Refused by the system policy: validity too long, extended key usage, weak keys or signatures
            return .rejectedBySystem(error.map { CFErrorCopyDescription($0) as String } ?? "")
        }
    }

    // MARK: - Client certificate

    private static func answerClientCertificate(endpoint: TLSEndpoint) -> Answer {
        guard let identity = store.identity(for: endpoint) else {
            let configured = store.hasClientCertificate(for: endpoint)

            store.logRepeated("Client certificate requested by \(endpoint), \(configured ? "unavailable" : "none configured")")
            store.report(configured ? .clientCertificateUnavailable : .clientCertificateRequired, for: endpoint)

            return (.performDefaultHandling, nil)
        }

        // Sent anyway, the server decides
        if let notAfter = SecCertificateCopyNotValidAfterDate(identity.leaf) as Date?, notAfter < .now {
            store.logRepeated("Client certificate of \(endpoint) expired on \(notAfter)")
            store.report(.clientCertificateExpired(notAfter, rejected: false), for: endpoint)
        } else {
            store.report(.clientCertificateSent(rejected: false), for: endpoint)
        }

        // CFNetwork crashes on an empty array, a PKCS#12 file often contains no CA certificate
        let credential = URLCredential(
            identity: identity.identity,
            certificates: identity.chain.isEmpty ? nil : identity.chain,
            persistence: .none
        )

        return (.useCredential, credential)
    }
}

/// A `URLSession` delegate that answers TLS challenges with `TLSChallengeHandler`
/// and records failures that a certificate caused.
///
/// Pass it as the inner delegate of Pulse's `URLSessionProxyDelegate` so network logging still works.
final class CertificateSessionDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {

    static let shared = CertificateSessionDelegate()

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let answer = TLSChallengeHandler.answer(challenge)
        completionHandler(answer.disposition, answer.credential)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let answer = TLSChallengeHandler.answer(challenge)
        completionHandler(answer.disposition, answer.credential)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }

        ServerCertificateStore.shared.reportFailure(error, url: task.originalRequest?.url, responded: task.response != nil)
    }
}
