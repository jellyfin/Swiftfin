//
// Swiftfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import JellyfinAPI
import SwiftUI

extension ServerActivityView {

    struct LogEntry: View {

        @StateObject
        var viewModel: ServerActivityDetailViewModel

        let action: () -> Void

        @ContentBuilder
        private var userImage: some View {
            if let user = viewModel.user, let userSession = viewModel.userSession {
                UserProfileImage(
                    userID: user.id,
                    source: user.profileImageSource(
                        client: userSession.client,
                        maxWidth: 60
                    )
                )
            } else {
                ZStack {
                    Rectangle()
                        .fill(.complexSecondary)

                    SystemImageContentView(
                        systemName: "gearshape.fill",
                        ratio: 0.5
                    )
                }
                .posterBorder()
                .clipShape(.circle)
                .aspectRatio(1, contentMode: .fit)
                .shadow(radius: 5)
            }
        }

        @ContentBuilder
        private var rowContent: some View {
            HStack {
                VStack(alignment: .leading) {
                    HStack(spacing: 8) {
                        Image(systemName: viewModel.log.severity?.systemImage ?? "questionmark.circle")
                            .foregroundStyle(viewModel.log.severity?.color ?? .gray)

                        if viewModel.user != nil {
                            Text(viewModel.user?.name ?? L10n.unknown)
                        } else {
                            Text(L10n.system)
                        }
                    }
                    .font(.headline)

                    Text(viewModel.log.name ?? .emptyDash)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    Group {
                        if let eventDate = viewModel.log.date {
                            Text(eventDate, format: Date.FormatStyle(date: .abbreviated, time: .standard))
                        } else {
                            Text(String.emptyRuntime)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Image(systemName: "chevron.right")
                    .padding()
                    .font(.body)
                    .fontWeight(.regular)
                    .foregroundStyle(.secondary)
            }
        }

        @ContentBuilder
        var body: some View {
            ListRow {
                userImage
                    .frame(width: 60, height: 60)
            } content: {
                rowContent
                    .padding(.bottom, 8)
            } action: {
                action()
            }
            .withViewContext(.isListRowSeparatorVisible)
        }
    }
}
