//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import SwiftUI
import UniformTypeIdentifiers

/// The CA certificates and the client certificate of one server address.
struct EndpointCertificatesView: View {

    @Router
    private var router

    @State
    private var viewModel: EndpointCertificatesViewModel

    @State
    private var isPresentingFileImporter = false
    @State
    private var isPresentingURLPrompt = false
    @State
    private var importURL = ""
    @State
    private var password = ""
    @State
    private var certificateToRemove: CertificateInfo?
    @State
    private var isPresentingRemoveClient = false

    init(endpoint: TLSEndpoint, testURL: URL? = nil) {
        self._viewModel = State(initialValue: EndpointCertificatesViewModel(endpoint: endpoint, testURL: testURL))
    }

    private var isPresentingPassword: Binding<Bool> {
        Binding(
            get: { viewModel.pendingPKCS12 != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.cancelPendingPKCS12()
                }
            }
        )
    }

    /// Closed only by its buttons, which take the pending certificate.
    private var isPresentingTrustCA: Binding<Bool> {
        Binding(
            get: { viewModel.pendingClient != nil },
            set: { _ in }
        )
    }

    // MARK: - Sections

    @ContentBuilder
    private var caSection: some View {
        Section {
            if viewModel.configuration.ca.isEmpty {
                Text(L10n.noCertificates)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(viewModel.configuration.ca) { certificate in
                    Button {
                        certificateToRemove = certificate
                    } label: {
                        CertificateRow(certificate: certificate)
                    }
                    .foregroundStyle(.primary)
                    // Attached to the row, so the dialog points at it
                    .confirmationDialog(
                        certificate.subject,
                        isPresented: Binding(
                            get: { certificateToRemove?.sha256 == certificate.sha256 },
                            set: { if !$0 { certificateToRemove = nil } }
                        ),
                        titleVisibility: .visible
                    ) {
                        Button(L10n.removeCertificate, role: .destructive) {
                            viewModel.removeCA(certificate.sha256)
                            certificateToRemove = nil
                        }
                    }
                }
            }
        } header: {
            Text(L10n.caCertificates)
        } footer: {
            Text(L10n.caCertificatesDescription)
        }
    }

    @ContentBuilder
    private var clientSection: some View {
        Section {
            if let client = viewModel.configuration.client {
                Button {
                    isPresentingRemoveClient = true
                } label: {
                    CertificateRow(certificate: client)
                }
                .foregroundStyle(.primary)
                .confirmationDialog(client.subject, isPresented: $isPresentingRemoveClient, titleVisibility: .visible) {
                    Button(L10n.removeCertificate, role: .destructive) {
                        viewModel.removeClientCertificate()
                    }
                }
            } else {
                Text(L10n.noClientCertificate)
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text(L10n.clientCertificate)
        } footer: {
            Text(L10n.clientCertificateDescription)
        }
    }

    @ContentBuilder
    private var importSection: some View {
        Section {
            #if os(iOS)
            Button(L10n.importFromFile, systemImage: "doc") {
                isPresentingFileImporter = true
            }
            #endif

            Button(L10n.importFromURL, systemImage: "link") {
                importURL = ""
                isPresentingURLPrompt = true
            }
        } footer: {
            if viewModel.isWorking {
                ProgressView()
            } else if let message = viewModel.message {
                Label(message.text, systemImage: message.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                    .labelStyle(.sectionFooterWithImage(imageStyle: message.isError ? .orange : .green))
            }
        }
        .disabled(viewModel.isWorking)
    }

    // MARK: - Body

    @ContentBuilder
    var body: some View {
        Form(systemImage: "lock.shield") {
            Section {
                LabeledContent(L10n.server, value: viewModel.endpoint.description)
                    #if os(tvOS)
                        .focusable(false)
                    #endif
            }

            importSection

            caSection

            clientSection
        }
        .navigationTitle(L10n.certificates)
        .onReceive(ServerCertificateStore.shared.changes) { _ in
            viewModel.refresh()
        }
        #if os(iOS)
        .fileImporter(
            isPresented: $isPresentingFileImporter,
            allowedContentTypes: [.x509Certificate, .pkcs12, .data]
        ) { result in
            switch result {
            case let .success(url):
                Task { await viewModel.importFile(at: url) }
            case let .failure(error):
                viewModel.message = .init(text: error.localizedDescription, isError: true)
            }
        }
        #endif
        .alert(L10n.importFromURL, isPresented: $isPresentingURLPrompt) {
            TextField(L10n.url, text: $importURL)
                #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                #endif

            Button(L10n.cancel, role: .cancel) {}

            Button(L10n.download) {
                Task { await viewModel.importFile(from: importURL) }
            }
        } message: {
            Text(L10n.importFromURLDescription)
        }
        .alert(L10n.certificatePassword, isPresented: isPresentingPassword) {
            SecureField(L10n.password, text: $password)

            Button(L10n.cancel, role: .cancel) {
                password = ""
            }

            Button(L10n.add) {
                let enteredPassword = password
                password = ""
                viewModel.importPendingPKCS12(password: enteredPassword)
            }
        } message: {
            Text(viewModel.isPasswordRetry ? L10n.certificatePasswordRetry : L10n.certificatePasswordDescription)
        }
        .alert(L10n.trustCACertificates, isPresented: isPresentingTrustCA) {
            Button(L10n.trust) {
                viewModel.importPendingClient(trustingCA: true)
            }

            Button(L10n.skip, role: .cancel) {
                viewModel.importPendingClient(trustingCA: false)
            }
        } message: {
            Text(L10n.trustCACertificatesDescription(viewModel.pendingClient?.subjects ?? ""))
        }
    }
}

/// The subject, issuer and expiry of a certificate.
struct CertificateRow: View {

    let certificate: CertificateInfo

    @ContentBuilder
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(certificate.subject.nilIfBlank ?? certificate.sha256.prefix(16).description)

            if let issuer = certificate.issuer, issuer != certificate.subject {
                Text(L10n.certificateIssuedBy(issuer))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            if let notAfter = certificate.notAfter {
                Text(
                    certificate.isExpired
                        ? L10n.certificateExpiredDate(notAfter.formatted(date: .abbreviated, time: .omitted))
                        : L10n.certificateExpiresDate(notAfter.formatted(date: .abbreviated, time: .omitted))
                )
                .font(.subheadline)
                .foregroundStyle(certificate.isExpired ? .orange : .secondary)
            }
        }
    }
}
