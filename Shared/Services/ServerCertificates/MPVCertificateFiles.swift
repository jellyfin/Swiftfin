//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation
import Logging
import Security

/// Certificate files for mpv.
///
/// mpv (ffmpeg with GnuTLS) cannot use `URLSession` challenges, it reads PEM files.
/// The files are written for one endpoint, protected while the device is locked,
/// and removed when this object is released and at app start.
final class MPVCertificateFiles {

    private static let logger = Logger.swiftfin()

    private static var rootDirectory: URL {
        URL.cachesDirectory.appending(path: "tls-mpv", directoryHint: .isDirectory)
    }

    /// The mpv options that use the files. Empty when the endpoint has no certificates.
    let options: [String: String]

    private let directory: URL?

    init(url: URL?) {
        let store = ServerCertificateStore.shared

        guard let endpoint = TLSEndpoint(url: url), store.hasConfiguration(for: endpoint) else {
            options = [:]
            directory = nil
            return
        }

        let directory = Self.rootDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        var options = ["tls-verify": "yes"]

        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

            // Without a CA file GnuTLS uses the system CAs. With one it uses only that file,
            // which is enough for a server whose certificate comes from the imported CA.
            let ca = store.caCertificates(for: endpoint)
            if ca.isNotEmpty {
                let file = directory.appending(path: "ca.pem")
                try Self.write(PEM.certificates(ca), to: file)
                options["tls-ca-file"] = file.path
            }

            if let identity = store.identity(for: endpoint) {
                let key = try PEM.privateKey(of: identity.identity)
                let certificateFile = directory.appending(path: "cert.pem")
                let keyFile = directory.appending(path: "key.pem")

                try Self.write(PEM.certificates([identity.leaf] + identity.chain), to: certificateFile)
                try Self.write(key, to: keyFile)

                options["tls-cert-file"] = certificateFile.path
                options["tls-key-file"] = keyFile.path
            }
        } catch {
            Self.logger.error("Unable to write certificate files for mpv: \(error.localizedDescription)")
        }

        self.options = options
        self.directory = directory
    }

    deinit {
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
    }

    /// Removes files left by a previous run.
    static func removeAll() {
        try? FileManager.default.removeItem(at: rootDirectory)
    }

    private static func write(_ text: String, to file: URL) throws {
        try Data(text.utf8).write(to: file, options: [.atomic, .completeFileProtection])
    }
}
