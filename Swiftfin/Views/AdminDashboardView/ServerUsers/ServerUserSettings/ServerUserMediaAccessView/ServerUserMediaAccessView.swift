//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

struct ServerUserMediaAccessView: View {

    @ObservedObject
    private var viewModel: ServerUserAdminViewModel

    @Router
    private var router

    @State
    private var tempPolicy: UserPolicy

    init(viewModel: ServerUserAdminViewModel) {
        self.viewModel = viewModel

        guard let policy = viewModel.user.policy else {
            preconditionFailure("User policy cannot be empty.")
        }

        self.tempPolicy = policy
    }

    @ContentBuilder
    var body: some View {
        contentView
            .toolbarTitleDisplayMode(.inline)
            .navigationTitle(L10n.mediaAccess.localizedCapitalized)
            .navigationBarCloseButton {
                router.dismiss()
            }
            .topBarTrailing {
                if viewModel.background.is(.updating) {
                    ProgressView()
                }

                let saveAction: () -> Void = {
                    if tempPolicy != viewModel.user.policy {
                        viewModel.updatePolicy(tempPolicy)
                    }
                }

                Group {
                    if #available(iOS 26, *) {
                        Button(L10n.save, role: .confirm, action: saveAction)
                    } else {
                        Button(L10n.save, action: saveAction)
                            .backport
                            .buttonStyle(.glassProminent)
                            .controlSize(.small)
                    }
                }
                .disabled(viewModel.user.policy == tempPolicy)
            }
            .onFirstAppear {
                viewModel.getLibraries(isHidden: false)
            }
            .refreshable {
                viewModel.getLibraries(isHidden: false)
                viewModel.refresh()
            }
            .onReceive(viewModel.events) { event in
                switch event {
                case .updated:
                    UIDevice.feedback(.success)
                    router.dismiss()
                }
            }
            .errorMessage($viewModel.error)
    }

    @ContentBuilder
    var contentView: some View {
        List {
            accessView
            deletionView
        }
    }

    @ContentBuilder
    var accessView: some View {
        Section(L10n.access) {
            Toggle(
                L10n.enableAllLibraries,
                isOn: $tempPolicy.enableAllFolders.coalesce(false)
            )
        }

        if tempPolicy.enableAllFolders == false {
            Section {
                ForEach(viewModel.libraries, id: \.id) { library in
                    Toggle(
                        isOn: $tempPolicy.enabledFolders
                            .coalesce([])
                            .contains(library.id!)
                    ) {
                        library.displayText
                    }
                }
            }
        }
    }

    @ContentBuilder
    var deletionView: some View {
        Section(L10n.deletion) {
            Toggle(
                L10n.enableAllLibraries,
                isOn: $tempPolicy.enableContentDeletion.coalesce(false)
            )
        }

        if tempPolicy.enableContentDeletion == false {
            Section {
                ForEach(
                    viewModel.libraries.filter { $0.collectionType != .boxsets },
                    id: \.id
                ) { library in
                    Toggle(
                        isOn: $tempPolicy.enableContentDeletionFromFolders
                            .coalesce([])
                            .contains(library.id!)
                    ) {
                        library.displayText
                    }
                }
            }
        }
    }
}
